-- Version 1.3 - нормалізація тексту перекладу: узгодження капіталізації першої
--               літери (matchCase / lowerFirst), зрізання кінцевої пунктуації
--               (strip_trailing_punct) + детектор кирилиці (contains_cyrillic).
-- 1.1: узгодження капіталізації першої літери перекладу з оригіналом.
-- 1.2: lowerFirst — примусово робить першу регістровану літеру малою;
--      strip_trailing_punct — прибирає кінцеві . , ; : ! ? … та їх повтори.
-- 1.3: has_sentence_boundary — евристика "у тексті більше одного речення"
--      (кінцевий . ! ? + пробіл(и) + Велика літера); використовується режимом
--      "Завжди мала+", щоб не опускати першу літеру в багатореченнєвому тексті.
-- Правило matchCase: перша РЕГІСТРОВАНА літера перекладу має відповідати за
-- регістром першій регістрованій літері оригінального слова/речення; провідні
-- безрегістрові символи (лапки, дужки, пробіли, цифри, алфавіти без регістру)
-- пропускаються.
--
-- Для зміни регістру використовується ffi/utf8proc (є на пристрої). Якщо модуль
-- недоступний — операція є no-op. Для офлайн-тестів можна передати власний mapper
-- другим/третім аргументом: { upper = f(ch) -> string, lower = f(ch) -> string }.
-- contains_cyrillic і strip_trailing_punct є чистим Lua і не залежать від utf8proc.

-- Default mapper built on ffi/utf8proc (per-codepoint, no normalization).
local default_mapper
pcall(function()
    local Utf8Proc = require("ffi/utf8proc")
    if Utf8Proc then
        default_mapper = {
            upper = function(ch) return Utf8Proc.uppercase_dumb(ch) end,
            lower = function(ch) return Utf8Proc.lowercase_dumb(ch) end,
        }
    end
end)

local M = {}

-- Byte length of the UTF-8 character starting at byte position `i` of `s`.
local function charLenAt(s, i)
    local b = s:byte(i)
    if not b then return 0 end
    if b < 0x80 then return 1 end
    if b < 0xE0 then return 2 end
    if b < 0xF0 then return 3 end
    if b < 0xF8 then return 4 end
    return 1 -- invalid lead byte: treat as a single byte
end

-- Case kind of one UTF-8 character: "upper" | "lower", or nil when caseless
-- (digits, punctuation, spaces, caseless scripts) or no mapper is available.
local function charKind(ch, mapper)
    local up = (mapper and mapper.upper) and mapper.upper(ch) or ch
    local low = (mapper and mapper.lower) and mapper.lower(ch) or ch
    if up == ch and low ~= ch then return "upper" end
    if low == ch and up ~= ch then return "lower" end
    return nil
end

-- First *cased* character of `s` (skips leading non-cased ones like quotes,
-- digits, spaces, caseless scripts). Returns byte index, the char itself and
-- its kind ("upper" | "lower"), or nil when no cased char exists.
local function firstCased(s, mapper)
    local i, n = 1, #s
    while i <= n do
        local len = charLenAt(s, i)
        local ch = s:sub(i, i + len - 1)
        local kind = charKind(ch, mapper)
        if kind then return i, ch, kind end
        i = i + len
    end
    return nil
end

--- Make the first cased letter of `translation` match the case of the first
--- cased letter of `source`. Returns the (possibly unchanged) translation.
--- @param source string|nil
--- @param translation string|nil
--- @param mapper table|nil optional { upper=fn, lower=fn } override (tests)
function M.matchCase(source, translation, mapper)
    if type(source) ~= "string" or source == "" then return translation end
    if type(translation) ~= "string" or translation == "" then return translation end
    local case_map = mapper or default_mapper
    if not case_map or not case_map.upper or not case_map.lower then
        return translation -- no case mapper available: leave untouched
    end

    local s_idx, s_ch, s_kind = firstCased(source, case_map)
    if not s_idx then return translation end
    local t_idx, t_ch, t_kind = firstCased(translation, case_map)
    if not t_idx then return translation end

    local new_ch
    if s_kind == "upper" and t_kind ~= "upper" then
        new_ch = case_map.upper(t_ch)
    elseif s_kind == "lower" and t_kind ~= "lower" then
        new_ch = case_map.lower(t_ch)
    else
        return translation -- already matches
    end

    return translation:sub(1, t_idx - 1)
        .. new_ch
        .. translation:sub(t_idx + #t_ch)
end

--- Force the first cased letter of `translation` to lowercase. Leading
--- non-cased characters (quotes, brackets, spaces, digits, caseless scripts)
--- are skipped. Returns the (possibly unchanged) translation.
--- @param translation string|nil
--- @param mapper table|nil optional { upper=fn, lower=fn } override (tests)
function M.lowerFirst(translation, mapper)
    if type(translation) ~= "string" or translation == "" then return translation end
    local case_map = mapper or default_mapper
    if not case_map or not case_map.lower then
        return translation -- no case mapper available: leave untouched
    end

    local t_idx, t_ch, t_kind = firstCased(translation, case_map)
    if not t_idx or t_kind == "lower" then return translation end

    local new_ch = case_map.lower(t_ch)
    if new_ch == t_ch then return translation end

    return translation:sub(1, t_idx - 1)
        .. new_ch
        .. translation:sub(t_idx + #t_ch)
end

-- ASCII whitespace bytes (space, tab, LF, CR) accepted between a sentence mark
-- and the following uppercase letter.
local function is_space_byte(b)
    return b == 0x20 or b == 0x09 or b == 0x0A or b == 0x0D
end

--- Heuristic "this text contains more than one sentence": a sentence-ending
--- mark (. ! or ?) followed by whitespace and an UPPERCASE cased letter, e.g.
--- "Word. Next". Used by the "Always lowercase+" mode to leave the first letter
--- alone when several sentences were probably selected. UTF-8 aware; returns
--- false when no case mapper is available (then lowerFirst is a no-op anyway).
--- @param text string|nil
--- @param mapper table|nil optional { upper=fn, lower=fn } override (tests)
--- @return boolean
function M.has_sentence_boundary(text, mapper)
    if type(text) ~= "string" or text == "" then return false end
    local case_map = mapper or default_mapper
    if not case_map or not case_map.upper then return false end

    local init = 1
    while true do
        local mark = text:find("[%.!%?]", init)
        if not mark then return false end
        local j = mark + 1
        if is_space_byte(text:byte(j)) then
            -- Skip every whitespace byte after the mark.
            while j <= #text and is_space_byte(text:byte(j)) do
                j = j + 1
            end
            if j <= #text then
                local len = charLenAt(text, j)
                local ch = text:sub(j, j + len - 1)
                if charKind(ch, case_map) == "upper" then return true end
            end
        end
        init = mark + 1
    end
end

-- Trailing punctuation stripped by strip_trailing_punct. ASCII sentence marks
-- plus the Unicode ellipsis (U+2026). Paired quotes/brackets are intentionally
-- left alone.
local TRAILING_PUNCT = {
    ["."] = true, [","] = true, [";"] = true, [":"] = true,
    ["!"] = true, ["?"] = true, ["\u{2026}"] = true,
}

--- Strip any run of trailing sentence punctuation (. , ; : ! ? …) from `text`.
--- UTF-8 aware (the ellipsis is 3 bytes). Never returns an empty string: if the
--- whole text is punctuation, the original is returned unchanged.
--- @param text string|nil
--- @return string
function M.strip_trailing_punct(text)
    if type(text) ~= "string" or text == "" then return text end

    local result = text
    while #result > 0 do
        -- Find the last UTF-8 character (start byte + length).
        local i, last_start, last_len = 1, nil, nil
        while i <= #result do
            last_start = i
            last_len = charLenAt(result, i)
            i = i + last_len
        end
        local ch = result:sub(last_start, last_start + last_len - 1)
        if not TRAILING_PUNCT[ch] then break end
        result = result:sub(1, last_start - 1)
    end

    if result == "" then return text end
    return result
end

-- Cyrillic (U+0400–U+04FF) and Cyrillic Supplement (U+0500–U+052F).
local function is_cyrillic_codepoint(cp)
    return cp >= 0x0400 and cp <= 0x052F
end

-- Decode the codepoint of the UTF-8 char starting at byte `i` of `s`.
local function utf8_codepoint_at(s, i)
    local b = s:byte(i)
    if not b then return nil end
    local cp, len
    if b < 0x80 then
        cp, len = b, 1
    elseif b < 0xE0 then
        cp = b % 0x20; len = 2
    elseif b < 0xF0 then
        cp = b % 0x10; len = 3
    elseif b < 0xF8 then
        cp = b % 0x08; len = 4
    else
        return nil
    end
    for k = 1, len - 1 do
        local cont = s:byte(i + k)
        if not cont or cont < 0x80 or cont >= 0xC0 then return nil end
        cp = cp * 0x40 + (cont % 0x40)
    end
    return cp
end

--- Does the text contain at least one Cyrillic letter? Pure Lua, no ffi.
--- @param text string|nil
--- @return boolean
function M.contains_cyrillic(text)
    if type(text) ~= "string" or text == "" then return false end
    local i, n = 1, #text
    while i <= n do
        local len = charLenAt(text, i)
        if len > 1 or text:byte(i) >= 0x80 then
            local cp = utf8_codepoint_at(text, i)
            if cp and is_cyrillic_codepoint(cp) then return true end
        end
        i = i + len
    end
    return false
end

return M
