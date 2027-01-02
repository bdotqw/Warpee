local addonName, ns = ...
local Theme = ns.Theme

local Rec = {}
ns.Recent = Rec
Rec.slots, Rec.ghosts = {}, {}
-- How many times the list has been cleared. Recent is not a bag: Clear empties it with no bag event, so a
-- window that proves its picture by the bag stamp alone would keep the row as it stood. The pocket reads
-- this figure in its layout signature, which is what turns a cleared row into a change of picture (see
-- Windows/Pocket.lua, LayoutSig).
Rec.listGen = 0
-- How many times the pocket's row has been packed, its places closed up after a piece left (see Rec:Pack).
-- The pocket proves its picture by its layout signature and not by the cells, so a row that moved has to move
-- that figure as well -- otherwise its warm open keeps drawing the holes the pack just closed.
Rec.orderGen = 0

local MAX_SLOTS = 24
local SETTLE = 5
-- The seam under the row, and the air either side of it. Exported because the bags draw the line: the
-- row cannot know whether Favorites is up under it, and a seam with nothing under it is a rule over a
-- blank strip. Three points a side is the air the band dividers keep.

local cells, seq, known, got, base = {}, {}, {}, {}, {}
local bagView, pocketView = { cells = {} }, { cells = {} }
local missed, guidMiss = {}, {}
local locBag, locSlot = {}, {}
local poor = {}
-- What each bag held of an id on the last pass that read it, so a pass that reads one bag can replace that
-- bag's share of the total instead of writing the share itself as the total. Rebuilt whole on every sweep.
local bagKnown = {}
-- Ids one slot answered with a container id but no item data: the pass cannot count them, so it must not
-- decide their totals either (see tally and detect).
local unread = {}
-- Items a scan saw in a slot but could not read yet: GetContainerItemInfo answers nil for an item whose
-- data has not reached the client (a gem just taken from the mail is the common case). The id is kept here
-- and its load requested, so the ITEM_DATA_LOAD_RESULT handler can run one more detect the moment it caches
-- -- the pass the arrival would otherwise never get, since taking the last item out of the mail is usually
-- the final bag event for a while.
local pending = {}
local counter = 0
local primed = nil
local guidNow, guidHad, everWorn, guidItem = {}, {}, {}, {}
local wornN = 0
local ILOC

-- The id the cursor is carrying, and when it last put one down. A split is C_Container.SplitContainerItem:
-- it lifts part of a stack onto the cursor and the piece only lands when a click drops it, so the cursor is
-- always the go-between. The plain "freeze while GetCursorInfo is set" guard is not enough: at pickup the
-- source slot shrinks and fires BAG_UPDATE a frame before the cursor reads as holding the item, so a pass
-- can slip in, read the shrunk total, and write it as the new baseline; then the piece landing reads as an
-- arrival of that difference and lists the player's own split.
--
-- A piece sent to another bag widens that window: the bag it left has already shrunk in one container update
-- and the bag it is landing in answers for it only in the next, so a pass between the two reads the whole id
-- short. Swallowing the increase alone could not cover that, because the short read had already been written
-- as the baseline and the landing pass then read as an increase against it; and a piece carried across to
-- another bag is held long enough, or its pickup event early enough, that the carry could go unseen. So the
-- id the cursor is on is now left entirely uncommitted until it has landed: no baseline, no number, no
-- going, no arrival. Nothing about a move is the inventory changing shape.
local carriedId, carriedAt = nil, 0
local CARRY_HOLD = 1.5
-- Which id the cursor holds, asked fresh, and noted so a pass that runs while it is held has it on record:
-- the pickup's own CURSOR_CHANGED can arrive before the cursor reports the item, and the bag event that
-- follows is the first look that can still see what was lifted.
local function cursorCarry()
  local t, id = GetCursorInfo()
  if t == "item" and id then carriedId = id; return id end
  return nil
end
-- A cursor change: the item it is taking, or the moment it let go. The release is stamped on every change
-- out, not only for a carry this code saw begin, so a pickup that went unseen cannot leave the whole move
-- unstamped and its landing free to announce itself as loot.
local function noteCursor()
  if not cursorCarry() then carriedAt = GetTime() end
end
local function fromCursor(id)
  if not id or carriedId ~= id then return false end
  local t, cur = GetCursorInfo()
  return (t == "item" and cur == id) or (GetTime() - carriedAt) < CARRY_HOLD
end
-- Shared with the bags' new-on-top: the same "did this come off the cursor" test, one tracker, so a
-- hand-placed item or a split is told apart from an arrival in both places off one CURSOR_CHANGED feed.
ns.CursorHeldItem = fromCursor

local function itemGuid(bag, slot)
  local G = C_Item and C_Item.GetItemGUID
  if not (G and ItemLocation) then return nil end
  if not ILOC then
    if not ItemLocation.CreateEmpty then return nil end
    ILOC = ItemLocation:CreateEmpty()
    if not (ILOC and ILOC.SetBagAndSlot and ILOC.SetEquipmentSlot) then ILOC = nil; return nil end
  end
  if bag then ILOC:SetBagAndSlot(bag, slot) else ILOC:SetEquipmentSlot(slot) end
  if not C_Item.DoesItemExist(ILOC) then return nil end
  local ok, g = pcall(G, ILOC)
  return (ok and g) or nil
end

-- The row is drawn in two windows out of the one list, and each window has its own switch.
-- The key is written at login; a read that happens before that falls back to the old single
-- switch, which meant the same thing for both windows. Hiding a row and collecting an item are
-- separate on purpose: hiding the row in one window must not stop the list the other window is
-- still showing.
local function flag(key)
  local db = WarpeeDB
  if not db then return true end
  if db[key] == nil then return db.recentShow ~= false end
  return db[key] ~= false
end

function Rec:BagsOn() return flag("recentBags") end
function Rec:PocketOn() return flag("recentPocket") end

-- Clear on close: the player asked the list to be gone with the bags rather than kept for the session.
-- Read where the window goes, never stored in a second place, so the switch means what the save says.
function Rec:ClearOnClose() return (WarpeeDB and WarpeeDB.recentClearClose) and true or false end

-- A visit window opened (Core calls this on mail, auction, merchant, bank, professions). The next time the
-- bags go away it is the visit going with them, not the player asking for the row to be emptied: one Escape
-- on a mailbox or an auction hides both frames in the same press, so the close cannot be read on its own.
-- The mark is taken by the close it belongs to and no other, which is what keeps a hand open beside a
-- visit, or bags the game itself opened with the window, on the same footing.
function Rec:VisitOpen() self.visitOpen = true end

-- What the collection itself watches. With both switches off the list keeps its cells but takes
-- nothing new.
function Rec:Live() return self:BagsOn() or self:PocketOn() end

local FREEZE
local function frozen()
  local M = C_PlayerInteractionManager
  if not (M and M.IsInteractingWithNpcOfType and Enum and Enum.PlayerInteractionType) then
    return false
  end
  if not FREEZE then
    local IT = Enum.PlayerInteractionType
    FREEZE = {}
    for _, k in ipairs({ "Banker", "CharacterBanker", "AccountBanker", "GuildBanker",
                         "VoidStorageBanker" }) do
      if IT[k] then FREEZE[#FREEZE + 1] = IT[k] end
    end
  end
  for _, t in ipairs(FREEZE) do
    if M.IsInteractingWithNpcOfType(t) then return true end
  end
  return false
end

local function mailing()
  local M = C_PlayerInteractionManager
  local IT = Enum and Enum.PlayerInteractionType
  if not (M and M.IsInteractingWithNpcOfType and IT and IT.MailInfo) then return false end
  return M.IsInteractingWithNpcOfType(IT.MailInfo) and true or false
end

local function equipped(id)
  -- 12.1.5 removed the shim behind the bare IsEquippedItem, so the namespace is the only reader.
  local f = C_Item.IsEquippedItem
  return (f and f(id)) and true or false
end

local function bagCapacity()
  local c = math.floor(tonumber(ns.Bags and ns.Bags.cols) or 14)
  return math.max(1, math.min(c, MAX_SLOTS))
end
local function capacity()
  local pocket = ns.Pocket
  local n = pocket and pocket.RecentCount and pocket:RecentCount() or 0
  return math.max(bagCapacity(), math.min(n, MAX_SLOTS))
end
local function scanBag(bag, counts, mine)
  mine = mine or counts
  for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
    local info = C_Container.GetContainerItemInfo(bag, slot)
    local id = info and info.itemID
    -- A slot can hold an item the client has not read yet: GetContainerItemInfo answers nil for an item
    -- whose data has not arrived -- a gem just taken from the mail is the usual case. The slot would be
    -- skipped and the arrival lost, and the bag event that took it out of the mail is often the last one
    -- for a while, so the pass that would have caught it never comes. GetContainerItemID still gives the
    -- id (it needs no full data), so the load is asked for and the id noted; ITEM_DATA_LOAD_RESULT re-runs
    -- the pass once it caches, and that pass reads the slot in full and counts it the normal way.
    if not id then
      local pid = C_Container.GetContainerItemID and C_Container.GetContainerItemID(bag, slot)
      if pid then
        pending[pid] = true
        unread[pid] = true
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(pid) end
      end
    end
    if id then
      pending[id] = nil
      local g = ns.GearItem(id) and itemGuid(bag, slot) or nil
      if g then
        guidNow[g] = true
        -- The id the guid stands for this pass, so an arrival can be matched against the ids that just left
        -- an equipment slot even when the slot itself gives no guid to remember (see bodyDiff).
        guidItem[g] = id
        locBag[g], locSlot[g] = bag, slot
        if info.quality == 0 then poor[g] = true end
      else
        local held = info.stackCount or 1
        counts[id] = (counts[id] or 0) + held
        if mine ~= counts then mine[id] = (mine[id] or 0) + held end
        if info.quality == 0 then poor[id] = true end
        -- The slot a cell binds is re-pointed on every pass that sees the id, not only on its first:
        -- the stack it was seated on is often the one the player just used, and a cell left bound to an
        -- empty slot until the whole pass drew a blank there for a frame.
        locBag[id], locSlot[id] = bag, slot
      end
    end
  end
end

-- `only` is the container one BAG_UPDATE named. A bag event that names its bag is answered by reading that
-- bag: the row only has to know what moved there, and sweeping every bag on every event was 4700 client
-- reads in one watch with nothing on screen. The two arrival events name no bag at all, so they keep the
-- sweep -- that is the path the row appears on, and it is not the one this cuts.
local function tally(only)
  local counts = {}
  -- A whole pass also reads every bag's own part; the parts are handed back rather than written here, so a
  -- pass that decides nothing (an item on the cursor, the client between worlds) leaves the last consistent
  -- set in place instead of pairing fresh parts with totals from before the pass that did not run.
  local parts
  -- Where a cell stands survives a one-bag pass: the bag that was not read still holds what it held, and a
  -- cell whose position were wiped would be painted nowhere and pruned nowhere. A whole sweep rebuilds the
  -- map, and a cell that leaves takes its entry with it (hole, remove, Wipe).
  if not only then wipe(locBag); wipe(locSlot); parts = {} end
  wipe(poor)
  wipe(guidNow); wipe(guidItem); wipe(unread)
  for _, bag in ipairs(ns.playerBags) do
    if not only or bag == only then
      local mine = parts and {} or counts
      if parts then parts[bag] = mine end
      scanBag(bag, counts, mine)
    end
  end
  if ns.reagentBag and (not only or ns.reagentBag == only) then
    local mine = parts and {} or counts
    if parts then parts[ns.reagentBag] = mine end
    scanBag(ns.reagentBag, counts, mine)
  end
  return counts, parts
end

local function used()
  for i = 1, MAX_SLOTS do
    if cells[i] then return true end
  end
  return false
end

-- Whether the row can still draw this id, which is not the same as whether the list still keeps a cell. A
-- cell outlives its piece: the sweep that rebuilds the seats is what drops it, and until then the paint
-- already skips it, because a cell with no seat is not drawn anywhere (see Apply). Both windows follow the
-- places, not the bookkeeping -- otherwise a row whose pieces were used up, sold or thrown away stands tall
-- over nothing until the hold that covers a piece still landing runs out, which is the second or so the bags
-- used to keep an empty band for while the pocket's had already folded.
--
-- The piece in hand is the exception, and both halves of it matter: while the cursor carries an item the bags
-- read short, and a piece just put down can be in a bag the client has not announced yet -- the landing pass
-- re-seats it. Folding between the two would dip the band for a frame under the player's hand.
local LANDING = 0.2
local function byHand()
  if GetCursorInfo and GetCursorInfo() then return true end
  return (GetTime and carriedAt and (GetTime() - carriedAt) < LANDING) and true or false
end
-- A slot the client has not read yet answers no seat, and its item is on its way in rather than gone: it is
-- kept by unread until the data lands (see scanBag).
local function seated(key)
  return (key and (locBag[key] or unread[key])) and true or false
end

-- Whether a piece the player moved may still be on its way: the cursor carries one, or one was let go less
-- than the carry hold ago. The bands follow the places from the first frame (see Draws), but the row's own
-- order is not moved until this window has passed: a place that closed under a piece still landing would
-- shuffle the row twice for one move.
local function moving()
  if GetCursorInfo and GetCursorInfo() then return true end
  return (GetTime and carriedAt and (GetTime() - carriedAt) < CARRY_HOLD) and true or false
end

function Rec:Draws(id)
  if not id then return false end
  return byHand() or seated(id)
end

local function visible()
  if not used() then return false end
  if byHand() then return true end
  for i = 1, MAX_SLOTS do
    if seated(cells[i]) then return true end
  end
  return false
end

-- The band's space is decided when the window opens, and an emptied list gives it back while the window
-- stands. A window opened with nothing to show does not spend a row on it; a window whose list is used
-- up, sold off or dropped away loses the row there and then; and in both cases an arrival brings it back
-- on its own. Clear is the same thing asked by hand: label and all go at once, because a row that says
-- nothing is not a place, and the window settles around its going.
function Rec:Armed()
  if self.armed == nil then self.armed = visible() and true or false end
  -- An armed band whose list has emptied goes with it. Every item used, sold, mailed or dropped out of
  -- the row leaves the caption standing over nothing, and a caption over nothing says a list is there
  -- when it is not -- the same reason Clear takes the band away. The row comes back by itself the moment
  -- something new lands, exactly as it does when the window opens on an empty list.
  -- No guard beyond the empty row itself. An earlier version also held the band up while any item was
  -- "poor", meaning a quality of zero -- which is every grey piece of junk a bag ever carries, not an
  -- unread item -- so one piece of trash anywhere kept a used-up row standing for the whole session.
  -- The passes that could read an empty bag wrongly already decide nothing (see detect), so what the row
  -- can still draw is the only thing left to ask (see visible).
  if self.armed and not visible() then self.armed = false end
  if not self.armed and visible() then self.armed = true end
  return self.armed
end

-- Seat a newly listed id. base is what the id held before this pass's increase, so the number the cell
-- wears is "how much it has grown since it appeared", read straight off the live total every pass. Nothing
-- is accumulated and nothing is clamped down, which is the whole point: an accumulated counter was clipped
-- by any pass that read short and could only be restored by an increase it did not swallow, so one bad
-- read left the row a piece behind the bags for the rest of the session.
local function mark(id, delta, total)
  base[id] = (total or 0) - (delta or 0)
  got[id] = delta
end

local function hole(i, key)
  cells[i] = nil
  seq[key], got[key], base[key] = nil, nil, nil
  missed[key] = nil
  locBag[key], locSlot[key] = nil, nil
end

local function add(key, n, delta, total)
  if seq[key] then return end
  counter = counter + 1
  local target, age
  for i = 1, n do
    local c = cells[i]
    if not c then target = i; break end
    if not age or seq[c] < age then target, age = i, seq[c] end
  end
  if not target then return end
  local out = cells[target]
  if out then seq[out], got[out], base[out] = nil, nil, nil end
  cells[target], seq[key] = key, counter
  if delta then mark(key, delta, total) end
end

-- Resize the shared history only when capacity shrinks; a removal never compacts either view.
local function compact(n)
  local ids, over = {}, false
  for i = 1, MAX_SLOTS do
    if cells[i] then
      ids[#ids + 1] = cells[i]
      if i > n then over = true end
    end
  end
  if not over then return end
  table.sort(ids, function(a, b) return seq[a] < seq[b] end)
  wipe(cells)
  local cut = math.max(0, #ids - n)
  for i, key in ipairs(ids) do
    if i <= cut then seq[key], got[key], base[key] = nil, nil, nil
    else cells[i - cut] = key end
  end
end

local function remove(id)
  for i = 1, MAX_SLOTS do
    if cells[i] == id then hole(i, id) end
  end
  seq[id], got[id], base[id] = nil, nil, nil
  locBag[id], locSlot[id] = nil, nil
end

-- Slot order belongs to the window, not to arrival age: refilling one hole must not move its neighbours.
local function viewFeed(view, n, refill)
  local out, ids, selected = view.cells, {}, {}
  n = math.max(1, math.min(MAX_SLOTS, math.floor(tonumber(n) or 1)))
  compact(capacity())
  for i = 1, MAX_SLOTS do
    local key = cells[i]
    if key and seq[key] then ids[#ids + 1] = key end
  end
  table.sort(ids, function(a, b) return seq[a] < seq[b] end)
  local first = math.max(1, #ids - n + 1)
  for i = first, #ids do selected[ids[i]] = true end
  local taken = {}
  for i = 1, MAX_SLOTS do
    local key = out[i]
    if i > n or (key and not selected[key]) then out[i] = nil
    elseif key then taken[key] = true end
  end
  local nextSlot = 1
  for i = first, #ids do
    local key = ids[i]
    if not taken[key] and (refill or view.seen == nil or seq[key] > view.seen or n ~= view.size) then
      while nextSlot <= n and out[nextSlot] do nextSlot = nextSlot + 1 end
      if nextSlot > n then break end
      out[nextSlot], taken[key] = key, true
    end
  end
  view.seen, view.size = counter, n
  return out
end

-- Pack the places a view draws to its front, and answer whether anything moved. A place whose piece the row
-- cannot draw is not a place: the cells after it take the row up, so a row of three pieces with the first one
-- used reads two cells wide, and not two cells and a hole where the first stood. Closing places belongs to a
-- window's own copy -- the list keeps where each piece sat, and a piece still in the bags comes back to its
-- seat -- so this never touches the history.
local function packView(out, n)
  local moved, kept = false, {}
  for i = 1, n do
    local key = out[i]
    if key then
      kept[#kept + 1] = key
      if #kept ~= i then moved = true end
    end
  end
  for i = 1, n do out[i] = kept[i] end
  return moved
end

-- How long a piece that left the bags is still covered by the carry hold, so the pass that can decide its
-- place is asked for when the hold runs out (see prune and detect). The band is not covered by that hold, only
-- the cell is: the look that folds the row is asked for when the landing window ends (see foldWait below).
local carryWait, carryGen, foldWait, foldGen

local function prune(counts)
  -- Nothing is counted or dropped while the cursor carries an item. A picked-up item is in
  -- no bag at all until it lands, so every key reads as gone for the pass.
  if GetCursorInfo() then return false end
  -- Only a whole sweep prunes. A pass that read one bag cannot tell a cell whose item left that bag from one
  -- whose item still lies in another bag: the count it has is that bag's share, not the total, and dropping
  -- a cell on it took the row away while the piece was still carried. The sweep the delayed bag event brings
  -- answers it a moment later.
  for i = 1, MAX_SLOTS do
    local key = cells[i]
    local here = key and (type(key) == "string" and guidNow[key] or counts[key] or unread[key])
    -- A cell goes the moment its item is not in the bags: using, selling, mailing and destroying all
    -- read the same here, and the pass that saw it gone is the pass that saw it leave -- holding the
    -- cell for two more passes left a used-up row standing with nothing left in it, which is the shape
    -- of a row that does not disappear. The guards above are what keeps this honest: a pass with no
    -- container answer at all and a pass with something on the cursor decide nothing.
    -- A cell whose piece the cursor has not finished putting down is not gone: the bags read short until it
    -- lands, and holing it here loses the cell for good, since the landing pass books nothing for an id in
    -- flight and so has nothing to seat it again with.
    local held = type(key) == "string" and guidItem[key] or key
    if key and (not here or poor[key]) then
      if fromCursor(held) then
        -- Off the cursor and gone from every bag, yet the hold that covers a piece still landing in another
        -- bag has not run out. The place is kept, and the pass that can decide is asked for when the hold
        -- ends. Without that pass a piece dragged out of the bags and dropped on the ground kept its place for
        -- the rest of the session: the drop's own events brought one pass (and this guard refused it), and
        -- nothing came after to ask again. Its cell was then painted nowhere -- the piece is in no bag -- so
        -- the row showed a hole no settle could close, and only a sort, whose events bring that late pass,
        -- cleared it.
        local wait = (carriedAt + CARRY_HOLD) - GetTime()
        if wait > 0 and (not carryWait or wait < carryWait) then carryWait = wait end
        -- The cell waits for the hold, the band does not: once the piece is out of every bag and off the
        -- cursor, the row can already tell it is not drawn (see visible), and the sweep that drops the cell
        -- is the second or so an empty band used to stand for. The window is asked to look when the landing
        -- window ends -- one repaint, no pass.
        local fold = (carriedAt + LANDING) - GetTime()
        if fold > 0 and (not foldWait or fold < foldWait) then foldWait = fold end
      else
        hole(i, key)
      end
    end
  end
  -- Nothing left to ask for: a cell that missed is gone on this pass, so there is no counter to push
  -- over and no extra look to schedule.
  return carryWait
end

local shed, shedAt, body = {}, {}, {}
local SHED = 3

-- The character's own equipment is slots 1-19. Profession equipment sits past them: a tool and two
-- accessory slots for each of the two professions (20-25), then cooking and fishing (26-30). The paperdoll
-- never shows them, but the game swaps them like any other equipped piece -- the old one lands in the bag
-- slot the new one came from -- and GetInventoryItemID reads them like any other slot. Without them an old
-- tool coming back from the profession window read as recent loot: its id was never in shed and its guid
-- never in everWorn, since only the paperdoll was watched.
local BODY_LAST = 30

-- Returns whether any body slot answered at all, which is what tells a real empty inventory
-- apart from the client not being ready to answer.
local function bodyDiff()
  local f = GetInventoryItemID
  if not f then return true end
  local cut = GetTime() - SHED
  for id, t in pairs(shedAt) do
    if t < cut then shed[id], shedAt[id] = nil, nil end
  end
  local seen = false
  for s = 1, BODY_LAST do
    local now = f("player", s)
    -- The ready check stays on the paperdoll's own slots: a profession slot answering on its own must not
    -- talk the pass out of treating an empty read as the client between worlds.
    if now and s <= 19 then seen = true end
    local was = body[s]
    body[s] = now
    if was and was ~= now then
      shed[was] = (shed[was] or 0) + 1
      shedAt[was] = GetTime()
    end
    local g = itemGuid(nil, s)
    if g and not everWorn[g] then
      -- One entry per item ever seen equipped, and it has to last the whole session: an
      -- equipped item is not in the bags, so its guid leaves guidNow and this table is the
      -- only thing that stops it being offered as recent loot when it is swapped back. The
      -- cap is set high enough that a session of set swaps never reaches it.
      if wornN >= 4096 then wipe(everWorn); wornN = 0 end
      everWorn[g] = true
      wornN = wornN + 1
    end
  end
  return seen
end

local function pardon(id, delta)
  local n = shed[id]
  if not n then return delta end
  if GetTime() - (shedAt[id] or 0) > SHED then
    shed[id], shedAt[id] = nil, nil
    return delta
  end
  local eat = math.min(n, delta)
  if n > eat then shed[id] = n - eat else shed[id], shedAt[id] = nil, nil end
  return delta - eat
end

-- The guid path's version of pardon: a gear piece is keyed by guid, so the count delta it would pardon
-- never exists. The id the piece just held in the slot is the same evidence, and one piece coming back is
-- one arrival -- no counter to spend, only the age of the mark.
local function fromShed(id)
  if not id or not shed[id] then return false end
  if GetTime() - (shedAt[id] or 0) > SHED then
    shed[id], shedAt[id] = nil, nil
    return false
  end
  return true
end

-- Declared here because detect needs it: see the note on the miss counter in prune.
local soon

local function detect(only)
  -- The cursor is read before the bags for the same reason: a pickup that came in ahead of the read leaves the
  -- id unrecorded, and this pass is the first one that can still catch it before the piece is placed.
  cursorCarry()
  local counts, parts = tally(only)
  local seen = bodyDiff()
  -- Nothing is decided while the cursor carries an item, the same guard prune keeps. A split lifts part of
  -- a stack onto the cursor, so this pass would read the source slot as shrunk, write the smaller number as
  -- the new baseline, and then read the piece landing back down as an arrival, listing your own split as
  -- recent loot. Freezing the whole pass keeps known/got untouched until the piece lands, so the count on
  -- release matches the baseline and nothing is added. bodyDiff above still runs so equipment tracking
  -- stays live; guidHad/known persist across the skipped passes.
  if GetCursorInfo() then return end
  -- A pass that reads no item and no equipment at once is the client between worlds, not an
  -- emptied inventory: around a loading screen the container calls and the equipment calls
  -- go away together, and the pass is over before either answers again. Judged on its own it
  -- would drop everything the row knows, and the lot walks back in as arrivals the moment the
  -- read returns, which is the whole inventory arriving as new. Such a pass decides nothing,
  -- and it is not worth asking for another look on either. Only a whole pass can tell an empty
  -- inventory from a client that is not there: a single bag read empty is a bag that was emptied,
  -- and its cells have to go.
  if not only and not (next(counts) or next(guidNow) or seen) then return end
  -- This pass commits: its parts and the totals below are read off the same inventory.
  if parts then bagKnown = parts end
  local hold = not primed or frozen() or not Rec:Live()
     or (GetTime() - primed) < SETTLE
  if not primed and (C_Container.GetContainerNumSlots(0) or 0) > 0 then
    primed = GetTime()
  end
  local n = capacity()
  for g in pairs(guidNow) do
    if not (guidHad[g] or everWorn[g] or hold or poor[g] or fromShed(guidItem[g])) then add(g, n, nil) end
  end
  -- The number a cell wears is the total over every bag, so a one-bag pass must not write its own share as
  -- that total. The share this bag held last pass is subtracted and the share it holds now is added back, so
  -- the total moves by exactly what moved in that bag. Without the subtraction one bag of a stack read as the
  -- whole id (fourteen pieces across bags fell to "2"), a cell read short was dropped while the rest still lay
  -- elsewhere, and a cell seated again after that took its baseline from the short read, so its number began
  -- part way into the bag. Only a bag whose part is already on record can be accounted this way; before the
  -- first sweep there is nothing to subtract, and a whole pass is left to seat it.
  local totals = counts
  if only then
    local prev = bagKnown[only]
    if prev then
      totals = {}
      -- The bag's own record is rewritten in place: this pass is the only reader, and a copy per pass would
      -- put a whole bag of ids on the collector for every item used.
      local mine = prev
      for id in pairs(prev) do
        if not unread[id] then totals[id] = math.max(0, (known[id] or 0) - prev[id]) end
      end
      for id, c in pairs(counts) do
        if not unread[id] then
          totals[id] = math.max(0, (known[id] or 0) - (prev[id] or 0) + c)
          mine[id] = c
        end
      end
      -- An id that left the bag left it only if every slot of the bag answered: a slot whose item data has
      -- not landed keeps its old share and its total as it was, and the load it asked for runs the pass that
      -- can read it.
      for id in pairs(prev) do
        if not counts[id] and not unread[id] then mine[id] = nil end
      end
      bagKnown[only] = mine
    else
      totals = nil
    end
  end
  if totals then
    for id, c in pairs(totals) do
      -- A slot whose data has not reached the client counts for nothing; the whole pass its load brings is
      -- the one that can read it, so this pass leaves the id's total and baseline exactly as they were.
      if not unread[id] then
        -- The id the cursor has not finished putting down. Nothing about it is committed on this pass: the
        -- piece is between bags, so its total reads short, and writing that read as the baseline is what
        -- turned the landing into an arrival of the player's own split.
        local flight = fromCursor(id)
        -- Only a whole sweep books an arrival or moves the baseline. A pass that read one bag cannot tell a
        -- piece that has just come in from the player's own stack surgery: a stack moved or merged into that
        -- bag is still counted in the bag it came from until the client hands the emptied bag over, so the
        -- total it computes reads higher than the inventory holds. Written as the baseline and booked as an
        -- arrival, that read is a sorted or hand-moved stack landing in the row as if it had just been
        -- looted, and it is the scattered pieces of such a stack, the ones a sort has to pull together across
        -- bags, that make it happen at some sorts and not at others. The sweep the delayed bag event brings
        -- reads every bag at once, so it is the one pass that can decide, and it books the real increases then;
        -- nothing is lost by waiting, because a partial pass never painted the row either.
        if not only and not flight then
          local was = known[id] or 0
          if c > was then
            local d = pardon(id, c - was)
            -- A piece off the cursor is a split or a move, not loot, and the flight test above has already
            -- left that id uncommitted, so the player's own stack surgery never lists as recent.
            if d > 0 and not hold and not poor[id] then
              -- An id already in the row needs nothing here: the number below is derived from the base it
              -- entered with, so a second arrival is counted by the same read that reports the bags.
              if not seq[id] then add(id, n, d, c) end
            end
          end
        end
        -- The row's number, read off the live total rather than carried: what the id holds now against what it
        -- held when it appeared. A pass that reads short for a frame (a stack on the cursor, a slot the read
        -- missed) costs that frame and no more, because nothing is subtracted here and nothing is clipped.
        if base[id] and not flight then
          local live = c - base[id]
          if live > 0 then got[id] = live else remove(id) end
        end
        if not only and not flight then known[id] = c end
      end
    end
  end
  -- The mail frame is the one place where the bags change without anything arriving: a letter is filled
  -- out of them and emptied back into them, and the client pushes every one of those moves through the
  -- same bag event. Nothing is counted there and no id is forgotten, for the same reason -- a letter being
  -- written is not the inventory changing shape. But an item that has left the bags has left them, and a
  -- row left standing empty because a mailbox happens to be open is the same bug as anywhere else, so the
  -- cells are still pruned; only the accounting waits for the letter to go.
  local mail = mailing()
  if not only and not mail then
    for id in pairs(known) do
      -- Nor while the cursor is still putting the piece down: its total reads short, and three of these
      -- passes would forget a baseline that never went anywhere.
      if not counts[id] and not unread[id] and not equipped(id) and not fromCursor(id) then
        local m = (missed[id] or 0) + 1
        if m >= 3 then known[id] = nil; missed[id] = nil
        else missed[id] = m end
      else
        missed[id] = nil
      end
    end
  end
  -- A cell that just missed is not decided: it takes three passes, and the passes are only
  -- ever the bag events that happen to arrive. The event that takes an item out of the bags
  -- is usually the last one for a while, so the third pass never comes on its own, and the
  -- cell outlives the item it was showing. The count is asked for another look instead.
  if not only then
    local wait = prune(counts)
    carryWait = nil
    -- The band does not wait for that sweep. Once the landing window ends the row can tell the piece is not
    -- drawn (see visible), and asking for a look there folds both windows at the moment the piece is gone
    -- rather than when the cell is finally dropped. A later release replaces the earlier look, so a burst of
    -- drops paints once.
    if foldWait then
      foldGen = (foldGen or 0) + 1
      local fgen, left = foldGen, foldWait
      foldWait = nil
      C_Timer.After(left + 0.02, function()
        if foldGen ~= fgen then return end
        Rec:Refresh()
      end)
    end
    if wait then
      -- The one pass that decides a piece which left the bags under the carry hold: it is scheduled for the
      -- moment the hold ends, so the place it left is holed and the row closes. One at a time, and a shorter
      -- wait replaces a longer one, so a burst of drags cannot pile passes up.
      local gen = (carryGen or 0) + 1
      carryGen = gen
      C_Timer.After(wait + 0.05, function()
        if carryGen ~= gen then return end
        detect()
        Rec:Refresh()
      end)
    end
  end
  -- The three-pass decay is bookkeeping for the whole inventory, so only the full sweep runs it: in a one-bag
  -- pass every other bag's ids and guids would read as missing, and three of those passes would forget
  -- baselines that never went anywhere. BAG_UPDATE_DELAYED follows every burst with a full pass anyway.
  if not only then
    for g in pairs(guidHad) do
      if guidNow[g] then guidMiss[g] = nil
      else
        local m = (guidMiss[g] or 0) + 1
        if m >= 3 then guidHad[g] = nil; guidMiss[g] = nil
        else guidMiss[g] = m end
      end
    end
  end
  for g in pairs(guidNow) do guidHad[g] = true end
end

-- The row hands the whole cell to the game: its cells are live container buttons off the same template the grid
-- draws with, registered for the same two buttons and the same drag, so a left click or a drag lifts the item, a
-- right click uses it, and shift, ctrl and alt reach the container handler's modified-click branch. An overlay
-- would only re-implement the gestures it takes away, so there is none, and no link check either: a cell whose
-- item moved on stays for a few updates by design, and acting on the new occupant is what a right click there has
-- always done. Both windows keep their own pool, so the two field names come in from the row that owns the cell.

-- The cells are container slot buttons, so they are built here, out of combat, and a
-- redraw only moves and re-ids them after that. A button made during a fight is
-- tainted for good. There is no overlay above a cell any more: the cell answers every
-- button itself, which is the whole point of the row behaving like the grid.
function Rec:Warm()
  local bags = ns.Bags
  local frame = bags and bags.frame
  if not frame then return end
  if InCombatLockdown() then self.cold = true; return end
  for i = 1, MAX_SLOTS do
    if not self.slots[i] then
      -- The registration and the drag come from the factory: the row wants exactly what the
      -- grid wants. wpeClicks has to say so, because the vendor lock re-registers from it.
      local b = ns.CreateBagItemButton(frame)
      b.wpeClicks, b.wpeLockable, b.wpeTotal = ns.CLICKS_SLOT, nil, nil
      b.wpeNoNew, b.wpeNoReagent = true, true
      b.holder:Hide()
      self.slots[i] = b
    end
    if not self.ghosts[i] then
      local g = ns.SlotGhost(frame)
      ns.ShowMark(g, false)
      g.icon:Hide()
      ns.RecMark(g)
      g:Hide()
      self.ghosts[i] = g
    end
  end
  if not self.clear then
    local c = ns.CreateTextButton(frame, 10)
    ns.LocalText(c.Text, "Clear")
    -- The addon's action ink at full strength, like Add in the bags: azure is the pressable word's colour here,
    -- and the off state greys it when there is nothing to clear. At 0.85 alpha it was a washed grey-blue.
    c.wpeHeadingInk = true
    c:SetScript("OnClick", function(s) if s.wpeOn then Rec:Wipe() end end)
    c:Hide()
    self.clear = c
  end
  self.cold, self.warmed = nil, true
end

function Rec:Flush()
  if not self.cold or InCombatLockdown() then return end
  self:Warm()
  self:Refresh()
end

function Rec:Wipe()
  Rec.listGen = (Rec.listGen or 0) + 1
  wipe(cells); wipe(seq); wipe(got); wipe(base)
  wipe(locBag); wipe(locSlot)
  wipe(bagView.cells); wipe(pocketView.cells)
  -- Clear is the player saying the list is done, so the band goes with it: leaving the space until
  -- the next opening kept an empty caption over nothing and made Clear look like it had not worked.
  self.armed = false
  -- The row is put away too, not only forgotten. Wiped while the window is shut, the cells keep their
  -- shown state, and the window's own Show draws them again: the reopen showed the cleared row for the
  -- frame it took the deferred layout to take the band away, which reads as the list clearing on the open
  -- rather than on the close. Hidden here, there is nothing left for that Show to draw.
  self:Hide()
  self:Refresh()
  -- The pocket draws the same list from a pool of its own, and no bag event follows Clear: left alone, its
  -- row kept the pieces the list no longer held. The cleared figure is in the pocket's layout signature, so
  -- this pass lays a standing pocket's row out again -- the band closes to its bare caption -- and a pocket
  -- that is away takes that pass on its next open.
  local P = ns.Pocket
  if P and P.Refresh then P:Refresh() end
end

function Rec:Hide()
  -- Settle as the window goes: the gaps an item leaves are closed while nothing is on screen, so the next
  -- opening shows the row already tidy and nothing shifts under the player's eye.
  self:Settle()
  if self.label then self.label:Hide() end
  if self.clear then self.clear:Hide() end
  for i = 1, MAX_SLOTS do
    local b, g = self.slots[i], self.ghosts[i]
    if b then b.holder:Hide(); b.recBag = nil end
    if g then g:Hide() end
  end
end

-- The row's one height: the caption's line and the gap under it, then its cells. The six at the foot of the
-- lists are Favorites' own (see Bags:ListTail) and never this row's -- a guard that compared a height with them
-- against the figure this row reports without them never matched, so every bag update while the band stood
-- asked the window for a full relayout a frame later. One function, read by the page and by the row's own
-- settle, so the two cannot disagree again.
local function rowHeights(d, size)
  local head = ns.HeadSize(d.labelH) + d.labelGap
  return head, head + (tonumber(size) or 0)
end

function Rec:Height(size)
  if not self:BagsOn() then return 0 end
  if not self:Armed() then return 0 end
  local _, h = rowHeights(ns.Density(size), size)
  return h
end

function Rec:Feed(n)
  if not self:PocketOn() then return {} end
  -- The pocket draws the same list the bags draw, in the same order and under the same rule about places: a
  -- piece that left the bags leaves its place empty while the window stands, and the close packs the row
  -- (see Pack). The view is this window's own copy -- its own width, its own places -- and an arrival takes
  -- the first free place, or replaces the oldest visible piece in its own place when none is free.
  return viewFeed(pocketView, n, true)
end

function Rec:Where(id)
  if not id then return nil end
  return locBag[id], locSlot[id]
end

-- Whether the row still has a place to draw. This is the same question the bags' band asks (Rec:Armed above),
-- asked here so the pocket folds on the same pass: the list keeps a cell past its piece, and reading the cells
-- alone kept the pocket's band standing a moment longer than the bags' -- the two windows closed on different
-- passes for what the player sees as one piece leaving. Cheap, side-effect free, and read by the pocket's
-- layout signature on every bag event.
function Rec:Holds()
  return visible()
end

function Rec:Got(id)
  return id and got[id] or nil
end

function Rec:Cooldowns()
  for i = 1, MAX_SLOTS do
    local b = self.slots[i]
    if b and b.link and b.holder:IsVisible() then ns.UpdateCooldown(b) end
  end
end

-- Grey the row cell mirroring a bag slot that just locked or unlocked, so a recent item picked up or
-- mid-move desaturates like it does in the grid. The cell binds a real (recBag, recSlot); match on those.
function Rec:RefreshLock(bag, slot)
  for i = 1, MAX_SLOTS do
    local b = self.slots[i]
    if b and b.recBag == bag and b.recSlot == slot and b.holder and b.holder:IsVisible() then
      ns.UpdateItemLock(b)
      return
    end
  end
end
-- A sort and an opening paint sweep the row whole, so they are also the moments a place the carry hold
-- still keeps in the history can be let go: if its piece has no seat in any bag and is not being carried,
-- it is gone, and keeping it until the hold runs out would leave the row one sort or one open short of
-- closing. The piece on the cursor and one just put down are kept -- they are between bags until they
-- land, and the piece in hand is out of every bag by definition until it is put down.
local function dropUnseated()
  if byHand() then return end
  local t, cur = GetCursorInfo and GetCursorInfo()
  cur = (t == "item" and cur) or nil
  for i = 1, MAX_SLOTS do
    local key = cells[i]
    if key and not seated(key) then
      local held = type(key) == "string" and guidItem[key] or key
      if held ~= cur then remove(key) end
    end
  end
end

-- Close the gaps in the bags' row. An item that has been used, sold or mailed leaves its cell empty while the
-- ones after it keep their places, so a row of five with the first two gone read as three items stranded in
-- the middle of the window. Slots belong to the window, not to the history: the pocket keeps its own order and
-- its own ghosts, so this rewrites the bags' view alone. Only a hidden window closes its row: while the bags
-- stand, holes stay where they are and a new arrival takes the first free place. The close (OnHide) and the
-- paint while shut are what settle, invisibly. A sort is the one pass that closes a shown row: the player has
-- asked for the order to change, so the row tidies with the grid under the same gesture (force).
function Rec:Settle(force)
  local out, n = bagView.cells, bagCapacity()
  if not (out and n) then return false end
  local bags = (self.args and self.args.bags) or ns.Bags
  local frame = bags and bags.frame
  if not force and frame and frame.IsShown and frame:IsShown() then return false end
  if force then dropUnseated() end
  -- The view keeps the cell of an item the list has already let go until a feed reads the history: settling
  -- first closed the places that were already empty and left the one that mattered standing, which is why the
  -- first Sort after a drop looked like it had done nothing and the second one closed the row.
  if self:BagsOn() then viewFeed(bagView, n, false) end
  return packView(out, n)
end

-- The pocket's own row, closed the same way and under the same rule: only while the pocket is hidden, or on
-- a sort, where the player asks for the order to change (force). Its own pool and its own width, because
-- the two windows keep their own order. Returns whether anything moved, and moves Rec.orderGen when it did
-- so the next open cannot take the warm path over the packed cells.
function Rec:SettlePocket(n, force)
  local P = ns.Pocket
  local out = pocketView.cells
  n = n or (P and P.RecentCount and P:RecentCount()) or 0
  if not (out and n > 0) then return false end
  local frame = P and P.frame
  if not force and frame and frame.IsShown and frame:IsShown() then return false end
  if force then dropUnseated() end
  -- The feed runs first, and it is not a formality: the view keeps a cell the list has already let go until
  -- a feed reads the history and drops it. Compacting the view as it stands closed the gaps that were already
  -- there and left standing the one that mattered, which is the hole an open on a used-up row showed.
  if self:PocketOn() then viewFeed(pocketView, n, true) end
  local moved = packView(out, n)
  if moved then Rec.orderGen = (Rec.orderGen or 0) + 1 end
  return moved
end

-- Both windows draw one list, and each closes its places when its own window is hidden: a place the row cannot
-- draw is not a place, so the pieces after it take the row up without a hole between them. A hidden window is
-- nobody's eye, which is why the shift is invisible. The piece in hand and the carry hold are the exception
-- (see moving). Asked off the full pass, which is the one moment the list has an answer for every bag.
-- Answers whether either row moved.
function Rec:Pack()
  if moving() then return false end
  local bagMoved = self:Settle()
  local pocketMoved = self:SettlePocket()
  return (bagMoved or pocketMoved) and true or false
end

function Rec:Apply(bags, x, top, size, gap, force)
  if not (bags and bags.frame) then return 0 end
  local frame = bags.frame
  local d = ns.Density(size)
  local headH, rowH = rowHeights(d, size)
  self.args = { bags = bags, x = x, top = top, size = size, gap = gap }
  local n = bagCapacity()
  local feed = viewFeed(bagView, n, false)
  -- The row is made contiguous here only while the window is shut: a paint while the row is up keeps every
  -- hole where it is, so the row the player is working in does not shuffle under the cursor. The close hook
  -- settles the row invisibly; the first paint after it is then already tidy.
  local shown = (frame.IsShown and frame:IsShown()) and true or false
  if self.fresh or not shown or not self.paintedShown then
    self.fresh = nil
    -- The opening paint is the moment the row is made whole again, the way a close is: a place the carry
    -- hold kept past the close (a piece sold or used just before it) has no seat now and is let go here,
    -- so the first open after the sale already shows the row closed.
    self:Settle(true)
    feed = viewFeed(bagView, n, false)
  end
  -- Whether this paint is the opening one or one the player is working in, read from the paint itself and not
  -- from the window's show hook: the client is free to show the window before it lays it out, and then the
  -- layout of the open happens with the frame already shown -- the hook has fired and `fresh` was cleared by
  -- the first paint, so the row of the open was painted with the gaps of the last session. The first paint
  -- after a paint that happened while the window was shut is the open's own pass whatever the order was.
  self.paintedShown = shown
  if not self:BagsOn() then
    self:Hide()
    return 0
  end
  -- The window's own show/hide is what re-decides the band for the next opening: while it stands,
  -- the answer is frozen, so Clear cannot make the window (and the pocket with it) jump.
  if frame.HookScript and not frame.wpeRecArm then
    frame.wpeRecArm = true
    frame:HookScript("OnShow", function()
      Rec.fresh = true
      Rec.armed = visible() and true or false
      -- Repaint now, inside the frame that is showing the window: the client draws at the end of the frame,
      -- so the row is settled before anything of it is on screen. Waiting for the next bag event would draw
      -- the row with its gaps first and settle it a moment later, which is the jump itself.
      Rec:Refresh()
    end)
    frame:HookScript("OnHide", function()
      -- Cleared as the bags go, before the settle below: a list the player asked to be gone is not
      -- worth tidying, and the history is dropped here rather than left standing for the next opening.
      -- The pocket draws the same list, so it goes with it, which is what the switch says.
      -- A close the visit caused is not the player closing the window: one Escape on a mailbox or an auction
      -- hides both frames in the same press, in an order the client picks, and emptying the row there means
      -- the next opening, a second later, comes up blank. Two things say which close this was, and either is
      -- enough: a window a visit opened leaves with that visit (ns.autoOpenedAtHide, kept by Bags.OnHide and
      -- by autoCloseBags in Core), and a visit that opened at all claims the first close after it
      -- (Rec:VisitOpen), which is what covers bags the game itself brought up with the mailbox. Both are read
      -- once here and dropped with the row.
      local visit = ns.autoOpenedAtHide or self.visitOpen
      ns.autoOpenedAtHide, self.visitOpen = nil, nil
      if Rec:ClearOnClose() and not visit then
        Rec:Wipe()
        return
      end
      Rec.armed = nil
      -- A pass on the way out catches whatever is already known, so a quick reopen usually has nothing left
      -- to do. It cannot be the only pass: an item used just before closing may still be in the history when
      -- this runs, and its cell only empties on the prune that follows.
      Rec:Settle()
    end)
  end
  -- No row until it holds something: an empty band is a caption over nothing, and in the grid it is a hole
  -- above the cells. The moment the first item arrives the band is up (see Rec:Armed).
  if not self:Armed() then
    self:Hide()
    return 0
  end
  if not self.warmed then self:Warm() end
  if not self.label then
    -- The section names in the grid take the same ink (see the layout's SetTextColor), and these two are
    -- typographic peers of them: same face, same FONT - 4, same one word above a run of cells. Left at dim
    -- they were the only grey heads in a window painted in ink and steel, which read as a switched-off
    -- control rather than a caption; the accent they used to wear was the loudest ink on the page, ten times
    -- over. The ink at full strength, not the accent at 0.85: the pair was measured at 5.5:1, and an alpha
    -- over it would put a caption back under the line it was picked to clear.
    local fs = Theme:Label(frame, 11, "ink")
    fs:SetJustifyH("LEFT")
    ns.LocalText(fs, "Recent")
    self.label = fs
  end
  self.label:SetFont(bags.fontPath or ns.Fonts:Current(), ns.HeadSize(d.font - 4), ns.OutlineFlags())
  -- The palette's sand, the ink the section captions below are painted with: a list head and a category name
  -- the same level of the page, so they take one colour and one only. The accent is left to what the player
  -- can act on, and the window title keeps the steel of the group heads.
  self.label:SetTextColor(Theme:C("ink"))
  self.label:ClearAllPoints()
  ns.SnapPoint(self.label, "TOPLEFT", frame, "TOPLEFT", x, -top)
  self.label:Show()
  local rowY = top + headH
  if self.clear then
    self.clear.Text:SetFont(bags.fontPath or ns.Fonts:Current(), ns.HeadSize(d.font - 5), ns.OutlineFlags())
    self.clear:SetSize(math.ceil(self.clear.Text:GetStringWidth()) + 8, ns.HeadSize(d.labelH))
    self.clear:ClearAllPoints()
    -- Hung off the head, centre to centre: the caption and Clear share one baseline, where measuring both
    -- from the frame's top left Clear a pixel low, its shorter font box centring inside a button's height.
    ns.SnapPoint(self.clear, "LEFT", self.label, "RIGHT", 10, 0)
    self.clear:SetOn(visible())
    self.clear:Show()
  end
  local gen = (bags.styleGen or 0) .. ":" .. tostring(bags.fontPath) .. ":" .. size
  local repaint = self.paintKey ~= gen
  self.paintKey = gen
  for i = 1, MAX_SLOTS do
    local id = (i <= n) and feed[i] or nil
    local bag, slot = id and locBag[id], id and locSlot[id]
    local b, g = self.slots[i], self.ghosts[i]
    local px = x + (i - 1) * (size + gap)
    if id and bag and not b then self.cold = true end
    local live = (id and bag and b) and true or false
    if live then
      if b.recBag ~= bag or b.recSlot ~= slot then
        b.recBag, b.recSlot, b.wpeBagID = bag, slot, bag
        b.holder:SetID(bag)
        b:SetID(slot)
        -- The key inside the paint answers for the new slot, so the hand-off alone drops nothing (see
        -- Features/Favorites.lua for the same change).
      end
      local h = b.holder
      ns.SnapSize(h, size, size)
      h:ClearAllPoints()
      ns.SnapPoint(h, "TOPLEFT", frame, "TOPLEFT", px, -rowY)
      h:Show(); b:Show()
      b.wpeForce = got[id]
      if repaint then
        b.link = nil
      end
      ns.UpdateItemButton(b, force)
      if bags.ApplyToButton then bags:ApplyToButton(b) end
      if g then g:Hide() end
    else
      if b then b.holder:Hide(); b.recBag, b.wpeForce = nil, nil end
      -- An empty cell here is neither a target nor a placeholder: only what the list holds is drawn,
      -- so a Recent with two items is two cells, not a rack of bare frames.
      if g then g:Hide() end
    end
  end
  self:Cooldowns()
  return rowH
end
function Rec:Refresh(force)
  -- Each row closes up off the full pass only while its own window is hidden (see Rec:Pack): a shown window
  -- keeps its holes, and the shift happens out of sight when that window closes.
  self:Pack()
  local a = self.args
  local live = (a and a.bags and a.bags.frame and a.bags.frame:IsShown()) and true or false
  if live and self:Height(a.size) ~= (a.bags.recentH or 0) then
    -- The band's own height moved -- the first use arms it, a wipe takes it away -- and only the air between
    -- the header and the grid moved with it: nothing inside the grid changed. So the page is settled from the
    -- two heights alone (see Bags:SyncRows), the way a Favorites band reports its own, and in this pass rather
    -- than a frame later: a full Bags:Layout here restated every cell of the window on the same event that
    -- brought the row in -- felt as the window freezing on a loot -- and the deferred pass showed the row
    -- drawn in its new place a frame before the content under it followed.
    local bags = a.bags
    bags.recentH = self:Height(a.size)
    -- Favorites stands under this row, so its band moves with this one's foot; this row's cells hang from the
    -- header and do not move whatever the band reports.
    local fav = ns.Fav
    local favOn = (fav and fav.Enabled and fav:Enabled()) and true or false
    bags.listGap = (bags.recentH > 0 and favOn) and 8 or 0
    bags.favH = (fav and fav.Apply and fav:Apply(bags, a.x, a.top + bags.recentH + bags.listGap,
                                                 a.size, a.gap, force)) or 0
    if bags.favH == 0 then bags.listGap = 0 end
    if bags.SyncRows then bags:SyncRows() end
  end
  if live then
    self:Apply(a.bags, a.x, a.top, a.size, a.gap, force)
  else
    -- A window that is closed keeps taking uses -- the action bar, a macro, a vendor visit -- and each of
    -- those leaves a gap the row would otherwise reveal the moment it opens. Closing them here, off screen,
    -- is why the shift is never seen: by the time the window is up there is nothing left to move.
    self:Settle()
  end
  if ns.Pocket then ns.Pocket:Soon() end
end

local queued = false
-- What the burst now waiting has asked for: the bag a BAG_UPDATE named, or the whole inventory when an event
-- that names no bag came in. A second bag inside the same wait widens it to everything -- one sweep for two
-- bags is still cheaper than two sweeps, and it keeps the answer whole.
local pendingBag, pendingAll = nil, false

soon = function(bag)
  if bag == nil then pendingAll = true
  elseif pendingBag == nil then pendingBag = bag
  elseif pendingBag ~= bag then pendingAll = true end
  if queued then return end
  queued = true
  C_Timer.After(0.05, function()
    queued = false
    local only = (not pendingAll) and pendingBag or nil
    pendingBag, pendingAll = nil, false
    detect(only)
    -- A one-bag pass only books what moved in that bag; it is not a picture. Painting on it drew the row
    -- from a position that may belong to a stack just used (the cell's slot is re-pointed by the whole pass
    -- the delayed bag event brings), so the row blinked through a blank there. The whole pass paints.
    if not only then Rec:Refresh() end
  end)
end

-- Whether a bag burst is still waiting for its pass. Between the bag event and that pass the list's
-- slots still name where each piece sat before the move, so a window that draws the row from them would
-- paint the old place empty and put the piece back a moment later -- a blink on every move.
function Rec:Pending()
  return queued and true or false
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("BAG_UPDATE")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
-- The two events that say an item exists, as opposed to the container saying something about a slot.
-- A loot, a purchase, a quest reward and a craft all land here at once, while BAG_UPDATE for the same
-- item can trail behind by the client's own delay -- and until it arrives the row has nothing to show,
-- which is the wait a player sees as the row refusing to appear. BAG_NEW_ITEMS_UPDATED is the event the
-- window's own new-item glow rides, so it is already the earliest word of an arrival in this addon.
pcall(ev.RegisterEvent, ev, "BAG_NEW_ITEMS_UPDATED")
pcall(ev.RegisterEvent, ev, "ITEM_PUSH")
ev:RegisterEvent("BAG_UPDATE_COOLDOWN")
ev:RegisterEvent("SPELL_UPDATE_COOLDOWN")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
-- Login and /reload are new sessions for the row: the old list must not stand in the window that
-- reopens on them, so the band is wiped and taken away with the world coming up, not on the next
-- close. A plain zone-in (both args false) leaves the list alone.
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
-- An item whose data was not cached when a scan read its slot (pending). The scan asked for the load; the
-- game answers here, once per id, and the pass is run again -- now the slot reads in full and the arrival
-- is counted. Without this an item taken from the mail whose BAG_UPDATE was its last event never lists.
ev:RegisterEvent("ITEM_DATA_LOAD_RESULT")
-- The cursor picking an item up or putting it down. Stamped before any bag pass so a split in flight is
-- already on record when the source-shrunk BAG_UPDATE arrives; without this the pass beats the cursor read.
ev:RegisterEvent("CURSOR_CHANGED")
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "CURSOR_CHANGED" then
    noteCursor()
    return
  end
  if event == "ITEM_DATA_LOAD_RESULT" then
    -- Only a load we are waiting on, so an unrelated item resolving elsewhere does not drive a pass.
    if arg1 and pending[arg1] then soon() end
    return
  end
  if event == "PLAYER_EQUIPMENT_CHANGED" then
    bodyDiff()
    return
  end
  if event == "PLAYER_REGEN_ENABLED" then
    Rec:Flush()
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then
    if arg1 or arg2 then Rec:Wipe() end
    return
  end
  if event == "BAG_UPDATE" then
    -- The event names the container that moved. One bag is read for it; a client that sends no bag falls
    -- back to the full sweep through soon()'s nil.
    soon(arg1)
    return
  end
  if event == "BAG_NEW_ITEMS_UPDATED" or event == "ITEM_PUSH" then
    soon()
    return
  end
  -- BAG_UPDATE_DELAYED is the whole-inventory pass: every change the bags see ends here. The extra
  -- pass PLAYER_INTERACTION_MANAGER_FRAME_HIDE once shared it was meant to settle the row on the way
  -- out of a visit window, since counting is held back while a bank or the mail is up. But it ran for
  -- every interaction -- a profession window going away with nothing moved swept every bag for a row
  -- that stood where it was.
  if event == "BAG_UPDATE_DELAYED" then
    -- A sweep already waiting for the burst is about to read every bag in full anyway, so the
    -- delayed event widens that one pass rather than running a second sweep beside it.
    if queued then pendingAll = true; return end
    detect()
    Rec:Refresh()
    return
  end
  Rec:Cooldowns()
end)
