-- Version 1.1 - Google (стоковий ui/translator) handler для deeptranslate.koplugin.
-- Альтернативний до DeepSeek рушій перекладу: використовує вбудований у KOReader
-- ui/translator.lua (Google Translate). Мова перекладу/джерела береться зі
-- стокових налаштувань KOReader (translator_to_language / auto-detect / doc-lang).
-- 1.0: повертався лише основний переклад (result[1]).
-- 1.1: повертається структура { main = <string>, alternates = { <string>, ... } },
--      де alternates взяті з result[6] (стокові "alternate translations"),
--      очищені, без дублів і без самого основного перекладу. Це дані ЛИШЕ для
--      показу — журнал, Anki та вставка в книгу використовують main.
-- 1.2: помилки повертають стабільний код і detail (для вікна «Деталі»).
local BaseHandler = require("api_deepseek.base")
local Trapper = require("ui/trapper")
local logger = require("logger")
local tr = require("deeptranslate_tr").tr

local GoogleHandler = BaseHandler:new({
    name = "google",
    model = "Google Translate",
})

--- Extract the list of alternative translations from a decoded Google result.
--- @param result table decoded JSON from Translator:loadPage
--- @param main string the main translation (excluded from the list)
--- @return table list of unique alternative strings
local function extract_alternates(result, main)
    local alternates, seen = {}, {}
    if type(result[6]) ~= "table" then return alternates end
    for _, r in ipairs(result[6]) do
        if type(r) == "table" and type(r[3]) == "table" then
            for _, rt in ipairs(r[3]) do
                if type(rt) == "table" and type(rt[1]) == "string" then
                    local a = rt[1]:gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
                    if a ~= "" and a ~= main and not seen[a] then
                        seen[a] = true
                        alternates[#alternates + 1] = a
                    end
                end
            end
        end
    end
    return alternates
end

--- Query the built-in KOReader translator (Google) with the given text.
--- @param message_history table unused (kept for the shared handler interface)
--- @param query_option table|nil { text = string, target_lang = string|nil }
--- @return table|nil content { main = string, alternates = table }, string|nil error
function GoogleHandler:query(message_history, query_option)
    local text = query_option and query_option.text
    if type(text) ~= "string" or text == "" then
        return nil, "No text to translate"
    end

    local Translator = require("ui/translator")
    -- Target/source language follow the stock KOReader translation settings;
    -- an explicit target_lang (from the stock call path) takes precedence.
    local target = (query_option and query_option.target_lang) or Translator:getTargetLanguage()
    local source = Translator:getSourceLanguage()

    -- Runs (possibly) in a forked subprocess: must only touch network + simple
    -- values. Always returns a SINGLE table so the complex serializer can
    -- round-trip it (a nil first value would break the packed array).
    local function task()
        local ok, result = pcall(Translator.loadPage, Translator, text, target, source)
        if not ok then
            return { ok = false, error = tostring(result) }
        end
        if type(result) ~= "table" or type(result[1]) ~= "table" then
            return { ok = false, error = "Translation failed" }
        end
        local parts = {}
        for _, r in ipairs(result[1]) do
            if type(r[1]) == "string" then
                parts[#parts + 1] = r[1]
            end
        end
        local main = table.concat(parts, "")
        return { ok = true, main = main, alternates = extract_alternates(result, main) }
    end

    local out
    if self.trap_widget then
        local completed
        completed, out = Trapper:dismissableRunInSubprocess(task, self.trap_widget)
        if not completed then
            return nil, self.CODE_CANCELLED
        end
    else
        out = task()
    end

    if type(out) ~= "table" then
        return nil, tr("Translation failed.", "Переклад не вдався."), "BAD_RESPONSE"
    end
    if not out.ok then
        logger.warn("GoogleHandler: translation error:", out.error)
        return nil, out.error or tr("Translation failed.", "Переклад не вдався."),
            "BAD_RESPONSE", tostring(out.error or "")
    end
    if type(out.main) ~= "string" or out.main == "" then
        return nil, tr("Translation failed.", "Переклад не вдався."), "BAD_RESPONSE"
    end
    return { main = out.main, alternates = out.alternates or {} }, nil
end

return GoogleHandler
