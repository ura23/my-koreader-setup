-- patches/2-open-cover-effect.lua
-- v1.3 (2026-11-01): ефект лишився тільки в мозаїці: хук ListMenu прибрано,
--   тож класичний список і List-режим coverbrowser відкривають книжку без нього.
-- v1.2 (2026-09-28): виправлено одиниці TTL — time.now() повертає fts
--   (мкс, 1 с = 1e6), тому порівняння робимо через time.since() <= time.s(TAP_TTL);
--   раніше `(time.now()-pending.time) <= 1.0` ніколи не справджувалось і ефект не грав.
-- v1.1 (2026-09-28): вирівняно під кастомний форк plugins/coverbrowser.koplugin —
--   у List-режимі форк обгортає вміст у VerticalGroup (listmenu.lua:725),
--   тому ціль обкладинки тепер self[1][1][2][1][1], а не upstream-шлях
--   self[1][1][1][1]; шлях файлу беремо як entry.file or entry.path
--   (History/Collections використовують .file, FileChooser — .path).
-- v1.0 (2026-09-28): захист від застосування застарілого rect —
--   зберігаємо rect разом зі шляхом файлу та часом тапу і застосовуємо
--   ефект лише для того ж файлу протягом TAP_TTL; rect пишемо тільки для
--   файлів (не тек); видалено мертвий хук Menu:init (self.item_class
--   більше не існує в поточному menu.lua).
-- Standalone "cover-opening" visual effect when launching a book.
-- Flexes the tapped cover ~5% toward its left edge (the spine), revealing
-- page-white on the right — as if the front cover is swinging open.
-- Works only in CoverBrowser Mosaic mode.
-- No dependency on bookshelf.koplugin.

local Blitbuffer    = require("ffi/blitbuffer")
local Device        = require("device")
local Screen        = Device.screen
local ReaderUI      = require("apps/reader/readerui")
local ReaderRolling = require("apps/reader/modules/readerrolling")
local time          = require("ui/time")
local logger        = require("logger")

local initial_delay = 60 -- затримка появи індикатора завантаження книги (у секундах)

-- G_reader_settings is a global already available at priority-2 patch load time.

-- Pending tap info: { rect = <Geom>, path = <opened file>, time = <fts time> }.
-- Consumed once by the showReader hook.
local G_last_tapped = nil

-- A tapped cover rect is only trustworthy for a very short time: a real
-- tap -> showReader chain happens synchronously (within milliseconds).
-- Anything older belongs to an unrelated action and must not be drawn.
-- NB: time.* values are fts (µs), so durations must be built with time.s().
local TAP_TTL = 1.0 -- seconds

-- Remember the rect of a just-tapped *file* cover (directories are ignored,
-- so navigating into a folder can never leave a stale rect behind).
local function rememberTappedCover(rect, path)
    if path and rect and rect.x and rect.w and rect.w > 8 then
        G_last_tapped = { rect = rect, path = path, time = time.now() }
    end
end

local DEBUG_MIN_DISPLAY_SEC = 0

-- Налаштування ефекту відкриття обкладинки
local SQUEEZE   = 0.95 -- наскільки стискається обкладинка (0..1)
local LIFT      = 0.06 -- максимальний підйом краю вгору/вниз (частка висоти)
local BAND_PX   = 4    -- приблизна ширина смуги в px (менше = гладший край)
local MAX_BANDS = 48   -- верхня межа кількості смуг

local corner_masks_cache = {}
local function getCornerMask(radius, hair)
    local key = radius .. "_" .. hair
    if corner_masks_cache[key] then return corner_masks_cache[key] end
    local pts = {}
    local r_outer = radius
    local r_inner = radius - hair
    for j = 0, radius - 1 do
        for c = 0, radius - 1 do
            local dx = radius - c - 0.5
            local dy = radius - j - 0.5
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist >= r_inner and dist <= r_outer then
                pts[#pts + 1] = { c = c, j = j }
            end
        end
    end
    corner_masks_cache[key] = pts
    return pts
end

---------------------------------------------------------------------------
-- flexCoverOpen(rect) — framebuffer-level cover-opening flex effect.
-- Captures the right 95% of the card, squeezes it ~5% narrower toward the
-- left (the spine axis), and paints a hairline-framed page-white strip
-- where the cover pulled away. Bands grow taller toward the free edge
-- (trapezoid lift), so the cover reads as lifting out of the screen.
-- Night mode inverts colours so the logical page/ink stay correct.
-- Returns true on success.
---------------------------------------------------------------------------
local function flexCoverOpen(rect)
    if not (rect and rect.x and rect.w and rect.w > 8 and rect.h > 8) then return end
    local bb = Screen.bb
    if not bb then return end

    local night      = G_reader_settings:isTrue("night_mode")
    local page_color = night and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE
    local ink_color  = night and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK

    local ax = rect.x + math.floor(rect.w * 0.05)
    local rw = rect.x + rect.w - ax
    local rh = rect.h
    if rw < 12 then return end

    local new_w    = math.floor(rw * SQUEEZE)
    local lift_pad = math.ceil(rh * LIFT / 2) + 2

    local scr_w = (bb.getWidth  and bb:getWidth())  or Screen:getWidth()
    local scr_h = (bb.getHeight and bb:getHeight()) or Screen:getHeight()

    local ok = pcall(function()
        local src_bb = Blitbuffer.new(rw, rh, bb:getType())
        src_bb:blitFrom(bb, 0, 0, ax, rect.y, rw, rh)

        -- Page-white strip where the cover face pulled away.
        -- Drawn before the cover so the cover cleanly overlaps its left edge.
        local strip_x = ax + new_w
        local strip_w = rect.x + rect.w - strip_x
        if strip_w > 0 then
            -- Base erase and fill
            bb:paintRect(strip_x, rect.y, strip_w, rh, page_color)
            
            local hair = math.floor(math.max(1, Screen:scaleBySize(1)))
            local radius = math.floor(Screen:scaleBySize(8))
            if radius > strip_w then radius = strip_w end
            if radius > math.floor(rh / 2) then radius = math.floor(rh / 2) end
            
            if radius >= 2 and strip_w > hair * 2 then
                -- Draw straight borders, leaving right corners empty
                bb:paintRect(strip_x, rect.y, strip_w - radius, hair, ink_color) -- top
                bb:paintRect(strip_x, rect.y + rh - hair, strip_w - radius, hair, ink_color) -- bottom
                bb:paintRect(rect.x + rect.w - hair, rect.y + radius, hair, rh - 2 * radius, ink_color) -- right
                
                -- Draw right corners using the algorithm from 2-rounded-corners-extended.lua
                local tx, ty, tw, th = strip_x, rect.y, strip_w, rh
                local pts = getCornerMask(radius, hair)
                for i = 1, #pts do
                    local c = pts[i].c
                    local j = pts[i].j
                    -- top-right
                    bb:paintRect(tx + tw - 1 - c, ty + j, 1, 1, ink_color)
                    -- bottom-right
                    bb:paintRect(tx + tw - 1 - c, ty + th - 1 - j, 1, 1, ink_color)
                end
            else
                bb:paintRect(strip_x, rect.y, strip_w, hair, ink_color)
                bb:paintRect(strip_x, rect.y + rh - hair, strip_w, hair, ink_color)
                bb:paintRect(rect.x + rect.w - hair, rect.y, hair, rh, ink_color)
            end
        end

        -- Banded trapezoid: bands grow taller toward the free edge (up to
        -- +LIFT of the height, split above/below), so the cover face reads
        -- as lifting OUT of the screen.
        local n_bands = math.max(12, math.min(MAX_BANDS, math.floor(new_w / BAND_PX)))
        local prev_sx, prev_dx = 0, 0
        for k = 1, n_bands do
            local sx = math.floor(rw * k / n_bands)
            local dx = math.floor(new_w * k / n_bands)
            local bw_src = sx - prev_sx
            local bw_dst = dx - prev_dx
            if bw_src > 0 and bw_dst > 0 then
                local grow = LIFT * ((k - 0.5) / n_bands)
                local bh   = rh + math.floor(rh * grow)
                local band = Blitbuffer.new(bw_src, rh, bb:getType())
                band:blitFrom(src_bb, 0, 0, prev_sx, 0, bw_src, rh)
                local scaled = band:scale(bw_dst, bh)

                -- Clamp the dest vertically into the framebuffer to avoid
                -- out-of-bounds blits that segfault the C blitter.
                local dx2 = ax + prev_dx
                local dy2 = rect.y - math.floor((bh - rh) / 2)
                local sy2, hh2 = 0, bh
                if dy2 < 0 then sy2 = -dy2; hh2 = hh2 + dy2; dy2 = 0 end
                if dy2 + hh2 > scr_h then hh2 = scr_h - dy2 end
                local ww2 = bw_dst
                if dx2 + ww2 > scr_w then ww2 = scr_w - dx2 end
                if hh2 > 0 and ww2 > 0 and dx2 >= 0 then
                    bb:blitFrom(scaled, dx2, dy2, 0, sy2, ww2, hh2)
                end
                band:free()
                scaled:free()
            end
            prev_sx, prev_dx = sx, dx
        end

        src_bb:free()
    end)

    if not ok then
        logger.dbg("[open-cover-effect] flex failed; skipping")
        return
    end

    pcall(function()
        Screen:refreshUI(ax, rect.y - lift_pad, rw, rh + 2 * lift_pad)
    end)

    if DEBUG_MIN_DISPLAY_SEC > 0 then
        pcall(function()
            local ffi_util = require("ffi/util")
            if ffi_util and ffi_util.sleep then
                ffi_util.sleep(DEBUG_MIN_DISPLAY_SEC)
            end
        end)
    end

    return true
end

---------------------------------------------------------------------------
-- Hook: CoverBrowser plugin (Mosaic mode only)
-- MosaicMenuItem has its own onTapSelect that bypasses the standard MenuItem.
-- We use userpatch.registerPatchPluginFunc so our hook lands even when the
-- plugin loads after this patch.
---------------------------------------------------------------------------
local function patchCoverBrowserForEffect(plugin)
    pcall(function()
        local userpatch = require("userpatch")
        local MosaicMenu = require("mosaicmenu")
        local MosaicMenuItem = userpatch.getUpValue(
            MosaicMenu._updateItemsBuildUI, "MosaicMenuItem")
        if MosaicMenuItem and not MosaicMenuItem._open_cover_effect_patched then
            MosaicMenuItem._open_cover_effect_patched = true
            local orig_tap = MosaicMenuItem.onTapSelect
            function MosaicMenuItem:onTapSelect(arg)
                -- Only a *file* cover should arm the effect: tapping a
                -- directory must not leave a stale rect for a later open.
                if self.entry and (self.entry.is_file or self.entry.file) then
                    -- self[1][1][1] is the cover FrameContainer with exact
                    -- screen coordinates (after paintTo has run).
                    local target = self[1] and self[1][1] and self[1][1][1]
                    local d = target and target.dimen
                    local path = self.entry.file or self.entry.path
                    if target and target.bordersize and d and d.x and d.w and d.w > 8 then
                        rememberTappedCover(d, path)
                    elseif self.dimen then
                        rememberTappedCover(self.dimen, path)
                    end
                end
                return orig_tap(self, arg)
            end
        end
    end)
end

pcall(function()
    local userpatch = require("userpatch")
    userpatch.registerPatchPluginFunc("coverbrowser", patchCoverBrowserForEffect)
end)

---------------------------------------------------------------------------
-- Hook: ReaderUI:showReader — play the flex effect and go seamless.
-- The pending rect is only used when it belongs to the very same file and
-- the tap happened just now; otherwise it is discarded (and never drawn).
---------------------------------------------------------------------------
local orig_showReader = ReaderUI.showReader
function ReaderUI:showReader(file, provider, seamless, is_provider_forced, after_open_callback)
    local pending = G_last_tapped
    G_last_tapped = nil
    if pending and pending.rect
        and (not file or pending.path == file)
        and pending.time and time.since(pending.time) <= time.s(TAP_TTL) then
        local success = flexCoverOpen(pending.rect)
        if success then
            seamless = true
        end
    end
    return orig_showReader(self, file, provider, seamless, is_provider_forced, after_open_callback)
end

---------------------------------------------------------------------------
-- Hook: ReaderRolling:showEngineProgress — налаштування затримки (initial_delay)
---------------------------------------------------------------------------
local orig_showEngineProgress = ReaderRolling.showEngineProgress
function ReaderRolling:showEngineProgress(percent)
    if G_reader_settings and G_reader_settings:isFalse("cre_show_progress") then
        return
    end
    if percent and not self.engine_progress_update_not_before then
        self.engine_progress_update_not_before = time.now() + time.s(initial_delay)
        return
    end
    return orig_showEngineProgress(self, percent)
end

