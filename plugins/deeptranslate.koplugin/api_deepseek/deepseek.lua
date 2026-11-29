-- Version 1.0 - DeepSeek handler для deeptranslate.koplugin (виокремлено з assistant.koplugin).
local DeepSeekHandler = require("api_deepseek.openai"):new({
    name = "DeepSeek",
})
return DeepSeekHandler