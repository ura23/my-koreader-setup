-- v1.8 coverbrowser.koplugin/facecache.lua:
--   * probe key namespaces bumped (folder v4 -> v5, file v2f -> v3f): before
--     mosaicmenu v1.15 the fade of a finished book was lightened in place on
--     the *shared* cover bitmap, so a face built right after the book was
--     marked unread could hold a lightened cover under a non-faded key (folders
--     have no fade component in their key at all). Those entries are
--     indistinguishable from good ones by key, so the whole namespace is
--     retired instead of trying to spot them.
-- v1.7 coverbrowser.koplugin/facecache.lua:
--   * night mode is part of both probe keys (v4 / v2f): a face is stored
--     dithered and, in night mode, already inverted, because it is painted as
--     an icon and ImageWidget then skips its own night-mode inversion.
-- v1.6 coverbrowser.koplugin/facecache.lua:
--   * the RAM budget is 14 MiB: file tiles now share this cache with folder
--     faces.
--   * fileProbeKey(): scaled+dithered covers for file tiles (separate
--     namespace; the fade state is part of the key).
--   * folderProbeKey(): "v3" plus the software-dither tag; faces are stored
--     already dithered.
-- v1.5 coverbrowser.koplugin/facecache.lua:
--   * folder faces are now keyed by (first book, target box) only, with the
--     first book's mtime kept next to the entry (RAM) or in the file header
--     (disk). A valid face can therefore be found with one lfs.attributes()
--     instead of reading the book's SQLite row (~5.7 ms on the PW11), which
--     is what a folder tile used to need just to build its cache key.
--   * clearDisk() drops the on-disk faces together with the cover DB.
-- v1.4 coverbrowser.koplugin/facecache.lua:
--   * disk backing (facediskcache.lua): a memory miss now checks the on-disk
--     scaled cover before rebuilding it, and every newly scaled cover is
--     queued for an idle write. First visit to a folder after a restart reads
--     a few ms instead of decompressing + rescaling (~40 ms cold on the PW11).
--   * writes are deferred (one file per 0.7 s tick) so a page build never
--     waits for flash IO; the disk cache has its own 32 MiB budget.
-- v1.3 coverbrowser.koplugin/facecache.lua:
--   * raised the budget to 10 MiB / 64 entries: the default 4 MiB could not
--     hold the 23 folder covers of a typical top-level library (≈4.4 MB), so
--     the cache thrashed (16 hits / 47 misses on the device run). Folder
--     covers are the only entries here, so 10 MiB covers ~50 of them.
-- v1.2 coverbrowser.koplugin/facecache.lua:
--   * repurposed from "composited tile" to "scaled cover": a fully composed
--     tile is a theme-dependent snapshot (in the emulator's software night
--     mode the whole tile inverts as one image, unlike a live widget tree), so
--     only the expensive, theme-independent part is cached now: the
--     downscaled cover blitbuffer. Frame / count badge / strips / rounded
--     corners are drawn by the live widget tree again.
--   * API simplified to get(key) -> Blitbuffer and put(key, bb).
-- v1.1 coverbrowser.koplugin/facecache.lua:
--   * folderKey(): normalize every field to a plain string. SQLite integers
--     (filemtime, cover_w/h, ...) come back as cdata under LuaJIT, and
--     table.concat() rejects cdata: "invalid value (cdata) at index 2".
-- v1.0 coverbrowser.koplugin/facecache.lua:
--   * LRU cache of *composited* folder-cover tiles (cover + frame + count
--     badge + spine strips + optionally baked rounded corners), keyed by the
--     folder's first book, its mtime, the cover sizetag and the decoration
--     options. Building such a tile costs ~10-15 ms (ImageWidget scaling +
--     TextWidget layout), while a cache hit is a single blitbuffer lookup.
--   * bounded by bytes (not by entry count): a landscape tile is ~200 KB, so
--     the limit is expressed in memory, with a hard item cap as a safety net.
--   * eviction only drops our reference and NEVER free()s the blitbuffer: a
--     live MosaicMenuItem may still be painting it (same rule as the in-memory
--     cover cache in bookinfomanager.lua). The FFI finalizer reclaims it once
--     the last widget is gone.
local logger = require("logger")
local UIManager = require("ui/uimanager")
local FaceDiskCache = require("facediskcache")

-- Writes are deferred: a page build must not wait for flash IO. One file takes
-- ~18 ms on the PW11, so one per tick keeps the blocking share low without
-- stretching the queue too far.
local DISK_FLUSH_DELAY_S = 0.7
local DISK_FLUSH_BATCH = 1

local FaceCache = {
    -- ~70 landscape covers. Folder covers and file tiles share this cache, so
    -- this is enough for a large top-level library plus one open folder;
    -- together with the 12 MiB cover cache it keeps the browser's total image
    -- cache at ~26 MiB.
    max_bytes = 14 * 1024 * 1024,
    max_items = 64,

    entries = {},   -- key -> { bb = Blitbuffer, bytes = n }
    order = {},     -- LRU list of keys, oldest first
    total_bytes = 0,
    hits = 0,       -- memory hits
    misses = 0,     -- nothing in memory and nothing on disk
    disk_hits = 0,
    disk_queue = nil,
    disk_scheduled = false,
}

-- Approximate RAM taken by one cached entry. 8bpp buffers (the Kindle case)
-- have one byte per pixel, so stride * height is the buffer size.
local function entryBytes(entry)
    local bb = entry and entry.bb
    if not bb then return 1024 end
    local stride = tonumber(bb.stride) or bb:getWidth()
    return stride * bb:getHeight() + 1024 -- + table/geom overhead
end

local function removeKey(self, key)
    local entry = self.entries[key]
    if not entry then return end
    self.entries[key] = nil
    self.total_bytes = self.total_bytes - (entry.bytes or entryBytes(entry))
    for i = #self.order, 1, -1 do
        if self.order[i] == key then
            table.remove(self.order, i)
            break
        end
    end
end

-- Stable cache key. Every field that can change the *scaled cover* must be part
-- of it (source identity, source size, target box). Decoration options are
-- deliberately NOT part of it: they are applied by the live widget tree.
-- NOTE: values coming from SQLite (filemtime, cover_w/h, ...) are cdata
-- numbers under LuaJIT and table.concat() rejects them, so everything is
-- normalized to a plain string first.
local function keyPart(value)
    if value == nil then return "" end
    local value_type = type(value)
    if value_type == "cdata" then
        local n = tonumber(value)
        if n then return tostring(n) end
        return tostring(value)
    elseif value_type == "boolean" then
        return value and "1" or "0"
    end
    return tostring(value)
end

function FaceCache.folderKey(parts)
    return table.concat({
        keyPart(parts.book),
        keyPart(parts.mtime),
        keyPart(parts.sizetag),
        keyPart(parts.cover_w),
        keyPart(parts.cover_h),
        keyPart(parts.max_w),
        keyPart(parts.max_h),
    }, "|")
end

-- Probe key for the fast folder-tile path: only what is known without the
-- book's DB row. The first book's mtime is validated separately (RAM entry or
-- file header), so a stale face is still a miss.
-- night: faces are stored dithered and, in night mode, already inverted (a
-- cached face is painted as an icon, so ImageWidget skips its own night-mode
-- inversion), which makes the mode part of the key.
function FaceCache.folderProbeKey(book, max_w, max_h, dither, night)
    return table.concat({
        "v5",
        keyPart(book),
        keyPart(max_w),
        keyPart(max_h),
        dither and "d" or "n",
        night and "N" or "D",
    }, "|")
end

-- Probe key for a file tile: the same scaled cover as a folder face, but kept
-- in a separate namespace because a finished book may be cached faded.
-- faded: the tile is painted with the "lighten finished books" overlay.
function FaceCache.fileProbeKey(book, max_w, max_h, dither, faded, night)
    return table.concat({
        "v3f",
        faded and "f" or "r",
        keyPart(book),
        keyPart(max_w),
        keyPart(max_h),
        dither and "d" or "n",
        night and "N" or "D",
    }, "|")
end

-- Insert into the memory LRU (no disk write). mtime is the first book's mtime
-- for folder faces (used to validate the probe key) and nil for plain keys.
function FaceCache:_storeMemory(key, bb, mtime)
    if self.entries[key] then
        removeKey(self, key)
    end
    local entry = { bb = bb, mtime = tonumber(mtime) }
    entry.bytes = entryBytes(entry)
    self.entries[key] = entry
    self.order[#self.order + 1] = key
    self.total_bytes = self.total_bytes + entry.bytes

    -- Evict oldest entries until both limits are satisfied. Keep at least one
    -- entry: dropping a just-built tile that is about to be painted would make
    -- the cache useless on screens with a single huge tile.
    while #self.order > 1
            and (#self.order > self.max_items or self.total_bytes > self.max_bytes) do
        removeKey(self, self.order[1])
    end
    if self.total_bytes < 0 then self.total_bytes = 0 end
end

function FaceCache:get(key)
    local entry = self.entries[key]
    if entry then
        self.hits = self.hits + 1
        -- Touch for LRU.
        for i = #self.order, 1, -1 do
            if self.order[i] == key then
                table.remove(self.order, i)
                break
            end
        end
        self.order[#self.order + 1] = key
        return entry.bb
    end

    -- Memory miss: a previously scaled cover may already be on disk.
    local from_disk = FaceDiskCache.load(key)
    if from_disk then
        self.disk_hits = self.disk_hits + 1
        self:_storeMemory(key, from_disk)
        return from_disk
    end

    self.misses = self.misses + 1
    return nil
end

-- Fast path for folder tiles: the key is (first book, target box), so no DB
-- read is needed. A face whose stored mtime differs from the current one is
-- stale: drop the buffer and report a miss (the caller rebuilds and overwrites).
function FaceCache:getFolderFace(key, mtime)
    mtime = tonumber(mtime)
    if not mtime then return nil end
    local entry = self.entries[key]
    if entry then
        if entry.mtime == mtime then
            self.hits = self.hits + 1
            for i = #self.order, 1, -1 do
                if self.order[i] == key then
                    table.remove(self.order, i)
                    break
                end
            end
            self.order[#self.order + 1] = key
            return entry.bb
        end
        removeKey(self, key)
    end

    local from_disk, disk_mtime = FaceDiskCache.loadFolder(key)
    if from_disk then
        if disk_mtime == mtime then
            self.disk_hits = self.disk_hits + 1
            self:_storeMemory(key, from_disk, mtime)
            return from_disk
        end
        from_disk:free() -- stale file; a rebuild will overwrite it
    end

    self.misses = self.misses + 1
    return nil
end

function FaceCache:putFolderFace(key, bb, mtime)
    if not bb then return end
    self:_storeMemory(key, bb, mtime)
    self:_queueDisk(key, bb, mtime)
end

-- Queue a disk write; the page build itself never waits for flash IO.
function FaceCache:_queueDisk(key, bb, mtime)
    if not self.disk_queue then self.disk_queue = {} end
    if self.disk_queue[key] then return end
    self.disk_queue[key] = { bb = bb, mtime = mtime }
    if self.disk_scheduled then return end
    self.disk_scheduled = true
    UIManager:scheduleIn(DISK_FLUSH_DELAY_S, function()
        FaceCache:_flushDisk()
    end)
end

function FaceCache:_flushDisk()
    self.disk_scheduled = false
    local queue = self.disk_queue
    if not queue then return end
    local written = 0
    while written < DISK_FLUSH_BATCH do
        local key, entry
        for k, v in pairs(queue) do
            key, entry = k, v
            break
        end
        if not key then break end
        queue[key] = nil
        if entry.mtime ~= nil then
            FaceDiskCache.storeFolder(key, entry.bb, entry.mtime)
        else
            FaceDiskCache.store(key, entry.bb)
        end
        written = written + 1
    end
    if next(queue) then
        self.disk_scheduled = true
        UIManager:scheduleIn(DISK_FLUSH_DELAY_S, function()
            FaceCache:_flushDisk()
        end)
    end
end

function FaceCache:put(key, bb)
    if not bb then return end
    self:_storeMemory(key, bb, nil)
    self:_queueDisk(key, bb, nil)
end

-- Drop all memory references (no free(): visible items may still use them).
-- The disk cache is deliberately kept: it is keyed by source + geometry, so a
-- later session can reuse it.
function FaceCache:clear()
    self.entries = {}
    self.order = {}
    self.total_bytes = 0
    logger.dbg("FaceCache: cleared")
end

function FaceCache:clearDisk()
    FaceDiskCache.clear()
    self:clear()
end

function FaceCache:getStats()
    local stats = {
        tiles = #self.order,
        bytes = self.total_bytes,
        max_bytes = self.max_bytes,
        max_items = self.max_items,
        hits = self.hits,
        misses = self.misses,
        disk_hits = self.disk_hits,
    }
    if FaceDiskCache and FaceDiskCache.getStats then
        stats.disk = FaceDiskCache:getStats()
    end
    return stats
end

return FaceCache