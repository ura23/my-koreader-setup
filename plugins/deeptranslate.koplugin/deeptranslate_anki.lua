-- Version 1.4 - постійна Anki-база перекладів для deeptranslate.koplugin.
-- Джерело істини — сам TSV-файл (append-only). Чистий Lua (io/os), без KOReader,
-- тому тестується окремо поза застосунком.
--
--   Anki:new(path):load()                  -> self (сканує файл, якщо існує)
--   anki:add(source, translation[, date])  -> "added" | "exists"  (first-wins!)
--   anki:set(source, translation)          -> bool  (перезапис перекладу наявної пари)
--   anki:remove(source)                    -> bool  (видалення пари)
--   anki:count() / anki:all() / anki:get(source)
--   anki:writeAppend(path)                 -> bool  (допис відкладених нових пар)
--   anki:writeFull(path)                   -> bool  (атомарний повний перезапис)
--
-- 1.4: слова групуються за днем додавання. Перед першим словом нового дня у
--      файл пишеться рядок-розділювач "------- ДД.ММ.РРРР---------", далі йдуть
--      усі слова цього дня. Розділювачі не є словниковими записами: парсер їх
--      пропускає, а при повному перезаписі вони відновлюються з дати запису.
--      Дата береться з os.date (dd.mm.yyyy) у момент add(), якщо не передана.
-- 1.3: у файл пишуться ЛИШЕ слова (source), без перекладу — нові рядки мають
--      формат "<source>\n". Старі рядки з перекладом (через таб) при повному
--      перезаписі зберігаються без змін (byte-for-byte).
-- 1.2: додано set() — оновлення перекладу вже наявного source (використовується
--      кнопкою альт-перекладу: якщо пару щойно створив цей сеанс, новий рушій
--      перезаписує її, а не ігнорується).
--
-- Правило: перший переклад source-тексту фіксується назавжди; повторні
-- переклади того самого source ігноруються (навіть якщо вони інші).
-- Формат рядка: <source>\n для нових записів; старі можуть містити
-- <source>\t<translation>\n і зберігаються незмінними.

local M = {}

-- TSV is a single-line-per-pair format: strip embedded tabs/newlines so the
-- pair always occupies exactly one physical line.
function M.sanitize(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("[\t\r\n]", " "))
end

--- Current local date as dd.mm.yyyy — the day a newly added word belongs to.
function M.today()
    return os.date("%d.%m.%Y")
end

-- A day separator looks like "------- 13.06.2026---------". It is not a
-- vocabulary entry: it only marks the start of a new day's words.
local SEPARATOR_PATTERN = "^%-%-%-+.-%-%-%-+$"

local function is_separator(line)
    return type(line) == "string" and line:find(SEPARATOR_PATTERN) ~= nil
end

--- Format the separator line for a date string (dd.mm.yyyy).
local function separator_for(date)
    return "------- " .. date .. "---------"
end

--- Extract the dd.mm.yyyy date from a separator line, or nil when absent.
local function separator_date(line)
    return line:match("%d%d%.%d%d%.%d%d%d%d")
end

local Anki = {}
Anki.__index = Anki

function Anki:new(path)
    local o = {
        path = path,
        loaded = false,
        -- Ordered list of { source, translation, raw }; index source -> position.
        -- `raw` is the original file line for records loaded from disk.
        list = {},
        index = {},
        -- Pairs added in memory but not yet appended to the file.
        pending = {},
        -- Day (dd.mm.yyyy) of the LAST separator already present in the file;
        -- nil until the first dated record. writeAppend uses it to decide
        -- whether a new word needs a fresh "------- date---------" header.
        last_date = nil,
    }
    setmetatable(o, self)
    return o
end

local function read_all(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

-- Parse raw file bytes into the in-memory list/index (source order = first seen).
-- Separator lines are not records: they set the "current day" that the words
-- after them belong to, and are reproduced on rewrite from each record's date.
local function parse(data)
    local list, index = {}, {}
    local cur_date, cur_date_raw = nil, nil
    for line in data:gmatch("[^\r\n]+") do
        if line ~= "" then
            if is_separator(line) then
                -- Keep the raw line as the key when the date is unparsable, so
                -- an unknown separator is still preserved on a full rewrite.
                cur_date = separator_date(line) or line
                cur_date_raw = line
            else
                local tab = line:find("\t", 1, true)
                local source, translation
                if tab then
                    source = line:sub(1, tab - 1)
                    translation = line:sub(tab + 1)
                else
                    -- No separator: keep the whole line as a source with no translation.
                    source = line
                    translation = ""
                end
                if source ~= "" and not index[source] then
                    index[source] = #list + 1
                    -- Keep the original line so a full rewrite can reproduce old
                    -- records (with translations) byte-for-byte.
                    list[#list + 1] = {
                        source = source,
                        translation = translation,
                        raw = line,
                        date = cur_date,
                        date_raw = cur_date_raw,
                    }
                end
            end
        end
    end
    return list, index, cur_date
end

--- Load (scan) the TSV file. Idempotent; no-op once loaded.
function Anki:load()
    if self.loaded then return self end
    self.list, self.index = {}, {}
    self.last_date = nil
    local data = read_all(self.path)
    if data then
        self.list, self.index, self.last_date = parse(data)
    end
    self.loaded = true
    return self
end

--- Add a pair (first-wins). Returns "added" when the source is new, else "exists".
--- `date` (dd.mm.yyyy) defaults to today; it groups the word under that day's
--- separator when it is first appended to the file.
function Anki:add(source, translation, date)
    self:load()
    source = M.sanitize(source)
    if source == "" then return "exists" end
    if self.index[source] then return "exists" end
    self.index[source] = #self.list + 1
    self.list[#self.list + 1] = {
        source = source,
        translation = M.sanitize(translation),
        date = date or M.today(),
    }
    self.pending[#self.pending + 1] = source
    return "added"
end

--- Remember a translation for an already known source (no-op when absent).
--- Returns true when the pair existed. The translation is kept in memory only --
--- the TSV stores just the word -- so this is used to tell whether the pair was
--- created by the current session (see DeepTranslate:_ankiAdd).
function Anki:set(source, translation)
    self:load()
    source = M.sanitize(source)
    if source == "" then return false end
    local pos = self.index[source]
    if not pos then return false end
    self.list[pos].translation = M.sanitize(translation)
    return true
end

function Anki:count()
    self:load()
    return #self.list
end

--- Remove a pair by its source (if present). Returns true when it was removed.
function Anki:remove(source)
    self:load()
    source = M.sanitize(source)
    if source == "" then return false end
    local pos = self.index[source]
    if not pos then return false end
    table.remove(self.list, pos)
    self.index = {}
    for i, pair in ipairs(self.list) do self.index[pair.source] = i end
    for i = #self.pending, 1, -1 do
        if self.pending[i] == source then table.remove(self.pending, i) end
    end
    return true
end

function Anki:all()
    self:load()
    return self.list
end

function Anki:get(source)
    self:load()
    local pos = self.index[source]
    if not pos then return nil end
    return self.list[pos]
end

-- New lines hold only the source word (no translation), so each pending pair is
-- written individually with a trailing newline so it survives an interrupted
-- session.
local function append_line(path, source)
    local f = io.open(path, "ab")
    if not f then return false end
    f:write(source, "\n")
    f:close()
    return true
end

--- Append every pending (not-yet-written) pair. Clears the pending queue only
--- for pairs that were written successfully. Before the first word of a new day,
--- writes that day's "------- date---------" separator (unless the file already
--- ends with that same day).
function Anki:writeAppend(path)
    path = path or self.path
    local ok = true
    local remaining = {}
    for _, source in ipairs(self.pending) do
        local pos = self.index[source]
        local pair = pos and self.list[pos]
        if not pair then
            -- Entry vanished (e.g. cleared); nothing to write.
        else
            local wrote = true
            if pair.date and pair.date ~= self.last_date then
                if append_line(path, pair.date_raw or separator_for(pair.date)) then
                    self.last_date = pair.date
                else
                    wrote = false
                end
            end
            if wrote and append_line(path, pair.source) then
                -- Written.
            else
                remaining[#remaining + 1] = source
                ok = false
            end
        end
    end
    self.pending = remaining
    return ok
end

--- Atomically rewrite the whole file from the in-memory list (used to reconcile
--- after a failed append, or to (re)create a clean file). Windows-safe replace.
function Anki:writeFull(path)
    path = path or self.path
    self:load()
    if #self.list == 0 then
        -- Nothing to write: remove a stale empty file if present.
        os.remove(path)
        self.pending = {}
        self.last_date = nil
        return true
    end
    local tmp = path .. ".deeptranslate_tmp"
    local f = io.open(tmp, "wb")
    if not f then return false end
    local current_date = nil
    for _, pair in ipairs(self.list) do
        -- Re-emit the day separator before the first record of that day. Old
        -- records keep their original line (source + translation); new records
        -- were never persisted elsewhere, so write the bare word.
        if pair.date and pair.date ~= current_date then
            f:write(pair.date_raw or separator_for(pair.date), "\n")
            current_date = pair.date
        end
        f:write(pair.raw or pair.source, "\n")
    end
    f:close()
    if os.rename(tmp, path) then
        self:_syncLastDate()
        self.pending = {}
        return true
    end
    -- Windows refuses os.rename over an existing file: remove and retry.
    os.remove(path)
    local ok = os.rename(tmp, path)
    if ok then
        self:_syncLastDate()
        self.pending = {}
    else
        os.remove(tmp)
    end
    return ok
end

--- Refresh last_date from the in-memory list after a full rewrite, so a later
--- append in the same session still skips an up-to-date header.
function Anki:_syncLastDate()
    self.last_date = nil
    for _, pair in ipairs(self.list) do
        if pair.date then
            self.last_date = pair.date
        end
    end
end

return {
    new = function(path) return Anki:new(path) end,
    parse = parse,
    sanitize = M.sanitize,
    today = M.today,
    _Anki = Anki,
}
