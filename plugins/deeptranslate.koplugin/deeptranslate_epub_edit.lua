-- Version 1.1 - EPUB-рерайтер для deeptranslate.koplugin (вставка перекладу в текст книги).
-- Адаптовано з foot-cream.koplugin/metric_epub.lua: pure Lua, libarchive, глобальна
-- заміна поверхневого тексту в HTML-главах, байт-точний backup для revert-all.
-- 1.1: перейменовано з deeptranslate_edit.lua; чисті string-хелпери винесено в
--      deeptranslate_edit_helper.lua (replace/gloss з фіксованим плейсхолдером).
--
--   M.apply(epub_path, record_path, reps, opts) -> "OK:<n>" | "OK:0" | "ERROR:<msg>"
--   M.revert(epub_path, record_path)            -> "OK"     | "ERROR:<msg>"
--   M.is_converted(epub_path, record_path)      -> bool
--   M.has_inprogress(epub_path, record_path)    -> bool
--
-- reps: масив { from = "...", to = "..." }.

local Archiver = require("ffi/archiver")
local lfs      = require("libs/libkoreader-lfs")
local EditHelper = require("deeptranslate_edit_helper")

local M = {}

local HTML_EXTS = { xhtml = true, html = true, htm = true }

-- Is this zip entry an (X)HTML document we should rewrite?
local function is_html(name, data)
    local ext = (name:match("%.([%a]+)$") or ""):lower()
    if HTML_EXTS[ext] then return true end
    if data then
        local head = data:sub(1, 2048):lower()
        return head:find("<html", 1, true) ~= nil
            or head:find("<!doctype html", 1, true) ~= nil
    end
    return false
end

local function file_exists(p)
    local f = p and io.open(p, "rb")
    if f then f:close(); return true end
    return false
end

local function copy_file(src, dst)
    local fi = io.open(src, "rb")
    if not fi then return false end
    local fo = io.open(dst, "wb")
    if not fo then fi:close(); return false end
    while true do
        local chunk = fi:read(8192)
        if not chunk then break end
        fo:write(chunk)
    end
    fi:close()
    fo:close()
    return true
end

local function files_identical(a, b)
    local fa = io.open(a, "rb"); if not fa then return false end
    local fb = io.open(b, "rb"); if not fb then fa:close(); return false end
    local da = fa:read("*a"); fa:close()
    local db = fb:read("*a"); fb:close()
    return da == db
end

-- ── record ────────────────────────────────────────────────────────────────────
local function write_record(path, rec)
    local f = io.open(path, "w")
    if not f then return false end
    f:write("return {\n")
    f:write(string.format("  backup = %q,\n", rec.backup))
    if rec.size then f:write(string.format("  size = %d,\n", rec.size)) end
    f:write("  inserts = {\n")
    for _, ins in ipairs(rec.inserts or {}) do
        f:write(string.format("    { from = %q, to = %q },\n", ins.from or "", ins.to or ""))
    end
    f:write("  },\n}\n")
    f:close()
    return true
end

local function read_record(path)
    local chunk = loadfile(path)
    if not chunk then return nil end
    local ok, rec = pcall(chunk)
    if ok and type(rec) == "table" then return rec end
    return nil
end

-- ── apply ─────────────────────────────────────────────────────────────────────
function M.apply(epub_path, record_path, reps, opts)
    if not reps or #reps == 0 then return "OK:0" end
    local append_mode = opts and opts.append

    -- Work on a local copy with XML-escaped destinations (avoid mutating the
    -- caller's reps, which could be reused on retry → double-escaping).
    local esc_reps = {}
    for _, rep in ipairs(reps) do
        esc_reps[#esc_reps + 1] = { from = rep.from, to = EditHelper.xml_escape(rep.to) }
    end
    reps = esc_reps

    -- Apply longest `from` first.
    table.sort(reps, function(a, b) return #a.from > #b.from end)

    -- Read every entry into memory, preserving order.
    local reader = Archiver.Reader:new()
    if not reader:open(epub_path) then return "ERROR:cannot open epub" end
    local order, content = {}, {}
    for entry in reader:iterate() do
        if entry.mode == "file" then
            local data = reader:extractToMemory(entry.path)
            if not data then reader:close(); return "ERROR:read failed: " .. tostring(entry.path) end
            order[#order + 1] = entry.path
            content[entry.path] = data
        end
    end
    reader:close()

    -- Apply replacements to html/xhtml entries.
    local modified, changed = {}, {}
    for _, name in ipairs(order) do
        if is_html(name, content[name]) then
            local text, total
            if append_mode then
                -- Gloss mode (two-phase: placeholder then gloss, so a shorter
                -- rep can't re-match inside an earlier rep's glossed span).
                text, total = EditHelper.apply_gloss(content[name], reps)
            else
                text, total = EditHelper.apply_replace(content[name], reps)
            end
            if total > 0 then
                modified[name] = text
                changed[#changed + 1] = name
            end
        end
    end
    if #changed == 0 then return "OK:0" end

    -- Probe write access before creating any backup/record.
    local probe = epub_path .. ".deeptranslate_wtest"
    local pf = io.open(probe, "wb")
    if not pf then return "ERROR:cannot convert — the book's folder is read-only" end
    pf:close(); os.remove(probe)

    -- Merge inserts into the existing record (accumulation); back up only once.
    local old = read_record(record_path)
    local backup_path = old and old.backup
    local inserts = {}
    for _, ins in ipairs((old and old.inserts) or {}) do inserts[#inserts + 1] = ins end
    for _, rep in ipairs(reps) do
        inserts[#inserts + 1] = { from = rep.from, to = rep.to }
    end
    if not backup_path or not file_exists(backup_path) then
        backup_path = record_path .. ".orig"
        if not copy_file(epub_path, backup_path) then return "ERROR:cannot write backup" end
    end

    -- Write the record FIRST (incomplete: no size yet), then the in-progress marker.
    write_record(record_path, { backup = backup_path, inserts = inserts })
    local marker = record_path .. ".inprogress"
    local mf = io.open(marker, "w"); if mf then mf:write("1"); mf:close() end

    -- Write the new epub: mimetype first and STORED, everything else deflated.
    local tmp = epub_path .. ".deeptranslate_tmp"
    local writer = Archiver.Writer:new()
    if not writer:open(tmp, "epub") then
        os.remove(marker); os.remove(record_path)
        return "ERROR:cannot open writer"
    end
    writer:setZipCompression("store")
    if content["mimetype"] then
        writer:addFileFromMemory("mimetype", content["mimetype"])
    end
    writer:setZipCompression("deflate")
    for _, name in ipairs(order) do
        if name ~= "mimetype" then
            writer:addFileFromMemory(name, modified[name] or content[name])
        end
    end
    writer:close()

    if not os.rename(tmp, epub_path) then
        os.remove(marker); os.remove(tmp)
        os.remove(record_path)
        return "ERROR:cannot replace epub"
    end

    local attr = lfs.attributes(epub_path)
    write_record(record_path, {
        backup = backup_path, inserts = inserts, size = attr and attr.size,
    })
    os.remove(marker)
    return "OK:" .. #changed
end

-- ── revert ────────────────────────────────────────────────────────────────────
function M.revert(epub_path, record_path)
    local rec = read_record(record_path)
    if not rec then return "ERROR:no patch record found" end
    local backup = rec.backup
    if not file_exists(backup) then return "ERROR:no patch record found" end

    if rec.size then
        local attr = lfs.attributes(epub_path)
        if not attr or attr.size ~= rec.size then
            return "ERROR:file changed since insertion — refusing to revert"
        end
    end

    local tmp = epub_path .. ".deeptranslate_tmp"
    if not copy_file(backup, tmp) then
        if files_identical(epub_path, backup) then
            os.remove(backup); os.remove(record_path)
            os.remove(record_path .. ".inprogress")
            return "OK"
        end
        return "ERROR:cannot stage restore"
    end
    if not os.rename(tmp, epub_path) then os.remove(tmp); return "ERROR:cannot replace epub" end

    os.remove(backup)
    os.remove(record_path)
    os.remove(record_path .. ".inprogress")
    return "OK"
end

function M.is_converted(epub_path, record_path)
    local rec = read_record(record_path)
    if not rec or not rec.backup then return false end
    return file_exists(rec.backup)
end

function M.has_inprogress(epub_path, record_path)
    return file_exists(record_path .. ".inprogress")
end

return M
