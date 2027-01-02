local addonName, ns = ...
local Bags = ns.Bags
local L = ns.L

-- The slot styles the addon used to ship are folded into the ones it ships now, in one
-- place, so the login migration, a config sanitize and a profile that arrives with an old
-- value all land on the same style.
local SLOT_RENAMES = { quality = "deep", frost = "deep", ridged = "deep", marble = "deep",
                       parchment = "deep", stone = "deep", tile = "deep" }

local PICKS = {
  slotStyle      = { def = "plate", ok = { flat = true, plate = true, deep = true },
                     map = SLOT_RENAMES },
  goldFormat     = { def = "none",
                     ok = { commas = true, dots = true, spaces = true, none = true, apostrophe = true } },
  vendorRepairBy = { def = "player", ok = { player = true, guild = true, both = true } },
}

local NONE = {}
local POCKET_ROWS = ns.IsForever and 2 or 4
local POCKET_COLS = ns.IsForever and 5 or 6
ns.PocketRowsDefault, ns.PocketColsDefault = POCKET_ROWS, POCKET_COLS

local DEFAULTS = {
  cols = 16, gap = 4, iconSize = 37, slotStyle = "plate", theme = "blizzard",
  font = "Rubik Bold",
  -- Points added to the headings only (section names, list heads, the group band). Zero keeps the
  -- sizes the layout was drawn for; a light face usually reads better one or two points up.
  headingSize = 0,
  iconZoom = 1, borderWidth = 1, gridAlpha = 0, transparency = 0, showGauge = false,
  favShow = true, recentBags = true, recentPocket = true, recentClearClose = false,
  qualityColorIlvl = true, trackColorIlvl = true, qualityBorder = true, mergeReagents = false,
  reagentTop = false, hideReagents = false,
  -- The other two containers of the window, one switch each plus the quiver's own merge. They live here
  -- and not as bare reads off WarpeeDB so that a reset to the shipped settings puts them back like every
  -- other switch: a value only ever read where it is used has no default to return to. The keyring ships
  -- out of sight; the quiver shows and stays in its own block.
  hideAmmo = false, mergeAmmo = false, hideKeys = true,
  -- One block per container in the plain grid, per window, off by default.
  splitBags = false, splitBank = false, splitWb = false, splitGapBags = 12, splitGapBank = 12,
  splitGapWb = 12,
  -- Whether a block carries its bag's or tab's name over its cells.
  nameBags = true, nameBank = true, nameWb = true,
  pocketShow = true, pocketWithBags = false, pocketHandOnly = false, pocketRows = POCKET_ROWS, pocketCols = POCKET_COLS,
  pocketSnap = true, pocketRecentTwo = false,
  -- A size of the pocket's own. NONE -- "no number of its own, read the bags' size on every pass" --
  -- would make resizing the bags drag the pocket along, and a profile would never carry the size,
  -- since only keys with a default are copied into one. A save with no number takes the bags' size
  -- once, at login or where the key is first read (ns.PocketIconSize), and from then on it is a
  -- setting like any other.
  pocketIconSize = 37,
  -- NONE, not false: nil here means the pocket has never been given a lock of its own, and
  -- the login block seeds it from the lock that used to cover it. Filling it with a default
  -- would settle that question before the migration ever gets to ask it.
  pocketLock = NONE,
  revFill = false, fillUp = false, questMarks = true, newItemGlow = false,
  newOnTop = false,
  -- The grey-junk coin is a marker toggle of its own now, not a badge in the panel. It ships on, the
  -- way the junk badge always did; ns.MarkJunk reads Bags.junkCoin, and the login path below carries
  -- the old badge/junkIcon state into it.
  junkCoin = true,
  -- craftTier: the game's craft rank rhombus on gear, which the game itself draws only while the
  -- professions window stands. On, every gear cell is handed the button flag that outranks the window;
  -- consumables and reagents never read this key -- they wear their rank either way.
  craftTier = false,
  reagentTint = true, ammoTint = true, unusableBorder = true,
  bagView = "grid", bankView = "grid", categories = {},
  catSort = "ilvl",
  -- Flat pixel values, not NONE: the grouped view ships with the sections packed tight rather than
  -- following the density scale, which read too airy. Two gaps, kept apart on purpose: X is the space
  -- between sections side by side on a shelf, Y the drop between shelf rows, set a touch tighter so the
  -- rows read as a block. X is the wider of the two (10): the captions of two sections are what the gap
  -- actually separates, and at 8 a long name ran close enough to its neighbour to read as one run of
  -- letters. Width costs nothing here -- a shelf holds the same sections at 8 and at 40, since it is the
  -- sections' own widths that decide a break -- while Y is height paid on every shelf; it shipped at 6
  -- and now matches X at 10. A player overrides either from its own slider, and a save that already carried
  -- the old single gap seeds both.
  catGapX = 10, catGapY = 10,
  catCombine = true,
  -- Drag a piece onto a section in the grouped view to pin it there. "off" keeps a bag drag meaning only
  -- "put it down" (the editor is the sole way to pin); "alt" pins only while Alt is held, so an ordinary
  -- drag never leaves a surprise pin; "on" pins on every section drop. Alt is the default: it keeps the
  -- plain drag safe and makes pinning a deliberate gesture.
  catPinDrag = "alt",
  -- goldBlizzard: the money line's coin is Warpee's own unless this says otherwise (the client's icons
  -- are the ones the rest of the game writes, kept for anyone who wants the window to match them).
  -- goldShort: the folded form ("1.2 K"), a switch of its own rather than a fourth separator, so a player
  -- can keep commas in the hundreds and still fold. It writes its own unit and no coin, which is why the
  -- coin switches are gated while it is on. The separator still names its decimal sign, except that spaces,
  -- nothing at all and an apostrophe leave the short form the sign its language uses.
  -- The shipped answer for a fresh save (and for a profile reset) is plain digits and not one switch on:
  -- "1 000 000" is the amount a player can check against the client's own window, and each shortening is
  -- something they ask for rather than something they have to undo.
  goldFormat = "none", goldShort = false, goldLetters = false, goldOnly = false, goldBlizzard = false, goldMin = 0,
  -- The cheap list (Forever): the best quality it shows and the quality a delete asks about first. Stored by
  -- name, like the gold style, so the saved variables say what was chosen rather than a bare number.
  cheapMaxQuality = "uncommon", cheapConfirm = "common", cheapAuctionSource = "auto",
  cheapShow = true, cheapCut = true,
  -- What a delete leaves alone by kind: a use-item, a recipe to learn, a toy/mount/pet that cannot be got back.
  -- On out of the box; the switches are on the Cheap page, and an absent key reads as on.
  cheapKeepConsumable = true, cheapKeepRecipe = true, cheapKeepCollectible = true,
  -- curStrip: the row of the currencies the client itself tracks, drawn inside the bags under the grid
  -- behind a seam. On by default: it answers "how much of it do I have" without opening the character
  -- panel, and a tick in the panel behind it is the character panel's own pin, both ways.
  -- Features/Currencies.lua reads the flag off Bags.
  curStrip = true,
  -- curOrder: the row's own display order -- watched ids in the player's arrangement. Cells are
  curOrder = {},
  -- curDir: the row grows from the middle out of the box; "ltr" and "rtl" are the player's other picks.
  curDir = "center",
  -- curStyle: the row's own look -- the shipped cells, or the narrow line of number and small icon by
  -- the gold. Unknown values read as the shipped one (see Cur.Style).
  curStyle = "icons",
  vendorIlvl = 100, vendorIlvlMin = 10, vendorConsum = false, vendorAuto = false,
  vendorTokens = false, vendorTokenExp = {},
  vendorKeepBoE = true, vendorKeepWarbound = true, vendorKeepGems = true,
  vendorGrey = true, vendorRelics = true,
  vendorRepair = true, vendorRepairBy = "player",
  hideMinimapIcon = false, tipCounts = true, tipBank = true, tipWarband = true, tipGold = true,
  keepBags = true, keepBank = true, keepWarband = true,
  searchClear = true, searchLink = true, minimapAngle = 2.2,
  bankCols = 28, warbandCols = 26, bankIconSize = 37, warbandIconSize = 37,
  hideMoveFields = true, badgeSolo = false, lockWindows = false,
  -- Straight out of the badge table in ItemButton.lua, which draws them and feeds the
  -- panel preview from the same numbers. A second copy here is how the two drifted.
  badge = ns.BadgeDefaults(),
  -- Only the keys the pages still fold with; retired ones are cleared at login.
  optSections = { badges = true, tokenexp = false, pocketsize = true, categories = true,
                  badgeorder = false, cheapignored = false },
  autoOpen = { auction = true, bank = true, mail = true, trade = true,
               vendor = true, guildbank = true, professions = false,
               itemupgrade = true, catalyst = true },
  bagWinPos = NONE,
  pos = { p = "BOTTOMRIGHT", rp = "BOTTOMRIGHT", x = -8, y = 120 },
  bankPos = { p = "BOTTOMLEFT", rp = "BOTTOMLEFT", x = 5, y = 120 },
  pocketPos = { p = "CENTER", rp = "CENTER", x = 163, y = 80.5 },
}

-- Forever's gear is item level 1-60, so retail's 10..100 sell window would take every piece the coin
-- touches; the port starts with no item-level rule and leaves the numbers to the player. There are no
-- Legion relics and no tier tokens there either, so both rules start off instead of scanning for items
-- the client cannot hold.
if ns.IsForever then
  DEFAULTS.cols, DEFAULTS.bankCols = 12, 16
  DEFAULTS.vendorIlvl, DEFAULTS.vendorIlvlMin = 0, 0
  DEFAULTS.vendorRelics, DEFAULTS.vendorTokens = false, false
  -- Neither window exists there, so neither switch may arrive switched on: the bags would wait on a
  -- window that never opens.
  DEFAULTS.autoOpen.itemupgrade, DEFAULTS.autoOpen.catalyst = false, false
end

local function copyDeep(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copyDeep(x) end
  return out
end

local NUMERIC = { "iconZoom", "borderWidth", "gridAlpha", "transparency", "pocketRows", "pocketCols",
                  "vendorIlvl", "vendorIlvlMin", "minimapAngle" }

local function fillDefaults(db)
  for k, v in pairs(DEFAULTS) do
    if db[k] == nil and v ~= NONE then db[k] = copyDeep(v) end
  end
end

local function wipeConfig(db)
  for k, v in pairs(DEFAULTS) do
    if v == NONE then db[k] = nil else db[k] = copyDeep(v) end
  end
end

ns.DEFAULTS = DEFAULTS
ns.CopyDeep = copyDeep
ns.WipeConfig = wipeConfig

-- Every value is checked against the shape DEFAULTS declares for its key, and anything that
-- does not match is put back to the factory value. A profile code written outside the addon
-- can carry a number under a key whose default is a table, and the login path died on it
-- inside fillComputed, before the bags grid was built: no bags, no bank, and the broken value
-- saved for good, since nothing else in the pipeline reads it back.
function ns.NormalizeConfig(db)
  if not db then return end
  for k, v in pairs(DEFAULTS) do
    if v ~= NONE and db[k] ~= nil and type(db[k]) ~= type(v) then
      db[k] = copyDeep(v)
    end
  end
end

-- autoOpen is one table default holding a switch per window, and a profile stores only the switches that
-- existed when it was captured: a window added later is absent from a profile or an imported code written
-- before it, and autoOpenBags reads a missing switch as off. Applying a profile replaces the whole table,
-- so the factory copy seeded a moment earlier goes with it, and the two switches that arrived with the
-- item-upgrade and catalyst windows had to be patched back by hand on the login path -- which left them
-- reading as off after every profile switch, until the next login. Filling the gaps from the default table
-- here, once NormalizeConfig has guaranteed a table, gives login, a profile switch, a reset and an import
-- the same step, and a window added later needs no second line anywhere.
function ns.FillAutoOpen(db)
  local want = DEFAULTS.autoOpen
  if not (db and want and type(db.autoOpen) == "table") then return end
  for k, v in pairs(want) do
    if db.autoOpen[k] == nil then db.autoOpen[k] = copyDeep(v) end
  end
end

local function fillComputed(db)
  local curExp = LE_EXPANSION_LEVEL_CURRENT
                 or (GetExpansionLevel and GetExpansionLevel()) or 0
  ns.NormalizeConfig(db)
  ns.FillAutoOpen(db)
  if db.vendorTokenExp then
    for i = 0, curExp do
      if db.vendorTokenExp[i] == nil then
        db.vendorTokenExp[i] = (i <= 6)
      end
    end
  end
  ns.BadgeMigrate(db, db.badge)
  -- The grey-junk coin left the badge panel for its own marker toggle (junkCoin). This runs on login and
  -- on every profile switch, so a profile stored before the move carries its answer across either way. The
  -- signal is the old badge.junk record still being there: badge.junk.on == false means the player had the
  -- coin off, anything else means on. junkIcon was the switch before badge.junk and is folded in for a save
  -- old enough to carry it but no junk badge. The old record is dropped once read, so a captured profile no
  -- longer holds it; on a fresh save it was never created (it left BadgeDefaults with the panel row), so
  -- junkCoin keeps whatever default or choice it already has.
  if type(db.badge) == "table" and db.badge.junk ~= nil then
    local j = db.badge.junk
    db.junkCoin = not (type(j) == "table" and j.on == false)
    db.badge.junk = nil
  elseif db.junkIcon == false then
    db.junkCoin = false
  end
  -- The coin's scale field narrowed to 0.4-0.6: below 0.4 it was only ever a coin small enough that the
  -- art stopped reading, above 0.6 the mark covered the item it sat on. A stored value outside that band is
  -- brought in here, once, rather than clamped in the field's getter -- a getter that answers something
  -- other than what it holds fights the slider and lags the window on every frame. Written only when it
  -- is actually out of band, so nothing is rewritten twice. The junk
  -- coin needs no entry: it is sized by the sale mark's record and has no scale of its own.
  local sellRec = db.badge and db.badge.sell
  if type(sellRec) == "table" then
    local s = tonumber(sellRec.s)
    if s and (s < 0.4 or s > 0.6) then
      sellRec.s = s < 0.4 and 0.4 or 0.6
    end
  end
end

ns.FillComputed = fillComputed

-- Read the old separator before defaults fill in the missing checkbox.
function ns.MigrateMoney(db)
  local mode = db.goldFormat
  if not PICKS.goldFormat.ok[mode] and mode ~= "short" then return end
  if db.goldShort == nil then db.goldShort = mode == "short" end
  if mode == "short" then db.goldFormat = "spaces" end
end

local function sanitizeConfig(db)
  if not ns.Theme.THEMES[db.theme] then db.theme = "blizzard" end
  for key, pick in pairs(PICKS) do
    local v = db[key]
    if v ~= nil then
      local to = pick.map and pick.map[v]
      if to then v, db[key] = to, to end
      if not pick.ok[v] then db[key] = pick.def end
    end
  end
end

ns.SanitizeConfig = sanitizeConfig

function ns.PushConfig()
  Bags.cols = WarpeeDB.cols
  Bags.gap = WarpeeDB.gap
  Bags.iconSize = WarpeeDB.iconSize
  Bags.slotStyle = WarpeeDB.slotStyle
  Bags.iconZoom = WarpeeDB.iconZoom
  Bags.borderWidth = WarpeeDB.borderWidth
  -- Forever is offered no short form: its settings page has no switch for it, and a save carried over from the
  -- other client must not fold money in a window that cannot turn it off.
  Bags.goldShort = WarpeeDB.goldShort and not ns.IsForever
  Bags.goldLetters = WarpeeDB.goldLetters
  Bags.goldOnly = WarpeeDB.goldOnly
  Bags.goldBlizzard = WarpeeDB.goldBlizzard
  Bags.curStrip = WarpeeDB.curStrip ~= false
  Bags.font = WarpeeDB.font
  Bags.showGauge = WarpeeDB.showGauge
  Bags.badge = WarpeeDB.badge
  Bags.qualityColorIlvl = WarpeeDB.qualityColorIlvl
  Bags.trackColorIlvl   = WarpeeDB.trackColorIlvl
  Bags.qualityBorder    = WarpeeDB.qualityBorder
  Bags.mergeReagents    = WarpeeDB.mergeReagents
  Bags.reagentTop       = WarpeeDB.reagentTop
  Bags.hideReagents     = WarpeeDB.hideReagents
  Bags.splitBags        = WarpeeDB.splitBags
  Bags.splitBank        = WarpeeDB.splitBank
  Bags.splitWb          = WarpeeDB.splitWb
  Bags.splitGapBags     = WarpeeDB.splitGapBags
  Bags.splitGapBank     = WarpeeDB.splitGapBank
  Bags.splitGapWb       = WarpeeDB.splitGapWb
  Bags.nameBags         = WarpeeDB.nameBags
  Bags.nameBank         = WarpeeDB.nameBank
  Bags.nameWb           = WarpeeDB.nameWb
  Bags.revFill          = WarpeeDB.revFill
  Bags.fillUp           = WarpeeDB.fillUp
  Bags.newOnTop         = WarpeeDB.newOnTop
  Bags.questMarks       = WarpeeDB.questMarks
  Bags.newItemGlow      = WarpeeDB.newItemGlow
  Bags.junkCoin         = WarpeeDB.junkCoin
  Bags.craftTier        = WarpeeDB.craftTier
  Bags.reagentTint      = WarpeeDB.reagentTint
  Bags.ammoTint         = WarpeeDB.ammoTint
  Bags.unusableBorder   = WarpeeDB.unusableBorder
  Bags.bagView          = WarpeeDB.bagView
  Bags.catGapX          = WarpeeDB.catGapX
  Bags.catGapY          = WarpeeDB.catGapY
end

function ns.ApplyAll()
  ns.PushConfig()
  ns.Fonts:Settle()
  ns.Fonts:Refresh()
  ns.Theme:Restyle(WarpeeDB.theme)
  Bags:Build()
  -- Placed unconditionally: a profile that carries no position for a window has to land
  -- it on that window's own default, not leave it where the previous profile put it.
  Bags:RestorePos()
  if ns.Bank and ns.Bank.frame then
    ns.PlaceWindow(ns.Bank.frame, "bankPos", { p = "CENTER", rp = "CENTER", x = 220, y = 40 })
  end
  if WarpeeDB.bagWinPos and Bags.bagWindow then ns.PlaceWindow(Bags.bagWindow, "bagWinPos") end
  if WarpeeDB.pocketPos and ns.Pocket and ns.Pocket.frame then ns.PlaceWindow(ns.Pocket.frame, "pocketPos") end
  Bags:Warm()
  if ns.Fav then ns.Fav:Warm() end
  if ns.Recent then ns.Recent:Warm() end
  if ns.Pocket then
    ns.Pocket:Warm()
    if ns.Pocket.Apply then ns.Pocket:Apply() end
  end
  if ns.Bank and ns.Bank.Refresh then ns.Bank:Refresh() end
  if ns.GuildBankSkin and ns.GuildBankSkin.Restyle then ns.GuildBankSkin:Restyle() end
  local picker = ns.CharPicker
  if picker and picker.frame and picker.frame:IsShown() and picker.Paint then
    picker:Paint(true)
  end
  if ns.Options then
    if ns.Options.ReflowPages then ns.Options:ReflowPages() end
    if ns.Options.ApplyFont then ns.Options:ApplyFont() end
  end
  if ns.ApplyLocaleText then ns.ApplyLocaleText() end
  if ns.ApplyMinimapIcon then ns.ApplyMinimapIcon() end
  if Bags.frame and Bags.frame:IsShown() then Bags:Layout() end
end

-- Two clocks, because there are two kinds of work and they cost very different things. The read: a cell nobody
-- has seen pays a tooltip call, and a full bank is hundreds of them -- the work the client stops a pass for, so
-- it keeps a slice of one frame's worth by time and not by count (a count that fits one machine starves
-- another). The slice stays small enough that the read never lands as one hitch followed by more of the same.
-- The drawing: a texture set, a count, a ring, a string. Ours, cheap, and never sliced anywhere else -- the bags
-- paint their whole grid in one call, in and out of combat. So a pass that draws runs its whole plan and the
-- window arrives drawn; a bank that filled itself cell by cell read as a stutter. The ceiling below is not a
-- slice but the way out of a plan too big for one frame at all (a snapshot of a thousand slots): past it the
-- pass yields.
local BUDGET = 0.008
local FILL_CEILING = 0.5
local lastEntry = GetTimePreciseSec()
function ns.ReportEntry()
  lastEntry = GetTimePreciseSec()
end
function ns.OutOfTime()
  return (GetTimePreciseSec() - lastEntry) > BUDGET
end
function ns.FillOutOfTime()
  -- In combat the client's own watchdog is far stricter than the peace-time ceiling: a fill that ran to
  -- half a second there was logged as "script ran too long" inside a texture write, and the same was
  -- reported for a tab switch in the snapshot. The ceiling drops to the read slice while the player is in
  -- combat, so every frame of a fill stays tiny; out of combat the window still arrives whole.
  local cap = InCombatLockdown() and BUDGET or FILL_CEILING
  return (GetTimePreciseSec() - lastEntry) > cap
end

local function repaintItems(force)
  -- The pools are not wiped here any more. The paint guard compares the verdict ring itself now, so a cell
  -- whose ring did not move answers from its key and costs no read: wiping every link in every pool was what
  -- made the first open after an item-cache event repaint all of its cells. A window that is shut still
  -- answers through Bags:Resume, which walks the cells and lets the same guard decide which ones moved.
  if Bags.frame and Bags.frame:IsShown() then
    Bags:Layout(nil, nil, force)
  else
    Bags.openPaint = true
    if force then Bags.openForce = true end
  end
  if ns.Bank then ns.Bank:Repaint() end
  -- The pocket shows the same facts and hears none of the events above on its own: requirements, the
  -- timewalking rescale, a cast finishing and an item changing in place all land here.
  if ns.Pocket and ns.Pocket.RepaintCells then ns.Pocket:RepaintCells(force) end
  -- The guild bank paints the same rings off the same verdicts, and it is the one window the two
  -- passes above cannot reach: an item whose scan had to wait got its border only the next time
  -- the slots happened to be painted, which in practice meant once it was moved.
  local gb, f = ns.GuildBankSkin, _G.GuildBankFrame
  if gb and gb.PaintSlots and f and f:IsShown() then ns.Guard("guild bank paint", gb.PaintSlots, gb) end
end

local repaintQ, repaintForce
-- Difficulty, instance type and instance id at the last world entry, and the time an item-targeting spell
-- was last on the cursor: both let a later branch tell a real transition from an ordinary one. See
-- PLAYER_ENTERING_WORLD (timewalking rescale) and UNIT_SPELLCAST_SUCCEEDED (a lockbox or a mill/prospect
-- cast finishing).
local lastDifficulty, lastKind, lastTWInstance
local lastItemSpell = 0
local function repaintSoon(force)
  if force then repaintForce = true end
  if repaintQ then return end
  repaintQ = true
  C_Timer.After(0.05, function()
    repaintQ = nil
    local forced = repaintForce
    repaintForce = nil
    repaintItems(forced)
  end)
end

-- A late verdict is the one thing that arrives after the pass that asked for it, and what it changes is
-- one thing on the cells that hold the link: the red ring the unusable read draws. Those cells are painted
-- and nothing else is. The windows walk their own pools (Bags:RepaintLinks, View:RepaintLinks) and answer
-- with how many cells they really repainted; a cell whose picture the verdict leaves alone keeps it, since
-- the guard inside ns.UpdateItemButton compares everything the ring is a function of.
function ns.PaintVerdicts(links)
  if not links then return 0 end
  local painted = 0
  local bags = Bags
  if bags and bags.frame then
    if bags.frame:IsShown() and bags.RepaintLinks then
      painted = painted + (bags:RepaintLinks(links) or 0)
    else
      -- The cells are not there to repaint, but the links are remembered: the open repaints only the cells
      -- that hold one of them (Bags:Resume), not the whole pool. A boolean is the wholesale repaint
      -- repaintItems asks for, and it stays a boolean: a full reset must not be narrowed by a late link.
      local pending = bags.openPaint
      if pending ~= true then
        if type(pending) ~= "table" then pending = {}; bags.openPaint = pending end
        for link in pairs(links) do pending[link] = true end
      end
    end
  end
  local bank = ns.Bank
  if bank and bank.frame then
    if bank.frame:IsShown() and bank.RepaintLinks then
      painted = painted + (bank:RepaintLinks(links) or 0)
    elseif bank.Repaint then
      -- The bank is shut and its cells are not there to repaint, though their links still are. Dropping them
      -- costs one walk of the pools and the pass that draws the window on the next open repaints them; without
      -- it the guard inside the paint found every key unchanged and the stale ring stayed until a move.
      bank:Repaint()
    end
  end
  local pocket = ns.Pocket
  if pocket and pocket.frame then
    if pocket.frame:IsShown() and pocket.RepaintLinks then
      painted = painted + (pocket:RepaintLinks(links) or 0)
    else
      -- The pocket is shut: keep the links for its open, the way the bags keep theirs (Pocket:Resume).
      local pending = pocket.paintLinks
      if type(pending) ~= "table" then pending = {}; pocket.paintLinks = pending end
      for link in pairs(links) do pending[link] = true end
    end
  end
  -- The guild bank draws the same rings off the same verdicts: it has no pool of cells to hand a link
  -- to, so it repaints the slots it shows.
  local gb, f = ns.GuildBankSkin, _G.GuildBankFrame
  if gb and gb.PaintSlots and f and f:IsShown() then ns.Guard("guild bank paint", gb.PaintSlots, gb) end
  -- A cell the repaints above did not reach -- hidden at that moment, or handed a key the verdict's link no
  -- longer matches -- is corrected by the settle pass, which walks what is on screen and touches only the ring.
  if ns.RingSettleSoon then ns.RingSettleSoon() end
  return painted
end

ns.RepaintSoon = repaintSoon

local repaintLate
local function repaintLater()
  if repaintLate then return end
  repaintLate = true
  C_Timer.After(0.5, function()
    repaintLate = nil
    repaintItems()
  end)
end

-- One place for both kinds of open, a hand press and a window opening the bags for the player. Open with
-- bags is the master switch; Ignore bag auto-open narrows it to the hand press, so an interaction
-- that brings the bags brings no pocket and, just as important, does not take a pocket it did not bring
-- when it closes. A pocket that is up when the bags come up belongs to them and leaves with them
-- (Bags.OnHide) -- including one the player opened on its own a moment earlier.
local function openPocketWithBags(automatic)
  local pocket = ns.Pocket
  if not (pocket and (not WarpeeDB or WarpeeDB.pocketWithBags ~= false)) then return end
  if automatic and WarpeeDB and WarpeeDB.pocketHandOnly then return end
  pocket.solo = nil
  if not (pocket.frame and pocket.frame:IsShown()) then pocket:Open() end
end
-- The pages switch Open with bags on while the bags are already up, and the pocket has to follow the
-- same rule then as on an open.
ns.OpenPocketWithBags = openPocketWithBags

function ns.Toggle(show, automatic)
  local f = Bags:Build()
  if show == nil then show = not f:IsShown() end
  if show then
    if not automatic then ns.autoOpened = nil end
    ns.autoOpenedAtHide = nil
    Bags:RestorePos()
    -- What this open is about to draw, declared before the window appears: a context edge the client sends
    -- while the frame is coming up then finds the picture it would paint already claimed, and the full pass
    -- below paints it once. Without this the two land one after the other and the pool is painted twice.
    -- A claim for a different answer than the cells actually hold is not a paint: move the blocked generation
    -- and ask the warm open to repaint every cell, or the edge arriving after the claim finds the old answer
    -- still cached and the open resumes onto cells that never saw the new rule.
    if ns.DimSig then
      local now = ns.DimSig(ns.CtxProbe and ns.CtxProbe() or nil)
      if Bags.dimPainted ~= nil and Bags.dimPainted ~= now then
        if ns.BumpBlocked then ns.BumpBlocked() end
        Bags.openPaint = true
      end
      Bags.dimPainted = now
    end
    -- Raised while still hidden. A strata change re-sorts the client's render list, and doing it with the
    -- grid already on screen re-sorts every cell for nothing; raising first is free either way.
    ns.Theme:Raise(f)
    f:Show()
    -- A warm open shows what the last pass drew and repaints only the bags that moved while the window
    -- was shut (Bags:Resume, fed by the dirty set UpdateDirty keeps while hidden). The full pass is for
    -- the first open and for a change it could not carry: style, face, geometry, view, a slot count, a
    -- snapshot. Its capture is the full one; the warm path captures only the bags that moved.
    if Bags:NeedsLayout() then
      Bags:Layout(true)
      Bags.dirty = {}
    else
      Bags:Resume()
    end
    openPocketWithBags(automatic)
    -- The cheap window is the bags' own answer to a full bag: it comes up with them when there is no room
    -- left and leaves with them (see Windows/Cheap.lua). Forever only, so nil on retail.
    if ns.Cheap then ns.Cheap:MaybeShow() end
  else
    f:Hide()
    -- Read inside the Hide above by the Recent row, when it has its hook on. Dropped here too, so a hide
    -- nothing was listening to cannot leave a mark that would spare the next hand close its wipe.
    ns.autoOpenedAtHide = nil
    if ns.Cheap then ns.Cheap:BagsClosed() end
  end
end

function ns.ToggleBank()
  local B = ns.Bank
  if not B then return end
  if B.frame and B.frame:IsShown() then
    B:OnBankClosed()
  elseif B.bankerOpen then
    B:OnBankOpened()
  else
    B:OpenSnapshot(B.mode or "bank")
  end
end

local blizzHidden, hideBlizzBags

-- The keyring is the one container the client opens in a window of its own, apart from the bags, and that
-- window is one of the bag frames this addon tucks away. It is let back out while it shows and put away
-- again when it closes: the client's own keyring still opens from its button, and the addon's window goes
-- on drawing the bags alone -- the keyring's slots are in no grid, no count and no run.
local KEYRING = (ns.IsForever and Enum and Enum.BagIndex and Enum.BagIndex.Keyring) or nil
local function isKeyringFrame(f)
  if not (KEYRING and f and f.MatchesBagID) then return false end
  if not f:IsShown() then return false end
  return f:MatchesBagID(KEYRING) and true or false
end

local keyringFrameHooked = setmetatable({}, { __mode = "k" })
local function letKeyringOut(f)
  local host = ContainerFrameContainer or UIParent
  if host and f:GetParent() ~= host then f:SetParent(host) end
  if keyringFrameHooked[f] then return end
  keyringFrameHooked[f] = true
  -- The frames are shared between containers: once the keyring window is closed it goes back under the
  -- hidden parent, or the next bag it shows would be invisible.
  f:HookScript("OnHide", function(s) if not s:IsShown() then hideBlizzBags() end end)
end

function hideBlizzBags()
  if InCombatLockdown() then return end
  if not blizzHidden then
    blizzHidden = CreateFrame("Frame")
    blizzHidden:Hide()
  end
  for i = 1, 13 do
    local f = _G["ContainerFrame" .. i]
    if f then
      if isKeyringFrame(f) then
        letKeyringOut(f)
      elseif f:GetParent() ~= blizzHidden then
        f:SetParent(blizzHidden)
      end
    end
  end
  local c = ContainerFrameCombinedBags
  if c and c:GetParent() ~= blizzHidden then c:SetParent(blizzHidden) end
end

local function blizzBagsOpen()
  local c = ContainerFrameCombinedBags
  if c and c:IsShown() then return true end
  return (ContainerFrame1 and ContainerFrame1:IsShown()) and true or false
end

local BAG_FN = {
  close = { "CloseAllBags" },
  sync  = { "ToggleBackpack", "ToggleBag" },
}

-- Hook the game's bag functions, never assign over them. A replaced global is a
-- tainted closure the game then calls itself, and if that path goes on to a protected
-- call, the call is refused.
-- A stack can come back as a secret string, and touching one raises inside the client's own call: every
-- reader that takes one goes through a pcall and a secret check. No stack means "no answer", never an error.
local function stackText(...)
  if not debugstack then return nil end
  local ok, st = pcall(debugstack, ...)
  if not ok or type(st) ~= "string" then return nil end
  if issecretvalue and issecretvalue(st) then return nil end
  return st
end

local function hookList(names, fn)
  for _, n in ipairs(names) do
    if type(_G[n]) == "function" then hooksecurefunc(n, fn) end
  end
end

local autoOpenBags, autoCloseBags

local function HookBagToggles()
  -- The one game global the addon replaces. Other names of ours reach _G as well
  -- (WarpeeDB, the slash commands, the font objects CreateFont needs), but this is the
  -- only function of the game's we assign over. ToggleAllBags runs from a keybind, from
  -- the bag button, or from another addon, never inside a path that goes on to a
  -- protected call. Hooking it instead let the game build and update all of its own
  -- container frames on every open, and left its idea of whether bags are open
  -- disagreeing with ours, so a press could close what it should have opened.
  ToggleAllBags = function() ns.Toggle() end
  hideBlizzBags()
  -- The game opens its own bags beside a window on its own: the mail calls this family with its frame, the
  -- merchant and the auction house from their own code. Following those calls made the auto open checkboxes dead
  -- letters -- the game's call always opened ours -- so the hooks follow none of them now: the checkboxes are the
  -- only thing that opens our bags together with a window, and these hooks stay only to keep the game's containers
  -- tucked away. Two game paths still open ours: an enchant or a gem waiting for a target (held back when the
  -- pocket is on screen), and a loot toast click, which is the only thing that reaches the bags through OpenBag --
  -- so the stack is read on that one name, since OpenAllBags and OpenBackpack come from the mail, a merchant, the
  -- auction house or a keybind, and building a stack for them was paying for an answer they cannot give.
  local function fromGameOpen(fromToast)
    if ns.ItemTargeting() then
      if not (ns.Pocket and ns.Pocket.frame and ns.Pocket.frame:IsShown()) then
        ns.Toggle(true)
      end
    elseif fromToast then
      ns.Toggle(true)
    end
    hideBlizzBags()
  end
  hookList({ "OpenAllBags", "OpenBackpack" }, function()
    fromGameOpen(false)
  end)
  hookList({ "OpenBag" }, function()
    local st = stackText()
    fromGameOpen((st and st:find("AlertFrameSystems", 1, true)) and true or false)
  end)
  -- An item spell waiting for a target, an enchant or a gem, makes the game open the
  -- bags through these same calls. Only our own frame is held back here; the game's
  -- functions still run whole, so nothing of its own is silenced and no protected call
  -- loses its footing. Never turn this into an override of theirs.
  -- Frame-driven closes belong to the interaction events, which know which window still owns the bags.
  local function closeFromGame(frame, nested)
    if frame ~= nil then return end
    local st = stackText()
    -- CloseBackpack can run inside CloseAllBags without its frame argument; only the outer hook decides.
    if nested and st and st:find("CloseAllBags", 1, true) then return end
    -- Escape must reach UISpecialFrames or the same press opens the game menu after hiding the bags.
    if st and (st:find("CloseAllWindows", 1, true) or st:find("ToggleGameMenu", 1, true)) then return end
    ns.Toggle(false)
  end
  hookList(BAG_FN.close, function(frame) closeFromGame(frame, false) end)
  hookList({ "CloseBackpack" }, function(frame) closeFromGame(frame, true) end)
  -- OpenAllBags and CloseAllBags walk through ToggleBackpack and ToggleBag themselves, and the game's
  -- containers are only reparented, so the inner toggle still reads as the game's own open. Syncing on it
  -- opened our bags beside every window that calls OpenAllBags, checkbox or no checkbox: the sync hook is
  -- for a hand that toggles the game's bags, and a call already inside an open/close-all is not a hand.
  hookList(BAG_FN.sync, function(id)
    local st = stackText()
    if st and (st:find("OpenAllBags", 1, true) or st:find("CloseAllBags", 1, true)) then return end
    -- The keyring's button toggles the game's keyring window, not the bags: the window is let out and the
    -- addon's own stays as it was.
    if KEYRING and id == KEYRING then hideBlizzBags(); return end
    ns.Toggle(blizzBagsOpen())
  end)
end

function autoOpenBags(key)
  if not (WarpeeDB and WarpeeDB.autoOpen and WarpeeDB.autoOpen[key]) then return end
  -- With Open with bags the pocket is part of the bags: the option opens it beside a window that opened the
  -- bags itself, so this is no place to hide it. With the option off an automatic window still pushes a
  -- standing pocket aside, the way it always did; either way the pocket leaves with the bags when the
  -- window closes (Bags.OnHide).
  if ns.Pocket and WarpeeDB.pocketWithBags == false then
    ns.Pocket:Close()
  end
  local f = Bags.frame
  if not f or not f:IsShown() then
    -- Each interaction owns only bags opened automatically; a hand open keeps ownership.
    local set = ns.autoOpened
    if not set then set = {}; ns.autoOpened = set end
    set[key] = true
    ns.Toggle(true, true)
  else
    if ns.autoOpened then ns.autoOpened[key] = true end
    openPocketWithBags(true)
  end
end

function autoCloseBags(key)
  local set = ns.autoOpened
  if not set then return end
  if key then set[key] = nil end
  if next(set) then return end
  ns.autoOpened = nil
  -- The visit is closing the bags, not the player: the Recent row empties on a close the player asked for,
  -- so the window going away here is marked as the visit's, the same mark Bags.OnHide keeps for a window it
  -- opened. Ownership is dropped first, so this path has to say it itself.
  ns.autoOpenedAtHide = true
  ns.Toggle(false)
end

-- Relayout whichever grouped windows are open when a stack-splitting / take-items window opens or closes.
-- Two things ride on this: the Combine-stacks fold (a folded cell hides physical stacks a split needs), and
-- the anti-jump slot memory (LayoutCats/PlanCats hold emptied cells as holes while such a window is open,
-- and compact them once it closes). Cheap and idempotent, so it no-ops for a plain grid or a closed window.
-- Deferred one frame: the interaction-manager state is only updated after the event, so a layout run inside
-- the handler would still read the window as open and keep the holes the close was meant to settle.
-- The close can land before the client stops reporting the interaction, so the pass below runs once more
-- over the lifted fold and the grid is left unfolded with nothing to bring it back. Watch for the moment
-- the client says the window is gone, then lay out once more: a tenth of a second apart, at most two
-- seconds, and only while a picture that lifted the fold is on screen. A window opened again in that time
-- is left to its own close, which arms this again.
local function settleFold(tries)
  if not (ns.Categories and ns.Categories.foldLifted) then return end
  -- Either grouped window can be the one that lifted the fold, and either can be the one on screen.
  local shown = (Bags.frame and Bags.frame:IsShown())
                or (ns.Bank and ns.Bank.frame and ns.Bank.frame:IsShown())
  if not shown then return end
  if ns.SplitWindowOpen and ns.SplitWindowOpen() then
    if tries < 20 then C_Timer.After(0.1, function() settleFold(tries + 1) end) end
    return
  end
  ns.RelayoutForSplit()
end

local function relayoutForSplitNow(settle)
  if Bags.frame and Bags.frame:IsShown() and Bags.CatMode and Bags:CatMode() then Bags:Layout() end
  if ns.Bank and ns.Bank.Refresh then ns.Bank:Refresh() end
  if settle then settleFold(0) end
end

function ns.RelayoutForSplit(settle)
  if ns.Categories and ns.Categories.MoveQuiet and ns.Categories:MoveQuiet() then return end
  C_Timer.After(0, function() relayoutForSplitNow(settle) end)
end

-- The interaction edge asks for a relayout only when the edge can move what the grouped views draw: a
-- take-items window lifting the fold, or an open banker holding its cells beside one. The manager updates
-- its state after the event, so the question waits for the deferred beat instead of reading the handler's
-- stale answer. A visit that holds nothing (a profession, the auction house, an upgrade) leaves the picture
-- as it was, and a full pass for it re-bucketed and repainted every cell for nothing.
function ns.RelayoutForSplitEdge(settle)
  if ns.Categories and ns.Categories.MoveQuiet and ns.Categories:MoveQuiet() then return end
  C_Timer.After(0, function()
    local Cats = ns.Categories
    local split = (ns.SplitWindowOpen and ns.SplitWindowOpen()) and true or false
    local want = (WarpeeDB and WarpeeDB.catCombine and split) and true or false
    local drawn = (Cats and Cats.foldLifted) and true or false
    local B = ns.Bank
    local bankHold = (B and B.bankerOpen and B.frame and B.frame:IsShown()) and true or false
    -- A lifted picture being settled after a close is watched until the client lets go of the window.
    if want == drawn and not bankHold and not (settle and drawn) then return end
    relayoutForSplitNow(settle)
  end)
end

local INTERACT_KEY
local function interactKey(t)
  if not (Enum and Enum.PlayerInteractionType) then return nil end
  if not INTERACT_KEY then
    local IT = Enum.PlayerInteractionType
    INTERACT_KEY = {
      [IT.GuildBanker] = "guildbank",
      [IT.Auctioneer]  = "auction",
      [IT.MailInfo]    = "mail",
      [IT.Merchant]    = "vendor",
      [IT.TradePartner] = "trade",
    }
    -- Item Upgrade window (53) and the Revival Catalyst (44, an ItemInteraction) arrive on the same
    -- interaction-manager event as the others. Added one at a time and only when the client has them: a
    -- nil key inside the literal above would take the whole addon down at load, and Forever ships neither.
    if IT.ItemUpgrade and not ns.IsForever then INTERACT_KEY[IT.ItemUpgrade] = "itemupgrade" end
    if IT.ItemInteraction and not ns.IsForever then INTERACT_KEY[IT.ItemInteraction] = "catalyst" end
    -- The scrapper and the void storage take items out of the bags one at a time exactly as a merchant
    -- and a banker do, so each rides the switch the like of it already has instead of shipping another:
    -- the bags come up beside them and leave when they close. Without this they had no key at all, so
    -- neither the open nor the close ran for them and the bags ignored both.
    if IT.ScrappingMachine then INTERACT_KEY[IT.ScrappingMachine] = "vendor" end
    if IT.VoidStorageBanker then INTERACT_KEY[IT.VoidStorageBanker] = "bank" end
  end
  return INTERACT_KEY[t]
end

-- The quest mark is read off the game on every repaint, and a repaint only reaches a cell
-- that thinks its contents changed. The bag and bank grids get a pass of their own, but the
-- three pinned rows keep their link, so a mark that moved while they were on screen would
-- stay as it was. Clearing the link is what makes them look again.
local function refreshQuestRows()
  for _, row in ipairs({ ns.Fav, ns.Recent, ns.Pocket }) do
    if row then
      for _, field in ipairs({ "slots", "recSlots" }) do
        local t = row[field]
        if t then
          for _, b in pairs(t) do
            if b and ns.SyncQuestMark(b) then
              b.link = nil
              ns.UpdateItemButton(b)
              if Bags.ApplyToButton then Bags:ApplyToButton(b) end
            end
          end
        end
      end
    end
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("BAG_UPDATE")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("BAG_UPDATE_COOLDOWN")
ev:RegisterEvent("PLAYER_MONEY")
ev:RegisterEvent("ITEM_LOCK_CHANGED")
ev:RegisterEvent("PLAYER_LEVEL_UP")
ev:RegisterEvent("SKILL_LINES_CHANGED")
ev:RegisterEvent("BAG_NEW_ITEMS_UPDATED")
ev:RegisterEvent("QUEST_ACCEPTED")
ev:RegisterEvent("UNIT_QUEST_LOG_CHANGED")
for _, e in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
                     "PLAYERBANKBAGSLOTS_CHANGED", "PLAYERREAGENTBANKSLOTS_CHANGED",
                     "REAGENTBANK_UPDATE", "BANK_TABS_CHANGED", "BANK_TAB_SETTINGS_UPDATED",
                     "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED", "ACCOUNT_MONEY",
                     "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE",
                     "TRADE_SHOW", "TRADE_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
                     "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "CVAR_UPDATE",
                     "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD",
                     "UPDATE_FACTION", "PLAYER_SPECIALIZATION_CHANGED", "PVP_RATING_UPDATE",
                     "EQUIPMENT_SETS_CHANGED", "EQUIPMENT_SWAP_FINISHED",
                     "PLAYER_EQUIPMENT_CHANGED",
                     "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED",
                     "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
                     "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
                     "CURRENT_SPELL_CAST_CHANGED", "UNIT_SPELLCAST_SUCCEEDED",
                     "ITEM_CHANGED" }) do
  pcall(ev.RegisterEvent, ev, e)
end
-- Forever's bank bag slots are a container of their own, and a bag put into one or taken out of one moves no
-- slot count: the client says so with this event alone, so the panel that draws those slots has to hear it or
-- it keeps the picture it had before the bag was moved. The name is not one a retail client knows, and
-- registering an event a client does not have is an error, so the call belongs to the client that has it.
if ns.IsForever then pcall(ev.RegisterEvent, ev, "BAG_CONTAINER_UPDATE") end
local SCALE_CVARS = { uiscale = true, useuiscale = true }

-- The event handler is one function per group of events plus a table that says which event goes where.
-- A table cannot hold two answers for one key, so where an event goes is a lookup, and every new event
-- is a row in it rather than another branch threaded through a chain. A body whose events answer
-- differently -- money, whose two events answer differently, and the quest log, which reacts only to
-- the player's own -- reads the event it was handed.
local on = {}

local function onScale()
  ns.ScaleChanged()
end

local function onCvar(_, a1)
  if type(a1) == "string" and SCALE_CVARS[a1:lower()] then ns.ScaleChanged() end
end

local function onRegen()
  if Bags.cold then Bags:Warm(); Bags:Refresh() end
  local B = ns.Bank
  if B and B.cold then B.cold = nil; B:Refresh() end
  Bags:VendorState()
end

local function onLogin()
  -- The view chooser is for first installs only. A save that already carries any key predates
  -- this release: that player set their bags up the way they like long before categories, so
  -- mark it prompted here and the chooser never appears for them. Only a genuinely empty save
  -- (a fresh install, nothing written yet) is left unmarked, so MaybeShow can offer the choice.
  local freshInstall = (WarpeeDB == nil) or (next(WarpeeDB) == nil)
  WarpeeDB = WarpeeDB or {}
  if not freshInstall and WarpeeDB.startPrompted == nil then WarpeeDB.startPrompted = 1 end
  if WarpeeDB.goldLetters == nil then
    WarpeeDB.goldLetters = WarpeeDB.goldMode == "letters"
  end
  if WarpeeDB.goldOnly == nil then
    WarpeeDB.goldOnly = WarpeeDB.goldMode == "gold"
  end
  WarpeeDB.goldMode = nil

  ns.MigrateMoney(WarpeeDB)

  -- Recent was one switch for both windows, and it is two now. The split has to happen
  -- before the defaults are filled in, because that is what would otherwise write two
  -- "on" over the only record of the row having been off. A save that already carries
  -- either key was written by this version, so the old value is spent either way.
  if WarpeeDB.recentBags == nil then WarpeeDB.recentBags = WarpeeDB.recentShow ~= false end
  if WarpeeDB.recentPocket == nil then WarpeeDB.recentPocket = WarpeeDB.recentShow ~= false end
  WarpeeDB.recentShow = nil

  -- The pocket used to be frozen by the lock that governs the bags and the bank. It is
  -- independent now, and a save that predates that has no answer of its own: take the old
  -- lock's answer once, so nobody's pocket starts moving on its own after an update. From
  -- here on the two never read each other.
  if WarpeeDB.pocketLock == nil then WarpeeDB.pocketLock = WarpeeDB.lockWindows == true end

  -- The one category gap became two, X across a shelf and Y between rows. A save that carried the
  -- single number seeds both from it, so a window that was packed to the player's taste stays packed
  -- that way; the old key is dropped so it does not linger in the save or ride along in a profile.
  if WarpeeDB.catGap ~= nil then
    local g = tonumber(WarpeeDB.catGap)
    if g then
      if WarpeeDB.catGapX == nil then WarpeeDB.catGapX = g end
      if WarpeeDB.catGapY == nil then WarpeeDB.catGapY = g end
    end
    WarpeeDB.catGap = nil
  end

  -- Before fillDefaults: a saved number must not be seeded over by the default.
  if WarpeeDB.warbandIconSize == nil then WarpeeDB.warbandIconSize = WarpeeDB.bankIconSize end
  -- The same one-time seed for the pocket's own size, and for the same reason: a save written
  -- before the pocket had a size keeps the look it had, the moment it is read. After this it is
  -- a setting of its own and the bags' size is never consulted again -- a save that carries no
  -- bags size either is left to the default above.
  if WarpeeDB.pocketIconSize == nil then WarpeeDB.pocketIconSize = WarpeeDB.iconSize end
  -- Before fillDefaults, or the saved number is thrown away for the default. All three split gaps came
  -- in together, so the one old splitGap seeds all three alike -- the warband one was missing here, so a
  -- save carrying legacy splitGap kept it for bags and bank but lost it to the default for warband.
  if WarpeeDB.splitGapBags == nil then WarpeeDB.splitGapBags = WarpeeDB.splitGap or 12 end
  if WarpeeDB.splitGapBank == nil then WarpeeDB.splitGapBank = WarpeeDB.splitGap or 12 end
  if WarpeeDB.splitGapWb == nil then WarpeeDB.splitGapWb = WarpeeDB.splitGap or 12 end
  -- The cheap list arrived asking about deletes from uncommon up; the shipped answer is common now. A save from
  -- that first release carries the old default and cannot say whether it was chosen, so the value is moved once.
  -- The marker keeps a later pick of uncommon where it was put.
  --
  -- It is not a setting and is deliberately absent from DEFAULTS: it describes this save's history, not a choice
  -- the player made, so a profile neither captures nor carries it. WipeConfig writes only the keys DEFAULTS
  -- names, so applying or importing a profile leaves the marker standing -- and since this block runs before
  -- ns.Ready, the marker is already true before any profile can be applied. A profile that stores uncommon is
  -- therefore reproduced as stored, not re-migrated on the next login. Old codes keep uncommon too: a code
  -- cannot tell the first release's default from a pick made on purpose, and treating every uncommon as old
  -- would overwrite a deliberate choice to fix a rare one.
  --
  -- The marker means one thing only -- this save holds uncommon because it was picked, not because it shipped
  -- that way -- so it is kept only while the save holds uncommon, and the pick itself writes it
  -- (Cheap:SetConfirm, and P:Apply for a profile that arrives holding one). Written on every login before, it
  -- sat in every save for good while saying nothing, and a save that never picks uncommon never carries it now.
  if WarpeeDB.cheapConfirm == "uncommon" then
    if not WarpeeDB.cheapConfirmMoved then WarpeeDB.cheapConfirm = "common" end
  else
    WarpeeDB.cheapConfirmMoved = nil
  end
  fillDefaults(WarpeeDB)
  -- A missing auto-open switch is filled by fillComputed below, which is the same step a profile switch
  -- runs: seed it in one place rather than twice.
  for i = 1, #NUMERIC do
    local k = NUMERIC[i]
    if WarpeeDB[k] ~= nil then WarpeeDB[k] = tonumber(WarpeeDB[k]) or DEFAULTS[k] end
  end

  if not ns.Theme.THEMES[WarpeeDB.theme] then WarpeeDB.theme = "blizzard" end
  ns.Theme:Apply(WarpeeDB.theme)

  if WarpeeDB.slotStyle and SLOT_RENAMES[WarpeeDB.slotStyle] then
    WarpeeDB.slotStyle = SLOT_RENAMES[WarpeeDB.slotStyle]
  end

  ns.Fonts:Settle()
  fillComputed(WarpeeDB)

  -- The save used to keep its groups in a second table beside the categories; Migrate folds that
  -- pair into the one ordered list once, markers and all, and drops the leftovers. Empty and Other
  -- are real, movable category rows but neither is deletable, so both rows must always exist; an
  -- older or short custom list gets them restored at the tail here, on every login.
  -- The upgrades sit between them because they are about the shipped rules rather than the shape of the
  -- list: two shipped rules were rewritten so the rule editor can show them as chips, the four gear rows
  -- gained an item-level floor after saves existed and later dropped it again, and five rule words were
  -- later spelled the way the picker spells them, so their chips read as words the player can pick back
  -- and a language can translate. Each carries its change onto those rows alone where they are still
  -- exactly as shipped, leaving written rules alone.
  if ns.Categories then
    ns.Categories:Migrate()
    ns.Categories:UpgradePresetRules()
    ns.Categories:UpgradeFloor()
    ns.Categories:UpgradeFloorOff()
    ns.Categories:UpgradeRuleWords()
    ns.Categories:EnsureEmpty()
    ns.Categories:EnsureOther()
  end

  WarpeeDB.favorites = WarpeeDB.favorites or {}
  -- The sale carousel's store (Features/Vendor.lua): any older vendor lock is folded into it here,
  -- and the folded ids that are gear are moved onto the copies at hand on PLAYER_ENTERING_WORLD.
  WarpeeDB.sellMark = WarpeeDB.sellMark or {}
  if ns.Vendor and ns.Vendor.FoldLocks then ns.Vendor:FoldLocks() end

  WarpeeDB.highContrast = nil
  WarpeeDB.bgAlpha = nil
  WarpeeDB.catCollapsed = nil
  WarpeeDB.favCount = nil
  WarpeeDB.junkIcon = nil
  WarpeeDB.pocketKeyDone = nil
  WarpeeDB.unusable = nil
  WarpeeDB.ilvlSize, WarpeeDB.ilvlAnchor = nil, nil
  WarpeeDB.ilvlX, WarpeeDB.ilvlY = nil, nil
  WarpeeDB.qualityAnchor, WarpeeDB.qualityScale = nil, nil
  WarpeeDB.countSize, WarpeeDB.countAnchor = nil, nil
  WarpeeDB.countX, WarpeeDB.countY = nil, nil
  WarpeeDB.fontMigrated = nil
  WarpeeDB.vendorKeepWarband = nil
  WarpeeDB.vendorKeepMog, WarpeeDB.vendorKeepFresh = nil, nil
  WarpeeDB.bankSlotStyle = nil
  WarpeeDB.bankFontSize, WarpeeDB.bankCustomSize, WarpeeDB.hideBlizzBank = nil, nil, nil
  -- Warband icon size is live again: not wiped here, or it is re-seeded every login.
  WarpeeDB.warbandCustomSize = nil
  WarpeeDB.bankPool = nil
  -- The pocket's last-open flag fed a login restore that is gone with it; dropped so no save keeps it.
  WarpeeDB.pocketOpen = nil
  -- Empty was briefly deletable and used this flag to remember a delete; it is not deletable now
  -- and EnsureEmpty always restores the row, so the flag is dead. Cleared so no save keeps it.
  WarpeeDB.emptySeeded = nil
  -- Four fold keys no page carries; cleared with the other retired keys.
  if WarpeeDB.optSections then
    WarpeeDB.optSections.interface, WarpeeDB.optSections.bankgrid = nil, nil
    WarpeeDB.optSections.autoopen, WarpeeDB.optSections.arrange = nil, nil
  end
  if WarpeeDB.locale == "auto" then WarpeeDB.locale = nil end

  sanitizeConfig(WarpeeDB)
  ns.PushConfig()
  Bags:Build()
  Bags:RestorePos()
  Bags:Warm()
  if ns.Fav then ns.Fav:Warm() end
  if ns.Recent then ns.Recent:Warm() end
  if ns.Pocket then ns.Pocket:Warm() end
  ns.Theme:ApplyGridAlpha()
  ns.Theme:ApplyWindowAlpha()
  HookBagToggles()
  WarpeeDB.bankTabSel = WarpeeDB.bankTabSel or {}
  if ns.Bank then ns.Bank:HideBlizzard() end
  if ns.ApplyLocaleText then ns.ApplyLocaleText() end
  if ns.ApplyMinimapIcon then ns.ApplyMinimapIcon() end
  if C_CVar and C_CVar.SetCVarBitfield then
    -- The mount equipment tutorial hooks the container slot template, and the taint
    -- it leaves is reported against whichever bag addon is loaded. Closing both
    -- tutorials keeps that off us, and the reagent bag one points at a ui we replace.
    if LE_FRAME_TUTORIAL_MOUNT_EQUIPMENT_SLOT_FRAME then
      pcall(C_CVar.SetCVarBitfield, "closedInfoFrames", LE_FRAME_TUTORIAL_MOUNT_EQUIPMENT_SLOT_FRAME, true)
    end
    if LE_FRAME_TUTORIAL_EQUIP_REAGENT_BAG then
      pcall(C_CVar.SetCVarBitfield, "closedInfoFrames", LE_FRAME_TUTORIAL_EQUIP_REAGENT_BAG, true)
    end
  end
  ns.Ready = true
  if ns.Profiles and ns.Profiles.Migrate then ns.Profiles:Migrate() end
end

local function onBagChanged(_, a1)
  if not Bags.warmed then Bags:Warm() end
  -- The reagent bag is its own container (bag id 5, outside ns.playerBags), and its cells are drawn in the
  -- same grid: a piece moved in or out of it is a dirty bag like any other, so the pass re-reads it
  -- instead of waiting for the next open.
  if ns.IsPlayerBag(a1) or a1 == ns.reagentBag then
    Bags.dirty[a1] = true
    -- The sell coin is answered from the bags, and this is every change of them: one number is what lets the
    -- header coin keep its answer across the three passes an open makes (see Bags:RefreshSellCoin).
    Bags.bagGen = (Bags.bagGen or 0) + 1
    if ns.ContainerInfoForget then ns.ContainerInfoForget(a1) end
    -- The counts in the tooltip read our own bags live but are cached per character, and
    -- with the window shut nothing captures, so the own row kept the number it was filled
    -- with. A buy, a loot or a deposit moves the item and not one of our windows.
    ns.Vault:Stale()
  end
  if ns.Bank and ns.IsBankContainer and ns.IsBankContainer(a1) then
    ns.Bank:QueueRefresh(a1)
  end
end

local function onBagsSettled()
  if Bags.sorting then Bags:SortSettle() else Bags:UpdateDirty() end
  if ns.Vendor and ns.Vendor.WatchRefunds then ns.Vendor:WatchRefunds() end
end

local function onCooldowns()
  Bags:RefreshCooldowns()
end

local function onMoney(event)
  if event == "PLAYER_MONEY" and Bags.frame and Bags.frame:IsShown() then Bags:UpdateMeta() end
  if ns.Bank and ns.Bank.frame and ns.Bank.frame:IsShown() then ns.Bank:UpdateFooter() end
  -- The warband read has to happen while the bank is open, so this event waits less.
  ns.Vault:QueueGold(event == "ACCOUNT_MONEY" and 0.5 or 2)
end

local function onSlotLocked(_, a1, a2)
  -- The game locks a slot the instant a move is issued and unlocks it when the move lands, so this is
  -- what greys a cell mid-transfer, the way Blizzard's own bags desaturate a locked item. a2 nil means an
  -- equipment slot (a1 is the equip slot), which no container cell draws, so those are skipped. The change
  -- is fanned to every surface that draws live cells, not just the bag grid: the bank, and the pinned rows
  -- (Recent, Favorites, Pocket) all mirror bag or bank slots and have to grey the same slot the same way.
  if a2 and ns.ContainerInfoForgetSlot
     and ((ns.IsPlayerBag and ns.IsPlayerBag(a1))
          or (ns.IsBankContainer and ns.IsBankContainer(a1))) then
    ns.ContainerInfoForgetSlot(a1, a2)
  end
  if a2 and not Bags.sorting and not Bags.snap and Bags.frame and Bags.frame:IsShown()
     and Bags.byKey then
    local b = Bags.byKey[a1 * 1000 + a2]
    if b then ns.UpdateItemLock(b) end
  end
  if a2 then
    -- A lock that started or ended while the window was shut has nothing to grey: the slot waits for the
    -- open (Bags:Resume), which asks the client again instead of trusting the last desaturation.
    if not (Bags.frame and Bags.frame:IsShown()) then
      Bags.openLocks = Bags.openLocks or {}
      Bags.openLocks[a1 * 1000 + a2] = true
    end
    if ns.Bank and ns.Bank.RefreshLock then ns.Bank:RefreshLock(a1, a2) end
    if ns.Recent and ns.Recent.RefreshLock then ns.Recent:RefreshLock(a1, a2) end
    if ns.Fav and ns.Fav.RefreshLock then ns.Fav:RefreshLock(a1, a2) end
    if ns.Pocket and ns.Pocket.RefreshLock then ns.Pocket:RefreshLock(a1, a2) end
  end
end

local function onNewItems()
  -- A fresh new-item flag is the pump's trigger: an item just acquired (loot, buy, quest) is flagged
  -- here. Run whether or not the window is open, so a piece taken while it was shut is already at the far
  -- end by the time it opens: the move is done unseen instead of jumping the moment the bag appears.
  if Bags.newOnTop and not Bags.snap and Bags.ArrangeNew then Bags:ArrangeNew() end
  Bags:RefreshNewItems()
  if ns.Bank then ns.Bank:RefreshNewItems() end
  if ns.Pocket and ns.Pocket.RefreshNewItems then ns.Pocket:RefreshNewItems() end
end

local function onQuests(event, a1)
  if event == "QUEST_ACCEPTED" or a1 == "player" then
    Bags:RefreshQuests()
    if ns.Bank then ns.Bank:RefreshQuests() end
    refreshQuestRows()
  end
end

local function onRequirements(event)
  -- A skill-up moves only the verdicts that weigh a profession: a plan or a piece of profession gear.
  -- Dropping the whole cache and relaying out every window for it re-read the entire bags mid-craft.
  if event == "SKILL_LINES_CHANGED" then
    local links = ns.DropSkillVerdicts and ns.DropSkillVerdicts()
    if not links then return end
    -- Ask through the frame-sliced queue instead of repainting inside this frame: the dropped links read
    -- as a burst would otherwise run out of time mid-way and flicker the red rings of the rest.
    if ns.QueueVerdictLinks then ns.QueueVerdictLinks(links)
    elseif ns.PaintVerdicts then ns.PaintVerdicts(links) else repaintSoon() end
    return
  end
  -- The rest move the same verdicts: a level opens gear, a reputation or an arena rating
  -- closes it, and a spec change swaps which of it an item is built for. The red edge
  -- would otherwise keep saying no after the requirement has been met.
  ns.ClearUnusableCache()
  repaintSoon()
  -- A level also opens the next rank of every family in the pocket's Popular list, which is built from the
  -- level rather than from the bags; it repaints only its own grid, and only when that grid is up.
  if ns.Pocket and ns.Pocket.LevelChanged then ns.Pocket:LevelChanged() end
end

local function onWorldEntered()
  ns.ClearUnusableCache()
  -- The character's coins are stamped here and never at login or logout: at both ends of a session
  -- the money reads as 0 while the client is still loading the character or already tearing it down,
  -- so a stamp there wrote that zero over the number the store had, and the gold list lost the
  -- character. A couple of beats after the world is up the read is the player's real purse.
  ns.Vault:QueueGold(2)
  -- Gear levels kept by the category pass are per link and stand across passes: a world where gear is
  -- rescaled (the Timewalking raid below) starts them over.
  if ns.Categories and ns.Categories.ClearIlvlCache then ns.Categories.ClearIlvlCache() end
  -- Timewalking raids scale the character's gear down to the raid's level, and the item level a cell
  -- reads changes at the instance boundary with no BAG_UPDATE behind it. GetCurrentItemLevel is read
  -- live per paint, so a window left open across the zone-in kept the outside ilvl on its cells.
  -- Timewalking dungeons scale the dungeon up to the player and leave gear alone, so only the raid
  -- difficulties rescale it: 33 is the raid difficulty, 151 its LFR form, and the raid type is kept as
  -- a second read in case the client reports a raid under the party id 24. The instance's own values
  -- are the read: the dungeon and raid difficulty preferences are separate settings and need not say
  -- Timewalking while inside either, and two different raids can scale gear to different levels.
  local diff, kind, inst = 0, nil, 0
  if GetInstanceInfo then
    local _, it, d, _, _, _, _, id = GetInstanceInfo()
    diff, kind, inst = d or 0, it, id or 0
  end
  local function twRaid(d, t)
    return d == 33 or d == 151 or (d == 24 and t == "raid")
  end
  local twNow, twWas = twRaid(diff, kind), twRaid(lastDifficulty, lastKind)
  if twNow ~= twWas or (twNow and inst ~= lastTWInstance) then repaintSoon(true) end
  lastDifficulty, lastKind, lastTWInstance = diff, kind, twNow and inst or nil
end

local function onCastBegan()
  -- The moment a right-click puts an item-targeting spell on the cursor (a lockbox key, mill,
  -- prospect, disenchant), note the time. UNIT_SPELLCAST_SUCCEEDED below uses it to know the cast
  -- that just finished was one of ours worth refreshing after, without watching every cast.
  if ns.ItemTargeting() then lastItemSpell = GetTime() end
end

local function onCastEnded(_, a1)
  if a1 ~= "player" then return end
  -- A tradeskill craft's bag changes arrive in beats after the cast; the grouped view reads this
  -- to wait for the last beat before it reflows.
  Bags.castDoneAt = GetTime()
  -- A lockbox opened by right-click, or a mill/prospect/disenchant, targets an item and the bag
  -- change lands a beat later than the cast. If our own click just put an item-targeting spell on
  -- the cursor, refresh once the cast reports done so #locked and counts do not sit stale until the
  -- delayed BAG_UPDATE. Only after a recent targeting cast, so ordinary casts cost nothing here.
  if (GetTime() - lastItemSpell) < 2 then
    lastItemSpell = 0
    repaintLater()
  end
end

local function onItemChanged(_, a1, a2)
  -- The link from before and after: a marked or locked piece keeps its entry through an upgrade, a
  -- gem or an enchant instead of being left on a key that is no longer there.
  if ns.Vendor and ns.Vendor.RetargetMarks then ns.Vendor:RetargetMarks(a1, a2) end
  repaintSoon()
  repaintLater()
end

local function onGearChanged()
  ns.Sets:Dirty()
  repaintSoon()
end

local function onBankOpened()
  ns.Sets:Dirty()
  -- A banker or the warband portal: the one moment the account bank is readable.
  ns.Vault:StampGold()
  if ns.Bank then ns.Bank.bankerOpen = true; ns.Bank:OnBankOpened() end
  -- A visit like any other: the close that takes the bags with it is the visit's, not the player's.
  if ns.Recent then ns.Recent:VisitOpen() end
  autoOpenBags("bank")
end

local function onBankClosed()
  if ns.Bank then ns.Bank.bankerOpen = false; ns.Bank:OnBankClosed() end
  autoCloseBags("bank")
  -- Settle the grouped anti-jump freeze the bank interactions left: holes held in place while the
  -- banker was open (a deposit from the bags, a withdraw in the bank) relay into the packed order now.
  ns.RelayoutForSplit(true)
end

local function onProfessionsOpened()
  if ns.Recent then ns.Recent:VisitOpen() end
  autoOpenBags("professions")
end

-- The guild bank on Forever. That client is a mainline one on the 12.1 engine (1.60 interface) and does have
-- an interaction manager, but it announces the guild vault on its own event rather than through the manager's
-- GuildBanker type, so the switch above never hears of it: the same switch is answered here. Retail is left
-- alone -- it reports the visit through the manager, and answering this event there as well would take one
-- open for two and read the window shut while it is still up.

-- The manager is the one place a visit is announced on retail. A client without one has only each
-- window's own event, and the pairs below exist for exactly that client.
local HAS_INT_MANAGER = (C_PlayerInteractionManager
                         and C_PlayerInteractionManager.IsInteractingWithNpcOfType) and true or false

local function onGuildBankOpened()
  if not ns.IsForever then return end
  -- The vault is announced before its window is on screen here, so the bags are told first: the pass that
  -- opens them beside it then draws the grey in its own pass, instead of paying a second one for it.
  if ns.SetGuildDim then ns.SetGuildDim(true) end
  if ns.Recent then ns.Recent:VisitOpen() end
  autoOpenBags("guildbank")
  -- The guild bank takes items one stack at a time, like a trade: the grouped view has to lift the
  -- Combine-stacks fold while it stands, the same pass the manager path runs for retail.
  ns.RelayoutForSplit()
end

local function onGuildBankClosed()
  if not ns.IsForever then return end
  autoCloseBags("guildbank")
  -- And the fold goes back, with the holes the visit held settled into the packed order.
  ns.RelayoutForSplit(true)
end

-- A trade and a mailbox the same way, for the client the manager is missing on: the bags come up with
-- the visit and leave with it, as at the guild bank. Retail answers these two through the manager, so
-- the pair stands aside there rather than taking one visit for two.
local function onTradeOpened()
  if HAS_INT_MANAGER then return end
  if ns.Recent then ns.Recent:VisitOpen() end
  autoOpenBags("trade")
  ns.RelayoutForSplit()
end

local function onTradeClosed()
  if HAS_INT_MANAGER then return end
  autoCloseBags("trade")
  ns.RelayoutForSplit(true)
end

local function onMailOpened()
  if HAS_INT_MANAGER then return end
  if ns.Recent then ns.Recent:VisitOpen() end
  autoOpenBags("mail")
  ns.RelayoutForSplit()
end

local function onMailClosed()
  if HAS_INT_MANAGER then return end
  autoCloseBags("mail")
  ns.RelayoutForSplit(true)
end

local function onProfessionsClosed()
  autoCloseBags("professions")
end

local function onInteractionOpened(_, a1)
  local IT = Enum and Enum.PlayerInteractionType
  if IT and a1 == IT.Transmogrifier then
    -- The transmog window covers most of the screen and no bag is needed on it, so
    -- both of ours get out of the way. Hiding the bags takes the pocket with it when
    -- it is open beside them; one on its own needs its own word.
    -- What was on screen is noted first: the window that sent them away is the one that puts them
    -- back, so a player who had the bags open before it opened does not have to press the key again
    -- after it closes.
    ns.transmogWas = {
      bags = (Bags.frame and Bags.frame:IsShown()) and true or nil,
      pocket = (ns.Pocket and ns.Pocket.frame and ns.Pocket.frame:IsShown()) and true or nil,
    }
    ns.Toggle(false)
    if ns.Pocket then ns.Pocket:Close() end
    return
  end
  if ns.Bank and IT then
    if a1 == IT.AccountBanker then
      ns.Bank.acctBanker = true
    elseif a1 == IT.Banker or a1 == IT.CharacterBanker then
      ns.Bank.acctBanker = false
    end
    if ns.Bank.frame and ns.Bank.frame:IsShown() then
      ns.Bank:UpdateTabs()
      ns.Bank:EnforceMode()
    end
  end
  local k = interactKey(a1)
  if k then
    -- A visit is up, so the close that follows belongs to it: the Recent row keeps its list through one
    -- closing of the bags (see Rec:VisitOpen). Set here whether or not this option opened the bags, since
    -- the mail and the auction can bring up the game's own with no call of ours.
    if ns.Recent then ns.Recent:VisitOpen() end
    autoOpenBags(k)
  end
  -- A stack-splitting window just opened: if the grouped view is up with Combine stacks on, relayout so
  -- the fold lifts and every physical stack is its own cell (Categories reads the window live). Harmless
  -- otherwise — a grid or an ungrouped window relayouts to the same picture.
  ns.RelayoutForSplitEdge(false)
end

local function onInteractionClosed(_, a1)
  local IT = Enum and Enum.PlayerInteractionType
  local was = ns.transmogWas
  if was and IT and a1 == IT.Transmogrifier then
    -- Back the way the window found them: the pocket first (one standing on its own is not the bags'
    -- to bring), then the bags, whose own open decides the pocket's fate when it comes with them.
    ns.transmogWas = nil
    if was.pocket and ns.Pocket and not (ns.Pocket.frame and ns.Pocket.frame:IsShown()) then
      ns.Pocket:Open()
    end
    if was.bags and not (Bags.frame and Bags.frame:IsShown()) then
      ns.Toggle(true)
    end
  end
  if ns.Bank and IT and (a1 == IT.AccountBanker or a1 == IT.Banker
     or a1 == IT.CharacterBanker) then
    -- Fallback close: BANKFRAME_CLOSED is dropped now and then and strands the window open and
    -- empty. bankerOpen gates this to a no-op once the normal close has run.
    if ns.Bank.bankerOpen then
      ns.Bank.bankerOpen = false
      ns.Bank:OnBankClosed()
      autoCloseBags("bank")
    else
      ns.Bank.acctBanker = nil
    end
  end
  local k = interactKey(a1)
  if k then autoCloseBags(k) end
  -- The window closed: fold the stacks back if Combine stacks is on.
  ns.RelayoutForSplitEdge(true)
end

local function onBankSlots()
  local b = ns.Bank
  if not b then return end
  -- The event names a bank slot, not the tab it sits in (Warcraft Wiki, PLAYERBANKSLOTS_CHANGED), and it
  -- arrives beside the tab's own BAG_UPDATE. Asking for a whole-bank refresh on top of that tab's event made
  -- the same change scan every tab again and lay the window out twice, so give the tab's event the moment to
  -- ask for its own pass; a slot that changes with no tab event after all still gets this refresh.
  local gen = b.refreshGen or 0
  -- A tab's own BAG_UPDATE already queued a refresh (its timer pending, or its pass already run), so
  -- this event has nothing left to ask for. Both counters are read here and compared when the timer
  -- fires: a tab refresh queued after this event takes over, and a pass that ran after it proves the
  -- slot change was drawn. Without them the timer fired beside the tab's own pass and asked for a
  -- whole-bank layout and capture on top of it.
  local tabSeq, passGen = b.tabSeq or 0, b.passGen or 0
  C_Timer.After(0.12, function()
    if not ns.Bank or b.refreshGen ~= gen then return end
    if (b.tabSeq or 0) ~= tabSeq or (b.passGen or 0) ~= passGen then return end
    -- No tab named the change: mark the tabs of the bank on screen instead of asking for a whole-bank
    -- layout, so a bank that already holds what was drawn takes the same-content path and only its
    -- lock flags are refreshed.
    local st = b.cur
    local tabs = st and b.CatBags and b:CatBags(st.mode)
    if tabs and #tabs > 0 then
      for _, tab in ipairs(tabs) do b:QueueRefresh(tab) end
    else
      b:QueueRefresh()
    end
  end)
end

on.UI_SCALE_CHANGED = onScale
on.DISPLAY_SIZE_CHANGED = onScale
on.CVAR_UPDATE = onCvar
on.PLAYER_REGEN_ENABLED = onRegen
on.PLAYER_LOGIN = onLogin
on.BAG_UPDATE = onBagChanged
on.BAG_UPDATE_DELAYED = onBagsSettled
on.BAG_UPDATE_COOLDOWN = onCooldowns
on.PLAYER_MONEY = onMoney
on.ACCOUNT_MONEY = onMoney
on.ITEM_LOCK_CHANGED = onSlotLocked
on.BAG_NEW_ITEMS_UPDATED = onNewItems
on.QUEST_ACCEPTED = onQuests
on.UNIT_QUEST_LOG_CHANGED = onQuests
on.PLAYER_LEVEL_UP = onRequirements
on.SKILL_LINES_CHANGED = onRequirements
on.UPDATE_FACTION = onRequirements
on.PLAYER_SPECIALIZATION_CHANGED = onRequirements
on.PVP_RATING_UPDATE = onRequirements
on.PLAYER_ENTERING_WORLD = onWorldEntered
on.CURRENT_SPELL_CAST_CHANGED = onCastBegan
on.UNIT_SPELLCAST_SUCCEEDED = onCastEnded
on.ITEM_CHANGED = onItemChanged
on.EQUIPMENT_SETS_CHANGED = onGearChanged
on.EQUIPMENT_SWAP_FINISHED = onGearChanged
on.PLAYER_EQUIPMENT_CHANGED = onGearChanged
on.BANKFRAME_OPENED = onBankOpened
on.BANKFRAME_CLOSED = onBankClosed
on.TRADE_SKILL_SHOW = onProfessionsOpened
on.TRADE_SKILL_CLOSE = onProfessionsClosed
on.TRADE_SHOW = onTradeOpened
on.TRADE_CLOSED = onTradeClosed
on.MAIL_SHOW = onMailOpened
on.MAIL_CLOSED = onMailClosed
on.GUILDBANKFRAME_OPENED = onGuildBankOpened
on.GUILDBANKFRAME_CLOSED = onGuildBankClosed
on.PLAYER_INTERACTION_MANAGER_FRAME_SHOW = onInteractionOpened
on.PLAYER_INTERACTION_MANAGER_FRAME_HIDE = onInteractionClosed
on.PLAYERBANKSLOTS_CHANGED = onBankSlots
on.PLAYERBANKBAGSLOTS_CHANGED = onBankSlots
on.PLAYERREAGENTBANKSLOTS_CHANGED = onBankSlots
on.REAGENTBANK_UPDATE = onBankSlots
on.BANK_TABS_CHANGED = onBankSlots
on.BANK_TAB_SETTINGS_UPDATED = onBankSlots
on.PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED = onBankSlots
-- The bag slots of a bank tab are that one container, and a bag moved in or out of them leaves every tab's
-- own slot count where it was: the layout this asks for is what redraws them, together with the bank.
on.BAG_CONTAINER_UPDATE = onBankSlots

ev:SetScript("OnEvent", function(_, event, a1, a2)
  local h = on[event]
  if h then h(event, a1, a2) end
end)

local cleared = {}
local function markCleared(tt)
  if cleared[tt] then return end
  cleared[tt] = true
  tt:HookScript("OnTooltipCleared", function(s) s.wpeCounted = nil end)
end

local function countLine(e, withBank)
  local bank = withBank and e.bank or 0
  local total = e.bags + bank
  if e.bags > 0 and bank > 0 then
    return (L["%d  (%d bags, %d bank)"]):format(total, e.bags, bank)
  elseif bank > 0 then
    return (L["%d  (bank)"]):format(bank)
  end
  return (L["%d  (bags)"]):format(e.bags)
end

local function countRows(tt, id)
  local withBank = not (WarpeeDB and WarpeeDB.tipBank == false)
  local withWb = not (WarpeeDB and WarpeeDB.tipWarband == false)
  local list, wb = ns.Vault:ItemCounts(id)
  local rows, total = {}, 0
  for _, e in ipairs(list) do
    local sum = e.bags + (withBank and e.bank or 0)
    if sum > 0 then
      rows[#rows + 1] = e
      total = total + sum
    end
  end
  if not withWb then wb = 0 end
  total = total + wb
  if total <= 0 then return false end
  tt:AddLine(" ")
  tt:AddLine(ns.TipInk(L["Inventory"], 1, 0.82, 0), 1, 0.82, 0)
  for _, e in ipairs(rows) do
    local col = e.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.class]
    local r, g, b = col and col.r or 1, col and col.g or 1, col and col.b or 1
    tt:AddDoubleLine(ns.TipInk(e.name, r, g, b), countLine(e, withBank), r, g, b, 1, 1, 1)
  end
  if wb > 0 then
    local r, g, b = ns.Theme:C("azure")
    tt:AddDoubleLine(ns.TipInk(L["Warband bank"], r, g, b), tostring(wb), r, g, b, 1, 1, 1)
  end
  tt:AddDoubleLine(ns.TipInk(L["Total"], 1, 0.82, 0), tostring(total), 1, 0.82, 0, 1, 1, 1)
  return true
end

local function ownSlot(tt)
  local o = tt.GetOwner and tt:GetOwner()
  return (o and o.wpeLockable) and true or false
end

local function pinSlot(tt)
  local o = tt.GetOwner and tt:GetOwner()
  return (o and (o.favIndex or o.pkIndex)) and true or false
end

local function itemTooltip(tt, data)
  if not (tt and data) then return end
  if tt.IsForbidden and tt:IsForbidden() then return end
  local id = data.id
  if not id then return end
  markCleared(tt)
  if tt.wpeCounted then return end
  local drew = false
  if not (WarpeeDB and WarpeeDB.tipCounts == false) then drew = countRows(tt, id) end
  if pinSlot(tt) then
    if not drew then tt:AddLine(" ") end
    -- A pin is moved by dragging it to another cell, and that line stands above the clear line:
    -- the two actions a pinned cell offers are moving it and emptying it. The sale hint is left to
    -- the bag and bank cells, so the pin's own tooltip spends its lines on those two alone (an
    -- Alt-click on a pin still cycles the sale mark, it is just not promised here).
    tt:AddLine(ns.TipInk(L["Drag to reorder"], 0.9, 0.9, 0.9), 0.9, 0.9, 0.9)
    -- The key alone when there is one: it is the binding the player chose, and the middle
    -- click keeps working under it whether or not this line names it. With no key bound the
    -- middle click is the whole story, and it steps aside only if the player bound it.
    local name = ns.PinKeyName()
    local msg
    if name then
      msg = L["%s clears the slot"]:format(name)
    elseif (GetBindingAction("BUTTON3") or "") == "" then
      msg = L["Middle-click to clear the slot"]
    else
      msg = L["Bind a key to clear the slot"]
    end
      tt:AddLine(ns.TipInk(msg, 0.9, 0.9, 0.9), 0.9, 0.9, 0.9)
    drew = true
  end
  if ownSlot(tt) and not pinSlot(tt) then
    local V = ns.Vendor
    -- The line is a promise, so it is made only where the alt-click would keep it: Vendor:Markable is the
    -- click's own question, the hard vetoes and the player's keep settings included, so the two answer
    -- alike. An item already in the carousel is always offered the way round, or a mark could not come
    -- off whatever its price did.
    local o = tt.GetOwner and tt:GetOwner()
    local bag = o and o.wpeBagID
    local info = bag and C_Container.GetContainerItemInfo(bag, o:GetID())
    if info and info.itemID ~= id then info = nil end
    local link = info and info.hyperlink
    if not link and tt.GetItem then local _, l = tt:GetItem(); link = l end
    local state = (V and V.SellState) and V:SellState(id, link) or nil
    if state or (V and V.Markable and V:Markable(bag, bag and o:GetID(), id, link, info)) then
      local msg
      if state == "lock" then
        msg = "Locked from sale. Alt + LMB to clear it"
      elseif state == "mark" then
        msg = "Marked for sale. Alt + LMB to lock it from sale"
      else
        msg = "Alt + LMB to mark it for sale"
      end
      if not drew then tt:AddLine(" ") end
      tt:AddLine(ns.TipInk(L[msg], 0.9, 0.9, 0.9), 0.9, 0.9, 0.9)
      drew = true
    end
  end
  tt.wpeCounted = drew or nil
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
   and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, itemTooltip)
end

SLASH_WARPEE1 = "/warpee"
SLASH_WARPEE2 = "/wpe"
SlashCmdList["WARPEE"] = function(msg)
  local word = ((msg or ""):match("^%s*(%S*)") or ""):lower()
  if word == "welcome" and ns.Welcome then
    ns.Welcome:Reopen()
    return
  end
  if ns.Options then ns.Options:Toggle() end
end

local slugOK
local SLUG_OFF = { ruRU = true, zhCN = true, zhTW = true, koKR = true }
function ns.OutlineFlags()
  if slugOK == nil then
    slugOK = false
    if not SLUG_OFF[GetLocale and GetLocale() or ""] then
      local probe = UIParent and UIParent:CreateFontString()
      if probe then
        pcall(probe.SetFont, probe, ns.Fonts:Current(), 12, "OUTLINE, SLUG")
        slugOK = probe:GetFont() ~= nil
      end
    end
  end
  return slugOK and "OUTLINE, SLUG" or "OUTLINE"
end

do
  local f = CreateFrame("Frame")
  f:RegisterEvent("PLAYER_LOGIN")
  f:SetScript("OnEvent", function()
    if ns.Fonts and ns.Fonts.Settle then ns.Fonts:Settle() end
    if ns.Fonts then ns.Fonts:Refresh() end
  end)
end
