-- Appends estimated reading time to TOC entries:
--   "Chapter (41) ... 8"  ->  "Chapter (41 | 00:44) ... 8"
-- Falls back to original if Statistics plugin has no data yet.
-- Adds a toggle "Show chapter time" right next to "Show chapter length"
-- in the main reader menu (Settings -> ToC settings).
-- Version 1.6.0
--   - Non-cumulative mode now behaves like cumulative mode for the
--     things that don't depend on accumulation:
--       * Already-read leaf/parent chapters now also get the "✓"
--         checkmark in non-cumulative mode (previously only cumulative
--         mode ever showed it).
--       * The CURRENT chapter's time now reflects the live remaining
--         time from the current page in non-cumulative mode too
--         (previously it always showed the chapter's full/original
--         length, recomputed from the chapter's start page, so it
--         never visibly counted down while reading).
--       * The auto-refresh hook (onPageUpdate/onPosUpdate) now also
--         fires in non-cumulative mode, not just cumulative, so the
--         above updates live as you turn pages, not only when the ToC
--         is reopened.
--     Chapters other than the current one still show their own
--     individual (non-cumulative) time in non-cumulative mode, exactly
--     as before — only the current chapter and past chapters changed.
-- Version 1.5.0
--   - The current chapter's time now shows the REMAINING time from the
--     current page (like the footer's "time left to finish chapter"),
--     not the full chapter length from its start.
--   - Times are recomputed on EVERY ToC open (wrapped onShowToc), so the
--     current chapter's value reflects the latest page even when the
--     chapter did not change; only the menu text is rebuilt, collapse
--     state is preserved.
--   - Automatic per-chapter-change refresh: hooks BOTH onPosUpdate
--     (rolling/CRE documents: epub, fb2, mobi..., which send "PosUpdate"
--     with (pos, pageno)) and onPageUpdate (paged documents: pdf,
--     cbz..., which send "PageUpdate" with (pageno)).
--   - Both hooks are pcall-guarded so any unexpected error in this patch
--     can never break normal page turning or ToC/menu rendering; on
--     failure it silently falls back to recomputing only on full ToC
--     rebuilds.
--   - The hook only triggers a (cheap) recompute when the current LEAF
--     chapter actually changes, not on every single page turn.
--   - Removed the manual "Refresh reading time now" menu entry — it was
--     crashing the app.
--   - Reminder: this only does anything once KOReader's native
--     "Show chapter length" option is enabled.

local ReaderToc = require("apps/reader/modules/readertoc")
local reader_menu_order = require("ui/elements/reader_menu_order")
local logger = require("logger")
local _ = require("gettext")

-- --- simple manual i18n (en / hu / uk) ---
local function T(en, hu, uk)
    local lang = G_reader_settings:readSetting("language") or "en"
    if lang:match("^hu") then
        return hu
    elseif lang:match("^uk") then
        return uk or en
    end
    return en
end

-- default: on
if G_reader_settings:hasNot("toc_items_show_chapter_time") then
    G_reader_settings:saveSetting("toc_items_show_chapter_time", true)
end
if G_reader_settings:hasNot("toc_items_time_only") then
    G_reader_settings:saveSetting("toc_items_time_only", false)
end
if G_reader_settings:hasNot("toc_items_cumulative_time") then
    G_reader_settings:saveSetting("toc_items_cumulative_time", false)
end

local orig_completeTocWithChapterLengths = ReaderToc.completeTocWithChapterLengths
local orig_completeTocWithChapterLengthsFromPagemap = ReaderToc.completeTocWithChapterLengthsFromPagemap
local orig_onPageUpdate = ReaderToc.onPageUpdate
local orig_onPosUpdate = ReaderToc.onPosUpdate
local orig_onShowToc = ReaderToc.onShowToc

-- ---------------------------------------------------------------------
-- Structure cache: built once per real ToC rebuild (cheap, no document
-- or stats calls). Stores which entries are leaves and their ORIGINAL
-- numeric chapter_length, since applyTimeFormatting() below will
-- overwrite v.chapter_length with a formatted string and we need to be
-- able to recompute from the original numbers on every chapter change.
-- ---------------------------------------------------------------------
local function buildStructureCache(self)
    -- O(n) monotonic-stack computation of last_child (equivalent to the
    -- old O(n^2) nested-loop scan: last_child[i] is the index of the
    -- last entry in the maximal run of entries after i whose depth is
    -- strictly greater than depth[i]).
    local last_child = {}
    local n = #self.toc
    local stack = {}
    for i = 1, n do
        local d = self.toc[i].depth or 1
        while #stack > 0 and (self.toc[stack[#stack]].depth or 1) >= d do
            local idx = table.remove(stack)
            last_child[idx] = i - 1
        end
        stack[#stack + 1] = i
    end
    while #stack > 0 do
        local idx = table.remove(stack)
        last_child[idx] = n
    end

    local base_length = {}
    for i, v in ipairs(self.toc) do
        if v.chapter_length and v.chapter_length > 0 then
            base_length[i] = v.chapter_length
        end
    end

    self._toc_time_cache = {
        last_child = last_child,
        base_length = base_length,
    }
    self._toc_time_last_leaf_idx = nil
end

-- Cheap scan (uses only the cached leaf/page info, no stats/doc calls)
-- to find which leaf chapter the given page currently belongs to.
local function findCurrentLeafIndex(self, current_page)
    local cache = self._toc_time_cache
    if not cache or not current_page then return nil end
    local last_child = cache.last_child
    local base_length = cache.base_length

    for i = #self.toc, 1, -1 do
        if base_length[i] then
            local is_leaf = (last_child[i] == i)
            local v = self.toc[i]
            if is_leaf and v.page and type(v.page) == "number" and v.page <= current_page then
                return i
            end
        end
    end
    return nil
end

-- Recomputes the cumulative/non-cumulative page distribution and writes
-- the formatted time strings into self.toc[i].chapter_length, using ONLY
-- the cached numeric lengths (never re-reads v.chapter_length, which may
-- already hold a formatted string from a previous call).
local function applyTimeFormatting(self)
    if not G_reader_settings:isTrue("toc_items_show_chapter_time") then return end
    local stats = self.ui and self.ui.statistics
    local cache = self._toc_time_cache
    if not stats or not self.toc or not cache then return end

    local last_child = cache.last_child
    local base_length = cache.base_length
    local is_cumulative = G_reader_settings:isTrue("toc_items_cumulative_time")

    local current_page = self._toc_time_current_page
        or (self.ui and self.ui.view and self.ui.view.state and self.ui.view.state.page)

    -- The current leaf chapter (and its ancestor chain) is now computed
    -- in BOTH modes, not just cumulative: both need to know which
    -- chapters are fully in the past ("✓") and which single leaf is the
    -- one currently being read (live remaining time), even though only
    -- cumulative mode also sums up the pages of chapters still ahead.
    local current_leaf_idx = findCurrentLeafIndex(self, current_page)
    self._toc_time_last_leaf_idx = current_leaf_idx

    local ancestors = {}
    if current_leaf_idx then
        local cur_depth = self.toc[current_leaf_idx].depth or 1
        for i = current_leaf_idx - 1, 1, -1 do
            local d = self.toc[i].depth or 1
            if d < cur_depth then
                ancestors[i] = true
                cur_depth = d
            end
        end
    end

    local computed_pages = {}
    local running_pages = 0

    for i, v in ipairs(self.toc) do
        local length = base_length[i]
        if length then
            local is_leaf = (last_child[i] == i)

            if current_leaf_idx and i < current_leaf_idx and not ancestors[i] then
                computed_pages[i] = 0 -- fully read already, in either mode
            elseif current_leaf_idx and i == current_leaf_idx then
                -- chapter currently being read: always the LIVE remaining
                -- pages from current_page, in either mode
                running_pages = current_page and self:getChapterPagesLeft(current_page, true)
                if not running_pages then
                    running_pages = length
                end
                if running_pages < 0 then running_pages = 0 end
                computed_pages[i] = running_pages
            elseif is_cumulative then
                if is_leaf then
                    running_pages = running_pages + length
                    computed_pages[i] = running_pages
                else
                    computed_pages[i] = -1
                end
            else
                if is_leaf then
                    computed_pages[i] = v.page and self:getChapterPagesLeft(v.page, true)
                    if not computed_pages[i] or computed_pages[i] <= 0 then
                        computed_pages[i] = length
                    end
                else
                    computed_pages[i] = length
                end
            end
        end
    end

    for i, v in ipairs(self.toc) do
        local length = base_length[i]
        if length then
            local pages_for_time = computed_pages[i]

            if pages_for_time == -1 then
                local last = last_child[i]
                pages_for_time = computed_pages[last] or 0
            end

            local is_past = (pages_for_time == 0)

            if is_past then
                v.chapter_length = "✓"
            else
                local time_str = stats:getTimeForPages(pages_for_time)

                if time_str and type(time_str) == "string" then
                    local m = time_str:match("^00?:(%d+)$")
                    if m then
                        time_str = tostring(tonumber(m)) .. " " .. T("min", "perc", "хв")
                    end
                end

                local time_only = G_reader_settings:isTrue("toc_items_time_only")
                if time_str and time_str ~= "" then
                    if time_only then
                        v.chapter_length = time_str
                    else
                        v.chapter_length = tostring(length) .. " | " .. time_str
                    end
                elseif time_only then
                    v.chapter_length = nil
                else
                    -- no stats data yet: fall back to the plain numeric length
                    v.chapter_length = length
                end
            end
        end
    end
end

local function injectTime(self)
    buildStructureCache(self)
    applyTimeFormatting(self)
end

function ReaderToc:completeTocWithChapterLengths()
    orig_completeTocWithChapterLengths(self)
    injectTime(self)
end
function ReaderToc:completeTocWithChapterLengthsFromPagemap()
    orig_completeTocWithChapterLengthsFromPagemap(self)
    injectTime(self)
end

-- ---------------------------------------------------------------------
-- Automatic refresh on chapter change.
--
-- KOReader documents come in two flavours with two different events:
--   - Rolling/CRE documents (epub, fb2, mobi, txt, html, ...) fire
--     "PosUpdate" with args (pos, pageno) — from readerrolling.lua.
--   - Paged documents (pdf, djvu, cbz, ...) fire "PageUpdate" with
--     args (pageno) — from readerpaging.lua.
-- We hook both and funnel them into the same handler, which recomputes
-- cumulative time WITHOUT calling the expensive
-- orig_completeTocWithChapterLengths again — only when the current leaf
-- chapter actually changes, not on every single page turn.
--
-- Wrapped in pcall so a bug here can never break page turning or ToC
-- rendering; on error we just silently skip the live refresh and fall
-- back to recomputing on the next full ToC rebuild (or manual refresh).
-- ---------------------------------------------------------------------
local function handleChapterTick(self, pageno)
    self._toc_time_current_page = pageno

    if not (G_reader_settings:isTrue("toc_items_show_chapter_time")
        and self._toc_time_cache and self.toc) then
        return
    end

    local new_leaf = findCurrentLeafIndex(self, pageno)
    if new_leaf ~= self._toc_time_last_leaf_idx then
        applyTimeFormatting(self)
        self.toc_menu_items_built = false
    end
end

function ReaderToc:onPageUpdate(pageno)
    local ret
    if orig_onPageUpdate then
        ret = orig_onPageUpdate(self, pageno)
    end
    local ok, err = pcall(handleChapterTick, self, pageno)
    if not ok then
        logger.warn("toc-reading-time: onPageUpdate hook failed:", err)
    end
    return ret
end

function ReaderToc:onPosUpdate(pos, pageno)
    local ret
    if orig_onPosUpdate then
        ret = orig_onPosUpdate(self, pos, pageno)
    end
    local ok, err = pcall(handleChapterTick, self, pageno)
    if not ok then
        logger.warn("toc-reading-time: onPosUpdate hook failed:", err)
    end
    return ret
end

function ReaderToc:onShowToc()
    -- Recompute the current chapter's remaining time on every ToC open,
    -- so the value reflects the latest page even when the chapter did
    -- not change. We only refresh the page and force the menu text to be
    -- rebuilt (collapse state is preserved by onShowToc itself); the
    -- actual recompute happens inside completeTocWithChapterLengths via
    -- injectTime(). pcall-guarded like the other hooks.
    local ok, err = pcall(function()
        if self.pageno then
            self._toc_time_current_page = self.pageno
        end
        self.toc_menu_items_built = false
    end)
    if not ok then
        logger.warn("toc-reading-time: onShowToc hook failed:", err)
    end
    return orig_onShowToc(self)
end

-- --- register new menu item ---
local orig_addToMainMenu = ReaderToc.addToMainMenu
function ReaderToc:addToMainMenu(menu_items)
    orig_addToMainMenu(self, menu_items)

    menu_items.toc_items_show_chapter_time = {
        text = T("Show chapter time", "Mutassa a fejezet idejét", "Показувати час розділу"),
        keep_menu_open = true,
        help_text = T(
            "Shows the estimated reading time for each chapter in the table of contents, based on your reading statistics. Requires 'Show chapter length' to be enabled as well.",
            "Megjeleníti az egyes fejezetek becsült olvasási idejét a tartalomjegyzékben, az olvasási statisztikák alapján. Ehhez a 'Mutassa a fejezet hosszát' opciónak is bekapcsolva kell lennie.",
            "Показує розрахунковий час читання для кожного розділу в змісті на основі вашої статистики читання. Потребує увімкненої опції 'Показувати довжину розділу'."
        ),
        enabled_func = function()
            return not G_reader_settings:nilOrFalse("toc_items_show_chapter_length")
        end,
        checked_func = function()
            if G_reader_settings:nilOrFalse("toc_items_show_chapter_length") then
                return false
            end
            return G_reader_settings:isTrue("toc_items_show_chapter_time")
        end,
        callback = function()
            G_reader_settings:flipNilOrFalse("toc_items_show_chapter_time")
            self.toc_menu_items_built = false
        end,
    }

    menu_items.toc_items_time_only = {
        text = T("Show only time (hide pages)", "Csak az idő mutatása (oldalak elrejtése)", "Показувати лише час (сховати сторінки)"),
        keep_menu_open = true,
        help_text = T(
            "Hides the page count and shows only the reading time. 'Show chapter time' must be enabled.",
            "Elrejti az oldalszámot és csak az olvasási időt mutatja. A 'Mutassa a fejezet idejét' opciónak bekapcsolva kell lennie.",
            "Ховає кількість сторінок і показує лише час читання. Опція 'Показувати час розділу' має бути увімкнена."
        ),
        enabled_func = function()
            return G_reader_settings:isTrue("toc_items_show_chapter_time") and not G_reader_settings:nilOrFalse("toc_items_show_chapter_length")
        end,
        checked_func = function()
            return G_reader_settings:isTrue("toc_items_time_only")
        end,
        callback = function()
            G_reader_settings:flipNilOrFalse("toc_items_time_only")
            self.toc_menu_items_built = false
        end,
    }

    menu_items.toc_items_cumulative_time = {
        text = T("Cumulative time (from current)", "Kumulatív idő (jelenglegitől)", "Накопичувальний час (від поточної)"),
        keep_menu_open = true,
        help_text = T(
            "Shows cumulative reading time for subsequent chapters starting from your current reading position.",
            "Kumulatív olvasási időt mutat a következő fejezetekhez a jelenlegi olvasási pozíciótól kezdve.",
            "Показує накопичувальний час читання для наступних розділів, починаючи з вашої поточної позиції."
        ),
        enabled_func = function()
            return G_reader_settings:isTrue("toc_items_show_chapter_time")
        end,
        checked_func = function()
            return G_reader_settings:isTrue("toc_items_cumulative_time")
        end,
        callback = function()
            G_reader_settings:flipNilOrFalse("toc_items_cumulative_time")
            self.toc_menu_items_built = false
        end,
    }
end

-- --- patch the menu order so our item shows up right after "toc_items_show_chapter_length" ---
local navi_settings = reader_menu_order.navi_settings
if navi_settings then
    local time_present = false
    local time_only_present = false
    local cumulative_present = false
    for _, key in ipairs(navi_settings) do
        if key == "toc_items_show_chapter_time" then time_present = true end
        if key == "toc_items_time_only" then time_only_present = true end
        if key == "toc_items_cumulative_time" then cumulative_present = true end
    end
    if not time_present then
        for i, key in ipairs(navi_settings) do
            if key == "toc_items_show_chapter_length" then
                table.insert(navi_settings, i + 1, "toc_items_show_chapter_time")
                break
            end
        end
    end
    if not time_only_present then
        for i, key in ipairs(navi_settings) do
            if key == "toc_items_show_chapter_time" then
                table.insert(navi_settings, i + 1, "toc_items_time_only")
                break
            end
        end
    end
    if not cumulative_present then
        for i, key in ipairs(navi_settings) do
            if key == "toc_items_time_only" then
                table.insert(navi_settings, i + 1, "toc_items_cumulative_time")
                break
            end
        end
    end
end
