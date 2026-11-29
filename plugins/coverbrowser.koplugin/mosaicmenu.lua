-- v1.16 coverbrowser.koplugin/mosaicmenu.lua:
--   * fix: a folder tile rescans for its first book when the cached path is
--     gone from disk. The cached first book is validated against the folder
--     mtime carried by the parent's listing, and that listing stays cached when
--     only the child folder changes - so after deleting the first book the tile
--     rebuilt the old cover from the dead book's DB row until "Refresh content".
-- v1.15 coverbrowser.koplugin/mosaicmenu.lua:
--   * fix: the fade of a finished book is lightened on a *copy* of
--     bookinfo.cover_bb, never in place. That bitmap is shared through
--     BookInfoManager's memory cache with folder tiles (their key has no fade
--     component) and the context-menu preview; mutating it leaked the fade into
--     faces built later under a non-faded key, so a book marked unread (and its
--     folder) kept a lightened night face - which, being inverted, looked
--     dimmed. The _mosaic_faded flag that guarded the in-place pass is gone.
-- v1.14 coverbrowser.koplugin/mosaicmenu.lua:
--   * the "reading" corner mark is painted only when reading_mark is on
--     (finished/abandoned marks stay visible); the focus underline follows
--     focus_underline. Replaces 2-disable-reading-mark.lua and
--     2-browser-hide-underline.lua.
-- v1.13 coverbrowser.koplugin/mosaicmenu.lua:
--   * fix: the percent-finished badge is drawn by the live widget tree again. Its
--     cached text patch was opaque, so it painted a white box inside the icon's
--     light-grey tag. The series badge keeps its patch (that one *is* a flat
--     white rectangle, so the patch is pixel-identical).
-- v1.12 coverbrowser.koplugin/mosaicmenu.lua:
--   * the pre-rendered corner patches are 8bpp alpha bitmaps, i.e. they are only
--     used when the framebuffer itself is BB8 (the e-ink devices); on colour
--     screens (emulator, colour panels) the previous per-row painting is used,
--     which is framebuffer-type agnostic.
-- v1.11 coverbrowser.koplugin/mosaicmenu.lua:
--   * rounded corners are drawn from four pre-rendered alpha patches (4 blits)
--     instead of ~96 one-pixel paintRect() runs per tile per repaint (~1.2 ms).
--   * the "%" and "#N" badges are rendered once per label and cached as small
--     bitmaps: TextWidget re-shapes its text on every paintTo (~1-1.5 ms each).
-- v1.10 coverbrowser.koplugin/mosaicmenu.lua:
--   * per-build settings snapshot (CoverMenu.getSettings) instead of 6-8
--     SQLite-backed getSetting() calls per tile, and no per-tile call at all in
--     paintTo, which runs for every visible tile on every repaint.
--   * paintCoverEffects() is a file-level function: a repaint no longer
--     allocates a closure for the pcall.
--   * folder tiles pass the directory mtime they already have in the listing,
--     so getFirstBookInDirectory() no longer stats the folder (and the cached
--     first book) again.
-- v1.9 coverbrowser.koplugin/mosaicmenu.lua:
--   * night mode: cached faces are painted as icons (ImageWidget skips its own
--     night-mode inversion for them), so the inversion is now baked into the
--     stored bitmap and the mode is part of the face key. Fixes covers that
--     appeared inverted (negative) in night mode.
-- v1.8 coverbrowser.koplugin/mosaicmenu.lua:
--   * fix in prefetchFace(): BookList.getBookInfo(file) is static, so the old
--     pcall(self.getBookInfo, self, path) passed the menu as the file name; the
--     status check never matched a finished book, and prefetch always built the
--     non-faded face (which update() then rebuilt on display).
-- v1.7 coverbrowser.koplugin/mosaicmenu.lua:
--   * prefetchFace() now also builds the *faded* face of finished books: the
--     lighten pass is applied to a copy of the shared cover blitbuffer (never
--     in place) before scaling, so a prefetched face is identical to the one
--     update() builds, and turning the effect off no longer needs a cache purge
--     for freshly built faces.
--   * the series badge reuses the bookinfo row that update() already read
--     instead of issuing a second getBookInfo() per tile (one extra SQL read
--     per file tile, ~1-2 ms cold).
--   * the fade setting is read once per tile build instead of up to twice, and
--     _buildFolderCoverFace() no longer re-reads the strips flag that
--     _folderCoverGeometry() has just read.
-- v1.6 coverbrowser.koplugin/mosaicmenu.lua:
--   * file tiles use the same scaled-cover cache as folders (RAM + disk): a
--     hit skips the DB cover blob decode, the scaling and the per-paint
--     dithering; the key includes the fade state.
--   * software dithering is applied once when a face is built (the PW11 has
--     no HW dithering), so paintTo is a plain blit; rounded-corner border arcs
--     are painted as one run per row instead of one paintRect per pixel.
--   * prefetchFace(): builds the next page's file faces in idle.
--   * folder faces use a v3 probe key that includes the dither state.
-- v1.5 coverbrowser.koplugin/mosaicmenu.lua:
--   * folder tiles validate a cached face with one lfs.attributes() of the
--     first book instead of reading its SQLite row: the face key is now the
--     first book + tile box, and the mtime lives next to the cached bitmap.
-- v1.4 coverbrowser.koplugin/mosaicmenu.lua:
--   * reverted the composed-tile snapshot: a full tile is theme-dependent
--     (in the emulator's software night mode it inverted as one image, unlike
--     the live widget tree), so only the scaled cover is cached now and the
--     frame / count badge / strips / rounded corners are live widgets again.
--   * the cache key is limited to the cover identity and the target box.
-- v1.3 coverbrowser.koplugin/mosaicmenu.lua:
--   * fix: the baked rounded-corner border called
--     paintRoundCornerBorderArcs() without the corner radius, so COLOR_BLACK
--     landed in the `bsz` slot ("arithmetic on 'number' and 'struct Color8'").
--     The pcall fallback kept rendering, but every folder face was rebuilt and
--     logged a warning; the cache never warmed up.
-- v1.2 coverbrowser.koplugin/mosaicmenu.lua:
--   * folder-cover tiles are composited once into a tile-sized blitbuffer and
--     reused through facecache.lua: no ImageWidget scaling, no TextWidget
--     layout and no widget-tree build on every page turn (~10-15 ms/folder).
--   * rounded corners are baked into the cached tile, so paintTo() no longer
--     repaints the corner masks for folder covers.
--   * the cover geometry is kept as a plain {x, y, w, h, bordersize} table, so
--     collection marks / description hints stay anchored without the original
--     widget tree.
-- v1.1 coverbrowser.koplugin/mosaicmenu.lua:
--   * mem-cache aware: never free() a shared cover blitbuffer.
-- v1.0 coverbrowser.koplugin/mosaicmenu.lua:
--   * folder-cover "face": circular book-count badge, decorative strips,
--     selectable border preset (ported from 2-browser-folder-cover)
--   * removed obsolete bottom "folder badge" bar
--   * folder-cover frames anchored for paintTo effects (Rounded corners)
local BD = require("ui/bidi")
local Blitbuffer = require("ffi/blitbuffer")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local ProgressWidget = require("ui/widget/progresswidget")
local ReadCollection = require("readcollection")
local RenderImage = require("ui/renderimage")
local RightContainer = require("ui/widget/container/rightcontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UnderlineContainer = require("ui/widget/container/underlinecontainer")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local Screen = Device.screen
local T = require("ffi/util").template
local getMenuText = require("ui/widget/menu").getMenuText

local BookInfoManager = require("bookinfomanager")
local CoverMenu = require("covermenu")
local FaceCache = require("facecache")
local lfs = require("libs/libkoreader-lfs")

-- Here is the specific UI implementation for "mosaic" display modes
-- (see covermenu.lua for the generic code)

-- We will show a rotated dogear at bottom right corner of cover widget for
-- opened files (the dogear will make it look like a "used book")
-- The ImageWidget will be created when we know the available height (and
-- recreated if height changes)
local corner_mark_size
local corner_mark
local reading_mark
local abandoned_mark
local complete_mark
local collection_mark
local progress_widget

-- ==================== Folder cover face decoration ====================
-- Native port of the *visual* parts of the external "2-browser-folder-cover"
-- patch: circular book-count badge, two decorative spine strips and a
-- selectable frame border for folder covers. Toggled from the plugin's
-- "Folder covers in mosaic mode" submenu (see BookInfoManager helpers in
-- main.lua / bookinfomanager.lua).
local FOLDER_STRIP = {
    thick = Screen:scaleBySize(2.5),
    margin = Size.line.medium,
    width = 0.90,
    color_top = Blitbuffer.COLOR_GRAY_6,    -- upper (shorter) strip
    color_bottom = Blitbuffer.COLOR_GRAY_4, -- lower (longer) strip
}
local FOLDER_BORDER_PRESETS = {
    thin   = 1,
    normal = 2,
    thick  = 3,
}
local FOLDER_BADGE_MARGIN = Screen:scaleBySize(8)
local FOLDER_BADGE_FONT_SIZE = 13
local FOLDER_BADGE_TEXT_PAD = Screen:scaleBySize(-2)

-- The folder tile's "mandatory" text holds counts like "2 ▾ 5 ▾"; we only
-- want the number of *items* (the last number), as in the folder-cover patch.
local function getFolderItemCount(mandatory)
    local count
    if mandatory then
        for token in mandatory:gmatch("%d+") do
            count = tonumber(token)
        end
    end
    return count or 0
end

-- ==================== Cover visual effects ====================
-- Native (non-userpatch) implementation of the effects formerly provided by
-- the external "2-merged_cover" patch: rounded corners on covers, fading of
-- finished books, a "% read" badge, and a series-number badge.
-- All of them are individually toggleable via BookInfoManager settings
-- (see BookInfoManager:isMosaicRoundedCornersEnabled() and friends), and
-- they are computed/painted directly as part of MosaicMenuItem, so they
-- work seamlessly with the cover cache and its background prefetching
-- (CoverMenu.schedulePrefetch / BookInfoManager:isPrefetchCacheEnabled()):
-- prefetched covers are already fully decoded and cached by the time an
-- item is built here, so the effects below apply instantly, without any
-- extra I/O or extraction work of their own.

local corner_radius = Screen:scaleBySize(8)
local fading_amount = 0.5 -- 0 (no fade) .. 1 (fully white)

local percent_text_size = 0.28
local percent_move_on_x = 5
local percent_move_on_y = -1
local percent_badge_w   = 51
local percent_badge_h   = 30
local percent_bump_up   = 1

local series_badge_w      = 30
local series_badge_h      = 18
local series_pos_x        = 0
local series_pos_y        = 20
local series_font_size    = 5.5

-- rounded corners: per-row cut widths for the white corner masks
local ROUNDCORNER_MASK_CACHE = {}
local function getRoundCornerMaskCuts(r)
    if ROUNDCORNER_MASK_CACHE[r] then return ROUNDCORNER_MASK_CACHE[r] end
    local cuts = {}
    for j = 0, r - 1 do
        local inner = math.sqrt(r * r - (r - j) * (r - j))
        cuts[j] = math.ceil(r - inner)
    end
    ROUNDCORNER_MASK_CACHE[r] = cuts
    return cuts
end

-- rounded corners: one horizontal run per row of the border arc. Painting one
-- paintRect per pixel (the old version) cost ~370 C calls per tile on the PW11.
local ROUNDCORNER_BORDER_CACHE = {}
local function getRoundCornerBorderRuns(r, bsz)
    if not ROUNDCORNER_BORDER_CACHE[r] then ROUNDCORNER_BORDER_CACHE[r] = {} end
    if ROUNDCORNER_BORDER_CACHE[r][bsz] then return ROUNDCORNER_BORDER_CACHE[r][bsz] end
    local runs = {}
    local r_outer = r
    local r_inner = r - bsz
    for j = 0, r - 1 do
        local c0, c1
        for c = 0, r - 1 do
            local dx   = r - c - 0.5
            local dy   = r - j - 0.5
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist >= r_inner and dist <= r_outer then
                if not c0 then
                    c0, c1 = c, c
                else
                    c1 = c
                end
            end
        end
        if c0 then
            runs[#runs + 1] = { j = j, c0 = c0, c1 = c1 }
        end
    end
    ROUNDCORNER_BORDER_CACHE[r][bsz] = runs
    return runs
end

local function paintRoundCornerMasks(bb, tx, ty, tw, th, r)
    local cuts = getRoundCornerMaskCuts(r)
    for j = 0, r - 1 do
        local cut = cuts[j]
        if cut > 0 then
            bb:paintRect(tx,            ty + j,          cut, 1, Blitbuffer.COLOR_WHITE)
            bb:paintRect(tx + tw - cut, ty + j,          cut, 1, Blitbuffer.COLOR_WHITE)
            bb:paintRect(tx,            ty + th - 1 - j, cut, 1, Blitbuffer.COLOR_WHITE)
            bb:paintRect(tx + tw - cut, ty + th - 1 - j, cut, 1, Blitbuffer.COLOR_WHITE)
        end
    end
end

local function paintRoundCornerBorderArcs(bb, tx, ty, tw, th, r, bsz, color)
    local runs = getRoundCornerBorderRuns(r, bsz)
    for i = 1, #runs do
        local run = runs[i]
        local j, c0 = run.j, run.c0
        local c1 = run.c1
        local w = c1 - c0 + 1
        bb:paintRect(tx + c0,               ty + j,              w, 1, color)
        bb:paintRect(tx + tw - 1 - c1,      ty + j,              w, 1, color)
        bb:paintRect(tx + c0,               ty + th - 1 - j,     w, 1, color)
        bb:paintRect(tx + tw - 1 - c1,      ty + th - 1 - j,     w, 1, color)
    end
end

-- percent badge scaling (lazy, once)
local PBADGE = {}
local function ensurePercentBadgeScaled()
    if PBADGE.BW then return end
    PBADGE.BW       = Screen:scaleBySize(percent_badge_w)
    PBADGE.BH       = Screen:scaleBySize(percent_badge_h)
    PBADGE.INSET_X  = Screen:scaleBySize(percent_move_on_x)
    PBADGE.INSET_Y  = Screen:scaleBySize(percent_move_on_y)
    PBADGE.TEXT_PAD = Screen:scaleBySize(6)
    PBADGE.BUMP_UP  = Screen:scaleBySize(percent_bump_up)
    PBADGE.FS       = math.floor(Screen:scaleBySize(20) * percent_text_size)
end

-- series badge scaling (lazy, once)
local SBADGE = {}
local function ensureSeriesBadgeScaled()
    if SBADGE.BW then return end
    SBADGE.BW = Screen:scaleBySize(series_badge_w)
    SBADGE.BH = Screen:scaleBySize(series_badge_h)
    SBADGE.PX = Screen:scaleBySize(series_pos_x)
    SBADGE.PY = Screen:scaleBySize(series_pos_y)
    SBADGE.FS = Screen:scaleBySize(series_font_size)
end

-- Rounded-corner patches. Painting the corner masks and the border arcs as
-- ~96 one-pixel paintRect() runs per tile costs ~1.2 ms per repaint (measured);
-- the same pixels are prepared once per (radius, border size) into four small
-- alpha patches and blitted with 4 calls instead.
local CORNER_PATCH_CACHE = {}

local function buildCornerPatches(r, bsz)
    local key = r .. ":" .. bsz
    local patches = CORNER_PATCH_CACHE[key]
    if patches then return patches end
    local white = Blitbuffer.Color8A(0xFF, 0xFF) -- opaque white: cuts the frame
    local black = Blitbuffer.Color8A(0x00, 0xFF) -- opaque black: the border arc
    local cuts = getRoundCornerMaskCuts(r)
    local runs = getRoundCornerBorderRuns(r, bsz)
    patches = {}
    local sides = {
        { "tl", true,  true  },
        { "tr", false, true  },
        { "bl", true,  false },
        { "br", false, false },
    }
    for i = 1, #sides do
        local name, left, top = sides[i][1], sides[i][2], sides[i][3]
        local patch = Blitbuffer.new(r, r, Blitbuffer.TYPE_BB8A)
        if not patch then return nil end
        -- Same rows as paintRoundCornerMasks(): the cut part of each row.
        for j = 0, r - 1 do
            local cut = cuts[j]
            if cut > 0 then
                local x = left and 0 or (r - cut)
                local y = top and j or (r - 1 - j)
                for px = x, x + cut - 1 do
                    patch:setPixel(px, y, white)
                end
            end
        end
        -- Same runs as paintRoundCornerBorderArcs(), painted after the mask.
        for k = 1, #runs do
            local run = runs[k]
            local x = left and run.c0 or (r - 1 - run.c1)
            local y = top and run.j or (r - 1 - run.j)
            for px = x, x + (run.c1 - run.c0) do
                patch:setPixel(px, y, black)
            end
        end
        patches[name] = patch
    end
    CORNER_PATCH_CACHE[key] = patches
    return patches
end

-- Small badge labels ("34%", "#3") are TextWidgets, and TextWidget re-shapes and
-- re-draws its text on every paintTo (~1-1.5 ms per badge, measured). The same
-- few strings repeat across a page and across page turns, so the rendered patch
-- (white box + black text) is cached and blitted instead.
local BADGE_PATCH_CACHE = {}
local BADGE_PATCH_ORDER = {}
local BADGE_PATCH_MAX = 64

-- w/h default to the widget's own size; a bigger box keeps the text centred,
-- which is what the series badge needs (it used to paint a white rectangle and
-- then centre the text in it).
local function getBadgePatch(widget, w, h)
    local text = widget and widget.text
    if not text then return nil end
    local size = widget:getSize()
    w = w or size.w
    h = h or size.h
    if w <= 0 or h <= 0 then return nil end
    local key = w .. "x" .. h .. ":" .. text
    local patch = BADGE_PATCH_CACHE[key]
    if patch then return patch end
    patch = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
    if not patch then return nil end
    patch:paintRect(0, 0, w, h, Blitbuffer.COLOR_WHITE)
    widget:paintTo(patch, math.floor((w - size.w) / 2), math.floor((h - size.h) / 2))
    BADGE_PATCH_CACHE[key] = patch
    BADGE_PATCH_ORDER[#BADGE_PATCH_ORDER + 1] = key
    while #BADGE_PATCH_ORDER > BADGE_PATCH_MAX do
        BADGE_PATCH_CACHE[table.remove(BADGE_PATCH_ORDER, 1)] = nil
    end
    return patch
end
-- ================================================================

-- We may find a better algorithm, or just a set of
-- nice looking combinations of 3 sizes to iterate thru
-- the rendering of the TextBoxWidget we're doing below
-- with decreasing font sizes till it fits is quite expensive.

local FakeCover = FrameContainer:extend{
    width = nil,
    height = nil,
    margin = 0,
    padding = 0,
    bordersize = Size.border.thin,
    dim = nil,
    bottom_right_compensate = false,
    -- Provided filename, title and authors should not be BD wrapped
    filename = nil,
    file_deleted = nil,
    title = nil,
    authors = nil,
    -- The *_add should be provided BD wrapped if needed
    filename_add = nil,
    title_add = nil,
    authors_add = nil,
    book_lang = nil,
    -- these font sizes will be scaleBySize'd by Font:getFace()
    authors_font_max = 20,
    authors_font_min = 6,
    title_font_max = 24,
    title_font_min = 10,
    filename_font_max = 10,
    filename_font_min = 8,
    top_pad = Size.padding.default,
    bottom_pad = Size.padding.default,
    sizedec_step = Screen:scaleBySize(2), -- speeds up a bit if we don't do all font sizes
    initial_sizedec = 0,
}

function FakeCover:init()
    -- BookInfoManager:extractBookInfo() made sure
    -- to save as nil (NULL) metadata that were an empty string
    local authors = self.authors
    local title = self.title
    local filename = self.filename
    -- (some engines may have already given filename (without extension) as title)
    local bd_wrap_title_as_filename = false
    if not title then -- use filename as title (big and centered)
        title = filename
        filename = nil
        if not self.title_add and self.filename_add then
            -- filename_add ("…" or "(deleted)") always comes without any title_add
            self.title_add = self.filename_add
            self.filename_add = nil
        end
        bd_wrap_title_as_filename = true
    end
    if filename then
        filename = BD.filename(filename)
    end
    -- If no authors, and title is filename without extension, it was
    -- probably made by an engine, and we can consider it a filename, and
    -- act according to common usage in naming files.
    if not authors and title and self.filename and self.filename:sub(1,title:len()) == title then
        bd_wrap_title_as_filename = true
        -- Replace a hyphen surrounded by spaces (which most probably was
        -- used to separate Authors/Title/Series/Year/Categories in the
        -- filename with a \n
        title = title:gsub(" %- ", "\n")
        -- Same with |
        title = title:gsub("|", "\n")
        -- Also replace underscores with spaces
        title = title:gsub("_", " ")
        -- Some filenames may also use dots as separators, but dots
        -- can also have some meaning, so we can't just remove them.
        -- But at least, make dots breakable (they wouldn't be if not
        -- followed by a space), by adding to them a zero-width-space,
        -- so the dots stay on the right of their preceding word.
        title = title:gsub("%.", ".\u{200B}")
        -- Except for a last dot near end of title that might precede
        -- a file extension: we'd rather want the dot and its suffix
        -- together on a last line: so, move the zero-width-space
        -- before it.
        title = title:gsub("%.\u{200B}(%w%w?%w?%w?%w?)$", "\u{200B}.%1")
        -- These substitutions will hopefully have no impact with the following BD wrapping
    end
    if title then
        title = bd_wrap_title_as_filename and BD.filename(title) or BD.auto(title)
    end
    -- If multiple authors (crengine separates them with \n), we
    -- can display them on multiple lines, but limit to 3, and
    -- append "et al." on a 4th line if there are more
    if authors and authors:find("\n") then
        authors = util.splitToArray(authors, "\n")
        for i=1, #authors do
            authors[i] = BD.auto(authors[i])
        end
        if #authors > 3 then
            authors = { authors[1], authors[2], T(_("%1 et al."), authors[3]) }
        end
        authors = table.concat(authors, "\n")
    elseif authors then
        authors = BD.auto(authors)
    end
    -- Add any _add, which must be already BD wrapped if needed
    if self.filename_add then
        filename = (filename and filename or "") .. self.filename_add
    end
    if self.title_add then
        title = (title and title or "") .. self.title_add
    end
    if self.authors_add then
        authors = (authors and authors or "") .. self.authors_add
    end

    -- We build the VerticalGroup widget with decreasing font sizes till
    -- the widget fits into available height
    local width = self.width - 2*(self.bordersize + self.margin + self.padding)
    local height = self.height - 2*(self.bordersize + self.margin + self.padding)
    local text_width = 7/8 * width -- make width of text smaller to have some padding
    local inter_pad
    local sizedec = self.initial_sizedec
    local authors_wg, title_wg, filename_wg
    local loop2 = false -- we may do a second pass with modifier title and authors strings
    while true do
        -- Free previously made widgets to avoid memory leaks
        if authors_wg then
            authors_wg:free(true)
            authors_wg = nil
        end
        if title_wg then
            title_wg:free(true)
            title_wg = nil
        end
        if filename_wg then
            filename_wg:free(true)
            filename_wg = nil
        end
        -- Build new widgets
        local texts_height = 0
        if authors then
            authors_wg = TextBoxWidget:new{
                text = authors,
                lang = self.book_lang,
                face = Font:getFace("cfont", math.max(self.authors_font_max - sizedec, self.authors_font_min)),
                width = text_width,
                alignment = "center",
            }
            texts_height = texts_height + authors_wg:getSize().h
        end
        if title then
            title_wg = TextBoxWidget:new{
                text = title,
                lang = self.book_lang,
                face = Font:getFace("cfont", math.max(self.title_font_max - sizedec, self.title_font_min)),
                width = text_width,
                alignment = "center",
            }
            texts_height = texts_height + title_wg:getSize().h
        end
        if filename then
            filename_wg = TextBoxWidget:new{
                text = filename,
                lang = self.book_lang, -- might as well use it for filename
                face = Font:getFace("cfont", math.max(self.filename_font_max - sizedec, self.filename_font_min)),
                width = self.bottom_right_compensate and width - 2 * corner_mark_size or text_width,
                alignment = "center",
            }
            texts_height = texts_height + filename_wg:getSize().h
        end
        local free_height = height - texts_height
        if authors then
            free_height = free_height - self.top_pad
        end
        if filename then
            free_height = free_height - self.bottom_pad
        end
        inter_pad = math.floor(free_height / 2)

        local textboxes_ok = true
        if (authors_wg and authors_wg.has_split_inside_word) or (title_wg and title_wg.has_split_inside_word) then
            -- We may get a nicer cover at next lower font size
            textboxes_ok = false
        end

        if textboxes_ok and free_height > 0.2 * height then -- enough free space to not look constrained
            break
        end
        -- (We may store the first widgets matching free space requirements but
        -- not textboxes_ok, so that if we never ever get textboxes_ok candidate,
        -- we can use them instead of the super-small strings-modified we'll have
        -- at the end that are worse than the firsts)

        sizedec = sizedec + self.sizedec_step
        if sizedec > 20 then -- break out of loop when too small
            -- but try a 2nd loop with some cleanup to strings (for filenames
            -- with no space but hyphen or underscore instead)
            if not loop2  then
                loop2 = true
                sizedec = self.initial_sizedec -- restart from initial big size
                if G_reader_settings:nilOrTrue("use_xtext") then
                    -- With Unicode/libunibreak, a break after a hyphen is allowed,
                    -- but not around underscores and dots without any space around.
                    -- So, append a zero-width-space to allow text wrap after them.
                    if title then
                        title = title:gsub("_", "_\u{200B}"):gsub("%.", ".\u{200B}")
                    end
                    if authors then
                        authors = authors:gsub("_", "_\u{200B}"):gsub("%.", ".\u{200B}")
                    end
                else
                    -- Replace underscores and hyphens with spaces, to allow text wrap there.
                    if title then
                        title = title:gsub("-", " "):gsub("_", " ")
                    end
                    if authors then
                        authors = authors:gsub("-", " "):gsub("_", " ")
                    end
                end
            else -- 2nd loop done, no luck, give up
                break
            end
        end
    end

    local vgroup = VerticalGroup:new{}
    if authors then
        table.insert(vgroup, VerticalSpan:new{ width = self.top_pad })
        table.insert(vgroup, authors_wg)
    end
    table.insert(vgroup, VerticalSpan:new{ width = inter_pad })
    if title then
        table.insert(vgroup, title_wg)
    end
    table.insert(vgroup, VerticalSpan:new{ width = inter_pad })
    if filename then
        table.insert(vgroup, filename_wg)
        table.insert(vgroup, VerticalSpan:new{ width = self.bottom_pad })
    end

    if self.file_deleted then
        self.dim = true
        self.color = Blitbuffer.COLOR_DARK_GRAY
    end

    -- As we are a FrameContainer, a border will be painted around self[1]
    self[1] = CenterContainer:new{
        dimen = Geom:new{
            w = width,
            h = height,
        },
        vgroup,
    }
end


-- Based on menu.lua's MenuItem
local MosaicMenuItem = InputContainer:extend{
    entry = nil, -- table, mandatory
    text = nil,
    show_parent = nil,
    dimen = nil,
    _underline_container = nil,
    do_cover_image = false,
    do_hint_opened = false,
    been_opened = false,
    init_done = false,
    bookinfo_found = false,
    cover_specs = nil,
    has_description = false,
}

function MosaicMenuItem:init()
    -- filepath may be provided as 'file' (history) or 'path' (filechooser)
    -- store it as attribute so we can use it elsewhere
    self.filepath = self.entry.file or self.entry.path

    -- As done in MenuItem
    -- Squared letter for keyboard navigation
    if self.shortcut then
        local icon_width = math.floor(self.dimen.h*1/5)
        local shortcut_icon_dimen = Geom:new{
            x = 0, y = 0,
            w = icon_width,
            h = icon_width,
        }
        -- To keep a simpler widget structure, this shortcut icon will not
        -- be part of it, but will be painted over the widget in our paintTo
        self.shortcut_icon = self.menu:getItemShortCutIcon(shortcut_icon_dimen, self.shortcut, self.shortcut_style)
    end

    self.percent_finished = nil
    self.status = nil

    -- we need this table per-instance, so we declare it here
    self.ges_events = {
        TapSelect = {
            GestureRange:new{
                ges = "tap",
                range = self.dimen,
            },
        },
        HoldSelect = {
            GestureRange:new{
                ges = "hold",
                range = self.dimen,
            },
        },
    }

    -- We now build the minimal widget container that won't change after update()

    -- As done in MenuItem
    -- for compatibility with keyboard navigation
    -- (which does not seem to work well when multiple pages,
    -- even with classic menu)
    local underline_h = Size.line.focus_indicator
    local underline_padding = Size.padding.tiny
    self._underline_container = UnderlineContainer:new{
        vertical_align = "top",
        padding = underline_padding,
        dimen = Geom:new{
            x = 0, y = 0,
            w = self.width,
            h = self.height + underline_h + underline_padding,
        },
        linesize = underline_h,
        -- widget : will be filled in self:update()
    }
    self[1] = self._underline_container
    -- (This MosaicMenuItem will be taller than self.height, but will be put
    -- in a Container with a fixed height=item_height, so it will overflow it
    -- on the bottom, in the room made by item_margin=Screen:scaleBySize(10),
    -- so we should ensure underline_h + underline_padding stays below that.)

    -- Remaining part of initialization is done in update(), because we may
    -- have to do it more than once if item not found in db
    self:update()

    -- Percent-finished badge (small "NN%" tag on the cover corner) and
    -- series-number badge ("#N" tag), built once self.status/percent_finished
    -- and series metadata are known from the update() above.
    -- Flags come from the per-build snapshot (see CoverMenu.getSettings).
    local settings = CoverMenu.getSettings(self.menu)
    if settings.percent_badge
            and not self.is_directory and self.status ~= "complete" and self.percent_finished then
        if (self.do_hint_opened and self.been_opened)
                or (self.menu and (self.menu.name == "history" or self.menu.name == "collections")) then
            self.has_percent_badge = true
            ensurePercentBadgeScaled()
            local percent_text = string.format("%d%%", math.floor(self.percent_finished * 100))
            self._percent_widget = TextWidget:new{
                text = percent_text,
                font_size = PBADGE.FS,
                face = Font:getFace("cfont", PBADGE.FS),
                alignment = "center",
                fgcolor = Blitbuffer.COLOR_BLACK,
                bold = true,
                max_width = PBADGE.BW - 2 * PBADGE.TEXT_PAD,
            }
            self._percent_badge = IconWidget:new{
                icon = "percent.badge",
                alpha = true,
                width = PBADGE.BW,
                height = PBADGE.BH,
            }
            -- NOTE: no cached patch here: the icon's tag is filled with light
            -- grey, so an opaque text patch would paint a white box inside it
            -- (the text is drawn on the icon by the live widget tree instead).
        end
    end

    if settings.series_badge
            and not self.is_directory and not self.file_deleted and self.filepath and self.filepath ~= "" then
        -- update() already read this row (nil = not read yet, false = read, no
        -- row): a second getBookInfo() here was one extra SQL query per tile.
        local bookinfo = self._series_info
        if bookinfo == nil then
            bookinfo = BookInfoManager:getBookInfo(self.filepath, false)
        end
        if bookinfo and bookinfo.series and bookinfo.series_index then
            self.has_series_badge = true
            ensureSeriesBadgeScaled()
            self._series_widget = TextWidget:new{
                text = string.format("#%s", bookinfo.series_index),
                font_size = SBADGE.FS,
                face = Font:getFace("cfont", SBADGE.FS),
                alignment = "center",
                fgcolor = Blitbuffer.COLOR_BLACK,
                bold = true,
                max_width = SBADGE.BW,
            }
            -- The whole badge (white box + centred text) is cached as one patch.
            self._series_patch = getBadgePatch(self._series_widget, SBADGE.BW, SBADGE.BH)
        end
    end

    self.init_done = true
end

-- Geometry of the framed cover inside a folder tile. Kept in one place so the
-- fast probe (update()) and the face builder use exactly the same numbers.
-- strips_on / border_preset may be passed by a caller that already holds the
-- per-build settings snapshot, so no setting is read twice per tile.
function MosaicMenuItem:_folderCoverGeometry(strips_on, border_preset)
    local face_border = FOLDER_BORDER_PRESETS[border_preset or BookInfoManager:getFolderBorderPreset()]
        or FOLDER_BORDER_PRESETS.normal
    if strips_on == nil then
        strips_on = BookInfoManager:isFolderStripsEnabled()
    end
    local strip_area_h = 0
    if strips_on then
        strip_area_h = 2 * (FOLDER_STRIP.thick + FOLDER_STRIP.margin)
    end
    return self.width - 2 * face_border,
        self.height - 2 * face_border - strip_area_h,
        face_border
end

-- Build the decorative "folder face" around the first book's cover of a
-- directory tile: a framed cover with the configured border preset, the two
-- optional spine strips above it, and the optional circular book-count badge
-- on the cover's bottom-right corner.
-- Only the *scaled cover* is cached (facecache.lua): it is the expensive part
-- (~10-15 ms) and it does not depend on the theme. Everything else stays part
-- of the live widget tree, so it is painted into the screen like any other
-- widget - which matters in night mode (software inversion in the emulator).
-- pre_scaled: a bitmap already looked up by the caller (update()'s fast path),
-- so no DB row and no second cache lookup are needed. face_mtime overrides the
-- mtime stored with the face (used when the caller stat'ed the book itself).

-- Software dithering (the PW11 has no HW dithering) is applied by
-- ImageWidget:paintTo on every repaint: a per-pixel pass over the whole cover.
-- Dithering the scaled face once, when it is built, turns every later paint
-- into a plain blit. Returns a new BB, or nil when it is not needed/failed.
-- Night mode: a cached face is painted with is_icon set (so ImageWidget skips
-- both the dithering and its own night-mode inversion), therefore the inversion
-- has to be baked into the bitmap here - and into the cache key (see
-- facecache.lua), otherwise day and night faces would be mixed up.
local function ditherFaceBB(bb)
    if not bb or not Screen.sw_dithering then return nil end
    local ok, out = pcall(function()
        local w, h = bb:getWidth(), bb:getHeight()
        local out_bb = Blitbuffer.new(w, h, bb:getType())
        out_bb:ditherblitFrom(bb, 0, 0, 0, 0, w, h)
        if Screen.night_mode then
            out_bb:invertRect(0, 0, w, h)
        end
        return out_bb
    end)
    if ok and out then return out end
    logger.warn("MosaicMenu: face dithering failed; paint will dither again")
    return nil
end

function MosaicMenuItem:_buildFolderCoverFace(bookinfo, first_book, pre_scaled, face_mtime, settings)
    self._folder_frame = nil -- (re)built below

    settings = settings or CoverMenu.getSettings(self.menu)
    local strips_on = settings.folder_strips
    local max_cover_w, max_cover_h, face_border = self:_folderCoverGeometry(strips_on, settings.folder_border)
    local count_badge_on = settings.folder_badge
    local count = count_badge_on and getFolderItemCount(self.mandatory) or 0

    local cache_key = FaceCache.folderProbeKey(first_book, max_cover_w, max_cover_h,
        Screen.sw_dithering, Screen.night_mode and Screen.sw_dithering)
    local book_mtime = face_mtime or (bookinfo and bookinfo.filemtime)

    local image
    -- pre_scaled == false means the caller already looked the face up and it was
    -- a miss (do not read the file again); nil means "look it up here".
    local scaled_bb = pre_scaled
    if scaled_bb == nil then
        scaled_bb = FaceCache:getFolderFace(cache_key, book_mtime)
    end
    if scaled_bb then
        image = ImageWidget:new{
            image = scaled_bb,
            image_disposable = false,
            -- Faces are stored already dithered (see ditherFaceBB), so the
            -- paint must not dither them again.
            is_icon = Screen.sw_dithering,
        }
    else
        local _, _, scale_factor = BookInfoManager.getCachedCoverSize(
            bookinfo.cover_w, bookinfo.cover_h, max_cover_w, max_cover_h)
        image = ImageWidget:new{
            image = bookinfo.cover_bb,
            image_disposable = not bookinfo._cached,
            scale_factor = scale_factor,
        }
        image:_render()
        if image._bb then
            -- Keep the scaled copy alive when this widget is freed, so the next
            -- build can reuse it instead of scaling the same cover again.
            local scaled = image._bb
            local dithered = ditherFaceBB(scaled)
            if dithered then
                if scaled ~= bookinfo.cover_bb then
                    scaled:free()
                end
                image._bb = dithered
                image.is_icon = true
            end
            image._bb_disposable = false
            FaceCache:putFolderFace(cache_key, image._bb, book_mtime)
        end
    end
    local image_size = image:getSize()

    local face_w = image_size.w + 2 * face_border
    local face_h = image_size.h + 2 * face_border

    -- Circular badge with the number of items in the folder
    local count_overlay = VerticalSpan:new{ width = 0 }
    if count > 0 then
        local nbitems = TextWidget:new{
            text = tostring(count),
            face = Font:getFace("cfont", FOLDER_BADGE_FONT_SIZE),
            bold = true,
            fgcolor = Blitbuffer.COLOR_BLACK,
            alignment = "center",
        }
        local ts = nbitems:getSize()
        local nb_size = math.max(ts.w, ts.h) + 2 * FOLDER_BADGE_TEXT_PAD
        local circle = FrameContainer:new{
            padding = 0,
            radius = math.ceil(nb_size * 0.5),
            background = Blitbuffer.COLOR_WHITE,
            bordersize = Size.border.thin,
            bordercolor = Blitbuffer.COLOR_BLACK,
            CenterContainer:new{
                dimen = Geom:new{ w = nb_size, h = nb_size },
                nbitems,
            },
        }
        count_overlay = BottomContainer:new{
            dimen = Geom:new{ w = face_w, h = face_h },
            RightContainer:new{
                dimen = Geom:new{
                    w = face_w - FOLDER_BADGE_MARGIN,
                    h = nb_size + 2 * FOLDER_BADGE_MARGIN,
                },
                circle,
            },
            overlap_align = "center",
        }
    end

    -- Framed cover, with the badge overlaid on its bottom-right corner.
    self._folder_frame = FrameContainer:new{
        padding = 0,
        bordersize = face_border,
        image,
    }
    local cover_layer = OverlapGroup:new{
        dimen = Geom:new{ w = face_w, h = face_h },
        self._folder_frame,
        count_overlay,
    }

    -- Decorative strips on top, cover below; the whole stack is then centered
    -- in the tile by the wrapping CenterContainer below.
    local vgroup = VerticalGroup:new{}
    if strips_on then
        table.insert(vgroup, LineWidget:new{
            background = FOLDER_STRIP.color_top,
            dimen = Geom:new{
                w = math.floor(face_w * FOLDER_STRIP.width * FOLDER_STRIP.width),
                h = FOLDER_STRIP.thick,
            },
        })
        table.insert(vgroup, VerticalSpan:new{ width = FOLDER_STRIP.margin })
        table.insert(vgroup, LineWidget:new{
            background = FOLDER_STRIP.color_bottom,
            dimen = Geom:new{
                w = math.floor(face_w * FOLDER_STRIP.width),
                h = FOLDER_STRIP.thick,
            },
        })
        table.insert(vgroup, VerticalSpan:new{ width = FOLDER_STRIP.margin })
    end
    table.insert(vgroup, cover_layer)

    return CenterContainer:new{
        dimen = Geom:new{ w = self.width, h = self.height },
        vgroup,
    }
end

function MosaicMenuItem:update()
    -- We will be a distinctive widget whether we are a directory,
    -- a known file with image / without image, or a not yet known file
    local widget
    self._folder_frame = nil -- reset; set again by _buildFolderCoverFace() only

    local dimen = Geom:new{
        w = self.width,
        h = self.height,
    }

    -- We'll draw a border around cover images, it may not be
    -- needed with some covers, but it's nicer when cover is
    -- a pure white background (like rendered text page)
    local border_size = Size.border.thin
    local max_img_w = dimen.w - 2*border_size
    local max_img_h = dimen.h - 2*border_size
    local cover_specs = {
        max_cover_w = max_img_w,
        max_cover_h = max_img_h,
    }
    -- Make it available to our menu, for batch extraction
    -- to know what size is needed for current view
    if self.do_cover_image then
        self.menu.cover_specs = cover_specs
    else
        self.menu.cover_specs = false
    end

    self.is_directory = not (self.entry.is_file or self.entry.file)
    local folder_cover_shown = false
    local settings = CoverMenu.getSettings(self.menu)

    if self.is_directory and not self.entry.is_go_up and self.do_cover_image and settings.folder_covers then
        -- The directory mtime from the listing is already validated by the
        -- item-table cache key, so the lookup does not have to stat it again.
        local first_book = BookInfoManager:getFirstBookInDirectory(self.filepath, self.menu,
            self.entry.attr and self.entry.attr.modification)
        if first_book then
            -- Fast path: folder faces are keyed by the first book + tile box,
            -- so one stat validates them. This avoids reading the book's DB row
            -- (~5.7 ms per folder tile on the PW11) just to build a cache key.
            local fast_face, face_mtime
            if not self.menu.no_refresh_covers then
                local max_w, max_h = self:_folderCoverGeometry(settings.folder_strips, settings.folder_border)
                face_mtime = lfs.attributes(first_book, "modification")
                if face_mtime then
                    fast_face = FaceCache:getFolderFace(
                        FaceCache.folderProbeKey(first_book, max_w, max_h,
                            Screen.sw_dithering,
                            Screen.night_mode and Screen.sw_dithering), face_mtime)
                else
                    -- The first book is gone (deleted, renamed, moved), yet the
                    -- cached path was still trusted because the folder mtime came
                    -- from the *parent's* cached listing, which does not change
                    -- when only a child folder's content does. Rescan without
                    -- that mtime: BookInfoManager then drops the stale entry and
                    -- checks the file really exists, so the tile does not rebuild
                    -- the old cover from the dead book's DB row.
                    first_book = BookInfoManager:getFirstBookInDirectory(self.filepath, self.menu)
                    face_mtime = first_book and lfs.attributes(first_book, "modification")
                    if face_mtime then
                        fast_face = FaceCache:getFolderFace(
                            FaceCache.folderProbeKey(first_book, max_w, max_h,
                                Screen.sw_dithering,
                                Screen.night_mode and Screen.sw_dithering), face_mtime)
                    end
                end
            end

            if first_book and fast_face then
                self.bookinfo_found = true
                self.target_filepath = nil
                self.menu._has_cover_images = true
                self._has_cover_image = true
                widget = self:_buildFolderCoverFace(nil, first_book, fast_face, face_mtime, settings)
                folder_cover_shown = true
            elseif first_book then
                local bookinfo = BookInfoManager:getBookInfo(first_book, self.do_cover_image)
                if bookinfo and not bookinfo.ignore_cover then
                    if bookinfo.cover_fetched then
                        if bookinfo.has_cover and not self.menu.no_refresh_covers then
                            if BookInfoManager.isCachedCoverInvalid(bookinfo, cover_specs) then
                                if bookinfo.cover_bb and not bookinfo._cached then
                                    bookinfo.cover_bb:free()
                                end
                                bookinfo = nil
                            end
                        end
                    else
                        bookinfo = nil
                    end
                end

                if bookinfo and bookinfo.has_cover then
                    self.bookinfo_found = true
                    self.target_filepath = nil
                    self.menu._has_cover_images = true
                    self._has_cover_image = true
                    -- Do not look the face up again when the menu explicitly
                    -- wants fresh covers; otherwise reuse a face that matches
                    -- the DB row (its mtime, not the stat'ed one, is stored).
                    widget = self:_buildFolderCoverFace(bookinfo, first_book,
                        self.menu.no_refresh_covers and false or nil, nil, settings)
                    folder_cover_shown = true
                elseif not bookinfo then
                    -- Not yet indexed in DB, schedule background extraction
                    -- for this folder's first book
                    self.target_filepath = first_book
                    self.cover_specs = cover_specs
                    self.bookinfo_found = false
                end
            end
        end
    end

    if self.is_directory and not folder_cover_shown then
        -- Directory : rounded corners
        local margin = Screen:scaleBySize(5) -- make directories less wide
        local padding = Screen:scaleBySize(5)
        border_size = Size.border.thick -- make directories' borders larger
        local dimen_in = Geom:new{
            w = dimen.w - (margin + padding + border_size)*2,
            h = dimen.h - (margin + padding + border_size)*2
        }
        local text = self.text
        if text:match('/$') then -- remove /, more readable
            text = text:sub(1, -2)
        end
        text = BD.directory(text)
        local nbitems = TextBoxWidget:new{
            text = self.mandatory,
            face = Font:getFace("infont", 15),
            width = dimen_in.w,
            alignment = "center",
        }
        -- The directory name will be centered, with nbitems at bottom.
        -- We could use 2*nbitems:getSize().h to keep that centering,
        -- but using 3* will avoid getting the directory name stuck
        -- to nbitems.
        local available_height = dimen_in.h - 3 * nbitems:getSize().h
        local dir_font_size = 20
        local directory
        while true do
            if directory then
                directory:free(true)
            end
            directory = TextBoxWidget:new{
                text = text,
                face = Font:getFace("cfont", dir_font_size),
                width = dimen_in.w,
                alignment = "center",
                bold = true,
            }
            if directory:getSize().h <= available_height then
                break
            end
            dir_font_size = dir_font_size - 1
            if dir_font_size < 10 then -- don't go too low
                directory:free()
                directory.height = available_height
                directory.height_adjust = true
                directory.height_overflow_show_ellipsis = true
                directory:init()
                break
            end
        end
        widget = FrameContainer:new{
            width = dimen.w,
            height = dimen.h,
            margin = margin,
            padding = padding,
            bordersize = border_size,
            radius = Screen:scaleBySize(10),
            OverlapGroup:new{
                dimen = dimen_in,
                CenterContainer:new{ dimen = dimen_in, directory},
                BottomContainer:new{ dimen = dimen_in, nbitems},
            },
        }
    elseif not self.is_directory then -- file
        self.file_deleted = self.entry.dim -- entry with deleted file from History or selected file from FM

        local book_info = self.menu.getBookInfo(self.filepath)
        self.been_opened = book_info.been_opened
        self.status = book_info.status
        self.percent_finished = book_info.percent_finished
        -- Read once per build: needed by the face key, by the fade of a cached
        -- cover and by the text-cover overlay below.
        local fade_finished = settings.fade

        -- Scaled+dithered cover cache for file tiles: a hit replaces the DB
        -- cover decode + scaling + per-paint dithering with a plain blit. The
        -- key covers the book, the target box, the software-dither state and
        -- the fade state (a finished book has its own, lightened face).
        local face, face_key, face_mtime
        if self.do_cover_image and not self.file_deleted and not self.menu.no_refresh_covers then
            local faded = fade_finished and self.status == "complete"
            face_mtime = lfs.attributes(self.filepath, "modification")
            if face_mtime then
                face_key = FaceCache.fileProbeKey(self.filepath,
                    max_img_w, max_img_h, Screen.sw_dithering, faded,
                    Screen.night_mode and Screen.sw_dithering)
                face = FaceCache:getFolderFace(face_key, face_mtime)
            end
        end

        local bookinfo = BookInfoManager:getBookInfo(self.filepath,
            self.do_cover_image and not face)
        -- Reused by init() for the series badge (see there); false means "read,
        -- and there is no row", so the badge does not query the DB again.
        self._series_info = bookinfo or false

        if bookinfo and self.do_cover_image and not bookinfo.ignore_cover and not self.file_deleted then
            if bookinfo.cover_fetched then
                if bookinfo.has_cover and not self.menu.no_refresh_covers then
                    if BookInfoManager.isCachedCoverInvalid(bookinfo, cover_specs) then
                        -- there is a thumbnail, but it's smaller than is needed for new grid dimensions,
                        -- and it would be ugly if scaled up to the required size:
                        -- do as if not found to force a new extraction with our size
                        if bookinfo.cover_bb and not bookinfo._cached then
                            bookinfo.cover_bb:free()
                        end
                        bookinfo = nil
                    end
                end
                -- if not has_cover, book has no cover, no need to try again
            else
                -- cover was not fetched previously, do as if not found
                -- to force a new extraction
                bookinfo = nil
            end
        end

        if bookinfo then -- This book is known
            self.show_progress_bar = self.status ~= "complete"
                and settings.progress_bar and self.percent_finished
            local cover_bb_used = false
            self.bookinfo_found = true
            self._fade_fallback = nil
            self._fade_fallback_painted = nil
            -- For wikipedia saved as epub, we made a cover from the 1st pic of the page,
            -- which may not say much about the book. So, here, pretend we don't have
            -- a cover
            if bookinfo.authors and bookinfo.authors:match("^Wikipedia ") then
                bookinfo.has_cover = nil
            end
            if self.do_cover_image and bookinfo.has_cover and not bookinfo.ignore_cover then
                cover_bb_used = true
                local image
                if face then
                    -- Cached scaled+dithered cover: no DB blob, no scaling and
                    -- no per-paint dithering.
                    image = ImageWidget:new{
                        image = face,
                        image_disposable = false,
                        is_icon = Screen.sw_dithering,
                    }
                else
                    -- Fade (lighten) covers of finished books - on a copy, never
                    -- in place. bookinfo.cover_bb is shared through BookInfoManager's
                    -- memory cache with the folder tiles (whose key has no fade
                    -- component) and with the context-menu preview, so lightening
                    -- it in place leaked the fade into faces built later under a
                    -- *non-faded* key: after a book was marked unread, its night
                    -- face was rebuilt from the still lightened buffer and stored
                    -- as "unfaded" - and since a night face is inverted, the
                    -- lightened pixels read as *darker*, so an unread book and its
                    -- folder looked dimmed in night mode while day mode was fine.
                    local cover_src = bookinfo.cover_bb
                    local disposable = not bookinfo._cached
                    local faded_copy
                    if fade_finished and self.status == "complete"
                            and not self.file_deleted and cover_src then
                        faded_copy = cover_src:copy()
                        faded_copy:lightenRect(0, 0, faded_copy:getWidth(), faded_copy:getHeight(), fading_amount)
                        cover_src = faded_copy
                        disposable = false -- freed below, after the scaling pass
                    end
                    -- Let ImageWidget do the scaling and give us a bb that fit
                    local _, _, scale_factor = BookInfoManager.getCachedCoverSize(bookinfo.cover_w, bookinfo.cover_h, max_img_w, max_img_h)
                    image = ImageWidget:new{
                        image = cover_src,
                        image_disposable = disposable,
                        scale_factor = scale_factor,
                    }
                    image:_render()
                    if faded_copy then
                        if image._bb == faded_copy then
                            -- No scaling happened: the widget (or the face cache
                            -- below) owns the copy from now on.
                            image._bb_disposable = true
                        else
                            faded_copy:free()
                        end
                    end
                    -- Cache the scaled cover already dithered, so later paints
                    -- (and later sessions, via the disk cache) are plain blits.
                    -- The cover may already fit the tile exactly (image._bb is
                    -- the shared DB cover then): dither a copy and cache that,
                    -- otherwise such tiles would never enter the face cache.
                    if face_key and face_mtime and image._bb then
                        local scaled = image._bb
                        local dithered = ditherFaceBB(scaled)
                        if dithered then
                            if scaled ~= bookinfo.cover_bb then
                                scaled:free()
                            end
                            image._bb = dithered
                            image.is_icon = true
                        end
                        image._bb_disposable = false
                        FaceCache:putFolderFace(face_key, image._bb, face_mtime)
                    end
                end
                local image_size = image:getSize()
                widget = CenterContainer:new{
                    dimen = dimen,
                    FrameContainer:new{
                        width = image_size.w + 2*border_size,
                        height = image_size.h + 2*border_size,
                        margin = 0,
                        padding = 0,
                        bordersize = border_size,
                        dim = self.file_deleted,
                        color = self.file_deleted and Blitbuffer.COLOR_DARK_GRAY or nil,
                        image,
                    }
                }
                -- Let menu know it has some item with images
                self.menu._has_cover_images = true
                self._has_cover_image = true
            else
                -- add Series metadata if requested
                local title_add, authors_add
                local series_mode = settings.series_mode
                if series_mode and bookinfo.series then
                    local series = bookinfo.series_index and bookinfo.series .. " #" .. bookinfo.series_index
                        or bookinfo.series
                    series = BD.auto(series)
                    if series_mode == "append_series_to_title" then
                        title_add = bookinfo.title and " - " .. series or series
                    elseif series_mode == "append_series_to_authors" then
                        authors_add = bookinfo.authors and " - " .. series or series
                    else -- "series_in_separate_line"
                        authors_add = bookinfo.authors and "\n \n" .. series or series
                    end
                end
                local bottom_pad = Size.padding.default
                if self.show_progress_bar and self.do_hint_opened then
                    bottom_pad = corner_mark_size + Screen:scaleBySize(2)
                elseif self.show_progress_bar then
                    bottom_pad = corner_mark_size - Screen:scaleBySize(2)
                end
                widget = CenterContainer:new{
                    dimen = dimen,
                    FakeCover:new{
                        -- reduced width to make it look less squared, more like a book
                        width = math.floor(dimen.w * 7/8),
                        height = dimen.h,
                        bordersize = border_size,
                        filename = self.text,
                        title = not bookinfo.ignore_meta and bookinfo.title,
                        authors = not bookinfo.ignore_meta and bookinfo.authors,
                        title_add = not bookinfo.ignore_meta and title_add,
                        authors_add = not bookinfo.ignore_meta and authors_add,
                        book_lang = not bookinfo.ignore_meta and bookinfo.language,
                        file_deleted = self.file_deleted,
                        bottom_pad = bottom_pad,
                        bottom_right_compensate = not self.show_progress_bar and self.do_hint_opened,
                    }
                }
                -- No cover image here (FakeCover, text-only): fading is done as
                -- an overlay in paintTo() instead of on a blitbuffer. Reset the
                -- "already painted" flag on every rebuild so it gets (re)applied.
                if fade_finished and self.status == "complete" and not self.file_deleted then
                    self._fade_fallback = true
                    self._fade_fallback_painted = nil
                end
            end
            -- In case we got a blitbuffer and didn't use it (ignore_cover, wikipedia), free it
            if bookinfo.cover_bb and not cover_bb_used and not bookinfo._cached then
                bookinfo.cover_bb:free()
            end
            -- So we can draw an indicator if this book has a description
            if bookinfo.description then
                self.has_description = true
            end
        else -- bookinfo not found
            if self.init_done then
                -- Non-initial update(), but our widget is still not found:
                -- it does not need to change, so avoid making the same FakeCover
                return
            end
            -- If we're in no image mode, don't save images in DB : people
            -- who don't care about images will have a smaller DB, but
            -- a new extraction will have to be made when one switch to image mode
            if self.do_cover_image then
                -- Not in db, we're going to fetch some cover
                self.cover_specs = cover_specs
            end
            -- Same as real FakeCover, but let it be squared (like a file)
            local hint = "…" -- display hint it's being loaded
            if self.file_deleted then -- unless file was deleted (can happen with History)
                hint = _("(deleted)")
            end
            widget = CenterContainer:new{
                dimen = dimen,
                FakeCover:new{
                    width = dimen.w,
                    height = dimen.h,
                    bordersize = border_size,
                    filename = self.text,
                    filename_add = "\n" .. hint,
                    initial_sizedec = 4, -- start with a smaller font when filenames only
                    file_deleted = self.file_deleted,
                }
            }
        end
    end

    -- Fill container with our widget
    if self._underline_container[1] then
        -- There is a previous one, that we need to free()
        local previous_widget = self._underline_container[1]
        previous_widget:free()
    end
    self._underline_container[1] = widget
end

-- Effects painted directly on top of a tile (not part of the widget tree, so
-- they survive widget reuse and can be skipped cheaply): the fade overlay of a
-- finished book without a cover, the percent-finished and series-number badges,
-- and the rounded corners. Hoisted to file scope so that a repaint does not
-- allocate a closure per tile (it runs for every visible tile on every
-- repaint).
local function paintCoverEffects(item, bb, target, settings)
    if not (target and target.bordersize ~= nil and target.dimen and target.dimen.w > 0) then
        return
    end
    local tw, th = target.dimen.w, target.dimen.h
    local tx, ty = target.dimen.x, target.dimen.y

    -- Fade overlay for finished books that have no cover image (FakeCover);
    -- covers with an actual image are faded once, on a *copy* of their
    -- blitbuffer, back in update().
    if item._fade_fallback and not item._fade_fallback_painted then
        bb:lightenRect(tx, ty, tw, th, fading_amount)
        item._fade_fallback_painted = true
    end

    -- Percent-finished badge: the text is drawn live on top of the icon, because
    -- the icon's tag is light grey (an opaque cached patch would show a white
    -- box inside it). The series badge below is a flat white rectangle, so its
    -- cached patch is exact.
    if item.has_percent_badge and item._percent_badge and item._percent_widget then
        local bx = math.floor(tx + tw - PBADGE.BW - PBADGE.INSET_X)
        local by = math.floor(ty + PBADGE.INSET_Y)
        item._percent_badge:paintTo(bb, bx, by)
        local ts = item._percent_widget:getSize()
        local ptx = bx + math.floor((PBADGE.BW - ts.w) / 2)
        local pty = by + math.floor((PBADGE.BH - ts.h) / 2) - PBADGE.BUMP_UP
        item._percent_widget:paintTo(bb, math.floor(ptx), math.floor(pty))
    end

    -- Series-number badge
    if item.has_series_badge then
        local bx = math.floor(tx + SBADGE.PX)
        local by = math.floor(ty + th - SBADGE.BH - SBADGE.PY)
        local patch = item._series_patch
        if patch then
            bb:blitFrom(patch, bx, by, 0, 0, patch:getWidth(), patch:getHeight())
        elseif item._series_widget then
            bb:paintRect(bx, by, SBADGE.BW, SBADGE.BH, Blitbuffer.COLOR_WHITE)
            local ts = item._series_widget:getSize()
            local stx = bx + math.floor((SBADGE.BW - ts.w) / 2)
            local sty = by + math.floor((SBADGE.BH - ts.h) / 2)
            item._series_widget:paintTo(bb, math.floor(stx), math.floor(sty))
        end
    end

    -- Rounded corners (painted last, on top of everything else)
    if settings and settings.rounded then
        local bsz = math.max(1, target.bordersize or 0)
        local r = corner_radius
        -- The pre-rendered patches are 8bpp alpha bitmaps, which is what the
        -- e-ink framebuffers use; on colour screens (emulator, colour panels)
        -- fall back to the per-row runs, which are type-agnostic.
        local patches = bb:getType() == Blitbuffer.TYPE_BB8 and buildCornerPatches(r, bsz) or nil
        if patches and tw >= 2 * r and th >= 2 * r then
            bb:alphablitFrom(patches.tl, tx,           ty,           0, 0, r, r)
            bb:alphablitFrom(patches.tr, tx + tw - r,  ty,           0, 0, r, r)
            bb:alphablitFrom(patches.bl, tx,           ty + th - r,  0, 0, r, r)
            bb:alphablitFrom(patches.br, tx + tw - r,  ty + th - r,  0, 0, r, r)
        else
            -- Fallback for the (unexpected) case where the patch could not be
            -- built or the tile is smaller than two corner radii.
            paintRoundCornerMasks(bb, tx, ty, tw, th, r)
            paintRoundCornerBorderArcs(bb, tx, ty, tw, th, r, bsz, Blitbuffer.COLOR_BLACK)
        end
    end
end

function MosaicMenuItem:paintTo(bb, x, y)
    local settings = CoverMenu.getSettings(self.menu)
    -- We used to get non-integer x or y that would cause some mess with image
    -- inside FrameContainer were image would be drawn on top of the top border...
    -- Fixed by having TextWidget:updateSize() math.ceil()'ing its length and height
    -- But let us know if that happens again
    if x ~= math.floor(x) or y ~= math.floor(y) then
        logger.err("MosaicMenuItem:paintTo() got non-integer x/y :", x, y)
    end

    -- Original painting
    InputContainer.paintTo(self, bb, x, y)

    -- to which we paint over the shortcut icon
    if self.shortcut_icon then
        -- align it on top left corner of widget
        local target = self
        local ix
        if BD.mirroredUILayout() then
            ix = target.dimen.w - self.shortcut_icon.dimen.w
        else
            ix = 0
        end
        local iy = 0
        self.shortcut_icon:paintTo(bb, x+ix, y+iy)
    end

    -- other paintings are anchored to the sub-widget (cover image)
    -- For decorated folder covers the cover frame lives deeper in the widget
    -- tree (self._folder_frame), so anchor on it to get the same effects
    -- (e.g. rounded corners) as on file covers.
    local target = self._folder_frame or self[1][1][1]

    local in_collection = self.menu.name ~= "collections" -- do not show collection mark in collections
        and ReadCollection:isFileInCollections(self.filepath)
    if in_collection then -- top right corner
        local ix, rect_ix
        if BD.mirroredUILayout() then
            ix = math.floor((self.width - target.dimen.w)/2)
            rect_ix = target.bordersize
        else
            ix = self.width - math.ceil((self.width - target.dimen.w)/2) - corner_mark_size
            rect_ix = 0
        end
        local iy = 0
        local rect_size = corner_mark_size - target.bordersize
        bb:paintRect(x+ix+rect_ix, target.dimen.y+target.bordersize, rect_size, rect_size, Blitbuffer.COLOR_GRAY)
        collection_mark:paintTo(bb, x+ix, target.dimen.y+iy)
    end

    -- The "reading" dogear can be turned off; finished/abandoned marks are
    -- status information and always stay visible.
    local show_status_mark = settings.reading_mark
        or self.status == "abandoned" or self.status == "complete"
    if self.do_hint_opened and self.been_opened and show_status_mark then
        -- bottom right corner
        local ix
        if BD.mirroredUILayout() then
            ix = math.floor((self.width - target.dimen.w)/2)
        else
            ix = self.width - math.ceil((self.width - target.dimen.w)/2) - corner_mark_size
        end
        local iy = self.height - math.ceil((self.height - target.dimen.h)/2) - corner_mark_size
        -- math.ceil() makes it looks better than math.floor()
        if self.status == "abandoned" then
            corner_mark = abandoned_mark
        elseif self.status == "complete" then
            corner_mark = complete_mark
        else
            corner_mark = reading_mark
        end
        corner_mark:paintTo(bb, x+ix, y+iy)
    end

    if self.show_progress_bar then
        local progress_widget_margin = math.floor((corner_mark_size - progress_widget.height) / 2)
        progress_widget.width = target.width - 2*progress_widget_margin
        local pos_x = x + math.ceil((self.width - progress_widget.width) / 2)
        if self.do_hint_opened then
            progress_widget.width = progress_widget.width - corner_mark_size
            if BD.mirroredUILayout() then
                pos_x = pos_x + corner_mark_size
            end
        end
        local pos_y = y + self.height - math.ceil((self.height - target.height) / 2) - corner_mark_size + progress_widget_margin
        if self.status == "abandoned" then
            progress_widget.fillcolor = Blitbuffer.COLOR_GRAY_6
        else
            progress_widget.fillcolor = Blitbuffer.COLOR_BLACK
        end
        progress_widget:setPercentage(self.percent_finished)
        progress_widget:paintTo(bb, pos_x, pos_y)
    end

    -- to which we paint a small indicator if this book has a description
    if self.has_description and settings.hint_description then
        -- On book's right (for similarity to ListMenuItem)
        local d_w = Screen:scaleBySize(3)
        local d_h = math.ceil(target.dimen.h / 8)
        -- Paint it directly relative to target.dimen.x/y which has been computed at this point
        local ix
        if BD.mirroredUILayout() then
            ix = - d_w + 1
            -- Set alternate dimen to be marked as dirty to include this description in refresh
            local x_overflow_left = x - target.dimen.x+ix -- positive if overflow
            if x_overflow_left > 0 then
                self.refresh_dimen = self[1].dimen:copy()
                self.refresh_dimen.x = self.refresh_dimen.x - x_overflow_left
                self.refresh_dimen.w = self.refresh_dimen.w + x_overflow_left
            end
        else
            ix = target.dimen.w - 1
            -- Set alternate dimen to be marked as dirty to include this description in refresh
            local x_overflow_right = target.dimen.x+ix+d_w - x - self.dimen.w
            if x_overflow_right > 0 then
                self.refresh_dimen = self[1].dimen:copy()
                self.refresh_dimen.w = self.refresh_dimen.w + x_overflow_right
            end
        end
        local iy = 0
        bb:paintBorder(target.dimen.x+ix, target.dimen.y+iy, d_w, d_h, 1)

    end

    -- Cover visual effects: fade fallback / percent badge / series badge /
    -- rounded corners. All anchored on `target`, the FrameContainer (or
    -- FakeCover, which extends FrameContainer) wrapping the cover. Plain
    -- directories (whose `target` is an OverlapGroup with no bordersize)
    -- are naturally excluded by the bordersize check in paintCoverEffects(),
    -- since they already get rounded corners for free via their own
    -- FrameContainer's `radius` property.
    local ok, err = pcall(paintCoverEffects, self, bb, target, settings)
    if not ok then
        logger.warn("MosaicMenuItem:paintTo() cover effects failed:", err)
    end
end

-- As done in MenuItem
function MosaicMenuItem:onFocus()
    local settings = CoverMenu.getSettings(self.menu)
    self._underline_container.color = settings.focus_underline
        and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE
    return true
end

function MosaicMenuItem:onUnfocus()
    self._underline_container.color = Blitbuffer.COLOR_WHITE
    return true
end

-- The transient color inversions done in MenuItem:onTapSelect
-- and MenuItem:onHoldSelect are ugly when done on an image,
-- so let's not do it
-- Also, no need for 2nd arg 'pos' (only used in readertoc.lua)
function MosaicMenuItem:onTapSelect(arg)
    self.menu:onMenuSelect(self.entry)
    return true
end

function MosaicMenuItem:onHoldSelect(arg, ges)
    self.menu:onMenuHold(self.entry)
    return true
end

-- The percent-finished and series-number badge widgets are not part of our
-- normal widget tree (self[1]...), as they're painted manually in paintTo(),
-- so they need to be freed explicitly here (called via item_group:free() in
-- CoverMenu:onCloseWidget()).
function MosaicMenuItem:free()
    if self._percent_widget then
        self._percent_widget:free()
        self._percent_widget = nil
    end
    if self._percent_badge then
        self._percent_badge:free()
        self._percent_badge = nil
    end
    if self._series_widget then
        self._series_widget:free()
        self._series_widget = nil
    end
    InputContainer.free(self)
end


-- Simple holder of methods that will replace those
-- in the real Menu class or instance
local MosaicMenu = {}

function MosaicMenu:_recalculateDimen()
    self.portrait_mode = Screen:getWidth() <= Screen:getHeight()
    if self.portrait_mode then
        self.nb_cols = self.nb_cols_portrait
        self.nb_rows = self.nb_rows_portrait
    else
        self.nb_cols = self.nb_cols_landscape
        self.nb_rows = self.nb_rows_landscape
    end
    self.perpage = self.nb_rows * self.nb_cols
    self.page_num = math.ceil(#self.item_table / self.perpage)
    -- fix current page if out of range
    if self.page_num > 0 and self.page > self.page_num then self.page = self.page_num end

    -- Find out available height from other UI elements made in Menu
    self.others_height = 0
    if self.title_bar then -- init() has been done
        if not self.is_borderless then
            self.others_height = self.others_height + 2
        end
        if not self.no_title then
            self.others_height = self.others_height + self.title_bar.dimen.h
        end
        if self.page_info then
            self.others_height = self.others_height + self.page_info:getSize().h
        end
    end

    -- Set our items target size
    self.item_margin = Screen:scaleBySize(10)
    self.item_height = math.floor((self.inner_dimen.h - self.others_height - (1+self.nb_rows)*self.item_margin) / self.nb_rows)
    self.item_width = math.floor((self.inner_dimen.w - (1+self.nb_cols)*self.item_margin) / self.nb_cols)
    self.item_dimen = Geom:new{
        x = 0, y = 0,
        w = self.item_width,
        h = self.item_height
    }

    -- Create or replace corner_mark if needed
    -- 1/12 (larger) or 1/16 (smaller) of cover looks alright
    local mark_size = math.floor(math.min(self.item_width, self.item_height) / 8)
    if mark_size ~= corner_mark_size then
        corner_mark_size = mark_size
        if corner_mark then
            reading_mark:free()
            abandoned_mark:free()
            complete_mark:free()
        end
        reading_mark = IconWidget:new{
            icon = "dogear.reading",
            rotation_angle = BD.mirroredUILayout() and 270 or 0,
            width = corner_mark_size,
            height = corner_mark_size,
        }
        abandoned_mark = IconWidget:new{
            icon = BD.mirroredUILayout() and "dogear.abandoned.rtl" or "dogear.abandoned",
            width = corner_mark_size,
            height = corner_mark_size,
        }
        complete_mark = IconWidget:new{
            icon = BD.mirroredUILayout() and "dogear.complete.rtl" or "dogear.complete",
            alpha = true,
            width = corner_mark_size,
            height = corner_mark_size,
        }
        if collection_mark then
            collection_mark:free()
        end
        collection_mark = IconWidget:new{
            icon = "star.white",
            width = corner_mark_size,
            height = corner_mark_size,
            alpha = true,
        }
    end

    -- Create or replace progress_widget if needed
    local progress_bar_width =  self.item_width * 0.60;
    if not progress_widget or progress_widget.width ~= progress_bar_width then
        progress_widget = ProgressWidget:new{
            bgcolor = Blitbuffer.COLOR_WHITE,
            fillcolor = Blitbuffer.COLOR_BLACK,
            bordercolor = Blitbuffer.COLOR_BLACK,
            height = Screen:scaleBySize(8),
            margin_h = Screen:scaleBySize(1),
            width = progress_bar_width,
            radius = Size.border.thin,
            bordersize = Size.border.default,
        }
    end
end

function MosaicMenu:_updateItemsBuildUI()
    -- Build our grid
    local cur_row = nil
    local idx_offset = (self.page - 1) * self.perpage
    local line_layout = {}
    local select_number
    for idx = 1, self.perpage do
        local index = idx_offset + idx
        local entry = self.item_table[index]
        if entry == nil then break end
        entry.idx = index
        if index == self.itemnumber then -- focused item
            select_number = idx
        end
        -- Keyboard shortcuts, as done in Menu
        local item_shortcut, shortcut_style
        if self.is_enable_shortcut then
            item_shortcut = self.item_shortcuts[idx]
            shortcut_style = (idx < 11 or idx > 20) and "square" or "grey_square"
        end

        if idx % self.nb_cols == 1 then -- new row
            if idx > 1 then
                table.insert(self.layout, line_layout)
            end
            line_layout = {}
            table.insert(self.item_group, VerticalSpan:new{ width = self.item_margin })
            cur_row = HorizontalGroup:new{}
            -- Have items on the possibly non-fully filled last row aligned to the left
            local container = self._do_center_partial_rows and CenterContainer or LeftContainer
            table.insert(self.item_group, container:new{
                dimen = Geom:new{
                    w = self.inner_dimen.w,
                    h = self.item_height
                },
                cur_row
            })
            table.insert(cur_row, HorizontalSpan:new({ width = self.item_margin }))
        end

        local item_tmp = MosaicMenuItem:new{
                height = self.item_height,
                width = self.item_width,
                entry = entry,
                text = getMenuText(entry),
                show_parent = self.show_parent,
                mandatory = entry.mandatory,
                dimen = self.item_dimen:copy(),
                shortcut = item_shortcut,
                shortcut_style = shortcut_style,
                menu = self,
                do_cover_image = self._do_cover_images,
                do_hint_opened = self._do_hint_opened,
            }
        table.insert(cur_row, item_tmp)
        table.insert(cur_row, HorizontalSpan:new({ width = self.item_margin }))

        -- this is for focus manager
        table.insert(line_layout, item_tmp)

        if not item_tmp.bookinfo_found and not item_tmp.file_deleted and (not item_tmp.is_directory or item_tmp.target_filepath) then
            -- Register this item for update
            table.insert(self.items_to_update, item_tmp)
        end
    end
    table.insert(self.layout, line_layout)
    table.insert(self.item_group, VerticalSpan:new{ width = self.item_margin }) -- bottom padding
    return select_number
end

-- Build the scaled+dithered face of a file tile ahead of time (called from the
-- paced prefetch). The key is exactly the one update() uses, so the next page
-- build only has to blit the cached bitmap.
function MosaicMenu:prefetchFace(path)
    if not path or not self.cover_specs then return "skip" end
    if not self._do_cover_images or self.no_refresh_covers then return "skip" end
    local max_w = self.cover_specs.max_cover_w
    local max_h = self.cover_specs.max_cover_h
    if not max_w or not max_h then return "skip" end
    -- Finished books get their own, lightened face, keyed by the same probe key
    -- update() uses, so they can be prefetched as well: the lighten pass below
    -- runs on a *copy* of the shared cover, never in place.
    -- NOTE: BookList.getBookInfo(file) is a *static* function (defined with a
    -- dot): calling it as pcall(self.getBookInfo, self, path) passed the menu as
    -- the file name, so the status check silently saw nil and never matched a
    -- finished book - prefetch always built the non-faded face, and update()
    -- rebuilt it again on display.
    local ok_info, book_info = pcall(self.getBookInfo, path)
    local faded = ok_info and book_info and book_info.status == "complete"
        and CoverMenu.getSettings(self).fade
    local mtime = lfs.attributes(path, "modification")
    if not mtime then return "skip" end
    local key = FaceCache.fileProbeKey(path, max_w, max_h, Screen.sw_dithering, faded,
        Screen.night_mode and Screen.sw_dithering)
    if FaceCache:getFolderFace(key, mtime) then return "hit" end
    local bookinfo = BookInfoManager:getBookInfo(path, true)
    if not bookinfo or not bookinfo.has_cover or bookinfo.ignore_cover
            or not bookinfo.cover_bb then
        return "skip"
    end
    local _, _, scale = BookInfoManager.getCachedCoverSize(
        bookinfo.cover_w, bookinfo.cover_h, max_w, max_h)
    if not scale then return "skip" end
    -- Lighten before scaling, exactly as update() does to its own cover, so a
    -- prefetched face is pixel-identical to one built on first display.
    local source = bookinfo.cover_bb
    local faded_copy
    if faded then
        local w, h = source:getWidth(), source:getHeight()
        faded_copy = Blitbuffer.new(w, h, source:getType())
        faded_copy:blitFrom(source)
        faded_copy:lightenRect(0, 0, w, h, fading_amount)
        source = faded_copy
    end
    local bb = RenderImage:scaleBlitBuffer(source,
        math.floor(bookinfo.cover_w * scale), math.floor(bookinfo.cover_h * scale), false)
    if faded_copy then
        faded_copy:free()
    end
    if not bb then return "skip" end
    local dithered = ditherFaceBB(bb)
    if dithered then
        if bb ~= bookinfo.cover_bb then
            bb:free()
        end
        bb = dithered
    end
    FaceCache:putFolderFace(key, bb, mtime)
    return "built"
end

return MosaicMenu