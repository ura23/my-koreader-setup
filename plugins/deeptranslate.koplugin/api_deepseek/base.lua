-- Version 1.1 - базовий HTTP handler для deeptranslate.koplugin (обрізано з base.lua).
-- Лишено: makeRequest (нестрімінговий), SyncOptions, normalizeBaseUrl, trap widget.
-- 1.1: коди помилок беруться з ASUtils.HANDLERCODE (без дублювання).
local logger = require("logger")
local http = require("socket.http")
local ltn12 = require("ltn12")
local socket = require("socket")
local https = require("ssl.https")
local Trapper = require("ui/trapper")
local json = require("rapidjson")
local koutil = require("util")

local ASUtils = require("deeptranslate_utils")

local BaseHandler = {
    name = "BASE",
    base_url = "", model = "", api_key = "",
    additional_parameters = {},
    trap_widget = nil,  -- widget to trap the request
}

-- Error codes come from a single source of truth (ASUtils.HANDLERCODE).
for code_name, code_value in pairs(ASUtils.HANDLERCODE) do
    BaseHandler[code_name] = code_value
end

function BaseHandler:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self
    return o
end

function BaseHandler:setTrapWidget(trap_widget)
    self.trap_widget = trap_widget
end

function BaseHandler:resetTrapWidget()
    local w = self.trap_widget
    self.trap_widget = nil
    return w
end

-- Sync Options from the querier (provider_setting) and the settings for models
function BaseHandler:SyncOptions(querier)
    self.provider_name = querier.provider_name
    self.handler_name = querier.handler_name
    koutil.tableMerge(self, querier.provider_setting)

    -- Normalize base_url: strip known API path suffixes for backward compatibility
    self:normalizeBaseUrl()

    -- Apply user selected model override
    local selected_model = querier.settings:readSetting("selected_model_" .. self.provider_name)
    if selected_model then
        self.model = selected_model
    end
end

--- Normalize base_url to a true base URL by stripping known API path suffixes.
function BaseHandler:normalizeBaseUrl()
    if not self.base_url or self.base_url == "" then return end
    self.base_url = self.base_url
        :gsub("/+$", "")                            -- strip trailing slashes
        :gsub("/chat/completions$", "")             -- strip OpenAI chat path
        :gsub("/messages$", "")                     -- strip Anthropic messages path
        :gsub("/responses$", "")                    -- strip Responses API path
        :gsub("/models/[^/]+:generateContent$", "") -- strip Gemini model:action suffix
        :gsub("/+$", "")                            -- strip trailing slashes again
end

--- Query method to be implemented by specific handlers.
function BaseHandler:query(message_history, query_option)
    error("query method must be implemented")
end

--- Make a synchronous HTTP POST request, optionally through a dismissable subprocess.
function BaseHandler:makeRequest(url, headers, body, timeout, maxtime)
    local completed, success, code, content
    if self.trap_widget then
        local request_timeout, request_maxtime
        if body and #body > 10000 then
            request_timeout = timeout or 300
            request_maxtime = maxtime or 120
        else
            request_timeout = timeout or 45
            request_maxtime = maxtime or 120
        end
        completed, success, code, content = Trapper:dismissableRunInSubprocess(function()
                return ASUtils.httpRequest(url, request_timeout, request_maxtime, body, nil, headers)
            end, self.trap_widget)
        if not completed then
            return false, self.CODE_CANCELLED, content
        end
    else
        success, code, content = ASUtils.httpRequest(url, timeout or 20, maxtime or 45, body, nil, headers)
    end

    return success, code, content
end

return BaseHandler
