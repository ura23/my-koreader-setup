-- Version 1.6 - мінімальний querier для deeptranslate.koplugin (нестрімінговий).
-- Лишено: стрімінг (processStream/showStremDialog), tool-call цикли, websearch.
-- 1.1: query() приймає опціональний уже показаний trap_widget (попап), щоб
--      не створювати власний InfoMessage під час перекладу.
-- 1.2: query() приймає query_option і передає його хендлеру (потрібно для
--      стокового Google-хендлера, який бере сирий текст і мову, а не
--      message_history).
-- 1.3: необов'язкове поле configuration — окремий querier може вантажити інший
--      рушій (кнопка альтернативного перекладу), не змінюючи assistant.CONFIGURATION.
-- 1.4: query() тепер приймає й табличний результат (Google повертає
--      { main, alternates } для показу альтернативних перекладів).
-- 1.5: помилки віддаються в deeptranslate_notify (короткий локалізований текст,
--      технічні деталі — за кнопкою «Деталі»); query() прокидає код і detail.
-- 1.6: деталі більше не показуються (лише лог); помилка йде в наявну картку.
local tr = require("deeptranslate_tr").tr
local T = require("ffi/util").template
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local koutil = require("util")
local logger = require("logger")
local ASUtils = require("deeptranslate_utils")
local Notify = require("deeptranslate_notify")

local Querier = {
    assistant = nil,       -- reference to the main plugin object
    settings = nil,
    handler = nil,
    handler_name = nil,
    provider_setting = nil,
    provider_name = nil,
    -- Optional per-querier configuration (used by the "alternative translation"
    -- button to load the OTHER engine without touching assistant.CONFIGURATION).
    configuration = nil,
}

function Querier:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self
    return o
end

function Querier:is_inited()
    return self.handler ~= nil
end

--- Load the provider handler for the given provider key.
function Querier:load_model(provider_name)
    -- If the provider is already loaded, do nothing.
    if provider_name == self.provider_name and self:is_inited() then
        return true
    end

    local CONFIGURATION = self.configuration or self.assistant.CONFIGURATION

    local provider_setting = koutil.tableGetValue(CONFIGURATION, "provider_settings", provider_name)
    if not provider_setting then
        local err = T(tr("Provider settings not found for: %1. Please check the plugin settings file (settings/deeptranslate/deeptranslate.lua).", "Налаштування провайдера не знайдено для: %1. Перевірте файл налаштувань плагіна (settings/deeptranslate/deeptranslate.lua)."), provider_name)
        logger.warn("Querier initialization failed: " .. err)
        return false, err
    end

    -- Check for explicit handler field, else derive from provider key prefix.
    local handler_name = provider_setting.handler
    if not handler_name then
        handler_name = string.match(provider_name, "^([^_]+)")
    end
    if not handler_name then
        local err = T(tr("Handler not found for: %1. Please check the plugin settings file (settings/deeptranslate/deeptranslate.lua).", "Обробник не знайдено для: %1. Перевірте файл налаштувань плагіна (settings/deeptranslate/deeptranslate.lua)."), provider_name)
        logger.warn("Querier initialization failed: " .. err)
        return false, err
    end

    local success, handler = pcall(function()
        return require("api_deepseek." .. handler_name)
    end)
    if not success then
        local err = T(tr("The handler for %1 was not found. Please ensure the handler exists in api_deepseek directory.", "Обробник для %1 не знайдено. Переконайтеся, що обробник існує в каталозі api_deepseek."), handler_name)
        logger.warn("Querier initialization failed: " .. err)
        return false, err
    end

    self.handler = handler
    self.handler_name = handler_name

    -- Deep copy to avoid mutating CONFIGURATION
    self.provider_setting = koutil.tableDeepCopy(provider_setting)
    self.provider_name = provider_name

    -- register hook to the handler module
    self.handler:SyncOptions(self)

    return true
end

--- Get a user-facing display label for the provider.
function Querier:getProviderLabel()
    local ds = self.provider_setting
    if ds and ds.display_name and #ds.display_name > 0 then
        return ds.display_name
    end
    return self.provider_name
end

--- Show an API error message to the user (short text, details on demand).
--- @param err string|nil user-facing error text
--- @param code string|number|nil handler code or HTTP status
--- @param detail string|nil raw response / technical payload
--- @param opts table|nil extra Notify options (popup, assistant, rect, source)
function Querier:showError(err, code, detail, opts)
    return Notify.api_error(err, code, detail, opts or {})
end

--- Query the AI with the provided message history (non-stream).
--- @param trap_widget table|nil already shown widget used to trap/cancel the
---   request (e.g. the progress popup). When provided, no InfoMessage is shown.
--- @param query_option table|nil extra options forwarded to the handler (used by
---   the built-in Google handler: { text = ..., target_lang = ... }).
--- @return string|table|nil content, string|nil error, string|number|nil code,
---   string|nil detail (technical payload for the "Details" window)
function Querier:query(message_history, title, trap_widget, query_option)
    if not self:is_inited() then
        return nil, tr("Plugin is not configured.", "Плагін не налаштовано."),
            "NOT_CONFIGURED"
    end

    local own_infomsg
    if not trap_widget then
        local notify = ASUtils.bold_format(
            T("<b>%1</b>\n☁️ %2\n⚡ %3", title or tr("Translating ...", "Перекладаю ..."), self:getProviderLabel(), self.handler.model)
        )
        own_infomsg = InfoMessage:new{ icon = "book.opened", text = notify }
        UIManager:show(own_infomsg)
        trap_widget = own_infomsg
    end
    self.handler:setTrapWidget(trap_widget)

    local res, err, code, detail = self.handler:query(message_history, query_option or {})
    self.handler:resetTrapWidget()
    if own_infomsg then
        UIManager:close(own_infomsg)
    end

    if err == self.handler.CODE_CANCELLED then
        -- User dismissed the request — cancel silently (not an error).
        return nil, nil
    end
    if err then
        return nil, err, code, detail
    end
    if type(res) ~= "string" and type(res) ~= "table" then
        return nil, tr("No response received.", "Відповідь не отримано."),
            "BAD_RESPONSE"
    end
    return res, nil
end

return Querier
