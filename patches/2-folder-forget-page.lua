--[[
    2-folder-forget-page.lua
    Version: 1.0
    KOReader запам'ятовує останню сторінку кожної теки (FileChooser.path_items),
    тому після виходу нагору і повторного заходу відкривається та сама сторінка.
    Цей патч скидає збережену позицію теки, яку користувач покидає (onFolderUp):
    повторний вхід у будь-яку теку починається зі сторінки 1.
]]

local FileChooser = require("ui/widget/filechooser")

local orig_onFolderUp = FileChooser.onFolderUp

function FileChooser:onFolderUp()
    if self.path_items then
        -- Не запам'ятовувати сторінку теки, з якої виходимо нагору
        self.path_items[self.path] = nil
    end
    return orig_onFolderUp(self)
end
