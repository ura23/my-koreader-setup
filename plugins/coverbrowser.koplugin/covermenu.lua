-- v1.9 coverbrowser.koplugin/covermenu.lua:
--   * the per-build settings snapshot also carries reading_mark and
--     focus_underline (the two former user patches).
-- v1.8 coverbrowser.koplugin/covermenu.lua:
--   * the first-build title refresh passes the menu path explicitly: it runs
--     inside FileChooser:init(), before FileManager has assigned its
--     self.file_chooser, and indexing that nil crashed the file manager at
--     startup (masked on the device only by the titlebar-extension patch,
--     which replaced updateTitleBarPath with a nil-safe version).
-- v1.7 coverbrowser.koplugin/covermenu.lua:
--   * garbage collection during browsing is paced: every 5 page builds the Lua
--     heap is only *checked*, and one collection cycle is run in ~10 ms
--     increments over several ticks when it grew by ~2 MB. The old code ran two
--     full collectgarbage() passes in one tick (~217 ms freeze on the PW11,
--     ~0.7 MB reclaimed) and the threshold adapts when a cycle frees nothing.
-- v1.6 coverbrowser.koplugin/covermenu.lua:
--   * onCloseWidget() no longer forces two full collectgarbage() passes: they
--     cost ~217 ms on the PW11 (measured with the temporary [cbperf] probe)
--     and reclaimed only ~0.7 MB out of a 10.3 MB Lua heap, and they ran
--     exactly while the reader was being opened. The periodic collection
--     during browsing is unchanged.
-- v1.5 coverbrowser.koplugin/covermenu.lua:
--   * the paced prefetch also builds the scaled+dithered face of the next
--     page's file tiles (MosaicMenu:prefetchFace), so their first visit is as
--     fast as a warm one; it no longer pauses entirely while background
--     extraction runs.
--   * the prefetch is scheduled even when some tiles never resolve, and a
--     folder change no longer flips prefetch_direction to "back" (the page
--     number resets to 1, which looked like a prev-page swipe and left the
--     next page cold).
-- v1.4 coverbrowser.koplugin/covermenu.lua:
--   * onCloseWidget() now calls BookInfoManager:flushDirCache() before the DB
--     connection is closed, so pending directory->first-book entries are
--     persisted on every file-manager exit.
-- v1.3 coverbrowser.koplugin/covermenu.lua:
--   * first updateItems() now asks the FileManager to set the final title-bar
--     subtitle and recalculates the item geometry before building. The title
--     bar height changes at startup (88 -> 65 px on the emulator with the
--     titlebar-extension patch), which changed item_height and therefore the
--     folder-face cache key: the first page was rebuilt with new keys
--     (duplicate entries + an extra scaling pass per tile).
-- v1.2 coverbrowser.koplugin/covermenu.lua:
--   * prefetch is now paced: one page ahead in the direction of travel, two
--     covers per tick, and it yields to the background extraction job. Before,
--     both neighbouring pages were decoded in a single blocking call (~45-96 ms
--     average, 312 ms in the worst case) right after a page build.
--   * the delayed "cover found" redraw is batched into ONE setDirty per pass
--     instead of one per tile (fewer flashes/ghosted regions on e-ink).
--   * remembers the direction of paging (prefetch_direction).
-- v1.1 coverbrowser.koplugin/covermenu.lua:
--   * onCloseWidget(): call BookInfoManager:purgeTempResources() instead of
--     cleanUp(), so the in-memory cover cache and the directory->first-book
--     cache survive across file-manager sessions (fast return to the browser).
-- v1.0 coverbrowser.koplugin/covermenu.lua:
--   * prefetch: pass the FileChooser instance to getFirstBookInDirectory()
--     (calling it with the class made getMenuItemMandatory() index a nil
--     .ui -> crash when a scanned folder contained a subfolder)
--   * prefetch action wrapped in pcall so a background error can't kill the app
local InfoMessage = require("ui/widget/infomessage")
local Geom = require("ui/geometry")
local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local BookInfoManager = require("bookinfomanager")

-- This is a kind of "base class" for both MosaicMenu and ListMenu.
-- It implements the common code shared by these, mostly the non-UI
-- work : the updating of items and the management of background jobs.
--
-- Here the common overridden methods of Menu are defined:
--    :updateItems(select_number, no_recalculate_dimen)
--    :onCloseWidget()
--
-- MosaicMenu or ListMenu should implement specific UI methods:
--    :_recalculateDimen()
--    :_updateItemsBuildUI()
-- This last method is called in the middle of :updateItems() , and
-- should fill self.item_group with some specific UI layout. It may add
-- not found item to self.items_to_update for us to update() them
-- regularly.

-- Garbage collection is paced. Every few drawings we only *check* the Lua heap;
-- if it grew noticeably, one collection cycle is run in small increments over
-- several ticks. Two full collectgarbage() passes used to run in a single tick:
-- they cost ~217 ms on the PW11 and reclaimed ~0.7 MB of a 10.3 MB heap, i.e. a
-- visible freeze for almost nothing.
local NB_DRAWINGS_BETWEEN_GC_CHECK = 5
local GC_HEAP_GROWTH_KB_DEFAULT = 2048 -- collect after this much growth
local GC_HEAP_GROWTH_KB_MAX = 8192
local GC_STEP_KB = 200                 -- work per incremental step
local GC_STEP_DELAY_S = 0.04
local GC_MAX_STEPS = 24
local GC_MIN_RECLAIM_KB = 256          -- a cycle that frees less is not worth it
local nb_drawings_since_last_gc_check = 0
local gc_heap_after_cycle_kb
local gc_heap_growth_kb = GC_HEAP_GROWTH_KB_DEFAULT
local gc_cycle_start_kb
local gc_steps_left = 0
local gc_step_action

-- Simple holder of methods that will replace those
-- in the real Menu class or instance
local CoverMenu = {}

-- Feature flags and settings used by the tile builders. Each getter is a
-- SQLite-backed BookInfoManager:getSetting() lookup, and update()/paintTo()
-- would otherwise call 6-8 of them per tile (paintTo on every repaint). They
-- only change through the menus, which always call updateItems(), so the
-- snapshot is dropped there and rebuilt on first use.
-- fields: folder_covers, folder_strips, folder_badge, folder_border,
--         rounded, fade, percent_badge, series_badge, progress_bar,
--         reading_mark, focus_underline, series_mode, hint_description
function CoverMenu.getSettings(self)
    local settings = self._cb_settings
    if not settings then
        settings = {
            folder_covers    = BookInfoManager:isFolderCoversEnabled(),
            folder_strips    = BookInfoManager:isFolderStripsEnabled(),
            folder_badge     = BookInfoManager:isFolderCountBadgeEnabled(),
            folder_border    = BookInfoManager:getFolderBorderPreset(),
            rounded          = BookInfoManager:isMosaicRoundedCornersEnabled(),
            fade             = BookInfoManager:isMosaicFadeFinishedEnabled(),
            percent_badge    = BookInfoManager:isMosaicPercentBadgeEnabled(),
            series_badge     = BookInfoManager:isMosaicSeriesBadgeEnabled(),
            reading_mark     = BookInfoManager:isMosaicReadingMarkEnabled(),
            focus_underline  = BookInfoManager:isMosaicFocusUnderlineEnabled(),
            progress_bar     = BookInfoManager:getSetting("show_progress_in_mosaic"),
            series_mode      = BookInfoManager:getSetting("series_mode"),
            hint_description = not BookInfoManager:getSetting("no_hint_description"),
        }
        self._cb_settings = settings
    end
    return settings
end

-- Paced prefetch (see CoverMenu.schedulePrefetch): let the page settle, then
-- decode a couple of covers per tick instead of a whole page in one call.
local PREFETCH_DELAY_S = 0.4
local PREFETCH_STEP_DELAY_S = 0.12
local PREFETCH_STEP_MAX_ITEMS = 2

-- Union of two Geom rects, used to batch the delayed "cover found" redraws.
local function unionRect(a, b)
    if not b then return a end
    if not a then return Geom:new{ x = b.x, y = b.y, w = b.w, h = b.h } end
    local x1 = math.min(a.x, b.x)
    local y1 = math.min(a.y, b.y)
    local x2 = math.max(a.x + a.w, b.x + b.w)
    local y2 = math.max(a.y + a.h, b.y + b.h)
    return Geom:new{ x = x1, y = y1, w = x2 - x1, h = y2 - y1 }
end

-- One incremental step of a collection cycle. Re-schedules itself until the
-- cycle completes or the step budget is spent, so no single tick blocks the UI
-- for long.
local function gc_step()
    gc_step_action = nil
    if gc_steps_left <= 0 then return end
    gc_steps_left = gc_steps_left - 1
    local cycle_done = collectgarbage("step", GC_STEP_KB)
    if not cycle_done and gc_steps_left > 0 then
        gc_step_action = UIManager:scheduleIn(GC_STEP_DELAY_S, gc_step)
        return
    end
    local after_kb = math.floor(collectgarbage("count"))
    gc_heap_after_cycle_kb = after_kb
    if gc_cycle_start_kb and after_kb > gc_cycle_start_kb - GC_MIN_RECLAIM_KB then
        -- Collecting this early freed almost nothing: wait for more garbage next
        -- time instead of spending steps on a nearly empty cycle.
        gc_heap_growth_kb = math.min(gc_heap_growth_kb * 2, GC_HEAP_GROWTH_KB_MAX)
    end
end

-- Called every few page builds (delayed, so it never competes with the paint).
local function maybe_collect_garbage()
    if gc_step_action then return end -- a cycle is already running
    local heap_kb = math.floor(collectgarbage("count"))
    if not gc_heap_after_cycle_kb then
        gc_heap_after_cycle_kb = heap_kb -- first check: remember the baseline
        return
    end
    if heap_kb < gc_heap_after_cycle_kb + gc_heap_growth_kb then
        return
    end
    gc_cycle_start_kb = heap_kb
    gc_steps_left = GC_MAX_STEPS
    gc_step()
end

function CoverMenu:updateItems(select_number, no_recalculate_dimen)
    -- Settings may have changed since the last build (the menus that change
    -- them all end up here), so this build starts from a fresh snapshot.
    self._cb_settings = nil
    -- Remember the direction of paging: prefetching the page behind is wasted
    -- work when the user only goes forward (and vice versa). A folder change
    -- also resets the page number, so it must not look like a "back" swipe.
    local prev_page = self._last_built_page
    local prev_path = self._last_built_path
    self._last_built_page = self.page
    self._last_built_path = self.path
    if prev_path ~= self.path then
        self.prefetch_direction = nil -- new folder: look forward
    elseif prev_page and self.page and self.page ~= prev_page then
        self.prefetch_direction = self.page > prev_page and 1 or -1
    end

    -- As done in Menu:updateItems()
    local old_dimen = self.dimen and self.dimen:copy()
    -- self.layout must be updated for focusmanager
    self.layout = {}
    self.item_group:clear()
    -- NOTE: Our various _recalculateDimen overloads appear to have a stronger dependency
    --       on the rest of the widget elements being properly laid-out,
    --       so we have to run it *first*, unlike in Menu.
    --       Otherwise, various layout issues arise (e.g., MosaicMenu's page_info is misaligned).
    if not no_recalculate_dimen then
        self:_recalculateDimen()
    end
    self.page_info:resetLayout()
    self.return_button:resetLayout()
    self.content_group:resetLayout()

    -- First build of this menu: the FileManager may not have set the final
    -- path subtitle yet, and page_info has no text. Both change the measured
    -- header/footer heights, hence item_height - and item_height is part of the
    -- folder-face cache key, so the next update rebuilds every tile with a
    -- different key (duplicate entries + an extra scaling pass per tile).
    -- Ask for the final title, then refresh the geometry before building.
    if not self._geometry_ready and self.page_num then
        self._geometry_ready = true
        if self.ui and self.ui.updateTitleBarPath then
            -- This runs inside FileChooser:init(), i.e. before FileManager
            -- stored the chooser in self.file_chooser, so pass the path.
            self.ui:updateTitleBarPath(self.path)
        end
        self:_recalculateDimen()
    end

    -- Reset the list of items not found in db that will need to
    -- be updated by a scheduled action
    self.items_to_update = {}
    -- Cancel any previous (now obsolete) scheduled update
    if self.items_update_action then
        UIManager:unschedule(self.items_update_action)
        self.items_update_action = nil
    end

    -- Force garbage collecting before drawing a new page.
    -- It's not really needed from a memory usage point of view, we did
    -- all the free() where necessary, and koreader memory usage seems
    -- stable when file browsing only (15-25 MB).
    -- But I witnessed some freezes after browsing a lot when koreader's main
    -- process was using 100% cpu (and some slow downs while drawing soon before
    -- the freeze, like the full refresh happening before the final drawing of
    -- new text covers), while still having a small memory usage (20/30 Mb)
    -- that I suspect may be some garbage collecting happening at one point
    -- and getting stuck...
    -- With this, garbage collecting may be more deterministic, and it has
    -- no negative impact on user experience.
    -- But don't do it on every drawing, to not have all of them slow
    -- when memory usage is already high
    -- Garbage collection: only a heap check here, the collection itself (if
    -- needed) is paced across ticks, see gc_step()/maybe_collect_garbage().
    nb_drawings_since_last_gc_check = nb_drawings_since_last_gc_check + 1
    if nb_drawings_since_last_gc_check >= NB_DRAWINGS_BETWEEN_GC_CHECK then
        nb_drawings_since_last_gc_check = 0
        -- (delay it a bit so this pause is less noticeable)
        UIManager:scheduleIn(0.2, maybe_collect_garbage)
    end

    -- Specific UI building implementation (defined in some other module)
    self._has_cover_images = false
    select_number = self:_updateItemsBuildUI() or select_number

    -- As done in Menu:updateItems()
    self:updatePageInfo(select_number)
    Menu.mergeTitleBarIntoLayout(self)

    self.show_parent.dithered = self._has_cover_images
    UIManager:setDirty(self.show_parent, function()
        local refresh_dimen =
            old_dimen and old_dimen:combine(self.dimen)
            or self.dimen
        local refreshtype = "ui"
        if self._has_cover_images and BookInfoManager:getSetting("flash_ui_cover_images") then
            refreshtype = "flashui"
        end
        return refreshtype, refresh_dimen, self.show_parent.dithered
    end)

    -- As additionally done in FileChooser:updateItems()
    if self.path_items then
        self.path_items[self.path] = (self.page - 1) * self.perpage + (select_number or 1)
    end

    -- Deal with items not found in db
    if #self.items_to_update > 0 then
        -- Prepare for background info extraction job
        local files_to_index = {} -- table of {filepath, cover_specs}
        for i=1, #self.items_to_update do
            table.insert(files_to_index, {
                filepath = self.items_to_update[i].target_filepath or self.items_to_update[i].filepath,
                cover_specs = self.items_to_update[i].cover_specs
            })
        end
        -- Launch it at nextTick, so UIManager can render us smoothly
        UIManager:nextTick(function()
            local launched = BookInfoManager:extractInBackground(files_to_index)
            if not launched then -- fork failed (never experienced that, but let's deal with it)
                -- Cancel scheduled update, as it won't get any result
                if self.items_update_action then
                    UIManager:unschedule(self.items_update_action)
                    self.items_update_action = nil
                end
                UIManager:show(InfoMessage:new{
                    text = _("Start-up of background extraction job failed.\nPlease restart KOReader or your device.")
                })
            end
        end)

        -- Scheduled update action
        self.items_update_action = function()
            logger.dbg("Scheduled items update:", #self.items_to_update, "waiting")
            local is_still_extracting = BookInfoManager:isExtractingInBackground()
            local i = 1
            -- Batch all tiles found in this pass into a single refresh: on e-ink
            -- one flash for a whole page is much gentler than one per tile.
            local dirty_rect = nil
            local refreshtype = "ui"
            while i <= #self.items_to_update do -- process and clean in-place
                local item = self.items_to_update[i]
                item:update()
                if item.bookinfo_found then
                    logger.dbg("  found", item.text)
                    if item._has_cover_image then
                        self.show_parent.dithered = true
                        if BookInfoManager:getSetting("flash_ui_cover_images") then
                            refreshtype = "flashui"
                        end
                    end
                    -- MosaicMenuItem may exceed its own dimen in its paintTo
                    -- with its "description" hint
                    dirty_rect = unionRect(dirty_rect, item.refresh_dimen or item[1].dimen)
                    table.remove(self.items_to_update, i)
                else
                    logger.dbg("  not yet found", item.text)
                    i = i + 1
                end
            end
            if dirty_rect then
                UIManager:setDirty(self.show_parent, function()
                    return refreshtype, dirty_rect, self.show_parent.dithered
                end)
            end
            if #self.items_to_update > 0 then -- re-schedule myself
                if is_still_extracting then -- we have still chances to get new stuff
                    logger.dbg("re-scheduling items update:", #self.items_to_update, "still waiting")
                    UIManager:scheduleIn(1, self.items_update_action)
                else
                    logger.dbg("Not all items found, but background extraction has stopped, not re-scheduling")
                    -- Still warm the next page with what is available: skipping
                    -- the prefetch here left whole pages cold (seen on the PW11).
                    CoverMenu.schedulePrefetch(self)
                end
            else
                logger.dbg("items update completed")
                CoverMenu.schedulePrefetch(self)
            end
        end
        UIManager:scheduleIn(1, self.items_update_action)
    else
        CoverMenu.schedulePrefetch(self)
    end
end


-- (Re)schedule the paced prefetch. Cancels whatever was pending, so paging
-- never leaves a stale queue behind.
function CoverMenu.reschedulePrefetch(self, delay)
    if self.prefetch_action then
        UIManager:unschedule(self.prefetch_action)
    end
    -- Prefetch is a best-effort background task: wrap it in pcall so an error
    -- (e.g. while scanning a folder tree) can never bring down the whole app.
    self.prefetch_action = function()
        self.prefetch_action = nil
        local ok, err = pcall(CoverMenu.prefetchStep, self)
        if not ok then
            logger.warn("CoverMenu: prefetch action failed:", err)
        end
    end
    UIManager:scheduleIn(delay or PREFETCH_STEP_DELAY_S, self.prefetch_action)
end

function CoverMenu.schedulePrefetch(self)
    if not BookInfoManager:isPrefetchCacheEnabled() then
        return
    end
    -- A new page invalidates the old queue: rebuild it for the new neighbourhood.
    self.prefetch_queue = nil
    self.prefetch_missing = nil
    CoverMenu.reschedulePrefetch(self, PREFETCH_DELAY_S)
end

-- Build the list of files whose covers are worth decoding for the page the
-- user is heading to (direction of travel, one page only).
function CoverMenu.buildPrefetchQueue(self)
    if not self.item_table or not self.perpage or not self.page then return nil end
    local total_pages = math.ceil(#self.item_table / self.perpage)
    local page = self.page + (self.prefetch_direction or 1)
    if page < 1 or page > total_pages then return nil end

    local queue = {}
    local start_idx = (page - 1) * self.perpage + 1
    local end_idx = math.min(page * self.perpage, #self.item_table)
    for idx = start_idx, end_idx do
        local entry = self.item_table[idx]
        if entry then
            local is_dir = not (entry.is_file or entry.file)
            local target_path = entry.file or entry.path
            if is_dir and not entry.is_go_up and BookInfoManager:isFolderCoversEnabled() then
                -- Pass the menu instance: getFirstBookInDirectory()
                -- otherwise falls back to the FileChooser *class*,
                -- whose getList()->getMenuItemMandatory() would index
                -- a nil self.ui and crash.
                target_path = BookInfoManager:getFirstBookInDirectory(target_path, self)
            end
            if target_path and (not is_dir or target_path ~= (entry.file or entry.path)) then
                queue[#queue + 1] = { path = target_path, is_dir = is_dir }
            end
        end
    end
    return queue
end

-- Decode a couple of covers, then yield. Keeping each step short is what
-- removes the 300 ms freezes: the work is the same, only spread over ticks.
function CoverMenu.prefetchStep(self)
    if not self.item_table or not self.perpage or not self.page then return end
    -- Extraction produces the covers that are still missing. Do not pause the
    -- whole prefetch while it runs: pages whose covers are already in the DB
    -- can still have their faces built (only new extraction requests wait).
    local extracting = BookInfoManager:isExtractingInBackground()
    if not self.prefetch_queue then
        self.prefetch_queue = CoverMenu.buildPrefetchQueue(self)
        if not self.prefetch_queue or #self.prefetch_queue == 0 then
            self.prefetch_queue = nil
            return
        end
    end

    local queue = self.prefetch_queue
    local do_cover_image = self._do_cover_images
    local handled = 0
    while #queue > 0 and handled < PREFETCH_STEP_MAX_ITEMS do
        local item = table.remove(queue, 1)
        local path = type(item) == "table" and item.path or item
        local is_dir = type(item) == "table" and item.is_dir
        handled = handled + 1
        local bookinfo = BookInfoManager:getBookInfo(path, do_cover_image)
        if not bookinfo or (do_cover_image and not bookinfo.cover_fetched) then
            if not extracting then
                self.prefetch_missing = self.prefetch_missing or {}
                table.insert(self.prefetch_missing, {
                    filepath = path,
                    cover_specs = self.cover_specs,
                })
            end
        end
        -- File tiles: also build the scaled+dithered face now (in idle), so
        -- the first visit to the next page is as fast as a warm one.
        if not is_dir and self.prefetchFace and bookinfo and bookinfo.has_cover then
            local ok_face, err_face = pcall(self.prefetchFace, self, path)
            if not ok_face then
                logger.warn("CoverMenu: prefetchFace failed:", err_face)
            end
        end
    end

    if #queue > 0 then
        CoverMenu.reschedulePrefetch(self, PREFETCH_STEP_DELAY_S)
        return
    end

    -- Queue drained: launch ONE extraction job for all missing covers. Doing it
    -- per step would fork a subprocess every 0.12 s, which is far more
    -- expensive than the decoding this whole change is trying to save.
    self.prefetch_queue = nil
    local missing = self.prefetch_missing
    self.prefetch_missing = nil
    if missing and #missing > 0 and not BookInfoManager:isExtractingInBackground() then
        logger.dbg("CoverMenu: prefetching", #missing, "files in background")
        BookInfoManager:extractInBackground(missing)
    end
end

function CoverMenu:onCloseWidget()
    -- Due to close callback in FileManagerHistory:onShowHist, we may be called
    -- multiple times (witnessed that with print(debug.traceback())
    -- So, avoid doing what follows twice
    if self._covermenu_onclose_done then
        return
    end
    self._covermenu_onclose_done = true

    -- Stop background job if any (so that full cpu is available to reader)
    logger.dbg("CoverMenu:onCloseWidget: terminating jobs if needed")
    BookInfoManager:terminateBackgroundJobs()
    -- Persist pending directory->first-book entries while the DB is still open.
    BookInfoManager:flushDirCache()
    BookInfoManager:closeDbConnection() -- sqlite connection no more needed
    -- Free temporary resources but keep the in-memory caches, so returning to
    -- the file manager doesn't have to re-decode covers / re-scan folders.
    BookInfoManager:purgeTempResources()

    -- Cancel any still scheduled update
    if self.items_update_action then
        logger.dbg("CoverMenu:onCloseWidget: unscheduling items_update_action")
        UIManager:unschedule(self.items_update_action)
        self.items_update_action = nil
    end
    if self.prefetch_action then
        logger.dbg("CoverMenu:onCloseWidget: unscheduling prefetch_action")
        UIManager:unschedule(self.prefetch_action)
        self.prefetch_action = nil
    end
    self.prefetch_queue = nil
    self.prefetch_missing = nil

    -- Propagate a call to free() to all our sub-widgets, to release memory used by their _bb
    self.item_group:free()

    -- No forced garbage collection here any more: two full collectgarbage()
    -- passes cost ~217 ms on the PW11 (measured) and reclaimed only ~0.7 MB of
    -- a 10.3 MB Lua heap, while running exactly when the reader is being
    -- opened. The paced collection during browsing (see updateItems) covers
    -- the long browsing sessions it was meant for.
    nb_drawings_since_last_gc_check = 0
    if gc_step_action then
        -- Do not leave a half-finished cycle behind while the reader opens.
        UIManager:unschedule(gc_step_action)
        gc_step_action = nil
        gc_steps_left = 0
    end

    -- Call the object's original onCloseWidget (i.e., Menu's, as none our our expected subclasses currently implement it)
    Menu.onCloseWidget(self)
end

return CoverMenu