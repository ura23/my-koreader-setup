--[[
    Patch: filemanager.lua — context menu replacement
    Replaces the long-hold file/folder context menu with a minimal icon-based layout.

    Install: copy to   koreader/patches/2-filemanager-context-menu.lua
    Fonts  : copy      fonts/context-menu-icons.ttf  to  koreader/fonts/
             (28-glyph subset of Symbols Nerd Font 3.4.0 built only for the
             icons used below; the original SymbolsNerdFont-Regular.ttf has
             been removed from this install, so nothing else ships it)

    This file monkey-patches FileManager.setupLayout so that
    file_chooser.showFileDialog and the blank-space-hold gesture are
    replaced.  Everything else in filemanager.lua is untouched.

    Version 1.4
      - Renamed to 2-filemanager-context-menu.lua (hyphens, like the rest of the
        set). The load position is unchanged: same "2-filemanager-" prefix.
      - refresh_titlebar() now checks that FileManager.updateTitleBarPath exists,
        so the multi-select dialog no longer fails when titlebar-extension is off.

    Version 1.3
      - Icon font renamed from SymbolsNerdFont-Regular.ttf to
        fonts/context-menu-icons.ttf so it cannot be mistaken for the stock
        Symbols Nerd Font.  The full original font is no longer shipped
        (removed from both the repo and the device); the patch now registers
        and hides the new file name instead.

    Version 1.2
      - Tap on the cover inside the context menu now does nothing: the
        fullscreen cover viewer was removed and the tap is only swallowed
        so it neither opens a viewer nor closes the dialog.

    Version 1.1
      - Fix corrupted "pixel mush" covers: the cached cover_bb from
        BookInfoManager (bookinfo._cached) was passed to ImageWidget with
        image_disposable = true, so scaling freed the in-memory cache buffer.
        Now covers that come from the cache are non-disposable, matching
        coverbrowser's own convention (listmenu/mosaicmenu).

    Version 1.0
      - Hide the full SymbolsNerdFont-Regular.ttf from FontList:getFontList()
        so crengine (credocument.lua engineInit) does not try to register it
        and log "failed to register crengine font".  The UI fallback still
        resolves the font via its direct path ./fonts/SymbolsNerdFont-Regular.ttf.
        (Since v1.3 the file is called context-menu-icons.ttf.)
]]

local BD           = require("ui/bidi")
local ButtonDialog = require("ui/widget/buttondialog")
local Device       = require("device")
local FileManager  = require("apps/filemanager/filemanager")
local PathChooser  = require("ui/widget/pathchooser")
local UIManager    = require("ui/uimanager")
local _            = require("gettext")
local C_           = _.pgettext
local ffiUtil      = require("ffi/util")
local lfs          = require("libs/libkoreader-lfs")

-- 🔹 Ховаємо іконочний субсет context-menu-icons.ttf від FontList, щоб crengine
--     не намагався його зареєструвати (credocument.lua:engineInit перебирає всі
--     шрифти з ./fonts/). UI-fallback іконок і далі працює, бо ui/font:getFace
--     спершу пробує прямий шлях ./fonts/context-menu-icons.ttf.
local FontList = require("fontlist")
do
    local orig_getFontList = FontList.getFontList
    FontList.getFontList = function(self, ...)
        local list = orig_getFontList(self, ...)
        local filtered = {}
        for _, path in ipairs(list) do
            if path:match("([^/]+)$") ~= "context-menu-icons.ttf" then
                table.insert(filtered, path)
            end
        end
        return filtered
    end
end

-- 🔹 Автоматична реєстрація іконочного шрифту (аналог оригінального плагіну)
local function _register_icon_font()
    local ok_font, Font = pcall(require, "ui/font")
    local ok_fl = pcall(require, "fontlist")
    if ok_font and Font and Font.fallbacks and ok_fl and FontList then
        -- Перевірка, чи шрифт вже не додано
        for _, f in ipairs(Font.fallbacks) do
            if f == "context-menu-icons.ttf" then return end
        end
        -- Додаємо у список резервних шрифтів
        table.insert(Font.fallbacks, "context-menu-icons.ttf")
    end
end
_register_icon_font()

-- ── Patch FileManager.setupLayout ─────────────────────────────────────────────

local orig_setupLayout = FileManager.setupLayout

FileManager.setupLayout = function(self)
    orig_setupLayout(self)

    local file_chooser = self.file_chooser
    local file_manager = self
    local orig_showFileDialog = file_chooser.showFileDialog

    -- ── Sort-order sub-dialog (used by the Sort submenu) ─────────────────────
    file_chooser.showSortOrderDialog = function(self_fc, opts)
        local UIManager_sod    = UIManager
        local ButtonDialog_sod = ButtonDialog
        local _sod             = _
        local cur_rev          = opts.current_reverse or false
        local order_dialog
        order_dialog = ButtonDialog_sod:new{
            title       = opts.title or _sod("Sort order"),
            title_align = "center",
            buttons     = {
                {{
                    text     = "\u{F0AD9}  " .. _sod("Зростання") .. (not cur_rev and "  \u{2713}" or ""),
                    align    = "left",
                    enabled  = cur_rev,
                    callback = function()
                        UIManager_sod:close(order_dialog)
                        opts.on_select(false)
                    end,
                }},
                {{
                    text     = "\u{F0AD8}  " .. _sod("Спадання") .. (cur_rev and "  \u{2713}" or ""),
                    align    = "left",
                    enabled  = not cur_rev,
                    callback = function()
                        UIManager_sod:close(order_dialog)
                        opts.on_select(true)
                    end,
                }},
            },
        }
        UIManager_sod:show(order_dialog)
    end

    -- ── Replacement showFileDialog ────────────────────────────────────────────
    file_chooser.showFileDialog = function(self_fc, item)
        local g_settings = rawget(_G, "G_reader_settings")
        local home_dir   = g_settings and g_settings:readSetting("home_dir")
        local cur_path   = self_fc.path or ""
        if home_dir then
            local norm_home = home_dir:gsub("/$", "")
            local norm_cur  = cur_path:gsub("/$", "")
            local is_at_or_under_home = norm_cur == norm_home
                or norm_cur:sub(1, #norm_home + 1) == norm_home .. "/"
            if not is_at_or_under_home then
                return orig_showFileDialog(self_fc, item)
            end
        end

        local file                 = item.path
        local is_file              = item.is_file
        local is_not_parent_folder = not item.is_go_up
        local is_home_dir          = (not is_file) and home_dir
            and (file:gsub("/$", "") == home_dir:gsub("/$", ""))

        local function close_dialog()
            UIManager:close(self_fc.file_dialog)
        end

        local function refresh()
            UIManager:nextTick(function()
                self_fc:refreshPath()
            end)
        end

        local dialog_width_factor = 0.7
        local dialog_title, dialog_cover_widget, book_description

        do
            local Screen   = Device.screen
            local SizeR    = require("ui/size")
            local border   = SizeR.border.thin
            local gap      = Screen:scaleBySize(8)
            local dlg_w    = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * dialog_width_factor)
            local avail_w  = dlg_w - 2 * (SizeR.border.window + SizeR.padding.button)
                                   - 2 * (SizeR.padding.default + SizeR.margin.default)
            local cover_max_w = Screen:scaleBySize(90)
            local cover_max_h = Screen:scaleBySize(140)

            local function makeSideBySide(cover_bb, src_w, src_h, sf, title_str, authors_str, series_str_arg, tags_str_arg, pages_str_arg, cover_disposable)
                local rendered_w  = math.floor(src_w * sf)
                local rendered_h  = math.floor(src_h * sf)
                local framed_h    = rendered_h + 2 * border
                local text_col_w  = math.max(avail_w - rendered_w - 2 * border - gap,
                                             Screen:scaleBySize(60))
                local ImageWidget     = require("ui/widget/imagewidget")
                local FrameContainer  = require("ui/widget/container/framecontainer")
                local LeftContainer   = require("ui/widget/container/leftcontainer")
                local HorizontalGroup = require("ui/widget/horizontalgroup")
                local HorizontalSpan  = require("ui/widget/horizontalspan")
                local TextWidget      = require("ui/widget/textwidget")
                local VerticalGroup   = require("ui/widget/verticalgroup")
                local VerticalSpan    = require("ui/widget/verticalspan")
                local Font            = require("ui/font")
                local Blitbuffer      = require("ffi/blitbuffer")
                local Geom            = require("ui/geometry")
                local fs_title   = 20
                local fs_authors = 17
                local fs_tags    = 14
                local vstack = VerticalGroup:new{ align = "left" }
                if title_str then
                    table.insert(vstack, TextWidget:new{
                        text      = title_str,
                        face      = Font:getFace("cfont", fs_title),
                        bold      = true,
                        max_width = text_col_w,
                    })
                end
                -- if authors_str then
                --     table.insert(vstack, VerticalSpan:new{ width = Screen:scaleBySize(2) })
                --     table.insert(vstack, TextWidget:new{
                --         text      = authors_str,
                --         face      = Font:getFace("cfont", fs_authors),
                --         max_width = text_col_w,
                --     })
                -- end
                if series_str_arg then
                    table.insert(vstack, VerticalSpan:new{ width = Screen:scaleBySize(2) })
                    table.insert(vstack, TextWidget:new{
                        text      = series_str_arg,
                        face      = Font:getFace("cfont", fs_authors),
                        fgcolor   = Blitbuffer.COLOR_GRAY_3,
                        max_width = text_col_w,
                    })
                end
                if tags_str_arg and tags_str_arg ~= "" then
                    table.insert(vstack, VerticalSpan:new{ width = Screen:scaleBySize(3) })
                    table.insert(vstack, TextWidget:new{
                        text      = tags_str_arg,
                        face      = Font:getFace("cfont", fs_tags),
                        fgcolor   = Blitbuffer.COLOR_GRAY_3,
                        max_width = text_col_w,
                    })
                end
                if pages_str_arg then
                    table.insert(vstack, VerticalSpan:new{ width = Screen:scaleBySize(3) })
                    table.insert(vstack, TextWidget:new{
                        text      = pages_str_arg,
                        face      = Font:getFace("cfont", fs_tags),
                        fgcolor   = Blitbuffer.COLOR_GRAY_3,
                        max_width = text_col_w,
                    })
                end
                local cover_frame = FrameContainer:new{
                    padding    = 0,
                    bordersize = border,
                    ImageWidget:new{
                        image            = cover_bb,
                        -- Only free the BB when we own it (fresh render). A cached
                        -- cover_bb from BookInfoManager must never be freed here,
                        -- otherwise coverbrowser later re-renders freed pixels.
                        image_disposable = (cover_disposable ~= false),
                        scale_factor     = sf,
                    },
                }

                -- Тап по обкладинці нічого не робить: контейнер лише споживає
                -- жест, щоб він не дійшов до діалогу й не закрив меню.
                local InputContainer2 = require("ui/widget/container/inputcontainer")
                local GestureRange2   = require("ui/gesturerange")
                local cw = rendered_w + 2 * border
                local cover_component = InputContainer2:new{
                    dimen = Geom:new{ w = cw, h = framed_h },
                    ges_events = {
                        TapCover = {
                            GestureRange2:new{
                                ges   = "tap",
                                range = Geom:new{
                                    x = 0, y = 0,
                                    w = Screen:getWidth(),
                                    h = Screen:getHeight(),
                                },
                            },
                        },
                    },
                }
                function cover_component:onTapCover(_, ges)
                    if not self.dimen or not ges or not ges.pos then
                        return false
                    end
                    -- true лише в межах обкладинки; жодної дії не виконуємо.
                    return self.dimen:contains(ges.pos)
                end
                cover_component[1] = cover_frame
                return LeftContainer:new{
                    dimen = Geom:new{ w = avail_w, h = framed_h },
                    HorizontalGroup:new{
                        align = "center",
                        cover_component,
                        HorizontalSpan:new{ width = gap },
                        vstack,
                    },
                }
            end

            local pages_str
            if is_file then
                local ok, BookInfoManager = pcall(require, "bookinfomanager")
                local title_str, authors_str, tags_str_local, series_str_local
                if ok then
                    local bookinfo = BookInfoManager:getBookInfo(file, true)
                    if bookinfo then
                        if not bookinfo.ignore_meta then
                            if bookinfo.title then
                                title_str   = BD.auto(bookinfo.title)
                                authors_str = bookinfo.authors and BD.auto(bookinfo.authors) or nil
                            end
                            if bookinfo.series then
                                local s = BD.auto(bookinfo.series)
                                if bookinfo.series_index then
                                    series_str_local = string.format("#%.4g – %s", bookinfo.series_index, s)
                                else
                                    series_str_local = s
                                end
                            end
                            local ext = file:match("%.([^%.]+)$")
                            tags_str_local = ext and ext:upper() or ""

                            local n_pages = nil
                            local DataStorage = require("datastorage")
                            local util_pc = require("util")
                            local JSON = require("json")
                            local lfs = require("libs/libkoreader-lfs")
                            local pc_path = DataStorage:getSettingsDir() .. "/page_counts.json"

                            if not _G.CachedPageCounts then _G.CachedPageCounts = {} end
                            local cache = _G.CachedPageCounts

                            local pc_mod = lfs.attributes(pc_path, "modification")
                            if pc_mod and cache.mod_time ~= pc_mod then
                                cache.mod_time = pc_mod
                                cache.books_by_name = {}
                                local content = util_pc.readFromFile(pc_path, "r")
                                if content then
                                    local ok_dec, data = pcall(JSON.decode, content)
                                    if ok_dec and data and data.books then
                                        for _, b in ipairs(data.books) do
                                            local norm_rel = b.relative_path:gsub("\\", "/")
                                            local name = norm_rel:match("([^/]+)$") or norm_rel
                                            if not cache.books_by_name[name] then
                                                cache.books_by_name[name] = {}
                                            end
                                            table.insert(cache.books_by_name[name], { path = norm_rel, pages = b.pages })
                                        end
                                    end
                                end
                            end

                            if cache.books_by_name then
                                local norm_file = file:gsub("\\", "/")
                                local name = norm_file:match("([^/]+)$") or norm_file
                                local candidates = cache.books_by_name[name]
                                if candidates then
                                    for _, cand in ipairs(candidates) do
                                        if norm_file:sub(-#cand.path) == cand.path then
                                            n_pages = tonumber(cand.pages)
                                            break
                                        end
                                    end
                                end
                            end

                            if not (n_pages and n_pages > 0) then
                                n_pages = tonumber(bookinfo.pages)
                            end
                            if not (n_pages and n_pages > 0) then
                                local ok_ds, DocSettings = pcall(require, "docsettings")
                                if ok_ds then
                                    pcall(function()
                                        local ds = DocSettings:open(file)
                                        local p = tonumber(ds:readSetting("doc_pages"))
                                        if p and p > 0 then n_pages = p end
                                    end)
                                end
                            end
                            if n_pages and n_pages > 0 then
                                pages_str = n_pages .. " " .. _("сторінок")
                            end
                        end
                        if not bookinfo.ignore_meta and bookinfo.description
                            and bookinfo.description ~= "" then
                            book_description = bookinfo.description
                        end
                        if bookinfo.cover_bb and bookinfo.has_cover
                            and not bookinfo.ignore_cover then
                            local _, _, sf = BookInfoManager.getCachedCoverSize(
                                bookinfo.cover_w, bookinfo.cover_h,
                                cover_max_w, cover_max_h)
                            dialog_cover_widget = makeSideBySide(
                                bookinfo.cover_bb,
                                bookinfo.cover_w, bookinfo.cover_h,
                                sf,
                                title_str or BD.filename(file:match("([^/]+)$")),
                                authors_str,
                                series_str_local,
                                tags_str_local,
                                pages_str,
                                not bookinfo._cached)
                        end
                    end
                end
                local text_str
                if title_str then
                    text_str = title_str
                    -- if authors_str then text_str = text_str .. "\n" .. authors_str end
                    if series_str_local then text_str = text_str .. "\n" .. series_str_local end
                end
                dialog_title = text_str or BD.filename(file:match("([^/]+)$"))
            else
                local name = (file:match("([^/]+)/?$") or file):gsub("/$", "")
                local folder_name_str = BD.directory(name)
                local lfs    = require("libs/libkoreader-lfs")
                local DocReg = require("document/documentregistry")
                local all_book_files = {}
                local function collect_books(dir, depth)
                    if depth > 5 then return end
                    local ok_d, it, obj = pcall(lfs.dir, dir)
                    if not ok_d then return end
                    for fname in it, obj do
                        if fname ~= "." and fname ~= ".." and not fname:match("^%.") then
                            local fpath = dir .. "/" .. fname
                            local mode  = lfs.attributes(fpath, "mode")
                            if mode == "file" and DocReg:hasProvider(fpath) then
                                table.insert(all_book_files, fpath)
                            elseif mode == "directory" then
                                collect_books(fpath, depth + 1)
                            end
                        end
                    end
                end
                collect_books(file, 0)
                table.sort(all_book_files)
                local n_books = #all_book_files
                local folder_count_str = n_books > 0
                    and (n_books == 1 and _("1 книжка") or (tostring(n_books) .. " " .. _("книжок")))
                    or nil
                dialog_title = folder_count_str
                    and (folder_name_str .. "\n" .. folder_count_str)
                    or folder_name_str
                local cover_candidates = { "cover.jpg", "cover.jpeg", "cover.png",
                                           "Cover.jpg", "Cover.jpeg", "Cover.png" }
                local folder_cover_path
                for _, cn in ipairs(cover_candidates) do
                    local cp = file .. "/" .. cn
                    if lfs.attributes(cp, "mode") == "file" then
                        folder_cover_path = cp
                        break
                    end
                end
                if folder_cover_path then
                    local ok_ri, RenderImage = pcall(require, "ui/renderimage")
                    if ok_ri then
                        local cover_bb = RenderImage:renderImageFile(
                            folder_cover_path, false, cover_max_w, cover_max_h)
                        if cover_bb then
                            local src_w = cover_bb:getWidth()
                            local src_h = cover_bb:getHeight()
                            dialog_cover_widget = makeSideBySide(
                                cover_bb, src_w, src_h, 1.0,
                                folder_name_str, folder_count_str, nil, nil, nil)
                        end
                    end
                end
                if not dialog_cover_widget then
                    local ok, BookInfoManager = pcall(require, "bookinfomanager")
                    if ok and #all_book_files > 0 then
                        local covers = {}
                        for _, fpath in ipairs(all_book_files) do
                            local bi = BookInfoManager:getBookInfo(fpath, true)
                            if bi and bi.has_cover and bi.cover_bb
                                    and not bi.ignore_cover then
                                table.insert(covers, { data = bi.cover_bb:copy() })
                                if #covers >= 4 then break end
                            end
                        end
                        if #covers > 0 then
                            local Blitbuffer2      = require("ffi/blitbuffer")
                            local CenterContainer2 = require("ui/widget/container/centercontainer")
                            local FrameContainer2  = require("ui/widget/container/framecontainer")
                            local Font2            = require("ui/font")
                            local Geom2            = require("ui/geometry")
                            local HorizontalGroup2 = require("ui/widget/horizontalgroup")
                            local HorizontalSpan2  = require("ui/widget/horizontalspan")
                            local ImageWidget2     = require("ui/widget/imagewidget")
                            local LeftContainer2   = require("ui/widget/container/leftcontainer")
                            local LineWidget2      = require("ui/widget/linewidget")
                            local TextWidget2      = require("ui/widget/textwidget")
                            local VerticalGroup2   = require("ui/widget/verticalgroup")
                            local VerticalSpan2    = require("ui/widget/verticalspan")
                            local sep     = 1
                            local half_w  = math.floor((cover_max_w - sep) / 2)
                            local half_w2 = cover_max_w - sep - half_w
                            local half_h  = math.floor((cover_max_h - sep) / 2)
                            local half_h2 = cover_max_h - sep - half_h
                            local cell_dims = {
                                { w = half_w,  h = half_h  },
                                { w = half_w2, h = half_h  },
                                { w = half_w,  h = half_h2 },
                                { w = half_w2, h = half_h2 },
                            }
                            local cells = {}
                            for i = 1, 4 do
                                local c  = covers[i]
                                local cd = cell_dims[i]
                                if c then
                                    cells[i] = CenterContainer2:new{
                                        dimen = Geom2:new{ w = cd.w, h = cd.h },
                                        ImageWidget2:new{
                                            image            = c.data,
                                            image_disposable = true,
                                            width            = cd.w,
                                            height           = cd.h,
                                        },
                                    }
                                else
                                    cells[i] = CenterContainer2:new{
                                        dimen = Geom2:new{ w = cd.w, h = cd.h },
                                        VerticalSpan2:new{ width = 1 },
                                    }
                                end
                            end
                            local framed_gallery = FrameContainer2:new{
                                padding    = 0,
                                bordersize = border,
                                width      = cover_max_w + 2 * border,
                                height     = cover_max_h + 2 * border,
                                background = Blitbuffer2.COLOR_LIGHT_GRAY,
                                CenterContainer2:new{
                                    dimen = Geom2:new{ w = cover_max_w, h = cover_max_h },
                                    VerticalGroup2:new{
                                        HorizontalGroup2:new{
                                            cells[1],
                                            LineWidget2:new{
                                                background = Blitbuffer2.COLOR_WHITE,
                                                dimen = Geom2:new{ w = sep, h = half_h },
                                            },
                                            cells[2],
                                        },
                                        LineWidget2:new{
                                            background = Blitbuffer2.COLOR_WHITE,
                                            dimen = Geom2:new{ w = cover_max_w, h = sep },
                                        },
                                        HorizontalGroup2:new{
                                            cells[3],
                                            LineWidget2:new{
                                                background = Blitbuffer2.COLOR_WHITE,
                                                dimen = Geom2:new{ w = sep, h = half_h2 },
                                            },
                                            cells[4],
                                        },
                                    },
                                },
                            }

                            local framed_h   = cover_max_h + 2 * border
                            local text_col_w = math.max(
                                avail_w - cover_max_w - 2 * border - gap,
                                Screen:scaleBySize(60))
                            local vstack = VerticalGroup2:new{ align = "left" }
                            table.insert(vstack, TextWidget2:new{
                                text      = folder_name_str,
                                face      = Font2:getFace("cfont", 20),
                                bold      = true,
                                max_width = text_col_w,
                            })
                            if folder_count_str then
                                table.insert(vstack, VerticalSpan2:new{
                                    width = Screen:scaleBySize(2),
                                })
                                table.insert(vstack, TextWidget2:new{
                                    text      = folder_count_str,
                                    face      = Font2:getFace("cfont", 17),
                                    max_width = text_col_w,
                                })
                            end
                            dialog_cover_widget = LeftContainer2:new{
                                dimen = Geom2:new{ w = avail_w, h = framed_h },
                                HorizontalGroup2:new{
                                    align = "top",
                                    framed_gallery,
                                    HorizontalSpan2:new{ width = gap },
                                    vstack,
                                },
                            }
                        end
                    end
                end
            end

            if not dialog_cover_widget then
                local Blitbuffer2      = require("ffi/blitbuffer")
                local CenterContainer2 = require("ui/widget/container/centercontainer")
                local Font2            = require("ui/font")
                local FrameContainer2  = require("ui/widget/container/framecontainer")
                local Geom2            = require("ui/geometry")
                local HorizontalGroup2 = require("ui/widget/horizontalgroup")
                local HorizontalSpan2  = require("ui/widget/horizontalspan")
                local LeftContainer2   = require("ui/widget/container/leftcontainer")
                local TextWidget2      = require("ui/widget/textwidget")
                local VerticalGroup2   = require("ui/widget/verticalgroup")
                local VerticalSpan2    = require("ui/widget/verticalspan")

                local ph_w    = cover_max_w
                local ph_h    = cover_max_h
                local framed_h = ph_h + 2 * border
                local Widget2  = require("ui/widget/widget")
                local ph_frame = FrameContainer2:new{
                    padding    = 0,
                    bordersize = border,
                    background = Blitbuffer2.COLOR_LIGHT_GRAY,
                    Widget2:new{ dimen = Geom2:new{ w = ph_w, h = ph_h } },
                }

                local text_col_w = math.max(
                    avail_w - ph_w - 2 * border - gap,
                    Screen:scaleBySize(60))
                local vstack = VerticalGroup2:new{ align = "left" }
                local title_line, sub_line = dialog_title, nil
                if dialog_title then
                    local nl = dialog_title:find("\n")
                    if nl then
                        title_line = dialog_title:sub(1, nl - 1)
                        sub_line   = dialog_title:sub(nl + 1)
                    end
                end
                if title_line then
                    table.insert(vstack, TextWidget2:new{
                        text      = title_line,
                        face      = Font2:getFace("cfont", 20),
                        bold      = true,
                        max_width = text_col_w,
                    })
                end
                if sub_line then
                    table.insert(vstack, VerticalSpan2:new{ width = Screen:scaleBySize(2) })
                    table.insert(vstack, TextWidget2:new{
                        text      = sub_line,
                        face      = Font2:getFace("cfont", 17),
                        max_width = text_col_w,
                    })
                end
                if pages_str then
                    table.insert(vstack, VerticalSpan2:new{ width = Screen:scaleBySize(3) })
                    table.insert(vstack, TextWidget2:new{
                        text      = pages_str,
                        face      = Font2:getFace("cfont", 14),
                        fgcolor   = Blitbuffer2.COLOR_GRAY_3,
                        max_width = text_col_w,
                    })
                end
                dialog_cover_widget = LeftContainer2:new{
                    dimen = Geom2:new{ w = avail_w, h = framed_h },
                    HorizontalGroup2:new{
                        align = "top",
                        ph_frame,
                        HorizontalSpan2:new{ width = gap },
                        vstack,
                    },
                }
            end
        end

        -- ── Edit submenu ──────────────────────────────────────────────────────
        local function showEditSubmenu()
            close_dialog()
            local edit_dialog

            if is_home_dir then
                edit_dialog = ButtonDialog:new{
                    buttons = {
                        {{
                            text     = "\u{F0192}  " .. C_("File", "Paste"),
                            align    = "left",
                            enabled  = file_manager.clipboard and true or false,
                            callback = function()
                                UIManager:close(edit_dialog)
                                file_manager:pasteFileFromClipboard(file)
                            end,
                        }},
                    },
                }
                UIManager:show(edit_dialog)
                return
            end

            local edit_buttons = {
                {
                    {
                        text     = "\u{F0489}  " .. _("Множинний вибір"),
                        align    = "left",
                        callback = function()
                            UIManager:close(edit_dialog)
                            file_manager:onToggleSelectMode()
                            if is_file then
                                file_manager.selected_files[file] = true
                                item.dim = true
                                self_fc:updateItems(1, true)
                            end
                        end,
                    },
                },
                {
                    {
                        text     = "\u{F0190}  " .. _("Вирізати"),
                        align    = "left",
                        enabled  = is_not_parent_folder,
                        callback = function()
                            UIManager:close(edit_dialog)
                            file_manager:cutFile(file)
                        end,
                    },
                },
                {
                    {
                        text     = "\u{F018F}  " .. C_("File", "Copy"),
                        align    = "left",
                        enabled  = is_not_parent_folder,
                        callback = function()
                            UIManager:close(edit_dialog)
                            file_manager:copyFile(file)
                        end,
                    },
                },
                {
                    {
                        text     = "\u{F0192}  " .. C_("File", "Paste"),
                        align    = "left",
                        enabled  = file_manager.clipboard and true or false,
                        callback = function()
                            UIManager:close(edit_dialog)
                            file_manager:pasteFileFromClipboard(file)
                        end,
                    },
                },
                {
                    {
                        text     = "\u{F0156}  " .. _("Видалити"),
                        align    = "left",
                        enabled  = is_not_parent_folder,
                        callback = function()
                            UIManager:close(edit_dialog)
                            file_manager:showDeleteFileDialog(file, refresh)
                        end,
                    },
                }
            }

            edit_dialog = ButtonDialog:new{
                buttons = edit_buttons,
            }
            UIManager:show(edit_dialog)
        end

        -- ── Main dialog buttons ───────────────────────────────────────────────
        local buttons = {}

        if is_file and is_not_parent_folder and book_description then
            table.insert(buttons, {
                {
                    text     = "\u{F09ED}  " .. _("Описання"),
                    align    = "left",
                    callback = function()
                        close_dialog()
                        local util       = require("util")
                        local TextViewer = require("ui/widget/textviewer")
                        UIManager:show(TextViewer:new{
                            title     = _("Description:"),
                            text      = util.htmlToPlainTextIfHtml(book_description),
                            text_type = "book_info",
                        })
                    end,
                },
            })
        end

        if is_not_parent_folder and not is_home_dir then
            table.insert(buttons, {
                {
                    text     = "\u{F0CB6}  " .. _("Перейменувати"),
                    align    = "left",
                    callback = function()
                        close_dialog()
                        file_manager:showRenameFileDialog(file, is_file)
                    end,
                },
            })
        end

        if item._is_current_dir then
            table.insert(buttons, {
                {
                    text     = "\u{F0B9D}  " .. _("Нова папка"),
                    align    = "left",
                    callback = function()
                        close_dialog()
                        file_manager:createFolder()
                    end,
                },
            })
        end

        if is_file and is_not_parent_folder then
            table.insert(buttons, {
                {
                    text     = "\u{F0B64}  " .. _("Стан читання  ▶"),
                    align    = "left",
                    callback = function()
                        close_dialog()
                        local filemanagerutil = require("apps/filemanager/filemanagerutil")
                        local BookList        = require("ui/widget/booklist")
                        local DocSettings     = require("docsettings")
                        local doc_settings    = DocSettings:open(file)
                        local summary         = doc_settings:readSetting("summary") or {}
                        local current_status  = summary.status
                        local is_unread       = not current_status or current_status == ""
                        local status_dialog

                        local function setStatus(to_status)
                            if to_status == nil then
                                summary.status = nil
                                doc_settings:delSetting("percent_finished")
                                doc_settings:delSetting("last_page")
                                doc_settings:delSetting("last_xpointer")
                                BookList.setBookInfoCacheProperty(file, "percent_finished", nil)
                            else
                                summary.status = to_status
                            end
                            filemanagerutil.saveSummary(doc_settings, summary)
                            BookList.setBookInfoCacheProperty(file, "status", to_status)
                            UIManager:close(status_dialog)
                            refresh()
                        end

                        local function statusBtn(icon, label, to_status)
                            local is_cur = (to_status == nil and is_unread)
                                or (to_status ~= nil and current_status == to_status)
                            return {{
                                text     = icon .. "  " .. label .. (is_cur and "  \u{2713}" or ""),
                                align    = "left",
                                enabled  = not is_cur,
                                callback = function() setStatus(to_status) end,
                            }}
                        end

                        status_dialog = ButtonDialog:new{
                            title       = _("Read status"),
                            title_align = "center",
                            buttons     = {
                                statusBtn("\u{F0B64}", _("Непрочитано"),      nil),
                                statusBtn("\u{F0B63}", _("Читаю"),     "reading"),
                                statusBtn("\u{F0150}", _("Призупинено"),  "abandoned"),
                                statusBtn("\u{F012C}", _("Прочитано"),    "complete"),
                            },
                        }
                        UIManager:show(status_dialog)
                    end,
                },
            })
        end

        -- ── Display mode submenu (current dir only) ───────────────────────────
        if item._is_current_dir then
            local function showViewSubmenu()
                close_dialog()
                local ok_fm, FM = pcall(require, "apps/filemanager/filemanager")
                local fm          = ok_fm and FM and FM.instance
                local ok_bim, bim = pcall(require, "bookinfomanager")
                local cur_mode
                if ok_bim and bim then
                    local ok3, m = pcall(function()
                        return bim:getSetting("filemanager_display_mode")
                    end)
                    if ok3 then cur_mode = m end
                end
                local function apply_mode(mode)
                    if fm and type(fm.onSetDisplayMode) == "function" then
                        pcall(fm.onSetDisplayMode, fm, mode)
                    elseif ok_bim and bim then
                        pcall(bim.saveSetting, bim, "filemanager_display_mode", mode)
                    end
                end
                local view_dialog
                local function viewBtn(label, icon, mode)
                    local active = cur_mode == mode
                    return {{
                        text     = icon .. "  " .. label .. (active and "  \u{2713}" or ""),
                        align    = "left",
                        enabled  = not active,
                        callback = function()
                            UIManager:close(view_dialog)
                            apply_mode(mode)
                        end,
                    }}
                end
            end
        end

        table.insert(buttons, {
            {
                text     = "\u{F062E}  " .. _("Редагувати  ▶"),
                align    = "left",
                callback = showEditSubmenu,
            },
        })

        if is_file then
            local filemanagerutil2 = require("apps/filemanager/filemanagerutil")
            local BookList2        = require("ui/widget/booklist")
            local been_opened2     = BookList2.hasBookBeenOpened(file)
            if been_opened2 then
                local doc_settings_or_file2 = BookList2.getDocSettings(file)
                local function close_dialog_refresh_callback2()
                    close_dialog()
                    refresh()
                end
                local reset_btn = filemanagerutil2.genResetSettingsButton(
                    doc_settings_or_file2, close_dialog_refresh_callback2)
                if reset_btn then
					reset_btn.text = "\u{F0453}  " .. reset_btn.text 
                    reset_btn.align = "left"
                    table.insert(buttons, { reset_btn })
                end
            end
        end

        local dlg_title = dialog_cover_widget and "" or dialog_title
		local _dialog = ButtonDialog:new{
			width_factor   = dialog_width_factor,
			title          = dlg_title ~= "" and dlg_title or nil,
			title_align    = "center",
			buttons        = buttons,
			_added_widgets = dialog_cover_widget and { dialog_cover_widget } or nil,
		}

		-- Проковтуємо hold_release та перший tap щоб вони не потрапили в меню
		local _swallow_until = UIManager:getTime() + 0.35
		local _orig_onTap    = _dialog.onTap
		function _dialog:onTap(arg, ges)
			if UIManager:getTime() < _swallow_until then return true end
			if _orig_onTap then return _orig_onTap(self, arg, ges) end
		end
		local _orig_onTapClose = _dialog.onTapClose
		function _dialog:onTapClose(arg, ges)
			if UIManager:getTime() < _swallow_until then return true end
			if _orig_onTapClose then return _orig_onTapClose(self, arg, ges) end
		end
		local _orig_onHoldRelease = _dialog.onHoldRelease
		function _dialog:onHoldRelease(arg, ges)
			if UIManager:getTime() < _swallow_until then return true end
			if _orig_onHoldRelease then return _orig_onHoldRelease(self, arg, ges) end
		end

		self_fc.file_dialog = _dialog
		UIManager:nextTick(function()
			UIManager:show(self_fc.file_dialog)
		end)
		return true
    end

    -- ── Blank-space hold → current-folder context menu ────────────────────────
    if Device:isTouchDevice() then
        local GestureRange_bh = require("ui/gesturerange")
        local Geom_bh         = require("ui/geometry")
        if not file_chooser.ges_events then
            file_chooser.ges_events = {}
        end
        file_chooser.ges_events.StandaloneBlankHold = {
            GestureRange_bh:new{
                ges   = "hold",
                range = Geom_bh:new{
                    x = 0, y = 0,
                    w = Device.screen:getWidth(),
                    h = Device.screen:getHeight(),
                },
            },
        }
        function file_chooser:onStandaloneBlankHold(arg, ges)
            local g_settings_bh = rawget(_G, "G_reader_settings")
            local home_dir_bh   = g_settings_bh and g_settings_bh:readSetting("home_dir")
            local cur_path_bh   = self.path or ""
            if home_dir_bh then
                local norm_home = home_dir_bh:gsub("/$", "")
                local norm_cur  = cur_path_bh:gsub("/$", "")
                local at_or_under = norm_cur == norm_home
                    or norm_cur:sub(1, #norm_home + 1) == norm_home .. "/"
                if not at_or_under then return false end
            end
            local ffiUtil_bh = require("ffi/util")
            local cur_real   = ffiUtil_bh.realpath(cur_path_bh) or cur_path_bh
            self:showFileDialog({
                path            = cur_real,
                is_file         = false,
                is_go_up        = false,
                text            = ffiUtil_bh.basename(cur_real),
                bidi_wrap_func  = BD.directory,
                _is_current_dir = true,
            })
            return true
        end
    end
end
-- ── Patch FileManager.getPlusDialogButtons (Multi-select menu) ────────────────
local ConfirmBox = require("ui/widget/confirmbox")
local orig_getPlusDialogButtons = FileManager.getPlusDialogButtons

FileManager.getPlusDialogButtons = function(self)
    -- ── Звичайне меню (без мультивиділення) ──────────────────────────────────
    if not self.selected_files then
        local filemanagerutil = require("apps/filemanager/filemanagerutil")
        local folder = self.file_chooser.path

        local function close_dialog()
            UIManager:close(self.plus_dialog)
        end
        local function refresh_titlebar()
            if self.updateTitleBarPath then
                self:updateTitleBarPath(folder)
            end
        end

        local title = BD.dirpath(filemanagerutil.abbreviate(folder))
        local buttons = {}

        -- Множинний вибір
        table.insert(buttons, {
            {
                text     = "\u{F0489}   " .. _("Множинний вибір"),
                align    = "left",
                callback = function()
                    close_dialog()
                    self:onToggleSelectMode()
                end,
            },
        })
        -- Нова папка
        table.insert(buttons, {
            {
                text     = "\u{F0B9D}   " .. _("Нова папка"),
                align    = "left",
                callback = function()
                    close_dialog()
                    self:createFolder()
                end,
            },
        })
        -- Вставити
        table.insert(buttons, {
            {
                text     = "\u{F0192}   " .. C_("File", "Paste"),
                align    = "left",
                enabled  = self.clipboard and true or false,
                callback = function()
                    close_dialog()
                    self:pasteFileFromClipboard()
                end,
            },
        })
        -- Встановити як HOME
        table.insert(buttons, {
            {
                text     = "\u{F0812}   " .. _("Встановити як HOME"),
                align    = "left",
                callback = function()
                    close_dialog()
                    self:setHome()
                end,
            },
        })
        -- Перейти до HOME
        table.insert(buttons, {
            {
                text     = "\u{F02DC}   " .. _("Перейти до HOME"),
                align    = "left",
                callback = function()
                    close_dialog()
                    self:onHome()
                end,
            },
        })
        -- Відкрити випадковий документ
        table.insert(buttons, {
            {
                text     = "\u{F049D}   " .. _("Випадковий документ"),
                align    = "left",
                callback = function()
                    close_dialog()
                    self:openRandomFile(folder, false)
                end,
                hold_callback = function()
                    close_dialog()
                    self:openRandomFile(folder, true)
                end,
            },
        })
        -- Ярлики папок
        if self.folder_shortcuts then
            local show_btn = self.folder_shortcuts:genShowFolderShortcutsButton(close_dialog)
            if show_btn then
                show_btn.text  = "\u{F024B}   " .. (show_btn.text or _("Ярлики папок"))
                show_btn.align = "left"
                table.insert(buttons, { show_btn })
            end
            local sc_btn = self.folder_shortcuts:genAddRemoveShortcutButton(folder, close_dialog, refresh_titlebar)
            if sc_btn then
                sc_btn.text  = "\u{F0318}   " .. (sc_btn.text or _("Додати/Видалити ярлик"))
                sc_btn.align = "left"
                table.insert(buttons, { sc_btn })
            end
        end
        -- Перемикання на SD-картку (умовно)
        if Device:hasExternalSD() then
            table.insert(buttons, {
                {
                    text_func = function()
                        return Device:isValidPath(folder)
                            and ("\u{F0479}   " .. _("Перейти на SD-картку"))
                            or  ("\u{F0479}   " .. _("Перейти на внутрішню пам'ять"))
                    end,
                    align    = "left",
                    callback = function()
                        close_dialog()
                        if Device:isValidPath(folder) then
                            local ok_sd, sd_path = Device:hasExternalSD()
                            if ok_sd then
                                self.file_chooser:changeToPath(sd_path)
                            end
                        else
                            self.file_chooser:changeToPath(Device.home_dir)
                        end
                    end,
                },
            })
        end
        -- Імпорт файлів (умовно)
        if Device:canImportFiles() then
            table.insert(buttons, {
                {
                    text     = "\u{F0120}   " .. _("Імпортувати файли сюди"),
                    align    = "left",
                    enabled  = Device:isValidPath(folder),
                    callback = function()
                        close_dialog()
                        Device.importFile(folder)
                    end,
                },
            })
        end
        -- Оновити інформацію про книги (умовно)
        if self.coverbrowser then
            local extract_btn = self.coverbrowser:genExtractBookInfoButton(close_dialog)
            if extract_btn then
                if type(extract_btn) == "table" and extract_btn[1] then
                    -- extract_btn is a row
                    local btn = extract_btn[1]
                    btn.text  = "\u{F0453}   " .. (btn.text or _("Оновити інформацію"))
                    btn.align = "left"
                    table.insert(buttons, extract_btn)
                end
            end
        end

        return title, buttons
    end

    local util    = require("util")
    local ffiUtil = require("ffi/util")
    local T       = ffiUtil.template
    local N_      = _.ngettext

    local select_count    = util.tableSize(self.selected_files)
    local actions_enabled = select_count > 0
    local title = actions_enabled and T(N_("1 файл вибрано", "%1 файлів вибрано", select_count), select_count)
        or _("Жодного файлу не вибрано")

    local function close_dialog()
        UIManager:close(self.plus_dialog)
    end

    local buttons = {}

    -- ── Основні дії ───────────────────────────────────────────────────────────
    table.insert(buttons, {
        {
            text     = "\u{F0156}   " .. _("Видалити"),
            align    = "left",
            enabled  = actions_enabled,
            callback = function()
                UIManager:show(ConfirmBox:new{
                    text = _("Видалити вибоаний файл?\nВін буде видалений назавжди."),
                    ok_text = _("Видалити"),
                    ok_callback = function()
                        close_dialog()
                        self:deleteSelectedFiles()
                    end,
                })
            end,
        },
    })
    table.insert(buttons, {
        {
            text     = "\u{F01BE}   " .. _("Перемістити"),
            align    = "left",
            enabled  = actions_enabled,
            callback = function()
                self.cutfile = true
                self:showCopyMoveSelectedFilesDialog(close_dialog)
            end,
        },
    })
    table.insert(buttons, {
        {
            text     = "\u{F018F}   " .. _("Копіювати"),
            align    = "left",
            enabled  = actions_enabled,
            callback = function()
                self.cutfile = false
                self:showCopyMoveSelectedFilesDialog(close_dialog)
            end,
        },
    })

    -- ── Метадані та статус ────────────────────────────────────────────────────
    table.insert(buttons, {
        {
            text     = "\u{F0B64}   " .. _("Статус читання ▶"),
            align    = "left",
            enabled  = actions_enabled,
            callback = function()
                close_dialog()
                local status_dlg
                local function setBatchStatus(to_status)
                    local DocSettings     = require("docsettings")
                    local BookList        = require("ui/widget/booklist")
                    local filemanagerutil = require("apps/filemanager/filemanagerutil")
                    for f in pairs(self.selected_files) do
                        local ds = DocSettings:open(f)
                        local summary = ds:readSetting("summary") or {}
                        if to_status == nil then
                            summary.status = nil
                            ds:delSetting("percent_finished")
                            ds:delSetting("last_page")
                            ds:delSetting("last_xpointer")
                        else
                            summary.status = to_status
                        end
                        filemanagerutil.saveSummary(ds, summary)
                        BookList.setBookInfoCacheProperty(f, "status", to_status)
                    end
                    UIManager:close(status_dlg)
                    self:onToggleSelectMode(true)
                end
                local function sBtn(icon, label, st)
                    return {{ text = icon .. "   " .. label, align = "left", callback = function() setBatchStatus(st) end }}
                end
                status_dlg = ButtonDialog:new{
                    title       = _("Стан читання"),
                    title_align = "center",
                    buttons     = {
                        sBtn("\u{F0B64}", _("Непрочитано"),      nil),
                        sBtn("\u{F0B63}", _("Читаю"),      "reading"),
                        sBtn("\u{F0150}", _("Призупинено"),   "abandoned"),
                        sBtn("\u{F012C}", _("Прочитано"),     "complete"),
                    },
                }
                UIManager:show(status_dlg)
            end,
        },
    })

    table.insert(buttons, {
        {
            text     = "\u{F0453}   " .. _("Скинути"),
            align    = "left",
            enabled  = actions_enabled,
            callback = function()
                close_dialog()
                local DocSettings = require("docsettings")
                local BookList    = require("ui/widget/booklist")
                for f in pairs(self.selected_files) do
                    DocSettings:open(f):purge()
                    BookList.resetBookInfoCache(f)
                end
                self:onToggleSelectMode(true)
            end,
        },
    })

    -- ── Керування виділенням ──────────────────────────────────────────────────
    table.insert(buttons, {
        {
            text     = "\u{F0A26}   " .. _("Вибрати все"),
            align    = "left",
            callback = function()
                close_dialog()
                self.file_chooser:selectAllFilesInFolder(true)
            end,
        },
    })
    table.insert(buttons, {
        {
            text     = "\u{F0A27}   " .. _("Зняти вибір"),
            align    = "left",
            enabled  = actions_enabled,
            callback = function()
                close_dialog()
                for f in pairs(self.selected_files) do self.selected_files[f] = nil end
                self.file_chooser:selectAllFilesInFolder(false)
            end,
        },
    })
    table.insert(buttons, {
        {
            text     = "\u{F00A4}   " .. _(" Список вибраних файлів"),
            align    = "left",
            enabled  = actions_enabled,
            callback = function()
                close_dialog()
                self:showSelectedFilesList()
            end,
        },
    })
    table.insert(buttons, {
        {
            text     = "\u{F0153}   " .. _("Вихід з режиму виділення"),
            align    = "left",
            callback = function()
                close_dialog()
                self:onToggleSelectMode()
            end,
        },
    })

    -- ── Додатково ─────────────────────────────────────────────────────────────
    table.insert(buttons, {
        {
            text     = "\u{F0B9D}   " .. _("Нова папка"),
            align    = "left",
            callback = function()
                close_dialog()
                self:createFolder()
            end,
        },
    })

    return title, buttons
end