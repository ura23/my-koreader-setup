-- _meta.lua
-- v1.1 - localized plugin metadata (en/uk via tr/trn); dropped gettext _().
-- v1.0 - Копія pagecounter з механізмом Render із bookshelf: підрахунок
--        виконується headless-рендером у форку (без ReaderUI, без sidecar
--        та history), тож збійна книга не валить KOReader.

-- ── Localization (en/uk) ────────────────────────────────────────────
-- Language is read from G_reader_settings:readSetting("language"); any
-- locale other than "uk*" falls back to English.
local function is_uk_language()
    local lang = G_reader_settings and G_reader_settings:readSetting("language")
    return type(lang) == "string" and lang:sub(1, 2) == "uk"
end

--- Pick the English or Ukrainian variant of a string.
local function tr(en, uk)
    if is_uk_language() then
        return uk or en
    end
    return en
end

--- Ukrainian-aware plural selection (kept for plural strings).
local function trn(n, en1, enN, uk1, ukFew, ukMany)
    if is_uk_language() then
        local n10 = n % 10
        local n100 = n % 100
        if n10 == 1 and n100 ~= 11 then
            return uk1
        elseif n10 >= 2 and n10 <= 4 and (n100 < 12 or n100 > 14) then
            return ukFew
        else
            return ukMany
        end
    end
    return (n == 1) and en1 or enN
end

return {
    fullname = tr("Page counter", "Лічильник сторінок"),
    description = tr("Scans your library and stores the exact page count in a JSON file. Each book is rendered in an isolated process, so a problematic book cannot crash KOReader.",
        "Сканує вашу бібліотеку та зберігає точну кількість сторінок у JSON файл. Рендер кожної книги виконується в ізольованому процесі, тож проблемна книга не здатна обвалити KOReader."),
}
