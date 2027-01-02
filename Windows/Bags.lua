local addonName, ns = ...
local Theme = ns.Theme


-- The bags a character item may be set down in, the reagent bag deliberately absent: it is the one
-- container that refuses anything but its own kind, so a piece off the body can never land there and
-- StowFromCursor walks this list alone.
-- The keyring is not here either. The client opens it in a window of its own, so it is no part of what this
-- window counts, no part of the runs that sort or stow, and on retail no part of the grid. On Forever it is
-- drawn at the foot of the same grid, behind its own rule -- keys are a container of the character like the
-- bags are, and the client's separate window for it is the one thing that client opens apart.
ns.playerBags = { 0, 1, 2, 3, 4 }
ns.reagentBag = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5
local KEYRING = (ns.IsForever and Enum and Enum.BagIndex and Enum.BagIndex.Keyring) or nil
ns.keyringBag = KEYRING

-- How many slots the keyring actually has. The container reader answers with the capacity the client could
-- ever open -- 32-odd slots on a client whose keyring is a container like the bags -- while the number the
-- player can put a key in is a figure of its own, and Forever is the client that keeps it.
local function keyringSize()
  if not KEYRING then return 0 end
  return GetKeyRingSize() or 0
end

local OWN_BAGS = { [ns.reagentBag] = true }
for _, b in ipairs(ns.playerBags) do OWN_BAGS[b] = true end

function ns.IsPlayerBag(id)
  return OWN_BAGS[id] == true
end

-- One slot read per bag, kept until that bag changes. Asking the client what sits in a slot costs far
-- more than a table hit, and one pass reads the same slots several times: the snapshot, the categories,
-- the sell coin, the cells; and a bank pass walks every slot of every tab, so a slot the client answers
-- as empty is remembered too instead of asked again on the next pass. A bag event names the bag it
-- touched, so only that bag's table is dropped and the others stay warm across the event; the bank's
-- tabs arrive through ContainerInfoForget/ContainerInfoForgetBank, a slot lock through
-- ContainerInfoForgetSlot, and opening or closing the bank drops every bank tab. An occupied record is
-- kept only with its link: one whose item data has not reached the client yet is asked again on the
-- next pass so its link can arrive. Any other container (guild) is always read live.
local infoGen, infoPass, infoBag = nil, {}, {}

-- Player bags and the bank's containers are kept; anything else the client answers for is read live.
local function cacheable(bag)
  if OWN_BAGS[bag] == true then return true end
  return ns.IsBankContainer ~= nil and ns.IsBankContainer(bag) == true
end

-- The instance GUID of the piece in a cached slot, kept across passes: a grouped pass reads it for every
-- slot it files, and the slot answers the same GUID until the bag changes. Kept for the same containers
-- as ContainerInfo -- their changes name the bag through ContainerInfoForget -- and only a real GUID,
-- since a slot the client cannot answer for yet must be asked again rather than remembered as empty.
local guidBag = {}
function ns.SlotGuid(bag, slot)
  if not cacheable(bag) then return nil end
  local bin = guidBag[bag]
  return bin and bin[slot] or nil
end
function ns.StoreSlotGuid(bag, slot, guid)
  if not (guid and cacheable(bag)) then return end
  local bin = guidBag[bag]
  if not bin then bin = {}; guidBag[bag] = bin end
  bin[slot] = guid
end

function ns.ContainerInfoForget(bag)
  if bag ~= nil then infoBag[bag] = nil; guidBag[bag] = nil else guidBag = {} end
  infoPass = {}
end

-- The bank's slot-changed events name no tab, and opening or closing the bank can bring slots that
-- changed while it was shut: drop every bank container and the pass cache.
function ns.ContainerInfoForgetBank()
  if ns.IsBankContainer then
    for bag in pairs(infoBag) do if ns.IsBankContainer(bag) then infoBag[bag] = nil end end
    for bag in pairs(guidBag) do if ns.IsBankContainer(bag) then guidBag[bag] = nil end end
  end
  infoPass = {}
end

-- A lock that starts or lands names one slot, not the bag it sits in: drop just that slot from the bag
-- and from the pass cache so the next pass reads it again, and every other slot in the bag stays warm.
function ns.ContainerInfoForgetSlot(bag, slot)
  if bag == nil or slot == nil then return end
  local bin = infoBag[bag]
  if bin then bin[slot] = nil end
  infoPass[bag * 1000 + slot] = nil
end

function ns.ContainerInfo(bag, slot)
  if not cacheable(bag) then return C_Container.GetContainerItemInfo(bag, slot) end
  local gen = ns.Bags and ns.Bags.bagGen or 0
  if infoGen ~= gen then infoGen, infoPass = gen, {} end
  local key = bag * 1000 + slot
  local hit = infoPass[key]
  if hit ~= nil then
    if hit == false then return nil end
    return hit
  end
  local bin = infoBag[bag]
  if not bin then bin = {}; infoBag[bag] = bin end
  local info = bin[slot]
  if info ~= nil then
    if info == false then info = nil end
  else
    info = C_Container.GetContainerItemInfo(bag, slot)
    if info and info.hyperlink then
      local copy = {}
      for k, v in pairs(info) do copy[k] = v end
      bin[slot] = copy
      info = copy
    elseif not info then
      -- A slot the client calls empty stays empty until this bag is forgotten: every change to the bag
      -- arrives with its own event, and that event drops the bag's table (see the note above).
      bin[slot] = false
    end
  end
  infoPass[key] = info or false
  return info
end

-- What a bag item is, by the client's own class and subclass: a quiver and an ammo pouch are class 11 and
-- a soul bag is class 1 (Container), subclass 1 (Soul Bag) -- the class alone is not enough to tell a soul
-- bag from an ordinary bag. Both are a property of the bag, not of the slot it stands in -- the player may
-- move a quiver to another bag slot at any time, so nothing here may key off the slot. Only the equipped
-- item answers it, and that read is a cache hit on the client's item table, not a tooltip scan.
local AMMO_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Quiver) or 11
local BAG_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Container) or 1
local SOUL_SUBCLASS = 1

-- The item equipped in a bag slot: the id off the equipped slot, which the client keeps whether or not the
-- item itself has been seen. nil for the backpack, an empty slot, and a client without the reader.
local function bagItemID(bag)
  if not (bag and bag >= 1) then return nil end
  local toInv = (C_Container and C_Container.ContainerIDToInventoryID) or ContainerIDToInventoryID
  if not toInv then return nil end
  local ok, inv = pcall(toInv, bag)
  if not (ok and inv) then return nil end
  -- A client may keep the equipped id for a frame and answer nothing by it, and one of the readers is
  -- missing altogether on some builds; the link is the read that both of them ultimately write into, so
  -- the id is taken from whichever answers first.
  if GetInventoryItemID then
    local okId, id = pcall(GetInventoryItemID, "player", inv)
    if okId and id then return id end
  end
  if GetInventoryItemLink then
    local okLink, link = pcall(GetInventoryItemLink, "player", inv)
    if okLink and link then
      local id = tonumber(link:match("item:(%d+)"))
      if id then return id end
    end
  end
  return nil
end

-- What kind of container a bag item is, kept per id: a bag's own item never changes without the bag
-- itself changing, and a layout pass asks the same four slots again on every change the bags see.
local kindByItem = {}

-- The class and the subclass of an item in one read: the instant door answers both as its sixth and seventh
-- answers, and the full read as the twelfth and thirteenth. A miss is a miss at both doors, and the caller
-- leaves it uncached so the next pass asks again.
local function itemClassSub(id)
  local instant = C_Item and C_Item.GetItemInfoInstant
  if instant then
    local ok, _, _, _, _, _, classID, subID = pcall(instant, id)
    if ok and type(classID) == "number" then return classID, subID end
  end
  local get = C_Item and C_Item.GetItemInfo
  if get then
    local ok, _, _, _, _, _, _, _, _, _, _, _, classID, subID = pcall(get, id)
    if ok and type(classID) == "number" then return classID, subID end
  end
  return nil
end

-- What kind of container an item is, by the client's own word for it: "ammo" for a quiver or an ammo
-- pouch, "soul" for a soul bag, "prof" for any other bag it built for one trade -- the herb, enchanting,
-- gem, mining, leatherworking, inscription, fishing and cooking bags, which it tells apart by subclass
-- alone. nil for an ordinary bag, and nil for a miss the client cannot answer. All three answer one
-- question, what may be put in the bag standing in a slot, so they are read and cached together.
local function kindOfItem(id)
  local known = kindByItem[id]
  if known == nil then
    local classID, subID = itemClassSub(id)
    -- Nothing answered: left uncached, so the next pass asks again instead of remembering a miss as a no.
    if classID == nil then return nil end
    if classID == AMMO_CLASS then known = "ammo"
    elseif classID == BAG_CLASS and subID == SOUL_SUBCLASS then known = "soul"
    -- An ordinary bag is subclass 0, so every container past the soul bag's own subclass is a bag made for
    -- something in particular, whatever that something is: no list of trades is kept here, the client keeps
    -- it already, and a bag no one has met yet is marked like the rest.
    elseif classID == BAG_CLASS and type(subID) == "number" and subID > SOUL_SUBCLASS then known = "prof"
    else known = false end
    kindByItem[id] = known
  end
  return known or nil
end

-- The same question asked of a slot: what the bag standing in it is. nil for the backpack, an empty slot
-- and an ordinary bag.
local function bagKind(bag)
  local id = bagItemID(bag)
  if not id then return nil end
  return kindOfItem(id)
end

-- Which run a bag makes, if any: "ammo" for a quiver or an ammo pouch, "soul" for a soul bag. Two kinds and
-- not a yes or no, because the run they draw is the same and the caption over it is not: one is ammunition,
-- the other is a warlock's shards, and a player reading "Ammo" over a bag of shards would be told a lie. A
-- profession bag is no run at all: it draws no block and no caption of its own, only the ring its cells wear.
local function bagRun(bag)
  local kind = bagKind(bag)
  return (kind == "ammo" or kind == "soul") and kind or nil
end

-- Asked by a cell's paint about the bag it stands in to know which ring to wear, and named for the cells
-- as well as the layout: the answer has to be the same one the layout grouped the runs by. All three kinds
-- answer here -- a profession bag's cells wear the reagent bag's ring, because a slot in one of them is a
-- slot of a container that takes its own kind and refuses the rest, and the ring is the whole of what tells
-- it apart inside a grid of otherwise identical cells.
function ns.BagKind(bag)
  return bagKind(bag)
end

-- The same answer for a bag item known by its id rather than by a slot: a snapshot holds another character's
-- bags and no live container to read, so it classifies a bag by the item the record remembered beside the
-- bag's name. Nothing is asked of the client's containers here, only of the item's own class and subclass.
function ns.BagItemKind(id)
  return kindOfItem(id)
end

local SIZE_DEFAULT, PAD = 37, 10
-- Air a captioned block needs over its own cells: the reagent bag is the one block in the bags grid that
-- carries a caption, and a split gap tighter than the caption would press the two together. Matches the
-- density's own section break, so a caption never reads tighter than the standing layout puts it.
local CAP_ROOM = 22
-- The options window holds its sliders to the room a caption takes, so the row can tell the truth about
-- the gap instead of reporting a number no block can stand at.
ns.CapRoom = CAP_ROOM
local COLS_DEFAULT, GAP_DEFAULT = 14, 4
local HEADER, FOOTER = 66, 28
local DIV = 22
local CUR_SEAM = 16    -- the band under the grid: air, the hairline dividing the currency row off, the row
local CUR_MID = 8      -- how far the hairline drops below the grid's foot, in the middle of that band
local HB = 26
-- The pocket's door stood in the header's right row until 2026-11-01 and is kept, built and wired, but
-- off: seven marks with one of them opening a niche window read as a picket fence, and the row is
-- already wider than the narrowest the window goes. The button, its art and its tooltip are all still
-- here -- this flag is the whole of the move, so bringing it back is one word.
local POCKET_BTN = false
local ROW1_Y = 4
-- The purse line's inset from the window's right edge, over PAD. At PAD + 4 the amount ran onto the
-- right border (owner), so 12 keeps a further eight clear of it. Height is the density's own and is not
-- touched here: the line sits in the footer band.
local FOOT_RIGHT = 12
-- AND THE SHORTER THE LINE, THE CLOSER IT SITS. A line of one metal is a shorter thing than a line of
-- three, and letters sit tighter than coins. Gold only drops eight, letters alone drop eight, and gold
-- only with letters drops ten -- the states the line is read in. Bank.lua writes the same money and takes
-- the same number from here, so the two footers cannot drift apart.
local FOOT_GOLD, FOOT_GOLD_LETTERS = 8, 10
local function footInset(base)
  base = base or FOOT_RIGHT
  local B = ns.Bags
  if not B then return base end
  if B.goldShort then return base - FOOT_GOLD end
  if B.goldOnly and B.goldLetters then return base - FOOT_GOLD_LETTERS end
  if B.goldOnly or B.goldLetters then return base - FOOT_GOLD end
  return base
end
ns.FootInset = footInset
-- How solid the sell coin's unlit state is. Full opacity is kept for "press me" alone: the coin reaches it
-- only with a buying merchant open AND something in the bags to hand him. Short of that it sits under half
-- and stays short of full even under the pointer, which is the client's own way of saying a control is
-- there but not to be pressed.
local COIN_INERT, COIN_INERT_HOT = 0.45, 0.65
local SEARCH = 22
local GAUGE_Y = ROW1_Y + HB + 6
local ROW2_Y = GAUGE_Y + 6
local FONT = 15
-- The band ink is the theme's own azure: every palette carries one next to its accent, and it is the cool
-- second colour a theme picks to sit opposite the accent -- blue under the violet theme, steel under the
-- warm ones, the class blue in Class colour. That is what a band has always been painted in, and it is the
-- right answer: a band is the window's structure, the accent is the theme's voice, so the two levels are
-- told apart by hue and never by a colour hard-coded in this file that a theme cannot tune.
local BAGPAD, BAGGAP = 12, 6
local HBAND = 32

local function applyDensity(size)
  local d = ns.Density(size)
  PAD, HEADER, FOOTER, DIV, HB = d.pad + Theme:ContentPad("side"),
    d.header + Theme:ContentPad("top"), d.footer + Theme:ContentPad("bottom"), d.div, d.hb
  ROW1_Y, SEARCH = d.row1y + Theme:ContentPad("top"), d.searchH
  GAUGE_Y = ROW1_Y + HB + 6
  ROW2_Y = GAUGE_Y + 6
  FONT = d.font
  BAGPAD, BAGGAP = d.bagPad, d.bagGap
  HBAND = d.headerBand
end

-- The face goes on with SetFont, never with a font object. A string that rides an object keeps
-- drawing the face that object held when its text was last written, and a glyph is written
-- once and never again, so a font picked in the settings reached these buttons only after a
-- reload: GetFont answered with the new file while the mark on screen stayed in the old one.
-- Every other window of the addon re-applies its fonts the same way, with the file itself.
-- Dressing a cell -- its box, its caption and its icon -- is ns.SizeGlyph in Theme.lua now: the bags, the
-- bank and the pocket each carried a byte-for-byte copy. Kept as a file local so the call sites read as they
-- always did.
local sizeGlyph = ns.SizeGlyph

-- Flip the bags between the plain grid and the category view: the same switch the Category view row in
-- Grid > Layout runs, reached through ns.Options -- Options itself is local to its own file, so a bare
-- read here would be nil and the click would do nothing at all. It rides the BAGS button (right click):
-- what it changes is the bags' own picture, and on the pocket button a right click read as if the pocket
-- were the thing being switched. Being here also means the switch is still at hand when the pocket is
-- switched off and its button has left the row.
local function switchView()
  local h = ns.Options and ns.Options.helpers
  local fl = h and h.flow
  if fl and fl.catSet and fl.catGet then fl.catSet(not fl.catGet()) end
end

local Bags = { pool = {}, vpool = {}, cols = COLS_DEFAULT, gap = GAP_DEFAULT, iconSize = SIZE_DEFAULT,
               slotStyle = "tile", showGauge = true, goldLetters = false, goldOnly = false,
               font = ns.Fonts.DEFAULT, query = "", dirty = {},
               badge = ns.BadgeDefaults(),
               qualityColorIlvl = false, qualityBorder = false, iconZoom = 1, borderWidth = 2, mergeReagents = false, questMarks = false, newItemGlow = false, junkCoin = true, craftTier = false, reagentTint = true, ammoTint = true, unusableBorder = true,
               revFill = false, fillUp = false, newOnTop = false, reagentTop = false, hideReagents = false,
               splitBags = false, splitGapBags = 12, splitGapBank = 12, splitGapWb = 12,
               nameBags = true,
               bagView = "grid",
               styleGen = 1 }
ns.Bags = Bags

-- Grid geometry lives in Core/Layout.lua (ns.GridWidth) and the caption ellipsis/fit in Theme.lua
-- (ns.FitLabel / ns.CharStops), shared with the bank so the two windows never drift. Kept as file
-- locals here so the many call sites read unchanged.
local Layout = ns.Layout
local gridWidth = ns.GridWidth
local fitLabel = ns.FitLabel

-- New-on-top: freshly acquired items are kept apart from the settled ones by moving each new piece to the
-- far end of its own container, so the grid draws it there honestly. The cell binds the real slot, so the
-- drag and the secure click stay the game's own, and there is no display remap to make a swap land on the
-- wrong slot. "New" is the client's own flag, the same one the new-item glow reads: it clears when the
-- piece is clicked, moved or sorted, which is exactly when it should stop being kept apart. Grid only; the
-- grouped view owns its own order.
local function isNew(bag, slot)
  if not (C_NewItems and C_NewItems.IsNewItem) then return false end
  local ok, new = pcall(C_NewItems.IsNewItem, bag, slot)
  return (ok and new) and true or false
end

-- The item instance GUID for a slot, stable across a move between bag slots, so a piece can be recognized
-- after it is relocated. nil for an empty or unreadable slot. No tooltip scan; the same read Categories
-- makes for its slot keys.
local function slotGUID(bag, slot)
  if not (ItemLocation and C_Item and C_Item.GetItemGUID) then return nil end
  local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
  if not (loc and loc:IsValid()) then return nil end
  local ok, guid = pcall(C_Item.GetItemGUID, loc)
  return (ok and guid) or nil
end

-- Pieces already parked at the far end, keyed by their instance GUID. A new piece is moved there exactly
-- once and its GUID remembered; from then on it is never pulled again, so dragging one parked piece out of
-- its end slot does not make the pump chase another new piece into the freed slot. The GUID is unique per
-- item instance, so this set is never pruned by scanning the bags: a piece that leaves (sold, mailed) simply
-- never has its GUID seen again, and a re-bought copy carries a fresh GUID and counts as new on its own. The
-- set is dropped only on a sort or when the mode is toggled. The game's own new-item flag is left untouched,
-- so the new-item glow keeps its own life independent of this.
local placed = {}

-- The grid's slot order for a set of bags: each bag in list order, slots ascending. The last entry is the
-- far end, so the last free slot there is where a new piece is sent and the pieces stack inward from it.
local function runOrder(bagList)
  local order = {}
  for _, bag in ipairs(bagList) do
    local num = C_Container.GetContainerNumSlots(bag) or 0
    for slot = 1, num do order[#order + 1] = { bag, slot } end
  end
  return order
end

-- One tick of one run of bags. Two things happen here. First, every new piece already sitting past the last
-- free slot is parked in place: it is in the trailing occupied block, so it is at rest at the end and must
-- be remembered now, or a slot freed later before it (a piece dragged out) would make it look movable and
-- the pump would chase it. This is the fix for a bought piece the game drops straight into a high slot when
-- only the end is free, which never got moved and so never got parked. Second, the earliest new unparked
-- piece before the last free slot is sent to that slot, and returned for the caller to confirm and park once
-- it has actually left. A piece already parked or given up on is skipped. Returns guid, {bag, slot} of the
-- piece it moved, or nil when there was nothing to move (parking in place counts as nothing to move).
function Bags:ArrangeRun(bagList, failed)
  local order = runOrder(bagList)
  local lastFree
  for k = 1, #order do
    local e = order[k]
    local info = C_Container.GetContainerItemInfo(e[1], e[2])
    if not (info and (info.hyperlink or info.itemID)) then lastFree = k end
  end
  -- No free slot anywhere: every new piece is as far back as it can go, so park them all in place.
  local from = lastFree and (lastFree + 1) or 1
  for k = from, #order do
    local e = order[k]
    if isNew(e[1], e[2]) then
      local g = slotGUID(e[1], e[2])
      if g then placed[g] = true end
    end
  end
  if not lastFree then return nil end
  for k = 1, lastFree - 1 do
    local e = order[k]
    local info = C_Container.GetContainerItemInfo(e[1], e[2])
    if info and (info.hyperlink or info.itemID) and not info.isLocked and isNew(e[1], e[2]) then
      local g = slotGUID(e[1], e[2])
      -- Skip a piece already parked (landed at the end once, so it stays put even if the game still flags it
      -- new) and one given up on after repeated failures (so a truly stuck slot cannot loop).
      if g and not placed[g] and not (failed and failed[g]) then
        local dst = order[lastFree]
        -- PickupContainerItem is unprotected and used the same way the drop handler and the game's own bag
        -- buttons use it, so a timer-driven move here is taint free. Src then empty dst = a plain relocation.
        C_Container.PickupContainerItem(e[1], e[2])
        C_Container.PickupContainerItem(dst[1], dst[2])
        if CursorHasItem() then ClearCursor() end
        return g, { e[1], e[2] }
      end
    end
  end
  return nil
end

-- The new-item pump: one move at a time, each confirmed before the next, so a move the server drops is
-- re-issued instead of being marked parked at the front and stranded. A trigger while it runs only wakes it --
-- restarting threw away the in-flight move and the give-up set, and a fast run of buys never finished.
-- Suppressed in combat, on a held cursor, and during a sort.
local MOVE_TRIES, LOCK_POLLS, IDLE_MAX = 12, 40, 14
local MOVE_WAIT, LOCK_WAIT, IDLE_WAIT = 0.22, 0.15, 0.35
function Bags:ArrangeNew()
  if self.snap or not self.newOnTop or self.sorting then return end
  -- Already sweeping: just keep it alive so the arrivals from this trigger are gathered too, and let the
  -- running pump find them. Starting a second would drop the first's in-flight move.
  if self.arrangeActive then self.arrangeWake = true; return end
  self.arrangeActive = true
  self.arrangeWake = false
  local inflight, failed, idle = nil, {}, 0
  local function tick()
    if not self.newOnTop or self.snap or self.sorting then self.arrangeActive = false; return end
    if InCombatLockdown() or CursorHasItem() or GetCursorInfo() then
      C_Timer.After(0.25, tick)
      return
    end
    if inflight then
      local g = slotGUID(inflight.src[1], inflight.src[2])
      if g ~= inflight.guid then
        -- The piece left its source: the move landed. Park it so it is never pulled again, even while the
        -- game still flags it new, and go straight on to the next piece this tick.
        placed[inflight.guid] = true
        inflight = nil
      else
        local info = C_Container.GetContainerItemInfo(inflight.src[1], inflight.src[2])
        if info and info.isLocked then
          -- Still in flight: the server has the move but has not answered. Wait, patiently, then treat a
          -- move that never resolves as stuck and give up on that piece so the pump cannot wedge.
          if (inflight.polls or 0) < LOCK_POLLS then
            inflight.polls = (inflight.polls or 0) + 1
            C_Timer.After(LOCK_WAIT, tick)
            return
          end
          failed[inflight.guid] = true
          inflight = nil
        else
          -- Unlocked and still sitting in its source: the move was dropped (common under a burst). Re-issue
          -- many times before giving up, so a busy server is ridden out rather than a piece abandoned.
          inflight.tries = (inflight.tries or 0) + 1
          if inflight.tries > MOVE_TRIES then failed[inflight.guid] = true end
          inflight = nil
        end
      end
    end
    -- The normal bags are one run and the reagent bag another, so a new plain item goes to the last
    -- ordinary bag slot and a new reagent to the last reagent slot: neither crosses into the other, which
    -- is why a bought item never lands past the reagents.
    local g, src = self:ArrangeRun(ns.playerBags, failed)
    if not g and ns.reagentBag then g, src = self:ArrangeRun({ ns.reagentBag }, failed) end
    if g then
      inflight = { guid = g, src = src, tries = 0, polls = 0 }
      idle = 0
      self.arrangeWake = false
      -- Come back to confirm the move; the receiving side is repainted from its own bag events.
      C_Timer.After(MOVE_WAIT, tick)
    else
      -- Nothing to move now. A trigger that arrived mid-sweep (self.arrangeWake) means more may be settling,
      -- so the idle countdown restarts rather than the pump stopping short of a late arrival.
      if self.arrangeWake then idle = 0; self.arrangeWake = false end
      if idle < IDLE_MAX then
        idle = idle + 1
        C_Timer.After(IDLE_WAIT, tick)
      else
        self.arrangeActive = false
      end
    end
  end
  tick()
end

-- A sort repacks the bags into the ordinary order. The game treats a piece the player drags to another slot
-- as no longer new, so a sort, which moves pieces the same way, clears the new-item flags too: the glow
-- leaves the sorted pieces exactly as it would after a manual move. A later arrival is flagged new again and
-- glows and parks as usual. The parked set is dropped as well, so the pump does not pull the just-sorted
-- pieces back out to the far end.
function Bags:ClearNewFlags()
  wipe(placed)
  if not (C_NewItems and C_NewItems.RemoveNewItem) then return end
  local scan = { ns.reagentBag }
  for _, bag in ipairs(ns.playerBags) do scan[#scan + 1] = bag end
  for _, bag in ipairs(scan) do
    local num = C_Container.GetContainerNumSlots(bag) or 0
    for slot = 1, num do pcall(C_NewItems.RemoveNewItem, bag, slot) end
  end
end


function Bags:HeadShift()
  return self.showGauge and 0 or (ROW2_Y - GAUGE_Y + 2)
end

function Bags:BaseTop() return HEADER + 4 + Theme:TopInset() - self:HeadShift() end

-- Whether the reagent block is drawn as its own row above the main grid. The test is the one
-- Layout makes for the same question: the bag has slots to draw, it is neither merged into
-- the grid nor left out of the window, and it is set to sit on top.
function Bags:ReagentsUp()
  if self.hideReagents or self.mergeReagents or not self.reagentTop then return false end
  return (self:Slots(ns.reagentBag) or 0) > 0
end

function Bags:TopOffset()
  local rows = (self.recentH or 0) + (self.favH or 0) + (self.listGap or 0)
  -- The rows overhead keep a gap to the grid so the two do not read as one block. A reagent
  -- block standing between them brings its own separator in the caption the block is labelled
  -- with, and the two together would leave a hole between the caption and the cells above it.
  return self:BaseTop() + rows + self:ListSep()
end

-- Six at the foot of the lists' own height, or none. Favorites keeps six under its cells; Recent's Apply
-- ends on them. The band below is placed against this, so both of its gaps come out equal.
function Bags:ListTail() return ((self.favH or 0) > 0) and 6 or 0 end

-- The gap between the last row of the lists and the grid, and the one band that separates them: fifteen
-- points from the last cell to the grid, whatever the foot already carries -- the count the pocket keeps
-- around its line, and where the old eighteen plus six made twenty-four. Zero when another caption
-- already does the separating: merged reagents carry none, hidden ones leave nothing, and a named split
-- grid opens on a caption of its own. Category view used to be in that list, and it was the one place the
-- seam was missed: the band heading over the first group is a caption, but it is also a fold handle and
-- reads as structure, so the lists sat on top of it with no line of their own. Both views now wear it.
function Bags:ListSep()
  local rows = (self.recentH or 0) + (self.favH or 0) + (self.listGap or 0)
  if rows <= 0 then return 0 end
  -- Only the grid can put a caption of its own between the lists and the cells: the reagent block standing
  -- on top, or a named split grid. Category view hides both -- it has no reagent row and no bag captions --
  -- so there the seam is always the lists' own.
  if not self:CatMode() then
    if self:ReagentsUp() then return 0 end
    local hide = self.hideReagents and true or false
    local merge = (not hide) and self.mergeReagents and true or false
    if (not merge) and self.splitBags and self.nameBags then return 0 end
  end
  return 15 - self:ListTail()
end

-- The seam under the lists, placed from the heights the last pass took. Kept in one place because the row's
-- own height can change between two full passes (see Bags:SyncRows): a second copy of this arithmetic that
-- rounded a point differently is exactly the step the eye catches when the band grows or shrinks.
function Bags:PlaceListLine()
  local line = self.listLine
  if not line then return end
  -- Under the block, not between its rows: one band whether one list stands or both do, in the grid and
  -- over the category sections alike -- a seam under the lists, never a line between them.
  local sep = self:ListSep()
  if sep <= 0 then line:Hide(); return end
  ns.PixelLine(line, 1)
  line:ClearAllPoints()
  -- Centred, not dropped in by hand: the band is one point tall, so the air it may share is the
  -- space above the last cell (the lists' own foot) plus the gap, less that one point. Eight over
  -- and six under was what the eye caught; this splits it even, 7 and 7, in all three cases.
  local y = self:BaseTop() + (self.recentH or 0) + (self.listGap or 0) + (self.favH or 0)
            + math.floor((sep - 1 - self:ListTail()) / 2)
  ns.SnapPoint(line, "TOPLEFT", self.frame, "TOPLEFT", PAD, -y)
  ns.SnapPoint(line, "TOPRIGHT", self.frame, "TOPRIGHT", -PAD, -y)
  line:Show()
end

-- The lists above the grid changed height between two full passes: over the categories an empty Favorites row
-- gives up the cells it kept for a drag and takes them back when one arrives. Only the air between the header
-- and the grid moved, so the content is put back at the new offset and the window resized around it; the grid
-- keeps its own size and every cell, caption and hole inside it moves with the content, untouched. The full
-- pass still owns the picture -- this only keeps the page from stepping while the cursor is up.
function Bags:SyncRows()
  if not (self.frame and self.content) then return end
  self:PlaceListLine()
  if self.contentH then self:Resize(self.contentH) end
  if self.gridH then
    self:CurrencyPlace(self.pxSize or self.iconSize, self.pxGap or self.gap, self.viewH or self.gridH)
  end
end

function Bags:FlowHeader()
  if not self.frame then return end
  local row1 = ROW1_Y + Theme:TopInset() + Theme:HeadDrop()
  -- Filled by hand rather than spelled as one list: the pocket sits in the middle of the row and a nil
  -- there would end ipairs, leaving the bank, the coin and the sort unplaced behind it.
  local row = {}
  local function add(b) if b then row[#row + 1] = b end end
  add(self.closeBtn)
  add(self.gearBtn)
  add(self.bagsToggle)
  if POCKET_BTN then add(self.pocketBtn) end
  add(self.bankBtn)
  add(self.sellBtn)
  add(self.sortBtn)
  self.headEdge = ns.FlowRow(self.frame, -PAD, -row1, 4, row)
end

-- The search row: the box takes the whole width, except while the transfer chip stands at its right
-- end, when the box stops short of it. Called from every layout, and again whenever the chip shows or
-- hides, so the box takes the width back the moment the chip goes.
function Bags:AnchorSearchRow(row2)
  self.searchRow = row2
  if not self.search then return end
  -- The row is placed on the pixel grid, not left for the window's snap pass: that pass runs a frame
  -- after the open, so a raw offset showed the box and the transfer chip stepping into place once the
  -- window was already drawn, their one pixel rims smeared until it happened.
  self.search:ClearAllPoints()
  ns.SnapPoint(self.search, "TOPLEFT", self.frame, "TOPLEFT", PAD, -row2)
  if self.txBtn and self.txBtn:IsShown() then
    ns.SnapPoint(self.search, "TOPRIGHT", self.txBtn, "TOPLEFT", -4, 0)
  else
    ns.SnapPoint(self.search, "TOPRIGHT", self.frame, "TOPRIGHT", -PAD, -row2)
  end
  if self.txBtn then
    self.txBtn:ClearAllPoints()
    ns.SnapPoint(self.txBtn, "TOPRIGHT", self.frame, "TOPRIGHT", -PAD, -row2)
  end
end

-- The signature in the bottom-left corner is a self-credit, not a window title. It takes the steel the group
-- band wears in every view, so it reads as structure and leaves the accent to the hover, the active state and
-- the action words. A paint rather than a colour key, because the face is replaced on a restyle: the tracked
-- copy in Build re-asks here instead of painting the accent the title was born with.
function Bags:PaintTitle(fs)
  fs = fs or self.title
  if not fs then return end
  fs:SetTextColor(ns.HeadingInk("band"))
end

function Bags:AnchorHeader()
  local top = Theme:TopInset()
  local row1 = ROW1_Y + top + Theme:HeadDrop()
  sizeGlyph(self.closeBtn, HB)
  sizeGlyph(self.sortBtn, HB)
  sizeGlyph(self.gearBtn, HB)
  sizeGlyph(self.bagsToggle, HB)
  sizeGlyph(self.reagentBtn, HB)
  sizeGlyph(self.curBtn, HB)
  sizeGlyph(self.bankBtn, HB)
  sizeGlyph(self.pocketBtn, HB)
  sizeGlyph(self.sellBtn, HB)
  if self.charTag then ns.SnapBox(self.charTag, nil, HB) end
  if self.search then ns.SnapBox(self.search, nil, SEARCH) end
  -- The mark stands in a snapshot too: its right click is the switch between the plain grid and the category
  -- view, and that is a way of reading someone else's bags, not an action on them. Its left click opens the
  -- viewer's own bag bar -- a window of its own, over a picture that is not the viewer's -- so the mark is
  -- shown and the left click keeps its ordinary meaning.
  if self.bagsToggle then self.bagsToggle:Show() end
  self:FlowHeader()
  if self.title then
    self.title:ClearAllPoints()
    ns.SnapPoint(self.title, "BOTTOMLEFT", self.frame, "BOTTOMLEFT", PAD, 6 + Theme:ContentPad("bottom"))
    -- Cheap at every pass, and it keeps the signature steel without waiting for a theme change.
    self:PaintTitle()
  end
  if self.money then
    self.money:ClearAllPoints()
    ns.SnapPoint(self.money, "BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -(PAD + footInset()), 6 + Theme:ContentPad("bottom"))
  end
  if self.charTag then
    self.charTag:ClearAllPoints()
    ns.SnapPoint(self.charTag, "TOPLEFT", self.frame, "TOPLEFT", PAD, -row1)
  end
  if self.gaugeBg then
    self.gaugeBg:ClearAllPoints()
    ns.SnapPoint(self.gaugeBg, "TOPLEFT", self.frame, "TOPLEFT", PAD, -(GAUGE_Y + top))
    ns.SnapPoint(self.gaugeBg, "TOPRIGHT", self.frame, "TOPRIGHT", -PAD, -(GAUGE_Y + top))
  end
  if self.search then
    self:AnchorSearchRow(ROW2_Y + top - self:HeadShift())
  end
  Theme:HeaderBand(self.frame, HBAND)
  -- Every layout arms the transfer chip, so a banker opened before this window was ever laid out still
  -- gets its button the first time the window builds, and a mode or size change keeps it in step.
  self:ArmTransfer()
end

function Bags:Build()
  applyDensity(self.iconSize)
  if self.frame then
    local f = self.frame
    if not self.content then self.content = CreateFrame("Frame", nil, f) end
    if not self.gaugeBg then
      local gaugeBg = Theme:Rect(f, "panel", "BACKGROUND")
      -- Above the plate: without a skin the plate spans the whole window, and a line laid on the
      -- same sublayer as it would disappear into it at any opacity above zero.
      gaugeBg:SetDrawLayer("BACKGROUND", 2)
      gaugeBg:SetHeight(2)
      self.gaugeBg = gaugeBg
    end
    if not self.gaugeFill then
      local gaugeFill = Theme:Rect(f, "accent", "ARTWORK")
      gaugeFill:SetHeight(2)
      gaugeFill:SetPoint("TOPLEFT", self.gaugeBg, "TOPLEFT")
      self.gaugeFill = gaugeFill
    end
    if not self.gridBg then
      local gridBg = Theme:Rect(f, "panel", "BACKGROUND")
      gridBg:SetDrawLayer("BACKGROUND", 1)
      self.gridBg = gridBg
      Theme:TrackPlate(f, gridBg)
    end
    if not self.money then
      local money = Theme:Label(f, FONT + 1, "text")
      Theme:Money(money)
      ns.SnapPoint(money, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -(PAD + footInset()), 6 + Theme:ContentPad("bottom"))
      self.money = money
      ns.AttachGoldTooltip(money, f, function() return self.iconSize end)
    end
    -- The currency row: the currencies the client itself tracks, drawn inside the window's own content
    -- under the grid (see CurrencyMeasure / CurrencyPlace below). It is built here so a window already
    -- standing when the module loads (a reload with the bags open) gets it too, exactly as the money
    -- line above does.
    ns.Cur:Attach(f)
    if not self.reagentLabel then
      local rlabel = Theme:Label(self.content, ns.HeadSize(FONT - 4), "reagent")
      ns.LocalText(rlabel, "Reagents")
      rlabel:Hide()
      self.reagentLabel = rlabel
    end
    return f
  end

  local f = CreateFrame("Frame", "WarpeeFrame", UIParent, "BackdropTemplate")
  Theme:Panel(f, "bg", "stroke")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(s) ns.DragStart(s) end)
  f:SetScript("OnDragStop", function(s)
    if not s.wpeMoving then return end
    s.wpeMoving = nil
    s:StopMovingOrSizing()
    ns.Rebase(s, "pos")
    ns.SeamDrop(s)
  end)
  -- Drop an item anywhere on the window, not only on a slot: releasing it over the background sets it
  -- down into the bags, and from there the grid puts it in the next free cell and the grouped view
  -- files it under its own category by the rules. No pin, no aim at a section — the same "just put it
  -- back" a drop on the body means. The cells sit above this and take their own drops first; this only
  -- ever fires for a release that missed them. OnReceiveDrag is the drag release, OnMouseUp the
  -- click-carry release; both read the cursor and clear it, no protected call.
  f:SetScript("OnReceiveDrag", function() Bags:DropToBackground() end)
  f:HookScript("OnMouseUp", function() Bags:DropToBackground() end)
  Theme:Window(f, "WarpeeFrame")
  Theme:HeaderBand(f, HBAND)
  f:HookScript("OnMouseDown", function()
    local P = ns.CharPicker
    if P and P.frame and P.frame:IsShown() then ns.Theme:Raise(P.frame) end
  end)
  f:SetScript("OnHide", function()
    -- However the window went away, the auto open is over: the cross, Esc, the bag key
    -- and the game's own sync all land here. Leaving the mark up made the next hand
    -- opened window read as an auto open, so it did not pull the pocket with it, and a
    -- merchant closing later shut a window the player had opened himself.
    -- Kept for the Recent row's hook below, which runs after this script: a window a visit opened is going
    -- away with that visit, and the row is not the player's to clear then. The ownership itself still ends
    -- here, for the pocket and for the next hand open.
    ns.autoOpenedAtHide = ns.autoOpened and true or nil
    ns.autoOpened = nil
    -- The anti-jump memory says what is on screen, and the screen is going away. Kept, a piece that left
    -- while the window was shut (sold at a vendor it was not open for) would reopen as a hole. The plan of the
    -- grouped view is kept, though: it is what a warm open resumes onto, and NeedsLayout compares its signature
    -- against the list before trusting it. Dropping it here is what made the grouped view re-file every slot on
    -- every open, whatever had changed (see Bags:CatPlanSig).
    Bags.catMemory, Bags.catHold = nil, nil
    -- The grouped picture can be shut down mid-flight: a slot whose piece just left wears a crosshair
    -- drawn between passes, and a held transfer's holes are the very same mark. A warm open re-places
    -- nothing -- that is the whole saving -- so a mark left behind still stands when the window comes
    -- back, over a spot the dropped memory no longer calls a hole. Before the warm path the full pass on
    -- every open swept them. Now the plan is dropped whenever one is up, and the open that follows files
    -- the view again: its pass hides both pools (HideTouchHoles at the top of LayoutCats, HideCatHoles at
    -- its tail) and shows every cell the plan claims, parked ones included.
    if Bags.tHoleLive or Bags.catHoleLive then
      Bags.tHoleLive, Bags.catHoleLive = nil, nil
      Bags.catPlanSig = nil
    end
    ns.ClearSearch(Bags.search)
    if ns.CharPicker then ns.CharPicker:Close() end
    -- The currency panel belongs to the rail, and the rail goes with the window: a panel left standing
    -- over an empty screen would be an editor for something that is not there.
    if ns.CurPicker then ns.CurPicker:Close() end
    if Bags.bagWindow then Bags.bagWindow:Hide() end
    -- The pocket travels with the bags, an automatic close included: walking away from the auction house
    -- shuts the bags, and the pocket that came up beside them has nothing left to sit next to.
    if ns.Pocket and not ns.Pocket.solo then ns.Pocket:Close()
    elseif ns.Pocket and ns.Pocket.ApplySearch then ns.Pocket:ApplySearch() end
    if ns.Vault:SetView("bags", nil) then
      -- The same hand-back, for the window closing while a saved box was on screen: the next open lays the live
      -- cells out again, and they have to redo their own rings rather than keep the ones from before the visit.
      if ns.ClearItemPaint then ns.ClearItemPaint() end
      Bags.snap = nil
      Bags:UpdateCharTag()
    end
    -- The pool does not sleep with the window any more: hiding it here only moved a re-open's cost from
    -- the window's Show to the cells' own Show, and it
    -- made every open re-show the whole grid. A cell that is never hidden is shown again for nothing, and
    -- a cell drawn under a hidden window is not drawn -- the client skips the subtree. The pass that
    -- follows still hides every cell it does not claim, so the pool ends up as small as the window needs.
    -- The two live rows stay shown for the same reason: a warm open shows the window and nothing else
    -- (Bags:Resume), so a row hidden here has no pass left to bring it back. Their cells travel with the
    -- frame's own Show like the grid's, and a row that really changed while the window was shut is
    -- repainted by that open.
  end)
  self.frame = f
  self.content = CreateFrame("Frame", nil, f)
  self.content.wpePixelSkip = true
  ns.CreateMoveBar(f, "pos")

  local title = Theme:Title(f, FONT, "band")
  ns.SnapPoint(title, "BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 6 + Theme:ContentPad("bottom"))
  title:SetText(ns.TITLE)
  -- Replaces the title's own colour track: from here every pass paints the signature steel, on a theme
  -- change and at build, so the first layout has nothing to correct.
  Theme:Track(title, function(fs) Bags:PaintTitle(fs) end)
  self.title = title
  self:PaintTitle()

  local function addTip(btn, txt, extra)
    ns.AddTip(btn, txt, "top", extra)
  end

  -- The left cluster is built first, because the two things that follow it hang off the tag:
  -- the reagent switch and the slot count. AnchorHeader moves the tag on every layout and
  -- both follow, so neither needs a point written a second time.
  local charTag = ns.CreateCharTag(f, HB, "left")
  charTag:SetPoint("TOPLEFT", PAD, -ROW1_Y)
  charTag:SetScript("OnClick", function(s) Bags:ToggleCharPicker(s) end)
  ns.AddTip(charTag, "Bags of another character", "top", function(s)
    if s:IsEnabled() then return nil end
    return { { text = "Nothing saved for other characters yet", color = "dim" } }
  end)
  self.charTag = charTag

  local slots = Theme:Label(f, FONT - 3, "dim")
  slots:SetJustifyH("LEFT")
  self.slotText = slots

  local close = ns.CreateGlyphButton(f, "×", HB, "icon")
  close:SetPoint("TOPRIGHT", -PAD, -ROW1_Y)
  close:SetScript("OnClick", function() ns.Toggle(false) end)
  -- Quiet at rest, up to the text ink under the pointer -- the one paint every header mark shares,
  -- so the row reads as one set rather than a bright close beside a dim gear and lock.
  close.wpeIconPaint = function(s)
    local hot = s.wpeHot and not s.offDuty
    ns.TintMarkX(s, hot and "text" or "dim")
  end
  close.wpeIconPaint(close)
  self.closeBtn = close

  local sort = ns.CreateGlyphButton(f, "", HB, "icon")
  -- The button always runs the full clean-up (the game's sort, which also merges partial stacks). In the
  -- category view the grouped picture does not change, but the grid slots under it get sorted and stacked,
  -- so switching back to the grid shows a tidied bag.
  sort:SetScript("OnClick", function() Bags:SortBags() end)
  -- The game's own name for this action, but keyed to Warpee's own language so it follows the addon's
  -- language dropdown, not the game client's fixed locale: _G.BAG_CLEANUP_BAGS reads only in the client
  -- language and never changes when the player switches Warpee's language, so the authentic Blizzard
  -- wording for each language is carried in the locale tables and read through ns.L instead. A function,
  -- so it is re-read on every hover after a language change rather than captured once here.
  addTip(sort, function() return ns.L["Clean Up Bags"] end)
  -- Warpee's own brush, baked at 128px like the gear and the bank: a brush is "tidy up / put in
  -- order", which is what this button does, and it is the row's own drawn mark rather than Blizzard's
  -- atlas arrow it wore before. White RGB with the shape in the alpha, tinted by the quiet paint below.
  local sortIcon = sort:CreateTexture(nil, "ARTWORK")
  sortIcon:SetTexture([[Interface\AddOns\Warpee\Media\Icons\sort.tga]])
  sortIcon:SetPoint("CENTER")
  sort.icon = sortIcon
  -- The brush's ink covers 59% of its texture's width and 71% of its height -- the designer left a
  -- margin all round so the glyph never touches the texture edge at any scale -- and that margin is
  -- what the share has to make up for: at 100 its head lands in the row with the bag and the bank while
  -- the longer handle uses the upper margin. The bank window's own sort button draws this same brush at
  -- 100, and the two windows have to show it at one size.
  sort.iconPct = 100
  -- The row's quiet paint: dim at rest, the window ink under the pointer, like the gear and the bank.
  sort.wpeIconPaint = function(s)
    if not s.icon then return end
    local hot = s.wpeHot and not s.offDuty
    s.icon:SetVertexColor(Theme:C(hot and "text" or "dim"))
  end
  sort.wpeIconPaint(sort)
  ns.IconSilhouette(sort, sortIcon)
  self.sortBtn = sort

  local gear = ns.GearButton(f, close, HB)
  gear.iconPct = 70
  self.gearBtn = gear

  local bagsToggle = ns.CreateGlyphButton(f, "", HB, "icon")
  bagsToggle:SetPoint("TOPRIGHT", gear, "TOPLEFT", -4, 0)
  -- Two actions on the one button: LMB opens or closes the bag bar, RMB flips the view between the plain
  -- grid and the category view (switchView, top of the file). Both are named in the tooltip, one line
  -- each, the way the pocket names its two actions.
  bagsToggle:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  bagsToggle:SetScript("OnClick", function(s, button)
    if button == "RightButton" then switchView(); return end
    Bags:ToggleBagWindow()
  end)
  addTip(bagsToggle, ns.L["LMB: bag slots"], function() return { { text = "RMB: grid/cat", color = "dim" } } end)
  -- Warpee's own backpack, baked at 64px with its own soft edge so the shape survives the header's
  -- downscale to ~22px instead of collapsing to the grey smudge a hard 16px silhouette becomes. White
  -- RGB with the shape in the alpha, so the quiet paint below tints it like the row's other marks.
  local bagIcon = bagsToggle:CreateTexture(nil, "ARTWORK")
  bagIcon:SetTexture([[Interface\AddOns\Warpee\Media\Icons\bags.tga]])
  bagIcon:SetPoint("CENTER")
  bagsToggle.icon = bagIcon
  bagsToggle.iconPct = 72
  -- Same quiet paint as the rest of the header: dim at rest, text under the pointer.
  bagsToggle.wpeIconPaint = function(s)
    local hot = s.wpeHot and not s.offDuty
    s.icon:SetVertexColor(Theme:C(hot and "text" or "dim"))
  end
  bagsToggle.wpeIconPaint(bagsToggle)
  ns.IconSilhouette(bagsToggle, bagIcon)
  self.bagsToggle = bagsToggle

  -- Reagents, on the switch the settings already had. It stands with the tag and the count
  -- rather than in the button row: the count still includes the reagent slots while they are
  -- hidden, so the control that hides the block belongs beside the number that keeps counting
  -- it. The row is also the wrong place for an eighth button, since it is already wider than
  -- the narrowest the window can be.
  local reags = ns.CreateGlyphButton(f, "", HB, "icon")
  -- Placed on the pixel grid, like every mark in the header row: a raw offset leaves the button's
  -- one pixel border between two pixels at a ui scale that is not the client's pixel-perfect one, and
  -- the window's own snap pass then moves it a frame after the window is already on screen -- the
  -- header visibly settling into place after the open.
  ns.SnapPoint(reags, "LEFT", charTag, "RIGHT", 4, 0)
  reags:SetScript("OnClick", function() Bags:ToggleReagents() end)
  -- The tip names the step the click will take, not the switch it stands for: with the reagent slots in the
  -- window it offers to take them out, with the block already left out it offers to bring it back. A fixed
  -- word would contradict the mark right beside it the moment the pentagon changed its fill. Read live as
  -- a closure, the way the bank's tab tips read their names -- and the open tip is redrawn by the toggle
  -- itself, so the pointer still on the button does not keep reading the word of the state just left.
  addTip(reags, function() return Bags:ReagentsHidden() and "Show reagents" or "Hide reagents" end)
  -- Warpee's own reagent mark: a point-up pentagon (the craft-quality shape, since reagents feed
  -- crafting), drawn in white with the shape in the alpha so the row's paint tints it like every other
  -- mark. The state is carried by the SHAPE, not the brightness: a filled pentagon while the reagent
  -- slots sit in the grid, a hollow outline while they are left out -- the same open/closed trick the
  -- padlock uses, told by the fill and not the colour. Both files are centred identically so the
  -- pentagon does not jump on the swap. The two states wear the same row ink (dim at rest, text under the
  -- pointer), so the mark stays the grey of the gear and the bag beside it and only the fill reads the
  -- state. PaintReagents does the swap and the ink; IconSilhouette gives it the row's 1px dark ground.
  reags.iconShown  = [[Interface\AddOns\Warpee\Media\Icons\reagent-shown.tga]]
  reags.iconHidden = [[Interface\AddOns\Warpee\Media\Icons\reagent-hidden.tga]]
  local reagsIcon = reags:CreateTexture(nil, "ARTWORK")
  reagsIcon:SetTexture(reags.iconShown)
  reagsIcon:SetPoint("CENTER")
  reags.icon = reagsIcon
  -- The pentagon is nearly square (bbox ~78% x 74% of the texture); 80 lands its mass with the bag and
  -- gear in the row. Was 77 for the old atlas sprite.
  reags.iconPct = 80
  reags.wpeIconPaint = function(s) Bags:PaintReagents(s) end
  ns.IconSilhouette(reags, reagsIcon)
  self.reagentBtn = reags
  Bags:PaintReagents(reags)

  -- Currencies, right of the reagent switch: this window's own currency row on the left button, and the
  -- picker on the right -- or on both, while nothing is tracked and there is no row to speak of. It
  -- stands on the tag side of the header, beside the slot count, because the row
  -- it gates is a band of the window just as the reagent block is -- a count of what is tracked, next to
  -- the count of what is held. This switch opens the picker at the head of the window; the row's own add
  -- door opens the same panel at its foot, by the row itself, and this switch stays the only way in while
  -- nothing is tracked.
  local cur = ns.CreateGlyphButton(f, "", HB, "icon")
  ns.SnapPoint(cur, "LEFT", reags, "RIGHT", 4, 0)
  cur:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  cur:SetScript("OnClick", function(_, button)
    -- Nothing tracked means there is no row for the left button to show or hide: an empty track list is
    -- a strip of air, and hiding or showing air is not a step. Both buttons reach for the picker, which
    -- is the only place a row can be filled from. Opening it arms the row, so the first currency ticked
    -- appears at once instead of flipping a flag nobody can see.
    if Bags:CurrenciesEmpty() then
      if Bags:CurrenciesHidden() then Bags:ToggleCurrencies() end
      if ns.CurPicker then ns.CurPicker:Toggle(f) end
      return
    end
    if button == "RightButton" then
      if ns.CurPicker then ns.CurPicker:Toggle(f) end
      return
    end
    Bags:ToggleCurrencies()
  end)
  -- The left shows or hides the row, the right walks into the picker. Both lines are read live as
  -- closures, so they offer the step the click will take and can never contradict the shape standing
  -- beside it. With nothing tracked there is only one step and both buttons take it, so the tip says
  -- that one thing on one line instead of promising a second that the button does not have.
  addTip(cur, function()
    if Bags:CurrenciesEmpty() then return "Open currency list" end
    return Bags:CurrenciesHidden() and "LMB: Show currencies" or "LMB: Hide currencies"
  end, function()
    if Bags:CurrenciesEmpty() then return nil end
    return { { text = "RMB: Open currency list", color = "dim" } }
  end)
  -- The rim stays fixed; a round mint mark inside it distinguishes the visible currency row.
  cur.iconShown  = [[Interface\AddOns\Warpee\Media\Icons\currency-shown.tga]]
  cur.iconHidden = [[Interface\AddOns\Warpee\Media\Icons\currency-hidden.tga]]
  local curIcon = cur:CreateTexture(nil, "ARTWORK")
  curIcon:SetTexture(cur.iconShown)
  curIcon:SetPoint("CENTER")
  cur.icon = curIcon
  -- The round coin carries more ink than the reagent mark, so it uses a smaller optical scale.
  cur.iconPct = 72
  cur.wpeIconPaint = function(s) Bags:PaintCurrencies(s) end
  ns.IconSilhouette(cur, curIcon)
  self.curBtn = cur
  Bags:PaintCurrencies(cur)

  ns.SnapPoint(slots, "LEFT", cur, "RIGHT", 10, 0)

  local bank = ns.CreateGlyphButton(f, "", HB, "icon")
  bank:SetScript("OnClick", function() if ns.ToggleBank then ns.ToggleBank() end end)
  -- Forever has no account bank, so the mark opens one door only and its tip says so; naming a second
  -- door there would promise a window the client cannot show.
  ns.AddTip(bank, ns.IsForever and "Bank" or "Bank / Warband", "top", function(s)
    if s:IsEnabled() then return nil end
    return { { text = "Visit a banker to record this bank", color = "dim" } }
  end)
  -- Warpee's own bank: a chest drawn for the size it is actually seen at. The header draws this mark at
  -- fifteen to eighteen points, so the glyph was built on a twenty-point grid -- one unit, one pixel
  -- there -- and nothing in it is thinner than a unit and a half: a domed lid, one seam cut clean under
  -- it, and a coin slot cut through the body below. The slot rather than a lock: a lock needs a plate, a
  -- plate is white on white, and a keyhole alone was a dot -- a slot is a wide cut that still reads as a
  -- slot at eighteen. Everything the painted chests carried (straps, bands, a hasp, shading) turned to
  -- fog in the resample. One flat white silhouette at full alpha, like the bag and the pocket.
  local bankIcon = bank:CreateTexture(nil, "ARTWORK")
  bankIcon:SetTexture([[Interface\AddOns\Warpee\Media\Icons\bank.tga]])
  bankIcon:SetPoint("CENTER")
  bank.icon = bankIcon
  -- The shaded chest needs more area than the flat mark to keep its planes readable.
  bank.iconPct = 86
  -- The contour lives in the bake, so the ground IconSilhouette lays under it only adds the same 1px dark
  -- edge the bag and the gear wear -- the bars are a solid mass like the bag, not the dropped building
  -- whose column gaps filled black.
  -- The row's own quiet paint: dim at rest, the text ink under the pointer, faint when the button is off
  -- duty (no banker seen, nothing saved yet) -- spelled in the ink the way the drawn marks spell it.
  bank.wpeIconPaint = function(s)
    if not s.icon then return end
    local hot = s.wpeHot and not s.offDuty
    s.icon:SetVertexColor(Theme:C(s.offDuty and "faint" or (hot and "text" or "dim")))
  end
  bank.wpeIconPaint(bank)
  ns.IconSilhouette(bank, bankIcon)
  self.bankBtn = bank

  local sell = ns.CreateGlyphButton(f, "", HB, "icon")
  sell:SetScript("OnClick", function() if ns.Vendor then ns.Vendor:Sell() end end)
  ns.AddTip(sell, "Sell now", "top", function()
    return ns.Vendor and ns.Vendor:TipLines() or nil
  end)
  -- Warpee's own coin -- the one mark the junk badge, the alt-click sale mark and this button all wear,
  -- so one look ties the three together. A level per texel, with the ground struck black in the file,
  -- tinted by the paint below: the very same gold as those two marks (ns.COIN_GOLD, shared from ItemButton.lua) when
  -- the button can actually sell something right now, and the row's own dim ink when it cannot. The theme's
  -- accent would have made the header coin a different yellow from the badge on the item under it, and the
  -- pair has to read as one mark.
  local sellIcon = sell:CreateTexture(nil, "ARTWORK")
  sellIcon:SetTexture([[Interface\AddOns\Warpee\Media\Icons\coin.tga]])
  sellIcon:SetPoint("CENTER")
  sell.icon = sellIcon
  -- The row's other marks run from 56 (the gear) to 100 (the brush), and the two are not comparable: the
  -- brush's ink covers little of its square while the coin's fills its own, so a pct that reads level
  -- beside them lands higher. The tipped coin also gives up a slice of the disc to the tilt, which this
  -- pays back -- at 76 its ink stands level with the brush and the bag.
  sell.iconPct = 76
  -- Gold only when both halves are true: a merchant open and the player's own sell rules finding something to
  -- hand over. Dim alone read as "quiet, like the gear beside it" and the gear is pressable, so the unlit coin
  -- is told by opacity too (COIN_INERT) -- alpha is safe on this flat header band, not on an item icon. A third
  -- hue for "merchant open, nothing to sell" was left out: to the player that is the same as no merchant at all.
  -- Colours come from the theme each paint, never frozen at creation.
  sell.wpeIconPaint = function(s)
    if not s.icon then return end
    local hot = s.wpeHot
    if s.wpeSellReady then
      local g = hot and ns.COIN_GOLD_HOT or ns.COIN_GOLD
      s.icon:SetVertexColor(g[1], g[2], g[3])
      s.icon:SetAlpha(1)
    else
      -- Theme:C hands back FOUR values, and SetVertexColor takes an alpha as its fourth argument: passing
      -- the call straight in wrote the theme colour's own alpha over the fade a line later and left the
      -- unlit coin at full strength -- the disabled state shipped and could not be seen. Three values are
      -- taken out of it here for exactly that reason, the way the rest of the file takes them.
      local r, g, b = Theme:C(hot and "text" or "dim")
      s.icon:SetVertexColor(r, g, b)
      s.icon:SetAlpha(hot and COIN_INERT_HOT or COIN_INERT)
    end
  end
  sell.wpeIconPaint(sell)
  -- No IconSilhouette here, unlike every other mark in the row: the coin's two-channel bake already
  -- strikes its own rim in black, so the grown 1px ground only fattens that rim -- the header coin came
  -- out the heaviest mark in the row for it. Left bare, its edge is exactly what the art cuts. (The ground
  -- is NOT what made it read doubled: the two dark rings are struck in the bake. This only stops the row
  -- from adding a third band around them.)
  self.sellBtn = sell

  local pocket = ns.CreateGlyphButton(f, "", HB, "icon")
  -- Built and wired, but off the row (see POCKET_BTN at the top of the file): the icon, the script and
  -- the tooltip stay exactly as they were, so turning the door back on is one word and no code.
  pocket:Hide()
  -- One action and one line: the view switch left for the bags button, where the picture it changes
  -- lives, and the button itself leaves the row while the pocket is switched off (see the paint pass),
  -- so there is no dead control left over and nothing for a second tooltip line to explain. The one line
  -- is the name alone as well: the key in front of it only earns its room where a second key has to be
  -- told apart, which is the bags button's LMB/RMB pair.
  pocket:SetScript("OnClick", function()
    if ns.Pocket and ns.Pocket:Enabled() then ns.Pocket:Toggle() end
  end)
  ns.AddTip(pocket, "Pocket", "top")
  -- Warpee's own jeans back pocket, baked at 128px like the bag and the gear: the button is literally
  -- "Pocket", the place a few things are kept to hand, so the mark is a pocket -- a rounded-bottom body
  -- with one curved yoke seam near the top. White RGB with the shape in the alpha, tinted by the quiet
  -- paint below; the seam is a transparent cut, so IconSilhouette's dark ground shows through it as a
  -- dark stitch, the way the bag's seams and the lock's keyhole do. The six pooled dots it wore before
  -- argued with a drawn pin at header size; a pocket says "a few things kept to hand" as a single shape.
  local pocketIcon = pocket:CreateTexture(nil, "ARTWORK")
  pocketIcon:SetTexture([[Interface\AddOns\Warpee\Media\Icons\pocket.tga]])
  pocketIcon:SetPoint("CENTER")
  pocket.icon = pocketIcon
  -- A smaller share than the bag's: the pocket is an angular hexagon that paints a tall slim footprint,
  -- so at the bag's 80 it distended the cell. At 72 it stands as a compact mark beside the bag instead.
  pocket.iconPct = 72
  pocket.wpeIconPaint = function(s)
    if not s.icon then return end
    local hot = s.wpeHot and not s.offDuty
    s.icon:SetVertexColor(Theme:C(hot and "text" or "dim"))
  end
  pocket.wpeIconPaint(pocket)
  ns.IconSilhouette(pocket, pocketIcon)
  self.pocketBtn = pocket

  -- The box is built holding nothing, and that is the state the guard below compares against: the client's
  -- own event on a fresh box carries "" while the field would still be nil, so nil would read as an edit.
  self.searchText, self.query = "", ""
  local search = ns.CreateSearchBox(f, function(text)
    -- A text-changed event that did not change the text is not an edit: the client fires OnTextChanged when
    -- the box is shown, focused, or has its text re-set, and the pass that follows repaints every cell for a
    -- picture that is already right -- at the vault a cold open painted every cell twice, and the second pass
    -- was this callback answering an event no keystroke had caused. The value compared is the raw text the
    -- event carried, so a real edit still runs, case-only changes included.
    if text == self.searchText then return end
    self.searchText = text
    self.query = (text or ""):lower()
    -- The chip's count waits for the typing to settle (see Bags:ArmTransfer). The query is marked as
    -- still being typed and one timer per burst clears the mark, so only the word's final state is ever
    -- counted; a later keystroke bumps the sequence and the older timer bails on its own check.
    self.armDefer, self.armSeq = self.query, (self.armSeq or 0) + 1
    local armSeq = self.armSeq
    C_Timer.After(0.25, function()
      if self.armSeq == armSeq then
        self.armDefer = nil
        ns.ArmTransferChips()
      end
    end)
    self.filters = ns.ParseSearch(self.query)
    -- The dim on a miss is instant either way, it only repaints cells in place. Category view is not
    -- narrowed by the query: the sections stay where the player put them and only the misses dim, so
    -- there is nothing here for a keystroke to re-lay out.
    self:ApplySearch()
    ns.MirrorSearch("bags", text)
  end)
  ns.SnapPoint(search, "TOPLEFT", f, "TOPLEFT", PAD, -ROW2_Y)
  ns.SnapPoint(search, "TOPRIGHT", f, "TOPRIGHT", -PAD, -ROW2_Y)
  search:SetHeight(SEARCH)
  self.search = search

  -- Transfer: the query is the filter, so one click moves every hit into the open bank, or into the
  -- account bank while the warband tab is the one up. The same pump the category right click runs
  -- (Cats:MoveSlots), so the character bank keeps its plain speed and the account bank its per-move
  -- round trip. It stands while a banker is open, wearing one steady label until the search has
  -- something to move, and a second click while a run is going stops it.
  local tx = ns.CreateButton(f, nil, 96, SEARCH)
  tx:Hide()
  tx:SetScript("OnClick", function() Bags:TransferNow() end)
  ns.AddTip(tx, function() return Bags:TransferHead() end, "top",
    function() return Bags:TransferHint() end)
  self.txBtn = tx

  local gaugeBg = Theme:Rect(f, "panel", "BACKGROUND")
  gaugeBg:SetDrawLayer("BACKGROUND", 2)
  gaugeBg:SetHeight(2)
  ns.SnapPoint(gaugeBg, "TOPLEFT", f, "TOPLEFT", PAD, -GAUGE_Y)
  ns.SnapPoint(gaugeBg, "TOPRIGHT", f, "TOPRIGHT", -PAD, -GAUGE_Y)
  local gaugeFill = Theme:Rect(f, "accent", "ARTWORK")
  gaugeFill:SetHeight(2)
  gaugeFill:SetPoint("TOPLEFT", gaugeBg, "TOPLEFT")
  self.gaugeBg, self.gaugeFill = gaugeBg, gaugeFill

  local content = self.content

  -- The plate the items stand on: handed to the theme, so the plate option and the transparency option reach
  -- it from their own lists rather than through this window.
  local gridBg = Theme:Rect(f, "panel", "BACKGROUND")
  gridBg:SetDrawLayer("BACKGROUND", 1)
  self.gridBg = gridBg
  Theme:TrackPlate(f, gridBg)

  local money = Theme:Label(f, FONT + 1, "text")
  Theme:Money(money)
  ns.SnapPoint(money, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -(PAD + footInset()), 6 + Theme:ContentPad("bottom"))
  self.money = money
  ns.AttachGoldTooltip(money, f, function() return self.iconSize end)

  -- The currency row lives inside the content: the layout measures it (CurrencyMeasure) and seats it
  -- (CurrencyPlace) under the grid.
  ns.Cur:Attach(f)

  local rlabel = Theme:Label(content, ns.HeadSize(FONT - 4), "reagent")
  ns.LocalText(rlabel, "Reagents")
  rlabel:Hide()
  self.reagentLabel = rlabel

  f:Hide()
  return f
end

function Bags:BuildBagWindow()
  if self.bagWindow then return self.bagWindow end
  local BPAD = BAGPAD
  local w = CreateFrame("Frame", "WarpeeBagsWindow", UIParent, "BackdropTemplate")
  Theme:Panel(w, "bg", "stroke")
  Theme:WindowArt(w)
  -- The bag slots stand on the same plate as every other window, so the plate option covers this one too.
  Theme:Plate(w)
  w:SetFrameStrata("MEDIUM")
  w:SetToplevel(true)
  w:SetClampedToScreen(true)
  w:SetMovable(true); w:EnableMouse(true)
  w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", function(s) ns.DragStart(s) end)
  w:SetScript("OnDragStop", function(s)
    if not s.wpeMoving then return end
    s.wpeMoving = nil
    s:StopMovingOrSizing()
    local pp, rp, x, y = ns.SnapFrame(s)
    if pp then WarpeeDB.bagWinPos = { p = pp, rp = rp, x = x, y = y } end
    if ns.Profiles and ns.Profiles.SyncActive then ns.Profiles:SyncActive() end
  end)
  ns.EscClose(w)

  local title = Theme:Title(w, FONT - 1, "band")
  ns.SnapPoint(title, "TOPLEFT", w, "TOPLEFT", BPAD, -8)
  -- The window shows the bag slots, and it says so: the game's own name for them (BAGSLOTTEXT) in
  -- every language the addon draws, so the panel is not one more thing called "Bags".
  ns.LocalText(title, "Bag Slots")
  self.bagTitle = title

  local wclose = ns.CreateGlyphButton(w, "×")
  wclose:SetPoint("TOPRIGHT", -6, -6)
  wclose:SetScript("OnClick", function() w:Hide() end)
  -- The same quiet paint the main header's close wears: dim at rest, text under the pointer.
  wclose.wpeIconPaint = function(s)
    local hot = s.wpeHot and not s.offDuty
    ns.TintMarkX(s, hot and "text" or "dim")
  end
  wclose.wpeIconPaint(wclose)
  self.bagWinClose = wclose

  local bagList = { 0, 1, 2, 3, 4, ns.reagentBag }
  self.bagButtons = {}
  for _, bagID in ipairs(bagList) do
    self.bagButtons[#self.bagButtons + 1] = ns.CreateBagButton(w, bagID, self:BagWinButtonSize())
  end
  w:Hide()
  w:HookScript("OnHide", function() Bags:CheapRestore() end)
  self.bagWindow = w
  if ns.Theme and ns.Theme.ApplyWindowAlpha then ns.Theme:ApplyWindowAlpha() end
  self:LayoutBagWindow()
  return w
end

function Bags:BagWinButtonSize()
  return self.iconSize or 37
end

function Bags:LayoutBagWindow()
  local w = self.bagWindow
  if not w or not self.bagButtons then return end
  applyDensity(self.iconSize)
  sizeGlyph(self.bagWinClose, HB - 4)
  local BGAP, BPAD = BAGGAP, BAGPAD + Theme:ContentPad("side")
  local BBAND = 26
  local size, pxGap, step = ns.GridMetrics(w, self:BagWinButtonSize(), BGAP)
  BGAP = pxGap
  local band = Theme:HeaderBand(w, BBAND)
  local top = Theme:ContentPad("top")
  local BHEAD = band and (band + 6) or (30 + Theme:TopInset())
  local mid = (band or BHEAD) / 2 + Theme:TitleDrop() + top
  BHEAD = BHEAD + top
  if self.bagTitle then
    self.bagTitle:ClearAllPoints()
    ns.SnapPoint(self.bagTitle, "LEFT", w, "TOPLEFT", BPAD, -mid)
  end
  if self.bagWinClose then
    self.bagWinClose:ClearAllPoints()
    ns.SnapPoint(self.bagWinClose, "RIGHT", w, "TOPRIGHT", -(6 + Theme:ContentPad("side")), -mid)
  end
  local prev
  for _, b in ipairs(self.bagButtons) do
    ns.SnapSize(b, size, size)
    b:ClearAllPoints()
    if prev then ns.SnapPoint(b, "LEFT", prev, "RIGHT", BGAP, 0)
    else ns.SnapPoint(b, "TOPLEFT", w, "TOPLEFT", BPAD, -BHEAD) end
    b.wpeCell = size
    if b.Count and ns.ApplyBadge then
      ns.ApplyBadge(b, "count")
      -- The number stays readable whatever the stack count toggle says, the way the currency
      -- rows keep theirs: the badge only lends its size and corner here.
      b.Count:SetAlpha(1)
    end
    prev = b
  end
  local n = #self.bagButtons
  ns.SnapSize(w, Layout.WindowWidth(BPAD, n, step, BGAP),
    BHEAD + size + BAGPAD + Theme:ContentPad("bottom"))
  Theme:FitPlateOf(w)
  self:UpdateBagBar()
  ns.SnapWindowSoon(w)
end

function Bags:ToggleBagWindow()
  local w = self:BuildBagWindow()
  if w:IsShown() then w:Hide(); return end
  w:ClearAllPoints()
  local pp = WarpeeDB and WarpeeDB.bagWinPos
  if pp then
    ns.SnapPoint(w, pp.p, UIParent, pp.rp, pp.x, pp.y)
  elseif self.frame then
    ns.SnapPoint(w, "BOTTOMLEFT", self.frame, "TOPLEFT", 0, 6)
  else
    w:SetPoint("CENTER")
  end
  self:LayoutBagWindow()
  self:CheapAside()
  w:Show()
  ns.Theme:Raise(w)
  self:UpdateBagBar()
end

function Bags:CheapAside()
  if ns.Cheap and ns.Cheap.frame and ns.Cheap.frame:IsShown() then
    self.cheapAside = true
    ns.Cheap:Close()
  end
end

function Bags:CheapRestore()
  if not self.cheapAside then return end
  self.cheapAside = nil
  if ns.Cheap then ns.Cheap:MaybeShow() end
end

function Bags:ReagentsHidden() return self.hideReagents and true or false end

-- The mark carries its state in the shape: a filled pentagon while the reagent block sits in the grid, a
-- hollow outline while it is left out -- the open/closed trick the padlock uses, told by the fill and not
-- the colour. The ink is the row's own, the same dim-at-rest / text-on-hover every mark wears, so the
-- reagent button is the grey of the gear and the bag beside it and only the fill reads the state. Called
-- from the button's own Repaint, so a theme or a profile change arrives here without the header having to
-- know, and flipped by the toggle itself for the change that is not a repaint at all.
function Bags:PaintReagents(b)
  b = b or self.reagentBtn
  if not (b and b.icon) then return end
  local hidden = self:ReagentsHidden()
  local icon = b.icon
  -- The picture first: the two states wear two textures, one filled, one hollow, and the swap is guarded
  -- so a hover repaint does not re-ask the file for art it already shows. The grown-black ground copies
  -- whichever shape is up through FitIconShadow below, so the dark ring follows the swap.
  local want = hidden and b.iconHidden or b.iconShown
  if b.wpeReagTex ~= want then
    b.wpeReagTex = want
    icon:SetTexture(want)
    if b.wpeIconShadow then b.wpeIconShadow:SetTexture(want) end
  end
  -- Then the ink, exactly the row's: text under the pointer, dim at rest, faint off duty -- never alpha,
  -- the state is the shape above. IconSilhouette's wrapper re-fits the ground after this on every paint.
  local hot = b.wpeHot and not b.offDuty
  icon:SetVertexColor(Theme:C(b.offDuty and "faint" or (hot and "text" or "dim")))
end

-- The bags' switches with two ends: the header buttons and the settings rows. The store and the module
-- copy live here so both ends write the same pair; the pass stays with the caller, since the header
-- redraws a different slice of the window than the page does. (`bagView` has a third caller, the first-run
-- pick in Welcome, which stores the same pair through SetView.)
local setReagents = ns.Setting("hideReagents", nil, Bags)
local setCurStrip = ns.Setting("curStrip", nil, Bags)
local setBagView = ns.Setting("bagView", nil, Bags)

function Bags:SetReagentsHidden(value) setReagents(value and true or false) end
function Bags:SetCurrenciesShown(shown) setCurStrip(shown and true or false) end
function Bags:SetView(mode) setBagView(mode) end

-- The same key the settings row writes, from the other end of the window. Layout is the whole
-- of it: nothing outside the bag grid reads this, and the pocket and the bank keep their own.
function Bags:ToggleReagents()
  local v = not self:ReagentsHidden()
  self:SetReagentsHidden(v)
  if self.frame and self.frame:IsShown() then self:Layout() else self:PaintReagents() end
  -- The button is pressed with the pointer on it, so its tip is still up and still offering the step that
  -- has just been taken. Re-worded here rather than left to the next hover: the words promise an action,
  -- and the action has changed.
  if ns.RefreshTip then ns.RefreshTip(self.reagentBtn) end
  if ns.Options and ns.Options.Refresh then ns.Options:Refresh() end
end

-- Untracked currencies still need a way into the picker; the list size includes collapsed headers.
function Bags:HasCurrencies()
  local CI = C_CurrencyInfo
  if not CI then return false end
  -- One open calls the header pass two or three times over (Layout or Resume both run VendorState and
  -- UpdateMeta, and the row's own OnShow request follows a beat later), and on a character with no tracked
  -- currency every call falls through to GetCurrencyListSize. The answer stands until a currency event
  -- or a tracking change moves Cur.gen.
  local C = ns.Cur
  local gen = C and C.gen
  if gen and self.curAvailGen == gen and self.curAvailCI == CI then return self.curAvail end
  local yes = false
  if CI.GetBackpackCurrencyInfo and CI.GetBackpackCurrencyInfo(1) then yes = true
  elseif CI.GetCurrencyListSize and (CI.GetCurrencyListSize() or 0) > 0 then yes = true end
  if gen then self.curAvailGen, self.curAvailCI, self.curAvail = gen, CI, yes end
  return yes
end

function Bags:CurrenciesHidden() return self.curStrip == false end

-- Nothing tracked means the row cannot stand whatever curStrip says (Cur:Measure answers 0), so the
-- left button has nothing to flip; the right button's picker arms the row for the first tick (see the
-- header).
function Bags:CurrenciesEmpty()
  local CI = C_CurrencyInfo
  return not (CI and CI.GetBackpackCurrencyInfo and CI.GetBackpackCurrencyInfo(1))
end

-- The currency switch carries its state the way the reagent switch does: two coins filled while the row
-- stands in the window, the same two as an outline while it is left out -- the fill and not the colour,
-- so the mark stays the grey of the gear and the bag beside it. The ink is the row's own quiet paint:
-- dim at rest, the text ink under the pointer. Called from the button's own Repaint, so a theme or a
-- profile change arrives here without the header having to know, and flipped by the toggle below for the
-- change that is not a repaint at all.
function Bags:PaintCurrencies(b)
  b = b or self.curBtn
  if not (b and b.icon) then return end
  local hidden = self:CurrenciesHidden()
  local icon = b.icon
  -- The picture first: two states, two textures, and the swap is guarded so a hover repaint does not
  -- re-ask the file for art it already shows. The grown-black ground copies whichever shape is up through
  -- FitIconShadow below, so the dark ring follows the swap.
  local want = hidden and b.iconHidden or b.iconShown
  if b.wpeCurTex ~= want then
    b.wpeCurTex = want
    icon:SetTexture(want)
    if b.wpeIconShadow then b.wpeIconShadow:SetTexture(want) end
  end
  -- Then the ink, exactly the row's: text under the pointer, dim at rest. IconSilhouette's wrapper
  -- re-fits the ground after this on every paint.
  local hot = b.wpeHot and not b.offDuty
  icon:SetVertexColor(Theme:C(hot and "text" or "dim"))
end

-- The same key the settings row writes ("Hide currencies"), from the other end of the window. The window
-- measures curStrip on every layout, so a forced Apply reseats or removes the row at once. The mark is
-- repainted here either way -- the state lives in its shape, and the shape must flip even with the
-- window closed, when there is no layout to carry the change.
function Bags:ToggleCurrencies()
  -- curStrip == false is the one hidden spelling (Core's default is true, and the settings row writes the
  -- same key); flip it through the window's setter so the store and the module copy move together.
  self:SetCurrenciesShown(self.curStrip == false)
  if ns.Cur and ns.Cur.Apply then ns.Cur:Apply(true) end
  -- The flip is answered by the mark itself, not only by the layout: with the window away there is no
  -- layout to run, and with it up the pass is free to return early on a frame that is not ready. The
  -- state lives in the shape, and the shape must follow the click either way.
  self:PaintCurrencies()
  -- The button is pressed with the pointer on it, so its tip is still up and still offering the step that
  -- has just been taken. Re-worded here rather than left to the next hover, the way the reagent switch and
  -- the settings row are.
  if ns.RefreshTip then ns.RefreshTip(self.curBtn) end
  if ns.Options and ns.Options.Refresh then ns.Options:Refresh() end
end

-- PreClick empties the source before the template's secure handler sees it, avoiding a second move.
-- The callback only reads the button: writing its fields here can taint the later protected UseContainerItem
-- call and break item use until reload. Claims live on the bank, not the button; every bag mirror shares them.
function ns.CreateBagItemButton(parent)
  local b = ns.CreateItemButton(parent, 0, 1)
  b:HookScript("PreClick", function(s, button)
    if button == "RightButton" and ns.BankRightClickDeposit then ns.BankRightClickDeposit(s) end
  end)
  return b
end

function Bags:Acquire(i)
  -- The second return says the cell was made here and not off the pool: the grid's pass reads it, so the
  -- line can say how many of its cells were built rather than moved (see the pass at the end of Layout).
  if self.snap then
    local b = self.vpool[i]
    if not b then
      b = ns.CreateVaultButton(self.content)
      self.vpool[i] = b
      return b, true
    end
    return b
  end
  local b = self.pool[i]
  if not b then
    if InCombatLockdown() then self.cold = true; return nil end
    b = ns.CreateBagItemButton(self.content)
    self.pool[i] = b
    return b, true
  end
  return b
end

function Bags:Warm()
  if InCombatLockdown() or not self.content then return end
  local n = 0
  for _, bag in ipairs(ns.playerBags) do
    n = n + (C_Container.GetContainerNumSlots(bag) or 0)
  end
  n = n + (C_Container.GetContainerNumSlots(ns.reagentBag) or 0)
  if n == 0 then return end
  for i = 1, n do
    if not self.pool[i] then
      local       b = ns.CreateBagItemButton(self.content)
      b.holder:Hide()
      self.pool[i] = b
    end
  end
  self.warmed, self.cold = true, nil
end

function Bags:Pool()
  return self.snap and self.vpool or self.pool
end

-- The cells that hold one of these links, and no others: a verdict read late (the unusable ring) is the
-- only thing that changed about them, so they alone are painted. A live cell is painted off its container;
-- a snapshot cell off the record the window captured, and only while that record still carries the link it
-- holds -- a snapshot cell has no container to read, and painting one from a live read would draw the
-- player's own bag in another character's window. The link is dropped first because the ring is part of the
-- recipe the guard compares, and a cell whose ring the verdict would leave as it stands answers the paint
-- with "nothing moved" and is not counted (see ns.PaintVerdicts). Hidden cells are left alone: they are
-- not in a pass and get their ring from the next one that draws them.
function Bags:RepaintLinks(links)
  local painted = 0
  local live, snap = self.pool, self.vpool or {}
  for i = 1, #live do
    local b = live[i]
    local link = b.link
    if link and links[link] and b.holder and b.holder:IsShown() then
      b.link = nil
      if (select(2, ns.UpdateItemButton(b))) then painted = painted + 1 end
      ns.ApplySearchToButton(b, self.filters)
    end
  end
  for i = 1, #snap do
    local b = snap[i]
    local link = b.link
    if link and links[link] and b.holder and b.holder:IsShown() then
      local rec = ns.Vault and ns.Vault:Slot("bags", b.wpeBag, b.wpeSlot)
      if rec and rec.l == link then
        b.link = nil
        ns.PaintVaultButton(b, rec, b.wpeBag, b.wpeForce)
        ns.ApplySearchToButton(b, self.filters)
        painted = painted + 1
      end
    end
  end
  return painted
end

-- Snapshot cells the paint could not answer for: the client had not described their item when they were drawn,
-- so they carry no ring and no verdict. Counted here so the ring's own retry knows whether another pass can
-- still change anything, and stops when it cannot.
function Bags:SnapUnanswered()
  local n = 0
  local snap = self.vpool or {}
  for i = 1, #snap do
    local b = snap[i]
    if b and b.link and b.wpeCU == nil and b.holder and b.holder:IsShown() then n = n + 1 end
  end
  return n
end

function Bags:Slots(bag)
  if self.snap then return ns.Vault:Count("bags", bag) end
  return C_Container.GetContainerNumSlots(bag) or 0
end

function Bags:Taken(bag)
  if self.snap then return ns.Vault:Used("bags", bag) end
  local num = C_Container.GetContainerNumSlots(bag) or 0
  return num - (select(1, C_Container.GetContainerNumFreeSlots(bag)) or 0)
end

-- The name the client keeps for a bag: the item equipped in that slot, the client's own word for the
-- backpack, the reagent bag's item for the reagent slot. GetBagName moved under C_Container in 10.0 and
-- the bare global is gone, so the namespaced call is the one that answers, and the old global is only
-- asked after it for a client that still has one. An empty slot answers with nothing.
local function bagName(bag)
  local C = C_Container
  if C and C.GetBagName then
    local ok, name = pcall(C.GetBagName, bag)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  if GetBagName then
    local ok, name = pcall(GetBagName, bag)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  return nil
end

-- What a bag block is captioned with once the split draws the bags apart: the client's own name for the
-- bag, and the addon's own words only where the client has none to give. A live bag is the only one asked
-- directly: a snapshot holds another character's bags, and naming those with the item sitting in your
-- own slot would be a lie the grid has no reason to tell, so it reads the name the snapshot remembered
-- instead. The reagent bag is the one block the client never names on its own: the window has always
-- captioned it with its own word, split or not.
local function snapBagName(bag)
  -- The backpack is a word, not an item: it always reads in the viewer's language below.
  if bag == 0 then return nil end
  -- The box the Vault hands back is already the viewed character's, so no key travels with the lookup.
  -- Snapshots taken before names were recorded answer with nothing, and those blocks keep their numbers.
  local entry = ns.Vault and ns.Vault:Bag("bags", bag) or nil
  -- The same bag in the viewer's language, read off the client's own data: a snapshot taken under another
  -- language still captions right after a switch. Unknown to this client, the remembered name stands in.
  local id = entry and entry.id or nil
  if id then
    local C = C_Item
    if C and C.GetItemInfo then
      local ok, name = pcall(C.GetItemInfo, id)
      if ok and type(name) == "string" and name ~= "" then return name end
    end
  end
  local name = entry and entry.name or nil
  return (type(name) == "string" and name ~= "") and name or nil
end
local function bagCaption(bag, live)
  local name = live and bagName(bag) or snapBagName(bag)
  if name then return name end
  if bag == ns.reagentBag then return ns.L["Reagents"] end
  if bag == 0 then return _G.BACKPACK or "Backpack" end
  return (ns.L["Bag %d"]):format(bag)
end

-- The block's place in the run, for the right end of its caption line. Two bags of the same make caption
-- the same, and the number is the only thing that tells them apart, so it rides beside the name rather
-- than replacing it. Only where there is a name to ride beside: the backpack goes without one, the unsplit
-- reagent block keeps its own standing word, and a snapshot without a remembered name is captioned with
-- its place already. The split reagent block is a block like the rest and takes its number there.
local function bagOrdinal(bag, live, split)
  if bag == 0 then return nil end
  if bag == ns.reagentBag then
    if not split then return nil end
  else
    local named = live and bagName(bag) or snapBagName(bag)
    if not named then return nil end
  end
  return (ns.L["Bag %d"]):format(bag)
end

function Bags:Restyle()
  self.styleGen = (self.styleGen or 0) + 1
  if self.frame and self.frame:IsShown() then
    self:Layout()
  elseif self.bagWindow and self.bagWindow:IsShown() then
    self:LayoutBagWindow()
  end
end

function Bags:Layout(capture, light, force)
  -- Cells are about to move: whatever CellUnderCursor answered for the old grid is stale.
  self.cuSeq = (self.cuSeq or 0) + 1
  applyDensity(self.iconSize)
  -- Cleared here as well as around the dim call below: a pass that took an error between the two must not
  -- leave the next interaction edge thinking a full pass is still in flight.
  self.inPass = nil
  ns.ReportEntry()
  self:Build()
  if not (self.frame and self.content and self.gaugeBg and self.gaugeFill
          and self.gridBg and self.money and self.reagentLabel) then
    self.cuSeq = (self.cuSeq or 0) + 1
    return
  end
  -- A theme, font, badge or marker change bumps styleGen, and the paint guards read it (ns.ApplyItemFont,
  -- the badge layout) rather than any per-cell key. A pass that repaints only the cells whose contents moved
  -- would then never ask an untouched cell to dress for the new style, so every link is dropped once when
  -- the generation moves and the pass below redraws the lot. The bank's own layout does exactly this with
  -- its styleGenSeen; the bags cleared every link on every pass before, which is what a quiet transfer's
  -- passes paid for.
  if self.styleGenSeen ~= self.styleGen then
    self.styleGenSeen = self.styleGen
    if self.pool then
      -- The stamp the paint remembers carries the style generation, so this clear is not what forces the
      -- repaint: the bump already did (see paintStamp in Items/ItemButton.lua). The links go too, because
      -- everything that reads a cell's link has to look again.
      for _, b in ipairs(self.pool) do b.link = nil end
    end
    if self.vpool then
      -- The saved box's own pool is dressed by the same pass and has to be redrawn for the new style too.
      for _, b in ipairs(self.vpool) do b.link = nil end
    end
  end
  local cols = self.cols
  -- The header stands still under a geometry change; the transfer chip it arms is repainted by the
  -- trailing full pass.
  if not light then
    self:AnchorHeader()
  end
  -- A forced repaint (the timewalking rescale, an item-cache reset) asks every cell to answer again even
  -- when its own facts still read the same; a light pass moves points and leaves the paint for the full pass.
  local forcePaint = (not light) and (force or self.openForce) or nil
  -- New-on-top keeps new pieces physically at the far end of their bag, so the plain grid draws them there
  -- with no display remap. The move pump is kicked here too, so opening the window tidies any arrivals that
  -- landed while it was shut. In the grouped view the sections own the order, so it does not run there.
  if self.newOnTop and not self.snap and not self:CatMode() then self:ArrangeNew() end
  local size, gap, step = ns.GridMetrics(self.frame, self.iconSize, self.gap)
  self.pxSize, self.pxGap = size, gap
  local i, used, total = 0, 0, 0
  self.byKey = {}
  self.bagSlots = self.bagSlots or {}
  -- Faces stand still under a geometry change; the trailing full pass re-dresses them.
  if not light then
  self.fontPath = ns.Fonts:Current()
  if self.title then ns.FontOnce(self.title, self.fontPath, FONT, ns.OutlineFlags()) end
  if self.money then
    ns.FontOnce(self.money, self.fontPath, FONT + 1, ns.OutlineFlags())
    Theme:Money(self.money)
  end
  if self.reagentLabel then ns.FontOnce(self.reagentLabel, self.fontPath, ns.HeadSize(FONT - 4), ns.OutlineFlags()) end
  if self.bagLabels then
    for i = 1, #self.bagLabels do ns.FontOnce(self.bagLabels[i], self.fontPath, ns.HeadSize(FONT - 4), ns.OutlineFlags()) end
  end
  if self.slotText then ns.FontOnce(self.slotText, self.fontPath, FONT - 3, ns.OutlineFlags()) end
  if self.search then
    ns.FontOnce(self.search, self.fontPath, FONT - 2, ns.OutlineFlags())
    if self.search.Hint then ns.FontOnce(self.search.Hint, self.fontPath, FONT - 2, ns.OutlineFlags()) end
  end
  if self.txBtn then ns.FontOnce(self.txBtn.Text, self.fontPath, FONT - 2, ns.OutlineFlags()) end
  if self.charTag then
    -- The tag's own face is what the slot count and the currency switch are chained off (their LEFT is the
    -- tag's RIGHT), so a re-layout here moves the whole run beside it: seen as the count stepping one
    -- pixel on a pass that changed no number (see ns.FontOnce).
    ns.FontOnce(self.charTag.Text, self.fontPath, FONT - 3, ns.OutlineFlags())
    self:UpdateCharTag()
  end
  if self.frame and self.frame.wpeBar then
    self.frame.wpeBar:Fonts(self.fontPath, FONT - 4)
    self.frame.wpeBar:Size(ns.Density(self.iconSize).moveH)
  end
  end

  -- Recent and Favorites are this character's own live lists, not part of a snapshot: showing them
  -- over another character's cached bags read as if that character had recently touched your items.
  -- So while a foreign snapshot is up they are hidden outright and reserve no height; the window is
  -- purely the cached grid. They come back the moment the view returns to the owner.
  if not self.listLine and self.frame then
    -- One band of accent, the pocket's own seam, under whichever lists are up: Recent and Favorites
    -- are two rows of the same block, so a line between them cut the block in two and left the grid
    -- running into the last row. It sits seven points above the grid, in the middle of the fifteen
    -- that separate them.
    local line = self.frame:CreateTexture(nil, "ARTWORK", nil, 5)
    line:SetColorTexture(Theme:C("accent"))
    Theme:Track(line, function(t) t:SetColorTexture(Theme:C("accent")) end)
    line:Hide()
    self.listLine = line
  end
  if self.snap then
    if ns.Recent and ns.Recent.Hide then ns.Recent:Hide() end
    if ns.Fav and ns.Fav.Hide then ns.Fav:Hide() end
    if self.listLine then self.listLine:Hide() end
    self.recentH, self.favH, self.listGap = 0, 0, 0
  else
    self.recentH = ns.Recent and ns.Recent:Apply(self, PAD, self:BaseTop(), size, gap, forcePaint) or 0
    -- Only a row that is actually there earns the seam: an empty Recent with Favorites under it
    -- would otherwise spend eight points on air above the caption.
    local favOn = (ns.Fav and ns.Fav.Enabled and ns.Fav:Enabled()) and true or false
    self.listGap = (self.recentH > 0 and favOn) and 8 or 0
    self.favH = ns.Fav and ns.Fav:Apply(self, PAD, self:BaseTop() + self.recentH + self.listGap,
                                        size, gap, forcePaint) or 0
    if self.favH == 0 then self.listGap = 0 end
    self:PlaceListLine()
  end

  -- Read once for the pass: every cell is dressed for this one view, so the flag is compared against the
  -- cell's own below rather than asked per cell.
  local cat = self:CatMode()
  -- The grouped view keeps a cell by the slot it stands for, not by its place in the list: when a section
  -- gains or loses a piece the cells behind it move, and a positional pool would hand each of them a
  -- different item and repaint the lot. The map lives on the window while the grouped view is up and is
  -- seeded from the grid's pool the first time the view changes. Snapshots keep their own pool.
  local catCells = (cat and not self.snap and self.pool) and true or nil
  local catMap, catUsed, catOrder, catOwner
  if catCells then
    catMap = self.catCells
    if not catMap then
      catMap = {}
      for _, b in ipairs(self.pool) do
        if b.wpeBag and b.wpeSlot then
          local key = b.wpeBag * 1000 + b.wpeSlot
          if not catMap[key] then catMap[key] = b end
        end
      end
      self.catCells = catMap
    else
      -- A cell the grid has since handed to another slot is no longer the grouped view's to keep.
      for key, b in pairs(catMap) do
        if not b.wpeBag or not b.wpeSlot or (b.wpeBag * 1000 + b.wpeSlot) ~= key then
          catMap[key] = nil
        end
      end
    end
    catUsed, catOrder, catOwner = {}, {}, {}
    for key, b in pairs(catMap) do catOwner[b] = key end
  end

  -- What kind of run each bag makes, filled by the bag loop below before any cell is placed. The colour a
  -- cell is ringed in is read off its bag, and not off the item in it: a player who swaps a quiver or a soul
  -- bag into a slot the sheet already covers changes nothing the cell's own key can see, so without this the
  -- empty cells of the new run kept the bare edge they wore as an ordinary bag's slots. Read once per bag and
  -- not once per cell, since bagRun asks the client for the bag's item every time it is called.
  local runOf = {}
  -- What the ring a cell wears is decided by: the run the bag makes, or the trade it was built for. Read
  -- here beside the run so the paint and the cell key ask the client once per bag and not once per cell.
  local kindOf = {}

  -- The trade a bag was built for, for the cells of one bag. A snapshot draws another character's bags and
  -- has no live container to read, so the kind comes off the item id the box remembered beside the bag's
  -- name; a live slot asks its own bag. Read once per bag, never per cell.
  local function ringKind(bag)
    if not ns.IsForever then return nil end
    if not self.snap then return bagKind(bag) end
    local rec = ns.Vault and ns.Vault.Bag and ns.Vault:Bag("bags", bag)
    return rec and ns.BagItemKind and ns.BagItemKind(rec.id) or nil
  end

  -- Read for every bag before either view places a cell. The grouped view files by category and never walks
  -- the bags as blocks, yet its cells wear the same rings, so a quiver, a soul bag or a trade bag swapped in
  -- while the window was shut has to move the cell keys there too. Read once per bag, never per cell.
  for _, bag in ipairs(ns.playerBags) do
    local run = (ns.IsForever and not self.snap) and bagRun(bag)
    runOf[bag] = run
    kindOf[bag] = run or ringKind(bag)
  end
  -- What stood in each bag slot when the pass last drew it: a same-size swap while the window was shut keeps
  -- the box and the slot counts but changes the caption and the run, so the open compares this identity too.
  if not light and not self.snap then
    local ids = {}
    for _, bag in ipairs(ns.playerBags) do ids[bag] = bagItemID(bag) or false end
    ids[ns.reagentBag] = bagItemID(ns.reagentBag) or false
    self.bagIDs = ids
  end

  -- Whether a bag the pass heard about holds the same piece in this slot as the pass before: the
  -- bucketer lists the slots whose contents changed, so every other slot of that bag has nothing new
  -- to draw. No cached pass, or a changed rule list, marks the whole bag and answers false here.
  local function slotSame(slots, bag, slot)
    local set = slots and slots[bag]
    return set ~= nil and set ~= true and set[slot] ~= true
  end

  local function place(bag, slot, x, y, forceCount)
    local b
    if catCells then
      local key = bag * 1000 + slot
      b = catMap[key]
      if b and (catUsed[b] or catOwner[b] ~= key) then b = nil; catMap[key] = nil end
      if not b then
        -- Prefer a cell no other slot claims this pass. Under pressure take one whose slot has not been
        -- placed yet; the old owner takes another cell when its turn comes.
        for k = 1, #self.pool do
          local c = self.pool[k]
          if c and not catUsed[c] and catOwner[c] == nil then b = c; break end
        end
        if not b then
          for k = 1, #self.pool do
            local c = self.pool[k]
            if c and not catUsed[c] then
              local old = catOwner[c]
              if old then catMap[old] = nil; catOwner[c] = nil end
              b = c; break
            end
          end
        end
        if not b then
          if InCombatLockdown() then self.cold = true; return end
          b = ns.CreateBagItemButton(self.content)
          self.pool[#self.pool + 1] = b
        end
        if not b then return end
        catMap[key] = b
        catOwner[b] = key
      end
      catUsed[b] = true
      i = i + 1
      catOrder[i] = b
    else
      i = i + 1
      b = self:Acquire(i)
      if not b then return end
    end
    local h = b.holder
    local rebound = (b.wpeBag ~= bag or b.wpeSlot ~= slot)
    if rebound then
      if not self.snap then
        h:SetID(bag)
        b:SetID(slot)
        b.wpeBagID = bag
        -- The new-item glow belongs to the slot, not the item, and the paint below is the only other place
        -- that reads it. A geometry-only pass hands cells to other slots without painting them, so without
        -- this a cell that changed hands there would keep the glow of the slot it came from until something
        -- else repainted it. One flag read, and only when a cell actually changes hands.
        if ns.SyncNewItem then ns.SyncNewItem(b) end
      end
      b.wpeBag, b.wpeSlot = bag, slot
    end
    if b.wpeSize ~= size then ns.SnapSize(h, size, size); b.wpeSize = size end
    if b.wpeX ~= x or b.wpeY ~= y then
      h:ClearAllPoints()
      ns.SnapPoint(h, "TOPLEFT", self.content, "TOPLEFT", x, y)
      b.wpeX, b.wpeY = x, y
    end
    -- Light pass: positions only. Links, counts and paint are untouched, so what the cells show survives
    -- the drag and the trailing full pass repaints it.
    if light then
      self.byKey[bag * 1000 + slot] = b
      return
    end
    -- The link is what makes UpdateItemButton paint at all: it repaints only when its key misses, so a cell
    -- that keeps its slot and its recipe is compared and left alone. That is the whole cost of a pass over
    -- a window that is not changing, and it is what lets a transfer re-lay the view out as it goes instead
    -- of hiding the passes behind a timer. Dropped only when something the key cannot see has moved: another
    -- slot bound to this cell, the view the cell is drawn in (the reagent ring reads it), the folded
    -- count standing in for the slot's own, or the run the cell's bag makes (the quiver and the soul bag
    -- wear a ring of their own). A style change (theme, font, badges, markers) bumps styleGen,
    -- and Layout drops every link once for it. A snapshot cell's own paint guard compares the record it was
    -- drawn from, its bag and the style generation as well, so it keeps the same drop-only rules here.
    local run, kind = runOf[bag], kindOf[bag]
    -- A cell that merely changed hands keeps its paint: the guard inside the paint compares the link and every
    -- fact it reads off the slot, so a cell handed another slot that holds the same piece has nothing to redraw,
    -- and one handed a different piece answers with a paint anyway. Dropping the link here on the hand-off alone
    -- was what repainted the whole run of cells after the window had been shut, when the plan shifted by a
    -- block and every cell behind it stood for a slot it did not hold a moment ago.
    -- "No section" has two spellings, nil and false, and a cell that never went through a grouped pass carries
    -- nil while the grid compares against false. Left un-normalised the two count as a change on every pass, and
    -- the whole run of cells dropped its paint and repainted for a view flag that had not moved at all.
    local cellCat = b.wpeCat or false
    -- The run and the trade kind are read the same way: `false` for "none" from the reader, `nil` on a cell that
    -- never had one written. One spelling on both sides, or the comparison is true forever.
    local cellRun, cellKind = b.wpeRun or false, b.wpeKind or false
    local nowRun, nowKind = run or false, kind or false
    if cellCat ~= (cat or false) or b.wpeForce ~= forceCount
       or cellRun ~= nowRun or cellKind ~= nowKind then
      b.link = nil
    end
    -- The run is kept on the cell for the same reason the view is: the next pass compares it against the
    -- bag the cell then stands for, so a bag that turns into a quiver or a soul bag repaints its cells even
    -- though neither the bag, nor the slot, nor the item in it has moved. The kind beside it does the same
    -- for a bag that turns into one of a trade, which changes nothing the run can see.
    b.wpeRun = run or false
    b.wpeKind = kind or false
    -- Combine-stacks: the cell binds one real bag slot (so the secure click is untouched) but draws the
    -- summed count of every folded slot. wpeForce overrides only the number UpdateItemButton shows; nil
    -- clears it, so a cell reused from a merged layout in the plain grid shows its own slot count again.
    b.wpeForce = forceCount
    -- Grouped view rings reagents by item class, not by which bag holds them, so the Reagents section
    -- reads alike; the paint reads this off the cell. Cleared to false so a cell reused in the grid
    -- goes back to the reagent-bag rule.
    b.wpeCat = cat or false
    h:Show(); b:Show()
    local passDirty = self.passDirty
    if self.snap then
      ns.PaintVaultButton(b, ns.Vault:Slot("bags", bag, slot), bag, forceCount, kind)
    elseif passDirty and not forcePaint and not rebound and b.link ~= nil
           and (not passDirty[bag] or slotSame(self.passSlots, bag, slot)) then
      -- The cat pass names the bags that changed and the slots inside them whose contents differ; a
      -- cell that stayed on the same untouched slot still has the facts its last paint read, so only
      -- the crop needs its usual check.
      ns.ApplyIconZoom(b)
    else
      ns.UpdateItemButton(b, forcePaint)
    end
    self.byKey[bag * 1000 + slot] = b
  end
  -- A held hole has to take its turn in the cell pool as well, or every cell behind it is handed a
  -- different widget than last pass and repaints (see LayoutCats). Nothing is drawn for that turn: a cell
  -- is parked hidden. The pool and its counter belong to this pass, so the turn is taken from here and
  -- handed to the grouped layout as a second placer rather than as a counter of its own.
  local function park()
    -- Cells kept by slot need no turn for a held hole: the slot is simply not placed and its cell is
    -- hidden by the tail, while every cell behind it stays where it is. The positional pool still does.
    if catCells then return end
    i = i + 1
    local b = self:Acquire(i)
    if b then
      b.link = nil
      b.holder:Hide()
      b:Hide()
    end
  end

  -- The grid itself, both views: every cell's turn -- its slot, its point and its picture -- is in here,
  -- and the sliced cold read is not, because the reads go to their own queue
  -- (Items/ItemRules.lua).
  local contentH
  if self:CatMode() then
    self.reagentLabel:Hide()
    self:HideBagLabels(0)
    -- The rules seam the grid's containers; the grouped view draws sections, so the grid's own are hidden
    -- on the way in rather than left standing over a page of category headings.
    self:HideRuleLines(0)
    contentH, used, total = self:LayoutCats(place, park, size, gap, step, cols, light)
  else
    -- Every section widget, not just the captions: the headers, drop zones and the Empty section's
    -- sample tiles are all pooled and only hidden from the tail inside LayoutCats, which the grid
    -- branch never runs. Left alone they linger over the grid as stray captions and two empty cells
    -- after a switch back from grouped view.
    self:HideCatLabels(0)
    self:HideCatCounts(0)
    self:HideCatHeaders(0)
    self:HideCatHoles(0)
    -- The crosshairs a run drew between passes belong to the grouped view; the grid draws every slot,
    -- empty ones included, so a mark left over from the grouped arm would stand over a live cell.
    self:HideTouchHoles()
    self:HideCatZones(0)
    self:HideCatGroups(0)
    self:HideEmptyTiles(0)
    -- The grouped anti-jump memory belongs to the grouped view: drop it on the way out, so a switch back
    -- into groups does not reconcile against a stale order from before the grid was shown.
    self.catMemory, self.catHold = nil, nil
    -- The grouped view's cells are rebuilt from the grid's pool the next time it opens.
    self.catCells = nil
    if self.catFree then self.catFree:Hide() end
    local hide = self.hideReagents and true or false
    local merge = (not hide) and self.mergeReagents and true or false
    local rnum = self:Slots(ns.reagentBag)
    self.bagSlots[ns.reagentBag] = rnum
    -- The reagent bag keeps the block it always had: either folded into the main sheet (merge) or drawn
    -- apart under its caption. The per-bag split is that same block idea turned on every bag, and it has no
    -- use for a merged reagent bag, so the two are refused together: the panel greys the merge row out
    -- while the split stands, and the split's own setter releases the merge.
    local splitReag = (not hide) and (not merge) and rnum > 0
    local splitEach = (not merge) and (self.splitBags and true or false)
    -- Names belong to the split blocks: with the split off there is one sheet and one standing section
    -- label for the reagent bag, which is not a container name and is not what this toggle is about.
    local showNames = splitEach and (self.nameBags and true or false)
    -- The gap the block loop opens between two blocks. The split is what brings the slider in; without it
    -- every gap stays the standing section break it has always been, so the reagent bag above or below the
    -- sheet is untouched by a control the player turned to nothing.
    local gapSlider = math.max(0, math.floor(tonumber(self.splitGapBags) or 12))
    local gapBlocks = splitEach and gapSlider or DIV
    local onTop = splitReag and self.reagentTop and true or false

    -- Cells are drawn block by block: one block per bag when the split is on, otherwise every bag's slots
    -- run on as the one sheet they have always been, with the merged reagent slots at its end. The reagent
    -- block is the only one carrying a caption, and it takes the room that caption needs whichever way it
    -- stands, so a split gap tighter than the caption cannot press the two together.
    -- Forever seams the client's extra containers into the one sheet, in the order a player reads them:
    -- what is carried, then ammunition, then reagents, then keys. A quiver or an ammo pouch is an ordinary
    -- bag carried in one of the four bag slots, so its run is picked out by what the bag holds, never by
    -- the slot it stands in -- moving the quiver to another slot moves its block, it does not lose it.
    -- Retail has none of these: one sheet, and the reagent bag as the only block of its own.
    local ammoOn = (ns.IsForever and not splitEach and not self.snap) and true or false
    -- Two switches, one container each, and both mean the container is simply not drawn: a hidden quiver
    -- draws no cell in either view -- it is not folded into the sheet, which is a different thing to ask
    -- for and left the arrows sitting there under no name -- and a hidden keyring draws no key cell, the way
    -- the client's own window draws none while it is shut. The items are not touched: they stay in the bag,
    -- and the client's own window still shows that bag.
    local hideAmmo = (WarpeeDB and WarpeeDB.hideAmmo) and true or false
    -- A second state beside the switch: the quiver laid out with the sheet instead of under a caption of its
    -- own. It only ever means anything in the one sheet -- the split view gives every bag a block, and a
    -- hidden run has nothing to lay out -- and the bronze ring stays either way, since that is what names
    -- the run once its caption is gone.
    local mergeAmmo = (ammoOn and WarpeeDB and WarpeeDB.mergeAmmo) and true or false
    -- The keyring is not a bag, so the split view has no block of its own for it: it takes one, and the same
    -- one the sheet gives it, which is why this switch does not follow the sheet's.
    local showKeys = (ns.IsForever and not self.snap and not (WarpeeDB and WarpeeDB.hideKeys)) and true or false
    -- Two runs of their own, one per kind of container: the same block on screen, different captions.
    local ammoList, soulList, keyList = {}, {}, {}
    local mainList, reagList, blocks = {}, {}, {}
    for _, bag in ipairs(ns.playerBags) do
      local num = self:Slots(bag)
      self.bagSlots[bag] = num
      -- A quiver or an ammo pouch is an ordinary bag carried in a bag slot, so a run switched off takes its
      -- slots out of the window whole, and out of the figures with them -- the same way a hidden reagent
      -- bag takes part in neither. The bag keeps its recorded slot count, since every other pass over the
      -- bags reads that table.
      -- Retail has no such bag to look for, so the question is not even asked there.
      local run = runOf[bag]
      if not (run and hideAmmo) then
        total = total + num
        used = used + self:Taken(bag)
        local list
        if splitEach then list = {}
        elseif run == "ammo" and not mergeAmmo then list = ammoList
        elseif run == "soul" and not mergeAmmo then list = soulList
        else list = mainList end
        for slot = 1, num do list[#list + 1] = { bag, slot } end
        if splitEach and #list > 0 then blocks[#blocks + 1] = { list = list, bag = bag } end
      end
    end
    if rnum > 0 then
      total = total + rnum
      used = used + self:Taken(ns.reagentBag)
      -- Listed whenever the reagent slots are drawn: merged into the main grid or as a block of their own.
      -- A hidden reagent bag draws no cell, so it takes part in neither.
      if merge or splitReag then
        for slot = 1, rnum do reagList[#reagList + 1] = { ns.reagentBag, slot } end
      end
    end
    local reagBlock = splitReag and { list = reagList, reagent = true, bag = ns.reagentBag } or nil
    if merge then
      for i = 1, #reagList do mainList[#mainList + 1] = reagList[i] end
    end
    if showKeys and KEYRING then
      local knum = keyringSize()
      self.bagSlots[KEYRING] = knum
      -- Keys take no part in the count: the header figure, the gauge and the free-slot number keep reading
      -- the bags alone, as they did while the keyring stood in the client's own window.
      for slot = 1, knum do keyList[#keyList + 1] = { KEYRING, slot } end
    end
    -- The order the blocks stand in: the reagent block takes the head when it is set to sit on top and the
    -- tail otherwise. With the split on the run is already one block per bag, so on top means the front of
    -- that list, and put() only appends, so the reagent block goes in there on its own. Without a split the
    -- sheet is the one unbroken block it has always been and the two are put down in order.
    local sheet = (not splitEach) and #mainList > 0 and { list = mainList } or nil
    local function put(a, b)
      if a then blocks[#blocks + 1] = a end
      if b then blocks[#blocks + 1] = b end
    end
    local keyBlock = #keyList > 0 and { list = keyList, keys = true } or nil
    if ammoOn then
      -- The runs are named by their captions rather than seamed off by a rule: a hairline between two runs
      -- said only that something changed, and an empty run under the sheet read as a stray row of slots.
      local ammoBlock = #ammoList > 0 and { list = ammoList, run = "ammo" } or nil
      local soulBlock = #soulList > 0 and { list = soulList, run = "soul" } or nil
      -- "Reagents on top" still means the head of the grid, so that setting keeps its one meaning here: the
      -- reagent run moves in front of the sheet rather than to the front of a section order it no longer has.
      -- Put down one at a time, never as one list with holes in it: a merged quiver leaves ammoBlock nil, and
      -- the length of a table with a nil in the middle is whatever the engine decides that pass -- which took
      -- the reagent block and the keys below it out of the window with it.
      if onTop then
        put(reagBlock, sheet)
        put(ammoBlock, soulBlock)
      else
        put(sheet, ammoBlock)
        put(soulBlock, reagBlock)
      end
      if keyBlock then blocks[#blocks + 1] = keyBlock end
    else
      if onTop and splitEach then
        table.insert(blocks, 1, reagBlock)
      elseif onTop then
        put(reagBlock, sheet)
      else
        put(sheet, reagBlock)
      end
      -- The keys take the last block in this view too: with the split on, every bag above is a block of its
      -- own, so the keyring is simply one more, after the bags and the reagent block alike.
      if keyBlock then blocks[#blocks + 1] = keyBlock end
    end

    -- The cell flow of one block: every slot in physical order, so the items pack from the origin corner
    -- and free slots trail behind. New-on-top needs no special path here: the pump has already moved the
    -- new pieces to the far end of their bag, so drawing the slots in order shows them there honestly.
    -- Reverse and fill-up act inside a block, so with the split on each bag turns over on its own instead
    -- of the whole sheet, and the bags keep the order they are stored in.
    local y, rTop, capN, ruleN = 0, nil, 0, 0
    for bi = 1, #blocks do
      local blk = blocks[bi]
      local list = blk.list
      local count = #list
      local rows = math.max(1, math.ceil(count / cols))
      -- What the block is captioned with: the client's own name for its bag, asked once the split draws
      -- the blocks apart. With the split off there is nothing here to name, and the reagent block keeps
      -- the label it has always had. A captioned block widens its own gap to hold the caption.
      local capText = (showNames and blk.bag ~= nil) and bagCaption(blk.bag, not self.snap) or nil
      -- The client's two extra containers are named where they stand. The names come out of the locale
      -- tables, so a translated client reads its own word for them, and they carry a capital first
      -- letter only -- the same face as the reagent caption beside them.
      -- Each run names the container it came from: a quiver and an ammo pouch are ammunition, a soul bag
      -- is a warlock's shards, and a caption saying the wrong one of the two would be a lie over the bag.
      if not capText then
        if blk.run == "ammo" then capText = ns.L["Ammo"]
        elseif blk.run == "soul" then capText = ns.L["Soul shards"]
        elseif blk.keys then capText = ns.L["Keys"] end
      end
      -- The room a caption needs is only owed where one is actually drawn: with the names off the blocks
      -- stand the slider's gap apart but never closer than the slot spacing, so a grid whose cells are
      -- spread on the slot-spacing slider keeps the same air between one bag's block and the next instead
      -- of letting the two blocks meet edge to edge; the reagent caption of the unsplit grid keeps the
      -- standing section break it has always had.
      local reagName = blk.reagent and not splitEach
      -- The caption is built before its block is placed so its height is known: the first block opens the
      -- content and takes only its own caption's room over its cells, never the inter-block gap, or the gap
      -- slider would pile empty air over the topmost bag.
      local lbl, capH = nil, 0
      if capText then
        capN = capN + 1
        lbl = self:BagLabel(capN)
        lbl:ClearAllPoints()
        lbl:SetText(capText)
        -- The ammo and the key runs wear the very ink their cells are ringed in -- bronze and violet, one
        -- container each -- so a caption and the outline under it read as one thing; every other block keeps
        -- the accent (or the reagent green).
        local colKey = blk.reagent and "reagent" or "accent"
        if blk.run then colKey = "ammo" elseif blk.keys then colKey = "keys" end
        lbl:SetTextColor(Theme:C(colKey))
        capH = math.ceil(lbl:GetStringHeight() or 0)
        if capH <= 0 then capH = FONT end
      elseif reagName then
        capH = math.ceil(self.reagentLabel:GetStringHeight() or 0)
        if capH <= 0 then capH = FONT end
      end
      -- The room a caption takes over its cells is measured, never the standing floor alone: "Heading size"
      -- adds points to the name and leaves CAP_ROOM where it was, so a raised caption ran up into the last
      -- row of the block above it -- a few points at the first step, and the whole of the name at the top of
      -- the slider. Six points over its own cells and two of air under the block above, whatever the heads
      -- are set to; the gap slider opens the air above the name rather than under it.
      local capRoom = capH > 0 and (capH + 8) or 0
      local blockGap = (capText or reagName) and math.max(gapBlocks, CAP_ROOM, capRoom) or math.max(gapBlocks, gap)
      local above = blockGap
      if bi == 1 then above = capRoom end
      y = y + above
      local top = y
      -- The seam over a run that starts a new container: the gap between two blocks is already there, so
      -- the line costs the window no height, and half of it lands in the air on either side.
      if blk.rule then
        ruleN = ruleN + 1
        local line = self:RuleLine(ruleN)
        -- A captioned run owns the air directly over its cells, so the rule takes the middle of what is left
        -- above the caption instead of the middle of the whole gap, which would draw it through the words.
        local air = above
        if capText or reagName then
          local ch = math.ceil((lbl or self.reagentLabel):GetStringHeight() or 0)
          if ch <= 0 then ch = FONT end
          air = math.max(1, above - ch - 6)
        end
        local ly = top - above + math.floor(air / 2)
        line:ClearAllPoints()
        ns.SnapPoint(line, "TOPLEFT", self.content, "TOPLEFT", 0, -ly)
        ns.SnapPoint(line, "TOPRIGHT", self.content, "TOPRIGHT", 0, -ly)
        line:Show()
      end
      for k = 1, count do
        local j = self.revFill and (count - k + 1) or k
        local col, row = Layout.Cell(j, cols)
        if self.fillUp then row = rows - 1 - row end
        place(list[k][1], list[k][2], col * step, -(top + row * step))
      end
      -- A block caption wears the accent the category captions wear, since it names a run of cells the same
      -- way they do; the reagent block keeps the green its own standing label has always been drawn in.
      -- The caption rides its own block, not the gap over it: bottom-anchored a few pixels over the
      -- block's first row, so a wider split gap opens over the name instead of carrying the name up to the
      -- block before it. The gap floor (CAP_ROOM) always leaves room for this.
      if lbl then
        lbl:SetPoint("BOTTOMLEFT", self.content, "TOPLEFT", 2, -(top - 6))
        lbl:Show()
      end
      -- The block's place in the run, on the right end of its own caption line.
      local ord = capText and bagOrdinal(blk.bag, not self.snap, splitEach) or nil
      if ord then
        local fs = self:BagOrdLabel(capN)
        fs:ClearAllPoints()
        fs:SetText(ord)
        fs:SetPoint("BOTTOMRIGHT", self.content, "TOPRIGHT", -2, -(top - 6))
        fs:Show()
      elseif capText then
        self:BagOrdLabel(capN):Hide()
      end
      -- Bottom-anchored the way a block caption is: six points over the reagent cells, not at the top of the
      -- gap, so the standing label and the pooled ones keep the same distance to what they name.
      if blk.reagent then rTop = top - 6 - capH end
      y = top + Layout.GridHeight(rows, step, size)
    end
    self:HideBagLabels(capN)
    self:HideRuleLines(ruleN)
    -- A grid with no block at all takes the height of one row: a snapshot of a character with no slots is
    -- the only way there, and a content frame sized to nothing would take the window down with it.
    contentH = #blocks > 0 and y or size
    -- With the split on, the reagent block is captioned out of the same pool as every other block, so its
    -- own label stands down rather than double it up.
    if rTop and not splitEach then
      self.reagentLabel:ClearAllPoints()
      ns.SnapPoint(self.reagentLabel, "TOPLEFT", self.content, "TOPLEFT", 2, -rTop)
      self.reagentLabel:Show()
    else
      self.reagentLabel:Hide()
    end
  end

  -- The currencies stand under the grid, seamed off by their own hairline: measured before the window is
  -- sized, seated once it is (a light pass seats positions only, the trailing full pass paints too).
  local gridH = contentH
  -- Kept for the row's own settle (see SyncRows): the currency band is placed against the grid's height,
  -- and a re-seat of the content must put it back without measuring the grid again.
  self.gridH = gridH
  local curH = self:CurrencyMeasure(size, gap, cols)
  if curH > 0 then contentH = contentH + curH end

  if catCells then
    -- Placed cells first in display order, then every cell this pass did not use: the loops over the
    -- shown cells and the hide pass below read the pool by place.
    local old = self.pool
    local out = {}
    for k = 1, i do out[k] = catOrder[k] end
    for k = 1, #old do
      local b = old[k]
      if b and not catUsed[b] then out[#out + 1] = b end
    end
    self.pool = out
    for key, b in pairs(catMap) do
      if not catUsed[b] or catOwner[b] ~= key then catMap[key] = nil end
    end
  end
  local active, idle = self:Pool(), (self.snap and self.pool or self.vpool)
  for j = i + 1, #active do active[j].holder:Hide() end
  for _, b in ipairs(idle) do if b.holder:IsShown() then b.holder:Hide() end end
  if light then
    -- Positions only: the window size follows the drag, everything the cells show is left alone for the
    -- trailing full pass.
    self.shown, self.used, self.total = i, used, total
    self:Resize(contentH)
    self:CurrencyPlace(size, gap, self.viewH or gridH, true)
    self.cuSeq = (self.cuSeq or 0) + 1
    return
  end
  -- The clean-up button acts on the live grid slots (sort + stack merge) whatever view is shown. In the
  -- category view the grouped picture does not visibly change, but the underlying grid is tidied for the
  -- next switch back. Only a snapshot has no live container to act on, so it alone hides the button.
  if self.sortBtn then self.sortBtn:SetShown(not self.snap) end
  if self.reagentBtn then self:PaintReagents() end
  -- The currency switch carries the row's state in its fill, and a layout is what follows a flip from
  -- either end: the settings row and the currency panel's own tick both land here through Cur:Apply.
  -- Painting it with the reagent switch keeps the two header marks in step with the same pass that
  -- reseats or removes the row under them.
  if self.curBtn then self:PaintCurrencies() end
  -- The pocket button opens the pocket and nothing else, so a pocket that is switched off takes the
  -- button off the row with it -- the row chains through the shown buttons only, so nothing is left
  -- standing in its place. The view switch lives on the bags button. While POCKET_BTN is off the
  -- button stays hidden whatever the switch says: it is built, and it is not on the row.
  if self.pocketBtn then
    self.pocketBtn:SetShown(POCKET_BTN and ns.Pocket and ns.Pocket:Enabled() and true or false)
  end
  -- A context edge moved by this pass's own VendorState used to repaint the whole pool here, and the tail of
  -- this pass repaints it again (ApplySearch, BrowseState): two full passes one after the other for one open.
  -- The flag lets RefreshBagDim keep what only it can do
  -- -- move the blocked generation and drop the armed query -- and leave the cells to the pass already
  -- running. The generation still moves before the tail, so the tail asks the client again per cell.
  self.inPass = true
  self:VendorState()
  self.inPass = nil
  -- The snapshot is the one thing here that costs a scan of every bag, and a plain
  -- repaint cannot change it: same cells, same contents, same picture. Only the points
  -- that open the window or move what is in it ask for the capture.
  if capture and not self.snap then ns.Vault:Capture("bags") end
  self:BrowseState()
  self.shown, self.used, self.total = i, used, total
  self:Resize(contentH)
  self:CurrencyPlace(size, gap, self.viewH or gridH)
  if self.bagWindow and self.bagWindow:IsShown() then self:LayoutBagWindow() end
  self:UpdateMeta()
  local queuedNew, queuedCool = self.openNew, self.openCool
  self.openNew, self.openCool = nil, nil
  self:ApplySearch()
  -- What this pass leaves the dim rules answering, kept on the window. An edge that arrives after it with
  -- the same answer has nothing to draw, and that second pass is exactly what a cold open paid twice: the
  -- client's own item-context event lands on the same frame as the window and repainted the whole pool for
  -- a picture the pass had just drawn (see the gate in ns.RefreshBagDim).
  self.dimPainted = ns.DimSig and ns.DimSig() or nil
  if ns.Pocket then ns.Pocket:Refresh() end
  -- What the next open compares against. A light pass returned above: it moved points, not the picture.
  -- A full pass repaints everything it deferred while the window was shut, so every deferred flag is
  -- answered by it.
  self.openSig = self:LayoutSig()
  self.openPaint, self.openQuests, self.openLocks, self.openForce = nil, nil, nil, nil
  -- A new-item glow or a cooldown queued while the window was shut is not part of the paint guard: an
  -- unchanged cell takes its early return and would never read either. Answer them here instead, after the
  -- pass has placed the cells; while hidden they queue themselves again for the open.
  if queuedNew then self:RefreshNewItems() end
  if queuedCool then self:RefreshCooldowns() end
  self.cuSeq = (self.cuSeq or 0) + 1
  self:RefreshHoverTip()
end

-- Everything a full pass owns that a repaint cannot express: the paint generation (theme, font, badges,
-- markers), the face, the geometry, the view, the rows' own height and the pixel scale. A setter that
-- changes one of these calls Layout by itself while the window is up; the signature is what catches a
-- change made while it was shut, when there was no pass to carry it.
function Bags:LayoutSig()
  return table.concat({
    tostring(self.styleGen or 0), tostring(self.fontPath),
    tostring(self.iconSize), tostring(self.gap), tostring(self.cols),
    tostring(self.bagView), tostring(self.snap and true or false),
    tostring(self.splitBags and true or false), tostring(self.splitGapBags),
    tostring(self.nameBags and true or false), tostring(self.mergeReagents and true or false),
    tostring(self.hideReagents and true or false), tostring(self.reagentTop and true or false),
    tostring(self.revFill and true or false), tostring(self.fillUp and true or false),
    tostring(self.newOnTop and true or false), tostring(self.showGauge and true or false),
    tostring(ns.Fav and ns.Fav:Enabled() and true or false),
    tostring(ns.Recent and ns.Recent:BagsOn() and true or false),
    tostring(self.curStrip ~= false),
    tostring(WarpeeDB and WarpeeDB.curDir or "center"),
    tostring(self.frame and self.frame:GetEffectiveScale() or 0),
  }, ":")
end

-- A bag that grew, shrank or was swapped for another while the window was shut changes the block it makes or
-- the caption it carries, which only the full pass can do. The count is the container's own; the identity is
-- the item standing in the bag slot, so a same-size swap still re-reads the names, runs and block grouping.
function Bags:SlotsMoved()
  local have = self.bagSlots or {}
  local ids = self.bagIDs or {}
  -- A container the last pass never recorded is not a container that moved. The grouped view records none of
  -- them -- its plan is filed by the category list and never walks the bags as blocks -- and reading a missing
  -- entry as zero made every grouped open answer "a bag grew": the full pass, forever, which is the whole of
  -- why a warm grouped open paid a pass the grid never did. A container that really changes raises a bag
  -- event, and that fills the dirty set, which the open checks on its own.
  for _, bag in ipairs(ns.playerBags) do
    local was = have[bag]
    if was ~= nil and was ~= (C_Container.GetContainerNumSlots(bag) or 0) then return true end
    local wasId = ids[bag]
    if wasId ~= nil and wasId ~= (bagItemID(bag) or false) then return true end
  end
  local reg = have[ns.reagentBag]
  if reg ~= nil and reg ~= (C_Container.GetContainerNumSlots(ns.reagentBag) or 0) then return true end
  local regId = ids[ns.reagentBag]
  return regId ~= nil and regId ~= (bagItemID(ns.reagentBag) or false)
end

-- What the grouped picture is made of, as one string: the list's own shape in order (every entry's id, the
-- rules it files by, the window it is hidden in, whether it is switched on, the pieces pinned to it) and the
-- search the view is filtered by. It says nothing about what is in the bags -- a bag that moved is the dirty
-- set's business -- only about the rules that decide where a piece lands, so a warm open can tell "the same
-- sections, the same cells" from "the list changed while the window was shut". A marker carries no id of its
-- own, so its own fields are what tell one from another, and the pins travel as their ids in order -- a count
-- beside a sum reads the same for {100, 200} and {140, 160}, while walking a section's pins is a handful of
-- keys, not the bag.
function Bags:CatPlanSig()
  local out = {}
  local Cats = ns.Categories
  local list = (Cats and Cats:List()) or {}
  for i = 1, #list do
    local c = list[i]
    local ids
    if type(c.pins) == "table" then
      ids = {}
      for id in pairs(c.pins) do ids[#ids + 1] = id end
      table.sort(ids)
    end
    local hide = 0
    if type(c.hide) == "table" then
      if c.hide.bags then hide = hide + 1 end
      if c.hide.bank then hide = hide + 2 end
      if c.hide.warband then hide = hide + 4 end
    end
    out[#out + 1] = table.concat({ c.head and "head" or "", c.div and "div" or "",
      tostring(c.id), tostring(c.head), tostring(c.name),
      tostring(c.search), tostring(c.sort), tostring(c.prio),
      -- A row switched off files nothing, so its section leaves the view: that is a different picture, not a
      -- repaint.
      c.enabled == false and "off" or "",
      -- A folded band draws its heading and none of its sections. The fold lives on the marker itself
      -- (Cats:Folded); the old WarpeeDB.catCollapsed set is cleared at login and holds nothing.
      c.folded and "fold" or "",
      hide, table.concat(ids or {}, ",") }, "|")
  end
  out[#out + 1] = "q:" .. tostring(self.query or "")
  -- Whether the fold is lifted right now is part of the picture, not a repaint. A plan filed while a
  -- trade, a mail or a merchant had it lifted draws every physical stack; resumed onto after that
  -- window closed, it leaves the grid unfolded until something else lays it out. Read live, so the open
  -- compares what the plan drew against what the view would draw now.
  if WarpeeDB and WarpeeDB.catCombine then
    out[#out + 1] = (ns.SplitWindowOpen and ns.SplitWindowOpen()) and "split" or "whole"
  end
  return table.concat(out, ";")
end

-- Whether the open needs the full pass. The first open of a session always does; after that only a change
-- the last full pass could not have carried does: style, face, geometry, view, a slot count, a snapshot.
function Bags:NeedsLayout()
  -- Why this open is paying for the full pass, one word per question that said yes. Nothing in the addon reads
  -- it -- the decision is made by the answers, not by the word -- but it names the branch, so an open that
  -- looked slow is explained instead of guessed at. A recorded reference to a literal, no string built.
  local function yes(why) self.openPath = why; return true end
  if not (self.byKey and self.openSig) then return yes("first") end
  -- A pool warmed in combat refused its cells: the last pass drew only what it could, and a warm open
  -- must not keep that half-grid. The old full pass on every open healed it; the decision does now.
  if self.cold or not self.warmed then return yes("cold-pool") end
  if self.snap then return yes("snapshot") end
  -- The grouped view used to take the full pass on every open, because nothing in the signature above says
  -- what its plan is made of: the buckets are filed by the category list, not by the geometry, and the plan
  -- was dropped with the window. So a warm grouped open re-filed every slot, laid the sections out again and
  -- walked every cell's paint guard. It is a full pass only
  -- when the picture it left is no longer the right one: the list (a category renamed, reordered, hidden,
  -- re-pinned or folded, a different search) or a bag that moved while the window was shut.
  if self:CatMode() then
    if not self.catPlanSig then return yes("cat-no-plan") end
    if self.catPlanSig ~= self:CatPlanSig() then return yes("cat-list") end
    if next(self.dirty) ~= nil then return yes("cat-dirty") end
  end
  if self.openSig ~= self:LayoutSig() then return yes("signature") end
  if self:SlotsMoved() then return yes("slots") end
  self.openPath = nil
  return false
end

-- The warm open: every cell still holds the picture the last pass gave it and no point moved. What is
-- left is what changed while the window was shut -- the dirty set the update pass keeps aside now -- and
-- the status the header reads off the world. A cell is repainted where it stands, exactly as the
-- incremental pass does while the window is up; nothing is re-placed and no slot is re-read in bulk.
function Bags:Resume()
  -- The warm open's own VendorState (at its tail) is the only pass over the cells this open makes, so the
  -- mark that says "a full pass is running" must be down here whatever the last pass left behind.
  self.inPass = nil
  -- The anti-jump memory was dropped when the window hid, and a warm open runs no full pass to build it
  -- again: a piece that leaves right after the open would reconcile against nothing and draw no crosshair,
  -- while every later one would. A warm open only happens while nothing in the bags changed (a dirty bag
  -- sends the open to the full pass), so the picture resumed onto is the one the last full pass filed:
  -- take the memory back from those buckets.
  if self:CatMode() and not self.snap and not self.catMemory and self.catCache and self.catCache.b then
    self.catMemory = ns.Categories:CaptureMemory(self.catCache.b, true)
  end
  -- A row that was cold (built in combat, when the cell factory refuses) has nothing to show, and the
  -- open is its first chance to build out of combat. A row that exists and did not change needs nothing.
  if (ns.Recent and ns.Recent.cold) or (ns.Fav and ns.Fav.cold) then
    if ns.Recent and ns.Recent.Refresh then ns.Recent:Refresh() end
    if ns.Fav and ns.Fav.Refresh then ns.Fav:Refresh() end
  end
  -- Cell state that changes without the bags changing: quest rings, the new-item glow, cooldowns, the
  -- lock greying and the paint a late verdict or an item-cache change drops. Each was skipped while the
  -- window was shut, so the open answers for it here instead of leaving a stale ring until the next pass.
  if self.openNew then self.openNew = nil; self:RefreshNewItems() end
  if self.openQuests then self.openQuests = nil; self:RefreshQuests() end
  if self.openCool then
    self.openCool = nil
    self:RefreshCooldowns()
    -- The favorites row keeps its own cooldown pass and hides itself while the window is shut; the warm open
    -- has no full pass to ask it again, so it is asked here beside the grid.
    if ns.Fav and ns.Fav.Cooldowns then ns.Fav:Cooldowns() end
  end
  if self.openLocks then
    for key in pairs(self.openLocks) do
      local b = self.byKey and self.byKey[key]
      if b then ns.UpdateItemLock(b) end
    end
    self.openLocks = nil
  end
  local paint, forced = self.openPaint, self.openForce
  self.openForce = nil
  if paint then
    self.openPaint = nil
    if type(paint) == "table" and not forced then
      -- Only the cells that hold a link whose verdict moved while the window was shut. RepaintLinks walks
      -- the pool, but a cell that does not hold one of these links is never handed to the paint: a verdict
      -- for a bank piece costs the bags no cells at all, not a whole-pool pass.
      if self.RepaintLinks then self:RepaintLinks(paint) end
    else
      -- A wholesale repaint (an item-cache event, or a forced one such as the timewalking rescale) is not one
      -- link's business: every cell is painted, and the guard inside decides whether it has to draw.
      for i = 1, (self.shown or 0) do
        local b = self.pool and self.pool[i]
        if b then
          ns.UpdateItemButton(b, forced); self:ApplyToButton(b)
        end
      end
    end
    if ns.Recent and ns.Recent.Refresh then ns.Recent:Refresh(forced) end
    if ns.Fav and ns.Fav.Refresh then ns.Fav:Refresh(forced) end
    if ns.Pocket then ns.Pocket:Refresh() end
  end
  local dirty = self.dirty
  if next(dirty) ~= nil then
    -- New-on-top first: it moves a fresh piece to its bag's far end, and the repaint below should show
    -- where it landed. The move answers with bag events, which come back through the shown pass.
    if self.newOnTop and not self.snap then self:ArrangeNew() end
    for bag in pairs(dirty) do
      local num = C_Container.GetContainerNumSlots(bag) or 0
      for slot = 1, num do
        local b = self.byKey and self.byKey[bag * 1000 + slot]
        if b then ns.UpdateItemButton(b); self:ApplyToButton(b) end
      end
    end
    if ns.Vault then ns.Vault:Capture("bags", dirty) end
    self.dirty = {}
    -- The counters read the bags, not the cells: a move changes the used count, and gold can have been
    -- earned with the window shut.
    local used = 0
    for _, bag in ipairs(ns.playerBags) do used = used + self:Taken(bag) end
    if (C_Container.GetContainerNumSlots(ns.reagentBag) or 0) > 0 then
      used = used + self:Taken(ns.reagentBag)
    end
    self.used = used
    -- The rows locate their pins by bag and slot: a move is theirs to re-read. They ask for the full pass
    -- themselves when the change moved their height.
    if ns.Recent and ns.Recent.Refresh then ns.Recent:Refresh() end
    if ns.Fav and ns.Fav.Refresh then ns.Fav:Refresh() end
    if ns.Pocket then ns.Pocket:Refresh() end
  end
  -- The header marks follow the world as well (merchant, banker, the pocket switch): a context edge that
  -- changed them ran while there was no window to paint, so the open asks again. VendorState carries the
  -- blocked-cell repaint and the sell coin with it.
  if self.sortBtn then self.sortBtn:SetShown(not self.snap) end
  if self.reagentBtn then self:PaintReagents() end
  if self.curBtn then self:PaintCurrencies() end
  if self.pocketBtn then
    self.pocketBtn:SetShown(POCKET_BTN and ns.Pocket and ns.Pocket:Enabled() and true or false)
  end
  self:VendorState()
  self:UpdateMeta()
  self:RefreshHoverTip()
end

-- Taint: the category view makes no cell of its own. It reuses the same pooled buttons the grid
-- places, re-bound to their slot by the shared placer, so the live window's secure right click and
-- drag stay intact and no new taint surface appears. A snapshot groups too: it draws the same
-- display-only vault cells the grid draws for a cached character, bucketed from the Vault record
-- instead of a live container, so there is still nothing secure to taint.
function Bags:CatMode()
  return self.bagView == "cat"
end

-- One pooled caption per section, kept on the content frame so it moves with the cells.
function Bags:CatLabel(i)
  self.catLabels = self.catLabels or {}
  local fs = self.catLabels[i]
  if not fs then
    fs = Theme:Label(self.content, ns.HeadSize(FONT - 4), "ink")
    fs:SetJustifyH("LEFT")
    self.catLabels[i] = fs
  end
  return fs
end

function Bags:HideCatLabels(from)
  if not self.catLabels then return end
  for i = (from or 0) + 1, #self.catLabels do
    if self.catLabels[i] then self.catLabels[i]:Hide() end
  end
end

-- One pooled caption per bag block of the split grid, kept on the content frame so it travels with the
-- cells it names. The reagent bag has its own label standing from before this pool existed, so that one
-- keeps its look; these are what the bags drawn around it are called.
function Bags:BagLabel(i)
  self.bagLabels = self.bagLabels or {}
  local fs = self.bagLabels[i]
  if not fs then
    fs = Theme:Label(self.content, ns.HeadSize(FONT - 4), "dim")
    fs:SetJustifyH("LEFT")
    self.bagLabels[i] = fs
  end
  ns.FontOnce(fs, self.fontPath or ns.Fonts:Current(), ns.HeadSize(FONT - 4), ns.OutlineFlags())
  return fs
end

-- The place number that rides the right end of a block's caption, pooled by block like the caption itself
-- and right justified so it lands on the grid's own edge.
function Bags:BagOrdLabel(i)
  self.ordLabels = self.ordLabels or {}
  local fs = self.ordLabels[i]
  if not fs then
    fs = Theme:Label(self.content, ns.HeadSize(FONT - 4), "dim")
    fs:SetJustifyH("RIGHT")
    self.ordLabels[i] = fs
  end
  ns.FontOnce(fs, self.fontPath or ns.Fonts:Current(), ns.HeadSize(FONT - 4), ns.OutlineFlags())
  return fs
end

-- The rule that seams one container's run off from the next in the Forever grid. A hairline the width of
-- the cells, drawn in the gap the blocks already leave: a caption over every run would spend a row of the
-- window on a name the player reads off the cells anyway, and the blocks here are containers, not sorts of
-- thing. Pooled like the captions and kept on the content frame, so a rule never outlives what it seamed.
function Bags:RuleLine(i)
  self.ruleLines = self.ruleLines or {}
  local t = self.ruleLines[i]
  if not t then
    t = Theme:Rect(self.content, "strokeSoft", "ARTWORK")
    ns.PixelLine(t, 1)
    self.ruleLines[i] = t
  end
  return t
end

function Bags:HideRuleLines(from)
  if not self.ruleLines then return end
  for i = (from or 0) + 1, #self.ruleLines do
    if self.ruleLines[i] then self.ruleLines[i]:Hide() end
  end
end

function Bags:HideBagLabels(from)
  local pools = { self.bagLabels, self.ordLabels }
  for _, pool in ipairs(pools) do
    if pool then
      for i = (from or 0) + 1, #pool do
        if pool[i] then pool[i]:Hide() end
      end
    end
  end
end

-- The count that rides opposite each caption, one pooled fontstring per section like the label,
-- right justified so it lands on the grid's own edge.
function Bags:CatCount(i)
  self.catCounts = self.catCounts or {}
  local fs = self.catCounts[i]
  if not fs then
    fs = Theme:Label(self.content, ns.HeadSize(FONT - 4), "dim")
    fs:SetJustifyH("RIGHT")
    self.catCounts[i] = fs
  end
  return fs
end

function Bags:HideCatCounts(from)
  if not self.catCounts then return end
  for i = (from or 0) + 1, #self.catCounts do
    if self.catCounts[i] then self.catCounts[i]:Hide() end
  end
end

-- A band carries no bag and no slot, so it is display only and adds no taint surface.
function Bags:CatGroupLine(i)
  self.catGLines = self.catGLines or {}
  local t = self.catGLines[i]
  if not t then
    t = Theme:Rect(self.content, "strokeSoft", "ARTWORK")
    ns.PixelLine(t, 1)
    self.catGLines[i] = t
  end
  return t
end

function Bags:CatGroupLabel(i)
  self.catGLabels = self.catGLabels or {}
  local fs = self.catGLabels[i]
  if not fs then
    fs = Theme:Label(self.content, ns.HeadSize(FONT - 2), "band")
    fs:SetJustifyH("LEFT")
    self.catGLabels[i] = fs
  end
  return fs
end

function Bags:CatGroupCaret(i)
  self.catGCarets = self.catGCarets or {}
  local t = self.catGCarets[i]
  if not t then
    t = ns.Triangle(self.content, "down", 9, 9, "dim")
    self.catGCarets[i] = t
  end
  return t
end

function Bags:CatGroupCount(i)
  self.catGCounts = self.catGCounts or {}
  local fs = self.catGCounts[i]
  if not fs then
    fs = Theme:Label(self.content, ns.HeadSize(FONT - 4), "dim")
    fs:SetJustifyH("LEFT")
    self.catGCounts[i] = fs
  end
  return fs
end

function Bags:CatGroupHead(i)
  self.catGHeads = self.catGHeads or {}
  local b = self.catGHeads[i]
  if not b then
    b = ns.CreateSectionHead(self.content, function() self:Layout() end)
    self.catGHeads[i] = b
  end
  return b
end

function Bags:HideCatGroups(from)
  local from = (from or 0) + 1
  if self.catGLines then
    for i = from, #self.catGLines do if self.catGLines[i] then self.catGLines[i]:Hide() end end
  end
  if self.catGLabels then
    for i = from, #self.catGLabels do if self.catGLabels[i] then self.catGLabels[i]:Hide() end end
  end
  if self.catGCarets then
    for i = from, #self.catGCarets do if self.catGCarets[i] then self.catGCarets[i]:Hide() end end
  end
  if self.catGCounts then
    for i = from, #self.catGCounts do if self.catGCounts[i] then self.catGCounts[i]:Hide() end end
  end
  if self.catGHeads then
    for i = from, #self.catGHeads do if self.catGHeads[i] then self.catGHeads[i]:Hide() end end
  end
end

-- The click target over a caption strip: a transparent pooled button covering the caption row, so a
-- piece on the cursor can be dropped anywhere along the strip to be filed by hand. It carries the
-- section id, set fresh each layout. The caption is not tinted on hover: see the note on the scripts.
function Bags:CatHeader(i)
  self.catHeaders = self.catHeaders or {}
  local btn = self.catHeaders[i]
  if not btn then
    btn = CreateFrame("Button", nil, self.content)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- A drop on a caption sets the piece down like a drop anywhere else on the body: it joins the bags
    -- and files under its own category by the rules, no forced pin to this section. DropToBackground
    -- handles the worn-piece unequip and clears the cursor.
    local function drop() self:DropToBackground() end
    btn:SetScript("OnReceiveDrag", drop)
    -- Left click drops a held piece; right click sends the whole category to an open bank, the way a
    -- manual right click on each item would. The two never overlap: a right click is only ever a
    -- transfer, and a drop rides the left button or OnReceiveDrag.
    btn:SetScript("OnClick", function(s, button)
      if button == "RightButton" then self:TransferCategory(s.wpeSlots) else drop() end
    end)
    -- No tint on hover. A caption used to jump to accentInk on the way in and back to the accent on the way
    -- out, which repainted a part-strength heading as a full one and made the two levels of heading flash
    -- their "real" colours under the cursor. The strip is still the target -- it takes the drop, the right
    -- click and the tips -- it just does not change colour to say so.
    -- A caption cut to fit its section shows the whole name on hover, so nothing is lost to the
    -- ellipsis. Only a truncated one reads out; a name that fit speaks for itself. The right-click hint
    -- rides along only while a banker is open, when the click would actually do it. Both go on the
    -- addon's own tip: the game's tooltip is built for item links and drew this one sentence in a box
    -- the size of a paragraph, with a face that carried across the window.
    ns.AddTip(btn, function(s) return (s.wpeFull and s.wpeCut) and s.wpeFull or nil end, "top",
      function(s)
        if not (ns.Bank and ns.Bank.bankerOpen and s.wpeSlots and s.wpeSlots[1]) then return nil end
        return { { text = "Right click to move this category to the bank", color = "dim" } }
      end)
    self.catHeaders[i] = btn
  end
  return btn
end

function Bags:HideCatHeaders(from)
  if not self.catHeaders then return end
  for i = (from or 0) + 1, #self.catHeaders do
    if self.catHeaders[i] then self.catHeaders[i]:Hide() end
  end
end

-- Does the piece riding the cursor come off the character rather than out of a bag? A worn piece is
-- dropped onto the bag area, not filed, so it has to be set down first: clearing the cursor would
-- only snap it back onto the body. C_Cursor.GetCursorItem is the only reader that answers this.
-- GetCursorInfo returns "item", id and link but never says where the piece was lifted from, while
-- the location it returns keeps the slot it came from and stays readable for the whole drag (the
-- game's own container handlers read it mid-drag the same way). Read-only, and nil-safe for a
-- spell or money on the cursor, which have no location at all.
function Bags:CursorIsEquipped()
  if not (C_Cursor and C_Cursor.GetCursorItem) then return false end
  local loc = C_Cursor.GetCursorItem()
  return (loc and loc.IsEquipmentSlot and loc:IsEquipmentSlot()) and true or false
end

-- Does the piece on the cursor already live in one of these bags? A drop on the window body of an item
-- that came out of the same bags is a "missed the cell" and should go back to its own slot untouched,
-- not relocate; a piece held from anywhere else (a worn slot, the bank, the warband bank) is placed
-- into a free slot instead. The reagent bag keeps its pieces in the grouped view as well, so it counts
-- as one of ours: a re-file there must not pull the piece out into a plain bag. Read-only, nil-safe
-- for a spell or money on the cursor.
function Bags:CursorInBags()
  if not (C_Cursor and C_Cursor.GetCursorItem) then return false end
  local loc = C_Cursor.GetCursorItem()
  if not (loc and loc.IsBagAndSlot and loc:IsBagAndSlot()) then return false end
  local bag = loc:GetBagAndSlot()
  if ns.reagentBag and bag == ns.reagentBag then return true end
  for _, b in ipairs(ns.playerBags) do if b == bag then return true end end
  return false
end

-- Does the cursor hold a split-off piece? The origin slot still carries the same item when only
-- part of its stack was lifted, while a wholly picked-up stack leaves it empty. Read-only.
function Bags:CursorIsSplit()
  if not (C_Cursor and C_Cursor.GetCursorItem) then return false end
  local loc = C_Cursor.GetCursorItem()
  if not (loc and loc.IsBagAndSlot and loc:IsBagAndSlot()) then return false end
  local bag, slot = loc:GetBagAndSlot()
  if not (bag and slot) then return false end
  local info = C_Container.GetContainerItemInfo(bag, slot)
  local ctype, cid = GetCursorInfo()
  return ctype == "item" and info and info.itemID and cid and info.itemID == cid and true or false
end

-- Set a worn piece down into the first bag with room, which is the unequip. PutItemInBag wants the
-- bag's inventory slot, not its container id, so the worn bag is translated first; the backpack has
-- no inventory slot and goes through PutItemInBackpack. Neither is protected, and both are driven by
-- the player's own hardware click, so this runs from our drop handler exactly as it would from the
-- game's own bag-slot buttons. True once the piece left the cursor.
function Bags:StowFromCursor()
  for _, bag in ipairs(ns.playerBags) do
    if CursorHasItem() then
      if (select(1, C_Container.GetContainerNumFreeSlots(bag)) or 0) > 0 then
        if bag == 0 then PutItemInBackpack() else PutItemInBag(C_Container.ContainerIDToInventoryID(bag)) end
      end
    end
  end
  return not CursorHasItem()
end

-- Place the held item into a specific empty slot with PickupContainerItem, not "into the bag in general".
-- PutItemInBag tops up a matching partial stack (merging a split back); a named empty slot always lands a
-- new stack, so a split piece survives as its own stack for a trade or mail. Backpack + four bags in order;
-- reagent bag skipped (bounces a normal item). Unprotected, from the player's own drop. True once clear.
function Bags:StowToEmptySlot()
  for _, bag in ipairs(ns.playerBags) do
    if not CursorHasItem() then break end
    local num = C_Container.GetContainerNumSlots(bag) or 0
    for slot = 1, num do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if not (info and (info.hyperlink or info.itemID)) then
        C_Container.PickupContainerItem(bag, slot)
        return not CursorHasItem()
      end
    end
  end
  return not CursorHasItem()
end

-- The live cell under the cursor, or nil. The grouped-view drop zone covers the whole section and eats the
-- release, so a drop meant for one cell reaches the zone, not the cell; the zone uses this to forward it to
-- the exact (bag,slot) and to light the cell mid drag. A cursor-vs-rect hit test, not IsMouseOver: the holder
-- is a plain non-mouse frame under the zone, where that method is unreliable, while the rect check answers
-- the same for any frame. Returns bag, slot, button so the caller can light the cell without re-walking.
local function cursorRect(f)
  if f.GetRect then
    local l, btm, w, h = f:GetRect()
    if l and w then return l, l + w, btm + h, btm end
  end
  return f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
end

function Bags:CellUnderCursor()
  if not self.byKey then return nil end
  local cx, cy = GetCursorPosition()
  if not cx then return nil end
  -- The hover tip, the drop zones and the click all ask on the same frame: the same cursor position
  -- over the same laid-out grid answers from the last walk. cuSeq moves with every layout and every
  -- cell parked, so a moved or hidden cell is walked again.
  local now = GetTime()
  local seq = self.cuSeq or 0
  local ck = self.cuCache
  if ck and ck.t == now and ck.x == cx and ck.y == cy and ck.s == seq then
    return ck.bag, ck.slot, ck.cell
  end
  -- Every cell sits inside the window's content, so a cursor outside the window's own rectangle
  -- cannot be over one: reject it with one frame rect instead of walking the whole pool every tick.
  local f = self.frame
  local fs
  if f and f.IsShown and f:IsShown() and f.GetEffectiveScale
     and (f.GetRect or (f.GetLeft and f.GetRight and f.GetTop and f.GetBottom)) then
    local s = f:GetEffectiveScale()
    local l, r, t, btm = cursorRect(f)
    if s and s > 0 and l and r and t and btm then
      fs = s
      local px, py = cx / s, cy / s
      if px < l or px > r or py < btm or py > t then
        self.cuCache = { t = now, x = cx, y = cy, s = seq }
        return nil
      end
    end
  end
  -- All cells ride the window's scale, so the cursor is converted once per walk.
  local px, py
  if fs then px, py = cx / fs, cy / fs end
  for _, b in pairs(self.byKey) do
    local h = b.holder
    if h and h:IsShown() and b.wpeBag and b.wpeSlot then
      local l, r, t, btm = cursorRect(h)
      local x, y = px, py
      if not x then
        local s = h:GetEffectiveScale()
        if not (s and s > 0) then s = nil else x, y = cx / s, cy / s end
      end
      if x and l then
        if x >= l and x <= r and y >= btm and y <= t then
          self.cuCache = { t = now, x = cx, y = cy, s = seq, bag = b.wpeBag, slot = b.wpeSlot, cell = b }
          return b.wpeBag, b.wpeSlot, b
        end
      end
    end
  end
  self.cuCache = { t = now, x = cx, y = cy, s = seq }
  return nil
end

-- The section target under the cursor, if any. The zones cover the cells for the whole drag, so their
-- own mouseover cannot answer once the cursor is already inside one when Alt is pressed; the tick in
-- TrackDropHighlight tests each active zone's rectangle instead. A zone owns no section on the Empty
-- section (wpeId nil), which is a plain catcher rather than a pin target.
function Bags:ZoneUnderCursor()
  if not self.catZones then return nil end
  local cx, cy = GetCursorPosition()
  if not cx then return nil end
  for _, z in ipairs(self.catZones) do
    if z.wpeId and z:IsShown() then
      local s = z:GetEffectiveScale()
      local l, r, t, b = z:GetLeft(), z:GetRight(), z:GetTop(), z:GetBottom()
      if s and s > 0 and l then
        local px, py = cx / s, cy / s
        if px >= l and px <= r and py >= b and py <= t then return z end
      end
    end
  end
  return nil
end

function Bags:RefreshHoverTip()
  -- Walking the pool for the cell under the cursor reads every shown cell's screen rectangle: a layout
  -- that has just moved cells calls this on every bag event, and with the pointer nowhere near the window
  -- that walk can only answer nothing. The frame's own mouse-over check is one call.
  if self.frame and self.frame.IsMouseOver and not self.frame:IsMouseOver() then return end
  local _, _, b = self:CellUnderCursor()
  ns.RefreshCellTip(self.frame, b)
end

-- The native grid lights the slot the cursor is over while a piece is held, so a drop reads as "into this
-- cell". The grouped-view zone hides that: it covers the cells and takes the mouseover, so their own
-- highlight never fires. This drives the same slot highlight by hand on the cell under the cursor, only
-- when a plain drop would forward there (grouped view, item held, pinning not armed, live bags): with
-- pinning armed the section wash and its name read instead, and on the gaps or a snapshot nothing lights.
-- Read per tick rather than on mouseover: everything the answer depends on can change while the cursor
-- stands still - Alt is pressed or let go, a pass moves a section under the piece, or the drag starts with
-- the cursor already over a section. One cell and one section at a time; the previous is cleared as the
-- answer moves.
function Bags:TrackDropHighlight()
  local shown = (self:CatMode() and self.frame and self.frame:IsShown() and CursorHasItem()) and true or false
  local armed = shown and not self.snap and self:PinDragActive() and true or false
  local hit
  if shown and not armed and not self.snap then hit = select(3, self:CellUnderCursor()) end
  if self.hlCell and self.hlCell ~= hit then
    ns.SetSlotHighlight(self.hlCell, false)
    self.hlCell = nil
  end
  if hit and self.hlCell ~= hit then
    ns.SetSlotHighlight(hit, true)
    self.hlCell = hit
  end
  local zone
  if armed then zone = self:ZoneUnderCursor() end
  if self.hlZone and self.hlZone ~= zone then self.hlZone.wpeLit(false); self.hlZone = nil end
  if zone and self.hlZone ~= zone then zone.wpeLit(true); self.hlZone = zone end
end

-- Set the held item down when a drop lands on the window body instead of a cell. A piece from these bags
-- is set down in a named empty slot, the way a body drop reads; a piece from elsewhere (worn, bank, warband)
-- is stowed into a free slot via StowFromCursor, the same PutItemInBag/PutItemInBackpack the game's own
-- bag buttons use, so it is taint free. No-op on an empty cursor.
--
-- targetId (grouped view): the section dropped on. With drag-to-pin armed it pins the piece there
-- (Cats:PinItem; a drop on the rule-home section unfiles), and a piece already in these bags is not
-- stowed: it keeps its slot. toEmpty: the Empty section, placed into a named empty slot so a split
-- stays its own stack. Occupied cell under the cursor (no pin, not Empty):
-- forwarded to that (bag,slot) so the game merges or swaps, since the zone would otherwise eat the drop.
function Bags:DropToBackground(targetId, toEmpty)
  local ctype, cid = GetCursorInfo()
  if ctype ~= "item" then return end
  local pin = targetId and self:PinDragActive() and cid or nil
  -- Not pinning and not the Empty section: a drop landing on an occupied cell should behave like the
  -- native slot drop the zone intercepts — the game merges the held stack into a matching stack or swaps
  -- with a different item. Forward to that exact (bag,slot); PickupContainerItem is unprotected and rides
  -- the player's own drop, so no taint. Only when a cell is actually under the pointer; a drop on the gaps
  -- or caption falls through to the stow below. A snapshot has no live container, so it never forwards.
  if not pin and not toEmpty and not self.snap then
    local bag, slot = self:CellUnderCursor()
    if bag then
      C_Container.PickupContainerItem(bag, slot)
      ClearCursor()
      self:Layout()
      if ns.Options and ns.Options.RefreshOpen then ns.Options:RefreshOpen() end
      return
    end
  end
  local inBags = self:CursorInBags()
  if pin and inBags then
    -- Pinning is the whole gesture for a piece already in these bags: ClearCursor returns it to its own
    -- slot and PinItem only rewrites the filing. Stowing it, as a plain body drop does, would move it to
    -- a free slot, and a re-file must leave the slot alone.
  elseif inBags then
    -- A piece from these bags dropped on the window body is set down in a named empty slot: that is what
    -- a body drop means (Empty included), and a split stays its own stack instead of merging away.
    if toEmpty or self:CursorIsSplit() then self:StowToEmptySlot() end
  else
    -- A piece from outside (worn, bank, warband) is stowed into a free slot. Onto Empty, place it in a
    -- named empty slot for the same reason; onto any other section, the general stow is fine.
    -- StowFromCursor/StowToEmptySlot no-op if the bags are full, leaving the piece to place by hand.
    if toEmpty then self:StowToEmptySlot() else self:StowFromCursor() end
  end
  ClearCursor()
  -- Pin after the stow: the piece is now in these bags (or was already), and PinItem only writes the
  -- category membership, moving nothing. RuleHome-equal drops unfile inside PinItem.
  if pin and ns.Categories and ns.Categories.PinItem then ns.Categories:PinItem(pin, targetId) end
  self:Layout()
  if ns.Options and ns.Options.RefreshOpen then ns.Options:RefreshOpen() end
end

-- Is drag-to-pin armed right now? The rule — off, on, or only while Alt is held — lives with the
-- categories, since the bank drops a piece on a section the same way and both views read one answer.
function Bags:PinDragActive()
  return ns.Categories.PinDragActive()
end

-- Right click on a category caption sends the whole section where an open window wants it: into the bank
-- while a banker is up. Each piece goes through the game's own UseContainerItem on a real right click path
-- (ContainerFrame.lua), the bank reading its own active type; the moves are paced by Cats:MoveSlots so the
-- warband bank's per-move round-trip does not drop any. A piece the bank will not take (soulbound into the
-- warband bank) is skipped silently and stays in the bags. Only the bank is wired: a merchant right-click
-- sell was judged too easy to misfire, and the sell button covers that. Guards mirror the vendor pass:
-- never in combat, never with the cursor already holding something. `slots` is the section's own list
-- captured at layout; nil (Empty) does nothing.
function Bags:TransferCategory(slots)
  if not slots or not ns.Bank or not ns.Bank.bankerOpen then return end
  if InCombatLockdown() or CursorHasItem() or GetCursorInfo() then return end
  local bt = ns.Bank.depositType
  if not bt then return end
  -- Bank slots already claimed by a move still in flight this transfer, so a paced burst does not aim two
  -- pieces at the same empty slot before the first has landed.
  local alloc = {}
  ns.Categories:MoveSlots(slots, function(bag, slot)
    -- Deposit as a real slot move (ns.BankDepositMove), never UseContainerItem with a bank type: the latter
    -- equips an equippable piece instead of banking it, which wore a BoE item and left no hole. It also runs
    -- the account-bank soulbound check and skips a piece the bank refuses, leaving it in the bags.
    return ns.BankDepositMove(bag, slot, alloc)
  end, function()
    return ns.Bank.bankerOpen and Bags.frame and Bags.frame:IsShown()
  end, bt == (Enum and Enum.BankType and Enum.BankType.Account), ns.ArmTransferChips)
end

-- The containers a transfer out of this window walks: the plain bags in the order the grid draws them,
-- then the reagent bag, the very set the category counts in the editor walk. Built once and kept.
function Bags:TransferBags()
  local c = self.txBags
  if c then return c end
  c = {}
  for i = 1, #ns.playerBags do c[#c + 1] = ns.playerBags[i] end
  if ns.reagentBag then c[#c + 1] = ns.reagentBag end
  self.txBags = c
  return c
end

-- Set the chip's text, width and duty from the live query. Runs on every layout, on every keystroke
-- (through ApplySearch) and after each batch of a run, so the count falls as the pieces land. The chip
-- stands the whole time a banker is open, since that is the only thing its click needs; it only dims
-- while the search has nothing to move.
function Bags:ArmTransfer(force)
  local tx = self.txBtn
  if not (tx and self.frame) then return end
  local live = (not self.snap) and ns.Bank and ns.Bank.bankerOpen and true or false
  local busy = ns.Categories:Busy()
  local typed = (self.query or ""):find("%S") and true or false
  -- Only what the bank that is open will take is counted, so the number on the chip is the number that
  -- will really move (ns.BankTakes is the account bank's own refusal, asked before anything is sent).
  local n, room = 0, nil
  if live and typed then
    -- The number waits for the typing to stop, and a walk already paid for this query is not paid
    -- again. Counting walks every slot and rebuilds a meta apiece, which is the expensive half of a query; so
    -- a query still being typed shows the last settled count and the walk runs a quarter second after the
    -- keystrokes stop (the timer the search box armed). Past that, the answer is kept under the query
    -- it was walked for and a layout that follows reuses it -- the count for one query does not change
    -- unless the bags do, and every container event drops the record (the bank's watcher) -- so a
    -- layout after the settle costs nothing. A batch forces (`true`): the number must fall as pieces
    -- land, and only the batch moved them.
    if not force and (self.armDefer == self.query or self.armQ == self.query) then
      n, room = self.armN or 0, self.armRoom
    else
      -- The kept record carries the bound-piece count as well, so the chip's tooltip can read the
      -- walk back instead of paying for a second one under the pointer.
      n, self.armStays = ns.Categories:Count(self.query, self:TransferBags(), ns.BankTakes)
      room = ns.BankRoom()
      self.armN, self.armRoom, self.armQ = n, room, self.query
    end
  end
  local show = live or busy
  if show ~= tx:IsShown() then
    tx:SetShown(show)
    self:AnchorSearchRow(self.searchRow or (ROW2_Y + Theme:TopInset() - self:HeadShift()))
  end
  if not show then return end
  -- The count while the search finds something, the plain label while it does not, and the last
  -- count kept through the closing batch, which reads 0 before it has landed.
  if n > 0 then
    tx.Text:SetText(ns.LN("%d items", n))
  elseif not busy then
    tx.Text:SetText(ns.L["Transfer"])
  end
  tx:SetWidth(math.max(58, math.ceil(tx.Text:GetStringWidth()) + 20))
  -- A count with nowhere to land is not an offer: a full bank turns the chip dim and the tooltip says so.
  local armed = n > 0 and room ~= 0 and ns.Categories:Free() and ns.Bank.depositType and true or false
  ns.SetButtonEnabled(tx, busy or armed)
end

-- The chip's tooltip: the count on the head, the action and any reason it is dim below it. The count
-- comes from the kept record whenever one stands for the query (the same number the chip shows), so a
-- hover costs nothing; only a query dropped by a container event is walked here.
function Bags:TransferHead()
  local q = self.query
  if not ((q or ""):find("%S")) then return ns.L["Transfer"] end
  if self.armDefer == q or self.armQ == q then return ns.LN("%d items", self.armN or 0) end
  return ns.LN("%d items", ns.Categories:Count(q, self:TransferBags(), ns.BankTakes))
end

function Bags:TransferHint()
  if ns.Categories:Busy() then
    return { { text = ns.L["Moving now, click again to stop"], color = "dim" } }
  end
  if not ns.Categories:Free() then
    return { { text = ns.L["Wait for combat to end and empty the cursor"], color = "dim" } }
  end
  local q = self.query
  if not ((q or ""):find("%S")) then
    return { { text = ns.L["Type a search, then click to move what it finds into the bank"], color = "dim" } }
  end
  -- Same kept answer as the head: the walk belongs to the chip, and the room is only asked for when
  -- the count would use it.
  local kept = (self.armDefer == q or self.armQ == q)
  local n, stays
  if kept then
    n, stays = self.armN or 0, self.armStays or 0
  else
    n, stays = ns.Categories:Count(q, self:TransferBags(), ns.BankTakes)
  end
  local room
  if n > 0 then room = kept and self.armRoom or ns.BankRoom() end
  local rows = {}
  if n > 0 then
    rows[#rows + 1] = { text = ns.L["Move what the search found into the bank"], color = "dim" }
  elseif stays > 0 then
    rows[#rows + 1] = { text = ns.L["None of the matches can go into this bank"], color = "dim" }
  else
    rows[#rows + 1] = { text = ns.L["Nothing matches the search"], color = "dim" }
  end
  if n > 0 and room == 0 then
    -- The bank is the wall here: nothing can be sent while every target slot is taken or mid-rewrite.
    rows[#rows + 1] = { text = ns.L["The bank has no free slot"], color = "dim" }
  end
  if stays > 0 then
    -- The account bank refuses what this character is bound to. Those pieces stay whatever the player
    -- does, so the count leaves them out and this says where they went.
    rows[#rows + 1] = { text = ns.LN("%d bound pieces stay in the bags", stays), color = "dim" }
  end
  return rows
end

-- One click on the chip: start a run over the slots the query claims and the open bank will take, or
-- stop the one in flight. The guards are the category right click's; the destination is the bank type
-- the banker has up, so the count and the run both leave out pieces the account bank refuses.
function Bags:TransferNow()
  if ns.Categories:Busy() then ns.Categories:StopMove(); ns.ArmTransferChips(); return end
  if self.snap or not (ns.Bank and ns.Bank.bankerOpen) then return end
  if not ns.Categories:Free() then return end
  local bt = ns.Bank.depositType
  if not bt then return end
  local slots = ns.Categories:Matched(self.query, self:TransferBags(), ns.BankTakes)
  if #slots == 0 then return end
  local alloc = {}
  ns.Categories:MoveSlots(slots, function(bag, slot)
    -- A real slot move, never UseContainerItem with a bank type: that hands an equippable piece to the
    -- use verb and wears it instead of banking it (see ns.BankDepositMove).
    return ns.BankDepositMove(bag, slot, alloc)
  end, function()
    -- Alive runs once per pump poll: the chips are armed by the pump after each batch and at the end of
    -- the run, so this only answers whether the window is still there (see View:TransferNow).
    return (ns.Bank and ns.Bank.bankerOpen and self.frame and self.frame:IsShown()) and true or false
  end, bt == (Enum and Enum.BankType and Enum.BankType.Account), ns.ArmTransferChips)
end

-- The drop target over a section's body while an item rides the cursor. A release sets the held piece
-- down into the bags; with drag-to-pin armed (Options: off/alt/on, alt = while Alt held) it also pins the
-- piece to THIS section, otherwise the rules file it as before. The zone carries its section id (wpeId)
-- and, while pinning is armed, lights the hovered section with a faint accent wash and shows its name, so
-- the drop reads as "into this category"; unarmed it stays invisible and is a plain "put it into the bags"
-- catcher. The zone sits above the cells and shows only mid drag (SyncDropZones on CURSOR_CHANGED), so with
-- no item held a click reaches the cell beneath. The lift was the cell's own secure drag; here we only
-- read the cursor and clear it — no protected call, so pinning stays taint free.
function Bags:CatZone(i)
  self.catZones = self.catZones or {}
  local z = self.catZones[i]
  if not z then
    z = CreateFrame("Button", nil, self.content, "BackdropTemplate")
    z:SetFrameLevel(self.content:GetFrameLevel() + 60)
    z:RegisterForClicks("LeftButtonUp")
    ns.PixelBackdrop(z)
    ns.SetBg(z, 0, 0, 0, 0)
    ns.SetEdge(z, 0, 0, 0, 0)
    -- The pin-target wash and label, hidden until the cursor enters while pinning is armed. The name
    -- rides the zone centre so a drop reads as "into this one" without a per-section plus button.
    local hint = Theme:Label(z, FONT - 2, "accent")
    hint:SetPoint("CENTER")
    hint:SetJustifyH("CENTER")
    hint:Hide()
    z.hint = hint
    local function lit(on)
      if on then
        local r, g, b = Theme:C("accent")
        ns.SetBg(z, r, g, b, 0.14)
      else
        ns.SetBg(z, 0, 0, 0, 0)
      end
      z.hint:SetShown(on and true or false)
    end
    -- The wash is painted from outside, by the tick that reads the drop point: see TrackDropHighlight.
    -- It cannot ride the zone's own OnEnter because the answer changes while the cursor stands still:
    -- Alt can be pressed after the cursor has already entered the section, and letting it go must take
    -- the wash and the name back down.
    z.wpeLit = lit
    local function drop() lit(false); self:DropToBackground(z.wpeId, z.wpeEmpty) end
    z:SetScript("OnReceiveDrag", drop)
    z:SetScript("OnClick", drop)
    self.catZones[i] = z
  end
  return z
end

function Bags:HideCatZones(from)
  if not self.catZones then return end
  for i = (from or 0) + 1, #self.catZones do
    local z = self.catZones[i]
    if z then z.wpeActive = false; z:Hide() end
  end
end

-- A display-only cell for the Empty section: a quiet icon and a free-slot count, sized like a bag
-- cell but bound to nothing, so it never carries a bag or slot id and stays wholly taint-free. Pooled
-- by index like the other section widgets.

function Bags:EmptyTile(i)
  self.emptyTiles = self.emptyTiles or {}
  local t = self.emptyTiles[i]
  if not t then
    t = CreateFrame("Frame", nil, self.content)
    -- A sample empty cell: a faint plate, its free count centred, a border. Three pools -- plain bags, quiver,
    -- reagent bag -- each showing its own number, while the caption counts them all. The plate's alpha rides the
    -- same tracked recolour as its colour: a plain SetAlpha is not re-run on a theme change, and the slot's own
    -- hook would flare it to full brightness until a reload.
    local bg = t:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(t)
    local function paintBg(x) local r, g, b = Theme:C("faint"); x:SetColorTexture(r, g, b, 0.12) end
    paintBg(bg)
    Theme:Track(bg, paintBg)
    t.bg = bg
    local count = Theme:Label(t, FONT, "text")
    count:SetJustifyH("CENTER")
    t.count = count
    -- One border, four 1px edges, built once with no colour key so Theme:Rect hangs no auto-recolour
    -- hook on them. EmptyTileBorder paints them by hand each layout instead, the soft frame tone for
    -- the plain cell and the reagent tint for the reagent one. The earlier build stacked two tracked
    -- sets on the same edges and toggled only their visibility; a theme change recoloured both before
    -- the layout re-ran, and the reagent set could surface as a stuck highlight. One hand-painted set
    -- cannot: its colour is written fresh on every layout, and a layout follows every theme change.
    t.edges = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
      local e = Theme:Rect(t, nil, "OVERLAY")
      if side == "TOP" then
        e:SetPoint("TOPLEFT", t, "TOPLEFT", 0, 0); e:SetPoint("TOPRIGHT", t, "TOPRIGHT", 0, 0)
        ns.PixelLine(e, 1)
      elseif side == "BOTTOM" then
        e:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 0, 0); e:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 0, 0)
        ns.PixelLine(e, 1)
      elseif side == "LEFT" then
        e:SetPoint("TOPLEFT", t, "TOPLEFT", 0, 0); e:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 0, 0)
        ns.PixelLine(e, 1, "w")
      else
        e:SetPoint("TOPRIGHT", t, "TOPRIGHT", 0, 0); e:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 0, 0)
        ns.PixelLine(e, 1, "w")
      end
      t.edges[#t.edges + 1] = e
    end
    self.emptyTiles[i] = t
  end
  return t
end

-- Paint the border for this layout: the cell edge's own tone on the plain sample, and a container's hue
-- on the two that have one. Written fresh every layout, so a theme change (which re-lays the grid)
-- repaints it and nothing can stick lit.
function Bags:EmptyTileBorder(t, kind)
  if not t.edges then return end
  -- These are cells saying how much room is left, and the plain one used to wear emptyLine, which sat
  -- fainter than the bank's free-slot tile. It now takes the bank tile's own stroke tone at full strength,
  -- so the plain sample reads the same in both windows. The tinted two keep their container's hue a shade
  -- under the item rings' 0.9: a row of free room must not outshine the things the player came for.
  local key, a = "stroke", 1
  -- The quiver and the soul bag share the run's bronze: one kind of block, two captions.
  if kind == "ammo" or kind == "soul" then key, a = "ammo", 0.85
  elseif kind == "reagent" then key, a = "reagent", 0.85 end
  local r, g, b = Theme:C(key)
  for _, e in ipairs(t.edges) do
    e:SetVertexColor(r, g, b, a)
    e:Show()
  end
end

-- Centre the free number in the cell and size it off the cell like a real slot's stack count, so it
-- grows and shrinks with the player's cell setting.
function Bags:FitEmptyCount(t, cell)
  local c = t.count
  if not c then return end
  ns.SetOutlined(c, ns.BadgeSize("count", cell, ns.Badge("count")))
  c:ClearAllPoints()
  c:SetPoint("CENTER", t, "CENTER", 0, 0)
end

function Bags:HideEmptyTiles(from)
  if not self.emptyTiles then return end
  for i = (from or 0) + 1, #self.emptyTiles do
    if self.emptyTiles[i] then self.emptyTiles[i]:Hide() end
  end
end

-- The inert crosshair the grouped anti-jump leaves where an item just left: a placeholder for a cell
-- that is deliberately not a slot. ns.CatHole builds it, so the bank draws the same one. Pooled by
-- index like the empty tiles, drawn only while a take-items window holds.
function Bags:CatHole(i)
  self.catHoles = self.catHoles or {}
  local t = self.catHoles[i]
  if not t then
    t = ns.CatHole(self.content)
    self.catHoles[i] = t
  end
  return t
end

function Bags:HideCatHoles(from)
  if not self.catHoles then return end
  for i = (from or 0) + 1, #self.catHoles do
    if self.catHoles[i] then self.catHoles[i]:Hide() end
  end
end

-- The crosshair a run shows the moment a piece leaves, before any pass has drawn the section's own holes.
-- Same art as CatHole and the same pool idea, kept apart: a pass places its holes by index, and marks drawn
-- between passes must not shift that indexing or a section would hold somebody else's place. The pass that
-- follows takes the picture over (LayoutCats hides the lot at its top and places the real holes), so these
-- stand only until the regroup that owns the section arrives.
function Bags:TouchHole(i)
  self.tHoles = self.tHoles or {}
  local t = self.tHoles[i]
  if not t then
    t = ns.CatHole(self.content)
    self.tHoles[i] = t
  end
  return t
end

function Bags:HideTouchHoles()
  if not self.tHoles then return end
  for i = 1, #self.tHoles do
    local t = self.tHoles[i]
    if t and t:IsShown() then t:Hide() end
  end
  self.tHoleN = 0
  self.tHoleLive = nil
end

-- A cell whose piece has just left is a hole the next pass has not drawn yet: the cell is parked hidden the
-- way the placer parks it and a crosshair takes its place, at the cell's own last position, so the space
-- reads as emptied rather than as a free slot the grouped view never means to show. Nothing is remembered:
-- the pass that follows rebinds or parks the cell on its own.
function Bags:ParkAsHole(b)
  -- A cell the last sweep already parked is the same hole met again (the sweeps between passes run more
  -- than once between two plans): a crosshair stacked on a crosshair is art nothing asked for.
  if not b.holder:IsShown() then return end
  local i = (self.tHoleN or 0) + 1
  self.tHoleN = i
  local t = self:TouchHole(i)
  local size = b.wpeSize or self.iconSize or 0
  ns.SnapSize(t, size, size)
  t:ClearAllPoints()
  ns.SnapPoint(t, "TOPLEFT", self.content, "TOPLEFT", b.wpeX or 0, b.wpeY or 0)
  t:Show()
  self.tHoleLive = true
  b.link = nil
  b.holder:Hide()
  b:Hide()
  self.cuSeq = (self.cuSeq or 0) + 1
end

-- One watcher flips the zones the moment the cursor picks up or sets down an item, so the highlight
-- tracks the drag with no per-frame polling. Declared before SyncDropZones so that function can reach it
-- as an upvalue. While a drag is live it also polls the cursor so the cell under it lights like the native
-- grid; the poll is throttled and does nothing once the drag ends.
local dropWatch = CreateFrame("Frame")

-- Flip every section drop zone at once: on while an item rides the cursor and the grouped view is
-- up, off the rest of the time so the cells click through as normal. Called on each cursor change
-- and at the tail of a grouped layout, in case the window opened with an item already on the cursor.
function Bags:SyncDropZones()
  if not self.catZones then return end
  local on = self:CatMode() and self.frame and self.frame:IsShown() and CursorHasItem()
  for _, z in ipairs(self.catZones) do
    -- An active zone is an invisible droppable box over the section's extent for the whole drag, so a
    -- release on the gaps between cells still sets the held piece down into the bags.
    if on and z.wpeActive then
      -- Start each drag unlit: the accent wash and name only appear once the cursor enters the section
      -- (and pinning is armed), so a zone shown from a fresh pickup does not carry the last drag's tint.
      ns.SetBg(z, 0, 0, 0, 0)
      if z.hint then z.hint:Hide() end
      z:Show()
    else
      z:Hide()
    end
  end
  -- The per-cell drop highlight follows the cursor over the covered cells, so it needs to track motion,
  -- not just cursor pickups. The OnUpdate below does that and is armed only while a drag is live here.
  -- TrackDropHighlight is asked at once as well: a pickup can happen with the cursor already over a
  -- section, where no fresh mouseover arrives to start the wash.
  if on then self.hlZone = nil end
  dropWatch.tracking = on and true or false
  self:TrackDropHighlight()
end

dropWatch:RegisterEvent("CURSOR_CHANGED")
dropWatch:SetScript("OnEvent", function() Bags:SyncDropZones() end)
dropWatch:SetScript("OnUpdate", function(s, dt)
  if not s.tracking then return end
  s.acc = (s.acc or 0) + dt
  if s.acc < 0.03 then return end
  s.acc = 0
  Bags:TrackDropHighlight()
end)

-- Sections packed into shelves: each is as wide as its cells and no wider, so several share a row and
-- the list reads left to right in priority order. A caption longer than its own section is cut with an
-- ellipsis rather than buying columns, since those columns would be paid for on every shelf. A section
-- is always drawn whole, and only a group band folds, from the caption row above its own sections.
-- A search changes none of that: it dims the cells it did not match and moves nothing.
-- A piece that left keeps its cell for as long as the window is open, and the hold ends with the window
-- rather than on a clock: OnHide drops the memory, so the open that follows files the view again and the
-- gaps close while the player is not looking at them. A gap that snapped shut eight seconds in moved every
-- cell after it under the cursor the player was still working with.

-- Full bucketing pass for the grouped view: classify, slot-memory reconcile and hole compaction. Only full
-- passes come through here; a light (geometry-only) pass reuses what the last full one left in catCache,
-- since membership and order cannot move under a geometry drag.
function Bags:BucketCats()
  local Cats = ns.Categories
  local live = not self.snap
  -- Held on every live pass, a take-items window or not: nothing the grouped view draws for itself may
  -- reflow while the window is up.
  local hold = live
  -- Per-container bucket cache: a bag whose slots still hold what its last pass filed replays that pass's
  -- entries, so a deposit or a sale files only the bag it touched rather than every bag and the reagent
  -- bag. Kept across the window closing, the content signature still catching a bag that changed unlit;
  -- dropped with the sort, the one move that rewrites every bag at once.
  local cache
  if live then
    cache = self.catBucketCache
    if not cache then cache = {}; self.catBucketCache = cache end
  end
  local buckets, used, total = Cats:Buckets(self,
    live and (self.catMemory or Cats.EMPTY_MEMORY) or nil, cache, self.passDirty)
  -- The slots whose contents changed in this pass, per bag: the placer skips the full paint for a cell on
  -- an unchanged slot of a bag the event named (see place).
  self.passSlots = live and cache and cache.changed or nil
  if live then
    self.catMemory = Cats:CaptureMemory(buckets, hold)
  else
    self.catMemory, self.catHold, hold = nil, nil, false
  end
  if not hold then Cats:Compact(buckets) end
  return buckets, used, total
end

function Bags:LayoutCats(place, park, size, gap, step, cols, light)
  -- The crosshairs the between-passes repaint drew belong to the picture this pass is about to replace: the
  -- plan below places the real holes (in the same places, since a hole holds the slot its piece left), so
  -- the hand-drawn ones are cleared first rather than left to double the mark.
  self:HideTouchHoles()
  local Cats = ns.Categories
  local buckets, used, total
  local cached = light and self.catCache or nil
  if cached then
    buckets, used, total = cached.b, cached.used, cached.total
  else
    buckets, used, total = self:BucketCats()
    self.catCache = { b = buckets, used = used, total = total }
  end
  local d = ns.Density(size)
  -- The air under a section caption is one point, not the density's own labelGap. A caption is a
  -- heading over its own cells, not a labelled field: the name sits on the row of icons directly
  -- beneath it, and the three or four points the grid keeps between a label and its box read here as
  -- a gap that belongs to nothing. Every section pays it once, so a bag of twenty sections pays it
  -- twenty times -- more than any repacking of the rows ever saved.
  local capH = ns.HeadSize(d.labelH + 1)
  local gridW = gridWidth(size, cols, gap)
  -- The group caption sits at labelX with its caret in the gap to its left. A section caption sits at
  -- capX, flush with the left edge of its own first cell, so the name reads as the heading of the
  -- items directly beneath it rather than floating off to their right. The per-section caret is gone
  -- and nothing else stands before the name, so the caption starts exactly on that edge: a px of pad
  -- here reads as a stray gap the eye takes for a glyph that is not there.
  local labelX = 14
  local capX = 0
  -- The drop below the group caption before its sections begin, so the band header is not crammed
  -- against the first row of names. Added on top of the caption's own height. Two points rather than
  -- six: the band heading is already the largest line on the page, and the seam under it does the
  -- parting that the air was doubling up on.
  local GHEAD_GAP = 2
  -- Shelves, not a single column: each section is only as wide as it needs, so several sit side by
  -- side on one row and the list still reads left to right, which is the priority order. A section's
  -- width is its cell count capped at the grid columns, and when the next section will not fit the
  -- row's remaining width the shelf wraps: y drops by the tallest section on the shelf plus one gap,
  -- and packing starts again at the left. GUT is the gap between neighbours on a shelf. The widths
  -- themselves come from the row packing below, which can give a section extra rows to keep its row.
  -- The gap between categories: GUTX across a shelf, GUTY between shelf rows. Each follows the density
  -- scale (DIV) until the player sets a flat value on its own slider, and both are the grouped view's
  -- alone, so the reagent block's own DIV spacing in the grid is untouched.
  local GUTX = math.max(0, math.floor(tonumber(self.catGapX) or DIV))
  local GUTY = math.max(0, math.floor(tonumber(self.catGapY) or DIV))
  local shelfX, shelfY, shelfH = 0, 0, 0
  local nb = #buckets
  -- The Empty section is a real list member now (Categories seeds it), so it arrives as one of the
  -- buckets on its own list position and lays out in this same pass as the rest: it packs onto a
  -- shelf and repacks like any section, and the player can move or delete it from the editor. It
  -- stands in for the free space the grid shows as trailing blank cells: grouped view has none to
  -- eyeball, so this names it. Its bucket carries b.empty and owns no slots; it draws display tiles
  -- instead, bound to nothing so they carry no bag or slot and stay taint-free: the normal bags' free
  -- count, the quiver's under the ammo run's hue, and the reagent bag's under its green (either
  -- container's tile dropped when the player carries no such bag). It
  -- doubles as the unfile target: EMPTY_ID owns no items, so a drop here clears the piece's manual
  -- home, which is exactly the unpin.
  local free = math.max(0, (total or 0) - (used or 0))
  -- Reagent free and slot counts through the same snap-aware readers the grid uses, so the Empty
  -- section's reagent tile is right for a cached character too: live reads the container, a snapshot
  -- reads the Vault, and regSlots minus Taken is the free room either way.
  local freeReg, regSlots = 0, 0
  if ns.reagentBag then
    regSlots = self:Slots(ns.reagentBag)
    if regSlots > 0 then freeReg = regSlots - self:Taken(ns.reagentBag) end
  end
  -- Quiver room, read the same way. This view groups the whole inventory and never hides a container, so a
  -- quiver is counted here whatever the two switches say, exactly as the reagent bag is.
  local freeAmmo, ammoSlots, freeSoul, soulSlots = 0, 0, 0, 0
  if ns.IsForever then
    for _, bag in ipairs(ns.playerBags) do
      local num = self:Slots(bag)
      if num > 0 then
        local run = bagRun(bag)
        local room = num - self:Taken(bag)
        if run == "ammo" then
          ammoSlots = ammoSlots + num
          freeAmmo = freeAmmo + room
        elseif run == "soul" then
          soulSlots = soulSlots + num
          freeSoul = freeSoul + room
        end
      end
    end
  end
  local freeMain = math.max(0, free - freeReg - freeAmmo - freeSoul)
  -- The samples the Empty section draws, in the order the window runs its own blocks: the plain bags, then
  -- the quiver, then the reagent bag. A container the player does not carry has no sample -- there is no
  -- room to point at -- and the total in the caption is the same sum it always was.
  local emptySamples = { { count = freeMain } }
  if ammoSlots > 0 then emptySamples[#emptySamples + 1] = { count = freeAmmo, kind = "ammo" } end
  if soulSlots > 0 then emptySamples[#emptySamples + 1] = { count = freeSoul, kind = "soul" } end
  if regSlots > 0 then emptySamples[#emptySamples + 1] = { count = freeReg, kind = "reagent" } end
  local emptyTiles = #emptySamples
  local shownTiles = 0
  -- Bands: a run of sections that share the marker heading them. The marker is the entry in the saved
  -- list the whole layout walks — a group header, a divider, or nothing at all for the run before the
  -- first marker — so a band is where it is because the list says so. Nothing to keep in step, no group
  -- table to consult, and no ungrouped special case: the trailing rows are simply a run under a divider.
  local bands = {}
  for bi = 1, nb do
    local b = buckets[bi]
    local band = bands[#bands]
    if not band or band.key ~= b.band then
      band = { key = b.band, from = bi, to = bi }
      bands[#bands + 1] = band
    end
    band.to = bi
  end
  -- Whether a band shows its sections: the fold saved on the band's own marker decides, and the run
  -- before the first marker is always open, since it has no heading to click. A search never answers
  -- here: it dims what it did not match and leaves every section where the player put it.
  local function bandOpen(band)
    return not (band.key and Cats:Folded(band.key))
  end
  -- Row packing. A section is exactly as wide as its cells and never wider: a caption that does not
  -- fit its own section is cut with an ellipsis instead of buying columns for itself. Reserving a
  -- column or two so a name reads whole looks free and is not -- those columns are spent on every
  -- shelf the section lands on, and a bag of small sections pays for a dozen names it already knows
  -- by heart. The name is the one thing in the row that can be shortened without losing a piece.
  --
  -- A shelf fills left to right until it will not take another section, and it may try one second
  -- packing first: the sections on it may each take up to two rows of items, so a six-item section
  -- stands three wide and two deep and the section the shelf had to refuse fits after all. Two rules
  -- keep that from making a worse picture than the one it replaced. No section ever takes more than
  -- two rows, so nothing becomes a two-wide column running down the window. And the squeeze is used
  -- only when it saves a whole row of cells, never on points alone: a squeezed shelf two cells tall
  -- beside two shelves of one is the block of squares a player reads as a bug.
  local MAXK = 2
  local catW = {}
  do
    -- Columns a section stands in at row limit kk: its cell count, cut by kk when the shelf is
    -- squeezed, and capped at the grid's own width either way.
    local function colsAt(it, kk)
      if kk <= 1 then return math.min(it.n, cols) end
      return math.max(1, math.min(it.cols, math.ceil(it.n / kk)))
    end
    -- The shortest a band of cnt sections can stand with no row limit above maxk, and the shelves that
    -- get it there: pick[i] is the last section on the shelf opening at i, and the limit that shelf is
    -- packed at. Few sections per band and two limits, so trying every shelf and keeping the shortest
    -- is the whole search.
    local function packBand(items, cnt, maxk)
      local best, pick = {}, {}
      best[cnt + 1] = 0
      for i = cnt, 1, -1 do
        local bcost, bj, bk
        for kk = 1, maxk do
          local x, h = 0, capH
          for j = i, cnt do
            local it = items[j]
            local w = colsAt(it, math.min(kk, it.capk))
            x = x + (j > i and GUTX or 0) + w * step - gap
            if x > gridW + 0.5 then break end
            local hh = capH + math.ceil(it.n / w) * step - gap
            if hh > h then h = hh end
            local cost = h + (j < cnt and (GUTY + best[j + 1]) or 0)
            if not bcost or cost < bcost then bcost, bj, bk = cost, j, kk end
          end
        end
        best[i], pick[i] = bcost, { bj, bk }
      end
      return best[1], pick
    end
    local items = {}
    for k = 1, #bands do
      local band = bands[k]
      local cnt = band.to - band.from + 1
      if cnt > 0 then
        for i = 1, cnt do
          local b = buckets[band.from + i - 1]
          local n = math.max(1, b.empty and emptyTiles or #b.slots)
          -- Two rows at most, and never below two columns: a section only takes extra rows while the
          -- cut still leaves it wide enough to read as a block of items rather than as a column.
          local capk = math.floor(n / 2)
          if capk > MAXK then capk = MAXK end
          if capk < 1 then capk = 1 end
          items[i] = { bi = band.from + i - 1, n = n, cols = math.min(n, cols), capk = capk }
        end
        -- Plain shelves first, then the squeezed pack, which is used only when it saves a whole row of
        -- cells. Points alone never buy it: a squeezed shelf two cells tall against two shelves of one
        -- is the block of squares that reads as a bug.
        local plainCost, pick = packBand(items, cnt, 1)
        if MAXK > 1 then
          local tightCost, tightPick = packBand(items, cnt, MAXK)
          if tightCost <= plainCost - step then pick = tightPick end
        end
        -- Bank the chosen shelves: each member's columns. The room a shelf leaves unused is read in the
        -- layout itself, from the shelf the sections really land on; the packing and the layout can part
        -- when a tall section is given a shelf of its own here but still fits beside its neighbour there.
        local i = 1
        while i <= cnt do
          local p = pick[i]
          for j = i, p[1] do
            local it = items[j]
            catW[it.bi] = colsAt(it, math.min(p[2], it.capk))
          end
          i = p[1] + 1
        end
      end
    end
  end
  local gi, si = 0, 0
  local holes = 0
  for k = 1, #bands do
    local band = bands[k]
    local open = bandOpen(band)
    if k > 1 then
      shelfY = shelfY + shelfH + GUTY
      shelfX, shelfH = 0, 0
    end
    -- The heading of the band. A group header draws its name with the caret beside it, and that heading
    -- is the fold handle — the only way back into a folded band. A divider seams a band off without
    -- naming it, so there is nothing there to open or close: no caret, no click target, its line is the
    -- whole of the heading and the band starts right below it.
    if band.key then
      gi = gi + 1
      local gcapH = math.max(capH, ns.HeadSize(d.font + 4))
      local top = shelfY
      local textY = shelfY
      local isHead = Cats.IsHead(band.key)
      local line = self:CatGroupLine(gi)
      -- Placed whether or not it is shown, so each heading in the pool carries one set of points. A divider
      -- always draws its line, since the line is the whole of its heading; only the first group heading
      -- skips it, having nothing above it to seam itself off from.
      if line.wpeY ~= -top then
        line:ClearAllPoints()
        ns.SnapPoint(line, "TOPLEFT", self.content, "TOPLEFT", 0, -top)
        ns.SnapPoint(line, "TOPRIGHT", self.content, "TOPRIGHT", 0, -top)
        line.wpeY = -top
      end
      local seamed = (k > 1) or (not isHead)
      line:SetShown(seamed)
      if seamed then textY = top + 1 + d.labelGap end
      local glabel = self:CatGroupLabel(gi)
      local gcaret = self:CatGroupCaret(gi)
      -- No tally on a heading: every section under it already prints its own (N), so a count of sections
      -- beside the name only repeated what the eye reads down the band. Kept pooled but hidden so a build
      -- that carried it before this change clears it.
      self:CatGroupCount(gi):Hide()
      local headH
      if isHead then
        -- The band is the one heading that does not take the content ink: it is structure, and the sections
        -- below are what the player scans for. Capitals alone did not carry that: set two points above a
        -- caption, a band read no larger than the caption under it, and in a narrow-caps face it read smaller
        -- still. One point under the body font, against the caption's four under it, makes the band the first
        -- word the eye takes on the page, and the steel holds it apart from the sand below while the accent is
        -- left to the hover and the active state.
        ns.FontOnce(glabel, self.fontPath or ns.Fonts:Current(), ns.HeadSize(FONT - 1), ns.OutlineFlags())
        glabel:SetTextColor(ns.HeadingInk("band"))
        fitLabel(glabel, Cats:GroupName(band.key), gridW - labelX, true)
        -- Re-anchor only when the place moved: clearing and re-pointing a font string at the same
        -- fractional target lets the engine land it on a different physical pixel, which read as the
        -- group name stepping one pixel sideways on a pass where only an item changed. Cells have been
        -- guarded the same way for the same reason.
        if glabel.wpeX ~= labelX or glabel.wpeY ~= -textY then
          glabel:ClearAllPoints()
          ns.SnapPoint(glabel, "TOPLEFT", self.content, "TOPLEFT", labelX, -textY)
          glabel.wpeX, glabel.wpeY = labelX, -textY
        end
        glabel:Show()
        if gcaret.wpeGX ~= labelX or gcaret.wpeGY ~= -textY then
          gcaret:ClearAllPoints()
          ns.SnapPoint(gcaret, "RIGHT", glabel, "LEFT", -4, 0)
          gcaret.wpeGX, gcaret.wpeGY = labelX, -textY
        end
        gcaret:SetDir(open and "down" or "right")
        gcaret:SetTint("dim")
        gcaret:Show()
        shelfY = textY + gcapH + GHEAD_GAP
        headH = (textY - top) + gcapH
      else
        glabel:Hide()
        gcaret:Hide()
        shelfY = textY + d.labelGap
        headH = math.max(9, textY - top)
      end
      local ghead = self:CatGroupHead(gi)
      ghead.wpeEntry, ghead.wpeCaret, ghead.wpeLabel = band.key, gcaret, glabel
      -- The fold handle hugs the caret and the name only: the strip-wide button ate drops meant for
      -- the cells and folded the band on any misclick along the row.
      local gw = (isHead and glabel:GetStringWidth()) or 0
      local gx, gy, gr, gb = labelX - 13, -top, labelX + gw, -(top + headH)
      if ghead.wpeGX ~= gx or ghead.wpeGY ~= gy or ghead.wpeGR ~= gr or ghead.wpeGB ~= gb then
        ghead:ClearAllPoints()
        ns.SnapPoint(ghead, "TOPLEFT", self.content, "TOPLEFT", gx, gy)
        ns.SnapPoint(ghead, "BOTTOMRIGHT", self.content, "TOPLEFT", gr, gb)
        ghead.wpeGX, ghead.wpeGY, ghead.wpeGR, ghead.wpeGB = gx, gy, gr, gb
      end
      ghead:SetShown(isHead)
    end
    -- A folded band keeps its heading but draws no sections: an empty range is the same thing as
    -- skipping the loop, without a second nesting level to keep aligned.
    if not open then band.from, band.to = 0, -1 end
  for bi = band.from, band.to do
    local b = buckets[bi]
    si = si + 1
    local isEmpty = b.empty
    local id = b.id
    local name = b.name
    local n = isEmpty and emptyTiles or #b.slots
    local label = self:CatLabel(si)
    -- Set as a file every layout so a font change reaches the caption -- but only when the face really moved:
    -- the same font written again is a glyph re-layout, and at a ui scale that is not whole pixels per point
    -- that is what stepped the name a pixel sideways on a pass that only changed which item sits in a cell
    -- (see ns.FontOnce). The sand, one step under the band and in the name's own case: a caption names the
    -- contents, so it takes the content ink while the band above it takes the structure one, and the theme's
    -- accent is never a heading. HeadingInk still holds the hue off the item palette, though neither of these
    -- inks lands near it.
    ns.FontOnce(label, self.fontPath or ns.Fonts:Current(), ns.HeadSize(FONT - 4), ns.OutlineFlags())
    label:SetTextColor(ns.HeadingInk("ink"))
    -- No tally beside a caption any more. The cells under it already say how many things there are, and a
    -- parenthesised number set in the caption's own ink read as a second heading on every section. The
    -- pool entry is hidden on every pass rather than left alone, so a build that printed one clears it.
    self:CatCount(si):Hide()
    -- Width from the packing above: the cell count, cut by however many rows this section took on so
    -- that its shelf could take one more section. The width never grows for the caption's sake, so a
    -- long name on a narrow section is cut with an ellipsis rather than given a column of its own.
    local w = catW[bi] or math.min(n, cols)
    if w > cols then w = cols end
    local sw = gridWidth(size, w, gap)
    -- Wrap to a new shelf when this section would run past the grid's right edge. The 0.5 absorbs the
    -- rounding in the density-scaled widths so an exact fit is not bumped to the next row.
    if shelfX > 0 and shelfX + GUTX + sw > gridW + 0.5 then
      shelfY = shelfY + shelfH + GUTY
      shelfX, shelfH = 0, 0
    end
    local sx = (shelfX == 0) and 0 or (shelfX + GUTX)
    local sy = shelfY
    -- The caption's room, read off the shelf it actually landed on rather than off the packing's
    -- shelves: the two can part when the packing gives a tall section a shelf of its own. A section
    -- with another beside it may reach half the gutter between them -- the whole gutter ended its
    -- ellipsis against the next caption's first glyph, and two names touching read as one run of
    -- letters rather than as two sections. The section that closes a shelf may use whatever that
    -- shelf left free, since there is nothing after it to crowd.
    local beside = false
    if bi < band.to then
      local nw = catW[bi + 1]
      if nw then
        if nw > cols then nw = cols end
        beside = (sx + sw + GUTX + gridWidth(size, nw, gap)) <= gridW + 0.5
      end
    end
    local room = beside and (sw - capX + math.floor(GUTX / 2)) or (gridW - sx - capX)
    local truncated = fitLabel(label, name, room, true)
    -- The same guard the group name wears: a caption whose place did not move is not re-pointed, so a
    -- pass that only changed which item sits in a cell cannot step the name one pixel sideways.
    local lx, ly = sx + capX, -sy
    if label.wpeX ~= lx or label.wpeY ~= ly then
      label:ClearAllPoints()
      ns.SnapPoint(label, "TOPLEFT", self.content, "TOPLEFT", lx, ly)
      label.wpeX, label.wpeY = lx, ly
    end
    label:Show()
    local head = self:CatHeader(si)
    head.wpeId, head.wpeLabel = id, label
    head.wpeFull, head.wpeCut = name or "", truncated
    -- The section's own slots, for a right-click transfer to an open window. Empty owns none, so a
    -- right click there does nothing.
    head.wpeSlots = (not isEmpty) and b.slots or nil
    local hw = math.max(1, sw)
    if head.wpeSX ~= sx or head.wpeSY ~= -sy then
      head:ClearAllPoints()
      ns.SnapPoint(head, "TOPLEFT", self.content, "TOPLEFT", sx, -sy)
      head.wpeSX, head.wpeSY = sx, -sy
    end
    if head.wpeSW ~= hw or head.wpeSH ~= capH then
      head:SetSize(hw, capH)
      head.wpeSW, head.wpeSH = hw, capH
    end
    head:Show()
    local secH
    if isEmpty then
      -- Sample empty cells on the shelf like a section's slots: the plain bags' free count, then the
      -- quiver's under the ammo run's own hue, then the reagent bag's under its green. The caption already
      -- totals the free room; these say where it is, in the grid's own cell shape. They live inside secH so
      -- the Empty drop zone covers them, and a release here is the unfile.
      local cellsTop = sy + capH
      local style = self.styleGen or 0
      for k, sample in ipairs(emptySamples) do
        local t = self:EmptyTile(k)
        if t.wpeSize ~= size then ns.SnapSize(t, size, size); t.wpeSize = size end
        if t.wpeCount ~= sample.count then
          t.count:SetText(tostring(sample.count))
          t.wpeCount = sample.count
        end
        if not t.wpePainted or t.wpeKind ~= sample.kind or t.wpeStyle ~= style then
          self:EmptyTileBorder(t, sample.kind)
          t.wpeKind, t.wpeStyle, t.wpePainted = sample.kind, style, true
        end
        if not t.wpeFit or t.wpeFitSize ~= size or t.wpeFitStyle ~= style then
          self:FitEmptyCount(t, size)
          t.wpeFitSize, t.wpeFitStyle, t.wpeFit = size, style, true
        end
        local tx, ty = sx + (k - 1) * step, -cellsTop
        if t.wpeX ~= tx or t.wpeY ~= ty then
          t:ClearAllPoints()
          ns.SnapPoint(t, "TOPLEFT", self.content, "TOPLEFT", tx, ty)
          t.wpeX, t.wpeY = tx, ty
        end
        t:Show()
      end
      shownTiles = emptyTiles
      secH = capH + size
    else
      local cellsTop = sy + capH
      for k, s in ipairs(b.slots) do
        local cx, cy = Layout.Point(k, w, sx, cellsTop, step)
        cy = -cy
        if s.dummy then
          -- Held hole: an item just left this spot while a take-items window is open. Draw the inert
          -- crosshair instead of a live cell, so nothing can be dropped or clicked here and the view
          -- does not reflow under the cursor.
          holes = holes + 1
          local t = self:CatHole(holes)
          if t.wpeSize ~= size then ns.SnapSize(t, size, size); t.wpeSize = size end
          if t.wpeX ~= cx or t.wpeY ~= cy then
            t:ClearAllPoints()
            ns.SnapPoint(t, "TOPLEFT", self.content, "TOPLEFT", cx, cy)
            t.wpeX, t.wpeY = cx, cy
          end
          t:Show()
          -- The hole takes its turn in the cell pool here as well, or every cell behind it is handed a
          -- different widget than it held last pass, and every one of those reads as a moved piece and
          -- repaints: one hole near the top of a window is a repaint of the whole window, on every pass it
          -- appears in -- which is what a right click transfer, emptying a section hole by hole, spent its
          -- time on. `park` takes the turn and draws nothing (a hidden cell, its link dropped so the loops
          -- that walk the shown cells pass it by); the crosshair above is the mark the player sees.
          park()
        else
          -- A folded stack draws the summed count on its one bound slot; an unmerged cell passes nil so it
          -- shows its own slot count. (count is always set, so the > 1 test is what tells a fold from a single.)
          place(s.bag, s.slot, cx, cy, (s.count and s.count > 1) and s.count or nil)
        end
      end
      local rows = math.max(1, math.ceil(n / w))
      secH = capH + Layout.GridHeight(rows, step, size)
    end
    -- The section's own drop zone, sized to its drawn extent (caption through last cell row, the
    -- between-section gap left out). Positioned every layout but kept hidden; the watcher shows it mid drag.
    -- A release sets the held piece down into the bags; with drag-to-pin armed it also pins the piece to
    -- this section, so the zone carries the section id and its name for the hover hint. The Empty section
    -- owns no items, so it is not a pin target (wpeId nil): a drop there just stows, and PinItem would
    -- unfile anyway. It is instead flagged wpeEmpty, so a drop routes through StowToEmptySlot — a placement
    -- into a named empty slot, which keeps a split-off stack its own stack instead of merging it back.
    -- Other has no list row and never builds a zone here.
    local zone = self:CatZone(si)
    zone.wpeActive = true
    zone.wpeId = (not isEmpty) and id or nil
    zone.wpeEmpty = isEmpty and true or nil
    if zone.hint and zone.wpeHint ~= name then
      zone.wpeHint = name
      zone.hint:SetText(ns.Upper(name or ""))
    end
    local zw, zh = math.max(1, sw), math.max(capH, secH)
    if zone.wpeSX ~= sx or zone.wpeSY ~= -sy then
      zone:ClearAllPoints()
      ns.SnapPoint(zone, "TOPLEFT", self.content, "TOPLEFT", sx, -sy)
      zone.wpeSX, zone.wpeSY = sx, -sy
    end
    if zone.wpeSW ~= zw or zone.wpeSH ~= zh then
      zone:SetSize(zw, zh)
      zone.wpeSW, zone.wpeSH = zw, zh
    end
    zone:Hide()
    shelfX = sx + sw
    shelfH = math.max(shelfH, secH)
  end
  end
  -- The bottom of the last shelf, plus the trailing gap. The Empty section sits on that shelf, so the
  -- footer is folded into this one number.
  local contentH = shelfY + shelfH + d.labelGap
  -- The plan is remembered under the list it was filed from, but only when this pass rebuilt it: a light pass
  -- re-places what the last full one worked out, so the signature it would write is the model's, not the plan's,
  -- and claiming it would let a later open resume onto a plan the list has moved past. Left stale, the worst it
  -- costs is one full pass next time.
  if not cached then self.catPlanSig = self:CatPlanSig() end
  if self.catFree then self.catFree:Hide() end
  self:HideCatLabels(si)
  self:HideCatCounts(si)
  self:HideCatHeaders(si)
  self:HideCatZones(si)
  self:HideCatGroups(gi)
  self:HideEmptyTiles(shownTiles)
  self:HideCatHoles(holes)
  -- Whether this pass left a mark on screen at all: the only thing a shut window has to ask before it
  -- decides that the picture it leaves is not one a warm open can resume onto (see the OnHide script).
  self.catHoleLive = (holes > 0) or nil
  -- Opened with an item already on the cursor? Light the zones now; otherwise this hides them.
  self:SyncDropZones()
  return contentH, used, total
end

-- The hairline that seams the currency row off from the grid: the same line the category sections wear,
-- so the band reads as a part of the window without a word over it. Made once and placed on every layout.
function Bags:CurrencyLine()
  if not self.curLine then
    local t = Theme:Rect(self.content, "strokeSoft", "ARTWORK")
    ns.PixelLine(t, 1)
    self.curLine = t
  end
  return self.curLine
end

-- The band's hover plate: one motion-only frame over the whole strip -- the full width of the window and
-- the seam plus every wrapped line of the row. The cells stand a few pixels apart, and without it a
-- pointer crossing a gap left one cell before entering the next, so the add door blinked once per gap.
-- The plate answers its own rectangle, so the row's door (Features/Currencies.lua, LightDoor) can ask one
-- question instead of reading the frame under the hand. Clicks are left off: the plate must not take a
-- carry, a drop or the window's own drag away from the body under it.
function Bags:CurrencyHover()
  if self.curHover then return self.curHover end
  local p = CreateFrame("Frame", nil, self.frame)
  p:SetFrameLevel((self.frame:GetFrameLevel() or 1) + 1)
  p:EnableMouse(true)
  if p.SetMouseClickEnabled then
    p:SetMouseClickEnabled(false)
  else
    -- A client without the split cannot ask for motion alone, and a plate that took clicks would be
    -- worse than a door that blinks in the gaps: it stays inert, and the cells keep their own handlers.
    p:EnableMouse(false)
  end
  p:SetScript("OnEnter", function()
    if ns.Cur then ns.Cur:LightDoor(true) end
  end)
  p:SetScript("OnLeave", function(s)
    -- A leave onto a cell is still inside the band: the plate's rectangle answers, not the topmost frame.
    if ns.Cur and not s:IsMouseOver() then ns.Cur:LightDoor(false) end
  end)
  self.curHover = p
  return p
end

-- The currency band's height for this layout: the air over it, the hairline, and the row itself. Zero
-- when the row is off or when a foreign snapshot is up (the rows above the grid are hidden for it, and
-- this row stands with them). The window adds the whole band to its content, so the row is a real row of
-- the window now.
function Bags:CurrencyMeasure(size, gap, cols)
  if not ns.Cur then return 0 end
  if self.snap then ns.Cur:Hide(); self.curH = 0; return 0 end
  local h = ns.Cur:Measure(size, gap, gridWidth(size, cols, gap), cols)
  if (h or 0) <= 0 then
    self.curH = 0
    return 0
  end
  self.curH = h
  return CUR_SEAM + h
end

-- The hairline and the row itself, seated under the grid. `gridH` is the height the grid took, so the
-- band falls at its foot: the line a step into the air, the cells one seam below the grid.
function Bags:CurrencyPlace(size, gap, gridH, light)
  if (self.curH or 0) <= 0 then
    if self.curLine then self.curLine:Hide() end
    if self.curHover then self.curHover:Hide() end
    if ns.Cur then ns.Cur:Hide() end
    return
  end
  -- The band sits under the grid, not inside it: anchored to the grid it would ride up with the rows while the
  -- grid is scrolled, so both the seam and the plate are measured from the viewport the grid scrolls in.
  local ref = (self.frame and self.frame.wpeScroll) or self.content
  local line = self:CurrencyLine()
  local lineY = -(gridH + CUR_MID)
  if line.wpeY ~= lineY then
    line:ClearAllPoints()
    ns.SnapPoint(line, "TOPLEFT", ref, "TOPLEFT", 0, lineY)
    ns.SnapPoint(line, "TOPRIGHT", ref, "TOPRIGHT", 0, lineY)
    line.wpeY = lineY
  end
  line:Show()
  -- The hover plate takes the seam and the whole wrapped row, from the window's left edge to its right:
  -- the bare pixels beside the cells belong to the band, and a second line grows the strip with the row.
  local hover = self:CurrencyHover()
  if hover.wpeX ~= -PAD or hover.wpeY ~= -gridH then
    hover:ClearAllPoints()
    ns.SnapPoint(hover, "TOPLEFT", ref, "TOPLEFT", -PAD, -gridH)
    ns.SnapPoint(hover, "TOPRIGHT", ref, "TOPRIGHT", PAD, -gridH)
    hover.wpeX, hover.wpeY = -PAD, -gridH
  end
  local hoverH = CUR_SEAM + (self.curH or 0)
  if hover.wpeH ~= hoverH then
    hover:SetHeight(hoverH)
    hover.wpeH = hoverH
  end
  hover:Show()
  ns.Cur.hover = hover
  ns.Cur:Place(self.frame, PAD, self:TopOffset() + gridH + CUR_SEAM, size, gap, light)
end

function Bags:Resize(contentH)
  self.contentH = contentH
  local seam = ns.SeamWatch(self.frame)
  local gw = gridWidth(self.pxSize or self.iconSize, self.cols, self.pxGap or self.gap)
  -- The window stops at its share of the screen and the grid scrolls inside it. The currency row and the footer
  -- stay put: they are chrome, and scrolling the coin display off the bottom of a tall window would take it away
  -- exactly when the bank is full enough to need it.
  -- The band is the seam plus the row it holds: CurrencyMeasure hands the layout those two together, and keeps
  -- only the row itself in self.curH (the hover plate is what adds the seam back). Taking self.curH for the band
  -- left sixteen points of the grid inside the footer and put the currencies a seam below their line, which is
  -- the row that was seen sitting on the character's name and the gold.
  local band = (self.curH or 0) > 0 and (CUR_SEAM + self.curH) or 0
  local gridH = math.max(1, contentH - band)
  local top, foot = self:TopOffset(), FOOTER
  -- The height of the window and the height of the content were rounded to the pixel grid apart from one
  -- another: the frame was sized from their sum, the content from the grid, and the two roundings can land a
  -- pixel apart. On a bottom anchor that stray pixel shows up under the grid, so the sections hanging off the
  -- content's bottom step it while the window's own edge stands still -- reported as the category names
  -- stepping up a pixel and back when a group is folded. Built from parts rounded here, the room under the grid
  -- is the same whole number of pixels in every state, whatever the content's height happens to be.
  local unit = ns.PixelUnit and self.frame and ns.PixelUnit(self.frame)
  if not (unit and unit > 0) then unit = nil end
  -- A length on that grid. Without one -- no frame standing behind ns.PixelUnit -- every length comes
  -- back as it was handed in, which is what the window did before this pass existed.
  local function onGrid(v)
    if not unit then return v end
    return math.floor(v / unit + 0.5) * unit
  end
  local chrome = onGrid(top + band + foot)
  local contentPx = onGrid(gridH)
  local h = chrome + contentPx
  local viewH = gridH
  -- The cap still bites, but only when it really takes a whole pixel away: a share of the screen that comes up
  -- a fraction short of the block is not worth a scroll bar, and the window keeps the pixel it needs.
  local cap = ns.CapHeight(self.frame, h)
  if cap < h then
    local room = onGrid(math.max(1, cap - chrome))
    if contentPx - room >= (unit or 1) then
      viewH, h = room, chrome + room
    end
  end
  self.viewH = viewH
  ns.ScrollLayout(self.frame, self.content, PAD, -top, gw, viewH, gridH,
    (self.pxSize or self.iconSize or 32) + (self.pxGap or self.gap or 4))
  -- A size the window already wears is not set again, for the same reason its rectangle is not re-placed
  -- (see ns.ScrollLayout and ns.PlaceRect): a resize makes the client resolve every anchor under the window,
  -- and on the two right-hand corners the left edge -- where every caption and every cell starts -- is derived
  -- from that resolve. The signature is over the numbers the size is worked out from, so a pass that changed
  -- neither skips the call and a pass that changed anything still takes it.
  local sizeSig = ("%.4f|%.4f"):format(PAD * 2 + gw, h)
  if self.frame.wpeSizeSig ~= sizeSig then
    self.frame.wpeSizeSig = sizeSig
    ns.SnapSize(self.frame, PAD * 2 + gw, h)
  end
  -- The plate is the extra surface the items stand on, over the window's own background, and it runs
  -- the whole window: header, grid and footer are covered alike, and only a skin's own header band is
  -- left alone (Theme:FitPlate). A plate that stopped at the grid would leave the window's background
  -- showing around it as a second tone.
  Theme:FitPlate(self.gridBg, self.frame)
  ns.FitOnScreen(self.frame, "pos")
  ns.Rebase(self.frame, "pos")
  ns.SeamHeal(seam)
  -- Another bag, or another icon size, moves the edge a docked pocket is measured against: the pair is put
  -- back together here, once the window has the rectangle it will be drawn at.
  if ns.PocketDockFollow then ns.PocketDockFollow(self.frame) end
  ns.SnapWindowSoon(self.frame)
end

local function groupNumber(n, sep)
  local out = tostring(math.floor(n))
  -- No separator means nothing to group: the pattern would keep matching its own output ("1234567" comes
  -- back unchanged) and the loop would never end.
  if sep == nil or sep == "" then return out end
  local k
  repeat out, k = out:gsub("^(%d+)(%d%d%d)", "%1" .. sep .. "%2") until k == 0
  return out
end

-- The short form itself lives in Core/Locale.lua (ns.ShortNumber) and the units are locale data; the
-- cell badges fold through their own, tighter token there (ns.ShortCount). Whether a number folds at all
-- is the Short amounts switch, and the separator between its hundreds is a setting of its own.
function ns.FormatNumber(n)
  if Bags.goldShort then return ns.ShortNumber(n) end
  return groupNumber(n, ns.GoldSep())
end

-- A coin in a line of money is either ours or the client's. Both are written here as a texture escape, so
-- the setting swaps the art and nothing else: the same size, the same lift, the same gap after the digits.
--
-- The last number of each escape is the icon's own lift off the baseline. At 0 the coin hangs on the
-- digits' bottom -- a texture in a string is drawn sitting on the baseline -- so it reads as standing under
-- the number rather than level with it (owner: "выровнена по низу числа, а не посередине"). One pixel up
-- puts its middle on the digits' middle at the sizes this addon writes money in. The letter form below
-- needs none of this: a letter is text and rides the line by itself.
local COIN_PATH = {
  blizz = { g = "Interface\\MoneyFrame\\UI-GoldIcon",
            s = "Interface\\MoneyFrame\\UI-SilverIcon",
            c = "Interface\\MoneyFrame\\UI-CopperIcon" },
  own = { g = "Interface\\AddOns\\Warpee\\Media\\Icons\\coin-gold",
          s = "Interface\\AddOns\\Warpee\\Media\\Icons\\coin-silver",
          c = "Interface\\AddOns\\Warpee\\Media\\Icons\\coin-copper" },
}
-- Warpee's own coin, on by default and behind the "Blizzard icons" switch otherwise. Baked, not tinted: a
-- texture inside a string has no vertex colour, so the metal is in the file, in the letters' own hexes
-- (COIN_HEX) -- the switch swaps art, not colour. 24px, not 12: 12 units are drawn magnified above scale 1.0
-- and smeared, while 24 is one texel per pixel at 2.0; nothing is pure black, and the ring is not the 128px
-- mark sampled down (0.09 texel per pixel turned it to noise). The size is three quarters of the face the coin
-- rides -- a string cannot measure its text, and a fixed 12 shrank against the digits as density rose. A
-- caller that hands no face keeps 12: the guild bank and the gold tooltip.
local COIN_UNITS, COIN_CACHE = 12, {}
local function coinSet(font)
  local n = COIN_UNITS
  if font then n = math.max(8, math.min(24, math.floor(font * 0.75 + 0.5))) end
  local hit = COIN_CACHE[n]
  if not hit then
    hit = {}
    for tag, paths in pairs(COIN_PATH) do
      local set = {}
      for letter, path in pairs(paths) do set[letter] = ("|T%s:%d:%d:2:1|t"):format(path, n, n) end
      hit[tag] = set
    end
    COIN_CACHE[n] = hit
  end
  return hit
end
local COIN_DEFAULT = coinSet(nil)
local COIN_OWN, COIN_ICON = COIN_DEFAULT.own, COIN_DEFAULT.blizz
-- The guild bank writes its money a coin at a time and cannot go through FormatMoney, so the two tables of
-- escapes travel with the colour table below.
ns.COIN_OWN, ns.COIN_ICON = COIN_OWN, COIN_ICON
local COIN_HEX = { g = "ffd700", s = "c7c7cf", c = "eda55f" }
-- The colour of a coin's letter is the one thing another window can borrow from here: the guild
-- bank writes its money a coin at a time, so it cannot go through FormatMoney, and the letters of
-- a coin are the same colour wherever they are written.
ns.COIN_HEX = COIN_HEX

local function whiteNum(str, deep, plain)
  if plain then return "|cffffffff" .. str .. "|r" end
  return "|cff" .. Theme:Hex(deep and "overlay" or "text") .. str .. "|r"
end

local function coinUnit(letter, font, letters)
  -- A letter is a word and outranks both coins: asking for letters asks for no coin at all. The folded form
  -- asks for one outright (see letterParts): its own units are letters, so under the first unit the purse is
  -- written in letters too, and a coin picture there would be the only picture in a line of words.
  if letters or Bags.goldLetters then
    -- The space before the letter: "123 g" reads as a number and a unit, where "123g" reads as a weight.
    return " " .. "|cff" .. COIN_HEX[letter] .. ns.CoinLetter(letter) .. "|r"
  end
  local set = coinSet(font)
  return Bags.goldBlizzard and set.blizz[letter] or set.own[letter]
end

local function coinSeg(num, letter, deep, plain, font, letters)
  return whiteNum(num, deep, plain) .. coinUnit(letter, font, letters)
end

-- An unfolded price must not lose copper or turn a nonempty purse into zero.
function ns.ShortGoldParts(money)
  local num, unit = ns.ShortUnits(math.floor(money / 10000), true)
  local copper = money % 10000
  if not unit and copper ~= 0 then
    num = num .. ns.ShortDec(ns.ShortForm()) .. ("%04d"):format(copper):gsub("0+$", "")
  end
  return num, unit
end

local function shortMoney(money, deep, plain)
  local num, unit = ns.ShortGoldParts(money)
  local text = whiteNum(num, deep, plain)
  return unit and (text .. "|cff" .. COIN_HEX.g .. unit .. "|r") or text
end

-- A thousand gold, in copper: the amount the folded form starts at. Below it nothing folds, so the purse is
-- written out exactly (see letterMoney).
local SHORT_FLOOR = 10000000

-- The purse under the first unit, written in letters. The folded units are letters (K, M), so an amount too
-- small to fold speaks the same vocabulary: the bare "834" this band used to leave said nothing about what
-- it counted, and a purse of copper came out as 0.0009 of a gold.
-- The folded form has room for one figure, so it carries the gold and nothing else: its own units are gold, and
-- a purse of 834 gold 72 silver is 834 g to a line that has already given up its silver and copper to say so.
-- A purse that has not reached a gold reads as "0 g" rather than spilling silver and copper into a form that
-- speaks in gold alone.
local function letterParts(money, deep, plain, font)
  return coinSeg(ns.FormatNumber(math.floor(money / 10000)), "g", deep, plain, font, true)
end

-- The same purse as one line: the pieces letterParts hands a column layout, with the rule the coin line
-- keeps on a single string -- nothing is written past the last coin the sum carries, so 834 gold is
-- "834 g", not "834 g 0 s 0 c". The gold-only rule above holds here too, so the line and the columns of a
-- window agree on what the folded form writes.
local function letterMoney(money, deep, plain, font)
  return coinSeg(ns.FormatNumber(math.floor(money / 10000)), "g", deep, plain, font, true)
end

-- The same purse in the shape the guild bank's gold coin needs: a figure and the letter that names it, apart
-- rather than joined, because that window writes its money one coin at a time and colours the letter itself.
-- Under the first folded step it is the exact gold in a letter, which is what letterMoney writes right above,
-- so the two windows cannot say different things about the same purse: 834 gold reads "834 g" in both and
-- never folds into a tenth of a unit of its own in one of them.
function ns.ShortPurseParts(money)
  if money < SHORT_FLOOR then return ns.FormatNumber(math.floor(money / 10000)), " " .. ns.CoinLetter("g") end
  return ns.ShortGoldParts(money)
end

-- The last field is the face the money is written in, in units. It is what sizes the coin (coinSet above):
-- a line that knows its own font hands it over -- both footers read it off the label they are about to paint
-- -- and a line that does not leaves it out and gets the money line's own 12.
-- The three coins of a sum, one string each, in the same ink and with the same coin pictures FormatMoney writes.
-- A window that lines copper up under copper needs the pieces rather than the whole line. They are written from
-- the largest coin down, and only from the first coin the sum carries: 9 copper is "9 c", not "0 g 0 s 9 c",
-- and 78 silver is "78 s 90 c", never led by a zero gold. But once a coin is written every smaller one follows,
-- zeroes included, so a purse of pure gold ends on "0 s 0 c" instead of a hole over the copper column.
function ns.MoneyParts(money, goldOnly)
  money = money or 0
  if Bags.goldShort then
    -- Folded from a thousand gold up; under it the purse is written out in letters, so a window that lines
    -- copper up under copper gets the three pieces rather than one folded string.
    if money < SHORT_FLOOR then return letterParts(money, true) end
    return shortMoney(money, true)
  end
  local g = math.floor(money / 10000)
  if goldOnly then return coinSeg(ns.FormatNumber(g), "g", true) end
  local sv = math.floor((money % 10000) / 100)
  local cp = money % 100
  if g > 0 then
    return coinSeg(ns.FormatNumber(g), "g", true), coinSeg(sv, "s", true), coinSeg(cp, "c", true)
  end
  if sv > 0 then return nil, coinSeg(sv, "s", true), coinSeg(cp, "c", true) end
  return nil, nil, coinSeg(cp, "c", true)
end

function ns.FormatMoney(money, goldOnly, deep, plain, font)
  money = money or 0
  if Bags.goldShort then
    if money < SHORT_FLOOR then return letterMoney(money, deep, plain, font) end
    return shortMoney(money, deep, plain)
  end
  local g = math.floor(money / 10000)
  if goldOnly == nil then goldOnly = Bags.goldOnly end
  if goldOnly then return coinSeg(ns.FormatNumber(g), "g", deep, plain, font) end
  local sv = math.floor((money % 10000) / 100)
  local cp = money % 100
  local parts = {}
  if g  > 0 then parts[#parts + 1] = coinSeg(ns.FormatNumber(g), "g", deep, plain, font) end
  if sv > 0 then parts[#parts + 1] = coinSeg(sv, "s", deep, plain, font) end
  if cp > 0 or #parts == 0 then parts[#parts + 1] = coinSeg(cp, "c", deep, plain, font) end
  return table.concat(parts, " ")
end
-- The money the corner shows: the live purse on the own bags, the viewed character's remembered gold on a
-- snapshot. A snapshot of a character whose gold was wiped (or never kept) has no number, so it reads as a
-- dash instead of the viewer's own money -- the corner then matches the bags being shown, not the player.
function Bags:FormatMoney()
  -- The face the corner is written in, read off the label itself: the density moves it (FONT + 1) and the
  -- coin has to move with it, which is the whole point of coinSet.
  local face = self.money and select(2, self.money:GetFont()) or nil
  if self.snap then
    local m = ns.Vault:CharGold(ns.Vault:ViewKey("bags"))
    return m and ns.FormatMoney(m, nil, Theme:IsLight(), nil, face) or "—"
  end
  return ns.FormatMoney(GetMoney(), nil, Theme:IsLight(), nil, face)
end

function Bags:UpdateBagBar()
  if not self.bagButtons then return end
  local path = ns.Fonts:Current()
  if self.bagTitle then self.bagTitle:SetFont(path, FONT - 1, ns.OutlineFlags()) end
  for _, b in ipairs(self.bagButtons) do
    local bagID = b.wpeBagID
    local tex
    if bagID == 0 then
      tex = "Interface\\Buttons\\Button-Backpack-Up"
    else
      tex = GetInventoryItemTexture("player", C_Container.ContainerIDToInventoryID(bagID))
    end
    b.icon:SetTexture(tex or "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag")
    local free = select(1, C_Container.GetContainerNumFreeSlots(bagID)) or 0
    b.count:SetText(free > 0 and free or "")
    if b.Count and ns.ApplyBadge then
      ns.ApplyBadge(b, "count")
      b.Count:SetAlpha(1)
    end
  end
end

function Bags:Refont()
  self.fontPath = ns.Fonts:Refresh()
  if not self.pool then return end
  for _, b in ipairs(self.pool) do
    b.link = nil
  end
end

function Bags:HighlightBag(bagID)
  if self.snap then return end
  -- A bag the grid is not showing has no cell to light up, and fading the rest with
  -- nothing highlighted only blanks the window: a reagent bag with reagents hidden, or a
  -- bag slot with nothing in it. Nothing is dimmed unless something is lit.
  local hit = false
  for j = 1, (self.shown or 0) do
    local b = self.pool[j]
    if b and b.wpeBagID == bagID then hit = true; break end
  end
  if not hit then return end
  self.hlBag = bagID
  for j = 1, (self.shown or 0) do
    local b = self.pool[j]
    if b then
      local on = (b.wpeBagID == bagID)
      -- The hover dims like a search miss, not to near-zero: bagMiss rides the same paint the
      -- search uses, so the icon greys and the ring and the badges fade. The bag's own cells keep
      -- only a faint wash (0.12 against the usual 0.30): with everything else dimmed filled cells
      -- read on their own and the bar button under the pointer carries the accent edge, but one
      -- blank slot looks like another, so an empty bag still needs the wash to read. The search
      -- flag is untouched, so a search and a hover combine and the leave pass restores whichever
      -- is still on.
      b.bagMiss = (not on) and true or nil
      ns.SetSlotHighlight(b, on, 0.12)
      self:ApplyToButton(b)
    end
  end
end

function Bags:ClearBagHighlight()
  if self.snap then return end
  self.hlBag = nil
  for j = 1, (self.shown or 0) do
    local b = self.pool[j]
    if b then
      ns.SetSlotHighlight(b, false)
      b:SetAlpha(1)
      b.bagMiss = nil
      self:ApplyToButton(b)
    end
  end
end

function Bags:PlaceBagFromCursor(bagID)
  if InCombatLockdown() then ClearCursor(); return end
  if bagID == 0 then ClearCursor(); return end
  local inv = C_Container.ContainerIDToInventoryID(bagID)
  if not inv then ClearCursor(); return end
  PutItemInBag(inv)
end

function Bags:UpdateCharTag()
  if not self.charTag then return end
  local key = ns.Vault:ViewKey("bags")
  local name, class
  if key == ns.Vault:Owner() then
    name = UnitName("player")
    local _, cls = UnitClass("player")
    class = cls
  else
    for _, e in ipairs(ns.Vault:Chars(true)) do
      if e.key == key then name, class = e.name, e.class; break end
    end
  end
  ns.PaintCharTag(self.charTag, name or (key and key:match("^(.-)%-")) or "?", class)
end

function Bags:ToggleCharPicker(anchor)
  if not ns.CharPicker then return end
  ns.CharPicker:Toggle(anchor or self.charTag, "left",
    function(key) self:SelectChar(key) end, ns.Vault:ViewKey("bags"), "bags",
    function() return self.iconSize end)
end

function Bags:SelectChar(key)
  if not ns.Vault:SetView("bags", key) then return end
  local wasSnap = self.snap
  self.snap = (ns.Vault:ViewKey("bags") ~= ns.Vault:Owner()) or nil
  if self.snap and ns.CurPicker then ns.CurPicker:Close() end
  -- Back from someone else's bags: the live cells were only hidden while the saved box stood (the layout parks
  -- the pool it is not using), so each one still carries the link and count its last paint wrote. The pass that
  -- lays them out again then finds "nothing changed" in every one of them and leaves the ring that paint drew --
  -- while the verdicts moved on in the meantime (a level, an item whose data landed, a red that arrived from the
  -- queued read after that paint). Dropping the keys makes this one pass redraw them, which is exactly what
  -- moving the piece by hand does. The bank has always done this: View:Repaint clears every pool's links.
  if wasSnap and not self.snap and ns.ClearItemPaint then ns.ClearItemPaint() end
  self:UpdateCharTag()
  if self.frame and self.frame:IsShown() then self:Layout(true) end
  -- Coming back from a saved box, the row was hidden through the whole visit (Cur:Apply answers a snapshot by
  -- hiding it, never by repainting), so a count or a pin that moved in the meantime waited for a pass. The
  -- layout above has just seated the row again from the rows in hand; this asks for the read that keeps them
  -- true, and is a no-op on the way into a snapshot.
  if ns.Cur and ns.Cur.Apply then ns.Cur:Apply() end
end

-- Whether the house is up. The frame is the truth: the client's own player interaction manager loads
-- Blizzard_AuctionHouseUI and shows it before it hands PLAYER_INTERACTION_MANAGER_FRAME_SHOW to any addon
-- (FrameXML registers that event at login, so its handler runs first), which means a paint made from that
-- same event already sees the house. The flag is only the second word: the UI is load-on-demand, so the
-- frame does not exist until the manager loads it, and a client that skipped the load (a trial account is
-- refused the house) still has an answer. Read from one place, the paint and the edges agree on the screen.
local auctionOpen = false
local function auctionUp()
  local f = AuctionHouseFrame
  if f and f.IsShown then return f:IsShown() and true or false end
  return auctionOpen and true or false
end

-- What the interaction rules answer from, in one cheap line: which window is up, and whether the merchant
-- in it is buying. The answers are all that turns the red "cannot wear / cannot hand over" ring on, and they
-- cannot have changed between two opens of the same, unchanged context.
local function interactionSig()
  local V = ns.Vendor
  -- The bank is not in this line: it has its own edges (OnBankOpened, OnBankClosed and the mode switch)
  -- and they redraw through RefreshBagDim themselves. Carrying bankerOpen here made the next open see a
  -- changed signature and run the full pass a second time, which is the cost that followed every bank.
  return table.concat({
    tostring(V and V.IsOpen and V:IsOpen() and true or false),
    tostring(V and V.CanBuy and V.IsOpen and V:IsOpen() and V:CanBuy() and true or false),
    tostring(MailFrame and MailFrame.IsShown and MailFrame:IsShown() and true or false),
    tostring(AuctionHouseFrame and AuctionHouseFrame.IsShown and AuctionHouseFrame:IsShown() and true or false),
    tostring(TradeFrame and TradeFrame.IsShown and TradeFrame:IsShown() and true or false),
  }, "|")
end

-- The client's own item context -- the socket, the scrapper, the upgrade window -- is the one rule that is
-- neither an addon window nor a flag: it is asked. One probe on one cell answers it for the whole pool, so
-- the question costs the same wherever it is put. 0 is "no context is open" (every cell answers false, and
-- so does a client that does not have the util), 1 and 2 are the two live answers. The number is the coarse
-- half only: which cell is refused is still the per-cell question the paint asks.
local ctxProbe
do
  local R = ItemButtonUtil and ItemButtonUtil.ItemContextMatchResult
  if ItemButtonUtil and ItemButtonUtil.GetItemContextMatchResultForItem and R and ItemLocation then
    local MATCH, MISMATCH = R.Match, R.Mismatch
    ctxProbe = function()
      local b = ns.Bags and ns.Bags.pool and ns.Bags.pool[1]
      if not (b and b.wpeBagID and b.GetID) then return 0 end
      local loc = ItemLocation:CreateFromBagAndSlot(b.wpeBagID, b:GetID())
      if not (loc and loc:IsValid()) then return 0 end
      local ok, res = pcall(ItemButtonUtil.GetItemContextMatchResultForItem, loc)
      if not ok then return 0 end
      if res == MISMATCH then return 2 end
      if res == MATCH then return 1 end
      return 0
    end
  end
end
ns.CtxProbe = ctxProbe

-- The open context's own name, as the client reports it: what makes one context different from another.
-- Two visits to the same gem socket are the same answer only while the identity and the cell below agree.
ns.CtxKey = (ItemButtonUtil and ItemButtonUtil.GetItemContext) and function()
  local ok, c = pcall(ItemButtonUtil.GetItemContext)
  if not ok then return 0 end
  return c or 0
end or nil

function Bags:VendorState(kind)
  -- The guild vault keeps no flag of its own on the client side: its window is the truth, and it is already
  -- up by the time the bags are opened beside it (see ns.SyncGuildDim). Read here, once per pass, so the
  -- paint that follows draws the grey in the pass the visit already costs instead of a second one after it.
  if ns.SyncGuildDim then ns.SyncGuildDim() end
  if self.pool then
    for _, x in ipairs(self.pool) do ns.LockClicks(x) end
  end
  local F = ns.Fav
  if F then
    for i = 1, (F.max or 0) do ns.LockClicks(F.slots[i]) end
  end
  local P = ns.Pocket
  if P then
    for i = 1, (P.max or 0) do ns.LockClicks(P.slots[i]) end
    for _, x in pairs(P.recSlots) do ns.LockClicks(x) end
  end
  local R = ns.Recent
  if R then
    for _, x in pairs(R.slots) do ns.LockClicks(x) end
  end
  local b = self.sellBtn
  if not b then return end
  b:SetShown(not self.snap)
  -- The coin is painted from wpeSellReady (RefreshSellCoin), which asks for a buying merchant AND
  -- something to sell. The button itself stays enabled even when the coin is dim, so the tooltip
  -- ("Talk to a merchant first") can say why instead of the button going dead. The merchant edge changes
  -- both halves, so the coin is refreshed here.
  self:RefreshSellCoin()
  -- The merchant edge changes what VendorBlocked answers, so re-dim the open bags here: the grey appears the
  -- moment a buying merchant is up and clears when he closes or turns out repair-only. The dim moves the
  -- generation under every cell's blocked answer, which makes the pass after it ask the client six questions
  -- per cell -- and an open with the same window up asks the same questions it asked last time, which is two
  -- hundred cells of reads for an answer already on them. Only a context that actually changed is asked again;
  -- the real edges (the merchant opening or closing, the bank, the mail) still come through here and still
  -- redraw.
  --
  -- Which way is the caller's word: the merchant's own close passes "vendorClosed" (see Features/Vendor.lua),
  -- since a stall going away can only take its refusal with it. Everything else here is an open or a pass and
  -- keeps the full one.
  local sig = interactionSig()
  if sig ~= self.vendorSig then
    self.vendorSig = sig
    if ns.RefreshBagDim then ns.RefreshBagDim(kind) end
  end
  -- What the cells are about to be painted with, as far as the house is concerned: the pass that follows this
  -- one paints them here, and the auction edge compares this against the frame so a paint that already drew
  -- the house's grey is not undone and redone by the event that announced the house.
  self.houseAt = auctionUp()
  self:FitHeader()
end

-- The coin's gold is the conjunction of two reads, never one: a merchant who is open and actually buying,
-- AND something in the live bags the player's own sell rules would hand over (Vendor:Scan runs the ilvl
-- window, the grey/consumable/token toggles, the keep settings and the carousel marks). CanBuy covers the
-- repair-only stall -- open, but with empty shelves, so it would sell nothing -- in the same read.
-- Guarded for the pre-login window where the bags exist but Vendor has not loaded. Cheap: it is the same
-- per-slot container read the sell run already does, no tooltip scan, in keeping with the no-scan rule,
-- and it only runs at all while a merchant is up.
-- The sell coin answers one bit: a merchant who buys, and something in the bags he would take. Both halves are
-- cheap to ask about and expensive to answer -- V:Scan sweeps every slot of every bag with two client reads a
-- piece -- and one open paid that sweep three times: the layout's own VendorState, UpdateMeta under it, and the
-- merchant edge that brought the window up. All three asked about the same bags under the same merchant, so
-- none of them could have got a different answer.
--
-- The key is what the answer is made of: the bag generation, which Core raises on every bag event in the
-- player's own containers, and the merchant's own two facts -- open, and how many wares stand on the shelf.
-- A second ask under the same key is four compares. What rides on a bag but not on a bag event -- a vendor rule
-- in the settings, a mark or a lock the player set -- asks with force, and the options page and sellRepaint
-- both do (see Features/Vendor.lua and Features/OptionsPages.lua).
Bags.bagGen = 0

function Bags:RefreshSellCoin(force)
  local b = self.sellBtn
  if not b then return end
  local V = ns.Vendor
  local open = (V and V.IsOpen and V:IsOpen()) and true or false
  local numb = (open and GetMerchantNumItems and tonumber(GetMerchantNumItems())) or 0
  if force and V and V.ForgetScan then V:ForgetScan() end
  if force or self.sellGen ~= Bags.bagGen or self.sellOpen ~= open or self.sellNumb ~= numb then
    local ready = false
    if open and V.CanBuy and V:CanBuy() then
      if V.HasSellable then
        ready = V:HasSellable() and true or false
      elseif V.Scan then
        local list = V:Scan()
        ready = list and #list > 0 or false
      end
    end
    self.sellGen, self.sellOpen, self.sellNumb = Bags.bagGen, open, numb
    b.wpeSellReady = ready
  end
  -- The paint is not the sweep: it is one button, it carries the hover and the theme as well as the coin, and
  -- a theme change reaches it here without touching the bags. Only the scan is worth sparing.
  b:Repaint()
end

function Bags:BrowseState()
  local V = ns.Vault
  local b = self.bankBtn
  if b then
    local on = ((ns.Bank and ns.Bank.bankerOpen) or V:Saved("bank") or V:Saved("warband"))
               and true or false
    -- The icon dresses itself in its own paint (see Build): the repaint this makes is what dims it
    -- and, where the button carries a ground, what keeps that copy on the same alpha.
    ns.SetButtonEnabled(b, on)
  end
  local t = self.charTag
  if t then
    local on = V:Others("bags") > 0 or (self.snap and true or false)
    t:SetEnabled(on)
    t:SetAlpha(on and 1 or 0.6)
    if t.caret then t.caret:SetTint(on and "dim" or "faint") end
  end
end

-- While the auction house is open, an item the house will not take reads as unavailable, the same grey
-- the search gives a miss, so the eye goes to what can go on the block. The house is asked rather than
-- guessed at: C_AuctionHouse.IsSellItemValid is the call its own sell slot makes, and the guesses this
-- function used to make were wrong in both directions — an item with no vendor price (dust, an essence)
-- and a plain quest item are both listable here, while the bound flag alone leaves every other refusal
-- lit. The call is per-slot and cheap, and the answer is cached on the cell with the rest of the blocked
-- chain (ApplyToButton), so a layout asks it once per piece, not once per pass. There is no fallback: a
-- piece the house has no answer for stays lit, because the bound flag is not the house's rule — quest
-- items, soulbound pieces and materials are all decided by that call, and a guess only greys the wrong
-- cells.
function ns.AuctionBlocked(b)
  if not auctionUp() then return false end
  if not (b and b.wpeBagID and b.GetID) then return false end
  local info = C_Container.GetContainerItemInfo(b.wpeBagID, b:GetID())
  if not info then return false end
  if C_AuctionHouse and C_AuctionHouse.IsSellItemValid and ItemLocation then
    local loc = ItemLocation:CreateFromBagAndSlot(b.wpeBagID, b:GetID())
    if loc and loc:IsValid() then
      -- displayError off: the answer is wanted, not the client's own error line.
      local ok, valid = pcall(C_AuctionHouse.IsSellItemValid, loc, false)
      if ok and valid ~= nil then return not valid end
    end
  end
  return false
end

-- Flip the auction dim on and off with the house, and re-dim the open bags at each edge so the grey
-- appears the moment the window is up and clears when it closes. Mirrors the merchant path.
--
-- PLAYER_INTERACTION_MANAGER_FRAME_SHOW/HIDE is the signal Blizzard's own UI moved to in 10.0: the
-- interaction manager loads and shows the frame from it. It is what the guild bank and the mail in this file
-- already watch, and it is the edge the close needs: a closing house can reach the client's own close inside
-- the frame's OnHide, while the frame is still up, and a blocked answer re-read at that moment still says
-- "refused". The interaction hide runs after the manager has hidden the frame, so it is the one that
-- settles the cells. AUCTION_HOUSE_SHOW/CLOSED stays as the second word, since it is the legacy signal and
-- the modern UI no longer listens to it.
do
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("AUCTION_HOUSE_SHOW")
  ev:RegisterEvent("AUCTION_HOUSE_CLOSED")
  local IT = Enum and Enum.PlayerInteractionType
  local AUCTION = IT and IT.Auctioneer
  if AUCTION then
    ev:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
    ev:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
  end
  ev:SetScript("OnEvent", function(_, event, kind)
    local up
    if event == "AUCTION_HOUSE_SHOW" then
      up = true
    elseif event == "AUCTION_HOUSE_CLOSED" then
      up = false
    elseif AUCTION and kind == AUCTION then
      up = (event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
    end
    if up == nil then return end
    auctionOpen = up
    if not up then
      -- A closing house can only take a reason away: a piece it refused is listable nowhere else, and no
      -- piece becomes refused by a window going away. That is the bank's own case (see ns.RefreshBagDim), so
      -- the cells keep the answer they have and only the grey ones are asked again -- a cold open that
      -- painted the house's grey and then lost it paid a whole second pass for nothing. The edge is cheap
      -- to repeat: a close that lands while the frame is still up clears nothing, and the interaction hide
      -- that follows clears it.
      if ns.RefreshBagDim then ns.RefreshBagDim("houseClosed") end
      -- The close has just painted the cells without the house, so the stamp that says what they were
      -- painted with has to move too. Left at the value a layout wrote while the house was still up, the
      -- next open compared it to the frame, read "already painted" and skipped the grey -- only a moved
      -- piece, redrawn by its own pass, brought it back.
      if ns.Bags then ns.Bags.houseAt = auctionUp() end
      return
    end
    -- A pass that painted with the house already up has nothing left to say. The frame is what that paint
    -- read (auctionUp), so it is what the edge compares -- an auto open at the house paints in the same
    -- frame the window comes up in, and the event lands after it.
    if ns.Bags and ns.Bags.houseAt == auctionUp() then return end
    if ns.RefreshBagDim then ns.RefreshBagDim() end
    if ns.Bags then ns.Bags.houseAt = auctionUp() end
  end)
end

-- The game already knows which bag slots do not belong in whatever interaction window is open: the item
-- upgrade frame, the scrapper, a gem socket, the runeforge, void storage, a bank type that refuses the
-- item. It greys those cells in its own bags. ItemButtonUtil answers the same question for a slot across
-- every context at once, so one match test says which cells to dim without the addon having to name the
-- window or know its rules. DoesNotApply means nothing is open; only a real Mismatch dims. The house and
-- the merchant keep their own reasons above; this is everything the client itself fades.
local ctxMismatch = ItemButtonUtil and ItemButtonUtil.ItemContextMatchResult
  and ItemButtonUtil.ItemContextMatchResult.Mismatch
function ns.ContextBlocked(b)
  if not (ctxMismatch and ItemButtonUtil.GetItemContextMatchResultForItem) then return false end
  if not (b and b.wpeBagID and b.GetID and ItemLocation) then return false end
  local loc = ItemLocation:CreateFromBagAndSlot(b.wpeBagID, b:GetID())
  if not (loc and loc:IsValid()) then return false end
  local ok, res = pcall(ItemButtonUtil.GetItemContextMatchResultForItem, loc)
  return ok and res == ctxMismatch
end

-- The client fires this the moment an interaction window opens, closes, or switches (a new bank type,
-- the next socket). Re-dim the open bags on it so the grey tracks the window with no polling.
do
  if ItemButtonUtil and ItemButtonUtil.RegisterCallback and ItemButtonUtil.Event then
    local owner = {}
    -- One cheap probe for the whole event: with no context open the client answers DoesNotApply for any
    -- location, so one cell is enough to know that every answer is false. That is the bank close (and any
    -- other window going away), and there only the cells that were blocked can change -- no need to ask
    -- about all four hundred. A context that just opened answers Match or Mismatch and takes the full pass.
    local function noContext()
      if not (ItemButtonUtil and ItemButtonUtil.GetItemContextMatchResultForItem
              and ItemButtonUtil.ItemContextMatchResult and ItemLocation) then return false end
      local b = ns.Bags and ns.Bags.pool and ns.Bags.pool[1]
      if not (b and b.wpeBagID and b.GetID) then return false end
      local loc = ItemLocation:CreateFromBagAndSlot(b.wpeBagID, b:GetID())
      if not (loc and loc:IsValid()) then return false end
      local ok, res = pcall(ItemButtonUtil.GetItemContextMatchResultForItem, loc)
      if not ok then return false end
      -- Anything that is not the two live answers means no context is open. The name of the third one has
      -- changed between builds, and a context that IS open always answers Match or Mismatch.
      local R = ItemButtonUtil.ItemContextMatchResult
      return res ~= R.Match and res ~= R.Mismatch
    end
    ItemButtonUtil.RegisterCallback(ItemButtonUtil.Event.ItemContextChanged, function()
      if not ns.RefreshBagDim then return end
      if noContext() then
        ns.RefreshBagDim("bankClosed")
      else
        ns.RefreshBagDim()
      end
    end, owner)
  end
end

-- The guild bank is not one of the contexts ItemButtonUtil answers for, so the client never fades a bag
-- slot for it and ContextBlocked stays blind here. The rule the guild bank enforces is its own: a slot
-- takes anything except an item bound to the player and an account-bound-until-equipped item, so those
-- two are what read as unavailable while the guild vault is open. Both flags come off the container info
-- and the item location, no tooltip scan, in keeping with the no-scan-per-slot rule.
local guildOpen = false
local mailOpen = false
function ns.GuildDepositBlocked(b)
  if not guildOpen then return false end
  if not (b and b.wpeBagID and b.GetID) then return false end
  local info = C_Container.GetContainerItemInfo(b.wpeBagID, b:GetID())
  if not info then return false end
  if info.isBound then return true end
  if ItemLocation and C_Item and C_Item.IsBoundToAccountUntilEquip then
    local loc = ItemLocation:CreateFromBagAndSlot(b.wpeBagID, b:GetID())
    if loc and loc:IsValid() then
      local ok, boa = pcall(C_Item.IsBoundToAccountUntilEquip, loc)
      if ok and boa then return true end
    end
  end
  return false
end

-- Whether the client has an item context open at all -- a gem socket, the scrapper, the upgrade window.
-- Asked as an identity, not as a cell's answer: the probe below says what one cell thinks, and a cell that
-- is not the subject of the context answers "does not apply" whether the context is open or not, so it
-- cannot tell "nothing is open" from "this cell is not the one". The client's own HasItemContext is the
-- question asked properly, and GetItemContext is only the fallback for a build that has one without the
-- other (it answers nil when no context is open).
local ctxOpen
do
  local U = ItemButtonUtil
  if U and U.HasItemContext then
    ctxOpen = function()
      local ok, has = pcall(U.HasItemContext)
      if not ok then return false end
      if has ~= nil then return has and true or false end
      if not U.GetItemContext then return false end
      local ok2, c = pcall(U.GetItemContext)
      return ok2 and c ~= nil and c ~= 0
    end
  elseif U and U.GetItemContext then
    ctxOpen = function()
      local ok, c = pcall(U.GetItemContext)
      return ok and c ~= nil and c ~= 0
    end
  end
end
ns.CtxOpen = ctxOpen

-- The one kind of context whose answer a pass may trust: the depositing ones. A slot is refused by them
-- for what the item is (bound, unique, a tab that will not take it), never for something the window holds,
-- so the same identity twice is the same answer for every cell -- which is exactly what makes the vault
-- greys stay put while its window is up. Every other context answers about a subject that can move under
-- the same name (the enchant being cast, the gem being socketed), and those keep the full pass.
local ctxStill
do
  local U = ItemButtonUtil
  if U and U.GetItemContext and U.ItemContextEnum then
    local E = U.ItemContextEnum
    local STILL = {}
    if E.BankDepositing ~= nil then STILL[E.BankDepositing] = true end
    if E.GuildBankDepositing ~= nil then STILL[E.GuildBankDepositing] = true end
    if next(STILL) then
      ctxStill = function()
        local ok, c = pcall(U.GetItemContext)
        return ok and c ~= nil and STILL[c] == true
      end
    end
  end
end
ns.CtxStill = ctxStill

-- What GuildDepositBlocked reads, for the edges that have to know whether the pass already drew the vault.
function ns.GuildDimUp()
  return guildOpen
end

-- Owns the vault's flag. One place sets it, so an edge repeated by the client's own event costs nothing
-- (a flag that did not move is not an edge), and so the pass that opens the bags beside the vault can be
-- handed the answer before it paints: the callers that know a window is coming raise the flag first, and
-- the open then draws the grey in its own pass instead of paying a second one for it.
--
-- The bags already on screen are another matter: nothing is about to paint for them, so the edge paints.
function ns.SetGuildDim(up)
  up = up ~= false
  if up == guildOpen then return false end
  guildOpen = up
  -- A reason that was not there a moment ago (or one that just went away): the cells' blocked answers are
  -- held under a generation, and without this the next paint would find every answer current.
  if ns.BumpBlocked then ns.BumpBlocked() end
  local B = ns.Bags
  if B and B.frame and B.frame:IsShown() and not B.inPass and ns.RefreshBagDim then
    -- The window was up before the bags came to it: paint now. The close is the cheap edge (only the cells
    -- the vault refused are asked again).
    if up then ns.RefreshBagDim() else ns.RefreshBagDim("guildClosed") end
  end
  return true
end

-- The guild vault's own window is the truth for its rule. Blizzard_GuildBankUI shows the frame before it
-- tells any addon the visit happened, so the pass that opens the bags beside it already sees the vault up --
-- whatever order the two announcements arrive in, and whichever of them comes first. The flag only ever
-- rises here: an open the client announced before its window was on screen is answered by the flag the edge
-- set, and the close is the events' own word (both of them watched below).
function ns.SyncGuildDim()
  if guildOpen then return end
  local f = _G.GuildBankFrame
  if not (f and f.IsShown and f:IsShown()) then return end
  ns.SetGuildDim(true)
end

-- Flip the guild dim with the guild bank window and re-dim the open bags at each edge, the same shape as
-- the auction and merchant paths.
--
-- Two words for one visit, and both are watched. The interaction manager names the frame, and it is what the
-- modern UI moved to: Blizzard_GuildBankUI registers Enum.PlayerInteractionType.GuildBanker with it, and the
-- mail registers MailInfo. Forever is a mainline-family client on the 12.1 engine (1.60 interface) with that
-- same manager, but it announces its guild bank on GUILDBANKFRAME_OPENED -- the signal Core's own auto open
-- answers there. A flag only acts when it really moves, so one visit announced twice costs one pass, and a
-- client that sends only one of the two still gets its dim.
--
-- The two windows do not take the same pair. The guild vault greys on the way in (its rule is live from the
-- moment it is up) and can only clear on the way out. The mail greys nothing on the way in: MailBlocked needs
-- the Send tab, and the frame always shows itself on the Inbox tab (MailFrame_Show calls MailFrameTab_OnClick
-- with tab 1, which clears the send flag), so a pass at that moment would repaint every cell for an answer
-- that cannot have changed. Its close is a reason going away, which is the cheap edge -- and it lands here
-- before Core's handler closes the bags, so without it the old full pass repainted a window that was about to
-- disappear.
local function guildEdge(open)
  ns.SetGuildDim(open)
end

local function mailEdge(open)
  if open == mailOpen then return end
  mailOpen = open
  -- The close is the edge (see above). The show is none: the window opens on the Inbox, where nothing can be
  -- refused, and MailFrame_Show forces that tab itself before any paint of ours can run.
  if not open and ns.RefreshBagDim then ns.RefreshBagDim("mailClosed") end
end

do
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
  ev:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
  -- The Forever client's own guild bank announcement. Registered on every client: an event a client never
  -- sends costs nothing, and the flags above make a second word for one visit free.
  pcall(ev.RegisterEvent, ev, "GUILDBANKFRAME_OPENED")
  pcall(ev.RegisterEvent, ev, "GUILDBANKFRAME_CLOSED")
  local GUILD = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker
  local MAIL = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.MailInfo
  ev:SetScript("OnEvent", function(_, event, kind)
    if event == "GUILDBANKFRAME_OPENED" then guildEdge(true); return end
    if event == "GUILDBANKFRAME_CLOSED" then guildEdge(false); return end
    local show = (event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
    if kind == GUILD then
      guildEdge(show)
    elseif kind == MAIL then
      mailEdge(show)
    end
  end)
end

-- Mail takes two signals, not one: the mail window has to be up and the Send tab, not the inbox, has to
-- be the one showing. The interaction manager gives the first; SetSendMailShowing gives the second. The rule
-- for what cannot be sent is its own too — a bound item cannot go in the post, except one bound to the
-- account, which can still reach your own alts, so that one stays lit.
--
-- Hooked rather than read live, because the value is what decides and the frame keeps no reader for it. The
-- hook fires more often than the tab changes: MailFrame_Show clears it on every open (it forces tab 1) and
-- MailMixin:OnHide clears it on every close. A value that did not move is not an edge, and the pass it used
-- to buy was the full one over every cell -- two of those per visit, for a picture that had not changed.
local mailSend = false
do
  if type(SetSendMailShowing) == "function" then
    hooksecurefunc("SetSendMailShowing", function(state)
      local now = state and true or false
      if now == mailSend then return end
      mailSend = now
      if not ns.RefreshBagDim then return end
      -- The Send tab takes the reason in (a full pass), the Inbox takes it away: only the cells it greyed
      -- were greyed, so only those are asked again.
      if now then ns.RefreshBagDim() else ns.RefreshBagDim("mailClosed") end
    end)
  end
end

-- Everything the blocked chain answers from, in one cheap line. Every entry is a read -- no cell is asked
-- and nothing is drawn -- and every entry is a rule that can actually grey a cell, never a flag that merely
-- rides with one: the post's window greys nothing until the Send tab is up (MailBlocked asks both), so the
-- window arriving on its own is not a change any cell can see, and taking the raw flags here is what let an
-- edge paint a picture it had not changed. Two passes that leave this line the same leave every cell's
-- answer the same too, which is what lets an edge with nothing new to say keep its hands off the pool (see
-- the gate in ns.RefreshBagDim).
local function dimSig(ctx)
  local V = ns.Vendor
  local B = ns.Bank
  return table.concat({
    -- 1 the merchant: only a buying one greys (VendorBlocked follows CanBuy, not IsOpen)
    tostring(V and V.IsOpen and V:IsOpen() and V.CanBuy and V:CanBuy() and true or false),
    -- 2 the house: the frame is the truth, not the event (see auctionUp)
    tostring(auctionUp()),
    -- 3, 4, 5 the banker: its window, the tab it is on, and the bank type that refuses
    tostring(B and B.bankerOpen or false),
    tostring(B and B.mode or ""),
    tostring(B and B.depositType or ""),
    -- 6 the vault: its rule is live from the moment its window is up
    tostring(guildOpen),
    -- 7 the post: the Send tab as well as the window, since the Inbox refuses nothing
    tostring(mailOpen and mailSend),
    -- 8 the client's context as an identity, 9 as the answer one cell gives it. The depositing contexts are
    -- named 0: while one is up the windows in fields 3 to 6 are what grey the cells, and the identity itself
    -- decides nothing -- taking it would move the line on every open, since the stamp is taken before the
    -- client raises the context.
    tostring(ns.CtxStill and ns.CtxStill() and 0 or (ns.CtxKey and ns.CtxKey() or 0)),
    tostring(ctx or 0),
  }, "#")
end
ns.DimSig = dimSig

function ns.MailBlocked(b)
  if not (mailOpen and mailSend) then return false end
  if not (b and b.wpeBagID and b.GetID) then return false end
  local info = C_Container.GetContainerItemInfo(b.wpeBagID, b:GetID())
  if not info or not info.isBound then return false end
  -- Bound, so the post refuses it unless the account bank would take it: an account-bound piece can be
  -- mailed to your own characters, so it is the one bound item that stays available.
  if ItemLocation and C_Bank and C_Bank.IsItemAllowedInBankType and Enum and Enum.BankType then
    local loc = ItemLocation:CreateFromBagAndSlot(b.wpeBagID, b:GetID())
    if loc and loc:IsValid() then
      local ok, allowed = pcall(C_Bank.IsItemAllowedInBankType, Enum.BankType.Account, loc)
      if ok and allowed then return false end
    end
  end
  return true
end

-- While a merchant that buys is open, an item with no sale value reads as unavailable, the same
-- grey the search gives a miss: a quest item or anything else the merchant will not take can never
-- turn into coin, so dimming it points the eye straight at what can. The gate follows CanBuy, not
-- IsOpen: a repair-only stall opens a merchant that takes nothing, and dimming the whole window
-- there would say nothing. hasNoValue is the game's own no-sale flag, off the container info, so
-- it costs a layout no tooltip scan, in keeping with the addon's no-scan-per-slot rule. A piece
-- still inside its refund window is the exception: it can be handed back for its purchase price
-- (often paid in a currency, so hasNoValue is true), and only the merchant slot can tell. Soulbound
-- stays lit: a bound piece sells like any other.
function ns.VendorBlocked(b)
  local V = ns.Vendor
  if not (V and V.CanBuy and V:CanBuy()) then return false end
  if not (b and b.wpeBagID and b.GetID) then return false end
  local info = C_Container.GetContainerItemInfo(b.wpeBagID, b:GetID())
  if not info then return false end
  if not info.hasNoValue then return false end
  if V.Refundable and V:Refundable(b.wpeBagID, b:GetID()) then return false end
  return true
end

-- Whether any of the addon's own interaction windows is open. The five blocked checks below each name one,
-- and a pass over four hundred cells paid all five calls per cell even with every window shut. The client's
-- own context (a socket, the scrapper, an upgrade) is not named here: it is asked per cell, since only that
-- call knows which cell it greys.
function ns.AddonBlockCtx()
  if ns.Bank and ns.Bank.depositType then return true end
  if auctionUp() or guildOpen or (mailOpen and mailSend) then return true end
  if ns.Vendor and ns.Vendor.CanBuy and ns.Vendor:CanBuy() then return true end
  return false
end

function Bags:FitHeader()
  if not (self.frame and self.search) then return end
  self:FlowHeader()
  local w = self.frame:GetWidth()
  self.search:Show()
  -- The reagent switch follows the container, not the client: this client keeps a reagent bag as well
  -- (container five), so a player with one has the same switch for it there, and a player without one is
  -- never shown a switch for a block that is not in the window.
  local showReag = not self:CatMode() and self:Slots(ns.reagentBag) > 0
  local showCur = not self.snap and self:HasCurrencies()
  if self.curBtn then self.curBtn:SetShown(showCur) end
  if self.reagentBtn then self.reagentBtn:SetShown(showReag) end
  if self.reagentBtn and self.slotText and self.charTag then
    local left = showReag and self.reagentBtn or self.charTag
    -- Both the switch and the count are placed on the pixel grid here, not left to the window's snap
    -- pass: that pass runs a frame after the open, so a raw offset showed the header settling -- the
    -- currency button and sometimes the slot count visibly stepping into place once the window was
    -- already drawn, and their one pixel rims smeared until it happened.
    if self.curBtn then
      self.curBtn:ClearAllPoints()
      ns.SnapPoint(self.curBtn, "LEFT", left, "RIGHT", 4, 0)
    end
    local slotAnchor = (showCur and self.curBtn) or left
    -- Pointed only when its anchor changed: re-pointing an unchanged font string at a fractional edge is
    -- what let the slot count step a pixel sideways on a header pass that only refreshed the number.
    if self.slotText.wpeAnchor ~= slotAnchor then
      self.slotText:ClearAllPoints()
      if showCur and self.curBtn then
        ns.SnapPoint(self.slotText, "LEFT", self.curBtn, "RIGHT", 10, 0)
      else
        ns.SnapPoint(self.slotText, "LEFT", left, "RIGHT", 10, 0)
      end
      self.slotText.wpeAnchor = slotAnchor
    end
  end
  if self.slotText and self.charTag then
    local edge = self.headEdge and self.headEdge:GetLeft()
    -- The count reads after the currency switch when it stands, so that is the edge it has to
    -- clear; without it the reagent switch (or the tag) is the anchor.
    local anchor = (showCur and self.curBtn)
      or ((self.reagentBtn and self.reagentBtn:IsShown()) and self.reagentBtn or self.charTag)
    local from = anchor:GetRight()
    local show = true
    if edge and from then
      show = (edge - from - 16) >= math.ceil(self.slotText:GetStringWidth())
    end
    self.slotText:SetShown(show)
  end
  if self.title and self.money then
    -- Written only when it really differs: the same string written again is a glyph re-layout, which on a
    -- ui scale that is not whole pixels per point can step the title a pixel (see ns.FontOnce).
    if self.title:GetText() ~= ns.TITLE then self.title:SetText(ns.TITLE) end
    local tw = math.ceil(self.title:GetStringWidth())
    local room = w - PAD * 2 - math.ceil(self.money:GetStringWidth()) - 12
    local show = tw <= 0 or room >= tw
    if not show then self.title:SetText("") end
    self.title:SetShown(show)
  end
end

function Bags:UpdateMeta()
  local used, total = self.used or 0, self.total or 0
  self.money:SetText(self:FormatMoney())
  self:UpdateBagBar()
  if self.slotText then
    local text = (ns.L["Slots %d/%d"]):format(used, total)
    -- Written only when the count really changed: a SetText on the same string still lays the glyphs out
    -- again, and that re-layout could step the caption a pixel on a pass that changed nothing visible.
    if self.slotText:GetText() ~= text then self.slotText:SetText(text) end
  end

  local frac = total > 0 and used / total or 0
  if self.showGauge then
    self.gaugeBg:Show(); self.gaugeFill:Show()
    self.gaugeFill:SetWidth(math.max(1, frac * gridWidth(self.pxSize or self.iconSize,
      self.cols, self.pxGap or self.gap)))
    self.gaugeFill:SetVertexColor(Theme:C("accent"))
  else
    self.gaugeBg:Hide(); self.gaugeFill:Hide()
  end
  -- The bags just settled (a loot, a sale, a delete), so the sell coin re-reads them: an item that
  -- became sellable lights it gold, the last one leaving darkens it. This is the one place a plain bag
  -- change reaches, since VendorState fires only on a merchant edge.
  self:RefreshSellCoin()
  self:FitHeader()
end

-- Quality: one line per tier, the canonical word first and then the other spellings a player reaches
-- for — the colour names, the trading slang, and the British spelling of artifact.
local QUALITY_WORDS = {
  poor = 0, junk = 0, trash = 0, rubbish = 0, grey = 0, gray = 0,
  common = 1, white = 1, normal = 1,
  uncommon = 2, green = 2,
  rare = 3, blue = 3,
  epic = 4, purple = 4, violet = 4,
  legendary = 5, orange = 5,
  artifact = 6, artefact = 6,
  heirloom = 7, loom = 7, looms = 7,
}
-- Equipment slot: one line per position, the canonical word first and then the words the game's own
-- item names use for that position plus the plain English a player types instead ("shoes" for feet,
-- "band" for a finger). A weapon hand keeps both the short forms and the spelled-out ones.
local SLOT_WORDS = {
  head = {INVTYPE_HEAD=1}, helm = {INVTYPE_HEAD=1}, helmet = {INVTYPE_HEAD=1},
  hood = {INVTYPE_HEAD=1}, hat = {INVTYPE_HEAD=1}, crown = {INVTYPE_HEAD=1},
  neck = {INVTYPE_NECK=1}, amulet = {INVTYPE_NECK=1}, necklace = {INVTYPE_NECK=1},
  collar = {INVTYPE_NECK=1},
  shoulder = {INVTYPE_SHOULDER=1}, shoulders = {INVTYPE_SHOULDER=1},
  pauldron = {INVTYPE_SHOULDER=1}, pauldrons = {INVTYPE_SHOULDER=1},
  back = {INVTYPE_CLOAK=1}, cloak = {INVTYPE_CLOAK=1}, cape = {INVTYPE_CLOAK=1},
  chest = {INVTYPE_CHEST=1, INVTYPE_ROBE=1}, robe = {INVTYPE_CHEST=1, INVTYPE_ROBE=1},
  torso = {INVTYPE_CHEST=1},
  wrist = {INVTYPE_WRIST=1}, bracer = {INVTYPE_WRIST=1}, bracers = {INVTYPE_WRIST=1},
  bracelet = {INVTYPE_WRIST=1}, bracelets = {INVTYPE_WRIST=1},
  hands = {INVTYPE_HAND=1}, glove = {INVTYPE_HAND=1}, gloves = {INVTYPE_HAND=1},
  gauntlet = {INVTYPE_HAND=1}, gauntlets = {INVTYPE_HAND=1}, mitts = {INVTYPE_HAND=1},
  waist = {INVTYPE_WAIST=1}, belt = {INVTYPE_WAIST=1}, belts = {INVTYPE_WAIST=1},
  girdle = {INVTYPE_WAIST=1}, sash = {INVTYPE_WAIST=1},
  legs = {INVTYPE_LEGS=1}, pants = {INVTYPE_LEGS=1}, leggings = {INVTYPE_LEGS=1},
  trousers = {INVTYPE_LEGS=1}, greaves = {INVTYPE_LEGS=1},
  feet = {INVTYPE_FEET=1}, boot = {INVTYPE_FEET=1}, boots = {INVTYPE_FEET=1},
  shoes = {INVTYPE_FEET=1}, sabatons = {INVTYPE_FEET=1},
  finger = {INVTYPE_FINGER=1}, ring = {INVTYPE_FINGER=1}, rings = {INVTYPE_FINGER=1},
  band = {INVTYPE_FINGER=1}, signet = {INVTYPE_FINGER=1},
  trinket = {INVTYPE_TRINKET=1}, trinkets = {INVTYPE_TRINKET=1},
  trink = {INVTYPE_TRINKET=1}, charm = {INVTYPE_TRINKET=1}, talisman = {INVTYPE_TRINKET=1},
  shield = {INVTYPE_SHIELD=1}, shields = {INVTYPE_SHIELD=1}, buckler = {INVTYPE_SHIELD=1},
  tabard = {INVTYPE_TABARD=1}, tabards = {INVTYPE_TABARD=1},
  shirt = {INVTYPE_BODY=1}, shirts = {INVTYPE_BODY=1},
  body = {INVTYPE_BODY=1},
  relic = {INVTYPE_RELIC=1}, relics = {INVTYPE_RELIC=1},
  held = {INVTYPE_HOLDABLE=1}, holdable = {INVTYPE_HOLDABLE=1},
  ranged = {INVTYPE_RANGED=1, INVTYPE_RANGEDRIGHT=1, INVTYPE_THROWN=1},
  thrown = {INVTYPE_THROWN=1},
  ammo = {INVTYPE_AMMO=1}, arrow = {INVTYPE_AMMO=1}, arrows = {INVTYPE_AMMO=1},
  bullet = {INVTYPE_AMMO=1}, bullets = {INVTYPE_AMMO=1},
  quiver = {INVTYPE_QUIVER=1}, quivers = {INVTYPE_QUIVER=1},
  tool = {INVTYPE_PROFESSION_TOOL=1}, tools = {INVTYPE_PROFESSION_TOOL=1},
  toolkit = {INVTYPE_PROFESSION_TOOL=1},
  profgear = {INVTYPE_PROFESSION_GEAR=1},
  bagslot = {INVTYPE_BAG=1},
  weapon = {INVTYPE_WEAPON=1, INVTYPE_2HWEAPON=1, INVTYPE_WEAPONMAINHAND=1,
            INVTYPE_WEAPONOFFHAND=1, INVTYPE_RANGED=1, INVTYPE_RANGEDRIGHT=1},
  wep = {INVTYPE_WEAPON=1, INVTYPE_2HWEAPON=1, INVTYPE_WEAPONMAINHAND=1,
         INVTYPE_WEAPONOFFHAND=1, INVTYPE_RANGED=1, INVTYPE_RANGEDRIGHT=1},
  weapons = {INVTYPE_WEAPON=1, INVTYPE_2HWEAPON=1, INVTYPE_WEAPONMAINHAND=1,
             INVTYPE_WEAPONOFFHAND=1, INVTYPE_RANGED=1, INVTYPE_RANGEDRIGHT=1},
  mainhand = {INVTYPE_WEAPONMAINHAND=1, INVTYPE_WEAPON=1, INVTYPE_2HWEAPON=1},
  mh = {INVTYPE_WEAPONMAINHAND=1, INVTYPE_WEAPON=1, INVTYPE_2HWEAPON=1},
  offhand = {INVTYPE_WEAPONOFFHAND=1, INVTYPE_HOLDABLE=1, INVTYPE_SHIELD=1},
  oh = {INVTYPE_WEAPONOFFHAND=1, INVTYPE_HOLDABLE=1, INVTYPE_SHIELD=1},
  ["2h"] = {INVTYPE_2HWEAPON=1, INVTYPE_RANGED=1, INVTYPE_RANGEDRIGHT=1},
  ["2hand"] = {INVTYPE_2HWEAPON=1, INVTYPE_RANGED=1, INVTYPE_RANGEDRIGHT=1},
  twohanded = {INVTYPE_2HWEAPON=1, INVTYPE_RANGED=1, INVTYPE_RANGEDRIGHT=1},
  ["two-handed"] = {INVTYPE_2HWEAPON=1, INVTYPE_RANGED=1, INVTYPE_RANGEDRIGHT=1},
  ["1h"] = {INVTYPE_WEAPON=1, INVTYPE_WEAPONMAINHAND=1, INVTYPE_WEAPONOFFHAND=1},
  ["1hand"] = {INVTYPE_WEAPON=1, INVTYPE_WEAPONMAINHAND=1, INVTYPE_WEAPONOFFHAND=1},
  onehanded = {INVTYPE_WEAPON=1, INVTYPE_WEAPONMAINHAND=1, INVTYPE_WEAPONOFFHAND=1},
  ["one-handed"] = {INVTYPE_WEAPON=1, INVTYPE_WEAPONMAINHAND=1, INVTYPE_WEAPONOFFHAND=1},
}
local IC  = Enum.ItemClass or {}
local IAS = Enum.ItemArmorSubclass or {}
local IWS = Enum.ItemWeaponSubclass or {}
local IMS = Enum.ItemMiscellaneousSubclass or {}
local function kind(cls, ...)
  if cls == nil then return nil end
  local subs
  for i = 1, select("#", ...) do
    local s = select(i, ...)
    if s ~= nil then subs = subs or {}; subs[s] = true end
  end
  return { class = cls, subs = subs }
end
local KIND_WORDS = {
  cloth    = kind(IC.Armor, IAS.Cloth),
  leather  = kind(IC.Armor, IAS.Leather),
  mail     = kind(IC.Armor, IAS.Mail),
  plate    = kind(IC.Armor, IAS.Plate),
  -- cosmetic is a flag, not a kind: see m.cosmetic (C_Item.IsCosmeticItem) and the classify branch,
  -- because Blizzard does not keep cosmetic appearances in the Cosmetic armor subclass.
  dagger   = kind(IC.Weapon, IWS.Dagger),
  daggers  = kind(IC.Weapon, IWS.Dagger),
  knife    = kind(IC.Weapon, IWS.Dagger),
  sword    = kind(IC.Weapon, IWS.Sword1H, IWS.Sword2H),
  swords   = kind(IC.Weapon, IWS.Sword1H, IWS.Sword2H),
  blade    = kind(IC.Weapon, IWS.Sword1H, IWS.Sword2H),
  axe      = kind(IC.Weapon, IWS.Axe1H, IWS.Axe2H),
  axes     = kind(IC.Weapon, IWS.Axe1H, IWS.Axe2H),
  hatchet  = kind(IC.Weapon, IWS.Axe1H, IWS.Axe2H),
  mace     = kind(IC.Weapon, IWS.Mace1H, IWS.Mace2H),
  maces    = kind(IC.Weapon, IWS.Mace1H, IWS.Mace2H),
  hammer   = kind(IC.Weapon, IWS.Mace1H, IWS.Mace2H),
  polearm  = kind(IC.Weapon, IWS.Polearm),
  polearms = kind(IC.Weapon, IWS.Polearm),
  halberd  = kind(IC.Weapon, IWS.Polearm),
  spear    = kind(IC.Weapon, IWS.Polearm),
  staff    = kind(IC.Weapon, IWS.Staff),
  staves   = kind(IC.Weapon, IWS.Staff),
  bow      = kind(IC.Weapon, IWS.Bows),
  bows     = kind(IC.Weapon, IWS.Bows),
  longbow  = kind(IC.Weapon, IWS.Bows),
  gun      = kind(IC.Weapon, IWS.Guns),
  guns     = kind(IC.Weapon, IWS.Guns),
  rifle    = kind(IC.Weapon, IWS.Guns),
  crossbow = kind(IC.Weapon, IWS.Crossbow),
  crossbows = kind(IC.Weapon, IWS.Crossbow),
  wand     = kind(IC.Weapon, IWS.Wand),
  wands    = kind(IC.Weapon, IWS.Wand),
  fist     = kind(IC.Weapon, IWS.Unarmed),
  fists    = kind(IC.Weapon, IWS.Unarmed),
  unarmed  = kind(IC.Weapon, IWS.Unarmed),
  warglaive = kind(IC.Weapon, IWS.Warglaive),
  warglaives = kind(IC.Weapon, IWS.Warglaive),
  glaive   = kind(IC.Weapon, IWS.Warglaive),
  glaives  = kind(IC.Weapon, IWS.Warglaive),
  fishing  = kind(IC.Weapon, IWS.Fishingpole),
  fishingpole = kind(IC.Weapon, IWS.Fishingpole),
  fishingrod = kind(IC.Weapon, IWS.Fishingpole),
  rod      = kind(IC.Weapon, IWS.Fishingpole),
  mount    = kind(IC.Miscellaneous, IMS.Mount),
  mounts   = kind(IC.Miscellaneous, IMS.Mount),
  gem      = kind(IC.Gem),
  gems     = kind(IC.Gem),
  jewel    = kind(IC.Gem),
  recipe   = kind(IC.Recipe),
  recipes  = kind(IC.Recipe),
  pattern  = kind(IC.Recipe),
  glyph    = kind(IC.Glyph),
  glyphs   = kind(IC.Glyph),
  bag      = kind(IC.Container),
  bags     = kind(IC.Container),
  container = kind(IC.Container),
  containers = kind(IC.Container),
  -- pet / battlepet are NOT kinds: a caged pet's bag link is a battlepet: link, so GetItemInfoInstant
  -- gives no classID and a kind row never sees it. They are flags below, read off the link in buildMeta.
  projectile = kind(IC.Projectile),
  projectiles = kind(IC.Projectile),
  -- Keys are a class of their own on the clients that keep a keyring, and read as nothing else: they would
  -- otherwise fall to the Miscellaneous class row, which is the last place a player looks for the key to a
  -- door they are standing at. A client without the class gets no entry, since kind() answers nil.
  key      = kind(IC.Key),
  keys     = kind(IC.Key),
  keyring  = kind(IC.Key),
  keyrings = kind(IC.Key),
  tradegoods = kind(IC.Tradegoods),
  tradegood = kind(IC.Tradegoods),
  misc     = kind(IC.Miscellaneous),
  miscellaneous = kind(IC.Miscellaneous),
  enhancement = kind(IC.ItemEnhancement),
  enchant  = kind(IC.ItemEnhancement),
  enchantment = kind(IC.ItemEnhancement),
  -- Consumable subclasses by number, the way Vendor.lua already keys them (1 potion, 3 flask/phial,
  -- 5 food/drink). A number can never be a wrong-name nil the way Enum.ItemConsumableSubclass.X
  -- would, and a nil sub would widen kind() to every consumable.
  potion   = kind(IC.Consumable, 1),
  potions  = kind(IC.Consumable, 1),
  elixir   = kind(IC.Consumable, 1),
  flask    = kind(IC.Consumable, 3),
  flasks   = kind(IC.Consumable, 3),
  phial    = kind(IC.Consumable, 3),
  food     = kind(IC.Consumable, 5),
  foods    = kind(IC.Consumable, 5),
  drink    = kind(IC.Consumable, 5),
  feast    = kind(IC.Consumable, 5),
}
-- Expansion: one line per expansion, the codes first and then the names a player is as likely to type
-- for it — the continent and, for the current one, what it is called in full.
local EXP_WORDS = {
  classic = 0, vanilla = 0,
  tbc = 1, bc = 1, burningcrusade = 1, outland = 1,
  wotlk = 2, wrath = 2, lich = 2, lichking = 2, northrend = 2,
  cata = 3, cataclysm = 3,
  mop = 4, pandaria = 4, mists = 4, mistsofpandaria = 4,
  wod = 5, draenor = 5, warlords = 5, warlordsofdraenor = 5,
  legion = 6, brokenisles = 6,
  bfa = 7, azeroth = 7,
  sl = 8, shadowlands = 8,
  df = 9, dragonflight = 9, dragonisles = 9,
  tww = 10, warwithin = 10, khazalgar = 10,
  midnight = 11,
}
-- The boolean flags classify answers to, by every spelling the parser takes: the line maps a word to
-- the filter field it sets. Adding a word here is enough — the parser, the picker's vocabulary and the
-- help sheet all read this table, so a new synonym shows up in all three at once.
local FLAG_WORDS = {
  warbound = "warbound", wb = "warbound", warband = "warbound",
  soulbound = "soulbound", sb = "soulbound", bound = "soulbound", bop = "soulbound",
  boe = "boe", unbound = "boe",
  boa = "boa", accountbound = "boa",
  token = "token", tokens = "token", tier = "token", tiertoken = "token",
  locked = "locked", blocked = "locked", lock = "locked",
  reagent = "reagent", reagents = "reagent", mats = "reagent", material = "reagent",
  materials = "reagent",
  keystone = "keystone", keystones = "keystone", key = "keystone", mythic = "keystone",
  battlepet = "battlepet", battlepets = "battlepet", pet = "battlepet", pets = "battlepet",
  companion = "battlepet", companions = "battlepet",
  quest = "quest", quests = "quest",
  consumable = "consumable", consumables = "consumable",
  gear = "gear", equip = "gear", equipment = "gear", equipped = "gear",
  armor = "gear", armour = "gear",
  toy = "toy", toys = "toy",
  cosmetic = "cosmetic", cosmetics = "cosmetic", tmog = "cosmetic", transmog = "cosmetic",
  housing = "housing", decor = "housing", decoration = "housing", decorations = "housing",
  furniture = "housing", furnishings = "housing",
}
-- Item stats, the way the vendor sell-rules read a slot: an English spelling maps to the substring the
-- game's own GetItemStats keys the stat by (ITEM_MOD_CRIT_RATING, STAT_STRENGTH, CR_LIFESTEAL, …). The
-- key is locale-independent, so a match is the same whatever the game client's language; the English
-- words here are always typeable, and each locale adds its own spellings in its word map. "critical" and
-- "strike" both point at crit so the two-word "critical strike" ANDs back to one stat.
local STAT_WORDS = {
  strength = "STRENGTH", str = "STRENGTH",
  agility = "AGILITY", agi = "AGILITY",
  intellect = "INTELLECT", int = "INTELLECT",
  stamina = "STAMINA", stam = "STAMINA",
  crit = "CRIT_RATING", crits = "CRIT_RATING", critical = "CRIT_RATING",
  strike = "CRIT_RATING", criticalstrike = "CRIT_RATING", critstrike = "CRIT_RATING",
  haste = "HASTE_RATING",
  mastery = "MASTERY_RATING",
  versatility = "VERSATILITY", vers = "VERSATILITY", versa = "VERSATILITY",
  leech = "CR_LIFESTEAL", lifesteal = "CR_LIFESTEAL",
  avoidance = "CR_AVOIDANCE", avoid = "CR_AVOIDANCE",
  speed = "CR_SPEED",
}
-- The official English stat name a chip reads, by canonical token. The chip label follows the ADDON
-- language, never the game client: a locale that spells the stat (ns.L["stat crit"]) wins, and English
-- falls back to these. No _G read -- an English client must not force English labels on a Russian addon.
local STAT_DISPLAY_EN = {
  strength = "Strength", agility = "Agility", intellect = "Intellect", stamina = "Stamina",
  crit = "Critical Strike", haste = "Haste", mastery = "Mastery", versatility = "Versatility",
  leech = "Leech", avoidance = "Avoidance", speed = "Speed",
}

local CUR_EXP = LE_EXPANSION_LEVEL_CURRENT
                 or (GetExpansionLevel and GetExpansionLevel()) or 0
-- A localized spelling of the ilvl prefix ("gs", "илвл", "装等") plus its tail reads as the
-- canonical token, so gs>400 parses and its chip reads through the same localized labels as
-- ilvl>400. A bare prefix with no numeric tail is not a filter and passes through untouched.
local function ilvlToken(token)
  if token:match("^ilvl") then return token end
  local folded = ns.SearchFold(token)
  for _, p in ipairs(ns.IlvlPrefixes()) do
    if folded:sub(1, #p) == p then
      local tail = folded:sub(#p + 1)
      if tail:match("^[%d><]") then return "ilvl" .. tail end
    end
  end
  return token
end
do
  for i = 0, CUR_EXP do
    local n = _G["EXPANSION_NAME" .. i]
    if type(n) == "string" and n ~= "" and not n:find("%s") then
      local k = ns.SearchFold(n)
      if EXP_WORDS[k] == nil then EXP_WORDS[k] = i end
    end
  end
end
local function classify(f, token)
  token = ilvlToken(token)
  local bare = token:match("^[!%-](.+)$")
  local lo, hi = token:match("^ilvl(%d+)%-(%d+)$")
  local gt = token:match("^ilvl>=?(%d+)$")
  local lt = token:match("^ilvl<=?(%d+)$")
  local num = token:match("^ilvl(%d+)$") or token:match("^(%d+)$")
  if bare then
    f.nots = f.nots or {}
    f.nots[#f.nots + 1] = ns.ParseSearch(bare)
  elseif lo then
    f.ilvlMin, f.ilvlMax = tonumber(lo), tonumber(hi)
  elseif gt then
    f.ilvlMin = tonumber(gt) + (token:find(">=", 1, true) and 0 or 1)
  elseif lt then
    f.ilvlMax = tonumber(lt) - (token:find("<=", 1, true) and 0 or 1)
  elseif ns.SearchFold(token):match("^id:?(%d+)$") then
    -- Match one exact itemID. A bare number is already ilvl, so the id is prefixed; several ids in
    -- one string OR together like kinds do, so a rule can name a small set (a Hearthstone category).
    -- The colon is taken as well as the bare form: "id:6948" is how the token gets written by hand, and
    -- nothing else it could mean, so reading it is the rule the player wrote rather than a text search
    -- that silently matches nothing. Folded first, like the item-level prefixes: every language's
    -- interface labels the field "ID" ("Gegenstands-ID", "物品 ID"), so the spelling a player copies out
    -- of the help sheet has to answer whether it is typed in the case the panel shows or in the lower
    -- case the legend prints.
    f.ids = f.ids or {}
    f.ids[tonumber(ns.SearchFold(token):match("^id:?(%d+)$"))] = true
  elseif num then
    f.ilvl = tonumber(num)
  elseif QUALITY_WORDS[token] then
    f.quality = QUALITY_WORDS[token]
  elseif SLOT_WORDS[token] then
    f.slots = f.slots or {}
    for k in pairs(SLOT_WORDS[token]) do f.slots[k] = true end
  elseif STAT_WORDS[token] then
    f.stats = f.stats or {}
    f.stats[STAT_WORDS[token]] = true
  elseif KIND_WORDS[token] then
    f.kinds = f.kinds or {}
    f.kinds[#f.kinds + 1] = KIND_WORDS[token]
  elseif EXP_WORDS[token] then
    f.exps = f.exps or {}
    f.exps[EXP_WORDS[token]] = true
  elseif token == "current" then
    f.exps = f.exps or {}
    f.exps[CUR_EXP] = true
  elseif token == "legacy" or token == "old" then
    f.expMax = CUR_EXP - 1
  elseif FLAG_WORDS[token] then
    -- Every boolean flag, from the one table above: a new spelling is a line there and nothing here.
    f[FLAG_WORDS[token]] = true
  else
    return false
  end
  return true
end

-- The search grammar: a rule is an expression over word-runs joined by operators -- | ANY, & ALL (a space
-- between runs means the same), ! NOT, ( ) group for nesting. A word-run is a maximal stretch of plain words;
-- its words merge into one filter, so same-axis words union (weapon shield = weapon OR shield slot) and
-- cross-axis words AND (cloth rare = cloth AND rare). Operators only ever sit BETWEEN runs and groups, so a
-- rule with no operators parses to the same flat filter as a plain word search. The tree MatchSearch reads: a
-- leaf (flat fields + its own nots), an { ors= } node, an { ands= } node, and a not-leaf ({ text={}, nots={ } }).
local SEARCH_OPS = { ["|"] = true, ["&"] = true, ["!"] = true, ["("] = true, [")"] = true }
local function tokenizeSearch(q)
  local toks, i, n = {}, 1, #q
  while i <= n do
    local c = q:sub(i, i)
    if c:match("%s") then
      i = i + 1
    elseif SEARCH_OPS[c] then
      toks[#toks + 1] = { op = c }
      i = i + 1
    else
      -- A word runs until whitespace or an operator character. "-" and the ilvl comparators (< > = -)
      -- are ordinary word characters, so ilvl180-200 and -junk stay single tokens.
      local j = i
      while j <= n do
        local cj = q:sub(j, j)
        if cj:match("%s") or SEARCH_OPS[cj] then break end
        j = j + 1
      end
      toks[#toks + 1] = { word = q:sub(i, j - 1) }
      i = j
    end
  end
  return toks
end

-- One word-run's words merged into a single flat filter, the same per-token classify loop the parser
-- used before operators were split out. A word classify does not know, and that no alias resolves,
-- becomes a name-text term. "-word" negation is still handled inside classify (the "!" prefix is now a
-- separate operator token and never reaches here, but "-" is an ordinary word character and does).
local function parseLeaf(words)
  local f = { text = {} }
  if #words == 0 then f.empty = true; return f end
  for _, token in ipairs(words) do
    if not classify(f, token) then
      local alias = ns.SearchAlias(ns.SearchFold(token))
      if not (alias and classify(f, alias)) then
        f.text[#f.text + 1] = token
      end
    end
  end
  return f
end

-- Recursive descent over the token list. Mutually recursive, so forward-declared. Precedence low to
-- high: OR, then AND, then NOT/group/word-run. Each returns (node, nextPos); a nil node means the
-- position held nothing usable (an empty group, a stray operator), which the callers drop.
local parseOr, parseAnd, parseFactor, parseNotOperand
function parseOr(toks, pos)
  local sides, node = {}, nil
  node, pos = parseAnd(toks, pos)
  if node then sides[1] = node end
  while toks[pos] and toks[pos].op == "|" do
    pos = pos + 1
    node, pos = parseAnd(toks, pos)
    if node then sides[#sides + 1] = node end
  end
  if #sides == 0 then return nil, pos end
  if #sides == 1 then return sides[1], pos end
  return { ors = sides }, pos
end
function parseAnd(toks, pos)
  local parts, node = {}, nil
  node, pos = parseFactor(toks, pos)
  if node then parts[1] = node end
  -- Adjacent factors AND together, whether separated by a space (no operator) or by an explicit "&".
  -- Stops at "|" (handed back to parseOr) and ")" (handed back to the enclosing group).
  while toks[pos] and toks[pos].op ~= "|" and toks[pos].op ~= ")" do
    if toks[pos].op == "&" then pos = pos + 1 end
    if not toks[pos] or toks[pos].op == "|" or toks[pos].op == ")" then break end
    node, pos = parseFactor(toks, pos)
    if node then parts[#parts + 1] = node else pos = pos + 1 end
  end
  if #parts == 0 then return nil, pos end
  if #parts == 1 then return parts[1], pos end
  return { ands = parts }, pos
end
function parseFactor(toks, pos)
  local tk = toks[pos]
  if not tk then return nil, pos end
  if tk.op == "!" then
    pos = pos + 1
    local sub
    sub, pos = parseNotOperand(toks, pos)
    if not sub then return nil, pos end
    return { text = {}, nots = { sub } }, pos
  elseif tk.op == "(" then
    pos = pos + 1
    local node
    node, pos = parseOr(toks, pos)
    if toks[pos] and toks[pos].op == ")" then pos = pos + 1 end
    return node, pos
  elseif tk.op then
    return nil, pos + 1
  end
  -- A word-run: consecutive word tokens merged into one filter.
  local words = {}
  while toks[pos] and toks[pos].word do
    words[#words + 1] = toks[pos].word
    pos = pos + 1
  end
  return parseLeaf(words), pos
end
-- NOT binds to a SINGLE word or a group, never a whole run, so "!junk ilvl>180" is NOT(junk) AND
-- ilvl>180 — the per-token negation the old attached "!junk" gave — rather than NOT(junk AND ilvl>180).
function parseNotOperand(toks, pos)
  local tk = toks[pos]
  if not tk then return nil, pos end
  if tk.op == "(" then
    pos = pos + 1
    local node
    node, pos = parseOr(toks, pos)
    if toks[pos] and toks[pos].op == ")" then pos = pos + 1 end
    return node, pos
  elseif tk.op == "!" then
    pos = pos + 1
    local sub
    sub, pos = parseNotOperand(toks, pos)
    if not sub then return nil, pos end
    return { text = {}, nots = { sub } }, pos
  elseif tk.word then
    return parseLeaf({ tk.word }), pos + 1
  end
  return nil, pos + 1
end

function ns.ParseSearch(q)
  q = (q or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if q == "" then return { text = {}, empty = true } end
  local node = parseOr(tokenizeSearch(q), 1)
  return node or { text = {}, empty = true }
end
-- The fields classify() can fill, in the order it checks them, each with the axis the editor names it by.
-- Reading the axis off a scratch filter rather than re-walking the string keeps the two honest: this
-- shares one classify() with the parser, so a token the parser learns to understand answers here too,
-- with no second place to edit. The booleans at the end are the flags the filter carries as facts.
local EXPLAIN_ROWS = {
  { "ids", "item" }, { "quality", "quality" },
  { "ilvl", "level" }, { "ilvlMin", "level" }, { "ilvlMax", "level" },
  { "slots", "slot" }, { "kinds", "kind" }, { "exps", "expansion" }, { "expMax", "expansion" },
  { "stats", "stat" },
  { "reagent", "kind" }, { "keystone", "kind" }, { "battlepet", "kind" }, { "quest", "kind" },
  { "consumable", "kind" }, { "gear", "kind" }, { "toy", "kind" }, { "housing", "kind" },
  { "cosmetic", "kind" }, { "token", "kind" },
  { "warbound", "flag" }, { "soulbound", "flag" }, { "boe", "flag" }, { "boa", "flag" },
  { "locked", "flag" },
}

-- Every flag spelling for the word lists, read off FLAG_WORDS plus the two words that are not plain
-- booleans (current fills the current expansion, legacy everything below it), so a synonym is written
-- down once. Each is handed to classify before it is kept, so a word the parser refuses is never offered.
local FLAG_SPELLINGS = { "current", "legacy", "old" }
for word in pairs(FLAG_WORDS) do FLAG_SPELLINGS[#FLAG_SPELLINGS + 1] = word end

-- The whole vocabulary the parser takes, each word with the axis it is read on, gathered from the tables
-- classify reads instead of being listed a second time. A language's own words are in there too, resolved
-- to the English token they stand for, so a Russian player is offered "латы" and "шлем" as readily as
-- "plate" and "helm". Built once, on the first keystroke that needs it.
local TOKEN_LIST, TOKEN_LOCALE
local function tokenWords()
  -- Keyed by language: the words a locale adds are part of the list, and the editor can switch language
  -- without a reload.
  local code = ns.LocalePick and ns.LocalePick() or nil
  if TOKEN_LIST and TOKEN_LOCALE == code then return TOKEN_LIST end
  local seen, out = {}, {}
  local function keep(word, token)
    if seen[word] then return end
    local probe = {}
    if classify(probe, token or word) then
      local axis = "flag"
      for _, row in ipairs(EXPLAIN_ROWS) do
        if probe[row[1]] ~= nil then axis = row[2]; break end
      end
      seen[word] = true
      out[#out + 1] = { word = word, axis = axis }
    end
  end
  for _, t in ipairs({ QUALITY_WORDS, SLOT_WORDS, KIND_WORDS, EXP_WORDS }) do
    for word in pairs(t) do keep(word) end
  end
  for _, word in ipairs(FLAG_SPELLINGS) do keep(word) end
  if ns.SearchWords then
    for _, pair in ipairs(ns.SearchWords()) do keep(pair[1], pair[2]) end
  end
  TOKEN_LOCALE, TOKEN_LIST = code, out
  return out
end

-- The curated vocabulary the picker offers, as an ordered list of { token, axis }: ONE canonical token per
-- concept, unlike the parser tables that carry every synonym (boots/feet, helmet/head). The parser still takes
-- them all; this list is only what is shown. The axes follow what a person thinks -- a mount, a pet and a toy
-- sit together under "Collectible" though the parser files them as a class and two flags. A token here must be
-- one classify() understands (guarded at build time), so a typo drops the row rather than offering a word the
-- field cannot parse.
local PICK_TOKENS = {
  -- Armor material
  { "cloth", "armor" }, { "leather", "armor" }, { "mail", "armor" }, { "plate", "armor" },
  -- Weapon type, ordered one-handed melee, then two-handed, then ranged, with the fishing pole last and
  -- the umbrella word after it: "weapon" is every weapon hand at once (the parser's weapon slot set —
  -- one-handed, two-handed, main hand, off-hand and ranged), so it is read as the catch-all it is only
  -- once the specific types are out of the way, and a shield is a slot of its own below rather than one
  -- of its slots.
  { "dagger", "weapon" }, { "sword", "weapon" }, { "axe", "weapon" }, { "mace", "weapon" },
  { "fist", "weapon" }, { "warglaive", "weapon" },
  { "polearm", "weapon" }, { "staff", "weapon" },
  { "bow", "weapon" }, { "crossbow", "weapon" }, { "gun", "weapon" }, { "wand", "weapon" },
  { "fishing", "weapon" },
  { "weapon", "weapon" },
  -- Consumable, plus item enhancements (oils, stones and the like), which are consumed onto gear.
  { "potion", "consumable" }, { "flask", "consumable" }, { "food", "consumable" },
  { "consumable", "consumable" }, { "enhancement", "consumable" },
  -- Collectible: things the player collects rather than uses or wears, together whatever the parser files
  -- them as (mount is a class, toy/battlepet are flags, housing is its own class; cosmetic is a flag read
  -- off the item, and the one word that covers the whole transmog set rather than a single slot).
  { "mount", "collectible" }, { "battlepet", "collectible" }, { "toy", "collectible" },
  { "housing", "collectible" }, { "cosmetic", "collectible" },
  -- Crafting: everything that feeds a profession. Ordered so the two broad catch-alls sit at the end —
  -- trade goods next-to-last, the reagent flag last — with the specific classes (gem, the tools, recipes)
  -- ahead of them, since a specific word is the more useful pick and the broad one is the fallback.
  { "gem", "crafting" }, { "tool", "crafting" }, { "profgear", "crafting" },
  { "recipe", "crafting" }, { "tradegoods", "crafting" }, { "reagent", "crafting" },
  -- Item class: the remaining item classes that are neither gear, collectible nor crafting. Alphabetical,
  -- with projectile pushed to the end (a dead class on the modern client, kept only for old ammo).
  { "bag", "class" }, { "glyph", "class" }, { "keystone", "class" }, { "misc", "class" },
  { "quest", "class" }, { "projectile", "class" }, { "key", "class" },
  -- Equipment slot: every worn position, plus the two words that name a SET rather than a position. "gear"
  -- opens the band because it is the whole equipped set in one word (the parser's equippable flag: a piece
  -- answers to it from any slot); "1h"/"2h" and "offhand" cover the weapon hands, where "offhand" already
  -- takes the hold and the shield, so the narrower "held" is left to the parser — the client spells that
  -- slot as a phrase, and a phrase cannot be a token. The parser also takes helm/boots/ring/… as synonyms.
  { "gear", "slot" },
  { "head", "slot" }, { "neck", "slot" }, { "shoulder", "slot" }, { "back", "slot" },
  { "chest", "slot" }, { "wrist", "slot" }, { "hands", "slot" }, { "waist", "slot" },
  { "legs", "slot" }, { "feet", "slot" }, { "finger", "slot" }, { "trinket", "slot" },
  { "shield", "slot" }, { "ranged", "slot" }, { "tabard", "slot" }, { "shirt", "slot" },
  { "relic", "slot" }, { "mainhand", "slot" }, { "offhand", "slot" }, { "2h", "slot" }, { "1h", "slot" },
  -- Ammo and the bag that carries it: neither word is a weapon or a container, and on the clients that
  -- still hold them they are the whole reason a hunter opens the bag at all.
  { "ammo", "slot" }, { "quiver", "slot" },
  -- Quality (one word per tier; the parser also takes the colour names grey/white/green/…)
  { "poor", "quality" }, { "common", "quality" }, { "uncommon", "quality" }, { "rare", "quality" },
  { "epic", "quality" }, { "legendary", "quality" }, { "artifact", "quality" }, { "heirloom", "quality" },
  -- Stat: the stats a piece of gear carries, read off the game's own GetItemStats. Primary four first,
  -- then the secondaries, then the tertiaries, the order a character sheet reads them in.
  { "strength", "stat" }, { "agility", "stat" }, { "intellect", "stat" }, { "stamina", "stat" },
  { "crit", "stat" }, { "haste", "stat" }, { "mastery", "stat" }, { "versatility", "stat" },
  { "leech", "stat" }, { "avoidance", "stat" }, { "speed", "stat" },
  -- Expansion (one word per expansion; the parser also takes tbc/bc, wotlk/wrath, …)
  { "classic", "expansion" }, { "tbc", "expansion" }, { "wotlk", "expansion" }, { "cata", "expansion" },
  { "mop", "expansion" }, { "wod", "expansion" }, { "legion", "expansion" }, { "bfa", "expansion" },
  { "sl", "expansion" }, { "df", "expansion" }, { "tww", "expansion" }, { "midnight", "expansion" },
  -- Binding: how a piece is bound to the player or account.
  { "boe", "binding" }, { "boa", "binding" }, { "soulbound", "binding" }, { "warbound", "binding" },
  -- Property: the remaining state flags — item age, and the two housekeeping ones (a tier token, a piece
  -- the player locked from selling).
  { "current", "property" }, { "legacy", "property" }, { "token", "property" }, { "locked", "property" },
}

-- Forever carries one expansion and no account bindings. An expansion chip there can only ever empty a
-- section, and a BoA or warbound chip names a binding the client does not put on anything, so the picker
-- stops offering them: a menu of conditions that cannot match reads as a broken filter, not as a filter
-- with nothing in it. Only the offered list shrinks -- the parser still takes every word, so a rule
-- already carrying one keeps reading and classifying exactly as it did.
if ns.IsForever then
  local DEAD = { tbc = true, wotlk = true, cata = true, mop = true, wod = true, legion = true,
                 bfa = true, sl = true, df = true, tww = true, midnight = true,
                 boa = true, warbound = true, legacy = true, token = true, glyph = true,
                 cosmetic = true }
  local keep = {}
  for _, row in ipairs(PICK_TOKENS) do
    if not DEAD[row[1]] then keep[#keep + 1] = row end
  end
  for i = #PICK_TOKENS, 1, -1 do PICK_TOKENS[i] = nil end
  for i = 1, #keep do PICK_TOKENS[i] = keep[i] end
end

-- A few tokens read as a set abbreviation rather than a word, so they are shown exactly, not run through
-- the localized/UpperFirst display path (which would give "Boe"/"Boa"). The field still inserts the
-- lowercase token; this is only how the row is spelled in the picker.
local PICK_DISPLAY = { boe = "BoE", boa = "BoA" }

-- The one token each expansion level carries in the list above, so a caller holding a level the client gave
-- it — the vendor page ticks levels, not tokens — reaches the same name the picker draws here. Built from
-- the list, so a new expansion is a row there and nothing here; a level no token names, a client one
-- expansion ahead of the addon, answers nil.
local EXP_TOKEN
function ns.ExpansionToken(i)
  if not EXP_TOKEN then
    EXP_TOKEN = {}
    for _, e in ipairs(PICK_TOKENS) do
      local lvl = (e[2] == "expansion") and EXP_WORDS[e[1]] or nil
      if lvl and EXP_TOKEN[lvl] == nil then EXP_TOKEN[lvl] = e[1] end
    end
  end
  return EXP_TOKEN[tonumber(i) or -1]
end

-- An expansion's name in the ADDON's language, which is not the same thing as the client's: the locale
-- file's own title where it carries one (the Chinese and Korean files write Blizzard's translated titles
-- down), and only then the game's own global (EXPANSION_NAME0..N, in the client's language, so English on
-- an English client whatever the addon reads). Reading the global first lands English titles in a Chinese
-- or Korean vendor page. nil when neither answers, so a caller can fall back to a bare number.
function ns.ExpansionName(i)
  i = tonumber(i)
  if not i then return nil end
  local token = ns.ExpansionToken(i)
  if token then
    local key = "expansion " .. token
    local own = ns.L[key]
    if own ~= key then return own end
  end
  local n = _G["EXPANSION_NAME" .. i]
  if type(n) == "string" and n ~= "" then return n end
  return nil
end

-- The token picker's rows: each curated entry with the word to SHOW (the player's own language when the
-- locale spells that token, else the English token) and the word to INSERT (always the English token).
-- So a Russian player browses "латы" but the field is written "plate" — the stored rule stays canonical
-- English, portable between players and matching the codes and docs, while the menu reads in their
-- language. Cached by language, since the display half changes when the interface language does.
local PICK_LIST, PICK_LOCALE, PICK_WORDS
function ns.SearchTokenList()
  local code = ns.LocalePick and ns.LocalePick() or nil
  if PICK_LIST and PICK_LOCALE == code then return PICK_LIST end
  local disp = {}
  if ns.SearchWords then
    for _, pair in ipairs(ns.SearchWords()) do
      -- pair = { localized word, english token }: the language's own name for a token where it names one,
      -- else the first localized spelling the word map hands back. That map has no order, so a synonym added
      -- beside a name could otherwise become the label the picker and the help sheet draw the thing under.
      if not disp[pair[2]] or (ns.SearchPrimary and ns.SearchPrimary(pair[1])) then
        disp[pair[2]] = pair[1]
      end
    end
  end
  local out = {}
  for _, e in ipairs(PICK_TOKENS) do
    local token, axis = e[1], e[2]
    local probe = {}
    -- Guard: a token the parser cannot read (an expansion word gone, a client without a class) is
    -- dropped rather than offered, so the picker never lists a word the field would not understand.
    if classify(probe, token) then
      local show
      if PICK_DISPLAY[token] then
        -- A set abbreviation shown verbatim (BoE/BoA), never localized or title-cased.
        show = PICK_DISPLAY[token]
      elseif axis == "expansion" and EXP_WORDS[token] then
        -- Show the expansion's full name rather than the short code the field takes — "The Burning
        -- Crusade", not "tbc" — read through the same call the vendor page's token list uses, so a title
        -- the locale carries stands in both places or in neither. The field still stores the short token;
        -- only the label is a name.
        show = ns.ExpansionName(EXP_WORDS[token])
      elseif axis == "stat" then
        -- The official stat name in the ADDON language: the locale's own string if it carries one, else
        -- the English name. Never the game client's spelling -- the chip must follow Warpee's language,
        -- not the game's, so it is spelled from a dictionary we ship and not read off _G.
        local key = "stat " .. token
        local own = ns.L[key]
        show = (own ~= key and own) or STAT_DISPLAY_EN[token]
      end
      -- Otherwise the localized word if the locale spells this token, else the English token, and either
      -- way with a capital first letter so the column reads as a list of names, not lowercase search bits.
      show = show or ns.UpperFirst(disp[token] or token)
      out[#out + 1] = { token = token, display = show, axis = axis }
    end
  end
  -- The per-token spelling map is kept beside the list for the chips: a rule word the picker has no row
  -- for still has a word in the language where the locale file spells it, and that is the label.
  PICK_LOCALE, PICK_LIST, PICK_WORDS = code, out, disp
  return out
end

-- The fill fields a word's meaning is read off, so two spellings the parser takes the same way can be
-- shown as one entry. Built out of a scratch filter rather than a table of synonym groups, so a word
-- added to the vocabulary above joins its concept with nothing to keep in step.
local MEAN_NUM = { "quality", "ilvl", "ilvlMin", "ilvlMax", "expMax" }
local MEAN_BOOL = { "reagent", "keystone", "battlepet", "quest", "consumable", "gear", "toy",
                    "housing", "cosmetic", "token", "warbound", "soulbound", "boe", "boa", "locked" }
local function meaningKey(word)
  local f = {}
  local alias = ns.SearchAlias(ns.SearchFold(word))
  if not (classify(f, word) or (alias and classify(f, alias))) then return nil end
  -- A flag stands alone whatever else its scratch filter holds: "armor" and "equip" are one word with
  -- "gear", while "current" stays apart from the expansion whose number it happens to fill.
  local flag = FLAG_WORDS[word] or (alias and FLAG_WORDS[alias])
  if flag then return "flag:" .. flag end
  if word == "current" or alias == "current" then return "flag:current" end
  if word == "legacy" or word == "old" or alias == "legacy" then return "flag:legacy" end
  local parts = {}
  for _, k in ipairs(MEAN_NUM) do
    if f[k] ~= nil then parts[#parts + 1] = k .. f[k] end
  end
  for _, k in ipairs(MEAN_BOOL) do
    if f[k] then parts[#parts + 1] = k end
  end
  for _, k in ipairs({ "slots", "exps", "ids", "stats" }) do
    local v = f[k]
    if v then
      local keys = {}
      for key in pairs(v) do keys[#keys + 1] = tostring(key) end
      table.sort(keys)
      parts[#parts + 1] = k .. table.concat(keys, ",")
    end
  end
  if f.kinds then
    local ks = {}
    for _, row in ipairs(f.kinds) do
      local subs = {}
      for s in pairs(row.subs or {}) do subs[#subs + 1] = tostring(s) end
      table.sort(subs)
      ks[#ks + 1] = tostring(row.class) .. ":" .. table.concat(subs, ",")
    end
    table.sort(ks)
    parts[#parts + 1] = "kinds" .. table.concat(ks, ";")
  end
  return table.concat(parts, "|")
end

-- The vocabulary gathered by concept for the help window: one entry per thing the search knows, holding the
-- words the language on screen spells for it. A language reads its own list and nothing else: the canonical
-- tokens and the synonyms written down in the tables above are the English dictionary, and standing them
-- beside a language's own words turned one group into two languages at once. A thing this language has no
-- word for is left out of its sheet rather than shown in English; the field still takes the English token,
-- the sheet only lists what the reader can write and get an answer from. English has no dictionary of its own
-- (those tables are English), so English keeps them. The picker's list leads, so a concept carries the axis
-- and the label the editor shows it under; whatever the parser takes that the picker has no row for follows
-- under its own axis. Cached by language, like the picker's list.
local CONCEPTS, CONCEPTS_LOCALE
function ns.SearchConcepts()
  local code = ns.LocalePick and ns.LocalePick() or nil
  if CONCEPTS and CONCEPTS_LOCALE == code then return CONCEPTS end
  -- The words this language spells, folded, and whether it spells any of its own at all.
  local own, owns = {}, false
  if ns.SearchWords then
    for _, pair in ipairs(ns.SearchWords()) do own[ns.SearchFold(pair[1])] = true; owns = true end
  end
  local function spoken(word) return (not owns) or own[ns.SearchFold(word)] == true end
  local byKey, out = {}, {}
  local function place(key, axis, head, token, word)
    local c = byKey[key]
    if not c then
      c = { axis = axis, head = head, token = token, words = {} }
      byKey[key] = c
      out[#out + 1] = c
    elseif token and not c.token then
      c.token, c.head, c.axis = token, head, axis
    end
    if word then c.words[#c.words + 1] = word end
    return c
  end
  if ns.SearchTokenList then
    for _, e in ipairs(ns.SearchTokenList()) do
      local key = meaningKey(e.token)
      -- The canonical token leads a list only where it is a word of this language: for English it always is,
      -- and for a language with a dictionary of its own it is another language's word and stays out of it.
      if key then place(key, e.axis, e.display, e.token, spoken(e.token) and e.token or nil) end
    end
  end
  for _, e in ipairs(tokenWords()) do
    -- One pass over everything the parser takes, keeping the words this language spells: the English
    -- synonyms drop out here rather than being marked in the tables above.
    if spoken(e.word) then
      local key = meaningKey(e.word)
      if key then place(key, e.axis, ns.UpperFirst(e.word), nil, e.word) end
    end
  end
  -- One row reads the same way every time: the words in the alphabet of the language on screen, a spelling
  -- that appears twice only once, and the head always one of its own words -- a concept the picker has no row
  -- for arrives with a token as its head, and an English head has no place over a language's words.
  local kept = {}
  for _, c in ipairs(out) do
    local seen, words = {}, {}
    for _, w in ipairs(c.words) do
      local f = ns.SearchFold(w)
      if not seen[f] then seen[f] = true; words[#words + 1] = w end
    end
    table.sort(words, function(a, b)
      if c.token then
        if a == c.token then return b ~= c.token end
        if b == c.token then return false end
      end
      return ns.SearchFold(a) < ns.SearchFold(b)
    end)
    c.words = words
    if #words > 0 then
      local head, has = ns.SearchFold(c.head or ""), false
      for _, w in ipairs(words) do
        if ns.SearchFold(w) == head then has = true; break end
      end
      if not has then c.head = words[1] end
      kept[#kept + 1] = c
    end
  end
  CONCEPTS, CONCEPTS_LOCALE = kept, code
  return kept
end

-- A token's localized chip label. Reads the cached picker list so display never disagrees with it;
-- falls back to the title-cased token for words the picker omits (raw ids, name terms).
function ns.TokenDisplay(token)
  if not token or token == "" then return token end
  token = ilvlToken(token)
  -- Item-level thresholds read as themselves with the operator spaced out, so "ilvl>180" is a clean chip
  -- instead of a title-cased run ("Ilvl>180"). The word before the operator comes from the locale, through
  -- the same two keys the settings readout writes its threshold with, so a German chip reads "GS > 180"
  -- and a Russian one "илвл > 180". ASCII operators only, so the chip is legible whatever font a client
  -- draws it in; the rule's own token still rides the tooltip.
  local lo, hi = token:match("^ilvl(%d+)%-(%d+)$")
  if lo then return (ns.L["ilvl %d-%d"]):format(tonumber(lo), tonumber(hi)) end
  local op, num = token:match("^ilvl(>=?)(%d+)$")
  if not op then op, num = token:match("^ilvl(<=?)(%d+)$") end
  if op then return (ns.L["ilvl %s %d"]):format(op, tonumber(num)) end
  local exact = token:match("^ilvl(%d+)$")
  if exact then return (ns.L["ilvl %s %d"]):format("=", tonumber(exact)) end
  for _, e in ipairs(ns.SearchTokenList()) do
    if e.token == token then return e.display end
  end
  -- A word the picker has no row of its own for — a synonym the parser takes (ring for finger, junk for
  -- poor, consumables for consumable, held for offhand) — still reads in the player's language. The same
  -- word map the picker's labels come from answers here, so a chip drops to the English token only when
  -- the language spells no single word for it at all. The rule keeps the token it was written with; this
  -- is the label.
  local own = PICK_WORDS and PICK_WORDS[token]
  if own then return ns.UpperFirst and ns.UpperFirst(own) or own end
  return ns.UpperFirst and ns.UpperFirst(token) or token
end

-- The next character of a string and where it ends: the game's text is utf-8, so a letter of a language
-- that writes it in two bytes is one letter to a comparison that has to count letters and not bytes.
local function charStep(s, i)
  local b = s:byte(i)
  if b == nil then return nil end
  local len = 1
  if b >= 240 then len = 4 elseif b >= 224 then len = 3 elseif b >= 192 then len = 2 end
  return i + len, s:sub(i, i + len - 1)
end

local function charCount(s)
  local n, i = 0, 1
  while true do
    local next1 = charStep(s, i)
    if not next1 then return n end
    n, i = n + 1, next1
  end
end

-- What a word might have been: the words it could still be growing into, and the words a single letter
-- away. Counted in letters, so a typo in a language that writes its letters in two bytes is still one
-- letter and still found. A suggestion that is merely missing costs nothing; a wrong one costs trust, so
-- the edit cases stay to what counting can tell apart.
local function nearWords(word, limit)
  limit = limit or 3
  local out, taken = {}, {}
  local function add(w)
    if taken[w] then return end
    taken[w] = true
    out[#out + 1] = w
  end
  local list = tokenWords()
  -- Every word is compared in its folded form, which is the form the parser reads a typed one in, while
  -- the word offered back is the one the language wrote.
  for _, entry in ipairs(list) do
    if #out >= limit then return out end
    local w = entry.word
    local fw = ns.SearchFold(w)
    if #fw > #word and fw:sub(1, #word) == word then add(w) end
  end
  if #out >= limit then return out end
  local lw = charCount(word)
  for _, entry in ipairs(list) do
    if #out >= limit then break end
    local w = entry.word
    local fw = ns.SearchFold(w)
    local n = charCount(fw)
    if n == lw and n > 1 then
      -- Same length: one letter may differ, and no more.
      local i, j, diff = 1, 1, 0
      while i <= #fw and j <= #word do
        local ni, ci = charStep(fw, i)
        local nj, cj = charStep(word, j)
        if ci ~= cj then
          diff = diff + 1
          if diff > 1 then break end
        end
        i, j = ni, nj
      end
      if diff == 1 and i > #fw and j > #word then add(w) end
    elseif n == lw + 1 or n == lw - 1 then
      -- One letter too many or too few: the shorter word has to be a run of the longer one, which a single
      -- walk answers — a match moves both on, a miss moves the longer one alone.
      local short, long = word, fw
      if n < lw then short, long = fw, word end
      local i, j = 1, 1
      while i <= #short and j <= #long do
        local ni, ci = charStep(short, i)
        local nj, cj = charStep(long, j)
        if ci == cj then i = ni end
        j = nj
      end
      if i > #short then add(w) end
    end
  end
  return out
end

-- One token as the parser took it: the axis it was understood on, the text as it was written (a word of the
-- player's own language is reported as written, since that is what they see), and whether a leading "!" or
-- "-" turned it into a NOT. A token no dictionary answers to — and that no alias resolves — comes back as
-- text, which is the one way a rule can look right and match nothing, so it carries the words it might have
-- meant: the field's own vocabulary is the only place a typo can be caught, since nothing else about the
-- line looks different.
local function explainPart(token)
  local bare = token:match("^[!%-](.+)$")
  local neg = bare ~= nil
  if bare then token = bare end
  local probe = {}
  local alias = ns.SearchAlias(ns.SearchFold(token))
  if classify(probe, token) or (alias and classify(probe, alias)) then
    for _, row in ipairs(EXPLAIN_ROWS) do
      if probe[row[1]] ~= nil then return { axis = row[2], token = token, neg = neg or nil } end
    end
    -- A field the parser filled that this table has no name for yet: still a word the parser knows, so it
    -- is reported as a flag rather than as text. Text is kept for the one case that means it — which is
    -- what makes the label worth reading.
    return { axis = "flag", token = token, neg = neg or nil }
  end
  local near = #token > 1 and nearWords(ns.SearchFold(token), 3) or nil
  return { axis = "text", token = token, neg = neg or nil,
           near = (near and #near > 0) and near or nil }
end

-- A rule read back as chips for the field's live readout: one part per word token, in the order the
-- parser takes them, each naming the axis it was understood on. Operators (| & ! and the brackets) are
-- reported as their own separator chips so the structure reads, and a "!" carries onto the word that
-- follows it as a NOT. The parser is untouched; this only tokenizes the same way and asks classify what
-- each word is. nil for an empty rule, which matches everything and has nothing to explain.
function ns.ExplainSearch(q)
  q = (q or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if q == "" then return nil end
  local parts = {}
  local pendingNeg = false
  for _, tk in ipairs(tokenizeSearch(q)) do
    if tk.op == "!" then
      pendingNeg = true
    elseif tk.op then
      parts[#parts + 1] = { sep = tk.op }
    else
      local p = explainPart(tk.word)
      if pendingNeg then p.neg = true; pendingNeg = false end
      parts[#parts + 1] = p
    end
  end
  return (#parts > 0) and { parts } or nil
end

-- A rule flattened to { mode = "all"|"any", conds = {{axis,token,neg},...} } for the chip editor, or nil
-- when it is too structured for a flat list (brackets, mixed & and |, or "!" over a group) — the editor
-- shows the raw field for those. Round-trips with RuleFromParts.
function ns.RuleParts(q)
  q = (q or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if q == "" then return { mode = "all", conds = {} } end
  local conds, mode = {}, nil
  local pendingNeg, afterOperand = false, false
  for _, tk in ipairs(tokenizeSearch(q)) do
    if tk.op == "(" or tk.op == ")" then
      return nil
    elseif tk.op == "|" then
      if mode == "all" then return nil end
      mode, afterOperand, pendingNeg = "any", false, false
    elseif tk.op == "&" then
      if mode == "any" then return nil end
      mode, afterOperand, pendingNeg = "all", false, false
    elseif tk.op == "!" then
      -- Only the first "!" of an operand triggers the implicit AND a space means; "!!" just toggles sign.
      if not pendingNeg then
        if afterOperand then
          if mode == "any" then return nil end
          mode = "all"
        end
        afterOperand = false
      end
      pendingNeg = not pendingNeg
    elseif tk.word then
      if not pendingNeg and afterOperand then
        if mode == "any" then return nil end
        mode = "all"
      end
      local part = explainPart(tk.word)
      local n = pendingNeg
      if part.neg then n = not n end -- word carried its own "-"/"!"; two negations cancel
      conds[#conds + 1] = { axis = part.axis, token = part.token, neg = n or nil }
      pendingNeg, afterOperand = false, true
    end
  end
  if pendingNeg then return nil end -- trailing "!"
  return { mode = mode or "all", conds = conds }
end

-- Chip list back to a canonical English rule string: All joins with a space, Any with " | ", neg takes
-- "!". Inverse of RuleParts.
function ns.RuleFromParts(mode, conds)
  local words = {}
  for _, c in ipairs(conds or {}) do
    if c.token and c.token ~= "" then
      words[#words + 1] = (c.neg and "!" or "") .. c.token
    end
  end
  return table.concat(words, mode == "any" and " | " or " ")
end

function ns.MetaWarbound(m)
  if m.wb == nil then
    if not m.isGear then
      m.wb = false
    elseif m.bag then
      m.wb = ns.IsWarbound(m.bag, m.slot, m.loc, m.bound, m.link) and true or false
    elseif m.link and ns.IsLinkWarbound then
      -- No live bag slot (a snapshot or an id-only meta): fall back to the link reader when there is
      -- one. A meta with no link at all (RuleHome builds these) cannot answer warbound, so it is not
      -- warbound rather than a nil call on a link that is not there.
      m.wb = ns.IsLinkWarbound(m.link) and true or false
    else
      m.wb = false
    end
  end
  return m.wb
end

-- The expansion an id belongs to is a fact about the item, not about the slot or the pass, so the
-- answer is kept per id: the grouped pass builds a fresh meta for every occupied slot, and asking the
-- client for the same id once per slot was a read the cache below could not spare. Only a real answer
-- is kept -- nil means the item data has not landed yet and must be asked again.
local expMeta, expMetaN = {}, 0
local META_CACHE_MAX = 1024
function ns.MetaExp(m)
  if m.exp == nil then
    local id = m.id
    if not id then return nil end
    local e = expMeta[id]
    if e == nil then
      e = select(15, C_Item.GetItemInfo(id))
      if e == nil then return nil end
      if expMetaN >= META_CACHE_MAX then expMeta = {}; expMetaN = 0 end
      expMeta[id] = e
      expMetaN = expMetaN + 1
    end
    m.exp = e
  end
  return m.exp
end

-- Lazy like MetaExp: the account-bind lookup and its cache live in ItemButton.lua, so this is only
-- read when a BoA rule is present. IsAccountBound loads late, so the call is guarded.
function ns.MetaBoA(m)
  if m.boa == nil then
    m.boa = (m.link and ns.IsAccountBound and ns.IsAccountBound(m.link, m.id)) and true or false
  end
  return m.boa
end

-- A toy is not a class of its own, so it is asked of the toybox. GetToyInfo answers for a toy the
-- player has never collected too, which is what a bag rule needs. The boolean is kept per id, bounded:
-- the grouped pass rebuilds the scratch meta per slot and the same toy stack would ask again for each.
-- A meta with no id, or a client without a toybox, still answers false without touching the cache.
local toyMeta, toyMetaN = {}, 0
function ns.MetaToy(m)
  if m.toy == nil then
    local id = m.id
    local t = id and toyMeta[id]
    if t == nil then
      local info = id and C_ToyBox and C_ToyBox.GetToyInfo and C_ToyBox.GetToyInfo(id)
      t = (info ~= nil) and true or false
      if id and C_ToyBox and C_ToyBox.GetToyInfo then
        if toyMetaN >= META_CACHE_MAX then toyMeta = {}; toyMetaN = 0 end
        toyMeta[id] = t
        toyMetaN = toyMetaN + 1
      end
    end
    m.toy = t
  end
  return m.toy
end

-- Housing decor lives in its own item class (20, confirmed in game via GetItemClassInfo).
local HOUSING_CLASS = 20
function ns.MetaHousing(m)
  return m.classID == HOUSING_CLASS
end

-- The stats a piece carries, as a list of the keys GetItemStats hands back (ITEM_MOD_CRIT_RATING,
-- ITEM_MOD_STRENGTH, ITEM_MOD_CR_LIFESTEAL, …). A list, not a set, because the match is a substring: a
-- rule's token is the bare stat ("CRIT_RATING") and the game's key wraps it ("ITEM_MOD_CRIT_RATING_SHORT").
-- Lazy like MetaExp/MetaBoA: only built when a stat token is in the filter, and parked on the scratch
-- meta for the pass. GetItemStats is a cached data read, not a tooltip scan, so this costs nothing per
-- slot unless a stat search is active. A meta with no link (RuleHome's id-only metas) reads as no stats.
-- C_Item.GetItemStats is the reader (its bare-global fallback shim went as far back as 11.0.2); the
-- global is kept only as the last resort for an older client, and the local takes whichever answers.
local GetItemStats = (C_Item and C_Item.GetItemStats) or GetItemStats
function ns.MetaStats(m)
  if m.statset == nil then
    local list = {}
    if m.link and GetItemStats then
      local raw = GetItemStats(m.link)
      if raw then for k in pairs(raw) do list[#list + 1] = k end end
    end
    m.statset = list
  end
  return m.statset
end

function ns.MatchSearch(m, f)
  if not f or f.empty then return true end
  if not m then return false end
  -- An ors node carries no fields of its own, only its sides, so it returns here before the flat
  -- checks below (which are all nil-guarded and would otherwise pass an empty wrapper as match-all).
  if f.ors then
    for _, sub in ipairs(f.ors) do
      if ns.MatchSearch(m, sub) then return true end
    end
    return false
  end
  -- An ands node is the mirror of ors: every part must match. Like ors it carries no flat fields of its
  -- own, so it returns here before the leaf checks below.
  if f.ands then
    for _, sub in ipairs(f.ands) do
      if not ns.MatchSearch(m, sub) then return false end
    end
    return true
  end
  if f.nots then
    for _, n in ipairs(f.nots) do
      if ns.MatchSearch(m, n) then return false end
    end
  end
  for _, t in ipairs(f.text) do
    if not (m.text and m.text:find(t, 1, true)) then return false end
  end
  if f.ids and not (m.id and f.ids[m.id]) then return false end
  if f.quality ~= nil and m.q ~= f.quality then return false end
  if f.ilvl and m.ilvl ~= f.ilvl then return false end
  if f.ilvlMin and not (m.ilvl and m.ilvl >= f.ilvlMin) then return false end
  if f.ilvlMax and not (m.ilvl and m.ilvl <= f.ilvlMax) then return false end
  if f.slots and not (m.equipLoc and f.slots[m.equipLoc]) then return false end
  if f.stats then
    local keys = ns.MetaStats(m)
    local ok = false
    if keys then
      for want in pairs(f.stats) do
        for _, have in ipairs(keys) do
          if have:find(want, 1, true) then ok = true; break end
        end
        if ok then break end
      end
    end
    if not ok then return false end
  end
  if f.kinds then
    local ok = false
    for _, k in ipairs(f.kinds) do
      if m.classID == k.class and (not k.subs or (m.subID and k.subs[m.subID])) then
        ok = true
        break
      end
    end
    if not ok then return false end
  end
  if f.exps then
    local e = ns.MetaExp(m)
    if not (e and f.exps[e]) then return false end
  end
  if f.expMax then
    local e = ns.MetaExp(m)
    if not (e and e <= f.expMax) then return false end
  end
  if f.warbound and not ns.MetaWarbound(m) then return false end
  if f.soulbound and not (m.bound and not ns.MetaWarbound(m)) then return false end
  if f.boe and not (m.isGear and not m.bound) then return false end
  if f.boa and not ns.MetaBoA(m) then return false end
  if f.token and not (m.id and ns.TIER_TOKENS and ns.TIER_TOKENS[m.id]) then return false end
  if f.locked and not (m.id and ns.Vendor and ns.Vendor:Locked(m.id, m.link)) then return false end
  if f.reagent and not m.reagent then return false end
  if f.keystone and not m.keystone then return false end
  if f.battlepet and not m.battlepet then return false end
  if f.cosmetic and not m.cosmetic then return false end
  if f.quest and m.classID ~= Enum.ItemClass.Questitem then return false end
  if f.consumable and m.classID ~= Enum.ItemClass.Consumable then return false end
  if f.gear and not (m.classID == Enum.ItemClass.Armor
     or m.classID == Enum.ItemClass.Weapon) then return false end
  if f.toy and not ns.MetaToy(m) then return false end
  if f.housing and not ns.MetaHousing(m) then return false end
  return true
end

function Bags:ApplySearch()
  -- `shown` is what the layout planned; the pool may be shorter than that, because a cell gets its button
  -- when the pool grows, and growing is refused in combat lockdown, while a switch between a character's
  -- snapshot and the live bags re-pools for the new state with the previous count still standing. Every
  -- other pass over the pool in this file reads its cell the same guarded way (HighlightBag, RefreshNewItems,
  -- RefreshQuests, RefreshCooldowns), so this one does too: a cell with no button has nothing to paint. Left
  -- unguarded it took the window down -- the char picker's SelectChar crashed here, mid-relayout, through
  -- Layout -> VendorState -> RefreshBagDim.
  local p = self:Pool()
  for j = 1, (self.shown or 0) do
    local btn = p[j]
    if btn then self:ApplyToButton(btn) end
  end
  -- A ghost stands for a pinned item that is not in the bags, so it can never be a search hit and is
  -- dimmed with the row's misses instead of staying lit while everything around it fades. It is a
  -- frame parented to the window, not a child of its slot button, so the button's own dim never
  -- reaches it: the alpha is set here by hand, and cleared back to full the moment the query is empty.
  local ghostA = (self.filters and not self.filters.empty) and 0.20 or 1
  for _, row in ipairs({ ns.Fav, ns.Recent }) do
    if row and row.ghosts then
      for _, g in ipairs(row.ghosts) do g:SetAlpha(ghostA) end
    end
  end
  if ns.Fav and ns.Fav.slots then
    for _, b in ipairs(ns.Fav.slots) do if b:IsShown() then self:ApplyToButton(b) end end
  end
  if ns.Recent and ns.Recent.slots then
    for _, b in ipairs(ns.Recent.slots) do if b:IsShown() then self:ApplyToButton(b) end end
  end
  if ns.Pocket and ns.Pocket.ApplySearch then ns.Pocket:ApplySearch() end
  self:ArmTransfer()
end

-- The bank can only take blocks away: a piece it refused before is fine once it is shut, and no piece
-- becomes refused by closing a window. So the edge that ends the bank does not ask the client about every
-- cell -- it keeps the answer each cell already has and only re-asks the few that were actually blocked.
-- The rest get the new generation and their old answer, which is what saves the four-hundred-cell pass on
-- the open that follows: ApplyToButton finds the stamp current and asks nothing.
function Bags:ClearBlocks(repaint)
  -- No ns.BumpBlocked here. The generation is what ApplySearchToButton keys its "already painted" stamp on,
  -- so moving it made the next open repaint all four hundred cells for a picture that had not changed. The
  -- edge is carried on the cells instead: the untouched ones get the current stamps and keep their look.
  self.armQ = nil
  local g = ns.BlockGen
  local function one(b)
    if b.wpeBlocked then
      -- The only cells whose look can change here: the window that refused them is gone. The whole chain is
      -- re-asked, not only the client's context -- another window may still be refusing the piece -- and the
      -- paint is what makes the answer move: ApplyToButton recomputes the blocked answer and hands the cell
      -- to ApplySearchToButton, which keeps it when the answer came back the same.
      --
      -- Painted whether or not the window is on screen. A warm open (Bags:Resume) repaints only the cells it
      -- is handed, so a look left on a hidden cell here is the look the player sees next -- that was the bank
      -- closed with the bags already away: the flags were cleared and the greys stayed until the next search
      -- pass drew the cleared answer.
      b.wpeBlockGen = nil
      self:ApplyToButton(b)
    else
      -- Nothing about this cell changed, only the context edge moved. Keeping the search stamp current is
      -- what tells the next pass that the picture is already right.
      b.wpeSearchGen = g
      b.wpeBlockGen = g
    end
  end
  local p = self:Pool()
  for j = 1, (self.shown or 0) do
    local btn = p[j]
    if btn then one(btn) end
  end
  -- The three rows by index, not ipairs over a literal: a row the addon has not built yet is nil, and a nil
  -- in the middle of a literal ends ipairs there -- one missing row would silently excuse the two after it.
  local rows = { ns.Fav, ns.Recent, ns.Pocket }
  for i = 1, 3 do
    local row = rows[i]
    if row and row.slots then
      for _, b in ipairs(row.slots) do
        if repaint then
          if b:IsShown() then one(b) end
        else
          one(b)
        end
      end
    end
    if row and row.recSlots then
      for _, b in pairs(row.recSlots) do one(b) end
    end
  end
  -- The state this edge leaves behind is the state the next VendorState compares against. Without it the
  -- first open after the bank found vendorSig empty and asked for a full pass, which moved the generation
  -- past the stamps just written and brought the four-hundred-cell pass back.
  self.vendorSig = interactionSig()
  -- The same stamp the layout's tail leaves: after a close the picture on screen is the one this edge
  -- answered, so an edge that repeats that answer must not ask the cells again.
  self.dimPainted = ns.DimSig and ns.DimSig() or nil
end

function Bags:RefreshNewItems()
  if self.snap then return end
  if not (self.frame and self.frame:IsShown() and self.pool) then self.openNew = true; return end
  for i = 1, (self.shown or 0) do
    local btn = self.pool[i]
    if btn then ns.SyncNewItem(btn) end
  end
  -- The favorites row keeps cells of its own, and an unchanged cell there takes the same early return in the
  -- paint, so the glow is asked again for the bound cells the row is showing.
  local Fav = ns.Fav
  if Fav and Fav.slots then
    for i = 1, (Fav.max or 0) do
      local b = Fav.slots[i]
      if b and b.holder and b.holder:IsShown() then ns.SyncNewItem(b) end
    end
  end
end

function Bags:RefreshQuests()
  if self.snap then return end
  if not (self.frame and self.frame:IsShown() and self.pool) then self.openQuests = true; return end
  for i = 1, (self.shown or 0) do
    local btn = self.pool[i]
    if btn and ns.SyncQuestMark(btn) then
      btn.link = nil
      ns.UpdateItemButton(btn)
      self:ApplyToButton(btn)
    end
  end
end

function Bags:RefreshCooldowns()
  if self.snap then return end
  if not (self.frame and self.frame:IsShown() and self.pool) then self.openCool = true; return end
  for i = 1, (self.shown or 0) do
    local b = self.pool[i]
    if b and b.link then ns.UpdateCooldown(b) end
  end
end

-- The chain ApplyToButton runs asks the client, and the head of it costs a call wrapped in a pcall the
-- moment any interaction window is up: the bank's own "will it take this piece", the item context matcher,
-- the mailer's bound-item rule -- and ContextBlocked builds an item location on the way. Asked per cell on
-- every pass and on every hover, that is the same question about the same piece hundreds of times in one
-- transfer: the piece in the cell does not change between two passes, and neither does the window. So the
-- answer is kept on the cell, stamped with what it was asked about (the piece's link and bind state, both of
-- which the paint keeps current) and with a generation every context edge moves -- each of them already
-- redraws the windows through ns.RefreshBagDim, so a stale stamp cannot outlive its window.
ns.BlockGen = 0
function ns.BumpBlocked()
  ns.BlockGen = ns.BlockGen + 1
end

function Bags:ApplyToButton(b, filters, ownFilters)
  if not ownFilters then filters = self.filters end
  local g = ns.BlockGen
  local bag, slot = b.wpeBagID, (b.GetID and b:GetID()) or nil
  if b.wpeBlockGen ~= g or b.wpeBlockLink ~= b.link or b.wpeBlockBound ~= b.wpeBound
     or b.wpeBlockBag ~= bag or b.wpeBlockSlot ~= slot then
    b.wpeBlockGen, b.wpeBlockLink, b.wpeBlockBound = g, b.link, b.wpeBound
    b.wpeBlockBag, b.wpeBlockSlot = bag, slot
    if ns.AddonBlockCtx and not ns.AddonBlockCtx() then
      -- Every addon window is shut, so five of the six answers are false by their own first line. Only the
      -- client's context is still asked: it can grey a cell with no addon window up (a socket, a scrapper).
      b.wpeBlocked = (ns.ContextBlocked and ns.ContextBlocked(b)) and true or false
    else
      b.wpeBlocked = (ns.DepositBlocked and ns.DepositBlocked(b))
        or (ns.AuctionBlocked and ns.AuctionBlocked(b))
        or (ns.ContextBlocked and ns.ContextBlocked(b))
        or (ns.GuildDepositBlocked and ns.GuildDepositBlocked(b))
        or (ns.MailBlocked and ns.MailBlocked(b))
        or (ns.VendorBlocked and ns.VendorBlocked(b))
    end
  end
  ns.ApplySearchToButton(b, filters, b.wpeBlocked)
end

-- A burst of bag changes settles over adjacent frames: a craft spends its reagents and adds its
-- product in two beats, and a full grouped pass per settling event reflowed the sections twice and
-- made the rings on the cells jump. The touched cells repaint at once; the reflow waits for the
-- burst to go quiet and runs once.
local CAT_SETTLE = 0.1
-- After a cast the bag can change in more beats, the reagents leaving and the product landing a beat
-- later. The window holds the reflow for the last of them, with a cap so a run of casts still lays
-- out between them; the touched cells are repainted as each beat lands either way.
local CAT_CAST_SETTLE = 1.0
local CAT_CAST_HOLD = 1.5
-- Does a piece with this link still sit in the player's bags? A slot that emptied while its piece is only
-- elsewhere in the bags is a move (the grouped order gives the piece its cell back through the next pass),
-- not a removal; only a piece that left the bags altogether is crossed out on the spot.
local function linkInBags(link)
  if not link then return false end
  local infoAt = ns.ContainerInfo or C_Container.GetContainerItemInfo
  local function scan(bag)
    local num = C_Container.GetContainerNumSlots(bag) or 0
    for slot = 1, num do
      local info = infoAt(bag, slot)
      if info and ((info.hyperlink or info.iconFileID) == link) then return true end
    end
    return false
  end
  for _, bag in ipairs(ns.playerBags or {}) do
    if scan(bag) then return true end
  end
  return (ns.reagentBag and scan(ns.reagentBag)) or false
end
function Bags:UpdateDirty(force)
  -- While the window is shut nothing can be drawn, but the bags still changed: the dirty set is kept for
  -- the next open (Bags:Resume), which is what lets that open skip the full pass. Dropping it here would
  -- make the open pay by re-reading and re-laying out every slot.
  if not (self.frame and self.frame:IsShown()) then return end
  self:Build()
  if not (self.content and self.gaugeBg and self.gaugeFill and self.gridBg
          and self.money and self.reagentLabel) then
    self.dirty = {}
    return
  end
  if not self.byKey then
    self.dirty = {}
    self:Layout(true)
    return
  end
  -- Cat mode rebuilds the whole reflow because a changed slot can leave its section, so the full
  -- pass below is what files it again. The snapshot is not read from every bag again: the bags
  -- that moved are captured from the dirty set first, and the pass itself then draws without a
  -- capture of its own. The anti-jump while a take-items window is open lives in LayoutCats (slot
  -- memory + holes), not here.
  if self:CatMode() then
    local laid
    if next(self.dirty) or force then
      local quiet = not force and ns.Categories and ns.Categories.MoveQuiet
                    and ns.Categories:MoveQuiet()
      local now = GetTime()
      local gap = (ns.Categories.PassGap and ns.Categories:PassGap()) or 0.25
      if force or (quiet and (now - (self.viewT or 0)) >= gap) then
        -- Full pass: re-buckets the sections, draws the holes, repaints the locks. Spaced out
        -- mid-run, forced at its end. It is a cheap pass now: the placer leaves a cell whose
        -- slot and recipe did not move alone, so only the cells that changed are actually drawn.
        self.viewT = now
        local dirty = self.dirty
        self.dirty = {}
        self.catSettleAt, self.catBurstAt = nil, nil
        self.catSettleGen = (self.catSettleGen or 0) + 1
        -- Only the bags this pass heard about are read into the snapshot; a pass forced with
        -- nothing dirty (or one on a snapshot view) still takes the full capture it always took.
        local captured = (not self.snap) and next(dirty) and true or nil
        if captured then
          ns.Vault:Capture("bags", dirty)
          local prevDirty = self.passDirty
          self.passDirty = dirty
          self:Layout(false)
          self.passDirty = prevDirty
          laid = true
        else
          self:Layout(true)
          laid = true
        end
      else
        -- Between spaced passes: repaint the touched cells where they stand, so a piece that
        -- landed between two passes shows at once and the sections catch up on the next one.
        local infoAt = ns.ContainerInfo or C_Container.GetContainerItemInfo
        for bag in pairs(self.dirty) do
          local num = C_Container.GetContainerNumSlots(bag) or 0
          for slot = 1, num do
            local b = self.byKey and self.byKey[bag * 1000 + slot]
            if b then
              -- A slot still holding what its cell was painted from has nothing to show. Read it once (the
              -- same read the paint would make, and the one it then takes from the pass cache) and leave the
              -- cell alone while link, count and the two flags all stand: a craft touches a few slots, and
              -- sending the rest of the bag through the full paint was most of the frame it landed in.
              -- Quest marks are not weighed here: they have their own refresh on the quest events.
              local info = infoAt(bag, slot)
              local link = info and (info.hyperlink or info.iconFileID) or false
              local count = info and info.stackCount or 0
              -- The count the paint will compare: a folded cell shows the summed count it was handed,
              -- not its own slot's stack, so a stack of one under a folded count of many is not a
              -- change. A whole-inventory total is summed across the bags and cannot be told from the
              -- stack here, so a cell wearing one still takes the paint.
              local total = false
              if b.wpeForce or b.wpeTotal then
                local one = info and ns.GearItem(info.itemID)
                if b.wpeForce and not one then
                  count = b.wpeForce
                elseif b.wpeTotal and not one then
                  total = true
                end
              end
              local bound = info and info.isBound and true or false
              local locked = (info and info.isLocked) and true or false
              -- A grouped cell stands for the piece the slot memory put in it, not for whatever slot it was
              -- bound to: a slot whose picture now reads a different piece is a swap or a move, which the
              -- next full pass reconciles back onto the memory's order. Painting the new piece into this
              -- cell first made the two cells flash each other's places and snap back a beat later, so a
              -- cell painted from another piece waits for the pass; the same piece still repaints at once
              -- (a count or a flag moved) and an emptied slot is crossed out below.
              local foreign = b.link and link and not total and link ~= b.link
              if not foreign and (total or link ~= b.link or count ~= b.wpeCount
                 or bound ~= b.wpeBound or locked ~= b.wpeItemLocked) then
                -- This branch is the grouped view's alone (the grid has its own arm below), and there a slot
                -- that empties is a hole in waiting: it is crossed out on this very repaint, at the place the
                -- piece left, instead of standing empty until the next pass reflows the section.
                -- The piece moved to another bag slot: its cell is not empty and not a hole, the next pass
                -- gives the piece its place back, so leaving the cell alone is the only picture that does
                -- not flash a bare slot or a cross for a beat before the pass lands.
                local moved = not infoAt(b.wpeBagID, b:GetID()) and b.link and linkInBags(b.link)
                if not moved then
                  local _, painted = ns.UpdateItemButton(b)
                  if painted then
                    if infoAt(b.wpeBagID, b:GetID()) then self:ApplyToButton(b)
                    else self:ParkAsHole(b) end
                  end
                end
              end
            end
          end
        end
        if quiet then
          self.dirty = {}
          self:ArmTransfer()
        else
          -- A burst of settling events is shown cell by cell above; the reflow waits for it to go
          -- quiet so one full pass follows the whole burst instead of one per event. The dirty set
          -- stays for that pass, so a window shut before it still opens on a full one.
          local cast = self.castDoneAt and (now - self.castDoneAt) < CAT_CAST_HOLD
          local deadline
          if cast then
            -- The beats a cast sends are far enough apart that the ordinary wait passes between
            -- them: hold for the last one, up to the cap from the first.
            local burstAt = self.catBurstAt
            if not (self.catSettleAt and self.catSettleAt > now) or not burstAt then
              burstAt = now
              self.catBurstAt = now
            end
            deadline = math.min(now + CAT_CAST_SETTLE, burstAt + CAT_CAST_HOLD)
            if deadline < now then deadline = now end
          else
            self.catBurstAt = nil
            deadline = now + CAT_SETTLE
          end
          self.catSettleAt = deadline
          self.catSettleGen = (self.catSettleGen or 0) + 1
          local gen = self.catSettleGen
          C_Timer.After(deadline - now, function()
            if self.catSettleGen ~= gen then return end
            self.catSettleAt, self.catBurstAt, self.castDoneAt = nil, nil, nil
            if not (self.frame and self.frame:IsShown()) then return end
            if not self:CatMode() then return end
            if ns.Categories and ns.Categories.MoveQuiet and ns.Categories:MoveQuiet() then return end
            if not next(self.dirty) then return end
            self.viewT = GetTime()
            local dirty = self.dirty
            self.dirty = {}
            local captured = (not self.snap) and next(dirty) and true or nil
            if captured then
              ns.Vault:Capture("bags", dirty)
              local prevDirty = self.passDirty
              self.passDirty = dirty
              self:Layout(false)
              self.passDirty = prevDirty
            else
              self:Layout(true)
            end
          end)
        end
      end
    end
    -- A full pass already refreshed the tip at its own tail; a repaint or a call with nothing
    -- to lay out asks for it here.
    if not laid then self:RefreshHoverTip() end
    return
  end
  if next(self.dirty) then ns.Vault:Capture("bags", self.dirty) end
  if self.snap then self.dirty = {}; return end
  -- A cell that moved needs the grid rebuilt, and the swap that caused it is usually two
  -- bags of the same size: the total alone says nothing, so every bag is compared. The
  -- counts are read in the loop that was already running.
  local total, used, moved = 0, 0, false
  local have = self.bagSlots or {}
  for _, bag in ipairs(ns.playerBags) do
    local num = C_Container.GetContainerNumSlots(bag) or 0
    total = total + num
    used = used + (num - (select(1, C_Container.GetContainerNumFreeSlots(bag)) or 0))
    if have[bag] ~= num then moved = true end
  end
  local rnum = C_Container.GetContainerNumSlots(ns.reagentBag) or 0
  if have[ns.reagentBag] ~= rnum then moved = true end
  if rnum > 0 then
    total = total + rnum
    used = used + (rnum - (select(1, C_Container.GetContainerNumFreeSlots(ns.reagentBag)) or 0))
  end
  if moved or total ~= self.total then self.dirty = {}; self:Layout(true); return end
  -- New-on-top: an arrival lands in a slot without changing the slot count, so kick the move pump. The
  -- move it makes changes the slot layout, which comes back through the moved/total path above and draws
  -- the settled grid; here the incremental repaint just refreshes the touched cells in place.
  if self.newOnTop and not self.snap then self:ArrangeNew() end
  self.used = used
  for bag in pairs(self.dirty) do
    local num = C_Container.GetContainerNumSlots(bag) or 0
    for slot = 1, num do
      local b = self.byKey[bag * 1000 + slot]
      -- A cell the window is not showing has nothing to draw for: the pass that places it shows it and paints
      -- it then, so a paint here is spent on a widget nobody can see. The plan leaves cells hidden after a
      -- close (the tail of the pool) and the bags of a slot the sheet no longer draws, and the open's own
      -- pass paid for every one of them.
      if b and b.holder and b.holder:IsShown() then
        ns.UpdateItemButton(b); self:ApplyToButton(b)
      end
    end
  end
  self.dirty = {}
  self:UpdateMeta()
  self:RefreshHoverTip()
end

function Bags:SortBags()
  self.sorting = true
  -- The held places and the plan that replays them go with the sort: a hole stands for where a piece used
  -- to be, and once the player has asked for the order to change that place means nothing. Left standing,
  -- the crosshair sat over a slot the sort had already refilled and came back on every pass, because the
  -- anti-jump memory is what reproduces it. The same drop the window makes when it leaves the grouped view.
  if self.catMemory or self.catHold or self.catHoleLive or self.tHoleLive or self.catBucketCache then
    self:HideCatHoles(0)
    self:HideTouchHoles()
    self.catMemory, self.catHold, self.catPlanSig = nil, nil, nil
    self.catHoleLive, self.tHoleLive = nil, nil
    self.catBucketCache = nil
  end
  -- A sort counts as touching every piece: it clears the new-item flags (so the glow drops, as a manual
  -- move would) and the parked set, so the pump leaves the sorted grid alone. sorting stays true through
  -- the move cascade, so ArrangeNew is held off until SortSettle clears it on the settled order.
  self:ClearNewFlags()
  self:SortSettle()
  C_Container.SortBags()
end


function Bags:SortSettle()
  self.sortGen = (self.sortGen or 0) + 1
  local gen = self.sortGen
  C_Timer.After(0.2, function()
    if self.sortGen ~= gen then return end
    self.sorting = false
    -- A sort closes the recent rows the way a close does, once, here on the settled order: the player has
    -- asked for the order to change, so the row tidies with the grid in the same gesture rather than waiting
    -- for the window to close. Both windows draw the same list out of their own pools, so both rows pack in
    -- one shift; Refresh then repaints them from the packed places and asks the pocket for its own pass.
    local R = ns.Recent
    if R and R.Refresh and R.args and self.frame and self.frame:IsShown() then
      if R.Settle then R:Settle(true) end
      if R.SettlePocket then R:SettlePocket(nil, true) end
      R:Refresh()
    end
    -- The sort moved cells, so the whole grid is re-placed rather than repainted in place; the parked set
    -- was dropped in SortBags so the pump finds nothing to move against the freshly sorted order.
    -- A grouped view has to be filed again, not repainted in place: the sections were planned off the slots
    -- the sort has just moved, and a repaint would draw the old plan over the new order.
    if self.frame and self.frame:IsShown() and (self.newOnTop or self:CatMode()) then
      self.dirty = {}
      self:Layout(true)
      return
    end
    for _, bag in ipairs(ns.playerBags) do self.dirty[bag] = true end
    self.dirty[ns.reagentBag] = true
    if self.frame and self.frame:IsShown() then self:UpdateDirty() end
  end)
end

function Bags:RestorePos()
  ns.PlaceWindow(self.frame, "pos")
end

function Bags:Refresh()
  self:Build()
  if self.frame:IsShown() then self:Layout(true) end
end
