-- v1.7 coverbrowser.koplugin/browsercache.lua:
--   * a deletion invalidates the deleted folder's cached first book: the folder
--     tile validates it against the folder mtime from the *parent's* cached
--     listing, which does not change when only a child folder's content does.
--     The RAM listing of the parent is patched in place, so the tile rescans
--     that one folder once instead of painting the deleted book's cover until
--     "Refresh content". Deleting any other file of the folder (not the cached
--     first book) now costs one dict lookup and nothing else.
-- v1.6 coverbrowser.koplugin/browsercache.lua:
--   * folders outside the user's home library (home_dir) are excluded from both
--     listing caches and from the folder-count cache: going above home means
--     system trees (koreader, system, ...) that would fill the caches with
--     entries nobody browses and would be rescanned on every visit. Their tiles
--     show no count (the folder badge would require listing each of them).
-- v1.5 coverbrowser.koplugin/browsercache.lua:
--   * folder badges are recounted without a stat or a rescan: when a folder is
--     listed, its file/folder counts are taken from the table that was just
--     built, written to dir_count, and the cached parent page is patched in
--     place, so going back up shows the new number (the count used to stay
--     frozen until the parent directory's own mtime changed).
--   * an explicit refresh (FileManager:onRefresh / "Refresh content") now
--     bypasses both listing caches for the current folder, so the counts and
--     the persisted listing are re-read from disk.
--   * the RAM item-table key and the dir_count key now carry the listing
--     variant (hidden/unsupported/flat view/status filter): all of them change
--     what a folder lists, and stale tables/counts were reused after a toggle.
--   * counts are not recorded from a filtered or flat listing (its item table
--     is not the folder's plain content).
-- v1.4 coverbrowser.koplugin/browsercache.lua:
--   * the RAM item-table LRU holds 8 folders instead of 4: coming back to a
--     folder after a couple of jumps is a pure RAM hit then, instead of a
--     SQLite read plus a full item-table rebuild.
--   * the folder "N items" badge reuses the directory mtime already present in
--     the listing, so getDirCount() no longer stats every folder again.
-- v1.3 coverbrowser.koplugin/browsercache.lua:
--   * persisted listings use a flat NUL-separated format with only the four
--     attributes FileChooser needs (mode, size, mtime, access). The previous
--     per-value decoder cost ~30 ms for a 23-entry folder on the PW11, which
--     cancelled the saved fs.getList; the blob is also ~4x smaller.
-- v1.2 coverbrowser.koplugin/browsercache.lua:
--   * fix: folder entries are persisted by the file name (basename of the
--     item path), not by item.text. getListItem() appends "/" to a folder's
--     display text, and storing that turned every rebuilt path into
--     "dir//name" (wrong dir_cache keys, face-cache misses).
-- v1.1 coverbrowser.koplugin/browsercache.lua:
--   * directory listings now survive a restart: the raw names + lfs attributes
--     are stored in BookInfoManager's dir_items table, keyed by path + dir
--     mtime + the listing-affecting settings. On a hit the item table is
--     rebuilt by FileChooser's own getListItem()/genItemTable(), so sorting,
--     read marks and collate settings always come from the current session;
--     only the expensive lfs.dir + per-entry stat is skipped.
--   * the RAM LRU (4 paths) stays on top of the persisted copy.
-- v1.0 coverbrowser.koplugin/browsercache.lua:
--   * two small browser-level caches that complement bookinfomanager's
--     dir_cache:
--       1. the folder "N items" badge text (FileChooser:getMenuItemMandatory
--          scans the folder on every call) is cached in BookInfoManager's
--          dir_count table, keyed by path + show_hidden + directory mtime;
--       2. the file-browser item table (FileChooser:genItemTableFromPath) is
--          kept in a tiny LRU (4 paths) keyed by path + mtime + collate
--          settings + show_hidden. This removes the duplicate root listing at
--          startup and makes returning to a folder cheaper.
--   * "access" collate is never cached in RAM: its order depends on read
--     history, which does not change the directory mtime. The persisted raw
--     listing is still usable, because the table is rebuilt (and therefore
--     re-sorted) on every load.
--   * only the filemanager instance is patched; History/Collections and
--     PathChooser keep the stock behaviour.
local FileChooser = require("ui/widget/filechooser")
local BookInfoManager = require("bookinfomanager")
local FileManager = require("apps/filemanager/filemanager")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local T = require("ffi/util").template

local M = {
    stats = {
        table_hits = 0,
        table_misses = 0,
        table_db_hits = 0,
        table_db_misses = 0,
        count_hits = 0,
        count_misses = 0,
    },
}

local TABLE_CACHE_MAX = 8
local _tables = {}  -- key -> item table
local _order = {}   -- keys, oldest first

-- Settings that change *which* entries a folder lists, and therefore what its
-- item table and "N items" count contain: hidden/unsupported files, the flat
-- view and the active book-status filter. The mtime alone cannot tell them
-- apart, so both the listing and the count are keyed by this string.
local function listingVariant()
    local filter = FileChooser.show_filter and FileChooser.show_filter.status
    local statuses
    if filter then
        statuses = {}
        for status in pairs(filter) do
            statuses[#statuses + 1] = status
        end
        table.sort(statuses)
    end
    return table.concat({
        FileChooser.show_hidden and "h" or "-",
        FileChooser.show_unsupported and "u" or "-",
        FileChooser.show_flat_view and "f" or "-",
        statuses and table.concat(statuses, ",") or "-",
    }, "|")
end

local function pathInfo(fc, path)
    if not path then return nil, 0 end
    local mtime = lfs.attributes(path, "modification") or 0
    local _, collate_id = fc:getCollate()
    -- Read-history order changes without touching the directory mtime, so the
    -- fully built table cannot be cached in RAM; the persisted raw listing can.
    if collate_id == "access" then return nil, mtime end
    local key = table.concat({
        "v2",
        path,
        tostring(mtime),
        tostring(collate_id),
        tostring(G_reader_settings:isTrue("collate_mixed")),
        tostring(G_reader_settings:isTrue("reverse_collate")),
        listingVariant(),
    }, "\0")
    return key, mtime
end

-- Key for the persisted raw listing. Only settings that change *which* entries
-- are listed belong here; sorting settings do not, because the table is rebuilt.
local function itemsKey(path, mtime)
    return table.concat({
        "it3",
        path,
        tostring(mtime),
        tostring(FileChooser.show_hidden and true or false),
        tostring(FileChooser.show_unsupported and true or false),
    }, "\0")
end

-- Skip persistence where the listing is dynamic or recursive:
--  * flat view lists subfolders recursively;
--  * an active book-status filter depends on per-book state, not on the dir;
--  * folders outside the home library are ignored entirely (see v1.6).
local function canPersist(fc, path)
    if fc.name ~= "filemanager" then return false end
    if path and not BookInfoManager:isInsideHomeDir(path) then return false end
    if FileChooser.show_flat_view then return false end
    local show_filter = FileChooser.show_filter
    if show_filter and show_filter.status then return false end
    return true
end

-- Compact serializer for the raw entries: per entry "name\0mode\0size\0mtime\0access\0".
-- Only the fields FileChooser actually uses are kept, and parsing is a single
-- gmatch loop over NUL-separated fields (C-level), because the previous
-- per-value Lua decoder cost ~30 ms for a 23-entry folder on the PW11.
local LISTING_FIELDS = 5

local function encodeEntries(items)
    local out = {}
    local count = 0
    for _, item in ipairs(items) do
        if item.path and not item.is_go_up and not item.path:match("/%.$") then
            -- FileChooser:getListItem() appends "/" to a *folder's* display text,
            -- so item.text must not be used as the on-disk name: it would turn
            -- the rebuilt path into "dir//name" and invalidate every face key.
            local _, name = util.splitFilePathName(item.path)
            local attr = item.attr
            if name and name ~= "" and attr and attr.mode then
                out[#out + 1] = name
                out[#out + 1] = "\0"
                out[#out + 1] = attr.mode
                out[#out + 1] = "\0"
                out[#out + 1] = tostring(attr.size or 0)
                out[#out + 1] = "\0"
                out[#out + 1] = tostring(attr.modification or 0)
                out[#out + 1] = "\0"
                out[#out + 1] = tostring(attr.access or 0)
                out[#out + 1] = "\0"
                count = count + 1
            end
        end
    end
    return "E" .. count .. ";" .. table.concat(out)
end

local function decodeEntries(data)
    if type(data) ~= "string" or data:sub(1, 1) ~= "E" then return nil end
    local semi = data:find(";", 2, true)
    if not semi then return nil end
    local count = tonumber(data:sub(2, semi - 1))
    if not count then return nil end
    local fields = {}
    if count > 0 then
        for field in data:sub(semi + 1):gmatch("([^%z]*)%z") do
            fields[#fields + 1] = field
        end
    end
    if #fields ~= count * LISTING_FIELDS then return nil end
    local entries = {}
    local idx = 1
    for i = 1, count do
        entries[i] = {
            name = fields[idx],
            attr = {
                mode = fields[idx + 1],
                size = tonumber(fields[idx + 2]) or 0,
                modification = tonumber(fields[idx + 3]) or 0,
                access = tonumber(fields[idx + 4]) or 0,
            },
        }
        idx = idx + LISTING_FIELDS
    end
    return entries
end

-- Rebuild the item table from the stored names/attributes using the stock
-- FileChooser helpers, so read marks, progress and sorting are always fresh.
local function rebuildItemTable(fc, path, entries)
    local collate = fc:getCollate()
    local dirs, files = {}, {}
    for _, entry in ipairs(entries) do
        local name = entry.name
        -- Defensive: an older stored row may still carry the display suffix.
        if name:sub(-1) == "/" then name = name:sub(1, -2) end
        local attr = entry.attr
        local fullpath = path .. "/" .. name
        if attr.mode == "directory" and name ~= "." and name ~= ".."
                and fc:show_dir(name) then
            dirs[#dirs + 1] = fc:getListItem(path, name, fullpath, attr, collate)
        elseif attr.mode == "file" and not util.stringStartsWith(name, "._")
                and fc:show_file(name, fullpath) then
            files[#files + 1] = fc:getListItem(path, name, fullpath, attr, collate)
        end
    end
    return fc:genItemTable(dirs, files, path)
end

local function tableCacheGet(key)
    local value = _tables[key]
    if not value then return nil end
    for i = #_order, 1, -1 do
        if _order[i] == key then
            table.remove(_order, i)
            break
        end
    end
    _order[#_order + 1] = key
    return value
end

local function tableCachePut(key, value)
    if _tables[key] then
        tableCacheGet(key)
        _tables[key] = value
        return
    end
    _tables[key] = value
    _order[#_order + 1] = key
    while #_order > TABLE_CACHE_MAX do
        _tables[table.remove(_order, 1)] = nil
    end
end

-- Folder badge text: the stock item text is "N files" or "M folders N files"
-- plus a shortcut marker (ui/widget/filechooser.lua, getMenuItemMandatory).
-- The visit recount below already has the item table, so it needs the very same
-- string without rescanning the folder; keep these templates in sync.
local function formatFolderCount(fc, path, files, dirs)
    local text = T("%1 \u{F016}", files)
    if dirs > 0 then
        text = T("%1 \u{F114} ", dirs) .. text
    end
    local shortcuts = fc.ui and fc.ui.folder_shortcuts
    if shortcuts and shortcuts:hasFolderShortcut(path, true) then
        text = "☆ " .. text
    end
    return text
end

local function countListedItems(table_)
    local files, dirs = 0, 0
    for _, item in ipairs(table_) do
        -- The "go up" and "long-press here" rows are synthetic: no attributes.
        if item.is_go_up then
            -- not part of the folder contents
        elseif item.is_file then
            files = files + 1
        elseif item.attr and item.attr.mode == "directory" then
            dirs = dirs + 1
        end
    end
    return files, dirs
end

-- The folder of the page that was just built has its count known for free: the
-- item table *is* its listing. Record the count (keyed by the directory mtime
-- the listing was read at) and patch the same folder's tile in an already
-- cached parent page, so going back up does not need a stat, a rescan or an
-- explicit refresh. A folder that was never opened keeps its old count until
-- FileManager:onRefresh() forces a re-read (see install()).
local function noteFolderListed(fc, path, table_, mtime)
    if not canPersist(fc, path) then return end
    local files, dirs = countListedItems(table_)
    local text = formatFolderCount(fc, path, files, dirs)
    local changed = BookInfoManager:putDirCount(path, listingVariant(), text, mtime)
    if not changed then return end
    for _, cached in pairs(_tables) do
        for _, item in ipairs(cached) do
            if item.path == path and not item.is_go_up
                    and item.attr and item.attr.mode == "directory" then
                item.mandatory = text
            end
        end
    end
end

-- A file was deleted from a folder. The folder's *own* listing is refreshed by
-- the deletion path, but the parent's cached listing (and dir_cache) still
-- carries the folder's pre-deletion mtime - and the folder tile validates its
-- cached first book against exactly that mtime. Without this, a folder whose
-- first book was deleted kept the deleted cover until "Refresh content".
-- The RAM listing of the parent is patched in place (same loop as the count
-- badge above), so the next tile build rescans that one folder and finds the
-- new first book. The persisted listing is left stale on purpose: rewriting it
-- would cost the same folder re-read it is meant to avoid.
local function parentDirOf(path)
    if not path then return nil end
    local dir = util.splitFilePathName(path)
    if not dir or dir == "" then return nil end
    if #dir > 1 then dir = dir:gsub("/+$", "") end
    return dir
end

local function noteFolderContentChanged(dir_path)
    if not dir_path or dir_path == "" then return end
    if not BookInfoManager:isInsideHomeDir(dir_path) then return end
    -- Only the cached first book matters here: deleting any other file of the
    -- folder leaves the tile valid, so nothing is invalidated or rescanned.
    if not BookInfoManager:invalidateFirstBook(dir_path) then return end
    local mtime = lfs.attributes(dir_path, "modification")
    if not mtime then return end
    for _, cached in pairs(_tables) do
        for _, item in ipairs(cached) do
            if item.path == dir_path and not item.is_go_up
                    and item.attr and item.attr.mode == "directory" then
                item.attr.modification = mtime
            end
        end
    end
end

-- Hook both deletion paths: they only reset BookList's per-book info, so
-- coverbrowser's caches would keep the deleted file as the folder's first book.
local function installDeleteHook()
    if FileManager._coverbrowser_delete_installed then return end
    local orig_delete = FileManager.deleteFile
    if type(orig_delete) ~= "function" then return end
    FileManager._coverbrowser_delete_installed = true
    function FileManager:deleteFile(file, is_file)
        local ok = orig_delete(self, file, is_file)
        if ok and is_file then
            noteFolderContentChanged(parentDirOf(file))
        end
        return ok
    end
    local orig_delete_selected = FileManager.deleteSelectedFiles
    if type(orig_delete_selected) == "function" then
        function FileManager:deleteSelectedFiles()
            local dirs = {}
            if self.selected_files then
                for path in pairs(self.selected_files) do
                    local dir = parentDirOf(path)
                    if dir then dirs[dir] = true end
                end
            end
            local res = orig_delete_selected(self)
            for dir in pairs(dirs) do
                noteFolderContentChanged(dir)
            end
            return res
        end
    end
end

-- B: "Refresh content" (Dispatcher) and the content-changing actions that end
-- in FileManager:onRefresh() (paste/move/delete/create/rename) must re-read the
-- current folder instead of being answered from the listing caches. The forced
-- build also rewrites the persisted listing, so its stored attributes (and with
-- them the badge validation) stop being stale.
local function installRefreshHook()
    if FileManager._coverbrowser_refresh_installed then return end
    local orig_refresh = FileManager.onRefresh
    if type(orig_refresh) ~= "function" then return end
    FileManager._coverbrowser_refresh_installed = true
    local function refresh_now(self)
        local fc = self.file_chooser
        if fc then fc._coverbrowser_force_listing = true end
        local ok, res = pcall(orig_refresh, self)
        if fc then fc._coverbrowser_force_listing = nil end
        if not ok then error(res) end
        return res
    end
    FileManager.onRefresh = refresh_now
    -- onRefreshContent was bound to the old function at class definition time.
    FileManager.onRefreshContent = refresh_now
end

function M:install()
    if FileChooser._coverbrowser_browsercache_installed then return end
    FileChooser._coverbrowser_browsercache_installed = true

    local orig_gen = FileChooser.genItemTableFromPath
    function FileChooser:genItemTableFromPath(path)
        if self._dummy or self.name ~= "filemanager" then
            return orig_gen(self, path)
        end
        -- An explicit refresh must not come from either cache (see installRefreshHook).
        local force = self._coverbrowser_force_listing and true or false
        local key, mtime = pathInfo(self, path)
        -- Folders outside the home library do not use either listing cache.
        local under_home = BookInfoManager:isInsideHomeDir(path)
        if key and not force and under_home then
            local cached = tableCacheGet(key)
            if cached then
                M.stats.table_hits = M.stats.table_hits + 1
                noteFolderListed(self, path, cached, mtime)
                return cached
            end
        end
        if not path then
            return orig_gen(self, path)
        end
        M.stats.table_misses = M.stats.table_misses + 1
        local persisted
        if canPersist(self, path) and not force then
            local stored = BookInfoManager:getDirItems(itemsKey(path, mtime))
            if stored then
                local ok, entries = pcall(decodeEntries, stored)
                if ok and entries then
                    M.stats.table_db_hits = M.stats.table_db_hits + 1
                    persisted = rebuildItemTable(self, path, entries)
                end
            end
            if not persisted then
                M.stats.table_db_misses = M.stats.table_db_misses + 1
            end
        end
        if persisted then
            if key and under_home then tableCachePut(key, persisted) end
            noteFolderListed(self, path, persisted, mtime)
            return persisted
        end
        local value = orig_gen(self, path)
        if key and under_home then tableCachePut(key, value) end
        if canPersist(self, path) then
            BookInfoManager:putDirItems(itemsKey(path, mtime), encodeEntries(value))
        end
        noteFolderListed(self, path, value, mtime)
        return value
    end

    local orig_mandatory = FileChooser.getMenuItemMandatory
    function FileChooser:getMenuItemMandatory(item, collate)
        -- Files: the text is just the size (cheap); only folders scan. Other
        -- menus (History/Collections/PathChooser) keep the stock behaviour.
        if self.name ~= "filemanager" or collate or not item
                or item.is_go_up or not item.path then
            return orig_mandatory(self, item, collate)
        end
        -- Outside the home library: no badge (it would list the folder) and no
        -- count cache. Keep the value a string, the tile expects text.
        if not BookInfoManager:isInsideHomeDir(item.path) then
            return ""
        end
        -- The variant is part of the key, so a filtered/flat listing gets its
        -- own count instead of poisoning the plain one (and vice versa).
        local variant = listingVariant()
        local known_mtime = item.attr and item.attr.modification
        local text = BookInfoManager:getDirCount(item.path, variant, known_mtime)
        if text then
            M.stats.count_hits = M.stats.count_hits + 1
            return text
        end
        M.stats.count_misses = M.stats.count_misses + 1
        text = orig_mandatory(self, item, collate)
        -- The stock scan just read the folder, so let it stat for the mtime.
        BookInfoManager:putDirCount(item.path, variant, text)
        return text
    end

    installRefreshHook()
    installDeleteHook()
end

function M:getStats()
    return self.stats
end

M:install()

return M
