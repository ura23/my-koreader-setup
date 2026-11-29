-- main.lua
-- v1.3 - "List of scanned books" filters by the folder the menu was opened
--        from: inside a home subfolder only that folder and its subfolders are
--        listed, with names relative to it (relative to home at its root);
--        outside the home folder the full list is still shown.
-- v1.2 - localized all user-visible text (en/uk via tr/trn); dropped gettext _().
-- v1.1 - Скасування не блокує UI: неблокуючий collectSubprocess замість
--        синхронного drain пайпа; читання результату під pcall.
-- v1.0 - pagecounter.koplugin з механізмом Render із bookshelf.
--        Підрахунок сторінок тепер виконується headless-рендером у
--        форкованому процесі (ffiutil.runInSubProcess): документ
--        відкривається, розкладається як у читачі (pagecounter_layout) і
--        рендериться, після чого береться getPageCount(). Це ізолює краш
--        crengine на проблемній книзі від основного процесу KOReader.
--
--        Уся обв'язка pagecounter лишається: UI (меню, діалог прогресу зі
--        «Скасувати»), збереження в page_counts.json, md5+size-інкремент.
--        Видалено те, що було потрібне лише через ReaderUI у головному
--        процесі: бекапи history/statistics/page_counts, відновлення
--        lastfile, чистку statistics.sqlite3, очищення history/sidecar та
--        скидання BookList.book_info_cache.

local WidgetContainer = require("ui/widget/container/widgetcontainer")

local REFRESH_DELAY_SEC = 0.02
local POLL_DELAY_SEC = 0.2
local RESCAN_DELAY_SEC = 0.05
local COLLECT_DELAY_SEC = 0.5
local SAVE_AFTER_BOOKS = 50
local DocumentRegistry = require("document/documentregistry")
local DataStorage = require("datastorage")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local ConfirmBox = require("ui/widget/confirmbox")
local JSON = require("json")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local logger = require("logger")

-- ── Localization (en/uk) ────────────────────────────────────────────
-- Language is read from G_reader_settings:readSetting("language"); any
-- locale other than "uk*" falls back to English.
local function is_uk_language()
    local lang = G_reader_settings and G_reader_settings:readSetting("language")
    return type(lang) == "string" and lang:sub(1, 2) == "uk"
end

--- Pick the English or Ukrainian variant of a string.
local function tr(en, uk)
    if is_uk_language() then
        return uk or en
    end
    return en
end

--- Ukrainian-aware plural selection.
local function trn(n, en1, enN, uk1, ukFew, ukMany)
    if is_uk_language() then
        local n10 = n % 10
        local n100 = n % 100
        if n10 == 1 and n100 ~= 11 then
            return uk1
        elseif n10 >= 2 and n10 <= 4 and (n100 < 12 or n100 > 14) then
            return ukFew
        else
            return ukMany
        end
    end
    return (n == 1) and en1 or enN
end

--- Normalize a path for comparisons: resolve symlinks when possible (the
--- file chooser stores realpath) and drop trailing slashes, except for root.
local function normalize_path(path)
    if type(path) ~= "string" or path == "" then return path end
    local ok_ffi, ffiutil = pcall(require, "ffi/util")
    if ok_ffi and ffiutil and ffiutil.realpath then
        local ok_real, real = pcall(ffiutil.realpath, path)
        if ok_real and type(real) == "string" and real ~= "" then
            path = real
        end
    end
    if #path > 1 then
        path = path:gsub("/+$", "")
    end
    return path
end

--- Path relative to root ("" for root itself), or nil when outside it.
local function relative_to_root(path, root)
    if type(path) ~= "string" or type(root) ~= "string"
        or path == "" or root == "" then
        return nil
    end
    if path == root then return "" end
    local prefix = root:sub(-1) == "/" and root or root .. "/"
    if path:sub(1, #prefix) == prefix then
        return path:sub(#prefix + 1)
    end
    return nil
end

local PageCounter = WidgetContainer:extend{
    name = "pagecounter",
}

function PageCounter:init()
    if self.ui and self.ui.menu then
        self.ui.menu:registerToMainMenu(self)
    end
end

-- The status bar's reserve at the bottom of the page is only knowable from a
-- real reader (pagecounter_layout.footerHeight restores it). Record it when a
-- reader is up, so the headless render counts the same pages the reader will.
function PageCounter:onReaderReady()
    if self.ui and self.ui.view then
        pcall(function() require("pagecounter_layout").recordFooter(self.ui) end)
    end
end

function PageCounter:addToMainMenu(menu_items)
    if not self.ui.document then
        local ok_fo, fm_order = pcall(require, "ui/elements/filemanager_menu_order")
        if ok_fo and fm_order and fm_order.more_tools then
            local found = false
            for _, id in ipairs(fm_order.more_tools) do
                if id == "pagecounter" then found = true; break end
            end
            if not found then table.insert(fm_order.more_tools, "pagecounter") end
        end

        menu_items.pagecounter = {
            text = tr("Page counter", "Лічильник сторінок"),
            sub_item_table = {
                {
                    text = tr("Create/Update index", "Створити/Оновити індекс"),
                    callback = function()
                        self:confirmScan(false)
                    end,
                },
                {
                    text = tr("Rebuild index (SLOW)", "Перебудувати індекс (ДОВГО)"),
                    callback = function()
                        self:confirmScan(true)
                    end,
                },
                {
                    text = tr("List of scanned books", "Список відсканованих книг"),
                    callback = function()
                        self:showBooksList()
                    end,
                }
            }
        }
    end
end

function PageCounter:showBooksList()
    local json_path = DataStorage:getSettingsDir() .. "/page_counts.json"
    local loaded = nil

    if lfs.attributes(json_path, "mode") == "file" then
        local content = util.readFromFile(json_path, "r")
        if content then
            local success, data = pcall(JSON.decode, content)
            if success and data and data.books then
                loaded = data
            end
        end
    end

    if not loaded or not loaded.books or #loaded.books == 0 then
        UIManager:show(InfoMessage:new{
            text = tr("No scanned books.", "Немає відсканованих книг."),
            timeout = 3,
        })
        return
    end

    local filemanagerutil = require("apps/filemanager/filemanagerutil")

    -- Index paths are relative to library_root, so filter against it.
    local library_root = loaded.library_root
    if type(library_root) ~= "string" or library_root == "" then
        library_root = G_reader_settings:readSetting("home_dir") or filemanagerutil.getDefaultDir()
    end
    library_root = normalize_path(library_root)

    -- Only filter when the menu was opened inside the home folder. nil means
    -- "show everything": the home folder itself or a folder outside it.
    local scope = self.ui and self.ui.file_chooser and self.ui.file_chooser.path
    local scope_rel = scope and relative_to_root(normalize_path(scope), library_root)
    if scope_rel == "" then scope_rel = nil end

    local books = {}
    for _, book in ipairs(loaded.books) do
        local rel_path = book.relative_path or ""
        if not scope_rel or rel_path:sub(1, #scope_rel + 1) == scope_rel .. "/" then
            table.insert(books, book)
        end
    end

    if #books == 0 then
        UIManager:show(InfoMessage:new{
            text = tr("No scanned books in this folder.", "Немає відсканованих книг у цій папці."),
            timeout = 3,
        })
        return
    end

    table.sort(books, function(a, b)
        return (tonumber(a.pages) or 0) > (tonumber(b.pages) or 0)
    end)

    local menu_items = {}
    local list_menu  -- forward declaration

    for _, book in ipairs(books) do
        local rel_path = book.relative_path or ""
        -- Names are relative to the selected folder; at/outside the home
        -- folder this is the path relative to the index root.
        local display_path = scope_rel and rel_path:sub(#scope_rel + 2) or rel_path
        if display_path == "" then display_path = rel_path end

        local pages = tonumber(book.pages) or 0
        table.insert(menu_items, {
            text = display_path .. "  -  " .. pages .. trn(pages, " page", " pages", " сторінка", " сторінки", " сторінок"),
            callback = function()
                if list_menu then
                    UIManager:close(list_menu)
                end
                local full_path = library_root .. "/" .. rel_path
                if lfs.attributes(full_path, "mode") == "file" then
                    -- Schedule file opening to allow the UI to redraw and clear the menu first
                    UIManager:nextTick(function()
                        filemanagerutil.openFile(self.ui, full_path)
                    end)
                else
                    UIManager:show(InfoMessage:new{
                        text = tr("File not found:\n", "Файл не знайдено:\n") .. full_path,
                        timeout = 3,
                    })
                end
            end,
        })
    end

    local title
    if scope_rel then
        local _, folder_name = util.splitFilePathName(scope)
        if not folder_name or folder_name == "" then folder_name = scope_rel end
        title = tr("Books in folder: ", "Книги в папці: ") .. folder_name
    else
        title = tr("List of all books", "Список всіх книг")
    end

    local Menu = require("ui/widget/menu")
    list_menu = Menu:new{
        title = title,
        item_table = menu_items,
        is_popout = false,
        covers_fullscreen = true,
    }
    UIManager:show(list_menu)
end

function PageCounter:confirmScan(overwrite)
    local filemanagerutil = require("apps/filemanager/filemanagerutil")
    local home_dir = normalize_path(G_reader_settings:readSetting("home_dir") or filemanagerutil.getDefaultDir())
    local path = normalize_path(self.ui.file_chooser and self.ui.file_chooser.path or home_dir)

    if relative_to_root(path, home_dir) == nil then
        UIManager:show(InfoMessage:new{
            text = tr("Scanning is only possible inside the home folder:\n", "Сканування можливе лише всередині домашньої папки:\n") .. home_dir,
            timeout = 4,
        })
        return
    end

    local mode_text = overwrite and tr("This will rebuild the index from scratch.", "Це призведе до перестворення індексу.") or tr("Only new or changed books will be scanned.", "Будуть проскановані лише нові або змінені книги.")

    UIManager:show(ConfirmBox:new{
        text = tr("Start scanning pages in folder:\n", "Почати сканування сторінок у папці:\n") .. path .. "\n\n" .. mode_text,
        ok_text = tr("Start", "Почати"),
        ok_callback = function()
            -- Delay the scan slightly to allow UI to update
            UIManager:scheduleIn(0.1, function()
                self:startScan(path, overwrite)
            end)
        end,
    })
end

function PageCounter:startScan(scan_path, overwrite)
    self.json_path = DataStorage:getSettingsDir() .. "/page_counts.json"
    self.scan_path = scan_path
    self.overwrite = overwrite

    -- Always load existing data to preserve records outside the scanned subdirectory
    self.existing_books = {}      -- keyed by relative_path
    self.existing_by_hash = {}    -- keyed by md5_filesize (fallback for moved files)
    self.stored_library_root = nil

    if lfs.attributes(self.json_path, "mode") == "file" then
        local content = util.readFromFile(self.json_path, "r")
        if content then
            local success, loaded = pcall(JSON.decode, content)
            if success and loaded and loaded.books then
                self.stored_library_root = loaded.library_root
                for _, book in ipairs(loaded.books) do
                    self.existing_books[book.relative_path] = book
                    if book.md5 and book.file_size then
                        local hash_key = book.md5 .. "_" .. book.file_size
                        self.existing_by_hash[hash_key] = book
                    end
                end
            end
        end
    end

    -- Determine library_root: ALWAYS use home_dir
    local filemanagerutil = require("apps/filemanager/filemanagerutil")
    self.library_root = G_reader_settings:readSetting("home_dir") or filemanagerutil.getDefaultDir()

    -- If the stored library root was different, the old relative paths are invalid for the new root.
    -- We must clear the existing index to avoid path mismatches.
    if self.stored_library_root and self.stored_library_root ~= self.library_root then
        self.existing_books = {}
        self.existing_by_hash = {}
    end

    -- Determine scan_prefix: relative path prefix for the scanned subdirectory
    -- nil means scanning the entire library root
    if scan_path == self.library_root then
        self.scan_prefix = nil
    else
        self.scan_prefix = string.sub(scan_path, string.len(self.library_root) + 2)
    end

    -- Separate existing records: "inside scanned area" vs "outside" (preserved as-is)
    self.preserved_books = {}     -- records outside scan_path, kept unchanged
    self.moved_old_paths = {}     -- old paths of files detected as moved (to remove from preserved)

    for rel_path, book in pairs(self.existing_books) do
        if not self:isInsideScanArea(rel_path) then
            table.insert(self.preserved_books, book)
        end
    end

    self.queue = {}
    self.queue_index = 1
    self.result_books = {}
    self.processed_count = 0
    self.skipped_count = 0
    self.errors_count = 0
    self.since_last_save = 0
    self.pending = nil

    local function enqueueDir(dir)
        if lfs.attributes(dir, "mode") ~= "directory" then return end
        for file in lfs.dir(dir) do
            if file ~= "." and file ~= ".." then
                local full_path = dir .. "/" .. file
                local mode = lfs.attributes(full_path, "mode")
                if mode == "directory" then
                    enqueueDir(full_path)
                elseif mode == "file" then
                    if DocumentRegistry:hasProvider(full_path) then
                        table.insert(self.queue, full_path)
                    end
                end
            end
        end
    end


    enqueueDir(scan_path)

    self.queued_rel_paths = {}
    for _, full_path in ipairs(self.queue) do
        local rel_path = string.sub(full_path, string.len(self.library_root) + 2)
        self.queued_rel_paths[rel_path] = true
    end


    local TextWidget = require("ui/widget/textwidget")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")
    local Button = require("ui/widget/button")
    local Font = require("ui/font")
    local Blitbuffer = require("ffi/blitbuffer")
    local Screen = require("device").screen

    self.total_to_scan = #self.queue
    self.scan_cancelled = false
    -- Number of digits in total_to_scan. The current-count is zero-padded to
    -- this width everywhere below so the label text (and thus its rendered
    -- width) never changes as the counter crosses 1/10/100/1000 — that's what
    -- keeps it centered instead of drifting as digits get added.
    self.total_digits = string.format("%d", self.total_to_scan):len()

    -- Cache the localized label: updateProgressText() runs once per book, so
    -- avoid re-reading the language setting on every progress refresh.
    self.indexing_label = tr("Indexing", "Індексація")
    local max_text = string.format(self.indexing_label .. " %0" .. self.total_digits .. "d/%d", self.total_to_scan, self.total_to_scan)
    local dummy_text = TextWidget:new{
        text = max_text,
        face = Font:getFace("ffont"),
        bold = true,
    }
    local max_text_width = dummy_text:getSize().w

    self.progress_text = TextWidget:new{
        text = string.format(self.indexing_label .. " %0" .. self.total_digits .. "d/%d", 0, self.total_to_scan),
        face = Font:getFace("ffont"),
        bold = true,
    }

    local cancel_button = Button:new{
        text = tr("Cancel", "Скасувати"),
        callback = function()
            self.scan_cancelled = true
        end,
    }

    self.progress_dialog = CenterContainer:new{
        dimen = Screen:getSize(),
        FrameContainer:new{
            background = Blitbuffer.COLOR_WHITE,
            bordersize = Screen:scaleBySize(2),
            padding = Screen:scaleBySize(20),
            radius = Screen:scaleBySize(5),
            VerticalGroup:new{
                align = "center",
                self.progress_text,
                VerticalSpan:new{ width = Screen:scaleBySize(15) },
                cancel_button,
                require("ui/widget/horizontalspan"):new{ width = max_text_width },
            }
        }
    }
    UIManager:show(self.progress_dialog)
    UIManager:setDirty(nil, function() return "ui", Screen:getSize() end)
    UIManager:forceRePaint()

    UIManager:scheduleIn(0.1, function()
        self:processQueue()
    end)
end

--- Check whether a relative_path falls inside the currently scanned subdirectory.
function PageCounter:isInsideScanArea(rel_path)
    if self.scan_prefix == nil then
        return true  -- scanning entire library
    end
    return string.sub(rel_path, 1, string.len(self.scan_prefix) + 1) == self.scan_prefix .. "/"
        or rel_path == self.scan_prefix
end

-- countPagesInChild(filepath) -> pages | nil
-- Runs in the forked child. NO UIManager, NO ReaderUI, no sidecar: it only
-- opens the document, lays it out the way the reader will, renders and reads
-- the page count. A crash here kills the fork, never KOReader.
function PageCounter.countPagesInChild(filepath)
    local ok, n = pcall(function()
        local DocumentRegistryChild = require("document/documentregistry")
        local doc = DocumentRegistryChild:openDocument(filepath)
        if not doc then return nil end
        local ok_l, Layout = pcall(require, "pagecounter_layout")
        if ok_l and Layout then pcall(Layout.beforeLoad, doc) end
        if doc.loadDocument then doc:loadDocument() end
        if ok_l and Layout then pcall(Layout.afterLoad, doc) end
        if doc.render then doc:render() end
        local pages = doc:getPageCount()
        pcall(function() doc:close() end)
        return pages
    end)
    if ok then
        n = tonumber(n)
        if n and n > 0 then return n end
    end
    return nil
end

function PageCounter:processQueue()
    if self.scan_cancelled then
        self:finishScan()
        return
    end

    if self.pending then
        self:pollPending()
        return
    end

    if self.queue_index > #self.queue then
        self:finishScan()
        return
    end

    local full_path = self.queue[self.queue_index]
    self.queue_index = self.queue_index + 1
    -- relative_path is always relative to library_root, not scan_path
    local relative_path = string.sub(full_path, string.len(self.library_root) + 2)
    local file_size = lfs.attributes(full_path, "size")
    local md5_hash = file_size and util.partialMD5(full_path) or nil

    if not file_size or not md5_hash then
        logger.warn("PageCounter: не вдалося прочитати файл, пропускаю:", full_path)
        self.errors_count = self.errors_count + 1
        self:updateProgressText()
        UIManager:scheduleIn(REFRESH_DELAY_SEC, function() self:processQueue() end)
        return
    end

    local existing = self.existing_books[relative_path]
    -- Fallback: look up by md5+file_size to detect moved/renamed files
    if not existing and not self.overwrite then
        local hash_key = md5_hash .. "_" .. file_size
        existing = self.existing_by_hash[hash_key]
    end
    if not self.overwrite and existing and existing.file_size == file_size and existing.md5 == md5_hash then
        -- If found by hash with a different path, the file was moved —
        -- mark old path for removal from preserved_books
        if existing.relative_path ~= relative_path then
            self.moved_old_paths[existing.relative_path] = true
        end
        -- Reuse page count but update the path to match the new location
        table.insert(self.result_books, {
            relative_path = relative_path,
            md5 = existing.md5,
            file_size = existing.file_size,
            pages = existing.pages,
        })

        self.since_last_save = self.since_last_save + 1
        if self.since_last_save >= SAVE_AFTER_BOOKS then
            self.since_last_save = 0
            self:writeBooksFile(self:mergeAndSortBooks())
            logger.dbg("PageCounter: проміжне збереження прогресу виконано")
        end

        self.skipped_count = self.skipped_count + 1

        self:updateProgressText()
        UIManager:scheduleIn(REFRESH_DELAY_SEC, function() self:processQueue() end)
        return
    end

    self:startBookCount(full_path, relative_path, file_size, md5_hash)
end

-- startBookCount: render the book in a forked subprocess and poll for its
-- (tiny) result over a pipe. No output / no fork => error for that book only.
function PageCounter:startBookCount(full_path, relative_path, file_size, md5_hash)
    local ok_ffi, ffiutil = pcall(require, "ffi/util")
    if not (ok_ffi and ffiutil and ffiutil.runInSubProcess) then
        logger.warn("PageCounter: форк недоступний, книгу пропущено:", full_path)
        self.errors_count = self.errors_count + 1
        self:updateProgressText()
        UIManager:scheduleIn(REFRESH_DELAY_SEC, function() self:processQueue() end)
        return
    end

    local path = full_path
    local pid, fd = ffiutil.runInSubProcess(function(_pid, child_write_fd)
        local n = PageCounter.countPagesInChild(path)
        ffiutil.writeToFD(child_write_fd, n and tostring(n) or "", true)
    end, true)

    if not pid then
        logger.warn("PageCounter: форк не стартував для", full_path, fd)
        self.errors_count = self.errors_count + 1
        self:updateProgressText()
        UIManager:scheduleIn(REFRESH_DELAY_SEC, function() self:processQueue() end)
        return
    end

    self.pending = {
        pid = pid,
        fd = fd,
        relative_path = relative_path,
        file_size = file_size,
        md5 = md5_hash,
    }
    self:updateProgressText()
    UIManager:scheduleIn(POLL_DELAY_SEC, function() self:processQueue() end)
end

-- pollPending: check the running render. Reads its result when available, or
-- treats a finished child with no output as a failure (the book crashed the
-- engine; only the fork died). Cancelling kills the child.
function PageCounter:pollPending()
    local p = self.pending
    if not p then return end

    local ok_ffi, ffiutil = pcall(require, "ffi/util")
    if not (ok_ffi and ffiutil) then
        self.pending = nil
        self.errors_count = self.errors_count + 1
        self:updateProgressText()
        UIManager:scheduleIn(REFRESH_DELAY_SEC, function() self:processQueue() end)
        return
    end

    if self.scan_cancelled then
        -- Kill and collect WITHOUT blocking the UI thread: a sync
        -- readAllFromFD() here would wait on the pipe, and a child wedged in
        -- uninterruptible IO could freeze the shelf. collectSubprocess polls
        -- in the background and only reads once the child is gone.
        local pid, fd = p.pid, p.fd
        self.pending = nil
        if pid then pcall(ffiutil.terminateSubProcess, pid) end
        self:collectSubprocess(pid, fd)
        UIManager:scheduleIn(REFRESH_DELAY_SEC, function() self:processQueue() end)
        return
    end

    local avail = p.fd and ffiutil.getNonBlockingReadSize(p.fd) or 0
    local done = ffiutil.isSubProcessDone(p.pid)

    if avail and avail > 0 then
        local ok_r, out = pcall(ffiutil.readAllFromFD, p.fd)
        p.fd = nil
        self:recordBook(p, ok_r and tonumber(out) or nil)
        if not done then self:scheduleReap(p.pid) end
        self.pending = nil
        UIManager:scheduleIn(RESCAN_DELAY_SEC, function() self:processQueue() end)
    elseif done then
        -- The child has exited. Drain the pipe in case it wrote its result
        -- between our size check and the waitpid (race); no/empty output is a
        -- crash and counts as a failed book.
        local out
        if p.fd then local ok_r, o = pcall(ffiutil.readAllFromFD, p.fd); out = ok_r and o or nil; p.fd = nil end
        self:recordBook(p, out and tonumber(out))
        self.pending = nil
        UIManager:scheduleIn(REFRESH_DELAY_SEC, function() self:processQueue() end)
    else
        UIManager:scheduleIn(POLL_DELAY_SEC, function() self:processQueue() end)
    end
end

-- collectSubprocess(pid, fd): non-blocking reap+drain of a killed/finished
-- child. We only read the pipe once isSubProcessDone() is true (EOF is then
-- immediate); while it is still running we just reschedule, so nothing here
-- can block the UI. Mirrors Trapper's collect_and_clean.
function PageCounter:collectSubprocess(pid, fd)
    local ok_ffi, ffiutil = pcall(require, "ffi/util")
    if not (ok_ffi and ffiutil) then return end
    local function step()
        if not pid then
            if fd then pcall(ffiutil.readAllFromFD, fd) end
            return
        end
        if ffiutil.isSubProcessDone(pid) then
            if fd then pcall(ffiutil.readAllFromFD, fd) end
            return
        end
        if fd and ffiutil.getNonBlockingReadSize(fd) ~= 0 then
            -- Some data is buffered; drain it so a blocked child can exit.
            pcall(ffiutil.readAllFromFD, fd)
            fd = nil
        end
        UIManager:scheduleIn(COLLECT_DELAY_SEC, step)
    end
    UIManager:scheduleIn(COLLECT_DELAY_SEC, step)
end

-- Schedule a waitpid() poll so a child we stopped reading from is reaped and
-- does not linger as a zombie.
function PageCounter:scheduleReap(pid)
    local ok_ffi, ffiutil = pcall(require, "ffi/util")
    if not (ok_ffi and ffiutil) then return end
    local function check()
        if ffiutil.isSubProcessDone(pid) then return end
        UIManager:scheduleIn(1, check)
    end
    UIManager:scheduleIn(1, check)
end

function PageCounter:recordBook(p, pages)
    if pages and pages > 0 then
        table.insert(self.result_books, {
            relative_path = p.relative_path,
            md5 = p.md5,
            file_size = p.file_size,
            pages = pages,
        })

        self.since_last_save = self.since_last_save + 1
        if self.since_last_save >= SAVE_AFTER_BOOKS then
            self.since_last_save = 0
            self:writeBooksFile(self:mergeAndSortBooks(false))
            logger.dbg("PageCounter: проміжне збереження прогресу виконано")
        end

        self.processed_count = self.processed_count + 1
    else
        logger.warn("PageCounter: не вдалося отримати кількість сторінок для", p.relative_path)
        self.errors_count = self.errors_count + 1
    end
    self:updateProgressText()
end

function PageCounter:updateProgressText()
    local current = self.processed_count + self.skipped_count + self.errors_count
    self.progress_text:setText(string.format(self.indexing_label .. " %0" .. self.total_digits .. "d/%d", current, self.total_to_scan))
    UIManager:setDirty(self.progress_dialog, function() return "ui", self.progress_dialog.dimen end)
    UIManager:forceRePaint()
end

function PageCounter:mergeAndSortBooks(is_final_success)
    local all_books = {}
    local processed_paths = {}

    for _, book in ipairs(self.preserved_books) do
        if not self.moved_old_paths[book.relative_path] then
            table.insert(all_books, book)
            processed_paths[book.relative_path] = true
        end
    end
    for _, book in ipairs(self.result_books) do
        table.insert(all_books, book)
        processed_paths[book.relative_path] = true
    end

    -- Keep unprocessed items (only for update mode, full rescan clears them)
    if not self.overwrite then
        for rel_path, book in pairs(self.existing_books) do
            if not processed_paths[rel_path] and not self.moved_old_paths[rel_path] then
                if self:isInsideScanArea(rel_path) then
                    if is_final_success then
                        -- Only keep if it still exists on disk
                        if self.queued_rel_paths and self.queued_rel_paths[rel_path] then
                            table.insert(all_books, book)
                            processed_paths[rel_path] = true
                        end
                    else
                        -- Intermediate save or cancelled: keep EVERYTHING unprocessed
                        -- to prevent data loss of moved/deleted files before we finish.
                        table.insert(all_books, book)
                        processed_paths[rel_path] = true
                    end
                end
            end
        end
    end

    local function padNum(d)
        return string.format("%012d", tonumber(d))
    end
    table.sort(all_books, function(a, b)
        local a_pad = string.gsub(a.relative_path, "%d+", padNum)
        local b_pad = string.gsub(b.relative_path, "%d+", padNum)
        return a_pad < b_pad
    end)
    return all_books
end

function PageCounter:writeBooksFile(all_books)
    self.data = {}
    self.data.generated_at = os.date("%Y-%m-%dT%H:%M:%S")
    self.data.library_root = self.library_root
    self.data.books = all_books

    local out = "{\n"
    out = out .. '  "generated_at": "' .. self.data.generated_at .. '",\n'
    out = out .. '  "library_root": ' .. JSON.encode(self.data.library_root) .. ',\n'
    out = out .. '  "books": [\n'
    for i, book in ipairs(self.data.books) do
        out = out .. '    {\n'
        out = out .. '      "relative_path": ' .. JSON.encode(book.relative_path) .. ',\n'
        out = out .. '      "md5": ' .. JSON.encode(book.md5) .. ',\n'
        out = out .. '      "file_size": ' .. tostring(book.file_size) .. ',\n'
        out = out .. '      "pages": ' .. tostring(book.pages) .. '\n'
        if i == #self.data.books then
            out = out .. '    }\n'
        else
            out = out .. '    },\n'
        end
    end
    out = out .. '  ]\n}'

    local tmp_path = self.json_path .. ".tmp"
    util.writeToFile(out, tmp_path, true)
    os.rename(tmp_path, self.json_path)
end

function PageCounter:finishScan()
    -- Safety net: if we get here with a live child (cancel/error), kill and
    -- collect it in the background so it neither lingers as a zombie nor
    -- blocks this call on a wedged pipe.
    if self.pending then
        local ok_ffi, ffiutil = pcall(require, "ffi/util")
        local pid, fd = self.pending.pid, self.pending.fd
        self.pending = nil
        if ok_ffi and ffiutil and pid then
            pcall(ffiutil.terminateSubProcess, pid)
            self:collectSubprocess(pid, fd)
        end
    end

    local is_success = not self.scan_cancelled
    local all_books = self:mergeAndSortBooks(is_success)
    self:writeBooksFile(all_books)

    if self.progress_dialog then
        UIManager:close(self.progress_dialog)
    end

    local status_text
    if self.scan_cancelled then
        status_text = string.format(tr("Scan interrupted!\nProcessed: %d/%d\nSkipped: %d\nErrors: %d\nSaved to:\n%s",
                              "Сканування перервано!\nОброблено: %d/%d\nПропущено: %d\nПомилок: %d\nЗбережено у:\n%s"),
                              self.processed_count, self.total_to_scan, self.skipped_count, self.errors_count, self.json_path)
    else
        status_text = string.format(tr("Scan completed!\nProcessed: %d\nSkipped: %d\nErrors: %d\nSaved to:\n%s",
                              "Сканування завершено!\nОброблено: %d\nПропущено: %d\nПомилок: %d\nЗбережено у:\n%s"),
                              self.processed_count, self.skipped_count, self.errors_count, self.json_path)
    end

    UIManager:show(InfoMessage:new{
        text = status_text,
        timeout = 15
    })
end

return PageCounter
