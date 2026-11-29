-- Version 1.0 - OpenAI-compatible handler для deeptranslate.koplugin (обрізано з openai.lua).
-- DeepSeek використовує цей хендлер через /chat/completions.
-- Прибрано: стрімінг, FetchModels, web-search tools.
-- 1.1: помилки повертають код і технічний detail окремо від короткого тексту.
local BaseHandler = require("api_deepseek.base")
local json = require("rapidjson")
local koutil = require("util")
local logger = require("logger")
local tr = require("deeptranslate_tr").tr
local T = require("ffi/util").template

local OpenAIHandler = BaseHandler:new({
    name = "openai",
})

-- Parameters whitelisted for pass-through into /chat/completions request body.
OpenAIHandler.SupportedOptions = {
    ["temperature"]             = true,
    ["top_p"]                   = true,
    ["max_completion_tokens"]   = true,
    ["max_tokens"]              = true,
    ["reasoning_effort"]        = true,
    ["reasoning"]               = true,
    ["thinking"]                = true,  -- DeepSeek: { type = "disabled" } / { type = "enabled" }
    ["thinking_budget"]         = true,
    ["enable_thinking"]         = true,
}

function OpenAIHandler:SyncOptions(querier)
    BaseHandler.SyncOptions(self, querier)
    self.reasoning_key = nil
end

--- Return the full API endpoint URL by appending the chat completions path.
function OpenAIHandler:getApiUrl()
    return self.base_url .. "/chat/completions"
end

--- Build a JSON request body for the OpenAI-compatible API.
function OpenAIHandler:buildRequestBody(messages, query_option)
    local body = {
        model      = self.model,
        messages   = messages,
    }
    if type(self.additional_parameters) == "table" and next(self.additional_parameters) then
        for o, v in pairs(self.additional_parameters) do
            if self.SupportedOptions[o] then body[o] = v end
        end
    end
    return body
end

function OpenAIHandler:query(message_history, query_option)
    local headers = {
        ["Content-Type"]  = "application/json",
        ["Authorization"] = "Bearer " .. self.api_key,
    }

    local body = self:buildRequestBody(message_history, query_option)
    local requestBody = json.encode(body)

    local status, code, response = self:makeRequest(self:getApiUrl(), headers, requestBody)

    -- Technical payload for the "Details" window: never shown on the first screen.
    local function tech_detail()
        return T("POST %1\n%2: %3\n\n%4",
            self:getApiUrl(), "HTTP/status", tostring(code or "unknown"),
            tostring(response or ""))
    end

    if not status then
        if code == BaseHandler.CODE_CANCELLED then
            return nil, BaseHandler.CODE_CANCELLED
        end
        -- Try to surface a structured error message from the response body
        if response and #response > 0 then
            local ok, rd = pcall(json.decode, response)
            if ok then
                local err_msg = koutil.tableGetValue(rd, "error", "message")
                if err_msg then return nil, err_msg, code, tech_detail() end
            end
        end
        return nil, tr("Provider request failed.", "Запит до провайдера не вдався."),
            code, tech_detail()
    end

    local ok, responseData = pcall(json.decode, response)
    if not ok or not responseData then
        logger.warn(self.name, "failed to parse response:", response)
        return nil, tr("Unreadable response from the provider.",
                       "Незрозуміла відповідь провайдера."), "BAD_RESPONSE", tech_detail()
    end

    local content = koutil.tableGetValue(responseData, "choices", 1, "message", "content")
    if not content or content == "" then
        local err_msg = koutil.tableGetValue(responseData, "error", "message")
        if err_msg then return nil, err_msg, code, tech_detail() end
        return nil, tr("The provider returned an empty answer.",
                       "Провайдер повернув порожню відповідь."), "BAD_RESPONSE", tech_detail()
    end

    return content, nil
end

return OpenAIHandler
