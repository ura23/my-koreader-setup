-- Version 1.33 - спливаюче вікно результату перекладу (за мотивами foot-cream.koplugin).
-- Перероблено з одноразової функції на клас TranslationPopup (InputContainer):
--   * показує прогрес-текст ("Перекладається ...") під час запиту;
--   * setText() безшовно замінює текст на отриманий переклад;
--   * підтримує dismiss_callback → може бути "trap widget" для скасування запиту.
-- 1.3: ширина картки обрізається за фактично перенесеними рядками (без порожньої
--      смуги праворуч при переносі слова).
-- 1.4: регіональний refresh при показі/закритті (без повноекранного блимання).
-- 1.5: вигляд попапа (розмір шрифту, рамка, радіус, відступи, макс. ширина/висота)
--      налаштовується вручну в файлі налаштувань плагіна.
-- 1.6: ліва іконка змінна: за замовчуванням хрестик (стирає пару з журналу книги
--      і Anki), при popup_icon_action = "insert" — олівець (вставка в книгу).
-- 1.7: хрестик передає onEraseTranslation прапорець _translation_logged —
--      стирається лише те, що записав цей переклад; без повідомлень.
-- 1.8: іконка "олівець" (insert) показується лише коли редагування книги
--      увімкнено (enable_book_editing); інакше — хрестик (erase).
-- 1.9: третій варіант popup_icon_action = "alt" — іконка обертання, яка
--      перекладає той самий текст іншим рушієм (DeepSeek <-> Google).
-- 1.10: для "alt" використовується власна іконка плагіна swap.svg (з відкатом
--       на стокову appbar.rotation.svg, якщо шлях плагіна недоступний).
-- 1.11: display_text — рендериться воно (основний + альтернативні переклади),
--       тоді як text лишається основним перекладом для вставки/копіювання.
-- 1.12: кнопка alt стала перемикачем рушіїв: попап не закривається, а оновлюється
--       на місці; provider зберігає, який рушій зараз показано (для кешу в main).
-- 1.13: дія тапу по картці тепер задається налаштуванням popup_tap_action:
--       "copy" (дефолт) — копіювати переклад; "erase" — стерти щойно додану
--       пару з журналу книги та Anki (onEraseTranslation, з повідомленням).
-- 1.14: прибрано Notification при тапі по картці (копіювати/стерти) — дії
--       виконуються без будь-яких спливаючих повідомлень.
-- 1.15: додано setProgressText() — оновлення тексту прогресу на місці між
--       автоматичними повторними спробами (зберігає in_progress і
--       dismiss_callback, тож тап досі скасовує запит).
-- 1.16: додано налаштування popup_margin_x — мінімальний відступ попапу від
--       лівого/правого краю екрана (раніше картка могла впиратися в самий край).
-- 1.17: додано налаштування popup_margin_y — вертикальний відступ попапу від
--       виділеного слова (вгору/вниз), раніше був жорстко зашитий sc(10).
-- 1.18: horizontal anchor_x: попап якориться до фрагмента слова, перенесеного
--       на новий рядок (напр. "дума-ти"), а не до центру об'єднавчого box
--       (той сягав майже всієї ширини й клав картку посередині сторінки).
-- 1.19: якір тепер застосовується і по вертикалі: main.lua передає у rect сам
--       фрагмент під пальцем (а не об'єднавчий box), тож попап ставиться над/під
--       цим рядком, а не рядком вище. Поле anchor_x прибрано.
-- 1.20: main.lua передає у rect комбінований бокс для багатослівного виділення
--       (вертикаль - усього блоку, горизонталь - фрагмента під пальцем). Код
--       попапа не змінюється - лише уточнено коментар до поля rect.
-- 1.21: додано _droppedPlacement: для багатослівного багаторядкового виділення
--       картка може опускатися до рядка під пальцем, перекриваючи лише
--       невиділений текст верхнього рядка. Опускання лише якщо прямокутник
--       картки не перетинає жоден виділений фрагмент (перевірка 2D-перетину;
--       за потреби - горизонтальний зсув). Інакше - як раніше, над блоком.
-- 1.22: багатослівне виділення центрується по рядку, над яким картка висить
--       (верхній над блоком, нижній під блоком), і стрілка цілиться в той самий
--       рядок (раніше - за фрагментом під пальцем). Опускання тепер не
--       застосовується до "великих" карток (вищих за ~2 рядки) - такі лишаються
--       над блоком.
-- 1.23: нове налаштування popup_scroll (дефолт true). Якщо false - картка не
--       використовує внутрішню прокрутку, а росте до вмісту (аж до висоти
--       екрана); разом із меншим popup_max_w можна отримати вузьку високу
--       картку без прокрутки.
-- 1.24: прибрано поріг висоти (2 рядки) в _droppedPlacement, який блокував
--       опускання у вузькому режимі (popup_max_w малий => багато рядків =>
--       картка завжди вища за 2 рядки). Тепер опускання визначають лише
--       "вміщається на екрані" (y >= 0) і "не перекриває виділені фрагменти".
-- 1.25: опційний перенос довгих слів з дефісом (popup_hyphenate): слова, ширші
--       за картку, заздалегідь рвуться як "склад-\nсклад" (переважно після
--       голосної через RenderText), щоб xtext не розривав їх голим розривом.
--       Лише для показу - журнал/Anki/вставка лишаються без переносів.
-- 1.26: міряння ширини слова переведено з RenderText на TextWidget (той самий
--       рушій, що й рендер: xtext), бо RenderText міг давати іншу ширину для
--       кирилиці через fallback-шрифти, і перенос не спрацьовував. Додано
--       лог, чи застосовано перенос. Пошук точки - бінарним пошуком. Перенос
--       запускається лише якщо xtext справді розірвав слово (дешева проба).
-- 1.27: перенос переписано на жадібне складання рядків (wrapHyphenated): слово,
--       яке не вміщається в залишок рядка, кладе в нього стільки, скільки
--       влазить, із дефісом ("шви-"), а решту продовжує з нового рядка. Раніше
--       переносилися лише слова, ширші за всю картку, тож xtext просто переносив
--       ціле слово на новий рядок. Ширини міряються TextWidget (xtext).
-- 1.28: прогноз позиції, щоб попап не стрибав з 2-го рядка на 1-й: поки
--       показується прогрес-попап, з виділеного source оцінюється майбутній
--       розмір картки (×1.2), і рішення drop/над блоком фіксується в
--       _drop_mode; результат його перевикористовує.
-- 1.29: popup_icon_action отримав четвертий варіант "explain" — іконка лупи
--       (appbar.search.svg): закриває попап і відкриває ChatGPTViewer з
--       перекладом та аналізом нюансів/ідіом (onExplainText у main.lua).
-- 1.30: кнопка "explain" більше не закриває попап: він лишається на екрані,
--       main.lua замінює його текст на "Аналізую ..." і використовує як
--       прогрес-віджет (тап скасовує запит); попап ховається лише перед
--       показом вікна результату.
-- 1.31: Fixed crash when a long translation shows a scrollbar: ScrollTextWidget
--       needs a "dialog" for its regional refresh (updateScrollBar indexed a nil
--       dialog on the first swipe). A tap on the scrollable text now performs
--       the card action (copy/erase) instead of paging; swipe/pan still scroll.
-- 1.32: setError() renders an error notice in place of the translation (used by
--       deeptranslate_notify for the "popup" surface).
-- 1.33: the error card has no action icon and a tap anywhere closes it.
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Geom = require("ui/geometry")
local Font = require("ui/font")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Widget = require("ui/widget/widget")
local InputContainer = require("ui/widget/container/inputcontainer")
local FrameContainer = require("ui/widget/container/framecontainer")
local OverlapGroup = require("ui/widget/overlapgroup")
local GestureRange = require("ui/gesturerange")
local CenterContainer = require("ui/widget/container/centercontainer")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local ImageWidget = require("ui/widget/imagewidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local ScrollTextWidget = require("ui/widget/scrolltextwidget")
local TextWidget = require("ui/widget/textwidget")

local Screen = Device.screen

-- Vowels used to prefer a hyphenation point right after a vowel (looks nicer).
-- Ukrainian + Latin; other scripts just fall back to the longest fitting prefix.
local HYPHEN_VOWELS = "аеєиіїоуюяАЕЄИІЇОУЮЯaeiouyAEIOUY"

local function utf8Chars(s)
    local chars = {}
    for ch in s:gmatch(".[\128-\191]*") do
        chars[#chars + 1] = ch
    end
    return chars
end

-- Split a string on "\n", keeping empty lines.
local function splitLines(s)
    local lines = {}
    local start = 1
    while true do
        local nl = s:find("\n", start, true)
        if not nl then
            lines[#lines + 1] = s:sub(start)
            break
        end
        lines[#lines + 1] = s:sub(start, nl - 1)
        start = nl + 1
    end
    return lines
end

--- Greedy line wrapping with end-of-line hyphenation. Fills each line up to
--- `target_w`; when a word does not fit the remaining space, puts as much as
--- fits (vowel-preferred split) plus "-" on the current line and continues the
--- rest on the next line. Words longer than a full line are split repeatedly.
--- Widths are measured with the SAME engine the popup renders with (TextWidget
--- → xtext), so a produced line never needs to be re-wrapped by xtext.
--- Display-only helper: the logged/inserted translation is left untouched.
--- @param text string
--- @param face table FontFace
--- @param target_w number wrap width in px
--- @param min_piece number minimum characters kept before/after a split
--- @return string text with explicit "\n" (and "-") breaks
local function wrapHyphenated(text, face, target_w, min_piece)
    local widths = {}
    local function measure(s)
        local w = widths[s]
        if w == nil then
            local tw = TextWidget:new{ text = s, face = face }
            w = tw:getSize().w
            tw:free()
            widths[s] = w
        end
        return w
    end
    local space_w = measure(" ")

    -- Largest cut index in [min_piece, n-min_piece] so that chars[1..cut].."-"
    -- fits in avail_w; nil when the word cannot be hyphenated there.
    local function cutFor(chars, avail_w)
        local n = #chars
        if n < 2 * min_piece then return nil end
        local lo, hi, best = min_piece, n - min_piece, nil
        while lo <= hi do
            local mid = math.floor((lo + hi) / 2)
            if measure(table.concat(chars, "", 1, mid) .. "-") <= avail_w then
                best = mid
                lo = mid + 1
            else
                hi = mid - 1
            end
        end
        if not best then return nil end
        -- Prefer a break right after a vowel (>= min_piece kept on both sides).
        for i = best, min_piece, -1 do
            if HYPHEN_VOWELS:find(chars[i], 1, true) then return i end
        end
        return best
    end

    local out = {}
    local hyphenated = false
    for _, para in ipairs(splitLines(text)) do
        local cur, cur_w = "", 0
        for word in para:gmatch("%S+") do
            local chars = utf8Chars(word)
            local ww = measure(word)
            local add = (cur ~= "" and space_w or 0) + ww
            if cur_w + add <= target_w then
                if cur == "" then
                    cur, cur_w = word, ww
                else
                    cur, cur_w = cur .. " " .. word, cur_w + add
                end
            else
                -- Does not fit the remaining space: try to hyphenate into it.
                if cur ~= "" then
                    local cut = cutFor(chars, target_w - cur_w - space_w)
                    if cut then
                        cur = cur .. " " .. table.concat(chars, "", 1, cut) .. "-"
                        out[#out + 1] = cur
                        cur, cur_w = "", 0
                        word = table.concat(chars, "", cut + 1, #chars)
                        chars = utf8Chars(word)
                        ww = measure(word)
                        hyphenated = true
                    else
                        out[#out + 1] = cur
                        cur, cur_w = "", 0
                    end
                end
                -- On a fresh line: split the word itself if it is too long.
                while ww > target_w do
                    local cut = cutFor(chars, target_w)
                    if not cut then break end
                    out[#out + 1] = table.concat(chars, "", 1, cut) .. "-"
                    word = table.concat(chars, "", cut + 1, #chars)
                    chars = utf8Chars(word)
                    ww = measure(word)
                    hyphenated = true
                end
                if word ~= "" then cur, cur_w = word, ww end
            end
        end
        out[#out + 1] = cur
    end
    if hyphenated then logger.dbg("DeepTranslate: popup hyphenate applied") end
    return table.concat(out, "\n")
end

-- Triangular "speech bubble" pointer (simplified from foot-cream).
local PointerArrow = Widget:extend{
    width        = 0,
    height       = 0,
    direction    = "up",   -- "up": apex on top; "down": apex on bottom
    apex_offset  = 0,
    border_size  = 1,
    border_color = Blitbuffer.COLOR_BLACK,
    fill_color   = Blitbuffer.COLOR_WHITE,
}

function PointerArrow:getSize()
    return Geom:new{ w = self.width, h = self.height }
end

function PointerArrow:paintTo(bb, x, y)
    local w, h  = self.width, self.height
    local apex  = self.apex_offset
    local bw    = self.border_size
    for row = 0, h - 1 do
        local frac = (self.direction == "up") and ((row + 1) / h) or ((h - row) / h)
        local half = (w * frac) / 2
        local left  = math.floor(apex - half + 0.5)
        local right = math.ceil(apex + half - 0.5)
        bb:paintRect(x + left, y + row, math.max(1, right - left + 1), 1, self.border_color)

        local inner_half = half - bw
        if inner_half > 0 then
            local ileft  = math.floor(apex - inner_half + 0.5)
            local iright = math.ceil(apex + inner_half - 0.5)
            if iright >= ileft then
                bb:paintRect(x + ileft, y + row, iright - ileft + 1, 1, self.fill_color)
            end
        end
    end
end

-- Floating translation card, positioned over the selection.
-- `rect` is the selection's screen bounding box (Geom) resolved by the caller
-- (main.lua), or nil (→ center fallback). `source` is the original highlighted
-- text (used by the "Insert into book" action). While `in_progress`, no
-- copy/insert actions are available and a tap cancels the request.
local TranslationPopup = InputContainer:extend{
    assistant = nil,
    text = nil,            -- main translation (progress text while in_progress)
    display_text = nil,    -- what is rendered (may include alternate translations)
    -- Screen box the popup is anchored to, resolved by main.lua. For a single
    -- word split across line fragments (e.g. a hyphenated word) it is the
    -- fragment under the finger; for a multi-word selection the vertical extent
    -- is that of the whole selection (so the card never covers it) while the
    -- horizontal centre is the fragment under the finger. nil → centred on screen.
    rect = nil,
    -- Full selection geometry resolved by main.lua:
    --   { rect = Geom, fragments = { Geom, ... }, focus = Geom, single_word = bool }
    -- `fragments`/`focus` power the "drop into the top line" placement for a
    -- multi-word multi-line selection. nil → only `rect` is used.
    selection = nil,
    -- Set once from the progress popup ("drop"/"above"): whether the final card
    -- is expected to fit the drop placement. Reused by the result so the popup
    -- does not jump back to the first line. nil → decide from the actual card.
    _drop_mode = nil,
    source = nil,
    in_progress = false,
    dismiss_callback = nil,
    modal = true,
    -- true when the card shows an error notice (e.g. the engine failed to mark
    -- the selection): a tap on the card then only closes it (no copy/erase).
    is_error = false,
    -- set by main.lua: what _logTranslation stored for THIS translation
    -- ({ journal = bool, anki = bool } or nil) — used by the erase cross.
    _translation_logged = nil,
    -- engine that produced the currently displayed result ("deepseek"/"google").
    -- Used by the alt button to toggle to the OTHER engine (main.lua keeps a
    -- per-source cache so a previously obtained result is shown without a
    -- new request).
    provider = nil,
}

--- Try to place the card just above the fragment under the finger (i.e. over the
--- top line of the selection) instead of above the whole selection. This lets a
--- multi-word selection that only partly fills its top line "drop" the card over
--- the unselected text there, for a tighter look. The card is only returned when
--- its rectangle would NOT overlap ANY selected fragment; if it cannot fit, nil
--- is returned and the caller keeps the default (whole-selection) placement.
--- Horizontal centring is on the finger fragment first, then the card is tucked
--- beside a fragment / into a free edge as needed.
--- @param card_size table {w,h}
--- @param sw number screen width
--- @param sh number screen height
--- @param margin_x number minimum gap from screen edges
--- @param margin_y number gap above the selection
--- @return number|nil x, number|nil y
function TranslationPopup:_droppedPlacement(card_size, sw, sh, margin_x, margin_y)
    local sel = self.selection
    if not sel or sel.single_word then return nil end
    local fragments, focus = sel.fragments, sel.focus
    if not focus or not fragments or #fragments < 2 then return nil end

    -- Bottom edge just above the finger line (so the card may cover the line
    -- above it, but never the finger fragment itself).
    local y = math.floor(focus.y - margin_y - card_size.h)
    if y < 0 or y + card_size.h > sh then return nil end

    local x_min = math.ceil(margin_x)
    local x_max = math.floor(sw - card_size.w - margin_x)
    if x_max < x_min then return nil end
    local function clampx(x) return math.max(x_min, math.min(x_max, x)) end

    local function collides(x)
        local x2, y2 = x + card_size.w, y + card_size.h
        for _, f in ipairs(fragments) do
            if x < f.x + f.w and x2 > f.x and y < f.y + f.h and y2 > f.y then
                return true
            end
        end
        return false
    end

    local desired = clampx(math.floor(focus.x + focus.w / 2 - card_size.w / 2))
    if not collides(desired) then return desired, y end

    -- Tuck the card beside a fragment (left/right) or the screen edge, choosing
    -- the valid position closest to the finger-centred one.
    local best
    local function consider(x)
        x = clampx(x)
        if not collides(x) then
            if not best or math.abs(x - desired) < math.abs(best - desired) then
                best = x
            end
        end
    end
    for _, f in ipairs(fragments) do
        consider(math.floor(f.x - card_size.w - margin_x))
        consider(math.floor(f.x + f.w + margin_x))
    end
    consider(x_min)
    consider(x_max)
    if best then return best, y end
    return nil
end

function TranslationPopup:init()
    local assistant = self.assistant
    -- What a tap on the CARD does: copy the translation ("copy", default) or
    -- erase the pair this translation just added ("erase").
    self.tap_action = (assistant and assistant.settings
        and assistant.settings:readSetting("popup_tap_action", "copy")) or "copy"
    local sw = Screen:getWidth()
    local sh = Screen:getHeight()
    local sc = function(n) return Screen:scaleBySize(n) end

    -- Appearance is tweakable by hand in the plugin settings file
    -- (settings/deeptranslate/deeptranslate.lua):
    --   font_size        = 20   (pts)             popup_border   = 1.5  (design px)
    --   popup_radius     = 12   (design px)       popup_pad_h    = 16   (design px)
    --   popup_pad_v      = 8    (design px)       popup_max_w    = 0.66 (fraction of width)
    --   popup_max_h      = 0.55 (fraction of height) popup_margin_x = 8  (design px)
    --   popup_margin_y   = 10   (design px, gap above/below the selected word)
    --   popup_scroll     = true (allow internal scrollbar; false = grow instead)
    local function num(key, default, lo, hi)
        local v = assistant.settings:readSetting(key)
        v = tonumber(v)
        if v == nil or v ~= v then return default end -- also rejects NaN
        if lo then v = math.max(v, lo) end
        if hi then v = math.min(v, hi) end
        return v
    end

    local font_size = math.max(8, math.floor(num("font_size", 20)))
    local face = Font:getFace("infofont", font_size)

    local pad_h  = sc(num("popup_pad_h", 16, 0))
    local pad_v  = sc(num("popup_pad_v", 8, 0))
    -- Minimum gap kept between the card and the left/right screen edges.
    local margin_x = sc(num("popup_margin_x", 8, 0))
    -- Vertical gap kept between the card and the selected word (above/below it).
    local margin_y = sc(num("popup_margin_y", 10, 0))
    local radius = sc(num("popup_radius", 12, 0))
    local border_px = math.max(1, math.floor(Screen:scaleBySize(num("popup_border", 1.5, 0)) + 0.5))

    -- Cap the content width (~2/3 of the screen) so long text wraps into lines
    -- instead of stretching across the whole page (landscape-friendly). A
    -- smaller popup_max_w = a narrower card with MORE wrapped lines.
    local max_w_frac = num("popup_max_w", 0.66, 0.1, 1)
    local max_h_frac = num("popup_max_h", 0.55, 0.1, 1)
    -- popup_scroll = false: never show the popup's internal scrollbar — the card
    -- grows to fit the wrapped text (up to the full screen height) instead of
    -- being capped at popup_max_h. Combine it with a smaller popup_max_w to get
    -- a narrow, tall, non-scrolling card.
    local allow_scroll = assistant.settings:readSetting("popup_scroll", true) ~= false
    local max_content_w = math.floor(sw * max_w_frac) - 2 * pad_h
    -- Render display_text when set (main + optional alternate translations);
    -- otherwise fall back to text (used for the progress state).
    local answer = self.display_text or self.text or ""
    -- Optional: greedy wrap with end-of-line hyphenation (display only). Replaces
    -- the default word wrapping so that a word not fitting the remaining space
    -- contributes as much as fits plus "-" to the current line.
    if assistant.settings:readSetting("popup_hyphenate", false) ~= false then
        answer = wrapHyphenated(answer, face, max_content_w - sc(2), 3)
    end

    local max_h = math.floor(sh * max_h_frac)
    if not allow_scroll then
        -- Leave room for the card's vertical padding so the grown card still
        -- fits on screen (only a translation taller than the screen scrolls).
        max_h = math.max(max_h, sh - 2 * pad_v)
    end

    -- Measure by wrapping at max_content_w, then shrink the card to the widest
    -- actual (wrapped) line, so a word that wraps to the next line doesn't
    -- leave a big empty gap on the right.
    local meas = TextBoxWidget:new{
        text = answer, face = face, width = max_content_w,
        for_measurement_only = true,
    }
    local content_h = meas:getTextHeight() or max_h
    local wrapped_w = 0
    for _, line in ipairs(meas.vertical_string_list) do
        if line.width and line.width > wrapped_w then wrapped_w = line.width end
    end
    local line_height_px = meas.line_height_px or face.size
    meas:free(true)

    -- +1px buffer against rounding so re-wrapping at this width stays identical.
    local text_w = math.max(sc(40), math.min(wrapped_w + 1, max_content_w))

    local text_widget
    if content_h > max_h then
        text_widget = ScrollTextWidget:new{
            text = answer, face = face, width = text_w, height = max_h,
            scroll_by_pan = true,
            -- ScrollTextWidget refreshes its own region after scrolling and
            -- indexes `self.dialog.movable` for that; without a parent widget it
            -- crashes on the first swipe/tap inside the text.
            dialog = self,
        }
        -- A tap on the text keeps the card's configured action (copy/erase and
        -- close) instead of paging the text; swipe/pan still scroll.
        text_widget:setTapScrollEnabled(false)
    else
        text_widget = TextBoxWidget:new{ text = answer, face = face, width = text_w }
    end

    -- Optional icon on the LEFT of the text (only for a finished translation,
    -- never during the progress state). By default it is a CROSS that erases the
    -- (source → translation) pair from the book's log and the Anki vocabulary.
    -- The plugin setting popup_icon_action selects it:
    --   "erase"   -> cross (remove this pair)
    --   "insert"  -> pencil (into the book, only when in-book editing is enabled)
    --   "alt"     -> swap (re-translate with the other engine)
    --   "explain" -> search/magnifier (close popup, open ChatGPTViewer with
    --                translate+explain nuances/idioms via onExplainText)
    local icon_sz = sc(20)
    local gap = sc(8)
    local left_icon
    local left_action
    if not self.in_progress and not self.is_error and self.source and self.source ~= "" and assistant then
        local action = assistant.settings:readSetting("popup_icon_action", "erase")
        local icon_file
        if action == "insert" and assistant.onInsertTranslation
            and assistant:isBookEditingEnabled() then
            left_action = "insert"
            icon_file = "resources/icons/mdlight/edit.svg"
        elseif action == "alt" and assistant.onAltTranslate then
            left_action = "alt"
            -- Custom swap icon shipped with the plugin (fallback to the built-in
            -- rotation icon if the plugin path is somehow unavailable).
            icon_file = assistant.path and (assistant.path .. "/swap.svg")
                        or "resources/icons/mdlight/appbar.rotation.svg"
        elseif action == "explain" and assistant.onExplainText then
            left_action = "explain"
            icon_file = "resources/icons/mdlight/appbar.search.svg"
        elseif assistant.onEraseTranslation then
            left_action = "erase"
            icon_file = "resources/icons/mdlight/close.svg"
        end
        if left_action then
            left_icon = CenterContainer:new{
                dimen = Geom:new{ w = icon_sz, h = icon_sz },
                ImageWidget:new{
                    file   = icon_file,
                    width  = icon_sz,
                    height = icon_sz,
                    alpha  = true,
                    invert = G_reader_settings:isTrue("night_mode"),
                },
            }
        end
    end

    local card = FrameContainer:new{
        padding_top    = pad_v,
        padding_bottom = pad_v,
        padding_left   = pad_h,
        padding_right  = pad_h,
        radius         = radius,
        bordersize     = border_px,
        background     = Blitbuffer.COLOR_WHITE,
        left_icon and HorizontalGroup:new{
            align = "center",
            left_icon,
            WidgetContainer:new{ dimen = Geom:new{ w = gap, h = 1 } },
            text_widget,
        } or text_widget,
    }
    local card_size = card:getSize()

    logger.dbg("DeepTranslate: popup sizes", "sw", sw, "sh", sh, "pad_h", pad_h,
        "max_content_w", max_content_w, "text_w", text_w,
        "content_h", content_h, "card", card_size.w, card_size.h, "#answer", #answer)

    -- While the progress popup is shown, predict from the selected source text the
    -- size the FINAL card is likely to have and decide ONCE whether the drop will
    -- be possible. The result reuses this decision, so the popup does not jump
    -- from the second line back to the first when the translation arrives.
    if self.in_progress and not self._drop_mode and self.source and self.source ~= "" then
        local src_w
        do
            local tw = TextWidget:new{ text = self.source, face = face }
            src_w = tw:getSize().w
            tw:free()
        end
        local est_w = math.min(max_content_w, math.floor(src_w * 1.2))
        local est_lines = math.max(1, math.ceil((src_w * 1.2) / math.max(1, max_content_w)))
        local est_size = {
            w = est_w + 2 * pad_h + 2 * border_px + sc(20) + sc(8),
            h = est_lines * line_height_px + 2 * pad_v + 2 * border_px,
        }
        self._drop_mode = self:_droppedPlacement(est_size, sw, sh, margin_x, margin_y)
            and "drop" or "above"
        logger.dbg("DeepTranslate: popup drop predicted", self._drop_mode,
            "est", est_size.w, est_size.h)
    end

    -- Position: ALWAYS above the selection when it fits, otherwise below.
    local sel = self.selection
    local fragments = sel and sel.fragments
    -- Multi-word selection: the card (and its arrow) are aligned to the line it
    -- ends up hovering over — the TOP line when placed above the block, the
    -- BOTTOM line when placed below.
    local is_multi = sel and not sel.single_word and fragments and #fragments >= 1

    local ref_top    = self.rect and self.rect.y or (sh / 2)
    local ref_bottom = self.rect and (self.rect.y + self.rect.h) or (sh / 2)
    local above_y = ref_top - margin_y - card_size.h
    local popup_below = above_y < 0

    local hovered
    if is_multi then
        for _, f in ipairs(fragments) do
            if not hovered
                or (popup_below and (f.y + f.h) > (hovered.y + hovered.h))
                or (not popup_below and f.y < hovered.y) then
                hovered = f
            end
        end
    end
    local ref_center_x = hovered and (hovered.x + hovered.w / 2)
        or (self.rect and (self.rect.x + self.rect.w / 2)) or (sw / 2)

    local popup_x = math.max(margin_x, math.min(sw - card_size.w - margin_x,
                         math.floor(ref_center_x - card_size.w / 2)))

    local popup_y
    if above_y >= 0 then
        popup_y = above_y
    else
        popup_y = ref_bottom + margin_y
    end
    popup_y = math.max(0, math.min(sh - card_size.h, popup_y))

    -- For a multi-word selection, try to drop the card into the free area of the
    -- top line (over unselected text only) so it does not float high above the
    -- selection. Skipped for a single (e.g. hyphenated) word, which follows the
    -- fragment under the finger, and when the progress-time prediction said the
    -- final card will not fit (self._drop_mode == "above"). Falls back to the
    -- placement above when the card would cover a selected fragment.
    local dropped_x, dropped_y
    if (self._drop_mode or "drop") ~= "above" then
        dropped_x, dropped_y = self:_droppedPlacement(card_size, sw, sh, margin_x, margin_y)
    end
    if dropped_x then
        popup_x, popup_y, popup_below = dropped_x, dropped_y, false
        logger.dbg("DeepTranslate: popup dropped into top line", popup_x, popup_y)
    end

    card.overlap_offset = { popup_x, popup_y }

    -- Arrow horizontal target: the selected fragment the card hovers over (the
    -- line just below the card's bottom, or just above when the card is below).
    local arrow_target_x = ref_center_x
    if fragments and #fragments >= 1 then
        local card_bottom = popup_y + card_size.h
        local card_top = popup_y
        local target
        if not popup_below then
            for _, f in ipairs(fragments) do
                if f.y >= card_bottom - 1 and (not target or f.y < target.y) then
                    target = f
                end
            end
        else
            for _, f in ipairs(fragments) do
                if (f.y + f.h) <= card_top + 1
                    and (not target or (f.y + f.h) > (target.y + target.h)) then
                    target = f
                end
            end
        end
        if target then arrow_target_x = target.x + target.w / 2 end
    end

    -- Pointer arrow toward the selection, flipped by placement.
    local arrow_w = sc(16)
    local arrow_h = sc(8)
    local apex_min = popup_x + radius + arrow_w / 2
    local apex_max = popup_x + card_size.w - radius - arrow_w / 2
    local apex_x
    if apex_min <= apex_max then
        apex_x = math.max(apex_min, math.min(apex_max, arrow_target_x))
    else
        apex_x = popup_x + card_size.w / 2
    end
    local arrow_x = math.floor(apex_x - arrow_w / 2)
    local arrow_dir, arrow_y
    if popup_below then
        arrow_dir = "up"     -- apex on top, base merges into the card's top edge
        arrow_y   = popup_y - arrow_h + border_px
    else
        arrow_dir = "down"   -- apex on bottom, base merges into the card's bottom edge
        arrow_y   = popup_y + card_size.h - border_px
    end
    local arrow = PointerArrow:new{
        width        = arrow_w,
        height       = arrow_h,
        direction    = arrow_dir,
        apex_offset  = arrow_w / 2,
        border_size  = border_px,
        border_color = Blitbuffer.COLOR_BLACK,
        fill_color   = Blitbuffer.COLOR_WHITE,
    }
    arrow.overlap_offset = { arrow_x, arrow_y }

    self.card      = card
    self.arrow     = arrow
    self.card_rect = Geom:new{ x = popup_x, y = popup_y, w = card_size.w, h = card_size.h }

    -- Absolute screen rect of the left icon (left strip of the card).
    self.left_rect = left_icon and Geom:new{
        x = popup_x,
        y = popup_y,
        w = pad_h + icon_sz + gap,
        h = card_size.h,
    } or nil
    self.left_action = left_action

    self.dimen = Geom:new{ w = sw, h = sh }
    self.ges_events.TapClose = {
        GestureRange:new{
            ges   = "tap",
            range = Geom:new{ w = sw, h = sh },
        },
    }

    self[1] = OverlapGroup:new{
        dimen = Geom:new{ w = sw, h = sh },
        card,
        arrow,
    }
end

-- Bounding box actually painted by this popup (card + pointer arrow).
function TranslationPopup:_paintedRegion()
    local region = self.card_rect:copy()
    local ax, ay = self.arrow.overlap_offset[1], self.arrow.overlap_offset[2]
    return region:combine(Geom:new{ x = ax, y = ay, w = self.arrow.width, h = self.arrow.height })
end

--- Seamlessly swap the displayed text (used when the translation arrives).
--- @param new_text string what to render (main + optional alternate translations)
--- @param new_source string original highlighted text
--- @param main_text string|nil the main translation only (used by insert/copy);
---   defaults to new_text so existing callers keep working.
--- @param provider string|nil engine that produced this result (kept for the
---   alt toggle; nil leaves the current value untouched).
function TranslationPopup:setText(new_text, new_source, main_text, provider)
    local old_region = self:_paintedRegion()
    self:free()
    self.display_text = new_text
    self.text = main_text or new_text
    self.source = new_source
    self.provider = provider or self.provider
    self.in_progress = false
    self.dismiss_callback = nil
    self.is_error = false
    self:init()
    local region = old_region:combine(self:_paintedRegion())
    -- Repaint the union of the old and new card areas *and* the content
    -- underneath (setDirty("all")), so no stale progress text is left behind
    -- when the translation is shorter than the placeholder.
    UIManager:setDirty("all", function()
        return "partial", region
    end)
end

--- Update the progress text IN PLACE while the request is still running (used
--- between automatic retries). Keeps `in_progress` and the `dismiss_callback`
--- wired by Trapper, so a tap still cancels the in-flight request.
--- @param new_text string new progress text to render
function TranslationPopup:setProgressText(new_text)
    local old_region = self:_paintedRegion()
    self:free()
    self.display_text = nil
    self.text = new_text
    self.in_progress = true
    self.is_error = false
    -- NOTE: dismiss_callback is intentionally preserved (not nil-ed) so the
    -- retry can still be cancelled; the next query re-wires it anyway.
    self:init()
    local region = old_region:combine(self:_paintedRegion())
    UIManager:setDirty("all", function()
        return "partial", region
    end)
end

--- Replace the card content with an error notice (tap only closes the card).
--- @param new_text string localized error text
function TranslationPopup:setError(new_text)
    local old_region = self:_paintedRegion()
    self:free()
    self.display_text = nil
    self.text = new_text
    self.in_progress = false
    self.dismiss_callback = nil
    self.is_error = true
    self:init()
    local region = old_region:combine(self:_paintedRegion())
    UIManager:setDirty("all", function()
        return "partial", region
    end)
end

function TranslationPopup:onTapClose(arg, ges_ev)
    if self.in_progress then
        -- Cancel the in-flight request (dismiss_callback is wired by Trapper).
        UIManager:close(self)
        return true
    end
    if self.is_error then
        -- Error notice: a tap anywhere just closes the card.
        UIManager:close(self)
        return true
    end
    if ges_ev and ges_ev.pos then
        if self.left_rect and ges_ev.pos:intersectWith(self.left_rect) then
            if self.left_action == "alt" then
                -- Toggle to the other engine. Do NOT close: main.lua either
                -- swaps a cached result in place (no request) or closes this
                -- popup itself and runs a normal request.
                self.assistant:onAltTranslate(self.source, self.provider, self)
                return true
            end
            if self.left_action == "explain" then
                -- Keep the popup open: main.lua swaps its text to "Analyzing ..."
                -- in place and reuses it as the cancellable progress widget; it
                -- closes the popup itself right before showing the result window.
                self.assistant:onExplainText(self.source, self)
                return true
            end
            UIManager:close(self)
            if self.left_action == "insert" then
                -- Insert the translation into the book.
                self.assistant:onInsertTranslation(self.source, self.text)
            else
                -- Erase exactly what this translation stored (silent). Nothing
                -- recorded (duplicate etc.) => onEraseTranslation does nothing.
                self.assistant:onEraseTranslation(self.source, self._translation_logged)
            end
            return true
        elseif ges_ev.pos:intersectWith(self.card_rect) then
            if self.is_error then
                -- Error notice: no copy/erase action, a tap just closes it.
            elseif self.tap_action == "erase" then
                -- Remove exactly what THIS translation stored (silent when
                -- nothing was recorded, e.g. a duplicate pair).
                local logged = self._translation_logged
                if self.assistant then
                    self.assistant:onEraseTranslation(self.source, logged)
                end
            elseif Device:hasClipboard() then
                Device.input.setClipboardText(self.text)
            end
        end
    end
    UIManager:close(self)
    return true
end

function TranslationPopup:onShow()
    -- Refresh only the card region (not the full screen): the overlay is
    -- full-screen transparent, so a plain show would fall back to a
    -- full-screen partial refresh and cause a visible blink.
    UIManager:setDirty(self, function()
        return "partial", self:_paintedRegion()
    end)
    return true
end

function TranslationPopup:onCloseWidget()
    if self.dismiss_callback then
        self.dismiss_callback()
        self.dismiss_callback = nil
    end
    -- Regional refresh on close so only the card area is redrawn (the reader
    -- beneath is repainted, but we avoid a full-screen flash).
    UIManager:setDirty(nil, function()
        return "partial", self:_paintedRegion()
    end)
end

return TranslationPopup
