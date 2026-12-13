local addonName, ns = ...
local Options = ns.Options
local H = Options and Options.helpers
if not H then return end

-- The page tables only. The window, the row factories and the flow helpers live in Options.lua, which
-- is listed right before this file, so everything they hand over is on the module table by the time
-- the aliases below run. Two files keep each main chunk clear of the compiler's 200 local limit.
local ANCHORS, ANCHOR_LABELS, ANGLE_KEYS, Bags = H.ANCHORS, H.ANCHOR_LABELS, H.ANGLE_KEYS, H.Bags
local L, STYLES, STYLE_LABELS, T = H.L, H.STYLES, H.STYLE_LABELS, H.T
local THEME_KEYS, Theme, angleGet, angleSet = H.THEME_KEYS, H.Theme, H.angleGet, H.angleSet
local autoField, bg, colsGet, colsSet = H.autoField, H.bg, H.colsGet, H.colsSet
local dbField, edgeGet, edgeSet, field = H.dbField, H.edgeGet, H.edgeSet, H.field
local flow, fontGet, fontKeys, fontSet = H.flow, H.fontGet, H.fontKeys, H.fontSet
local gapGet, gapSet, hideFieldsGet, hideFieldsSet = H.gapGet, H.gapSet, H.hideFieldsGet, H.hideFieldsSet
local localeGet, localeKeys, localeLabel, localeSet = H.localeGet, H.localeKeys, H.localeLabel, H.localeSet
local lockGet, lockSet, mergeGet, mergeSet = H.lockGet, H.lockSet, H.mergeGet, H.mergeSet
local mmHideGet, mmHideSet, onOf, pinHint = H.mmHideGet, H.mmHideSet, H.onOf, H.pinHint
local relayout, sClearGet, sClearSet, sLinkGet = H.relayout, H.sClearGet, H.sClearSet, H.sLinkGet
local sLinkSet, sizeGet, sizeSet, styleField = H.sLinkSet, H.sizeGet, H.sizeSet, H.styleField
local styleGet, styleSet, themeGet, themeLabel = H.styleGet, H.styleSet, H.themeGet, H.themeLabel
local themeSet, zoomGet, zoomSet = H.themeSet, H.zoomGet, H.zoomSet

local function gridAlphaGet() return tonumber(WarpeeDB and WarpeeDB.gridAlpha) or 0 end
local function gridAlphaSet(v) WarpeeDB.gridAlpha = v; Theme:ApplyGridAlpha() end
local function winAlphaGet() return tonumber(WarpeeDB and WarpeeDB.transparency) or 0 end
local function winAlphaSet(v) WarpeeDB.transparency = v; Theme:ApplyWindowAlpha() end
local gaugeGet, gaugeSet     = field("showGauge")
local fav = {}
fav.showGet = function() return ns.Fav:Enabled() end
fav.showSet = function(v)
  WarpeeDB.favShow = v and true or false
  relayout()
end
fav.recentBagsGet = function() return ns.Recent and ns.Recent:BagsOn() end
fav.recentBagsSet = function(v)
  WarpeeDB.recentBags = v and true or false
  relayout()
end
fav.recentPocketGet = function() return ns.Recent and ns.Recent:PocketOn() end
fav.recentPocketSet = function(v)
  WarpeeDB.recentPocket = v and true or false
  relayout()
end
-- The row that empties with the bags: a stored switch with nothing to repaint, because the list it
-- governs is dropped at the next close, not at the click.
fav.recentClearGet = function() return ns.Recent and ns.Recent:ClearOnClose() end
fav.recentClearSet = function(v) WarpeeDB.recentClearClose = v and true or false end
-- The pocket keys whose redraw belongs to this page are declared here through the same writer; the rest
-- are written by the window (Windows/Pocket.lua), where their redraw lives. Snapping is only stored: no
-- window draws it until the next open. No row below stores a pocket key itself, so each key has one writer
-- and no surface can forget the pass behind it.
local setPocketShow = ns.Setting("pocketShow", function(v)
  if ns.Pocket then
    -- Switched on is a request for the window, not just permission for it: the pocket has no button on the
    -- bags' header (POCKET_BTN), and the old branch only reopened a pocket that was standing at that
    -- moment, so the toggle re-armed a window that was never there. The window is opened here, once, and
    -- only if it is not already up.
    local w = ns.Pocket.frame
    if v then
      if not (w and w:IsShown()) then ns.Pocket:Open() end
    else
      ns.Pocket:Apply()
    end
  end
  relayout()
end)
local setPocketWithBags = ns.Setting("pocketWithBags", function(v)
  -- Switched on while the bags are already up: the same rule as on an open, so an automatic open with
  -- Ignore bag auto-open on leaves the pocket alone, and a hand open takes a standing pocket along.
  if v and ns.Bags and ns.Bags.frame and ns.Bags.frame:IsShown() and ns.OpenPocketWithBags then
    ns.OpenPocketWithBags(ns.autoOpened ~= nil)
  end
  relayout()
end)
local setPocketHandOnly = ns.Setting("pocketHandOnly")
local setPocketSnap = ns.Setting("pocketSnap")

fav.pkGet = function() return ns.Pocket and ns.Pocket:Enabled() end
fav.pkSet = function(v) setPocketShow(v and true or false) end
fav.pkWithGet = function() return WarpeeDB.pocketWithBags ~= false end
fav.pkHandGet = function() return WarpeeDB.pocketHandOnly == true end
fav.snapGet = function() return WarpeeDB.pocketSnap ~= false end
fav.snapSet = function(v) setPocketSnap(v and true or false) end
fav.pkWithSet = function(v) setPocketWithBags(v and true or false) end
fav.pkHandSet = function(v) setPocketHandOnly(v and true or false) end
fav.pkLockGet = function() return ns.Pocket and ns.Pocket:Locked() end
fav.pkLockSet = function(v) if ns.Pocket then ns.Pocket:SetLock(v) end end
fav.pkRowsGet = function() return ns.Pocket and ns.Pocket:Rows() or ns.PocketRowsDefault or 4 end
fav.pkRowsSet = function(v) if ns.Pocket then ns.Pocket:SetRows(v) end end
fav.pkRecentTwoGet = function() return ns.Pocket and ns.Pocket:RecentRows() == 2 end
fav.pkRecentTwoSet = function(v) if ns.Pocket then ns.Pocket:SetRecentTwo(v) end end
fav.pkColsGet = function() return ns.Pocket and ns.Pocket:Cols() or ns.PocketColsDefault or 6 end
fav.pkColsSet = function(v) if ns.Pocket then ns.Pocket:SetCols(v) end end
fav.pkSizeGet = function()
  return ns.PocketIconSize()
end
fav.pkSizeSet = function(v) if ns.Pocket then ns.Pocket:SetIconSize(v) end end
local lettersGet, lettersSet = field("goldLetters")
local onlyGet, onlySet       = field("goldOnly")
local blizzGet, blizzSet     = field("goldBlizzard")

-- The separator is what is left of the old gold format list: it decides the digits between the hundreds of
-- a grouped amount, and, where it is a comma or a dot, the decimal sign the folded form writes too. Spaces,
-- no separator at all and an apostrophe cannot stand in a fraction ("1 2 M" reads as two numbers, "1'2 M"
-- as two words), so with those three the compact form keeps the sign its own language uses, which is the
-- sign it had before the two settings were split.
-- The list opens on the shipped answer and then widens from nothing to a mark: no grouping at all, then the
-- four marks from the lightest to the heaviest (a space, a comma, a dot, an apostrophe). A player reading the
-- dropdown top to bottom reads the setting the same way the digits do, and the first entry is the default.
local SEP_FORMATS = { "none", "spaces", "commas", "dots", "apostrophe" }
local SEP_LABELS = {
  commas     = "Commas (1,234)",
  dots       = "Dots (1.234)",
  spaces     = "Spaces (1 234)",
  none       = "None (1234)",
  apostrophe = "Apostrophe (1'234)",
}
local function sepGet()
  local v = WarpeeDB and WarpeeDB.goldFormat
  -- Anything the list no longer holds reads as the shipped answer: a save written by another version, or one
  -- whose value this build dropped, must leave the dropdown on a real pick instead of a raw key.
  return (v and SEP_LABELS[v]) and v or "none"
end
local function sepSet(v) WarpeeDB.goldFormat = v; relayout() end
-- The folded form is a switch of its own now, not a fourth separator: commas in the hundreds and folded big
-- numbers are two answers. While it is on, the three coin rows below go off, because the compact sum writes
-- its own unit and no coin, so a coin or a letter beside it could only contradict the figure.
local function shortGet() return Bags.goldShort end
local shortSet = ns.Setting("goldShort", relayout, Bags)
-- Drag-to-pin mode for the grouped view: whether dropping a piece on a section pins it there. Off keeps
-- the editor the only way to pin; Alt (the default) pins only while Alt is held, so a plain drag never
-- leaves a surprise pin; Always pins on every section drop.
local PIN_DRAG_MODES = { "off", "alt", "on" }
local PIN_DRAG_LABELS = {
  off = "Off",
  alt = "Alt while dragging",
  on  = "Always",
}
local function pinDragGet() return WarpeeDB.catPinDrag or "alt" end
local function pinDragSet(v) WarpeeDB.catPinDrag = v end
local bankColsGet, bankColsSet = dbField("bankCols")
local wbColsGet, wbColsSet     = dbField("warbandCols")
local bankSizeGet, bankIconSizeSet = dbField("bankIconSize")
local function bankSizeSet(v) ns.BumpCellSize(); bankIconSizeSet(v) end
local wbSizeGet, wbIconSizeSet = dbField("warbandIconSize")
local function wbSizeSet(v) ns.BumpCellSize(); wbIconSizeSet(v) end

local function anchorKeys() return ANCHORS end
local function anchorLabel(k) return ANCHOR_LABELS[k] or k end

-- The way the bags' currency row grows, on the list under the reagent block since it names a band of
-- the window the same way. Left to right is the plain walk; right to left mirrors it; from the middle
-- centres each line. Stored on the profile and re-read on the next layout.
local CUR_DIRS = { "ltr", "rtl", "center" }
local CUR_DIR_LABELS = { ltr = "Left to right", rtl = "Right to left", center = "From the middle" }
local function curDirGet() return (WarpeeDB and WarpeeDB.curDir) or "center" end
local function curDirSet(v)
  WarpeeDB.curDir = v
  if ns.Cur and ns.Cur.Apply then ns.Cur:Apply(true) end
  relayout()
end
local CUR_STYLES = { "icons", "compact" }
local function curStyleGet() return (WarpeeDB and WarpeeDB.curStyle) or "icons" end
local function curStyleSet(v)
  WarpeeDB.curStyle = v
  if ns.Cur and ns.Cur.Apply then ns.Cur:Apply(true) end
  relayout()
end

local aucGet, aucSet   = autoField("auction")
local bankGet, bankSet = autoField("bank")
local gbGet, gbSet     = autoField("guildbank")
local mailGet, mailSet = autoField("mail")
local profGet, profSet = autoField("professions")
local tradeGet, tradeSet = autoField("trade")
local vendGet, vendSet = autoField("vendor")
local upgGet, upgSet   = autoField("itemupgrade")
local cataGet, cataSet = autoField("catalyst")

-- One list, no subs: appearance first, then the addon's own switches, then money last under its heading.
-- Ten rows read as one screenful, so the strip would buy nothing here; the window behaviour moved out to
-- the Grid tab, where the bags it opens live.
local GENERAL_PAGE = {
  list = {
      { type = "select", name = "Theme", col = 1, of = 2, get = themeGet, set = themeSet,
        keys = function() return THEME_KEYS end, label = themeLabel,
        desc = "Color scheme for the whole addon." },
      { type = "select", name = "Slot background", col = 2, of = 2,
        get = styleGet, set = styleSet,
        keys = function() return STYLES end, label = function(k) return STYLE_LABELS[k] or k end,
        desc = "What sits behind every icon. Transparent shows the plate through the slot, Highlight lifts it out, Solid closes it off." },
      { type = "select", name = "Language", col = 1, of = 2, get = localeGet, set = localeSet,
        keys = localeKeys, label = localeLabel,
        desc = "Language for the addon's own text. Item names always come from the game." },
      -- The row names the face the window is drawn in. A pick whose addon is off stays in the save
      -- (ns.Fonts:Shown explains why) and comes back with the font, so what is shown is the default
      -- that is drawing in its place rather than a name the list no longer holds.
      { type = "select", name = "Font", col = 2, of = 2,
        get = function() return ns.Fonts:Shown(fontGet()) end,
        set = function(v) fontSet(v); Options:ApplyFont() end,
        keys = fontKeys, label = function(k) return k end,
        desc = "Used for every label Warpee draws. Other addons can add to this list." },
      -- Points added to the heads alone. The client cannot tell how heavy a face is (a font arrives as a
      -- path, a size and flags, with no glyph metrics), so a light cut and a bold one saved under the same
      -- filename are the same font to it, and the weight a heading needs is the player's call.
      { type = "range", name = "Heading size", min = 0, max = 4, step = 1,
        get = function() return tonumber(WarpeeDB and WarpeeDB.headingSize) or 0 end,
        set = function(v)
          WarpeeDB.headingSize = math.max(0, math.min(4, math.floor((tonumber(v) or 0) + 0.5)))
          -- A new style generation, so the bank, the pocket and the two list heads rebuild their cached
          -- picture instead of keeping the heights they drew at the old size.
          Bags.styleGen = (Bags.styleGen or 0) + 1
          relayout()
        end,
        desc = "How many points larger section names, list heads and the group band are drawn. A thin face usually reads better a point or two up." },
      -- The two window transparencies share a row, plate on the left and the window itself on the right:
      -- both are drawn by the same plate under the same items, so they are read as one pair.
      { type = "range", name = "Plate opacity", min = 0, max = 1, step = 0.01, half = "left",
        get = gridAlphaGet, set = gridAlphaSet,
        desc = "The plate behind the items, over the window's own background. At 0 it is invisible; raised, it covers the window up to the header." },
      { type = "range", name = "Transparency", min = 0, max = 1, step = 0.01, half = "right",
        get = winAlphaGet, set = winAlphaSet,
        desc = "See-through windows." },
      -- The bag windows' own search boxes, ahead of the lock that hangs the windows they search.
      { type = "toggle", name = "Clear search on close", col = 1, get = sClearGet, set = sClearSet,
        desc = "Empty the search box when the window closes, so it opens unfiltered next time." },
      { type = "toggle", name = "Search bags and bank together", col = 2, get = sLinkGet, set = sLinkSet,
        desc = "While both windows are open, typing in either box searches both at once." },
      { type = "toggle", name = "Hide minimap icon", get = mmHideGet, set = mmHideSet,
        desc = "Takes the Warpee button off the minimap." },
      -- The block reads in the order the answers depend on one another: the separator is the digits
      -- themselves (the hundreds' grouping and the folded decimal) and holds in both modes, so it opens the
      -- block. The switches are added below, in two columns of two where the fold is offered and as one row
      -- of three where it is not.
      { type = "header", name = "Money" },
      { type = "select", name = "Separator", get = sepGet, set = sepSet,
        keys = function() return SEP_FORMATS end, label = function(k) return SEP_LABELS[k] or k end,
        desc = "What sits between the hundreds of a large amount, and the decimal sign of the compact form. Only a comma or a dot can stand in a fraction, so Spaces, None and Apostrophe leave the compact form its own language's sign." },
  },
}

-- The money switches: the left column and the right one hold two each, in the order they apply -- the
-- switch that folds and greys the others, then the purse (which coins, and how they are written), then the
-- coin art, which only says anything while the letters are off.
-- Forever is offered no fold at all: it writes the exact purse at every amount, so there is no switch to
-- offer, and the three that remain stand on one row instead of leaving a hole in the column it would have
-- held.
do
  local rows
  if ns.IsForever then
    rows = {
      { type = "toggle", name = "Gold only", col = 1, of = 3, get = onlyGet, set = onlySet,
        desc = "Show gold only, hide silver and copper." },
      { type = "toggle", name = "Coin letters", col = 2, of = 3, get = lettersGet, set = lettersSet,
        desc = "On = g/s/c letters. Off = coin icons." },
      -- The coin the money line draws when the letters are off. Off (the default) is Warpee's own coin, on
      -- is the coin the client writes every other amount in the game with. Gated by the letters: a letter
      -- outranks both coins.
      { type = "toggle", name = "Blizzard icons", col = 3, of = 3, get = blizzGet, set = blizzSet,
        disabled = function() return lettersGet() end,
        desc = "Coin on the money line while the letters are off: the client's own icons, or Warpee's. Game tooltips keep the client's coin either way." },
    }
  else
    rows = {
      { type = "toggle", name = "Compact amounts", col = 1, of = 2, get = shortGet, set = shortSet,
        desc = "Fold 1000 into 1 K. A compact amount writes its own unit and no coin, so the coin switches below are off while it is on." },
      { type = "toggle", name = "Gold only", col = 2, of = 2, get = onlyGet, set = onlySet,
        disabled = function() return shortGet() end,
        desc = "Show gold only, hide silver and copper." },
      { type = "toggle", name = "Coin letters", col = 1, of = 2, get = lettersGet, set = lettersSet,
        disabled = function() return shortGet() end,
        desc = "On = g/s/c letters. Off = coin icons." },
      -- The coin the money line draws when the letters are off, standing beside them: a letter outranks both
      -- coins, and a compact sum writes no coin at all.
      { type = "toggle", name = "Blizzard icons", col = 2, of = 2, get = blizzGet, set = blizzSet,
        disabled = function() return shortGet() or lettersGet() end,
        desc = "Coin on the money line while the letters are off: the client's own icons, or Warpee's. Game tooltips keep the client's coin either way." },
    }
  end
  for _, row in ipairs(rows) do GENERAL_PAGE.list[#GENERAL_PAGE.list + 1] = row end
end

local POCKET_PAGE = {
  { type = "toggle", name = "Pocket window", col = 1, get = fav.pkGet, set = fav.pkSet,
    desc = pinHint(
      "A small window of bookmark cells beside the bags, opened by its own key. Drag an item into a cell and the cell keeps it, wherever the item moves in your bags. Drag a cell onto another to swap them, and hovering a cell and pressing %s empties it.",
      "A small window of bookmark cells beside the bags, opened by its own key. Drag an item into a cell and the cell keeps it, wherever the item moves in your bags. Drag a cell onto another to swap them, and a cell under the pointer can be emptied with a key of its own." ) },
  { type = "toggle", name = "Lock the pocket", col = 2,
    get = fav.pkLockGet, set = fav.pkLockSet,
    disabled = function() return not fav.pkGet() end,
    desc = "Keep the pocket where it is. Unlocked, the pocket can be dragged anywhere on screen." },
  { type = "toggle", name = "Open with bags", col = 1, get = fav.pkWithGet, set = fav.pkWithSet,
    disabled = function() return not fav.pkGet() end,
    desc = "The pocket opens and closes together with the bags, both when you open them and when a window opens them for you." },
  -- The narrower half of Open with bags, standing in its own half of the same row: a window opening the
  -- bags for the player is not a hand on them. The name points at what it ignores, not at what it stops:
  -- the bags still open, only the pocket stays out.
  { type = "toggle", name = "Ignore bag auto-open", col = 2,
    get = fav.pkHandGet, set = fav.pkHandSet,
    disabled = function() return not fav.pkGet() or not fav.pkWithGet() end,
    desc = "The bags still open — only the pocket stays out of a window's auto-open (mail, auction, vendor). Opening the bags yourself still brings it." },
  { type = "toggle", name = "Recent in the pocket", col = 1,
    get = fav.recentPocketGet, set = fav.recentPocketSet,
    disabled = function() return not fav.pkGet() end,
    desc = "The same recent row as in the bags, above the pocket cells. Clearing it in one window clears it in the other." },
  { type = "toggle", name = "Snap to windows", col = 2,
    get = fav.snapGet, set = fav.snapSet,
    disabled = function() return not fav.pkGet() end,
    desc = "Near the bags or the bank, the pocket lines up with it and holds that seam when the window resizes. When the bags or the bank are moved, the pocket keeps its offset and comes along." },
  { type = "toggle", name = "Two recent rows",
    get = fav.pkRecentTwoGet, set = fav.pkRecentTwoSet,
    disabled = function() return not fav.pkGet() or not fav.recentPocketGet() end,
    desc = "A second row of recent items in the pocket, so a narrow pocket still has room. Off leaves one row." },
  { type = "select", name = "Pocket growth corner",
    get = function() return angleGet("pocketPos") end,
    set = function(v) angleSet("pocketPos", v) end,
    keys = function() return ANGLE_KEYS end, label = anchorLabel,
    disabled = function() return not fav.pkGet() end,
    desc = "The corner the pocket hangs from. Snapping it against another window sets this by itself." },
  { type = "keybind", name = "Pocket key", binding = "WARPEE_POCKET",
    disabled = function() return not fav.pkGet() end,
    desc = "The key that opens and closes the pocket. Click, then press a key, mouse button or wheel, with Shift, Ctrl or Alt; right-click clears, Escape cancels." },
  { type = "header", name = "Pocket size", key = "pocketsize" },
  { type = "range", name = "Pocket rows", min = 1, max = 6, step = 1, half = "left",
    section = "pocketsize",
    get = fav.pkRowsGet, set = fav.pkRowsSet,
    disabled = function() return not fav.pkGet() end,
    desc = "How many rows of cells the pocket window holds." },
  { type = "range", name = "Pocket slots per row", min = 4, max = 8, step = 1, half = "right",
    section = "pocketsize",
    get = fav.pkColsGet, set = fav.pkColsSet,
    disabled = function() return not fav.pkGet() end,
    desc = "How wide the pocket window grows." },
  { type = "range", name = "Pocket slot size", min = 24, max = 56, step = 1,
    section = "pocketsize",
    get = fav.pkSizeGet, set = fav.pkSizeSet,
    disabled = function() return not fav.pkGet() end,
    desc = "A size of its own; a pocket without one follows the bag slot size." },
}

-- Skipping Forever's ammo switch must not leave an empty half-row on Retail.
local function markerRows()
  -- The craft tier's pair, the track color's and the six marker switches are made here rather than at the
  -- top of the chunk: this chunk spends all 200 locals Lua allows it, and one pair more stopped the whole
  -- file from compiling -- the window then opened with no pages at all (and the client warned about the 200
  -- local limit). A getter and a setter that this page's rows read are this function's own business, and
  -- here they cost the chunk nothing.
  local craftGet, craftSet = styleField("craftTier")
  local tColorGet, tColorSet = styleField("trackColorIlvl")
  local questGet, questSet     = styleField("questMarks")
  local newGet, newSet         = styleField("newItemGlow")
  local junkGet, junkSet       = styleField("junkCoin")
  local unusableGet, unusableSet = styleField("unusableBorder")
  local qColorGet, qColorSet   = styleField("qualityColorIlvl")
  local qBorderGet, qBorderSet = styleField("qualityBorder")
  -- The page reads in two halves. First the number the cell prints and the marks that sit on the item
  -- itself, then the edge of the cell. Inside each half every pair is a left and a right column that belong
  -- together, so the eye can walk down one thing and find its neighbour beside it.
  local rows = {
    -- The number, left and right: the quality it came with on the left, the track it sits on on the right.
    -- These two lead because everything below is a mark around the icon rather than the item's own digits.
    { type = "toggle", name = "Item level by quality", col = 1, get = qColorGet, set = qColorSet,
      disabled = function() return not ns.Badge("ilvl").on end,
      desc = "Tint the item level number with the item's quality color." },
    -- The Forever build has no upgrade tracks: its gear carries a level and a quality and nothing above them,
    -- so a switch that colors by track would offer a choice that can never show. The row is not built there
    -- at all, the way the craft rank row is not built on retail.
    { type = "toggle", name = "Item level by track", col = 2, get = tColorGet, set = tColorSet,
      disabled = function() return not ns.Badge("ilvl").on end,
      hidden = function() return ns.IsForever end,
      desc = "Tint the item level number by its upgrade track, Explorer through Myth; a crafted piece takes the hue of the tier it was made at." },
    -- Marks on the item itself, in the order a player reads them: what is new, what a quest wants, what the
    -- rules would sell, what a craft rolled.
    { type = "toggle", name = "New item glow", col = 1, get = newGet, set = newSet,
      desc = "Quality-colored glow on items the game still counts as new." },
    { type = "toggle", name = "Quest marker", col = 2, get = questGet, set = questSet,
      desc = "The exclamation mark on items for quests you have not picked up yet. Not shown in the warband bank." },
    { type = "toggle", name = "Junk coin", col = 1, get = junkGet, set = junkSet,
      desc = "A copper coin on gray junk: the coin the Sell button wears in gold, copper because the rules would sell it, not you." },
    -- Gear is the one place the ceiling is the game's own window: a crafted piece wears its rhombus only
    -- while the professions window stands. The item button carries a flag that outranks the window, and the
    -- row is that flag on every gear cell. Consumables and reagents are not in it -- they wear their rank
    -- with the row off just the same, which is the look those cells have always had.
    { type = "toggle", name = "Gear craft rank", col = 2, hidden = function() return ns.IsForever end,
      get = craftGet, set = craftSet,
      desc = "The rhombus in the corner of crafted armor, weapons and profession equipment: the rank the piece rolled. Kept on the cell in the bags even with the professions window closed; consumables and reagents wear theirs either way." },
    -- Then the edge: the ring around the cell, the rule that overrides it, and the two container tints that
    -- paint a whole run of slots rather than one item.
    { type = "toggle", name = "Quality border", col = 1, get = qBorderGet, set = qBorderSet,
      desc = "A border in the item's quality color; quest items take the quest yellow. Reagent and unwearable borders come first." },
    { type = "toggle", name = "Unwearable border", col = 2, get = unusableGet, set = unusableSet,
      desc = "Red border around gear your character cannot wear." },
    { type = "toggle", name = "Reagent border", col = 1,
      get = function() return Bags.reagentTint end,
      set = function(v)
        Bags.reagentTint = v
        WarpeeDB.reagentTint = v
        Bags.styleGen = (Bags.styleGen or 0) + 1
        relayout()
      end,
      desc = "Tint the slots of the reagent bag, the reagent bank and a profession bag." },
    -- The ammo run's ring is a marker like the reagent bag's, so it wears the same switch: one toggle for a
    -- quiver, an ammo pouch and a soul bag, because they are one block under two captions. Off, those cells
    -- keep the ordinary edge; Hide ammo / souls is a different question and still takes the run out whole.
    { type = "toggle", name = "Ammo / soul border", col = 2, hidden = function() return not ns.IsForever end,
      get = function() return Bags.ammoTint end,
      set = function(v)
        Bags.ammoTint = v
        WarpeeDB.ammoTint = v
        Bags.styleGen = (Bags.styleGen or 0) + 1
        relayout()
      end,
      desc = "Tint the slots of the quiver, the ammo pouch and the soul bag, in the grouped view too." },
    { type = "range", name = "Border thickness", min = 1, max = 6, step = 1,
      get = edgeGet, set = edgeSet,
      desc = "Thickness of the slot border." },
  }
  local col = 1
  for _, spec in ipairs(rows) do
    if spec.col and not (spec.hidden and spec.hidden()) then
      spec.col = col
      col = 3 - col
    end
  end
  return rows
end

local ITEMS_PAGE = {
  subs = {
    { name = "Markers", list = markerRows() },
    { name = "Badges", list = {
  { type = "badges", section = "badges",
    desc = "Drag a badge onto the preview, or click the spot on it. Left-click a name to show that badge, right-click to hide it." },
  { type = "toggle", name = "Show only the selected badge", col = 1, section = "badges",
    get = bg.soloGet, set = bg.soloSet,
    desc = "Hide every badge on the preview except the selected one." },
  { type = "select", col = 2, section = "badges", get = bg.aGet, set = bg.aSet,
    keys = bg.alignKeys, label = bg.alignLabel, hidden = bg.isTex,
    desc = "Growth direction: which way the badge grows when the value gets longer." },
  { type = "select", name = "Corner", get = bg.cGet, set = bg.cSet, section = "badges",
    keys = anchorKeys, label = anchorLabel,
    desc = "Which corner of the slot the badge is pinned to." },
  { type = "range", name = "X offset", min = -56, max = 56, step = 1, section = "badges",
    get = bg.xGet, set = bg.xSet, half = "left" },
  { type = "range", name = "Y offset", min = -56, max = 56, step = 1, section = "badges",
    get = bg.yGet, set = bg.ySet, half = "right" },
  -- One number, two units, on purpose: a texture badge stores a share of its reference cell (0.4-0.6),
  -- a text badge stores pixels at the cell it was set on (6-24), and bg.sSet pins that reference when
  -- the field is written. That is why the two sliders share the field with different ranges and only
  -- one of them is ever shown -- this is not a duplicated binding.
  { type = "range", name = "Text size", min = 6, max = 24, step = 1, section = "badges",
    get = bg.sGet, set = bg.sSet, hidden = bg.isTex },
  -- The craft rank is a picture, so it is sized in pixels like the text and stepped one pixel at a time. One
  -- row, its own label: calling it "Text size" while a rhombus is selected would be a lie.
  { type = "range", name = "Icon size", min = 6, max = 24, step = 1, section = "badges",
    get = bg.sGet, set = bg.sSet, hidden = function() return not bg.def().px end },
  { type = "range", name = "Badge scale", min = 0.4, max = 0.6, step = 0.02, section = "badges",
    get = bg.sGet, set = bg.sSet,
    hidden = function() return bg.isText() or bg.def().px end,
    desc = "How much of the slot the coin and the padlock take." },
  { type = "range", name = "Letters", min = 2, max = 8, step = 1, section = "badges",
    get = bg.kGet, set = bg.kSet, hidden = bg.notFit,
    desc = "How many letters of the set name to show." },
  { type = "header", name = "Badge order", key = "badgeorder" },
  { type = "description", section = "badgeorder",
    name = "The badge at the top of the list draws over the ones below it. The stack count always stays at the bottom." },
  { type = "badgeorder", section = "badgeorder" },
    } },
  },
}

-- Forever has no Warband bank, so its split and name menus only offer bags and the character bank.
local SURFACES = ns.IsForever and { "bags", "bank" } or { "bags", "bank", "warband" }
-- The grouped view cannot offer the Warband bank on its own: the bank reads one flag for both of its tab
-- sets, because the window shows either behind its mode picker, and a third tick here would be a switch the
-- game has nothing to answer. So this row asks about the bags and the bank, and the bank's tick covers every
-- tab the bank window can show.
local VIEW_SURFACES = { "bags", "bank" }
local SURFACE_WORDS = { bags = "Bags", bank = "Bank", warband = "Warband" }

-- A window drawing sections has nothing to split into blocks or to name, so the block rows drop its box
-- while it is grouped. The Warband tab answers to the bank's flag, since the bank window shows either of
-- its tab sets behind one mode picker.
local function grouped(k)
  if k == "bags" then return flow.catGet() end
  return flow.bankCatGet()
end

-- One row that asks which windows an option covers instead of carrying a checkbox for each: the menu keeps
-- its own set of ticks and stays open while they are picked, and the row reads the set back on its face.
-- `disable` greys the row where the option has nothing to act on, taken per row rather than per surface,
-- since one row now answers for every window at once; the row keeps its place so the group keeps its shape.
-- The grouped-view row carries no gate, so the way back out of a grouped pair of windows never sits behind
-- the very state it set.
local function surfaceRow(name, surfaces, desc, getters, setters, disable, off, col)
  -- The windows this row can still act on. A window that draws sections has no blocks to split and no names
  -- to put over them, so its box is not offered: a tick that does nothing is worse than no tick at all.
  -- With every window out of play the list is left whole, because the row is greyed by then and an empty
  -- menu reads as broken rather than as inapplicable.
  local function offered()
    if not off then return surfaces end
    local out = {}
    for i = 1, #surfaces do
      local k = surfaces[i]
      if not off(k) then out[#out + 1] = k end
    end
    return #out > 0 and out or surfaces
  end
  return {
    type = "select", name = name, multi = true, desc = desc, col = col,
    disabled = disable,
    keys = offered,
    label = function(k) return SURFACE_WORDS[k] end,
    isOn = function(k) return getters[k]() end,
    toggle = function(k)
      setters[k](not getters[k]())
      -- The rest of the page answers to these sets, the gap slider and the order pair among them, so one
      -- more row pass lets them follow the tick. A row pass and not a reflow: the list stays open for the
      -- next tick and the page keeps the scroll it had.
      Options:RefreshSoon()
    end,
    summary = function()
      -- A greyed row acts on nothing, so its face says Off rather than the saved ticks: those stay stored
      -- and come back when the windows ungroup, but while grouped they are not what the row does.
      if disable and disable() then return T("Off") end
      local out = {}
      local list = offered()
      for i = 1, #list do
        local k = list[i]
        if getters[k]() then out[#out + 1] = T(SURFACE_WORDS[k]) end
      end
      return #out > 0 and table.concat(out, ", ") or T("Off")
    end,
  }
end

local SPLIT_ON  = { bags = flow.splitGet, bank = flow.splitBankGet, warband = flow.splitWbGet }
local SPLIT_SET = { bags = flow.splitSet, bank = flow.splitBankSet, warband = flow.splitWbSet }
local NAME_ON   = { bags = flow.nameBagsGet, bank = flow.nameBankGet, warband = flow.nameWbGet }
local NAME_SET  = { bags = flow.nameBagsSet, bank = flow.nameBankSet, warband = flow.nameWbSet }
local VIEW_ON   = { bags = flow.catGet, bank = flow.bankCatGet }
local VIEW_SET  = { bags = flow.catSet, bank = flow.bankCatSet }

-- A window without split has no blocks to name, so the names row drops its box the way the block rows
-- drop grouped windows; with split off everywhere the row greys out whole. Ticks stay stored throughout
-- and come back with the split, the same as with grouping.
local function unsplit(k)
  if grouped(k) then return true end
  local f = SPLIT_ON[k]
  return not (f and f())
end
local function namesGone()
  if flow.gridGone() then return true end
  for _, k in ipairs(SURFACES) do
    if SPLIT_ON[k] and SPLIT_ON[k]() then return false end
  end
  return true
end

-- The bank's rows. Two tab sets on retail, where the character bank and the Warband bank each keep their own
-- width and their own icon size: the pairs then say which of the two banks a number belongs to. Forever has one
-- bank, so those four numbers are two, and they are read together -- the size of a cell and how many of them a
-- row holds describe the same grid. The count stands opposite the size it belongs to and the shape heading,
-- which there would stand over nothing, leaves the page with the rows it named.
local function bankRows()
  local size = { type = "range", name = "Bank slot size", min = 24, max = 56, step = 1,
    get = bankSizeGet, set = bankSizeSet, half = "left" }
  local wbSize = { type = "range", name = "Warband slot size", min = 24, max = 56, step = 1,
    get = wbSizeGet, set = wbSizeSet, half = "right", hidden = ns.ForeverOnly }
  local cols = { type = "range", name = "Bank slots per row", min = 8, max = 40, step = 1,
    get = bankColsGet, set = bankColsSet, half = "left" }
  local wbCols = { type = "range", name = "Warband slots per row", min = 8, max = 40, step = 1,
    get = wbColsGet, set = wbColsSet, half = "right", hidden = ns.ForeverOnly }
  -- The window's place on the screen, ahead of the shape: a corner belongs to one window and answers to the tab
  -- above, not to the shape below it. The lock holding both windows stands on the Layout list.
  local corner = { type = "select", name = "Bank growth corner",
    get = function() return angleGet("bankPos") end,
    set = function(v) angleSet("bankPos", v) end,
    keys = anchorKeys, label = anchorLabel,
    desc = "The corner of the screen the bank window hangs from. It grows away from that corner as the tabs fill." }
  if ns.IsForever then
    cols.half = "right"
    return { size, cols, corner }
  end
  return { size, wbSize, corner, { type = "header", name = "Grid shape" }, cols, wbCols }
end

local GRID_PAGE = {
  subs = {
    { name = "Layout", list = {
      -- The tab names the page; headings below separate grid order from window placement.
      surfaceRow("Category view", VIEW_SURFACES,
        "Lay the containers out in labelled sections instead of one grid: equipment, consumables, reagents and the rest, with anything left over under Other. Tick each window you want it in.",
        VIEW_ON, VIEW_SET),
      surfaceRow("Separate bags and tabs", SURFACES,
        "Draw every bag and every bank tab on its own, with a gap between them, in the windows you tick. The reagent bag stands apart already and joins the row of blocks with the bags; one merged into them is separated again the moment the bags go on.",
        SPLIT_ON, SPLIT_SET, flow.gridGone, grouped, 1),
      surfaceRow("Name bags and tabs", SURFACES,
        "Name each one over its cells with the bag or tab it holds, in the windows you tick. A name needs them drawn apart: a window left as one grid has nothing to name, and its gap does the separating alone.",
        NAME_ON, NAME_SET, namesGone, unsplit, 2),
      { type = "range", name = "Bags gap", min = flow.splitGapBagsMin, max = 40, step = 1,
        get = flow.splitGapBagsGet, set = flow.splitGapBagsSet,
        disabled = function() return (not Bags.splitBags) or flow.catGet() end, col = 1, of = 3,
        desc = "Space between one bag and the next. A bag that shows its name needs room for it, so the slider starts there." },
      { type = "range", name = "Bank gap", min = flow.splitGapBankMin, max = 40, step = 1,
        get = flow.splitGapBankGet, set = flow.splitGapBankSet,
        disabled = function() return (not Bags.splitBank) or flow.bankCatGet() end,
        col = 2, of = 3,
        desc = "The space between one bank tab and the next in the character bank. It starts at the room a name takes while that window draws its names." },
      { type = "range", name = "Warband gap", min = flow.splitGapWbMin, max = 40, step = 1,
        get = flow.splitGapWbGet, set = flow.splitGapWbSet,
        disabled = function() return (not Bags.splitWb) or flow.bankCatGet() end,
        col = 3, of = 3, hidden = ns.ForeverOnly,
        desc = "The space between one tab and the next in the Warband bank. It starts at the room a name takes while that window draws its names." },
      { type = "divider" },
      -- Spacing and zoom apply to every grid; sizes stay on each window's page.
      { type = "range", name = "Slot spacing", min = 0, max = 16, step = 1, get = gapGet, set = gapSet,
        half = "left", desc = "Gap between slots, in every grid." },
      { type = "range", name = "Icon zoom", min = 0.8, max = 1.2, step = 0.01,
        get = zoomGet, set = zoomSet, half = "right",
        desc = "1.00 fills the slot. Less shrinks the icon, more crops it." },
      -- Order switches apply to plain grids and grey out when both windows use categories.
      { type = "header", name = "Grid order",
        state = function()
          -- One pair of switches read by both plain grids, so the row says which grids those still are:
          -- a grouped window draws sections, and nothing here reaches it.
          local out = {}
          if not flow.catGet() then out[#out + 1] = T("Bags") end
          if not flow.bankCatGet() then out[#out + 1] = T("Bank") end
          return #out > 0 and table.concat(out, ", ") or nil
        end },
      { type = "toggle", name = "Fill grid upwards", col = 1, of = 2,
        get = flow.upGet, set = flow.upSet, disabled = flow.gridGone,
        desc = "The rows of cells stack from the bottom edge up, so the part-filled last row sits at the top." },
      { type = "toggle", name = "Reverse slot order", col = 2, of = 2,
        get = flow.revGet, set = flow.revSet, disabled = flow.gridGone,
        desc = "The bag slots run backwards, so the last slot of the last bag takes the first cell. Nothing moves inside your bags, only the order the slots are drawn in." },
      { type = "header", name = "Window position" },
      { type = "toggle", name = "Lock bags and bank", col = 1, get = lockGet, set = lockSet,
        desc = "Freeze the bags and the bank in place. Unlocked, they show X/Y fields along their bottom edge. Type a value, or nudge with the arrows (Shift = 10)." },
      { type = "toggle", name = "Hide X/Y fields", col = 2, get = hideFieldsGet, set = hideFieldsSet,
        disabled = function() return lockGet() end,
        desc = "The windows stay movable by dragging, but the X/Y fields are not drawn." },
    } },
    { name = "Bags", list = {
      { type = "range", name = "Slot size", min = 24, max = 56, step = 1, get = sizeGet, set = sizeSet,
        half = "left", desc = "Size of one slot in the bags." },
      { type = "range", name = "Slots per row", min = 6, max = 24, step = 1, get = colsGet, set = colsSet,
        half = "right", desc = "How wide the bag window grows." },
      { type = "header", name = "Window" },
      -- The window's own furniture, ahead of the reagent block that follows it: the bar in the header, the
      -- two rows over the grid, the key that clears a cell in one of them, and the corner it hangs from. The
      -- corner moved here from the General page, where it stood among the addon's own switches, away from the
      -- window it moves; the pocket has always kept its corner on its own page, and these follow it.
      -- New arrivals open the group: alone between the slider pairs and the heading it broke the rhythm, and
      -- the heading collects it.
      { type = "toggle", name = "Keep new items apart", col = 1,
        get = flow.newTopGet, set = flow.newTopSet, disabled = flow.catGet,
        desc = "New items stay apart from the rest of the bag so you can see what just arrived. Using an item or sorting restores the usual order; nothing moves in your bags." },
      { type = "toggle", name = "Capacity bar", col = 2, get = gaugeGet, set = gaugeSet,
        desc = "Fill bar in the bags header showing how full they are." },
      { type = "toggle", name = "Recent in bags", col = 1,
        get = fav.recentBagsGet, set = fav.recentBagsSet,
        desc = "A row above the favorites with what arrived this session, gray items aside. The oldest leaves when it fills; logging out or reloading clears it." },
      { type = "toggle", name = "Favorite slots", col = 2, get = fav.showGet, set = fav.showSet,
        desc = pinHint(
          "A row of slots above the grid, always in sight. Drag an item onto one to keep it a click away; hovering a slot and pressing %s clears it.",
          "A row of slots above the grid, always in sight. Drag an item onto one to keep it a click away; a slot under the pointer can be cleared with a key of its own." ) },
      { type = "toggle", name = "Clear recent on bags close",
        get = fav.recentClearGet, set = fav.recentClearSet,
        desc = "The list empties when the bags close, so the next opening starts empty. The pocket draws the same list and empties with it." },
      { type = "select", name = "Bags growth corner", col = 1, of = 2,
        get = function() return angleGet("pos") end,
        set = function(v) angleSet("pos", v) end,
        keys = anchorKeys, label = anchorLabel,
        desc = "The corner of the screen the bag window hangs from. It grows away from that corner as your bags fill." },
      { type = "keybind", name = "Clear favorite or pocket cell", binding = "WARPEE_UNPIN", col = 2, of = 2,
        desc = "The key that empties a favorite or pocket cell under the pointer. Click, then press a key, a mouse button or the wheel; a right click clears it, Escape cancels." },
      -- The containers the window draws, under one heading each client names its own way. Forever has a
      -- reagent bag as well -- container five, one bag with its own kind in it, plus the client's profession
      -- bags which hold one kind each -- so the block stands on both clients, and the quiver and the keyring
      -- stand beside it there. Retail carries one
      -- of them -- the reagent bag -- so its heading stays as it was and its three switches stand in two
      -- columns: hide and merge on one row, "on top" under the hide. Forever carries two more, the quiver and
      -- the keyring, and there the same five switches share one heading: two headings and five rows would
      -- push the page past the window, and no page of this window is made to scroll. The rows are the same
      -- objects on both clients; only their places and the heading above them differ, so nothing of
      -- Forever's layout moves.
      { type = "header", name = "Reagents", hidden = function() return ns.IsForever end },
      { type = "header", name = "Containers", hidden = function() return not ns.IsForever end },
      -- Pair by pair, the hide and the merge of each container, so the columns of a row belong together: the
      -- bag row, then the quiver's, then whatever is left. Retail has one pair, so hide and merge share its
      -- first row. Every row here greys out in the grouped view, which files the containers' slots by
      -- category instead and draws no block of its own for them.
      { type = "toggle", name = "Hide reagents", col = 1, of = 2,
        get = flow.hideGet, set = flow.hideSet, disabled = flow.catGet,
        desc = "Leave the reagent bag out of the window. Its slots still count in the header, and reagents still go into it." },
      -- One switch for both kinds of run the client keeps: the quiver's ammunition and a warlock's soul
      -- shards are the same block with a different caption, so they are hidden and laid out together.
      { type = "toggle", name = "Hide ammo / souls", col = 2, of = 2, hidden = function() return not ns.IsForever end,
        get = function() return WarpeeDB.hideAmmo == true end,
        set = function(v) WarpeeDB.hideAmmo = v and true or false; relayout() end,
        disabled = flow.catGet,
        desc = "Leave the quiver, the ammo pouch or the soul bag out of the window. Their slots still count in the header, and the client's own window still shows them." },
      { type = "toggle", name = "Merge reagents", col = ns.IsForever and 1 or 2, of = 2, get = mergeGet, set = mergeSet,
        disabled = function() return flow.noMerge() or flow.catGet() end,
        desc = "Lay the reagent bag out with the main bags, without its caption." },
      -- The quiver's merge is refused for the reason the bag's is, and for one of its own: the split view
      -- makes every bag a block, so there is nothing to lay into the sheet.
      { type = "toggle", name = "Merge ammo / souls", col = 2, of = 2, hidden = function() return not ns.IsForever end,
        get = function() return WarpeeDB.mergeAmmo == true end,
        set = function(v) WarpeeDB.mergeAmmo = v and true or false; relayout() end,
        disabled = function() return WarpeeDB.hideAmmo == true or Bags.splitBags or flow.catGet() end,
        desc = "Lay the quiver, the ammo pouch or the soul bag out with the main bags, without its caption. Their cells keep their bronze outline, so they still read as one run in the sheet." },
      -- The first of a pair on Forever, where the keyring's switch closes the group beside it; on retail it
      -- opens the second row alone, under the hide and merge above.
      { type = "toggle", name = "Reagents on top", col = 1, of = 2,
        get = flow.topGet, set = flow.topSet, disabled = function() return flow.offGet() or flow.catGet() end,
        desc = "Draw the reagent bag above the main bags instead of below them." },
      { type = "toggle", name = "Hide keys", col = 2, of = 2, hidden = function() return not ns.IsForever end,
        get = function() return WarpeeDB.hideKeys == true end,
        set = function(v) WarpeeDB.hideKeys = v and true or false; relayout() end,
        disabled = flow.catGet,
        desc = "Leave the keyring out of the window. The keys stay in the keyring, and the client's own window still opens it." },
      -- The currency block follows the reagents, as in the bag window.
      { type = "header", name = "Currencies" },
      { type = "toggle", name = "Hide currencies",
        get = function() return Bags.curStrip == false end,
        set = function(v)
          -- The header switch writes the same key; the store lives on the window.
          Bags:SetCurrenciesShown(not v)
          if ns.Cur and ns.Cur.Apply then ns.Cur:Apply() end
          relayout()
        end,
        desc = "The currencies the game tracks, in a row under the grid. Shift-click drops one, drag to reorder. The + at the end of the row, or a right-click on the header switch, opens the picker; a left-click shows or hides the row." },
      { type = "select", name = "Currency appearance", col = 1, of = 2,
        get = curStyleGet, set = curStyleSet,
        keys = function() return CUR_STYLES end,
        label = function(kk) return kk == "compact" and ns.L["Compact"] or ns.L["Icons"] end,
        desc = "How the currency row is drawn: full cells with the icon, or a narrow line of number and small icon by the gold." },
      { type = "select", name = "Currencies direction", col = 2, of = 2,
        get = curDirGet, set = curDirSet,
        keys = function() return CUR_DIRS end, label = function(k) return CUR_DIR_LABELS[k] or k end,
        desc = "The way the currency row grows. Left to right fills from the left edge; Right to left mirrors it, starting from the right edge; From the middle centres each line." },
    } },
    -- The bank's own numbers, apart from the bags: each of its two tab sets keeps its own width and its own
    -- icon size, since the character bank and the Warband bank hold different counts and are looked at at
    -- different times. One group, so no heading and no paragraph: the tab above names the page, the paired rows
    -- say which of the two banks each belongs to, and the corner row says where the window hangs.
    { name = "Bank", list = bankRows() },
    -- When the bags open on their own: beside the lock and the search pair that answer for the windows,
    -- and away from the addon's own switches.
    { name = "Auto-open bags", list = {
      { type = "description",
        name = "The bags open together with these windows and close with them again." },
      -- Paired by kind down each row: the two banks, then mail and the auction house, then the two
      -- face-to-face windows, then the two item stations. Professions trails alone.
      { type = "toggle", name = "Bank", col = 1, get = bankGet, set = bankSet },
      -- The guild bank keeps this row on both clients: retail reports the banker through the interaction
      -- manager and the classic client on its own event, and either way the switch behind it is this one.
      { type = "toggle", name = "Guild bank", col = 2, get = gbGet, set = gbSet },
      { type = "toggle", name = "Mail", col = 1, get = mailGet, set = mailSet },
      { type = "toggle", name = "Auction house", col = 2,
        get = aucGet, set = aucSet },
      { type = "toggle", name = "Vendor", col = 1, get = vendGet, set = vendSet },
      { type = "toggle", name = "Trade", col = 2,
        get = tradeGet, set = tradeSet },
      -- The Revival Catalyst window has no stable global string, so "Catalyst" is a Warpee key; the Item
      -- Upgrade window keeps one too, translated from the upgrader's own title, so the row reads the same in
      -- every client and the search index sees a plain label.
      { type = "toggle", name = "Item Upgrade", col = 1,
        get = upgGet, set = upgSet, hidden = ns.ForeverOnly },
      { type = "toggle", name = "Catalyst", col = 2, get = cataGet, set = cataSet,
        hidden = ns.ForeverOnly },
      { type = "toggle", name = "Professions", col = 1,
        get = profGet, set = profSet },
    } },
  },
}

-- The tooltip page's switches, gathered the way the vendor and pocket pages gather theirs: a page whose rows
-- are one table reads its getters off one table too, which is what keeps this chunk inside Lua's 200 locals
-- (it spends every one of them) and what keeps a page's own answers next to each other.
local tip = {}
tip.on      = function() return WarpeeDB.tipCounts ~= false end
tip.onSet   = function(v) WarpeeDB.tipCounts = v and true or false end
tip.bank    = function() return WarpeeDB.tipBank ~= false end
tip.bankSet = function(v) WarpeeDB.tipBank = v and true or false end
tip.wb      = function() return WarpeeDB.tipWarband ~= false end
tip.wbSet   = function(v) WarpeeDB.tipWarband = v and true or false end
tip.gold    = function() return WarpeeDB.tipGold ~= false end
tip.goldSet = function(v) WarpeeDB.tipGold = v and true or false end
-- The threshold the gold tooltip hides purses under, held in copper like every other amount here but
-- offered in gold: the list is what a player would name, not a copper figure.
tip.min     = function() return math.floor((tonumber(WarpeeDB.goldMin) or 0) / 10000) end
tip.minSet  = function(v) WarpeeDB.goldMin = math.max(0, math.floor(tonumber(v) or 0)) * 10000 end
-- One list, handed over by a function: the Forever build answers with its own scale -- its purses are
-- counted in single coins, where 1k is already everything a player owns -- and needs no second row.
-- Up to a million: past that a threshold stops filtering anything -- a purse that big is a main, not an
-- alt to leave out -- and the entry would only make the list longer. The quarter steps are here because
-- the gap between 100k and a million is where a player's own numbers actually land.
tip.minKeys = function()
  -- Forever's purses are counted in single coins: a few gold is what a character carries, a hundred is a
  -- main, and the retail list starts at a thousand -- a threshold nobody there is under, which would hide
  -- no one and read as the switch doing nothing. Its own scale, then, in whole gold, and no second row.
  if ns.IsForever then return { 0, 1, 5, 10, 25, 50, 100 } end
  return { 0, 1000, 5000, 10000, 25000, 50000, 100000, 250000, 500000, 1000000 }
end
-- 0 is the "show everyone" entry and reads as a word. The rest are written the way the addon writes money
-- everywhere else, so the menu and the money line cannot disagree about 100000 being "100k".
tip.minLabel = function(k)
  return k <= 0 and T("Off") or ns.FormatNumber(k)
end
tip.off     = function() return not tip.on() end
tip.goldOff = function() return not tip.gold() end

local snap = {}
-- The three keep-open switches share one redraw; declared through the settings layer so the store and the
-- layout pass behind it cannot come apart.
local setKeepBags = ns.Setting("keepBags", relayout)
local setKeepBank = ns.Setting("keepBank", relayout)
local setKeepWb = ns.Setting("keepWarband", relayout)
snap.bagsGet = function() return WarpeeDB.keepBags ~= false end
snap.bagsSet = function(v) setKeepBags(v and true or false) end
snap.bankGet = function() return WarpeeDB.keepBank ~= false end
snap.bankSet = function(v) setKeepBank(v and true or false) end
snap.wbGet = function() return WarpeeDB.keepWarband ~= false end
snap.wbSet = function(v) setKeepWb(v and true or false) end

local CHARS_PAGE = {
  { type = "header", name = "Tooltips",
    state = function() return onOf({ tip.on, tip.bank, tip.wb, tip.gold }) end },
  { type = "toggle", name = "Count across characters", col = 1, get = tip.on, set = tip.onSet,
    desc = "Adds an Inventory block to item tooltips: how many each character carries." },
  { type = "toggle", name = "Include bank", col = 2, get = tip.bank, set = tip.bankSet,
    disabled = tip.off,
    desc = "Count each character's bank too. Off = bags only." },
  { type = "toggle", name = "Include Warband", col = 1, get = tip.wb, set = tip.wbSet,
    disabled = tip.off, hidden = ns.ForeverOnly,
    desc = "Count the shared Warband bank on its own line." },
  { type = "toggle", name = "Gold tooltip", col = ns.IsForever and 1 or 2, get = tip.gold, set = tip.goldSet,
    desc = ns.IsForever
      and "Gold tooltip over the money in the window corner: every character's gold and the total."
      or "Gold tooltip over the money in the window corner: every character's gold, the Warband bank, the total and the WoW Token price." },
  -- A list, not a number box: the thresholds that matter are few, a preset always fits the row, and a
  -- saved figure outside the list still reads back (its label falls through FormatNumber) instead of
  -- being snapped to the nearest entry behind the player's back. The left column, like every other
  -- dropdown on the page: it starts the line under the switch above it.
  { type = "select", name = "Hide gold below", col = 1,
    get = tip.min, set = tip.minSet, keys = tip.minKeys, label = tip.minLabel,
    disabled = tip.goldOff,
    desc = "Characters with less gold than this are left out of the tooltip. The total still counts every character." },
  { type = "header", name = "Snapshots",
    state = function() return onOf({ snap.bagsGet, snap.bankGet, snap.wbGet }) end },
  { type = "description",
    name = "Copies of what you carry, so another character's bags and bank open from your own window." },
  { type = "toggle", name = "Remember bags", col = 1, get = snap.bagsGet, set = snap.bagsSet,
    desc = "Save this character's bags and gold whenever the bag window opens. Off = the saved copy stops updating, and stays visible until you delete the character below." },
  { type = "toggle", name = "Remember bank", col = 2, get = snap.bankGet, set = snap.bankSet,
    desc = "Save the character bank while you stand at a banker." },
  { type = "toggle", name = "Remember Warband bank", col = 1, get = snap.wbGet, set = snap.wbSet,
    hidden = ns.ForeverOnly,
    desc = "Save the shared Warband bank while you stand at a banker." },
  { type = "header", name = "Characters" },
  { type = "description",
    name = "Unchecked characters stay saved but are hidden from the character list." },
  { type = "chars" },
}

-- A sell-rule change moves what Vendor:Scan would take, so the header coin re-reads the bags: turning the
-- grey rule off, raising the ilvl floor and so on lights or darkens the coin while the panel is open and
-- the bags sit behind it. Cheaper than VendorState (no lock sweep), since only the coin's read changed.
local function vendorRuleChanged()
  -- Forced: a rule is not a bag. Nothing about the bags moved, so the coin's key cannot see this, and the
  -- whole point of the rule is to change what the scan would take (see Bags:RefreshSellCoin).
  if Bags and Bags.RefreshSellCoin then Bags:RefreshSellCoin(true) end
end
local V = {}
function V.ilvl() return tonumber(WarpeeDB.vendorIlvl) or 0 end
function V.ilvlSet(v)
  WarpeeDB.vendorIlvl = tonumber(v) or 0
  if Bags and Bags.VendorState then Bags:VendorState() end
  if Bags and Bags.RefreshSellCoin then Bags:RefreshSellCoin(true) end
end
function V.boeGet() return WarpeeDB.vendorKeepBoE ~= false end
function V.boeSet(v) WarpeeDB.vendorKeepBoE = v and true or false; vendorRuleChanged() end
function V.wbGet() return WarpeeDB.vendorKeepWarbound ~= false end
function V.wbSet(v) WarpeeDB.vendorKeepWarbound = v and true or false; vendorRuleChanged() end
function V.gemGet() return WarpeeDB.vendorKeepGems ~= false end
function V.gemSet(v) WarpeeDB.vendorKeepGems = v and true or false; vendorRuleChanged() end
function V.greyGet() return WarpeeDB.vendorGrey ~= false end
function V.greySet(v) WarpeeDB.vendorGrey = v and true or false; vendorRuleChanged() end
function V.repGet() return WarpeeDB.vendorRepair and true or false end
function V.repSet(v) WarpeeDB.vendorRepair = v and true or false end
V.REPAIR_BY = { "player", "guild", "both" }
V.REPAIR_LABELS = { player = "Your gold", guild = "Guild bank",
                    both = "Guild / Yours" }
function V.repByGet() return WarpeeDB.vendorRepairBy or "player" end
function V.repBySet(v) WarpeeDB.vendorRepairBy = v or "player" end
function V.relicGet() return WarpeeDB.vendorRelics ~= false end
function V.relicSet(v) WarpeeDB.vendorRelics = v and true or false; vendorRuleChanged() end

function V.minGet() return tonumber(WarpeeDB.vendorIlvlMin) or 0 end
function V.minSet(v) WarpeeDB.vendorIlvlMin = tonumber(v) or 0; vendorRuleChanged() end
function V.consumGet() return WarpeeDB.vendorConsum and true or false end
function V.consumSet(v) WarpeeDB.vendorConsum = v and true or false; vendorRuleChanged() end
function V.autoGet() return WarpeeDB.vendorAuto and true or false end
function V.autoSet(v) WarpeeDB.vendorAuto = v and true or false end
function V.tokenGet() return WarpeeDB.vendorTokens and true or false end
function V.tokenSet(v) WarpeeDB.vendorTokens = v and true or false; vendorRuleChanged() end
function V.tokensOff() return not (WarpeeDB.vendorTokens and true or false) end
function V.expGet(i)
  local t = WarpeeDB.vendorTokenExp
  return (t and t[i]) and true or false
end
function V.expSet(i, v)
  WarpeeDB.vendorTokenExp = WarpeeDB.vendorTokenExp or {}
  WarpeeDB.vendorTokenExp[i] = v and true or false
end
function V.expName(i)
  -- The shared reader (Windows/Bags.lua): the locale file's own title where it carries one (the Chinese and
  -- Korean files do), then the game's global, then a bare number. Read through the addon and not straight
  -- off _G, so a translated title reaches the vendor page on a client set to another language.
  return ns.ExpansionName(i) or ("Expansion " .. i)
end

local VENDOR_MAIN = {
  { type = "header", name = "Runs on its own" },
  { type = "description",
    name = "These start when a merchant window opens, with no click from you." },
  { type = "toggle", name = "Sell junk", col = 1, of = 3, get = V.greyGet, set = V.greySet,
    desc = "Sell every gray item, whatever its item level." },
  { type = "toggle", name = "Repair", col = 2, of = 3, get = V.repGet, set = V.repSet,
    desc = "Repair at merchants who offer it. Others are left alone, with no message." },
  { type = "select", name = "Pay with", col = 3, of = 3, get = V.repByGet, set = V.repBySet,
    keys = function() return V.REPAIR_BY end,
    label = function(k) return T(V.REPAIR_LABELS[k] or k) end,
    disabled = function() return not V.repGet() end,
    desc = "Where the repair money comes from. The guild bank is used only if your withdraw limit covers the whole bill." },
  { type = "header", name = "The coin button",
    state = function()
      local min, max = V.minGet(), V.ilvl()
      if max > 0 and min >= max then return L["Invalid range"] end
      if not V.autoGet() then return nil end
      local parts = {}
      -- Through L, like the line below, or the range reads in English inside a translated
      -- header and the three keys have nowhere to be translated to.
      if min > 0 and max > 0 then parts[#parts + 1] = (L["ilvl %d-%d"]):format(min, max)
      elseif min > 0 then parts[#parts + 1] = (L["ilvl %d+"]):format(min)
      elseif max > 0 then parts[#parts + 1] = (L["ilvl <%d"]):format(max) end
      if V.greyGet() then parts[#parts + 1] = T("Sell junk") end
      if V.relicGet() then parts[#parts + 1] = T("Legion relics") end
      if V.consumGet() then parts[#parts + 1] = T("Old consumables") end
      if V.tokenGet() then parts[#parts + 1] = T("Tier tokens") end
      if #parts == 0 then return nil end
      if #parts > 4 then
        local short = { parts[1], parts[2], parts[3], "..." }
        return table.concat(short, ", ")
      end
      return table.concat(parts, ", ")
    end },
  { type = "description",
    name = "Everything below is sold by the coin in the bags header, unless you switch on automatic selling." },
  { type = "input", name = "Item level from", col = 1, min = 0, max = 9999,
    get = V.minGet, set = V.minSet,
    desc = "Gear at or above this item level is sold." },
  { type = "input", name = "Item level under", col = 2, min = 0, max = 9999,
    get = V.ilvl, set = V.ilvlSet,
    desc = "Gear under this item level is sold. Zero keeps every piece." },
  { type = "toggle", name = "Legion relics", col = 1, get = V.relicGet, set = V.relicSet,
    hidden = ns.ForeverOnly,
    desc = "Sell Legion artifact relics. Item level ignored." },
  -- Forever carries one expansion, so "older than the previous one" names nothing there: the switch would
  -- sit on the page promising to sell a class of item the client cannot hold. On retail it holds the right
  -- column while the three left-hand switches stack beside it.
  { type = "toggle", name = "Old consumables", col = 2, get = V.consumGet, set = V.consumSet,
    hidden = ns.ForeverOnly,
    desc = "Sell potions, flasks, food and bandages older than the previous expansion." },
  { type = "toggle", name = "Tier tokens", col = 1, get = V.tokenGet, set = V.tokenSet,
    hidden = ns.ForeverOnly,
    desc = "Sell raid armor tokens, item level ignored. Only from the expansions ticked below." },
  -- On Forever the three switches above are gone, so this one keeps the full width instead of standing as a
  -- lonely half row; on retail it closes the left column under the two token and relic switches.
  { type = "toggle", name = "Sell all of this automatically", col = (not ns.IsForever) and 1 or nil,
    get = V.autoGet, set = V.autoSet,
    desc = "Sell the list above at every merchant, without pressing the coin." },
  { type = "header", name = "Token expansions", key = "tokenexp", hidden = ns.ForeverOnly,
    state = function()
      if V.tokensOff() then return L["Off"] end
      local t = WarpeeDB.vendorTokenExp or {}
      local none = ns.TOKEN_EXP_NONE or {}
      local cur = LE_EXPANSION_LEVEL_CURRENT
                  or (GetExpansionLevel and GetExpansionLevel()) or 0
      local n, all = 0, 0
      for i = 0, cur do
        if not none[i] then
          all = all + 1
          if t[i] then n = n + 1 end
        end
      end
      return (L["%d of %d"]):format(n, all)
    end },
  { type = "description", section = "tokenexp", hidden = ns.ForeverOnly,
    name = "Which expansions tokens may be sold from. The four newest are kept by default. Expansions that never had tokens are not listed." },
  { type = "header", name = "Never sell",
    state = function() return onOf({ V.boeGet, V.wbGet, V.gemGet }) end },
  { type = "toggle", name = "Keep BoE", col = 1, get = V.boeGet, set = V.boeSet,
    desc = "Skip gear that is not bound yet, so it can go to the auction house." },
  { type = "toggle", name = "Keep warbound", col = 2, get = V.wbGet, set = V.wbSet,
    hidden = ns.ForeverOnly,
    desc = "Skip warbound gear, since an alt can still use it." },
  -- Nothing on the Forever gear is socketed or enchanted by the client: the rule would read every piece as
  -- plain and the switch as broken, so it does not ride on the page there.
  { type = "toggle", name = "Keep socketed or enchanted", col = 1, get = V.gemGet, set = V.gemSet,
    hidden = ns.ForeverOnly,
    desc = "Skip any piece with a gem socketed or an enchant applied." },
  { type = "header", name = "Marked for sale", key = "sellmarks",
    state = function() return ns.LN("%d items", (ns.Vendor and ns.Vendor:SellCount()) or 0) end },
  { type = "description", section = "sellmarks",
    name = "Alt + LMB to mark it for sale: a coin appears, and it is sold at the next merchant who buys wares. A second Alt + LMB locks it from sale, a third clears it. Works in the bags, the bank, the favorites row and the pocket." },
  { type = "selllist", section = "sellmarks" },
}

do
  local cur = LE_EXPANSION_LEVEL_CURRENT
              or (GetExpansionLevel and GetExpansionLevel()) or 0
  local at
  for i, row in ipairs(VENDOR_MAIN) do
    if row.type == "description" and row.section == "tokenexp" then at = i + 1; break end
  end
  local rows = {}
  local none = ns.TOKEN_EXP_NONE or {}
  local slot = 0
  -- Forever has no tier tokens and no expansion ladder to tick them against: no rows are built, so the
  -- section stays empty behind its hidden heading instead of listing expansions the client cannot reach.
  for i = 0, ns.IsForever and -1 or cur do
    if not none[i] then
      rows[#rows + 1] = {
        -- A function name, so the row re-reads its expansion on every refresh: the title is the addon's
        -- own where the locale has one, and a language chosen in Settings moves the labels with it.
        type = "toggle", name = function() return V.expName(i) end, col = (slot % 2 == 0) and 1 or 2,
        section = "tokenexp",
        get = function() return V.expGet(i) end,
        set = function(v) V.expSet(i, v) end,
        disabled = V.tokensOff,
        desc = "Sell tier tokens from this expansion.",
      }
      slot = slot + 1
    end
  end
  if at then
    for k = #rows, 1, -1 do table.insert(VENDOR_MAIN, at, rows[k]) end
  end
end

-- What the grouped view does and how tight it stands, ahead of the editor: the switch that turns the view
-- on stays in Grid > Layout with the rest of how a window is drawn, and everything the view then does is
-- settled here, beside the categories it acts on.
local setCatGapX = ns.Setting("catGapX", function() ns.LayoutLite("both") end, Bags)
local setCatGapY = ns.Setting("catGapY", function() ns.LayoutLite("both") end, Bags)
local CATS_PAGE = {
  -- The same name the switch carries over in Grid, where the row that turns the view on stands, so the
  -- player who met the feature there meets the same words here.
  { type = "header", name = "Category view" },
  { type = "toggle", name = "Combine stacks",
    get = function() return WarpeeDB and WarpeeDB.catCombine end,
    set = function(v)
      WarpeeDB.catCombine = v
      if ns.Bank and ns.Bank.Refresh then ns.Bank:Refresh() end
      relayout()
    end,
    disabled = flow.noCat,
    desc = "Stacks of one item as a single cell with the total. Only the look changes; gear, pets and keystones stay one cell each." },
  { type = "select", name = "Drag to pin",
    get = pinDragGet, set = pinDragSet,
    keys = function() return PIN_DRAG_MODES end, label = function(k) return PIN_DRAG_LABELS[k] or k end,
    disabled = flow.noCat,
    desc = "Drag an item onto a category to pin it there. The Alt mode pins only while Alt is held; Off leaves pinning to the editor. Dropping on the category the rules already pick unpins." },
  -- Each spacing reads the density gap while unset, so the slider opens on the value already in use.
  { type = "range", name = "Category spacing X", min = 0, max = 40, step = 1,
    get = function() return Bags.catGapX or ns.Density(Bags.iconSize).div end,
    set = setCatGapX,
    disabled = flow.noCat, half = "left",
    desc = "Horizontal gap between categories on a shelf, in the category view." },
  { type = "range", name = "Category spacing Y", min = 0, max = 40, step = 1,
    get = function() return Bags.catGapY or ns.Density(Bags.iconSize).div end,
    set = setCatGapY,
    disabled = flow.noCat, half = "right",
    desc = "Vertical gap between category rows, in the category view." },
  { type = "header", name = "Categories", key = "categories" },
  { type = "description", section = "categories",
    name = "Each row is either a category — a search read top to bottom, where an item joins the first it matches — or a marker: a group header naming the band under it, or a divider seaming one off. Drag a row by its grip to move it, the box on the left turns a category off, and the X takes a row out; a removed group header leaves its categories where they are. The strip above adds a ready-made category, and the buttons under the list add a new row at its bottom — the view scrolls to it and it flashes." },
  -- The order of items inside a section is set on the list's own header line, inside the catlist row
  -- below, rather than as a select here: see factories.catlist.
  { type = "catlist", section = "categories" },
}

-- The Cheap window's own page, Forever only. Every key on it is written by the window's own setter
-- (Windows/Cheap.lua), which carries the pass behind it: this page reads the save and asks for the change,
-- the way every other page here does, and never writes a key on its own.
local QUALITY_KEYS = { "poor", "common", "uncommon", "rare", "epic", "legendary" }
local CONFIRM_KEYS = { "never", "poor", "common", "uncommon", "rare", "epic", "legendary" }
-- Which addon the auction side reads. Auto is the pair in the order the addon has always taken them; the two
-- names pick one and stop guessing; Vendor only is the list with no auction side at all.
local AUCTION_LABEL = { auto = "Auto", auctionator = "Auctionator", tsm = "TSM", vendor = "Vendor only" }

-- The Cheap page's switches, gathered the same way the tooltip page's are: this chunk sits on Lua's limit,
-- and a page's own getters kept in one table cost it a single local instead of seventeen.
local cheap = {}
cheap.label = function(k)
  if k == "never" then return T("Never") end
  return (ns.TokenDisplay and ns.TokenDisplay(k)) or k
end

-- The window's master switch reads the same way as every other window's ("Pocket window", "Recent in bags"):
-- on means the window is there. The key behind it stays `cheapShow`, so a save written under the old, negative
-- row means exactly what it did before.
cheap.show    = function() return not (WarpeeDB and WarpeeDB.cheapShow == false) end
cheap.showSet = function(v) if ns.Cheap then ns.Cheap:SetShown(v) end end
cheap.cut     = function() return not (WarpeeDB and WarpeeDB.cheapCut == false) end
cheap.cutSet  = function(v) if ns.Cheap then ns.Cheap:SetCut(v) end end
cheap.max     = function() return (WarpeeDB and WarpeeDB.cheapMaxQuality) or "uncommon" end
cheap.maxSet  = function(v) if ns.Cheap then ns.Cheap:SetMaxQuality(v) end end
cheap.conf    = function() return (WarpeeDB and WarpeeDB.cheapConfirm) or "common" end
cheap.confSet = function(v) if ns.Cheap then ns.Cheap:SetConfirm(v) end end

-- Only the addons that are actually installed are offered: a player without TSM is never asked to pick it, and
-- a choice left over from one that has since been turned off reads as Auto instead of as a dead row.
cheap.srcKeys = function()
  if ns.Cheap and ns.Cheap.AuctionChoices then return ns.Cheap:AuctionChoices() end
  return { "auto", "vendor" }
end

cheap.src = function()
  local v = (WarpeeDB and WarpeeDB.cheapAuctionSource) or "auto"
  if ns.Cheap and ns.Cheap.AuctionChoiceAvailable and not ns.Cheap:AuctionChoiceAvailable(v) then return "auto" end
  return v
end

cheap.srcSet = function(v) if ns.Cheap then ns.Cheap:SetAuctionSource(v) end end

-- The kinds the list leaves alone. Absent reads as on, so a save from before these switches keeps protecting
-- what the shipped answer protects; the module reads the same keys and treats them the same way.
cheap.keep    = function(key) return not (WarpeeDB and WarpeeDB[key] == false) end
cheap.keepSet = function(key, v) if ns.Cheap then ns.Cheap:SetKeep(key, v) end end

local CHEAP_PAGE = {
  { type = "description",
    name = "The list that opens with the bags: the stacks a merchant pays least for, cheapest first. A stack the auction house values above its vendor price is marked AH." },
  { type = "toggle", name = "Cheap window", col = 1, of = 2, get = cheap.show, set = cheap.showSet,
    desc = "The list opens and closes with the bags. Off leaves its settings as they are; switching it back on brings the window with the bags again." },
  -- With the window switched off nothing below it has a screen to act on, so every rule is greyed the way the
  -- pocket's page greys its own; the master row above keeps its place and is never gated.
  { type = "toggle", name = "Subtract the auction cut", col = 2, of = 2, get = cheap.cut, set = cheap.cutSet,
    disabled = function() return not cheap.show() end,
    desc = "The auction house keeps 5% of every sale, so the auction side of a row shows what you would really get: the listed price less 5%. Switch it off to compare against the raw price." },
  { type = "select", name = "Highest quality shown", get = cheap.max, set = cheap.maxSet,
    disabled = function() return not cheap.show() end,
    keys = function() return QUALITY_KEYS end, label = cheap.label,
    desc = "The best quality that earns a row. Anything above it is left out, so the list stays about what is worth throwing away." },
  { type = "select", name = "Ask before deleting", get = cheap.conf, set = cheap.confSet,
    disabled = function() return not cheap.show() end,
    keys = function() return CONFIRM_KEYS end, label = cheap.label,
    desc = "The quality a delete asks about first: below it a click throws the stack away at once, at it and above the game asks yes or no. Never turns the question off." },
  { type = "select", name = "Auction prices from", get = cheap.src, set = cheap.srcSet,
    disabled = function() return not cheap.show() end,
    keys = cheap.srcKeys, label = function(k) return T(AUCTION_LABEL[k] or k) end,
    desc = "Which addon the auction side reads. Auto takes Auctionator when it is installed and TSM after it. Vendor only shows every row at the merchant's price, and a gray stack is never asked at an auction house." },
  -- The kinds a delete leaves alone. A kind is the client's own class rather than a list of ids, so a potion
  -- written by the next expansion is protected the day it drops. The switches cover the destroy only: a piece
  -- marked for sale is still the player's to sell.
  { type = "header", name = "Kept from the list" },
  { type = "description",
    name = "A row is a stack one click from being destroyed, so these kinds never get one. Untick a kind to list it again; a merchant buys them whatever the switches say." },
  { type = "toggle", name = "Potions and food", col = 1, of = 3,
    get = function() return cheap.keep("cheapKeepConsumable") end,
    set = function(v) cheap.keepSet("cheapKeepConsumable", v) end,
    disabled = function() return not cheap.show() end,
    desc = "Potions, elixirs, flasks, food and drink, bandages, weapon oils and scrolls: no row, so a buff or a meal is never one click from being destroyed. Unticked, they are listed again." },
  { type = "toggle", name = "Recipes", col = 2, of = 3,
    get = function() return cheap.keep("cheapKeepRecipe") end,
    set = function(v) cheap.keepSet("cheapKeepRecipe", v) end,
    disabled = function() return not cheap.show() end,
    desc = "Recipes, plans and patterns: no row, because they are learned or sold, not destroyed. Unticked, they are listed again." },
  { type = "toggle", name = "Toys, mounts and pets", col = 3, of = 3,
    get = function() return cheap.keep("cheapKeepCollectible") end,
    set = function(v) cheap.keepSet("cheapKeepCollectible", v) end,
    disabled = function() return not cheap.show() end,
    desc = "Toys, mounts and battle pets: no row, because a destroyed one cannot be got back. Unticked, they are listed again." },
  -- The list of what the window was told to skip: the same shape as the marked-for-sale list beside it, because
  -- it is the same kind of thing -- item ids saved by hand, with the minus that takes each one back out.
  { type = "header", name = "Ignored items", key = "cheapignored",
    state = function() return ns.LN("%d items", (ns.Cheap and ns.Cheap:IgnoredCount()) or 0) end },
  { type = "description", section = "cheapignored",
    name = "Click the - on an item's icon in the list to leave it out of it. The list never offers it again; the minus here puts it back." },
  { type = "cheaplist", section = "cheapignored", disabled = function() return not cheap.show() end },
}

local VENDOR_SUBS = { { name = "Merchant", list = VENDOR_MAIN } }
-- Retail has no cheap window, so it has no page for one: the second tab exists only where the window does.
if ns.IsForever then
  VENDOR_SUBS[#VENDOR_SUBS + 1] = { name = "Cheap", list = CHEAP_PAGE }
end

local PAGES = {
  { name = "General", list = GENERAL_PAGE.list },
  { name = "Grid", subs = GRID_PAGE.subs },
  { name = "Categories", list = CATS_PAGE },
  { name = "Items", subs = ITEMS_PAGE.subs },
  { name = "Pocket", list = POCKET_PAGE },
  { name = "Vendor", subs = VENDOR_SUBS },
  { name = "Characters", list = CHARS_PAGE },
}


-- The window reads the page list back through the module table.
Options.pages = PAGES
