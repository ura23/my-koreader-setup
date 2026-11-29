-- Version 1.0 - спільні чисті хелпери для редакторів перекладу (epub/fb2).
-- Виокремлено з deeptranslate_epub_edit.lua (раніше deeptranslate_edit.lua):
-- лише string-логіка заміни тексту (без I/O, архівів чи UI) — чистий Lua,
-- тому тестується окремо поза KOReader.
--
--   M.xml_escape(s)             -> XML-escaped string
--   M.apply_one(text, src, dst) -> new_text, n
--   M.apply_replace(text, reps) -> new_text, n   (mode "replace")
--   M.apply_gloss(text, reps)   -> new_text, n   (mode "gloss": src (dst))
--
-- reps: масив { from = "...", to = "..." }; `to` МАЄ бути вже xml-escaped.

local M = {}

-- Escape XML-special characters so the inserted text keeps the document
-- well-formed (covers both text content and attribute values).
function M.xml_escape(s)
    s = s:gsub("&", "&amp;")  -- must run first
    s = s:gsub("<", "&lt;")
    s = s:gsub(">", "&gt;")
    s = s:gsub('"', "&quot;")
    s = s:gsub("'", "&apos;")
    return s
end

local LUA_MAGIC = "[%(%)%.%%%+%-%*%?%[%]%^%$]"
local function esc(s) return (s:gsub(LUA_MAGIC, "%%%0")) end

-- Lua pattern matching `src` with whitespace runs collapsed to %s+.
local function build_pat(src)
    local parts = {}
    for piece in src:gmatch("%S+") do parts[#parts + 1] = esc(piece) end
    return table.concat(parts, "%s+")
end

-- Entity-encoded variant of `src`: any codepoint > 0x7E (or ' ") becomes
-- &#xHEX;, to match text that is entity-encoded inside the source document.
local function entity_variant(s)
    local out, has_special = {}, false
    local i, n = 1, #s
    while i <= n do
        local b = s:byte(i)
        local cp, len
        if     b < 0x80 then cp, len = b, 1
        elseif b >= 0xF0 then cp, len = b % 0x08, 4
        elseif b >= 0xE0 then cp, len = b % 0x10, 3
        elseif b >= 0xC0 then cp, len = b % 0x20, 2
        else cp, len = b, 1 end
        for k = 1, len - 1 do
            cp = cp * 0x40 + ((s:byte(i + k) or 0) % 0x40)
        end
        local ch = s:sub(i, i + len - 1)
        if cp > 0x7E or ch == "'" or ch == '"' then
            out[#out + 1] = string.format("&#x%X;", cp)
            has_special = true
        else
            out[#out + 1] = ch
        end
        i = i + len
    end
    return table.concat(out), has_special
end

local function replace_one(text, src, dst)
    local pat = build_pat(src)
    if pat == "" then return text, 0 end
    local out, pos, count = {}, 1, 0
    while true do
        local s, e = text:find(pat, pos)
        if not s then break end

        -- Word-boundary check: don't match a phrase inside a longer word
        -- (e.g. "Lakonia" inside "Lakonian"). Skip when the matched text's
        -- edge letter is directly adjacent to another letter.
        local matched = text:sub(s, e)
        local before  = s > 1 and text:sub(s - 1, s - 1) or ""
        local after   = e < #text and text:sub(e + 1, e + 1) or ""
        local first, last = matched:sub(1, 1), matched:sub(-1)
        if (first:match("%a") and before:match("%a"))
            or (last:match("%a") and after:match("%a")) then
            pos = e + 1  -- inside a longer word: skip and keep searching
        else
            out[#out + 1] = text:sub(pos, s - 1)
            out[#out + 1] = dst
            count = count + 1
            pos = e + 1
        end
    end
    out[#out + 1] = text:sub(pos)
    return table.concat(out), count
end

-- Single source->dest replacement, with an entity-encoded fallback pass.
local function apply_one(text, src, dst)
    local new, n = replace_one(text, src, dst)
    if n > 0 then return new, n end
    local src_ent, has_special = entity_variant(src)
    if has_special then
        new, n = replace_one(text, src_ent, dst)
        if n > 0 then return new, n end
    end
    return text, 0
end

-- Apply all reps in "replace" mode: source text is swapped for the translation.
function M.apply_replace(text, reps)
    local total = 0
    for _, rep in ipairs(reps) do
        local new, n = apply_one(text, rep.from, rep.to)
        if n > 0 then text = new; total = total + n end
    end
    return text, total
end

-- Apply all reps in "gloss" mode: two-phase placeholder then substitution, so a
-- shorter rep can't re-match inside an earlier rep's glossed span. Placeholders
-- use a fixed-width counter (\1\2<0001>\2\1) to avoid the \1..i..\1 collision
-- that occurs once #reps >= 10.
function M.apply_gloss(text, reps)
    local total = 0
    local subs = {}
    for i, rep in ipairs(reps) do
        local ph = "\1\2" .. string.format("%04d", i) .. "\2\1"
        local new, n = replace_one(text, rep.from, ph)
        if n > 0 then
            text = new
            total = total + n
            subs[ph] = rep.to
        end
    end
    if total > 0 then
        for ph, to in pairs(subs) do
            -- NOTE: parenthesize the inner gsub — it returns (str, n) and, as
            -- the last argument, would otherwise leak `n` into the outer
            -- gsub's "max replacements" slot and silently do nothing.
            text = text:gsub(ph, (to:gsub("%%", "%%%%")))
        end
    end
    return text, total
end

return M
