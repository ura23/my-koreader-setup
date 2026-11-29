--[[
Set/unset reading status to "complete" (finshed) automatically if `percent_finished` is 100%

* Will also _remove_ complete status from books if they are not at 100% `percent_finished`
* Abandoned/on-hold status should be ignored and not modified.
* This status _probably_ won't persist to the sidecar (but might, no promises).

Implemented as a patch to `DocSettings.saveSetting()` for the key `percent_finished`.
--]]


local DocSettings = require("docsettings")
local FileChooser = require("ui/widget/filechooser")
local filemanagerutil = require("apps/filemanager/filemanagerutil")


local orig_saveSetting = DocSettings.saveSetting
DocSettings.saveSetting = function(self, key, value)
    orig_saveSetting(self, key, value)

    if key == "percent_finished" then
        local summary = self:readSetting("summary")
        if summary then
            local changed = false
            if summary.status == "reading" and value == 1.0 then
                summary.status = "complete"
                changed = true
            elseif summary.status == "complete" and value ~= 1.0 then
                summary.status = "reading"
                changed = true
            end
            if changed then
                orig_saveSetting(self, "summary", summary)
            end
        end
    end
end
