-- v1.0 kindle-koreader-master/patches/2-eink-shenanigans.lua:
--   Two independent e-ink tweaks for the PW11. No menu entries, no settings,
--   no extra files, no logging.
--
--   1. Reader close: replace the full-screen GC16 flash with "ui".
--      Stock KOReader asks for "full" here:
--          ReaderUI:onClose() -> UIManager:close(self.dialog, full_refresh ~= false and "full")
--      On the PW11 the flash costs ~890 ms end-to-end, "ui" takes ~550 ms
--      (development/references/coverbrowser-performance.md). Cost: the file
--      manager page is painted over the previous reader page, so ghosting
--      accumulates until the next full refresh.
--      Change READER_CLOSE_REFRESH to "full" to restore the stock behaviour.
--
--   2. Virtual keyboard key feedback. The stock code draws a thin inner border
--      and refreshes the key with "a2", but waits only 1 ms before painting the
--      key back; on lab126 MTK the EPDC often optimizes such a highlight out
--      (c.f. ffi/framebuffer_mxcfb.lua:471-477, where a ~175 ms yield is
--      mentioned). The default "wait" mode waits for the a2 update to complete
--      before restoring the key.
--
--      Available KEYBOARD_FLASH_MODE values (edit the constant below):
--        "off"        - no feedback (callback only)
--        "stock"      - stock look: thin border, 1 ms wait
--        "wait"       - thin border, wait for the a2 update (default)
--        "sleep175"   - thin border, fixed 175 ms pause
--        "thick_wait" - thick inner border, wait for a2
--        "thick175"   - thick inner border, 175 ms pause
--        "full_wait"  - invert the whole key, wait for a2, restore with a2
--        "full175"    - invert the whole key, 175 ms pause, restore with a2
--        "full_ui"    - invert the whole key, wait for a2, restore with "ui"
--
--      Only plain taps are covered: shift/symbol/layout keys and the key
--      popup keep the stock behaviour; onHold/onSwipe are untouched.
--      The "Flash keyboard" setting is ignored: use "off" above to disable it.
local READER_CLOSE_REFRESH = "ui"
local KEYBOARD_FLASH_MODE = "wait"

local Device = require("device")
local ReaderUI = require("apps/reader/readerui")
local Screen = Device.screen
local Size = require("ui/size")
local UIManager = require("ui/uimanager")
local VirtualKeyboard = require("ui/widget/virtualkeyboard")
local userpatch = require("userpatch")

-- 1. Reader close: "full" -> READER_CLOSE_REFRESH (only for ReaderUI itself).
if not UIManager._eink_shenanigans_close then
    UIManager._eink_shenanigans_close = true
    local orig_close = UIManager.close
    function UIManager:close(widget, refreshtype, ...)
        if refreshtype == "full" and widget ~= nil and widget == ReaderUI.instance then
            refreshtype = READER_CLOSE_REFRESH
        end
        return orig_close(self, widget, refreshtype, ...)
    end
end

-- 2. Virtual keyboard key feedback.
local VirtualKey = userpatch.getUpValue(VirtualKeyboard.addKeys, "VirtualKey")
if VirtualKey and not VirtualKey._eink_shenanigans then
    VirtualKey._eink_shenanigans = true

    local function repaint_key(key, refresh_type)
        UIManager:widgetRepaint(key[1], key[1].dimen.x, key[1].dimen.y)
        UIManager:setDirty(nil, refresh_type, key[1].dimen)
    end

    local function apply_visual(key, on)
        if KEYBOARD_FLASH_MODE == "full_wait"
                or KEYBOARD_FLASH_MODE == "full175"
                or KEYBOARD_FLASH_MODE == "full_ui" then
            key[1].invert = on
        elseif KEYBOARD_FLASH_MODE == "thick_wait" or KEYBOARD_FLASH_MODE == "thick175" then
            key[1].inner_bordersize = on and Size.line.focus_indicator or 0
        else
            key[1].inner_bordersize = on and key.focused_bordersize or 0
        end
    end

    local function wait_for_highlight()
        if KEYBOARD_FLASH_MODE == "stock" then
            UIManager:yieldToEPDC()
        elseif KEYBOARD_FLASH_MODE == "sleep175"
                or KEYBOARD_FLASH_MODE == "thick175"
                or KEYBOARD_FLASH_MODE == "full175" then
            UIManager:yieldToEPDC(175000)
        else
            Screen:refreshWaitForLast()
        end
    end

    local orig_on_tap_select = VirtualKey.onTapSelect
    function VirtualKey:onTapSelect(skip_flash)
        if skip_flash or self.skiptap then
            return orig_on_tap_select(self, skip_flash)
        end

        Device:performHapticFeedback("KEYBOARD_TAP")
        self.keyboard.ignore_first_hold_release = false

        if KEYBOARD_FLASH_MODE == "off" then
            if self.callback then self.callback() end
            return true
        end

        apply_visual(self, true)
        repaint_key(self, "a2")
        UIManager:forceRePaint()
        wait_for_highlight()

        apply_visual(self, false)
        repaint_key(self, KEYBOARD_FLASH_MODE == "full_ui" and "ui" or "a2")
        if self.callback then self.callback() end
        UIManager:forceRePaint()
        return true
    end
end
