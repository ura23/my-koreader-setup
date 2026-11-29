-- v1.2: Removed the separate series line from the dialog: filenames already
--       contain the series name and number.
-- v1.1: Rebuilt the random book picker: uniform per-series weighting, recursive
--       scan, cache invalidation, stock-picker fallback, scan indicator and
--       series/folder info in the confirmation dialog.
-- v1.0: Initial version.

local BD = require("ui/bidi")
local DocumentRegistry = require("document/documentregistry")
local DocSettings = require("docsettings")
local InfoMessage = require("ui/widget/infomessage")
local MultiConfirmBox = require("ui/widget/multiconfirmbox")
local UIManager = require("ui/uimanager")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")

local FileChooser = require("ui/widget/filechooser")
local FileManager = require("apps/filemanager/filemanager")

local T = ffiUtil.template

-- Seed once per launch; the stock picker reseeds on every call.
math.randomseed(os.time())

local old_openRandomFile = FileManager.openRandomFile

-- ── Localization (en/uk) ─────────────────────────────────────────────────────
local function is_uk_language()
    local lang = G_reader_settings and G_reader_settings:readSetting("language")
    return type(lang) == "string" and lang:sub(1, 2) == "uk"
end

local function tr(en, uk)
    return is_uk_language() and (uk or en) or en
end

--- Return the part of the file's parent folder relative to the scanned root.
-- nil when the file sits directly in the root folder.
local function relativeDir(base_dir, file)
    local parent = file:match("^(.*)/[^/]+$")
    if not parent then return nil end
    local base = base_dir:gsub("/+$", "")
    if parent == base then return nil end
    if base ~= "" and parent:sub(1, #base + 1) == base .. "/" then
        return parent:sub(#base + 2)
    end
    return parent
end

-- ── Scanning ────────────────────────────────────────────────────────────────
local function scanFiles(dir, unopened_only)
    local files = {}
    util.findFiles(dir, function(file)
        if not DocumentRegistry:hasProvider(file) then return end
        -- Check the sidecar directly: BookList caches "been_opened" for the
        -- whole session and would keep reporting a book opened just now as new.
        if unopened_only and DocSettings:hasSidecarFile(file) then return end
        files[#files + 1] = file
    end, true) -- always recursive
    return files
end

--- Collect series metadata from CoverBrowser (DB only, no extraction).
-- Returns file_series and series_first (the lowest index per series).
local function collectSeries(self, files)
    local file_series, series_first = {}, {}
    local get_doc_props = self.coverbrowser and self.coverbrowser.getDocProps
    if type(get_doc_props) ~= "function" then
        return file_series, series_first
    end

    local failed = 0
    for _, file in ipairs(files) do
        local ok, props = pcall(get_doc_props, file)
        if not ok then
            failed = failed + 1
        elseif props and type(props.series) == "string" and props.series ~= "" then
            local index = tonumber(props.series_index)
            if index then
                file_series[file] = props.series
                local first = series_first[props.series]
                if not first or index < first.index then
                    series_first[props.series] = { file = file, index = index }
                end
            end
        end
    end
    if failed > 0 then
        logger.warn("random-series: getDocProps failed for", failed, "file(s)")
    end
    return file_series, series_first
end

--- One pick entry per series (its first book) plus every standalone book.
local function collectEntries(files, file_series, series_first)
    local entries, seen_series = {}, {}
    for _, file in ipairs(files) do
        local series = file_series[file]
        if series then
            if not seen_series[series] then
                seen_series[series] = true
                entries[#entries + 1] = series_first[series].file
            end
        else
            entries[#entries + 1] = file
        end
    end
    return entries
end

local function collectCacheData(self, dir, unopened_only)
    local files = scanFiles(dir, unopened_only)
    local file_series, series_first = collectSeries(self, files)
    local entries = collectEntries(files, file_series, series_first)
    return files, file_series, entries
end

local function buildCache(self, dir, unopened_only)
    local info = InfoMessage:new{
        text = tr("Scanning books…", "Сканування книжок…"),
    }
    UIManager:show(info)
    UIManager:forceRePaint()

    local ok, files, file_series, entries =
        pcall(collectCacheData, self, dir, unopened_only)

    UIManager:close(info)

    if not ok then
        logger.warn("random-series: scan failed:", files)
        return nil
    end

    local cache = {
        dir = dir,
        unopened_only = unopened_only,
        dir_mtime = lfs.attributes(dir, "modification"),
        files = files,
        file_series = file_series,
        entries = entries,
    }
    self._random_file_cache = cache
    logger.info("random-series: cached", #files, "file(s),", #entries, "entry(ies) in", dir)
    return cache
end

-- ── Picking ─────────────────────────────────────────────────────────────────
--- Pick an entry, avoiding the previous file and, when possible, its series.
local function pickEntry(cache, last_file)
    local entries = cache.entries
    local count = #entries
    if count == 0 then return nil end
    if count == 1 then return entries[1] end

    local last_series = last_file and cache.file_series[last_file]
    local other_files, other_series = {}, {}
    for i = 1, count do
        local file = entries[i]
        if file ~= last_file then
            other_files[#other_files + 1] = file
            if not last_series or cache.file_series[file] ~= last_series then
                other_series[#other_series + 1] = file
            end
        end
    end

    local pool = other_series
    if #pool == 0 then pool = other_files end
    if #pool == 0 then pool = entries end
    return pool[math.random(#pool)]
end

local function buildDialogText(cache, file)
    local lines = {
        T(_("Do you want to open %1?"), BD.filename(ffiUtil.basename(file))),
    }

    local rel_dir = relativeDir(cache.dir, file)
    if rel_dir then
        lines[#lines + 1] = BD.dirpath(rel_dir)
    end

    return table.concat(lines, "\n")
end

-- ── Cache invalidation ──────────────────────────────────────────────────────
-- Any path refresh (navigation, copy/paste/delete, metadata refresh) may change
-- the listing, including files in subfolders when scanning recursively.
local old_refreshPath = FileChooser.refreshPath
if old_refreshPath then
    function FileChooser:refreshPath(...)
        local result = old_refreshPath(self, ...)
        if self.ui then
            self.ui._random_file_cache = nil
        end
        return result
    end
end

-- ── Entry point ─────────────────────────────────────────────────────────────
function FileManager:openRandomFile(dir, unopened_only)
    dir = dir or (self.file_chooser and self.file_chooser.path)
    if type(dir) ~= "string" then
        logger.warn("random-series: no directory to scan, using stock picker")
        return old_openRandomFile(self, dir, unopened_only)
    end

    local cache = self._random_file_cache
    local dir_mtime = lfs.attributes(dir, "modification")
    if not cache or cache.dir ~= dir or cache.unopened_only ~= unopened_only
            or cache.dir_mtime ~= dir_mtime then
        local built_ok, built = pcall(buildCache, self, dir, unopened_only)
        if not built_ok or not built then
            logger.warn("random-series: cache build failed, using stock picker", built)
            return old_openRandomFile(self, dir, unopened_only)
        end
        cache = built
    end

    local random_file = pickEntry(cache, self.last_random_file)

    -- The list may predate books opened in this session: rebuild once so that
    -- "unopened only" never offers a book that already has a sidecar.
    if random_file and unopened_only and DocSettings:hasSidecarFile(random_file) then
        cache = buildCache(self, dir, unopened_only) or cache
        random_file = pickEntry(cache, self.last_random_file)
    end

    if not random_file then
        UIManager:show(InfoMessage:new{
            text = unopened_only
                and tr("No unopened books found", "Нечитаних книжок не знайдено")
                or _("File not found"),
        })
        return
    end

    self.last_random_file = random_file
    local dialog_text = buildDialogText(cache, random_file)

    UIManager:show(MultiConfirmBox:new{
        text = dialog_text,
        choice1_text = _("Open"),
        choice1_callback = function()
            if not lfs.attributes(random_file) then
                logger.warn("random-series: file vanished:", random_file)
                self._random_file_cache = nil
                UIManager:show(InfoMessage:new{
                    text = _("File not found"),
                })
                return
            end
            local ReaderUI = require("apps/reader/readerui")
            ReaderUI:showReader(random_file)
        end,
        -- @translators Another file. This is a button on the open random file dialog.
        choice2_text = _("Another"),
        choice2_callback = function()
            self:openRandomFile(dir, unopened_only)
        end,
    })
end
