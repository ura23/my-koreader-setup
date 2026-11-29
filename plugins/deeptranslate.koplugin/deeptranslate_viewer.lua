-- Version 1.9 - переглядач результату для deeptranslate.koplugin (обрізано з assistant_viewer.lua).
-- Прибрано: notebook/save, askAnotherQuestion, suggestions, quicknote.
-- 1.1: scrollToPage локалізовано — не патчиться глобальний прототип ScrollHtmlWidget.
-- 1.2: кнопка "Вставити" показується лише коли редагування книги увімкнено
--      (enable_book_editing).
-- 1.3: display_text рендериться замість text (основний + альтернативні переклади),
--      тоді як text лишається основним для Copy/Insert/Add note.
-- 1.4: виправлено краш "Додати нотатку" (attempt to index local 'a'): коли
--      переклад викликано як дію виділення за замовчуванням, ядро очищає
--      виділення (лишає selected_text_backup), тож saveHighlight нічого не
--      створював. Тепер виділення відновлюється з backup, а nil-індекс
--      перевіряється (замість крашу — попередження).
-- 1.5: прибрано порожній рядок над перекладом: у VIEWER_CSS знято верхній
--      margin у першого блочного елемента (MuPDF дає p{margin:1em 0}).
-- 1.6: відступи вікна задаються в файлі налаштувань окремо для кожної сторони
--      (viewer_margin_left/right/top/bottom, дефолт 15 design px); асиметричні
--      значення також зсувають вікно (layout region зміщується).
-- 1.7: у вікні аналізу додано кнопку "Видалити" (erase_source → Anki-запис);
--      прибрано кнопки скролу ⇱/⇲ (достатньо свайпів) і мертвий
--      _buttons_scroll_callback.
-- 1.8: у вікні аналізу (де задано erase_source) нижні кнопки дій
--      (Вставити/Копіювати/Нотатка/Видалити) виконують дію і закривають вікно;
--      повідомлення про УСПІХ не показуються, а про ПОМИЛКИ — лишаються (і
--      вікно тоді не закривається). У звичайному вікні перекладу — без змін.
-- 1.9: попередження (немає підсвічування, немає тексту, нотатку не збережено)
--      показуються через deeptranslate_notify (тости).
local BD = require("ui/bidi")
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local FrameContainer = require("ui/widget/container/framecontainer")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local MovableContainer = require("ui/widget/container/movablecontainer")
local Notification = require("ui/widget/notification")
local ScrollHtmlWidget = require("ui/widget/scrollhtmlwidget")
local Size = require("ui/size")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local tr = require("deeptranslate_tr").tr
local InfoMessage = require("ui/widget/infomessage")
local Notify = require("deeptranslate_notify")
local Screen = Device.screen
local MD = require("deeptranslate_mdparser")

-- Jump a ScrollHtmlWidget to a specific page (used only by this viewer).
-- Kept as a local helper instead of patching the global prototype.
local function scrollTextToPage(scroll_widget, page_num)
  if page_num > scroll_widget.htmlbox_widget.page_count then
    page_num = scroll_widget.htmlbox_widget.page_count
  end
  scroll_widget.htmlbox_widget:setPageNumber(page_num)
  scroll_widget:_updateScrollBar()
  scroll_widget.htmlbox_widget:freeBb()
  scroll_widget.htmlbox_widget:_render()
  if scroll_widget.dialog.movable and scroll_widget.dialog.movable.alpha then
      scroll_widget.dialog.movable.alpha = nil
      UIManager:setDirty(scroll_widget.dialog, function()
          return "partial", scroll_widget.dialog.movable.dimen
      end)
  else
      UIManager:setDirty(scroll_widget.dialog, function()
          return "partial", scroll_widget.dimen
      end)
  end
end

local VIEWER_CSS = [[
@page {
    margin: 0;
    font-family: 'Noto Sans CJK TC', 'Noto Sans Arabic', 'Noto Sans Devanagari UI', 'Noto Sans Bengali UI', 'FreeSans', 'Noto Sans', sans-serif;
}

body {
    margin: 0;
    line-height: 1.25;
    padding: 0;
}

/* MuPDF's built-in sheet gives the first paragraph a 1em top margin, which
   shows up as an empty line above the translation. Drop the top margin of the
   first block element only (spacing between blocks is unaffected). */
p:first-child, h1:first-child, h2:first-child, h3:first-child, h4:first-child,
h5:first-child, h6:first-child, ul:first-child, ol:first-child, dl:first-child,
pre:first-child, blockquote:first-child, hr:first-child { margin-top: 0; }

blockquote, dd, pre {
    margin: 0 1em;
    font-size: 0.8em;
}

ol, ul, menu {
    margin: 0;
    padding-left: 1.5em;
}

ul {
    list-style-type: disc;
}

ul ul {
    list-style-type: disc !important;
}

ul ul ul {
    list-style-type: disc !important;
}

li {
    list-style-type: disc !important;
}

ul li a {
    display: inline-block;
}

table {
    margin: 0;
    padding: 0;
    border-collapse: collapse;
    border-spacing: 0;
    font-size: 0.8em;
}

table td, table th {
    border: 1px solid black;
    padding: 0;
}
]]

local RTL_CSS = [[
body {
    direction: rtl !important;
    text-align: right !important;
}
]]

local ChatGPTViewer = InputContainer:extend {
  title = nil,
  text = nil,
  -- What to render (main translation + optional alternate translations). When
  -- nil, `text` is rendered. `text` itself always holds the main translation
  -- used by the Copy/Insert/Add-note actions.
  display_text = nil,
  highlighted_text = nil,
  width = nil,
  height = nil,
  buttons_table = nil,

  title_face = nil,
  title_multilines = nil,
  title_shrink_font_to_fit = nil,
  text_padding = Size.padding.large,
  text_margin = Size.margin.small,
  button_padding = Size.padding.default,
  add_default_buttons = nil,
  default_hold_callback = nil,

  disable_add_note = false,
  -- Source of the translation whose Anki entry a "Delete" button can remove.
  -- Set by main.lua only in the analysis flow (after a translation), so the
  -- button appears there and not in the plain translation viewer.
  erase_source = nil,
}

local active_chatgpt_viewer = nil

function ChatGPTViewer:init()
  self.align = "center"
  local sw, sh = Screen:getWidth(), Screen:getHeight()
  local settings = self.assistant and self.assistant.settings
  local function sc(n) return Screen:scaleBySize(n) end
  -- Window insets from each screen edge, configurable per side in the plugin
  -- settings file (settings/deeptranslate/deeptranslate.lua), default 15 design
  -- px. Asymmetric values also shift the window (the layout region is offset).
  local function inset(key)
    local v = settings and tonumber(settings:readSetting(key)) or nil
    if v == nil or v ~= v then v = 15 end -- also rejects NaN
    return math.max(0, sc(v))
  end
  local margin_left   = inset("viewer_margin_left")
  local margin_right  = inset("viewer_margin_right")
  local margin_top    = inset("viewer_margin_top")
  local margin_bottom = inset("viewer_margin_bottom")

  self.width  = self.width  or math.max(1, sw - margin_left - margin_right)
  self.height = self.height or math.max(1, sh - margin_top - margin_bottom)
  -- The rectangle the (centered) window is laid out in. Offsetting it by the
  -- per-side insets makes asymmetric margins actually move the window.
  self.region = Geom:new {
    x = margin_left,
    y = margin_top,
    w = self.width,
    h = self.height,
  }

  if Device:hasKeys() then
    self.key_events.Close = { { Device.input.group.Back } }
  end

  if Device:isTouchDevice() then
    local range = Geom:new {
      x = 0, y = 0,
      w = Screen:getWidth(),
      h = Screen:getHeight(),
    }
    self.ges_events = {
      TapClose = {
        GestureRange:new { ges = "tap", range = range },
      },
      Swipe = {
        GestureRange:new { ges = "swipe", range = range },
      },
      MultiSwipe = {
        GestureRange:new { ges = "multiswipe", range = range },
      },
      HoldStartText = {
        GestureRange:new { ges = "hold", range = range },
      },
      HoldPanText = {
        GestureRange:new { ges = "hold", range = range },
      },
      HoldReleaseText = {
        GestureRange:new { ges = "hold_release", range = range },
        args = function(text, hold_duration, start_idx, end_idx, to_source_index_func)
          self:handleTextSelection(text, hold_duration, start_idx, end_idx, to_source_index_func)
        end
      },
      ForwardingTouch = { GestureRange:new { ges = "touch", range = range, }, },
      ForwardingPan = { GestureRange:new { ges = "pan", range = range, }, },
      ForwardingPanRelease = { GestureRange:new { ges = "pan_release", range = range, }, },
    }
  end

  if active_chatgpt_viewer and active_chatgpt_viewer ~= self then
    UIManager:close(active_chatgpt_viewer)
  end

  active_chatgpt_viewer = self

  local titlebar = TitleBar:new {
    width = self.width,
    align = "left",
    with_bottom_line = true,
    title = self.title or "",
    title_face = self.title_face,
    title_multilines = self.title_multilines,
    title_shrink_font_to_fit = self.title_shrink_font_to_fit,
    close_callback = function() self:onClose() end,
    close_hold_callback = function() self:onClose() end,
    show_parent = self,
  }

  -- Analysis window (opened from the popup's "explain" action): its bottom
  -- action buttons perform the action and close the window silently — no
  -- InfoMessage confirmations. erase_source is set by main.lua only there.
  local analysis = self.erase_source ~= nil and self.erase_source ~= ""

  -- No scroll buttons: swiping over the text is enough (onSwipe scrolls by a
  -- page). Only the Close button is added by default.
  local default_buttons = {}

  table.insert(default_buttons, {
    text = tr("Close", "Закрити"),
    id = "close",
    callback = function()
      self:onClose()
    end,
    hold_callback = self.default_hold_callback,
  })

  local buttons = self.buttons_table or {}
  if self.add_default_buttons or not self.buttons_table then
    table.insert(buttons, default_buttons)
  end

  -- Insert button (write the translation into the book's text)
  if self.assistant and self.assistant.onInsertTranslation
      and self.assistant:isBookEditingEnabled()
      and self.highlighted_text and self.highlighted_text ~= "" then
      local insert_button = {
          text = tr("Insert", "Вставити"),
          callback = function()
              -- Analysis window: close only after a successful insertion;
              -- failures still show their message and keep the window open.
              self.assistant:onInsertTranslation(self.highlighted_text, self.text,
                  analysis and function() self:onClose() end or nil)
          end
      }
      table.insert(buttons[#buttons], #(buttons[#buttons]), insert_button)
  end

  -- Copy button
  local copy_button = {
      text = tr("Copy", "Копіювати"),
      callback = function()
          if self.text and self.text ~= "" then
              Device.input.setClipboardText(self.text)
          end
          if analysis then
              self:onClose()
          elseif self.text and self.text ~= "" then
              UIManager:show(InfoMessage:new{
                  text = tr("Text copied to the clipboard", "Текст скопійовано в буфер обміну"),
                  timeout = 3,
              })
          end
      end
  }
  table.insert(buttons[#buttons], #(buttons[#buttons]), copy_button)

  -- Add Note button (save translation as a book note)
  if self.ui and not self.disable_add_note then
      local add_note_button = {
          text = tr("Add Note", "Нотатка"),
          callback = function()
              local ui = self.ui
              if not ui or not ui.highlight then
                  Notify.show("highlight_unavailable")
                  return
              end

              if not self.text or self.text == "" then
                  Notify.show("no_note_text")
                  return
              end

              -- When translation is the default highlight action, the core
              -- ReaderHighlight:onTranslateText() clears the selection (keeping
              -- a backup) before showing the translation. Restore it so the
              -- note/highlight can be recreated from the original positions.
              local hl = ui.highlight
              if not hl.selected_text and hl.selected_text_backup then
                  hl.selected_text = hl.selected_text_backup
              end

              local index = ui.highlight:saveHighlight(true)
              if not index then
                  Notify.show("note_not_saved")
                  return
              end
              local a = ui.annotation and ui.annotation.annotations
                  and ui.annotation.annotations[index]
              if not a then return end
              a.note = self.text
              ui:handleEvent(Event:new("AnnotationsModified",
                                      { a, nb_highlights_added = -1, nb_notes_added = 1 }))

              if analysis then
                  -- Analysis window: close silently on success (warnings above
                  -- are still shown and keep the window open).
                  self:onClose()
              else
                  UIManager:show(InfoMessage:new{
                      text = tr("Note added successfully", "Нотатку успішно додано"),
                      timeout = 2
                  })
              end
          end
      }
      table.insert(buttons[#buttons], #(buttons[#buttons]), add_note_button)
  end

  -- Delete button (analysis window only): removes this pair from Anki.
  if self.assistant and self.assistant.onDeleteAnkiEntry and self.erase_source then
      local delete_button = {
          text = tr("Delete", "Видалити"),
          callback = function()
              -- Analysis window: close on a successful removal; "not found" is
              -- still reported and keeps the window open.
              local removed = self.assistant:onDeleteAnkiEntry(self.erase_source, analysis)
              if analysis and removed then self:onClose() end
          end,
      }
      table.insert(buttons[#buttons], #(buttons[#buttons]), delete_button)
  end

  self.button_table = ButtonTable:new {
    width = self.width - 2 * self.button_padding,
    buttons = buttons,
    zero_sep = true,
    show_parent = self,
  }

  local textw_height = self.height - titlebar:getHeight() - self.button_table:getSize().h

  self.scroll_text_w = self:_buildScrollWidget(textw_height)

  self.textw = FrameContainer:new {
    padding = self.text_padding,
    margin = self.text_margin,
    bordersize = 0,
    self.scroll_text_w
  }

  self.frame = FrameContainer:new {
    radius = Size.radius.window,
    padding = 0,
    margin = 0,
    background = Blitbuffer.COLOR_WHITE,
    VerticalGroup:new {
      titlebar,
      CenterContainer:new {
        dimen = Geom:new {
          w = self.width,
          h = self.textw:getSize().h,
        },
        self.textw,
      },
      CenterContainer:new {
        dimen = Geom:new {
          w = self.width,
          h = self.button_table:getSize().h,
        },
        self.button_table,
      }
    }
  }
  self.movable = MovableContainer:new {
    ignore_events = {
      "swipe", "hold", "hold_release", "hold_pan",
      "touch", "pan", "pan_release",
    },
    self.frame,
  }
  self[1] = WidgetContainer:new {
    align = self.align,
    dimen = self.region,
    self.movable,
  }
end

function ChatGPTViewer:onCloseWidget()
  self.text = ""
  self.message_history = nil
  self.highlighted_text = nil

  if active_chatgpt_viewer == self then
    active_chatgpt_viewer = nil
  end

  if InputContainer.onCloseWidget then
    InputContainer.onCloseWidget(self)
  end

  UIManager:setDirty(self, function()
    return "partial", self.frame.dimen
  end)
end

function ChatGPTViewer:onShow()
  UIManager:setDirty(self, function()
    return "partial", self.frame.dimen
  end)
  return true
end

function ChatGPTViewer:onTapClose(arg, ges_ev)
  if self.button_table then
    for _, button_row in ipairs(self.button_table.buttons) do
      for _, button in ipairs(button_row) do
        if button.id == "close" and button.dimen then
          if ges_ev.pos:intersectWith(button.dimen) then
            self:onClose()
            return true
          end
        end
      end
    end
  end

  if ges_ev.pos:notIntersectWith(self.frame.dimen) then
    self:onClose()
    return true
  end

  return false
end

function ChatGPTViewer:onClose()
  UIManager:close(self)
  if self.close_callback then self.close_callback() end

  if self.ui and self.ui.highlight then
    if not (self.ui.highlight.highlight_dialog
        or (self.ui.dictionary and self.ui.dictionary.dict_window)) then
      self.ui.highlight:clear()
    end
  end

  return true
end

function ChatGPTViewer:onMultiSwipe(arg, ges_ev)
  self:onClose()
  return true
end

function ChatGPTViewer:onSwipe(arg, ges)
  if ges.pos:intersectWith(self.textw.dimen) then
    local direction = BD.flipDirectionIfMirroredUILayout(ges.direction)
    if direction == "west" then
      self.scroll_text_w:scrollText(1)
      return true
    elseif direction == "east" then
      self.scroll_text_w:scrollText(-1)
      return true
    else
      UIManager:setDirty(nil, "full")
      return false
    end
  end
  return self.movable:onMovableSwipe(arg, ges)
end

function ChatGPTViewer:onHoldStartText(_, ges)
  return self.movable:onMovableHold(_, ges)
end

function ChatGPTViewer:onHoldPanText(_, ges)
  if self.movable._touch_pre_pan_was_inside then
    return self.movable:onMovableHoldPan(_, ges)
  end
end

function ChatGPTViewer:onHoldReleaseText(_, ges)
  return self.movable:onMovableHoldRelease(_, ges)
end

function ChatGPTViewer:onForwardingTouch(arg, ges)
  if not ges.pos:intersectWith(self.textw.dimen) then
    return self.movable:onMovableTouch(arg, ges)
  else
    self.movable._touch_pre_pan_was_inside = false
  end
end

function ChatGPTViewer:onForwardingPan(arg, ges)
  if self.movable._touch_pre_pan_was_inside or self.movable._moving then
    return self.movable:onMovablePan(arg, ges)
  end
end

function ChatGPTViewer:onForwardingPanRelease(arg, ges)
  return self.movable:onMovablePanRelease(arg, ges)
end

function ChatGPTViewer:handleTextSelection(text, hold_duration, start_idx, end_idx, to_source_index_func)
  if Device:hasClipboard() then
    UIManager:show(Notification:new {
      text = start_idx == end_idx and tr("Word copied to clipboard.", "Слово скопійовано в буфер обміну.")
          or tr("Selection copied to clipboard.", "Виділення скопійовано в буфер обміну."),
    })
  end
end

function ChatGPTViewer:_buildCSS()
  local rtl = self.assistant.ui_language_is_rtl
  return VIEWER_CSS .. (rtl and RTL_CSS or "")
end

function ChatGPTViewer:_renderMarkdown()
  local html_body, err = MD(self.display_text or self.text)
  if err then
    html_body = self.display_text or self.text or "Missing text."
  end
  return html_body
end

-- Build a ScrollHtmlWidget for the current text.
function ChatGPTViewer:_buildScrollWidget(outer_height)
  return ScrollHtmlWidget:new{
    html_body = self:_renderMarkdown(),
    css = self:_buildCSS(),
    default_font_size = Screen:scaleBySize(
      self.assistant.settings:readSetting("font_size") or 20),
    width = self.width - 2 * self.text_padding - 2 * self.text_margin,
    height = outer_height - 2 * self.text_padding - 2 * self.text_margin,
    dialog = self,
  }
end

function ChatGPTViewer:update(new_text)
  if not self.text or #new_text > #self.text then
    self.text = new_text

    local last_page_num = self.scroll_text_w.htmlbox_widget.page_count

    self.scroll_text_w = self:_buildScrollWidget(self.textw:getSize().h)

    self.textw:clear()
    self.textw[1] = self.scroll_text_w

    scrollTextToPage(self.scroll_text_w, 1)
    UIManager:scheduleIn(0.25, function ()
      scrollTextToPage(self.scroll_text_w, last_page_num)
    end)
  end
end

return ChatGPTViewer
