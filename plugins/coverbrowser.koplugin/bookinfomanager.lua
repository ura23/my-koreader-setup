-- v1.17 coverbrowser.koplugin/bookinfomanager.lua:
--   * invalidateFirstBook(): drop every cached first-book entry of one
--     directory (all collate variants). Used by browsercache after a file was
--     deleted, so a folder does not keep painting the deleted book's cover.
-- v1.16 coverbrowser.koplugin/bookinfomanager.lua:
--   * two mosaic appearance flags: the "reading" dogear and the focus
--     underline now live in the plugin as settings instead of user patches
--     (both default OFF, which keeps the look those patches produced).
-- v1.15 coverbrowser.koplugin/bookinfomanager.lua:
--   * folders outside the user's home library (home_dir) are not searched
--     recursively for their first book and leave no rows in dir_cache /
--     dir_count: above home are system trees (koreader, system, ...) with no
--     books, and scanning them cost seconds and filled the caches with
--     negative entries.
-- v1.14 coverbrowser.koplugin/bookinfomanager.lua:
--   * flushDirCache() writes the "folder has no books" marker as SQL NULL:
--     entries for such folders carry book = false in RAM, and ljsqlite3 cannot
--     bind booleans, so one empty folder in a batch rolled back the whole
--     transaction ("unexpected Lua type") and the persisted dir cache never
--     made progress.
-- v1.13 coverbrowser.koplugin/bookinfomanager.lua:
--   * the dir_count key now carries a caller-provided listing variant (hidden,
--     unsupported, flat view, status filter): all of them change which files a
--     folder holds without touching its mtime, so one shared count was wrong
--     after any of those toggles.
--   * a cached count is valid while its mtime is not *older* than the listing
--     that refers to it ("equal" was too strict: a parent listing rebuilt from
--     dir_items carries the child mtime it saw when it was persisted, so a
--     fresher count taken on a later visit was thrown away).
--   * putDirCount() accepts the mtime the caller already has and returns
--     whether anything changed, so recounting a just-listed folder costs no
--     stat and no DB write.
-- v1.12 coverbrowser.koplugin/bookinfomanager.lua:
--   * getFirstBookInDirectory() and getDirCount() accept the directory mtime the
--     caller has already read from the item listing, and skip the per-folder
--     lfs.attributes() calls (and the cached-book existence check, which the
--     unchanged mtime already proves).
-- v1.11 coverbrowser.koplugin/bookinfomanager.lua:
--   * getBookInfo(path, false) uses a metadata-only prepared statement. ljsqlite3
--     materialises every selected column, so selecting cover_bb_data read the
--     whole compressed cover out of flash even when only the metadata was
--     needed (~20 ms per tile on the PW11 -> that was most of a cold folder
--     entry, where every tile is a face-cache hit).
-- v1.10 coverbrowser.koplugin/bookinfomanager.lua:
--   * new dir_items table: raw directory listings (names + lfs attributes)
--     persisted across restarts, so the first visit to a folder does not pay
--     the 50-70 ms fs.getList; the item table is rebuilt by FileChooser.
--   * deleteDb() also drops the on-disk folder faces (their covers are about
--     to be re-extracted).
-- v1.9 coverbrowser.koplugin/bookinfomanager.lua:
--   * raised the mem-cache byte budget from 8 to 12 MB: a 28-book folder plus
--     the 16 folder covers of two pages already reached 7.95 MB and evicted
--     entries on the second pass through the folder.
-- v1.8 coverbrowser.koplugin/bookinfomanager.lua:
--   * folder count ("N items" badge) is persisted too, in its own dir_count
--     table: FileChooser:getMenuItemMandatory() scans the folder, and the
--     result only depends on its contents + show_hidden.
--   * dir_cache and dir_count are flushed in one transaction, each pruned to
--     1000 rows.
-- v1.7 coverbrowser.koplugin/bookinfomanager.lua:
--   * dir_first_book_cache is now persisted in the bookinfo SQLite DB
--     (dir_cache table, created with IF NOT EXISTS and WITHOUT a version bump,
--     so the cover cache is not rebuilt): after a restart the first page no
--     longer scans every folder (~10 ms per fs.getList on the PW11).
--   * entries also record the subfolder that supplied the first book
--     (source_dir/source_mtime), so a change inside it invalidates the entry;
--     the cache key now includes FileChooser.show_hidden and a key version.
-- v1.6 coverbrowser.koplugin/bookinfomanager.lua:
--   * the in-memory cover cache is now bounded by BYTES (8 MiB) instead of a
--     fixed entry count, with an entry-count cap kept as a safety net: a
--     landscape cover is ~200 KB, so "48 entries" meant very different RAM
--     depending on the display mode and tile size.
--   * getMemCacheStats() exposes count/bytes/limits for diagnostics.
--   * folder-cover tiles (facecache.lua) are cleared together with the cover
--     cache, so deleteDb()/clearMemoryCache() stay consistent.
-- v1.5 coverbrowser.koplugin/bookinfomanager.lua:
--   * documented the MAX_MEM_CACHE_SIZE (48) trade-off: folder covers are
--     evicted when browsing inside folders with many books; raise it if
--     folder pages feel cold again.
-- v1.4 coverbrowser.koplugin/bookinfomanager.lua:
--   * keep the in-memory cover cache (LRU) and the directory->first-book cache
--     alive across file-manager sessions: CoverMenu:onCloseWidget() now purges
--     only temporary resources, not the caches, so returning to the file
--     manager no longer re-decodes covers / re-scans folders.
--   * dir_first_book_cache: entries now carry the directory mtime and are
--     invalidated when it changes (added/renamed/removed items); the cache is
--     bounded (LRU, 300 directories) because it is now long-lived.
--   * deleteDb() also clears the in-memory caches.
-- v1.3 coverbrowser.koplugin/bookinfomanager.lua:
--   * getFirstBookInDirectory(): only use the FileChooser *instance* API when a
--     real instance (with .ui) was passed; otherwise use a plain lfs scan.
--     Going through the FileChooser class reached getMenuItemMandatory() ->
--     self.ui.folder_shortcuts and crashed on nil .ui when a scanned folder
--     contained a subfolder (e.g. BOOK/Campione/EN).
--   * getFirstBookInDirectory(): don't recurse into the same directory again
--     (guards against the "." dummy entry of an unreadable directory).
-- v1.2 coverbrowser.koplugin/bookinfomanager.lua:
--   * extractBookInfo(): bail out safely when the queued file no longer exists
--     (lfs.attributes returns nil -> crash on file_attr.size)
--   * getFirstBookInDirectory(): drop a stale cached first-book path that no
--     longer exists, so prefetch doesn't queue deleted files
-- v1.1 coverbrowser.koplugin/bookinfomanager.lua:
--   * the in-memory cover cache no longer free()s cover_bb on eviction/removal/
--     clear: those BBs are shared with live menu items, so freeing them left
--     dangling pointers (covers rendered as garbage). They are allocated with
--     setAllocated(1) and carry an FFI finalizer, so GC reclaims them safely.
-- v1.0 coverbrowser.koplugin/bookinfomanager.lua:
--   * feature-flag helpers: isFolderStripsEnabled/isFolderCountBadgeEnabled/
--     getFolderBorderPreset + toggleSettingWithDefault ("Y"/"N" markers)
--   * removed isFolderBadgeEnabled (obsolete)
local BD = require("ui/bidi")
local Blitbuffer = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local Device = require("device")
local DocumentRegistry = require("document/documentregistry")
local FFIUtil = require("ffi/util")
local FileManagerBookInfo = require("apps/filemanager/filemanagerbookinfo")
local FaceCache = require("facecache")
local InfoMessage = require("ui/widget/infomessage")
local RenderImage = require("ui/renderimage")
local SQ3 = require("lua-ljsqlite3/init")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local zstd = require("ffi/zstd")
local time = require("ui/time")
local _ = require("gettext")
local N_ = _.ngettext
local T = FFIUtil.template

-- Database definition
local BOOKINFO_DB_VERSION = 20201210
-- NOTE: conn:exec() splits the string on ";" without SQL awareness, so a
-- semicolon inside a schema comment leaves an empty chunk and raises
-- ljsqlite3 "misuse". Keep schema comments free of semicolons.
local BOOKINFO_DB_SCHEMA = [[
    -- To cache book cover and metadata
    CREATE TABLE IF NOT EXISTS bookinfo (
        -- Internal book cache id
        -- (not to be used to identify a book, it may change)
        bcid                INTEGER PRIMARY KEY AUTOINCREMENT,

        -- File location and filename
        directory           TEXT NOT NULL, -- split by dir/name so we can get all files in a directory
        filename            TEXT NOT NULL, -- and can implement pruning of deleted files
        filesize            INTEGER,       -- size in bytes at most recent extraction time
        filemtime           INTEGER,       -- mtime at most recent extraction time

        -- Extraction status and result
        in_progress         INTEGER,  -- 0 (done), >0 : nb of tries (to avoid retrying failed extractions forever)
        unsupported         TEXT,     -- NULL if supported / reason for being unsupported
        cover_fetched       TEXT,     -- NULL / 'Y' = we tried to fetch a cover (but we may not have gotten one)
        has_meta            TEXT,     -- NULL / 'Y' = has metadata (title, authors...)
        has_cover           TEXT,     -- NULL / 'Y' = has cover image (cover_*)
        cover_sizetag       TEXT,     -- '1072x1448' (example, is the original cover image width and height)

        -- Other properties that can be set and returned as is (not used here)
        -- If user doesn't want to see these (wrong metadata, offending cover...)
        ignore_meta         TEXT,     -- NULL / 'Y' = ignore these metadata
        ignore_cover        TEXT,     -- NULL / 'Y' = ignore this cover

        -- Book info
        pages               INTEGER,

        -- Metadata (only these are returned by the engines)
        title               TEXT,
        authors             TEXT,
        series              TEXT,
        series_index        REAL,
        language            TEXT,
        keywords            TEXT,
        description         TEXT,

        -- Cover image
        cover_w             INTEGER,  -- blitbuffer width
        cover_h             INTEGER,  -- blitbuffer height
        cover_bb_type       INTEGER,  -- blitbuffer type (internal)
        cover_bb_stride     INTEGER,  -- blitbuffer stride (internal)
        cover_bb_data       BLOB      -- blitbuffer data compressed with zstd
    );
    CREATE UNIQUE INDEX IF NOT EXISTS dir_filename ON bookinfo(directory, filename);

    -- To keep track of CoverBrowser settings
    CREATE TABLE IF NOT EXISTS config (
        key TEXT PRIMARY KEY,
        value TEXT
    );

    -- Directory -> first book / source mtimes, persisted across restarts.
    -- Deliberately created with IF NOT EXISTS and WITHOUT bumping
    -- BOOKINFO_DB_VERSION: a version bump makes createDB() delete and rebuild
    -- the whole cover cache, which would cost a full re-extraction.
    CREATE TABLE IF NOT EXISTS dir_cache (
        key          TEXT PRIMARY KEY,
        first_book   TEXT,
        mtime        INTEGER,
        source_dir   TEXT,
        source_mtime INTEGER,
        touched      INTEGER
    );

    -- Folder "N items" badge text (FileChooser:getMenuItemMandatory). Separate
    -- table on purpose: a count-only row must never look like a scanned
    -- directory with no first book in dir_cache.
    CREATE TABLE IF NOT EXISTS dir_count (
        key         TEXT PRIMARY KEY,
        count_text  TEXT,
        mtime       INTEGER,
        touched     INTEGER
    );

    -- Raw directory listings (names + lfs attributes), so the first visit to a
    -- folder after a restart does not have to rescan it. Key is path + dir
    -- mtime + the listing-affecting settings. The item table itself is rebuilt
    -- from it by FileChooser's own code (sorting, read marks, collate).
    CREATE TABLE IF NOT EXISTS dir_items (
        key         TEXT PRIMARY KEY,
        data        BLOB,
        touched     INTEGER
    );
]]

local BOOKINFO_COLS_SET = {
        "directory",
        "filename",
        "filesize",
        "filemtime",
        "in_progress",
        "unsupported",
        "cover_fetched",
        "has_meta",
        "has_cover",
        "cover_sizetag",
        "ignore_meta",
        "ignore_cover",
        "pages", -- 13: start index for getDocProps()
        "title",
        "authors",
        "series",
        "series_index",
        "language",
        "keywords",
        "description", -- 20: end index for getDocProps()
        "cover_w",
        "cover_h",
        "cover_bb_type",
        "cover_bb_stride",
        "cover_bb_data",
    }

local bookinfo_values_sql = {} -- for "VALUES (?, ?, ?,...)" insert sql part
for i=1, #BOOKINFO_COLS_SET do
    table.insert(bookinfo_values_sql, "?")
end

-- Build our most often used SQL queries according to columns
local BOOKINFO_INSERT_SQL = "INSERT OR REPLACE INTO bookinfo " ..
                            "(" .. table.concat(BOOKINFO_COLS_SET, ",") .. ") " ..
                            "VALUES (" .. table.concat(bookinfo_values_sql, ",") .. ");"
local BOOKINFO_SELECT_SQL = "SELECT " .. table.concat(BOOKINFO_COLS_SET, ",") .. " FROM bookinfo " ..
                            "WHERE directory=? AND filename=? AND in_progress=0;"
-- Metadata-only variant of the same query: the prefix of BOOKINFO_COLS_SET up
-- to cover_h, without the three cover_bb_* columns. ljsqlite3's step()
-- materialises *every* column of the row, and for a BLOB that means reading the
-- compressed cover (tens of KB per book) from flash. Callers that only want the
-- metadata (get_cover == false) used to pay that I/O for nothing: ~20 ms per
-- tile on the PW11, i.e. the bulk of a cold folder entry.
local BOOKINFO_META_COLS = {}
for i = 1, #BOOKINFO_COLS_SET do
    BOOKINFO_META_COLS[i] = BOOKINFO_COLS_SET[i]
    if BOOKINFO_COLS_SET[i] == "cover_h" then break end
end
local BOOKINFO_META_SELECT_SQL = "SELECT " .. table.concat(BOOKINFO_META_COLS, ",") .. " FROM bookinfo " ..
                                 "WHERE directory=? AND filename=? AND in_progress=0;"
local BOOKINFO_IN_PROGRESS_SQL = "SELECT in_progress, filename, unsupported FROM bookinfo WHERE directory=? AND filename=?;"

-- We need these _ literals for them to be made available to translators. the english "string" is
-- what is inserted in the DB, and it will be translated only when read from the DB and displayed.
local UNSUPPORTED_REASONS = {
    not_readable_by_engine = {
               string = "not readable by engine",
        translation = _("not readable by engine")
    },
    too_many_interruptions_or_crashes = {
               string = "too many interruptions or crashes",
        translation = _("too many interruptions or crashes")
    }
}

local BookInfoManager = {}

function BookInfoManager:init()
    self.db_location = DataStorage:getSettingsDir() .. "/bookinfo_cache.sqlite3"
    self.db_created = false
    self.db_conn = nil
    self.max_extract_tries = 3 -- don't try more than that to extract info from a same book
    self.subprocesses_collector = nil
    self.subprocesses_collect_interval = 10 -- do that every 10 seconds
    self.subprocesses_pids = {}
    self.subprocesses_last_added_time = 0
    self.subprocesses_killall_timeout_time = time.s(300) -- cleanup timeout for stuck subprocesses
    -- 300 seconds should be more than enough to open and get info from 9-10 books
    -- Whether to use former blitbuffer:scale() (default to using MuPDF)
    self.use_legacy_image_scaling = G_reader_settings:isTrue("legacy_image_scaling")
    -- We will use a temporary directory for crengine cache while indexing
    self.tmpcr3cache = DataStorage:getDataDir() .. "/cache/tmpcr3cache"
end

-- DB management
function BookInfoManager:getDbSize()
    local file_size = lfs.attributes(self.db_location, "size") or 0
    return util.getFriendlySize(file_size)
end

function BookInfoManager:createDB()
    local db_conn = SQ3.open(self.db_location)
    -- Make it WAL, if possible
    if Device:canUseWAL() then
        db_conn:exec("PRAGMA journal_mode=WAL;")
    else
        db_conn:exec("PRAGMA journal_mode=TRUNCATE;")
    end
    -- Less error cases to check if we do it that way
    -- Create it (noop if already there)
    db_conn:exec(BOOKINFO_DB_SCHEMA)
    -- Check version
    local db_version = tonumber(db_conn:rowexec("PRAGMA user_version;"))
    if db_version < BOOKINFO_DB_VERSION then
        logger.warn("BookInfo cache DB schema updated from version", db_version, "to version", BOOKINFO_DB_VERSION)
        logger.warn("Deleting existing", self.db_location, "to recreate it")

        -- We'll try to preserve settings, though
        self:loadSettings(db_conn)

        db_conn:close()
        os.remove(self.db_location)

        -- Re-create it
        db_conn = SQ3.open(self.db_location)
        db_conn:exec(BOOKINFO_DB_SCHEMA)

        -- Restore non-deprecated settings
        for k, v in pairs(self.settings) do
            if k ~= "version" then
                self:saveSetting(k, v, db_conn, true)
            end
        end
        self:loadSettings(db_conn)

        -- Update version
        db_conn:exec(string.format("PRAGMA user_version=%d;", BOOKINFO_DB_VERSION))

        -- Say hi!
        UIManager:show(InfoMessage:new{text =_("Book info cache database updated."), timeout = 3 })
    end
    db_conn:close()
    self.db_created = true
end

function BookInfoManager:openDbConnection()
    if self.db_conn then
        return
    end
    if not self.db_created then
        self:createDB()
    end
    self.db_conn = SQ3.open(self.db_location)
    self.db_conn:set_busy_timeout(5000) -- 5 seconds

    -- Prepare our most often used SQL statements
    self.set_stmt = self.db_conn:prepare(BOOKINFO_INSERT_SQL)
    self.get_stmt = self.db_conn:prepare(BOOKINFO_SELECT_SQL)
    self.get_meta_stmt = self.db_conn:prepare(BOOKINFO_META_SELECT_SQL)
    self.in_progress_stmt = self.db_conn:prepare(BOOKINFO_IN_PROGRESS_SQL)
    self.dir_items_get_stmt = self.db_conn:prepare("SELECT data FROM dir_items WHERE key=?;")
end

function BookInfoManager:closeDbConnection()
    if self.db_conn then
        self.db_conn:close()
        self.db_conn = nil
    end
    -- Statements belong to the closed connection.
    self.dir_items_get_stmt = nil
    self.get_meta_stmt = nil
end

function BookInfoManager:deleteDb()
    self:closeDbConnection()
    os.remove(self.db_location)
    self.db_created = false
    -- The cached faces were built from covers that are about to be
    -- re-extracted; with the new (book + geometry) key they would otherwise
    -- survive a cover refresh and keep showing the old image.
    FaceCache:clearDisk()
    self:clearMemoryCache() -- drop decoded covers of the now-deleted cache
end

function BookInfoManager:compactDb()
    -- Reduce db size (note: "when VACUUMing a database, as much as twice the
    -- size of the original database file is required in free disk space")
    -- By default, sqlite will use a temporary file in /tmp/ . On Kobo, /tmp/
    -- is 16 Mb, and this will crash if DB is > 16Mb. For now, it's safer to
    -- use memory for temp files (which will also cause a crash when DB size
    -- is bigger than available memory...)
    local prev_size = self:getDbSize()
    self:openDbConnection()
    self.db_conn:exec("PRAGMA temp_store = 2;") -- use memory for temp files
    -- self.db_conn:exec("VACUUM")
    -- Catch possible "memory or disk is full" error
    local ok, errmsg = pcall(self.db_conn.exec, self.db_conn, "VACUUM;") -- this may take some time
    self:closeDbConnection()
    if not ok then
        return T(_("Failed compacting database: %1"), errmsg)
    end
    local cur_size = self:getDbSize()
    return T(_("Cache database size reduced from %1 to %2."), prev_size, cur_size)
end

-- Settings management, stored in 'config' table
function BookInfoManager:loadSettings(db_conn)
    if lfs.attributes(self.db_location, "mode") ~= "file" then
        -- no db, empty config
        self.settings = {}
        return
    end
    self.settings = {}

    local my_db_conn
    if db_conn then
        my_db_conn = db_conn
    else
        self:openDbConnection()
        my_db_conn = self.db_conn
    end

    local res = my_db_conn:exec("SELECT key, value FROM config;")
    if res then
        local keys = res[1]
        local values = res[2]
        for i, key in ipairs(keys) do
            self.settings[key] = tonumber(values[i]) or values[i] -- TEXT db field
        end
    end
end

function BookInfoManager:getSetting(key)
    if not self.settings then
        self:loadSettings()
    end
    return self.settings[key]
end

function BookInfoManager:saveSetting(key, value, db_conn, skip_reload)
    if not value or value == false or value == "" then
        if lfs.attributes(self.db_location, "mode") ~= "file" then
            -- If no db created, no need to save (and create db) an empty value
            return
        end
    end

    local my_db_conn
    if db_conn then
        my_db_conn = db_conn
    else
        self:openDbConnection()
        my_db_conn = self.db_conn
    end

    local query = "INSERT OR REPLACE INTO config (key, value) VALUES (?, ?);"
    local stmt = my_db_conn:prepare(query)
    if value == false then -- convert false to NULL
        value = nil
    elseif value == true then -- convert true to "Y"
        value = "Y"
    end
    stmt:bind(key, value)
    stmt:step() -- committed
    stmt:clearbind():reset() -- cleanup

    -- Optionally, reload settings, so we may get (or not if it failed) what we just saved
    if not skip_reload then
        self:loadSettings()
    end
end

function BookInfoManager:toggleSetting(key)
    local value = not self:getSetting(key)
    self:saveSetting(key, value)
    return value
end

-- Feature settings helpers.
-- Flags are persisted as explicit "Y"/"N" markers, NOT as Lua booleans:
-- saveSetting() maps `false` to SQL NULL, and loadSettings() then reads it
-- back as nil, which is indistinguishable from "never set". For a flag whose
-- nil means "default ON", that would make it impossible to ever turn the
-- feature OFF. Hence the "Y"/"N" convention everywhere in this plugin.
local function isFlagEnabled(val, default_enabled)
    if val == nil then
        return default_enabled
    end
    return val == "Y" or val == true or val == 1
end

function BookInfoManager:isFolderCoversEnabled()
    return isFlagEnabled(self:getSetting("mosaic_folder_covers"), true) -- default ON
end

function BookInfoManager:isFolderStripsEnabled()
    return isFlagEnabled(self:getSetting("mosaic_folder_strips"), true) -- default ON
end

function BookInfoManager:isFolderCountBadgeEnabled()
    return isFlagEnabled(self:getSetting("mosaic_folder_count_badge"), true) -- default ON
end

function BookInfoManager:getFolderBorderPreset()
    local val = self:getSetting("mosaic_folder_border")
    if val == "thin" or val == "normal" or val == "thick" then
        return val
    end
    return "normal" -- default
end

function BookInfoManager:isPrefetchCacheEnabled()
    return isFlagEnabled(self:getSetting("prefetch_covers_cache"), true) -- default ON
end

-- Mosaic cover visual effects (rounded corners / fade finished / percent badge / series badge)
function BookInfoManager:isMosaicRoundedCornersEnabled()
    return isFlagEnabled(self:getSetting("mosaic_rounded_corners"), true) -- default ON
end

function BookInfoManager:isMosaicFadeFinishedEnabled()
    return isFlagEnabled(self:getSetting("mosaic_fade_finished"), true) -- default ON
end

function BookInfoManager:isMosaicPercentBadgeEnabled()
    return isFlagEnabled(self:getSetting("mosaic_percent_badge"), true) -- default ON
end

function BookInfoManager:isMosaicSeriesBadgeEnabled()
    return isFlagEnabled(self:getSetting("mosaic_series_badge"), true) -- default ON
end

-- The "reading" dogear was hidden by a user patch, so the flag defaults to
-- OFF; finished/abandoned marks are status information and always stay.
function BookInfoManager:isMosaicReadingMarkEnabled()
    return isFlagEnabled(self:getSetting("mosaic_reading_mark"), false) -- default OFF
end

-- Focus underline under the selected mosaic tile; the former user patch hid
-- it, hence the OFF default.
function BookInfoManager:isMosaicFocusUnderlineEnabled()
    return isFlagEnabled(self:getSetting("mosaic_focus_underline"), false) -- default OFF
end

-- Toggle a feature-flag whose nil state means `default_enabled`. Persists an
-- explicit "Y"/"N" marker (never a bare boolean) so that both ON and OFF
-- states survive a settings reload. Returns the *new* state.
function BookInfoManager:toggleSettingWithDefault(key, default_enabled)
    local new_enabled = not isFlagEnabled(self:getSetting(key), default_enabled)
    self:saveSetting(key, new_enabled and "Y" or "N")
    return new_enabled
end

-- Plain filesystem scan of a directory, returning arrays of {text, path, attr}
-- items compatible with what FileChooser:getList() would return. Used as a
-- safe fallback when no usable FileChooser *instance* is available: calling
-- FileChooser:getList() on the class reaches getMenuItemMandatory(), which
-- dereferences self.ui.folder_shortcuts and crashes when self is the class
-- (whose .ui is nil).
local function scanDirectory(path)
    local dirs, files = {}, {}
    local ok, iter, dir_obj = pcall(lfs.dir, path)
    if not ok then
        return dirs, files
    end
    for entry in iter, dir_obj do
        if entry ~= "." and entry ~= ".."
                and not util.stringStartsWith(entry, "._")
                and not entry:match("%.[Ss][Dd][Rr]$") then
            -- Don't traverse hidden entries unless they are shown
            if G_reader_settings:isTrue("show_hidden") or not util.stringStartsWith(entry, ".") then
                local fullpath = path .. "/" .. entry
                local attributes = lfs.attributes(fullpath)
                if attributes then
                    if attributes.mode == "directory" then
                        table.insert(dirs, { text = entry, path = fullpath, attr = attributes })
                    elseif attributes.mode == "file" then
                        table.insert(files, { text = entry, path = fullpath, attr = attributes })
                    end
                end
            end
        end
    end
    return dirs, files
end

-- Directory -> first-book cache: bounded LRU. Since this cache now survives
-- across file-manager sessions, entries are { book = <path|false>, mtime = <dir mtime> }
-- and the number of cached directories is capped.
local DIR_FIRST_BOOK_CACHE_MAX_SIZE = 300
-- Persistent copy of the same cache, kept in the bookinfo SQLite DB. The key
-- is versioned, so a change to the key format simply misses old rows.
local DIR_CACHE_DB_MAX = 1000
local DIR_CACHE_KEY_VERSION = "v1"
local DIR_CACHE_FLUSH_DELAY_S = 2
-- Folder count cache (badge text). Same idea, separate table/key.
local DIR_COUNT_DB_MAX = 1000
-- Persisted raw directory listings (FileChooser:getPathList). One row per
-- directory + mtime + listing settings; bounded like the other tables.
local DIR_ITEMS_DB_MAX = 200

function BookInfoManager:_touchDirCacheKey(cache_key)
    local order = self.dir_first_book_cache_lru
    if not order then return end
    for i, k in ipairs(order) do
        if k == cache_key then
            table.remove(order, i)
            break
        end
    end
    order[#order + 1] = cache_key
end

-- Drop every cached first-book entry of one directory, whatever collate
-- settings produced it. Called after a file was deleted: the cached path may be
-- exactly the file that just vanished, and the folder tile validates that entry
-- against the folder mtime it has in the *parent listing* - which does not
-- change when only a child folder's content does.
function BookInfoManager:invalidateFirstBook(dir_path)
    if not dir_path or dir_path == "" or not self.dir_first_book_cache then
        return false
    end
    local needle = "|" .. dir_path .. "|"
    local keys = {}
    for cache_key in pairs(self.dir_first_book_cache) do
        if cache_key:find(needle, 1, true) then
            keys[#keys + 1] = cache_key
        end
    end
    for _, cache_key in ipairs(keys) do
        self:_removeDirCacheKey(cache_key)
    end
    return #keys > 0
end

function BookInfoManager:_removeDirCacheKey(cache_key)
    if self.dir_first_book_cache then
        self.dir_first_book_cache[cache_key] = nil
    end
    local order = self.dir_first_book_cache_lru
    if order then
        for i, k in ipairs(order) do
            if k == cache_key then
                table.remove(order, i)
                break
            end
        end
    end
    -- Persist the invalidation, so a stale entry does not come back after a
    -- restart. A following _putDirCache() for the same key simply overwrites
    -- this tombstone before the flush.
    self:_markDirCacheDirty(cache_key, false)
end

-- Persisted dir-cache plumbing ---------------------------------------------
-- The RAM LRU above is fast but dies with the process. The same entries are
-- mirrored into the bookinfo SQLite DB, so after a restart the first page does
-- not have to scan every folder to find its first book (one fs.getList per
-- folder, ~10 ms each on the PW11).

function BookInfoManager:_markDirCacheDirty(cache_key, entry)
    if not self.dir_cache_dirty then self.dir_cache_dirty = {} end
    self.dir_cache_dirty[cache_key] = entry
    if self._dir_cache_flush_scheduled then return end
    self._dir_cache_flush_scheduled = true
    UIManager:scheduleIn(DIR_CACHE_FLUSH_DELAY_S, function()
        self._dir_cache_flush_scheduled = false
        self:flushDirCache()
    end)
end

-- Seed the RAM cache from disk, newest rows first (the LRU wants oldest
-- first). Any DB problem silently keeps the scan-on-miss behaviour.
function BookInfoManager:_loadDirCacheFromDb()
    if self._dir_cache_loaded then return end
    self._dir_cache_loaded = true
    if not self.dir_first_book_cache then
        self.dir_first_book_cache = {}
        self.dir_first_book_cache_lru = {}
    end
    local ok, err = pcall(function()
        self:openDbConnection()
        if not self.db_conn then error("no db connection") end
        local res = self.db_conn:exec(string.format(
            "SELECT key, first_book, mtime, source_dir, source_mtime " ..
            "FROM dir_cache ORDER BY touched DESC LIMIT %d;", DIR_CACHE_DB_MAX))
        if not res then return end
        local keys, books, mtimes = res[1], res[2], res[3]
        local src_dirs, src_mtimes = res[4], res[5]
        if not keys then return end
        for i = 1, #keys do
            local key = keys[i]
            if key then
                self.dir_first_book_cache[key] = {
                    book = books and books[i] or false,
                    mtime = mtimes and tonumber(mtimes[i]) or 0,
                    source_dir = src_dirs and src_dirs[i] or nil,
                    source_mtime = src_mtimes and tonumber(src_mtimes[i]) or nil,
                }
                table.insert(self.dir_first_book_cache_lru, 1, key)
            end
        end
    end)
    if not ok then
        logger.warn("BookInfoManager: dir_cache load failed:", err)
    end
end

-- One transaction per batch; called from the debounced timer and from
-- CoverMenu:onCloseWidget(). Bounded to DIR_CACHE_DB_MAX rows, oldest touched
-- first.
function BookInfoManager:flushDirCache()
    local dirty = self.dir_cache_dirty
    local count_dirty = self.dir_count_dirty
    local items_dirty = self.dir_items_dirty
    local has_dirty = dirty and next(dirty) ~= nil
    local has_counts = count_dirty and next(count_dirty) ~= nil
    local has_items = items_dirty and next(items_dirty) ~= nil
    if not has_dirty and not has_counts and not has_items then return end
    self.dir_cache_dirty = {}
    self.dir_count_dirty = {}
    self.dir_items_dirty = {}
    local conn
    local ok, err = pcall(function()
        self:openDbConnection()
        conn = self.db_conn
        if not conn then error("no db connection") end
        conn:exec("BEGIN;")
        local now = os.time()
        if has_dirty then
            local insert = conn:prepare("INSERT OR REPLACE INTO dir_cache " ..
                "(key, first_book, mtime, source_dir, source_mtime, touched) " ..
                "VALUES (?,?,?,?,?,?);")
            local delete = conn:prepare("DELETE FROM dir_cache WHERE key=?;")
            for key, entry in pairs(dirty) do
                if entry == false then
                    delete:bind1(1, key)
                    delete:step()
                    delete:clearbind():reset()
                else
                    -- bind1() (not bind()) so a nil first_book / source_dir really
                    -- becomes SQL NULL. The RAM marker for an empty folder is
                    -- false, which ljsqlite3 cannot bind, so map it to nil here.
                    insert:bind1(1, key)
                    insert:bind1(2, entry.book or nil)
                    insert:bind1(3, entry.mtime or 0)
                    insert:bind1(4, entry.source_dir)
                    insert:bind1(5, entry.source_mtime)
                    insert:bind1(6, now)
                    insert:step()
                    insert:clearbind():reset()
                end
            end
        end
        if has_counts then
            local insert_count = conn:prepare("INSERT OR REPLACE INTO dir_count " ..
                "(key, count_text, mtime, touched) VALUES (?,?,?,?);")
            local delete_count = conn:prepare("DELETE FROM dir_count WHERE key=?;")
            for key, entry in pairs(count_dirty) do
                if entry == false then
                    delete_count:bind1(1, key)
                    delete_count:step()
                    delete_count:clearbind():reset()
                else
                    insert_count:bind1(1, key)
                    insert_count:bind1(2, entry.text)
                    insert_count:bind1(3, entry.mtime or 0)
                    insert_count:bind1(4, now)
                    insert_count:step()
                    insert_count:clearbind():reset()
                end
            end
        end
        if has_items then
            local insert_items = conn:prepare("INSERT OR REPLACE INTO dir_items " ..
                "(key, data, touched) VALUES (?,?,?);")
            for key, data in pairs(items_dirty) do
                insert_items:bind1(1, key)
                insert_items:bind1(2, data)
                insert_items:bind1(3, now)
                insert_items:step()
                insert_items:clearbind():reset()
            end
        end
        conn:exec("COMMIT;")
        if has_dirty then
            conn:exec(string.format(
                "DELETE FROM dir_cache WHERE key NOT IN " ..
                "(SELECT key FROM dir_cache ORDER BY touched DESC LIMIT %d);",
                DIR_CACHE_DB_MAX))
        end
        if has_counts then
            conn:exec(string.format(
                "DELETE FROM dir_count WHERE key NOT IN " ..
                "(SELECT key FROM dir_count ORDER BY touched DESC LIMIT %d);",
                DIR_COUNT_DB_MAX))
        end
        if has_items then
            conn:exec(string.format(
                "DELETE FROM dir_items WHERE key NOT IN " ..
                "(SELECT key FROM dir_items ORDER BY touched DESC LIMIT %d);",
                DIR_ITEMS_DB_MAX))
        end
    end)
    if not ok then
        if conn then pcall(conn.exec, conn, "ROLLBACK;") end
        logger.warn("BookInfoManager: dir_cache flush failed:", err)
        -- Keep the entries so a later flush can retry.
        if has_dirty then
            if not self.dir_cache_dirty then self.dir_cache_dirty = {} end
            for key, entry in pairs(dirty) do
                if self.dir_cache_dirty[key] == nil then
                    self.dir_cache_dirty[key] = entry
                end
            end
        end
        if has_counts then
            if not self.dir_count_dirty then self.dir_count_dirty = {} end
            for key, entry in pairs(count_dirty) do
                if self.dir_count_dirty[key] == nil then
                    self.dir_count_dirty[key] = entry
                end
            end
        end
        if has_items then
            if not self.dir_items_dirty then self.dir_items_dirty = {} end
            for key, data in pairs(items_dirty) do
                if self.dir_items_dirty[key] == nil then
                    self.dir_items_dirty[key] = data
                end
            end
        end
    end
end

function BookInfoManager:getDirCacheStats()
    local ok, rows = pcall(function()
        self:openDbConnection()
        return tonumber(self.db_conn:rowexec("SELECT COUNT(*) FROM dir_cache;")) or 0
    end)
    return { rows = ok and rows or 0 }
end

-- Folder count ("N items" badge) persistence ------------------------------
-- getMenuItemMandatory() scans the folder; the result depends on the folder
-- contents and on the listing variant (hidden/unsupported files, flat view,
-- status filter). Stored separately from dir_cache so a count row can never
-- masquerade as "no first book".

local function dirCountKey(path, variant)
    return table.concat({ DIR_CACHE_KEY_VERSION, path,
        variant or "-" }, "|")
end

function BookInfoManager:_markDirCountDirty(key, entry)
    if not self.dir_count_dirty then self.dir_count_dirty = {} end
    self.dir_count_dirty[key] = entry
    if self._dir_cache_flush_scheduled then return end
    self._dir_cache_flush_scheduled = true
    UIManager:scheduleIn(DIR_CACHE_FLUSH_DELAY_S, function()
        self._dir_cache_flush_scheduled = false
        self:flushDirCache()
    end)
end

function BookInfoManager:_loadDirCountFromDb()
    if self._dir_count_loaded then return end
    self._dir_count_loaded = true
    if not self.dir_count_cache then self.dir_count_cache = {} end
    local ok, err = pcall(function()
        self:openDbConnection()
        if not self.db_conn then error("no db connection") end
        local res = self.db_conn:exec(string.format(
            "SELECT key, count_text, mtime FROM dir_count " ..
            "ORDER BY touched DESC LIMIT %d;", DIR_COUNT_DB_MAX))
        if not res then return end
        local keys, texts, mtimes = res[1], res[2], res[3]
        if not keys then return end
        for i = 1, #keys do
            if keys[i] then
                self.dir_count_cache[keys[i]] = {
                    text = texts and texts[i] or nil,
                    mtime = mtimes and tonumber(mtimes[i]) or 0,
                }
            end
        end
    end)
    if not ok then
        logger.warn("BookInfoManager: dir_count load failed:", err)
    end
end

-- A count is valid while it was taken no earlier than the listing that refers
-- to it. Equality is not enough: a parent listing rebuilt from dir_items carries
-- the child mtime it saw when it was persisted, which can be older than a count
-- taken later (the visit recount in browsercache.lua).
function BookInfoManager:getDirCount(path, variant, mtime_known)
    if not path or not self:isInsideHomeDir(path) then return nil end
    self:_loadDirCountFromDb()
    local key = dirCountKey(path, variant)
    local entry = self.dir_count_cache[key]
    if not entry or not entry.text then return nil end
    local known = mtime_known or lfs.attributes(path, "modification") or 0
    if entry.mtime < known then
        self.dir_count_cache[key] = nil
        self:_markDirCountDirty(key, false)
        return nil
    end
    return entry.text
end

-- Store the badge text. mtime_known is the directory mtime the caller already
-- has (from the listing); without it one lfs.attributes() is done here. Returns
-- true only when the stored value really changed, so recounting a folder whose
-- text is unchanged neither dirties the DB nor wakes the flush timer.
function BookInfoManager:putDirCount(path, variant, text, mtime_known)
    if not path or not text or not self:isInsideHomeDir(path) then return false end
    self:_loadDirCountFromDb()
    local key = dirCountKey(path, variant)
    local mtime = mtime_known or lfs.attributes(path, "modification") or 0
    local old = self.dir_count_cache[key]
    if old and old.text == text and old.mtime == mtime then return false end
    local entry = { text = text, mtime = mtime }
    self.dir_count_cache[key] = entry
    self:_markDirCountDirty(key, entry)
    return true
end

function BookInfoManager:getDirCountStats()
    local ok, rows = pcall(function()
        self:openDbConnection()
        return tonumber(self.db_conn:rowexec("SELECT COUNT(*) FROM dir_count;")) or 0
    end)
    return { rows = ok and rows or 0 }
end

-- Persisted directory listings ------------------------------------------------
-- The listing itself (lfs.dir + one stat per entry) is what costs 50-70 ms for
-- a 23-entry folder on the PW11. Only the names and attributes are stored; the
-- item table is rebuilt by FileChooser afterwards, so sorting, read marks and
-- the collate setting always reflect the current session.

function BookInfoManager:getDirItems(key)
    if not key or key == "" then return nil end
    local ok, value = pcall(function()
        self:openDbConnection()
        if not self.db_conn then error("no db connection") end
        local stmt = self.dir_items_get_stmt
        if not stmt then
            stmt = self.db_conn:prepare("SELECT data FROM dir_items WHERE key=?;")
            self.dir_items_get_stmt = stmt
        end
        stmt:bind1(1, key)
        local row = stmt:step()
        local data = row and row[1] or nil
        stmt:clearbind():reset()
        return data
    end)
    if not ok then
        logger.warn("BookInfoManager: dir_items read failed:", value)
        return nil
    end
    return value
end

function BookInfoManager:putDirItems(key, data)
    if not key or key == "" or not data then return end
    if not self.dir_items_dirty then self.dir_items_dirty = {} end
    self.dir_items_dirty[key] = data
    if self._dir_cache_flush_scheduled then return end
    self._dir_cache_flush_scheduled = true
    UIManager:scheduleIn(DIR_CACHE_FLUSH_DELAY_S, function()
        self._dir_cache_flush_scheduled = false
        self:flushDirCache()
    end)
end

function BookInfoManager:getDirItemsStats()
    local ok, rows = pcall(function()
        self:openDbConnection()
        return tonumber(self.db_conn:rowexec("SELECT COUNT(*) FROM dir_items;")) or 0
    end)
    return { rows = ok and rows or 0 }
end

function BookInfoManager:_putDirCache(cache_key, book, dir_mtime, source_dir, source_mtime)
    local cache = self.dir_first_book_cache
    if not cache then
        cache = {}
        self.dir_first_book_cache = cache
    end
    if not self.dir_first_book_cache_lru then
        self.dir_first_book_cache_lru = {}
    end
    local order = self.dir_first_book_cache_lru
    local entry = cache[cache_key]
    if not entry then
        entry = {}
        cache[cache_key] = entry
        order[#order + 1] = cache_key
        while #order > DIR_FIRST_BOOK_CACHE_MAX_SIZE do
            local oldest = table.remove(order, 1)
            cache[oldest] = nil
        end
    else
        self:_touchDirCacheKey(cache_key)
    end
    entry.book = book
    entry.mtime = dir_mtime
    entry.source_dir = source_dir
    entry.source_mtime = source_mtime
    self:_markDirCacheDirty(cache_key, entry)
end

-- Folders outside the user's home library are not searched recursively and
-- leave no trace in the persistent caches. Above home are system trees
-- (koreader, system, ...) with no books at all: scanning them costs seconds
-- and would fill dir_cache with negative entries. Without a configured home
-- the previous behaviour is kept.
function BookInfoManager:isInsideHomeDir(path)
    if not path or path == "" then return false end
    local home = G_reader_settings and G_reader_settings:readSetting("home_dir") or Device.home_dir
    if not home or home == "" then return true end -- no home: keep old behaviour
    home = home:gsub("/+$", "")
    if home == "" then return true end -- home is "/"
    path = path:gsub("/+$", "")
    return path == home or path:sub(1, #home + 1) == home .. "/"
end

-- Directory first-book scanning & caching
-- dir_mtime_known is the directory mtime the caller has already read from the
-- item listing (FileChooser items carry attr.modification), so this lookup does
-- not have to stat the folder - and, with an unchanged mtime, does not need to
-- check that the cached first book still exists either.
function BookInfoManager:getFirstBookInDirectory(dir_path, fc, dir_mtime_known)
    if not dir_path or dir_path == "" then
        return nil
    end
    if not self:isInsideHomeDir(dir_path) then
        return nil
    end

    local FileChooser = require("ui/widget/filechooser")

    -- Only use the menu API when we were given a real FileChooser *instance*
    -- (which carries a .ui). With nil or the FileChooser class itself,
    -- getList() -> getListItem() -> getMenuItemMandatory() would index a nil
    -- self.ui and crash; in that case fall back to a plain lfs scan below.
    if not (fc and fc.ui and fc.getList) then
        fc = nil
    end

    local collate, collate_id
    if fc then
        collate, collate_id = fc:getCollate()
    else
        collate, collate_id = FileChooser:getCollate()
    end

    local reverse_collate = G_reader_settings:isTrue("reverse_collate")
    -- FileChooser:getList() filters dotfiles with the *class* field, so the
    -- cached "first book" depends on it too.
    local show_hidden = FileChooser.show_hidden and true or false
    local cache_key = table.concat({
        DIR_CACHE_KEY_VERSION,
        dir_path,
        tostring(collate_id),
        tostring(reverse_collate),
        tostring(fc ~= nil),
        tostring(show_hidden),
    }, "|")

    -- Pull the persisted entries in once per session (no-op afterwards).
    self:_loadDirCacheFromDb()

    if not self.dir_first_book_cache then
        self.dir_first_book_cache = {}
        self.dir_first_book_cache_lru = {}
    end
    local dir_mtime = dir_mtime_known or lfs.attributes(dir_path, "modification")
    local cached_entry = self.dir_first_book_cache[cache_key]
    if cached_entry then
        local cached_book = cached_entry.book
        -- A recursive entry (folder with no books of its own) points into a
        -- subfolder, whose mtime must be checked as well: the parent's mtime
        -- does not change when only the subfolder's content does.
        local source_stale = cached_entry.source_dir
            and lfs.attributes(cached_entry.source_dir, "modification") ~= cached_entry.source_mtime
        -- When the caller passed the mtime it has just read from the listing,
        -- an unchanged mtime already proves the cached path still exists (a
        -- deletion or rename bumps the directory mtime), so the per-folder
        -- lfs.attributes() of the book can be skipped too.
        local stale = cached_entry.mtime ~= dir_mtime
            or source_stale
            or (not dir_mtime_known and cached_book
                and lfs.attributes(cached_book, "mode") ~= "file")
        if stale then
            -- The directory composition changed (added/renamed/removed items)
            -- or the cached first book vanished: drop the entry and rescan,
            -- so prefetch never queues a stale path.
            self:_removeDirCacheKey(cache_key)
        else
            self:_touchDirCacheKey(cache_key)
            return cached_book or nil
        end
    end

    local dirs, files
    if fc then
        dirs, files = fc:getList(dir_path, collate)
    else
        dirs, files = scanDirectory(dir_path)
    end

    local book_files = {}
    for _, item in ipairs(files or {}) do
        local p = item.path or (dir_path .. "/" .. item.text)
        if p and DocumentRegistry:hasProvider(p) then
            table.insert(book_files, item)
        end
    end

    local sorting
    if fc then
        sorting = fc:getSortingFunction(collate, reverse_collate)
    else
        sorting = FileChooser:getSortingFunction(collate, reverse_collate)
    end

    if #book_files > 0 then
        if sorting then
            table.sort(book_files, sorting)
        end
        local first_book = book_files[1].path
        if first_book then
            self:_putDirCache(cache_key, first_book, dir_mtime)
        end
        return first_book
    end

    if dirs and #dirs > 0 then
        local dir_sorting
        if collate and collate.can_collate_mixed then
            dir_sorting = sorting
        else
            local strcoll = (fc and fc.collates and fc.collates.strcoll) or FileChooser.collates.strcoll
            if fc then
                dir_sorting = fc:getSortingFunction(strcoll)
            else
                dir_sorting = FileChooser:getSortingFunction(strcoll)
            end
        end
        if dir_sorting then
            table.sort(dirs, dir_sorting)
        end
        for _, subdir_item in ipairs(dirs) do
            local subdir_path = subdir_item.path
            -- Never recurse into ourselves (e.g. the "." dummy entry returned
            -- for an unreadable directory) or into the go-up entry: that would
            -- loop forever.
            if subdir_path and subdir_path ~= dir_path and not subdir_item.is_go_up then
                local sub_book = self:getFirstBookInDirectory(subdir_path, fc)
                if sub_book then
                    -- Remember which subfolder supplied the book, so a change
                    -- inside it invalidates this entry even though the parent
                    -- directory's mtime stayed the same.
                    self:_putDirCache(cache_key, sub_book, dir_mtime, subdir_path,
                        lfs.attributes(subdir_path, "modification"))
                    return sub_book
                end
            end
        end
    end

    self:_putDirCache(cache_key, false, dir_mtime)
    return nil
end

-- In-Memory LRU Cache for decoded bookinfo and blitbuffers.
-- Bounded by RAM, not by entry count: a landscape mosaic cover is ~200 KB,
-- a portrait list thumbnail ~40 KB, so a fixed "48 entries" meant anywhere
-- between 2 and 10 MB depending on the mode and the tile size. The byte budget
-- below is the real limit; the entry cap only protects against a flood of
-- tiny metadata-only entries.
-- Folder tiles show the cover of their *first book*, so browsing inside
-- folders with many books can still evict folder covers; raise the budget
-- (not the entry count) if folder pages feel cold again.
local MAX_MEM_CACHE_SIZE = 96
local MAX_MEM_CACHE_BYTES = 12 * 1024 * 1024

-- Approximate RAM of one entry (8bpp buffers: stride * height, as used for the
-- zstd blob size in extractBookInfo()). Metadata-only entries get a small
-- fixed overhead so they still participate in the LRU.
local function memEntryBytes(bookinfo)
    local bb = bookinfo and bookinfo.cover_bb
    if bb then
        local stride = tonumber(bb.stride) or bb:getWidth()
        return stride * bb:getHeight() + 2048
    end
    return 2048
end

function BookInfoManager:_putInMemCache(filepath, bookinfo)
    if not self.mem_cache_items then
        self.mem_cache_items = {}
        self.mem_cache_keys = {}
        self.mem_cache_bytes = 0
    end
    -- Re-putting the same path (e.g. after a cover was re-extracted) must
    -- replace the accounting of the old entry, not add to it.
    if self.mem_cache_items[filepath] then
        local old = self.mem_cache_items[filepath]
        self.mem_cache_bytes = self.mem_cache_bytes - (old._cache_bytes or memEntryBytes(old))
        for i, k in ipairs(self.mem_cache_keys) do
            if k == filepath then
                table.remove(self.mem_cache_keys, i)
                break
            end
        end
    end
    table.insert(self.mem_cache_keys, filepath)
    bookinfo._cached = true
    bookinfo._cache_bytes = memEntryBytes(bookinfo)
    self.mem_cache_items[filepath] = bookinfo
    self.mem_cache_bytes = self.mem_cache_bytes + bookinfo._cache_bytes

    -- Keep at least one entry, so a single huge cover is still cached.
    while #self.mem_cache_keys > 1
            and (#self.mem_cache_keys > MAX_MEM_CACHE_SIZE
                or self.mem_cache_bytes > MAX_MEM_CACHE_BYTES) do
        local oldest_key = table.remove(self.mem_cache_keys, 1)
        local evicted = self.mem_cache_items[oldest_key]
        self.mem_cache_items[oldest_key] = nil
        if evicted then
            self.mem_cache_bytes = self.mem_cache_bytes - (evicted._cache_bytes or memEntryBytes(evicted))
            evicted._cache_bytes = nil
            -- Don't free() here: this cover_bb may still be used by a live
            -- menu item. Dropping our reference lets the FFI finalizer free
            -- it once nobody else references it.
            evicted.cover_bb = nil
        end
    end
    if self.mem_cache_bytes < 0 then self.mem_cache_bytes = 0 end
end

function BookInfoManager:_getFromMemCache(filepath, get_cover)
    if not self.mem_cache_items then return nil end
    local item = self.mem_cache_items[filepath]
    if not item then return nil end
    if get_cover and item.has_cover and not item.cover_bb then
        return nil
    end
    for i, k in ipairs(self.mem_cache_keys) do
        if k == filepath then
            table.remove(self.mem_cache_keys, i)
            table.insert(self.mem_cache_keys, filepath)
            break
        end
    end
    return item
end

function BookInfoManager:_removeFromMemCache(filepath)
    if not self.mem_cache_items or not self.mem_cache_items[filepath] then return end
    local evicted = self.mem_cache_items[filepath]
    self.mem_cache_items[filepath] = nil
    self.mem_cache_bytes = (self.mem_cache_bytes or 0) - (evicted._cache_bytes or memEntryBytes(evicted))
    if self.mem_cache_bytes < 0 then self.mem_cache_bytes = 0 end
    for i, k in ipairs(self.mem_cache_keys) do
        if k == filepath then
            table.remove(self.mem_cache_keys, i)
            break
        end
    end
    if evicted then
        -- See _putInMemCache(): let the FFI finalizer reclaim the BB.
        evicted._cache_bytes = nil
        evicted.cover_bb = nil
    end
end

function BookInfoManager:getMemCacheStats()
    if not self.mem_cache_items then
        return { entries = 0, bytes = 0, max_bytes = MAX_MEM_CACHE_BYTES, max_entries = MAX_MEM_CACHE_SIZE }
    end
    return {
        entries = #self.mem_cache_keys,
        bytes = self.mem_cache_bytes or 0,
        max_bytes = MAX_MEM_CACHE_BYTES,
        max_entries = MAX_MEM_CACHE_SIZE,
    }
end

function BookInfoManager:clearMemoryCache()
    if self.mem_cache_items then
        for _, entry in pairs(self.mem_cache_items) do
            -- Don't free() here (see _putInMemCache()): the BB may still be
            -- referenced by a widget currently being displayed.
            entry.cover_bb = nil
            entry._cache_bytes = nil
        end
    end
    self.mem_cache_items = {}
    self.mem_cache_keys = {}
    self.mem_cache_bytes = 0
    self.dir_first_book_cache = {}
    self.dir_first_book_cache_lru = {}
    -- The persisted rows are re-read on the next use; pending writes are
    -- dropped together with the RAM copy.
    self._dir_cache_loaded = false
    self.dir_cache_dirty = nil
    self._dir_count_loaded = false
    self.dir_count_cache = nil
    self.dir_count_dirty = nil
    self.dir_items_dirty = nil
    -- Composed folder tiles embed those covers, so they go away with them.
    FaceCache:clear()
end

-- Bookinfo management
function BookInfoManager:getBookInfo(filepath, get_cover)
    if self:isPrefetchCacheEnabled() then
        local cached = self:_getFromMemCache(filepath, get_cover)
        if cached then
            return cached
        end
    end

    local directory, filename = util.splitFilePathName(filepath)

    -- CoverBrowser may be used by PathChooser, which will not filter out
    -- files with unknown book extension. If not a supported extension,
    -- returns a bookinfo like-object enough for a correct display and
    -- to not trigger extraction, so we don't clutter DB with such files.
    local is_directory = lfs.attributes(filepath, "mode") == "directory"
    if is_directory or not DocumentRegistry:hasProvider(filepath) then
        return {
            directory = directory,
            filename = filename,
            --[[
            filesize = lfs.attributes(filepath, "size"),
            filemtime = lfs.attributes(filepath, "modification"),
            --]]
            in_progress = 0,
            cover_fetched = "Y",
            has_meta = nil,
            has_cover = nil,
            ignore_meta = "Y",
            ignore_cover = "Y",
            -- for CoverMenu to *not* extend the onHold dialog:
            _is_directory = is_directory,
            -- for ListMenu to show the filename *with* suffix:
            _no_provider = true
        }
    end

    self:openDbConnection()
    -- Metadata-only statements avoid pulling the compressed cover blob out of
    -- SQLite (step() materialises every selected column, BLOBs included), which
    -- is what a face-cache hit used to pay for nothing.
    local get_stmt = get_cover and self.get_stmt or self.get_meta_stmt
    local cols = get_cover and BOOKINFO_COLS_SET or BOOKINFO_META_COLS
    local row = get_stmt:bind(directory, filename):step()
    -- NOTE: We do not reset right now because we'll be querying a BLOB,
    --       so we need the data it points to to still be there ;).

    if not row then -- filepath not in db
        get_stmt:clearbind():reset() -- get ready for next query
        return nil
    end

    local bookinfo = {}
    for num, col in ipairs(cols) do
        if col == "pages" then
            -- See http://scilua.org/ljsqlite3.html "SQLite Type Mappings"
            bookinfo[col] = tonumber(row[num]) -- convert cdata<int64_t> to lua number
        else
            bookinfo[col] = row[num] -- as is
        end
        -- specific processing for cover columns
        if col == "cover_w" then
            bookinfo["cover_w"] = tonumber(row[num])
            bookinfo["cover_h"] = tonumber(row[num+1])
            if not get_cover then
                -- don't bother making a blitbuffer
                break
            end
            bookinfo["cover_bb"] = nil
            if bookinfo["has_cover"] then
                local bbtype = tonumber(row[num+2])
                local bbstride = tonumber(row[num+3])
                -- This is a blob_mt table! Essentially, a (ptr, size) tuple.
                local cover_blob = row[num+4]
                -- The pointer returned by SQLite is only valid until the next step/reset/finalize!
                -- (which means its memory management is entirely in the hands of SQLite)
                local cover_data, cover_size = zstd.zstd_uncompress_ctx(cover_blob[1], cover_blob[2])
                -- Double-check that the size of the uncompressed BB is as expected...
                local expected_cover_size = bbstride * bookinfo["cover_h"]
                assert(cover_size == expected_cover_size, "Uncompressed a " .. tonumber(cover_size) .. "b BB instead of the expected " .. tonumber(expected_cover_size) .. "b")
                -- That one, on the other hand, is on the heap, so we can use it without making a copy.
                local cover_bb = Blitbuffer.new(bookinfo["cover_w"], bookinfo["cover_h"], bbtype, cover_data, bbstride, bookinfo["cover_w"])
                -- Mark its data pointer as safe to free() on GC
                cover_bb:setAllocated(1)
                bookinfo["cover_bb"] = cover_bb
            end
            break
        end
    end

    get_stmt:clearbind():reset() -- get ready for next query
    if self:isPrefetchCacheEnabled() then
        self:_putInMemCache(filepath, bookinfo)
    end
    return bookinfo
end

function BookInfoManager:getDocProps(filepath)
    local bookinfo
    local directory, filename = util.splitFilePathName(filepath)
    self:openDbConnection()
    local row = self.get_stmt:bind(directory, filename):step()
    if row ~= nil then
        bookinfo = {}
        for i = 13, 20 do
            bookinfo[BOOKINFO_COLS_SET[i]] = row[i]
        end
        bookinfo.pages = tonumber(bookinfo.pages)
    end
    self.get_stmt:clearbind():reset()
    return bookinfo
end

function BookInfoManager:extractBookInfo(filepath, cover_specs)
    -- This will be run in a subprocess
    -- We use a temporary directory for cre cache (that will not affect parent process),
    -- so we don't fill the main cache with books we're not actually reading

    -- The file may have vanished (deleted/renamed) or the path may be stale
    -- (queued by prefetch / a cached getFirstBookInDirectory()) between the
    -- moment extraction was scheduled and now. lfs.attributes() then returns
    -- nil, so bail out early instead of crashing on file_attr.size below.
    local file_attr = lfs.attributes(filepath)
    if not file_attr or file_attr.mode ~= "file" then
        logger.warn("BookInfoManager:extractBookInfo: no such file:", filepath)
        return false
    end

    if not self.cre_cache_overriden then
        -- We need to init engine (if no crengine book has yet been opened),
        -- so it does not reset our temporary cache dir when we first open
        -- a crengine book for extraction.
        local cre = require("document/credocument"):engineInit()
        -- If we wanted to disallow caching completely:
        -- cre.initCache("", 1024*1024*32) -- empty path = no cache
        -- But it's best to use a cache for quicker and less memory
        -- usage when opening big books:
        local default_cre_storage_size_factor = 20 -- note: keep in sync with the one in credocument.lua
        cre.initCache(self.tmpcr3cache, 0, -- 0 = previous book caches are removed when opening a book
            true, G_reader_settings:readSetting("cre_storage_size_factor") or default_cre_storage_size_factor)
        self.cre_cache_overriden = true
    end

    local directory, filename = util.splitFilePathName(filepath)

    -- Initialize the new row that we will INSERT
    local dbrow = { }
    -- Actually no need to initialize with nil values:
    -- for dummy, col in ipairs(BOOKINFO_COLS_SET) do
    --     dbrow[col] = nil
    -- end
    dbrow.directory = directory
    dbrow.filename = filename

    -- To be able to catch a BAD book we have already tried to process but
    -- that made us crash, and that we would try to re-process again, we first
    -- insert a nearly empty row with in_progress = 1 (incremented if previously set)
    -- (This will also flag a book being processed when the user changed paged and
    -- kill the previous page background process, but well...)
    local tried_enough = false
    local prev_tries = 0
    -- Get nb of previous tries if record already there
    self:openDbConnection()
    self.in_progress_stmt:bind(directory, filename)
    local cur_in_progress = self.in_progress_stmt:step()
    self.in_progress_stmt:clearbind():reset() -- get ready for next query
    if cur_in_progress then
        prev_tries = tonumber(cur_in_progress[1])
    end
    -- Increment it and check if we have already tried enough
    if prev_tries < self.max_extract_tries then
        if prev_tries > 0 then
            logger.dbg("Seen", prev_tries, "previous attempts at info extraction", filepath , ", trying again")
        end
        dbrow.in_progress = prev_tries + 1 -- extraction not yet successful
    else
        logger.info("Seen", prev_tries, "previous attempts at info extraction", filepath, ", too many, ignoring it.")
        tried_enough = true
        dbrow.in_progress = 0     -- row will exist, we'll never be called again
        dbrow.unsupported = UNSUPPORTED_REASONS.too_many_interruptions_or_crashes.string
        dbrow.cover_fetched = 'Y' -- so we don't try again if we're called later with cover_specs
    end
    -- Insert the temporary "in progress" record (or the definitive "unsupported" record)
    for num, col in ipairs(BOOKINFO_COLS_SET) do
        self.set_stmt:bind1(num, dbrow[col])
    end
    self.set_stmt:step() -- committed
    self.set_stmt:clearbind():reset() -- get ready for next query
    if tried_enough then
        return -- Last insert done for this book, we're giving up
    end

    -- Update this on each extraction attempt. Might be useful to reset the counter in case file gets updated.
    dbrow.filesize = file_attr.size
    dbrow.filemtime = file_attr.modification

    -- Proceed with extracting info
    local ReaderUI = require("apps/reader/readerui")
    local provider = ReaderUI:extendProvider(filepath, DocumentRegistry:getProvider(filepath))
    local document = DocumentRegistry:openDocument(filepath, provider)
    local loaded = true
    if document then
        local pages
        if document.loadDocument then -- needed for crengine
            if not document:loadDocument(false) then -- load only metadata
                -- failed loading, calling other methods would segfault
                loaded = false
            end
            -- For CreDocument, we would need to call document:render()
            -- to get nb of pages, but the nb obtained by simply calling
            -- here document:getPageCount() is wrong, often 2 to 3 times
            -- the nb of pages we see when opening the document (may be
            -- some other cre settings should be applied before calling
            -- render() ?)
        else
            -- for all others than crengine, we seem to get an accurate nb of pages
            pages = document:getPageCount()
        end
        if loaded then
            dbrow.pages = pages
            local props = FileManagerBookInfo.extendProps(document:getProps(), filepath)
            if next(props) then -- there's at least one item
                dbrow.has_meta = 'Y'
            end
            for k, v in pairs(props) do
                dbrow[k] = v
            end
            if cover_specs then
                local spec_max_cover_w = cover_specs.max_cover_w
                local spec_max_cover_h = cover_specs.max_cover_h
                dbrow.cover_fetched = 'Y' -- we had a try at getting a cover
                local cover_bb = FileManagerBookInfo:getCoverImage(document)
                if cover_bb then
                    dbrow.has_cover = 'Y'
                    -- we should scale down the cover to our max size
                    local cbb_w, cbb_h = cover_bb:getWidth(), cover_bb:getHeight()
                    dbrow.cover_sizetag = cbb_w .. "x" .. cbb_h -- store original cover size
                    if cbb_w > spec_max_cover_w or cbb_h > spec_max_cover_h then
                        -- scale down if bigger than what we will display
                        cbb_w, cbb_h = BookInfoManager.getCachedCoverSize(cbb_w, cbb_h, spec_max_cover_w, spec_max_cover_h)
                        cover_bb = RenderImage:scaleBlitBuffer(cover_bb, cbb_w, cbb_h, true)
                    end
                    dbrow.cover_w = cover_bb.w
                    dbrow.cover_h = cover_bb.h
                    dbrow.cover_bb_type = cover_bb:getType()
                    dbrow.cover_bb_stride = tonumber(cover_bb.stride)
                    local cover_size = cover_bb.stride * cover_bb.h
                    local cover_zst_ptr, cover_zst_size = zstd.zstd_compress(cover_bb.data, cover_size)
                    dbrow.cover_bb_data = SQ3.blob(cover_zst_ptr, cover_zst_size) -- cast to blob for sqlite
                    logger.dbg("cover for", filename, "scaled from", dbrow.cover_sizetag, "to", cover_bb.w, "x", cover_bb.h,
                        ", compressed from", tonumber(cover_size), "to", tonumber(cover_zst_size))
                    -- We're done with the uncompressed bb now, and the compressed one has been managed by SQLite ;)
                    cover_bb:free()
                end
            end
        end
        document:close()
    else
        loaded = false
    end
    if not loaded then
        dbrow.unsupported = UNSUPPORTED_REASONS.not_readable_by_engine.string
        dbrow.cover_fetched = 'Y' -- so we don't try again if we're called later if cover_specs
    end
    dbrow.in_progress = 0 -- extraction completed (successful or definitive failure)
    for num, col in ipairs(BOOKINFO_COLS_SET) do
        self.set_stmt:bind1(num, dbrow[col])
    end
    self.set_stmt:step()
    self.set_stmt:clearbind():reset() -- get ready for next query
    return loaded
end

function BookInfoManager:setBookInfoProperties(filepath, props)
    -- If we need to set column=NULL, use props[column] = false (as
    -- props[column] = nil would make column disappear from props)
    local directory, filename = util.splitFilePathName(filepath)
    self:openDbConnection()
    -- Let's do multiple one-column UPDATE (easier than building
    -- a multiple columns UPDATE)
    local base_query = "UPDATE bookinfo SET %s=? WHERE directory=? AND filename=?;"
    for k, v in pairs(props) do
        local this_prop_query = string.format(base_query, k) -- add column name to query
        local stmt = self.db_conn:prepare(this_prop_query)
        if v == false then -- convert false to nil (NULL)
            v = nil
        end
        stmt:bind(v, directory, filename)
        stmt:step() -- committed
        stmt:clearbind():reset() -- cleanup
    end
    self:_removeFromMemCache(filepath)
end

function BookInfoManager:deleteBookInfo(filepath)
    local directory, filename = util.splitFilePathName(filepath)
    self:openDbConnection()
    local query = "DELETE FROM bookinfo WHERE directory=? AND filename=?;"
    local stmt = self.db_conn:prepare(query)
    stmt:bind(directory, filename)
    stmt:step() -- committed
    stmt:clearbind():reset() -- cleanup
    self:_removeFromMemCache(filepath)
end

function BookInfoManager:removeNonExistantEntries()
    self:openDbConnection()
    local res = self.db_conn:exec("SELECT bcid, directory || filename FROM bookinfo;")
    if not res then
        return _("Cache is empty. Nothing to prune.")
    end
    local bcids = res[1]
    local filepaths = res[2]
    local bcids_to_remove = {}
    for i, filepath in ipairs(filepaths) do
        if lfs.attributes(filepath, "mode") ~= "file" then
            table.insert(bcids_to_remove, tonumber(bcids[i]))
        end
    end
    local query = "DELETE FROM bookinfo WHERE bcid=?;"
    local stmt = self.db_conn:prepare(query)
    for i=1, #bcids_to_remove do
        stmt:bind(bcids_to_remove[i])
        stmt:step() -- committed
        stmt:clearbind():reset() -- cleanup
    end
    return T(_("Removed %1 / %2 entries from cache."), #bcids_to_remove, #bcids)
end

-- Background extraction management
function BookInfoManager:collectSubprocesses()
    self.subprocesses_collector = nil

    -- We need to regularly watch if a sub-process has terminated by
    -- calling waitpid() so this process does not become a zombie hanging
    -- around till we exit.
    if #self.subprocesses_pids > 0 then
        -- In-place removal, hence the reverse iteration.
        for i = #self.subprocesses_pids, 1, -1 do
            local pid = self.subprocesses_pids[i]
            if FFIUtil.isSubProcessDone(pid) then
                table.remove(self.subprocesses_pids, i)
                -- Prevent has been issued for each bg task spawn, we must allow for each death too.
                UIManager:allowStandby()
            end
        end
        if #self.subprocesses_pids > 0 then
            -- still some pids around, we'll need to collect again
            self.subprocesses_collector = true
            UIManager:scheduleIn(
                self.subprocesses_collect_interval,
                function()
                    self:collectSubprocesses()
                end
            )
            -- If we're still waiting for some subprocess, and none have
            -- been submitted for some time, it's that one is stuck (and that
            -- the user has not left FileManager or changed page - that would
            -- have caused a terminateBackgroundJobs() - if we're here, it's
            -- that user has left reader in FileBrower and went away)
            if time.now() > self.subprocesses_last_added_time + self.subprocesses_killall_timeout_time then
                logger.warn("Some subprocesses were running for too long, killing them")
                self:terminateBackgroundJobs()
                -- we'll collect them next time we're run
            end
        else
            if self.delayed_cleanup then
                self.delayed_cleanup = false
                -- No more subprocesses = no more crengine indexing, we can remove our
                -- temporary cache directory (but keep the in-memory caches)
                self:purgeTempResources()
            end
        end
    end

    -- We're done, back to a single core
    if #self.subprocesses_pids == 0 then
        Device:enableCPUCores(1)
    end
end

function BookInfoManager:terminateBackgroundJobs()
    logger.dbg("terminating", #self.subprocesses_pids, "subprocesses")
    for i=1, #self.subprocesses_pids do
        FFIUtil.terminateSubProcess(self.subprocesses_pids[i])
    end
end

function BookInfoManager:isExtractingInBackground()
    return #self.subprocesses_pids > 0
end

function BookInfoManager:extractInBackground(files)
    if #files == 0 then
        return
    end

    -- Terminate any previous extraction background task that would be still running
    self:terminateBackgroundJobs()

    -- Close current handle on sqlite, so it's not shared by both processes
    -- (both processes will re-open one when needed)
    BookInfoManager:closeDbConnection()

    -- Define task that will be run in subprocess
    local task = function()
        logger.dbg("  BG extraction started")
        for idx = 1, #files do
            local filepath = files[idx].filepath
            local cover_specs = files[idx].cover_specs
            logger.dbg("  BG extracting:", filepath)
            self:extractBookInfo(filepath, cover_specs)
        end
        logger.dbg("  BG extraction done")
    end

    self.cleanup_needed = true -- so we will remove temporary cache directory created by subprocess

    -- If it's the first subprocess we're launching, enable 2 CPU cores
    if #self.subprocesses_pids == 0 then
        Device:enableCPUCores(2)
    end

    -- Run task in sub-process, and remember its pid
    local task_pid = FFIUtil.runInSubProcess(task)
    if not task_pid then
        logger.warn("Failed launching background extraction sub-process (fork failed)")
        return false -- let caller know it failed
    end
    -- No straight control flow exists for background task completion here, so we bump prevent
    -- counter on each task, and undo that inside collectSubprocesses() zombie reaper.
    UIManager:preventStandby()
    table.insert(self.subprocesses_pids, task_pid)
    self.subprocesses_last_added_time = time.now()

    -- We need to collect terminated jobs pids (so they do not stay "zombies"
    -- and fill linux processes table)
    -- We set a single scheduled action for that
    if not self.subprocesses_collector then -- there's not one already scheduled
        self.subprocesses_collector = true
        UIManager:scheduleIn(
            self.subprocesses_collect_interval,
            function()
                self:collectSubprocesses()
            end
        )
    end
    return true
end

-- Release only temporary resources (the background extraction crengine cache).
-- Deliberately does NOT touch the in-memory cover/metadata caches, so they can
-- survive across file-manager sessions (see CoverMenu:onCloseWidget()).
function BookInfoManager:purgeTempResources()
    if #self.subprocesses_pids > 0 then
        -- Some background extraction may still use our tmpcr3cache,
        -- cleanup will be dealt with by BookInfoManager:collectSubprocesses()
        self.delayed_cleanup = true
        return
    end
    if self.cleanup_needed then
        logger.dbg("Removing directory", self.tmpcr3cache)
        FFIUtil.purgeDir(self.tmpcr3cache)
        self.cleanup_needed = false
    end
end

-- Full cleanup: drop the in-memory caches too. Kept for callers that really
-- want that (explicit purge / settings changes), not for normal file-manager
-- close.
function BookInfoManager:cleanUp()
    self:clearMemoryCache()
    self:purgeTempResources()
end

local function findFilesInDir(path, recursive)
    local dirs = {path}
    local files = {}
    while #dirs ~= 0 do
        local new_dirs = {}
        -- handle each dir
        for __, d in pairs(dirs) do
            -- handle files in d
            for f in lfs.dir(d) do
                local fullpath = d.."/"..f
                local attributes = lfs.attributes(fullpath)
                -- Don't traverse hidden folders if we're not showing them
                if recursive and attributes.mode == "directory" and f ~= "." and f ~= ".." and (G_reader_settings:isTrue("show_hidden") or not util.stringStartsWith(f, ".")) then
                    table.insert(new_dirs, fullpath)
                -- Always ignore macOS resource forks, too.
                elseif attributes.mode == "file" and not util.stringStartsWith(f, "._") and DocumentRegistry:hasProvider(fullpath) then
                    table.insert(files, fullpath)
                end
            end
        end
        dirs = new_dirs
    end
    return files
end

-- Batch extraction
function BookInfoManager:extractBooksInDirectory(path, cover_specs)
    local Geom = require("ui/geometry")
    local TopContainer = require("ui/widget/container/topcontainer")
    local Trapper = require("ui/trapper")
    local Screen = require("device").screen

    local go_on = Trapper:confirm(_([[
This will extract metadata and cover images from books in the current directory.
Once extraction has started, you can abort at any moment by tapping on the screen.

Cover images will be saved with the adequate size for the current display mode.
If you later change display mode, they may need to be extracted again.

This extraction may take time and use some battery power: you may wish to keep your device plugged in.]]
    ), _("Cancel"), _("Continue"))
    if not go_on then
        return
    end

    local recursive = Trapper:confirm(_([[
Also extract book information from books in subdirectories?]]
    ),
        -- @translators Extract book information only for books in this directory.
        _("Here only"),
        -- @translators Extract book information for books in this directory as well as in subdirectories.
        _("Here and under"))

    local refresh_existing = Trapper:confirm(_([[
Do you want to refresh metadata and covers that have already been extracted?]]
    ), _("Don't refresh"), _("Refresh"))

    local prune = Trapper:confirm(_([[
If you have removed many books, or have renamed some directories, it is good to remove them from the cache database.

Do you want to prune the cache of removed books?]]
    ), _("Don't prune"), _("Prune"))

    Trapper:clear()

    local confirm_abort = function()
        return Trapper:confirm(_("Do you want to abort extraction?"), _("Don't abort"), _("Abort"))
    end

    -- Cancel any background job, before we launch new ones
    self:terminateBackgroundJobs()

    local info, completed
    if prune then
        local summary
        while true do
            info = InfoMessage:new{text = _("Pruning cache of removed books…")}
            UIManager:show(info)
            UIManager:forceRePaint()
            completed, summary = Trapper:dismissableRunInSubprocess(function()
                return self:removeNonExistantEntries()
            end, info)
            if not completed then
                if confirm_abort() then
                    return
                end
            else
                UIManager:close(info)
                info = InfoMessage:new{text = summary}
                UIManager:show(info)
                UIManager:forceRePaint()
                FFIUtil.sleep(2) -- Let the user see that
                break
            end
        end
        UIManager:close(info)
    end

    local files
    while true do
        info = InfoMessage:new{text = _("Looking for books to index…")}
        UIManager:show(info)
        UIManager:forceRePaint()
        completed, files = Trapper:dismissableRunInSubprocess(function()
            local filepaths = findFilesInDir(path, recursive)
            table.sort(filepaths)
            return filepaths
        end, info)
        if not completed then
            if confirm_abort() then
                return
            end
        elseif not files or #files == 0 then
            UIManager:close(info)
            info = InfoMessage:new{text = _("No books were found.")}
            UIManager:show(info)
            return
        else
            break
        end
    end
    UIManager:close(info)

    if refresh_existing then
        info = InfoMessage:new{text = T(N_("Found 1 book to index.", "Found %1 books to index.", #files), #files)}
        UIManager:show(info)
        UIManager:forceRePaint()
        FFIUtil.sleep(2) -- Let the user see that
    else
        local all_files = files
        while true do
            info = InfoMessage:new{text = T(_("Found %1 books.\nLooking for those not already present in the cache database…"), #all_files)}
            UIManager:show(info)
            UIManager:forceRePaint()
            FFIUtil.sleep(2) -- Let the user see that
            completed, files = Trapper:dismissableRunInSubprocess(function()
                files = {}
                for _, filepath in pairs(all_files) do
                    local bookinfo = self:getBookInfo(filepath)
                    local to_extract = not bookinfo
                    if bookinfo and cover_specs and not bookinfo.ignore_cover then
                        if bookinfo.cover_fetched then
                            if bookinfo.has_cover and BookInfoManager.isCachedCoverInvalid(bookinfo, cover_specs) then
                                to_extract = true
                            end
                        else
                            to_extract = true
                        end
                    end
                    if to_extract then
                        table.insert(files, filepath)
                    end
                end
                return files
            end, info)
            if not completed then
                if confirm_abort() then
                    return
                end
            elseif not files or #files == 0 then
                UIManager:close(info)
                info = InfoMessage:new{text = _("No books were found that need to be indexed.")}
                UIManager:show(info)
                return
            else
                break
            end
        end
        UIManager:close(info)
        info = InfoMessage:new{text = T(N_("Found 1 book to index.", "Found %1 books to index."), #files)}
        UIManager:show(info)
        UIManager:forceRePaint()
        FFIUtil.sleep(2) -- Let the user see that
    end
    UIManager:close(info)

    local nb_files = #files
    local nb_done = 0
    local nb_success = 0
    local i = 1

    -- We use a little hack to InfoMessage for a consistent height and
    -- fast refresh to avoid flicking
    info = InfoMessage:new{text = "dummy"}
    UIManager:show(info) -- but not yet painted
    local info_max_seen_height = 0
    local success

    while i <= nb_files do
        local filepath = files[i]
        local filename = FFIUtil.basename(filepath)

        local orig_moved_offset = info.movable:getMovedOffset()
        info:free()
        info.text = T(_("Indexing %1 / %2…\n\n%3"), i, nb_files, BD.filename(filename))
        info:init()
        local text_widget = table.remove(info.movable[1][1], 3)
        local text_widget_size = text_widget:getSize()
        if text_widget_size.h > info_max_seen_height then
            info_max_seen_height = text_widget_size.h
        end
        table.insert(info.movable[1][1], TopContainer:new{
            dimen = Geom:new{
                w = text_widget_size.w,
                h = info_max_seen_height,
            },
            text_widget
        })
        info.movable[1][1]._size = nil -- reset HorizontalGroup size
        info.movable:setMovedOffset(orig_moved_offset)
        info:paintTo(Screen.bb, 0,0)
        local d = info.movable[1].dimen
        Screen.refreshUI(Screen, d.x, d.y, d.w, d.h)

        completed, success = Trapper:dismissableRunInSubprocess(function()
            return self:extractBookInfo(filepath, cover_specs)
        end, info)
        if not completed then
            if confirm_abort() then
                break
            end
            -- Recreate the infomessage that was dismissed
            info = InfoMessage:new{text = "dummy"}
            info.movable:setMovedOffset(orig_moved_offset)
            UIManager:show(info) -- but not yet painted
            -- don't increment i, re-process the one we interrupted
        else
            nb_done = nb_done + 1
            if success then
                nb_success = nb_success + 1
            end
            i = i + 1
        end
    end
    UIManager:close(info)
    info = InfoMessage:new{text = T(_("Processed %1 / %2 books."), nb_done, nb_files) .. "\n" .. T(N_("One extracted successfully.", "%1 extracted successfully.", nb_success), nb_success)}
    UIManager:show(info)
end

function BookInfoManager.getCachedCoverSize(img_w, img_h, max_img_w, max_img_h)
    local scale_factor
    local width = math.floor(max_img_h * img_w / img_h + 0.5)
    if max_img_w >= width then
        max_img_w = width
        scale_factor = max_img_w / img_w
    else
        max_img_h = math.floor(max_img_w * img_h / img_w + 0.5)
        scale_factor = max_img_h / img_h
    end
    return max_img_w, max_img_h, scale_factor
end

function BookInfoManager.isCachedCoverInvalid(bookinfo, cover_specs)
    if not bookinfo.cover_w or not bookinfo.cover_h then -- no thumbnail yet
        return true
    end
    local img_w, img_h = bookinfo.cover_sizetag:match("(%d+)x(%d+)") -- original image
    if not img_w or not img_h then -- old or bad cover_sizetag
        return true
    end
    img_w, img_h = tonumber(img_w), tonumber(img_h)
    local max_img_w = cover_specs.max_cover_w
    local max_img_h = cover_specs.max_cover_h
    if img_w > max_img_w or img_h > max_img_h then -- original image bigger than placeholder
        local new_cover_w, new_cover_h = BookInfoManager.getCachedCoverSize(img_w, img_h, max_img_w, max_img_h)
        if new_cover_w > bookinfo.cover_w or new_cover_h > bookinfo.cover_h then -- bigger thumbnail needed
            return true
        end
    end
end

BookInfoManager:init()

return BookInfoManager
