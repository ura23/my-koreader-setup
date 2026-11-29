-- Version 2.0 - short, non-modal error notices for deeptranslate.koplugin.
-- Two surfaces only:
--   popup - the floating card over the selection (TranslationPopup); a tap
--           closes it. Used when the user asked to translate/analyze.
--   toast - a short InfoMessage that disappears by itself. Used for menu
--           actions (insert/revert/Anki) and for the transient "connecting".
-- No modal dialogs and no "Details" window: the technical payload is only
-- logged (crash.log).
local logger = require("logger")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local tr = require("deeptranslate_tr").tr
local T = require("ffi/util").template

local M = {}

-- kind -> { surface = "popup"|"toast", icon, timeout, text = { en, uk } }.
-- Text must stay a single short line: the card has no buttons and no details.
local KINDS = {
    -- Network state (checked before a request is attempted).
    wifi_off             = { surface = "popup", text = { "Wi-Fi is off", "Wi-Fi вимкнено" } },
    wifi_disconnected    = { surface = "popup", text = { "Wi-Fi is not connected", "Wi-Fi не під'єднано" } },
    no_route             = { surface = "popup", text = { "Wi-Fi has no internet access", "Wi-Fi без доступу до інтернету" } },
    connecting           = { surface = "toast", icon = "wifi", timeout = 4,
                             text = { "Connecting to the network…", "Підключення до мережі…" } },

    -- Engine / API errors.
    auth                 = { surface = "popup", text = { "API key rejected", "Ключ API не прийнято" } },
    quota                = { surface = "popup", text = { "Request limit reached", "Перевищено ліміт запитів" } },
    timeout              = { surface = "popup", text = { "Server did not answer in time", "Сервер не відповів вчасно" } },
    network              = { surface = "popup", text = { "Network error", "Помилка мережі" } },
    server               = { surface = "popup", text = { "Translation server unavailable", "Сервер перекладу недоступний" } },
    request_rejected     = { surface = "popup", text = { "Request rejected", "Запит відхилено" } },
    bad_response         = { surface = "popup", text = { "Unexpected answer from the engine", "Некоректна відповідь рушія" } },
    failed               = { surface = "popup", text = { "Translation failed", "Переклад не вдався" } },

    -- Configuration.
    not_configured       = { surface = "popup", text = { "DeepSeek is not configured", "DeepSeek не налаштовано" } },
    engine_unavailable   = { surface = "popup", text = { "Translation engine unavailable", "Рушій перекладу недоступний" } },
    alt_not_configured   = { surface = "popup", text = { "%1 is not configured", "%1 не налаштовано" } },

    -- Input guards.
    text_too_long        = { surface = "popup", text = { "Text is too long to translate", "Текст задовгий для перекладу" } },

    -- Menu actions: toasts (no selection card on screen).
    insert_unsupported   = { surface = "toast", text = { "Insertion supports EPUB and FB2 only", "Вставка лише для EPUB і FB2" } },
    editing_disabled     = { surface = "toast", text = { "In-book editing is disabled", "Редагування книги вимкнено" } },
    insert_restored      = { surface = "toast", text = { "Previous insertion was restored", "Попередню вставку відновлено" } },
    insert_interrupted   = { surface = "toast", text = { "Insertion interrupted — book unchanged", "Вставку перервано — книгу не змінено" } },
    phrases_not_found    = { surface = "toast", text = { "Phrases not found in the file", "Фрази не знайдено у файлі" } },
    insert_failed        = { surface = "toast", text = { "Could not insert the translation", "Не вдалося вставити переклад" } },
    nothing_to_insert    = { surface = "toast", text = { "No translations to insert", "Немає перекладів для вставки" } },
    nothing_inserted     = { surface = "toast", text = { "No inserted translations found", "Немає вставлених перекладів" } },
    revert_failed        = { surface = "toast", text = { "Could not revert the insertions", "Не вдалося скасувати вставки" } },
    revert_interrupted   = { surface = "toast", text = { "Revert interrupted", "Скасування перервано" } },
    anki_empty           = { surface = "toast", text = { "Anki vocabulary is empty", "Словник Anki порожній" } },
    anki_not_found       = { surface = "toast", text = { "Entry not found in Anki", "Запис не знайдено в Anki" } },
    highlight_unavailable= { surface = "toast", icon = "notice-warning", text = { "Highlighting is not available", "Підсвічування недоступне" } },
    no_note_text         = { surface = "toast", icon = "notice-warning", text = { "No text to add as a note", "Немає тексту для нотатки" } },
    note_not_saved       = { surface = "toast", icon = "notice-warning", text = { "Note not saved", "Нотатку не збережено" } },
}

M.KINDS = KINDS

--- Localized text for a kind, with optional %1 argument.
--- @param kind string
--- @param arg string|number|nil
--- @return string
function M.text(kind, arg)
    local def = KINDS[kind] or KINDS.failed
    local text = tr(def.text[1], def.text[2])
    if arg ~= nil then
        text = T(text, arg)
    end
    return text
end

--- Map a handler error to a taxonomy key.
--- @param err string|nil user-facing error text from the handler
--- @param code string|number|nil handler code or HTTP status
--- @return string kind
function M.classify(err, code)
    local HC = require("deeptranslate_utils").HANDLERCODE
    if code == HC.CODE_TIMEOUT then return "timeout" end
    if code == HC.CODE_NETWORK_ERROR
        or code == HC.CODE_INCOMPLETE
        or code == HC.CODE_DECOMPRESS_ERROR then
        return "network"
    end
    if code == HC.CODE_SERVER_ERROR then return "server" end
    if code == HC.CODE_UNSUPPORTED_PROTO then return "bad_response" end
    if code == "NOT_CONFIGURED" then return "not_configured" end

    local status = tonumber(code)
    if status then
        if status == 401 or status == 403 then return "auth" end
        if status == 429 then return "quota" end
        if status >= 500 then return "server" end
        if status >= 400 then return "request_rejected" end
    end

    if type(err) == "string" then
        local e = err:lower()
        if e:find("no content", 1, true)
            or e:find("parse", 1, true)
            or e:find("translation failed", 1, true) then
            return "bad_response"
        end
    end
    return "failed"
end

--- Show an error inside the popup card, creating one when needed.
--- @return table|nil the card actually used
local function show_in_popup(text, opts)
    if opts.popup and opts.popup.setError then
        opts.popup:setError(text)
        return opts.popup
    end
    if not opts.assistant then return nil end
    local TranslationPopup = require("deeptranslate_popup")
    local popup = TranslationPopup:new{
        assistant   = opts.assistant,
        text        = text,
        source      = opts.source,
        rect        = opts.rect,
        in_progress = false,
        is_error    = true,
    }
    UIManager:show(popup)
    return popup
end

local function show_toast(def, text)
    local widget = InfoMessage:new{
        icon = def.icon or "notice-warning",
        text = text,
        timeout = def.timeout or 4,
    }
    UIManager:show(widget)
    return widget
end

--- Show a notification for `kind`.
--- @param kind string taxonomy key
--- @param opts table|nil
---   popup     : TranslationPopup already on screen (error replaces its text)
---   assistant : DeepTranslate instance, used to create a card when popup is nil
---   rect      : selection rectangle for a newly created card
---   source    : selected text for a newly created card
---   arg       : %1 argument for the text
---   err, code, detail : technical payload, written to the log only
---   surface   : force "popup" or "toast"
---   text      : override the text
function M.show(kind, opts)
    opts = opts or {}
    local def = KINDS[kind] or KINDS.failed
    local text = opts.text or M.text(kind, opts.arg)

    if opts.err or opts.detail or opts.code then
        logger.warn("DeepTranslate:", kind, text,
            opts.err or "", opts.detail or "", tostring(opts.code or ""))
    else
        logger.dbg("DeepTranslate:", kind, text)
    end

    local surface = opts.surface or def.surface or "toast"
    if surface == "popup" then
        local popup = show_in_popup(text, opts)
        if popup then return popup end
        -- No card and no owner to create one: a toast is better than silence.
        return show_toast(def, text)
    end
    return show_toast(def, text)
end

--- Convenience wrapper for handler errors (used by Querier:showError).
function M.api_error(err, code, detail, opts)
    opts = opts or {}
    opts.err = err or opts.err
    opts.code = code or opts.code
    opts.detail = detail or opts.detail
    return M.show(M.classify(err, code), opts)
end

return M
