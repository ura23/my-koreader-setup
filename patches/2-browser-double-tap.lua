-- KOReader userpatch to require double-tap to open books in file browser
-- Prevents accidental book opening with a single tap
-- Configurable double-tap timeout in settings menu
-- Supports: FileManager, CoverBrowser plugin, and Project Title plugin

local FileManager = require("apps/filemanager/filemanager")
local time = require("ui/time")

local config = {
    require_double_tap = true,
    timeout_ms = 500,  -- milliseconds
}

local function handleDoubleTapFileSelect(file_manager, item, orig_onFileSelect_func)
    -- If double-tap is disabled, use original behavior
    if not config.require_double_tap then
        return orig_onFileSelect_func(item)
    end

    -- If in selection mode, use original behavior (toggle selection)
    if file_manager.selected_files then
        return orig_onFileSelect_func(item)
    end

    -- Only apply double-tap to files, not folders
    -- Check both is_file (standard) and entry.file (history items)
    local is_file = item.is_file or (item.file and not item.is_go_up)
    if not is_file then
        return orig_onFileSelect_func(item)
    end

    local current_time = time.now()
    local timeout_fts = time.ms(config.timeout_ms)

    local time_since_last_tap_fts
    if file_manager.last_tap_time then
        time_since_last_tap_fts = current_time - file_manager.last_tap_time
    else
        time_since_last_tap_fts = timeout_fts * 2  -- Force first tap
    end

    -- Use item.path or item.file for the file path
    local item_path = item.path or item.file

    if file_manager.last_tap_file == item_path and time_since_last_tap_fts < timeout_fts then
        file_manager:openFile(item_path)
        file_manager.last_tap_file = nil
        file_manager.last_tap_time = nil
    else
        file_manager.last_tap_file = item_path
        file_manager.last_tap_time = current_time
    end

    return true
end

-- Patch file_chooser.onFileSelect on a FileManager instance
local function patchFileChooserOnFileSelect(file_manager)
    local file_chooser = file_manager.file_chooser
    if not file_chooser then
        return
    end

    -- Skip if already patched by us
    if file_chooser._double_tap_patched then
        return
    end

    -- Save original function
    if not file_chooser._orig_onFileSelect then
        file_chooser._orig_onFileSelect = file_chooser.onFileSelect
    end

    -- Apply double-tap wrapper
    function file_chooser:onFileSelect(item)
        local orig_func = file_chooser._orig_onFileSelect
        return handleDoubleTapFileSelect(file_manager, item, function(itm)
            return orig_func(self, itm)
        end)
    end

    file_chooser._double_tap_patched = true
end

local orig_FileManager_setupLayout = FileManager.setupLayout

function FileManager:setupLayout()
    orig_FileManager_setupLayout(self)
    patchFileChooserOnFileSelect(self)
end

local function patchCoverBrowser()
    local ok, MosaicMenu = pcall(require, "mosaicmenu")
    if not ok or not MosaicMenu then
        return
    end

    -- Only patch if MosaicMenu has onFileSelect (CoverBrowser plugin)
    -- Project Title's MosaicMenu doesn't have onFileSelect - it uses onTapSelect
    if not MosaicMenu.onFileSelect then
        return
    end

    if not MosaicMenu._orig_onFileSelect then
        MosaicMenu._orig_onFileSelect = MosaicMenu.onFileSelect
    end

    function MosaicMenu:onFileSelect(item)
        local file_manager = self.ui
        local orig_func = MosaicMenu._orig_onFileSelect
        return handleDoubleTapFileSelect(file_manager, item, function(itm)
            return orig_func(self, itm)
        end)
    end
end

patchCoverBrowser()

local orig_FileManager_init = FileManager.init

function FileManager:init()
    orig_FileManager_init(self)

    -- Re-patch CoverBrowser's MosaicMenu (if present)
    patchCoverBrowser()

    -- Re-patch file_chooser.onFileSelect
    -- This is needed because plugins like Project Title may have replaced
    -- FileManager.setupLayout after our patch loaded, defining their own onFileSelect
    patchFileChooserOnFileSelect(self)
end


