-- Version 1.0 - FB2-рерайтер для deeptranslate.koplugin (вставка перекладу в текст книги).
-- Аналог deeptranslate_epub_edit.lua, але для одиночного XML-файлу FictionBook:
-- без libarchive (чистий Lua io/os — повністю тестується поза KOReader),
-- байт-точний backup для revert-all.
--
--   M.apply(fb2_path, record_path, reps, opts) -> "OK:<n>" | "OK:0" | "ERROR:<msg>"
--   M.revert(fb2_path, record_path)            -> "OK"     | "ERROR:<msg>"
--   M.is_converted(fb2_path, record_path)      -> bool
--   M.has_inprogress(fb2_path, record_path)    -> bool
--
-- reps: масив { from = "...", to = "..." }.
-- Обмеження v1: лише UTF-8 (з/без BOM); фрази, розбиті інлайн-тегами
-- (напр. `Крок <emphasis>вперед</emphasis>`), не зіставляються — як в EPUB.

local EditHelper = require("deeptranslate_edit_helper")

local M = {}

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

-- Pure-Lua size (no lfs dependency, so the whole .fb2 path is testable offline).
local function file_size(p)
    local f = io.open(p, "rb")
    if not f then return nil end
    local size = f:seek("end")
    f:close()
    return size
end

-- Atomically replace `dst` with `src`. os.rename is an atomic overwrite on
-- POSIX (the device), but on Windows it refuses to replace an existing file,
-- so fall back to remove+rename (this module is pure Lua to stay testable
-- offline; the original is always recoverable from the record backup).
local function rename_replace(src, dst)
    if os.rename(src, dst) then return true end
    os.remove(dst)
    return os.rename(src, dst)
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

-- ── segmentize ────────────────────────────────────────────────────────────────
-- Elements whose content must never be rewritten (metadata / embedded base64).
local PROTECTED_TAGS = { description = true, binary = true }

-- Split FB2 XML into ordered segments. <description>/<binary> elements plus
-- comments, PIs and doctype are returned as single atomic segments (content is
-- never split), so replacements below never touch their text. Everything else
-- is split at tag boundaries into plain text runs (which get rewritten) and
-- tag segments (kept verbatim). A source phrase can't span two text runs that
-- are separated by a tag, so rewriting per-run is equivalent to a whole-string
-- match (which also could not cross tags) — and it keeps <description>/<binary>
-- safely out of reach.
local function segmentize(xml)
    local segs = {}
    local pos = 1
    local n = #xml
    while pos <= n do
        local lt = xml:find("<", pos, true)
        if not lt then
            if pos <= n then segs[#segs + 1] = { text = xml:sub(pos) } end
            break
        end
        if lt > pos then
            segs[#segs + 1] = { text = xml:sub(pos, lt - 1) }
        end

        local c = xml:sub(lt + 1, lt + 1)
        if c == "?" then
            -- XML declaration / processing instruction: ends at '?>'.
            local e = xml:find("?>", lt + 2, true)
            if not e then segs[#segs + 1] = { text = xml:sub(lt) } break end
            segs[#segs + 1] = { text = xml:sub(lt, e + 1) }
            pos = e + 2
        elseif c == "!" then
            -- Comment / CDATA / doctype.
            local close_pat
            if xml:sub(lt + 1, lt + 3) == "!--" then
                close_pat = "-->"
            elseif xml:sub(lt + 1, lt + 8) == "![CDATA[" then
                close_pat = "]]>"
            else
                close_pat = ">"
            end
            local e = xml:find(close_pat, lt + 2, true)
            if not e then segs[#segs + 1] = { text = xml:sub(lt) } break end
            segs[#segs + 1] = { text = xml:sub(lt, e + #close_pat - 1) }
            pos = e + #close_pat
        else
            local _, name_end, name = xml:find("<([%a_][%w_%-%.]*)", lt)
            if not name then
                -- Literal '<' in text (e.g. "a < b"): keep the char and rescan.
                segs[#segs + 1] = { text = "<" }
                pos = lt + 1
            else
                local gt = xml:find(">", name_end + 1, true)
                if not gt then segs[#segs + 1] = { text = xml:sub(lt) } break end
                local self_closing = xml:sub(gt - 1, gt - 1) == "/"
                if PROTECTED_TAGS[name] and not self_closing then
                    local close_start = xml:find("</" .. name, gt + 1, true)
                    local close_gt
                    if close_start then
                        close_gt = xml:find(">", close_start + 2 + #name, true)
                    end
                    if close_gt then
                        segs[#segs + 1] = { protected = true, text = xml:sub(lt, close_gt) }
                        pos = close_gt + 1
                    else
                        -- Unbalanced element: keep the remainder untouched.
                        segs[#segs + 1] = { protected = true, text = xml:sub(lt) }
                        break
                    end
                else
                    segs[#segs + 1] = { text = xml:sub(lt, gt) }
                    pos = gt + 1
                end
            end
        end
    end
    return segs
end

-- ── apply ─────────────────────────────────────────────────────────────────────
function M.apply(fb2_path, record_path, reps, opts)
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

    local f = io.open(fb2_path, "rb")
    if not f then return "ERROR:cannot open fb2" end
    local xml = f:read("*a")
    f:close()
    if not xml or xml == "" then return "ERROR:empty fb2 file" end

    -- Encoding: v1 handles UTF-8 only (with or without BOM). Others would
    -- corrupt on rewrite with a UTF-8 translation inserted.
    local had_bom = xml:sub(1, 3) == "\239\187\191"
    local decl = xml:sub((had_bom and 4 or 1))
        :match("^%s*<%?xml[^>]-encoding=%s*['\"]([^'\"]+)['\"]")
    if decl and decl:gsub("[-_]", ""):upper() ~= "UTF8" then
        return "ERROR:unsupported encoding: " .. decl
    end

    -- Rewrite only the text runs outside <description>/<binary>.
    local segments = segmentize(xml)
    local total = 0
    for _, seg in ipairs(segments) do
        if not seg.protected and seg.text:find("%S") then
            local new_text, n
            if append_mode then
                new_text, n = EditHelper.apply_gloss(seg.text, reps)
            else
                new_text, n = EditHelper.apply_replace(seg.text, reps)
            end
            if n > 0 then
                seg.text = new_text
                total = total + n
            end
        end
    end
    if total == 0 then return "OK:0" end

    local parts = {}
    for _, seg in ipairs(segments) do parts[#parts + 1] = seg.text end
    local new_xml = table.concat(parts)

    -- Probe write access before creating any backup/record.
    local probe = fb2_path .. ".deeptranslate_wtest"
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
        if not copy_file(fb2_path, backup_path) then return "ERROR:cannot write backup" end
    end

    -- Write the record FIRST (incomplete: no size yet), then the in-progress marker.
    write_record(record_path, { backup = backup_path, inserts = inserts })
    local marker = record_path .. ".inprogress"
    local mf = io.open(marker, "w"); if mf then mf:write("1"); mf:close() end

    -- Write the new file, then atomically replace the original.
    local tmp = fb2_path .. ".deeptranslate_tmp"
    local tf = io.open(tmp, "wb")
    if not tf then
        os.remove(marker); os.remove(record_path)
        return "ERROR:cannot open temp file"
    end
    tf:write(new_xml)
    tf:close()

    if not rename_replace(tmp, fb2_path) then
        os.remove(marker)
        os.remove(record_path)
        -- Keep `tmp` so the new content is not lost in the rare failure case.
        return "ERROR:cannot replace fb2"
    end

    local attr = file_size(fb2_path)
    write_record(record_path, {
        backup = backup_path, inserts = inserts, size = attr,
    })
    os.remove(marker)
    return "OK:" .. total
end

-- ── revert ────────────────────────────────────────────────────────────────────
function M.revert(fb2_path, record_path)
    local rec = read_record(record_path)
    if not rec then return "ERROR:no patch record found" end
    local backup = rec.backup
    if not file_exists(backup) then return "ERROR:no patch record found" end

    if rec.size then
        local size = file_size(fb2_path)
        if not size or size ~= rec.size then
            return "ERROR:file changed since insertion — refusing to revert"
        end
    end

    local tmp = fb2_path .. ".deeptranslate_tmp"
    if not copy_file(backup, tmp) then
        if files_identical(fb2_path, backup) then
            os.remove(backup); os.remove(record_path)
            os.remove(record_path .. ".inprogress")
            return "OK"
        end
        return "ERROR:cannot stage restore"
    end
    if not rename_replace(tmp, fb2_path) then os.remove(tmp); return "ERROR:cannot replace fb2" end

    os.remove(backup)
    os.remove(record_path)
    os.remove(record_path .. ".inprogress")
    return "OK"
end

function M.is_converted(fb2_path, record_path)
    local rec = read_record(record_path)
    if not rec or not rec.backup then return false end
    return file_exists(rec.backup)
end

function M.has_inprogress(fb2_path, record_path)
    return file_exists(record_path .. ".inprogress")
end

return M
