local addonName, ns = ...
local Theme = ns.Theme
local Layout = ns.Layout

local Pocket = {}
ns.Pocket = Pocket
Pocket.slots, Pocket.ghosts, Pocket.catchers = {}, {}, {}
Pocket.recSlots, Pocket.recGhosts = {}, {}

-- who the Popular popup is filling: the pocket's own pins or the bags' Favorites, and where it hangs.
-- The list it offers is the same one either way -- that is the point of a suggestion list -- only what a
-- click does and what counts as already taken differ, so the popup is built once and told which it is.
local picksMode, picksAnchor

local PAD, BAND = 12, 26
local LABEL_H, LABEL_GAP = 13, 4
-- The hairline that seams the recent block off from the pins: one pixel of accent with the same room
-- above and below it, so it reads as the seam between two blocks and not as a box around the cells.
local SEP_H, SEP_GAP = 1, 6
local SPLIT = SEP_GAP * 2 + SEP_H
local BOX_H, BOX_GAP = 22, 8
local MAX_COLS, MAX_ROWS = 8, 6
local PICK_MAX, PICK_COLS = 64, 8
local PICK_SIZE, PICK_GAP, PICK_PAD = 36, 8, 12
local FONT, PICK_MINW = 15, 176

-- The pocket's cell size, and the one place it is read: the layout, the picks list and the
-- settings page all come through here. A pocket that has no number of its own takes the bags' size
-- once, where it is first asked, and keeps it. Following the bags on every pass would carry the
-- pocket along when the bags are resized, and a settings reset would put it back to following.
function ns.PocketIconSize()
  local n = WarpeeDB and tonumber(WarpeeDB.pocketIconSize)
  if n then return n end
  n = (WarpeeDB and tonumber(WarpeeDB.iconSize)) or 37
  if WarpeeDB then WarpeeDB.pocketIconSize = n end
  return n
end
-- The short name this file calls it by.
local pocketSize = ns.PocketIconSize

local HEAD_DROP = 0

local function applyDensity()
  local d = ns.Density(pocketSize())
  PAD, BAND = d.pocketPad + Theme:ContentPad("side"), d.pocketBand
  -- Only the Blizzard skin's own header sits tighter against its band at the larger slot steps: the four
  -- marks on the right step down by the density's drop there, none in the flat skins.
  HEAD_DROP = (Theme.skin == "blizzard" and d.pocketHeadDrop) or 0
  LABEL_H, LABEL_GAP = ns.HeadSize(d.labelH), d.labelGap
  BOX_H, BOX_GAP = d.searchH, d.pocketGap
  PICK_SIZE, PICK_GAP, PICK_PAD = d.pickSize, d.pickGap, d.pickPad
  FONT, PICK_MINW = d.font, d.pickMinW
end

-- Header buttons follow the pocket slot size the same way the bags follow theirs.
-- Dressing a cell is ns.SizeGlyph in Theme.lua now: the pocket, the bags and the bank each carried a copy.
-- A file local, so the call sites read as they always did.
local sizeGlyph = ns.SizeGlyph

-- The picker's suggestions, per client. The two clients do not share items: Retail's list names this
-- expansion's consumables and gadgets, and Forever's names the vanilla ones. One list for both put a
-- column of unknown items ("?") in Forever, so each client reads its own.
local RETAIL_PICKS = {
  259085, -- Void-Touched Augment Rune
  132514, -- Auto-hammer
  248409, -- W-47CH D0G
  244639, -- Void-Touched Drums
  248137, -- M3DDY
  269586, -- Emergency Soul Link
  248486, -- Emergency Soul Link
  109076, -- Goblin Glider Kit
  272195, -- Vantus Rune: Tides
  243734, -- Thalassian Phoenix Oil
  113509, -- Conjured Mana Bun
  242747, -- Hearty Royal Roast
  271884, -- Concentrated Silvermoon Health Potion
  271883, -- Concentrated Silvermoon Health Potion
  241300, -- Lightfused Mana Potion
  241301, -- Lightfused Mana Potion
  245916, -- Fleeting Lightfused Mana Potion
  241308, -- Light's Potential
  241309, -- Light's Potential
  245898, -- Fleeting Light's Potential
  241292, -- Draught of Rampant Abandon
  241293, -- Draught of Rampant Abandon
  245910, -- Fleeting Draught of Rampant Abandon
  241288, -- Potion of Recklessness
  241289, -- Potion of Recklessness
  245902, -- Fleeting Potion of Recklessness
  271887, -- Liquid Luster
  271886, -- Liquid Luster
  274764, -- Fleeting Liquid Luster
  241324, -- Flask of the Blood Knights
  241325, -- Flask of the Blood Knights
  245931, -- Fleeting Flask of the Blood Knights
  241326, -- Flask of the Shattered Sun
  241327, -- Flask of the Shattered Sun
  245929, -- Fleeting Flask of the Shattered Sun
  241322, -- Flask of the Magisters
  241323, -- Flask of the Magisters
  245933, -- Fleeting Flask of the Magisters
  241320, -- Flask of Thalassian Resistance
  241321, -- Flask of Thalassian Resistance
  245926, -- Fleeting Flask of Thalassian Resistance
  241302, -- Void-Shrouded Tincture
  241303, -- Void-Shrouded Tincture
  241334, -- Vicious Thalassian Flask of Honor
}

-- Forever's suggestions, each row { id, family, level }: for every family the picker shows the highest level at
-- or below the character's own, so levelling swaps one cell at a time instead of drawing a row per rank. Families
-- appear in the order they first appear here, written from the weakest rank down; the levels are ragged on
-- purpose (a health potion opens at 1, 3, 12, 21, 35, 45), which is why a level rides each row instead of a
-- bracket per stretch -- the pick is just the highest rank at or below the character's own, so nothing needs
-- maintaining as the data shifts. Where two rows of a family share a level the first written wins, so that is
-- where a preferred pick goes. Intellect elixirs are the one family out of order (10, 25, 45, 38, 37, 55) and
-- stay as written, since the pick compares levels and never the order.
local FOREVER_PICKS = {
  -- Weapon oils, stones and weightstones: weapon buffs, one cell each.
  { 20744, "weapon_oil",  5 }, -- Minor Wizard Oil
  { 20746, "weapon_oil",  30 }, -- Lesser Wizard Oil
  { 20750, "weapon_oil",  40 }, -- Wizard Oil
  { 20749, "weapon_oil",  45 }, -- Brilliant Wizard Oil
  { 2862,  "sharpening",  1 }, -- Rough Sharpening Stone
  { 2863,  "sharpening",  5 }, -- Coarse Sharpening Stone
  { 2871,  "sharpening",  15 }, -- Heavy Sharpening Stone
  { 7964,  "sharpening",  25 }, -- Solid Sharpening Stone
  { 12404, "sharpening",  35 }, -- Dense Sharpening Stone
  { 18262, "sharpening",  50 }, -- Elemental Sharpening Stone
  { 3239,  "weightstone", 1 }, -- Rough Weightstone
  { 3240,  "weightstone", 5 }, -- Coarse Weightstone
  { 3241,  "weightstone", 15 }, -- Heavy Weightstone
  { 7965,  "weightstone", 25 }, -- Solid Weightstone
  { 12643, "weightstone", 35 }, -- Dense Weightstone
  -- Food, one family per stat it feeds: the buffs are different, so they are different cells.
  { 724,   "food_str",   5 }, -- Goretusk Liver Pie
  { 2685,  "food_str",   15 }, -- Succulent Pork Ribs
  { 250074, "food_str",  25 }, -- Bear Brisket
  { 250065, "food_str",  35 }, -- Savory Stag Sliders
  { 20452, "food_str",   45 }, -- Smoked Desert Dumplings
  { 2684,  "food_agi",   5 }, -- Coyote Steak
  { 3727,  "food_agi",   15 }, -- Hot Lion Chops
  { 13851, "food_agi",   25 }, -- Hot Wolf Ribs
  { 18045, "food_agi",   35 }, -- Tender Wolf Steak
  { 250072, "food_agi",  45 }, -- Swiftstrike Steak
  { 238638, "food_agi",  55 }, -- Filet o' Flank
  { 250079, "food_int",   1 }, -- Tasty Raptor Bites
  { 250077, "food_int",   5 }, -- Twice-Spiced Raptor Slice
  { 12210, "food_int",   15 }, -- Roast Raptor
  { 250073, "food_int",  25 }, -- Raging Raptor Ribs
  { 250076, "food_int",  35 }, -- Raptor Rouladen
  { 250066, "food_int",  45 }, -- Soaring Pamplona
  { 5095,  "food_spell", 5 }, -- Rainbow Fin Albacore
  { 21072, "food_spell", 10 }, -- Smoked Sagefish
  { 274971, "food_spell", 25 }, -- Briny Seafood Stew
  { 13931, "food_spell", 35 }, -- Nightfin Soup
  { 13935, "food_spell", 45 }, -- Baked Salmon
  -- Potions. Health and mana first, the two every character carries.
  { 118,   "health", 1 }, -- Minor Healing Potion
  { 858,   "health", 3 }, -- Lesser Healing Potion
  { 929,   "health", 12 }, -- Healing Potion
  { 1710,  "health", 21 }, -- Greater Healing Potion
  { 3928,  "health", 35 }, -- Superior Healing Potion
  { 13446, "health", 45 }, -- Major Healing Potion
  { 2455,  "mana", 5 }, -- Minor Mana Potion
  { 3385,  "mana", 14 }, -- Lesser Mana Potion
  { 3827,  "mana", 22 }, -- Mana Potion
  { 6149,  "mana", 31 }, -- Greater Mana Potion
  { 13443, "mana", 41 }, -- Superior Mana Potion
  { 13444, "mana", 49 }, -- Major Mana Potion
  -- The two combat potions: one buffs the attack, the other the casting, so they are two cells and not one.
  { 250938, "frenzy", 5 }, -- Minor Frenzy Potion
  { 250939, "frenzy", 15 }, -- Lesser Frenzy Potion
  { 250940, "frenzy", 25 }, -- Frenzy Potion
  { 250941, "frenzy", 35 }, -- Greater Frenzy Potion
  { 250942, "frenzy", 45 }, -- Superior Frenzy Potion
  { 250943, "frenzy", 55 }, -- Major Frenzy Potion
  { 250932, "spellblast", 5 }, -- Minor Spellblasting Potion
  { 250933, "spellblast", 15 }, -- Lesser Spellblasting Potion
  { 250934, "spellblast", 25 }, -- Spellblasting Potion
  { 250935, "spellblast", 35 }, -- Greater Spellblasting Potion
  { 250936, "spellblast", 45 }, -- Superior Spellblasting Potion
  { 250937, "spellblast", 55 }, -- Major Spellblasting Potion
  -- Elixirs. One family per stat: on this era's rules a flask and the two elixir slots stack, so the
  -- families stay apart instead of collapsing into one "buff" cell.
  { 2454,  "elixir_str", 1 }, -- Elixir of Minor Strength
  { 6662,  "elixir_str", 8 }, -- Elixir of Giant Growth
  { 3391,  "elixir_str", 20 }, -- Elixir of Ogre Strength
  { 9206,  "elixir_str", 48 }, -- Elixir of Greater Strength
  { 2457,  "elixir_agi", 2 }, -- Elixir of Minor Agility
  { 3390,  "elixir_agi", 18 }, -- Elixir of Lesser Agility
  { 8949,  "elixir_agi", 27 }, -- Elixir of Agility
  { 9187,  "elixir_agi", 38 }, -- Elixir of Greater Agility
  { 3383,  "elixir_int", 10 }, -- Elixir of Wisdom
  { 250353, "elixir_int", 25 }, -- Elixir of Lesser Intellect
  { 250354, "elixir_int", 45 }, -- Elixir of Intellect
  { 13447, "elixir_int", 38 }, -- Elixir of the Sages
  { 9179,  "elixir_int", 37 }, -- Elixir of Greater Intellect
  { 250337, "elixir_int", 55 }, -- Elixir of the Owl
  { 247754, "elixir_spell", 1 }, -- Minor Arcane Elixir
  { 250342, "elixir_spell", 25 }, -- Lesser Arcane Elixir
  { 9155,  "elixir_spell", 37 }, -- Arcane Elixir
  { 9264,  "elixir_spell", 40 }, -- Elixir of Shadow Power
  { 13454, "elixir_spell", 47 }, -- Greater Arcane Elixir
  { 250344, "elixir_spirit", 5 }, -- Elixir of Minor Spirit
  { 250345, "elixir_spirit", 25 }, -- Elixir of Lesser Spirit
  { 250346, "elixir_spirit", 45 }, -- Elixir of Spirit
  { 250348, "elixir_spirit", 55 }, -- Elixir of the Whale
  { 2458,  "elixir_hp", 2 }, -- Elixir of Minor Fortitude
  { 3825,  "elixir_hp", 25 }, -- Elixir of Lesser Fortitude
  { 250334, "elixir_hp", 45 }, -- Elixir of Fortitude
  { 250335, "elixir_hp", 55 }, -- Elixir of Greater Fortitude
  { 250339, "elixir_mana", 5 }, -- Minor Mageblood Elixir
  { 250340, "elixir_mana", 25 }, -- Lesser Mageblood Elixir
  { 20007, "elixir_mana", 40 }, -- Mageblood Elixir
  { 250341, "elixir_mana", 55 }, -- Greater Mageblood Elixir
  { 250336, "elixir_regen", 55 }, -- Elixir of Wicked Regeneration
  -- Situational potions: one cell each, the rank the level allows.
  { 2459,  "speed", 5 }, -- Swiftness Potion
  { 5634,  "free_action", 20 }, -- Free Action Potion
  { 20008, "free_action", 47 }, -- Living Action Potion
  { 3823,  "invisibility", 23 }, -- Lesser Invisibility Potion
  { 9172,  "invisibility", 37 }, -- Invisibility Potion
}

-- One id per family, in first-appearance order. `entries` is a parameter so family selection can be driven
-- with a list of its own instead of the shipped one.
local function foreverPicks(level, entries)
  level = tonumber(level) or 0
  entries = entries or FOREVER_PICKS
  local best, order = {}, {}
  for _, pin in ipairs(entries) do
    local family, need = pin[2], tonumber(pin[3]) or 0
    local cur = best[family]
    if not cur then
      order[#order + 1] = family
      best[family] = pin
    else
      local curNeed = tonumber(cur[3]) or 0
      -- A candidate wins when it is usable and either the current pick is not or this one is
      -- higher. Equal levels keep the first row, so the list itself is the tie-break.
      if need <= level and (curNeed > level or need > curNeed) then best[family] = pin end
    end
  end
  local out = {}
  for _, family in ipairs(order) do
    local pin = best[family]
    if (tonumber(pin[3]) or 0) <= level then out[#out + 1] = pin[1] end
  end
  return out
end

-- The list the picker paints. Retail keeps its fixed list; Forever answers for the level it is given.
-- `forever` is passed rather than read from ns so both branches can be exercised without a
-- client.
local function pickIDs(level, forever, entries)
  if not forever then return RETAIL_PICKS end
  return foreverPicks(level, entries)
end

local function charKey()
  local n = UnitName("player") or "?"
  local r = (GetNormalizedRealmName and GetNormalizedRealmName())
            or (GetRealmName and GetRealmName()) or "?"
  return n .. "-" .. r
end

function Pocket:Enabled()
  return not (WarpeeDB and WarpeeDB.pocketShow == false)
end

function Pocket:PlayerLevel()
  local n = UnitLevel and UnitLevel("player")
  return tonumber(n) or 1
end

function Pocket:PickIDs()
  return pickIDs(self:PlayerLevel(), ns.IsForever)
end

-- A level opens the next rank of every family, and only the picks grid reads the level: the pins, the
-- recents and the bars answer the bags. Repainting that one grid on PLAYER_LEVEL_UP is what makes the
-- swap visible without moving anything else in the window.
function Pocket:LevelChanged()
  if ns.IsForever and self.picksFrame and self.picksFrame:IsShown() then self:PaintPicksSoon() end
end


-- Its own lock, not the one the bags and the bank share. The pocket is dragged far more often
-- than the two big windows, and freezing all three together meant the only way to nudge it was
-- to unfreeze everything. The login block seeds this from the old lock once, so a save written
-- before the split keeps the pocket where it was left.
function Pocket:Locked()
  return (WarpeeDB and WarpeeDB.pocketLock) and true or false
end

-- The pocket's own settings: each is declared here, beside the window that has to be redrawn, so the
-- options page and the lock button go through one setter and neither can save a value without the pass
-- behind it. What the window only reads is not a setting and stays out of this block: `pocket` is the pin
-- list, `pocketBind` records a one-time key assignment.
local setLock = ns.Setting("pocketLock", function()
  Pocket:Refresh()
  -- A warm Refresh runs Resume, which leaves the header where it stood and never touches the mark, so
  -- the button is repainted here, on the one pass every writer of the key goes through. Without it the
  -- click changed the state while the padlock kept the old pose until the pointer left or a bag event
  -- laid the window out again.
  if Pocket.lockBtn then Pocket.lockBtn:Repaint() end
end)
local setRows = ns.Setting("pocketRows", function() Pocket:Refresh() end)
local setCols = ns.Setting("pocketCols", function() Pocket:Refresh() end)
local setRecentTwo = ns.Setting("pocketRecentTwo", function() Pocket:Refresh() end)
local setSize = ns.Setting("pocketIconSize", function()
  ns.BumpCellSize()
  Pocket:Refresh()
end)

function Pocket:SetLock(value) setLock(value and true or false) end
function Pocket:SetRows(value) setRows(tonumber(value) or ns.PocketRowsDefault or 4) end
function Pocket:SetCols(value) setCols(tonumber(value) or ns.PocketColsDefault or 6) end
function Pocket:SetRecentTwo(value)
  setRecentTwo(value and true or false)
end
function Pocket:SetIconSize(value) setSize(tonumber(value) or ns.PocketIconSize()) end

-- The lock button takes the same pass the options row does, which also repaints the picks list when it
-- is open -- the lock changes what those cells may drag.
function Pocket:ToggleLock()
  self:SetLock(not self:Locked())
end

function Pocket:Cols()
  local n = math.floor(tonumber(WarpeeDB and WarpeeDB.pocketCols) or ns.PocketColsDefault or 6)
  return math.max(4, math.min(MAX_COLS, n))
end

function Pocket:Rows()
  local n = math.floor(tonumber(WarpeeDB and WarpeeDB.pocketRows) or ns.PocketRowsDefault or 4)
  return math.max(1, math.min(MAX_ROWS, n))
end

function Pocket:RecentRows()
  local db = WarpeeDB
  if db and db.pocketRecentTwo == false then return 1 end
  return 2
end

function Pocket:RecentCount()
  return self:Cols() * self:RecentRows()
end

function Pocket:Count()
  return self:Cols() * self:Rows()
end

local function paintTitle()
  local t = Pocket.title
  if not t then return end
  local k = Pocket:Cols() >= 8 and "FANNY PACK" or "POCKET"
  if Pocket.titleKey ~= k then
    Pocket.titleKey = k
    ns.LocalText(t, k)
  end
end

function Pocket:List()
  WarpeeDB.pocket = WarpeeDB.pocket or {}
  local k = charKey()
  WarpeeDB.pocket[k] = WarpeeDB.pocket[k] or {}
  return WarpeeDB.pocket[k]
end

-- Pinned cells are shared with the favorites row in the bag window. Read the block above
-- ns.PinArg in ItemButton.lua before touching anything a cell knows or shows, and make the
-- change there so both rows get it: this file owns only the window, the layout, the tooltip
-- and the click overlay. The lists themselves stay apart, this one is its own.
local pins = {}
local keyDirty = true
-- Equipment is not a bag: a piece moved between worn slots changes what the pins draw without moving
-- anything inside a bag, and the worn half of the scan is taken from the links it was read for. An
-- equipment event says so here, so the proof below cannot answer "nothing moved" on its behalf.
local wornDirty = false
-- How many bag events have arrived, and the one the index was built at. A bag is one of the few things the
-- client announces every change of, so a stamp that has not moved means every slot still holds what the last
-- sweep found -- no proof, no read. The pin list itself is not a bag: writing one says so through listDirty,
-- which the stamp cannot speak for.
local bagStamp, scanStamp, listDirty = 0, -1, true

-- Whether the index stands with no question asked at all: same bag, no pin written since.
local function indexFresh()
  return not (listDirty or wornDirty) and scanStamp == bagStamp
end

-- The index is taken as good, and the stamp says at which bag. Both callers that prove instead of sweeping
-- come through here, so the next open can answer with the counter alone.
local function indexHeld()
  keyDirty = false
  scanStamp, listDirty = bagStamp, false
end

-- The Recent row is a list of its own and moves without a bag changing: an item used up leaves it and a
-- new one takes its place. Each of its cells remembers the slot it was drawn from, so the answer the list
-- gives now is compared with that memory -- nothing is placed here, and a row that moved takes the pass.
-- Asked apart from the stamp proof: the list re-points a moved item in its own delayed pass, after the
-- bag event has already been counted, so a picture proved fresh at this stamp can still hold an old slot.
local function recentHolds()
  local R = ns.Recent
  if R and R.PocketOn and R:PocketOn() then
    local recMax = Pocket.recMax or 0
    if recMax > 0 then
      -- Feed answers the whole row in one call. Where is asked once per cell and returns the pair, not a
      -- single value: written through `feed and R:Where(x)` the second answer would be dropped, and every
      -- filled cell would read as having moved.
      local feed = R.Feed and R:Feed(Pocket:RecentCount())
      if not feed then return false end
      for i = 1, recMax do
        local b = Pocket.recSlots[i]
        if b then
          local bag, slot = R:Where(feed[i])
          if (bag or nil) ~= (b.pkBag or nil) or (slot or nil) ~= (b.pkSlot or nil) then return false end
        end
      end
    end
  end
  return true
end

-- Whether the index the last scan built still describes the bags. Building it sweeps every slot of every
-- bag -- the most expensive single thing a warm open does -- and this reads one slot per
-- pin instead. A slot's item only changes with a bag event, which is exactly when the index is marked
-- dirty, so a pin whose slot now holds something else (the potion was used, the piece was moved) answers
-- no and the sweep follows. A bare id pin is proven by its id alone: the cell is painted live from that slot,
-- so it shows whatever the bag holds there either way. An exact pin names one copy, so it is proven by that
-- copy's own key: an upgrade rewrites the bonus ids in place, and a twin of the same id in another slot must
-- not vouch for it. A pin the bags do not hold at all cannot be proven absent without the sweep, and it
-- takes it.
local function pinsHold()
  local get = C_Container and C_Container.GetContainerItemID
  local list = Pocket:List()
  if not (get and list) then return false end
  if not next(list) then return true end
  local any = false
  for i = 1, Pocket:Count() do
    local pin = list[i]
    if pin then
      if type(pin) == "string" then
        local k = ns.ItemKey and ns.ItemKey(pin)
        local bag = k and pins.keyBag and pins.keyBag[k]
        local slot = bag and pins.keySlot and pins.keySlot[k]
        if slot then
          local info = C_Container.GetContainerItemInfo
                       and C_Container.GetContainerItemInfo(bag, slot)
          if not (k and info and ns.ItemKey(info.hyperlink) == k) then return false end
        elseif not (k and pins.wornKey and pins.wornKey[k]) then
          -- The body answers only for the exact key: a worn twin with the same id and another bonus list is
          -- another copy. Anything else takes the sweep, which can adopt the copy the upgrade left behind.
          return false
        end
      else
        local id = ns.ItemStubID(pin)
        local bag = id and pins.idBag and pins.idBag[id]
        local slot = bag and pins.idSlot and pins.idSlot[id]
        if slot then
          if get(bag, slot) ~= id then return false end
        elseif not (id and pins.wornKey and pins.wornKey[tostring(id)]) then
          -- Not in a bag the sweep found it in and not on the body either: a pin the player no longer carries,
          -- and only the sweep can say whether the bags hold it somewhere else. A bare id pin is keyed by the
          -- bare id on the worn half (see addWorn in ItemButton).
          return false
        end
      end
      any = true
    end
  end
  return any
end

local function indexHolds()
  return recentHolds() and pinsHold()
end

local function scan(full)
  if not keyDirty then return end
  if not (full or wornDirty or listDirty) then
    -- The same bag as the last sweep is the cheapest proof there is, and the common one: opening and closing
    -- the window moves nothing, so no slot is read at all.
    if indexFresh() or indexHolds() then
      indexHeld()
      return
    end
  end
  keyDirty, wornDirty = false, false
  ns.PinScan(Pocket:List(), Pocket:Count(), pins)
  scanStamp, listDirty = bagStamp, false
end

local function locate(pin)
  scan()
  return ns.PinLocate(pin, pins)
end

local function worn(pin)
  scan()
  return ns.PinWorn(pin, pins)
end

local deferred, tipDirty = false, false

-- The tooltip is rebuilt only when a pin changed, never on a plain refresh: this runs on
-- every list write, and a tooltip set under the cursor on each of them would blink. The
-- placement is a frame late, so the rebuild waits for it: by then the cursor has let go of
-- the item and IsMouseOver answers about the cell instead of about a drag still in flight.
-- A list write is also the one change the bag stamp cannot describe: the bags are exactly as
-- they were, and the index still names the slots the old list asked for.
local function later(tip)
  if tip then tipDirty, listDirty = true, true end
  if deferred then return end
  deferred = true
  C_Timer.After(0, function()
    deferred = false
    Pocket:Refresh()
    if tipDirty then tipDirty = false; Pocket:Tip() end
  end)
end

-- One paint per frame, not one per item. Opening the popup asks the client for every id of the Popular list, and
-- each answer lands as its own ITEM_DATA_LOAD_RESULT: the popup repainted its whole grid for every one of them --
-- a hundred and twelve full paints of forty-nine cells for a single open. A paint that is already owed covers
-- whatever arrives before it runs, so the answers become one
-- pass. The same door serves the bag events, the theme and the popup's own settings, which all repaint it for the
-- same reason: the picture is the same until the frame the client is about to draw.
local picksSoon
local function paintPicksSoon()
  if picksSoon then return end
  picksSoon = true
  C_Timer.After(0, function()
    picksSoon = false
    if Pocket and Pocket.picksFrame and Pocket.picksFrame:IsShown() then Pocket:PickPaint() end
  end)
end

-- Asked through the pocket, not through a file local: this door is used by functions written above it in the
-- file -- the level change and the two list edits -- and a local named later is a nil upvalue up there, not a slow
-- call. The method is a lookup on the table and works from any line.
function Pocket:PaintPicksSoon() paintPicksSoon() end

local function tipFor(c, index)
  local pin = Pocket:List()[index]
  GameTooltip:SetOwner(c, "ANCHOR_RIGHT")
  if pin then
    local b = Pocket.slots[index]
    if b and b.pkBag and b.holder:IsShown() then
      GameTooltip:SetBagItem(b.pkBag, b.pkSlot)
    else
      if type(pin) == "string" then
        GameTooltip:SetHyperlink(pin)
      else
        GameTooltip:SetItemByID(pin)
      end
      if worn(pin) then
        GameTooltip:AddLine(ns.TipInk(ns.L["Equipped"], 0.9, 0.9, 0.9), 0.9, 0.9, 0.9, true)
      end
    end
  else
    GameTooltip:SetText(ns.L["Pocket"])
    GameTooltip:AddLine(ns.TipInk(ns.L["Drag an item here for quick access"], 0.9, 0.9, 0.9),
      0.9, 0.9, 0.9, true)
  end
  GameTooltip:Show()
end

-- A pin that lands or moves changes what the cell under the pointer is showing, and the
-- placement itself is a frame late, so the tooltip is rebuilt after the refresh and not at
-- the moment of the change: by then the cursor has let go of the item, and IsMouseOver
-- answers about the cell instead of about a drag still in flight.
function Pocket:Tip()
  for i = 1, (self.max or 0) do
    local c = self.catchers[i]
    if c and c:IsShown() and c:IsMouseOver() then tipFor(c, i) end
  end
end

-- The overlay owns the left button for good and passes the right button down to the
-- slot, so a right click reaches the game's handler with no addon code in the path.
-- SetPassThroughButtons is refused during combat lockdown, so it is set here, once,
-- and never touched again. Emptying a cell is on a key rather than on a fourth modifier,
-- because Ctrl is the game's own dress-up and this cell can have it back: the overlay hands
-- the modified click to HandleModifiedItemClick, which is the same branch the grid reaches.
-- The overlay must never finish a pending item spell itself: C_Container.UseContainerItem
-- from addon code is refused as ADDON_ACTION_FORBIDDEN, traceback 2026-09-05. An enchant
-- or a gem lands only in the bag grid: the game runs that from the left button of its
-- own slot handler, and every row here keeps the right button alone.
local function makeCatcher(parent, index)
  local c = CreateFrame("Button", nil, parent)
  c.pkIndex = index
  -- MiddleButton and the two side buttons: a button this frame does not register never reaches its
  -- OnClick at all, which is why MB4 and MB5 could be bound and still did nothing over a cell.
  c:RegisterForClicks("LeftButtonUp", "MiddleButtonUp", "RightButtonUp", "Button4Up", "Button5Up")
  c:RegisterForDrag("LeftButton")
  c:SetFrameLevel(parent:GetFrameLevel() + 30)
  c:EnableMouse(true)
  if c.SetPassThroughButtons then c:SetPassThroughButtons("RightButton") end
  c:SetScript("OnDragStart", function(s) Pocket:Lift(s.pkIndex) end)
  c:SetScript("OnDragStop", function() Pocket:Drop() end)
  c:SetScript("OnReceiveDrag", function(s) Pocket:PinFromCursor(s.pkIndex) end)
  c:SetScript("OnClick", function(s, button)
    if button ~= "LeftButton" then
      -- Direct click, not a binding: over a cell this frame owns the button, so the game hands the click
      -- here and the cell has to answer it. Which chord may be taken is the question the default asks
      -- too, and both rows read the answer from the one place.
      if ns.PinMouseClear(button) then Pocket:Unpin(s.pkIndex) end
      return
    end
    if GetCursorInfo() then
      Pocket:PinFromCursor(s.pkIndex)
      return
    end
    if IsShiftKeyDown() and not (IsControlKeyDown() or IsAltKeyDown()) then
      Pocket:Link(s.pkIndex)
      return
    end
    if IsAltKeyDown() and not (IsShiftKeyDown() or IsControlKeyDown()) then
      Pocket:Lock(s.pkIndex)
      return
    end
    -- The cell wears a live slot when the item is with you and a ghost when it is not, and
    -- the location comes off the cell either way: a ghost carries none and the shared call
    -- falls back to the link.
    if IsModifiedClick("DRESSUP") then
      local b = Pocket.slots[s.pkIndex]
      ns.PinDressUp(b and b.pkBag, b and b.pkSlot, Pocket:List()[s.pkIndex])
    end
  end)
  c:SetScript("OnEnter", function(s)
    local b = Pocket.slots[s.pkIndex]
    if b and b.holder:IsShown() then ns.SetSlotHighlight(b, true) end
    tipFor(s, s.pkIndex)
  end)
  c:SetScript("OnLeave", function(s)
    local b = Pocket.slots[s.pkIndex]
    if b then ns.SetSlotHighlight(b, false) end
    GameTooltip:Hide()
  end)
  ns.PinWatch(c, function() Pocket:Unpin(index) end)
  return c
end

function Pocket:Link(index)
  local pin = self:List()[index]
  if not (pin and ChatEdit_InsertLink) then return end
  local b = self.slots[index]
  local link
  if b and b.pkBag and b.holder:IsShown() then
    link = C_Container.GetContainerItemLink(b.pkBag, b.pkSlot)
  end
  if not link then link = select(2, C_Item.GetItemInfo(pin)) end
  if link then ChatEdit_InsertLink(link) end
end

function Pocket:Set(index, pin)
  local list = self:List()
  if pin then
    local k = ns.ItemKey(pin)
    for i, own in pairs(list) do
      if i ~= index and k and ns.ItemKey(own) == k then list[i] = nil end
    end
  end
  list[index] = pin or nil
  keyDirty = true
  later(true)
end

function Pocket:Unpin(index)
  if not self:List()[index] then return end
  self:Set(index, nil)
end

-- Grey the pocket cell mirroring a bag slot that just locked or unlocked, so a pinned or recent-in-pocket
-- item picked up or mid-move desaturates like the grid cell it tracks. Both cell pools (pinned and the
-- recent row) bind a real (pkBag, pkSlot); scan both and grey the one that matches.
function Pocket:RefreshLock(bag, slot)
  if not (self.frame and self.frame:IsShown()) then
    -- A lock that changes while the pocket is shut is asked again when the window opens (Resume).
    self.openLocks = self.openLocks or {}
    self.openLocks[bag * 1000 + slot] = true
    return
  end
  -- The same slot can be drawn in a pinned cell and in the Recent row: both grey, not just the first.
  for _, pool in ipairs({ self.slots, self.recSlots }) do
    for _, b in pairs(pool) do
      if b and b.pkBag == bag and b.pkSlot == slot and b.holder and b.holder:IsVisible() then
        ns.UpdateItemLock(b)
      end
    end
  end
end

function Pocket:Lock(index)
  local pin = self:List()[index]
  local id = ns.ItemStubID(pin)
  local V = ns.Vendor
  if not (id and V and V.CycleSell) then return end
  -- The copy's own link, so a piece of gear is named by its exact string and not by its id: the live
  -- cell first, then the pin itself when it was kept as one.
  local b = self.slots[index]
  local live = b and b.pkBag and b.holder:IsShown()
  local link
  if live then
    link = C_Container.GetContainerItemLink(b.pkBag, b.pkSlot)
  end
  if not link and type(pin) == "string" then link = pin end
  -- The same gate the cell's own alt-click obeys, so this row cannot mark what the bags refuse.
  if not V:Markable(live and b.pkBag, live and b.pkSlot, id, link) then return end
  V:CycleSell(id, link, (link and link:match("%[(.-)%]")) or (C_Item.GetItemInfo(id)) or tostring(id))
  local c = self.catchers[index]
  if c and c:IsShown() and c:IsMouseOver() then tipFor(c, index) end
end

function Pocket:Lift(index)
  -- A drag always starts clean: OnDragStop is what clears these, and a drag that ended without one
  -- would otherwise leave the next drop, an item dragged in from the bags, looking like our own move.
  self.lifted, self.liftFrom = nil, nil
  local pin = self:List()[index]
  if not pin then return end
  self.moving = index
  local b = self.slots[index]
  local live = (b and b.pkBag) and true or false
  if b then ns.SetSlotHighlight(b, true) end
  if ns.ItemSound then ns.ItemSound("pickup", b and b.pkBag, b and b.pkSlot) end
  -- The cell is an overlay over a slot it only mirrors, so the game picks nothing up by itself: the item behind
  -- the pin goes on the cursor by hand, and from there the drag is the game's own -- the bar's drop handler writes
  -- the item action, a bag slot moves the piece -- with the cursor art the game draws. A live cell names the exact
  -- bag slot and the container reader takes that copy; a ghost has no slot, so the client resolves its link alone,
  -- and the drag is taken as ours whatever the client answers, because rebuilding the pin from the cursor's link
  -- is exactly what loses the enchant. The answer can come a beat late, so an empty cursor is no failure: the
  -- pickup is left as it is and the pin still moves by our own bookkeeping.
  self.liftFrom = nil
  if live then
    if not GetCursorInfo() and ns.PinPickup(pin, b.pkBag, b.pkSlot) then
      -- The seat it came from, kept past Drop: OnDragStop may run before the receiver that answers
      -- the drop, so the move cannot look the source up in self.moving -- that one is gone by then.
      self.lifted, self.liftFrom = true, index
    end
  elseif not GetCursorInfo() then
    ns.PinPickup(pin)
    self.lifted, self.liftFrom = true, index
  end
  GameTooltip:Hide()
end

function Pocket:Drop()
  local from = self.moving
  self.moving = nil
  if not from then return end
  local b = self.slots[from]
  if b then ns.SetSlotHighlight(b, false) end
  if ns.ItemSound then ns.ItemSound("drop", b and b.pkBag, b and b.pkSlot) end
  -- A lifted item belongs to the game now: over a cell PinFromCursor takes it, over the bar
  -- PlaceAction writes the action, over a bag slot the container moves it. The pins are references,
  -- so whatever is still held once those handlers have run was dropped on empty UI and goes back
  -- where it came from -- a frame later, because this may run before the receiver.
  if self.lifted then
    -- The flags survive the frame on purpose: PinFromCursor reads the source seat and may be called
    -- after this. By the next frame the receiver has had its say, so anything still on the cursor
    -- was dropped on empty UI, or on a bar that would not take it, and goes back to its slot.
    C_Timer.After(0, function()
      if CursorHasItem() then ClearCursor() end
      Pocket.lifted, Pocket.liftFrom = nil, nil
      later()
    end)
    return
  end
  local list = self:List()
  for i = 1, (self.max or 0) do
    local c = self.catchers[i]
    if i ~= from and c and c:IsShown() and c:IsMouseOver() then
      list[from], list[i] = list[i], list[from]
      later(true)
      break
    end
  end
end

function Pocket:PinFromCursor(index)
  -- A drop of a pin this strip itself lifted is a move, not a new pin: the two seats trade the pins
  -- they already hold, untouched. Rebuilding the pin from the cursor's link would normalise it -- a
  -- gear copy loses the enchant, the gems and the upgrade ids it was pinned by, a plain id comes back
  -- as a full stub whose key no longer matches the one stored -- and the rebuilt pin would then stand
  -- beside the stored one on the same id, one of the two with no slot behind it, a ghost.
  local from = self.liftFrom
  if from then
    if GetCursorInfo() then ClearCursor() end
    if from ~= index then
      local list = self:List()
      list[from], list[index] = list[index], list[from]
      keyDirty = true
      later(true)
    end
    return
  end
  local kind, a, link = GetCursorInfo()
  if kind ~= "item" then return end
  local id = tonumber(a)
  if not id and link then id = tonumber(link:match("item:(%d+)")) end
  if not id then return end
  ClearCursor()
  local pin = ns.PinFor(id, link)
  if ns.ItemSound then ns.ItemSound("drop", locate(pin)) end
  -- A pin lifted out of this strip comes back as an item on the cursor, so this is also where a drag
  -- across the strip reorders when the lift could not say where it started; the item is matched by
  -- key and the two seats trade places, instead of the drop overwriting the neighbour.
  local list, src, key = self:List(), nil, ns.ItemKey(pin)
  if key then
    for i = 1, (self.max or 0) do
      if i ~= index and list[i] and ns.ItemKey(list[i]) == key then src = i break end
    end
  end
  -- The same copy can come back as a different link: the bonus ids move on an upgrade, and a bound
  -- piece carries its owner's guid in a tail the key never sees. The stem tells that apart from
  -- another enchant, another gem or another suffix, so a drop of the same stem moves the stored pin
  -- instead of standing beside it -- the stored one is the spelling the owner pinned.
  local plainMove = false
  if not src and type(pin) ~= "number" then
    local stem = ns.ItemStem(pin)
    if stem then
      for i = 1, (self.max or 0) do
        local own = list[i]
        if i ~= index and own and ns.ItemStem(own) == stem then
          src, plainMove = i, true
          break
        end
      end
    end
  end
  -- A pin that is a bare id means "any copy of this item", so a drop of that id is that pin and moves
  -- it, whatever the cursor's link spells -- a typed-in id against a full stub, or a stub whose
  -- upgrade ids moved under it. An exact pin is a different matter: it names one copy, and a link
  -- that does not match it is another copy the drop is pinning in its place, so it is left alone --
  -- unless the link names no copy at all. Every enchant, gem and bonus id in it is then zero, which
  -- is what the client hands back for a worn piece it cannot take exactly, and taking that link as
  -- the new pin would flatten an enchanted ring to its bare id. The exact pin is moved instead.
  if not src and type(pin) == "number" then
    for i = 1, (self.max or 0) do
      local own = list[i]
      if i ~= index and own and ns.ItemStubID(own) == pin then src = i break end
    end
  elseif not src and ns.ItemPlain(pin) then
    local want = ns.ItemStubID(pin)
    for i = 1, (self.max or 0) do
      local own = list[i]
      if i ~= index and own and ns.ItemStubID(own) == want and not ns.ItemPlain(own) then
        src, plainMove = i, true
        break
      end
    end
  end
  if src then
    if plainMove then
      list[index], list[src] = list[src], nil
    else
      list[src], list[index] = list[index], list[src]
    end
    keyDirty = true
    later(true)
  elseif not (type(pin) == "number" and ns.GearItem(pin)) then
    -- A bare id is the whole pin for a stackable, but it names no copy of gear -- the same rule
    -- refuses a typed id. A drop that could not carry a link, the client answering a worn copy by
    -- id alone, must not flatten the pin it was lifted from into an id: nothing is pinned at all.
    self:Set(index, pin)
  end
end

function Pocket:DropID(id)
  id = tonumber(id)
  if not id then return false end
  local list = self:List()
  for i = 1, self:Count() do
    if ns.ItemStubID(list[i]) == id then
      self:Set(i, nil)
      if self.picksFrame and self.picksFrame:IsShown() then self:PaintPicksSoon() end
      return true
    end
  end
  return false
end

function Pocket:AddID(id, pin)
  id = tonumber(id)
  if not id then return false end
  if not pin and ns.GearItem(id) then
    print("|cffd9a85fWarpee|r |cffffffff"
      .. (ns.L["Gear is pinned by dragging it or pasting its link, a bare id cannot tell one copy from another."] or "") .. "|r")
    return false
  end
  local list = self:List()
  local n = self:Count()
  for i = 1, n do
    if ns.ItemStubID(list[i]) == id then return false end
  end
  for i = 1, n do
    if not list[i] then
      if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
      self:Set(i, pin or id)
      if self.picksFrame and self.picksFrame:IsShown() then self:PaintPicksSoon() end
      C_Timer.After(0.4, function() Pocket:Refresh() end)
      return true
    end
  end
  return false
end

function Pocket:AddByText(text)
  local s = tostring(text or "")
  local link = s:match("|H(item:[^|]+)|h") or s:match("^(item:[^|%s]+)")
  local id = tonumber(s:match("item:(%d+)")) or tonumber(s:match("%d+"))
  if not id then return end
  local get = C_Item and C_Item.GetItemInfoInstant
  if get and not get(id) then return end
  self:AddID(id, link and ns.PinFor(id, link) or nil)
end

function Pocket:Cooldowns()
  if not (self.frame and self.frame:IsShown()) then return end
  for i = 1, (self.max or 0) do
    local b = self.slots[i]
    if b and b.link and b.holder:IsVisible() then ns.UpdateCooldown(b) end
  end
  for i = 1, (self.recMax or 0) do
    local b = self.recSlots[i]
    if b and b.link and b.holder:IsVisible() then ns.UpdateCooldown(b) end
  end
end

-- The Popular popup. It is a window of its own -- the favorites face stands beside the bags, not over the
-- pocket -- and it is built here rather than inside Build so it exists whether the pocket's window does or
-- not: the favorites row's Add fills the bags' list, and a pocket switched off in the settings is never
-- built at all, which left that Add opening nothing. Made once, on the first ask either way.
function Pocket:BuildPicksFrame()
  if self.picksFrame then return self.picksFrame end
  local picks = CreateFrame("Frame", "WarpeePocketPicks", UIParent, "BackdropTemplate")
  Theme:Panel(picks, "bg", "stroke")
  Theme:Window(picks)
  picks:SetFrameStrata("HIGH")
  picks:SetClampedToScreen(true)
  picks:EnableMouse(true)
  picks:Hide()
  ns.EscClose(picks)
  -- The popup is a window of its own, and the favorites face stands beside the bags rather than over the
  -- pocket: it needs the same screen-grid pass the pocket's window takes, or its border and cells land between
  -- pixels whenever the bags are not on the grid themselves.
  ns.PixelJob(picks, function(s) ns.AlignToScreen(s) end, "align")
  -- Every way out of this popup -- its cross, Esc, the favorites section hiding, the pocket closing -- ends
  -- the same way, with the frame hidden, so the release of the pocket hangs on that one event instead of on
  -- each path that can close it.
  picks:HookScript("OnHide", function() if ns.Pocket then ns.Pocket:Unhold(picks) end end)
  self.picksFrame = picks

  local ptitle = Theme:Title(picks, 14, "band")
  ns.LocalText(ptitle, "Popular")
  self.picksTitle = ptitle

  local pclose = ns.CreateGlyphButton(picks, "×", 22)
  -- The cross puts the popup away; it does not flip its face. Toggling from here meant closing the
  -- favorites face -- whose mode is "fav" while the toggle asks for "pocket" -- fell through to the other
  -- branch and reopened the same frame as the pocket's own Popular, so closing one list opened the other.
  pclose:SetScript("OnClick", function() Pocket:ClosePicks() end)
  pclose.wpeIconPaint = function(s)
    local hot = s.wpeHot and not s.offDuty
    ns.TintMarkX(s, hot and "text" or "dim")
  end
  pclose.wpeIconPaint(pclose)
  self.picksClose = pclose


  -- The same id field the category editor's pin entry uses (Core/Widgets.lua): a number box that takes
  -- nothing but digits, with a live preview of the item that id names beside it, so what was typed is seen
  -- to resolve before it lands in the list — the icon and the name, exactly as the pins panel shows
  -- them. Enter adds it and the "+" does the same; a shift-clicked link arrives as its bare id. The
  -- preview gives feedback before the item lands in the grid. Losing focus still empties it, so nothing
  -- typed is left standing when the panel closes.
  local field = ns.CreateIdField(picks, {
    hint = "Add ID",
    height = BOX_H,
    font = FONT - 2,
    smallFont = FONT - 3,
    -- The box commits into the list this face fills: the favorites one takes the id itself, the pocket's
    -- own takes a pin. Read at commit time, so the text always lands in the face the player is looking at.
    onCommit = function(txt)
      if picksMode == "fav" and ns.Fav then ns.Fav:AddByText(txt) else Pocket:AddByText(txt) end
    end,
  })
  self.idField = field
  return picks
end

function Pocket:Build()
  if self.frame then return self.frame end
  local w = CreateFrame("Frame", "WarpeePocket", UIParent, "BackdropTemplate")
  Theme:Panel(w, "bg", "stroke")
  Theme:Window(w, "WarpeePocket")
  w:SetFrameStrata("HIGH")
  -- The pocket had no panel of its own: its cells stood on the window's own paint, while the
  -- cells of the bags stand on one. Same rect, laid out in every pass of the layout.
  local gridBg = Theme:Rect(w, "panel", "BACKGROUND")
  gridBg:SetDrawLayer("BACKGROUND", 1)
  self.gridBg = gridBg
  -- The plate is handed to the theme, which fits and fades it from its own lists.
  Theme:TrackPlate(w, gridBg)
  w:SetClampedToScreen(true)
  w:SetMovable(true)
  w:EnableMouse(true)
  w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", function(s)
    if Pocket:Locked() then return end
    ns.DragMove(s)
  end)
  w:SetScript("OnDragStop", function(s)
    if not s.wpeMoving then return end
    s.wpeMoving = nil
    s:StopMovingOrSizing()
    ns.Rebase(s, "pocketPos", "CENTER")
    ns.SeamDrop(s)
    -- The seam has had its say: either the pocket is standing on a window, and that is now its dock, or it
    -- was let go in open air and it is the player's own piece of screen again.
    if ns.PocketDockFromSeam then ns.PocketDockFromSeam() end
  end)
  ns.EscClose(w)
  ns.PixelJob(w, function(s) ns.AlignToScreen(s) end, "align")

  local title = Theme:Title(w, 14, "band")
  self.title = title
  paintTitle()

  local close = ns.CreateGlyphButton(w, "×")
  close:SetScript("OnClick", function() Pocket:Close() end)
  close.wpeIconPaint = function(s)
    local hot = s.wpeHot and not s.offDuty
    ns.TintMarkX(s, hot and "text" or "dim")
  end
  close.wpeIconPaint(close)
  self.closeBtn = close

  -- The cog that opens the settings: the shared helper the bags and the bank use, so the art, the ink
  -- and the tip key are one. It stands second from the right, between the cross and the lock.
  local gear = ns.GearButton(w, close)
  self.gearBtn = gear

  local plus = ns.CreateGlyphButton(w, "+")
  plus:SetScript("OnClick", function() Pocket:TogglePicks() end)
  ns.AddTip(plus, "Popular", "top")
  plus.wpeMarkW = 2
  plus.wpeIconPaint = function(s)
    local hot = s.wpeHot and not s.offDuty
    ns.TintMarkX(s, hot and "text" or "dim")
  end
  plus.wpeIconPaint(plus)
  ns.FitMarkPlus(plus)
  self.plusBtn = plus

  -- The lock is drawn in code, like the X and the plus, and carries its own ground. State is shown by
  -- the shape of the shackle, not by colour: closed = locked, open (the shackle hinged up on the left,
  -- the universal open-padlock) = unlocked. The glyph keeps the row's own ink in both states (dim at
  -- rest, text under the pointer) with no accent, so nothing in the row jumps. wpeLockHinge tells the
  -- fit to reserve headroom for the lift in both states, so the body never moves when it toggles;
  -- wpeLockOpen picks the pose. The paint runs on every hover and on the lock's own setter, so the
  -- pose follows the state even when the window is open and no layout pass runs.
  local lock = ns.CreateGlyphButton(w, "lock")
  lock.wpeLockHinge = true
  lock:SetScript("OnClick", function() Pocket:ToggleLock() end)
  lock.wpeIconPaint = function(s)
    local hot = s.wpeHot and not s.offDuty
    s.wpeLockOpen = not Pocket:Locked()
    ns.TintMarkX(s, hot and "text" or "dim")
    ns.FitMarkLock(s)
  end
  ns.AddTip(lock, function() return ns.L["Lock the pocket"] end, "top")
  self.lockBtn = lock

  -- The same ink as the bags row: the pocket's Recent head is the same caption over the same kind of
  -- cells, and a grey one beside a coloured title read as something switched off.
  local rec = Theme:Label(w, 11, "ink")
  rec:SetJustifyH("LEFT")
  ns.LocalText(rec, "Recent")
  -- The palette's sand, the same ink the bags' list heads and the category captions take: a list name is not
  -- an action, and the accent is left to what the player can press.
  -- The same ink the bags' heads and captions take, kept on the theme and not only set in Layout: the
  -- The pocket has no restyle pass of its own, so a head painted only at layout time would hold the old
  -- theme's sand until the window was reopened.
  Theme:Track(rec, function(s) s:SetTextColor(Theme:C("ink")) end)
  rec:Hide()
  self.recLabel = rec

  local clr = ns.CreateTextButton(w, 10)
  ns.LocalText(clr.Text, "Clear")
  -- Same ink as the bags' own Clear: the action's azure, at full strength, with the off state grey when there
  -- is nothing to clear.
  clr.wpeHeadingInk = true
  clr:SetScript("OnClick", function(s)
    if s.wpeOn and ns.Recent then ns.Recent:Wipe() end
  end)
  clr:Hide()
  self.recWipe = clr

  -- One accent under the whole Recent block instead of a mark on every cell: two rows of marks read as
  -- a ladder of stripes down the window, and the block is what they were meant to distinguish. The colour
  -- is painted here as well as tracked: a window built after the theme's last pass would otherwise keep
  -- the white it was born with until something asked for a restyle.
  local recLine = w:CreateTexture(nil, "ARTWORK", nil, 5)
  recLine:SetColorTexture(Theme:C("accent"))
  Theme:Track(recLine, function(t) t:SetColorTexture(Theme:C("accent")) end)
  recLine:Hide()
  self.recLine = recLine

  self:BuildPicksFrame()


  w:Hide()
  self.frame = w
  if ns.Theme and ns.Theme.ApplyWindowAlpha then ns.Theme:ApplyWindowAlpha() end
  return w
end

-- Every cell is a container slot button, so all of them are built here, out of combat,
-- and a redraw only moves and re-ids them after that. A button made during a fight is
-- tainted for good, and the overlay above it cannot be configured then either.
function Pocket:Warm()
  if not self:Enabled() then return end
  local w = self:Build()
  if InCombatLockdown() then self.cold = true; return end
  local n = self:Count()
  for i = 1, n do
    if not self.slots[i] then
      local b = ns.CreateBagItemButton(w)
      b:RegisterForClicks(unpack(ns.CLICKS_USE))
      b:RegisterForDrag()
      b.wpeClicks, b.wpeLockable, b.wpeTotal = ns.CLICKS_USE, nil, true
      b.holder:Hide()
      self.slots[i] = b
    end
    if not self.ghosts[i] then
      local g = ns.PinGhost(w)
      ns.ShowMark(g, false)
      g:Hide()
      self.ghosts[i] = g
    end
    if not self.catchers[i] then
      local c = makeCatcher(w, i)
      c:Hide()
      self.catchers[i] = c
    end
  end
  local m = self:RecentCount()
  for i = 1, m do
    if not self.recSlots[i] then
      -- The same cells the bag row draws, and the pocket had them a button short of
      -- it: the factory registers both mouse buttons and the drag, and this row wants
      -- all three now that the cell answers for itself.
      local b = ns.CreateBagItemButton(w)
      b.wpeClicks, b.wpeLockable, b.wpeTotal = ns.CLICKS_SLOT, nil, nil
      b.wpeNoNew, b.wpeNoReagent = true, true
      b.holder:Hide()
      self.recSlots[i] = b
    end
    if not self.recGhosts[i] then
      -- No per-cell accent here: the block wears one line under itself (Layout), because a mark on
      -- every cell turned into a ladder of stripes as soon as the pocket held two rows.
      local g = ns.SlotGhost(w)
      ns.ShowMark(g, false)
      g.icon:Hide()
      g:Hide()
      self.recGhosts[i] = g
    end
  end
  self.cold = nil
  self.warmed = math.max(self.warmed or 0, n)
  self.recWarmed = math.max(self.recWarmed or 0, m)
end

function Pocket:Flush()
  if not self.cold or InCombatLockdown() then return end
  self:Warm()
  self:Refresh()
end

function Pocket:ApplySearch()
  if not (self.frame and self.frame:IsShown()) then return end
  local bags = ns.Bags
  if not (bags and bags.ApplyToButton) then return end
  local filters = bags.frame and bags.frame:IsShown() and not bags.snap and bags.filters or nil
  for _, slots in ipairs({ self.slots, self.recSlots }) do
    for _, b in ipairs(slots) do
      if b.pkBag and b.holder:IsShown() then bags:ApplyToButton(b, filters, true) end
    end
  end
  local alpha = (filters and not filters.empty) and 0.20 or 1
  for _, ghosts in ipairs({ self.ghosts, self.recGhosts }) do
    for _, g in ipairs(ghosts) do
      if g:IsShown() then g:SetAlpha(alpha) end
    end
  end
end

-- What the pocket's picture is made of, as one string: the slots it is cut into, the size and face it draws them
-- at, and the density the client's pixel scale gives it. Nothing about what is pinned lives in here: a pin that
-- moved, or a bag that changed, raises keyDirty -- Refresh sets it on every bag event even with the window shut,
-- and that is the flag the open reads. The Recent list is in it three times: how many times it has been cleared,
-- since Clear is not a bag event at all; whether the row can still draw a place -- the list keeps a cell past its
-- piece, so that answer, and not the cell's going, is what folds the band (see Features/Recent.lua, Rec:Holds);
-- and how many times the row has been packed, since a place that closed up is a different picture with the same
-- cells in it (see Features/Recent.lua, Rec:Pack); and whether the row is switched on for the pocket at all,
-- since the switch shows or hides the caption, cells and strip without any bag or list moving.
function Pocket:LayoutSig()
  local Bags = ns.Bags
  local d = ns.Density(pocketSize())
  local R = ns.Recent
  return table.concat({
    tostring(self:Cols()), tostring(self:Rows()),
    tostring(self:RecentRows()), tostring(self:RecentCount()),
    tostring(ns.PocketIconSize()), tostring(Bags and Bags.gap or ""),
    tostring(Bags and Bags.styleGen or 0), tostring(ns.Fonts:Current()),
    tostring(d.pocketPad), tostring(d.font), tostring(d.labelH),
    tostring(self:PlayerLevel()),
    tostring(self.frame and self.frame:GetEffectiveScale() or 0),
    tostring(R and R.listGen or 0),
    tostring((R and R.Holds and R:Holds()) and true or false),
    tostring(R and R.orderGen or 0),
    tostring((R and R.PocketOn and R:PocketOn()) and true or false),
  }, ":")
end

-- The same question the bag window asks on every open, in this window's own terms: a picture that is already right
-- only has to be shown. What goes stale between one open and the next is the shape of it -- rows, columns, size,
-- face, density, the picker's level -- or the content, and the content has its own flag: keyDirty, which a bag
-- event raises even while the window is shut. A pool never warmed, or a bag with no cell to draw into, still takes
-- the full pass. Layout writes openSig on its way out, so a warm open is one string compare and a show.
function Pocket:NeedsLayout()
  if not (self.frame and self.openSig) then return true end
  if self.cold then return true end
  if keyDirty then
    -- A bag event is not a change of picture. With every pin proven to still sit in the slot the last
    -- pass drew it in, this open stands as it stood, and the cells answer for their own facts in Resume
    -- -- a merged stack moves a badge, and that paint reads the slot without placing anything.
    -- A written pin list is a change of picture itself: a cleared cell has to be taken down and an added
    -- one placed, whatever the pins left prove about the slots they sat in.
    if listDirty or wornDirty or not recentHolds() or not (indexFresh() or pinsHold()) then return true end
    indexHeld()
  end
  local n, m = self:Cols() * self:Rows(), self:RecentCount()
  if (self.warmed or 0) < n or (self.recWarmed or 0) < m then return true end
  return self.openSig ~= self:LayoutSig()
end

-- Draw the new-item glow on the pinned cells that carry a slot: the glow is the one badge that moves
-- without a paint, so a changed flag has to be handed to the cells directly. Hidden, the open asks again.
function Pocket:RefreshNewItems()
  if not (self.frame and self.frame:IsShown()) then self.openNew = true; return end
  for i = 1, (self.max or 0) do
    local b = self.slots[i]
    if b and b.holder and b.holder:IsShown() then ns.SyncNewItem(b) end
  end
end

-- A warm open: every cell still holds the piece it was given and stands where it stood, so the picture is already
-- right and only has to be shown. The two passes that run on a clock of their own are asked again -- a cooldown
-- that started while the window was shut, a search that dims a cell -- and neither of them places anything.
function Pocket:Resume()
  -- The picture stands, but the cells still read their item. A stack merged or split while the window was
  -- shut moves the count badge, a quest taken moves the marker, a piece repaired moves the durability --
  -- and none of them moves a cell. The paint is the cell's own guard, so a cell whose facts did not move
  -- costs one early return, and this is what lets the open skip the pass that places everything.
  --
  -- One guard over the whole loop: the cells are read only when the bag or an answer really moved since the
  -- last paint. A merge arrives with a bag event, a dropped answer with a new verdict generation, and the
  -- open-and-shut the player repeats a hundred times a session moves neither -- so it paints nothing. A
  -- vendor mark or lock clears every cell's cached link and moves the paint generation, and that repaint has
  -- to reach the pocket as well even though no bag event arrived.
  if self.openNew then
    self.openNew = nil
    for i = 1, (self.max or 0) do
      local b = self.slots[i]
      if b and b.holder and b.holder:IsShown() then ns.SyncNewItem(b) end
    end
  end
  if self.openLocks then
    for key in pairs(self.openLocks) do
      local bag, slot = math.floor(key / 1000), key % 1000
      for _, pool in ipairs({ self.slots, self.recSlots }) do
        for _, b in pairs(pool) do
          if b and b.pkBag == bag and b.pkSlot == slot then ns.UpdateItemLock(b) end
        end
      end
    end
    self.openLocks = nil
  end
  local gen, tick, paint = ns.VerdictGen or 0, ns.VerdictTick or 0, ns.PaintGen or 0
  local links = self.paintLinks
  local all = self.paintDirty or self.paintStamp ~= bagStamp or self.paintGen ~= gen
              or self.paintTick ~= tick or self.paintLink ~= paint
  if links or all then
    local force = self.paintForce
    self.paintLinks, self.paintDirty, self.paintForce = nil, nil, nil
    local R = ns.Recent
    local feed = (R and R.Feed) and R:Feed(self:RecentCount()) or nil
    for i = 1, (self.max or 0) do
      local b = self.slots[i]
      if b and b.holder and b.holder:IsShown() then
        local hit = all
        if not hit then
          local link = b.link
          hit = link and links[link]
          if hit then b.link = nil end
        end
        if hit then ns.UpdateItemButton(b, force) end
      end
    end
    for i = 1, (self.recMax or 0) do
      local b = self.recSlots[i]
      if b and b.holder and b.holder:IsShown() then
        local hit = all
        if not hit then
          local link = b.link
          hit = link and links[link]
          if hit then b.link = nil end
        end
        if hit then
          -- A Recent cell wears how much of its piece has arrived since it was listed: the count is read
          -- from the row again before the paint, or the cell's guard kept the old badge after a use.
          if feed and R and R.Got then b.wpeForce = R:Got(feed[i]) end
          ns.UpdateItemButton(b, force)
        end
      end
    end
    if all then
      self.paintStamp, self.paintGen, self.paintTick, self.paintLink = bagStamp, gen, tick, paint
    end
  end
  self:Cooldowns()
  self:ApplySearch()
end

function Pocket:Layout()
  local w = self.frame
  if not w then return end
  applyDensity()
  local Bags = ns.Bags
  local size, gap, step = ns.GridMetrics(w, ns.PocketIconSize(), Bags and Bags.gap or 4)
  local cols, rows = self:Cols(), self:Rows()
  local recRows, recCount = self:RecentRows(), self:RecentCount()
  local n = cols * rows
  if (self.warmed or 0) < n or (self.recWarmed or 0) < recCount then self:Warm() end
  -- Every cell, ghost and catcher is placed on every pass, and one open runs three of them while the bag
  -- events land. A cell that is put back where it already stands still makes the client resolve that anchor
  -- again, and the Show that follows pays for it -- a Show with nothing to re-anchor is cheap, the same Show
  -- after a placement is not (see ns.PlaceRect). So the rectangle each frame was last given is kept and a
  -- repeat is The pixel unit is part of the signature because SnapPoint divides by it: the same numbers at
  -- another scale are another rectangle, and a scale change has to go through. The window's own move is not
  -- in it: a cell hangs off the window's own corner and rides with it without being placed again.
  local unit = ns.PixelUnit(w)
  local function seat(f, px, py, cellSize, box)
    if not f then return end
    local sig = ("%.5f|%.2f|%.2f|%.2f"):format(unit, px, py, cellSize)
    if f.wpeSeatSig == sig then return end
    f.wpeSeatSig = sig
    if box then ns.SnapBox(f, cellSize, cellSize) else ns.SnapSize(f, cellSize, cellSize) end
    f:ClearAllPoints()
    ns.SnapPoint(f, "TOPLEFT", w, "TOPLEFT", px, -py)
  end
  local band = Theme:HeaderBand(w, BAND)
  local head = band and (band + 6) or (30 + Theme:TopInset())
  local mid = (band or head) / 2 + Theme:TitleDrop() + Theme:ContentPad("top")
  head = head + Theme:ContentPad("top")
  local path = ns.Fonts:Current()
  self.title:SetFont(path, FONT - 1, ns.OutlineFlags())
  paintTitle()
  self.title:ClearAllPoints()
  ns.SnapPoint(self.title, "LEFT", w, "TOPLEFT", PAD, -mid)
  local hb = math.min(ns.Density(pocketSize()).pocketBand - 4, 24)
  sizeGlyph(self.closeBtn, hb)
  sizeGlyph(self.gearBtn, hb)
  sizeGlyph(self.lockBtn, hb)
  sizeGlyph(self.plusBtn, hb)
  -- The row hangs off its top edges, the way the bags' and the bank's header rows do. A glyph box can
  -- come out an odd count of physical pixels at a fractional ui scale (22 ui units are 23 pixels at 0.74),
  -- and a middle sitting on the pixel grid puts the two one pixel borders on either side of a pixel
  -- boundary, so one side renders thinner or drops out. With the top edge on the grid and a height of
  -- whole pixels, both borders keep a full pixel.
  local glyphH = self.closeBtn.wpeSetH or self.closeBtn:GetHeight() or hb
  local btnTop = mid + HEAD_DROP - glyphH / 2
  self.closeBtn:ClearAllPoints()
  ns.SnapPoint(self.closeBtn, "TOPRIGHT", w, "TOPRIGHT", -(6 + Theme:ContentPad("side")), -btnTop)
  -- The row is the close, the cog, the lock and the plus: the cog stands second from the right, on the
  -- cross's own chain, and the other two keep their places left of it.
  self.gearBtn:ClearAllPoints()
  ns.SnapPoint(self.gearBtn, "TOPRIGHT", self.closeBtn, "TOPLEFT", -4, 0)
  local rightBtn = self.gearBtn
  -- The lock sits between the close and the plus, so the plus keeps the outermost slot it has
  -- always had and the new button is the one that moves in.
  if self.lockBtn then
    self.lockBtn:ClearAllPoints()
    ns.SnapPoint(self.lockBtn, "TOPRIGHT", rightBtn, "TOPLEFT", -4, 0)
    rightBtn = self.lockBtn
    -- The lock's state is an accent underline the paint shows or hides, so the flip only has to ask for
    -- the repaint -- sizeGlyph above repaints on a size change alone and would leave the mark wearing the
    -- old state otherwise.
    self.lockBtn:Repaint()
    self.lockBtn:Show()
  end
  if self.plusBtn then
    self.plusBtn:ClearAllPoints()
    ns.SnapPoint(self.plusBtn, "TOPRIGHT", rightBtn, "TOPLEFT", -4, 0)
    rightBtn = self.plusBtn
  end

  local gen = ((Bags and Bags.styleGen) or 0) .. ":" .. tostring(path) .. ":" .. size
  -- Only drop a cell's cached link when the style generation moved (theme/font/size/badge change), the
  -- way Favorites and Recent gate it. Without this the loops below cleared b.link every pass, so
  -- UpdateItemButton's early return (b.link == link and ...) never held and every live cell repainted in
  -- full on every Layout -- and Layout runs on each bag event while the pocket is open.
  local repaint = self.paintKey ~= gen
  self.paintKey = gen
  local force, syncNew = self.paintForce, self.openNew
  self.openNew = nil

  local R = ns.Recent
  local recOn = (R and R:PocketOn()) and true or false
  local y = head
  if recOn then
    self.recLabel:SetFont(path, ns.HeadSize(FONT - 4), ns.OutlineFlags())
    -- The bags' own caption ink, the palette's sand, so the pocket's head matches the window's list heads.
    self.recLabel:SetTextColor(Theme:C("ink"))
    self.recLabel:ClearAllPoints()
    ns.SnapPoint(self.recLabel, "TOPLEFT", w, "TOPLEFT", PAD, -y)
    self.recLabel:Show()
    local capY = y
    y = y + LABEL_H + LABEL_GAP
    local feed = R:Feed(recCount)
    -- A list with nothing in it gives back the rows it was holding: the caption keeps its own line and the
    -- gap it would keep over its cells, so it stands one gap over the accent strip, and the pins below come
    -- up to it. That is the bare band Favorites keeps over the sections (see Features/Favorites.lua): an empty
    -- row with its cells reserved reads as a plate of holes a caption happens to sit over. The first item
    -- brings the rows and the strip back down, so the caption climbs with them -- the shift belongs to an
    -- arrival, not to an open on an empty list. Counted by the question the bags' band asks (Features/Recent.lua,
    -- Rec:Draws): an id the list keeps after its piece has gone is drawn by neither window, and reading the
    -- ids alone is what kept this band standing after the bags' had folded.
    local filled = 0
    for i = 1, recCount do if R:Draws(feed[i]) then filled = filled + 1 end end
    self.recBare = (filled == 0) or nil
    self.recWipe.Text:SetFont(path, ns.HeadSize(FONT - 5), ns.OutlineFlags())
    self.recWipe:SetSize(math.ceil(self.recWipe.Text:GetStringWidth()) + 8, LABEL_H)
    self.recWipe:ClearAllPoints()
    ns.SnapPoint(self.recWipe, "TOPLEFT", w, "TOPLEFT",
                 PAD + math.ceil(self.recLabel:GetStringWidth()) + 10, -capY)
    self.recWipe:SetOn(filled > 0)
    self.recWipe:Show()
    for i = 1, math.max(recCount, self.recMax or 0) do
      local b, g = self.recSlots[i], self.recGhosts[i]
      if b then b.wpeCell = size end
      if g then g.wpeCell = size end
      local id = (i <= recCount) and feed[i] or nil
      local px, py = Layout.Point(i, cols, PAD, y, step)
      local bag, slot = R:Where(id)
      if id and bag and not b then self.cold = true end
      local live = (id and bag and b) and true or false
      if live then
        if b.pkBag ~= bag or b.pkSlot ~= slot then
          b.pkBag, b.pkSlot, b.wpeBagID = bag, slot, bag
          b.holder:SetID(bag)
          b:SetID(slot)
          -- The hand-off drops nothing: the key inside the paint reads the new slot and answers for it
          -- (see Features/Favorites.lua).
        end
        local h = b.holder
        seat(h, px, py, size)
        h:Show(); b:Show()
        b.wpeForce = R:Got(id)
        if repaint then
          b.link = nil
        end
        ns.UpdateItemButton(b, force)
        if g then g:Hide() end
      else
        if b then b.holder:Hide(); b.pkBag, b.wpeForce = nil, nil end
        -- An empty place is nothing here, the way it is in the bags' row: only what the list holds is
        -- drawn, so a Recent with two items is two cells and not a rack of plates counting out the
        -- window's columns. The strip under the block already says where the row ends.
        if g then g:Hide() end
      end
    end
    self.recMax = recCount
    -- The block's own foot: with nothing in the list the cells row is simply not there, and the strip takes
    -- its place under the caption. Both branches measure from the caption's line, so the two cannot drift.
    local blockBottom = y + (self.recBare and 0 or Layout.GridHeight(recRows, step, size))
    local line = self.recLine
    if line then
      ns.PixelLine(line, SEP_H)
      line:ClearAllPoints()
      ns.SnapPoint(line, "TOPLEFT", w, "TOPLEFT", PAD, -(blockBottom + SEP_GAP))
      ns.SnapPoint(line, "TOPRIGHT", w, "TOPRIGHT", -PAD, -(blockBottom + SEP_GAP))
      line:Show()
    end
    y = blockBottom + SPLIT
  else
    self.recLabel:Hide()
    self.recWipe:Hide()
    if self.recLine then self.recLine:Hide() end
    for i = 1, (self.recMax or 0) do
      local b, g = self.recSlots[i], self.recGhosts[i]
      if b then b.holder:Hide(); b.pkBag, b.wpeForce = nil, nil end
      if g then g:Hide() end
    end
  end

  -- The scan runs before the loop reads the list, not inside the first locate: an
  -- adoption rewrites a stale pin in place, and the entry read before the scan would
  -- paint the old item string for a cycle.
  scan()
  local list = self:List()
  local gridTop = y
  local seen = {}
  for i = 1, math.max(n, self.max or 0) do
    local b, g, c = self.slots[i], self.ghosts[i], self.catchers[i]
    if i > n then
      if b then b.holder:Hide() end
      if g then g:Hide() end
      if c then c:Hide() end
    else
      local pin = list[i]
      local key = pin and ns.ItemKey(pin)
      if key and seen[key] then list[i], pin, key = nil, nil, nil end
      if key then seen[key] = true end
      local px, py = Layout.Point(i, cols, PAD, gridTop, step)
      -- The badges of this window are measured against its own cell. The pocket has a size of
      -- its own and its cells belong to no view the badge reader could ask, so without this a
      -- pocket set to another size would draw its badges at the bags' measure.
      if b then b.wpeCell = size end
      if g then g.wpeCell = size end
      local bag, slot = locate(pin)
      if bag and not b then self.cold = true end
      local live = (bag and b) and true or false
      if live and (b.pkBag ~= bag or b.pkSlot ~= slot) then
        b.pkBag, b.pkSlot, b.wpeBagID = bag, slot, bag
        b.holder:SetID(bag)
        b:SetID(slot)
      end
      if live then
        local h = b.holder
        seat(h, px, py, size)
        h:Show(); b:Show()
        if repaint then
          b.link = nil
        end
        ns.UpdateItemButton(b, force)
        if syncNew then ns.SyncNewItem(b) end
        if g then g:Hide() end
      else
        if b then b.holder:Hide(); b.pkBag = nil end
        if g then
          seat(g, px, py, size, true)
          ns.PaintPin(g, pin, pins)
          g:Show()
        end
      end
      if c then
        seat(c, px, py, size, true)
        c.wpeLockable = live or nil
        c:Show()
      end
    end
  end
  self.max = n
  self:ApplySearch()
  self:Cooldowns()
  local foot = gridTop + Layout.GridHeight(rows, step, size) + BOX_GAP
  -- The plate runs the whole window, the band under the arrows included, and stops only under a
  -- skin's own header (Theme:FitPlate).
  Theme:FitPlate(self.gridBg, w)
  -- The window ends under the last row: six points of its own air, then the theme's bottom pad. There used to
  -- be a whole band down here for the four arrows that stepped the frame a pixel at a time, and the frame did
  -- not need them: its own body is dragged on a left button, clamped to the screen and rebased on the drop, so
  -- the arrows only repeated the drag and the band they stood in kept the window taller than what it drew.
  ns.SnapSize(w, Layout.WindowWidth(PAD, cols, step, gap), foot + 6 + Theme:ContentPad("bottom"))
  ns.AlignToScreen(w)
  -- Its own height is half of what a dock decides (a pocket above or below a window, a pocket beside one
  -- and lined up on an edge), so a docked pocket is put back on its seam once this pass has given it the
  -- size it will be drawn at.
  if ns.PocketDockPlace then ns.PocketDockPlace(w) end
  local free = 0
  if rightBtn and rightBtn.GetLeft then
    local rl, wl = rightBtn:GetLeft(), w:GetLeft()
    if rl and wl then free = rl - wl - PAD - 4 end
  end
  self.title:SetShown(free <= 0 or self.title:GetStringWidth() <= free)
  -- The pin map is rebuilt here when the pass placed nothing that would have asked for it: a pocket with no
  -- pins and nothing in Recent walks neither loop, so scan never ran and keyDirty stood for good -- which made
  -- every open after any bag event a full pass. One walk of the pin list buys the warm path back.
  scan()
  -- The picture just built is the one a warm open compares against: the signature is written here, by the pass
  -- that laid every cell out, and never by Resume -- which places nothing and so has nothing to vouch for. The
  -- paint marks go with it: this pass repainted every live cell, so a Resume under the same bag has nothing
  -- left to read.
  self.openSig = self:LayoutSig()
  self.paintStamp, self.paintGen, self.paintTick, self.paintLink =
    bagStamp, ns.VerdictGen or 0, ns.VerdictTick or 0, ns.PaintGen or 0
  self.paintDirty, self.paintLinks, self.paintForce, self.openNew, self.openLocks = nil, nil, nil, nil, nil
  ns.SnapWindowSoon(w)
end

-- The cells of the Popular popup, built the first time the popup opens rather than with the pocket. Sixty-four
-- backdrop buttons with their edges, tints, textures and scripts are the most expensive thing the pocket ever
-- built, and they were built for a window a player may never press "+" on: the pocket's own first open paid for
-- a list that was not on the screen. The popup's frame, title, cross and id box still come with the pocket, so
-- the popup's first open is this loop and nothing else -- which is also why it is worth measuring apart.
function Pocket:BuildPicks()
  if self.pickBtns then return end
  local picks = self.picksFrame
  if not picks then return end
  self.pickBtns = {}
  for i = 1, PICK_MAX do
    local b = CreateFrame("Button", nil, picks, "BackdropTemplate")
    ns.PixelBackdrop(b)
    ns.SetBg(b, Theme:C("slot"))
    ns.SetEdge(b, Theme:C("emptyLine"))
    local function pickBorder(s)
      ns.SetEdge(s, Theme:C(s.wpePinned and "accent" or "emptyLine"))
    end
    Theme:Track(b, function(s)
      ns.SetBg(s, Theme:C("slot"))
      pickBorder(s)
    end)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnEnter", function(s)
      ns.SetBg(s, Theme:C("panelHi"))
      ns.SetEdge(s, Theme:C("accent"))
      GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
      if s.wpeID then
        GameTooltip:SetItemByID(s.wpeID)
        if s.wpePinned and picksMode ~= "fav" then
          GameTooltip:AddLine(ns.TipInk(ns.L["Already in the pocket"], 0.9, 0.9, 0.9), 0.9, 0.9, 0.9, true)
        end
      end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(s)
      ns.SetBg(s, Theme:C("slot"))
      pickBorder(s)
      GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function(s)
      if not s.wpeID then return end
      if picksMode == "fav" then
        -- In the favorites face of the popup a cell is a mark that is either there or not, so a click
        -- takes it away as readily as it puts it in; the cell repaints from the list, not from the click.
        if ns.Fav then ns.Fav:ToggleID(s.wpeID) end
        return
      end
      if s.wpePinned then
        Pocket:DropID(s.wpeID)
      elseif Pocket:AddID(s.wpeID) then
        if ns.ItemSound then ns.ItemSound("pickup") end
      end
    end)
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetPoint("TOPLEFT", 1, -1)
    ic:SetPoint("BOTTOMRIGHT", -1, 1)
    ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.icon = ic
    local tier = b:CreateTexture(nil, "OVERLAY")
    tier:SetPoint("TOPLEFT", b, "TOPLEFT", -3, 2)
    tier:Hide()
    b.tier = tier
    b:Hide()
    self.pickBtns[i] = b
  end
end

function Pocket:PickPaint()
  local p = self.picksFrame
  if not p then return end
  -- The popup's cells are made by the first paint that needs them, not by the pocket's build.
  self:BuildPicks()
  applyDensity()
  local side = Theme:ContentPad("side")
  local pad = PICK_PAD + side
  local fav = picksMode == "fav"
  local F = ns.Fav
  local list = (not fav) and self:List() or nil
  local ids = self:PickIDs()
  local n = #ids
  local path = ns.Fonts:Current()
  local Bags = ns.Bags
  local size, gap = ns.GridMetrics(self.frame, ns.PocketIconSize(), Bags and Bags.gap or 4)
  local band = Theme:HeaderBand(p, BAND)
  local head = band and (band + 6) or (30 + Theme:TopInset())
  local mid = (band or head) / 2 + Theme:TitleDrop() + Theme:ContentPad("top")
  head = head + Theme:ContentPad("top")
  if self.picksTitle then
    self.picksTitle:SetFont(path, FONT - 1, ns.OutlineFlags())
    self.picksTitle:ClearAllPoints()
    ns.SnapPoint(self.picksTitle, "LEFT", p, "TOPLEFT", pad, -mid)
  end
  if self.picksClose then
    local closeH = math.min(ns.Density(pocketSize()).pocketBand - 4, 24)
    sizeGlyph(self.picksClose, closeH)
    -- Hung off its top edge, like the pocket's own header marks: at a fractional ui scale the box can be
    -- an odd count of physical pixels, and a middle anchor puts its two borders half a pixel off.
    closeH = self.picksClose.wpeSetH or self.picksClose:GetHeight() or closeH
    self.picksClose:ClearAllPoints()
    ns.SnapPoint(self.picksClose, "TOPRIGHT", p, "TOPRIGHT", -(6 + side), -(mid - closeH / 2))
  end
  if self.idField then
    -- The box writes into whichever list the popup is filling, so both faces carry it: the pocket's own
    -- pins in the pocket's face, the bags' Favorites in theirs. `picksMode` decides at commit time, so a
    -- face switched while the box held text still writes where the player can see the result.
    self.idField:SetShown(true)
    -- Density first: the field stands 6 taller than its box, the room the border takes.
    self.idField:SetBoxHeight(BOX_H)
    self.idField:ApplyFont(path, FONT - 2, FONT - 3)
    self.idField:ClearAllPoints()
    ns.SnapPoint(self.idField, "TOPLEFT", p, "TOPLEFT", pad, -head)
    ns.SnapPoint(self.idField, "TOPRIGHT", p, "TOPRIGHT", -pad, -head)
  end
  local gridTop = head + BOX_H + 6 + BOX_GAP
  -- What the list already holds, asked once instead of once per cell: the pocket's face walked its own list for
  -- every cell it drew -- forty-nine cells times a list of forty-nine, on every paint.
  local have
  if not fav then
    have = {}
    local plist = list or {}
    for j = 1, self:Count() do
      local k = ns.ItemStubID(plist[j])
      if k then have[k] = true end
    end
  end
  -- The paint key is everything a cell's face is made of: the id, the taken mark, the size, the face it fills and
  -- the style generation. A cell already wearing that key is left alone -- which is what makes a repaint owed to a
  -- frame cheap, since the frame that answers an item load usually changes nothing on the screen.
  local gen = ((ns.Bags and ns.Bags.styleGen) or 0) .. ":" .. size .. ":" .. (fav and "fav" or "pocket")
  for i = 1, n do
    local id = ids[i]
    local b = self.pickBtns[i]
    b.wpeID = id
    -- Already taken is asked of the list this popup is filling: a cell in the pocket's grid means a pin,
    -- the same cell in the favorites popup means an entry in the bag's section.
    local pinned = false
    if fav then
      if F then pinned = F:HasID(id) end
    else
      pinned = have[id] == true
    end
    -- The icon and the tier are answers the client gives late: an id it has not seen yet answers with the fallback
    -- icon and no tier, and both change after the data arrives. They are read here, before the key, so the answer is
    -- part of what the cell is wearing -- a paint that arrives with the data still redraws the cell, while a paint
    -- that brings nothing new is skipped whole.
    local icon, atlas = ns.PinIcon(id), ns.PinTier(id)
    local key = gen .. ":" .. tostring(id) .. ":" .. (pinned and "1" or "0") .. ":" .. tostring(icon)
      .. ":" .. tostring(atlas)
    if b.wpePaintKey ~= key then
      b.wpePaintKey = key
      b.icon:SetTexture(icon)
      b.wpePinned = pinned
      ns.SetBg(b, Theme:C("slot"))
      ns.SetEdge(b, Theme:C(pinned and "accent" or "emptyLine"))
      b.icon:SetDesaturated(false)
      b.icon:SetAlpha(pinned and 0.55 or 1)
      if atlas then
        b.tier:SetAtlas(atlas, true)
        local w0, h0 = b.tier:GetWidth() or 0, b.tier:GetHeight() or 0
        if w0 > 0 and h0 > 0 then
          local k = size / 37
          b.tier:SetSize(math.max(1, w0 * k), math.max(1, h0 * k))
        end
        b.tier:Show()
      else b.tier:Hide() end
    end
    b:Show()
  end
  for i = n + 1, PICK_MAX do self.pickBtns[i]:Hide() end
  local cols = math.max(1, math.min(PICK_COLS, n))
  local rows = n > 0 and math.ceil(n / cols) or 0
  local step = Layout.Step(size, gap)
  local gridH = rows > 0 and Layout.GridHeight(rows, step, size) or 0
  local pickW = Layout.WindowWidth(PICK_PAD, cols, step, gap)
  ns.SnapSize(p, math.max(pickW, PICK_MINW) + side * 2,
    gridTop + gridH + PICK_PAD + Theme:ContentPad("bottom"))
  for i = 1, n do
    local b = self.pickBtns[i]
    local px, py = Layout.Point(i, cols, pad, gridTop, step)
    -- The seating is skipped as well when the cell already stands there: nothing about it moved, and a
    -- clear-and-anchor on an unchanged spot is a hundred pairs of calls a paint for no picture at all.
    if b.wpePx ~= px or b.wpePy ~= py or b.wpeS ~= size then
      b.wpePx, b.wpePy, b.wpeS = px, py, size
      ns.SnapSize(b, size, size)
      b:ClearAllPoints()
      ns.SnapPoint(b, "TOPLEFT", p, "TOPLEFT", px, -py)
    end
  end
  -- The pocket's own popup hangs off its window's top left; the favorites one stands beside the bags, on the
  -- flank that has room for it, so the grid it fills is never covered by the list that fills it.
  local A = picksAnchor
  local w = (A and A.frame) or self.frame
  if w then
    p:ClearAllPoints()
    if A then
      -- The favorites face stands beside the bags rather than over them, so the grid it fills stays in
      -- sight: SidePlace puts it on the window's flank -- left when there is room, otherwise above, below
      -- or right -- the same call the currency and character pickers make, and its answer depends on the
      -- window and the popup's own size alone. The corner is the fallback for a window with no rect yet,
      -- the one moment SidePlace has nothing to measure.
      if not ns.SidePlace(p, w, "left", "top") then
        ns.SnapPoint(p, "TOPLEFT", w, "TOPLEFT", A.x or 0, -(A.y or 0))
      end
    else
      ns.SnapPoint(p, "TOPRIGHT", w, "TOPLEFT", -6, 0)
    end
  end
  -- Round the placed rect onto the physical pixel grid before the deferred window pass: SidePlace anchors
  -- the popup to the bags' edge, and that edge need not be whole at every ui scale. The move keeps the size,
  -- so the snap below only has to catch what the content adds.
  ns.AlignToScreen(p)
  ns.SnapWindowSoon(p)
end

-- Put whichever face is standing away. Separate from TogglePicks because that one is also the opener: it
-- switches faces when the frame is up in the other mode, which is right for the two "+" buttons and wrong
-- for the cross.
function Pocket:ClosePicks()
  local p = self.picksFrame
  if not p then return end
  p:Hide()
  if self.idField then self.idField.box:ClearFocus() end
end

function Pocket:TogglePicks(mode, frame, x, y)
  -- The popup is built with the pocket's window, and a pocket switched off in the settings never builds
  -- that window: the favorites row's Add fills the bags' own list, so it has to reach the popup with the
  -- pocket out of the picture. Built here on the first ask a window that was never made.
  local p = self.picksFrame or self:BuildPicksFrame()
  if not p then return end
  local want = (mode == "fav") and "fav" or "pocket"
  if p:IsShown() and picksMode == want then
    self:ClosePicks()
    return
  end
  -- A list never stands with the character picker: opening either Popular face, the pocket's own or the
  -- bags' favorites, takes the character list down first. The close sits on the opening path only, so
  -- the press that puts the popup away leaves the picker alone.
  if ns.CharPicker then ns.CharPicker:Close() end
  picksMode = want
  picksAnchor = (want == "fav") and { frame = frame, x = x, y = y } or nil
  self:PickPaint()
  p:Show()
  -- The favorites face is a list standing over the bags, so the pocket steps aside while it is up and comes
  -- back when it closes -- the same rule the currency and character pickers follow, through the same Hold.
  -- The pocket's own face hangs off the pocket, so there it neither hides it nor holds it, and a popup that
  -- was the pocket's and is now the favorites' gives the pocket back on the way.
  if want == "fav" then
    self:Hold(p, ns.Bags and ns.Bags.frame)
  else
    self:Unhold(p)
  end
  for _, id in ipairs(self:PickIDs()) do
    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
  end
end

-- Whether the popup is filling the pocket or the bags' Favorites, so a caller can repaint or close it
-- without keeping its own copy of that state.
function Pocket:PicksMode() return picksMode end
function Pocket:RepaintPicks()
  if self.picksFrame and self.picksFrame:IsShown() then self:PaintPicksSoon() end
end

function Pocket:Soon()
  later()
end

-- Repaint the cells holding one of these links, and no others: a verdict that lands late changes only the
-- red ring on the cells that carry the piece (see ns.PaintVerdicts).
function Pocket:RepaintLinks(links)
  if not links then return 0 end
  local painted = 0
  local bags = ns.Bags
  local filters = bags and bags.frame and bags.frame:IsShown() and not bags.snap and bags.filters or nil
  for _, pool in ipairs({ self.slots, self.recSlots }) do
    for _, b in pairs(pool) do
      local link = b.link
      if link and links[link] and b.holder and b.holder:IsShown() then
        b.link = nil
        if select(2, ns.UpdateItemButton(b)) then painted = painted + 1 end
        if bags and bags.ApplyToButton then bags:ApplyToButton(b, filters, true) end
      end
    end
  end
  return painted
end

-- Repaint every cell off its slot. A bag event is not the only thing a cell shows: an item-level rescale
-- across the timewalking boundary (force, because the guard does not compare that number) or a changed bag
-- total before the delayed update lands. A hidden pocket keeps the mark for its open (Resume).
function Pocket:RepaintCells(force)
  self.paintDirty = true
  if force then self.paintForce = true end
  self:Refresh()
end

function Pocket:Refresh()
  keyDirty = true
  if not (self.frame and self.frame:IsShown()) then return end
  -- Our own drag holds the item itself, and pickup fires BAG_UPDATE_DELAYED at once: a scan taken
  -- then reads the bags without it and paints the pin's cell as a ghost for the rest of the drag.
  -- The item is not gone, it is on the cursor. The drop clears the cursor and asks again -- the
  -- frame-late pass in Drop, and PinFromCursor for a drop on a cell -- so waiting loses nothing.
  if self.lifted and CursorHasItem() then return end
  -- Recent has not run the pass this bag event queued yet: its slots still name where a moved piece sat
  -- before, and painting the row from them would blank its cell and fill it again a moment later. The
  -- pass's own refresh asks the pocket again once the list has the new place.
  local R = ns.Recent
  if R and R.Pending and R:Pending() then
    self:Soon()
    return
  end
  -- The same gate the open reads: a bag event that moved nothing the window draws leaves the picture
  -- standing, and the pass that places every cell is paid only when one really moved. This runs on every
  -- bag event while the window stands, so it is the one place where that pass is worth questioning.
  if self:NeedsLayout() then self:Layout() else self:Resume() end
  if self.picksFrame and self.picksFrame:IsShown() then self:PaintPicksSoon() end
end

function Pocket:Open()
  if not self:Enabled() then return end
  local w = self:Build()
  -- A player's own open outranks a list's hiding: the record goes, and that list may not send it away
  -- again for as long as it stands.
  local h = self.hidden
  self.hidden = nil
  if h then self.exposed = h.by end
  -- Opening the pocket takes the bags' Popular list down: a list never stands with the pocket, and here it is
  -- the player's own window asking for the screen. The close runs after the hold record has been taken, so
  -- releasing it only clears that exposure mark -- Unhold then has no record left to move the pocket with,
  -- and the lines below place the window the way an open always does.
  if self.picksFrame and self.picksFrame:IsShown() and picksMode == "fav" then self:ClosePicks() end
  -- The player's own open is the pocket's turn on the screen: the character list is another list, and
  -- this window takes it down rather than letting the two stand together. The hidden record has already
  -- been consumed above, so the picker's own release only clears the exposure mark.
  if ns.CharPicker then ns.CharPicker:Close() end
  local pp = WarpeeDB and WarpeeDB.pocketPos
  local anchor = ns.Bags and ns.Bags.frame
  if pp then
    -- No ClearAllPoints ahead of this one: PlaceWindow keeps the spot it last applied and skips a repeat,
    -- so taking the anchors away first left the second open of the window with no point at all -- shown,
    -- and nowhere. A record that is gone falls through to the branches below, and those clear their own.
    ns.PlaceWindow(w, "pocketPos")
  else
    w:ClearAllPoints()
    if anchor then
      ns.SnapPoint(w, "TOPLEFT", anchor, "TOPRIGHT", 8, 0)
    else
      w:SetPoint("CENTER")
    end
  end
  -- The row is packed on the way in, while nothing of it is on screen, as the bags' row is: a pocket that stood
  -- away while the list changed can hold places no pass has closed, and reopening on a list with its middle
  -- missing reads as the list shrinking under the player. A settle that moved anything also makes the warm
  -- open impossible -- the cells have to be placed again, and Resume places nothing.
  if ns.Recent and ns.Recent.SettlePocket and ns.Recent:SettlePocket() then keyDirty = true end
  -- The bag window's warm open, in this window's terms: a picture that has not changed is shown, not built. The
  -- layout still runs before the show, the way it always did, so the first open costs no more than it did.
  if self:NeedsLayout() then self:Layout() else self:Resume() end
  w:Show()
  self:ApplySearch()
  Theme:Raise(w)
  -- Layout runs before the frame is shown, so its cooldown pass sees nothing visible.
  -- One pass after Show picks up a cooldown that started while the window was closed.
  self:Cooldowns()
  -- A docked pocket is placed from its window, not from the point it was left at: the bags of a character
  -- with fewer slots make a shorter window, and that point would be left hanging below it. The window has
  -- its real size by now, so the dock can give the pocket its place -- and the seam pass below, which only
  -- knows how to repair a pair that still stands close enough to be one, then has nothing left to do.
  if ns.PocketDockPlace then ns.PocketDockPlace(w) end
  -- The corner the record carries is the pocket's own; the edge it shared with the bags is not in it. Once
  -- the window is at its real size, the pair is measured again, so a session that starts with both open
  -- finds the pocket on the seam it was left on instead of a few points off it. The bags are the only
  -- window this pair is ever measured against (see seamWindow in Core/Widgets.lua).
  if ns.PocketSeam then ns.PocketSeam() end
end

function Pocket:Close()
  if self.idField then self.idField.box:SetText(""); self.idField.box:ClearFocus(); self.idField:Preview() end
  -- A closed pocket is nobody's: the record a list left behind names a hide that no longer has a pocket to
  -- give back. Kept, it made the next list open that same window do nothing (Hold sees a record and returns)
  -- and made that list's own close show a pocket the player had put away. The exposure goes with it: it is a
  -- word about one open, and this window is closing.
  self.hidden, self.exposed = nil, nil
  if self.picksFrame then self.picksFrame:Hide() end
  if self.frame then self.frame:Hide() end
  -- The row closes its gaps on the way out, while nothing of it is on screen, the way the bags' row does.
  if ns.Recent and ns.Recent.SettlePocket then ns.Recent:SettlePocket() end
  self.solo = nil
end

function Pocket:Toggle()
  if self.frame and self.frame:IsShown() then
    self:Close()
  else
    self.solo = nil
    self:Open()
  end
end

-- A list never moves the pocket: the pocket is the player's own HUD, and a HUD that steps aside and comes back
-- is a HUD that can be left shifted. A list that opens over it takes it off the screen instead -- hidden, not
-- closed, so the profile's open flag and the saved corner are untouched -- and the same corner is where it comes
-- back, moved by the window's own drag delta if the window was dragged while the list stood. `hidden` names the
-- list that hid it and both rectangles at that moment; the two lists never stand together, so the record is one
-- list deep. `exposed` is the player's own hand: opening the pocket while a list stands is a decision, and that
-- list no longer sends it away.
local function pocketRect(w)
  if not (w and w.GetLeft and w.GetBottom) then return nil end
  return w:GetLeft(), w:GetBottom()
end

function Pocket:Hold(list, win)
  local w = self.frame
  if not (w and list and w:IsShown()) then return end
  -- Never out of the player's hand: a hide mid-drag would swallow the drop.
  if w.wpeMoving then return end
  if self.hidden or self.exposed == list then return end
  local l, b = pocketRect(w)
  -- Only a pocket that really belongs to that window travels with it: the same pair of questions the
  -- drag asks -- snap on, and the pocket standing within reach of the window. One parked across the
  -- screen keeps its own corner, whether or not the window was dragged while the list stood.
  local follow = false
  if win and ns.PocketSnapOn and ns.PocketSnapOn() and ns.CarryNear then
    follow = ns.CarryNear(w, win) and true or false
  end
  self.hidden = {
    by = list,
    win = win,
    follow = follow,
    wl = win and win.GetLeft and win:GetLeft(),
    wt = win and win.GetTop and win:GetTop(),
    pl = l, pb = b,
  }
  w:Hide()
end

function Pocket:Unhold(list)
  if self.exposed == list then self.exposed = nil end
  local h = self.hidden
  if not (h and h.by == list) then return end
  self.hidden = nil
  local w = self.frame
  if not w then return end
  -- A list steps the pocket aside, it does not give the pocket a home: it comes back only where it would
  -- have stood without the list. The lists hang off a window, and the bags' own close is the word on a pocket
  -- that followed them -- it leaves with them (Windows/Bags.lua, its OnHide). The close runs the list's Hide,
  -- so a pocket shown here landed on a screen the bags had just left: seen when a saved box of another
  -- character was closed with the character list on it. A pocket the player opened on its own is nobody's to
  -- put down, so it comes back whatever window closed beside it.
  local bags = ns.Bags and ns.Bags.frame
  if not (self.solo or (bags and bags:IsShown())) then return end
  local dx, dy = 0, 0
  local win = h.win
  if h.follow and win and h.wl and h.wt and win.GetLeft and win.GetTop then
    local wl, wt = win:GetLeft(), win:GetTop()
    if wl and wt then dx, dy = wl - h.wl, wt - h.wt end
  end
  w:Show()
  if h.pl and h.pb and ns.PlaceRect then
    ns.PlaceRect(w, "pocketPos", nil, h.pl + dx, h.pb + dy)
  end
  -- The window stood hidden while the list was up: whatever moved behind it was skipped, and the queued
  -- badges (glow, locks, late verdicts) wait for the same warm pass that answers the skipped events.
  self:Refresh()
end

function Pocket:Hotkey()
  if not self:Enabled() then return end
  if self.frame and self.frame:IsShown() then
    self:Close()
    return
  end
  local f = ns.Bags and ns.Bags.frame
  self.solo = not (f and f:IsShown()) or nil
  self:Open()
end

function Pocket:Apply()
  if not self:Enabled() then self:Close(); return end
  self:Refresh()
  -- The padlock pose is a profile setting and the warm Refresh leaves the header where it stood.
  if self.lockBtn then self.lockBtn:Repaint() end
end

-- Bindings.xml is picked up by the client from the addon folder on its own. Listing it
-- in the toc sends it through the frame XML parser instead, which does not know the
-- Binding tag and drops the whole file, so it stays out of the file list.
ns.LocalGlobal("BINDING_NAME_WARPEE_POCKET", "Pocket")

function WarpeePocketToggle()
  if ns.Pocket then ns.Pocket:Hotkey() end
end

-- The pocket takes the first free key of a short ladder, and the one line it says on the way is
-- built from the key it actually got. The letter is the bags' letter, because the pocket is a small
-- window beside them: Shift first, Alt second, and a function key last, which is far away from the
-- hands but free on every client.
local POCKET_KEYS = { "SHIFT-B", "ALT-B", "F7" }
local function defaultKey()
  if not WarpeeDB or WarpeeDB.pocketBind then return end
  if InCombatLockdown() then return end
  -- A pocket that is switched off gets no key: its header button is hidden with it, so a binding would sit
  -- on the player's keys doing nothing. The mark is still set -- there is nothing here to say later.
  if not ns.Pocket:Enabled() then
    WarpeeDB.pocketBind = true
    return
  end
  if not (GetBindingKey and GetBindingAction and SetBinding and SaveBindings) then return end
  -- Both binding slots: a key already set in the second slot must count as bound, or the auto-bind
  -- below would add SHIFT-B on top of the player's own choice.
  local k1, k2 = GetBindingKey("WARPEE_POCKET")
  local key = (k1 and k1 ~= "" and k1) or (k2 and k2 ~= "" and k2) or nil
  if not key then
    for i = 1, #POCKET_KEYS do
      local cand = POCKET_KEYS[i]
      if (GetBindingAction(cand) or "") == "" then key = cand; break end
    end
    if key then
      SetBinding(key, "WARPEE_POCKET")
      SaveBindings((GetCurrentBindingSet and GetCurrentBindingSet()) or 1)
      if GetBindingKey("WARPEE_POCKET") ~= key then key = nil end
    end
  end
  -- Nothing is said in the chat: the key is on the row in the settings, and a window that binds a key for
  -- itself is not worth a paragraph in the middle of whatever the player was reading.
  WarpeeDB.pocketBind = true
end

-- A profile reset asks the pocket question again in the same session, not on the next login.
ns.PocketDefaultKey = defaultKey

local ev = CreateFrame("Frame")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("BAG_UPDATE_COOLDOWN")
ev:RegisterEvent("SPELL_UPDATE_COOLDOWN")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("EQUIPMENT_SETS_CHANGED")
ev:RegisterEvent("EQUIPMENT_SWAP_FINISHED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("ITEM_CHANGED")
pcall(ev.RegisterEvent, ev, "ITEM_DATA_LOAD_RESULT")
ev:SetScript("OnEvent", function(_, event, a1, a2)
  if event == "ITEM_CHANGED" then
    if ns.PinRetarget(Pocket:List(), Pocket:Count(), a1, a2) then later(true) end
    return
  end
  if event == "ITEM_DATA_LOAD_RESULT" then
    if Pocket.picksFrame and Pocket.picksFrame:IsShown() then Pocket:PaintPicksSoon() end
    return
  end
  if event == "PLAYER_LOGIN" then
    C_Timer.After(1, defaultKey)
    return
  end
  if event == "PLAYER_REGEN_ENABLED" then
    Pocket:Flush()
    return
  end
  if event == "BAG_UPDATE_DELAYED" or event == "PLAYER_EQUIPMENT_CHANGED"
     or event == "EQUIPMENT_SETS_CHANGED" or event == "EQUIPMENT_SWAP_FINISHED" then
    -- What the pins draw of the worn copy is read from the equipment, not from a bag, so these three
    -- cannot be answered by looking at the bags: the proof in scan says so and sweeps. The stamp is the
    -- bags' own, so only a bag moves it: an equipment change is not a bag and is answered by wornDirty.
    if event == "BAG_UPDATE_DELAYED" then bagStamp = bagStamp + 1 else wornDirty = true end
    later()
    return
  end
  Pocket:Cooldowns()
end)
