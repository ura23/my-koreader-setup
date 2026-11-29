-- v1.3: Switch the third state to md-wifi_strength_outline (U+F092F): a hollow "signal wedge"
--       that reads as clearly different from both the solid wifi and the slashed wifi-off.
-- v1.2: Draw the third state with md-wifi_cancel (U+F16BC), shipped as a ~1.2 KB subset font
--       (fonts/wifi-status-icons.ttf) registered as a UI fallback; letter mode shows "W: ×".
-- v1.1: Show the third state as the always-available wifi glyph plus "!", and cover the letter
--       (text) mode too; drop the md-wifi_alert glyph and the extra font fallback it needed.
-- v1.0: Add a third Wi-Fi state to the reader footer (on, but not connected to a network).
--
-- Reader footer Wi-Fi item:
--   off                -> unchanged (wifi-off glyph / "W: Off")
--   on and connected   -> unchanged (wifi glyph / "W: On")
--   on, but no network -> md-wifi_strength_outline glyph / "W: ×"
--
-- "Connected" is NetworkMgr:isConnected(), which on Kindle is ifHasAnAddress
-- (interface operationally up + assigned an IP).

local WIFI_ICON_FONT = "wifi-status-icons.ttf"
local WIFI_NOT_CONNECTED_ICON = "\u{F092F}" -- md-wifi_strength_outline, only in our tiny subset font
local WIFI_NOT_CONNECTED_FALLBACK = "\u{ECA8}!" -- plain wifi + "!" when the subset font is missing
local LETTER_MARKER = "×"

-- Register the subset font as a UI fallback, otherwise U+F092F has no glyph and renders as tofu.
-- Must happen before any font face is built, i.e. at patch load (priority 2).
local function registerIconFont()
    local ok_font, Font = pcall(require, "ui/font")
    if not ok_font or type(Font) ~= "table" or type(Font.fallbacks) ~= "table" then
        return false
    end
    for _, name in ipairs(Font.fallbacks) do
        if name == WIFI_ICON_FONT then
            return true
        end
    end
    local ok_paths, FontList = pcall(require, "fontlist")
    local ok_util, util = pcall(require, "util")
    if not ok_paths or not ok_util then
        return false
    end
    if not util.pathExists(FontList.fontdir .. "/" .. WIFI_ICON_FONT) then
        return false
    end
    table.insert(Font.fallbacks, WIFI_ICON_FONT)
    return true
end

local HAS_ICON_FONT = registerIconFont()

-- Required lazily: pulling in ui/network/manager at patch load would init the network stack
-- (and maybe restore Wi-Fi) earlier than the reader would.
local NetworkMgr
local function getNetworkMgr()
    if not NetworkMgr then
        local ok, mgr = pcall(require, "ui/network/manager")
        if ok then
            NetworkMgr = mgr
        end
    end
    return NetworkMgr
end

-- The letter prefix ("W:") lives in a module-local table; reach it through the generator's
-- upvalues instead of hardcoding it, so a translated prefix keeps working.
local function getLetterPrefix(generator)
    local ok, prefix = pcall(function()
        for i = 1, 20 do
            local name, value = debug.getupvalue(generator, i)
            if not name then
                break
            end
            if type(value) == "table" and value.letters and value.letters.wifi_status then
                return value.letters.wifi_status
            end
        end
    end)
    if ok and type(prefix) == "string" and prefix ~= "" then
        return prefix
    end
    return "W:"
end

local function patchReaderFooter(ReaderFooter)
    local map = ReaderFooter and ReaderFooter.textGeneratorMap
    if type(map) ~= "table" then
        return false
    end
    local orig = map.wifi_status
    if type(orig) ~= "function" then
        return false
    end
    local letter_prefix = getLetterPrefix(orig)

    map.wifi_status = function(footer)
        local mgr = getNetworkMgr()
        if mgr then
            local ok_on, wifi_on = pcall(mgr.isWifiOn, mgr)
            if ok_on and wifi_on then
                local ok_conn, connected = pcall(mgr.isConnected, mgr)
                if ok_conn and not connected then
                    local symbol_type = footer.settings.item_prefix
                    if symbol_type == "icons" or symbol_type == "compact_items" then
                        return HAS_ICON_FONT and WIFI_NOT_CONNECTED_ICON or WIFI_NOT_CONNECTED_FALLBACK
                    end
                    return letter_prefix .. " " .. LETTER_MARKER
                end
            end
        end
        -- Off or connected: whatever the stock generator renders, untouched.
        return orig(footer)
    end
    return true
end

-- Hook the module: patch it right away when it is already loaded, otherwise wait for its
-- first require (the reader footer is only needed once a book is opened).
local function install()
    local module_name = "apps/reader/modules/readerfooter"
    if package.loaded[module_name] then
        pcall(patchReaderFooter, package.loaded[module_name])
        return
    end
    local original_preload = package.preload[module_name]
    package.preload[module_name] = function()
        -- Restore the original loader before requiring, so the real module loads normally.
        package.preload[module_name] = original_preload
        local ReaderFooter = require(module_name)
        pcall(patchReaderFooter, ReaderFooter)
        return ReaderFooter
    end
end

install()
