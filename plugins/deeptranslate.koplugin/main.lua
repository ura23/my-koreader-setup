-- Version 1.89 - головний модуль deeptranslate.koplugin (DeepSeek переклад).
-- Виокремлено з assistant.koplugin: лише DeepSeek + переклад з заміною стокового.
-- 1.1: прогрес-попап (TranslationPopup) замість InfoMessage під час запиту,
--      безшовна заміна тексту на переклад після отримання відповіді.
-- 1.2: кешування журналу перекладів у пам'яті (деффер-flush), pcall для
--      syncTranslateOverride та hold-хуків, захист ui.view, md5-хеш для шляхів.
-- 1.3: прибрано forceRePaint перед показом попапу (без повноекранного блимання).
-- 1.4: меню плагіна перенесено в Tools → More tools; прибрано пункт
--      "Перекласти виділення" (не потрібен).
-- 1.5: вставка перекладу тепер підтримує і FB2: deeptranslate_edit.lua перейменовано
--      на deeptranslate_epub_edit.lua, додано deeptranslate_fb2_edit.lua та диспетчер
--      editModuleFor(file) за розширенням файлу.
-- 1.6: журнал перекладів прив'язано до книги (ключ book_journal[md5(шлях)], first-wins),
--      додано постійну Anki-базу (deeptranslate_anki.tsv, append-only, ніколи не очищається);
--      старий глобальний журнал translation_log ігнорується/видаляється.
-- 1.7: перед показом/збереженням перекладу його перша регістрована літера
--      приводиться до регістру першої літери оригіналу (deeptranslate_case.lua).
-- 1.8: журнал тепер зберігається на події onCloseDocument (поки документ ще
--      відкритий) + ключ книги кешується в init — журнал не губиться після
--      перезавантаження книги (раніше FlushSettings приходив після document=nil).
-- 1.9: меню плагіна показується ЛИШЕ в читалці (наявний ui.document);
--      у файловому менеджері пункт меню не додається (як у pagecounter.koplugin).
-- 1.10: дані винесено зі спільного settings/deeptranslate.lua в окрему теку
--       settings/deeptranslate/: налаштування (deeptranslate.lua), Anki-база
--       (deeptranslate_anki.tsv) та per-book журнал книги.
-- 1.11: per-book журнал називається <Назва_файлу>_<md5>.lua (назва книги
--       обрізається вкінці, якщо ім'я надто довге; md5 завжди повний);
--       міграцію legacy book_journal прибрано (переноситься вручну).
-- 1.12: configuration.lua вилучено — модель/API-ключ і вигляд попапа задаються
--       вручну в settings/deeptranslate/deeptranslate.lua (ключі deepseek_*,
--       font_size, popup_*).
-- 1.13: при першому запуску файл налаштувань доповнюється усіма полями конфігів
--       зі значеннями за замовчуванням (deepseek_api_key — порожній).
-- 1.14: лише кириличні переклади записуються (журнал+Anki); некириличні лише
--       показуються. Керується ключем only_save_cyrillic (дефолт true).
-- 1.15: у попапі замість вставки за замовчуванням — хрестик: видаляє пару
--       з журналу книги та Anki-файлу (onEraseTranslation, Anki:remove);
--       ключ popup_icon_action: "erase" (дефолт) або "insert".
-- 1.16: хрестик стирає БЕЗШУМНО і ЛИШЕ те, що записав цей переклад
--       (_logTranslation повертає {journal, anki}); дублікат/незаписаний
--       переклад → нічого не робиться (старі записи не чіпаються).
-- 1.17: Anki-підменю (і пункт "шлях до файлу") прибрано; у головному меню
--       показується лічильник "Словник Anki <всього>/+<з цієї книги>".
-- 1.18: додано альтернативний рушій перекладу — стоковий Google (ui/translator)
--       через api_deepseek/google.lua; вибір рушія в меню (translation_provider),
--       мова для Google береться зі стокових Translation settings KOReader,
--       повертається лише основний переклад (без альтернатив).
-- 1.19: редагування книги (вставка перекладів) стало опційним (enable_book_editing,
--       дефолт true). Якщо вимкнено — per-book журнал не ведеться, а Anki
--       записується завжди (незалежно від налаштування й кириличної перевірки).
-- 1.20: пункт меню-перемикач enable_book_editing прибрано (ключ лишається лише
--       у файлі налаштувань). Якщо enable_book_editing = false, усі пункти
--       редагування (Insert Mode, Insert All, Clear log, Revert) не показуються.
-- 1.21: popup_icon_action отримав третій варіант "alt" — кнопка альтернативного
--       перекладу: той самий текст перекладається іншим рушієм (DeepSeek <-> Google)
--       через окремий querier, не змінюючи активний провайдер. Додано пункт меню
--       "Дія іконки попапа" з підказкою, що перелічує всі опції.
-- 1.22: показ альтернативних перекладів Google (result[6]) під основним (попап і
--       Viewer): ключі show_alternates (дефолт true) та alternates_format
--       ("inline" через кому | "lines" кожна з нового рядка) + підменю в UI.
--       Альтернативи лише показуються, в журнал/Anki/книгу не потрапляють.
-- 1.23: виправлено формати: "inline" тепер main + альтернативи в ОДНОМУ рядку
--       через кому (раніше був порожній рядок і лише альтернативи, тому при
--       одній альтернативі обидва формати виглядали однаково). "lines" — кожна
--       альтернатива з нового рядка (у Viewer — окремі абзаци).
-- 1.24: альтернативи тепер і для DeepSeek: відповідь ділиться за '|'
--       (_split_alternates), перша частина = основний переклад (журнал/Anki/
--       вставка), решта — лише показ. Підменю "Альтернативні переклади" та
--       формати доступні для обох рушіїв (знято Google-only обмеження).
-- 1.25: підменю "Оформлення тексту": first_letter_mode ("match" — як в оригіналі
--       | "lower" — завжди мала) і strip_trailing_punctuation (зрізання кінцевих
--       . , ; : ! ? …). Застосовується до основного й альтернативних перекладів
--       ДО журналу/Anki/вставки, тож зберігається вже нормалізований текст.
-- 1.26: кнопка alt у попапі стала перемикачем рушіїв із кешем на час поточного
--       перекладу: результат кожного рушія запам'ятовується (per-source) і при
--       повторному перемиканні показується без нового запиту; кеш скидається
--       на наступному явному перекладі. Показ результату винесено в _showResult.
-- 1.27: нове налаштування popup_tap_action ("copy" — дефолт | "erase") визначає
--       дію тапу по картці попапа: копіювати переклад або стерти щойно додану
--       пару з журналу книги та Anki. Пункт меню "Дія тапу по попапу".
-- 1.28: опціональний контекст для DeepSeek: context_enabled + context_words
--       (дефолт 5). Коли увімкнено, до запиту додаються слова до і після
--       виділеного (document:getSelectedWordContext) і використовується
--       промпт translate_user_prompt_context, який перекладає лише виділене,
--       але з урахуванням контексту. Пункти меню "Враховувати контекст" і
--       "Слів контексту". Для Google не застосовується.
-- 1.29: пункт меню "Мова перекладу" прибрано — target_language тепер задається
--       лише вручну у файлі налаштувань. Видалено невикористаний
--       showTargetLanguageDialog і require InputDialog.
-- 1.30: виправлено залишкове виділення тексту при увімкненому контексті:
--       _selectionContext викликає getSelectedWordContext з restore_selection=
--       false, щоб витяг контексту не перемальовував і не "залипав" виділенням
--       після закриття попапа.
-- 1.31: кнопка альт-перекладу тепер перезаписує пару, якщо її створив саме цей
--       сеанс перекладу (popup._translation_logged): в Anki і per-book журналі
--       оновлюється переклад на кожне перемикання рушіїв, доки попап відкритий.
--       Якщо пара вже існувала раніше — діє звичайне правило first-wins
--       (нічого не перезаписується).
-- 1.32: контекстний переклад DeepSeek: рушій перекладає ВЕСЬ фрагмент і позначає
--       <<<...>>> саме переклад виділеного; плагін (_extractHighlighted) лишає
--       лише вміст дужок для показу/журналу/Anki/вставки (main + альтернативи).
-- 1.33: перевірка контекстної відповіді (_hasHighlightMarkers): якщо рушій не
--       позначив виділене <<<...>>>, робиться ОДНА повторна спроба із нагадуванням,
--       а якщо маркерів і тоді немає — переклад скасовується з повідомленням
--       (щоб не зберегти весь фрагмент замість виділеного). Коли show_alternates
--       вимкнено, використовуються промпти *_simple без альтернатив (і '|').
-- 1.34: контекстна перевірка робить до 3 автоматичних спроб (progress-попап
--       показує "спроба N/3", тап усе ще скасовує). Якщо після 3 спроб маркерів
--       немає — у САМОМУ попапі показується "Відповідь містить сторонній текст"
--       (is_error: тап лише закриває), замість окремого InfoMessage.
-- 1.35: пункт "Замінити вбудований переклад" перейменовано на "Включити ШІ-переклад"
--       і перенесено на початок меню. Увімкнення примусово ставить дію при виділенні
--       (default_highlight_action) на "translate", зберігаючи попереднє значення
--       (translate_override_prev_action) для відкату; вимкнення повертає його.
--       На старті читалки дія синхронізується, якщо перемикач увімкнено (_syncSelectionAction).
-- 1.36: меню переорганізовано: 1) "Включити ШІ-переклад", 2) підменю "Налаштування"
--       (усі інші пункти), 3) сепаратор і чорний (не сірий) рядок "Словник Anki"
--       (без enabled_func/callback — тап нічого не робить).
-- 1.37: попап прогресу більше не показує "(спроба 1/3)" на кожному перекладі:
--       лічильник видно лише для контекстного шляху і лише з 2-ї спроби.
-- 1.38: варіанти довжини контексту змінено на 3, 5, 7, 11 (було 3, 5, 10, 15).
-- 1.39: попап якориться до фрагмента слова, перенесеного на новий рядок
--       (напр. "дума-ти"): _captureSelectionRect повертає anchor_x (центр
--       фрагмента під пальцем або найширшого), який TranslationPopup
--       використовує замість центру об'єднавчого box (той клав картку
--       посередині сторінки). Для однорядкових слів поведінка не змінюється.
-- 1.40: виправлено 1.39: crengine віддає для слова ОДИН sbox, злитий з
--       фрагментів (credocument.lua:631-638), тож #sboxes == 1 і якір не
--       рахувався. Тепер при одному sbox фрагменти розгортаються повторно
--       через document:getScreenBoxesFromPositions(pos0, pos1, true).
-- 1.41: якір попапа застосовано і по вертикалі: _captureSelectionRect
--       повертає сам бокс фрагмента під пальцем (а не об'єднавчий box), тож
--       попап ставиться над/під потрібним рядком, а не рядком вище. Поле
--       anchor_x у TranslationPopup прибрано (зайве - rect уже і є фрагмент).
-- 1.42: розділено за типом виділення (_selectionAnchorRect): одне перенесене
--       слово -> фрагмент за обома осями; БАГАТОСЛІВНЕ виділення -> вертикаль
--       за об'єднавчим боксом (картка не перекриває жоден рядок блоку), а
--       горизонталь - за фрагментом під пальцем. Раніше (1.41) багатослівне
--       виділення з пальцем на нижньому рядку ставило картку над ним і
--       перекривало верхній рядок.
-- 1.43: _captureSelectionRect повертає не лише rect, а й fragments/focus/
--       single_word (таблиця selection). Якщо верхній рядок багатослівного
--       виділення заповнено лише частково, TranslationPopup може "опустити"
--       картку над рядком під пальцем, перекриваючи лише НЕвиділений текст
--       (за умови, що прямокутник картки не перетинає жоден виділений
--       фрагмент; інакше - як раніше, над усім блоком).
-- 1.44: нове налаштування popup_scroll (дефолт true) у блоці вигляду попапа.
--       popup_scroll=false прибирає внутрішню прокрутку: картка росте до
--       вмісту (до висоти екрана). Разом із меншим popup_max_w дає вузьку
--       високу картку без прокрутки.
-- 1.45: нове налаштування popup_hyphenate (дефолт false). Якщо true - довгі
--       слова (ширші за картку) у попапі переносяться з дефісом (лише показ).
-- 1.46: popup_hyphenate тепер робить повний жадібний перенос у кінці рядка
--       (слово, що не вміщається в залишок, кладе частину з дефісом на поточний
--       рядок, решту - далі). Див. wrapHyphenated у deeptranslate_popup.lua.
-- 1.47: прогрес-попапу передається source, щоб TranslationPopup міг заздалегідь
--       оцінити майбутній розмір картки й зафіксувати позицію (drop/над блоком),
--       уникаючи стрибка попапа з 2-го рядка на 1-й після отримання перекладу.
-- 1.48: popup_icon_action отримав четвертий варіант "explain" (лупа): закриває
--       попап і відкриває ChatGPTViewer з перекладом та аналізом нюансів/ідіом
--       (onExplainText). Промпт explain_user_prompt у deeptranslate_prompts.lua.
-- 1.49: "explain" більше не показує плашку "Аналізую ...": попап перекладу
--       лишається на екрані, його текст замінюється на "Аналізую ..."
--       (onExplainText отримує popup і використовує його як trap-віджет; тап
--       скасовує запит). Попап ховається перед показом вікна результату.
-- 1.50: у шапці вікна аналізу прибрано префікс "Аналіз:" — заголовком є сам
--       виділений текст, який TitleBar показує в один рядок (скільки влізе).
-- 1.51: відступи вікна результату налаштовуються в файлі налаштувань окремо
--       для кожної сторони: viewer_margin_left/right/top/bottom (дефолт 15).
-- 1.52: у вікні аналізу додано кнопку "Видалити" — прибирає пару
--       (source → переклад) з Anki-словника (лише Anki, журнал книги не чіпає);
--       метод onDeleteAnkiEntry.
-- 1.53: у вікні аналізу нижні кнопки виконують дію і закривають вікно; успішні
--       підтвердження не показуються, а повідомлення про помилки лишаються
--       (Вставити/Нотатка/Видалити). onInsertTranslation отримав параметр
--       on_success; onDeleteAnkiEntry повертає removed і має прапорець silent,
--       який глушить лише повідомлення про успіх. У звичайному переглядачі
--       (без erase_source) поведінка без змін.
-- 1.54: новий підпункт меню "Записи Anki (останні 10)" (під перемикачем
--       "Включити ШІ-переклад"): показує до 10 найновіших пар source→переклад
--       з Anki-бази; тап по запису одразу видаляє його (лише з Anki, без
--       підтвердження) і перемальовує список, підтягуючи наступний старіший.
-- 1.55: у списку "Записи Anki" показується лише оригінал (source) — без
--       стрілочки та перекладу, тож довший текст краще впізнається.
-- 1.56: третій режим "Перша літера" — "Завжди мала+": як "Завжди мала", але
--       НЕ опускає першу літеру, якщо переклад схожий на 2+ речення (кінцевий
--       . ! ? + пробіл + Велика літера; CaseMatch.has_sentence_boundary).
-- 1.57: необов'язкове "Виділення діапазону (перше + останнє слово)" (лише
--       EPUB/FB2): довший за звичайний довгий тап на першому слові (іконка в
--       кутку), потім так само на останньому — весь текст між ними виділяється
--       й перекладається. Окремий поріг плагіна range_select_extra_ms,
--       пункт-перемикач у меню; тап/протягування скасовують режим.
-- 1.58: режим діапазону виправлено й перенесено в "Налаштування": друга фаза
--       більше не потребує подовженого утримання (тап АБО довгий тап — за
--       налаштуванням range_select_last_word); поріг активації вибирається в
--       меню (+100..+300 мс); іконка в кутку вибирається зі списку
--       (range_select_icon, дефолт texture-box). Додано діагностичні логи
--       "[deeptranslate range]".
-- 1.59: виправлено _buildRangeSelection: new_pos1 брався з якоря, а не з
--       кінцевого слова (діапазон звужувався до одного слова-якоря). Тепер
--       кінець діапазону — це пізніший pos1 з двох (як extendSelection).
-- 1.60: вибір джерела активації режиму діапазону: короткий поріг плагіна
--       (+100..+300 мс) АБО very-long-press інтервал KOReader
--       (highlight_long_hold_threshold_s). range_select_activation.
-- 1.61: активація режиму діапазону — це ВІКНО: від довгий тап + N мс до
--       highlight_long_hold_threshold_s. Якщо тримати довше за верхню межу,
--       режим НЕ активується, а працює штатний very-long-press KOReader
--       (покебол + контекстне меню). Прибрано range_select_activation.
-- 1.62: діапазон підсвічується одразу після вибору останнього слова
--       (явний UIManager:setDirty після малювання, як в extendSelection) і
--       зникає в момент появи попапу перекладу (як при виділенні 1 слова).
-- 1.63: нижню межу вікна можна задати вручну числом (+N мс) через InputDialog
--       (пункт "Власне…"), з перевіркою 50 <= N < highlight_long_hold_threshold_s.
-- 1.64: штучна затримка (range_select_delay_ms, лише у файлі налаштувань) між
--       підсвіткою діапазону та показом попапу; скасовується новим жестом.
-- 1.65: скасування якоря — лише тим жестом, що ввімкнений для останнього слова
--       (тап/довгий тап/обидва); повторний жест по слову-якорю скидає якір і
--       знімає виділення. У режимі "лише довгий тап" тап більше не скасовує.
-- 1.66: скасування тапом по якорю тепер споживає подію — сторінка більше не
--       перегортається (свайп, як і раніше, гортає).
-- 1.67: Anki-файл генерується як anki_source.tsv (було deeptranslate_anki.tsv);
--       старий файл автоматично НЕ перейменовується.
-- 1.68: пункт налаштувань перейменовано на "Виділення діапазону"
--       (було "Виділення діапазону (перше + останнє слово)").
-- 1.69: іконка в кутку видима протягом УСЬОГО активного режиму — від фіксації
--       першого слова до вибору останнього/скасування, а не лише у вікні
--       утримання. Довгий тап у режимі "лише тап" більше не відкриває штатне
--       меню: він ігнорується, якір та іконка зберігаються.
-- 1.70: другий якір спрацьовує одразу при досягненні довгого тапу, ще до
--       відпускання пальця (режими "довгий тап"/"обидва"): діапазон будується
--       у момент onHold, а подальший відпуск події лише поглинається.
--       Повторний довгий тап по слову-якорю так само скасовує вже під час
--       утримання.
-- 1.71: підсвітка діапазону тепер гарантовано зникає й при перерваному
--       перекладі (рушій не налаштований або текст > 10000 символів) — раніше
--       вона залишалася на екрані. Скасування повторним довгим тапом по якорю
--       знімає і штатний very-long-press таймер (більше не спалахує покебол).
-- 1.72: підсвітка очищається навіть коли екранні бокси недоступні (діапазон
--       через сторінки): додано прапорець _range_drawn, незалежний від
--       _range_visual_region; без регіону робиться повний refresh вікна.
-- 1.73: режим діапазону більше не озброюється без реального виділення тексту
--       (довгий тап по зображенню відкриває ImageViewer і не має показувати
--       іконку/покебол). Друге натискання по зображенню/порожньому не
--       завершує й не скасовує діапазон (якір лишається). Застарілий
--       selected_text більше не потрапляє в _last_sel.
-- 1.74: на книгах (fb2/epub) з мовою uk/ru плагін поводиться як KOReader без
--       нього: перекладач не перевизначається, дія виділення не форсується
--       (повертається попередня), режим діапазону вимкнено, а onTranslateText
--       нічого не перекладає й не пише в Anki/журнал. Мова визначається через
--       Translator:getDocumentLanguage() з фолбеком на doc_props.language.
-- 1.75: приховування нашої іконки більше не скидає спільний із KOReader
--       прапорець long_hold_reached, якщо іконку показував не плагін. Раніше
--       це ламало штатне контекстне меню very-long-press (після протягування
--       до покебола замість меню викликався переклад). Додано _range_ui_active.
-- 1.76: мова книги тепер читається з самого документа (getProps) — вона відома
--       вже під час init(), коли ReaderUI.doc_props/instance ще порожні. Це
--       виправляє uk/ru-книги: раніше дія виділення лишалася "translate", а
--       простий довгий тап нічого не робив. Додано onReaderReady для повторної
--       синхронізації та кеш _excluded_book на книгу.
-- 1.77: в anki_source.tsv пишуться лише слова (source), без перекладу; старі
--       рядки з перекладом при повному перезаписі зберігаються без змін.
-- 1.78: слово нормалізується за правилами "Оформлення тексту"
--       (first_letter_mode + strip_trailing_punctuation) ПЕРЕД записом в Anki;
--       історія "Записи Anki" показує ту саму нормалізовану форму. Показується
--       9 останніх записів (було 10). Стирання шукає запис за нормалізованим
--       ключем (з відкатом на сирий для старих записів).
-- 1.79: слова в anki_source.tsv групуються за днем додавання: перед першим
--       словом нового дня пишеться розділювач "------- ДД.ММ.РРРР---------"
--       (дата з os.date), далі йдуть усі слова цього дня. Розділювачі не є
--       словниковими записами (не показуються в історії, не рахуються,
--       не видаляються як слова). Логіка в deeptranslate_anki.lua.
-- 1.80: Dispatcher-дії (лише читалка): "стерти останнє слово в Anki" та
--       "записи Anki (останні 9)". Друга показує окремий повноекранний список
--       (Menu): тап по слову видаляє його з Anki без повідомлення і закриває
--       список. Підменю читалки без змін. Спільний хелпер _recentAnkiWords()
--       живить обидва списки.
-- 1.81: список "записи Anki (останні 9)" з Dispatcher-дії показується
--       віконцем ButtonDialog (рамки, по центру, прокрутка) замість
--       повноекранного Menu; тап по слову так само видаляє його й закриває.
-- 1.82: у віконці Anki слова вирівняні ліворуч, з однаковим розміром шрифту;
--       довге слово обрізається в один рядок з "…" (шрифт не зменшується і
--       рядок не переноситься).
-- 1.83: у віконці Anki прибрано шапку "Записи Anki (останні 9)".
-- 1.84: у віконці Anki слова відцентровано, а саме віконце звужено
--       (width_factor = 0.5).
-- 1.85: новий режим "Виділення двома пальцями" (EPUB/FB2): перше й останнє
--       слово притискаються двома пальцями одночасно (в межах вікна
--       одночасності), утримуються ges_hold_interval_ms + N мс — і весь текст
--       між ними виділяється та перекладається. Налаштування: вікно
--       одночасності й нижня межа (+N мс понад штатний довгий тап). Режим
--       незалежний від двотапового; стан веде власний таймер, а не штатний
--       two_finger_hold KOReader.
-- 1.86: налаштування згруповано в підменю: "Рушій перекладу", "Контекст",
--       "Виділення діапазону" (всередині — "Двотапове виділення" і
--       "Виділення двома пальцями" зі станом ✓ у назві), "Налаштування
--       попапу", "Альтернативні переклади", "Вставка в книгу". Ключі
--       налаштувань і логіка не змінилися, лише структура меню; два однакові
--       пункти "Нижня межа" тепер у різних підменю.
-- 1.87: діагностику режиму діапазону (rangeLog) і повідомлення про підміну
--       translate переведено з logger.info на logger.dbg: crash.log більше не
--       засмічується під час читання, рядки видно лише з увімкненим debug.
-- 1.88: усі помилки йдуть через deeptranslate_notify: короткий локалізований
--       текст, технічні деталі — за кнопкою «Деталі», кнопка «Повторити».
--       Офлайн-перевірка (лише локальні тести) перед показом картки перекладу
--       і перед «Аналізувати»; під час підключення — діалог із «Повторити»;
--       діалог виділення закривається перед показом помилки.
-- 1.89: модальних вікон немає: помилки показуються в картці над словом (тап
--       закриває), а дії з меню — тостами; «Деталі» прибрано (лише лог).
local logger = require("logger")
local Dispatcher = require("dispatcher")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Language = require("ui/language")
local LuaSettings = require("luasettings")
local DataStorage = require("datastorage")
local Geom = require("ui/geometry")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local GestureDetector = require("device/gesturedetector")
local Screen = Device.screen
local IconWidget = require("ui/widget/iconwidget")
local Notify = require("deeptranslate_notify")
local T = require("ffi/util").template
local Trapper = require("ui/trapper")

local tr = require("deeptranslate_tr").tr
local ASUtils = require("deeptranslate_utils")
local Prompts = require("deeptranslate_prompts")
local ChatGPTViewer = require("deeptranslate_viewer")
local TranslationPopup = require("deeptranslate_popup")
local EpubEdit = require("deeptranslate_epub_edit")
local FB2Edit = require("deeptranslate_fb2_edit")
local Anki = require("deeptranslate_anki")
local CaseMatch = require("deeptranslate_case")
local lfs = require("libs/libkoreader-lfs")

-- Diagnostics for the optional range-selection mode: with debug logging on
-- (logger level dbg), grep crash.log for "[deeptranslate range]" to see which
-- steps fired on the device. Kept at dbg so normal reading leaves no trace.
local function rangeLog(...)
  logger.dbg("[deeptranslate range]", ...)
end

-- Two-finger range selection: Input is a process-wide singleton, so the gesture
-- adjust hook is installed once and dispatched to the plugin instance that owns
-- the currently open reader (the owner is swapped on init/close).
local two_finger_owner = nil
local two_finger_hook_installed = false

local DeepTranslate = InputContainer:new {
  name = "deeptranslate",
  settings = nil,
  querier = nil,
  CONFIGURATION = nil,
  ui_language = nil,
  ui_language_is_rtl = nil,
}

-- Model/API settings now live in the plugin's own settings file
-- (settings/deeptranslate/deeptranslate.lua), edited by hand — the old
-- configuration.lua in the plugin folder is gone. Keys:
--   translation_provider  = "deepseek" | "google"          (default deepseek)
--   deepseek_api_key      = "sk-..."                       (required for deepseek)
--   deepseek_model        = "deepseek-chat"                (default)
--   deepseek_base_url     = "https://api.deepseek.com/v1"  (default)
--   deepseek_display_name = "DeepSeek"                     (default)
--   deepseek_parameters   = { temperature = 0.7, max_tokens = 4096 }
-- The "google" provider reuses KOReader's built-in translator (ui/translator);
-- its target/source language comes from the stock Translation settings, not from
-- the plugin's target_language key.
local CONFIG_LOAD_ERROR = nil

--- Build the CONFIGURATION table (same shape the querier expects) from the
--- plugin settings for `provider` (defaults to the selected one). Returns nil
--- configuration when the requested provider is DeepSeek but no API key is set.
--- @param settings table LuaSettings
--- @param provider string|nil "deepseek" | "google" (default: selected provider)
--- @return table|nil configuration, string provider
local function build_model_configuration(settings, provider)
  local selected = provider or settings:readSetting("translation_provider") or "deepseek"

  -- Built-in KOReader translator (Google): no API key/model needed.
  if selected == "google" then
    return {
      provider_settings = {
        google = {
          display_name = "Google Translate",
          model        = "Google Translate",
          handler      = "google",
        },
      },
    }, "google"
  end

  local api_key = settings:readSetting("deepseek_api_key")
  if type(api_key) ~= "string" or api_key == "" then return nil, "deepseek" end
  local function str(key, default)
    local v = settings:readSetting(key)
    return (type(v) == "string" and v ~= "") and v or default
  end
  local provider = {
    display_name = str("deepseek_display_name", "DeepSeek"),
    model = str("deepseek_model", "deepseek-chat"),
    base_url = str("deepseek_base_url", "https://api.deepseek.com/v1"),
    api_key = api_key,
  }
  local params = settings:readSetting("deepseek_parameters")
  if type(params) == "table" and next(params) then
    provider.additional_parameters = params
  end
  return { provider_settings = { deepseek = provider } }, "deepseek"
end

--- Directory holding per-book edit records + backups.
local function editDir()
  local dir = DataStorage:getSettingsDir() .. "/deeptranslate"
  if not lfs.attributes(dir) then
    lfs.mkdir(dir)
  end
  return dir
end

--- Record path for a book (logs the inserted fragments + points at the backup).
local function editRecordPath(doc_path)
  local key = doc_path:gsub("[/\\]", "_"):gsub("[^%w%-%._]", "_")
  if #key > 180 then
    -- Hash instead of truncating: truncation could clash between books that
    -- share the same long path suffix (backup of one restored into another).
    key = require("ffi/sha2").md5(doc_path)
  end
  return editDir() .. "/" .. key .. ".lua"
end

--- Pick the in-book rewriter module that handles `file` (nil if unsupported).
--- Epub → deeptranslate_epub_edit; plain .fb2 → deeptranslate_fb2_edit.
function DeepTranslate:editModuleFor(file)
  if not file then return nil end
  if file:match("%.fb2$") then return FB2Edit end
  if file:match("%.epub$") then return EpubEdit end
  return nil
end

--- Show the "unsupported format" notice used by insert actions.
function DeepTranslate:_showUnsupportedInsertFormat()
  Notify.show("insert_unsupported")
end

--- Show a notice that in-book editing is turned off in the settings.
function DeepTranslate:_showBookEditingDisabled()
  Notify.show("editing_disabled")
end

--- Stable per-book identity: md5 of the document path. Pairs translated in one
--- book are never inserted into another (journal is keyed by this id).
--- The key is resolved from a live document and cached in init(); the cache is
--- what lets us persist the journal even AFTER KOReader has closed the document
--- (its FlushSettings event fires only once document.file is already nil).
function DeepTranslate:_bookKey()
  if self._book_key then return self._book_key end
  local file = self.ui and self.ui.document and self.ui.document.file
  if not file or file == "" then return nil end
  local key = require("ffi/sha2").md5(file)
  self._book_key = key
  return key
end

-- Cap on the number of logged (source → translation) pairs kept per book.
local MAX_LOG_ENTRIES = 200

-- How many recent pairs the "Anki entries" submenu lists (newest first).
local ANKI_MENU_ENTRIES = 9

-- Per-book journals are stored as separate files under editDir()
-- (settings/deeptranslate/), named <readable-book-name>_<md5>.lua so files are
-- easy to identify. The shared settings file no longer holds per-book state.
local function journal_file_exists(path)
  local f = io.open(path, "rb")
  if f then f:close(); return true end
  return false
end

local function write_journal_file(path, list)
  local tmp = path .. ".deeptranslate_tmp"
  local f = io.open(tmp, "w")
  if not f then return false end
  f:write("return {\n")
  for _, e in ipairs(list) do
    f:write(string.format("  { source = %q, translation = %q },\n",
        e.source or "", e.translation or ""))
  end
  f:write("}\n")
  f:close()
  if os.rename(tmp, path) then return true end
  os.remove(path) -- Windows refuses to rename over an existing file
  local ok = os.rename(tmp, path)
  if not ok then os.remove(tmp) end
  return ok
end

local function read_journal_file(path)
  if not journal_file_exists(path) then return {} end
  local chunk, err = loadfile(path)
  if not chunk then
    logger.warn("DeepTranslate: cannot load journal", path, err)
    return {}
  end
  local ok, data = pcall(chunk)
  if not ok or type(data) ~= "table" then return {} end
  local list = {}
  for _, e in ipairs(data) do
    if e and type(e.source) == "string" and e.source ~= "" then
      list[#list + 1] = {
        source = e.source,
        translation = (type(e.translation) == "string") and e.translation or "",
      }
    end
  end
  return list
end

-- Length of one UTF-8 character starting at byte position `i` (1..4).
local function utf8_char_len_at(s, i)
  local b = s:byte(i)
  if not b then return 0 end
  if b < 0x80 then return 1 end
  if b < 0xE0 then return 2 end
  if b < 0xF0 then return 3 end
  if b < 0xF8 then return 4 end
  return 1
end

-- Longest prefix of `s` that fits in `max_bytes` without splitting a UTF-8 char.
local function truncate_utf8(s, max_bytes)
  if #s <= max_bytes then return s end
  local pos, last = 1, 0
  while pos <= #s do
    local len = utf8_char_len_at(s, pos)
    if pos + len - 1 > max_bytes then break end
    last = pos + len - 1
    pos = pos + len
  end
  return s:sub(1, last)
end

-- One-line label for a menu entry: flatten control whitespace and cap the
-- length (UTF-8 safe), appending an ellipsis only when it was cut. Kept short
-- so the entry stays readable on the single line the menu renders.
local function menu_short(text, max_bytes)
  text = (text or ""):gsub("%c", " ")
  if #text <= max_bytes then return text end
  return truncate_utf8(text, max_bytes - 3) .. "…"
end

-- Replace characters that are unsafe/illegal in file names with "_"; trim edge
-- dots/spaces so the name can never look like "." / ".."; fall back to "book".
local function sanitize_stem(stem)
  stem = (stem:gsub("[\\/:*?\"<>|%c]", "_"))
  stem = stem:gsub("^[%s%.]+", ""):gsub("[%s%.]+$", "")
  if stem == "" then stem = "book" end
  return stem
end

-- Whole journal file name: <readable-stem>_<md5>.lua. If the stem would push
-- the name past JOURNAL_MAX_BYTES, only the stem is truncated at its end (the
-- md5 suffix always stays complete, keeping the name unique).
local JOURNAL_MAX_BYTES = 150
local function journal_file_name(doc_path, md5_key)
  local file = doc_path:match("([^/\\]+)$") or doc_path
  local stem = file:match("^(.*)%.[^%.\\/]+$") or file -- drop directory + extension
  stem = sanitize_stem(stem)
  local suffix = "_" .. md5_key .. ".lua"
  local budget = JOURNAL_MAX_BYTES - #suffix
  if budget < 8 then budget = 8 end
  stem = truncate_utf8(stem, budget)
  return stem .. suffix
end

--- Per-book journal file path (settings/deeptranslate/<stem>_<md5>.lua).
function DeepTranslate:_journalPath()
  if self._journal_path then return self._journal_path end
  local file = self.ui and self.ui.document and self.ui.document.file
  if not file or file == "" then return nil end
  local key = self:_bookKey()
  if not key then return nil end
  self._journal_path = editDir() .. "/" .. journal_file_name(file, key)
  return self._journal_path
end

--- The current book's journal list, lazy-loaded from its own file. When in-book
--- editing is disabled the journal is treated as empty (never kept).
function DeepTranslate:_getBookJournal()
  if not self:isBookEditingEnabled() then return {} end
  if not self._book_journal then
    local path = self:_journalPath()
    self._book_journal = path and read_journal_file(path) or {}
  end
  return self._book_journal
end

--- Persist the current book's journal into its own file. An empty journal is
--- removed from disk (leaves no trace). Does nothing when in-book editing is off.
function DeepTranslate:_saveBookJournal()
  if not self:isBookEditingEnabled() then return end
  if not self._book_journal then return end
  local path = self:_journalPath()
  if not path then return end
  if #self._book_journal > 0 then
    write_journal_file(path, self._book_journal)
  else
    os.remove(path)
  end
end

--- Persist the journal as soon as the book starts closing — this fires while
--- the document (and thus the book key) is still available, so a subsequent
--- reload/fresh ReaderUI finds the logged translations again.
function DeepTranslate:onCloseDocument()
  self:_saveBookJournal()
  -- Drop any pending range-selection anchor and its indicator with the book.
  self._range_anchor = nil
  self._range_drawn = nil
  self._range_visual_region = nil
  self._range_ui_active = nil
  self._excluded_book = nil
  pcall(function() self:_rangeActiveIcon(false) end)
  -- Stop the two-finger sequence and release the Input hook owner: Input is a
  -- process-wide singleton, so the next reader instance claims it on init.
  self:_cancelTwoFinger("close")
  if two_finger_owner == self then two_finger_owner = nil end
end

--- ReaderUI fires ReaderReady after doc_props are set — later than plugin
--- init(). Re-apply the language-dependent setup then, so an uk/ru book opened
--- while its language was still unknown ends up behaving like plain KOReader.
function DeepTranslate:onReaderReady()
  if not (self.ui and self.ui.document) then return end
  self._excluded_book = nil -- re-evaluate against the freshly loaded document
  self:syncTranslateOverride()
  self:_syncSelectionAction()
  self:_installTwoFingerHook()
end

--- Drop the current book's journal file and its in-memory copy.
function DeepTranslate:_clearCurrentBookJournal()
  self._book_journal = nil
  local path = self:_journalPath()
  if path then os.remove(path) end
end

-- ── Anki vocabulary (permanent, never cleared) ───────────────────────────────
--- Path of the Anki TSV file (settings/deeptranslate/anki_source.tsv);
--- ensures the directory exists. NOTE: the old deeptranslate_anki.tsv is not
--- renamed automatically — if present it is simply left alone.
function DeepTranslate:_ankiFilePath()
  return editDir() .. "/anki_source.tsv"
end

--- Lazy-create the Anki store for the TSV file (scans the file once per book
--- session on first use).
function DeepTranslate:_ankiEnsure()
  if not self._anki then
    self._anki = Anki.new(self:_ankiFilePath())
  end
  return self._anki
end

--- Anki key for a selected word: normalize it by the "Text formatting" rules
--- (first_letter_mode + strip_trailing_punctuation). Under "match" the word is
--- left as-is; "lower"/"lower_plus" lower its first letter; trailing punctuation
--- is stripped when enabled. Idempotent, so safe for values already in the file.
--- @param source string|nil original highlighted text
--- @return string|nil
function DeepTranslate:_ankiSource(source)
  return self:_formatTranslation(source, source)
end

--- Record a word in the permanent Anki DB. First translation of a source wins;
--- repeats are ignored. The WORD (source) is normalized by the "Text formatting"
--- rules before it becomes the Anki key, and only that key is written to the TSV
--- — the translation is not persisted, so old records that still carry one are
--- left untouched. New sources are appended to the TSV right away; a failed write
--- marks the store dirty so onFlushSettings reconciles with a full rewrite.
--- When `allow_overwrite` is true and the source was created by the current popup
--- session, the pair still counts as stored (see set()); since only the word is
--- kept, the file itself needs no change.
--- @return boolean true when THIS call stored the pair (added or overwritten).
function DeepTranslate:_ankiAdd(source, translation, allow_overwrite)
  source = self:_ankiSource(source) or source
  local ok, anki = pcall(function()
    return self:_ankiEnsure()
  end)
  if not ok or not anki then
    logger.warn("DeepTranslate: anki store init failed", anki)
    return false
  end
  local ok2, res = pcall(function()
    return anki:add(source, translation)
  end)
  if ok2 and res == "added" then
    local ok3 = pcall(function() return anki:writeAppend(self:_ankiFilePath()) end)
    if not ok3 then
      logger.warn("DeepTranslate: anki append failed; will reconcile on flush")
      self._anki_dirty = true
    end
    return true
  end
  if allow_overwrite then
    local ok3, updated = pcall(function()
      return anki:set(source, translation)
    end)
    if ok3 and updated then
      local ok4, wrote = pcall(function() return anki:writeFull(self:_ankiFilePath()) end)
      if not ok4 or not wrote then
        logger.warn("DeepTranslate: anki overwrite write failed; will reconcile on flush")
        self._anki_dirty = true
      end
      return true
    end
  end
  return false
end

--- Full rewrite of the TSV file (used to reconcile after a failed append).
function DeepTranslate:_ankiReconcile()
  if not self._anki or not self._anki_dirty then return end
  local ok = pcall(function() return self._anki:writeFull(self:_ankiFilePath()) end)
  self._anki_dirty = not ok
end

--- The most recent Anki words, newest first, as { source, text, label } records.
--- `text` is the normalized word (the same form written to the file); `label`
--- is the same word pre-shortened for a single Menu line. Shared by the reader
--- submenu and the Dispatcher "show entries" dialog.
--- @param limit number keep at most this many entries
--- @return table array of { source = string, text = string, label = string }
function DeepTranslate:_recentAnkiWords(limit)
  local out = {}
  local ok, anki = pcall(function() return self:_ankiEnsure() end)
  if not ok or not anki then return out end
  local ok2, all = pcall(function() return anki:all() end)
  if not ok2 or type(all) ~= "table" then return out end
  local total = #all
  local first = math.max(1, total - limit + 1)
  -- Newest first: the TSV is append-only, so the tail holds the latest pairs.
  for i = total, first, -1 do
    local e = all[i]
    if e and e.source and e.source ~= "" then
      local normalized = self:_ankiSource(e.source) or e.source
      out[#out + 1] = {
        source = e.source,
        text = normalized,
        label = menu_short(normalized, 96),
      }
    end
  end
  return out
end

--- Build the submenu of the most recent Anki vocabulary entries. Each item shows
--- only the word (source), normalized by the "Text formatting" rules so it reads
--- the same as what was written to the file; a tap deletes THAT pair from the
--- Anki file only (silently, no confirmation) and refreshes the list in place,
--- pulling in the next older entry. The submenu is rebuilt on every open via
--- sub_item_table_func, so it always reflects the current vocabulary.
--- @return table array of menu items (newest first; empty when nothing stored)
function DeepTranslate:_genAnkiEntriesMenu()
  local items = {}
  for _, e in ipairs(self:_recentAnkiWords(ANKI_MENU_ENTRIES)) do
    items[#items + 1] = {
      text = e.label,
      keep_menu_open = true,
      callback = function(menu)
        self:onDeleteAnkiEntry(e.source, true)
        local refreshed = self:_genAnkiEntriesMenu()
        if #refreshed == 0 then
          menu:backToUpperMenu()
        else
          menu.item_table = refreshed
          menu:updateItems(1)
        end
      end,
    }
  end
  return items
end

--- Fill missing keys of the settings file with their default values, so that
--- editing settings/deeptranslate/deeptranslate.lua by hand shows every option.
--- deepseek_api_key is seeded as an EMPTY string (never overwrites a real key).
function DeepTranslate:_ensureDefaultSettings()
  local defaults = {
    -- Model/API (read by build_model_configuration)
    deepseek_api_key      = "",
    deepseek_model        = "deepseek-chat",
    deepseek_base_url     = "https://api.deepseek.com/v1",
    deepseek_display_name = "DeepSeek",
    deepseek_parameters   = { temperature = 0.7, max_tokens = 4096 },
    -- Active translation engine: "deepseek" (default) or "google" (built-in
    -- KOReader translator; language comes from the stock Translation settings).
    translation_provider  = "deepseek",
    -- Popup appearance (read by deeptranslate_popup.lua; font_size also by the viewer)
    font_size   = 20,
    popup_border = 1.5,
    popup_radius = 12,
    popup_pad_h  = 16,
    popup_pad_v  = 8,
    popup_max_w  = 0.66,
    popup_max_h  = 0.55,
    -- Allow the popup's internal scrollbar for long translations. When false,
    -- the card grows to fit (up to the screen height) instead of scrolling;
    -- combine with a smaller popup_max_w for a narrow, tall, non-scrolling card.
    popup_scroll = true,
    -- Wrap the popup with end-of-line hyphenation (display only): a word that
    -- does not fit the remaining line space contributes as much as fits plus "-".
    popup_hyphenate = false,
    -- Minimum gap between the popup card and the left/right screen edges.
    popup_margin_x = 8,
    -- Vertical gap between the popup card and the selected word (above/below it).
    popup_margin_y = 10,
    -- Full-screen result window (ChatGPTViewer) insets from each screen edge,
    -- in design px, set separately per side (default 15). Asymmetric values
    -- shift the window off-centre.
    viewer_margin_left = 15,
    viewer_margin_right = 15,
    viewer_margin_top = 15,
    viewer_margin_bottom = 15,
    -- Behaviour: only persist translations that contain Cyrillic letters.
    only_save_cyrillic = true,
    -- In-book editing: when true, translations are logged per book so they can
    -- be inserted into the EPUB/FB2. When false, no per-book journal is kept
    -- (the Anki vocabulary is always fed regardless of this setting).
    enable_book_editing = true,
    -- Range selection (EPUB/FB2 only): hold the FIRST word slightly longer than
    -- a normal long-press (a corner icon appears), then choose the LAST word —
    -- every word in between is selected and translated. Two taps/holds are used
    -- instead of a drag, which is easier on e-ink. Keys:
    --   enable_range_select    = true | false
    --   range_select_last_word = "both" (tap or long-press) | "hold" | "tap"
    --   range_select_extra_ms  = lower bound: extra hold time (ms) added to the
    --                            normal long-press
    --   range_select_icon      = IconWidget name for the corner indicator
    --   range_select_delay_ms  = artificial pause (ms) between drawing the range
    --                            highlight and showing the translation popup, so
    --                            the selection stays visible a moment (hand-edited)
    -- The UPPER bound is KOReader's own highlight_long_hold_threshold_s: holding
    -- past it does NOT arm the range mode and leaves the stock very-long-press
    -- behaviour (pokeball + selection context menu) untouched.
    enable_range_select = false,
    range_select_last_word = "both",
    range_select_extra_ms = 100,
    range_select_icon = "texture-box",
    range_select_delay_ms = 400,
    -- Two-finger range selection (EPUB/FB2 only), independent of the two-tap
    -- flow above: hold the FIRST and the LAST word with two fingers at the same
    -- time — every word in between is selected and translated. Keys:
    --   enable_two_finger_select = true | false
    --   two_finger_landing_ms    = both fingers must land within this window
    --                              (ms), counted from the first touch; it is
    --                              kept below the stock long-press so the stock
    --                              single-word selection never fires first
    --   two_finger_extra_ms      = lower bound: extra hold time (ms) added to
    --                              the stock long-press (ges_hold_interval_ms)
    -- The lower bound is stock + two_finger_extra_ms; the default copies the
    -- two-tap mode's range_select_extra_ms, so both modes feel the same.
    enable_two_finger_select = false,
    two_finger_landing_ms = 300,
    two_finger_extra_ms = self.settings:readSetting("range_select_extra_ms", 100),
    -- Left icon in the popup (tap action). One of:
    --   "erase"  — cross: removes THIS pair from the book's log and Anki;
    --   "insert" — pencil: inserts the translation into the book (only when
    --              enable_book_editing = true);
    --   "alt"    — swap/refresh: re-translates the same text with the OTHER
    --              engine (DeepSeek <-> built-in Google) and shows that result.
    popup_icon_action = "erase",
    -- Action of a tap on the popup CARD (not the left icon):
    --   "copy"  — copy the main translation to the clipboard (default);
    --   "erase" — remove this pair from the book's log and Anki, but only when
    --             THIS translation actually added it (nothing is done for an
    --             already present/duplicate pair).
    popup_tap_action = "copy",
    -- Alternative translations shown with the main one: Google's result[6], or
    -- the parts after '|' in the DeepSeek answer. Display only: never written
    -- to the journal/Anki and never inserted.
    --   show_alternates   = true | false
    --   alternates_format = "inline" (main + alternatives on one comma-separated
    --                       line) | "lines" (each alternative on its own line)
    show_alternates = true,
    alternates_format = "inline",
    -- First cased letter of the translation: "match" mirrors the original's
    -- case; "lower" always forces lowercase; "lower_plus" is like "lower" but
    -- keeps the original capitalization when the text looks like more than one
    -- sentence (a sentence mark followed by whitespace and an uppercase letter).
    -- Applies to the main translation and to the alternates (display).
    first_letter_mode = "match",
    -- Remove trailing sentence punctuation (. , ; : ! ? …) from the main and
    -- alternate translations. Applied BEFORE logging, so the journal, Anki
    -- vocabulary and in-book inserts also store the cleaned text.
    strip_trailing_punctuation = false,
    -- Context-aware translation (DeepSeek only): when enabled, up to
    -- context_words words before and after the selection are sent with the
    -- request so the engine can disambiguate the selected fragment. The
    -- selection itself is still the only text translated.
    context_enabled = false,
    context_words = 5,
  }
  local changed = false
  for key, value in pairs(defaults) do
    if self.settings:readSetting(key) == nil then
      -- Deep copy the table default so a later flush can't share/alias it.
      if type(value) == "table" then
        local copy = {}
        for k, v in pairs(value) do copy[k] = v end
        value = copy
      end
      self.settings:saveSetting(key, value)
      changed = true
    end
  end
  if changed then self.settings:flush() end
end

function DeepTranslate:init()
  -- All plugin data lives in its own folder: settings/deeptranslate/
  -- (settings file, Anki TSV and one journal file per book).
  self.settings_file = editDir() .. "/deeptranslate.lua"
  self.settings = LuaSettings:open(self.settings_file)

  -- Expose the plugin actions to the Dispatcher (gesture manager). Registered
  -- here as well as via the DispatcherRegisterActions broadcast, so the actions
  -- exist no matter which of the two happens first (registerAction is idempotent).
  self:onDispatcherRegisterActions()

  -- Drop the legacy global journal (kept only as stale data from before 1.6).
  if self.settings:readSetting("translation_log") ~= nil then
    self.settings:delSetting("translation_log")
  end

  -- Make every configurable option visible (with defaults) in the settings file.
  self:_ensureDefaultSettings()

  local ui_locale = G_reader_settings:readSetting("language") or "en"
  self.ui_language = Language:getLanguageName(ui_locale) or "English"
  self.ui_language_is_rtl = Language:isLanguageRTL(ui_locale)

  -- Build the provider configuration and load the selected engine handler.
  self.querier = require("deeptranslate_querier"):new({
    assistant = self,
    settings = self.settings,
  })
  self:_reloadProvider()

  -- Register the plugin menu ONLY inside the reader (there is no open book in
  -- the file manager, so its actions would be meaningless there).
  if self.ui and self.ui.document and self.ui.menu then
    self.ui.menu:registerToMainMenu(self)
  end

  -- Override the built-in translator (replace stock translation)
  self:syncTranslateOverride()

  -- When AI translation is on, make sure KOReader's selection action is
  -- "Translate" so the overridden translator actually fires on selection.
  self:_syncSelectionAction()

  if self.ui.document then
    -- NOTE: we do NOT add our own "Translate" button to the highlight dialog —
    -- KOReader already has a built-in one that routes through the overridden
    -- Translator.showTranslation, so adding another would duplicate it.

    -- Capture the book key and its journal file path NOW (document is open):
    -- later persistence (on book close / FlushSettings) happens when
    -- document.file is already gone.
    self:_bookKey()
    self:_journalPath()

    -- Stash the selection screen box on hold: KOReader clears selected_text on
    -- hold-release, BEFORE translation is triggered, so we must remember it here.
    self:_hookHoldPosition()

    -- Optional two-finger range selection: installs the Input gesture hook and
    -- claims this instance as its owner (idempotent).
    self:_installTwoFingerHook()

    -- Auto-revert an interrupted insertion (leftover .inprogress marker).
    self:_checkInterruptedApply()
  end
end

--- The currently selected translation engine key ("deepseek" or "google").
function DeepTranslate:_currentProvider()
  return self.settings:readSetting("translation_provider") or "deepseek"
end

--- Is in-book editing (inserting translations into the book) enabled?
--- When disabled, no per-book journal is kept; Anki is still always fed.
function DeepTranslate:isBookEditingEnabled()
  return self.settings:readSetting("enable_book_editing", true) ~= false
end

--- (Re)build the provider configuration and load the selected engine handler.
--- Called on startup and whenever the user switches the engine in the menu.
function DeepTranslate:_reloadProvider()
  CONFIG_LOAD_ERROR = nil
  -- Drop any cached "alternative engine" queriers so they pick up new settings.
  self._alt_queriers = nil
  local provider
  self.CONFIGURATION, provider = build_model_configuration(self.settings)
  self._provider = provider
  if not self.CONFIGURATION then
    CONFIG_LOAD_ERROR = "Set `deepseek_api_key = \"...\"` in the plugin settings file (settings/deeptranslate/deeptranslate.lua)."
    return
  end
  if not self.querier then return end
  local load_ok, load_err = self.querier:load_model(provider)
  if not load_ok then
    CONFIG_LOAD_ERROR = load_err
  end
end

--- Return a querier for `provider` (the active one or the other engine).
--- The alternative engine gets its own querier with its own configuration, so
--- switching it in does not disturb the active engine. Returns nil when that
--- engine cannot be loaded (e.g. DeepSeek without an API key).
function DeepTranslate:_querierFor(provider)
  provider = provider or self:_currentProvider()
  if provider == self:_currentProvider() then
    return self.querier
  end
  self._alt_queriers = self._alt_queriers or {}
  if self._alt_queriers[provider] then
    return self._alt_queriers[provider]
  end
  local config = build_model_configuration(self.settings, provider)
  if not config then return nil end
  local q = require("deeptranslate_querier"):new({
    assistant = self,
    settings = self.settings,
    configuration = config,
  })
  local ok = q:load_model(provider)
  if not ok then return nil end
  self._alt_queriers[provider] = q
  return q
end

--- Toggle to the engine OTHER than the one currently displayed and show its
--- result (DeepSeek ↔ built-in Google). Used by the popup's alternative button.
--- Results are cached per source (until the next translation), so switching
--- back and forth after the first query never hits the network again.
--- While the popup is open, a pair that THIS session stored is overwritten on
--- every switch (Anki + book journal), so the last shown translation wins; a
--- pair that already existed keeps the usual first-wins behaviour.
--- @param source string original highlighted text
--- @param current_provider string|nil engine currently displayed (default: active)
--- @param popup table|nil the popup that requested the toggle; on a cache hit it
---   is updated IN PLACE (no close/reopen, no request).
function DeepTranslate:onAltTranslate(source, current_provider, popup)
  if not source or source == "" then return end
  current_provider = current_provider or self:_currentProvider()
  local other = (current_provider == "google") and "deepseek" or "google"

  -- What the currently displayed translation stored (nil for a pre-existing
  -- pair): only a session-created pair may be overwritten.
  local overwrite = popup and popup._translation_logged or nil

  -- Cache hit: show the already obtained result without a new request, but
  -- refresh the stored pair to match the newly shown engine.
  local entry = self:_cachedResult(source, other)
  if entry then
    local log_info = self:_logTranslation(source, entry.main, overwrite)
    self:_showResult(source, entry.main, entry.display, log_info, other, popup)
    return
  end

  if not self:_querierFor(other) then
    self:_showAltNotConfigured(other, { popup = popup, source = source })
    return
  end
  -- Not cached yet: run a normal request. Close the current popup first (the
  -- request creates its own progress popup).
  if popup then UIManager:close(popup) end
  self:onTranslateText(source, nil, other, overwrite)
end

--- Send selected text to the AI querier with a translate+explain-nuances prompt.
--- When `popup` is given (the on-screen translation popup), it is kept open and
--- its text is swapped to the progress notice ("Analyzing ...") in place, instead
--- of showing a separate InfoMessage; a tap on it cancels the request. The popup
--- is hidden right before the result window is shown.
--- Result is always shown in ChatGPTViewer (extended scrollable window).
--- @param source string original highlighted text
--- @param popup table|nil the translation popup to reuse as a progress widget
function DeepTranslate:onExplainText(source, popup)
  if not source or source == "" then return end
  local configured, cfg_kind, cfg_detail = self:isConfigured()
  if not configured then
    Notify.show(cfg_kind or "not_configured", {
      assistant = self, popup = popup, source = source, detail = cfg_detail,
    })
    return
  end

  -- Same local offline pre-check as onTranslateText: "Analyze" must not land in
  -- NetworkMgr either (radio on, no usable connection).
  local ready, net_kind, net_state = self:_networkReady()
  if not ready then
    Notify.show(net_kind or "wifi_disconnected", {
      assistant = self, popup = popup, source = source, detail = net_state,
    })
    return
  end

  ASUtils.runWhenOnlineFast(function()
    Trapper:wrap(function()
      local user_content = Prompts.explain_user_prompt:gsub("{highlight}", source)
      local message_history = {
        { role = "system", content = Prompts.system_prompt or "" },
        { role = "user",   content = user_content },
      }

      -- Progress widget: reuse the already-shown translation popup (its text is
      -- swapped to "Analyzing ..." in place and a tap cancels the request) when
      -- available; otherwise fall back to a standalone InfoMessage.
      local progress = popup
      if progress then
        progress:setProgressText(tr("Analyzing ...", "Аналізую ..."))
      else
        local notify_text = ASUtils.bold_format(
          T("<b>%1</b>\n☁️ %2\n⚡ %3",
            tr("Analyzing ...", "Аналізую ..."),
            self.querier:getProviderLabel(),
            self.querier.handler.model))
        progress = InfoMessage:new{ icon = "book.opened", text = notify_text }
        UIManager:show(progress)
      end

      local res, err, err_code, err_detail = self.querier:query(message_history,
        tr("Analyzing ...", "Аналізую ..."), progress)

      if err then
        -- Reuse the card itself when it is a translation popup; a standalone
        -- InfoMessage is closed first and a fresh error card takes its place.
        if progress.setError then
          self.querier:showError(err, err_code, err_detail, { popup = progress })
        else
          UIManager:close(progress)
          self.querier:showError(err, err_code, err_detail, {
            assistant = self, source = source,
          })
        end
        return
      end

      -- Hide the progress widget (the reused popup or the fallback notice)
      -- before the result window is shown.
      UIManager:close(progress)

      if not res or res == "" then return end

      local result_text = type(res) == "table" and (res.main or "") or res
      UIManager:show(ChatGPTViewer:new{
        assistant        = self,
        ui               = self.ui,
        -- Title is the source text itself: the TitleBar keeps it on a single
        -- line and truncates it to whatever fits (no "Analysis:" prefix).
        title            = source,
        text             = result_text,
        highlighted_text = source,
        -- Enables the "Delete" button: removes this pair from the Anki vocabulary.
        erase_source     = source,
        disable_add_note = not (self.ui and self.ui.document),
      })
    end)
  end)
end

--- Remember the result of one engine for `source` so the alt button can switch
--- back to it without re-querying. The cache lives until the next translation
--- (an explicit request resets it).
function DeepTranslate:_cacheResult(source, provider, entry)
  if not self._result_cache or self._result_cache.source ~= source then
    self._result_cache = { source = source, results = {} }
  end
  self._result_cache.results[provider] = entry
end

--- Look up a cached result for `source`/`provider` (nil when absent).
function DeepTranslate:_cachedResult(source, provider)
  if self._result_cache and self._result_cache.source == source then
    return self._result_cache.results[provider]
  end
  return nil
end

--- User-facing label of an engine.
--- @param provider string
--- @return string
function DeepTranslate:_providerLabel(provider)
  return (provider == "google") and "Google" or "DeepSeek"
end

--- Show an error when the alternative engine has no usable configuration.
--- @param provider string
--- @param opts table|nil Notify options (popup, assistant, rect, source)
function DeepTranslate:_showAltNotConfigured(provider, opts)
  opts = opts or {}
  opts.arg = opts.arg or self:_providerLabel(provider)
  Notify.show("alt_not_configured", opts)
end

--- Switch the active translation engine, persist the choice and reload it.
function DeepTranslate:_setProvider(name)
  self.settings:saveSetting("translation_provider", name)
  self.settings:flush()
  self:_reloadProvider()
  -- Warn right away if the selected engine still needs configuration (e.g.
  -- DeepSeek selected without an API key).
  if name == "deepseek" and not self.CONFIGURATION then
    local ok, kind = self:isConfigured()
    if not ok then Notify.show(kind or "not_configured") end
  end
end

--- If a previous insert was interrupted (marker left on disk), restore the
--- original book so it never stays half-edited.
function DeepTranslate:_checkInterruptedApply()
  local file = self.ui.document and self.ui.document.file
  local editor = self:editModuleFor(file)
  if not editor then return end
  local record = editRecordPath(file)
  if not editor.has_inprogress(nil, record) then return end

  UIManager:scheduleIn(0.5, function()
    Trapper:wrap(function()
      local result = editor.revert(file, record)
      if result == "OK" then
        self.ui:reloadDocument(nil, true)
        UIManager:scheduleIn(0.5, function()
          Notify.show("insert_restored")
        end)
      end
    end)
  end)
end

--- Is the two-hold range selection available? EPUB/FB2 only (reflowable
--- documents); PDF/DjVu use the paging engine, where this xpointer range math
--- does not apply.
function DeepTranslate:isRangeSelectEnabled()
  return self.settings:readSetting("enable_range_select", false) == true
     and self.ui and self.ui.rolling and not self.ui.paging
     and not self:_isExcludedSourceBook()
end

--- Extra time (ms) a long-press must exceed before range mode arms. Clamped to
--- a sane minimum so the mode cannot fight the normal long-press.
function DeepTranslate:_rangeExtraMs()
  local n = tonumber(self.settings:readSetting("range_select_extra_ms", 100))
  if not n or n < 50 then n = 50 end
  return math.floor(n)
end

--- Artificial pause (ms) between drawing the two-tap range highlight and
--- showing the translation popup, so the selection stays visible a moment.
--- Hand-edited only (no menu entry); clamped to 0..3000 ms.
function DeepTranslate:_rangeDelayMs()
  local n = tonumber(self.settings:readSetting("range_select_delay_ms", 400))
  if not n or n < 0 then n = 0 end
  if n > 3000 then n = 3000 end
  return math.floor(n)
end

--- "Last word" gesture policy while an anchor is set: "both" (tap or
--- long-press, default), "hold" (long-press only) or "tap" (tap only).
function DeepTranslate:_rangeLastWordMode()
  local m = self.settings:readSetting("range_select_last_word", "both")
  if m ~= "hold" and m ~= "tap" then m = "both" end
  return m
end

--- Upper bound of the range-mode activation window: KOReader's very-long-press
--- interval (highlight_long_hold_threshold_s). Past it the stock very-long-press
--- behaviour applies; fallback matches KOReader's LONG_HOLD_INTERVAL_S (3 s).
function DeepTranslate:_rangeVeryLongSeconds()
  local v = tonumber(G_reader_settings:readSetting("highlight_long_hold_threshold_s"))
  if not v or v <= 0 then v = 3 end
  return v
end

--- Stock long-press interval (ms) from KOReader's own setting. The two-finger
--- mode counts its hold from this value, exactly like the two-tap mode does.
function DeepTranslate:_stockHoldMs()
  local v = tonumber(G_reader_settings:readSetting("ges_hold_interval_ms"))
  if not v or v < 100 then v = GestureDetector.HOLD_INTERVAL_MS or 500 end
  return math.floor(v)
end

--- Both fingers must land within this window (ms), counted from the first
--- touch. Clamped below the stock long-press (minus a safety margin), so the
--- stock single-word selection can never fire before the second finger lands.
function DeepTranslate:_twoFingerLandingMs()
  local max_ms = math.max(50, self:_stockHoldMs() - 100)
  local n = tonumber(self.settings:readSetting("two_finger_landing_ms", 300))
  if not n or n < 50 then n = 300 end
  if n > max_ms then n = max_ms end
  return math.floor(n)
end

--- Extra hold time (ms) added to the stock long-press before the range fires.
--- Same idea as range_select_extra_ms for the two-tap mode.
function DeepTranslate:_twoFingerExtraMs()
  local n = tonumber(self.settings:readSetting("two_finger_extra_ms", 100))
  if not n or n < 0 then n = 100 end
  return math.floor(n)
end

--- Full two-finger hold in milliseconds: stock long-press + extra.
function DeepTranslate:_twoFingerHoldMs()
  return self:_stockHoldMs() + self:_twoFingerExtraMs()
end

--- Is the two-finger range mode available? Same document constraints as the
--- two-tap mode (EPUB/FB2 only: xpointer range math does not apply to PDF).
function DeepTranslate:isTwoFingerSelectEnabled()
  return self.settings:readSetting("enable_two_finger_select", false) == true
     and self.ui and self.ui.rolling and not self.ui.paging
     and not self:_isExcludedSourceBook()
end

--- Ask for a custom simultaneity window (ms). Validated against the stock
--- long-press so both touches always beat the stock single-word hold.
function DeepTranslate:_showTwoFingerLandingDialog(touchmenu_instance)
  local max_ms = math.max(50, self:_stockHoldMs() - 100)
  local dialog
  dialog = InputDialog:new{
    title = T(tr("Two-finger landing window: ms (50…%1)",
                 "Вікно одночасності: мс (50…%1)"), max_ms),
    input = tostring(self:_twoFingerLandingMs()),
    input_type = "number",
    buttons = {
      {
        {
          text = tr("Cancel", "Скасувати"),
          id = "close",
          callback = function() UIManager:close(dialog) end,
        },
        {
          text = tr("OK", "ОК"),
          is_enter_default = true,
          callback = function()
            local v = dialog:getInputValue()
            if not v or v < 50 or v > max_ms then
              UIManager:show(InfoMessage:new{
                text = T(tr("Enter a number between 50 and %1.",
                            "Введіть число від 50 до %1."), max_ms),
                timeout = 4,
              })
              return -- keep the dialog open
            end
            self.settings:saveSetting("two_finger_landing_ms", math.floor(v))
            self.settings:flush()
            UIManager:close(dialog)
            if touchmenu_instance then touchmenu_instance:updateItems() end
          end,
        },
      },
    },
  }
  UIManager:show(dialog)
  dialog:onShowKeyboard()
end

--- Ask for a custom extra hold (ms) over the stock long-press. Validated
--- against KOReader's very-long-press interval so the mode keeps its window.
function DeepTranslate:_showTwoFingerExtraDialog(touchmenu_instance)
  local stock_ms = self:_stockHoldMs()
  local very_long_ms = math.floor(self:_rangeVeryLongSeconds() * 1000)
  local max_ms = very_long_ms - stock_ms - 50
  if max_ms < 50 then max_ms = 50 end
  local dialog
  dialog = InputDialog:new{
    title = T(tr("Extra hold over the stock long-press: +ms (0…%1)",
                 "Додатково понад довгий тап: +мс (0…%1)"), max_ms),
    input = tostring(self:_twoFingerExtraMs()),
    input_type = "number",
    buttons = {
      {
        {
          text = tr("Cancel", "Скасувати"),
          id = "close",
          callback = function() UIManager:close(dialog) end,
        },
        {
          text = tr("OK", "ОК"),
          is_enter_default = true,
          callback = function()
            local v = dialog:getInputValue()
            if not v or v < 0 or v > max_ms then
              UIManager:show(InfoMessage:new{
                text = T(tr("Enter a number between 0 and %1.",
                            "Введіть число від 0 до %1."), max_ms),
                timeout = 4,
              })
              return -- keep the dialog open
            end
            self.settings:saveSetting("two_finger_extra_ms", math.floor(v))
            self.settings:flush()
            UIManager:close(dialog)
            if touchmenu_instance then touchmenu_instance:updateItems() end
          end,
        },
      },
    },
  }
  UIManager:show(dialog)
  dialog:onShowKeyboard()
end

--- Ask for a custom lower-bound offset (ms). Validated against the upper bound
--- (KOReader's very-long-press interval) so the activation window stays valid.
function DeepTranslate:_showRangeExtraDialog(touchmenu_instance)
  local very_long_ms = math.floor(self:_rangeVeryLongSeconds() * 1000)
  local dialog
  dialog = InputDialog:new{
    title = T(tr("Range lower bound: long-press + N ms (must be < %1 ms)",
                 "Нижня межа діапазону: довгий тап + N мс (має бути < %1 мс)"), very_long_ms),
    input = tostring(self:_rangeExtraMs()),
    input_type = "number",
    buttons = {
      {
        {
          text = tr("Cancel", "Скасувати"),
          id = "close",
          callback = function() UIManager:close(dialog) end,
        },
        {
          text = tr("OK", "ОК"),
          is_enter_default = true,
          callback = function()
            local v = dialog:getInputValue()
            if not v or v < 50 or v >= very_long_ms then
              UIManager:show(InfoMessage:new{
                text = T(tr("Enter a number between 50 and %1.",
                            "Введіть число від 50 до %1."), very_long_ms - 1),
                timeout = 4,
              })
              return -- keep the dialog open
            end
            self.settings:saveSetting("range_select_extra_ms", math.floor(v))
            self.settings:flush()
            UIManager:close(dialog)
            if touchmenu_instance then touchmenu_instance:updateItems() end
          end,
        },
      },
    },
  }
  UIManager:show(dialog)
  dialog:onShowKeyboard()
end

--- Configured corner icon name for the range mode (any IconWidget name; the
--- user icons dir koreader/icons/ is searched too).
function DeepTranslate:_rangeIconName()
  local name = self.settings:readSetting("range_select_icon", "texture-box")
  if type(name) ~= "string" or name == "" then name = "texture-box" end
  return name
end

--- Persist the corner icon choice; refresh the shown icon if the mode is armed.
function DeepTranslate:_setRangeIcon(name)
  self.settings:saveSetting("range_select_icon", name)
  self.settings:flush()
  if (self._range_armed or self._range_anchor) and self.ui and self.ui.highlight
      and self.ui.highlight.long_hold_reached then
    self:_rangeCornerIcon(self:_rangeIconName(), true)
  end
end

--- Show/hide the corner icon. `icon` selects the widget (the configured range
--- icon, or "appbar.pokeball" for the stock look); `visible` toggles KOReader's
--- `long_hold_reached` flag that makes ReaderFlipping paint it. Hiding only
--- clears the flag when our own icon was showing (see `_range_ui_active`).
function DeepTranslate:_rangeCornerIcon(icon, visible)
  local view = self.ui and self.ui.view
  local flipping = view and view.flipping
  local hl = self.ui and self.ui.highlight
  if not flipping or not hl then return end
  if flipping._deeptranslate_icon_name ~= icon then
    local old = flipping.long_hold_widget
    local ok, widget = pcall(function()
      return IconWidget:new{
        icon = icon,
        width = Screen:scaleBySize(32),
        height = Screen:scaleBySize(32),
        alpha = true,
      }
    end)
    if ok and widget then
      flipping.long_hold_widget = widget
      flipping._deeptranslate_icon_name = icon
      if old and old.free then pcall(function() old:free() end) end
    end
  end
  if visible then
    hl.long_hold_reached = true
    self._range_ui_active = true
  elseif self._range_ui_active then
    -- Clear the shared flag only when OUR icon was the one showing: KOReader's
    -- very-long-press pokeball uses the same flag and must be preserved, or the
    -- stock highlight menu would be replaced by the default action.
    hl.long_hold_reached = false
    self._range_ui_active = false
  end
  UIManager:setDirty(self.ui.dialog or self.ui, "ui", flipping:getRefreshRegion())
  rangeLog("corner icon", icon, visible and "on" or "off")
end

--- Show/hide the corner indicator for the WHOLE active range session: visible
--- from the moment the first word is anchored until the last word is chosen or
--- the range is cancelled (not only inside the hold window). `false` restores
--- the stock pokeball widget and hides the icon.
function DeepTranslate:_rangeActiveIcon(visible)
  if visible then
    self:_rangeCornerIcon(self:_rangeIconName(), true)
  else
    self:_rangeCornerIcon("appbar.pokeball", false)
  end
end

--- Build the selection spanning the armed anchor word and `end_sel` (the last
--- word), using xpointers (EPUB/FB2 only). Defaults to the current selection.
--- Draws the selection and returns { text, pos0, pos1, sboxes } (nil on failure).
function DeepTranslate:_buildRangeSelection(end_sel)
  local anchor = self._range_anchor
  if not end_sel then
    end_sel = (self.ui.highlight and self.ui.highlight.selected_text) or self._last_sel
  end
  if not anchor or not end_sel or not end_sel.pos0 or not end_sel.pos1 then
    rangeLog("build: missing anchor/end", anchor ~= nil, end_sel ~= nil)
    return nil
  end
  local doc = self.ui.document
  local ok0, after0 = pcall(doc.compareXPointers, doc, anchor.pos0, end_sel.pos0)
  local ok1, after1 = pcall(doc.compareXPointers, doc, anchor.pos1, end_sel.pos1)
  if not (ok0 and ok1) then return nil end
  local new_pos0 = (after0 == 1) and anchor.pos0 or end_sel.pos0
  -- pos1 is the END of the range: when the anchor's end comes first
  -- (after1 == 1), the spanning end is the other word's pos1.
  local new_pos1 = (after1 == 1) and end_sel.pos1 or anchor.pos1
  local ok2, text = pcall(doc.getTextFromXPointers, doc, new_pos0, new_pos1, true)
  if not ok2 or type(text) ~= "string" or text == "" then
    rangeLog("build: no text", ok2, type(text))
    return nil
  end
  local sboxes
  local ok3, boxes = pcall(doc.getScreenBoxesFromPositions, doc, new_pos0, new_pos1, true)
  if ok3 and boxes and #boxes > 0 then sboxes = boxes end
  rangeLog("build ok, text len", #text)
  return { text = text, pos0 = new_pos0, pos1 = new_pos1, sboxes = sboxes }
end

--- Draw a built range and hand it to the normal translation flow: force the
--- e-ink repaint (crengine has drawn it into its own buffer), keep the
--- highlight for range_select_delay_ms, then translate. Shared by the two-tap
--- and the two-finger modes.
function DeepTranslate:_showRangeAndTranslate(range)
  local hl = self.ui and self.ui.highlight
  if not range or not hl then return end
  hl.selected_text = range
  self._last_sel = range
  -- A range was drawn (crengine selection): remember it so the highlight is
  -- cleared even if screen boxes are unavailable for a partial refresh.
  self._range_drawn = true
  self._range_visual_region = (range.sboxes and #range.sboxes > 0)
      and Geom.boundingBox(range.sboxes) or nil
  UIManager:setDirty(hl.dialog or self.ui, "ui", self._range_visual_region)
  -- Paint the range now: the translation starts in the same tick, so without an
  -- explicit repaint the highlight would never reach the screen.
  UIManager:forceRePaint()
  -- Hold the highlight for a configurable moment before the popup appears
  -- (range_select_delay_ms, hand-edited only). 0 => start immediately.
  local delay = self:_rangeDelayMs() / 1000
  if delay > 0 then
    rangeLog("range shown, translating in", delay, "s")
    self._range_delay_action = function()
      self._range_delay_action = nil
      self:onTranslateText(range.text)
    end
    UIManager:scheduleIn(delay, self._range_delay_action)
  else
    rangeLog("translating range")
    self:onTranslateText(range.text)
  end
end

--- Remove the range highlight drawn for the two-tap selection and refresh only
--- its area. Called right before the translation popup appears, so the
--- highlight disappears at the same moment as for a single-word selection.
--- No-op when no range highlight is currently drawn (a plain stock selection is
--- left to KOReader). `_range_drawn` is set when a range is drawn, so the
--- crengine selection is cleared even when no screen boxes were available for a
--- partial refresh (e.g. a range spanning pages).
function DeepTranslate:_clearSelectionVisual()
  local region = self._range_visual_region
  self._range_visual_region = nil
  local drawn = self._range_drawn
  self._range_drawn = nil
  if not drawn and not region then return end
  local hl = self.ui and self.ui.highlight
  if not hl then return end
  pcall(function() hl:clear() end)
  if region then
    UIManager:setDirty(hl.dialog or self.ui, "ui", region)
  else
    -- No screen boxes to repaint just the range: refresh the whole view so the
    -- drawn highlight actually disappears.
    UIManager:setDirty(hl.dialog or self.ui, "ui")
  end
  rangeLog("range selection cleared", region and "region" or "no region")
end

--- Remove the text selection left by the range anchor (used when the user
--- cancels by re-pressing the anchor with the enabled gesture). Repaints only
--- its area when known. Also clears the anchor/state.
function DeepTranslate:_clearDrawnSelection()
  local hl = self.ui and self.ui.highlight
  if not hl then return end
  local region
  local sboxes = hl.selected_text and hl.selected_text.sboxes
  if sboxes and #sboxes > 0 then
    region = Geom.boundingBox(sboxes)
  end
  pcall(function() hl:clear() end)
  hl.selected_text = nil
  hl.is_word_selection = false
  UIManager:setDirty(hl.dialog or self.ui, "ui", region)
  rangeLog("range selection cancelled")
end

-- ---------------------------------------------------------------------------
-- Two-finger range selection (EPUB/FB2 only)
--
-- Alternative to the two-tap flow below, for the same e-ink use-case: hold the
-- FIRST and the LAST word with two fingers at the same time — every word in
-- between is selected and translated. Timings follow the two-tap mode:
--   * both touches must land within two_finger_landing_ms (default 300 ms and
--     always below the stock long-press), so the stock single-word selection
--     never fires in between;
--   * the range fires after ges_hold_interval_ms + two_finger_extra_ms — the
--     same "longer than a long-press" bound as the two-tap mode.
-- State is driven by an Input gesture hook: "touch" events carry both finger
-- positions, any other gesture (pan/zoom, lift, tap) cancels the sequence.
-- ---------------------------------------------------------------------------

--- Install the Input gesture hook (once per process) and make this plugin
--- instance its owner. The owner is swapped on every reader init/close because
--- Input is a singleton while ReaderUI is recreated per book.
function DeepTranslate:_installTwoFingerHook()
  local input = Device.input
  if not input or not input.registerGestureAdjustHook then return end
  two_finger_owner = self
  if two_finger_hook_installed then return end
  two_finger_hook_installed = true
  input:registerGestureAdjustHook(function(_, ges)
    local owner = two_finger_owner
    if owner then owner:_onTwoFingerGesture(ges) end
  end)
  rangeLog("two-finger: input hook installed")
end

--- Feed one gesture into the two-finger state machine. Cheap for unrelated
--- gestures: the pending flags are only set while a sequence is in progress.
function DeepTranslate:_onTwoFingerGesture(ges)
  if not ges or not ges.ges then return end
  local name = ges.ges
  if name == "touch" then
    if not self:isTwoFingerSelectEnabled() then return end
    self._two_finger_touch_supported = true
    self:_onTwoFingerTouch(ges)
    return
  end
  if name == "two_finger_hold" then
    -- KOReader's own marker (stock long-press with both contacts down). The
    -- plugin keeps counting its own hold and ignores the marker, but it is also
    -- the fallback trigger: if the per-contact "touch" events were not seen
    -- (driver quirk), take the live contact positions from the input slots.
    self:_armTwoFingerFromContacts()
    return
  end
  if self._two_finger_first or self._two_finger_hold_action then
    -- A tap right after an ARMED sequence (both fingers had landed) must not
    -- fall through to the page-turn handler; swallow it in the hl.onTap
    -- wrapper. A plain single tap never arms the hold timer, so normal page
    -- turns are not affected.
    if name == "tap" and self._two_finger_hold_action then
      self._two_finger_eat_tap = true
      -- Safety net: never swallow a later, unrelated tap if this one gets
      -- consumed by another widget and hl.onTap is not called.
      UIManager:scheduleIn(0.5, function()
        self._two_finger_eat_tap = nil
      end)
    end
    self:_cancelTwoFinger(name)
  end
end

--- Rotation-aware screen point for one finger of a raw "touch" gesture. The
--- hook runs before Input adjusts gesture coordinates, so the point is copied
--- (never mutated in place: the same table is adjusted again for dispatch).
function DeepTranslate:_twoFingerScreenPoint(pos)
  local point = Geom:new{ x = pos.x, y = pos.y, w = 0, h = 0 }
  local gd = Device.input and Device.input.gesture_detector
  if gd and gd.adjustGesCoordinate then
    local tmp = { ges = "tap", pos = point }
    local ok = pcall(gd.adjustGesCoordinate, gd, tmp)
    if ok and tmp.pos then point = tmp.pos end
  end
  return point
end

--- One "touch" gesture: remember the first finger, then start the hold timer
--- when the second lands inside the simultaneity window.
function DeepTranslate:_onTwoFingerTouch(ges)
  local pos = ges.pos
  if not pos then return end
  local point = self:_twoFingerScreenPoint(pos)
  if self._two_finger_hold_action then
    -- A third contact: no longer "two fingers on two words".
    self:_cancelTwoFinger("third touch")
    return
  end
  if self._two_finger_first then
    self._two_finger_second = point
    if self._two_finger_window_action then
      UIManager:unschedule(self._two_finger_window_action)
      self._two_finger_window_action = nil
    end
    local hold = self:_twoFingerHoldMs() / 1000
    rangeLog("two-finger: both landed, firing in", hold, "s")
    self._two_finger_hold_action = function()
      self._two_finger_hold_action = nil
      self:_applyTwoFingerRange()
    end
    UIManager:scheduleIn(hold, self._two_finger_hold_action)
    return
  end
  self._two_finger_first = point
  local window = self:_twoFingerLandingMs() / 1000
  self._two_finger_window_action = function()
    self._two_finger_window_action = nil
    self._two_finger_first = nil
    rangeLog("two-finger: landing window expired")
  end
  UIManager:scheduleIn(window, self._two_finger_window_action)
end

--- Live contact points from the input slots (up to two), rotation-aware.
function DeepTranslate:_twoFingerLivePoints()
  local points = {}
  local slots = Device.input and Device.input.ev_slots
  if type(slots) ~= "table" then return points end
  for _, slot in pairs(slots) do
    if slot.id and slot.id ~= -1 and slot.x and slot.y then
      points[#points + 1] = self:_twoFingerScreenPoint(slot)
      if #points == 2 then break end
    end
  end
  return points
end

--- Fallback arming from KOReader's two_finger_hold marker: used when the
--- per-contact "touch" events were not observed. The stock long-press has
--- already elapsed at that point, so only the extra hold is scheduled.
function DeepTranslate:_armTwoFingerFromContacts()
  if not self:isTwoFingerSelectEnabled() then return end
  if self._two_finger_hold_action then return end
  -- The fallback exists for platforms that do not report a per-contact "touch"
  -- event. Where they work, the landing window alone decides, so a second
  -- finger that arrived too late must not arm the mode here.
  if self._two_finger_touch_supported and not self._two_finger_first then return end
  local points = self:_twoFingerLivePoints()
  if #points < 2 then return end
  if self._two_finger_window_action then
    UIManager:unschedule(self._two_finger_window_action)
    self._two_finger_window_action = nil
  end
  self._two_finger_first, self._two_finger_second = points[1], points[2]
  local hold = self:_twoFingerExtraMs() / 1000
  rangeLog("two-finger: armed from live contacts, firing in", hold, "s")
  self._two_finger_hold_action = function()
    self._two_finger_hold_action = nil
    self:_applyTwoFingerRange()
  end
  UIManager:scheduleIn(hold, self._two_finger_hold_action)
end

--- Cancel both timers and forget the pending points.
function DeepTranslate:_cancelTwoFinger(reason)
  if self._two_finger_window_action then
    UIManager:unschedule(self._two_finger_window_action)
    self._two_finger_window_action = nil
  end
  if self._two_finger_hold_action then
    UIManager:unschedule(self._two_finger_hold_action)
    self._two_finger_hold_action = nil
  end
  if self._two_finger_first or self._two_finger_second then
    rangeLog("two-finger: cancelled (" .. tostring(reason) .. ")")
  end
  self._two_finger_first = nil
  self._two_finger_second = nil
end

--- Both contacts still on the screen? Checked right before applying, so a
--- missed lift gesture cannot fire the range after the fingers are gone.
function DeepTranslate:_twoFingerContactsAlive()
  local slots = Device.input and Device.input.ev_slots
  if type(slots) ~= "table" then return true end -- cannot tell: trust the timers
  local alive = 0
  for _, slot in pairs(slots) do
    if slot.id and slot.id ~= -1 and slot.x and slot.y then
      alive = alive + 1
    end
  end
  return alive >= 2
end

--- The word under a screen point, or nil (no text / failed lookup).
function DeepTranslate:_wordAtScreenPoint(point)
  local view = self.ui and self.ui.view
  local doc = self.ui and self.ui.document
  if not view or not doc then return nil end
  local ok, word = pcall(function()
    local pos = view:screenToPageTransform(point)
    if not pos then return nil end
    return doc:getWordFromPosition(pos)
  end)
  if ok and word and word.pos0 and word.pos1 then return word end
  return nil
end

--- Drop a stock long-press selection drawn before the second finger landed.
--- Cannot happen with the default landing window (it is below the stock
--- long-press), but the window is a setting and may be raised by hand.
function DeepTranslate:_dropStockHoldState()
  local hl = self.ui and self.ui.highlight
  if not hl then return end
  if not hl.hold_pos and not hl.selected_text then return end
  if hl.hold_pos then
    pcall(function() hl:_resetHoldTimer(true) end)
    hl.hold_pos = nil
  end
  self:_clearDrawnSelection()
end

--- Fired after the two-finger hold: build the range between the two touched
--- words and run the normal translation flow.
function DeepTranslate:_applyTwoFingerRange()
  local first, second = self._two_finger_first, self._two_finger_second
  self._two_finger_first = nil
  self._two_finger_second = nil
  self._two_finger_eat_tap = nil
  if not first or not second then return end
  if not self:isTwoFingerSelectEnabled() then
    rangeLog("two-finger: mode disabled, skipped")
    return
  end
  if not self:_twoFingerContactsAlive() then
    rangeLog("two-finger: contacts lifted, skipped")
    return
  end
  local word_a = self:_wordAtScreenPoint(first)
  local word_b = self:_wordAtScreenPoint(second)
  if not word_a or not word_b then
    rangeLog("two-finger: no word under a finger", word_a ~= nil, word_b ~= nil)
    return
  end
  self:_dropStockHoldState()
  self._range_anchor = { text = word_a.word, pos0 = word_a.pos0, pos1 = word_a.pos1 }
  local range = self:_buildRangeSelection(word_b)
  self._range_anchor = nil
  if not range then
    rangeLog("two-finger: range build failed")
    return
  end
  rangeLog("two-finger: translating range")
  self:_showRangeAndTranslate(range)
end

-- ---------------------------------------------------------------------------
-- Two-tap range selection (EPUB/FB2 only)
--
-- "First + last word" alternative to drag-selection, meant for e-ink:
--   1) hold the FIRST word a bit longer than a normal long-press, but not past
--      KOReader's very-long-press interval — a corner icon confirms the mode is
--      armed; on release that word becomes the anchor;
--   2) choose the LAST word: by default a tap OR a long-press finishes the
--      range (configurable via range_select_last_word); everything between the
--      anchor and that word is selected and translated with the normal flow.
--
-- Activation WINDOW: [normal long-press + range_select_extra_ms,
-- highlight_long_hold_threshold_s). Holding past the upper bound does NOT arm
-- the range mode and leaves KOReader's stock very-long-press (pokeball +
-- selection menu) untouched. A pan cancels and falls back to drag-selection; a
-- tap on the anchor word cancels. The corner icon is configurable
-- (range_select_icon, default "texture-box") and only shown inside the window.
-- ---------------------------------------------------------------------------

--- Hook ReaderHighlight:onHold / onHoldPan / onHoldRelease / onTap to stash the
--- selection (boxes + positions) and to implement the optional two-tap range
--- selection. The stash survives the clear() that happens on hold-release
--- before translate runs; onHoldPan is needed to capture the EXTENDED
--- (multi-word) selection, not just the first held word.
function DeepTranslate:_hookHoldPosition()
  local hl = self.ui and self.ui.highlight
  if not hl or hl._deeptranslate_hooked then return end
  hl._deeptranslate_hooked = true

  local function stash(this, ges)
    -- Always remember the hold screen point: it serves as the horizontal anchor
    -- for the popup when the selection is split across lines (a hyphenated word
    -- like "дума-ти"), so the card doesn't land in the middle of the page.
    if ges and ges.pos then
      self._last_hold_point = { x = ges.pos.x, y = ges.pos.y }
    end
    if this.hold_pos and this.selected_text then
      self._last_sel = {
        text   = this.selected_text.text,
        sboxes = this.selected_text.sboxes,
        pboxes = this.selected_text.pboxes,
        pos0   = this.selected_text.pos0,
        pos1   = this.selected_text.pos1,
      }
    end
  end

  -- Cancel both hold-window timers and our arm/super flags (anchor untouched).
  local function cancelTimers()
    if self._range_arm_action then
      UIManager:unschedule(self._range_arm_action)
      self._range_arm_action = nil
    end
    if self._range_super_action then
      UIManager:unschedule(self._range_super_action)
      self._range_super_action = nil
    end
    if self._range_delay_action then
      UIManager:unschedule(self._range_delay_action)
      self._range_delay_action = nil
    end
    self._range_armed = false
    self._range_super = false
  end

  -- Leave range mode completely (timers, flags, corner icon), anchor untouched.
  local function resetRangeState()
    cancelTimers()
    self:_rangeCornerIcon("appbar.pokeball", false)
  end

  -- Finish the range using `end_sel` (or the current selection) and hand it to
  -- the normal translation flow. Returns true when it ran.
  local function finishRange(this, end_sel)
    local range = self:_buildRangeSelection(end_sel)
    self._range_anchor = nil
    this:_resetHoldTimer(true)
    self:_rangeActiveIcon(false) -- range finished: drop the corner indicator
    this.hold_pos = nil
    if not range then
      rangeLog("phase2: build failed")
      return true
    end
    self:_showRangeAndTranslate(range)
    return true
  end

  local orig_onHold = hl.onHold
  hl.onHold = function(this, arg, ges)
    self._range_finished_hold = false
    local ok, ret = pcall(orig_onHold, this, arg, ges)
    stash(this, ges)
    -- Only a hold that actually selected text may arm the range mode: an image
    -- or a failed word lookup leaves hold_pos == nil (stock onHold returns true
    -- for an image), and must not schedule our window/indicator.
    if self:isRangeSelectEnabled() and ok and ret ~= false and this.hold_pos then
      -- Second word with an anchor already set: in hold-capable modes act at
      -- once, while the finger is still down, instead of waiting for release.
      if self._range_anchor then
        local mode = self:_rangeLastWordMode()
        if mode == "hold" or mode == "both" then
          local sel = this.selected_text or self._last_sel
          if sel and sel.pos0 and sel.pos1 then
            self._range_finished_hold = true
            if sel.pos0 == self._range_anchor.pos0
                and sel.pos1 == self._range_anchor.pos1 then
              rangeLog("phase2 hold: anchor re-pressed -> cancel")
              self._range_anchor = nil
              resetRangeState()
              -- Also drop KOReader's pending very-long-press timer: otherwise it
              -- would later paint the stock pokeball while the finger is still
              -- down, and the swallowed release would not clear it.
              this:_resetHoldTimer(true)
              this.hold_pos = nil
              self:_clearDrawnSelection()
            else
              rangeLog("phase2 hold: finish mid-hold")
              finishRange(this, sel)
            end
            return ok and ret or nil
          end
        end
        -- Tap-only mode (or no word selected): keep the indicator visible and
        -- let the release/tap handlers decide.
        self:_rangeActiveIcon(true)
      end
      cancelTimers()
      local extra = self:_rangeExtraMs() / 1000
      local very_long = self:_rangeVeryLongSeconds()
      -- Lower bound: arm the range mode after the normal hold + extra.
      self._range_arm_action = function()
        self._range_arm_action = nil
        if self._range_super then return end -- already past the upper bound
        self._range_armed = true
        self:_rangeCornerIcon(self:_rangeIconName(), true)
        rangeLog("armed (window", extra, "..", very_long, "s)")
      end
      UIManager:scheduleIn(extra, self._range_arm_action)
      -- Upper bound: if still held past KOReader's very-long-press interval,
      -- leave range mode and let the stock pokeball + selection menu take over.
      self._range_super_action = function()
        self._range_super_action = nil
        local was_armed = self._range_armed
        self._range_armed = false
        self._range_super = true
        self:_rangeCornerIcon("appbar.pokeball", true)
        rangeLog(was_armed and "past very-long: range mode off, stock behaviour"
                          or "past very-long (range never armed): stock behaviour")
      end
      UIManager:scheduleIn(very_long, self._range_super_action)
    end
    return ok and ret or nil
  end

  local orig_onHoldPan = hl.onHoldPan
  hl.onHoldPan = function(this, arg, ges)
    -- A pan is a normal drag-selection: leave range mode and drop any anchor.
    if self._range_armed or self._range_arm_action or self._range_super_action
        or self._range_anchor then
      rangeLog("pan: cancel range mode")
      resetRangeState()
      self._range_anchor = nil
    end
    local ok, ret = pcall(orig_onHoldPan, this, arg, ges)
    stash(this, ges)
    return ok and ret or nil
  end

  local orig_onHoldRelease = hl.onHoldRelease
  hl.onHoldRelease = function(this, ...)
    if self._range_finished_hold then
      -- Already finished/cancelled mid-hold: swallow the release, but do NOT
      -- cancel the pending translation delay (range_select_delay_ms).
      self._range_finished_hold = false
      self._range_anchor = nil
      self._range_armed = false
      self._range_super = false
      rangeLog("release after mid-hold action: swallowed")
      return true
    end
    local armed = self._range_armed
    if self._range_super then
      -- Held past KOReader's very-long-press interval: do NOT intercept. Clear
      -- our timers/flags but leave long_hold_reached = true so the stock
      -- highlight menu opens (as if the plugin were not involved).
      cancelTimers()
      self._range_anchor = nil
      rangeLog("release after very-long: stock behaviour")
      return orig_onHoldRelease(this, ...)
    end
    resetRangeState()
    if not self:isRangeSelectEnabled() then
      return orig_onHoldRelease(this, ...)
    end
    if self._range_anchor then
      -- Phase 2: long-press finishes the range only when the policy enables
      -- hold as the "last word" gesture.
      local mode = self:_rangeLastWordMode()
      if mode == "hold" or mode == "both" then
        if not this.hold_pos then
          -- Press on an image / empty area: not a real second selection, so
          -- keep the anchor (and its indicator) and do nothing.
          this:_resetHoldTimer(true)
          self:_rangeActiveIcon(true)
          rangeLog("phase2: no text selection, anchor kept")
          return true
        end
        local end_sel = this.selected_text or self._last_sel
        -- Re-pressing the anchor word with the hold gesture cancels the range.
        if end_sel and end_sel.pos0 == self._range_anchor.pos0
            and end_sel.pos1 == self._range_anchor.pos1 then
          rangeLog("phase2: hold on anchor -> cancel")
          self._range_anchor = nil
          self:_clearDrawnSelection()
          return true
        end
        rangeLog("phase2: finish by hold")
        return finishRange(this, end_sel)
      end
      -- Tap-only mode: a long-press is not the enabled gesture, so ignore it
      -- entirely — do not finish, do not cancel, do not open the stock menu.
      -- Keep the anchor and the corner indicator.
      this:_resetHoldTimer(true)
      this.hold_pos = nil
      self:_rangeActiveIcon(true)
      rangeLog("phase2: long-press ignored (tap-only), anchor kept")
      return true
    end
    if armed then
      -- Phase 1: remember the first word; block the normal action.
      local sel = this.selected_text or self._last_sel
      if sel and sel.pos0 and sel.pos1 then
        self._range_anchor = { text = sel.text, pos0 = sel.pos0, pos1 = sel.pos1 }
        this:_resetHoldTimer(true) -- clear stock hold state
        -- Keep the first-word selection drawn as an anchor, but drop the live
        -- hold state so a later tap is not treated as a hold-release.
        this.hold_pos = nil
        -- Keep the corner indicator on for the whole time the anchor waits.
        self:_rangeActiveIcon(true)
        rangeLog("phase1: anchor set")
        return true
      end
      rangeLog("phase1: no selection to anchor")
    end
    return orig_onHoldRelease(this, ...)
  end

  -- While an anchor is set, a tap can finish the range (tap-capable modes) or
  -- cancel it when it lands on the anchor word / empty space. In hold-only mode
  -- a tap is not the enabled gesture, so it neither finishes nor cancels.
  local orig_onTap = hl.onTap
  hl.onTap = function(this, arg, ges)
    if self._two_finger_eat_tap then
      -- Aborted two-finger sequence: the fingers lifted in the 300…400 ms
      -- window, where KOReader still reports a plain tap. Swallow it so the
      -- page does not turn.
      self._two_finger_eat_tap = nil
      return true
    end
    if self._range_anchor and self:isRangeSelectEnabled() then
      local mode = self:_rangeLastWordMode()
      if mode == "hold" then
        return orig_onTap(this, arg, ges)
      end
      if ges and ges.pos then
        local ok, word = pcall(function()
          local pos = self.ui.view:screenToPageTransform(ges.pos)
          return self.ui.document:getWordFromPosition(pos)
        end)
        if ok and word and word.pos0 and word.pos1
            and (word.pos0 ~= self._range_anchor.pos0
                 or word.pos1 ~= self._range_anchor.pos1) then
          rangeLog("phase2: finish by tap")
          return finishRange(this, { text = word.word, pos0 = word.pos0, pos1 = word.pos1 })
        end
      end
      rangeLog("tap: cancel anchor")
      self._range_anchor = nil
      resetRangeState()
      self:_clearDrawnSelection()
      -- Consume the tap: while anchored, a tap must not fall through to the
      -- page-turn handler (only swipes should still turn the page).
      return true
    end
    return orig_onTap(this, arg, ges)
  end
end

function DeepTranslate:addToMainMenu(menu_items)
  -- Only meaningful inside the reader: a translated selection (and inserting
  -- it into the book) requires an open document. The file manager gets nothing.
  if not self.ui or not self.ui.document then return end

  local engine_items = {
    {
      text = tr("Translation engine", "Рушій перекладу"),
      keep_menu_open = true,
      sub_item_table = {
        {
          text = "DeepSeek",
          radio = true,
          checked_func = function () return self:_currentProvider() == "deepseek" end,
          callback = function () self:_setProvider("deepseek") end,
        },
        {
          text = tr("Google (built-in)", "Google (вбудований)"),
          radio = true,
          checked_func = function () return self:_currentProvider() == "google" end,
          callback = function () self:_setProvider("google") end,
        },
      },
    },
  }

  local context_items = {
    {
      -- Context-aware translation (DeepSeek only): send N words around the
      -- selection so the engine disambiguates it, while translating only the
      -- selection. Also editable by hand (context_enabled / context_words).
      text = tr("Use context", "Враховувати контекст"),
      help_text = tr("DeepSeek only: send the words around the selection so the engine can pick the correct meaning. Only the selected text is translated.",
                     "Лише для DeepSeek: надсилати слова навколо виділеного, щоб рушій обрав правильне значення. Перекладається лише виділений текст."),
      checked_func = function () return self:isContextEnabled() end,
      callback = function ()
        self.settings:saveSetting("context_enabled", not self:isContextEnabled())
        self.settings:flush()
      end,
    },
    {
      text_func = function ()
        return T(tr("Context words ▸ %1", "Слів контексту ▸ %1"), self:_contextWords())
      end,
      enabled_func = function () return self:isContextEnabled() end,
      keep_menu_open = true,
      help_text = tr("How many words before and after the selection are sent as context (DeepSeek only).",
                     "Скільки слів до і після виділеного надсилати як контекст (лише DeepSeek)."),
      sub_item_table = {
        { text = "3",  radio = true,
          checked_func = function () return self:_contextWords() == 3 end,
          callback = function () self.settings:saveSetting("context_words", 3); self.settings:flush() end },
        { text = "5",  radio = true,
          checked_func = function () return self:_contextWords() == 5 end,
          callback = function () self.settings:saveSetting("context_words", 5); self.settings:flush() end },
        { text = "7",  radio = true,
          checked_func = function () return self:_contextWords() == 7 end,
          callback = function () self.settings:saveSetting("context_words", 7); self.settings:flush() end },
        { text = "11", radio = true,
          checked_func = function () return self:_contextWords() == 11 end,
          callback = function () self.settings:saveSetting("context_words", 11); self.settings:flush() end },
      },
    },
  }

  local popup_items = {
    {
      text = tr("Result Display", "Відображення результату"),
      keep_menu_open = true,
      sub_item_table = {
        {
          text = tr("Viewer", "Повноекранно"),
          checked_func = function () return self.settings:readSetting("result_display", "viewer") == "viewer" end,
          callback = function ()
            self.settings:saveSetting("result_display", "viewer")
            self.settings:flush()
          end,
        },
        {
          text = tr("Popup", "Спливаюче вікно"),
          checked_func = function () return self.settings:readSetting("result_display", "viewer") == "popup" end,
          callback = function ()
            self.settings:saveSetting("result_display", "popup")
            self.settings:flush()
          end,
        },
      },
    },
    {
      -- Text formatting applied to the main translation and the alternates
      -- before they are shown/logged. Also editable by hand in the settings
      -- file (first_letter_mode / strip_trailing_punctuation).
      text = tr("Text formatting", "Оформлення тексту"),
      keep_menu_open = true,
      sub_item_table = {
        {
          text = tr("First letter", "Перша літера"),
          keep_menu_open = true,
          help_text = tr("Case of the first letter of the translation: mirror the original; always lowercase; or always lowercase+ (leave it unchanged when the text looks like more than one sentence).",
                         "Регістр першої літери перекладу: як в оригіналі; завжди мала; або завжди мала+ (не опускати, якщо текст схожий на кілька речень)."),
          sub_item_table = {
            {
              text = tr("As in original", "Як в оригіналі"),
              radio = true,
              checked_func = function () return self.settings:readSetting("first_letter_mode", "match") == "match" end,
              callback = function ()
                self.settings:saveSetting("first_letter_mode", "match")
                self.settings:flush()
              end,
            },
            {
              text = tr("Always lowercase", "Завжди мала"),
              radio = true,
              checked_func = function () return self.settings:readSetting("first_letter_mode", "match") == "lower" end,
              callback = function ()
                self.settings:saveSetting("first_letter_mode", "lower")
                self.settings:flush()
              end,
            },
            {
              text = tr("Always lowercase+", "Завжди мала+"),
              radio = true,
              checked_func = function () return self.settings:readSetting("first_letter_mode", "match") == "lower_plus" end,
              callback = function ()
                self.settings:saveSetting("first_letter_mode", "lower_plus")
                self.settings:flush()
              end,
            },
          },
        },
        {
          text = tr("Trailing punctuation", "Кінцевий розділовий знак"),
          keep_menu_open = true,
          help_text = tr("Remove trailing sentence punctuation (. , ; : ! ? …) from the translation (main and alternates).",
                         "Прибирати кінцеві розділові знаки (. , ; : ! ? …) у перекладі (основному та альтернативних)."),
          sub_item_table = {
            {
              text = tr("Keep", "Залишати"),
              radio = true,
              checked_func = function () return not self.settings:readSetting("strip_trailing_punctuation", false) end,
              callback = function ()
                self.settings:saveSetting("strip_trailing_punctuation", false)
                self.settings:flush()
              end,
            },
            {
              text = tr("Remove", "Видаляти"),
              radio = true,
              checked_func = function () return self.settings:readSetting("strip_trailing_punctuation", false) == true end,
              callback = function ()
                self.settings:saveSetting("strip_trailing_punctuation", true)
                self.settings:flush()
              end,
            },
          },
        },
      },
    },
    {
      -- popup_icon_action: what the left icon in the translation popup does.
      -- Also editable by hand in the settings file.
      text = tr("Popup icon action", "Дія іконки попапа"),
      keep_menu_open = true,
      help_text = tr("Action of the left icon in the translation popup:\n• Erase pair — remove this translation from the book log and Anki.\n• Insert into book — write the translation into the EPUB/FB2 (needs book editing enabled).\n• Alternative translation — re-translate the same text with the other engine (DeepSeek ↔ Google).\n• Explain — translate and explain idioms/nuances in a full-screen window.",
                     "Дія лівої іконки у попапі перекладу:\n• Стерти пару — прибрати цей переклад з журналу книги та Anki.\n• Вставити в книгу — записати переклад в EPUB/FB2 (потрібне увімкнене редагування книги).\n• Альтернативний переклад — перекласти той самий текст іншим рушієм (DeepSeek ↔ Google).\n• Пояснити — переклад + аналіз ідіом/нюансів у повноекранному вікні."),
      sub_item_table = {
        {
          text = tr("Erase pair", "Стерти пару"),
          checked_func = function () return self.settings:readSetting("popup_icon_action", "erase") == "erase" end,
          callback = function ()
            self.settings:saveSetting("popup_icon_action", "erase")
            self.settings:flush()
          end,
        },
        {
          text = tr("Insert into book", "Вставити в книгу"),
          enabled_func = function () return self:isBookEditingEnabled() end,
          checked_func = function () return self.settings:readSetting("popup_icon_action", "erase") == "insert" end,
          callback = function ()
            self.settings:saveSetting("popup_icon_action", "insert")
            self.settings:flush()
          end,
        },
        {
          text = tr("Alternative translation", "Альтернативний переклад"),
          checked_func = function () return self.settings:readSetting("popup_icon_action", "erase") == "alt" end,
          callback = function ()
            self.settings:saveSetting("popup_icon_action", "alt")
            self.settings:flush()
          end,
        },
        {
          text = tr("Explain (idioms & nuances)", "Пояснити (ідіоми та нюанси)"),
          checked_func = function () return self.settings:readSetting("popup_icon_action", "erase") == "explain" end,
          callback = function ()
            self.settings:saveSetting("popup_icon_action", "explain")
            self.settings:flush()
          end,
        },
      },
    },
    {
      -- popup_tap_action: what a tap on the popup CARD does (the left icon has
      -- its own setting above). Also editable by hand in the settings file.
      text = tr("Popup tap action", "Дія тапу по попапу"),
      keep_menu_open = true,
      help_text = tr("Action of a tap on the translation popup card:\n• Copy — copy the translation to the clipboard.\n• Erase pair — remove this translation from the book log and Anki (only if this translation just added it).",
                     "Дія тапу по картці попапа перекладу:\n• Копіювати — скопіювати переклад у буфер обміну.\n• Стерти пару — прибрати цей переклад з журналу книги та Anki (лише якщо його щойно додав саме цей переклад)."),
      sub_item_table = {
        {
          text = tr("Copy", "Копіювати"),
          radio = true,
          checked_func = function () return self.settings:readSetting("popup_tap_action", "copy") == "copy" end,
          callback = function ()
            self.settings:saveSetting("popup_tap_action", "copy")
            self.settings:flush()
          end,
        },
        {
          text = tr("Erase pair", "Стерти пару"),
          radio = true,
          checked_func = function () return self.settings:readSetting("popup_tap_action", "copy") == "erase" end,
          callback = function ()
            self.settings:saveSetting("popup_tap_action", "erase")
            self.settings:flush()
          end,
        },
      },
    },
  }

  local alternate_items = {
    {
      -- Alternative translations shown together with the main one (display only).
      -- Google: result[6]; DeepSeek: parts after '|' in the answer.
      -- Also editable by hand in the settings file (show_alternates / alternates_format).
      text = tr("Alternate translations", "Альтернативні переклади"),
      keep_menu_open = true,
      help_text = tr("Show alternative translations together with the main one (display only — never saved or inserted). Google provides them itself; DeepSeek returns them after '|' in the answer. Inline = same line, comma-separated; Lines = each alternative on its own line. When disabled, the request no longer asks the engine for an alternative at all.",
                     "Показувати альтернативні переклади разом з основним (лише показ — не зберігається й не вставляється). Google надає їх сам; DeepSeek повертає їх після '|' у відповіді. Inline = в один рядок через кому; Lines = кожна альтернатива з нового рядка. Коли вимкнено, запит взагалі не просить рушій про альтернативу."),
      sub_item_table = {
        {
          text = tr("Show alternate translations", "Показувати альтернативні переклади"),
          checked_func = function () return self.settings:readSetting("show_alternates", true) end,
          callback = function ()
            self.settings:saveSetting("show_alternates", not self.settings:readSetting("show_alternates", true))
            self.settings:flush()
          end,
        },
        {
          text = tr("Format", "Формат"),
          keep_menu_open = true,
          sub_item_table = {
            {
              text = tr("Inline (comma-separated)", "В один рядок (через кому)"),
              radio = true,
              checked_func = function () return self.settings:readSetting("alternates_format", "inline") == "inline" end,
              callback = function ()
                self.settings:saveSetting("alternates_format", "inline")
                self.settings:flush()
              end,
            },
            {
              text = tr("Each on a new line", "Кожна з нового рядка"),
              radio = true,
              checked_func = function () return self.settings:readSetting("alternates_format", "inline") == "lines" end,
              callback = function ()
                self.settings:saveSetting("alternates_format", "lines")
                self.settings:flush()
              end,
            },
          },
        },
      },
    },
  }

  --- A settings group: a submenu with a localized title.
  local function settings_group(text_en, text_uk, items)
    return {
      text = tr(text_en, text_uk),
      keep_menu_open = true,
      sub_item_table = items,
    }
  end

  --- A range-mode group: its title carries a check mark while the mode is on.
  local function range_group(text_en, text_uk, is_enabled, items)
    return {
      text_func = function ()
        return tr(text_en, text_uk) .. (is_enabled() and " ✓" or "")
      end,
      keep_menu_open = true,
      sub_item_table = items,
    }
  end

  local range_items = {
    {
      -- Optional range selection (EPUB/FB2 only): the two-tap and the
      -- two-finger modes are grouped into submenus below (see
      -- isRangeSelectEnabled / isTwoFingerSelectEnabled).
      text = tr("Range selection", "Виділення діапазону"),
      help_text = tr("EPUB/FB2 only. Two ways to select a range, each with its own switch below: two-tap (hold the first word a little longer, then tap/hold the last one) and two-finger (hold the first and the last word with two fingers at the same time). Everything between the words is selected and translated.",
                     "Лише EPUB/FB2. Два способи виділити діапазон, у кожного свій перемикач нижче: двотаповий (довше утримати перше слово, потім тап/довге утримання останнього) і двопальцевий (утримати перше й останнє слово двома пальцями одночасно). Весь текст між словами виділяється й перекладається."),
      enabled_func = function ()
        return self.ui and self.ui.rolling and not self.ui.paging
      end,
      keep_menu_open = true,
      sub_item_table = {
        {
          text = tr("Enable", "Увімкнути"),
          help_text = tr("Release the hold between the normal long-press (+N ms, set below) and KOReader's very-long-press interval: the first word is anchored, then choose the last word and everything in between is selected and translated. Holding past that interval does NOT arm the range mode and leaves KOReader's stock very-long-press (pokeball + selection menu).",
                         "Відпустіть утримання в проміжку від звичайного довгого тапу (+N мс, нижче) до інтервалу very-long-press KOReader: перше слово стає якорем, потім виберіть останнє — і весь текст між ними виділиться й перекладється. Якщо тримати довше за цей інтервал, режим діапазону НЕ активується, а працює штатний very-long-press KOReader (покебол + меню виділення)."),
          checked_func = function () return self:isRangeSelectEnabled() end,
          callback = function ()
            self.settings:saveSetting("enable_range_select", not self:isRangeSelectEnabled())
            self.settings:flush()
            -- Leaving (or re-entering) the mode drops any pending anchor and its
            -- indicator.
            self._range_anchor = nil
            self:_rangeActiveIcon(false)
          end,
        },
        {
          text = tr("Two-finger selection", "Виділення двома пальцями"),
          checked_func = function () return self:isTwoFingerSelectEnabled() end,
          help_text = tr("EPUB/FB2 only. Press the first and the last word with two fingers at the same time and hold both a little longer than a normal long-press: everything in between is selected and translated. Independent of the two-tap mode above.",
                         "Лише EPUB/FB2. Притисніть перше й останнє слово двома пальцями одночасно і тримайте трохи довше за звичайний довгий тап: весь текст між ними виділиться й перекладється. Не залежить від двотапового режиму вище."),
          callback = function ()
            self.settings:saveSetting("enable_two_finger_select", not self:isTwoFingerSelectEnabled())
            self.settings:flush()
            self:_cancelTwoFinger("toggled")
          end,
        },
        {
          text_func = function ()
            return T(tr("Simultaneity window ▸ %1 ms", "Вікно одночасності ▸ %1 мс"),
                     self:_twoFingerLandingMs())
          end,
          keep_menu_open = true,
          help_text = tr("Both fingers must land within this window, counted from the first touch. The maximum is the stock long-press minus 100 ms, so the stock single-word selection never fires first.",
                         "Обидва пальці мають торкнутися екрана в межах цього вікна, рахуючи від першого дотику. Максимум — штатний довгий тап мінус 100 мс, щоб штатне виділення одного слова не встигало спрацювати."),
          callback = function (touchmenu_instance)
            self:_showTwoFingerLandingDialog(touchmenu_instance)
          end,
        },
        {
          text_func = function ()
            return T(tr("Lower bound ▸ +%1 ms (fires at %2 ms)",
                        "Нижня межа ▸ +%1 мс (спрацює через %2 мс)"),
                     self:_twoFingerExtraMs(), self:_twoFingerHoldMs())
          end,
          keep_menu_open = true,
          help_text = tr("Extra hold time over KOReader's stock long-press (ges_hold_interval_ms): the range fires after stock + N ms, just like the two-tap mode's lower bound.",
                         "Додатковий час утримання понад штатний довгий тап KOReader (ges_hold_interval_ms): діапазон спрацює через stock + N мс — так само, як нижня межа двотапового режиму."),
          callback = function (touchmenu_instance)
            self:_showTwoFingerExtraDialog(touchmenu_instance)
          end,
        },
        {
          text = tr("Pick last word", "Вибір останнього слова"),
          keep_menu_open = true,
          help_text = tr("How the last word is chosen once the first word is anchored.",
                         "Як вибирається останнє слово після фіксації першого."),
          sub_item_table = {
            {
              text = tr("Tap or long press", "Тап або довгий тап"),
              radio = true,
              checked_func = function () return self:_rangeLastWordMode() == "both" end,
              callback = function ()
                self.settings:saveSetting("range_select_last_word", "both")
                self.settings:flush()
              end,
            },
            {
              text = tr("Long press only", "Лише довгий тап"),
              radio = true,
              checked_func = function () return self:_rangeLastWordMode() == "hold" end,
              callback = function ()
                self.settings:saveSetting("range_select_last_word", "hold")
                self.settings:flush()
              end,
            },
            {
              text = tr("Tap only", "Лише тап"),
              radio = true,
              checked_func = function () return self:_rangeLastWordMode() == "tap" end,
              callback = function ()
                self.settings:saveSetting("range_select_last_word", "tap")
                self.settings:flush()
              end,
            },
          },
        },
        {
          text_func = function ()
            local v = self:_rangeVeryLongSeconds()
            return T(tr("Lower bound ▸ +%1 ms (window ends at %2 s)", "Нижня межа ▸ +%1 мс (вікно до %2 с)"),
                     self:_rangeExtraMs(), v)
          end,
          keep_menu_open = true,
          help_text = tr("The range mode arms when the hold reaches long-press + N ms, and is cancelled if the hold goes past KOReader's very-long-press interval (highlight_long_hold_threshold_s, set in KOReader's own “Highlight very-long-press interval”).",
                         "Режим діапазону вмикається, коли утримання сягає довгий тап + N мс, і скасовується, якщо тримати довше за інтервал very-long-press KOReader (highlight_long_hold_threshold_s, задається в самому KOReader — «Highlight very-long-press interval»)."),
          sub_item_table = {
            { text = tr("+100 ms", "+100 мс"), radio = true,
              checked_func = function () return self:_rangeExtraMs() == 100 end,
              callback = function ()
                self.settings:saveSetting("range_select_extra_ms", 100)
                self.settings:flush()
              end },
            { text = tr("+150 ms", "+150 мс"), radio = true,
              checked_func = function () return self:_rangeExtraMs() == 150 end,
              callback = function ()
                self.settings:saveSetting("range_select_extra_ms", 150)
                self.settings:flush()
              end },
            { text = tr("+200 ms", "+200 мс"), radio = true,
              checked_func = function () return self:_rangeExtraMs() == 200 end,
              callback = function ()
                self.settings:saveSetting("range_select_extra_ms", 200)
                self.settings:flush()
              end },
            { text = tr("+300 ms", "+300 мс"), radio = true,
              checked_func = function () return self:_rangeExtraMs() == 300 end,
              callback = function ()
                self.settings:saveSetting("range_select_extra_ms", 300)
                self.settings:flush()
              end },
            {
              text_func = function ()
                return T(tr("Custom… ▸ +%1 ms", "Власне… ▸ +%1 мс"), self:_rangeExtraMs())
              end,
              keep_menu_open = true,
              callback = function (touchmenu_instance)
                self:_showRangeExtraDialog(touchmenu_instance)
              end,
            },
          },
        },
        {
          text = tr("Corner icon", "Іконка в кутку"),
          keep_menu_open = true,
          help_text = tr("Icon shown in the top-left corner while the range mode is armed (built-in names; custom icons in koreader/icons/ work too).",
                         "Іконка у лівому верхньому кутку, поки режим діапазону активний (вбудовані назви; власні іконки з koreader/icons/ теж працюють)."),
          sub_item_table = {
            { text = tr("Selection box", "Рамка виділення"), radio = true,
              checked_func = function () return self:_rangeIconName() == "texture-box" end,
              callback = function () self:_setRangeIcon("texture-box") end },
            { text = tr("Expand", "Розгорнути"), radio = true,
              checked_func = function () return self:_rangeIconName() == "control.expand" end,
              callback = function () self:_setRangeIcon("control.expand") end },
            { text = tr("Marker", "Маркер"), radio = true,
              checked_func = function () return self:_rangeIconName() == "position.marker" end,
              callback = function () self:_setRangeIcon("position.marker") end },
            { text = tr("Bookmark", "Закладка"), radio = true,
              checked_func = function () return self:_rangeIconName() == "bookmark" end,
              callback = function () self:_setRangeIcon("bookmark") end },
            { text = tr("Pencil", "Олівець"), radio = true,
              checked_func = function () return self:_rangeIconName() == "edit" end,
              callback = function () self:_setRangeIcon("edit") end },
            { text = tr("Magnifier", "Лупа"), radio = true,
              checked_func = function () return self:_rangeIconName() == "appbar.search" end,
              callback = function () self:_setRangeIcon("appbar.search") end },
            { text = tr("First / last", "Перший / останній"), radio = true,
              checked_func = function () return self:_rangeIconName() == "chevron.first" end,
              callback = function () self:_setRangeIcon("chevron.first") end },
            { text = tr("Pokeball", "Покебол"), radio = true,
              checked_func = function () return self:_rangeIconName() == "appbar.pokeball" end,
              callback = function () self:_setRangeIcon("appbar.pokeball") end },
          },
        },
      },
    },
  }

  -- Group the range entries into the two modes. Source order inside
  -- sub_item_table: 1 enable (two-tap), 2 two-finger toggle, 3 simultaneity
  -- window, 4 lower bound (two-finger), 5 pick last word, 6 lower bound
  -- (two-tap), 7 corner icon.
  local range_sub = range_items[1].sub_item_table
  if #range_sub == 7 then
    local two_tap_items = { range_sub[1], range_sub[5], range_sub[6], range_sub[7] }
    local two_finger_items = { range_sub[2], range_sub[3], range_sub[4] }
    -- The parent already says "two fingers", so the toggle reads "Enable".
    range_sub[2].text = tr("Enable", "Увімкнути")
    range_items[1].sub_item_table = {
      range_group("Two-tap selection", "Двотапове виділення",
                  function () return self:isRangeSelectEnabled() end, two_tap_items),
      range_group("Two-finger selection", "Виділення двома пальцями",
                  function () return self:isTwoFingerSelectEnabled() end, two_finger_items),
    }
  else
    logger.warn("deeptranslate: unexpected range item count", #range_sub)
  end

  -- Reader settings tree: what translates (engine, context), how a fragment is
  -- selected (range), how the result is shown (popup, alternates).
  local settings_items = {
    engine_items[1],
    settings_group("Context", "Контекст", context_items),
    range_items[1],
    settings_group("Popup settings", "Налаштування попапу", popup_items),
    settings_group("Alternate translations", "Альтернативні переклади", alternate_items),
  }

  -- Book-editing items are only added when in-book editing is enabled
  -- (enable_book_editing = true in the plugin settings file). The setting has
  -- no menu entry: it is edited by hand in the settings file, so the menu is
  -- rebuilt at the next reader start.
  if self:isBookEditingEnabled() then
    local insert_items = {
      {
        text = tr("Insert Mode", "Режим вставки"),
        keep_menu_open = true,
        sub_item_table = {
          {
            text = tr("Replace", "Замінити"),
            checked_func = function () return self.settings:readSetting("insert_mode", "replace") == "replace" end,
            callback = function ()
              self.settings:saveSetting("insert_mode", "replace")
              self.settings:flush()
            end,
          },
          {
            text = tr("Alongside", "Поруч з оригіналом"),
            checked_func = function () return self.settings:readSetting("insert_mode", "replace") == "gloss" end,
            callback = function ()
              self.settings:saveSetting("insert_mode", "gloss")
              self.settings:flush()
            end,
          },
        },
      },
      {
        text_func = function ()
          return T(tr("Insert All Logged Translations ▸ %1", "Вставити всі залоговані переклади ▸ %1"), #self:_getBookJournal())
        end,
        enabled_func = function ()
          return #self:_getBookJournal() > 0
        end,
        callback = function ()
          self:onInsertAllTranslations()
        end,
      },
      {
        text_func = function ()
          return T(tr("Clear This Book's Translation Log ▸ %1", "Очистити журнал перекладів цієї книги ▸ %1"), #self:_getBookJournal())
        end,
        enabled_func = function ()
          return #self:_getBookJournal() > 0
        end,
        callback = function ()
          self:onClearTranslationLog()
        end,
      },
      {
        text = tr("Revert Inserted Translations", "Скасувати вставлені переклади"),
        enabled_func = function ()
          if not self.ui or not self.ui.document then return false end
          local editor = self:editModuleFor(self.ui.document.file)
          return editor ~= nil
              and editor.is_converted(self.ui.document.file, editRecordPath(self.ui.document.file))
        end,
        callback = function ()
          self:onRevertTranslations()
        end,
      },
    }
    settings_items[#settings_items + 1] =
        settings_group("Insert into book", "Вставка в книгу", insert_items)
  end

  -- Informational counter: total words in the Anki vocabulary, plus how many
  -- were added from the current book. Deliberately NOT disabled (no
  -- enabled_func, which would render it gray) and without a callback, so the
  -- text stays black and tapping it does nothing.
  local anki_counter = {
    text_func = function ()
      local total = 0
      local ok, anki = pcall(function() return self:_ankiEnsure() end)
      if ok and anki then
        local ok2, n = pcall(function() return anki:count() end)
        if ok2 then total = n end
      end
      local from_book = #self:_getBookJournal()
      return T(tr("Anki vocabulary %1/+%2", "Словник Anki %1/+%2"), total, from_book)
    end,
  }

  -- Top-level menu: master switch, then everything else under "Settings",
  -- then the Anki counter below a separator (drawn by `separator = true` on
  -- the item ABOVE it, since separator lines are rendered after their item).
  local sub_items = {
    {
      text = tr("Enable AI translation", "Включити ШІ-переклад"),
      help_text = tr("Turn AI translation on: sets the selection action to “Translate”, so selected text is translated by the plugin (DeepSeek or the built-in Google engine). Turning it off restores the previous selection action and the built-in KOReader translator.",
                     "Увімкнути ШІ-переклад: встановлює дію при виділенні «Перекласти», тож виділений текст перекладається плагіном (DeepSeek або вбудований Google). Вимкнення повертає попередню дію виділення та вбудований перекладач KOReader."),
      checked_func = function () return self.settings:readSetting("translate_override", true) end,
      callback = function ()
        self:_setAITranslation(not self.settings:readSetting("translate_override", true))
      end,
    },
    {
      text = tr("Anki entries (last 9)", "Записи Anki (останні 9)"),
      help_text = tr("Show the 9 most recent Anki entries (word only, normalized as saved). Tap an entry to delete it from the Anki file (no confirmation).",
                     "Показати 9 найновіших записів зі словника Anki (лише слово, нормалізоване як збережено). Тап по запису видаляє його з Anki-файлу (без підтвердження)."),
      enabled_func = function ()
        local ok, anki = pcall(function() return self:_ankiEnsure() end)
        if not ok or not anki then return false end
        local ok2, n = pcall(function() return anki:count() end)
        return ok2 and n > 0
      end,
      sub_item_table_func = function () return self:_genAnkiEntriesMenu() end,
    },
    {
      text = tr("Settings", "Налаштування"),
      separator = true,
      sub_item_table = settings_items,
    },
    anki_counter,
  }

  menu_items.deeptranslate = {
    text = tr("DeepSeek Translate", "Переклад DeepSeek"),
    sorting_hint = "more_tools",
    sub_item_table = sub_items,
  }
end

-- ── Dispatcher actions (gesture manager; reader only) ────────────────────────
--- Expose the plugin's actions to the Dispatcher so they can be bound to
--- gestures. Called from init() and again via the DispatcherRegisterActions
--- broadcast; registerAction is idempotent.
function DeepTranslate:onDispatcherRegisterActions()
  Dispatcher:registerAction("deeptranslate_erase_last_anki_word", {
    category = "none",
    event = "EraseLastAnkiWord",
    title = tr("DeepSeek Translate: erase last Anki word",
               "Переклад DeepSeek: стерти останнє слово в Anki"),
    reader = true,
  })
  Dispatcher:registerAction("deeptranslate_show_anki_entries", {
    category = "none",
    event = "ShowAnkiEntries",
    title = tr("DeepSeek Translate: Anki entries (last 9)",
               "Переклад DeepSeek: записи Anki (останні 9)"),
    reader = true,
  })
end

--- Dispatcher action: remove the most recent word from the Anki vocabulary.
--- The TSV is append-only, so the last record of the in-memory list is the
--- newest word. onDeleteAnkiEntry shows the success / "not found" notice.
function DeepTranslate:onEraseLastAnkiWord()
  local ok, anki = pcall(function() return self:_ankiEnsure() end)
  if not ok or not anki then return true end
  local ok2, all = pcall(function() return anki:all() end)
  if not ok2 or type(all) ~= "table" or #all == 0 then
    Notify.show("anki_empty")
    return true
  end
  local last = all[#all]
  if last and type(last.source) == "string" and last.source ~= "" then
    self:onDeleteAnkiEntry(last.source)
  end
  return true
end

--- Dispatcher action: open the most recent Anki words in a small windowed
--- dialog (ButtonDialog: rounded border, centered, scrolls when the list is
--- taller than the screen, closes on a tap outside). Narrow dialog, words
--- centered, all use the same font size and are truncated with "…" when too
--- long for one line (avoid_text_truncation = false stops Button from shrinking
--- the font or wrapping to two lines). A tap on a word removes it from the Anki
--- vocabulary (silently, no confirmation) and closes the dialog.
function DeepTranslate:onShowAnkiEntries()
  local words = self:_recentAnkiWords(ANKI_MENU_ENTRIES)
  if #words == 0 then
    Notify.show("anki_empty")
    return true
  end
  local ButtonDialog = require("ui/widget/buttondialog")
  local dialog
  local buttons = {}
  for _, e in ipairs(words) do
    buttons[#buttons + 1] = {
      {
        text = e.text,
        font_size = 20,             -- fixed size for every word
        avoid_text_truncation = false, -- one line, cut with "…" when too long
        callback = function()
          self:onDeleteAnkiEntry(e.source, true)
          UIManager:close(dialog)
        end,
      },
    }
  end
  dialog = ButtonDialog:new{
    -- No title: show just the words (a tap outside or Back closes the dialog).
    width_factor = 0.5, -- dialog width = half of the smaller screen side
    buttons = buttons,
  }
  UIManager:show(dialog)
  return true
end

-- Languages whose books are already the reader's native ones (uk/ru): the
-- plugin must not translate them, register range mode, or feed Anki/journal.
local EXCLUDED_SOURCE_LANGS = {
  uk = true, ru = true, ukr = true, rus = true,
  ukrainian = true, russian = true,
}

--- True when the open book's language is Ukrainian or Russian, so the plugin
--- behaves like plain KOReader. The document object is available already during
--- plugin init() (before ReaderUI.doc_props / ReaderUI.instance are set), so read
--- the language straight from it; KOReader's own normalisation and doc_props are
--- kept as fallbacks. The decision is cached per book once a language is known.
function DeepTranslate:_isExcludedSourceBook()
  if self._excluded_book ~= nil then return self._excluded_book end
  local code
  local doc = (self.ui and self.ui.document) or self.document
  if doc and doc.getProps then
    local okp, props = pcall(doc.getProps, doc)
    if okp and props then code = props.language end
  end
  if not code then
    local ok, Translator = pcall(require, "ui/translator")
    if ok and Translator and Translator.getDocumentLanguage then
      local ok2, lang = pcall(Translator.getDocumentLanguage, Translator)
      if ok2 then code = lang end
    end
  end
  if not code then
    local props = self.ui and self.ui.doc_props
    code = props and props.language
  end
  if type(code) ~= "string" or code == "" then
    -- Language not known yet: stay active but do not cache, so a later call
    -- (or onReaderReady) can still decide once the metadata is available.
    return false
  end
  code = code:match("(.*)-") or code
  code = code:lower()
  self._excluded_book = EXCLUDED_SOURCE_LANGS[code] == true
  return self._excluded_book
end

--- Check that the selected translation engine is configured. Pure predicate:
--- the caller decides whether the message goes into the card or a toast.
--- @return boolean ok, string|nil kind (notify key), string|nil detail
function DeepTranslate:isConfigured()
  local is_google = self:_currentProvider() == "google"
  if CONFIG_LOAD_ERROR and type(CONFIG_LOAD_ERROR) == "string" then
    return false, is_google and "engine_unavailable" or "not_configured", CONFIG_LOAD_ERROR
  end
  if not self.CONFIGURATION or not self.querier or not self.querier.handler then
    local hint = is_google
        and tr("The built-in KOReader translator (ui/translator) could not be loaded.",
               "Не вдалося завантажити вбудований перекладач KOReader (ui/translator).")
        or  tr("Add the DeepSeek API key to settings/deeptranslate/deeptranslate.lua.",
               "Додайте API-ключ DeepSeek у settings/deeptranslate/deeptranslate.lua.")
    return false, is_google and "engine_unavailable" or "not_configured", hint
  end
  return true
end

--- Translate the currently selected text (menu action).
-- function DeepTranslate:onTranslateSelection()
  -- if not self.ui.document then
    -- UIManager:show(InfoMessage:new{ text = tr("This action is available only when reading a book.", "Ця дія доступна лише під час читання книги.") })
    -- return
  -- end
  -- local text = self.ui.highlight and self.ui.highlight.selected_text
      -- and self.ui.highlight.selected_text.text
  -- if not text or text == "" then
    -- UIManager:show(InfoMessage:new{ text = tr("Select some text first.", "Спочатку виділіть текст.") })
    -- return
  -- end
  -- self:onTranslateText(text)
-- end

--- Resolve the target language name: setting -> target_lang param -> UI language.
function DeepTranslate:_resolveTargetLanguage(target_lang)
  local language = self.settings:readSetting("target_language")
  if language and language ~= "" then return language end
  if target_lang and target_lang ~= "" then
    local name = Language:getLanguageName(target_lang)
    if name then return name end
    return target_lang
  end
  return self.ui_language
end

--- Compute the bounding box of a list of rects ({x,y,w,h}) manually — the
--- standard KOReader Geom has no boundingBox helper on every version.
local function boundingBoxOf(boxes)
  local x0, y0, x1, y1
  for i, b in ipairs(boxes) do
    logger.dbg("DeepTranslate: sbox", i, type(b), tostring(b), b and b.x, b and b.y, b and b.w, b and b.h)
    if not b or not b.x then return nil end
    x0 = x0 and math.min(x0, b.x) or b.x
    y0 = y0 and math.min(y0, b.y) or b.y
    x1 = x1 and math.max(x1, b.x + b.w) or (b.x + b.w)
    y1 = y1 and math.max(y1, b.y + b.h) or (b.y + b.h)
  end
  if not x0 then return nil end
  return Geom:new{ x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
end

--- Pick the line fragment the popup should be anchored to, for a selection that
--- spans several line fragments (e.g. a word hyphenated across a line break).
--- The union bounding box of such a selection is almost the full text width, so
--- its centre lands mid-page. Prefer the fragment under the finger (initial hold
--- point); fall back to the widest fragment. Returns nil for a single-box
--- selection (the caller then keeps the union box).
--- @param boxes table list of screen boxes ({x,y,w,h})
--- @return table|nil box
function DeepTranslate:_anchorBox(boxes)
  if not boxes or #boxes < 2 then return nil end
  local hp = self._last_hold_point
  if hp then
    for _, b in ipairs(boxes) do
      if b and b.x and hp.x >= b.x and hp.x <= b.x + b.w
          and hp.y >= b.y and hp.y <= b.y + b.h then
        return b
      end
    end
  end
  local best, best_w
  for _, b in ipairs(boxes) do
    if b and b.x and (not best_w or b.w > best_w) then
      best, best_w = b, b.w
    end
  end
  return best
end

--- Build the popup's anchor rect from the selection's line fragments.
---   * single word split across lines (no whitespace, e.g. "дума-ти") → the
---     fragment under the finger, used for BOTH axes (the card follows the part
---     the user touched);
---   * multi-word selection → the vertical extent of the WHOLE selection (so the
---     card never covers a line of it) while horizontally centred on the
---     fragment under the finger;
---   * single fragment → the union box as-is.
--- @param boxes table list of screen boxes ({x,y,w,h})
--- @param text string|nil the selected text
--- @return Geom
function DeepTranslate:_selectionAnchorRect(boxes, text)
  local union = boundingBoxOf(boxes)
  local frag = self:_anchorBox(boxes)
  if not frag then return union end
  if text and text:match("^%S+$") then
    return Geom:new{ x = frag.x, y = frag.y, w = frag.w, h = frag.h }
  end
  return Geom:new{ x = frag.x, y = union.y, w = frag.w, h = union.h }
end

--- Resolve the current selection's on-screen geometry synchronously, the same
--- way foot-cream does (document:getScreenBoxesFromPositions).
--- Returns a table (or nil → popup falls back to centre):
---   rect        = default popup anchor box (see _selectionAnchorRect)
---   fragments   = list of selected line fragments ({x,y,w,h})
---   focus       = fragment under the finger (or the widest), nil if a single box
---   single_word = true when the selection is one word without whitespace
--- @return table|nil
function DeepTranslate:_captureSelectionRect()
  local ui = self.ui
  local hl = ui and ui.highlight

  -- Live selection (e.g. highlight dialog) or the stash captured on hold
  -- (selected_text is cleared on hold-release, before translate is triggered).
  local sel = (hl and hl.selected_text) or self._last_sel

  if not sel then
    -- Last resort: the hold screen point.
    local p = self._last_hold_point
    if p then
      return { rect = Geom:new{ x = p.x, y = p.y, w = 1, h = 1 } }
    end
    logger.dbg("DeepTranslate: no selected_text")
    return nil
  end

  local function pack(boxes, text)
    return {
      rect        = self:_selectionAnchorRect(boxes, text),
      fragments   = boxes,
      focus       = self:_anchorBox(boxes),
      single_word = (text and text:match("^%S+$")) and true or false,
    }
  end

  -- Rolling (crengine): sboxes are already screen coordinates. A plain word
  -- selection (getWordFromPosition) yields a SINGLE sbox that merges the word's
  -- line fragments; for a hyphenated word ("дума-ти") that merged box is almost
  -- the full text width, so we re-expand the fragments from the positions and
  -- anchor to the one under the finger.
  if not ui.paging and sel.sboxes and #sel.sboxes > 0 then
    local boxes = sel.sboxes
    if #boxes < 2 and sel.pos0 and sel.pos1 and ui.document then
      local ok, expanded = pcall(ui.document.getScreenBoxesFromPositions,
          ui.document, sel.pos0, sel.pos1, true)
      if ok and expanded and #expanded >= 2 then
        boxes = expanded
        logger.dbg("DeepTranslate: expanded word fragments", #boxes)
      end
    end
    return pack(boxes, sel.text)
  end

  if not sel.pos0 or not sel.pos1 then
    logger.dbg("DeepTranslate: selected_text has no pos0/pos1")
    return nil
  end
  local doc = ui.document
  if not doc then return nil end

  -- Screen boxes from the positions (foot-cream's method).
  local ok, boxes = pcall(doc.getScreenBoxesFromPositions, doc, sel.pos0, sel.pos1, true)
  if ok and boxes and #boxes > 0 then
    return pack(boxes, sel.text)
  end
  logger.dbg("DeepTranslate: getScreenBoxesFromPositions failed", ok, boxes)

  -- PDF (paging): positions are page tables — resolve page boxes then transform.
  if ui.paging then
    local page = type(sel.pos0) == "table" and sel.pos0.page
    if page and ui.view then
      local ok2, pboxes = pcall(doc.getPageBoxesFromPositions, doc, page, sel.pos0, sel.pos1)
      if ok2 and pboxes and #pboxes > 0 then
        local screen_boxes = {}
        for _, b in ipairs(pboxes) do
          local sb = ui.view:pageToScreenTransform(page, b)
          if sb then screen_boxes[#screen_boxes + 1] = sb end
        end
        if #screen_boxes > 0 then
          return pack(screen_boxes, sel.text)
        end
      end
    end
  end

  return nil
end

--- Is context-aware translation enabled? (DeepSeek only.)
function DeepTranslate:isContextEnabled()
  return self.settings:readSetting("context_enabled", false) == true
end

--- Number of context words requested on each side of the selection.
function DeepTranslate:_contextWords()
  local n = tonumber(self.settings:readSetting("context_words", 5))
  if not n or n < 1 then n = 5 end
  return math.floor(n)
end

--- Words immediately before/after the current selection, via the document's
--- getSelectedWordContext (crengine; KOpt for PDF/DjVu when text boxes are
--- available). Returns nil when no context can be resolved (unsupported format,
--- missing positions, or the very start/end of the text).
--- NOTE: restore_selection is FALSE on purpose. The extraction calls clear the
--- crengine selection; restoring it (true) re-marks it for drawing, so it stayed
--- highlighted after the popup closed. We already captured the screen rect in
--- _captureSelectionRect, so the selection is no longer needed here.
--- @param text string the selected text (word argument expected by the API)
--- @param nb_words number how many words to take on each side
--- @return string|nil before, string|nil after
function DeepTranslate:_selectionContext(text, nb_words)
  local ui = self.ui
  local doc = ui and ui.document
  if not doc or not doc.getSelectedWordContext then return nil end
  local hl = ui.highlight
  local sel = (hl and hl.selected_text) or self._last_sel
  if not sel or not sel.pos0 or not sel.pos1 then return nil end
  local ok, prev, next = pcall(doc.getSelectedWordContext, doc, text, nb_words,
                               sel.pos0, sel.pos1, false)
  if ok then
    if prev == "" then prev = nil end
    if next == "" then next = nil end
    if prev or next then
      return prev, next
    end
  end
  return nil
end

--- Close the reader highlight dialog (context menu) so the popup does not show
--- through it.
function DeepTranslate:_closeHighlightDialog()
  local hl = self.ui and self.ui.highlight
  if hl and hl.highlight_dialog then
    UIManager:close(hl.highlight_dialog)
    hl.highlight_dialog = nil
  end
end

--- Split a plain translation string on '|' into the main translation and the
--- alternative variants. '|' is the DeepSeek separator (see prompts) and is
--- never shown: empty parts are dropped and each part is trimmed. The first
--- part is the main translation (used for the journal/Anki/insert).
--- @param text string
--- @return string main, table alternates
function DeepTranslate:_split_alternates(text)
  local parts = {}
  for part in (text .. "|"):gmatch("(.-)|") do
    part = part:gsub("^%s+", ""):gsub("%s+$", "")
    if part ~= "" then parts[#parts + 1] = part end
  end
  if #parts == 0 then return text, {} end
  local main = table.remove(parts, 1)
  return main, parts
end

--- Keep only the text wrapped in <<<...>>> (the context prompt asks the engine
--- to translate the whole fragment but mark the part corresponding to the
--- selection). Multiple marked spans are joined with a space; when no marker is
--- present the input is returned unchanged (graceful fallback).
--- @param text string|nil
--- @return string|nil
function DeepTranslate:_extractHighlighted(text)
  if type(text) ~= "string" then return text end
  local parts = {}
  for inner in text:gmatch("<<<(.-)>>>") do
    inner = inner:gsub("^%s+", ""):gsub("%s+$", "")
    if inner ~= "" then parts[#parts + 1] = inner end
  end
  if #parts == 0 then return text end
  return table.concat(parts, " ")
end

--- Does `text` contain at least one <<<...>>> pair with non-empty content?
--- Used to validate the context answer (the engine must mark the selection).
--- @param text string|nil
--- @return boolean
function DeepTranslate:_hasHighlightMarkers(text)
  if type(text) ~= "string" then return false end
  for inner in text:gmatch("<<<(.-)>>>") do
    if inner:match("%S") then return true end
  end
  return false
end

--- Build the text shown to the user: the main translation plus optional
--- alternative translations (Google result[6] or DeepSeek '|'-separated parts)
--- on a separate line. Display only.
--- @param main_text string
--- @param alternates table|nil
--- @param for_viewer boolean viewer renders Markdown, where a single newline
---   collapses to a space, so "lines" mode needs blank lines there.
function DeepTranslate:_composeDisplayText(main_text, alternates, for_viewer)
  if type(alternates) ~= "table" or #alternates == 0 then return main_text end
  local fmt = self.settings:readSetting("alternates_format", "inline")
  if fmt == "lines" then
    -- One alternative per line; the viewer renders Markdown, where a single
    -- newline collapses to a space, so use paragraph breaks there.
    local sep = for_viewer and "\n\n" or "\n"
    return main_text .. sep .. table.concat(alternates, sep)
  end
  -- Inline: main + all alternatives on one comma-separated line.
  return main_text .. ", " .. table.concat(alternates, ", ")
end

--- Normalize a translation string according to the user's formatting options:
--- first-letter case (mirror the source or force lowercase) and optional
--- trailing-punctuation stripping. Applied to the main translation and to each
--- alternate BEFORE they are shown/logged, so every consumer gets the same text.
--- @param text string|nil translation to normalize
--- @param source string|nil original highlighted text (case reference)
--- @return string|nil
function DeepTranslate:_formatTranslation(text, source)
  if type(text) ~= "string" or text == "" then return text end
  local mode = self.settings:readSetting("first_letter_mode", "match")
  if mode == "lower" then
    text = CaseMatch.lowerFirst(text)
  elseif mode == "lower_plus" then
    -- "Always lowercase+": like "lower", but leave the first letter alone when
    -- the translation looks like more than one sentence (a sentence mark
    -- followed by whitespace and an uppercase letter), so a multi-sentence
    -- selection keeps its original capitalization.
    if not CaseMatch.has_sentence_boundary(text) then
      text = CaseMatch.lowerFirst(text)
    end
  else
    text = CaseMatch.matchCase(source, text)
  end
  if self.settings:readSetting("strip_trailing_punctuation", false) then
    text = CaseMatch.strip_trailing_punct(text)
  end
  return text
end

--- Show a finished translation using the configured display mode.
--- @param source string original highlighted text
--- @param main_text string main translation (used by insert/copy)
--- @param display_text string what to render (main + optional alternates)
--- @param log_info table|nil what _logTranslation recorded for this pair
--- @param provider string engine that produced this result
--- @param popup table|nil existing popup to update in place (popup mode only);
---   when nil a new popup is created for the popup display mode.
function DeepTranslate:_showResult(source, main_text, display_text, log_info, provider, popup)
  if self.settings:readSetting("result_display", "viewer") == "popup" then
    if popup then
      popup.provider = provider
      popup._translation_logged = log_info
      popup:setText(display_text, source, main_text, provider)
    else
      local sel = self:_captureSelectionRect()
      UIManager:show(TranslationPopup:new{
        assistant           = self,
        text                = main_text,
        display_text        = display_text,
        source              = source,
        provider            = provider,
        rect                = sel and sel.rect or nil,
        selection           = sel,
        _translation_logged = log_info,
      })
    end
  else
    if popup then UIManager:close(popup) end
    UIManager:show(ChatGPTViewer:new{
      assistant = self,
      ui = self.ui,
      title = tr("Translation", "Переклад"),
      text = main_text,
      display_text = display_text,
      highlighted_text = source,
      disable_add_note = not self.ui.document,
    })
  end
end

--- Cheap offline pre-check: is a request worth attempting right now?
--- Uses only local checks (sysfs + a UDP route probe), never DNS, so it cannot
--- block the UI.
--- @return boolean ready, string|nil kind (notify key), string|nil state text
function DeepTranslate:_networkReady()
  local ok, NetworkMgr = pcall(require, "ui/network/manager")
  if not ok or not NetworkMgr then return true end
  local pok, ready, kind, state = pcall(function()
    local wifi_on = NetworkMgr:isWifiOn() and true or false
    local connected = wifi_on and NetworkMgr:isConnected() and true or false
    local route = connected and (NetworkMgr:hasDefaultRoute() ~= false)
    local text = T("%1: %2\n%3: %4\n%5: %6",
      tr("Wi-Fi radio", "Радіо Wi-Fi"), wifi_on and tr("on", "увімкнене") or tr("off", "вимкнене"),
      tr("Connected", "Підключено"), connected and tr("yes", "так") or tr("no", "ні"),
      tr("Default route", "Маршрут за замовчуванням"), route and tr("yes", "є") or tr("no", "немає"))
    if not wifi_on then return false, "wifi_off", text end
    if NetworkMgr.pending_connection then return false, "connecting", text end
    if not connected then return false, "wifi_disconnected", text end
    if NetworkMgr:hasDefaultRoute() == false then return false, "no_route", text end
    return true, nil, text
  end)
  if not pok then return true end
  return ready, kind, state
end

--- Translate arbitrary text (from one word to full sentences).
--- @param provider string|nil engine to use (default: the active one). Passing
---   the other engine powers the popup's "alternative translation" button.
--- @param overwrite table|nil which stores the alt toggle may overwrite
---   ({ journal = bool, anki = bool }); ignored for a fresh explicit request.
function DeepTranslate:onTranslateText(text, target_lang, provider, overwrite)
  if not text or text == "" then return end
  -- A book already in the reader's native languages must not be translated by
  -- the plugin: no DeepSeek/Google popup, no Anki/journal, no in-book insertion.
  if self:_isExcludedSourceBook() then return end
  -- An explicit request (no provider argument) is a new translation: drop the
  -- alt-toggle cache so the next session starts fresh. The alt button passes a
  -- provider, which must keep the cache intact.
  if provider == nil then
    self._result_cache = nil
    overwrite = nil
  end
  provider = provider or self:_currentProvider()

  -- Close the context menu (if any) and remember where the selection was: every
  -- early error is then shown in the popup card at the same place, not in a
  -- separate modal window.
  self:_closeHighlightDialog()
  local sel = self:_captureSelectionRect()
  local rect = sel and sel.rect
  if rect then
    logger.dbg("DeepTranslate: selection rect", rect.x, rect.y, rect.w, rect.h,
      "fragments", sel.fragments and #sel.fragments or 0,
      "single_word", sel.single_word)
  else
    logger.dbg("DeepTranslate: selection rect = nil (center fallback)")
  end

  -- Resolve the querier for the requested engine (the active one, or the other
  -- engine when the "alternative translation" button was pressed).
  local querier
  if provider == self:_currentProvider() then
    local configured, cfg_kind, cfg_detail = self:isConfigured()
    if not configured then
      -- A pending range highlight must not outlive the aborted translation.
      self:_clearSelectionVisual()
      Notify.show(cfg_kind or "not_configured", {
        assistant = self, rect = rect, source = text, detail = cfg_detail,
      })
      return
    end
    querier = self.querier
  else
    querier = self:_querierFor(provider)
    if not querier or not querier.handler then
      self:_clearSelectionVisual()
      self:_showAltNotConfigured(provider, { assistant = self, rect = rect, source = text })
      return
    end
  end

  -- Guard against accidentally translating a huge chunk (e.g. a whole chapter).
  if #text > 10000 then
    self:_clearSelectionVisual()
    Notify.show("text_too_long", { assistant = self, rect = rect, source = text })
    return
  end

  -- Offline pre-check: with no usable network the old code handed control to
  -- NetworkMgr, which could silently swallow the tap (or drop the DHCP lease
  -- when "connected" without internet). Say so in the card instead.
  local ready, net_kind, net_state = self:_networkReady()
  if not ready then
    self:_clearSelectionVisual()
    if net_kind == "connecting" then
      Notify.show("connecting")
    else
      Notify.show(net_kind or "wifi_disconnected", {
        assistant = self, rect = rect, source = text, detail = net_state,
      })
    end
    return
  end

  -- Context-aware translation (DeepSeek only): capture the surrounding words
  -- NOW, while the selection positions are still valid. They are passed to the
  -- engine so it can disambiguate the selection, but only the selection itself
  -- is translated.
  local ctx_before, ctx_after
  if provider == "deepseek" and self:isContextEnabled() then
    ctx_before, ctx_after = self:_selectionContext(text, self:_contextWords())
    logger.dbg("DeepTranslate: context", ctx_before, ctx_after)
  end

  -- Two-tap range selection: drop the drawn range highlight now, so it vanishes
  -- at the same moment the translation popup appears (as for a single word).
  self:_clearSelectionVisual()

  ASUtils.runWhenOnlineFast(function ()
    Trapper:wrap(function ()
      local language = self:_resolveTargetLanguage(target_lang)
      -- Whether alternatives are requested/shown at all. When off, the prompt
      -- must NOT ask the engine for an alternative (nothing to trim later).
      local show_alternates = self.settings:readSetting("show_alternates", true)
      local user_content
      if ctx_before or ctx_after then
        local tmpl = show_alternates
            and Prompts.translate_user_prompt_context
            or  Prompts.translate_user_prompt_context_simple
        user_content = tmpl:gsub("{([%w_]+)}", {
          language = language,
          highlight = text,
          before = ctx_before or "",
          after = ctx_after or "",
        })
      else
        local tmpl = show_alternates
            and Prompts.translate_user_prompt
            or  Prompts.translate_user_prompt_simple
        user_content = tmpl:gsub("{([%w_]+)}", {
          language = language,
          highlight = text,
        })
      end
      local message_history = {
        { role = "system", content = Prompts.system_prompt },
        { role = "user", content = user_content },
      }

      -- With the context prompt the MAIN translation must carry the <<<...>>>
      -- markers; without them the whole translated fragment would be stored as
      -- the selection's translation. Validate the main part only (the
      -- alternative could carry markers while the main part is missing them).
      local function splitAnswer(ans)
        if type(ans) == "table" then
          return ans.main, ans.alternates
        end
        return self:_split_alternates(ans)
      end

      local context_needs_markers = (ctx_before or ctx_after) and true or false
      local function contextMissingMarkers(ans)
        if not context_needs_markers then return false end
        local main = splitAnswer(ans)
        return not self:_hasHighlightMarkers(main)
      end

      -- Up to MAX_ATTEMPTS automatic attempts. While the engine fails to mark
      -- the selection we retry with an explicit reminder; the progress popup
      -- shows the running attempt and stays cancellable (tap).
      local MAX_ATTEMPTS = 3
      -- The attempt counter is only meaningful for the context path (marker
      -- retries); plain translations and the first attempt show no counter.
      local function progressText(n)
        if not context_needs_markers or n <= 1 then
          return tr("Translating ...", "Перекладається ...")
        end
        return T(tr("Translating ... (attempt %1/%2)", "Перекладається ... (спроба %1/%2)"),
                 n, MAX_ATTEMPTS)
      end

      -- Show the floating popup over the selection while we wait for the
      -- answer (tap cancels the request). Its text is swapped seamlessly below.
      local popup = TranslationPopup:new{
        assistant   = self,
        text        = progressText(1),
        source      = text,
        rect        = rect,
        selection   = sel,
        in_progress = true,
      }
      UIManager:show(popup)

      local attempt = 0
      local answer, qerr, qcode, qdetail
      while attempt < MAX_ATTEMPTS do
        attempt = attempt + 1
        if attempt > 1 then
          -- The previous answer was missing markers: remember it, remind the
          -- engine and reflect the new attempt in the popup.
          message_history[#message_history + 1] = { role = "assistant", content = answer }
          message_history[#message_history + 1] = {
            role = "user",
            content = "ПОМИЛКА: у попередній відповіді відсутні потрійні кутові дужки <<<...>>> навколо перекладу виділеного фрагмента. Повтори переклад і ОБОВ'ЯЗКОВО познач переклад виділеного як <<<...>>>.",
          }
          popup:setProgressText(progressText(attempt))
        end

        answer, qerr, qcode, qdetail = querier:query(message_history, nil, popup, {
          text = text,
          target_lang = target_lang,
        })
        if qerr then
          -- Keep the card on screen and show the short error text in it.
          querier:showError(qerr, qcode, qdetail, { popup = popup })
          return
        end
        if not answer then
          -- Cancelled by the user (popup dismissed) — nothing to show.
          UIManager:close(popup)
          return
        end
        if not contextMissingMarkers(answer) then
          break
        end
        logger.warn("DeepTranslate: context answer without <<<...>>> markers (attempt "
            .. attempt .. "/" .. MAX_ATTEMPTS .. ")")
      end

      -- Still no markers after every attempt: show the error IN the popup
      -- (tap closes it) instead of storing the untrimmed fragment.
      if contextMissingMarkers(answer) then
        logger.warn("DeepTranslate: context answer still without markers after "
            .. MAX_ATTEMPTS .. " attempts; aborting")
        Notify.show("bad_response", { popup = popup })
        return
      end

      -- The Google handler returns { main, alternates }; the DeepSeek handler
      -- returns a plain string whose parts after '|' are the alternatives. Only
      -- `main` is normalized/stored/inserted; `alternates` are display-only.
      local main_text, alt_list = splitAnswer(answer)
      if type(main_text) ~= "string" or main_text == "" then
        querier:showError(tr("No response received.", "Відповідь не отримано."),
          "BAD_RESPONSE", nil, { popup = popup })
        return
      end

      -- When the context prompt was used, the engine translates the whole
      -- fragment and wraps the translation of the selection in <<<...>>>. Keep
      -- only the marked part (the selection's own translation) for both the
      -- main result and every alternate; no marker => text left untouched.
      if ctx_before or ctx_after then
        main_text = self:_extractHighlighted(main_text)
        if type(alt_list) == "table" then
          for i = 1, #alt_list do
            alt_list[i] = self:_extractHighlighted(alt_list[i])
          end
        end
      end

      -- Mirror the source's first-letter capitalization (or force lowercase)
      -- and optionally strip trailing punctuation on the main translation AND
      -- every alternate BEFORE they are shown and stored (journal, Anki DB and
      -- book inserts all consume this normalized value downstream).
      main_text = self:_formatTranslation(main_text, text)
      if type(alt_list) == "table" then
        for i = 1, #alt_list do
          alt_list[i] = self:_formatTranslation(alt_list[i], text)
        end
      end

      -- The Anki vocabulary is always fed; the per-book journal is written only
      -- when book editing is enabled (and passes the Cyrillic rule). The return
      -- value tells the erase action exactly which store THIS translation created.
      local log_info = self:_logTranslation(text, main_text, overwrite)

      local result_display = self.settings:readSetting("result_display", "viewer")
      -- Alternative translations (Google or DeepSeek '|'-separated) are shown
      -- only when enabled; the '|' separator itself is never displayed.
      local display_text = main_text
      if show_alternates and type(alt_list) == "table" and #alt_list > 0 then
        display_text = self:_composeDisplayText(main_text, alt_list, result_display == "viewer")
      end

      -- Cache this engine's result so the alt button can switch back to it
      -- without a new request (until the next translation).
      self:_cacheResult(text, provider, {
        main = main_text,
        display = display_text,
        log_info = log_info,
      })

      self:_showResult(text, main_text, display_text, log_info, provider, popup)
    end)
  end)
end

-- ── per-book translation log ─────────────────────────────────────────────────
-- Journal of performed translations, keyed by the current book (md5 of path).
-- Semantics: first-wins per source — the first obtained translation of a given
-- word/sentence is kept and repeats are ignored (they would only differ from
-- what the user saw first). Nothing crosses from one book into another.

--- Append (or ignore) a (source → translation) pair in the current book's log.
--- The permanent Anki vocabulary is ALWAYS fed (book-independent, never cleared).
--- The per-book journal (needed to insert into the book) is written only when
--- in-book editing is enabled and the Cyrillic-only rule allows it.
--- @param overwrite table|nil which stores may be overwritten instead of ignored
---   ({ journal = bool, anki = bool }). Passed by the alt-engine toggle while the
---   popup is open: a pair first stored by THIS session is rewritten, while a
---   pair that already existed before keeps the usual first-wins behaviour.
--- @return table|nil nil when nothing was stored; otherwise a table telling the
---   caller exactly what THIS call recorded: { journal = bool, anki = bool }.
function DeepTranslate:_logTranslation(source, translation, overwrite)
  local stored = { journal = false, anki = false }

  -- Feed the permanent vocabulary first (book-independent, unconditional).
  stored.anki = self:_ankiAdd(source, translation, overwrite and overwrite.anki)

  -- No per-book journal unless book editing is enabled.
  if not self:isBookEditingEnabled() then return stored end

  -- Persist only Cyrillic translations (configurable, no UI).
  if self.settings:readSetting("only_save_cyrillic", true)
      and not CaseMatch.contains_cyrillic(translation) then
    return stored
  end

  local key = self:_bookKey()
  if key then
    local list = self:_getBookJournal()
    for _, e in ipairs(list) do
      if e.source == source then
        -- Repeat of an already logged source: first translation wins, unless
        -- THIS session created the pair and the alt toggle asks to overwrite.
        if overwrite and overwrite.journal then
          e.translation = translation
          stored.journal = true
        end
        return stored
      end
    end
    list[#list + 1] = { source = source, translation = translation }
    stored.journal = true
    if #list > MAX_LOG_ENTRIES then
      table.remove(list, 1)
    end
  end
  return stored
end

--- Flush state to disk when KOReader flushes settings: the current book's
--- journal, plus a full rewrite of the Anki file if an earlier append failed.
function DeepTranslate:onFlushSettings()
  self:_saveBookJournal()
  self:_ankiReconcile()
end

--- Run the in-place rewrite in a dismissable subprocess, then reload the book.
--- `reps` = array of { from = source, to = translated/gloss }.
--- `on_success` is called right before the book is reloaded (the analysis
--- window uses it to close itself). Error messages are always shown.
function DeepTranslate:_doApplyInserts(file, reps, on_success)
  local editor = self:editModuleFor(file)
  if not editor then
    self:_showUnsupportedInsertFormat()
    return
  end
  local append_mode = self.settings:readSetting("insert_mode", "replace") == "gloss"
  local record = editRecordPath(file)
  Trapper:wrap(function()
      local completed, result = Trapper:dismissableRunInSubprocess(function()
        return editor.apply(file, record, reps, { append = append_mode })
      end, tr("Inserting into book ...", "Вставка в книгу ..."), true)
    if not completed then
      Notify.show("insert_interrupted")
      return
    end
    result = result or ""
    if result == "OK:0" then
      Notify.show("phrases_not_found")
    elseif result:match("^OK:") then
      if on_success then on_success() end
      self.ui:reloadDocument(nil, true)
    else
      Notify.show("insert_failed", { detail = result })
    end
  end)
end

--- Insert a single translation into the book (no confirmation).
--- `on_success` (optional) runs once the insertion succeeded — the analysis
--- window uses it to close itself. Errors are reported as before.
function DeepTranslate:onInsertTranslation(source, translation, on_success)
  if not source or source == "" or not translation or translation == "" then return end
  if not self.ui or not self.ui.document then return end
  if not self:isBookEditingEnabled() then
    self:_showBookEditingDisabled()
    return
  end

  local file = self.ui.document.file
  if not self:editModuleFor(file) then
    self:_showUnsupportedInsertFormat()
    return
  end

  local mode = self.settings:readSetting("insert_mode", "replace")
  local to = (mode == "gloss") and (source .. " (" .. translation .. ")") or translation
  self:_doApplyInserts(file, { { from = source, to = to } }, on_success)
end

--- Insert ALL of the CURRENT book's logged pairs at once, then clear that log.
function DeepTranslate:onInsertAllTranslations()
  if not self.ui or not self.ui.document then return end
  if not self:isBookEditingEnabled() then
    self:_showBookEditingDisabled()
    return
  end
  local file = self.ui.document.file
  if not self:editModuleFor(file) then
    self:_showUnsupportedInsertFormat()
    return
  end

  local log = self:_getBookJournal()
  local mode = self.settings:readSetting("insert_mode", "replace")
  local reps = {}
  for _, e in ipairs(log) do
    if e and e.source and e.translation and e.source ~= "" then
      local to = (mode == "gloss") and (e.source .. " (" .. e.translation .. ")") or e.translation
      reps[#reps + 1] = { from = e.source, to = to }
    end
  end
  if #reps == 0 then
    Notify.show("nothing_to_insert")
    return
  end

  -- Only on a real success is this book's journal dropped (never the Anki DB).
  self:_doApplyInserts(file, reps, function()
    self:_clearCurrentBookJournal()
    UIManager:scheduleIn(0.5, function()
      UIManager:show(InfoMessage:new{
        text = tr("Translations inserted. This book's log cleared.", "Переклади вставлено. Журнал цієї книги очищено."),
        timeout = 4,
      })
    end)
  end)
end

--- Clear the CURRENT book's translation journal (the Anki vocabulary is never touched).
function DeepTranslate:onClearTranslationLog()
  self:_clearCurrentBookJournal()
  UIManager:show(InfoMessage:new{ text = tr("This book's translation log cleared.", "Журнал перекладів цієї книги очищено."), timeout = 3 })
end

--- Erase exactly what the CURRENT translation stored — and nothing else.
--- `log_info` is what `_logTranslation` returned when this pair was logged:
---   { journal = bool, anki = bool }  or nil when nothing was recorded
---   (duplicate / already present / no logging at all). A nil/empty log_info
---   means "do nothing" — earlier records for the same source are left untouched.
--- Silent by design: no messages are shown.
function DeepTranslate:onEraseTranslation(source, log_info)
  if not source or source == "" then return end
  if not log_info then return end
  if not log_info.journal and not log_info.anki then return end

  if log_info.journal and self.ui and self.ui.document then
    local list = self:_getBookJournal()
    for i = #list, 1, -1 do
      if list[i].source == source then
        table.remove(list, i)
      end
    end
    self:_saveBookJournal()
  end

  if log_info.anki then
    local ok, anki = pcall(function() return self:_ankiEnsure() end)
    if ok and anki then
      -- Anki stores the normalized word as the key (see _ankiAdd).
      local key = self:_ankiSource(source) or source
      local ok2, res = pcall(function() return anki:remove(key) end)
      if ok2 and res then
        local ok3 = pcall(function() return anki:writeFull(self:_ankiFilePath()) end)
        if not ok3 then self._anki_dirty = true end
      end
    end
  end
end

--- Remove a (source → translation) pair from the permanent Anki vocabulary.
--- Unlike onEraseTranslation this ignores what THIS session recorded and drops
--- the pair unconditionally (used by the "Delete" button in the analysis
--- window). The per-book journal is left untouched. The key is tried as given
--- first (the history submenu passes the already-stored key, which may be an old
--- non-normalized record), then in its normalized form (the analysis window
--- passes the raw selected text).
--- `silent` = true suppresses the SUCCESS notice only (the analysis window
--- closes instead); the "not found" notice is still shown.
--- @param source string original highlighted text or the stored Anki key
--- @param silent boolean|nil suppress the success message
--- @return boolean removed true when the pair was present and got dropped
function DeepTranslate:onDeleteAnkiEntry(source, silent)
  if not source or source == "" then return false end
  local ok, anki = pcall(function() return self:_ankiEnsure() end)
  if not ok or not anki then return false end
  local removed = false
  pcall(function() removed = anki:remove(source) end)
  if not removed then
    local key = self:_ankiSource(source) or source
    if key ~= source then
      pcall(function() removed = anki:remove(key) end)
    end
  end
  if removed then
    local okw = pcall(function() return anki:writeFull(self:_ankiFilePath()) end)
    if not okw then self._anki_dirty = true end
  end
  if not removed or not silent then
    if removed then
      UIManager:show(InfoMessage:new{
        text = tr("Entry removed from Anki.", "Запис видалено з Anki."),
        timeout = 3,
      })
    else
      Notify.show("anki_not_found")
    end
  end
  return removed
end

--- Restore the original book (undo all inserted translations).
function DeepTranslate:onRevertTranslations()
  if not self.ui or not self.ui.document then return end
  local file = self.ui.document.file
  local editor = self:editModuleFor(file)
  if not editor then
    self:_showUnsupportedInsertFormat()
    return
  end
  local record = editRecordPath(file)

  if not editor.is_converted(file, record) then
    Notify.show("nothing_inserted")
    return
  end

  UIManager:show(ConfirmBox:new{
    text = ASUtils.bold_format(tr("Revert all inserted translations and restore the original book?",
      "Скасувати всі вставлені переклади та відновити оригінал книги?")),
    ok_text = tr("Revert", "Скасувати"),
    ok_callback = function()
      Trapper:wrap(function()
        local completed, result = Trapper:dismissableRunInSubprocess(function()
          return editor.revert(file, record)
        end, tr("Reverting ...", "Скасування ..."), true)
        if not completed then
          Notify.show("revert_interrupted")
          return
        end
        result = result or ""
        if result == "OK" then
          self.ui:reloadDocument(nil, true)
          UIManager:scheduleIn(0.5, function()
            UIManager:show(InfoMessage:new{ text = tr("Original book restored.", "Оригінал книги відновлено."), timeout = 3 })
          end)
        else
          Notify.show("revert_failed", { detail = result })
        end
      end)
    end,
    cancel_text = tr("Cancel", "Скасувати"),
  })
end

--- Apply KOReader's default selection action, writing the setting only when it
--- actually changes. value == nil removes the key (falls back to "ask").
function DeepTranslate:_applySelectionAction(value)
  local cur = G_reader_settings:readSetting("default_highlight_action")
  if cur ~= value then
    if value == nil then
      G_reader_settings:delSetting("default_highlight_action")
    else
      G_reader_settings:saveSetting("default_highlight_action", value)
    end
    G_reader_settings:flush()
  end
  local hl = self.ui and self.ui.highlight
  if hl and hl.view and hl.view.highlight then
    hl.view.highlight.disabled = (value == "nothing")
  end
end

--- Master switch: remember the previous selection action once, force
--- "Translate" while enabled, and restore it when disabled (even if the user
--- changed the action manually in the meantime).
function DeepTranslate:_setAITranslation(enabled)
  self.settings:saveSetting("translate_override", enabled)
  if enabled then
    if self.settings:readSetting("translate_override_prev_action") == nil then
      local prev = G_reader_settings:readSetting("default_highlight_action")
      -- `false` is a sentinel meaning "was unset" (i.e. defaulted to "ask").
      self.settings:saveSetting("translate_override_prev_action", prev == nil and false or prev)
    end
    -- On a native-language book keep KOReader's own action: forcing "Translate"
    -- would trigger the stock translator that the plugin just restored.
    if not self:_isExcludedSourceBook() then
      self:_applySelectionAction("translate")
    end
  else
    local prev = self.settings:readSetting("translate_override_prev_action")
    if prev ~= nil then
      self:_applySelectionAction(prev == false and nil or prev)
      self.settings:delSetting("translate_override_prev_action")
    end
  end
  self.settings:flush()
  self:syncTranslateOverride()
end

--- Startup enforcement (no toggle/flush): when AI translation is enabled, keep
--- the selection action at "Translate", capturing the previous value once.
function DeepTranslate:_syncSelectionAction()
  if not self.settings:readSetting("translate_override", true) then return end
  -- Native-language books behave like plain KOReader: restore the action the
  -- plugin replaced (if any), but keep the remembered value so an English book
  -- re-applies "translate" later.
  if self:_isExcludedSourceBook() then
    local prev = self.settings:readSetting("translate_override_prev_action")
    if prev ~= nil then
      self:_applySelectionAction(prev == false and nil or prev)
    end
    return
  end
  if self.settings:readSetting("translate_override_prev_action") == nil then
    local prev = G_reader_settings:readSetting("default_highlight_action")
    self.settings:saveSetting("translate_override_prev_action", prev == nil and false or prev)
    self.settings:flush()
  end
  self:_applySelectionAction("translate")
end

--- Override the built-in Translator.showTranslation with DeepSeek translation.
function DeepTranslate:syncTranslateOverride()
  local ok, Translator = pcall(require, "ui/translator")
  if not ok or not Translator then
    logger.warn("DeepTranslate: ui/translator not available, skip override", Translator)
    return
  end
  local should_override = self.settings:readSetting("translate_override", true)
      and not self:_isExcludedSourceBook()

  if should_override then
    if not Translator._original_showTranslation then
      Translator._original_showTranslation = Translator.showTranslation
    end

    Translator.showTranslation = function(ts_self, text, detailed_view, source_lang, target_lang, ui_highlight, index)
      -- Call directly (not wrapped) so the selection is captured synchronously;
      -- onTranslateText handles runWhenOnlineFast + Trapper itself.
      self:onTranslateText(text, target_lang)
    end
    logger.dbg("DeepTranslate: translate method overridden")
  else
    if Translator._original_showTranslation then
      Translator.showTranslation = Translator._original_showTranslation
      Translator._original_showTranslation = nil
      logger.dbg("DeepTranslate: translate method restored")
    end
  end
end

return DeepTranslate
