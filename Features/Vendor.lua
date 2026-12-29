local addonName, ns = ...

local L = ns.L
local Vendor = { batch = 12 }
ns.Vendor = Vendor

local SKIP_LOC = {
  INVTYPE_TABARD = true,
  INVTYPE_BODY = true,
  INVTYPE_BAG = true,
  INVTYPE_AMMO = true,
  INVTYPE_QUIVER = true,
  INVTYPE_RELIC = true,
}

-- The pieces no sale may touch, whatever the rules or a mark say. The sets live in Items/Protected.lua, which
-- keeps the sale's door and the cheap window's destroy door apart but never lets them disagree: a piece this
-- refuses is refused by a destroy too. One predicate here, asked by the pump's sweep and by the carousel both,
-- so a piece cannot be swept by one and refused by the other.
local function banned(id)
  return ns.ProtectedItem(id, "sale")
end

local function cosmeticArmor(classID, subID)
  local E = Enum.ItemArmorSubclass
  if not (E and E.Cosmetic) then return false end
  return classID == Enum.ItemClass.Armor and subID == E.Cosmetic
end

local function fishingPole(classID, subID)
  local E = Enum.ItemWeaponSubclass
  if not E then return false end
  local id = E.Fishingpole or E.FishingPole
  return classID == Enum.ItemClass.Weapon and id ~= nil and subID == id
end

local RELIC_CLASS, RELIC_SUB = 3, 11
local CONSUM_SUB = { [1] = true, [2] = true, [3] = true, [5] = true, [7] = true }

local function tokenExpAllowed(link)
  local t = WarpeeDB and WarpeeDB.vendorTokenExp
  if not t then return true end
  local exp = (select(15, C_Item.GetItemInfo(link)))
  if exp == nil then return false end
  return t[exp] and true or false
end

local function tierToken(link, id)
  if not (id and ns.TIER_TOKENS and ns.TIER_TOKENS[id]) then return false end
  return tokenExpAllowed(link)
end

local function oldConsumable(link, classID, subID)
  if classID ~= Enum.ItemClass.Consumable or not CONSUM_SUB[subID] then return false end
  local exp = (select(15, C_Item.GetItemInfo(link)))
  local cur = LE_EXPANSION_LEVEL_CURRENT
              or (GetExpansionLevel and GetExpansionLevel()) or nil
  if not (exp and cur) then return false end
  return exp <= cur - 2
end

local function questItem(bag, slot)
  local get = C_Container.GetContainerItemQuestInfo
  if not get then return false end
  local qi = get(bag, slot)
  return (qi and (qi.isQuestItem or qi.questID)) and true or false
end

-- key names the one item whose mark changed, when a single cell was clicked; the batch paths (a run of
-- sales, the login fold) name none and repaint whole. With a key the bank paints only the cells that item
-- sits in (View:RepaintMark): it draws far more cells than the bags, and without it an alt-click beside the
-- open bank would re-lay every one of them out for a single badge.
local function sellRepaint(key)
  ns.ClearItemPaint()
  local B = ns.Bags
  if B and B.frame and B.frame:IsShown() then B:Layout() end
  -- A mark or a lock changed what the scan would take, so the header coin re-reads the bags: marking a
  -- kept piece lights it, locking the last sellable one darkens it. Forced, because the bags themselves did
  -- not move: what changed is the store the scan consults, and no bag event will say so.
  if B and B.RefreshSellCoin then B:RefreshSellCoin(true) end
  local Bank = ns.Bank
  if Bank then
    if key and Bank.RepaintMark then Bank:RepaintMark(key) else Bank:Repaint() end
  end
  if ns.Pocket then ns.Pocket:Soon() end
  local C = ns.Cheap
  if C and C.frame and C.frame:IsShown() and C.Refresh then C:Refresh() end
  local O = ns.Options
  if O and O.ReflowPages and O.frame and O.frame:IsShown() then O:ReflowPages() end
end

-- The sale marks: the items the player chose to sell, and the items turned away from it. The key is
-- the one the favorites row names a pin by (ns.ItemKey over ns.PinFor), so gear is kept as its own
-- item string, enchant and bonus ids included, and everything else as its bare id: one entry answers
-- for one item and for nothing else.
local FOLDED

-- The store used to be a flat id -> name map. Fold it in once, as locks: an id that is not gear is the
-- copy, so its key carries over; a gear id has no exact key yet and is left to ResolveMarks.
function Vendor:FoldLocks()
  if FOLDED or not WarpeeDB then return end
  FOLDED = true
  local old = WarpeeDB.vendorBlack
  WarpeeDB.sellMark = WarpeeDB.sellMark or {}
  WarpeeDB.vendorBlack = nil
  if not (old and next(old)) then return end
  local t = WarpeeDB.sellMark
  for id, name in pairs(old) do
    local k = tostring(id)
    if not t[k] then t[k] = { n = name, l = true, id = id } end
  end
end

-- The key one item is named by. Gear with no item string in hand cannot be named, and a bare id would
-- make one entry answer for every copy of it, so the press is refused instead of mistranslated.
local function sellKey(id, link)
  if not id then return nil end
  local pin = ns.PinFor(id, link)
  if type(pin) == "number" and ns.GearID(id) then return nil end
  return ns.ItemKey(pin)
end

-- The entry behind an item: one key, the same one the write uses. An empty store short-circuits before
-- any key work, since painting asks this once per cell and most stores are empty.
function Vendor:SellEntry(id, link)
  if not FOLDED then self:FoldLocks() end
  local t = id and WarpeeDB and WarpeeDB.sellMark
  if not (t and next(t)) then return nil end
  local k = sellKey(id, link)
  local e = k and t[k]
  if e then return e, k end
  return nil
end

-- Every copy of one id the player has on them, each handed back as its own key. The worn set is asked
-- as well: a piece being worn is exactly what a lock deserves.
local function eachCopy(id, fn)
  local function at(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info and info.itemID == id and info.hyperlink then
      local k = sellKey(id, info.hyperlink)
      if k then fn(k) end
    end
  end
  for _, bag in ipairs(ns.playerBags or {}) do
    for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do at(bag, slot) end
  end
  if ns.reagentBag then
    for slot = 1, (C_Container.GetContainerNumSlots(ns.reagentBag) or 0) do at(ns.reagentBag, slot) end
  end
  local get, loc = C_Item.GetItemLink, ItemLocation
  if not (get and loc) then return end
  for slot = 1, 19 do
    local l = loc:CreateFromEquipmentSlot(slot)
    if l and C_Item.DoesItemExist(l) then
      local link = get(l)
      if link and ns.ItemStubID(link) == id then
        local k = sellKey(id, link)
        if k then fn(k) end
      end
    end
  end
end

-- A lock folded in from the old store names an id where the carousel wants a copy. It is moved onto
-- the copies the player actually has, one entry each; one that finds no copy is left for the next
-- login rather than dropped, because the piece may be in the bank. Nothing is read before the world is
-- up, and the walk goes through the bags only.
function Vendor:ResolveMarks()
  if not FOLDED then self:FoldLocks() end
  local t = WarpeeDB and WarpeeDB.sellMark
  if not (t and next(t)) then return end
  -- A key that is all digits is an id; an exact key always carries its colons.
  local todo
  for k, e in pairs(t) do
    local id = tonumber(k)
    if id and ns.GearID(id) then
      todo = todo or {}
      todo[#todo + 1] = { key = k, e = e, id = id }
    end
  end
  if not todo then return end
  local changed = false
  for _, m in ipairs(todo) do
    local hit = false
    eachCopy(m.id, function(k)
      if k ~= m.key then
        hit = true
        if not t[k] then t[k] = { n = m.e.n, i = m.e.i, id = m.id, l = m.e.l } end
      end
    end)
    if hit then t[m.key] = nil; changed = true end
  end
  if changed then sellRepaint() end
end

-- An upgrade, a gem or an enchant rewrites the bonus ids and the exact key with them. The game hands
-- over the link from before and after, so the entry is moved onto the new one instead of being left on
-- a copy that is no longer there. A key that is a bare id never goes stale, so it is never touched.
function Vendor:RetargetMarks(prev, new)
  local t = WarpeeDB and WarpeeDB.sellMark
  if not (t and next(t)) then return false end
  local from = ns.ItemKey(prev)
  local e = from and t[from]
  if not e then return false end
  local id = ns.ItemStubID(new)
  local to = id and sellKey(id, new)
  if not (to and to ~= from) then return false end
  t[from] = nil
  if not t[to] then t[to] = e end
  return true
end

-- nil, "mark" or "lock": what the carousel is showing for this item.
function Vendor:SellState(id, link)
  local e = self:SellEntry(id, link)
  if not e then return nil end
  return e.l and "lock" or "mark"
end

function Vendor:Locked(id, link)
  return self:SellState(id, link) == "lock"
end

-- The carousel itself: nothing -> marked for sale -> locked from sale -> nothing.
function Vendor:CycleSell(id, link, name, icon)
  local e, k = self:SellEntry(id, link)
  k = k or sellKey(id, link)
  if not k then return end
  WarpeeDB.sellMark = WarpeeDB.sellMark or {}
  local t = WarpeeDB.sellMark
  if not e then
    t[k] = { n = name, i = icon or ns.PinIcon(id), id = id }
  elseif e.l then
    t[k] = nil
  else
    e.l = true
  end
  sellRepaint(k)
end

-- Take marks off by key with one repaint at the end: a batch of sales lands together, and a repaint
-- per piece would stutter the window the run is working in.
local function dropMarks(keys)
  local t = WarpeeDB and WarpeeDB.sellMark
  if not t then return end
  local hit = false
  for _, k in ipairs(keys) do
    if t[k] then t[k] = nil; hit = true end
  end
  if hit then sellRepaint() end
end

function Vendor:Unmark(key)
  if key then dropMarks({ key }) end
end

function Vendor:SellList()
  local out = {}
  for k, e in pairs((WarpeeDB and WarpeeDB.sellMark) or {}) do
    out[#out + 1] = { key = k, name = e.n, icon = e.i, id = e.id, locked = e.l and true or false }
  end
  table.sort(out, function(a, b) return tostring(a.name) < tostring(b.name) end)
  return out
end

function Vendor:SellCount()
  local n = 0
  for _ in pairs((WarpeeDB and WarpeeDB.sellMark) or {}) do n = n + 1 end
  return n
end

function Vendor:HasSells()
  return self:SellCount() > 0
end

-- Whether a merchant would buy the item at all. A coin on an item no vendor buys stops nothing, so
-- the alt-click is refused and the tooltip says nothing about it. The container's own flag answers
-- without a cache lookup, which is the whole story for a bag or bank cell; a cell that is not a slot,
-- a pinned one, the pocket, a bank snapshot, falls back to the item's sell price, and stays open to
-- the mark while the client has not cached the item. That is the answer it gave before: refusing on
-- unknown data would take the hint off a first hover and put it back on the second.
function Vendor:CanLock(info, item)
  if info then return not info.hasNoValue end
  local p = item and (select(11, C_Item.GetItemInfo(item)))
  if p == nil then return true end
  return tonumber(p) ~= 0
end

-- The cell under the cursor, walked up from the mouse focus. Handed back rather than answered with a
-- boolean, because the alt-click needs the slot itself to ask the container what the item is worth.
local function ownSlotFocus()
  local f
  if GetMouseFoci then
    local list = GetMouseFoci()
    f = type(list) == "table" and list[1] or nil
  end
  for _ = 1, 4 do
    if not f or f == UIParent then return nil end
    if f.wpeBagID ~= nil then return f end
    -- The focus can be a frame the game keeps forbidden to addons, where GetParent throws: the guarded step
    -- answers nil there and the walk just finds no cell of ours.
    f = ns.ParentOf(f)
  end
  return nil
end

if type(HandleModifiedItemClick) == "function" then
  hooksecurefunc("HandleModifiedItemClick", function(link)
    if not (link and IsAltKeyDown() and not IsShiftKeyDown() and not IsControlKeyDown()) then
      return
    end
    local b = ownSlotFocus()
    if not b then return end
    local id = (C_Item.GetItemInfoInstant(link))
    if not id then return end
    local info = C_Container.GetContainerItemInfo(b.wpeBagID, b:GetID())
    -- A cell that has moved on to another item is not a source of truth about this one.
    if info and info.itemID ~= id then info = nil end
    -- A piece already in the carousel always turns, so a mark comes off whatever happened to it in the
    -- meantime; a fresh one only turns where the pump could really sell it.
    if not Vendor:Markable(b.wpeBagID, b:GetID(), id, link) then return end
    Vendor:CycleSell(id, link, link:match("%[(.-)%]") or (C_Item.GetItemInfo(link)),
                     info and info.iconFileID)
  end)
end

-- The use spell is a property of the item, so its answer is kept per link: a rules change or a mark
-- re-asks the scan about gear and must not pay the client for the same answer again.
local useCache = {}
local function hasUse(link)
  local hit = useCache[link]
  if hit ~= nil then return hit end
  -- The bare GetItemSpell went with 12.1.5; C_Item is the only reader left.
  local get = C_Item.GetItemSpell
  if not get then return false end
  local use = get(link) ~= nil
  -- A piece the client has not described yet answers nil; that answer is not kept, so a later scan
  -- once its data has landed asks again.
  if use or (C_Item.GetItemInfo and C_Item.GetItemInfo(link) ~= nil) then useCache[link] = use end
  return use
end

local function hasGems(link)
  local str = link:match("Hitem:([%-%d:]*)") or link:match("^item:([%-%d:]*)")
  if not str then return false end
  local i, hit = 0, false
  for v in (str .. ":"):gmatch("([^:]*):") do
    i = i + 1
    if i >= 2 and i <= 6 then
      local n = tonumber(v)
      if n and n ~= 0 then hit = true end
    end
    if i > 6 then break end
  end
  return hit
end

local function slotIlvl(bag, slot, link)
  local loc = ItemLocation and ItemLocation:CreateFromBagAndSlot(bag, slot)
  if loc and C_Item.DoesItemExist(loc) then
    local lvl = C_Item.GetCurrentItemLevel(loc)
    if lvl and lvl > 0 then return lvl end
  end
  -- Same for the bare GetDetailedItemLevelInfo: gone in 12.1.5, namespace only.
  local get = C_Item.GetDetailedItemLevelInfo
  local lvl = get and get(link)
  if lvl and lvl > 0 then return lvl end
  return nil
end

local function sellPrice(link)
  local p = (select(11, C_Item.GetItemInfo(link)))
  return tonumber(p) or 0
end

-- A piece the merchant will take back for a full refund within its window. The client's own
-- CanBeRefunded is the first answer, on the item location it reads everywhere else; the purchase record
-- per slot is the fallback for a client without it, where refundSeconds is the live remainder (zero once
-- the window passed). Both cover gold purchases and those paid in an alternate currency, whose sell
-- price can be nothing while the refund is still available.
function Vendor:Refundable(bag, slot)
  if not (bag and slot) then return false end
  if ItemLocation and ItemLocation.CreateFromBagAndSlot and C_Item and C_Item.CanBeRefunded then
    local okLoc, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
    if okLoc and loc then
      local ok, live = pcall(C_Item.CanBeRefunded, loc)
      if ok and live then return true end
    end
  end
  local get = C_Container.GetContainerItemPurchaseInfo
  if not get then return false end
  local ok, info = pcall(get, bag, slot, false)
  if not ok then return false end
  return (type(info) == "table" and (tonumber(info.refundSeconds) or 0) > 0) and true or false
end
function Vendor:Ilvl()
  return tonumber(WarpeeDB and WarpeeDB.vendorIlvl) or 0
end

-- Whether a bound piece is account-bound, read from the client's own bind type: a piece already bound in
-- the bags can no longer be warbound-until-equipped, so the only account bind it can still carry is a plain
-- one. nil when the client has not described the item yet, and then the tooltip has to answer instead.
local function boundAccount(link)
  local get = C_Item and C_Item.GetItemInfo
  local bt = get and select(14, get(link))
  if bt == nil then return nil end
  local E = Enum and Enum.ItemBind
  if not E then return nil end
  if (E.ToWoWAccount and bt == E.ToWoWAccount) or (E.ToBnetAccount and bt == E.ToBnetAccount)
     or (E.ToWoWAccountUntilEquipped and bt == E.ToWoWAccountUntilEquipped)
     or (E.ToBnetAccountUntilEquipped and bt == E.ToBnetAccountUntilEquipped) then
    return true
  end
  return false
end

-- The warbound answer for one container record: a bound piece never needs the tooltip when the client has
-- a bind type for it, which is the expensive call a first scan used to pay per piece of bound gear.
local function warboundOf(info, link)
  if info and info.isBound then
    local bound = boundAccount(link)
    if bound ~= nil then
      return bound
    end
  end
  return ns.IsLinkWarbound(link) and true or false
end

-- Whether the player's own keep settings are what spares this piece, asked as the settings mean it: all
-- three are about gear, so junk (which the grey rule takes before they are ever read) and anything above
-- rare are none of their business. A cell with no container record cannot answer the bound half, so
-- nothing is claimed for it.
local function keptBy(info, link)
  if not (info and link) then return false end
  local q = info.quality or 9
  if q < 1 or q > 4 then return false end
  local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(link)
  if classID ~= Enum.ItemClass.Armor and classID ~= Enum.ItemClass.Weapon then return false end
  local keepBoE = not (WarpeeDB and WarpeeDB.vendorKeepBoE == false)
  local keepWb = not (WarpeeDB and WarpeeDB.vendorKeepWarbound == false)
  local keepGems = not (WarpeeDB and WarpeeDB.vendorKeepGems == false)
  -- With both keep settings on, unbound gear is spared whichever way the warbound answer falls, so the
  -- client tooltip that answers it is never asked for.
  if keepBoE and not info.isBound and keepWb then return true end
  local wb = ((keepBoE and not info.isBound) or keepWb) and warboundOf(info, link) or false
  if keepBoE and not info.isBound and not wb then return true end
  if keepWb and wb then return true end
  if keepGems and hasGems(link) then return true end
  return false
end

-- Whether the pump could ever sell this piece: the hard vetoes Scan keeps never bend to a mark, so the
-- carousel refuses the first press on such a piece instead of promising a sale the run would skip. A
-- cell that is not a container slot (a pin, a snapshot) has no purchase record to read, so the two
-- questions that need the slot are not asked of it.
function Vendor:Sellable(bag, slot, id, link)
  local info = bag and C_Container.GetContainerItemInfo(bag, slot)
  if info and info.itemID ~= id then info = nil end
  if not self:CanLock(info, link) then return false end
  if bag and slot and (questItem(bag, slot) or self:Refundable(bag, slot)) then return false end
  -- The class comes off whatever the id has: a ghost in the pocket or the favorites row is pinned by id
  -- alone, and GetItemInfoInstant takes an itemID as readily as a link -- a nil link here was a hard error
  -- on every alt-click of such a ghost.
  local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(link or id)
  if classID == Enum.ItemClass.Battlepet then return false end
  -- A protected piece is not refused here: this question is "could the pump sell it", and the pump selling a
  -- piece that already carries a mark is not the accident worth preventing. What is prevented is the click that
  -- queues it -- that gate lives in Markable, one function down, so a reagent can never be marked by a slip of
  -- the alt key while a piece already in the carousel still leaves the bags when its mark is honoured.
  return true
end

-- Whether an alt-click would turn the carousel here: a piece already in it always turns, a fresh one only
-- where the pump could really sell it and the player's own keep settings do not spare it. The cell, the
-- pins and the tooltip line all ask this one question, so the promise and the act cannot come apart: the
-- keep settings refuse the click itself, not only the line that advertised it.
function Vendor:Markable(bag, slot, id, link, info)
  if self:SellState(id, link) ~= nil then return true end
  -- Nothing to remember a piece by is nothing to offer: sellKey is the gate CycleSell itself obeys, and a
  -- "yes" here where that key is nil would promise a click that quietly does nothing. Gear with no item
  -- string in hand is the case this catches; ids and links both sail through.
  if not sellKey(id, link) then return false end
  -- The gesture itself is what a protected piece refuses: no alt-click on the rogue's poison reagents, the mage's
  -- runes or a lockbox, so a hand that slips onto one of them while alt-clicking the row beside it cannot queue a
  -- piece the player keeps. Clearing an existing mark is still allowed -- see the SellState early return above --
  -- because taking a mark off is never the mistake.
  if banned(id) then return false end
  if not self:Sellable(bag, slot, id, link) then return false end
  -- The tooltip hands in the record it already read; a click has none, so it reads the cell's own.
  if not info then
    info = bag and C_Container.GetContainerItemInfo(bag, slot)
    if info and info.itemID ~= id then info = nil end
  end
  return not keptBy(info, link)
end

-- Per-slot verdicts from the last sweep, one table for the full rules and one for the junk-only pass.
-- A bag event can move one piece while the rest of the bags stand as they were, and the answer for an
-- unchanged slot cannot come out differently: the per-item reads -- class, refund record, quest flag,
-- keep settings, sale mark, unit price -- are asked again only for a slot whose record differs from the
-- one the verdict was made on. A change to the rules themselves (settings, marks) clears both tables
-- through ForgetScan, which the forced coin ask calls.
local scanCache, junkCache = {}, {}

function Vendor:ForgetScan()
  scanCache, junkCache = {}, {}
end

-- The rules one sweep runs under, read once; junkOnly is the clean-up button's narrower pass.
local function scanRules(junkOnly)
  local cap = Vendor:Ilvl()
  local low = tonumber(WarpeeDB and WarpeeDB.vendorIlvlMin) or 0
  local keepBoE = not (WarpeeDB.vendorKeepBoE == false)
  local keepWb = not (WarpeeDB.vendorKeepWarbound == false)
  local keepGems = not (WarpeeDB.vendorKeepGems == false)
  local grey = not (WarpeeDB.vendorGrey == false)
  local relics = not (WarpeeDB.vendorRelics == false)
  local consum = WarpeeDB.vendorConsum and true or false
  local tokens = WarpeeDB.vendorTokens and true or false
  if junkOnly then
    relics, consum, tokens, cap = false, false, false, 0
  end
  return { cap = cap, low = low, keepBoE = keepBoE, keepWb = keepWb, keepGems = keepGems,
           grey = grey, relics = relics, consum = consum, tokens = tokens }
end

-- What the rules say about one slot, from the record the container hands back for it. The table carries
-- both the verdict and the fields it was made on, so the next sweep can skip the reads when the slot
-- still holds the same thing.
local function judgeSlot(bag, slot, info, link, rules)
  local q = info.quality or 9
  local _, _, _, equipLoc, _, classID, subID = C_Item.GetItemInfoInstant(link)
  local take, lvl, veto, kept = false, nil, nil, false
  if rules.grey and q == 0 then
    take = true
  elseif rules.consum and q <= 4 and oldConsumable(link, classID, subID) then
    take = true
  elseif rules.relics and q <= 4 and classID == RELIC_CLASS and subID == RELIC_SUB then
    take = true
  elseif rules.tokens and q <= 4 and tierToken(link, info.itemID) then
    take = true
  elseif q <= 4 and rules.cap > 0
     and (classID == Enum.ItemClass.Armor or classID == Enum.ItemClass.Weapon)
     and not SKIP_LOC[equipLoc or ""]
     and not cosmeticArmor(classID, subID)
     and not fishingPole(classID, subID) then
    lvl = slotIlvl(bag, slot, link)
    take = (lvl and lvl > 1 and lvl >= rules.low and lvl < rules.cap) and true or false
    if take then
      if rules.keepBoE and not info.isBound and rules.keepWb then
        take = false; kept = true
      else
        local wb = ((rules.keepBoE and not info.isBound) or rules.keepWb)
                   and warboundOf(info, link) or false
        if rules.keepBoE and not info.isBound and not wb then take = false; kept = true end
        if take and rules.keepWb and wb then take = false; kept = true end
        if take and rules.keepGems and hasGems(link) then take = false; kept = true end
      end
    end
    -- Asked only for a piece the window would otherwise take: the keep settings above spare most gear
    -- before the client's use spell is ever needed.
    if take and equipLoc ~= "INVTYPE_TRINKET" then
      if hasUse(link) then take = false end
    end
  end
  if take then
    if Vendor:Refundable(bag, slot) then take = false; veto = true end
    if take and questItem(bag, slot) then take = false; veto = true end
  end
  if classID == Enum.ItemClass.Battlepet then take = false; veto = true end
  -- The carousel: a lock means never, whatever the rules above said, and a mark means yes,
  -- whatever they said -- but the vetoes still hold, so a mark never sells a quest piece, a
  -- refundable purchase or a stone. A marked piece carries its own store key out with it, so the
  -- pump can hand that key back once the sale has really gone through.
  local entry, mkey = Vendor:SellEntry(info.itemID, link)
  local state = entry and (entry.l and "lock" or "mark") or nil
  local locked = false
  if state == "lock" then take = false; locked = true; veto = true end
  if state == "mark" and not veto then take = true end
  local rec = {
    link = link, id = info.itemID, q = info.quality, locked = info.isLocked, noValue = info.hasNoValue,
    bound = info.isBound and true or false, stack = info.stackCount or 1,
    take = take, lock = locked, kept = kept, lvl = lvl, mkey = mkey,
  }
  if take then
    rec.unit = sellPrice(link)
    rec.name = info.itemName or link:match("%[(.-)%]")
  end
  return rec
end

local function sameSlot(rec, info, link)
  return rec.link == link and rec.id == info.itemID and rec.q == info.quality
     and rec.locked == info.isLocked and rec.noValue == info.hasNoValue
     and rec.bound == (info.isBound and true or false)
     and rec.stack == (info.stackCount or 1)
end

-- One walk over the bags. stopAtOne ends it on a taken piece, for the coin's single-bit question.
local function walkBags(rules, cache, stopAtOne, out)
  local total, kept, locked = 0, 0, 0
  if not ns.playerBags then return out or {}, total, kept, locked, false end
  local infoOf = ns.ContainerInfo or C_Container.GetContainerItemInfo
  for _, bag in ipairs(ns.playerBags) do
    for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
      local info = infoOf(bag, slot)
      local link = info and info.hyperlink
      if link and not info.isLocked and not info.hasNoValue then
        local key = bag * 1000 + slot
        local rec = cache[key]
        if not (rec and sameSlot(rec, info, link)) then
          rec = judgeSlot(bag, slot, info, link, rules)
          cache[key] = rec
        end
        if rec.kept then kept = kept + 1 end
        if rec.lock then locked = locked + 1 end
        if rec.take then
          if stopAtOne then return out, 0, kept, locked, true end
          local value = rec.unit * rec.stack
          out[#out + 1] = { bag = bag, slot = slot, id = rec.id, ilvl = rec.lvl, mark = rec.mkey,
                            value = value, name = rec.name }
          total = total + value
        end
      end
    end
  end
  return out or {}, total, kept, locked, false
end

function Vendor:Scan(junkOnly)
  local cache = junkOnly and junkCache or scanCache
  return walkBags(scanRules(junkOnly), cache, false, {})
end

-- Whether the bags hold even one piece the sell rules would take. Stops at the first one: the header
-- coin only asks this bit, and a piece already confirmed lights it whatever the rest of the bags hold.
function Vendor:HasSellable(junkOnly)
  local cache = junkOnly and junkCache or scanCache
  local _, _, _, _, hit = walkBags(scanRules(junkOnly), cache, true, nil)
  return hit
end

function Vendor:TipLines()
  local out = {}
  local list, total = self:Scan()
  if #list == 0 then
    out[#out + 1] = { text = "Nothing to sell", color = "dim", size = 12 }
  else
    out[#out + 1] = { text = ns.LN("%d items for %s", #list, ns.FormatMoney(total, false)),
                      color = "accentInk" }
  end
  if self:Busy() then
    out[#out + 1] = { text = "Selling now", color = "dim", size = 12 }
  elseif not self:IsOpen() then
    out[#out + 1] = { text = "Talk to a merchant first", color = "dim", size = 12 }
  elseif not self:CanBuy() then
    -- Open, but a repair-only NPC that buys nothing: say why the coin is dim instead of leaving it
    -- looking broken beside a bag full of sellable items.
    out[#out + 1] = { text = "This merchant only repairs", color = "dim", size = 12 }
  end
  return out
end
local ev = CreateFrame("Frame")
local pump = CreateFrame("Frame")
pump:Hide()
local open, run, gen = false, nil, 0
local MAX_TRIES = 6
-- The marks a run has handed to the merchant and not accounted for yet, keyed by the slot they went
-- out of. The mark is an order, not a rule: it comes off when the piece has really left that slot, and
-- a merchant who refuses it leaves the mark standing for the next pass.
local pending = {}

function Vendor:IsOpen() return open end
function Vendor:Busy() return run ~= nil end

-- The merchant dim caches its answer per cell and only asks the purchase record when the cell was blocked.
-- A piece bought at the counter lands in the bags and is painted before the client has written its refund
-- record, so that first answer says "no value" and the cell stays grey. The transaction's own update is the
-- signal to ask those blocked cells again once the client's record is in place; nothing else changed about
-- them, so the cheap re-ask is enough.
function Vendor:RecheckBlocked()
  if not self:IsOpen() then return end
  local B = ns.Bags
  if not (B and B.ClearBlocks) then return end
  if B.frame and B.frame:IsShown() then B:ClearBlocks(true) else B:ClearBlocks(false) end
end

-- A purchase lands in the bags before the client's refund answer does, so the first paint sees a piece
-- with no value and caches it grey. A bought piece is always a fresh acquisition, so the ones the
-- merchant could still take back are watched for a short while and the blocked cells are asked again
-- the moment the answer turns live. What was already asked and stayed a plain no-value piece is not put
-- on the watch again until the next visit.
local REFUND_TRIES = 20
local refundWatch, refundChecked, refundBaseline = {}, {}, {}
local refundTicker

local function stopRefundWatch()
  if refundTicker then refundTicker:Cancel(); refundTicker = nil end
  refundWatch = {}
end

local function itemGuid(bag, slot)
  if ItemLocation and ItemLocation.CreateFromBagAndSlot and C_Item and C_Item.GetItemGUID then
    local okLoc, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
    if okLoc and loc then
      local ok, guid = pcall(C_Item.GetItemGUID, loc)
      if ok and guid then return guid end
    end
  end
  return nil
end

local function liveBags()
  local bags = {}
  for _, bag in ipairs(ns.playerBags or {}) do bags[#bags + 1] = bag end
  if ns.reagentBag then bags[#bags + 1] = ns.reagentBag end
  return bags
end

local function slotKey(bag, slot, info)
  return itemGuid(bag, slot) or (bag .. ":" .. slot .. ":" .. tostring(info.itemID))
end

-- What the player was already carrying when the counter opened: those pieces were painted by the
-- merchant edge itself, so the watch is only for what lands in the bags during the visit.
local function snapshotRefunds()
  refundBaseline = {}
  local C = C_Container
  if not (C and C.GetContainerItemInfo) then return end
  for _, bag in ipairs(liveBags()) do
    local n = C.GetContainerNumSlots and (C.GetContainerNumSlots(bag) or 0) or 0
    for slot = 1, n do
      local info = C.GetContainerItemInfo(bag, slot)
      if info and info.itemID then
        refundBaseline[slotKey(bag, slot, info)] = true
      end
    end
  end
end

local function refundTick()
  if not Vendor:IsOpen() then stopRefundWatch(); return end
  local hit = false
  for key, e in pairs(refundWatch) do
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    if not (info and info.itemID == e.id) then
      refundWatch[key] = nil
    elseif not info.hasNoValue then
      -- A piece that now carries a sell price is not the merchant dim's concern, so the refund
      -- question is not put to it; the re-ask still clears any grey left from when it had none.
      refundWatch[key] = nil
      refundChecked[key] = true
      hit = true
    elseif Vendor:Refundable(e.bag, e.slot) then
      refundWatch[key] = nil
      refundChecked[key] = true
      hit = true
    else
      e.left = e.left - 1
      if e.left <= 0 then
        refundWatch[key] = nil
        refundChecked[key] = true
      end
    end
  end
  if not next(refundWatch) then stopRefundWatch() end
  if hit then Vendor:RecheckBlocked() end
end

function Vendor:WatchRefunds()
  if not (self:IsOpen() and self.CanBuy and self:CanBuy()) then return end
  local C = C_Container
  if not (C and C.GetContainerItemInfo) then return end
  local added = false
  for _, bag in ipairs(liveBags()) do
    local n = C.GetContainerNumSlots and (C.GetContainerNumSlots(bag) or 0) or 0
    for slot = 1, n do
      local info = C.GetContainerItemInfo(bag, slot)
      if info and info.itemID and info.hasNoValue then
        local key = slotKey(bag, slot, info)
        if not refundBaseline[key] and not refundChecked[key] and not refundWatch[key]
           and not self:Refundable(bag, slot) then
          refundWatch[key] = { bag = bag, slot = slot, id = info.itemID, left = REFUND_TRIES }
          added = true
        end
      end
    end
  end
  if added and not refundTicker and C_Timer and C_Timer.NewTicker then
    refundTicker = C_Timer.NewTicker(0.05, refundTick)
  end
end

-- A repair-only NPC -- the summoned Auto-Hammer, Blingtron, Reaves and the like -- still fires
-- MERCHANT_SHOW, so open alone does not mean the merchant buys. There is no direct "can buy" flag,
-- but such a bot carries no wares: a stall with nothing for sale never buys, while any merchant that
-- takes items always stocks some. So an empty shelf under an open merchant is the repair-only tell,
-- and a sale is only attempted when the shelf holds something. Guarded so a nil API never throws.
function Vendor:CanBuy()
  if not open then return false end
  local n = GetMerchantNumItems and GetMerchantNumItems() or 0
  return (tonumber(n) or 0) > 0
end

local function finish()
  if not run then return end
  local stuck = 0
  for _ in pairs(run.dead or {}) do stuck = stuck + 1 end
  run = nil
  pump:Hide()
  -- A mark still waiting on a piece that has not landed keeps the watch: the bag update that lands it
  -- is what takes the mark off, and it can arrive after the run itself is over.
  if not next(pending) then ev:UnregisterEvent("BAG_UPDATE_DELAYED") end
  if stuck > 0 then
    print("|cffd9a85fWarpee|r |cffffffff" .. ns.LN("%d items could not be sold and stayed in the bags", stuck) .. "|r")
  end
  if open then Vendor:Repair() end
end

-- Hand back the marks whose piece has really gone. The slot is the witness: one still holding the same
-- item was refused or has not landed yet, so its mark stands and the next pass tries it again. Tied to
-- the bag update rather than to a pass, because the landing is what fires it and the run may already
-- be over by then.
local function settleMarks()
  if not next(pending) then return end
  local gone
  for k, e in pairs(pending) do
    local now = C_Container.GetContainerItemInfo(e.bag, e.slot)
    if not (now and now.itemID == e.id) then
      gone = gone or {}
      gone[#gone + 1] = e.mark
      pending[k] = nil
    end
  end
  if gone then dropMarks(gone) end
  if not (run or next(pending)) then ev:UnregisterEvent("BAG_UPDATE_DELAYED") end
end

local function sendOne(it)
  -- UseContainerItem sells while a merchant is open and uses the item when one is
  -- not. Using is protected, so without this guard a run that outlives the window
  -- would report the addon for calling a forbidden function.
  if not (open and MerchantFrame and MerchantFrame:IsShown()) then return false end
  -- The same call from inside combat, or with the cursor carrying anything, is refused
  -- the same way and poisons every container until a reload. A pull while shopping, an
  -- item held on the cursor or an enchant waiting for its target all land here, so any
  -- of them stops the pass and the next one picks the item up again. An item on the
  -- cursor is what CursorHasItem reports; a spell or an enchant that has not picked its
  -- target yet leaves the cursor empty, and only GetCursorInfo and ItemTargeting see it.
  -- The second return says the call was never made, which is not the same as an item the
  -- merchant refused: the pump counts a pass of refusals, but not a pass of these.
  if InCombatLockdown() or CursorHasItem() or GetCursorInfo() or ns.ItemTargeting() then
    return false, true
  end
  local key = ("%d:%d:%d"):format(it.id or 0, it.bag, it.slot)
  local n = run.tries[key] or 0
  if n >= MAX_TRIES then
    run.dead[key] = true
    return false
  end
  local now = C_Container.GetContainerItemInfo(it.bag, it.slot)
  if not (now and not now.isLocked and now.itemID == it.id) then return false end
  run.tries[key] = n + 1
  C_Container.UseContainerItem(it.bag, it.slot)
  if it.mark then
    pending[key] = { bag = it.bag, slot = it.slot, id = it.id, mark = it.mark }
    ev:RegisterEvent("BAG_UPDATE_DELAYED")
  end
  return true
end

pump:SetScript("OnUpdate", function(self)
  if not (run and run.queue) then self:Hide(); return end
  local held = false
  while run.qi <= #run.queue and run.qsent < Vendor.batch do
    local it = run.queue[run.qi]
    run.qi = run.qi + 1
    local ok, blocked = sendOne(it)
    if ok then run.qsent = run.qsent + 1
    elseif blocked then held = true end
  end
  local sent = run.qsent
  run.queue, run.qi, run.qsent = nil, nil, nil
  self:Hide()
  if sent == 0 and not held then
    -- Four passes that reached the merchant and sold nothing end the run. A pass that never
    -- reached it is not one of them, and counting it ended the whole run on a raid pull.
    run.idle = (run.idle or 0) + 1
    if run.idle >= 4 then finish(); return end
  elseif sent > 0 then
    run.idle = 0
  end
  local mark = gen
  C_Timer.After(1, function()
    if run and gen == mark then Vendor:Pass() end
  end)
end)

function Vendor:Pass()
  gen = gen + 1
  local mark = gen
  if not open then finish(); return end
  settleMarks()
  -- Nothing is queued while the call would be refused. A pull that starts mid-sale, an item
  -- held on the cursor or a spell waiting for its target is not this run failing, so the pass
  -- is not counted against the sixty it is allowed and the timer simply comes back. Counting
  -- them ended the run after a minute of combat with the junk still unsold and no word about it.
  if InCombatLockdown() or CursorHasItem() or GetCursorInfo() or ns.ItemTargeting() then
    C_Timer.After(1, function()
      if run and gen == mark then Vendor:Pass() end
    end)
    return
  end
  local list = self:Scan(run and run.junk)
  local count = #list
  if not run then
    run = { passes = 0, tries = {}, dead = {} }
  end
  if count == 0 then finish(); return end
  run.passes = run.passes + 1
  if run.passes > 60 then finish(); return end
  ev:RegisterEvent("BAG_UPDATE_DELAYED")
  run.queue, run.qi, run.qsent = list, 1, 0
  pump:Show()
end

function Vendor:Sell(junkOnly)
  if not open or run or not self:CanBuy() then return end
  run = { passes = 0, tries = {}, dead = {}, junk = junkOnly and true or false }
  self:Pass()
end

local function repairCost()
  if not (CanMerchantRepair and CanMerchantRepair()) then return 0 end
  if not GetRepairAllCost then return 0 end
  local cost, can = GetRepairAllCost()
  if not can then return 0 end
  return tonumber(cost) or 0
end

function Vendor:Repair()
  if not (WarpeeDB and WarpeeDB.vendorRepair) then return end
  if not RepairAllItems then return end
  if self.repaired then return end
  local cost = repairCost()
  if cost <= 0 then return end
  local mode = WarpeeDB.vendorRepairBy or "player"
  local guild = false
  if mode ~= "player" and CanGuildBankRepair and CanGuildBankRepair() then
    local limit = GetGuildBankWithdrawMoney and GetGuildBankWithdrawMoney() or 0
    guild = (limit == -1 or (tonumber(limit) or 0) >= cost)
  end
  local by
  if guild then
    by = L["guild funds"]
  elseif mode ~= "guild" and GetMoney() >= cost then
    by = L["your gold"]
  end
  if not by then return end
  RepairAllItems(guild)
  self.repaired = true
  -- The whole bill, not its gold: a repair on Forever is a handful of silver, and a line that wrote the
  -- gold figure alone said "repaired for 0" for a cost the player had paid. FormatMoney drops the coins
  -- that are zero, so a bill under a gold piece reads as the silver and copper that were spent.
  print("|cffd9a85fWarpee|r |cffffffff" .. (L["repaired for %s from %s"])
        :format(ns.FormatMoney(cost, false, nil, true), by) .. "|r")
end
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_CLOSED")
pcall(ev.RegisterEvent, ev, "MERCHANT_UPDATE")
pcall(ev.RegisterEvent, ev, "MERCHANT_CONFIRM_TRADE_TIMER_REMOVAL")
pcall(ev.RegisterEvent, ev, "PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event)
  if event == "MERCHANT_SHOW" then
    open = true
    refundChecked = {}
    stopRefundWatch()
    snapshotRefunds()
    Vendor.repaired = nil
    if ns.Bags then ns.Bags:VendorState() end
    C_Timer.After(0.3, function()
      if not open then return end
      Vendor:Repair()
      if WarpeeDB and WarpeeDB.vendorAuto then
        Vendor:Sell()
      elseif (WarpeeDB and WarpeeDB.vendorGrey ~= false) or Vendor:HasSells() then
        -- The marked pieces are an explicit order, so they start a run even with the gray rule off.
        -- Asked for alone, a junk run takes just them: the rules are off in that mode, and a mark
        -- overrides the junk-only filters anyway. A repair-only stall never gets here, since Sell
        -- itself refuses unless CanBuy.
        Vendor:Sell(true)
      end
    end)
  elseif event == "MERCHANT_CLOSED" then
    open = false
    stopRefundWatch()
    Vendor.repaired = nil
    settleMarks()
    finish()
    -- A stall going away can only take its refusals with it, so the edge is told which way it points and the
    -- greyed cells are the only ones asked again. The bags are still up here: Core closes them on the
    -- interaction hide that follows, so a full pass was repainting a window about to disappear.
    if ns.Bags then ns.Bags:VendorState("vendorClosed") end
  elseif event == "MERCHANT_UPDATE" then
    -- Any vendor transaction, a purchase included, updates the shelf and the slot's purchase record. Give
    -- the client the frame to finish writing the record, then re-ask the cells the merchant had greyed.
    if open then
      C_Timer.After(0, function()
        if open then Vendor:RecheckBlocked() end
      end)
    end
  elseif event == "PLAYER_ENTERING_WORLD" then
    -- The world is up and the bags read true: the moment the folded-in gear locks can be moved onto
    -- the copies the player is carrying.
    Vendor:ResolveMarks()
  elseif event == "BAG_UPDATE_DELAYED" then
    settleMarks()
    if run and not run.queue then Vendor:Pass() end
  elseif event == "MERCHANT_CONFIRM_TRADE_TIMER_REMOVAL" then
    if run then
      if StaticPopup_Hide then StaticPopup_Hide("CONFIRM_MERCHANT_TRADE_TIMER_REMOVAL") end
      if CursorHasItem and CursorHasItem() then ClearCursor() end
    end
  end
end)
