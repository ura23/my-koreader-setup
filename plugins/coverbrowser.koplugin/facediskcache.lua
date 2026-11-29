-- v1.2 coverbrowser.koplugin/facediskcache.lua:
--   * FCB2 header for folder faces: the file name is derived from (first book,
--     target box) only, and the first book's mtime is stored in the header, so
--     a lookup needs one lfs.attributes() instead of the book's DB row.
--   * clear() drops all files when the cover DB is deleted.
-- v1.1 coverbrowser.koplugin/facediskcache.lua:
--   * file/byte counters are now maintained on every store (stat before and
--     after the atomic rename), and the first load of a session sweeps the
--     directory once. Before, the counters were only filled by the sweep,
--     which runs at the first store - so the log showed "1 files / 0.16 MB"
--     after writing 23, and "0 files" in a read-only session.
-- v1.0 coverbrowser.koplugin/facediskcache.lua:
--   * Disk backing for facecache.lua: stores the *scaled folder-cover*
--     bitmaps, so the first visit to a folder after an app restart does not
--     have to decompress and rescale the cover again. On the PW11 a cold
--     folder tile costs ~40 ms (decode + MuPDF scale + widget tree); reading
--     the scaled buffer back is a few ms.
--   * The key (first book + mtime + sizetag + target geometry) is stored in the
--     file header, so a stale entry, a hash collision or a truncated file is a
--     miss - never a wrong cover.
--   * Only bitmaps that can be reproduced exactly from (w, h, type, stride)
--     are stored: no rotated, inverted or non-derivable-stride buffers.
--   * Writes are atomic (.tmp + rename) and are driven by a queue in
--     facecache.lua, so a page build never waits for flash IO.
--   * Bounded by bytes (32 MiB), swept once per session, oldest files first.
local Blitbuffer = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local ffi = require("ffi")

local M = {
    MAGIC = "FCB1",
    MAGIC2 = "FCB2", -- folder face with validation metadata (first-book mtime)
    MAX_BYTES = 32 * 1024 * 1024,
    MAX_ENTRY_BYTES = 4 * 1024 * 1024,

    _dir = nil,
    _swept = false,
    _hits = 0,
    _misses = 0,
    _puts = 0,
    _errors = 0,
    _bytes = 0,
    _files = 0,
}

-- Resolved lazily: the data dir may not be usable on every platform, and a
-- missing cache must never break the browser.
local function dir()
    if M._dir ~= nil then return M._dir or nil end
    local ok, base = pcall(function() return DataStorage:getDataDir() end)
    if not ok or type(base) ~= "string" or base == "" then
        M._dir = false
        return nil
    end
    local d = base .. "/cache/coverbrowser_faces"
    if lfs.attributes(d, "mode") ~= "directory" then
        pcall(lfs.mkdir, base .. "/cache")
        pcall(lfs.mkdir, d)
    end
    if lfs.attributes(d, "mode") ~= "directory" then
        M._dir = false
        return nil
    end
    M._dir = d
    return d
end

-- djb2 over the key. Multiplication/addition only (LuaJIT is Lua 5.1, no xor
-- operator); the intermediate stays below 2^53, so it is exact in a double.
-- A collision is caught by the key stored in the header.
local function keyFor(key)
    local h = 5381
    for i = 1, #key do
        h = (h * 33 + key:byte(i)) % 4294967296
    end
    return string.format("%08x_%d", h, #key)
end

local function pathFor(key)
    local d = dir()
    if not d then return nil end
    return d .. "/" .. keyFor(key) .. ".fcb"
end

function M.store(key, bb)
    return M._storeWith(key, bb, M.MAGIC, "")
end

-- Folder face with the first book's mtime in the header. The file name only
-- depends on (book, target box), so a lookup needs no DB row; the mtime is
-- validated by the caller.
function M.storeFolder(key, bb, mtime)
    return M._storeWith(key, bb, M.MAGIC2, tostring(tonumber(mtime) or 0))
end

function M._storeWith(key, bb, magic, extra)
    if type(key) ~= "string" or key == "" or not bb then return false end
    local p = pathFor(key)
    if not p then return false end
    local ok, err = pcall(function()
        local w, h = bb:getWidth(), bb:getHeight()
        local stride = tonumber(bb.stride)
        local btype = tonumber(bb:getType())
        if not (w and h and stride and btype) or w <= 0 or h <= 0 then
            error("unusable blitbuffer")
        end
        -- The reader rebuilds the buffer from (w, h, type, stride) alone, so
        -- anything else (rotation, inversion, padded/viewport stride) must not
        -- be written at all.
        local bpp = Blitbuffer.TYPE_TO_BPP and Blitbuffer.TYPE_TO_BPP[btype]
        if not bpp then error("unknown buffer type") end
        if tonumber(bb.pixel_stride) ~= math.floor(stride * 8 / bpp) then
            error("non-derivable pixel stride")
        end
        if (bb.getRotation and bb:getRotation() or 0) ~= 0 then error("rotated") end
        if (bb.getInverse and bb:getInverse() or 0) ~= 0 then error("inverted") end
        local bytes = stride * h
        if bytes <= 0 or bytes > M.MAX_ENTRY_BYTES then error("too large") end

        local tmp = p .. ".tmp"
        local old = lfs.attributes(p)
        local f = assert(io.open(tmp, "wb"))
        local header = string.format("%s %d %d %d %d %d %d\n",
            magic, w, h, stride, btype, #key, #extra)
        if not f:write(header) or not f:write(key) or not f:write("\n")
                or not f:write(extra) or not f:write("\n")
                or not f:write(ffi.string(bb.data, bytes)) then
            f:close()
            error("short write")
        end
        f:close()
        os.remove(p)
        assert(os.rename(tmp, p))
        -- Keep the file/byte counters exact without waiting for the (once per
        -- session) sweep; a replaced file only changes the byte total.
        local new = lfs.attributes(p)
        local old_bytes = old and tonumber(old.size) or 0
        local new_bytes = new and tonumber(new.size) or 0
        if not old and new then
            M._files = M._files + 1
        end
        M._bytes = math.max(0, M._bytes + new_bytes - old_bytes)
    end)
    if ok then
        M._puts = M._puts + 1
        M:maybeSweep()
    else
        M._errors = M._errors + 1
        logger.warn("FaceDiskCache: store failed:", err)
    end
    return ok
end

function M.load(key)
    local bb = M._loadWith(key, M.MAGIC)
    return bb
end

-- Returns the bitmap and the stored first-book mtime (nil on a miss).
function M.loadFolder(key)
    local bb, extra = M._loadWith(key, M.MAGIC2)
    if not bb then return nil end
    return bb, tonumber(extra)
end

function M._loadWith(key, magic_wanted)
    if type(key) ~= "string" or key == "" then return nil end
    -- First use in a session: scan the directory once, so the stats in the
    -- stats show the real file count/bytes even when nothing is written.
    M:maybeSweep()
    local p = pathFor(key)
    if not p then return nil end
    local result, extra = nil, nil
    local ok, err = pcall(function()
        local f = io.open(p, "rb")
        if not f then return end
        local header = f:read("*l")
        if not header then f:close(); return end
        local magic, w, h, stride, btype, klen, elen =
            header:match("^(%S+) (%d+) (%d+) (%d+) (%d+) (%d+) (%d+)$")
        if magic ~= magic_wanted then f:close(); return end
        w, h, stride, btype, klen, elen =
            tonumber(w), tonumber(h), tonumber(stride), tonumber(btype),
            tonumber(klen), tonumber(elen)
        if not (w and h and stride and btype and klen and elen)
                or w <= 0 or h <= 0 or klen ~= #key then
            f:close()
            return
        end
        local stored_key = f:read(klen)
        f:read(1) -- the newline after the key
        local stored_extra = f:read(elen)
        f:read(1) -- the newline after the extra field
        local want = stride * h
        if not stored_key or stored_key ~= key or not stored_extra
                or want <= 0 or want > M.MAX_ENTRY_BYTES then
            f:close()
            return
        end
        local data = f:read(want)
        f:close()
        if not data or #data ~= want then return end
        local out = Blitbuffer.new(w, h, btype, nil, stride)
        if not out then return end
        ffi.copy(out.data, data, want)
        result, extra = out, stored_extra
    end)
    if result then
        M._hits = M._hits + 1
        return result, extra
    end
    M._misses = M._misses + 1
    if not ok then
        M._errors = M._errors + 1
        logger.warn("FaceDiskCache: load failed:", err)
    end
    return nil
end

-- Enforce the byte budget, oldest files first, and clean up half-written
-- temporaries. Runs at most once per session (the first successful store).
function M.sweep()
    local d = dir()
    if not d then return end
    local ok, err = pcall(function()
        local files = {}
        local total = 0
        for name in lfs.dir(d) do
            if name ~= "." and name ~= ".." then
                local path = d .. "/" .. name
                local attr = lfs.attributes(path)
                if attr and attr.mode == "file" then
                    if name:sub(-4) == ".tmp" then
                        pcall(os.remove, path)
                    else
                        local size = tonumber(attr.size) or 0
                        files[#files + 1] = {
                            path = path,
                            size = size,
                            mtime = tonumber(attr.modification) or 0,
                        }
                        total = total + size
                    end
                end
            end
        end
        M._files = #files
        M._bytes = total
        if total <= M.MAX_BYTES then return end
        table.sort(files, function(a, b) return a.mtime < b.mtime end)
        for i = 1, #files do
            if total <= math.floor(M.MAX_BYTES * 0.75) then break end
            pcall(os.remove, files[i].path)
            total = total - files[i].size
            M._files = M._files - 1
        end
        M._bytes = math.max(0, total)
    end)
    if not ok then
        logger.warn("FaceDiskCache: sweep failed:", err)
    end
end

function M:maybeSweep()
    if self._swept then return end
    self._swept = true
    self:sweep()
end

-- Drop every stored face (used when the cover DB is deleted: the covers are
-- about to be re-extracted, so the old files must not be reused).
function M.clear()
    local d = dir()
    if not d then return end
    local ok, err = pcall(function()
        for name in lfs.dir(d) do
            if name ~= "." and name ~= ".." then
                pcall(os.remove, d .. "/" .. name)
            end
        end
        M._files = 0
        M._bytes = 0
        M._swept = true
    end)
    if not ok then
        logger.warn("FaceDiskCache: clear failed:", err)
    end
end

function M:getStats()
    return {
        hits = self._hits,
        misses = self._misses,
        puts = self._puts,
        errors = self._errors,
        files = self._files,
        bytes = self._bytes,
        max_bytes = self.MAX_BYTES,
    }
end

return M
