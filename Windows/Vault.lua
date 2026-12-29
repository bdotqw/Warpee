local addonName, ns = ...

local Vault = {}
ns.Vault = Vault

local ownerKey
local boxCache = {}
local countCache = {}
local gearByLink = {}
local idByLink = {}
local lastMode, lastBag, lastSlots
local migrated

local FIELD = { bank = "bank", bags = "inv" }
local KEEP = { bags = "keepBags", bank = "keepBank", warband = "keepWarband" }

-- Gold keeps its own store, apart from the snapshots: a toggle switched off, a snapshot never taken
-- or a deleted one must not cost a number. The old copy sat in the character record, so the first
-- read moves it across once and clears the field.
local GOLD_VERSION = 1

local function goldStore()
  if not WarpeeDB then return nil end
  local g = WarpeeDB.gold
  if not g then g = {}; WarpeeDB.gold = g end
  g.chars = g.chars or {}
  if (g.v or 0) < GOLD_VERSION then
    local v = WarpeeDB.vault
    if v then
      for key, c in pairs(v.chars or {}) do
        if type(c) == "table" and c.money then
          if not g.chars[key] then g.chars[key] = { m = c.money, class = c.class } end
          c.money = nil
        end
      end
      if type(v.warband) == "table" and v.warband.money then
        if g.warband == nil then g.warband = v.warband.money end
        v.warband.money = nil
      end
    end
    g.v = GOLD_VERSION
  end
  return g
end

local function hasBags(box)
  return (box and box.bags and next(box.bags)) and true or false
end

local function store()
  if not WarpeeDB then return nil end
  local v = WarpeeDB.vault
  if not v then v = {}; WarpeeDB.vault = v end
  v.chars = v.chars or {}
  v.warband = v.warband or {}
  v.hidden = v.hidden or {}
  if not migrated then
    for _, c in pairs(v.chars) do
      if type(c) == "table" and c.bags and not c.bank then
        c.bank = { bags = c.bags, at = c.at }
        c.bags, c.at = nil, nil
      end
    end
    if ns.IsPlayerBag then
      for _, c in pairs(v.chars) do
        if type(c) == "table" and type(c.inv) == "table" and type(c.inv.bags) == "table" then
          for bag in pairs(c.inv.bags) do
            if not ns.IsPlayerBag(bag) then c.inv.bags[bag] = nil end
          end
        end
      end
    end
    migrated = true
  end
  return v
end

-- Forever gives a character two names: UnitName returns the first as its first value and the
-- surname as its second, where retail puts the realm. The key stays first name and realm -- that
-- is the spelling every save already uses -- and the surname is kept beside the class for the
-- lists that show a character in full. On retail the second value is a realm, so it is not read.
-- The surname can only be read on that character's own login, so an entry saved before this
-- field existed shows its first name alone until that character is next captured.
local function surnameNow()
  if not ns.IsForever or not UnitName then return nil end
  local _, surname = UnitName("player")
  if type(surname) == "string" and surname ~= "" then return surname end
end

function Vault:Owner()
  if ownerKey then return ownerKey end
  local name = UnitName("player")
  if not name then return nil end
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName()
  ownerKey = name .. "-" .. (realm or "?")
  return ownerKey
end

-- A row's name as the picker and the settings list read it: both parts in Forever, the one name
-- everywhere else. The bags' own tag keeps reading e.name, so the window stays first-name-only.
function Vault:FullName(e)
  if not e then return nil end
  local surname = e.surname
  if e.key == self:Owner() then surname = surnameNow() or surname end
  if surname and surname ~= "" then return e.name .. " " .. surname end
  return e.name
end

-- The two link tables are answers about the link itself -- its item id and whether it is gear -- and no
-- capture can change them; wiping them made the first hover after every bag update match every stored
-- hyperlink of every character again.
local function invalidate()
  wipe(boxCache)
  wipe(countCache)
  lastMode, lastBag, lastSlots = nil, nil, nil
end

-- The item counts alone, for the case that moves them without moving anything else: a bag
-- update on our own character. Rebuilding the box or the anchor memos with it would throw
-- away answers that do not come from live container state.
function Vault:Stale()
  wipe(countCache)
end

Vault.view = { bank = nil, bags = nil }

function Vault:ViewKey(mode)
  return self.view[mode] or self:Owner()
end

function Vault:SetView(mode, key)
  if key == "" then key = nil end
  if key == self:Owner() then key = nil end
  if self.view[mode] == key then return false end
  self.view[mode] = key
  invalidate()
  return true
end

function Vault:Hidden(key)
  local v = store()
  return (v and v.hidden[key]) and true or false
end

function Vault:SetHidden(key, on)
  local v = store()
  if not v then return end
  v.hidden[key] = on and true or nil
end

function Vault:Delete(key)
  local v = store()
  if not (v and key and v.chars[key]) then return false end
  v.chars[key] = nil
  v.hidden[key] = nil
  for mode, k in pairs(self.view) do
    if k == key then self.view[mode] = nil end
  end
  invalidate()
  return true
end

function Vault:DropWarband()
  local v = store()
  if not (v and hasBags(v.warband)) then return false end
  v.warband = {}
  invalidate()
  return true
end

function Vault:Keeps(mode)
  local key = KEEP[mode]
  if not (key and WarpeeDB) then return true end
  return WarpeeDB[key] ~= false
end

function Vault:Saved(mode)
  local v = store()
  if not v then return false end
  if mode == "warband" then return hasBags(v.warband) end
  local f = FIELD[mode] or "bank"
  for _, c in pairs(v.chars) do
    if type(c) == "table" and hasBags(c[f]) then return true end
  end
  return false
end

local function charSub(v, key, mode, create)
  local c = v.chars[key]
  if not c and create then c = {}; v.chars[key] = c end
  if not c then return nil, nil end
  local f = FIELD[mode] or "bank"
  local sub = c[f]
  if not sub and create then sub = {}; c[f] = sub end
  return sub, c
end

function Vault:Box(mode)
  local hit = boxCache[mode]
  if hit then return hit end
  local v = store()
  if not v then return nil end
  local box
  if mode == "warband" then
    box = v.warband
  else
    local key = self:ViewKey(mode)
    if key then box = (charSub(v, key, mode)) end
  end
  if box then boxCache[mode] = box end
  return box
end

function Vault:SetTabs(mode, tabs)
  if not tabs then return end
  local box = self:OwnerBox(mode, true)
  if not box then return end
  box.tabs = box.tabs or {}
  for bag, m in pairs(tabs) do
    if m and (m.name or m.icon) then box.tabs[bag] = { name = m.name, icon = m.icon } end
  end
end

function Vault:TabMeta(mode, bag)
  local box = self:Box(mode)
  return box and box.tabs and box.tabs[bag] or nil
end

function Vault:OwnerBox(mode, create)
  local v = store()
  if not v then return nil end
  if mode == "warband" then return v.warband end
  local key = self:Owner()
  if not key then return nil end
  return (charSub(v, key, mode, create))
end

-- How a realm is named in a heading. Forever spells its realms after the run they answer, in a
-- run-prefixed form -- CAMWOWEU4REALM2PVP, CAMWOWEU4REALM10RP, CAMWOWEU5REALM9RPPVP -- and the middle
-- figures mean nothing without the client's realm table. A player picks a character by the run he plays
-- on, so the heading carries the tail alone, and the one run that spells two words together gets its gap
-- back because "RPPVP" reads as a single word at heading size. A realm spelled any other way -- retail,
-- or a name a later client brings -- is returned whole. Display only: every key built from a realm keeps
-- the client's spelling.
function ns.ShortRealm(realm)
  if type(realm) ~= "string" then return realm end
  local tail = realm:upper():match("^CAMWOWEU%d+REALM%d+(%u+)$")
  if not tail then return realm end
  if tail == "RPPVP" then return "RP PVP" end
  return tail
end

local function byRealmName(a, b)
  local ra, rb = (a.realm or ""):lower(), (b.realm or ""):lower()
  if ra ~= rb then return ra < rb end
  return a.name:lower() < b.name:lower()
end

function Vault:Chars(includeHidden, mode)
  local v = store()
  if not v then return {} end
  local f = mode and (FIELD[mode] or "bank") or nil
  local out = {}
  for key, c in pairs(v.chars) do
    local keep = type(c) == "table"
      and (f and hasBags(c[f]) or (not f and (c.bank or c.inv)))
    if keep then
      local hidden = v.hidden[key] and true or false
      if includeHidden or not hidden then
        local name, realm = key:match("^(.-)%-(.*)$")
        local surname = c.surname
        if key == self:Owner() then surname = surnameNow() or surname end
        out[#out + 1] = { key = key, name = name or key, surname = surname, realm = realm, class = c.class,
                          at = (c.bank and c.bank.at) or (c.inv and c.inv.at), hidden = hidden }
      end
    end
  end
  table.sort(out, byRealmName)
  return out
end

-- How many characters other than this one have something saved for the mode. Only the count is wanted,
-- and the list behind it costs a table, a name split and a sort per character: asked from here it is read
-- straight off the records. The filter is the one Vault:Chars applies with includeHidden (hidden characters
-- are counted, as they always were; whether they are listed is the picker's business, not this number's).
-- Bags:BrowseState paid the list on every pass that carries it -- the end of every layout and
-- every window close -- for two counts.
function Vault:Others(mode)
  local v = store()
  if not v then return 0 end
  local own = self:Owner()
  local f = mode and (FIELD[mode] or "bank") or nil
  local n = 0
  for key, c in pairs(v.chars) do
    if key ~= own and type(c) == "table" then
      local keep
      if f then keep = hasBags(c[f]) else keep = (c.bank or c.inv) end
      if keep then n = n + 1 end
    end
  end
  return n
end

function Vault:WithOwner(list)
  local key = self:Owner()
  if not key then return list end
  local found = false
  for _, e in ipairs(list) do
    if e.key == key then found = true; break end
  end
  if not found then
    local name, realm = key:match("^(.-)%-(.*)$")
    local _, class = UnitClass("player")
    list[#list + 1] = { key = key, name = name or key, surname = surnameNow(), realm = realm, class = class }
  end
  table.sort(list, function(a, b)
    if (a.key == key) ~= (b.key == key) then return a.key == key end
    return byRealmName(a, b)
  end)
  return list
end

local function bankTypeFor(mode)
  if not (Enum and Enum.BankType) then return nil end
  return (mode == "warband") and Enum.BankType.Account or Enum.BankType.Character
end

local function readable(mode)
  if mode == "bags" then return true end
  local bt = bankTypeFor(mode)
  if not bt then return false end
  if C_Bank and C_Bank.CanViewBank then
    local ok, can = pcall(C_Bank.CanViewBank, bt)
    if ok and can == false then return false end
  end
  return true
end

local scanLoc
-- The character level the records standing in the save were built at. A slot record is handed on from one
-- capture to the next (see packSlot), and the one thing about a piece of gear that moves without its link
-- moving is the level an heirloom reads at: a level gained since the last capture makes every saved record
-- suspect, so one capture builds them afresh and the ones after it reuse again.
local capLevel
local function gearFacts(bag, slot, bound)
  if not scanLoc then
    scanLoc = ItemLocation:CreateFromBagAndSlot(bag, slot)
  else
    scanLoc:SetBagAndSlot(bag, slot)
  end
  if not C_Item.DoesItemExist(scanLoc) then return nil end
  local wue = not bound and C_Item.IsBoundToAccountUntilEquip
              and C_Item.IsBoundToAccountUntilEquip(scanLoc) or nil
  return C_Item.GetCurrentItemLevel(scanLoc), wue
end

local function isGear(link)
  local hit = gearByLink[link]
  if hit ~= nil then return hit end
  local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(link)
  hit = (classID == Enum.ItemClass.Armor or classID == Enum.ItemClass.Weapon)
  gearByLink[link] = hit
  return hit
end

local function packSlot(bag, slot, info, prev)
  -- A slot the last capture read and this one reads the same way keeps the record it already has. What
  -- a fresh record costs is the item level, asked of the client once per piece of gear -- the capture's
  -- only per-piece call that is not a field off the container info -- and a window opened, closed and
  -- opened again asks for the very slots it read a moment ago. The four fields below are everything the
  -- rest of a record is a function of, so a link that did not move, a stack that did not grow, a quality
  -- that did not change and a bind that did not happen mean the rest of it stands too. The record is not
  -- written to after it is built (the readers take it as it lies), so the saved one can be handed on.
  -- The capture no longer files a verdict. "Can this character use it" is a question about whoever is looking
  -- at the grid, answered from the item's own facts each time (ns.SnapshotCanUse), so nothing here can go
  -- stale: a refusal written down at level 20 is a lie at 50. Records captured earlier still carry the field;
  -- no reader asks for it, and the next capture of those slots simply does not write it.
  if prev and prev.l == info.hyperlink and prev.c == info.stackCount and prev.q == info.quality
     and (prev.b or false) == (info.isBound and true or false) then
    return prev
  end
  local d = { c = info.stackCount, q = info.quality, l = info.hyperlink }
  if info.isBound then d.b = true end
  -- The warbound flag is written for every piece of gear, false included. "No w at all" has
  -- to keep meaning "written before the flag existed", and a reader can only tell those two
  -- apart while a fresh record always carries the key.
  if d.l and isGear(d.l) then
    local lvl, wue = gearFacts(bag, slot, info.isBound)
    d.v, d.w = lvl, wue and true or false
  end
  return d
end

-- The client's own name for the bag holding these slots, asked once at capture: a snapshot has no
-- live containers to ask later, and the viewer's own bags would name another character's blocks wrong.
-- An empty slot answers with nothing, and the caption falls back to numbering that block as before.
local function bagLabel(bag)
  local C = C_Container
  if C and C.GetBagName then
    local ok, name = pcall(C.GetBagName, bag)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  return nil
end

-- The bag's own item id next to its name: GetItemInfo reads it back in the viewer's language, so a
-- snapshot survives a language switch. A slot with no item answers with nothing, and entries written
-- before ids were recorded simply carry none.
local function bagID(bag)
  local C = C_Container
  if C and C.GetContainerItemID then
    local ok, id = pcall(C.GetContainerItemID, bag)
    id = ok and tonumber(id) or nil
    if id and id > 0 then return id end
  end
  return nil
end

local function scanBag(bag, prev)
  local num = C_Container.GetContainerNumSlots(bag) or 0
  if num <= 0 then return nil end
  local infoOf = ns.ContainerInfo or C_Container.GetContainerItemInfo
  local slots, used = {}, 0
  -- The records of the same slots from the last capture of this bag, and only while the bag answers the
  -- same size: a slot number means a different place in a bag that grew or shrank, so nothing in the old
  -- record can be trusted for it.
  local old = (prev and prev.n == num) and prev.slots or nil
  for slot = 1, num do
    local info = infoOf(bag, slot)
    if info then
      slots[slot] = packSlot(bag, slot, info, old and old[slot])
      used = used + 1
    end
  end
  return { n = num, used = used, slots = slots, name = bagLabel(bag), id = bagID(bag) }
end

function Vault:Sections(mode)
  if mode == "bags" then
    local ids = {}
    for _, b in ipairs(ns.playerBags) do ids[#ids + 1] = b end
    if ns.reagentBag then ids[#ids + 1] = ns.reagentBag end
    return { { ids = ids } }
  end
  if ns.Bank and ns.Bank.Sections then return ns.Bank:Sections(mode) end
  return {}
end

local function stampClass(mode)
  if mode == "warband" then return end
  local v = store()
  local key = v and ns.Vault:Owner()
  local c = key and v.chars[key]
  if not c then return end
  local _, class = UnitClass("player")
  if class then c.class = class end
  local surname = surnameNow()
  if surname then c.surname = surname end
end

-- The warband coins are readable only while the account bank is in reach. A missed read must never
-- wipe a kept number, so a zero lands only with the bank open.
local function accountBankOpen()
  if not (C_Bank and C_Bank.CanViewBank and Enum and Enum.BankType) then return false end
  local ok, can = pcall(C_Bank.CanViewBank, Enum.BankType.Account)
  return (ok and can) and true or false
end

-- The one place gold is written: a snapshot asks for the coins, this store keeps them. It is called
-- from the middle of a session only, never from login or logout: at both ends of it the money reads as
-- 0 while the client is loading the character or already tearing it down, and one such read was enough
-- to write a zero over every character's remembered gold.
function Vault:StampGold()
  local g = goldStore()
  if not g then return end
  self:StampGoldChar(g)
  if C_Bank and C_Bank.FetchDepositedMoney and Enum and Enum.BankType then
    local ok, v = pcall(C_Bank.FetchDepositedMoney, Enum.BankType.Account)
    if ok and type(v) == "number" and (v > 0 or accountBankOpen()) then
      g.warband = v
      g.warbandAt = time()
    end
  end
end

-- The character half of a stamp, split out so a wipe can re-seed the list with this character's purse
-- without pulling the warband number back in from FetchDepositedMoney's cache.
function Vault:StampGoldChar(g)
  g = g or goldStore()
  if not g then return end
  local key = self:Owner()
  if not key then return end
  local row = g.chars[key]
  if not row then row = {}; g.chars[key] = row end
  local m = GetMoney()
  if m then row.m = m end
  local _, class = UnitClass("player")
  if class then row.class = class end
  row.at = time()
end

-- A sale, a loot and a repair each fire PLAYER_MONEY, so only the last timer writes.
local goldGen = 0
function Vault:QueueGold(delay)
  goldGen = goldGen + 1
  local gen = goldGen
  C_Timer.After(delay or 2, function()
    if goldGen ~= gen then return end
    Vault:StampGold()
  end)
end

function Vault:WarbandMoney()
  local g = goldStore()
  return g and g.warband or nil
end

-- The gold a given character has, for the money corner when a snapshot is open: the own character reads
-- live, another character reads the remembered number. nil means nothing is kept for them -- the purse was
-- wiped or never recorded -- which the window draws as a dash rather than falling back to the viewer's own
-- gold, so a snapshot never shows the wrong character's money.
function Vault:CharGold(key)
  if not key or key == self:Owner() then return GetMoney() end
  local g = goldStore()
  local c = g and g.chars[key]
  return (type(c) == "table" and c.m) or nil
end

-- Whether anything is kept in the gold store at all: a character with a number, or the warband purse.
-- The settings page shows the gold row only when there is something to show or clear.
function Vault:HasGold()
  local g = goldStore()
  if not g then return false end
  if g.warband then return true end
  for _, c in pairs(g.chars) do
    if type(c) == "table" and c.m then return true end
  end
  return false
end

-- Throw away every remembered purse at once, then re-seed only this character so the list is not left
-- empty: the gold is kept apart from the snapshots, so this clears only gold and leaves bags and bank
-- saves alone. Only the character's own purse is written back, never the warband -- a plain StampGold
-- would pull the warband number straight back out of FetchDepositedMoney's cache and the wipe would not
-- clear it. The current character reads back in as the single entry, the natural result of a wipe online.
function Vault:WipeGold()
  if not WarpeeDB then return false end
  WarpeeDB.gold = nil
  self:StampGoldChar()
  return true
end


-- A pattern match and a short string per stored slot, over every character's bags and bank
-- plus the warband: one hover that misses the count cache walked thousands of records and
-- matched every hyperlink on the way. The answer for a link never changes, so it is kept for
-- the session and not emptied with the count cache.
local function linkID(link)
  if not link then return nil end
  local id = idByLink[link]
  if id ~= nil then return id or nil end
  id = tonumber(link:match("item:(%d+)"))
  idByLink[link] = id or false
  return id
end

-- A count per item over one saved container, built on first ask and kept while its bag map lives. Stored
-- boxes are replaced whole on a full capture, so a new box gets a new index by itself; an in-place touch
-- clears its entry at the write (see Capture's single-bag path). A hover for one item no longer walks every
-- stored slot of every character, and the next hover for another item is one lookup per character.
local boxIndex = setmetatable({}, { __mode = "k" })
local function dropCountIndex(sub)
  if sub and sub.bags then boxIndex[sub.bags] = nil end
end

-- A bag touched in place: its old entry's stacks come off the remembered index and the new entry's go on,
-- so the boxes beside it keep their index instead of every hover rebuilding them.
local function countEntry(idx, entry, sign)
  local slots = entry and entry.slots
  if not slots then return end
  for _, d in pairs(slots) do
    local id = d.l and linkID(d.l)
    if id then
      local n = (idx[id] or 0) + sign * (d.c or 1)
      if n > 0 then idx[id] = n else idx[id] = nil end
    end
  end
end

local function countIn(sub, itemID)
  if not (sub and sub.bags) then return 0 end
  local idx = boxIndex[sub.bags]
  if not idx then
    idx = {}
    for _, entry in pairs(sub.bags) do
      local slots = entry and entry.slots
      if slots then
        for _, d in pairs(slots) do
          local id = d.l and linkID(d.l)
          if id then idx[id] = (idx[id] or 0) + (d.c or 1) end
        end
      end
    end
    boxIndex[sub.bags] = idx
  end
  return idx[itemID] or 0
end

function Vault:ItemCounts(itemID)
  itemID = tonumber(itemID)
  if not itemID then return {}, 0, 0 end
  local hit = countCache[itemID]
  if hit then return hit.list, hit.warband, hit.total end
  local v = store()
  local list, total, wb = {}, 0, 0
  if v then
    local ownKey = self:Owner()
    -- C_Item.GetItemCount, never the bare global: 12.1.5 removed the shim behind GetItemCount, and a nil
    -- here would send every character -- the own one included -- back to its stored copy, which is the
    -- staleness this live read exists to avoid.
    local live = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(itemID) or nil
    local seen = false
    for key, c in pairs(v.chars) do
      if type(c) == "table" then
        -- The live count stands in for our own bags, so their stored copy is not read: the
        -- walk over it was thrown away every time this ran with C_Item.GetItemCount available.
        local own = (key == ownKey)
        local bags = (own and live ~= nil) and live or countIn(c.inv, itemID)
        local bank = countIn(c.bank, itemID)
        if own then seen = true end
        local sum = bags + bank
        if sum > 0 then
          list[#list + 1] = { key = key, name = key:match("^(.-)%-") or key, class = c.class,
                              bags = bags, bank = bank, total = sum }
          total = total + sum
        end
      end
    end
    if not seen and ownKey and live and live > 0 then
      local _, class = UnitClass("player")
      list[#list + 1] = { key = ownKey, name = ownKey:match("^(.-)%-") or ownKey, class = class,
                          bags = live, bank = 0, total = live }
      total = total + live
    end
    wb = countIn(v.warband, itemID)
    total = total + wb
  end
  table.sort(list, function(a, b)
    if a.total ~= b.total then return a.total > b.total end
    return a.name:lower() < b.name:lower()
  end)
  countCache[itemID] = { list = list, warband = wb, total = total }
  return list, wb, total
end

function Vault:MoneyList()
  local g = goldStore()
  local out, total = {}, 0
  local ownKey = self:Owner()
  local seen = false
  if g then
    for key, c in pairs(g.chars) do
      if type(c) == "table" then
        local own = (key == ownKey)
        local m = own and GetMoney() or c.m
        if own then seen = true end
        -- A character whose purse is empty is listed as an empty purse. The number being 0 is a fact
        -- the player asked to have remembered; dropping the row read as the character never having been
        -- recorded at all, which is how a visited alt went missing from the list.
        if m then
          out[#out + 1] = { key = key, name = key:match("^(.-)%-") or key,
                            class = c.class, money = m, own = own }
          total = total + m
        end
      end
    end
  end
  if not seen and ownKey then
    local m = GetMoney()
    if m then
      local _, class = UnitClass("player")
      out[#out + 1] = { key = ownKey, name = ownKey:match("^(.-)%-") or ownKey,
                        class = class, money = m, own = true }
      total = total + m
    end
  end
  table.sort(out, function(a, b)
    if a.money ~= b.money then return a.money > b.money end
    return a.name:lower() < b.name:lower()
  end)
  return out, total
end

function Vault:Capture(mode, only)
  if not (WarpeeDB and readable(mode) and self:Keeps(mode)) then return false end
  local lvl = UnitLevel and UnitLevel("player")
  local keep = (lvl == capLevel)
  if not keep then capLevel = lvl end
  local box = only and self:OwnerBox(mode) or nil
  if only and not (box and box.bags) then only = nil end

  if only then
    local allow = {}
    for _, sec in ipairs(self:Sections(mode)) do
      for _, bag in ipairs(sec.ids) do allow[bag] = true end
    end
    local touched = false
    for bag in pairs(only) do
      if allow[bag] then
        local old = box.bags[bag]
        local entry = scanBag(bag, keep and box.bags[bag] or nil)
        if entry then
          local idx = boxIndex[box.bags]
          if idx then countEntry(idx, old, -1); countEntry(idx, entry, 1) end
          box.bags[bag] = entry; touched = true
        end
      end
    end
    if not touched then return false end
    box.at = time()
    stampClass(mode)
    self:StampGold()
    invalidate()
    return true
  end

  -- The save the last capture left, read for the slot records it can hand on (see packSlot). Owned slots
  -- only, and only the ones this pass reads again: a box that never held a bag of this size answers
  -- nothing and every slot is built fresh, exactly as before.
  local old = keep and self:OwnerBox(mode) or nil
  local oldBags = old and old.bags
  local bags, any = {}, false
  for _, sec in ipairs(self:Sections(mode)) do
    for _, bag in ipairs(sec.ids) do
      local entry = scanBag(bag, oldBags and oldBags[bag])
      if entry then bags[bag] = entry; any = true end
    end
  end
  if not any then return false end
  box = self:OwnerBox(mode, true)
  if not box then return false end
  box.at = time()
  box.bags = bags
  stampClass(mode)
  self:StampGold()
  invalidate()
  return true
end

function Vault:Bag(mode, bag)
  local box = self:Box(mode)
  return box and box.bags and box.bags[bag] or nil
end

function Vault:Count(mode, bag)
  local entry = self:Bag(mode, bag)
  return entry and entry.n or 0
end

function Vault:Used(mode, bag)
  local entry = self:Bag(mode, bag)
  return entry and entry.used or 0
end

-- The class of the character a snapshot is showing, and the mode of the record lookup that just ran. Both
-- exist for one reader: a record without its own verdict is answered from the armour type and the owner's
-- class (see ns.SnapshotCanUse), which needs to know whose bags these are. Slot keeps the mode, and every
-- paint is preceded by the Slot call that found the record.
function Vault:ViewClass(mode)
  local key = mode and self:ViewKey(mode)
  if not key then return nil end
  local v = store()
  local c = v and v.chars[key]
  return c and c.class or nil
end

function Vault:LastMode()
  return lastMode
end

-- The owner's level is not stored: the ring weighs a required level against the character logged in, so
-- there is nothing to read here.

function Vault:Slot(mode, bag, slot)
  if lastMode ~= mode or lastBag ~= bag then
    local entry = self:Bag(mode, bag)
    lastMode, lastBag, lastSlots = mode, bag, entry and entry.slots or nil
  end
  return lastSlots and lastSlots[slot] or nil
end
