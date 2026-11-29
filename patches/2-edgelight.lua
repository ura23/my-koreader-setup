-- v1.3: The "enabled" option is gone: a patch is switched on and off from
--       KOReader's patch menu, so the settings file no longer offers a second
--       master switch (an old "enabled" key in it is simply ignored).
-- v1.2: Settings are read only from settings/edgelight.lua (the plugin's saved
--       values are no longer used). A missing file is created with the defaults
--       and a short English comment for every option.
-- v1.1: Settings moved from a file next to the patch to settings/edgelight.lua
--       (the same folder KOReader keeps gestures.lua in), and the built-in
--       defaults now match the owner's plugin setup: travel 1, 1/8 strips, no
--       full height, lists "full".
-- v1.0: Initial version. Patch conversion of edgelight.koplugin: the same
--       edge light (slide/flick on the side strips, level box, full-screen
--       lists), but with no menu -- settings live in settings/edgelight.lua,
--       with the plugin's stored values as a fallback.
--
--       Unlike the plugin, this also takes pans from the file chooser, so the
--       light follows the finger in the file manager too: a Menu swallows every
--       pan in Menu:onPan before the file manager's own zones ever see it.
--
-- Four entry points feed a single state machine:
--   * touch zones registered on the reader and on the file manager when those
--     UIs are created, ahead of the reader's own pan/swipe zones and of the
--     Gestures plugin's edge zones through touch-zone overrides (resolved by
--     DepGraph, so load order does not matter);
--   * the same zones registered with a "filemanager_" prefix, because home
--     screen plugins that sit on top of the file browser (Bookshelf, for one)
--     forward touches to the file manager's zones by that prefix only;
--   * Menu:onGesture, because a full-screen Menu swallows every pan before any
--     touch zone or ges_events handler of the widgets below it sees it;
--   * Menu:onPan for the file chooser itself, whose name is "filemanager".
--
-- Deliberately left alone: the top and bottom strips of the screen, which
-- belong to readermenu_* / readerconfigmenu_* unless "full height" strips are
-- on, and FocusManager-based windows (book map, page browser, TouchMenu,
-- key-value pages), where a pan belongs to the widget itself.
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local InputContainer = require("ui/widget/container/inputcontainer")
local Math = require("optmath")
local Menu = require("ui/widget/menu")
local RectSpan = require("ui/widget/rectspan")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local time = require("ui/time")
local T = require("ffi/util").template

if not (Device:hasFrontlight() and Device:isTouchDevice()) then
    return
end

local Screen = Device.screen

local SETTINGS_FILE = DataStorage:getSettingsDir() .. "/edgelight.lua"

-- Share of the screen height a finger travels to go from one end of the light
-- range to the other. The settings file offers a few values; lower means a
-- shorter slide for the same change (i.e. more sensitive).
local DEFAULT_TRAVEL = 1

-- A flick (a swipe too quick to have been seen as a slide) has its own scale in
-- the "small steps" mode: this many pixels of vertical travel per light step,
-- with a minimum of one. In raw pixels rather than a share of the screen, so a
-- flick feels the same in portrait and in landscape.
local FLICK_STEP_PX = 120
-- A step of the light is applied at most this often; the last one always is.
local LIGHT_MIN_INTERVAL = time.s(0.04)
-- How often the level box may be redrawn, and how long it stays after a slide.
local DRAW_INTERVAL = time.s(0.15)
local HIDE_AFTER = 0.8
-- A slide whose lift is never reported (a second finger joined, or the screen
-- underneath changed) is wound up after this long without news of it.
local GIVE_UP_AFTER = 3
-- Share of the screen width a pan has to travel sideways before its touch is
-- given up for good. Until then the direction is still re-checked, so a slide
-- that starts off-axis is not lost.
local HORIZONTAL_LOCK = 0.06

-- ── Edge strips ─────────────────────────────────────────────────────────────
-- Each side strip is DEFAULT_EDGE_WIDTH of the screen width wide and, by
-- default, leaves the top and bottom corners to the menus. KOReader's own edge
-- swipes use 1/8, so a narrower strip leaves the very edge to those gestures.

-- Share of the screen width covered by each side strip.
local DEFAULT_EDGE_WIDTH = 1 / 8
local EDGE_WIDTH_MIN = 1 / 16
local EDGE_WIDTH_MAX = 1 / 8

-- What the edge does while a full-screen list (table of contents, bookmarks,
-- search results, OPDS, and the file chooser) is open: "off" leaves the whole
-- edge to the list (so such lists scroll as without the patch), "no_corners"
-- keeps only their top and bottom corners for scrolling, and "full" is the same
-- as in the reader.
local DEFAULT_LISTS_MODE = "full"
local LISTS_MODES = { full = true, no_corners = true, off = true }

-- Set while a full-screen list handles a gesture in the "no_corners" mode, so
-- that controlAt leaves the corners alone for that gesture.
local list_no_corners = false

local strip_top_h, strip_bottom_y = 1 / 8, 7 / 8

local function readZones()
    local menu = G_defaults:readSetting("DTAP_ZONE_MENU")
    local config = G_defaults:readSetting("DTAP_ZONE_CONFIG")
    if menu and menu.y and menu.h then strip_top_h = menu.y + menu.h end
    if config and config.y then strip_bottom_y = config.y end
end

-- ── Localization (en/uk) ────────────────────────────────────────────────────

local function is_uk_language()
    local lang = G_reader_settings:readSetting("language")
    return type(lang) == "string" and lang:sub(1, 2) == "uk"
end

local function tr(en, uk)
    if is_uk_language() then
        return uk or en
    end
    return en
end

-- ── Settings ────────────────────────────────────────────────────────────────

-- Cached on purpose: this is read from the picture-frame hot path of every pan
-- event. The settings file is read once, at load.
local SETTINGS

-- Written to settings/edgelight.lua when that file does not exist yet.
local DEFAULT_SETTINGS_FILE = [[
-- Edge Light settings. Changes take effect after restarting KOReader.
return {
    -- Show a small box with the current level while sliding.
    show_level = true,

    -- false: brightness on the left edge, warmth on the right edge.
    -- true: swap them.
    swap_sides = false,

    -- Share of the screen height a finger travels to cover the whole light
    -- range. Allowed range: 0.15 to 2. Lower = more sensitive.
    travel = 1,

    -- true: a quick flick changes the light by a step or two (small steps).
    -- false: a flick goes as far as a slide of the same length.
    flick_gentle = true,

    -- false: the top and bottom corners of the edges stay with the menus.
    -- true: the edge strips cover the full screen height.
    full_height = false,

    -- Width of each edge strip as a share of the screen width.
    -- Allowed range: 0.0625 (1/16) to 0.125 (1/8).
    edge_width = 0.125,

    -- Behaviour on full-screen lists (table of contents, bookmarks, search
    -- results, OPDS, file browser):
    --   "full"       = same as in the reader
    --   "no_corners" = top and bottom corners are left for list scrolling
    --   "off"        = edges are left entirely to the list
    lists = "full",
}
]]

local function create_default_settings_file()
    local f, err = io.open(SETTINGS_FILE, "w")
    if not f then
        logger.warn("edgelight: cannot create settings file:", err)
        return
    end
    f:write(DEFAULT_SETTINGS_FILE)
    f:close()
end

-- Only settings/edgelight.lua is read; if it is missing it is created with
-- the defaults.
local function read_settings_file()
    local f = io.open(SETTINGS_FILE, "r")
    if not f then
        create_default_settings_file()
        return {}
    end
    f:close()
    local ok, file_settings = pcall(dofile, SETTINGS_FILE)
    if not ok then
        logger.warn("edgelight: settings file not loaded:", file_settings)
        return {}
    end
    if type(file_settings) ~= "table" then
        logger.warn("edgelight: settings file does not return a table:", SETTINGS_FILE)
        return {}
    end
    return file_settings
end

local function settings()
    if not SETTINGS then
        local file_settings = read_settings_file()

        local function raw(key)
            return file_settings[key]
        end

        local function flag(key, default)
            local value = raw(key)
            if value == nil then return default end
            return value == true
        end

        -- Guard against a hand-edited or corrupted value: the slide divides by
        -- travel, so it has to stay in a sane range.
        local travel = tonumber(raw("travel"))
        if not travel or travel < 0.15 or travel > 2 then
            travel = DEFAULT_TRAVEL
        end
        local edge = tonumber(raw("edge_width"))
        if not edge or edge < EDGE_WIDTH_MIN or edge > EDGE_WIDTH_MAX then
            edge = DEFAULT_EDGE_WIDTH
        end
        local lists = raw("lists")
        if not LISTS_MODES[lists] then
            lists = DEFAULT_LISTS_MODE
        end

        SETTINGS = {
            show_level = flag("show_level", true),
            swap_sides = flag("swap_sides", false),
            travel = travel,
            -- "small steps" unless it was explicitly switched off
            flick_gentle = flag("flick_gentle", true),
            -- Off by default: the top and bottom corners stay with the menus.
            full_height = flag("full_height", false),
            edge_width = edge,
            lists = lists,
        }
    end
    return SETTINGS
end

local function now()
    -- fts (monotonic, the unit ui/time works in), so that the intervals below
    -- compare against something that is always current.
    return time.now()
end

-- Identify the touch a slide belongs to, so that a second finger (or a new
-- touch) can be told apart from the one driving it.
local function touchKey(pos)
    return pos.x .. ":" .. pos.y
end

-- ── The two things a slide can change ───────────────────────────────────────

local brightness = {
    range = function(powerd) return powerd.fl_min, powerd.fl_max end,
    get = function(powerd) return powerd:frontlightIntensity() end,
    set = function(powerd, level)
        -- Same rule as KOReader's own gesture: zero means off.
        if level <= 0 then
            powerd:turnOffFrontlight()
        else
            powerd:setIntensity(level)
        end
    end,
    -- The same wording KOReader's own frontlight gestures use, minus the
    -- trailing period, as this is a short live readout rather than a sentence.
    text = function(level)
        if level <= 0 then
            return tr("Frontlight disabled", "Підсвічування вимкнено")
        end
        return T(tr("Frontlight intensity set to %1", "Яскравість підсвічування %1"), level)
    end,
}

-- Warmth is handled in the device's own steps (0 to 24 on a Kindle), as
-- KOReader's own gesture and light dialog do, so that every step is a real
-- change.
local warmth = {
    range = function(powerd) return powerd.fl_warmth_min, powerd.fl_warmth_max end,
    get = function(powerd) return powerd:toNativeWarmth(powerd:frontlightWarmth()) end,
    set = function(powerd, level) powerd:setWarmth(powerd:fromNativeWarmth(level)) end,
    text = function(level)
        return T(tr("Warmth set to %1", "Теплоту встановлено на %1"), level)
    end,
}

-- Brightness on the left and warmth on the right, unless swapped.
local function controlAt(pos)
    if type(pos) ~= "table" then return nil end
    local width, height = Screen:getWidth(), Screen:getHeight()
    local full_height = settings().full_height and not list_no_corners
    if not full_height
        and (pos.y < height * strip_top_h or pos.y > height * strip_bottom_y) then
        return nil
    end
    local edge = settings().edge_width
    local on_left = pos.x < width * edge
    if not on_left and pos.x < width * (1 - edge) then
        return nil
    end
    if on_left ~= settings().swap_sides then
        return brightness
    elseif Device:hasNaturalLight() then
        return warmth
    end
    return nil
end

-- ── Level box ───────────────────────────────────────────────────────────────

-- Laid out and styled like KOReader's own Notification popup: the same font,
-- frame, margins and place at the top of the screen, so a light change looks
-- the same whether it comes from this slide or from KOReader's own gesture.
-- A plain container, not an input one, and a toast: it never takes input, so
-- the slide that is driving it carries on reaching the zones underneath.
local LevelBox = WidgetContainer:extend{
    name = "edgelight_level",
    title = "",
    toast = true,
}

function LevelBox:init()
    self.text_widget = TextWidget:new{
        text = self.title,
        face = Font:getFace("x_smallinfofont"),
        max_width = Screen:getWidth() - 2 * (Size.margin.default + Size.padding.default),
    }
    local text_size = self.text_widget:getSize()
    self.center = CenterContainer:new{
        dimen = Geom:new{ w = text_size.w, h = text_size.h },
        self.text_widget,
    }
    self.frame = FrameContainer:new{
        background = Blitbuffer.COLOR_WHITE,
        radius = 0,
        margin = Size.margin.default,
        padding = Size.padding.default,
        self.center,
    }
    self[1] = VerticalGroup:new{
        align = "center",
        RectSpan:new{
            width = Screen:getWidth(),
            height = Size.margin.default,
        },
        self.frame,
    }
end

-- The frame is centred and follows the width of its text, so its region has to
-- be recomputed rather than read off dimen (which only tracks x/y after the
-- first paint).
function LevelBox:frameRegion()
    local size = self.frame:getSize()
    local dimen = self.frame.dimen
    return Geom:new{
        x = dimen and dimen.x or 0,
        y = dimen and dimen.y or 0,
        w = size.w,
        h = size.h,
    }
end

function LevelBox:setTitle(text)
    if text == self.title then
        -- The box is already showing this, no refresh needed.
        return
    end
    local prev = self.frame.dimen and self:frameRegion() or nil
    self.title = text
    self.text_widget:setText(text)
    -- The inner box and the group above it were measured for the old text, so
    -- both have to be re-measured: going from 9 to 10 used to leave the frame
    -- too narrow, with the text touching its sides.
    local size = self.text_widget:getSize()
    self.center.dimen = Geom:new{ w = size.w, h = size.h }
    self[1]:resetLayout()
    -- A narrower box would otherwise leave the edges of the previous one
    -- behind, so both are refreshed.
    UIManager:setDirty(self, function()
        local region = self:frameRegion()
        return "ui", prev and prev:combine(region) or region
    end)
end

function LevelBox:onShow()
    -- A lambda, so that the region is known after the box has been painted.
    UIManager:setDirty(self, function()
        return "ui", self:frameRegion()
    end)
end

function LevelBox:onCloseWidget()
    UIManager:setDirty(nil, function()
        return "ui", self:frameRegion()
    end)
end

-- ── Box plumbing ────────────────────────────────────────────────────────────

local box = nil             -- the LevelBox on screen, if any
local box_control = nil     -- the control it was built for
local current_control = nil -- the control the text belongs to
local box_text = nil        -- what it should be showing
local last_draw = 0
local draw_pending = nil
local hide_box

local function closeBox()
    if box then
        UIManager:close(box)
        box = nil
    end
end

local function cancelDraw()
    if draw_pending then
        UIManager:unschedule(draw_pending)
        draw_pending = nil
    end
end

local function doDraw()
    last_draw = now()
    draw_pending = nil
    if not (settings().show_level and box_text) then return end
    UIManager:unschedule(hide_box)
    if box and box_control ~= current_control then
        -- Left over from a slide on the other edge: the two need not even be
        -- of the same width, so start over rather than resize in place.
        closeBox()
    end
    if box then
        box:setTitle(box_text)
    else
        box = LevelBox:new{ title = box_text }
        box_control = current_control
        UIManager:show(box)
    end
end

local function scheduledDraw()
    doDraw()
end

-- Redraws at most once per DRAW_INTERVAL; the level itself always changes on
-- every step, only the box is held back, so the e-ink screen is not asked to
-- redraw faster than it can.
local function drawBox(final)
    if not (settings().show_level and box_text) then return end
    if final then
        cancelDraw()
    elseif draw_pending then
        return
    else
        -- now() and DRAW_INTERVAL are fts, while scheduleIn() takes seconds.
        local wait = (last_draw + DRAW_INTERVAL - now()) / time.s(1)
        if wait > 0 then
            draw_pending = scheduledDraw
            UIManager:scheduleIn(wait, scheduledDraw)
            return
        end
    end
    doDraw()
end

hide_box = function()
    UIManager:unschedule(hide_box)
    cancelDraw()
    closeBox()
    box_text, box_control, current_control = nil, nil, nil
end

-- ── Slide state ─────────────────────────────────────────────────────────────

local slide = nil       -- { key, control, min, max, start, anchor_y, level }
local passed_on = nil   -- start key of a touch we looked at and left to others
local last_apply = 0
local pending_apply = nil

local finish, give_up

local function applyLevel(powerd, control, level)
    local t = now()
    if t - last_apply < LIGHT_MIN_INTERVAL then
        -- Hold this one back a moment; finish() always flushes the last value.
        pending_apply = { control = control, level = level }
        return
    end
    pending_apply = nil
    last_apply = t
    control.set(powerd, level)
end

local function flushPending()
    if not pending_apply then return end
    local held = pending_apply
    pending_apply = nil
    last_apply = now()
    local ok, err = pcall(held.control.set, Device:getPowerDevice(), held.level)
    if not ok then
        logger.warn("edgelight: could not apply the light level:", err)
    end
end

local function begin(key, control, y)
    local powerd = Device:getPowerDevice()
    local min, max = control.range(powerd)
    local level = control.get(powerd)
    slide = {
        key = key,
        control = control,
        min = min,
        max = max,
        start = level,
        -- Measured from here rather than from where the finger landed, so the
        -- light does not jump by the distance it took to be seen as a slide.
        anchor_y = y,
        level = level,
    }
    current_control = control
    box_text = control.text(level)
    drawBox()
end

local function moveTo(y)
    if not slide then return end
    local span = slide.max - slide.min
    if span <= 0 then return end
    local step = Screen:getHeight() * settings().travel / span
    local level = Math.round(slide.start + (slide.anchor_y - y) / step)
    -- Past either end, drag the anchor along with the finger, so that turning
    -- back takes effect at once instead of after retracing the excess.
    if level > slide.max then
        level = slide.max
        slide.anchor_y = y + (level - slide.start) * step
    elseif level < slide.min then
        level = slide.min
        slide.anchor_y = y + (level - slide.start) * step
    end
    if level == slide.level then return end
    slide.level = level
    applyLevel(Device:getPowerDevice(), slide.control, level)
    box_text = slide.control.text(level)
    drawBox()
end

-- Steps a flick of the given vertical length should move the light by in the
-- "small steps" mode. The minimum keeps a very short flick useful, so getting
-- one or two steps does not need aiming.
local function flickSteps(travel)
    if travel <= 0 then return 0 end
    return math.max(1, Math.round(travel / FLICK_STEP_PX))
end

-- Moves the light by a number of steps instead of to a position: used by the
-- flick path, where the length of the gesture decides the change.
local function moveBy(steps)
    if not slide or steps == 0 then return end
    local level = math.max(slide.min, math.min(slide.max, slide.level + steps))
    if level == slide.level then return end
    slide.level = level
    applyLevel(Device:getPowerDevice(), slide.control, level)
    box_text = slide.control.text(level)
    drawBox()
end

local function updateResumeState()
    pcall(function()
        Device:getPowerDevice():updateResumeFrontlightState()
    end)
end

finish = function()
    UIManager:unschedule(give_up)
    if not slide then return end
    slide = nil
    -- As KOReader's own gesture does, so waking from sleep restores this state.
    updateResumeState()
    flushPending()
    -- The last change may still have been waiting its turn to be drawn.
    drawBox(true)
    UIManager:scheduleIn(HIDE_AFTER, hide_box)
end

give_up = function()
    -- A slide whose lift never arrived: a second finger joined, or the screen
    -- underneath changed. Wind it up like a normal release.
    finish()
end

local function abandon()
    if slide then
        flushPending()
        updateResumeState()
    end
    slide, passed_on, pending_apply = nil, nil, nil
    UIManager:unschedule(give_up)
    hide_box()
end

-- ── Gesture handlers ────────────────────────────────────────────────────────
-- Each returns true to keep the gesture, or false to pass it on unchanged.

local function doPan(ges)
    if type(ges.start_pos) ~= "table" or type(ges.pos) ~= "table"
        or type(ges.relative) ~= "table" then
        return false
    end
    local key = touchKey(ges.start_pos)
    if slide and slide.key ~= key then
        finish() -- the previous slide's lift never arrived
    end
    if not slide then
        if passed_on == key then return false end
        local control = controlAt(ges.start_pos)
        if not control then
            passed_on = key
            return false
        end
        local dx, dy = math.abs(ges.relative.x), math.abs(ges.relative.y)
        if dy < dx then
            -- Not clearly a slide yet: an initially sideways movement may still
            -- turn into a vertical one, so the touch is only given up once it
            -- is definitely horizontal, and then all of it, so the reader's own
            -- pan is never taken over half way through.
            if dx > Screen:getWidth() * HORIZONTAL_LOCK then
                passed_on = key
            end
            return false
        end
        begin(key, control, ges.pos.y)
    end
    moveTo(ges.pos.y)
    UIManager:unschedule(give_up)
    UIManager:scheduleIn(GIVE_UP_AFTER, give_up)
    return true
end

local function doRelease(ges)
    passed_on = nil
    if not slide then return false end
    -- A two-finger release reports the midpoint of both fingers, which is not
    -- where the finger that was sliding is; wind the slide up without it.
    if ges and ges.ges ~= "two_finger_pan_release" and type(ges.pos) == "table" then
        moveTo(ges.pos.y)
    end
    finish()
    return true
end

-- A quick slide ends in a "swipe" rather than a "pan_release", and one that
-- changed direction on the way in a "multiswipe". Both are kept, so the
-- Gestures plugin does not add its own jump on top of what was just set.
local function doSwipe(ges)
    passed_on = nil
    if slide then
        if type(ges.end_pos) == "table" then
            moveTo(ges.end_pos.y)
        end
        finish()
        return true
    end
    -- A flick too quick to have been seen as a slide first.
    if ges.ges ~= "swipe" then return false end
    if ges.direction ~= "north" and ges.direction ~= "south" then return false end
    if type(ges.pos) ~= "table" or type(ges.end_pos) ~= "table" then return false end
    local control = controlAt(ges.pos)
    if not control then return false end
    begin(touchKey(ges.pos), control, ges.pos.y)
    if settings().flick_gentle then
        -- Its own coarse scale: a casual short flick is a step or two.
        local travel = ges.pos.y - ges.end_pos.y -- up is positive: brighter
        local steps = flickSteps(math.abs(travel))
        if travel < 0 then
            steps = -steps
        end
        moveBy(steps)
    else
        -- The old behaviour: as far as a slide of the same length would go.
        moveTo(ges.end_pos.y)
    end
    finish()
    return true
end

-- An error inside a gesture handler would otherwise escape into the input
-- loop, so the handlers run under pcall and a failure merely means that the
-- gesture is not ours.
local warned = false

local function guarded(name, handler, ges)
    local ok, claimed = pcall(handler, ges)
    if not ok then
        if not warned then
            warned = true
            logger.warn("edgelight:", name, "handler failed:", claimed)
        end
        return false
    end
    return claimed == true
end

local function onPan(ges) return guarded("pan", doPan, ges) end
local function onRelease(ges) return guarded("release", doRelease, ges) end
local function onSwipe(ges) return guarded("swipe", doSwipe, ges) end

-- ── Full-screen lists ───────────────────────────────────────────────────────
-- A full-screen Menu swallows every pan (Menu:onPan), so neither the touch
-- zones nor the ges_events of the widgets below it ever get to see one. Rather
-- than wrapping its three pan/swipe handlers, the gesture is offered to the same
-- code from its onGesture, before the list does anything with it. Menu does not
-- implement onGesture itself (and if that ever changes, its own implementation
-- is chained to instead), while the base implementation is looked up
-- dynamically on the way out, which also keeps InputContainer:setIgnoreTouchInput
-- working.

local function isFullScreenList(widget)
    local dimen = widget.dimen
    return dimen ~= nil and dimen.x == 0 and dimen.y == 0
        and dimen.w >= Screen:getWidth() and dimen.h >= Screen:getHeight()
end

local function patchMenu()
    if Menu._edgelight_patched then return end
    Menu._edgelight_patched = true
    -- Menu implements no onGesture of its own in the versions we target, so
    -- this resolves to InputContainer's. If that ever changes, chain to
    -- whatever was there rather than dropping it on the floor.
    local inherited = Menu.onGesture
    local chains = inherited ~= InputContainer.onGesture
    function Menu:onGesture(ev)
        if not UIManager._input_gestures_disabled and ev and isFullScreenList(self) then
            local mode = settings().lists
            if mode ~= "off" then
                -- In the corners mode the list keeps the top and bottom strips
                -- and scrolls there, as it does without the patch.
                list_no_corners = mode == "no_corners"
                local handled
                local kind = ev.ges
                if kind == "pan" then
                    if not ev.mousewheel_direction then handled = onPan(ev) end
                elseif kind == "pan_release" or kind == "two_finger_pan_release" then
                    handled = onRelease(ev)
                elseif kind == "swipe" or kind == "multiswipe" then
                    handled = onSwipe(ev)
                end
                list_no_corners = false
                if handled then return true end
            end
        end
        if chains then
            return inherited(self, ev)
        end
        return InputContainer.onGesture(self, ev)
    end
end

-- ── Touch zones ─────────────────────────────────────────────────────────────

local function edgeGestureIds(suffix)
    local ids = {}
    for _, edge in ipairs({ "left", "right" }) do
        for _, direction in ipairs({ "down", "up" }) do
            ids[#ids + 1] = "one_finger_swipe_" .. edge .. "_edge_" .. direction .. suffix
        end
    end
    return ids
end

local function appendAll(target, source)
    for _, value in ipairs(source) do
        target[#target + 1] = value
    end
    return target
end

local function installZones(ui, is_reader)
    -- Home screens that sit on top of the file browser pass touches through to
    -- the file manager's zones by this prefix only, hence the two namings.
    local prefix = is_reader and "edgelight_" or "filemanager_edgelight_"
    local everywhere = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 }
    -- Only the reader's own pan/swipe zones, the Gestures plugin's edge zones
    -- and the reader's menu/status swipe zones are listed here. The last two
    -- are needed for "Full height": inside the strips those menus must not take
    -- the swipe first. Outside the strips the handlers decline, so the menu
    -- still opens as usual.
    local pan_overrides = appendAll({ "rolling_pan", "paging_pan",
        "readermenu_pan", "readerconfigmenu_pan" }, edgeGestureIds("_pan"))
    local release_overrides = appendAll({ "rolling_pan_release", "paging_pan_release" },
        edgeGestureIds("_pan_release"))
    local swipe_overrides = appendAll({ "rolling_swipe", "paging_swipe", "filemanager_swipe",
        "readermenu_swipe", "readerconfigmenu_swipe" }, edgeGestureIds(""))
    ui:registerTouchZones({
        {
            id = prefix .. "pan",
            ges = "pan",
            screen_zone = everywhere,
            overrides = pan_overrides,
            handler = onPan,
        },
        {
            id = prefix .. "pan_release",
            ges = "pan_release",
            screen_zone = everywhere,
            overrides = release_overrides,
            handler = onRelease,
        },
        {
            id = prefix .. "two_finger_pan_release",
            ges = "two_finger_pan_release",
            screen_zone = everywhere,
            handler = onRelease,
        },
        {
            id = prefix .. "swipe",
            ges = "swipe",
            screen_zone = everywhere,
            overrides = swipe_overrides,
            handler = onSwipe,
        },
        {
            id = prefix .. "multiswipe",
            ges = "multiswipe",
            screen_zone = everywhere,
            overrides = { "multiswipe" },
            handler = onSwipe,
        },
    })
end

-- ── The file chooser's pans ─────────────────────────────────────────────────
-- The file chooser is a Menu, and Menu:onPan consumes every pan (it returns
-- true even when it does nothing) long before the file manager's own zones see
-- it. Offering the pan here first is what makes the light follow the finger in
-- the file manager as well; every other menu keeps its normal behaviour.

local function patch_file_chooser_pans()
    local inherited = Menu.onPan
    function Menu:onPan(arg, ges_ev)
        if self.name == "filemanager" and not UIManager._input_gestures_disabled then
            if onPan(ges_ev) then return true end
        end
        return inherited(self, arg, ges_ev)
    end
end

-- ── Entry points ────────────────────────────────────────────────────────────
-- Patches run before any UI exists, so the zones are installed as each UI is
-- created. Both hooks call the original first: the UI has to be built before
-- its touch zones can be registered.

local function hook_reader()
    local ReaderUI = require("apps/reader/readerui")
    local init = ReaderUI.init
    function ReaderUI:init()
        init(self)
        local ok, err = pcall(installZones, self, true)
        if not ok then
            logger.warn("edgelight: reader zones not installed:", err)
        end
    end
end

local function hook_file_manager()
    -- Requiring the file manager here makes it load at startup even when the
    -- reader is opened directly; there is no way to wrap FileManager.init
    -- without having the class, short of hooking the module loader itself.
    local FileManager = require("apps/filemanager/filemanager")
    local init = FileManager.init
    function FileManager:init()
        init(self)
        local ok, err = pcall(installZones, self, false)
        if not ok then
            logger.warn("edgelight: file manager zones not installed:", err)
        end
    end
end

-- The plugin got onSuspend from the widget tree; a patch has to hook the
-- broadcast that carries it. Without this a slide orphaned by a suspend would
-- only be wound up by the give-up timer.
local function hook_suspend()
    local broadcast = UIManager.broadcastEvent
    function UIManager:broadcastEvent(event)
        if event and event.handler == "onSuspend" then
            pcall(abandon)
        end
        return broadcast(self, event)
    end
end

local ok, err = pcall(readZones)
if not ok then
    logger.warn("edgelight: could not read the menu strips:", err)
end

hook_reader()
hook_file_manager()
patchMenu()
patch_file_chooser_pans()
hook_suspend()
