local addonName, ns = ...
local Theme = ns.Theme
local Bags = ns.Bags
local Layout = ns.Layout

local function idList(names)
  local t = {}
  for _, n in ipairs(names) do
    local id = Enum and Enum.BagIndex and Enum.BagIndex[n]
    if id ~= nil then t[#t + 1] = id end
  end
  return t
end
-- The character bank's containers, probed rather than written out. Six was retail's count when this list
-- was a literal, and a client that keeps more of them -- the one this port is for names nine -- would have
-- had the last three read as no bag at all: their items would be missing from the grid, from the free-slot
-- count and from every move the window makes. Probing stops at the first number the client does not name,
-- so each client gets exactly its own set and neither has to be told which one it is.
local function bankTabs()
  local ids = {}
  if not (Enum and Enum.BagIndex) then return ids end
  for n = 1, 32 do
    local id = Enum.BagIndex["CharacterBankTab_" .. n]
    if id == nil then break end
    ids[#ids + 1] = id
  end
  return ids
end
local CHAR_TABS = bankTabs()
local LEGACY_BANK = idList({ "Bank", "BankBag_1", "BankBag_2", "BankBag_3", "BankBag_4",
                             "BankBag_5", "BankBag_6", "BankBag_7" })
local BANK_TABS_MODE = #CHAR_TABS > 0
local BANK_MAIN = BANK_TABS_MODE and CHAR_TABS or LEGACY_BANK
local WARBAND   = idList({ "AccountBankTab_1", "AccountBankTab_2", "AccountBankTab_3",
                           "AccountBankTab_4", "AccountBankTab_5" })

local PAD, DIV = 10, 22
-- How often the in-place repaint between the wide-spaced passes of a run may run, at most. The passes
-- themselves are the window-sized cost a run is spaced out of (Cats.RUN_GAP); this is the cheap look
-- between them, and 0.25 s keeps a burst of changes from repainting the window on every one.
local TOUCH_GAP = 0.25
-- Air a captioned block needs over its own cells. The split gap widens to meet it, so a tab you named
-- tighter than the caption cannot leave the name sitting on the row above. Read off the bags' own export
-- rather than written a second time: the gap sliders' floor comes from that number, and a copy here that
-- drifted would let the panel promise room the bank's grid does not keep.
local CAP_ROOM = ns.CapRoom or 22
local HBTN = 26
local FONT = 15
local HBAND = 32

-- Caption ellipsis and fit are shared with the bags in Theme.lua now (ns.FitLabel / ns.CharStops);
-- the bank had a byte-for-byte copy. Kept as a file local so the call sites read unchanged.
local fitBankLabel = ns.FitLabel

local function applyDensity(size)
  local d = ns.Density(size)
  PAD, DIV, HBTN = d.pad + Theme:ContentPad("side"), d.div, d.hb
  FONT = d.font
  HBAND = d.headerBand
end

-- Dressing a cell is ns.SizeGlyph in Theme.lua now, the same way the caption fit came over (ns.FitLabel):
-- the bank, the bags and the pocket each carried a copy of it. A file local, so the call sites read unchanged.
local sizeGlyph = ns.SizeGlyph
local ROW1_Y = 4
local SEARCH_MIN = 80
local function headerH(base) return math.max(34, base + 16) end
local function footerH(base) return math.max(34, base + 16) end

-- The purse line's inset from the window's right edge, over PAD: at PAD + 4 the amount ran onto the right
-- border, so 12 keeps a further eight clear of it; the bags' own line uses the same inset.
local FOOT_RIGHT = 12

function ns.WarbandActive()
  -- The account bank is switched off in Forever: the enum and its ids are there, the bank behind them is
  -- not, so the window must not offer a tab that opens onto nothing. Every caller already asks this one
  -- question -- the mode picker, the vault capture and the category rules -- so the gate lives here.
  if ns.IsForever then return false end
  return C_Bank ~= nil and C_Bank.FetchPurchasedBankTabData ~= nil and #WARBAND > 0
end

local function bankTypeFor(mode)
  if not (Enum and Enum.BankType) then return nil end
  return (mode == "warband") and Enum.BankType.Account or Enum.BankType.Character
end


local function bankLive(self, bankType)
  if not (self.bankerOpen and bankType) then return false end
  if self.snap then return false end
  if C_Bank and C_Bank.CanViewBank then
    local ok, can = pcall(C_Bank.CanViewBank, bankType)
    if ok and can == false then return false end
  end
  return true
end

-- A bank type can be switched off at the realm, and the game reports that through a reason
-- of its own rather than a failed call: the bank panel asks for it and turns the answer into
-- the prompt it draws over its own grid. The sentence is a plain global, so it arrives in the
-- player's own language and is not ours to translate. Zero is "None", the bank is fine, and the
-- panel's own table skips it the same way.
local BANK_LOCKED = {}
if Enum and Enum.BankLockedReason then
  BANK_LOCKED[Enum.BankLockedReason.NoAccountInventoryLock] = "BANK_LOCKED_REASON_NO_ACCOUNT_INVENTORY_LOCK"
  BANK_LOCKED[Enum.BankLockedReason.BankDisabled] = "BANK_LOCKED_REASON_BANK_DISABLED"
  BANK_LOCKED[Enum.BankLockedReason.BankConversionFailed] = "BANK_LOCKED_REASON_BANK_CONVERSION_FAILED"
end

local function bankLockMessage(bankType)
  if not (bankType and C_Bank and C_Bank.FetchBankLockedReason) then return nil end
  local ok, reason = pcall(C_Bank.FetchBankLockedReason, bankType)
  local name = ok and BANK_LOCKED[reason]
  return name and _G[name] or nil
end

local function purchasableCost(bankType)
  if not (bankType and C_Bank and C_Bank.CanPurchaseBankTab
          and C_Bank.FetchNextPurchasableBankTabData) then return nil end
  local ok, can = pcall(C_Bank.CanPurchaseBankTab, bankType)
  if not ok or not can then return nil end
  if C_Bank.HasMaxBankTabs then
    local okMax, maxed = pcall(C_Bank.HasMaxBankTabs, bankType)
    if okMax and maxed then return nil end
  end
  local okData, data = pcall(C_Bank.FetchNextPurchasableBankTabData, bankType)
  return (okData and data and data.tabCost) or nil
end

local function moneyTransfer(bankType)
  if not bankType then return false end
  if C_Bank and C_Bank.DoesBankTypeSupportMoneyTransfer then
    local ok, yes = pcall(C_Bank.DoesBankTypeSupportMoneyTransfer, bankType)
    if ok then return yes and true or false end
  end
  return bankType == (Enum and Enum.BankType and Enum.BankType.Account)
end

local function tabBags(mode)
  local bt = bankTypeFor(mode)
  if bt and C_Bank and C_Bank.FetchPurchasedBankTabIDs then
    local ok, ids = pcall(C_Bank.FetchPurchasedBankTabIDs, bt)
    if ok and type(ids) == "table" and #ids > 0 then return ids end
  end
  if mode == "warband" then return WARBAND end
  return BANK_MAIN
end

-- What a tab's deposit rules ask about a piece, read off the piece itself: no API answers "would this land
-- in that tab", only what the tab's rules are (depositFlags). So the tab's side is the client's own enum
-- and the piece's side is assembled here -- the same question the game asks of itself before it sorts a
-- piece into a tab. A missing field refuses rather than claims: a tab that cannot be confirmed to want the
-- piece stays at the end of the order, where a piece no tab asked for is going anyway.
local function itemFacts(itemID)
  local f = {}
  if not itemID then return f end
  if C_Item and C_Item.GetItemInfo then
    local ok, info = pcall(function() local t = { C_Item.GetItemInfo(itemID) }; return t end)
    if ok and info then f.quality, f.classID, f.xpac, f.reagent = info[3], info[12], info[15], info[17] end
  end
  if not f.classID and C_Item and C_Item.GetItemInfoInstant then
    local ok, _, _, _, _, _, classID = pcall(C_Item.GetItemInfoInstant, itemID)
    if ok then f.classID = classID end
  end
  return f
end

-- Does a tab whose deposit rules are `flags` claim this piece? ExpansionCurrent/ExpansionLegacy narrow the
-- piece before the kinds are asked, and the kind flags are names of item kinds: a tab that names one takes
-- what it names and nothing else, and a tab that names none is not a claim at all. True is "these rules
-- name the piece", false is "they do not" -- never "this bank would refuse it", which the move's own check
-- answers.
local function flagsClaim(flags, facts)
  local F = Enum and Enum.BagSlotFlags
  local band = bit and bit.band
  flags = tonumber(flags) or 0
  if not (F and band and facts and flags ~= 0) then return false end
  local function named(name) local v = F[name]; return (v and band(flags, v) ~= 0) and true or false end
  local cur = LE_EXPANSION_LEVEL_CURRENT
  if cur then
    if named("ExpansionCurrent") and facts.xpac ~= cur then return false end
    if named("ExpansionLegacy") and facts.xpac == cur then return false end
  end
  local IC = (Enum and Enum.ItemClass) or {}
  local function is(class) return class ~= nil and facts.classID == class end
  local kinds, fits = false, false
  local function kind(on, fit) if on then kinds = true; fits = fits or fit end end
  kind(named("ClassEquipment"), is(IC.Armor) or is(IC.Weapon))
  kind(named("ClassConsumables"), is(IC.Consumable))
  kind(named("ClassProfessionGoods"), (not facts.reagent)
    and (is(IC.Tradegoods) or is(IC.Container) or is(IC.Profession) or is(IC.Gem)))
  kind(named("ClassReagents"), facts.reagent and true or false)
  kind(named("ClassJunk"), facts.quality == 0)
  if kinds then return fits end
  return true
end

-- Never touch BankFrame.BankPanel from here or anywhere else. The game reads
-- BankFrame on every right click of a bag slot, so writing the panel's fields or
-- showing it from addon code kills using items everywhere for the rest of the
-- session. Deposits follow whatever bank type the game itself has active.
function ns.DepositBlocked(b)
  local bt = ns.Bank.depositType
  local m = bt and b and b.meta
  if not (m and m.loc and C_Bank and C_Bank.IsItemAllowedInBankType) then return false end
  local ok, allowed = pcall(C_Bank.IsItemAllowedInBankType, bt, m.loc)
  return ok and allowed == false
end

-- Can the bank that is open take this slot? The character bank takes anything; the account bank
-- refuses what is bound to this character, and that refusal is the one thing that ever leaves a
-- matched piece behind. Asked through the item's own location, the same question bankDepositMove asks
-- before it sends, so a count and a run never disagree. True whenever the client cannot answer: a
-- piece is only left out of a transfer when the refusal is certain.
function ns.BankTakes(bag, slot)
  local bt = ns.Bank.depositType
  local acct = Enum and Enum.BankType and Enum.BankType.Account
  if not (bt and acct and bt == acct) then return true end
  if not (ItemLocation and C_Bank and C_Bank.IsItemAllowedInBankType) then return true end
  local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
  if not (loc and loc:IsValid()) then return true end
  local ok, allowed = pcall(C_Bank.IsItemAllowedInBankType, bt, loc)
  if not ok then return true end
  return allowed ~= false
end

-- How many pieces the open bank can still take: free slots that are not mid-rewrite. A target with a
-- move in flight reads locked, and sending into it is what drops moves, so it is not offered. nil while
-- no banker is open, which reads as "nothing to say about room" rather than "no room".
function ns.BankRoom()
  local bt = ns.Bank.depositType
  if not bt then return nil end
  local acct = Enum and Enum.BankType and Enum.BankType.Account
  local bags = tabBags((bt == acct) and "warband" or "bank")
  if not bags then return nil end
  local n = 0
  for _, tab in ipairs(bags) do
    local num = C_Container.GetContainerNumSlots(tab) or 0
    for s = 1, num do
      local info = C_Container.GetContainerItemInfo(tab, s)
      if not (info and (info.hyperlink or info.itemID)) and not (info and info.isLocked) then
        n = n + 1
      end
    end
  end
  return n
end

-- Deposit one bag slot into the active bank as a plain slot move, not a right-click "use". `alloc` is the
-- caller's per-transfer set of bank slots already claimed by moves still in flight (keyed tab*1000+slot),
-- so a burst of moves does not all target the same empty slot before any has landed; it also carries the
-- run's free-slot list (see bankTarget). Returns the target {tab, slot} when a move was issued (so the pump
-- can watch that slot fill), false when it was skipped (bank full, or the account bank refuses the piece). A
-- full bank returning false ends the run rather than looping: the pump marks a declined slot done and stops
-- when nothing is left, so a category that does not fit stops trying instead of hammering the same slots.
--
-- Why not UseContainerItem(bag, slot, nil, bt, false): that hands an equippable item to the "use" verb,
-- which EQUIPS it rather than banking it (and swaps the worn piece back into the bag), so a BoE piece was
-- worn instead of deposited and the grouped view saw the section change and drew no hole. A source-then-
-- empty-target PickupContainerItem is a pure relocation: it cannot equip, and it frees the source slot
-- cleanly so the hole is drawn.
-- Every empty slot of the open bank tabs, in walk order, as tab/slot pairs (two entries per slot, so the
-- list is twice as long as the number of free slots). Emptiness is read from the container; a locked empty
-- slot stays in the list (it is free again a moment later), because the hand-out confirms each candidate
-- before it aims at it.
local function bankFreeSlots(bags, out)
  local n = 0
  for _, tab in ipairs(bags) do
    local num = C_Container.GetContainerNumSlots(tab) or 0
    for s = 1, num do
      local info = C_Container.GetContainerItemInfo(tab, s)
      if not (info and (info.hyperlink or info.itemID)) then
        out[n + 1], out[n + 2] = tab, s
        n = n + 2
      end
    end
  end
  return n
end

-- The next bank slot this run can aim a piece at, or nil when the bank is full. The list is walked once and
-- each candidate is confirmed with a single read, because walking for an empty slot is what a move would
-- otherwise pay: it reads every occupied slot of every open tab, and as the deposit fills the front the
-- empties -- and so the walk -- sit further along, so a transfer of thirty pieces pays that walk on every
-- move. The list
-- lives in the transfer's `alloc` and is carried across its moves; a candidate filled or locked since the
-- walk is skipped rather than aimed at. When the list runs out it is walked once more, so a slot freed
-- mid-run (the user's own click, the game's auto-deposit) is still found.
local function bankTarget(st, bags, alloc)
  local again = false
  while true do
    while st.i <= st.n do
      local tab, s = st.free[st.i], st.free[st.i + 1]
      st.i = st.i + 2
      local key = tab * 1000 + s
      if not (alloc and alloc[key]) then
        -- The slot still has to exist: the list was walked a while ago, and the tab's own count is the one
        -- thing that can have moved under it (a stored pair read back as "empty" would be aimed at blindly).
        local live = s <= (C_Container.GetContainerNumSlots(tab) or 0)
        local info = live and C_Container.GetContainerItemInfo(tab, s) or nil
        -- Free and not mid-rewrite: an empty slot that is locked has a move already in flight into it (the
        -- server has not confirmed), and firing a second move at it locks it harder and drops one. Skip it
        -- and take the next free slot instead.
        if live and not (info and (info.hyperlink or info.itemID)) and not (info and info.isLocked) then
          return tab, s, key
        end
      end
    end
    if again then return nil end
    again = true
    st.n, st.i = bankFreeSlots(bags, st.free), 1
  end
end

-- A partial stack of the same piece in the bank, before any empty slot is aimed at: the game's own deposit
-- tops a stack up rather than opening a second one, and a click that did not would fill a tab with half
-- stacks the player then merges by hand. Only the tabs the click may aim at are read, and a stack a move in
-- flight already claimed is passed over the way an empty slot is. The stack count before the merge comes
-- back too: the claim keeps it to tell a merge that landed from one still in flight, since this slot held a
-- piece before the move as well.
local function bankStack(bags, id, alloc)
  local limit = id and C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
  if not (limit and limit > 1) then return nil end
  for i = 1, #bags do
    local tab = bags[i]
    local num = C_Container.GetContainerNumSlots(tab) or 0
    for s = 1, num do
      local key = tab * 1000 + s
      if not (alloc and alloc[key]) then
        local si = C_Container.GetContainerItemInfo(tab, s)
        if si and si.itemID == id and (si.stackCount or 1) < limit and not si.isLocked then
          return tab, s, key, si.stackCount or 1
        end
      end
    end
  end
end

local function bankDepositMove(bag, slot, alloc, order)
  local bt = ns.Bank.depositType
  if not bt then return false end
  local acct = Enum and Enum.BankType and Enum.BankType.Account
  -- The account bank refuses what is bound to the character; ask before sending rather than let the game
  -- bounce it back. The character bank takes anything, so it is not asked.
  if bt == acct and ItemLocation and C_Bank and C_Bank.IsItemAllowedInBankType then
    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if loc and loc:IsValid() then
      local ok, allowed = pcall(C_Bank.IsItemAllowedInBankType, bt, loc)
      if ok and allowed == false then return false end
    end
  end
  -- The tabs this move may aim at: a click names them (see ns.BankRightClickDeposit), a transfer walks the
  -- open bank's own order.
  local bags = order or tabBags((bt == acct) and "warband" or "bank")
  if not bags then return false end
  -- The free-slot list is per run, so it hangs on the transfer's `alloc` (which the caller makes once and
  -- hands to every move); the bank type is part of it, since bank and warband are different tab sets, and so
  -- is the tab order a click names, since a walk made over another order starts in another tab. No alloc (a
  -- bare call) means no list to reuse and a fresh walk per move, as before.
  local st = alloc and alloc.bank
  if st and (st.bt ~= bt or st.order ~= order) then st = nil end
  if not st then
    st = { bt = bt, order = order, free = {}, n = 0, i = 1 }
    if alloc then alloc.bank = st end
  end
  -- A click tops a stack up before it opens a slot; a transfer keeps the walk it always had, so a section
  -- moved into the bank still fills the bank's own order and nothing else.
  local tab, s, key, base, srcID
  if order then
    local src = C_Container.GetContainerItemInfo(bag, slot)
    if src and src.itemID then
      srcID = src.itemID
      tab, s, key, base = bankStack(order, srcID, alloc)
    end
  end
  -- The two pickups below are the game's own calls.
  if not tab then tab, s, key = bankTarget(st, bags, alloc) end
  if tab then
    -- The account bank is an account-wide container whose tabs are answered by the server (Warcraft Wiki,
    -- Warband Bank): the piece leaves the bag at once, and the bank slots -- with the repeat slot-changed
    -- event that reports the move settled -- answer a round trip later. Mark the move here so the cursor's
    -- release knows its own bank event is still coming and does not arm a guess of its own.
    if ns.Bank then ns.Bank.depositAt = GetTime() end
    C_Container.PickupContainerItem(bag, slot)
    C_Container.PickupContainerItem(tab, s)
    if CursorHasItem() then ClearCursor() end
    -- The claim carries the moment it was made, so a caller that keeps its claims between clicks can drop an
    -- old one whose move never landed, and for a merge the stack count it aimed at, so a claim on a slot that
    -- already held a piece is not taken for a landed move the moment it is looked at: a merge has landed when
    -- the stack has grown, not when the slot holds something. bankTarget only asks whether a claim is there.
    if alloc then
      if base then alloc[key] = { at = GetTime(), base = base, id = srcID }
      else alloc[key] = { at = GetTime() } end
    end
    -- The target slot the piece is bound for, so the account-bank pacing waits for it to fill
    -- (the round-trip) instead of reading the source bag, which empties the instant it is lifted.
    return { tab, s }
  end
  -- No free bank slot: leave the piece in the bag rather than firing a move that cannot land.
  return false
end
ns.BankDepositMove = bankDepositMove

-- A right click on a bag slot is the game's own deposit: the item button template hands the piece to the
-- bank BankFrame has open, which sorts it into the tab whose deposit rules name that kind of item. This
-- addon keeps BankFrame in a hidden holder, though, and that handler reads the bank off it
-- (BankFrame:GetActiveBankType(), in ContainerFrame.lua), which answers nil whenever the game's panel is
-- not shown -- so the deposit lands in the character bank whatever the window shows, and at the warband
-- bank opened from a distance it lands nothing at all. Asking the panel cannot fix that: its answer is
-- about its own shown state, not about what this window shows. So the click is ours whenever a live bank is
-- open -- the move names a slot here, and the window is the only statement of which bank is on screen. The
-- destination is the tab the player is looking at, then the tabs whose own deposit rules name this kind of
-- item -- the sorting the game's deposit did for us -- then the rest of that bank. Never a tab of the other
-- bank: C_Container.PickupContainerItem takes no bank type at all, it moves to the container it is handed,
-- and the two banks are different containers, so naming a tab is naming the bank.
--
-- Called from the cell's PreClick, so the slot is emptied before the game's own handler runs and its
-- deposit has nothing left to act on. Nothing is written onto the button, whose click chain is secure, and
-- the move is the same pair of unprotected client calls the transfer chip and a drop already use.
--
-- The piece is read first: nothing is sent unless the slot holds something, unlocked, with the cursor
-- empty and no other move in flight. A held Shift is the game's split-a-stack deposit and is left alone
-- rather than turned into a move of the whole stack; a piece the account bank refuses stays in the bag
-- inside bankDepositMove.
--
-- The slots the clicks have aimed at are kept between them, because the client answers a move at once and
-- the server confirms it a round trip later: four clicks in a row would otherwise all take the first free
-- slot, and clicks two to four would lift their piece and find the place taken -- the piece comes back to
-- the bag a second later, which reads as the click being undone. A claim dies as soon as its move is seen
-- in the slot, and an old one dies too, so a move that never landed does not keep a slot out of use.
--
-- How long a claim keeps its slot out of use when the move it went with never lands. The bank's own
-- container updates release a claim as soon as the slot shows the move (see ns.ReleaseBankClaims), so this
-- is only the backstop for a move the server dropped. It has to outlast a slow account-bank round trip,
-- the same round trip the transfer path waits out before sending its next batch: the shorter window let a
-- claim expire while its move was still in flight, the next click took the still-empty-looking slot again,
-- the placement was refused and ClearCursor handed the piece back to the bag. A slot a piece landed in and
-- was then taken out of is not held by this clock, since the landing released the claim first.
local CLICK_CLAIM_TTL = 6

-- When a claim was made, from either its record or a bare timestamp.
local function claimAt(claim)
  if type(claim) == "table" then return tonumber(claim.at) end
  return tonumber(claim)
end

-- Whether a claim in `alloc` is still within its life: a move the server has not answered yet, so the click
-- that follows it is still the same gesture and the free-slot walk it used can be carried on.
local function claimsInFlight(alloc)
  local now = GetTime()
  for key, claim in pairs(alloc or {}) do
    if type(key) == "number" and (now - (claimAt(claim) or now)) < CLICK_CLAIM_TTL then return true end
  end
  return false
end

-- Drop the claims whose move is seen done and the ones too old to mean anything. A move into an empty slot
-- is done once the slot holds something; a merge into a partial stack is done once that stack has grown (or
-- no longer holds the same piece), because that slot held something before the move and the occupied read
-- alone would drop the claim while the merge is still in flight. Runs on every click and on the bank's own
-- container updates, so the table never needs a sweep of its own.
local function releaseClickClaims(alloc)
  if not alloc then return end
  local now = GetTime()
  for key, claim in pairs(alloc) do
    if type(key) == "number" then
      local at = claimAt(claim)
      local drop = at and (now - at) > CLICK_CLAIM_TTL
      if not drop then
        local info = C_Container.GetContainerItemInfo(math.floor(key / 1000), key % 1000)
        if type(claim) == "table" and claim.base then
          drop = not (info and info.itemID == claim.id) or (info.stackCount or 1) > claim.base
        else
          drop = info ~= nil and (info.hyperlink or info.itemID) ~= nil
        end
      end
      if drop then alloc[key] = nil end
    end
  end
end

-- Called from the bank's own container updates (View:QueueRefresh) and from every click. Observing the
-- landing as soon as the bank shows it is what lets a claim outlast a slow round trip safely: the slot is
-- seen filled, its claim goes, and a slot the player then empties is free for the next click even though the
-- claim's own life has not run out.
function ns.ReleaseBankClaims()
  local B = ns.Bank
  if B and B.clickAlloc then releaseClickClaims(B.clickAlloc) end
end

function ns.BankRightClickDeposit(b)
  local B = ns.Bank
  if not (B and B.bankerOpen and not B.snap and b) then return end
  if InCombatLockdown() or CursorHasItem() then return end
  local bag, slot = b.wpeBagID, b.GetID and b:GetID()
  if not (bag and slot and ns.IsPlayerBag(bag)) then return end
  if not B.depositType then return end
  if IsModifiedClick and IsModifiedClick("SPLITSTACK") then return end
  local info = C_Container.GetContainerItemInfo(bag, slot)
  if not (info and (info.hyperlink or info.itemID)) then return end
  if info.isLocked then return end
  local alloc = B.clickAlloc
  if not alloc then alloc = {}; B.clickAlloc = alloc end
  releaseClickClaims(alloc)
  -- A new gesture walks the bank afresh. The free-slot list is a picture of where the empties stood when it
  -- was taken, and its cursor only moves forward: a piece withdrawn since sits behind it, so the walk never
  -- reaches the slot the piece just left and every deposit opens the one after it. Once the last move of a
  -- gesture has landed its claim is gone (released when the bank shows the slot filled), so a click with no
  -- claim left in flight starts a fresh walk and finds a slot that has since been emptied.
  if alloc.bank and not claimsInFlight(alloc) then alloc.bank = nil end
  -- The tabs this click may aim at, from the view: the tab on screen first, then the ones whose rules name
  -- the piece, then the rest of that bank. A view that cannot answer (a client without the tab data) hands
  -- nothing over, and the move falls back to the bank's own order, which is still that bank's tabs.
  local order = B.DepositTabs and B:DepositTabs(info) or nil
  return bankDepositMove(bag, slot, alloc, order)
end

-- The edges that can only take a reason away, by the name the calling handler passes. One table so a new
-- close is one line and the rule is read in one place: adding a close here can only make that edge cheaper,
-- never change what a cell draws, because the cheap path re-asks the whole blocked chain for the cells that
-- were grey and keeps the rest exactly as they were.
local DIM_CLOSE = {
  bankClosed = true,
  houseClosed = true,
  guildClosed = true,
  mailClosed = true,
  vendorClosed = true,
}

function ns.RefreshBagDim(kind)
  -- Every close of a window whose rule is "this slot will not take it" is an edge that can only remove
  -- blocks: a piece refused by the bank, the house, the guild vault, the post or the merchant is refused by
  -- that one window, and no piece becomes refused by a window going away. Those edges take the cheap path:
  -- the cells keep the answer they have and only the grey ones are asked again. A full pass here is what made
  -- the next bag open pay for a bank that had already been shut, and what a house closing paid for a cold
  -- open it had just greyed. An open is the other direction -- it can only add a reason -- so it stays a
  -- full pass, and so does a context edge (the client's own socket, scrapper or upgrade).
  --
  -- The cheap path is asked *after* the fingerprint below, not before it. A close whose line has not moved
  -- cannot have changed one cell's answer -- the line holds every rule that can grey a cell -- and the cheap
  -- path still re-asks and re-stamps the whole pool and repaints the header for a picture that is already
  -- right. A warm mailbox close paid ClearBlocks and BrowseState for a visit that never opened the Send
  -- tab, on both paths a mailbox closes by (Esc and its corner cross). The cheap path is
  -- still the answer to a close that did move a rule; it is only no longer the answer to one that did not.
  --
  -- Every interaction edge in the addon comes through here (the house, the guild vault, mail, the merchant,
  -- the item context callback the client fires on any window opening, closing or switching, and the bank's
  -- own open, close and type switch), and a context edge is the only thing that can change what the cells
  -- read as blocked between two passes. So the stamp the blocked answer is kept under is moved here, before
  -- the early return below, and the redraw that follows recomputes it once per cell. The chips' kept counts
  -- go with it: a query walked against the old bank, tab or deposit type says nothing about the new one.
  --
  -- Before any of that: an edge that carries the answer the last pass already painted is not an edge. The
  -- client fires its own item-context event on every window opening, and the bags' own open painted that
  -- same answer a moment earlier -- a cold open at the vault painted every cell twice that way. The
  -- stamp is what that pass left the rules answering (Bags:Layout's tail and Bags:ClearBlocks write it), so
  -- a match here means the picture is already the one this edge would draw: no generation move, no repaint,
  -- nothing for the pass after it to redo.
  --
  -- A live client context is left out of the gate on purpose: it is asked as an identity, and which cells it
  -- refuses comes from the item the frame holds, so a context that moved its subject can answer the one
  -- probe the same way twice while refusing a different set. There the full pass is the only correct answer.
  -- The depositing contexts are the exception (see ns.CtxStill): their rule is the item itself, and they are
  -- what the vault and the bank hold while their windows are up.
  local now
  if ns.DimSig and ns.Bags then
    local ctx = ns.CtxProbe and ns.CtxProbe() or nil
    now = ns.DimSig(ctx)
    local open = ns.CtxOpen and ns.CtxOpen()
    if open == nil then open = ctx ~= nil and ctx ~= 0 end
    if open and ns.CtxStill and ns.CtxStill() then open = false end
    -- No stamp at all: the pool has never been painted, so there is no picture for this edge to correct --
    -- the open that lays the window out owns it, and it is already coming (no stamp means no pass has run
    -- this session, which is exactly what Bags:NeedsLayout answers yes to). Painting here was a second full
    -- pass: a cold open at the vault painted every cell twice. The generation still moves,
    -- so every cell is asked again by the pass that draws them.
    if ns.Bags.dimPainted == nil then
      if ns.BumpBlocked then ns.BumpBlocked() end
      if ns.Bags then ns.Bags.armQ = nil end
      if ns.Bank then ns.Bank.armQ = nil end
      return
    end
    if not open and ns.Bags.dimPainted == now then
      -- Nothing new to say: the picture on screen is the one this edge would draw.
      return
    end
  end
  if kind and DIM_CLOSE[kind] and ns.Bags and ns.Bags.ClearBlocks then
    -- Reached only when the line above moved (or a client context is up): the window that refused these
    -- cells is gone, so only the cells it greyed are asked again and the rest keep the picture they have.
    -- The grey ones are painted even while the window is shut: a warm open (Bags:Resume) repaints only the
    -- cells it is handed, so a look left behind here is the look the player sees next -- that was the bank
    -- closed with the bags already away, its greys standing until some later search pass drew over them.
    -- The line is stamped once more below (see the note there), so a second word for one close -- the post
    -- sends two, the window and its Send tab -- finds the new line already standing and costs nothing.
    if ns.Bags.frame and ns.Bags.frame:IsShown() then
      ns.Bags:ClearBlocks(true)
    else
      ns.Bags:ClearBlocks(false)
    end
    if ns.Bags.BrowseState then ns.Bags:BrowseState() end
    -- The line this close leaves, written from the same read the gate compared: ClearBlocks stamps one of
    -- its own, but it builds the line without the context probe the gate asks, so the two can disagree over
    -- a live context and make the next word for the same close paint again. This is the line the gate will
    -- compare against, so it is the one kept.
    if now then ns.Bags.dimPainted = now end
    return
  end
  if ns.BumpBlocked then ns.BumpBlocked() end
  if ns.Bags then ns.Bags.armQ = nil end
  if ns.Bank then ns.Bank.armQ = nil end
  -- A full pass is already painting every cell, and its tail does this same repaint one line later
  -- (Bags:Layout ends with ApplySearch and BrowseState). Two passes over the pool for one edge is what a
  -- cold open at the auction paid. The generation above has already moved,
  -- so the tail's pass asks the client again and draws the new answer -- nothing is left unpainted.
  if ns.Bags and ns.Bags.inPass then return end
  if Bags.frame and Bags.frame:IsShown() then
    if Bags.ApplySearch then Bags:ApplySearch() end
    if Bags.BrowseState then Bags:BrowseState() end
  else
    -- The window is shut: the cells are not repainted here, so the next warm open has to do it. The
    -- generation has already moved, and a full paint left pending is what makes Resume walk every cell
    -- instead of resuming onto the stale grey the edge was meant to change.
    if ns.Pocket and ns.Pocket.ApplySearch then ns.Pocket:ApplySearch() end
    if ns.Bags then ns.Bags.openPaint = true end
  end
  -- The picture this edge just left is the new stamp: an edge that repeats its answer is free.
  if ns.DimSig then ns.Bags.dimPainted = ns.DimSig(ns.CtxProbe and ns.CtxProbe() or nil) end
end

local function addTip(btn, title, extra, side)
  ns.AddTip(btn, title, side or "right", extra)
end

local MEMBER, OWNER = {}, {}
for _, id in ipairs(BANK_MAIN) do MEMBER[id] = true; OWNER[id] = "bank" end
for _, id in ipairs(WARBAND) do MEMBER[id] = true; OWNER[id] = "warband" end
function ns.IsBankContainer(id) return MEMBER[id] == true end

local stepFor = ns.Layout.Step
local gridWidth = ns.GridWidth  -- shared with the bags (Core/Layout.lua); alias keeps call sites unchanged

local View = {}
View.__index = View
ns.Bank = setmetatable({ state = {}, mode = "bank", query = "" }, View)

-- What a tab holds, ignoring a slot's lock flag. The account bank reports a moved piece twice: once when it
-- lands and again once the server has settled it (Warcraft Wiki, BAG_UPDATE -- the account bank's tabs are
-- their own containers and the slot's lock rides with the update), and that second event carries the same
-- contents. Comparing this key with the one the last full grouped pass drew tells the refresh apart:
-- unchanged tabs only need their lock dim refreshed, not another capture and layout.
local function tabSignature(bag)
  local num = C_Container.GetContainerNumSlots(bag) or 0
  local read = ns.ContainerInfo or C_Container.GetContainerItemInfo
  local parts = { num }
  for slot = 1, num do
    local info = read(bag, slot)
    if info and (info.hyperlink or info.itemID) then
      parts[#parts + 1] = slot .. "=" .. tostring(info.hyperlink or info.itemID) .. "/"
        .. tostring(info.stackCount or info.count or 1) .. "/" .. (info.isBound and "1" or "0")
    end
  end
  return table.concat(parts, ";")
end


function View:State(mode)
  local st = self.state[mode]
  if not st then
    st = { mode = mode, pool = {}, vpool = {}, bpool = {}, plan = {}, byKey = {}, planned = {}, dirty = {}, labels = {},
           live = {}, claim = {}, free = 1, bfree = 1, tabCache = {},
           planCount = 0, shown = 0, used = 0, total = 0, contentH = 0 }
    self.state[mode] = st
  end
  if not st.content and self.frame then
    local c = CreateFrame("Frame", nil, self.frame)
    c.wpePixelSkip = true
    c:SetSize(100, 100)
    c:Hide()
    st.content = c
  end
  return st
end

-- The crossed-out gaps say what a mode's slots held a moment ago, so they belong to one unbroken look at
-- one set of slots. Anything that changes which slots are on screen — a mode or tab pick, the plain grid,
-- a fresh open, a close — starts the grouped view over, or a piece that left while the other mode (or the
-- grid, or a shut window) was up reopens as a crosshair nothing will ever take. The bags drop theirs on
-- hide for exactly this reason.
function View:DropCatMemory()
  for _, st in pairs(self.state or {}) do st.catMemory, st.tabCache = nil, nil end
end

-- The face a block caption is drawn in, and the one its band is drawn in: the body font less two points
-- and one, raised by "Heading size" the way every other heading in the addon is. The setter and the room
-- measured for it both read these two, so a caption can never be drawn in one face and placed in another.
function View:CapFont() return ns.HeadSize(math.max(7, (self.fontBase or 13) - 2)) end
function View:BandFont() return ns.HeadSize(math.max(8, (self.fontBase or 13) + 1)) end

function View:Label(st, i, color)
  local l = st.labels[i]
  if not l then
    l = Theme:Label(st.content, 11, color or "faint")
    st.labels[i] = l
  end
  if self.fontPath then l:SetFont(self.fontPath, self:CapFont(), ns.OutlineFlags()) end
  l:SetTextColor(Theme:C(color or "faint"))
  return l
end

-- The three grid numbers come from DEFAULTS like everything else the panel shows. The
-- literals are only there for the moment before Core.lua has loaded, and for a save that
-- somehow lost a key. A literal that drifts from DEFAULTS makes the panel say 40 where the
-- grid reads 36.
-- The icon size of one bank type. Each of the two tab sets keeps its own, so a caller laying out a
-- particular state passes that state's mode, and one drawing the window as it stands takes the shown mode.
function View:CellSize(mode)
  local key = ((mode or self.mode) == "warband") and "warbandIconSize" or "bankIconSize"
  return (WarpeeDB and WarpeeDB[key]) or (ns.DEFAULTS and ns.DEFAULTS[key]) or 36
end

function View:Cols(mode)
  local d = ns.DEFAULTS
  local wb = (mode or self.mode) == "warband"
  local n = WarpeeDB and (wb and WarpeeDB.warbandCols or WarpeeDB.bankCols)
  return n or (d and (wb and d.warbandCols or d.bankCols)) or (wb and 26 or 28)
end
function View:FontSize() return FONT - 2 end
function View:HeaderH()
  return math.max(58, headerH(self:FontSize()) + 24) + Theme:TopInset() + Theme:ContentPad("top")
end
function View:FooterH() return footerH(self:FontSize()) + Theme:ContentPad("bottom") end

function View:Sections(mode)
  -- The separate reagent section is gone with ns.reagentBank: it was drawn on the client
  -- that had no bank tabs, and no client that can load this addon is that one.
  if mode == "warband" then return { { ids = WARBAND } } end
  return { { ids = BANK_MAIN } }
end

-- Whether one mode's grid draws a block per container. The two bank types answer separately: the
-- character bank and the Warband bank are one window behind a mode pick, and either may be split alone.
function View:SplitBlocks(mode)
  if (mode or self.mode) == "warband" then return Bags.splitWb and true or false end
  return Bags.splitBank and true or false
end

-- Whether those blocks carry the name of the tab they show. The bags answer for their own grid.
function View:NameBlocks(mode)
  if (mode or self.mode) == "warband" then return Bags.nameWb and true or false end
  return Bags.nameBank and true or false
end

-- The sections the plain grid draws. Without the split that is the single sheet the mode and tab pickers
-- already work over, unchanged. With it, every container becomes its own block, captioned with the tab's
-- own name when the client gives one; a snapshot has no live tabs to ask, so it falls back to the block's
-- place in the row. Only the plain grid reads this, so it is kept apart from Sections, which five other
-- callers walk as a flat list of ids. Built on full passes alone: Plan keeps the list for the light pass.
function View:GridSections(mode)
  if not self:SplitBlocks(mode) then return self:Sections(mode) end
  local named = self:NameBlocks(mode)
  local meta = named and self:LiveTabMeta(mode) or nil
  local out, ord = {}, 0
  for _, sec in ipairs(self:Sections(mode)) do
    for _, bag in ipairs(sec.ids) do
      ord = ord + 1
      local title
      if named then
        -- The name comes from the live read when the bank is open, and from the copy the addon saved the
        -- last time it could read them otherwise: a snapshot has no live tabs to ask, and a plain number is
        -- the last resort rather than the answer.
        local m = (meta and meta[bag]) or (ns.Vault and ns.Vault:TabMeta(mode, bag)) or nil
        title = m and m.name
        if not (title and title ~= "") then title = (ns.L["Tab %d"]):format(ord) end
      end
      out[#out + 1] = { ids = { bag }, title = title, color = "accent" }
    end
  end
  return out
end

function View:Build()
  if self.frame then return self.frame end
  local f = CreateFrame("Frame", "WarpeeBankFrame", UIParent, "BackdropTemplate")
  f:Hide()
  Theme:Panel(f, "bg", "stroke")
  f:SetClampedToScreen(true); f:SetMovable(true); f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(s) ns.DragStart(s) end)
  f:SetScript("OnDragStop", function(s)
    if not s.wpeMoving then return end
    s.wpeMoving = nil
    s:StopMovingOrSizing()
    -- The tabs above the frame are part of the footprint the drag has to leave on the screen, and the client's
    -- own clamp stops at the frame's edge (see FitFootprint).
    self:FitFootprint()
    ns.Rebase(s, "bankPos")
  end)
  -- Drop an item on the bank body, not only on a slot: it is set down into the open bank tab of the
  -- current mode, and from there the grid takes the next free cell and the grouped view files it by
  -- category. Same "just put it here" a background drop means in the bags. Cells sit above and take
  -- their own drops first; this only fires on a release that missed them.
  f:SetScript("OnReceiveDrag", function() self:DropToBackground() end)
  f:HookScript("OnMouseUp", function() self:DropToBackground() end)
  Theme:Window(f, "WarpeeBankFrame")
  Theme:HeaderBand(f, HBAND)
  f:HookScript("OnMouseDown", function()
    local P = ns.CharPicker
    if P and P.frame and P.frame:IsShown() then ns.Theme:Raise(P.frame) end
  end)
  f:SetScript("OnHide", function()
    ns.ClearSearch(self.search)
    self.depositType = nil
    self.clickAlloc = nil
    self:DropCatMemory()
    self:HideTabSettings()
    if ns.CharPicker then ns.CharPicker:Close() end
    if ns.Vault:SetView("bank", nil) then self:UpdateCharBtn() end
    -- The window going away is the bank close, whichever of the two paths got here first: only the
    -- cells it had blocked need a new answer (see RefreshBagDim).
    ns.RefreshBagDim("bankClosed")
    if self.bankerOpen and not self.closing then
      self.closing = true
      -- An OnHide can run inside the game's own protected close chain, and closing
      -- the bank from there leaves taint that blocks using items from every
      -- container. The timer puts the call back in plain addon context.
      C_Timer.After(0, function()
        if C_Bank and C_Bank.CloseBankFrame then
          pcall(C_Bank.CloseBankFrame)
        elseif CloseBankFrame then
          pcall(CloseBankFrame)
        end
        self.closing = nil
      end)
    end
    -- The currency panel belongs to the rail, and the rail goes with the window (see the bags' own
    -- OnHide): an editor left standing over an empty screen edits something that is not there.
    if ns.CurPicker then ns.CurPicker:Close() end
  end)
  self.frame = f
  if ns.Theme and ns.Theme.ApplyWindowAlpha then ns.Theme:ApplyWindowAlpha() end
  ns.CreateMoveBar(f, "bankPos")
  self.tabSel = {}
  if WarpeeDB and WarpeeDB.bankTabSel then
    self.tabSel.bank = WarpeeDB.bankTabSel.bank
    self.tabSel.warband = WarpeeDB.bankTabSel.warband
  end

  local close = ns.CreateGlyphButton(f, "×", HBTN, "icon")
  close:SetPoint("TOPRIGHT", -PAD, -ROW1_Y)
  close:SetScript("OnClick", function() f:Hide() end)
  close.wpeIconPaint = function(s)
    local hot = s.wpeHot and not s.offDuty
    ns.TintMarkX(s, hot and "text" or "dim")
  end
  close.wpeIconPaint(close)
  self.closeBtn = close

  -- The same 16px cog the bag window shows, at the same share of the header box: see ns.GearButton.
  local gear = ns.GearButton(f, close, HBTN)
  self.gearBtn = gear

  local sort = ns.CreateGlyphButton(f, "", HBTN, "icon")
  sort:SetPoint("TOPRIGHT", gear, "TOPLEFT", -4, 0)
  sort:SetScript("OnClick", function() self:Sort() end)
  -- The game's own name for this action, keyed to Warpee's language so it follows the addon's language
  -- dropdown and not the game client's fixed locale (see the note on the bags' Clean Up button). The
  -- account bank and the personal bank have their own wording, picked by the mode on screen. A function,
  -- so a language switch is picked up on the next hover.
  addTip(sort, function()
    if self.mode == "warband" then return ns.L["Clean Up Warband Bank"] end
    return ns.L["Clean Up Bank"]
  end, nil, "top")
  -- The same brush the bag window's clean-up button wears (see the note there) -- one action, one shape
  -- in both windows -- Warpee's own drawn mark rather than Blizzard's atlas arrow it carried before.
  local sortIcon = sort:CreateTexture(nil, "ARTWORK")
  sortIcon:SetTexture([[Interface\AddOns\Warpee\Media\Icons\sort.tga]])
  sortIcon:SetPoint("CENTER")
  sort.icon = sortIcon
  sort.iconPct = 100
  sort.wpeIconPaint = function(s)
    if not s.icon then return end
    local hot = s.wpeHot and not s.offDuty
    s.icon:SetVertexColor(Theme:C(hot and "text" or "dim"))
  end
  sort.wpeIconPaint(sort)
  ns.IconSilhouette(sort, sortIcon)
  self.sortBtn = sort

  -- Bank bag slots: on the client whose bank tabs are bag slots (Forever), a bought tab holds nothing until
  -- a bag is put in it, and the client's own bank frame stays hidden behind this window. This is the bag
  -- window's own mark and its own gesture -- the mark opens the slots, the slots take the bags -- placed in
  -- the header row of the window it belongs to. Clients with real tabs have nothing to put in, so no button.
  if ns.IsForever and Enum and Enum.BagIndex and Enum.BagIndex.Characterbanktab then
    local slots = ns.CreateGlyphButton(f, "", HBTN, "icon")
    slots:SetScript("OnClick", function() self:ToggleBankSlots() end)
    -- The slot panel's name alone, in the player's own language: there is one action on this mark.
    addTip(slots, ns.L["Bank slots"])
    local slotsIcon = slots:CreateTexture(nil, "ARTWORK")
    slotsIcon:SetTexture([[Interface\AddOns\Warpee\Media\Icons\bags.tga]])
    slotsIcon:SetPoint("CENTER")
    slots.icon = slotsIcon
    slots.iconPct = 72
    slots.wpeIconPaint = function(s)
      local hot = s.wpeHot and not s.offDuty
      s.icon:SetVertexColor(Theme:C(hot and "text" or "dim"))
    end
    slots.wpeIconPaint(slots)
    ns.IconSilhouette(slots, slotsIcon)
    self.slotsBtn = slots
  end

  local bankTab = ns.CreateButton(f, ns.L["Bank"], 52, HBTN)
  ns.LocalText(bankTab, "Bank")
  bankTab:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -ROW1_Y)
  bankTab:SetScript("OnClick", function() self:SetMode("bank") end)
  bankTab:HookScript("OnLeave", function() self:UpdateTabs() end)
  self.bankTab = bankTab
  local wbTab = ns.CreateButton(f, ns.L["Warband"], 68, HBTN)
  ns.LocalText(wbTab, "Warband")
  wbTab:SetPoint("LEFT", bankTab, "RIGHT", 4, 0)
  wbTab:SetScript("OnClick", function() self:SetMode("warband") end)
  wbTab:HookScript("OnLeave", function() self:UpdateTabs() end)
  self.wbTab = wbTab

  local freeText = Theme:Label(f, 12, "dim")
  ns.SnapPoint(freeText, "LEFT", wbTab, "RIGHT", 12, 0)
  self.freeText = freeText

  -- The box is built holding nothing; the guard below reads that as the state the client's first event
  -- compares against (see the bags' box for the double pass this prevents).
  self.searchText, self.query = "", ""
  local search = ns.CreateSearchBox(f, function(text)
    -- The same guard as the bags' box (see the note there): an event that did not change the text is not an
    -- edit, and a pass over the pool for it is paid for a picture that is already right.
    if text == self.searchText then return end
    self.searchText = text
    self.query = (text or ""):lower()
    -- The chip's count waits for the typing to settle (see View:ArmTransfer). The mark and sequence live
    -- on the bags window because both boxes mirror one query: the two timers a mirrored keystroke arms
    -- race over the same sequence, so exactly one survives and the two chips settle in one pass.
    local S = ns.Bags
    if S then
      S.armDefer, S.armSeq = self.query, (S.armSeq or 0) + 1
      local armSeq = S.armSeq
      C_Timer.After(0.25, function()
        if S.armSeq == armSeq and S.armDefer then
          S.armDefer = nil
          ns.ArmTransferChips()
        end
      end)
    end
    self.filters = ns.ParseSearch(self.query)
    self:ApplySearch()
    -- Grouped mode is not narrowed by the query either: the sections stay where the player put them and
    -- only the misses dim, so the per-button dim above is the whole of what a keystroke does.
    ns.MirrorSearch("bank", text)
  end)
  ns.SnapPoint(search, "LEFT", wbTab, "RIGHT", 12, 0)
  ns.SnapPoint(search, "RIGHT", freeText, "LEFT", -10, 0)
  ns.SnapPoint(search, "TOP", f, "TOP", 0, -5)
  search:SetHeight(22)
  self.search = search

  -- Transfer: the query is the filter, so one click sends every hit back into the bags. The same pump
  -- the category right click runs; from this side the account bank is the source, so its runs get the
  -- slower per-move pace (Cats:MoveSlots reads the warband flag it is handed). It stands while the
  -- banker is open, naming the destination until the search has something to move.
  local tx = ns.CreateButton(f, nil, 96, 22)
  tx:Hide()
  tx:SetScript("OnClick", function() self:TransferNow() end)
  ns.AddTip(tx, function() return self:TransferHead() end, "top",
    function() return self:TransferHint() end)
  self.txBtn = tx

  self:BuildCharPicker()
  self:AnchorSearch()

  local money = Theme:Label(f, 16, "text")
  Theme:Money(money)
  ns.SnapPoint(money, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -(PAD + ns.FootInset(FOOT_RIGHT)), 7 + Theme:ContentPad("bottom"))
  self.money = money
  ns.AttachGoldTooltip(money, f, function() return self:CellSize() end)

  -- No currency strip here: one purse, one bar, and it stands under the bags, where the money the
  -- currencies orbit is.

  local caption = Theme:Label(f, 10, "faint")
  -- Centre the caption on the money's own vertical middle, not its baseline: the two strings are
  -- different sizes, so a shared bottom/baseline left the smaller caption sitting high against the
  -- coins. Anchoring middle-to-middle keeps "ON HAND" / "WARBAND BANK" level with the number.
  caption:SetPoint("RIGHT", money, "LEFT", -6, 0)
  self.moneyCaption = caption

  local function moneyPopup(which, other)
    StaticPopup_Hide(other)
    if StaticPopup_Visible(which) then StaticPopup_Hide(which); return end
    StaticPopup_Show(which, nil, nil, { bankType = bankTypeFor(self.mode) })
  end

  local dep = ns.CreateButton(f, ns.L["Deposit"], 70, 20)
  ns.LocalText(dep, "Deposit")
  dep:SetPoint("BOTTOMLEFT", PAD, 7)
  dep:SetScript("OnClick", function() moneyPopup("BANK_MONEY_DEPOSIT", "BANK_MONEY_WITHDRAW") end)
  addTip(dep, "Put your gold into the Warband bank", nil, "top")
  self.depositBtn = dep

  local wdr = ns.CreateButton(f, ns.L["Withdraw"], 76, 20)
  ns.LocalText(wdr, "Withdraw")
  wdr:SetPoint("LEFT", dep, "RIGHT", 4, 0)
  wdr:SetScript("OnClick", function() moneyPopup("BANK_MONEY_WITHDRAW", "BANK_MONEY_DEPOSIT") end)
  addTip(wdr, "Take gold out of the Warband bank", nil, "top")
  self.withdrawBtn = wdr

  -- Deposit items: the game's own auto-deposit, which files the bags into the open bank by whatever tab
  -- rules are set. One button, not two: you are only ever on one tab (Bank or Warband), so the label
  -- follows the type. It rides the top-right header row, left of the gear, so the footer keeps gold and
  -- the running total to itself; FlowHeader places it and UpdateFooter sets its text, width and shown
  -- state. It runs C_Bank.AutoDepositItemsIntoBank on a real click; no protected slot is touched.
  local depIt = ns.CreateButton(f, "", 130, 20)
  depIt:SetScript("OnClick", function()
    local bt = bankTypeFor(self.mode)
    if bt and C_Bank and C_Bank.AutoDepositItemsIntoBank then
      pcall(C_Bank.AutoDepositItemsIntoBank, bt)
    end
  end)
  addTip(depIt, nil, function()
    return { { text = ns.L["Deposit your bags into this bank"], color = "dim" } }
  end, "top")
  depIt:Hide()
  self.depItemsBtn = depIt

  -- Include reagents: a single game CVar the auto-deposit reads, so the checkbox only mirrors it and the
  -- game does the work. It rides the header beside the deposit button; FlowHeader anchors both.
  local reagBox = ns.CreateCheckBox(f, 16)
  local reagHit = CreateFrame("Button", nil, f)
  reagHit:SetPoint("CENTER", reagBox, "CENTER", 0, 0)
  reagHit:SetSize(16, 20)
  reagHit:RegisterForClicks("LeftButtonUp")
  reagHit:SetScript("OnEnter", function() reagBox:SetKeys(nil, "accent", nil) end)
  reagHit:SetScript("OnLeave", function() reagBox:SetKeys(nil, "stroke", nil) end)
  reagHit:SetScript("OnClick", function()
    local on = not GetCVarBool("bankAutoDepositReagents")
    SetCVar("bankAutoDepositReagents", on)
    reagBox.mark:SetShown(on)
  end)
  local reagLabel = Theme:Label(f, 12, "dim")
  ns.LocalText(reagLabel, "Include reagents")
  reagBox:Hide(); reagHit:Hide(); reagLabel:Hide()
  self.reagBox, self.reagHit, self.reagLabel = reagBox, reagHit, reagLabel

  self:BuildBuyButtons()

  local gridBg = Theme:Rect(f, "panel", "BACKGROUND")
  gridBg:SetDrawLayer("BACKGROUND", 1)
  self.gridBg = gridBg
  gridBg:SetAlpha(Theme:GridAlpha())
  -- The plate is handed to the theme, which fits and fades it from its own lists.
  Theme:TrackPlate(f, gridBg)

  local hint = Theme:Label(f, 13, "dim")
  hint:SetPoint("BOTTOMLEFT", PAD, 10)
  ns.LocalText(hint, "Visit a banker to record this bank")
  hint:Hide()
  self.hint = hint

  -- The game's own sentence for a bank the realm has switched off, over the empty grid.
  local lock = Theme:Label(f, 13, "text")
  lock:SetWidth(ns.SnapValue(f, 300))
  lock:SetJustifyH("CENTER")
  lock:Hide()
  self.lockHint = lock

  f:Hide()
  return f
end

function View:BuildCharPicker()
  if self.charBtn then return self.charBtn end
  local b = ns.CreateCharTag(self.frame, 22, "right")
  b:SetScript("OnClick", function(s)
    ns.CharPicker:Toggle(s, "right", function(k) self:SelectChar(k) end,
      ns.Vault:ViewKey("bank"), "bank", function() return self:CellSize() end)
  end)
  addTip(b, "Browse another character's bank", function(s)
    if s:IsEnabled() then return nil end
    return { { text = "Nothing saved for other characters yet", color = "dim" } }
  end)
  b:Hide()
  self.charBtn = b
  return b
end

function View:WantSnap()
  if not self.bankerOpen then return true end
  if self.mode ~= "bank" then return false end
  return ns.Vault:ViewKey("bank") ~= ns.Vault:Owner()
end

function View:ApplySnap()
  local want = self:WantSnap() and true or nil
  if self.snap == want then return false end
  self.snap = want
  self:HideSlots()
  -- The slot panel reads the bank that is open here, so a view of anyone else's bank takes it off the
  -- screen with the cells: there is nothing live behind it to show.
  if want and self.slotsWin then self.slotsWin:Hide() end
  -- The pool being left keeps its paint keys, and the paint guard is the only thing that decides whether a
  -- cell is redrawn: a snapshot cell still wearing the red of the record it last drew, or a live cell still
  -- wearing the ring it had before the snapshot went up, would keep it until a move changed the key -- which
  -- is the same hole the bags had on the way back (see Bags:SelectChar), seen from this side. Both pools are
  -- dropped so the pass that runs on the view now showing paints each cell for the answer it has now.
  for _, st in pairs(self.state) do
    for _, b in ipairs(st.pool) do b.link = nil end
    for _, b in ipairs(st.vpool or {}) do b.link = nil end
    st.paintKey = nil
  end
  return true
end

function View:SelectChar(key)
  local ok = ns.Vault:SetView("bank", key)
  if not ok then return end
  self:UpdateCharBtn()
  if self:ApplySnap() then
    self:Activate(self.mode)
  else
    self:Repaint()
  end
end

function View:FlowHeader()
  if not self.frame then return end
  local row1 = ROW1_Y + Theme:TopInset() + Theme:HeadDrop() + Theme:ContentPad("top")
  sizeGlyph(self.closeBtn, HBTN)
  sizeGlyph(self.gearBtn, HBTN)
  sizeGlyph(self.sortBtn, HBTN)
  sizeGlyph(self.slotsBtn, HBTN)
  -- The row's right edge: glyphs, then the deposit button, then the reagents checkbox, flowing leftward, while
  -- the tabs take the left of the same row. Each control is tested on its own, so a narrow window drops only the
  -- one that does not fit. Sort is dropped entirely when the bank has no live container. Over somebody else's
  -- snapshot the mark stands down with the panel, set before the flow so no hole is left where it stood.
  if self.slotsBtn then self.slotsBtn:SetShown(self.bankerOpen and not self.snap) end
  -- Right to left: the X, the gear, the bank's bag slots, the sort. Built by hand rather than as one
  -- literal: slotsBtn is nil on every client but Forever, and a nil in the middle of the list would stop
  -- ipairs there, leaving the sort behind at its build-time anchor and letting the deposit button chain
  -- straight past it and land on top of the glyph (the bags' own header skips nils the same way).
  local row = {}
  local function add(b) if b then row[#row + 1] = b end end
  add(self.closeBtn)
  add(self.gearBtn)
  add(self.slotsBtn)
  add(self.sortBtn)
  local edge = ns.FlowRow(self.frame, -PAD, -row1, 4, row)
  local bound = 0
  local tabEdge = self.wbTab and self.wbTab:IsShown() and self.wbTab:GetRight()
  if tabEdge then bound = tabEdge + 8 end
  local prev = edge
  if self.depItemsBtn then
    local anchorL = self.depWant and prev and prev:GetLeft()
    if anchorL and (anchorL - 8 - self.depItemsBtn:GetWidth()) >= bound then
      self.depItemsBtn:ClearAllPoints()
      ns.SnapPoint(self.depItemsBtn, "RIGHT", prev, "LEFT", -8, 0)
      self.depItemsBtn:Show()
      prev = self.depItemsBtn
    else
      self.depItemsBtn:Hide()
    end
  end
  if self.reagLabel then
    local anchorL = self.reagWant and prev and prev:GetLeft()
    local w = 16 + 4 + math.ceil(self.reagLabel:GetStringWidth())
    if anchorL and (anchorL - 8 - w) >= bound then
      -- Hung off the top of what stands to its right, not off its middle: the middle of a button is where
      -- half of a one pixel height change lands, and that is a whole pixel on the box and the label. The
      -- offset is what centres a 16 pixel box on the row's button, written in whole pixels.
      self.reagBox:ClearAllPoints()
      ns.SnapPoint(self.reagBox, "TOPRIGHT", prev, "TOPLEFT", -8, -ns.SnapValue(self.reagBox, (HBTN - 16) / 2))
      self.reagLabel:ClearAllPoints()
      ns.SnapPoint(self.reagLabel, "RIGHT", self.reagBox, "LEFT", -4, 0)
      self.reagBox:Show(); self.reagHit:Show(); self.reagLabel:Show()
      prev = self.reagLabel
    else
      self.reagBox:Hide(); self.reagHit:Hide(); self.reagLabel:Hide()
    end
  end
  -- Last word on the deposit button: it is placed from a width the footer may set a pass later, and a button
  -- whose rect lands across the glyphs is hidden rather than drawn over the sort. Measured, not assumed -- the
  -- anchor above is right whenever the width it read was the one the button ended up with.
  if self.depItemsBtn and self.depItemsBtn:IsShown() and self.sortBtn and self.sortBtn:IsShown() then
    local dl, dr = self.depItemsBtn:GetLeft(), self.depItemsBtn:GetRight()
    local sl, sr = self.sortBtn:GetLeft(), self.sortBtn:GetRight()
    if dl and dr and sl and sr and dr > sl + 0.5 and dl < sr then self.depItemsBtn:Hide() end
  end
  self.headEdge = prev
  -- The bag window's slot panel reads the containers, and this pass is what a bank change lands on: the
  -- cells are refreshed here while that panel is up, so a bag taken out or put in shows without a reopen.
  if self.slotsWin and self.slotsWin:IsShown() then self:RefreshBankSlots() end
end

function View:AnchorHeader()
  if not self.frame then return end
  local top = Theme:TopInset() + Theme:ContentPad("top")
  local row1 = ROW1_Y + top + Theme:HeadDrop()
  self:FlowHeader()
  if self.bankTab then
    self.bankTab:ClearAllPoints()
    ns.SnapPoint(self.bankTab, "TOPLEFT", self.frame, "TOPLEFT", PAD, -row1)
  end
  Theme:HeaderBand(self.frame, HBAND)
  self:UpdateTabs()
  self:AnchorSearch()
  if self.depositBtn then
    self.depositBtn:ClearAllPoints()
    ns.SnapPoint(self.depositBtn, "BOTTOMLEFT", self.frame, "BOTTOMLEFT", PAD, 7 + Theme:ContentPad("bottom"))
  end
  if self.hint then
    self.hint:ClearAllPoints()
    self.hint:SetPoint("BOTTOMLEFT", PAD, 10 + Theme:ContentPad("bottom"))
  end
  -- Every layout arms the transfer chip, so the button follows a banker opened before this window was
  -- ever laid out, a tab switch, and a snapshot swap, without waiting for a keystroke.
  self:ArmTransfer()
end

function View:AnchorSearch()
  if not self.search then return end
  local tx, b = self.txBtn, self.charBtn
  local row = 34 + Theme:TopInset() + Theme:ContentPad("top")
  -- Right to left: the character picker takes the edge while it stands, then the transfer chip, then
  -- the search box, each one claiming its place only while it is shown. Every one of them is placed on
  -- the pixel grid here, not left for the window's snap pass: this runs again on every changed slot
  -- (UpdateMeta), and a raw offset put back by that repeat had the pass moving the picker and the chip
  -- a frame later -- the header stepping once per move. The bags' own search row is anchored the same
  -- way (Bags:AnchorSearchRow), which is why a piece landing there never stirs its header.
  local prev
  if b and b:IsShown() then
    b:ClearAllPoints()
    ns.SnapPoint(b, "TOPRIGHT", self.frame, "TOPRIGHT", -PAD, -row)
    prev = b
  end
  if tx and tx:IsShown() then
    tx:ClearAllPoints()
    if prev then ns.SnapPoint(tx, "TOPRIGHT", prev, "TOPLEFT", -6, 0)
    else ns.SnapPoint(tx, "TOPRIGHT", self.frame, "TOPRIGHT", -PAD, -row) end
    prev = tx
  end
  self.search:ClearAllPoints()
  ns.SnapPoint(self.search, "TOPLEFT", self.frame, "TOPLEFT", PAD, -row)
  if prev then ns.SnapPoint(self.search, "TOPRIGHT", prev, "TOPLEFT", -6, 0)
  else ns.SnapPoint(self.search, "TOPRIGHT", self.frame, "TOPRIGHT", -PAD, -row) end
end

function View:UpdateCharBtn()
  local b = self.charBtn
  if not b then return end
  b:SetShown(self.mode == "bank")
  if self.mode ~= "bank" then
    if ns.CharPicker then ns.CharPicker:Close() end
    self:AnchorSearch()
    return
  end
  local all = ns.Vault:Chars(true, "bank")
  local key = ns.Vault:ViewKey("bank")
  local on = ns.Vault:Others("bank") > 0 or key ~= ns.Vault:Owner()
  b:SetEnabled(on)
  b:SetAlpha(on and 1 or 0.6)
  if b.caret then b.caret:SetTint(on and "dim" or "faint") end
  if not on and ns.CharPicker then ns.CharPicker:Close() end
  local class, label
  for _, e in ipairs(all) do
    if e.key == key then class = e.class; label = e.name; break end
  end
  if not label and key == ns.Vault:Owner() then
    label = UnitName("player")
    local _, cls = UnitClass("player")
    class = cls
  end
  if not label and on and #ns.Vault:Chars(false, "bank") == 0 then label = ns.L["Hidden"] end
  ns.PaintCharTag(b, label or (key and key:match("^(.-)%-")) or "?", class)
  self:AnchorSearch()
end

-- The bank's bag slots, on the client whose bank tabs are bag slots: the tab is bought and then holds
-- nothing until a bag is put in it, and the bags themselves are items in one container of their own. The
-- panel is the bag window's twin -- same plate, same cells, same drag and close -- so a player who has
-- opened one of them has opened both.
function View:BuildBankSlots()
  if self.slotsWin then return self.slotsWin end
  local w = CreateFrame("Frame", "WarpeeBankSlots", UIParent, "BackdropTemplate")
  Theme:Panel(w, "bg", "stroke")
  Theme:WindowArt(w)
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
    if pp then WarpeeDB.bankSlotsPos = { p = pp, rp = rp, x = x, y = y } end
  end)
  ns.EscClose(w)

  self.slotsTitle = Theme:Title(w, FONT - 1, "band")
  ns.LocalText(self.slotsTitle, "Bank slots")

  local close = ns.CreateGlyphButton(w, "×")
  close:SetScript("OnClick", function() w:Hide() end)
  close.wpeIconPaint = function(s)
    local hot = s.wpeHot and not s.offDuty
    ns.TintMarkX(s, hot and "text" or "dim")
  end
  close.wpeIconPaint(close)
  self.slotsClose = close

  self.slotsCells = {}
  w:SetScript("OnShow", function() self:RefreshBankSlots() end)
  w:Hide()
  self.slotsWin = w
  if ns.Theme and ns.Theme.ApplyWindowAlpha then ns.Theme:ApplyWindowAlpha() end
  self:LayoutBankSlots()
  return w
end

-- How many slots the character bank has, the free first one included; the game answers, so a client that
-- grows the row needs no number here.
function View:BankSlotMax()
  if not (C_Bank and C_Bank.FetchMaxNumBankTabs and Enum and Enum.BankType) then return 0 end
  local ok, n = pcall(C_Bank.FetchMaxNumBankTabs, Enum.BankType.Character)
  return (ok and tonumber(n)) or 0
end

function View:RefreshBankSlots()
  local w = self.slotsWin
  if not (w and self.slotsCells) then return end
  local size = self:CellSize()
  -- Slot 1 is the bank itself and takes no bag; the row is the tabs after it.
  local n = 0
  for slot = 2, self:BankSlotMax() do
    n = n + 1
    local b = self.slotsCells[n]
    if not b then
      b = ns.CreateBankBagSlot(w, slot, size)
      self.slotsCells[n] = b
    end
    b.slot = slot
    b:SetSize(size, size)
    ns.UpdateBankBagSlot(b)
    b:Show()
  end
  for i = n + 1, #self.slotsCells do self.slotsCells[i]:Hide() end
  self:LayoutBankSlots()
end

-- The bag window's own arithmetic, so the two panels are laid out by one set of rules: the skin's
-- header band sizes the top, the content padding sits between the band and the cells and under them,
-- and the plate is fitted to the frame the cells need.
function View:LayoutBankSlots()
  local w = self.slotsWin
  if not (w and self.slotsCells) then return end
  sizeGlyph(self.slotsClose, HBTN - 4)
  -- A little more air than the bag window keeps: eight slots in one row read as a strip, and the name
  -- over them needs the band and the cells apart. Everything is measured off the skin, the bank window
  -- and the cell size, so a bigger font or a bigger cell takes the room it needs.
  local AIR = 6
  local gap = 6
  local pad = PAD + AIR + Theme:ContentPad("side")
  local size, pxGap, step = ns.GridMetrics(w, self:CellSize(), gap)
  gap = pxGap
  local band = Theme:HeaderBand(w, 26)
  local top = Theme:ContentPad("top")
  local head = band and (band + AIR + 4) or (34 + Theme:TopInset())
  local mid = (band or head) / 2 + Theme:TitleDrop() + top
  head = head + top + AIR
  if self.slotsTitle then
    self.slotsTitle:ClearAllPoints()
    ns.SnapPoint(self.slotsTitle, "LEFT", w, "TOPLEFT", pad, -mid)
  end
  if self.slotsClose then
    self.slotsClose:ClearAllPoints()
    ns.SnapPoint(self.slotsClose, "RIGHT", w, "TOPRIGHT", -(6 + Theme:ContentPad("side")), -mid)
  end
  local prev, n = nil, 0
  for _, b in ipairs(self.slotsCells) do
    if b:IsShown() then
      n = n + 1
      ns.SnapSize(b, size, size)
      b:ClearAllPoints()
      if prev then ns.SnapPoint(b, "LEFT", prev, "RIGHT", gap, 0)
      else ns.SnapPoint(b, "TOPLEFT", w, "TOPLEFT", pad, -head) end
      prev = b
    end
  end
  local cols = math.max(n, 1)
  ns.SnapSize(w, Layout.WindowWidth(pad, cols, step, gap),
    head + size + PAD + AIR + Theme:ContentPad("bottom"))
  Theme:FitPlateOf(w)
  ns.SnapWindowSoon(w)
end

function View:ToggleBankSlots()
  local w = self:BuildBankSlots()
  if w:IsShown() then w:Hide(); return end
  w:ClearAllPoints()
  local pp = WarpeeDB and WarpeeDB.bankSlotsPos
  if pp then
    ns.SnapPoint(w, pp.p, UIParent, pp.rp, pp.x, pp.y)
  elseif self.frame then
    ns.SnapPoint(w, "BOTTOMLEFT", self.frame, "TOPLEFT", 0, 6)
  else
    w:SetPoint("CENTER")
  end
  self:RefreshBankSlots()
  w:Show()
  ns.Theme:Raise(w)
end

function View:BuildBuyButtons()
  self.buyBtn = self.buyBtn or {}
  for _, mode in ipairs({ "bank", "warband" }) do
    local bt = not self.buyBtn[mode] and bankTypeFor(mode)
    local b = bt and ns.CreateButton(self.frame, ns.L["Buy tab"], 96, 20, "BankPanelPurchaseButtonScriptTemplate")
    if b then
      b:SetAttribute("overrideBankType", bt)
      b:Hide()
      addTip(b, mode == "warband" and "Buy another Warband bank tab" or "Buy another bank tab",
        function(btn)
          if not btn.cost then return nil end
          local poor = (tonumber(btn.cost) or 0) > GetMoney()
          return { { text = (ns.L["Cost: %s"]):format(ns.FormatMoney(btn.cost)),
                     color = poor and "gaugeHi" or "text" } }
        end, "top")
      self.buyBtn[mode] = b
    end
  end
end

function View:AccountOnly()
  if not self.bankerOpen then return false end
  if self.acctBanker ~= nil then return self.acctBanker end
  local E = Enum and Enum.BankType
  if E and C_Bank and C_Bank.CanViewBank then
    local ok, yes = pcall(C_Bank.CanViewBank, E.Character)
    if ok and yes == false then return true end
  end
  return false
end

-- Only a live bank can be locked: a snapshot is browsable whatever the realm is doing with
-- the bank it was taken from.
function View:Locked()
  if not (self.bankerOpen and not self.snap) then return nil end
  return bankLockMessage(bankTypeFor(self.mode))
end

function View:ModeAvailable(mode)
  if mode == "warband" and not ns.WarbandActive() then return false end
  if mode == "bank" and self:AccountOnly() then return false end
  if not self.bankerOpen and not ns.Vault:Saved(mode) then return false end
  return true
end

function View:EnforceMode()
  if not self:ModeAvailable(self.mode) then
    self:SetMode(self.mode == "bank" and "warband" or "bank")
  end
end

function View:LiveTabMeta(mode)
  local bt = bankTypeFor(mode)
  if not (bt and C_Bank and C_Bank.FetchPurchasedBankTabData) then return nil end
  local ok, data = pcall(C_Bank.FetchPurchasedBankTabData, bt)
  if not (ok and type(data) == "table") then return nil end
  local bags = tabBags(mode)
  -- Which container an entry describes. The tab's own ID is the first answer, and it is taken only when it
  -- lands on a container this mode actually has, so a read that carries IDs in some other space cannot
  -- scatter them over keys no caller asks for. The entry's place in the list stays what it has always been:
  -- the stand-in for a read that carries no ID at all.
  local function containerFor(i, td)
    if td.ID ~= nil then
      for k = 1, #bags do
        if bags[k] == td.ID then return td.ID end
      end
    end
    if type(i) == "number" then return bags[i] end
    return nil
  end
  -- Walked with pairs rather than ipairs: a read keyed by its own tab IDs has no 1..n run for ipairs to
  -- follow, and every tab would come back nameless while the data was sitting right there under its own id.
  local out = nil
  for i, td in pairs(data) do
    if type(td) == "table" and (td.name or td.icon) then
      local bag = containerFor(i, td)
      if bag ~= nil then
        out = out or {}
        out[bag] = { name = td.name, icon = td.icon, depositFlags = td.depositFlags }
      end
    end
  end
  return out
end

function View:TabSel(mode)
  mode = mode or self.mode
  local sel = self.tabSel and self.tabSel[mode]
  if sel == nil then return nil end
  local known = false
  for _, sec in ipairs(self:Sections(mode)) do
    for _, bag in ipairs(sec.ids) do
      if bag == sel then known = true; break end
    end
    if known then break end
  end
  if not known then return nil end
  if self.snap then
    if ns.Vault:Count(mode, sel) <= 0 then return nil end
  elseif (C_Container.GetContainerNumSlots(sel) or 0) <= 0 then
    return nil
  end
  return sel
end

function View:SelectTab(bag)
  local mode = self.mode
  self.tabSel = self.tabSel or {}
  if self.tabSel[mode] == bag then return end
  self.tabSel[mode] = bag or nil
  -- The tab is view state, not a setting: it records where the player was last looking, is read back when
  -- the window is built, and redraws nothing. So it is stored here, not through ns.Setting.
  if WarpeeDB then
    WarpeeDB.bankTabSel = WarpeeDB.bankTabSel or {}
    WarpeeDB.bankTabSel[mode] = bag or nil
  end
  self:HideTabSettings()
  -- A tab scopes the grouped view to its own bag, so the slots the gaps were standing for are not the ones
  -- on screen any more.
  self:DropCatMemory()
  if self.frame and self.frame:IsShown() then self:Layout() end
end

-- The tabs a right-click deposit may aim at, in the order it tries them, for the bank on screen: the tab
-- the player is looking at first, then the tabs whose own deposit rules claim this kind of item, then the
-- rest of that bank. The tab in view wins and the rules sort what the view does not name -- that pair is
-- what keeps taking the click everywhere from scattering a player's tabs, since a piece still lands where the
-- game's own sorting would have put it. The list is kept per view, tab and piece: the deposit path hangs its
-- free-slot walk off the identity of what it is handed, so rebuilding it per click would pay for that walk
-- again on every click.
function View:DepositTabs(info)
  local bt = self.depositType
  if not bt then return nil end
  local acct = Enum and Enum.BankType and Enum.BankType.Account
  local mode = (acct and bt == acct) and "warband" or "bank"
  local bags = tabBags(mode)
  if not (bags and #bags > 0) then return nil end
  -- The tab on screen counts only while it is one of this bank's containers: an id kept from another client's
  -- tab list would otherwise be aimed at first, and a move to a container of the other bank is exactly what
  -- this whole path exists to prevent.
  local sel = self:TabSel(mode)
  if sel then
    local known = false
    for i = 1, #bags do if bags[i] == sel then known = true; break end end
    if not known then sel = nil end
  end
  local id = info and info.itemID
  -- The tab count is part of the key: a tab bought while the window stands changes the set, and a list
  -- built before it would keep the new tab out of every click until the view changed.
  local key = mode .. ":" .. tostring(sel or 0) .. ":" .. tostring(id or 0) .. ":" .. #bags
  local kept = self.depTabs
  if kept and kept.key == key then return kept.tabs end
  local facts = id and itemFacts(id) or nil
  local meta = self:LiveTabMeta(mode)
  local named, rest = {}, {}
  for i = 1, #bags do
    local tab = bags[i]
    if tab ~= sel then
      local flags = meta and meta[tab] and meta[tab].depositFlags
      if facts and flagsClaim(flags, facts) then named[#named + 1] = tab else rest[#rest + 1] = tab end
    end
  end
  local out = {}
  if sel then out[1] = sel end
  for i = 1, #named do out[#out + 1] = named[i] end
  for i = 1, #rest do out[#out + 1] = rest[i] end
  if #out == 0 then return nil end
  self.depTabs = { key = key, tabs = out }
  return out
end

-- Hovering a tab lights that tab's cells and dims the rest, the reading the bag window gives a bag under the
-- cursor. Nothing is dimmed unless something is lit: a tab the picker scoped out, or an empty one, has no cell
-- to light and dimming alone only blanks the window. The dim rides the search's own flag (b.bagMiss), so a
-- query and a hover combine. A snapshot takes part as well -- its vault cells carry wpeBag and answer the same
-- two calls -- so a tab reads the same whether the bank is live or kept.
function View:HighlightTab(bag)
  if not bag then return end
  local st = self.cur
  local live = st and st.live
  if not live then return end
  local hit = false
  for j = 1, #live do
    local b = live[j]
    if b and b.wpeBag == bag and b.holder and b.holder:IsShown() then hit = true; break end
  end
  if not hit then return end
  self.hlTab = bag
  for j = 1, #live do
    local b = live[j]
    if b then
      local on = (b.wpeBag == bag)
      b.bagMiss = (not on) and true or nil
      ns.SetSlotHighlight(b, on, 0.12)
      ns.ApplySearchToButton(b, self.filters)
    end
  end
end

function View:ClearTabHighlight()
  local bag = self.hlTab
  self.hlTab = nil
  if not bag then return end
  local st = self.cur
  local live = st and st.live
  if not live then return end
  for j = 1, #live do
    local b = live[j]
    if b then
      b.bagMiss = nil
      ns.SetSlotHighlight(b, false)
      ns.ApplySearchToButton(b, self.filters)
    end
  end
end

-- Bank tab plumbing. Read all of this before changing any of it.
--
-- The bank that a right click in a bag deposits into is BankFrame own tab type and nothing
-- else. The game reads BankFrame:GetActiveBankType() inside its own container click handler
-- and hands the answer straight to a protected call. So that type has to be set by the game
-- itself, off a real hardware press on the game own tab button. Set it from here and the
-- value carries our taint, the secure handler picks the taint up the moment it reads it, and
-- from then on every right click in every bag is refused, not only the ones aimed at a bank.
--
-- Never do any of these, here or anywhere else:
--   * write the bank panel type, or call BankFrame:SetTab, SelectDefaultTab, or any other
--     setter on that tab system. Every one of them lands in that same protected deposit.
--   * SetScript on BankFrame or on anything inside it. It taints the frame, and the taint
--     reaches the secure bank work: the tab purchase button stops answering, and item use
--     goes with it, since the game reads BankFrame on every bag right click. HookScript and
--     hooksecurefunc are fine, they add a handler and never replace one.
--   * reparent a tab button. Its OnClick reaches its tab system through GetParent, so a
--     button hung on one of our frames dies on a nil call inside the game own template.
--     Move the whole tab system instead and only anchor the button, since SetPoint may
--     cross the frame hierarchy freely while parenting may not.
--     PinBlizzTabs is the one call that writes SetParent on a tab button and it is not
--     this: it puts the button back on the tab system it came from, and the pool parents
--     every button there already, so the branch never fires. It exists for the client
--     that parents one somewhere else, and putting it back is the repair, not the fault.
--   * call BankFrame:Hide(). That fires BANKFRAME_CLOSED and ends the banker session.
--   * press a tab button for the user with Click(). A press we make is our own execution, so
--     the type it sets is just as tainted as if we had written it by hand.
--
-- Safe on frames the game owns, and the whole of what this code uses: SetParent, points,
-- SetAlpha, SetHitRectInsets, SetFrameStrata, SetFrameLevel, Show, EnableMouse, HookScript,
-- hooksecurefunc, and reading anything at all. Both entry points sit out combat lockdown:
-- frames the game owns can refuse a move in there, and none of this is worth finding that
-- out mid fight.

local BLIZZ_TAB = {}

-- Reading the type is always safe, and this is the only direction that runs from the game to
-- us. The open path needs it because the game selects its own first available tab every time
-- the bank opens, so a tab we remembered from last time would sit there claiming a bank that
-- a right click does not go to.
function View:BlizzMode()
  local F = BankFrame
  if not (F and F.GetActiveBankType) then return nil end
  local ok, bt = pcall(F.GetActiveBankType, F)
  if not (ok and bt) then return nil end
  local acct = Enum and Enum.BankType and Enum.BankType.Account
  return (acct and bt == acct) and "warband" or "bank"
end

-- Every line in here is load bearing, so keep the lot:
--   the tab system moves into our window because a button only takes mouse input while its
--     whole parent chain is shown, and BankFrame itself stays in the hidden holder so its
--     slot grid can never catch a click of ours;
--   alpha 0 is how the strip disappears without being hidden, since a hidden frame takes no
--     clicks at all;
--   the hit rect is zeroed because the game insets it to suit its own wide button, and those
--     insets ate most of a 52 pixel tab;
--   the strata is copied because frame level only orders frames within one strata, and our
--     windows sit in a higher strata than BankFrame does;
--   our own tab gives its mouse up whenever the game's button is pinned over it and can take
--     the click, and takes it back where that button is not shown, where no banker is open, or
--     where the click would only walk our own view (see the loop);
--   everything else in that strip loses its mouse, because it is invisible inside our window
--     and must not catch anything.
function View:PinBlizzTabs()
  if InCombatLockdown() then return end
  local TS = BankFrame and BankFrame.TabSystem
  local host = self.frame
  if not (TS and host) then return end
  local blizzMode = self.bankerOpen and self:BlizzMode() or nil
  if TS:GetParent() ~= host then TS:SetParent(host) end
  TS:Show()
  TS:SetAlpha(0)
  TS:EnableMouse(false)
  TS:SetFrameStrata(host:GetFrameStrata())
  TS:SetFrameLevel(host:GetFrameLevel() + 20)
  for _, c in ipairs({ TS:GetChildren() }) do
    if c.EnableMouse then c:EnableMouse(false) end
  end
  for mode, btn in pairs(BLIZZ_TAB) do
    local own = (mode == "bank") and self.bankTab or self.wbTab
    if own then
      -- A click that switches the bank belongs to the game: only its own tab may set the bank
      -- type the deposit follows, so the invisible game button takes that click and our view is
      -- walked over to match (Activate follows the same type from the other side). Two cases
      -- stay ours: the game's button is not shown when this realm cannot view that bank, and
      -- with no banker open the strip is dead and a click only moves our own snapshot. While
      -- another character's bank is on screen the same rule keeps one tab each, the game's
      -- button holding the bank our view is not on, ours holding the tab of the bank the panel
      -- already has, which is the way back to the live bank (SetMode on the mode already shown).
      local on = (self.bankerOpen and btn:IsShown() and own:IsShown()
                  and not (self.snap and mode == blizzMode)) and true or false
      if btn:GetParent() ~= TS then btn:SetParent(TS) end
      btn:ClearAllPoints()
      btn:SetAllPoints(own)
      btn:SetAlpha(0)
      btn:SetHitRectInsets(0, 0, 0, 0)
      btn:SetFrameStrata(own:GetFrameStrata())
      btn:SetFrameLevel(own:GetFrameLevel() + 5)
      btn:EnableMouse(on)
      own:EnableMouse(not on)
    end
  end
end

-- Two independent paths walk our view over to the tab the game just picked, because a post
-- hook is lost whenever the call it follows errors before returning: the bank panel type
-- setter, which the game runs as the first line of its own SetTab, and the button own
-- OnClick. Either one alone is enough. The two flags are apart on purpose, since the bank
-- panel may not exist the first time through and one shared flag would burn that hook for
-- the session. The game lays its tab strip out again on its own, which tears the button off
-- our tab, so both calls that do it pin it back. Its OnEnter
-- opens a tooltip whenever it reads the label as truncated, which it is once the button is
-- squeezed onto our tab, so the hook closes it again.
function View:AttachBlizzTabs()
  if InCombatLockdown() then return end
  local F = BankFrame
  if not (F and F.GetTabButton and F.characterBankTabID and F.accountBankTabID) then return end
  for _, e in ipairs({ { "bank", F.characterBankTabID }, { "warband", F.accountBankTabID } }) do
    local mode, own = e[1], (e[1] == "bank") and self.bankTab or self.wbTab
    local ok, btn = pcall(F.GetTabButton, F, e[2])
    btn = (ok and btn) or nil
    if own and btn and BLIZZ_TAB[mode] ~= btn then
      BLIZZ_TAB[mode] = btn
      btn:HookScript("OnEnter", function()
        if not own:IsShown() then return end
        ns.SetBg(own, Theme:C("panelHi"))
        ns.SetEdge(own, Theme:C("accent"))
        own.Text:SetTextColor(Theme:C("accent"))
        if GameTooltip then GameTooltip:Hide() end
      end)
      btn:HookScript("OnLeave", function()
        ns.SetBg(own, Theme:C("panel"))
        self:UpdateTabs()
      end)
      btn:HookScript("OnClick", function()
        if self.frame and self.frame:IsShown() then self:SetMode(mode) end
      end)
    end
  end
  if not self.tabHooked and F.SetTab then
    self.tabHooked = true
    hooksecurefunc(F, "SetTab", function() self:PinBlizzTabs() end)
    if F.RefreshTabVisibility then
      hooksecurefunc(F, "RefreshTabVisibility", function() self:PinBlizzTabs() end)
    end
  end
  if not self.typeHooked and F.BankPanel and F.BankPanel.SetBankType then
    self.typeHooked = true
    hooksecurefunc(F.BankPanel, "SetBankType", function(_, bt)
      local acct = Enum and Enum.BankType and Enum.BankType.Account
      local want = (acct and bt == acct) and "warband" or "bank"
      if self.frame and self.frame:IsShown() then self:SetMode(want) end
    end)
  end
  self:PinBlizzTabs()
end

function View:UpdateTabs()
  local function paint(btn, on)
    if not btn then return end
    -- The open mode is told by the accent border and by the label standing at full ink while the other
    -- mode's sits dim -- never by painting the text accent, which read as the word being filled in.
    btn.Text:SetTextColor(Theme:C(on and "text" or "dim"))
    ns.SetEdge(btn, Theme:C(on and "accent" or "stroke"))
  end
  paint(self.bankTab, self.mode == "bank")
  paint(self.wbTab, self.mode == "warband")
  local row1 = ROW1_Y + Theme:TopInset() + Theme:HeadDrop() + Theme:ContentPad("top")
  local bankOn = self:ModeAvailable("bank")
  if self.bankTab then self.bankTab:SetShown(bankOn) end
  local last = bankOn and self.bankTab or nil
  if self.wbTab then
    local wbOn = self:ModeAvailable("warband")
    self.wbTab:SetShown(wbOn)
    self.wbTab:ClearAllPoints()
    if bankOn then
      -- Snapped like every other mark in this row: the tab and the slot count hanging off its right edge
      -- are re-anchored on every pass, and a raw offset left the window's snap pass to move them a frame
      -- later, so each relayout showed the pair settling by a pixel.
      ns.SnapPoint(self.wbTab, "LEFT", self.bankTab, "RIGHT", 4, 0)
    else
      ns.SnapPoint(self.wbTab, "TOPLEFT", self.frame, "TOPLEFT", PAD, -row1)
    end
    if wbOn then last = self.wbTab end
  end
  if self.freeText and last then
    self.freeText:ClearAllPoints()
    ns.SnapPoint(self.freeText, "LEFT", last, "RIGHT", 12, 0)
  end
  self:AttachBlizzTabs()
end

function View:SetMode(mode)
  if not self:ModeAvailable(mode) then return end
  if mode == self.mode and self.cur then
    -- Clicking the tab of the mode already on screen is the way out of another
    -- character's snapshot: with the banker still open it asks for the live view
    -- back. Without a banker there is no live view, so the click stays a no-op.
    if self.snap and self.bankerOpen and ns.Vault:SetView("bank", nil) then
      self:UpdateCharBtn()
      if self:ApplySnap() then self:Activate(self.mode) else self:Repaint() end
    end
    return
  end
  self:HideTabSettings()
  self.mode = mode
  self:ApplySnap()
  self:UpdateTabs()
  self:Activate(mode)
end

local TAB_SIZE, TAB_GAP = 33, 4
local TAB_FALLBACK_ICON = [[Interface\Icons\INV_Misc_QuestionMark]]

-- Three states the eye has to tell apart at a glance: the selected tab, the one under the cursor, and
-- the rest. The selected one alone wears the accent edge and an accent underbar and shows its icon at
-- full strength; hover only lifts the plate and half-brightens the icon, so a tab being pointed at can
-- never be mistaken for the one that is open (the old paint gave hover the same accent edge as select,
-- which is what hid which tab the view was actually scoped to). Idle tabs sit dim so the open one stands
-- out of the row on its own, Everything included.
local function paintStripTab(b)
  local on, hot = b.wpeOn, b.wpeHot
  ns.SetBg(b, Theme:C((on or hot) and "panelHi" or "panel"))
  ns.SetEdge(b, Theme:C(on and "accent" or "stroke"))
  if b.wpeIcon then b.wpeIcon:SetAlpha(on and 1 or (hot and 0.85 or 0.5)) end
  if b.wpeUnder then b.wpeUnder:SetShown(on and true or false) end
end

function View:StripEntries(mode)
  local list = { { bag = nil } }
  for _, sec in ipairs(self:Sections(mode)) do
    for _, bag in ipairs(sec.ids) do
      local n
      if self.snap then n = ns.Vault:Count(mode, bag)
      else n = C_Container.GetContainerNumSlots(bag) or 0 end
      if n > 0 then list[#list + 1] = { bag = bag } end
    end
  end
  return list
end

-- The buy cell follows the last tab, or heads the strip when the character owns no tab at all:
-- that strip is hidden, and the game's own purchase prompt lives in the panel we keep in the
-- hidden holder, so this cell is the only way to a first bank tab.
function View:PlaceBuyCell(x)
  local buy = self.buyBtn and self.buyBtn[self.mode]
  if not buy then return end
  ns.SnapBox(buy, TAB_SIZE, TAB_SIZE)
  buy:ClearAllPoints()
  ns.SnapPoint(buy, "BOTTOMLEFT", self.frame, "TOPLEFT", x, 6)
  if buy.Text then buy.Text:SetText("") end
  if not (buy.wpeMarkX or buy.wpeMarkPlus) then
    ns.MarkPlus(buy)
    -- Dim at rest, text under the pointer, with no accent -- the same quiet paint the header marks wear,
    -- so the add-a-tab plus sits in the strip without shouting.
    buy.wpeIconPaint = function(s)
      local hot = s.wpeHot and not s.offDuty
      ns.TintMarkX(s, hot and "text" or "dim")
    end
  end
  if buy.Repaint then buy:Repaint() end
  local cost = (self.bankerOpen and not self.snap) and purchasableCost(bankTypeFor(self.mode)) or nil
  buy:SetShown(cost ~= nil)
end

-- On the Forever client every character bank tab after the first one is a bag socket: it holds no slots at
-- all until a bag is dropped into it. The bags live as items in one container, one slot per tab, and the
-- game's own pickup call is what moves a bag in, swaps it, or hands it back to the cursor. Nothing of the
-- client's socket panel survives our window, so the tab itself is the place to drop one.
local SOCKET_BAG = Enum.BagIndex and Enum.BagIndex.Characterbanktab
local SOCKET_BASE = Enum.BagIndex and Enum.BagIndex.CharacterBankTab_1

-- The socket a tab's bag lives in, or nil for a tab that has none: tab one is the fixed base bank the
-- client opens with, and everything outside the Forever client keeps the bags it always had.
function View:TabBagSocket(bag)
  if not (ns.IsForever and bag and SOCKET_BAG and SOCKET_BASE) then return nil end
  if self.mode ~= "bank" then return nil end
  local socket = bag - SOCKET_BASE + 1
  if socket < 2 then return nil end
  return socket
end

function View:TabHasBag(socket)
  if not socket then return nil end
  local loc = ItemLocation and ItemLocation:CreateFromBagAndSlot(SOCKET_BAG, socket)
  return (loc and C_Item.DoesItemExist(loc)) or nil
end

-- Both the drag off a tab and the drop onto it go through the same pickup: with an empty cursor it lifts the
-- bag out, with a bag it places or swaps it, and with anything else the game itself refuses.
function View:PickupTabBag(bag)
  local socket = self:TabBagSocket(bag)
  if not (socket and C_Container and C_Container.PickupContainerItem) then return end
  if InCombatLockdown() then return end
  C_Container.PickupContainerItem(SOCKET_BAG, socket)
end

-- The strip of bank tabs hangs off the window's top edge: six points of air, then the tabs and the buy cell.
-- The window's footprint is therefore the frame plus that strip. Both figures are measured from the frame's own
-- top-left corner, and both are what the cap and the on-screen clamp leave room for: without them the window stops
-- at its share of the screen and pushes the tabs off the top edge, or stands at the right edge with its strip
-- running past it.
function View:StripMetrics()
  local n = 0
  for i, b in ipairs(self.tabBtns or {}) do
    if b:IsShown() then n = i end
  end
  local buy = self.buyBtn and self.buyBtn[self.mode]
  local hasBuy = (buy and buy:IsShown() and true) or false
  if n < 2 and not hasBuy then return 0, 0 end
  local def = Theme.SkinDef and Theme:SkinDef()
  local x0 = 6 + (def and (tonumber(def.outX or def.out) or 0) or 0)
  local w = x0 + TAB_SIZE
  if n > 0 then w = x0 + (n - 1) * (TAB_SIZE + TAB_GAP) + TAB_SIZE end
  if hasBuy then w = math.max(w, x0 + n * (TAB_SIZE + TAB_GAP) + TAB_SIZE) end
  return 6 + TAB_SIZE, w
end

-- The strip is part of the window's footprint (see StripMetrics), and the client's own clamp only knows the
-- frame: a window dragged to the top edge stood with its tabs above the screen, and one dragged to the right
-- edge with the end of the strip past it. The client clamps the frame while it is being dragged and cannot be
-- told about a child, so the whole footprint is put back inside once the drag lets go, and the spot it then
-- stands on is the one written down.
function View:FitFootprint()
  local f = self.frame
  if not f then return false end
  local stripH, stripW = self:StripMetrics()
  -- Only the part of the strip that reaches past the frame's own right edge takes room from that edge: a window
  -- wider than its strip is already the wider of the two.
  local over = math.max(0, stripW - (f:GetWidth() or 0))
  return ns.FitOnScreen(f, "bankPos", stripH, over)
end

function View:RefreshStrip()
  local f = self.frame
  if not f then return end
  -- The strip is rebuilt here (a mode switch, a tab bought or the client's own tab hover), and a tab
  -- re-used or hidden under the cursor owes no OnLeave, so a lit tab is let go with it.
  self:ClearTabHighlight()
  self.tabBtns = self.tabBtns or {}
  local entries = self:StripEntries(self.mode)
  local def = Theme.SkinDef and Theme:SkinDef()
  local x = 6 + (def and (tonumber(def.outX or def.out) or 0) or 0)
  if #entries < 2 then
    for _, b in ipairs(self.tabBtns) do b:Hide() end
    self:PlaceBuyCell(x)
    return
  end
  local meta = (not self.snap) and self:LiveTabMeta(self.mode) or nil
  local sel = self:TabSel(self.mode)
  for i, e in ipairs(entries) do
    local b = self.tabBtns[i]
    if not b then
      b = CreateFrame("Button", nil, f, "BackdropTemplate")
      ns.SnapBox(b, TAB_SIZE, TAB_SIZE)
      ns.PixelBackdrop(b)
      ns.SetBg(b, Theme:C("panel"))
      ns.SetEdge(b, Theme:C("stroke"))
      -- The accent bar that ties the open tab to the window it scopes, drawn under the plate's bottom
      -- edge. Shown for the selected tab alone (paintStripTab); it is the loudest of the three cues.
      local under = Theme:Rect(b, "accent", "OVERLAY")
      under:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 1, 3)
      under:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", -1, 3)
      ns.PixelLine(under, 2)
      under:Hide()
      b.wpeUnder = under
      Theme:Track(b, function(s) paintStripTab(s) end)
      b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      b:SetScript("OnEnter", function(s) s.wpeHot = true; paintStripTab(s); self:HighlightTab(s.wpeBag) end)
      b:SetScript("OnLeave", function(s) s.wpeHot = nil; paintStripTab(s); GameTooltip:Hide(); self:ClearTabHighlight() end)
      b:SetScript("OnClick", function(s, button)
        if button == "RightButton" then self:OpenTabSettings(s.wpeBag)
        else self:SelectTab(s.wpeBag) end
      end)
      if ns.IsForever then
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", function(s) self:PickupTabBag(s.wpeBag) end)
        b:SetScript("OnReceiveDrag", function(s) self:PickupTabBag(s.wpeBag) end)
      end
      ns.AddTip(b, function(s) return s.wpeTip end, "top", function(s)
        local lines = {}
        if self.bankerOpen and not self.snap then
          if s and s.wpeSocket then
            lines[#lines + 1] = { text = s.wpeHasBag and ns.L["Drop a bag here to swap it"]
                                                   or ns.L["Drop a bag here to use this tab"], color = "dim" }
            if s.wpeHasBag then
              lines[#lines + 1] = { text = ns.L["Drag the bag off to remove it"], color = "dim" }
            end
          end
          lines[#lines + 1] = { text = ns.L["Right-click to edit"], color = "dim" }
        end
        return lines
      end)
      self.tabBtns[i] = b
    end
    local ic = b.wpeIcon
    if not ic then
      ic = b:CreateTexture(nil, "ARTWORK")
      ic:SetPoint("TOPLEFT", 3, -3)
      ic:SetPoint("BOTTOMRIGHT", -3, 3)
      ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      b.wpeIcon = ic
    end
    local m = e.bag ~= nil and ((meta and meta[e.bag]) or ns.Vault:TabMeta(self.mode, e.bag)) or nil
    if e.bag == nil then
      ic:SetTexture(nil)
      if ic.SetAtlas then ic:SetAtlas("bag-main") end
      b.wpeTip = ns.L["Everything"]
    else
      if m and m.icon then ic:SetTexture(m.icon) else ic:SetTexture(TAB_FALLBACK_ICON) end
      if m and m.name and m.name ~= "" then b.wpeTip = m.name
      else b.wpeTip = (ns.L["Tab %d"]):format(i - 1) end
    end
    b.wpeBag = e.bag
    b.wpeSocket = self:TabBagSocket(e.bag)
    b.wpeHasBag = self:TabHasBag(b.wpeSocket)
    b.wpeOn = (e.bag == sel) or nil
    paintStripTab(b)
    b:ClearAllPoints()
    ns.SnapPoint(b, "BOTTOMLEFT", f, "TOPLEFT", x + (i - 1) * (TAB_SIZE + TAB_GAP), 6)
    b:Show()
  end
  for j = #entries + 1, #self.tabBtns do self.tabBtns[j]:Hide() end
  self:PlaceBuyCell(x + #entries * (TAB_SIZE + TAB_GAP))
end

-- The tab editor is the game's own popup, so its icon list, search and deposit settings are the game's.
-- Three things are done first: it is parented out to UIParent (BankFrame lives in the hidden holder, so
-- nothing under BankPanel is ever drawn), it is handed tab data because the panel's own cache comes back empty
-- on the path we open it by, and it goes to the guild bank's popup skinner so the two cannot drift apart.
function View:TabSettings()
  local panel = BankFrame and BankFrame.BankPanel
  local pop = panel and panel.TabSettingsMenu
  if not (pop and pop.OnOpenTabSettingsRequested) then return nil end
  if not pop.wpeMoved then
    pop.wpeMoved = true
    pop:SetParent(UIParent)
    pop:SetFrameStrata("DIALOG")
    pop:SetClampedToScreen(true)
    pop.GetBankPanel = function()
      return { GetTabData = function(_, tabID) return self:TabData(tabID) end }
    end
    if ns.SkinIconPopup then ns.Guard("skin icon popup", ns.SkinIconPopup, pop) end
  end
  return pop
end

-- The menu asks the panel for the tab it was opened on and draws itself from the answer, and
-- the panel answers from a cache of purchased tabs. Opened straight from our strip that
-- answer comes back empty, and the menu sits on its blank defaults until a bank type switch
-- resets the panel underneath it. The live read is asked first instead; the panel's own
-- answer stays as the second source, for a bank type the live read refuses.
function View:TabData(tabID)
  local bt = bankTypeFor(self.mode)
  if bt and C_Bank and C_Bank.FetchPurchasedBankTabData then
    local ok, data = pcall(C_Bank.FetchPurchasedBankTabData, bt)
    if ok and type(data) == "table" then
      -- Same walk as LiveTabMeta takes, and for the same reason: a read keyed by its own tab IDs is skipped
      -- whole by ipairs, and the panel below then has to answer for a tab the live read had all along.
      for _, td in pairs(data) do
        if type(td) == "table" and td.ID == tabID then return td end
      end
    end
  end
  local panel = BankFrame and BankFrame.BankPanel
  if panel and panel.GetTabData then return panel:GetTabData(tabID) end
  return nil
end

function View:HideTabSettings()
  local pop = self:TabSettings()
  if pop and pop:IsShown() then pop:Hide() end
end

function View:OpenTabSettings(bag)
  if bag == nil or not (self.bankerOpen and not self.snap) then return end
  if InCombatLockdown() then return end
  local pop = self:TabSettings()
  if not pop then return end
  -- The strip of bank tabs hangs off the window's right edge, and the menu opened at that
  -- edge sat on top of the icon the player had just right clicked. It opens past the top tab
  -- instead, and past the window itself when there is no strip to clear.
  local anchor
  for _, b in ipairs(self.tabBtns or {}) do
    if b:IsShown() then anchor = b end
  end
  pop:ClearAllPoints()
  if not (self.frame and self.frame:IsShown()) then
    pop:SetPoint("CENTER")
  elseif anchor then
    ns.SnapPoint(pop, "TOPLEFT", anchor, "TOPRIGHT", 8, 0)
  else
    ns.SnapPoint(pop, "TOPLEFT", self.frame, "TOPRIGHT", 8, 0)
  end
  -- The game's own path, so a second right click on the tab that is already open closes the
  -- popup instead of moving it. A right click on another tab while it is up retargets it:
  -- the menu only ever moves to what the game itself selects, and nothing here does that.
  if pop:IsShown() and pop.GetSelectedTabID and pop:GetSelectedTabID() ~= bag then
    pop:OnNewBankTabSelected(bag)
    return
  end
  pop:OnOpenTabSettingsRequested(bag)
end

function View:Activate(mode)
  if self.bankerOpen and not self.snap then
    local bm = self:BlizzMode()
    -- The panel's type is the game's own pick and is usually the truth: a click on its tab, or the tab
    -- it selected on open. It is not the truth when the bank it names cannot be viewed where we stand:
    -- the warband portal opens with the character tab still selected, because the client only learns the
    -- portal's kind a moment after the window is up, and following that would put back the tab
    -- OnBankOpened had just ruled out -- with the deposit type that goes with it.
    if bm and bm ~= mode and self:ModeAvailable(bm) then
      mode = bm
      self.mode = bm
      self:ApplySnap()
      self:UpdateTabs()
    end
  end
  local st = self:State(mode)
  local prev = self.cur
  if prev and prev ~= st then
    prev.filling = nil
    if prev.content then prev.content:Hide() end
  end
  self.cur = st
  self:DropCatMemory()
  self.depositType = self.bankerOpen and bankTypeFor(mode) or nil
  ns.RefreshBagDim()
  st.content:Show()
  -- A tab or a mode change puts a different lot of slots up, and a scroll left over from the last one would
  -- open the new picture halfway down it: the pass that follows starts from the top.
  if ns.ScrollTo then ns.ScrollTo(self.frame, 0) end
  self:Layout()
  self:PinBlizzTabs()
end

-- Start a pass: claim set, position list and pool cursor start empty. The slot->cell map is deliberately NOT
-- per pass: a pass can be cut short when a touch sweep takes the draw token, and a map rebuilt per pass would
-- miss those entries and rebind their cells -- a deposit then rebinds more cells than it paints. A cell
-- hidden for a pass keeps its binding.
function View:BeginPass(st)
  wipe(st.claim)
  wipe(st.live)
  -- The slots this pass draws, rebuilt by the Plan below: a miss takes only a cell bound to none
  -- of these, so one arrival cannot steal a later entry's cell and cascade down the plan.
  wipe(st.planned)
  -- One cursor per pool: the two kinds are handed out side by side through their own lists, and a single
  -- cursor walking both would start in the middle of whichever one it was not counting.
  st.free, st.bfree = 1, 1
end

-- The cell for a plan entry: the one already showing this slot, else the next free cell. Cells are keyed by
-- the slot they show, not by the place they stand in: the plan is a compacted list of pieces, so one arrival
-- or departure shifts every entry behind it while the slots have not moved -- handed out by index, every cell
-- repainted with its neighbour's item (2057 paints against 2191 bank and 794 bag cells in one withdrawal).
-- Keyed, cells are only moved, and paint is left to the pieces that really changed.
function View:Acquire(st, c, bare)
  -- The kind of cell this entry wants, and never the wrong one: a snapshot draws what another character's
  -- containers held and is handed its own pool whatever the slot reads, while a live slot that answers
  -- nothing for an item is drawn by the bare cell (see ns.CreateBareCell: an empty slot cannot use, ring,
  -- count or dim anything, so it needs none of the machinery that can).
  bare = (bare and not self.snap) and true or false
  local pool = self.snap and st.vpool or (bare and st.bpool or st.pool)
  local key = c.bag * 1000 + c.slot
  local own = st.byKey and st.byKey[key]
  -- The key is not enough on its own: a slot that has just been filled is still keyed to the bare cell it
  -- was drawn by, and that cell cannot draw an item, while a slot that has just emptied is keyed to a heavy
  -- one. Either is claimed by nobody -- the miss below looks for a cell of the kind this entry wants -- and
  -- the pass hides the one it left behind (HideUnclaimed).
  if own and (own.wpeBare and true or false) == bare and not st.claim[own] then
    st.claim[own] = true
    return own
  end
  -- A miss takes a cell bound to no slot of this pass (a departure, a never-bound cell) -- never
  -- just the first unclaimed cell, which is usually a later entry's own cell still waiting its
  -- turn: stealing it orphaned that entry, which missed and stole the next, so a single arrival
  -- repainted the whole tail of the plan. Nothing free means the plan outgrew the pool (genuine
  -- arrivals), and the pool grows below instead of stealing.
  local planned = st.planned
  local i, n = (bare and st.bfree or st.free) or 1, #pool
  while i <= n do
    local b = pool[i]
    if not st.claim[b] then
      local bk = b.wpeBag and (b.wpeBag * 1000 + (b.wpeSlot or 0)) or nil
      if not bk or not (planned and planned[bk]) then
        if bare then st.bfree = i + 1 else st.free = i + 1 end
        st.claim[b] = true
        return b
      end
    end
    i = i + 1
  end
  -- A snapshot cell is our own plain button (see ns.CreateVaultButton): no template under it, no
  -- secure handler on its path, so building it in combat is like building any of our frames. The
  -- heavy live cell is the one that cannot, and it alone is held back -- otherwise a remembered
  -- bank opened in combat came up empty, though nothing on it was ever protected.
  if InCombatLockdown() and not self.snap then self.cold = true; return nil end
  -- The one part of a pass that is a widget being built rather than moved, and the whole difference
  -- between a first open and every open after it: the button is made here and never before.
  local made
  if self.snap then
    made = ns.CreateVaultButton(st.content)
  else
    made = bare and ns.CreateBareCell(st.content) or ns.CreateItemButton(st.content, 0, 1)
  end
  made.view = st
  n = #pool + 1
  pool[n] = made
  if bare then st.bfree = n + 1 else st.free = n + 1 end
  st.claim[made] = true
  return made
end

-- Hide every cell the pass did not hand out: the piece it shows is not in this pass's plan (it left, or the
-- view switched), and its place is drawn as something else now -- a held hole's crosshair, a caption,
-- nothing. Hidden, not wiped: the binding and the picture stay on the cell, so a piece that comes back is
-- shown again with nothing to paint. Runs after the fill, because until the pass reaches an entry the cell
-- it will not claim is still the picture of a slot that has just moved or gone.
function View:HideUnclaimed(st)
  local pools = self.snap and { st.vpool } or { st.pool, st.bpool }
  for _, pool in ipairs(pools) do
    for _, b in ipairs(pool) do
      local h = b.holder
      if not st.claim[b] and h and h:IsShown() then h:Hide() end
    end
  end
end

function View:HideSlots()
  for _, st in pairs(self.state) do
    for _, pool in ipairs({ st.pool, st.bpool, st.vpool }) do
      for _, b in ipairs(pool or {}) do
        if b.holder and b.holder:IsShown() then b.holder:Hide() end
      end
    end
    st.shown, st.paintKey = 0, nil
    st.free, st.bfree = 1, 1
    wipe(st.byKey)
    if st.claim then wipe(st.claim) end
    if st.live then wipe(st.live) end
  end
end

-- There is no warm here, and there should not be. A cell is built the first time a pass needs it, out of
-- combat: the heavy one comes from ContainerFrameItemButtonTemplate and cannot be created in combat (the
-- taint rule above), so Acquire refuses it there and the window draws what it already has. Pre-building the
-- pools at login was tried and taken out again: the client charges the allocation and layout of every new
-- frame to the add-on, and two hundred cells at once landed as one frame after the world loaded -- with
-- nothing open and nothing asked for.

function View:PaintKey(size)
  -- The view is part of a cell's paint recipe, so it is part of this key and not only a flag the pass
  -- reads per cell: the ring reads the view (by item class versus by bag), and a switch moves every cell
  -- to a new plan index, so a cell that happens to keep its slot across the switch has nothing else to
  -- tell it the recipe changed. Without it here the switch decided repaint was false and trusted the
  -- per-cell flag alone, which only covers the cells a pass reaches and only for the one thing that
  -- flag names. In the key, the switch rebuilds every cell once, whatever else the view moved.
  return table.concat({ size, Bags.slotStyle or "tile", Bags.styleGen or 0,
                        Bags.qualityBorder and 1 or 0, Bags.qualityColorIlvl and 1 or 0,
                        Bags.trackColorIlvl and 1 or 0,
                        Bags.junkCoin and 1 or 0, Bags.reagentTint and 1 or 0, Bags.ammoTint and 1 or 0,
                        Bags.unusableBorder and 1 or 0, self:CatMode() and "cat" or "grid",
                        (self.tabSel and self.tabSel[self.mode]) or 0 }, ":")
end

-- Grouped mode is on whenever the player set it, tab pick or not. A tab and a category grouping
-- narrow the same slots on different axes, so they compose: picking a tab scopes the categories to
-- that one tab's slots (see CatBags) rather than switching the whole window back to a flat grid. The
-- per-tab and everything views share one category container and differ only in which slots feed it.
function View:CatMode()
  return WarpeeDB and WarpeeDB.bankView == "cat"
end

-- The bags the category bucketer walks: the whole mode normally, or just the selected tab's bag when
-- one is picked, so the grouping covers exactly the slots on screen. Mirrors the plain grid's
-- `only = TabSel` scoping, kept 1:1 with it so a tab shows the same slots either way.
function View:CatBags(mode)
  local only = self:TabSel(mode)
  if only then return { only } end
  return self:ModeBags(mode)
end

-- The containers of the current mode, flattened from Sections, for the category bucketer to walk.
function View:ModeBags(mode)
  local out = {}
  for _, sec in ipairs(self:Sections(mode)) do
    for _, bag in ipairs(sec.ids) do out[#out + 1] = bag end
  end
  return out
end

-- Set the held item down when a drop lands on the bank body instead of a cell. Where it goes depends
-- on where the piece came from: one already in this mode's own containers (a missed cell) goes back to
-- its slot on ClearCursor, untouched; anything from elsewhere — the character's bags, a worn slot, the
-- other bank mode — is deposited into the first container of the current mode with room, through the
-- same PutItemInBag the game's bank-slot buttons use. So dragging from bags onto the bank body stores
-- it, and dragging from the bank onto its own body just puts it back. Never on a snapshot: another
-- character's bank has no live container to place into, so the piece is left on the cursor. Reads the
-- cursor and places through unprotected calls only, driven by the player's release, so it stays taint
-- free.
function View:DropToBackground()
  if self.snap or not CursorHasItem() then return end
  local ctype = GetCursorInfo()
  if ctype ~= "item" then return end
  if self:CursorInMode() then
    -- A split off the cursor came from this mode's own containers: land it in a named empty slot so
    -- it stays its own stack, the way the bags do. A wholly lifted piece still goes back to its slot.
    if self:CursorIsSplit() then self:StowToEmptySlot() end
  elseif self:CursorIsSplit() then
    -- A split from elsewhere (the bags, a worn slot, the other mode) is deposited into a named empty
    -- slot for the same reason: the general stow below would merge it into a matching partial stack.
    self:StowToEmptySlot()
  else
    for _, bag in ipairs(self:ModeBags(self.mode)) do
      if not CursorHasItem() then break end
      if (select(1, C_Container.GetContainerNumFreeSlots(bag)) or 0) > 0 then
        local inv = C_Container.ContainerIDToInventoryID(bag)
        if inv then PutItemInBag(inv) end
      end
    end
  end
  ClearCursor()
  self:Layout()
  if ns.Options and ns.Options.RefreshOpen then ns.Options:RefreshOpen() end
end

-- Does the cursor hold a split-off piece? The origin slot still carries the same item when only
-- part of its stack was lifted, while a wholly picked-up stack leaves it empty. Read-only.
function View:CursorIsSplit()
  if not (C_Cursor and C_Cursor.GetCursorItem) then return false end
  local loc = C_Cursor.GetCursorItem()
  if not (loc and loc.IsBagAndSlot and loc:IsBagAndSlot()) then return false end
  local bag, slot = loc:GetBagAndSlot()
  if not (bag and slot) then return false end
  local info = C_Container.GetContainerItemInfo(bag, slot)
  local ctype, cid = GetCursorInfo()
  return ctype == "item" and info and info.itemID and cid and info.itemID == cid and true or false
end

-- Place the held item into a specific empty slot of the current mode with PickupContainerItem, not
-- "into the bank in general": PutItemInBag tops up a matching partial stack, a named empty slot always
-- lands a new stack. Unprotected, from the player's own drop. True once clear.
function View:StowToEmptySlot()
  for _, bag in ipairs(self:ModeBags(self.mode)) do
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

-- Set the held piece down in one exact (bag, slot): the forward the grouped view gives a release over a
-- live cell (DropToCategory), here named directly by the cell that draws that slot. The only caller is the
-- bare cell, which stands for a slot that holds nothing and, with no template behind it, must answer its
-- own release and left click (see ns.CreateBareCell). Unprotected calls only, driven by the player's own
-- gesture, so it stays taint free; the slot reads empty, so the piece lands as a fresh stack wherever the
-- cursor came from and the source slot is freed the way any move frees it.
function View:PlaceInSlot(bag, slot)
  if self.snap or not (bag and slot) or not CursorHasItem() then return end
  local ctype = GetCursorInfo()
  if ctype ~= "item" then return end
  C_Container.PickupContainerItem(bag, slot)
  ClearCursor()
  self:Layout()
  if ns.Options and ns.Options.RefreshOpen then ns.Options:RefreshOpen() end
end

-- Does the piece on the cursor already live in one of this mode's containers? Then a body drop is only
-- a missed cell and it goes back to its own slot on ClearCursor rather than being deposited afresh.
function View:CursorInMode()
  if not (C_Cursor and C_Cursor.GetCursorItem) then return false end
  local loc = C_Cursor.GetCursorItem()
  if not (loc and loc.IsBagAndSlot and loc:IsBagAndSlot()) then return false end
  local bag = loc:GetBagAndSlot()
  for _, b in ipairs(self:ModeBags(self.mode)) do if b == bag then return true end end
  return false
end

-- Category grouping for the bank: the same buckets the bags draw, laid as captioned sections that
-- stack down the window. It reuses the plan array and the pooled labels exactly like the tab layout,
-- so Run/Resize downstream are unchanged; only the geometry and the captions differ. Cells carry the
-- real bag and slot, so paint, search and the secure click are untouched. Returns the same tuple Plan
-- does. Only a group band folds, and a search moves nothing: it dims the cells it did not match.
function View:PlanCats(st, size, cols, gap, light)
  local step = stepFor(size, gap)
  local plan = st.plan
  local buckets, used, total
  local cached = light and st.planCache or nil
  if cached then
    -- A geometry drag reuses the last full pass's buckets: membership and order cannot move under it.
    buckets, used, total = cached.b, cached.used, cached.total
  else
  -- While the bank is open and live, hand the bucketer last pass's slot memory so a deposit (into the
  -- bank) or a withdrawal (out of it) holds the emptied cell as an inert hole instead of reflowing the
  -- grouped view under the cursor, and a returning piece drops back into its own hole. A query holds too,
  -- since it dims and moves nothing; only a snapshot compacts, having no live container. Held on every
  -- live pass, the same as the bags: the memory is dropped when the bank closes, not on a window
  -- heuristic. Recaptured from this pass's buckets below.
  local hold = (not self.snap) and self.bankerOpen
  local tabCache
  if not self.snap then
    tabCache = st.tabCache
    if not tabCache then tabCache = {}; st.tabCache = tabCache end
  end
  buckets, used, total = ns.Categories:BankBuckets(st.mode, self.snap,
    self:CatBags(st.mode), hold and (st.catMemory or ns.Categories.EMPTY_MEMORY) or nil, tabCache,
    st.passDirty)
  -- The slots whose contents changed in this pass, per tab: a cell on any other slot of a tab the event
  -- named has nothing new to draw (see Run).
  st.passSlots = tabCache and tabCache.changed or nil
  if hold then
    -- The holes this pass drew are kept in the memory, or the piece coming back would have nothing to
    -- land in, and the held cell would compact the moment the next pass saw it unclaimed.
    st.catMemory = ns.Categories:CaptureMemory(buckets, true)
  else
    st.catMemory = nil
  end
  st.planCache = { b = buckets, used = used, total = total }
  end
  local gridW = gridWidth(size, cols, gap)
  local d = ns.Density(size)
  -- The caption row is the density's own label height plus a point, raised by "Heading size" the same way
  -- its face is, so the name sits as close to its cells as the bags' captions do.
  local capH = ns.HeadSize(d.labelH + 1)
  local gapY = d.labelGap or 4
  -- The group caption sits at labelX with its caret to the left. A section caption sits at capX,
  -- flush with the left edge of its own first cell, so the name heads the items directly beneath it
  -- rather than floating off to their right. Mirrors the bags: the per-section caret is gone and
  -- nothing else stands before the name, so the caption starts exactly on that edge, with no pad the
  -- eye would take for a glyph that is not there.
  local labelX = 14
  local capX = 0
  -- The drop below a group caption before its sections start, two points as in the bags: the band
  -- heading is already the largest line on the page, and the seam under it does the parting.
  local GHEAD_GAP = 2
  -- Shelves like the bags: each section is only as wide as its cells need (capped at the full bank
  -- width, floored at its own caption), so several sit side by side on one row and the empty space to
  -- the right is used instead of one tall column down the middle. GUTX is the gap between neighbours on
  -- a shelf, GUTY the drop between shelf rows. Each follows its own Category spacing slider
  -- (WarpeeDB.catGapX / catGapY) like the bags' grouped view does, so the one pair moves both surfaces;
  -- the density DIV is the fallback until a slider is touched.
  local GUTX = math.max(0, math.floor(tonumber(WarpeeDB and WarpeeDB.catGapX) or DIV))
  local GUTY = math.max(0, math.floor(tonumber(WarpeeDB and WarpeeDB.catGapY) or DIV))
  local shelfX, shelfY, shelfH = 0, 0, 0
  local n, li, holes = 0, 0, 0
  -- Empty is the free-space stand-in. The bank has no reagent bag, so one sample tile: the free count.
  local free = math.max(0, (total or 0) - (used or 0))
  local shownEmpty = false
  local nb = #buckets
  -- Bands: a run of sections that share the marker heading them. The marker is the entry in the saved
  -- list the whole layout walks — a group header, a divider, or nothing at all for the run before the
  -- first marker — so a band is where it is because the list says so, and the bank and the bags read the
  -- same list. No group table, and no ungrouped special case: the tail is a run under a divider.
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
    return not (band.key and ns.Categories:Folded(band.key))
  end
  -- Row packing, the same rules as the bags: a section is only as wide as its cells need and never
  -- wider for a caption, and a shelf may give its sections up to two rows so one more fits on it. The
  -- squeeze is kept only when it saves a whole row of cells, never points alone.
  local MAXK = 2
  local catW = {}
  do
    local function colsAt(it, kk)
      if kk <= 1 then return math.min(it.n, cols) end
      return math.max(1, math.min(it.cols, math.ceil(it.n / kk)))
    end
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
    for bk = 1, #bands do
      local band = bands[bk]
      local cnt = band.to - band.from + 1
      if cnt > 0 then
        local items = {}
        for i = 1, cnt do
          local b = buckets[band.from + i - 1]
          local n = math.max(1, b.empty and 1 or #b.slots)
          local capk = math.floor(n / 2)
          if capk > MAXK then capk = MAXK end
          if capk < 1 then capk = 1 end
          items[i] = { bi = band.from + i - 1, n = n, cols = math.min(n, cols), capk = capk }
        end
        local plainCost, pick = packBand(items, cnt, 1)
        if MAXK > 1 then
          local tightCost, tightPick = packBand(items, cnt, MAXK)
          if tightCost <= plainCost - step then pick = tightPick end
        end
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
  local gi = 0
  for bk = 1, #bands do
    local band = bands[bk]
    local open = bandOpen(band)
    if bk > 1 then
      shelfY = shelfY + shelfH + GUTY
      shelfX, shelfH = 0, 0
    end
    -- The heading of the band. A group header draws its name with the caret beside it, and that heading
    -- is the fold handle — the only way back into a folded band. A divider seams a band off without
    -- naming it, so there is nothing there to open or close: no caret, no click target, its line is the
    -- whole of the heading and the band starts right below it.
    if band.key then
      gi = gi + 1
      -- The band's own room grows with the points "Heading size" adds, the same way its face does.
      local gcapH = math.max(capH, ns.HeadSize(d.font + 4))
      local top = shelfY
      local textY = shelfY
      local isHead = ns.Categories.IsHead(band.key)
      local line = self:CatGLine(st, gi)
      -- SnapPoint so the 1px divider lands on the pixel grid: top is a float sum of shelf heights, and a
      -- raw SetPoint at it drew the hairline blurred (the bags already Snap theirs). Placed whether or
      -- not it is shown, so each heading in the pool carries one set of points. A divider always draws
      -- its line, since the line is the whole of its heading; only the first group heading skips it,
      -- having nothing above it to seam itself off from.
      if line.wpeY ~= -top then
        line:ClearAllPoints()
        ns.SnapPoint(line, "TOPLEFT", st.content, "TOPLEFT", 0, -top)
        ns.SnapPoint(line, "TOPRIGHT", st.content, "TOPRIGHT", 0, -top)
        line.wpeY = -top
      end
      local seamed = (bk > 1) or (not isHead)
      line:SetShown(seamed)
      if seamed then textY = top + 1 + gapY end
      local glabel = self:CatGLabel(st, gi)
      local gcaret = self:CatGCaret(st, gi)
      -- No tally on a heading: the sections under it are what the eye reads down the band, and a
      -- count of sections beside the name only repeated them. Hidden, matching the bags.
      self:CatGCount(st, gi):Hide()
      local headH
      if isHead then
        fitBankLabel(glabel, ns.Categories:GroupName(band.key), gridW - labelX, true)
        if glabel.wpeX ~= labelX or glabel.wpeY ~= -textY then
          glabel:ClearAllPoints()
          ns.SnapPoint(glabel, "TOPLEFT", st.content, "TOPLEFT", labelX, -textY)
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
        shelfY = textY + gapY
        headH = math.max(9, textY - top)
      end
      local ghead = self:CatGHead(st, gi)
      ghead.wpeEntry, ghead.wpeCaret, ghead.wpeLabel = band.key, gcaret, glabel
      local gw = (isHead and glabel:GetStringWidth()) or 0
      local gx, gy, gr, gb = labelX - 13, -top, labelX + gw, -(top + headH)
      if ghead.wpeGX ~= gx or ghead.wpeGY ~= gy or ghead.wpeGR ~= gr or ghead.wpeGB ~= gb then
        ghead:ClearAllPoints()
        ns.SnapPoint(ghead, "TOPLEFT", st.content, "TOPLEFT", gx, gy)
        ns.SnapPoint(ghead, "BOTTOMRIGHT", st.content, "TOPLEFT", gr, gb)
        ghead.wpeGX, ghead.wpeGY, ghead.wpeGR, ghead.wpeGB = gx, gy, gr, gb
      end
      ghead:SetShown(isHead)
    end
    -- A folded band keeps its heading but draws no sections: an empty range is the same thing as
    -- skipping the loop, without a second nesting level to keep aligned.
    if not open then band.from, band.to = 0, -1 end
  for bi = band.from, band.to do
    local b = buckets[bi]
    local isEmpty = b.empty
    local count = isEmpty and 1 or #b.slots
    if count > 0 then
      li = li + 1
      -- The sand, the content ink the bags' section captions wear; the accent is a state (hover, active)
      -- and never a heading.
      local label = self:Label(st, li, "ink")
      label:SetTextColor(ns.HeadingInk("ink"))
      label:SetJustifyH("LEFT")
      -- No tally beside a caption any more, as in the bags: the cells under it already say how many
      -- things there are, and a parenthesised number set beside the name read as a second heading.
      -- The pool entry is hidden on every pass rather than left alone, so a build that printed one clears it.
      self:CatCount(st, li):Hide()
      -- Width from the packed cell count, as in the bags: the width never grows for the caption's sake,
      -- so a long name on a narrow section is cut with an ellipsis rather than given a column of its own.
      local w = catW[bi] or math.min(count, cols)
      if w > cols then w = cols end
      local sw = gridWidth(size, w, gap)
      if shelfX > 0 and shelfX + GUTX + sw > gridW + 0.5 then
        shelfY = shelfY + shelfH + GUTY
        shelfX, shelfH = 0, 0
      end
      local sx = (shelfX == 0) and 0 or (shelfX + GUTX)
      local sy = shelfY
      -- The caption's room, read off the shelf it actually landed on: a section with another beside
      -- it may reach half the gutter between them, and the one that closes a shelf may use whatever
      -- that shelf left free. Whether a neighbour is beside it is read off its packed width (catW),
      -- as in the bags, not its cell count: a section squeezed onto fewer columns to share the shelf
      -- would be taken for one that wrapped, and the caption it should cut would get the whole grid.
      local beside = false
      if bi < band.to then
        local nw = catW[bi + 1]
        if nw then
          if nw > cols then nw = cols end
          beside = (sx + sw + GUTX + gridWidth(size, nw, gap)) <= gridW + 0.5
        end
      end
      local room = beside and (sw - capX + math.floor(GUTX / 2)) or (gridW - sx - capX)
      local truncated = fitBankLabel(label, b.name, room, true)
      -- SnapPoint like the bags: sy is a float shelf offset, so a raw SetPoint drew the caption a
      -- fraction off the pixel grid and it read fuzzy against the crisp cells. Re-pointed only when the
      -- place moved, as in the bags: the same fractional target written again can land a pixel off.
      local lx, ly = sx + capX, -sy
      if label.wpeX ~= lx or label.wpeY ~= ly then
        label:ClearAllPoints()
        ns.SnapPoint(label, "TOPLEFT", st.content, "TOPLEFT", lx, ly)
        label.wpeX, label.wpeY = lx, ly
      end
      label:Show()
      -- The caption's right-click transfer handle: a drawn section (not Empty) carries its own slots so
      -- a right click withdraws the lot to the bags. Sized to the caption row. A truncated name also
      -- reads out in full on hover, the same tip the bags put on their captions.
      if not isEmpty then
        local hit = self:CatHit(st, li)
        hit.wpeSlots = b.slots
        hit.wpeFull, hit.wpeCut = b.name or "", truncated
        local hw = math.max(1, sw)
        if hit.wpeX ~= sx or hit.wpeY ~= -sy then
          hit:ClearAllPoints()
          ns.SnapPoint(hit, "TOPLEFT", st.content, "TOPLEFT", sx, -sy)
          hit.wpeX, hit.wpeY = sx, -sy
        end
        if hit.wpeSW ~= hw or hit.wpeSH ~= capH then
          hit:SetSize(hw, capH)
          hit.wpeSW, hit.wpeSH = hw, capH
        end
        hit:Show()
      elseif st.catHits and st.catHits[li] then
        st.catHits[li]:Hide()
      end
      local secH
      if isEmpty then
        -- One sample free-slot tile under the caption, bound to nothing (no bag/slot), so it carries no
        -- taint and just shows the number. Pooled on st like the slot cells.
        local tile = self:EmptyTile(st, 1)
        if tile.wpeSW ~= size or tile.wpeSH ~= size then
          ns.SnapSize(tile, size, size)
          tile.wpeSW, tile.wpeSH = size, size
        end
        if tile.wpeCount ~= free then
          tile.wpeCount = free
          tile.count:SetText(tostring(free))
        end
        self:FitEmptyCount(tile, size)
        local ty = -(sy + capH)
        if tile.wpeX ~= sx or tile.wpeY ~= ty then
          tile:ClearAllPoints()
          ns.SnapPoint(tile, "TOPLEFT", st.content, "TOPLEFT", sx, ty)
          tile.wpeX, tile.wpeY = sx, ty
        end
        tile:Show()
        shownEmpty = true
        secH = capH + size
      else
        local cellsTop = sy + capH
        for k = 1, count do
          local s = b.slots[k]
          local cx, cy = Layout.Point(k, w, sx, cellsTop, step)
          cy = -cy
          if s.dummy then
            -- Held hole: an item just left this spot while the banker is open. Draw the inert crosshair
            -- instead of a cell (nothing to bind, nothing to click) so the grouped view does not reflow
            -- under the cursor mid-transfer. Placed here rather than in the plan: it paints no item, so
            -- it needs none of the pooled cell machinery.
            holes = holes + 1
            local t = self:CatHole(st, holes)
            if t.wpeSW ~= size or t.wpeSH ~= size then
              ns.SnapSize(t, size, size)
              t.wpeSW, t.wpeSH = size, size
            end
            if t.wpeX ~= cx or t.wpeY ~= cy then
              t:ClearAllPoints()
              ns.SnapPoint(t, "TOPLEFT", st.content, "TOPLEFT", cx, cy)
              t.wpeX, t.wpeY = cx, cy
            end
            t:Show()
          else
            n = n + 1
            local c = plan[n] or {}
            c.bag, c.slot = s.bag, s.slot
            st.planned[s.bag * 1000 + s.slot] = true
            -- Combine-stacks: the cell binds its own slot but draws the folded sum. nil for a single.
            c.force = (s.count and s.count > 1) and s.count or nil
            c.x, c.y = cx, cy
            plan[n] = c
          end
        end
        local rows = math.max(1, math.ceil(count / w))
        secH = capH + Layout.GridHeight(rows, step, size)
      end
      -- The section's own drop target, sized to its drawn extent (caption through last cell row, the gap
      -- between sections left out). Positioned every pass but kept hidden; the cursor watcher shows it
      -- while a piece rides the cursor. A release sets the piece down the way the bank body does, and with
      -- drag-to-pin armed also pins it to this section, so the box carries the section id and its name.
      -- Empty owns no items, so it is not a pin target (wpeId nil) and a drop there is a plain stow.
      local zone = self:CatZone(st, li)
      zone.wpeActive = true
      zone.wpeId = (not isEmpty) and b.id or nil
      if zone.hint and zone.wpeHint ~= b.name then
        zone.wpeHint = b.name
        zone.hint:SetText(ns.Upper(b.name or ""))
      end
      local zw, zh = math.max(1, sw), math.max(capH, secH)
      if zone.wpeSX ~= sx or zone.wpeSY ~= -sy then
        zone:ClearAllPoints()
        ns.SnapPoint(zone, "TOPLEFT", st.content, "TOPLEFT", sx, -sy)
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
  end
  -- Trailing air under the last shelf, as in the bags: a tile or cell sitting flush on the content's
  -- bottom edge has its last pixel row clipped by the scroll viewport when the list scrolls (the warband's
  -- Empty tile at the very bottom lost its lower border), so the content ends a labelGap below the last row.
  local bottom = shelfY + shelfH + (d and d.labelGap or 4)
  for j = li + 1, #st.labels do st.labels[j]:Hide() end
  self:HideCatCounts(st, li)
  self:HideCatHits(st, li)
  self:HideCatZones(st, li)
  self:HideCatGroups(st, gi)
  self:HideCatHoles(st, holes)
  if not shownEmpty then self:HideEmptyTiles(st, 0) end
  st.blank = nil
  st.locked = self:Locked()
  st.planCount = n
  if st.locked then
    return self:PlanLocked(st, size, cols, step)
  end
  return n, bottom, used, total
end

-- A band carries no bag and no slot, so it is display only and adds no taint surface.
function View:CatGLine(st, i)
  st.gLines = st.gLines or {}
  local t = st.gLines[i]
  if not t then
    t = Theme:Rect(st.content, "strokeSoft", "ARTWORK")
    ns.PixelLine(t, 1)
    st.gLines[i] = t
  end
  return t
end

-- The group heading is structure and wears the theme's steel, the same band ink the bags' group names take;
-- the section captions under it wear the sand. Neither is the accent, which is a state and never a heading.
function View:CatGLabel(st, i)
  st.gLabels = st.gLabels or {}
  local fs = st.gLabels[i]
  if not fs then
    fs = Theme:Label(st.content, 11, "band")
    fs:SetJustifyH("LEFT")
    st.gLabels[i] = fs
  end
  if self.fontPath then fs:SetFont(self.fontPath, self:BandFont(), ns.OutlineFlags()) end
  fs:SetTextColor(ns.HeadingInk("band"))
  return fs
end

function View:CatGCaret(st, i)
  st.gCarets = st.gCarets or {}
  local t = st.gCarets[i]
  if not t then
    t = ns.Triangle(st.content, "down", 9, 9, "dim")
    st.gCarets[i] = t
  end
  return t
end

function View:CatGCount(st, i)
  st.gCounts = st.gCounts or {}
  local fs = st.gCounts[i]
  if not fs then
    fs = Theme:Label(st.content, 11, "dim")
    fs:SetJustifyH("LEFT")
    st.gCounts[i] = fs
  end
  if self.fontPath then fs:SetFont(self.fontPath, math.max(7, (self.fontBase or 13) - 2), ns.OutlineFlags()) end
  fs:SetTextColor(Theme:C("dim"))
  return fs
end

function View:HideCatGroups(st, from)
  if not st then return end
  local pools = { st.gLines, st.gLabels, st.gCarets, st.gCounts, st.gHeads }
  for _, pool in ipairs(pools) do
    if pool then
      for i = (from or 0) + 1, #pool do if pool[i] then pool[i]:Hide() end end
    end
  end
end

function View:CatCount(st, i)
  st.catCounts = st.catCounts or {}
  local fs = st.catCounts[i]
  if not fs then
    fs = Theme:Label(st.content, 11, "dim")
    fs:SetJustifyH("LEFT")
    st.catCounts[i] = fs
  end
  if self.fontPath then fs:SetFont(self.fontPath, self:CapFont(), ns.OutlineFlags()) end
  fs:SetTextColor(Theme:C("dim"))
  return fs
end

function View:HideCatCounts(st, from)
  if not (st and st.catCounts) then return end
  for i = (from or 0) + 1, #st.catCounts do
    if st.catCounts[i] then st.catCounts[i]:Hide() end
  end
end

-- A transparent click target over a section caption, so a right click on the name withdraws the whole
-- section to the bags while the banker is open. Pooled by section index like the labels. A left click or
-- a drop here behaves like a drop on the bank body (DropToBackground): the caption is not a special drop
-- target, only a right-click transfer handle.
function View:CatHit(st, i)
  st.catHits = st.catHits or {}
  local b = st.catHits[i]
  if not b then
    b = CreateFrame("Button", nil, st.content)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local function drop() self:DropToBackground() end
    b:SetScript("OnReceiveDrag", drop)
    b:SetScript("OnClick", function(s, button)
      if button == "RightButton" then self:TransferSection(s.wpeSlots) else drop() end
    end)
    -- The hint rides the caption while the banker is live: on a snapshot the click does nothing, so no
    -- tip is shown rather than promising a move that will not happen. It is one line on the addon's own
    -- tip, the same face the rest of the window hints in, rather than the game's tooltip built for item
    -- links, which drew a single sentence the size of a paragraph.
    ns.AddTip(b, function(s) return (s.wpeFull and s.wpeCut) and s.wpeFull or nil end, "top",
      function(s)
        if not (self.bankerOpen and not self.snap and s.wpeSlots and s.wpeSlots[1]) then return nil end
        return { { text = "Right click to move this category to your bags", color = "dim" } }
      end)
    st.catHits[i] = b
  end
  return b
end

function View:HideCatHits(st, from)
  if not (st and st.catHits) then return end
  for i = (from or 0) + 1, #st.catHits do
    if st.catHits[i] then st.catHits[i]:Hide() end
  end
end

-- The live cell under the cursor, if any. The plan carries the real bag and slot of every drawn cell and
-- the pool answers with the button, so a drop can be handed to the cell's own behaviour (the game's item
-- button merges a stack or swaps two pieces) instead of the section's plain stow. A snapshot draws other
-- people's items and has no live container, so it never answers.
local function cursorRect(f)
  if f.GetRect then
    local l, btm, w, h = f:GetRect()
    if l and w then return l, l + w, btm + h, btm end
  end
  return f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
end

function View:CellUnderCursor()
  local st = self.cur
  if self.snap or not (st and st.plan) then return nil end
  local cx, cy = GetCursorPosition()
  if not cx then return nil end
  local f = self.frame
  local fs = f and f.GetEffectiveScale and f:GetEffectiveScale()
  if not (fs and fs > 0) then fs = nil end
  local px, py
  if fs then px, py = cx / fs, cy / fs end
  for i = 1, (st.planCount or 0) do
    local c = st.plan[i]
    local b = st.live[i]
    local h = b and b.holder
    if c and c.bag and h and h:IsShown() then
      local l, r, t, btm = cursorRect(h)
      local x, y = px, py
      if not x then
        local s = h:GetEffectiveScale()
        if not (s and s > 0) then s = nil else x, y = cx / s, cy / s end
      end
      if x and l then
        if x >= l and x <= r and y >= btm and y <= t then return c.bag, c.slot, b end
      end
    end
  end
  return nil
end

-- The section drop box the cursor is over, if any. The plan cannot answer this one (the boxes are pooled
-- apart from the cells), so the cursor is tested against each box's own rectangle in its own scale, the way
-- CellUnderCursor reads the cells. Only a box that owns a section answers: the Empty section's is a catcher
-- for a plain stow with no category to pin to, and a folded-away section keeps none, so neither can wash.
function View:ZoneUnderCursor()
  local st = self.cur
  if not (st and st.catZones) then return nil end
  local cx, cy = GetCursorPosition()
  if not cx then return nil end
  for _, z in ipairs(st.catZones) do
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

-- What the drop under the cursor would do, drawn while a piece rides it. The section boxes cover the cells
-- for the whole drag and take their mouseover with them, so both readings are worked out here by hand from
-- the cursor's own position, on the tick the watcher below runs: the cell a plain drop would be forwarded to
-- (grouped view, piece held, pinning not armed, live bank) lights up as "into this cell", and with pinning
-- armed the section under the cursor washes with its name as "into this category". Read per tick rather than
-- on the box's mouseover alone, because everything the answer depends on can change while the cursor stands
-- still: the modifier is pressed or let go, a pass at the tail of a layout lays the sections out under the
-- piece, or the drag starts with the cursor already over a section. One cell and one section at a time, and
-- over a gap nothing lights.
function View:TrackDropHighlight()
  local shown = (self:CatMode() and self.frame and self.frame:IsShown() and CursorHasItem()) and true or false
  -- A peek at another character's bank takes no drop at all (DropToBackground refuses it), so it is never
  -- promised one: same rule the caption's hint follows above.
  local armed = shown and not self.snap and ns.Categories.PinDragActive() and true or false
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

-- Set the held piece down on a section of the grouped view. Where it goes is the bank body's own drop
-- (DropToBackground: a piece from the bags is deposited into this mode, one of this mode's own goes back
-- to its slot), with two exceptions. A release over a live cell with no pin armed is forwarded to that
-- exact slot, so the game merges a stack or swaps two pieces the way its own grid does - the section box
-- would otherwise eat the drop. With drag-to-pin armed the piece is pinned to this section: one already
-- in this mode's containers only has its filing rewritten and keeps its slot, one from elsewhere is
-- deposited first as a plain body drop does. PinItem writes the category membership and moves nothing.
-- Reads the cursor and places through unprotected calls only, driven by the player's own release, so
-- it stays taint free.
function View:DropToCategory(targetId)
  if self.snap or not CursorHasItem() then return end
  local ctype, cid = GetCursorInfo()
  if ctype ~= "item" then return end
  local pin = targetId and ns.Categories.PinDragActive() and cid or nil
  if not pin then
    local bag, slot = self:CellUnderCursor()
    if bag then
      C_Container.PickupContainerItem(bag, slot)
      ClearCursor()
      self:Layout()
      if ns.Options and ns.Options.RefreshOpen then ns.Options:RefreshOpen() end
      return
    end
  end
  if pin and self:CursorInMode() then
    -- Pinning is the whole gesture for a piece already in this mode's containers: ClearCursor returns
    -- it to its own slot and PinItem only rewrites the filing. Stowing it, as a plain body drop does,
    -- would move it to a free slot, and a re-file must leave the slot alone.
    ClearCursor()
    self:Layout()
    if ns.Options and ns.Options.RefreshOpen then ns.Options:RefreshOpen() end
  else
    self:DropToBackground()
  end
  -- Pin after the stow: the piece lives here now (or already did), and PinItem only records where it
  -- belongs. A drop on the very section the rules already file it under unfiles inside PinItem.
  if pin then
    ns.Categories:PinItem(pin, targetId)
    -- The pin is the last thing this drop changes, and the only thing it changes is the filing: it touches
    -- no container and no slot. The layout inside the stow above has therefore already run, and it ran on
    -- the filing from before this line, so that pass drew the piece under its former caption — and no bag
    -- event follows a pin to ask for another one. Ask for the pass here, behind the pin, so the piece moves
    -- to the section it was dropped on the moment it is let go, instead of waiting for the next pass that
    -- some other action happens to trigger.
    self:QueueRefresh()
  end
end

-- A section's own drop target in the grouped view: a box over its drawn extent (caption through last cell
-- row), hidden until a piece rides the cursor, so with nothing held a click reaches the cell beneath. While
-- pinning is armed it also lights the hovered section with a faint accent wash and shows its name, so the
-- release reads as "into this category" rather than as a plain stow. Pooled by section index like the
-- captions and the empty tiles. Carries no bag and no slot, so it adds no taint surface.
function View:CatZone(st, i)
  st.catZones = st.catZones or {}
  local z = st.catZones[i]
  if not z then
    z = CreateFrame("Button", nil, st.content, "BackdropTemplate")
    z:SetFrameLevel(st.content:GetFrameLevel() + 60)
    z:RegisterForClicks("LeftButtonUp")
    ns.PixelBackdrop(z)
    ns.SetBg(z, 0, 0, 0, 0)
    ns.SetEdge(z, 0, 0, 0, 0)
    local hint = Theme:Label(z, self:FontSize(), "accent")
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
    z.wpeLit = lit
    local function drop() lit(false); self:DropToCategory(z.wpeId) end
    z:SetScript("OnReceiveDrag", drop)
    z:SetScript("OnClick", drop)
    st.catZones[i] = z
  end
  return z
end

function View:HideCatZones(st, from)
  if not (st and st.catZones) then return end
  for i = (from or 0) + 1, #st.catZones do
    local z = st.catZones[i]
    if z then z.wpeActive = false; z:Hide() end
  end
end

-- One watcher flips the section targets the moment the cursor picks a piece up or sets it down, so the
-- drag costs nothing per frame beyond the highlight below. Declared before SyncCatZones so that function
-- can reach it as an upvalue.
local bankDropWatch = CreateFrame("Frame")
-- How long after a deposit this addon placed itself the cursor's release still belongs to it: the account
-- bank confirms through the server (Warcraft Wiki, Warband Bank), so the bank's own slot-changed event lands
-- a round trip after the move is sent, and a quick move is the player's own.
local DEPOSIT_GRACE = 0.25

-- Flip every section target of the current view at once: on while a piece rides the cursor in the grouped
-- view, off the rest of the time so the cells click through as normal. Called on each cursor change and at
-- the tail of a layout, in case the window opened with a piece already on the cursor.
function View:SyncCatZones()
  local st = self.cur
  if not (st and st.catZones) then return end
  local on = self:CatMode() and self.frame and self.frame:IsShown() and CursorHasItem()
  for _, z in ipairs(st.catZones) do
    if on and z.wpeActive then
      -- Start each drag unlit: the wash and the name appear only once the cursor enters a section with
      -- pinning armed, so a box shown by a fresh pickup does not carry the last drag's tint. This runs on
      -- every cursor change and at the tail of every pass, and a pass is what a pickup asks for, so a
      -- wash painted on pickup is wiped here a tenth of a second later and stays off until the cursor
      -- crosses a section edge again unless the tracked section is let go with it. The tick below puts
      -- both back where the cursor really is.
      ns.SetBg(z, 0, 0, 0, 0)
      if z.hint then z.hint:Hide() end
      z:Show()
    else
      z:Hide()
    end
  end
  if on then self.hlZone = nil end
  bankDropWatch.tracking = on and true or false
  self:TrackDropHighlight()
end

bankDropWatch:RegisterEvent("CURSOR_CHANGED")
bankDropWatch:SetScript("OnEvent", function()
  local b = ns.Bank
  local held = CursorHasItem()
  -- A piece picked up or set down is the player's own move, and the drop is its end: that is the moment
  -- the window should show the new arrangement. Everything else here waits on a bag event for the slot
  -- that changed, and a piece moved between two bank tabs can land without one arriving for the tab it
  -- left — the window then keeps the picture it had until some later event, a click on a cell or a tab
  -- switch, happens to lay it out. The cursor is the signal that always comes, and a refresh it did not
  -- need costs one pass.
  -- Only the drop asks for a pass. A pickup moves nothing: every slot still stands where it was, and the
  -- full bank layout a cursor change used to queue -- capture over every tab included -- is what made
  -- lifting one piece stall with this window open. The release is the first moment the bank can
  -- have changed, and it is the case the note above is about.
  if b.wasHeld and not held then
    -- A deposit this addon places itself (a right click on a cell, a category or a chip) always answers with
    -- the bank's own slot-changed event, even at the account bank where it comes from the server (Warcraft
    -- Wiki, Warband Bank, and BAG_UPDATE, where the account bank's tabs are their own containers and the
    -- slot's lock is reported in a second event). Arming the fallback as well laid the whole window out just
    -- before that event arrived. Only a move the player's own cursor made still takes the fallback.
    local own = b.depositAt and (GetTime() - b.depositAt) < DEPOSIT_GRACE
    b.depositAt = nil
    if not own then b:QueueRefresh(nil, true) end
  end
  b.wasHeld = held
  b:SyncCatZones()
end)
bankDropWatch:SetScript("OnUpdate", function(s, dt)
  if not s.tracking then return end
  s.acc = (s.acc or 0) + dt
  if s.acc < 0.03 then return end
  s.acc = 0
  ns.Bank:TrackDropHighlight()
end)

-- The inert crosshair the grouped anti-jump leaves where a bank item just left (deposited away or
-- withdrawn). ns.CatHole builds it, so the bags draw the same one. Pooled per state like the empty
-- tiles, drawn only while the banker holds the layout.
function View:CatHole(st, i)
  st.catHoles = st.catHoles or {}
  local t = st.catHoles[i]
  if not t then
    t = ns.CatHole(st.content)
    st.catHoles[i] = t
  end
  return t
end

function View:HideCatHoles(st, from)
  if not (st and st.catHoles) then return end
  for i = (from or 0) + 1, #st.catHoles do
    if st.catHoles[i] then st.catHoles[i]:Hide() end
  end
end

-- The crosshair a run shows the moment a piece leaves, before any pass has drawn the section's own holes.
-- Same art as CatHole, a pool of its own: a pass places its holes by index, and holes drawn between passes
-- must not shift that indexing or a section would hold somebody else's place. The pass that follows takes
-- the picture over -- it hides the lot at the top and places the real holes (which stand where these did,
-- a hole holding the slot its piece left) -- so these are shown only until that pass's own plan arrives.
function View:TouchHole(st, i)
  st.tHoles = st.tHoles or {}
  local t = st.tHoles[i]
  if not t then
    t = ns.CatHole(st.content)
    st.tHoles[i] = t
  end
  return t
end

function View:HideTouchHoles(st)
  if not (st and st.tHoles) then return end
  for i = 1, #st.tHoles do
    local t = st.tHoles[i]
    if t and t:IsShown() then t:Hide() end
  end
  st.tHoleN = 0
end

-- A cell whose piece has just left, in the grouped view, is a hole the next pass has not drawn yet: the
-- cell is parked hidden (the same way the plan parks it) and a crosshair takes its place, at the cell's
-- own last position, so the space reads as emptied rather than as a free slot the grouped view never means
-- to show. The plan that follows rebinds or parks the cell as it should; nothing here is remembered.
function View:ParkAsHole(st, b)
  -- A cell the last sweep already parked is the same hole met again (the sweeps between passes run more
  -- than once between two plans): a crosshair stacked on a crosshair is art nothing asked for.
  if not b.holder:IsShown() then return end
  local i = (st.tHoleN or 0) + 1
  st.tHoleN = i
  local t = self:TouchHole(st, i)
  local size = b.wpeSize or st.iconSize or 0
  ns.SnapSize(t, size, size)
  t:ClearAllPoints()
  ns.SnapPoint(t, "TOPLEFT", st.content, "TOPLEFT", b.wpeX or 0, b.wpeY or 0)
  t:Show()
  b.link = nil
  b.holder:Hide()
  b:Hide()
end

-- Right click on a bank category caption withdraws the whole section to the player's bags: each piece
-- through the game's own UseContainerItem on a bank slot (no bank-type argument), the same withdraw the
-- game's bank button runs, paced by Cats:MoveSlots while the account bank is the one open, since only it
-- answers a round-trip per move. Only while the banker is open and live; a snapshot has no live container.
-- `slots` is the section's own list; nil (Empty) is inert. The send closure checks the player bags have a
-- free slot before firing: with the bags full UseContainerItem cannot land the piece (it stays locked in
-- the bank), so a full-bags run would otherwise retry each slot to its cap for nothing. Returning false on
-- no space ends the run at once: a transfer with nowhere to go stops rather than retrying every piece.
local function bagsHaveRoom()
  for _, bag in ipairs(ns.playerBags) do
    if (select(1, C_Container.GetContainerNumFreeSlots(bag)) or 0) > 0 then return true end
  end
  if ns.reagentBag and (select(1, C_Container.GetContainerNumFreeSlots(ns.reagentBag)) or 0) > 0 then
    return true
  end
  return false
end
function View:TransferSection(slots)
  if not slots or self.snap or not self.bankerOpen then return end
  if InCombatLockdown() or CursorHasItem() or GetCursorInfo() then return end
  ns.Categories:MoveSlots(slots, function(bag, slot)
    -- No free bag slot: stop rather than fire a withdraw that cannot land and then retry it to the cap.
    -- A reagent going only to the reagent bag is not distinguished here; the game routes it, and a false
    -- from a full ordinary bags set with a free reagent slot is the rare miss the per-slot cap still covers.
    if not bagsHaveRoom() then return false end
    -- The game's own withdraw call: whatever this costs is the client's container work, not this addon's.
    C_Container.UseContainerItem(bag, slot)
    -- No target slot to hand back: the game chooses the bag slot. The pump reads the source (this bank
    -- slot) to know it landed, which for the account bank is the round-trip signal.
    return true
  end, function()
    return self.bankerOpen and self.frame and self.frame:IsShown()
  end, self.mode == "warband", ns.ArmTransferChips)
end

-- The containers a transfer out of the bank walks: exactly what the window shows, so a selected tab
-- moves its own slots only and the everything view moves them all.
function View:TransferBags()
  return self:CatBags(self.mode)
end

-- Set the chip's text, width and duty from the live query. Runs on every fill, on every keystroke and
-- after each batch of a run, so the count falls as the pieces land. The chip stands the whole time a
-- banker is open, wearing one steady label until the search has something to move; it is dim while the
-- bags have no room, since a withdraw cannot land there and the pump would only retry it to the cap.
function View:ArmTransfer(force)
  local tx = self.txBtn
  if not (tx and self.frame) then return end
  local live = (not self.snap) and self.bankerOpen and true or false
  local busy = ns.Categories:Busy()
  local typed = (self.query or ""):find("%S") and true or false
  local n = 0
  if live and typed then
    -- Same wait and same kept answer as the bags' chip (see Bags:ArmTransfer): a query still being
    -- typed shows the last settled count, and past the settle a layout reuses the answer walked for
    -- this query instead of walking the bank's slots again. The deferred mark lives on the bags window
    -- because both boxes mirror one query and the two chips must settle together; the number itself is
    -- this window's own, since it counts its own slots. A batch forces (`true`).
    local S = ns.Bags
    if not force and ((S and S.armDefer == self.query) or self.armQ == self.query) then
      n = self.armN or 0
    else
      n = ns.Categories:Count(self.query, self:TransferBags())
      self.armN, self.armQ = n, self.query
    end
  end
  local show = live or busy
  if show ~= tx:IsShown() then
    tx:SetShown(show)
    self:AnchorSearch()
  end
  if not show then return end
  -- The count while the search finds something, the plain label while it does not, and the last
  -- count kept through the closing batch, which reads 0 before it has landed.
  if n > 0 then
    tx.Text:SetText(ns.LN("%d items", n))
  elseif not busy then
    tx.Text:SetText(ns.L["Transfer"])
  end
  tx:SetWidth(ns.SnapValue(tx, math.max(58, math.ceil(tx.Text:GetStringWidth()) + 20)))
  ns.SetButtonEnabled(tx, busy or (n > 0 and ns.Categories:Free() and bagsHaveRoom()))
end

-- The chip's tooltip: the count on the head, the action and the reason it is dim below it.
function View:TransferHead()
  local q = self.query
  if not ((q or ""):find("%S")) then return ns.L["Transfer"] end
  -- Same kept answer as the bags' chip (see Bags:TransferHead): the deferred mark is shared, the
  -- number is this window's own.
  local S = ns.Bags
  if (S and S.armDefer == q) or self.armQ == q then return ns.LN("%d items", self.armN or 0) end
  return ns.LN("%d items", ns.Categories:Count(q, self:TransferBags()))
end

function View:TransferHint()
  if ns.Categories:Busy() then
    return { { text = ns.L["Moving now, click again to stop"], color = "dim" } }
  end
  if not ns.Categories:Free() then
    return { { text = ns.L["Wait for combat to end and empty the cursor"], color = "dim" } }
  end
  local q = self.query
  if not ((q or ""):find("%S")) then
    return { { text = ns.L["Type a search, then click to move what it finds back into your bags"], color = "dim" } }
  end
  -- Same kept answer as the head: the walk belongs to the chip, so a hover reads the number back.
  local S = ns.Bags
  local n
  if (S and S.armDefer == q) or self.armQ == q then
    n = self.armN or 0
  else
    n = ns.Categories:Count(q, self:TransferBags())
  end
  if n == 0 then
    return { { text = ns.L["Nothing matches the search"], color = "dim" } }
  end
  if not bagsHaveRoom() then
    return { { text = ns.L["Make room in your bags first"], color = "dim" } }
  end
  return { { text = ns.L["Move what the search found back into your bags"], color = "dim" } }
end

-- One click on the chip: withdraw the slots the query claims to the bags, or stop the run in flight.
-- The guards mirror the category right click; the pace comes from the pump, and the account bank
-- answers a server round trip per move, which is why its runs go three at a time.
function View:TransferNow()
  if ns.Categories:Busy() then ns.Categories:StopMove(); ns.ArmTransferChips(); return end
  if self.snap or not self.bankerOpen then return end
  if not ns.Categories:Free() then return end
  local slots = ns.Categories:Matched(self.query, self:TransferBags())
  if #slots == 0 then return end
  ns.Categories:MoveSlots(slots, function(bag, slot)
    -- No free bag slot: stop rather than fire a withdraw that cannot land and then retry it to the cap.
    if not bagsHaveRoom() then return false end
    C_Container.UseContainerItem(bag, slot)
    -- No target slot to hand back: the game chooses the bag slot. The pump reads the source (this bank
    -- slot) to know it landed, which for the account bank is the round-trip signal.
    return true
  end, function()
    -- Alive is asked once per pump poll -- ten times a second -- so nothing is armed here: the chips are
    -- armed by the pump after each batch and once when the run ends (ns.ArmTransferChips), plus by the
    -- windows' own dirty and layout paths as they repaint. Arming here redrew a button whose number only
    -- moves when a piece lands, and with a query typed it re-counted the whole bank every poll.
    return self.bankerOpen and self.frame and self.frame:IsShown()
  end, self.mode == "warband", ns.ArmTransferChips)
end

-- A display-only free-slot tile for the Empty section: a faint plate with a count, bound to nothing so
-- it never carries a bag or slot and stays taint-free. Pooled on the state.
function View:EmptyTile(st, i)
  st.emptyTiles = st.emptyTiles or {}
  local t = st.emptyTiles[i]
  if not t then
    -- A plain frame with its own fill and four 1px edge textures, not a BackdropTemplate. The client's
    -- backdrop edges are slices cut once: when the state's content frame is hidden and shown again on a tab
    -- switch, some slices are not redrawn and the tile came back with sides missing (1 0 1 1 and the like).
    -- Explicit lines are their own textures and always draw, the same build the bags' free-slot samples and
    -- ns.CatHole use. The colour keys recolour them on a theme change.
    t = CreateFrame("Frame", nil, st.content)
    -- The fill matches the bags' free-slot samples: the faint wash, not a solid slot plate, and its alpha rides
    -- the tracked recolour so a theme change cannot leave it at the old brightness.
    local bg = t:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(t)
    local function paintBg(x) local r, g, b = Theme:C("faint"); x:SetColorTexture(r, g, b, 0.12) end
    paintBg(bg)
    Theme:Track(bg, paintBg)
    t.bg = bg
    t.edges = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
      local e = Theme:Rect(t, "stroke", "OVERLAY")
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
    -- The count is white, the same text ink the bags' free-slot sample wears; dim read as a muted badge.
    local fs = Theme:Label(t, FONT, "text")
    fs:SetPoint("CENTER")
    fs:SetJustifyH("CENTER")
    t.count = fs
    st.emptyTiles[i] = t
  end
  return t
end

-- Centre the free number in the tile and size it off the cell like a real slot's stack count, the
-- same badge call the bags' free-slot tile makes, so it follows the cell and the stack-count badge.
function View:FitEmptyCount(t, cell)
  local c = t and t.count
  if not c then return end
  ns.SetOutlined(c, ns.BadgeSize("count", cell, ns.Badge("count")))
  c:ClearAllPoints()
  c:SetPoint("CENTER", t, "CENTER", 0, 0)
end

function View:HideEmptyTiles(st, from)
  if not (st and st.emptyTiles) then return end
  for i = (from or 0) + 1, #st.emptyTiles do
    if st.emptyTiles[i] then st.emptyTiles[i]:Hide() end
  end
end

function View:CatGHead(st, i)
  st.gHeads = st.gHeads or {}
  local b = st.gHeads[i]
  if not b then
    b = ns.CreateSectionHead(st.content, function() self:Layout() end)
    st.gHeads[i] = b
  end
  return b
end

-- The locked-bank placeholder, lifted out of Plan so both the tab and the category layouts reach the
-- same 4-row dummy grid when the bank cannot be read.
function View:PlanLocked(st, size, cols, step)
  local plan = st.plan
  local rows = 4
  for k = 1, cols * rows do
    local c = plan[k] or {}
    c.bag, c.slot, c.force = 0, k, nil
    local x, y = Layout.Point(k, cols, 0, 0, step)
    c.x, c.y = x, -y
    plan[k] = c
  end
  st.blank = true
  st.planCount = cols * rows
  return cols * rows, Layout.GridHeight(rows, step, size), 0, 0
end

function View:Plan(st, size, cols, gap, light)
  if self:CatMode() then return self:PlanCats(st, size, cols, gap, light) end
  local step = stepFor(size, gap)
  local plan = st.plan
  local n, used, total, bottom, li = 0, 0, 0, 0, 0
  local only = self:TabSel(st.mode)
  -- The gap one block stands off the one above it. Without the split it is the standing section break;
  -- with it, the slider's own number, so the bags and the bank move together on one control.
  -- Each tab set keeps its own gap: the character bank holds more tabs than the Warband bank, so one
  -- slider would pile a different amount of air into each window.
  local gapKey = (st.mode == "warband") and Bags.splitGapWb or Bags.splitGapBank
  local gapSplit = self:SplitBlocks(st.mode)
    and math.max(0, math.floor(tonumber(gapKey) or 12)) or DIV

  -- Which containers the grid draws as blocks. It answers to the split and name flags, not to the
  -- geometry, so the light pass reuses the last full pass's list: rebuilding it per frame of a drag
  -- costs a live tab read and a fresh table per block, and neither can move while the thumb does.
  -- Every flag it reads is written through the options' own setters, which ask for a full pass, so a
  -- change to one of them is a change of this list by the time anything reads it.
  local secs = light and st.sectionsCache or nil
  if not secs then
    secs = self:GridSections(st.mode)
    st.sectionsCache = secs
  end

  for _, sec in ipairs(secs) do
    local first, count = n, 0
    for _, bag in ipairs(sec.ids) do
      if not only or bag == only then
      local num, taken
      if self.snap then
        num = ns.Vault:Count(st.mode, bag)
        taken = ns.Vault:Used(st.mode, bag)
      else
        num = C_Container.GetContainerNumSlots(bag) or 0
        taken = num - (select(1, C_Container.GetContainerNumFreeSlots(bag)) or 0)
      end
      total = total + num
      used = used + taken
      for slot = 1, num do
        count = count + 1
        local c = plan[first + count] or {}
        c.bag, c.slot = bag, slot
        st.planned[bag * 1000 + slot] = true
        -- The plan is shared with the grouped view and its entries are reused index by index, so a
        -- count override left on one by a folded cell is read back by whatever the grid puts at that
        -- index: the merged total of a category then stays drawn on a slot that holds one stack of its
        -- own. Cleared wherever the grid writes a slot, so the grid never draws a number it did not
        -- count itself.
        c.force = nil
        plan[first + count] = c
      end
      end
    end
    if count > 0 then
      -- A block that carries a caption widens its own gap to hold it, the standing section break does
      -- the same either way, and a block with neither opens the slider's gap above it but never closer
      -- than the slot spacing, so the tabs stay as far apart as their own cells when the split's gap
      -- slider is left at zero (matching the bags grid).
      local cap = (sec.title or sec.label) and not only
      local lbl, capH = nil, 0
      if cap then
        li = li + 1
        lbl = self:Label(st, li, sec.color)
        lbl:ClearAllPoints()
        lbl:SetText(sec.title or ns.L[sec.label])
        capH = math.ceil(lbl:GetStringHeight() or 0)
        if capH <= 0 then capH = FONT end
      end
      -- Measured, never the standing floor alone: "Heading size" raises the tab's name and leaves CAP_ROOM
      -- where it was, so a raised name ran up into the last row of the tab above it. Six points over its own
      -- cells and two of air under the block above, whatever the heads are set to; the gap slider opens the
      -- air above the name rather than under it.
      local capRoom = capH > 0 and (capH + 8) or 0
      local blockGap = cap and math.max(gapSplit, CAP_ROOM, capRoom) or math.max(gapSplit, gap)
      local secTop = bottom
      if cap then
        -- The first block opens the content and takes only its own caption's room over its cells, never the
        -- inter-block gap, or the gap slider would pile empty air over the topmost tab.
        if bottom == 0 then secTop = capRoom else secTop = bottom + blockGap end
        lbl:SetPoint("BOTTOMLEFT", st.content, "TOPLEFT", 2, -(secTop - 6))
        lbl:Show()
      elseif bottom > 0 then
        secTop = bottom + blockGap
      end
      local rows = math.ceil(count / cols)
      for k = 1, count do
        local c = plan[first + k]
        local j = Bags.revFill and (count - k + 1) or k
        local col, row = Layout.Cell(j, cols)
        if Bags.fillUp then row = rows - 1 - row end
        c.x, c.y = col * step, -(secTop + row * step)
      end
      bottom = secTop + Layout.GridHeight(rows, step, size)
      n = first + count
    end
  end
  for j = li + 1, #st.labels do st.labels[j]:Hide() end
  -- Grouped mode leaves counts and the free tile parked on the content; hide them all when the plain
  -- tab layout runs.
  self:HideCatCounts(st, 0)
  self:HideCatGroups(st, 0)
  self:HideCatHoles(st, 0)
  self:HideCatHits(st, 0)
  self:HideEmptyTiles(st, 0)
  -- The grouped anti-jump memory belongs to the grouped view, so the grid drops it: a switch back into
  -- groups would otherwise reconcile against the order it saw before the grid, and every piece that left
  -- while the grid was up would stand as a crossed-out hole the bank no longer needs.
  self:DropCatMemory()

  st.blank = nil
  -- A locked bank has no grid to draw whatever the client still reports for its tabs, so it
  -- takes the placeholder the empty snapshot takes and the message sits in the middle of it.
  local lock = self:Locked()
  if lock or (n == 0 and self.snap) then
    local rows = 4
    for k = 1, cols * rows do
      local c = plan[k] or {}
      c.bag, c.slot, c.force = 0, k, nil
      st.planned[k] = true
      local x, y = Layout.Point(k, cols, 0, 0, step)
      c.x, c.y = x, -y
      plan[k] = c
    end
    n = cols * rows
    bottom = Layout.GridHeight(rows, step, size)
    st.blank = true
  end

  st.locked = lock
  st.planCount = n
  return n, bottom, used, total
end

function View:Draw(st, list, count, each, done, token)
  -- One call for the whole plan (see ns.FillOutOfTime), with the reads inside it still on their own
  -- small clock: a cell nobody has seen yet costs a tooltip call, and those are the ones that have to be
  -- spread -- the paint itself is a handful of texture and text writes and belongs in the frame that
  -- asked for it. So the bank arrives drawn, the way the bags' grid always has, and the few rings that
  -- wait on a read land on their own cells a beat later (see ns.PaintVerdicts). The ceiling is the way
  -- out of a plan too big for one frame at all: past it the pass yields and the next frame carries on.
  -- The token drops a pass that a newer layout has already replaced, and a pass that takes over may hand
  -- its own token in: the full fill owns the state's fill flag, so it has to stamp the flag before its
  -- first cell is painted rather than after the pass comes back.
  token = token or ((st.drawToken or 0) + 1)
  st.drawToken = token
  local i = 0
  local function step()
    if st.drawToken ~= token then
      -- A newer pass took the state over, so this one stops where it is and never reaches its finish
      -- callback. Anything it was holding has to be released here: a full fill that kept its flag set
      -- would leave every later layout waiting for a fill that is not happening — the pass it was
      -- waiting for is the very one that just stopped — and the window would show what it had until
      -- some unrelated trigger came along seconds later.
      if st.filling == token then st.filling = nil end
      return
    end
    ns.ReportEntry()
    while i < count and not ns.FillOutOfTime() do
      i = i + 1
      each(list[i], i)
    end
    if i < count then
      C_Timer.After(0, step)
      return
    end
    if done then done() end
  end
  step()
end

function View:Run(st, repaint)
  local size = st.iconSize
  local snap = self.snap
  -- The tabs this pass heard about (see LayoutMode): cells of untouched tabs keep their last paint. Captured
  -- in a local so the sliced fill below sees the same set on every frame it lands on.
  local passDirty = st.passDirty
  local passSlots = st.passSlots
  st.passDirty = nil
  -- The fill flag carries the pass's own token, not a bare true: the wait in Layout is what keeps a
  -- half-drawn plan from being replaced mid-fill, and a pass that is replaced has to be able to see
  -- whether the flag is still its own before it lets go of it.
  local token = (st.drawToken or 0) + 1
  st.filling, st.fillAt = token, GetTime()
  self:Draw(st, st.plan, st.planCount, function(c, i)
    -- One read of the slot decides which kind of cell draws it, and it is the same read the heavy paint
    -- takes for itself: an empty slot pays it here instead of inside the paint, a slot holding something
    -- pays it twice. Only a live container can have an empty slot -- a snapshot draws what the vault
    -- recorded, which is the vault's own pool -- and a slot that is mid-move reads as held (the record
    -- carries its lock), so a slot being written is never the bare one.
    local bare = (not snap)
      and ((ns.ContainerInfo or C_Container.GetContainerItemInfo)(c.bag, c.slot) == nil)
    local b = self:Acquire(st, c, bare)
    if not b then return end
    local h = b.holder
    if b.wpeBag ~= c.bag or b.wpeSlot ~= c.slot then
      -- A folded cell (combine stacks) is counted apart: its plan entry stands for a group and names the
      -- slot that represents it, so a rebind here can mean the group's representative moved rather than a
      -- piece arriving -- a different cause with a different fix.
      -- Only the cell's own entry is dropped: the slot it showed before this rebind is often drawn by
      -- another cell by now -- the two kinds swap places over one key whenever a slot fills or empties --
      -- and clearing the key blind would take the map away from the cell that is on screen.
      if b.wpeBag then
        local was = b.wpeBag * 1000 + b.wpeSlot
        if st.byKey[was] == b then st.byKey[was] = nil end
      end
      if not snap then
        h:SetID(c.bag); b:SetID(c.slot); b.wpeBagID = c.bag
      end
      b.wpeBag, b.wpeSlot, b.link = c.bag, c.slot, nil
    end
    if b.wpeSize ~= size then ns.SnapSize(h, size, size); b.wpeSize = size end
    if b.wpeX ~= c.x or b.wpeY ~= c.y then
      h:ClearAllPoints(); ns.SnapPoint(h, "TOPLEFT", st.content, "TOPLEFT", c.x, c.y)
      b.wpeX, b.wpeY = c.x, c.y
    end
    -- The view is part of a cell's paint recipe: the grouped view rings reagents by item class, not by
    -- which bag holds them (see Bags.lua). A cell that keeps its slot through a view switch has nothing
    -- else to tell it the recipe changed, and the guarded repaint below would leave the ring of the view
    -- it was drawn in, so the link is dropped when the flag itself flips and not only on a full repaint.
    local cat = self:CatMode()
    if repaint or b.wpeCat ~= cat or b.wpeForce ~= c.force then
      b.link = nil
    end
    if not h:IsShown() then h:Show() end
    if not b:IsShown() then b:Show() end
    -- Combine-stacks sum for a folded cell (grouped view only; nil everywhere else), overriding just the
    -- drawn count. Kept off b so a plan entry reused as a single clears it.
    b.wpeForce = c.force
    b.wpeCat = cat
    if bare then
      ns.PaintBareCell(b)
    elseif snap then
      ns.PaintVaultButton(b, ns.Vault:Slot(st.mode, c.bag, c.slot), c.bag, c.force)
    elseif passDirty and b.link ~= nil and (not passDirty[c.bag]
           or (passSlots and passSlots[c.bag] ~= nil and passSlots[c.bag] ~= true
               and not (type(passSlots[c.bag]) == "table" and passSlots[c.bag][c.slot] == true))) then
      -- The pass names the tabs this batch of events touched and the slots inside them whose contents
      -- differ: a cell that stayed on the same untouched slot still holds the picture its last paint
      -- drew, so only the crop needs its usual check.
      ns.ApplyIconZoom(b)
    else
      -- The ring pass at the end of the layout asks only the cells this pass repainted; an untouched
      -- cell still wears the ring its last paint gave it.
      local need = st.ringNeed
      if not need then need = {}; st.ringNeed = need end
      if not b.wpeRingNeed then b.wpeRingNeed = true; need[#need + 1] = b end
      ns.UpdateItemButton(b)
    end
    ns.ApplySearchToButton(b, self.filters)
    st.live[i] = b
    st.byKey[c.bag * 1000 + c.slot] = b
  end, function()
    self:HideUnclaimed(st)
    if st.filling == token then st.filling = nil end
    -- A layout asked for while this pass was filling waited for it; it runs now, on the finished plan.
    if st.relayout then st.relayout = nil; self:Layout() end
    self:ArmTransfer()
    ns.RefreshCellTip(self.frame, select(3, self:CellUnderCursor()))
  end, token)
end

function View:Fonts()
  applyDensity(self:CellSize())
  local path = ns.Fonts:Current()
  local base = self:FontSize()
  self.fontPath, self.fontBase = path, base
  local function put(fs, delta)
    if fs then fs:SetFont(path, math.max(7, base + (delta or 0)), ns.OutlineFlags()) end
  end
  local bh = math.max(20, base + 6)
  -- A measured width is a fraction of a pixel at most ui scales, and this pass runs on every layout: left
  -- raw, the window's snap pass resized each of these a frame later, and the next layout put the fraction
  -- back -- the tabs and the footer buttons changed size by a pixel on every deposit. SnapSize asks the
  -- same question that pass asks, so a repeat pass leaves the size alone, as the bags' header does.
  local function fit(btn, minW, pad, h)
    if not (btn and btn.Text) then return end
    ns.SnapSize(btn, math.max(minW, math.ceil(btn.Text:GetStringWidth()) + (pad or 16)), h or bh)
  end
  put(self.freeText, -1)
  put(self.hint, 0)
  put(self.lockHint, 0)
  if self.money then
    put(self.money, 3)
    Theme:Money(self.money)
  end
  put(self.moneyCaption, -3)
  local sh = math.max(22, base + 8)
  -- The search box carries a box job of its own (ns.CreateSearchBox), which refits its height on the
  -- window's snap pass from the target stored there. Handing it the same height here, instead of setting
  -- the frame alone, keeps that target equal to what is on screen, so the pass has nothing left to change.
  if self.search then put(self.search, 0); put(self.search.Hint, 0); ns.SnapBox(self.search, nil, sh) end
  if self.bankTab then put(self.bankTab.Text, -1); fit(self.bankTab, 52, nil, HBTN) end
  if self.wbTab then put(self.wbTab.Text, -1); fit(self.wbTab, 68, nil, HBTN) end
  if self.charBtn then
    put(self.charBtn.Text, -1)
    self.charBtn.Text:SetFont(path, math.max(7, base - 1), ns.OutlineFlags())
    self.charBtn:SetHeight(ns.SnapValue(self.charBtn, sh))
  end
  if self.txBtn then
    put(self.txBtn.Text, -1)
    self.txBtn.Text:SetFont(path, math.max(7, base - 1), ns.OutlineFlags())
    self.txBtn:SetHeight(ns.SnapValue(self.txBtn, sh))
  end
  if self.depositBtn then put(self.depositBtn.Text, -1); fit(self.depositBtn, 70, 18) end
  if self.withdrawBtn then put(self.withdrawBtn.Text, -1); fit(self.withdrawBtn, 76, 18) end
  -- The deposit-items label is the game's own and can be long ("Deposit All Reagents"), so the button
  -- is not a fixed width: the font goes on here and UpdateFooter sizes it to whatever text the bank type
  -- put on it. The reagents label rides the same face as the rest of the footer.
  if self.depItemsBtn then put(self.depItemsBtn.Text, -1) end
  if self.reagLabel then put(self.reagLabel, -1) end
  if self.frame and self.frame.wpeBar then
    self.frame.wpeBar:Fonts(path, math.max(8, base - 2))
    self.frame.wpeBar:Size(ns.Density(self:CellSize()).moveH)
  end
  for _, st in pairs(self.state) do
    for _, l in ipairs(st.labels) do put(l, -2) end
  end
end

function View:LayoutMode(st, light)
  -- The crosshairs the between-passes repaint drew belong to the picture this pass is about to replace: the
  -- plan below places the real holes in the same places, so the hand-drawn ones are cleared first rather
  -- than left to double the mark.
  self:HideTouchHoles(st)
  local cols = self:Cols(st.mode)
  local size, gap = ns.GridMetrics(self.frame, self:CellSize(st.mode), Bags.gap or 4)
  st.iconSize = size
  st.pxGap = gap
  local key = self:PaintKey(size)
  local repaint = (st.paintKey ~= key)
  -- The key is spent by the pass that repaints: a light pass moves holders only, so it leaves the key
  -- alone and the trailing full pass still sees the change and repaints once.
  if not light then st.paintKey = key end
  self:BeginPass(st)
  -- The tabs this pass heard about: handed to Run so cells of untouched tabs skip the repaint. Only a
  -- full live pass with a known dirty set uses it; a whole-bank pass (needLayout) paints everything.
  local passDirty
  if not light and not self.snap and not st.needLayout then
    if next(st.dirty) then
      passDirty = st.dirty
      st.dirty = {}
    elseif st.passDirty and next(st.passDirty) then
      passDirty = st.passDirty
    end
  end
  st.passDirty = passDirty
  if not passDirty then wipe(st.dirty) end
  st.needLayout = nil
  local n, contentH, used, total = self:Plan(st, size, cols, gap, light)
  st.shown, st.used, st.total = n, used, total
  st.contentH = math.max(size, contentH)
  -- The section drop targets follow the pass that placed them: shown while a piece rides the cursor in
  -- the grouped view, hidden the rest of the time and always in the grid.
  self:SyncCatZones()
  if light then
    -- Movers only: the plan already carries every cell's geometry, so holders travel without paint and
    -- without restarting the draw. A slot the plan draws that has no cell of its own yet (a piece that
    -- arrived since the last full pass) is left to that pass: a light pass moves cells, and a cell handed a
    -- slot it was not showing would have nothing on it but its neighbour's picture. The light pass leaves
    -- the paint key alone anyway, so the full pass behind it draws those cells.
    for i = 1, n do
      local c = st.plan[i]
      local slotKey = c.bag * 1000 + c.slot
      local b = st.byKey and st.byKey[slotKey]
      if b and not st.claim[b] then
        st.claim[b] = true
        local h = b.holder
        if b.wpeSize ~= size then ns.SnapSize(h, size, size); b.wpeSize = size end
        if b.wpeX ~= c.x or b.wpeY ~= c.y then
          h:ClearAllPoints()
          ns.SnapPoint(h, "TOPLEFT", st.content, "TOPLEFT", c.x, c.y)
          b.wpeX, b.wpeY = c.x, c.y
        end
        st.live[i] = b
        st.byKey[slotKey] = b
      end
    end
    self:HideUnclaimed(st)
    if st == self.cur then self:Resize(st) end
    return
  end
  if st == self.cur then
    self:Resize(st)
    self:UpdateMeta()
    self:UpdateFooter()
    local lock = st.locked
    if st.content then st.content:SetShown(not lock) end
    if self.hint then self.hint:SetShown((st.blank and not lock) and true or false) end
    if self.lockHint then
      self.lockHint:ClearAllPoints()
      if lock then
        self.lockHint:SetText(lock)
        ns.SnapPoint(self.lockHint, "CENTER", (self.frame and self.frame.wpeScroll) or st.content, "CENTER", 0, 0)
      end
      self.lockHint:SetShown(lock and true or false)
    end
  end
  self:Run(st, repaint)
  if not light and st == self.cur and not self.snap and self:CatMode() then
    local sig = st.catTabSig or {}
    st.catTabSig = sig
    for _, bag in ipairs(self:CatBags(st.mode)) do sig[bag] = tabSignature(bag) end
  end
end

function View:Layout(light)
  if not (self.frame and self.cur) then return end
  -- The bank a deposit follows is read off the pass that draws the grid: the field every deposit path asks is set
  -- here, not only when the view is activated. The two came apart in play -- the warband tab on screen and a
  -- deposit in the character bank, because the game's own deposit reads the type its panel has active and the
  -- panel's was still the character bank (the tab click that put the warband up was ours, since the game's own tab
  -- button cannot be clicked while its bank is not viewable here). Refreshed per pass, the destination is the bank
  -- the player is looking at however the two views got out of step.
  self.depositType = self.bankerOpen and bankTypeFor(self.cur.mode or self.mode) or nil
  local t
  -- A pass is painted a slice at a time, and a pass that starts while one is still filling drops it
  -- mid-way: a fresh pass begins at the first cell, so a run of changes faster than a pass leaves the far
  -- end of the plan drawing the superseded state and only catches up once the run stops. The transfer
  -- re-lays the view out as it goes, which is exactly that run. Wait for the fill instead; it runs the
  -- layout it was asked for when it ends. The age check is the way out if a fill ever dies holding the
  -- flag, so a bad pass cannot leave the window unable to lay out at all.
  local st = self.cur
  if st.filling then
    if (GetTime() - (st.fillAt or 0)) < 2 then st.relayout = true; return end
    st.filling = nil
  end
  st.relayout = nil
  applyDensity(self:CellSize())
  if light then
    -- Positions only, same contract as the bags' light pass: no paint, no pass, no footer.
    self:LayoutMode(self.cur, true)
    return
  end
  -- The grid is drawn afresh below, so any tab-hover dim is dropped here rather than left to ride the
  -- repaint: a tab hidden out from under the cursor fires no OnLeave, and the dim would then stick. A
  -- light pass keeps it — it moves cells, not paint, and the flag travels with the cell.
  self:ClearTabHighlight()
  -- A font, theme or slot-style change bumps Bags.styleGen. The bags nil every cell's link on that
  -- (Bags:Refont) so the next paint redraws its text at the new face; the bank pools live here and were
  -- never cleared, so a badge like the bind tag kept the old font. The paint runs in one call under a
  -- cancel token, and repaint is decided once by a PaintKey change: a second Layout in the same batch
  -- (the FitHeader/ApplyFont timers relayout fires) sees the key already stored, decides repaint is
  -- false, and stops the first pass where it stands, leaving every cell it had not reached on the old face
  -- until a drag changed the link. Clearing the links across both states whenever the generation moved
  -- makes the guard in UpdateItemButton miss on every cell regardless of that race, as the bags do.
  if self.styleGenSeen ~= Bags.styleGen then
    self.styleGenSeen = Bags.styleGen
    for _, st in pairs(self.state) do
      for _, b in ipairs(st.pool) do b.link = nil end
      for _, b in ipairs(st.vpool) do b.link = nil end
    end
  end
  self:Fonts()
  self:AnchorHeader()
  -- The strip is built before the size pass, not after it: it is part of the window's footprint (see
  -- StripMetrics), and a pass that measured last time's strip put the tabs of a freshly bought tab off the top.
  self:RefreshStrip()
  self:LayoutMode(self.cur)
  -- A cell that takes the early return keeps whatever cooldown it last drew, and a bank
  -- that reopens on the same size and the same tab repaints nothing. The rows outside the
  -- bank each re-arm themselves on show for the same reason.
  self:Cooldowns()
end

function View:Resize(st)
  local gw = gridWidth(st.iconSize, self:Cols(st.mode), st.pxGap or Bags.gap or 4)
  -- The window stops at its share of the screen and the plan scrolls inside it: the header, the tabs and the
  -- footer stay where they are, and the bar shows up only when a row is left over. The strip of bank tabs
  -- above the frame is part of the window: its height comes off both the cap and the visible height, and its
  -- width off the room the clamp leaves at the right edge.
  local top, foot = self:HeaderH() + 4, self:FooterH()
  local stripH = self:StripMetrics()
  local h = ns.CapHeight(self.frame, stripH + top + st.contentH + foot)
  local viewH = math.min(st.contentH, math.max(1, h - stripH - top - foot))
  st.viewH = viewH
  ns.ScrollLayout(self.frame, st.content, PAD, -top, gw, viewH, st.contentH,
    (st.iconSize or 32) + (st.pxGap or 4))
  -- SnapSize the frame, not SetSize: the window is anchored by a bottom corner and Rebase squares that
  -- corner to the pixel grid, so a whole-pixel height lands the top edge on the grid too. content
  -- anchors TOPLEFT to that top, so once the top is grid-aligned every caption and hairline SnapPointed
  -- relative to content comes out crisp. A raw fractional height left the top (and so all of cat view)
  -- half a pixel off; warband's height happened to sum near a pixel, bank's did not, which is why only
  -- the bank read fuzzy.
  ns.SnapSize(self.frame, PAD * 2 + gw, top + viewH + foot)
  -- The plate runs the whole window (Theme:FitPlate). Fitted on every layout rather than where the tab
  -- is picked, so a restyle or a tab switch both leave it where the theme says it belongs.
  Theme:FitPlate(self.gridBg, self.frame)
  self:FitFootprint()
  ns.Rebase(self.frame, "bankPos")
  -- The pocket is not measured against this window on the way through: it belongs to the bags alone, so neither
  -- its seam nor its dock is repaired when the bank resizes or is dragged (see seamWindow in Core/Widgets.lua).
  ns.SnapWindowSoon(self.frame)
end

function View:FitHeader()
  self:FlowHeader()
  if self.search then self.search:Show() end
  if self.freeText then
    local edge = self.headEdge and self.headEdge:GetLeft()
    local from = self.freeText:GetLeft()
    local show = true
    if edge and from then
      show = (edge - from - 10) >= math.ceil(self.freeText:GetStringWidth())
    end
    self.freeText:SetShown(show)
  end
end

function View:UpdateMeta()
  local st = self.cur
  self:UpdateCharBtn()
  if self.freeText and st then
    self.freeText:SetText((ns.L["Slots %d/%d"]):format(st.used or 0, st.total or 0))
  end
  self:FitHeader()
end

function View:Sort()
  -- Which bank the sort is spent on. The panel's type is the game's own pick and is usually the truth, but
  -- not when the bank it names cannot be viewed where we stand: the warband portal opens with the character
  -- tab still selected, because the client only learns the portal's kind a moment after the window is up.
  -- Following that type there sorted nothing at all -- bankLive answered false and the button, which
  -- UpdateFooter shows off the view's own mode, did its nothing quietly. Activate reads the same pair the
  -- same way, so the two cannot disagree about which bank is on screen.
  local mode = self.mode
  local bm = self:BlizzMode()
  if bm and bm ~= mode and self:ModeAvailable(bm) then mode = bm end
  local bt = bankTypeFor(mode)
  if not bankLive(self, bt) then return end
  -- A bank with no tabs bought has nothing to tidy, so the count is read before the sort is spent. Only a
  -- real zero stops it. The count is asked per bank type and the account bank is not what the call was
  -- written for: it answers nil in some builds, and reading that as "no tabs" killed the sort outright on
  -- the very bank that has them, with no error to show for it.
  if C_Bank and C_Bank.FetchNumPurchasedBankTabs then
    local ok, tabs = pcall(C_Bank.FetchNumPurchasedBankTabs, bt)
    tabs = ok and tonumber(tabs) or nil
    if tabs and tabs <= 0 then return end
  end
  -- The held places go with the sort, the same way they go in the bags: a hole holds the spot a piece left
  -- so the view does not reflow under the cursor, and a sort is the player asking it to reflow. The plan
  -- cache is dropped with them, so the pass that follows files the bank again instead of replaying holes
  -- over slots the sort has already filled.
  local st = self.cur
  if st and (st.catMemory or st.planCache or st.tabCache) then
    self:HideCatHoles(st, 0)
    st.catMemory, st.planCache, st.tabCache = nil, nil, nil
  end
  if PlaySound and SOUNDKIT and SOUNDKIT.UI_BAG_SORTING_01 then
    PlaySound(SOUNDKIT.UI_BAG_SORTING_01)
  end
  if C_Container.SortBank then
    C_Container.SortBank(bt)
  elseif mode == "warband" then
    if C_Container.SortAccountBankBags then C_Container.SortAccountBankBags() end
  elseif C_Container.SortBankBags then
    C_Container.SortBankBags()
  end
end

function View:UpdateFooter()
  if not self.frame then return end
  local bt = bankTypeFor(self.mode)
  local live = bankLive(self, bt)
  local transfer = live and moneyTransfer(bt)
  -- Sort works on the live bank slots whatever view is shown, exactly as the bags' clean-up button does.
  -- In the category view the grouped picture barely tells, but the bank underneath is tidied for the next
  -- switch back to tabs. Only a bank with no live container has nothing to sort, so that alone hides it.
  if self.sortBtn then self.sortBtn:SetShown(live) end
  self:FlowHeader()

  local function gate(btn, canName)
    if not btn then return end
    btn:SetShown(transfer)
    if not transfer then return end
    local can, fn = false, C_Bank and C_Bank[canName]
    if fn then local ok, v = pcall(fn, bt); can = ok and v end
    ns.SetButtonEnabled(btn, can)
  end
  gate(self.depositBtn, "CanDepositMoney")
  gate(self.withdrawBtn, "CanWithdrawMoney")

  -- Deposit items and its reagents box live with a banker only, like the money buttons, and only for a
  -- bank type the game will auto-deposit into. The label is the game's own, so it reads "Deposit" in the
  -- character bank and the warbound wording in the warband, matching the default bank on every client.
  do
    local autoDep = live and C_Bank and C_Bank.DoesBankTypeSupportAutoDeposit
    local canDep = false
    if autoDep then local ok, v = pcall(C_Bank.DoesBankTypeSupportAutoDeposit, bt); canDep = ok and v end
    local account = bt == (Enum and Enum.BankType and Enum.BankType.Account)
    -- "Want" is the bank type's answer: whether the control belongs here at all. FlowHeader has the
    -- final say on shown state, dropping either one on its own when the row runs out of room, so it must
    -- know the width of both before deciding. Set the label and width here, flag want, then flow.
    self.depWant = canDep and true or false
    if self.depItemsBtn and canDep then
      -- Our own button, our own words in every locale: the character bank files reagents, the warband
      -- files warbound items, so the label follows the type. Read live from ns.L so a language change
      -- (which calls Refresh -> Layout -> here) re-evaluates it, the same as every other label.
      self.depItemsBtn.Text:SetText(ns.L[account and "Deposit warbound items" or "Deposit reagents"])
      -- Width follows the label: the words differ by bank type and locale, so a fixed box clipped the
      -- longer ones. Pad each side so the text is never flush to the edge, and keep the header height.
      -- Measured, so it is put on the pixel grid here: the flow below hangs the reagents box off this
      -- button's left edge, and a fractional width left both of them between two pixels, with the window's
      -- snap pass moving them on the frame after every money change.
      -- Measured in whole physical pixels and sized the way every other button of this row is built. A text
      -- width rounded up in points and a size forced to an odd pixel count both put the "edge" of this
      -- button on either side of a whole pixel depending on where the window stands, and the two controls
      -- that hang off it -- the reagents box and its label -- moved with it. That pass runs on every bank
      -- update, and taking a piece onto the cursor is one: the header stepped by a pixel each time.
      local w = ns.SnapValue(self.depItemsBtn, self.depItemsBtn.Text:GetStringWidth() + 24)
      ns.SnapBox(self.depItemsBtn, math.max(70, w), HBTN)
    end
    -- The reagents box is a warband idea: only the account bank sorts reagents into a reagent tab, so the
    -- character bank offers the deposit button without it, exactly as the default frame gates it.
    self.reagWant = canDep and account
    if self.reagBox and self.reagWant then
      self.reagBox.mark:SetShown(GetCVarBool("bankAutoDepositReagents"))
    end
    -- Both live on the top row now, so re-flow the header once want/width are set: FlowHeader fits each
    -- against the tabs' edge and shows or hides it on its own.
    self:FlowHeader()
  end

  for mode, b in pairs(self.buyBtn or {}) do if mode ~= self.mode then b:Hide() end end
  local buy = self.buyBtn and self.buyBtn[self.mode]
  if buy then
    local cost = live and purchasableCost(bt) or nil
    cost = tonumber(cost) or nil
    buy.cost = cost
  end

  if self.money then
    -- The character bank holds no money of its own, so its footer reads the purse the player
    -- carries, while the warband footer reads what the warband holds. The caption is the only
    -- thing that tells the two apart, so it follows the number and not the window.
    local warband = bt == (Enum and Enum.BankType and Enum.BankType.Account)
    local sum
    if warband then
      local abt = Enum and Enum.BankType and Enum.BankType.Account
      if self.bankerOpen and abt and C_Bank and C_Bank.FetchDepositedMoney then
        local ok, v = pcall(C_Bank.FetchDepositedMoney, abt)
        if ok then sum = v end
      end
      if sum == nil then sum = ns.Vault:WarbandMoney() end
    else
      -- The viewed character's purse: own reads live, another character reads its remembered gold, and a
      -- wiped purse reads nil so the footer draws a dash rather than the viewer's own money.
      sum = ns.Vault:CharGold(ns.Vault:ViewKey("bank"))
    end
    -- The inset follows the money setting (ns.FootInset in Bags.lua: gold only, or gold only with letters,
    -- sits the line closer to the window's edge), and the setting can be flipped while the window is up,
    -- so the line is re-anchored where it is written and not only where it is built.
    self.money:ClearAllPoints()
    ns.SnapPoint(self.money, "BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -(PAD + ns.FootInset(FOOT_RIGHT)), 7 + Theme:ContentPad("bottom"))
    -- The face the footer is written in goes with the amount: the coin in it is sized off that face (see
    -- coinSet in Bags.lua), so a bank footer whose font ever changes keeps the coin on the digits.
    local face = select(2, self.money:GetFont())
    self.money:SetText(sum and ns.FormatMoney(sum, nil, Theme:IsLight(), nil, face) or "—")
    self.moneyCaption:SetText(ns.L[warband and "WARBAND BANK" or "ON HAND"])
  end

  local need = PAD * 2 + 12
  if transfer then
    if self.depositBtn then need = need + self.depositBtn:GetWidth() + 4 end
    if self.withdrawBtn then need = need + self.withdrawBtn:GetWidth() + 8 end
  end
  if buy and buy:IsShown() then need = need + buy:GetWidth() + 8 end
  if self.hint and self.hint:IsShown() then need = need + math.ceil(self.hint:GetStringWidth()) + 8 end
  if self.money then need = need + math.ceil(self.money:GetStringWidth()) end
  local w = self.frame:GetWidth()
  if self.moneyCaption then
    local capW = math.ceil(self.moneyCaption:GetStringWidth()) + 6
    self.moneyCaption:SetShown(need + capW <= w)
  end
  if need > w then self.frame:SetWidth(need) end
end

function View:ApplySearch()
  local st = self.cur
  if not st then return end
  local live = st.live or {}
  for j = 1, #live do
    local b = live[j]
    if b then ns.ApplySearchToButton(b, self.filters) end
  end
  self:ArmTransfer()
end

-- The bank's half of ns.PaintVerdicts: the cells of every state (both views and the snapshot pools) that
-- carry one of the links a late verdict named. See Bags:RepaintLinks for why the link is dropped first,
-- why hidden cells are left alone, and what the count means: a live cell answers with the paint guard's own
-- verdict, a snapshot cell only with the name (ns.PaintVaultButton has no second return), so those count as
-- handed a record. A record that no longer carries the link its cell draws -- a slot its character has
-- refilled since the capture -- is left where it stands, since the pass that draws the snapshot next is the
-- one that knows what belongs there.
function View:RepaintLinks(links)
  local painted = 0
  for _, st in pairs(self.state) do
    local live, snap = st.pool, st.vpool or {}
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
        local rec = ns.Vault and ns.Vault:Slot(st.mode, b.wpeBag, b.wpeSlot)
        if rec and rec.l == link then
          b.link = nil
          ns.PaintVaultButton(b, rec, b.wpeBag, b.wpeForce)
          ns.ApplySearchToButton(b, self.filters)
          painted = painted + 1
        end
      end
    end
  end
  self:RepaintRings(painted)
  return painted
end

-- The bank's half of a changed sale mark: the cells of every state that show the marked item, and no
-- others. The shape and the rules are RepaintLinks' own (the link is dropped first, hidden cells wait for
-- the pass that draws them, a snapshot cell paints only while its record still carries the link); only the
-- test differs -- a mark is named by ns.MarkCarries, not by the link itself. It earns its keep because this
-- window draws far more cells than the bags, and without it an alt-click beside the open bank would re-lay
-- every one of them out for a single badge.
function View:RepaintMark(key)
  local painted = 0
  for _, st in pairs(self.state) do
    local live, snap = st.pool, st.vpool or {}
    for i = 1, #live do
      local b = live[i]
      local link = b.link
      if link and b.holder and b.holder:IsShown() and ns.MarkCarries(link, key) then
        b.link = nil
        if (select(2, ns.UpdateItemButton(b))) then painted = painted + 1 end
        ns.ApplySearchToButton(b, self.filters)
      end
    end
    for i = 1, #snap do
      local b = snap[i]
      local link = b.link
      if link and b.holder and b.holder:IsShown() and ns.MarkCarries(link, key) then
        local rec = ns.Vault and ns.Vault:Slot(st.mode, b.wpeBag, b.wpeSlot)
        if rec and rec.l == link then
          b.link = nil
          ns.PaintVaultButton(b, rec, b.wpeBag, b.wpeForce)
          ns.ApplySearchToButton(b, self.filters)
          painted = painted + 1
        end
      end
    end
  end
  self:RepaintRings(painted)
  return painted
end

-- The red ring of the live bank is a pass of its own (ns.BankRingFill), run at the end of a layout: a cell
-- is painted as its item, quality ring and all, and that pass puts the red over the cells whose verdict says
-- no. So every walk that repaints single cells asks it again for the cells it reached -- without it the
-- pieces whose verdict landed after the layout kept the quality ring until they were moved, which in a full
-- warband bank after a /reload was the last few of three hundred, the ones the scan had deferred. A
-- snapshot draws its own rings (ns.PaintVaultButton) and has no live bank to ask.
function View:RepaintRings(painted)
  if painted > 0 and not self.snap and ns.BankRingFill then ns.BankRingFill() end
end

function View:CountSlots(mode)
  local total, used = 0, 0
  local only = self:TabSel(mode)
  for _, sec in ipairs(self:Sections(mode)) do
    for _, bag in ipairs(sec.ids) do
      if not only or bag == only then
      if self.snap then
        total = total + ns.Vault:Count(mode, bag)
        used = used + ns.Vault:Used(mode, bag)
      else
        local num = C_Container.GetContainerNumSlots(bag) or 0
        total = total + num
        used = used + (num - (select(1, C_Container.GetContainerNumFreeSlots(bag)) or 0))
      end
      end
    end
  end
  return total, used
end

-- Grey (or un-grey) the one cell that just changed lock state, the way Blizzard's bags desaturate a locked
-- item mid-move. Only the live view keeps a bag*1000+slot map (byKey); the grouped and grid layouts share
-- it, so one lookup covers both. A snapshot has no live locks. Cheaper than a full dirty pass for a state
-- that flips many times a second during a category transfer.
function View:RefreshLock(bag, slot)
  if self.snap or not (self.frame and self.frame:IsShown()) then return end
  local st = self.cur
  if not (st and st.byKey) then return end
  local b = st.byKey[bag * 1000 + slot]
  -- A lock on a slot drawn by a bare cell has nothing to grey: an empty slot's picture is one colour, and
  -- the cell is bare only while the slot holds nothing at all.
  if b and not b.wpeBare then ns.UpdateItemLock(b) end
end

-- The tabs in st.dirty whose contents differ from the last full grouped pass (see tabSignature). nil
-- when no grouped pass has stored a signature yet or when every dirty tab still holds what was drawn; the
-- second return says whether anything was dirty at all. Reads each dirty tab's signature once: the same
-- walk answers whether a refresh is only a lock change, and which tabs a capture and a paint pass really
-- have to cover.
function View:DirtyChanged(st)
  local sig = st.catTabSig
  local any = next(st.dirty) ~= nil
  if not sig then return nil, any end
  local changed
  for bag in pairs(st.dirty) do
    if sig[bag] ~= tabSignature(bag) then
      if not changed then changed = {} end
      changed[bag] = true
    end
  end
  return changed, any
end

-- The contents did not change, only a slot's lock flag did: dim or undim the cells on screen and leave the
-- layout where it stands. A settle event names a whole tab, yet only the piece that just moved has a lock
-- to change, so the slot is read here once (the signature check above already warmed the cache) and the
-- cell is handed to UpdateItemLock only when its lock or shade differs from what it already wears. Sending
-- every cell of the tab through the repaint was the whole cost of this walk.
function View:RelockDirty(st)
  local read = ns.ContainerInfo or C_Container.GetContainerItemInfo
  for bag in pairs(st.dirty) do
    local num = C_Container.GetContainerNumSlots(bag) or 0
    for slot = 1, num do
      local b = st.byKey and st.byKey[bag * 1000 + slot]
      if b and not b.wpeBare and b.wpeBagID then
        local info = read(bag, slot)
        local locked = (info and info.isLocked) and true or false
        local shade = (locked or b.searchMiss or b.bagMiss) and true or false
        if b.wpeItemLocked ~= locked or b.wpeLockShade ~= shade then
          ns.UpdateItemLock(b)
        end
      end
    end
  end
  wipe(st.dirty)
end

function View:UpdateDirty()
  local st = self.cur
  if self.snap then return end
  if not (st and self.frame and self.frame:IsShown()) then return end
  -- Grouped mode files each slot by its contents, so a changed slot can leave its section: an in-place
  -- repaint would leave it drawn under the wrong caption. Rebuild the whole pass, as the bags do. The
  -- anti-jump while a banker is open lives in PlanCats (slot memory + holes), not here.
  if self:CatMode() then
    if next(st.dirty) then
      local dirty = st.dirty
      st.dirty, st.passDirty = {}, dirty
      self:Layout()
    end
    return
  end
  local total, used = self:CountSlots(st.mode)
  if total ~= st.total then
    local dirty = st.dirty
    st.dirty, st.passDirty = {}, dirty
    self:Layout()
    return
  end
  st.used = used
  local q = self.drawQueue or {}
  self.drawQueue = q
  local n = 0
  for bag in pairs(st.dirty) do
    local num = C_Container.GetContainerNumSlots(bag) or 0
    for slot = 1, num do
      local b = st.byKey[bag * 1000 + slot]
      -- A bare cell cannot take the paint: if it is the cell of a slot that just changed, the slot either
      -- holds something now -- and only a pass can build the cell that draws it -- or it is still empty and
      -- has nothing to repaint. Either way the answer is the whole pass, which re-reads every slot and
      -- hands each entry the kind of cell it wants.
      if b and b.wpeBare then
        local dirty = st.dirty
        st.dirty, st.passDirty = {}, dirty
        self:Layout()
        return
      end
      if b then n = n + 1; q[n] = b end
    end
  end
  wipe(st.dirty)
  self:UpdateMeta()
  self:Draw(st, q, n, function(b)
    ns.UpdateItemButton(b)
    ns.ApplySearchToButton(b, self.filters)
  end, function() ns.RefreshCellTip(self.frame, select(3, self:CellUnderCursor())) end, st.drawToken)
end

-- Repaint the cells of the tabs that just changed, where they stand: no plan, no move, no paint of the
-- whole window. A piece that left shows its slot empty until the next pass reflows the section it stood in;
-- a piece that arrived into a slot that already had a cell shows at once (the grid draws every slot); one
-- that arrived into a slot the grouped view does not draw yet waits for the pass that draws it. This is
-- what keeps a transfer's picture alive between the wide-spaced passes a run is laid out on -- the same
-- in-place path the bags take between their passes.
function View:TouchDirty()
  local st = self.cur
  if self.snap or not (st and self.frame and self.frame:IsShown()) then return end
  if not next(st.dirty) then return end
  -- The events that ask for this arrive in bursts: a slot-changed event names no tab, so every move stirs
  -- several of them and each sweep walks the whole open bank. One sweep per quarter second is what keeps
  -- the picture alive (it is the cadence the passes used before this), and the cap is what stops a burst
  -- from multiplying the cost. Dirt left behind is picked up by the next sweep or by the next pass.
  local now = GetTime()
  if (now - (self.touchT or 0)) < TOUCH_GAP then return end
  self.touchT = now
  local q, n = self.touchQueue or {}, 0
  self.touchQueue = q
  for bag in pairs(st.dirty) do
    local num = C_Container.GetContainerNumSlots(bag) or 0
    for slot = 1, num do
      local b = st.byKey[bag * 1000 + slot]
      -- A bare cell means a slot that was empty has changed: a piece has landed in it (this sweep runs
      -- while a run is moving, and the slots a run aims at are empty ones), and the cell that draws a piece
      -- is built by a pass. The pass is asked for here instead of a paint that would land on the empty
      -- cell's picture, and the dirt is left standing for it.
      if b and b.wpeBare then self.cur.needLayout = true; return end
      if b then n = n + 1; q[n] = b end
    end
  end
  wipe(st.dirty)
  -- The same pass as every other run of paints -- one call, and past its ceiling it yields -- so a bank of a
  -- thousand cells cannot blow the frame on the event that asked for it. The sweep joins the running epoch
  -- instead of minting its own token: a fresh token
  -- would drop a fill still painting its plan, whose tail (and finish callback) would then never run.
  -- A pass that starts while this is still filling takes the draw token over and this one stops where it
  -- is: the pass repaints everything it would have reached anyway.
  local cat = self:CatMode()
  self:Draw(st, q, n, function(b)
    -- The search pass is spent only on a cell that repainted. UpdateItemButton's own guard is a comparison
    -- of everything the search reads off a cell -- its meta, its counts, its lock -- so a cell the guard
    -- skipped is a cell whose answer to the same filters is the one already painted on it. The second
    -- return is that guard's verdict: true only where the cell was really drawn.
    local _, painted = ns.UpdateItemButton(b)
    if not painted then return end
    local info = (ns.ContainerInfo or C_Container.GetContainerItemInfo)(b.wpeBagID, b:GetID())
    if cat and not (info and (info.hyperlink or info.itemID)) then
      -- Emptied in the grouped view: the place is a hole from now on, so it is crossed out on this very
      -- repaint instead of standing empty until the next pass reflows the section.
      self:ParkAsHole(st, b)
    else
      ns.ApplySearchToButton(b, self.filters)
    end
  end, nil, st.drawToken)
end

-- Record the refresh as due and arm the one timer that runs it. The dirt itself is already in st.dirty
-- (or st.needLayout): a named refresh marked its tab, an unnamed one marked the tabs it could not name.
local function armRefresh(self, named)
  self.refreshGen = (self.refreshGen or 0) + 1
  -- A paced run is moving: the dirt is recorded by the caller, but the capture, the tabs and the layout are
  -- spaced by the run's own gap (Cats.RUN_GAP, then the run's final pass) instead of one per moved piece.
  -- What a spaced pass costs is the plan walk plus the cells that actually moved: the paint below keeps
  -- each link and lets UpdateItemButton's own guard skip the cells the run never touched.
  local moving = ns.Categories and ns.Categories.MoveQuiet and ns.Categories:MoveQuiet()
  if moving then
    local now = GetTime()
    if (now - (self.viewT or 0)) < (ns.Categories.PassGap and ns.Categories:PassGap() or 1) then
      -- Between the spaced passes the window is kept alive where the pieces stand. A slot-changed event
      -- names no tab, so every tab of this bank is the suspect here and they all join the sweep; the
      -- layout itself waits, since re-bucketing the window per piece is what the wide gap is avoiding.
      if not named then
        for _, tab in ipairs(self:CatBags(self.cur.mode)) do self.cur.dirty[tab] = true end
      end
      self:TouchDirty()
      return
    end
    self.viewT = now
  end
  -- One refresh covers everything that lands while it waits, and a refresh already waiting is not pushed
  -- back. Re-arming the timer on every event instead made this a trailing debounce: a run of changes
  -- faster than the wait (a whole category moving into the bank) held the view still until the run
  -- stopped, so the pieces all appeared at once at the end instead of as they arrived.
  if self.refreshPending then return end
  self.refreshPending = true
  C_Timer.After(0.1, function()
    self.refreshPending = nil
    self.passGen = (self.passGen or 0) + 1
    local st = self.cur
    local moving = ns.Categories and ns.Categories.MoveQuiet and ns.Categories:MoveQuiet()
    -- A second slot-changed event that only reports the move settled carries the same contents the last
    -- full grouped pass drew (see tabSignature): there is nothing to capture or lay out, only a lock flag
    -- to refresh on the cells on screen. The same walk names the tabs whose contents really moved, so a
    -- capture and a paint pass that heard about several tabs cover only those.
    local canDiff = (not moving) and st and self:CatMode() and not self.snap
                    and not st.needLayout and not st.filling
    local catSig = canDiff and st.catTabSig
    local changed, anyDirty
    if canDiff then changed, anyDirty = self:DirtyChanged(st) end
    local same = catSig and self.bankerOpen and anyDirty and changed == nil
    if self.bankerOpen and not self.snap and st then
      -- The capture is held off while a run is moving, and it is the one run-sized thing in this body. A
      -- slot-changed event names no bag, so the capture it asks for is the whole bank: every tab rescanned
      -- and an item level read for every piece of gear in them -- several times a second, for a snapshot
      -- nothing on screen reads (the live cells read the containers themselves, and a deposit's own target
      -- slots are read by the pump). That is what made a transfer's passes cost many times their layout,
      -- with every arrived piece asking for it again. Neither is it needed for a repeat event whose tabs
      -- still hold what the last pass drew, and a batch that named several tabs captures only the ones
      -- whose signature actually moved. The run's final pass captures everything once, after the pieces
      -- have landed: settleViews drops the quiet flag and then asks for this refresh. SetTabs stays -- a
      -- handful of reads for the tab strip, which is on screen.
      if not moving and not same then
        local only = nil
        if not st.needLayout then
          if catSig then only = changed or {}
          elseif next(st.dirty) then only = st.dirty end
        end
        ns.Vault:Capture(st.mode, only)
      end
      ns.Vault:SetTabs(st.mode, self:LiveTabMeta(st.mode))
    end
    if not (st and self.frame and self.frame:IsShown()) then return end
    if same then
      self:RelockDirty(st)
      return
    end
    -- A tab the batch named but whose contents still match the pass gets its lock flags refreshed here and
    -- is left out of the capture and the paint below: only the tabs that really moved are laid out again.
    if catSig and changed then
      local unchanged
      for bag in pairs(st.dirty) do
        if not changed[bag] then
          if not unchanged then unchanged = {} end
          unchanged[bag] = true
        end
      end
      if unchanged then
        st.dirty = unchanged
        self:RelockDirty(st)
        st.dirty = changed
      end
    end
    if st.needLayout or st.filling then
      self:Layout()
    else
      self:UpdateDirty()
    end
  end)
end

function View:QueueRefresh(bagID, afterDrop)
  -- The bank's containers just changed, so a deposit whose slot now holds its piece has landed: release the
  -- claim here instead of waiting for the next click to notice, so a slot filled and later emptied between
  -- two clicks is already free again.
  if ns.ReleaseBankClaims then ns.ReleaseBankClaims() end
  local moving = ns.Categories and ns.Categories.MoveQuiet and ns.Categories:MoveQuiet()
  if afterDrop and not moving then
    -- A drop is only the first sign of a bank move: the slot update usually arrives a moment later, from
    -- the server, and asking for the whole bank layout right away raced that event and laid the window
    -- out twice whenever the timer fired first. Give the bank's own event a moment to ask for its pass;
    -- only a move that lands with no event at all (between two bank tabs) falls back to this one.
    -- Nothing is forgotten here either: the bank's own event drops the tab it names, and the fallback
    -- drops the tabs of the mode on screen. Wiping every bank tab at the drop made the pass that followed
    -- re-read the whole bank from the client for an event that had not landed yet.
    if self.refreshPending then return end
    local gen = self.refreshGen or 0
    local seq = (self.dropSeq or 0) + 1
    self.dropSeq = seq
    C_Timer.After(0.3, function()
      if self.dropSeq ~= seq or (self.refreshGen or 0) ~= gen then return end
      if not (self.frame and self.frame:IsShown() and self.cur) then return end
      self:QueueDirtyTabs()
    end)
    return
  end
  if ns.ContainerInfoForget then
    if bagID then ns.ContainerInfoForget(bagID)
    elseif ns.ContainerInfoForgetBank then ns.ContainerInfoForgetBank() end
  end
  if not (self.frame and self.frame:IsShown() and self.cur) then return end
  if bagID then
    local owner = OWNER[bagID]
    if owner and owner ~= self.cur.mode then return end
    self.cur.dirty[bagID] = true
    self.tabSeq = (self.tabSeq or 0) + 1
  else
    self.cur.needLayout = true
  end
  armRefresh(self, bagID ~= nil)
end

-- A bank change that named no tab (a manual drop whose own event is late or never came): forget and mark
-- the tabs of the mode on screen rather than forcing a whole-bank layout. The timer's signature check then
-- keeps a tab that still holds what was drawn on the same-content path (lock flags only), captures only
-- the tabs that really moved, and hands the paint pass only those. The grid's own dirty path reads the
-- same set, so this works in both views.
function View:QueueDirtyTabs()
  if ns.ReleaseBankClaims then ns.ReleaseBankClaims() end
  if not (self.frame and self.frame:IsShown() and self.cur) then return end
  local st = self.cur
  local tabs = (not self.snap) and self.CatBags and self:CatBags(st.mode)
  if tabs and #tabs > 0 then
    for _, tab in ipairs(tabs) do
      if ns.ContainerInfoForget then ns.ContainerInfoForget(tab) end
      st.dirty[tab] = true
    end
    self.tabSeq = (self.tabSeq or 0) + 1
    armRefresh(self, true)
  else
    -- A snapshot has no live containers to forget, and a state with no tab list has nothing to mark: the
    -- old whole-window pass is the safe answer for both.
    if ns.ContainerInfoForgetBank then ns.ContainerInfoForgetBank() end
    st.needLayout = true
    armRefresh(self, false)
  end
end
function View:Refresh()
  if self.frame and self.frame:IsShown() then self:Layout() end
end

function View:RefreshNewItems()
  local st = self.cur
  if self.snap or not (st and self.frame and self.frame:IsShown()) then return end
  local live = st.live or {}
  for i = 1, #live do
    local b = live[i]
    if b and not b.wpeBare then ns.SyncNewItem(b) end
  end
end

function View:RefreshQuests()
  local st = self.cur
  if self.snap or not (st and self.frame and self.frame:IsShown()) then return end
  local live = st.live or {}
  for i = 1, #live do
    local b = live[i]
    -- A bare cell is never marked: an empty slot carries no quest item, so the read that asks is not worth
    -- making on every one of them.
    if b and not b.wpeBare and ns.SyncQuestMark(b) then
      b.link = nil
      ns.UpdateItemButton(b)
      ns.ApplySearchToButton(b, self.filters)
    end
  end
end

function View:Cooldowns()
  if self.snap then return end
  local st = self.cur
  if not (st and self.frame and self.frame:IsShown()) then return end
  local live = st.live or {}
  for i = 1, #live do
    local b = live[i]
    if b and b.link and b.holder:IsVisible() then ns.UpdateCooldown(b) end
  end
end

function View:Repaint()
  for _, st in pairs(self.state) do
    for _, b in ipairs(st.pool) do b.link = nil end
    for _, b in ipairs(st.vpool or {}) do b.link = nil end
    st.paintKey = nil
  end
  self:Refresh()
end

function View:Restyle()
  Bags.styleGen = (Bags.styleGen or 0) + 1
  if self.frame and self.frame:IsShown() then
    self:UpdateTabs()
    self:Repaint()
  end
end

function View:Place()
  if (WarpeeDB and WarpeeDB.bankPos) or not self.placed then
    ns.PlaceWindow(self.frame, "bankPos", { p = "CENTER", rp = "CENTER", x = 220, y = 40 })
  end
  self.placed = true
end

function View:OnBankOpened()
  if ns.ContainerInfoForgetBank then ns.ContainerInfoForgetBank() end
  self:Build()
  self:BuildBuyButtons()
  ns.Vault:SetView("bank", nil)
  if self.snap then self.snap = nil; self:HideSlots() end
  local bm = self:BlizzMode()
  if bm then self.mode = bm end
  if self.mode == "warband" and not ns.WarbandActive() then self.mode = "bank" end
  if self.mode == "bank" and self:AccountOnly() then self.mode = "warband" end
  self:UpdateTabs()
  self:Place()
  self.frame:Show()
  Theme:Raise(self.frame)
  self:Activate(self.mode)
  if not self:AccountOnly() then ns.Vault:Capture("bank") end
  if ns.WarbandActive() then ns.Vault:Capture("warband") end
  if not self:AccountOnly() then ns.Vault:SetTabs("bank", self:LiveTabMeta("bank")) end
  if ns.WarbandActive() then ns.Vault:SetTabs("warband", self:LiveTabMeta("warband")) end
  ns.RefreshBagDim()
  self:ArmTransfer()
end

function View:OpenSnapshot(mode)
  mode = mode or "bank"
  if not self:ModeAvailable(mode) then
    mode = self:ModeAvailable("warband") and "warband" or "bank"
  end
  self:Build()
  if not self.snap then
    self.snap = true
    self:HideSlots()
    if self.slotsWin then self.slotsWin:Hide() end
  end
  self.mode = mode
  self:UpdateTabs()
  self:Place()
  self.frame:Show()
  Theme:Raise(self.frame)
  self:Activate(mode)
end

function View:OnBankClosed()
  if ns.ContainerInfoForgetBank then ns.ContainerInfoForgetBank() end
  self:HideTabSettings()
  -- A snapshot is local and browsable without a banker, so losing the banker while
  -- looking at someone else's bank keeps the window and only drops the live parts.
  self.depositType = nil
  self.acctBanker = nil
  self:ArmTransfer()
  if self.snap then
    self:UpdateFooter()
    ns.RefreshBagDim("bankClosed")
    return
  end
  if self.frame then self.frame:Hide() end
  ns.RefreshBagDim("bankClosed")
end

-- Reparenting is the whole trick, and it has to stay the whole trick. A SetScript on
-- BankFrame taints the frame, and the taint reaches the secure bank work: the tab
-- purchase button stops answering, and the game reads BankFrame on every right click of
-- a bag slot, so item use goes with it. Its OnShow is also what gives BankFrame.BankPanel
-- a bank type through SelectDefaultTab, and the game passes that type into the deposit,
-- so silencing OnShow sent everything to the character bank. Never call BankFrame:Hide()
-- either: that fires BANKFRAME_CLOSED and ends the banker session.
-- The holder stays hidden, and must never become a shown frame parked off screen: shown means
-- every slot button in the bank panel is live and catches clicks wherever the panel ends up,
-- and the game puts its own panels back on screen by itself anyway. The tab strip is the one
-- piece that has to stay reachable by the mouse, and the tab code lifts it out of here.
function View:HideBlizzard()
  if self.blizzHidden then return end
  local hidden = self.hiddenHolder
  if not hidden then hidden = CreateFrame("Frame"); hidden:Hide(); self.hiddenHolder = hidden end
  if BankFrame then BankFrame:SetParent(hidden) end
  for n = 7, 13 do
    local cf = _G["ContainerFrame" .. n]
    if cf then cf:SetParent(hidden) end
  end
  self.blizzHidden = true
end
