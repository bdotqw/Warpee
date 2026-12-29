local addonName, ns = ...

local reqPrefixes
-- The scan a saved box answers with, declared here because the snapshot reader is written before the scan
-- helpers below and must reach the very same one the bags use: two readers of one item that disagree is a
-- piece red in the bags and plain in the box holding the same piece.
local ringScan
local function requirementPrefixes()
  if reqPrefixes then return reqPrefixes end
  reqPrefixes = {}
  for _, key in ipairs({ "ITEM_MIN_LEVEL", "ITEM_REQ_SKILL", "ITEM_REQ_LEVEL", "ITEM_MIN_SKILL",
                         "ITEM_CLASSES_ALLOWED", "ITEM_REQ_REPUTATION", "ITEM_REQ_ARENA_RATING",
                         "ITEM_REQ_SPECIALIZATION" }) do
    local g = _G[key]
    if type(g) == "string" then
      local p = (g:match("^(.-)%%") or g):gsub("%s+$", ""):lower()
      if #p >= 3 then reqPrefixes[#reqPrefixes + 1] = p end
    end
  end
  return reqPrefixes
end

-- The instant read answers the item's static type fields (id, type and subtype names, slot, icon, class
-- and subclass). A paint pass asks for the same link several times across its readers, so the seven
-- returns are kept per link, bounded. Only an answer that names an item and its class is kept: a link
-- the client has not described yet must ask again on the next pass. Cleared with the verdict caches.
local INSTANT_MAX = 1024
local itemInstants, itemInstantN = {}, 0
function ns.ItemInstant(link)
  if not link then return C_Item.GetItemInfoInstant(link) end
  local hit = itemInstants[link]
  if hit then return hit[1], hit[2], hit[3], hit[4], hit[5], hit[6], hit[7] end
  local a, b, c, d, e, f, g = C_Item.GetItemInfoInstant(link)
  if a and f then
    if itemInstantN >= INSTANT_MAX then wipe(itemInstants); itemInstantN = 0 end
    itemInstants[link] = { a, b, c, d, e, f, g }
    itemInstantN = itemInstantN + 1
  end
  return a, b, c, d, e, f, g
end

local function lineRed(col)
  return col and col.r and col.r > 0.9 and col.g < 0.2 and col.b < 0.2
end

local function typeMatch(a, b)
  if not (a and b) or #a < 3 or #b < 3 then return false end
  a, b = a:lower(), b:lower()
  return a:find(b, 1, true) ~= nil or b:find(a, 1, true) ~= nil
end

-- One tooltip dump per item. Two readers want the same tooltip for the same piece -- the red ring's
-- requirement scan and the warbound badge's line scan -- and a cold pass read it twice for every cell in the
-- window (once by slot, once by hyperlink). The dump is kept here, keyed by the link, and both readers take
-- it from here. An empty read is not kept: it means the client has not described the item yet, the callers
-- retry it, and caching the nothing would spend that retry on the same nothing.
-- A tooltip is the item's own text and does not change with the reader's level, reputation or profession, so
-- ClearUnusableCache keeps the dumps: an item's data landing (DropVerdictLink) drops the one dump, and the cap
-- below bounds the table for a long session.
local TIP_DUMP_MAX = 1024
local tipDump, tipDumpN = {}, 0
-- A link whose tooltip the client was still building when it was asked. It answers nothing, so it is not kept in
-- tipDump -- but it is remembered here until the item's data lands, or a paint pass over a cold saved box would
-- pay C_TooltipInfo again for the same piece on every pass. That read is the expensive part of a login: a
-- record per cell, all of it in one frame.
local tipPending = {}
-- Drops one link's tooltip dump and its pending mark: the item's own data landing changes what the
-- tooltip says.
local function dropDump(link)
  if tipDump[link] then tipDump[link] = nil; tipDumpN = tipDumpN - 1 end
  tipPending[link] = nil
end
-- Where the answers about one item are. Every table below is keyed by the item's link, or by that link with the
-- question's own tail on it ("|class|level|side"), so the item id is the address of everything known about it.
-- The index is what keeps one arriving item from walking every answer the session has taken: a visit to the
-- bank leaves a few hundred links in these tables for the rest of the session, and a bag open fires around
-- forty-five load events, each of which used to scan all of them -- a cost per open that was not there before
-- the bank was opened, and never went away after a /reload.
local idKeys = {}
local function noteKey(key)
  if type(key) ~= "string" then return end
  local id = key:match("item:(%d+)")
  if not id then return end
  local set = idKeys[id]
  if not set then set = {}; idKeys[id] = set end
  set[key] = true
end
-- A key the index knows may have been dropped from its table since: forgetItem is what deletes, and the index is
-- not rebuilt for it. A key that no table holds any more is not an answer, so it is left out -- otherwise an
-- item would be re-asked about a link that is no longer cached, on every event about it. The tables are filled in
-- below, where they are declared: this is the one list that has to grow with them.
local cacheTables
local function keyLive(key)
  if not cacheTables then return true end
  for i = 1, #cacheTables do
    if cacheTables[i][key] ~= nil then return true end
  end
  return false
end
-- A tooltip that is still assembling says so, in red: "Retrieving item information". That is a status line, not
-- the item's requirement, and read as one it ringed whatever the client was still fetching -- plans and gear in
-- a burst right after a login, the dump kept and the verdict taken before the item had arrived. A dump carrying
-- it is not the item's tooltip at all: it is not kept and not answered, and the caller asks again, exactly as
-- with an empty read.
local function stillRetrieving(data)
  local want = _G.RETRIEVING_ITEM_INFO
  if not want or not (data and data.lines) then return false end
  for _, line in ipairs(data.lines) do
    if (line.leftText or "") == want or (line.rightText or "") == want then return true end
  end
  return false
end

function ns.TooltipDump(link, bag, slot)
  if not link then return nil end
  local hit = tipDump[link]
  if hit then return hit end
  -- A pending read is remembered for a moment, not for ever: a repaint burst asked the client for the same
  -- undescribed snapshot piece on every pass, and that read is the expensive half of a saved box.
  local pendingAt = tipPending[link]
  if pendingAt and GetTime and (GetTime() - pendingAt) < 2 then return nil end
  local data
  if bag and slot and C_TooltipInfo and C_TooltipInfo.GetBagItem then
    data = C_TooltipInfo.GetBagItem(bag, slot)
  elseif C_TooltipInfo and C_TooltipInfo.GetHyperlink then
    data = C_TooltipInfo.GetHyperlink(link)
  end
  if data and data.lines then
    -- "Still building" is the one state worth remembering: it is not the item's tooltip yet, and a paint pass over
    -- a cold box asks about it once per cell per pass. An empty tooltip is a different thing -- an item whose
    -- lines really are none -- and it is kept as it comes, since it is the answer.
    if stillRetrieving(data) then
      if GetTime then tipPending[link] = GetTime(); noteKey(link) end
      return nil
    end
    if not tipDump[link] then
      if tipDumpN >= TIP_DUMP_MAX then wipe(tipDump); tipDumpN = 0 end
      tipDumpN = tipDumpN + 1
    end
    tipDump[link] = data
    noteKey(link)
  end
  return data
end

-- A requirement the character already meets is written in the item's data all the same, and it stays red:
-- the data is the item's own and knows nothing about who is reading it. The default tooltip hides such a
-- line, the raw C_TooltipInfo data keeps it -- which is why ordinary food whose only red line was a
-- requirement already met was ringed as unwearable. So a level line is read for its number and compared
-- with the character's own level: that tells a piece this character cannot wear yet from food it can eat,
-- using nothing but the item and the player, and without asking a client question that answered wrongly
-- (see the note in IsItemUnusable about the usable-yes that closed the question too early).
local levelPrefixes
local function requirementLevels()
  if levelPrefixes then return levelPrefixes end
  levelPrefixes = {}
  for _, key in ipairs({ "ITEM_MIN_LEVEL", "ITEM_REQ_LEVEL" }) do
    local g = _G[key]
    if type(g) == "string" then
      local p = (g:match("^(.-)%%") or g):gsub("%s+$", ""):lower()
      if #p >= 3 then levelPrefixes[#levelPrefixes + 1] = p end
    end
  end
  return levelPrefixes
end

-- The level a requirement line asks for, in the client's own wording, or nil when the line is not one. A
-- plan's rule wants the number itself -- an unmet level is a reason to ring, a met one is not -- and the
-- colour cannot say which, because the raw data keeps a met requirement red.
local function levelNeed(txt)
  if not txt then return nil end
  local low = txt:lower()
  for _, pref in ipairs(requirementLevels()) do
    if low:find(pref, 1, true) == 1 then
      return tonumber(txt:match("(%d+)"))
    end
  end
  return nil
end

local function levelMet(txt)
  local n = levelNeed(txt)
  local lvl = UnitLevel and UnitLevel("player")
  return (n and lvl and lvl >= n) and true or false
end

-- Armour a class can put on, as a rank rather than a list of types: a class wears its own type and every
-- lighter one, in every era the addon runs on -- a warrior's cloth, a hunter's leather before the mail
-- levels -- so one number per class answers it everywhere. This is the one "cannot wear this" a snapshot can
-- still work out for a character who has not logged in since its record was written: the item says its
-- armour type, the save says the class, and neither depends on a level. Shields are left out on purpose
-- (which classes may carry one moved between eras) and so is everything that is not armour, where the
-- answer would be a guess rather than a fact.
-- Declared here because the reader below it needs it: the client's own yes/no, defined with the rest of
-- the client readers once the tooltip helpers are in place (a forward local, so the call resolves).
local clientCanUse

local ARMOUR_RANK = { [1] = 1, [2] = 2, [3] = 3, [4] = 4 } -- cloth, leather, mail, plate
-- A shield is carried, not worn as an armour type, and the rank table says nothing about it on purpose: the
-- classes that may carry one moved between eras. So a list written here would be wrong in one of them -- and
-- the client's own answer is right in all of them. It is believed for a shield the way it is for a weapon, and
-- without that a hunter's shield had no verdict at all and stayed unringed in every window.
local SHIELD_SUB = 6 -- Enum.ItemArmorSubclass.Shield
local CLASS_RANK = { WARRIOR = 4, PALADIN = 4, DEATHKNIGHT = 4, HUNTER = 3, SHAMAN = 3, EVOKER = 3,
                     DRUID = 2, MONK = 2, ROGUE = 2, DEMONHUNTER = 2 }
local snapCan = {}
-- An answer of its own kind: this item can never carry the ring, and the answer is final. It is kept apart from
-- a cached nil, which means "the client has not answered yet" -- a kind of item the ring is not judged for must
-- neither stay in the ring pass for ever nor ever be drawn red.
ns.NotCandidate = {}
-- Links a saved box asked the client to describe. A record's link has no container behind it, so nothing else
-- ever asks for its item data: without this the box waits for a piece the client never loads, and the ring it is
-- owed never appears. Asked once per link, wiped with the verdicts.
local snapAsked = {}
-- Whether the client had already described the item when its verdict was taken. A verdict on an item whose data
-- was still streaming is a guess and has to go when the data lands; one taken on a described item is the answer.
-- Dropping both made the load that our own tooltip read caused throw the whole cache away: every link in it
-- was forgotten on every open, and the queue behind it asked them all over again. A saved box's final answer
-- is marked here under its own key too.
local loadedAt = {}

-- A real equipment slot. "Non-equip" is a slot value too -- every consumable, gem and reagent carries
-- INVTYPE_NON_EQUIP_IGNORE -- and reading any non-empty equip location as "can be worn" turned the engine's
-- no on a piece of food or a gem into a red ring on it.
local function equippable(equipLoc)
  return type(equipLoc) == "string" and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
     and equipLoc ~= "INVTYPE_NON_EQUIP"
end

-- Whether the link names something worn or wielded at all. A record written before the non-equip slot was
-- understood can carry a refusal for a gem or a stack of food, so a reader asks this before believing one.
function ns.GearLink(link)
  if not link then return false end
  local _, _, _, equipLoc, _, classID = ns.ItemInstant(link)
  -- A quest object is not worn, even when it happens to carry an equip location: it belongs to a quest, and
  -- its red lines are about the quest, not about whether this character can wear it.
  if classID == Enum.ItemClass.Questitem then return false end
  if classID == Enum.ItemClass.Armor or classID == Enum.ItemClass.Weapon then return true end
  return equippable(equipLoc)
end

-- Whether this piece can carry the ring at all. Gear can, and so can a recipe or a plan: "you cannot use
-- this" there means a profession or a level the character has not reached, which is the same kind of answer
-- the ring makes everywhere else. Food, a gem and a reagent cannot -- their red lines are about a single use
-- ("already known", "unique"), not about the character -- and they keep their quality colour.
-- Whether the link names a toy. C_ToyBox knows, and a toy is used by learning it, like a recipe: the
-- profession it asks for is a requirement about this character, not about a single use.
local function isToyLink(link)
  if not (C_ToyBox and C_ToyBox.IsToyItem) then return false end
  local id = tonumber(tostring(link or ""):match("item:(%d+)"))
  if not id then return false end
  local ok, toy = pcall(C_ToyBox.IsToyItem, id)
  return ok and toy and true or false
end

function ns.RedLink(link)
  if not link then return false end
  local _, _, _, _, _, classID = ns.ItemInstant(link)
  if classID == Enum.ItemClass.Recipe then return true end
  if isToyLink(link) then return true end
  -- "Miscellaneous" and "Permanent" are where the things that are used by studying them live: a profession
  -- treatise, a toy, a manual. They are not gear, but "you cannot use this" there is a profession or a level
  -- about this character, which is exactly what the ring says. These are judged by the client alone -- no
  -- tooltip scan -- so a red "unique" or "already known" line cannot ring them.
  if classID == Enum.ItemClass.Miscellaneous or classID == Enum.ItemClass.Permanent
     or classID == Enum.ItemClass.Glyph then return true end
  return ns.GearLink(link)
end

-- Whether the tooltip's own red lines may decide the ring. Gear and recipes only: a plate chest says "Plate"
-- in red, a stack of food says "requires level" in red, and only the first of those means "cannot wear". A
-- piece of armour whose slot is not an armour type -- a shirt, a tabard, a trinket, a ring, a neck, a cloak --
-- is left out of the broad colour read: those carry cosmetic and hidden lines of their own ("already known",
-- a profession the character has met), and taken at their colour they ring a piece the character can use. Their
-- own required level is not lost: the requirement scan runs ahead of this, and the snapshot rule weighs the
-- level number directly.
function ns.ScanLink(link)
  if not link then return false end
  local _, _, _, _, _, classID, subID = ns.ItemInstant(link)
  if classID == Enum.ItemClass.Recipe then return true end
  if classID == Enum.ItemClass.Glyph then return true end
  if classID == Enum.ItemClass.Weapon then return true end
  return (classID == Enum.ItemClass.Armor and ARMOUR_RANK[subID] ~= nil) and true or false
end

-- Whether the character looking at a saved record could wear what it holds, answered when the record is
-- read instead of making that character revisit the bank to have it recorded: the record remembers the
-- item, the question is about the reader. Three answers, strongest evidence first -- the armour rank (a
-- class wears its own type and every lighter one, in every era, and needs no level), the engine's own
-- yes/no for this character, and the item's required level against the reader's. A piece that is not gear
-- with a slot never gets a verdict here, and nil stays nil: nothing is guessed.
function ns.SnapshotCanUse(link, class, lvl, own)
  if not link then return nil end
  local key = link .. "|" .. tostring(class) .. "|" .. tostring(lvl) .. "|" .. tostring(own and 1 or 0)
  local now = GetTime and GetTime()
  local hit = snapCan[key]
  if hit then
    if hit.v ~= nil then return hit.v end
    -- "Not answered yet" is held for two seconds: a repaint burst asks about the same cell many times, and
    -- each ask pays two client item reads. After that it asks again, so a late arrival still rings.
    if hit.at and now and (now - hit.at) < 2 then return nil end
  end
  -- A "no answer" is never remembered: it means the item's own data had not landed, and keeping it is what left
  -- a whole saved box unringed while the very same question, asked a second later, answered "no". A nil costs
  -- one read on the next paint and nothing else.
  local v
  local _, _, _, equipLoc, _, classID, subID = ns.ItemInstant(link)
  -- The instant read is not always the whole story: links the record kept from a crafted or bonus-dressed
  -- piece come back with an id and nothing else, while the full read has the type and the slot. Asking only
  -- the instant one left every such piece with no answer at all, which is a snapshot quietly unringed.
  if not classID or not equipLoc then
    if C_Item.GetItemInfo then
      -- The full read is a list of returns, not a table: the slot is the 9th, the class the 12th and the
      -- subtype the 13th. The name is the only thing that says the client described the item at all.
      local name, _, _, _, _, _, _, _, loc, _, _, cid, sid = C_Item.GetItemInfo(link)
      if name then
        classID = classID or cid
        subID = subID or sid
        equipLoc = equipLoc or loc
      end
    end
  end
  -- An item the client has not described yet cannot be answered or remembered: its type and slot are exactly
  -- what the answer is made of, so a verdict computed from "no type yet" is a guess that would then stick
  -- for the rest of the session -- which is one plate chest ringed and the next not. A slot it does report is
  -- enough to judge it as a worn piece, so only a link with neither is left unanswered, and nothing is cached:
  -- the next paint asks again.
  if not classID and not (equipLoc and equippable(equipLoc)) then
    snapCan[key] = { at = now }
    noteKey(key)
    return nil
  end
  local info, minLvl
  if C_Item.GetItemInfo then
    -- The same list again: the name says the data landed, the 5th return is the level the item requires.
    local name, _, _, _, req = C_Item.GetItemInfo(link)
    info, minLvl = name, req
  end
  if not info and not snapAsked[link] and C_Item.RequestLoadItemDataByID then
    snapAsked[link] = true
    noteKey(link)
    -- Asked once per link for the session. Every one of these is answered by a load event.
    local iid = select(1, ns.ItemInstant(link))
    if iid then pcall(C_Item.RequestLoadItemDataByID, iid) end
  end
  local rank = ARMOUR_RANK[subID]
  -- A worn piece whose armour type the rank table knows, or a weapon: the two kinds where the client's own
  -- no can only mean a level, a class or a proficiency. An armour piece with no armour type -- a shirt, a
  -- tabard, a trinket, a ring, a neck -- is not weighed by the engine: its no can be about a cosmetic that is
  -- already known, which is not a reason to ring it.
  local worn = (classID == Enum.ItemClass.Armor and (rank ~= nil or subID == SHIELD_SUB))
               or classID == Enum.ItemClass.Weapon
  -- A class missing from the table is a cloth class: the table names the heavier types only, and every
  -- class wears cloth, so the rank is 1 rather than "unknown".
  local viewerRank = class and (CLASS_RANK[class] or 1)
  -- The level to weigh is the character logged in, which is who every snapshot ring answers for; `lvl` is the
  -- caller's own reading of it and is used only when the question is asked about a record owner explicitly.
  -- The client's answer likewise only ever speaks about the logged-in character.
  local who = own and (UnitLevel and UnitLevel("player")) or lvl
  -- What the item's own tooltip says about this character: a profession, a class, a specialization. Those lines
  -- are about whoever reads them, so they hold for another character too -- unlike the engine, which only ever
  -- speaks about the character logged in.
  local tipRead, tipSure = false, true
  local function requirementBlocked()
    -- The scan the bags use, not a narrower one of its own. A plan or a pattern is read broadly there -- any red
    -- line that is not a non-block -- and answered narrowly here, so the box said yes to exactly the plans the
    -- bags ringed: "Requires Midnight Leatherworking (50)" is no wording the narrow table knows (it holds
    -- "Requires Skill: %s"), and the client's answer on a recipe is never believed because "already known" looks
    -- the same. A toy keeps the narrow read either way, since ringScan takes that branch for it.
    local data = ns.TooltipDump and ns.TooltipDump(link)
    if data and data.lines then tipRead = true end
    if not (data and data.lines) then return false, true end
    local blocked, sure = ringScan(link, data, own)
    tipSure = sure ~= false
    return blocked and true or false, tipSure
  end
  local function engineNo()
    -- The engine's no is evidence only for something worn and wielded in the ordinary sense: real armour or a
    -- weapon. On a quest object, a bag, a toy, a treatise, a shirt or a trinket it can answer about a single
    -- use, an "already known" or a cosmetic, which is not what the ring means; those are decided by the item's
    -- own red requirement line below, never by this answer.
    -- And only once the client has described the piece. Asked about a link whose data has not landed yet it
    -- answers no for things the character plainly wears, and that guess was filed as the verdict: the first
    -- open of a saved box ringed its whole gear -- cloth and leather, weapons, cloaks -- red, and the very same
    -- question after a close and a reopen answered yes. So a piece the client has no name for stays
    -- unanswered, and the ring pass comes back for it once the data has arrived.
    return own and worn and info ~= nil and clientCanUse(link) == false
  end
  -- A consumable -- food, a potion, an elixir -- is ringed for exactly one reason: the level it requires is above
  -- the character who would use it. Food the character can already eat is never ringed, and none of its red
  -- tooltip lines are read for this: they name a single use ("already known", "unique"), not a level.
  local tooLowToUse = classID == Enum.ItemClass.Consumable
                      and minLvl and minLvl > 0 and who and who > 0 and who < minLvl
  -- Worn, or learned and then used: the kinds this ring is for at all. Food, a gem, a reagent, a pet and the
  -- rest are not -- their red lines are about a single use, not about the character.
  local ringable = classID == Enum.ItemClass.Armor or classID == Enum.ItemClass.Weapon
                   or classID == Enum.ItemClass.Recipe or classID == Enum.ItemClass.Miscellaneous
                   or classID == Enum.ItemClass.Permanent or classID == Enum.ItemClass.Glyph
                   or (ns.RedLink and ns.RedLink(link)) or false
  local reqBlocked, reqSure
  local function requirementNo()
    if reqBlocked == nil then reqBlocked, reqSure = requirementBlocked() end
    return reqBlocked
  end
  if tooLowToUse then
    -- The one level a stack of food or a potion can ask for, weighed against the character looking at it.
    v = false
  elseif not ringable then
    -- Food, a gem, a reagent, a pet: red lines here are about a single use (a stack, a level on the stack, "already
    -- collected") and never about wearing, so nothing is decided and nothing is ringed. Food above the character's
    -- level was handled above; a toy the client files as a plain consumable is covered further up by ns.RedLink.
    -- The answer is final: this kind is not judged at all, so the ring pass stops asking about it. Only once
    -- the item is described, though: the level a stack of food asks for comes from the same read, and an item
    -- whose data has not landed is not "no level", it is "not known yet".
    if info ~= nil then v = ns.NotCandidate end
  elseif classID == Enum.ItemClass.Armor and rank and viewerRank and rank > viewerRank then
    -- A type this class never wears, in any era: no level and no client answer changes that.
    v = false
  elseif engineNo() then
    v = false
  elseif not worn and requirementNo() then
    -- A requirement line on a learned or studied thing -- or on an armour piece that is not a worn type, like a
    -- shirt or a trinket: its profession, class or standing, which the client does not weigh. A real worn piece
    -- is left out on purpose -- its own red lines can name a restriction the character has already met (the raw
    -- tooltip keeps such a line, and keeps it red), and the rank, the engine's answer and the level below are
    -- what decide a worn piece everywhere else in this add-on.
    v = false
  elseif not worn and (not tipRead or reqSure == false) then
    -- Nothing to read yet, or a read that did not carry the lines this kind of item is judged by: "nothing
    -- blocks" is not an answer. Remembered as one, it was the whole reason a plan the character cannot learn
    -- stayed unringed in a saved box: the first paint took the empty tooltip as a yes, and every paint after it
    -- read that yes from the cache without ever looking at the tooltip again. Stays nil, and the next paint
    -- asks again.
  elseif minLvl and minLvl > 0 and who and who > 0 and who < minLvl then
    -- The required level, weighed whoever is asking: the engine's yes is about class and proficiency, and a
    -- piece the character is too low for is still a no.
    v = false
  elseif classID == Enum.ItemClass.Armor and rank and viewerRank then
    -- The type is one this class wears, in every era and without a level: that is evidence of its own, and the
    -- one answer the armour rule gives when the client says nothing about the piece.
    v = true
  elseif minLvl and minLvl > 0 and who and who > 0 then
    -- Nothing blocks and the level was actually weighed: that is a yes.
    v = true
  end
  -- The client's yes is never taken. On this client it answers yes for pieces the character plainly cannot wear,
  -- and a yes believed here is a ring that never appears on a piece whose required level had not streamed in
  -- yet -- which is most of a saved box on the first pass.
  -- No level and no engine answer leaves "nothing is known": v stays nil, and the next paint asks again.
  -- A table, not a bare value: a cached nil and an absent key have to stay tellable apart, or a second paint
  -- pays the read again forever.
  --
  -- A final answer is marked loaded for its key, so an arriving item's event leaves it standing the way it
  -- leaves a described live verdict; the one-shot load ask is dropped with it, since nothing is left to wait
  -- for. An unanswered question keeps waiting, so the arrival does ask it again.
  if v ~= nil then
    snapCan[key] = { v = v }
    noteKey(key)
    -- A type-yes from the armour rank is answered before the client has described the piece, and that
    -- answer knows nothing of the level the piece asks for: kept as final, a low-level character's saved
    -- box never asked again once the data landed and showed no ring for a level it could not wear yet.
    -- Only an answer taken on a described item is final; the cold one is dropped and re-asked on arrival.
    loadedAt[key] = (info ~= nil) and true or false
    snapAsked[link] = nil
  else
    snapCan[key] = { at = now }
    noteKey(key)
    loadedAt[key] = nil
  end
  return v
end

local unusableCache = {}
local warboundCache = {}

-- Which items cannot carry the ring at all, kept by item id. The classification (ns.RedLink) is a client read,
-- and for a toy an extra pcall, and it answers about the *item*: one piece can stand under several links -- a
-- copy with other bonus ids, the link a snapshot saved, the link a slot hands over now -- and every one of them
-- paid the read again. The cheap engine of a bags addon asks its question once per item for the same reason.
-- Only a described item is written down: a link the client has not answered for yet would be filed as "no ring"
-- and stay that way, which is a ring missing for the session.
local noRing = {}
local function itemIDOf(link)
  return tonumber((link or ""):match("item:(%d+)"))
end

local function ringableItem(link)
  local id = itemIDOf(link)
  if id then
    local hit = noRing[id]
    if hit then return false end
  end
  local ok = ns.RedLink(link) and true or false
  if id and not ok and select(6, ns.ItemInstant(link)) then noRing[id] = true end
  return ok
end
-- Links the client never answered for. Kept apart from the verdicts: a link here has no verdict, and what
-- is remembered is that asking again is pointless. Without it a cell whose slot the client has no item for
-- (a snapshot record, a pinned ghost) paid a tooltip read on every repaint and never got an answer to keep.
local hopeless = {}
-- How many times a link has been asked about without an answer yet. Beside the caches because it is
-- wiped with them: the same level or reputation change that moves a verdict makes the old count stale.
local retries = {}

-- The list keyLive reads. Every table forgetItem has to search, and every table a write has to index: see the
-- note on idKeys above for why this exists at all.
cacheTables = { unusableCache, warboundCache, hopeless, retries, snapCan, snapAsked, tipPending, tipDump }

-- Everything here answers "what does this item look like right now", so it goes together:
-- a level, a reputation, a rating or a spec change can move any of these verdicts and none
-- of the caches can tell on its own which one it was. This is the only path that clears
-- them, so it is also what keeps them from growing for a whole session.
-- How many verdicts are kept right now. Reported next to the per-open counts, because a cache that is grown
-- and then thrown away looks identical to one that is never filled from the outside.
function ns.UnusableCacheSize()
  local n = 0
  for _ in pairs(unusableCache) do n = n + 1 end
  return n
end

-- Bumped by everything that drops answers wholesale. A cell paints its ring from the answer it already carries
-- and asks again only when this number moved (or when the piece under it did), which is what keeps a warm pass
-- from calling the reader for every visible cell.
ns.VerdictGen = 0
-- The same question, per link, for the answers one item's arriving data drops. Only the cells holding that link
-- ask again; a global bump used to send every cell of both windows back to the reader, so one piece the client
-- described a beat late cost a walk of a full bank snapshot that was still on screen.
ns.VerdictLinkGen = {}
-- One number for all of the above: whether anything at all was dropped since a window last painted. Summing
-- the per-link table would cost more than the pass it spares, and a window that painted every cell under this
-- number can answer "nothing to read" with one compare.
ns.VerdictTick = 0

function ns.VerdictGenFor(link)
  if not link then return 0 end
  return ns.VerdictLinkGen[link] or 0
end

function ns.DropVerdictLink(link)
  if not link then return end
  dropDump(link)
  ns.VerdictLinkGen[link] = (ns.VerdictLinkGen[link] or 0) + 1
  ns.VerdictTick = ns.VerdictTick + 1
end

function ns.ClearUnusableCache()
  ns.VerdictGen = ns.VerdictGen + 1
  ns.VerdictTick = ns.VerdictTick + 1
  wipe(ns.VerdictLinkGen)
  wipe(noRing)
  wipe(unusableCache)
  wipe(warboundCache)
  wipe(retries)
  wipe(hopeless)
  wipe(loadedAt)
  wipe(snapCan)
  wipe(snapAsked)
  wipe(tipPending)
  -- tooltips are not cleared here (see tipDump above); item type facts go because the item's data landing is
  -- when a link answered with no class yet gets its class.
  wipe(itemInstants)
  -- The index describes these tables: a table cleared without it would leave a walk of dead keys in every arriving
  -- item's path. (keyLive would skip them, but only after looking each one up.) The kept tooltips are indexed again.
  wipe(idKeys)
  for link in pairs(tipDump) do noteKey(link) end
  ns.ClearWarboundMeta()
end

local function knownVerdict(link)
  return unusableCache[link]
end

-- The link a cache key belongs to. A snapshot question adds "|class|level|side" to the link, while the link
-- itself carries "|" of its own (colour codes, "|H", "|h", "|r"), so the tail is matched from the end rather
-- than cutting at the first bar.
local function keyLink(key)
  return key:match("^(.-)|[^|]+|[^|]+|[01]$") or key
end

-- The answers that were taken while the client had not described the item. Those are guesses and a load event
-- invalidates them; an answer taken on a described item stands. This is what an unnamed load event drops, and it
-- is the difference between a handful of links asked again and the whole cache. A saved box's type-yes is such
-- a guess too: kept, a class- or level-restricted piece stayed unringed after its data landed.
function ns.DropGuesses()
  local links
  local function drop(tbl, key)
    tbl[key] = nil
    loadedAt[key] = nil
    links = links or {}
    links[keyLink(key)] = true
  end
  for key in pairs(unusableCache) do
    if loadedAt[key] == false then drop(unusableCache, key) end
  end
  for key in pairs(snapCan) do
    if loadedAt[key] == false then drop(snapCan, key) end
  end
  if links then
    -- Only these links' cells are asked again; every other answer is still the answer it was.
    for link in pairs(links) do
      ns.VerdictLinkGen[link] = (ns.VerdictLinkGen[link] or 0) + 1
    end
  end
end

-- Whether the answer for this link is final. A false from the reader can mean two things -- the piece is fine,
-- or the scan had to wait for the next frame -- and only the cache tells them apart. A cell keeps the answer it
-- got only while this says there is one; an answer still in the queue is asked again on the next pass.
function ns.VerdictSettled(link)
  return unusableCache[link] ~= nil
end

-- The settled answer itself, so a ring pass can use it without asking the client again: nil means "not known
-- yet", false means "usable", true means "cannot use". ns.VerdictSettled cannot tell false from nil.
function ns.SettledVerdict(link)
  if not link then return nil end
  return unusableCache[link]
end

local function keepVerdict(link, bad)
  unusableCache[link] = bad
  noteKey(link)
  loadedAt[link] = select(6, ns.ItemInstant(link)) and true or false
end

-- Asking for a verdict costs a tooltip read, and a layout asks for one per cell: a full bank
-- or a vault is hundreds of them inside one script, which is more than the client sits
-- through before it stops the pass with "script ran too long". So a pass only scans while it
-- has time left, the rest of the links wait their turn, and the answer arrives over the next
-- few frames, when the cells that hold those links are painted (see ns.PaintVerdicts).
local queue, queued, armed = {}, {}, false
-- Links whose old answer was dropped for arriving data: their cells are painted whichever way the new answer
-- lands, since a verdict that turned from red to fine has a ring to take down. Read by the drain below.
local stale = {}

local drain

local function askNextFrame(link, bag, slot)
  local e = queued[link]
  if e then
    if bag and not e.bag then e.bag, e.slot = bag, slot end
    return
  end
  e = { link = link, bag = bag, slot = slot }
  queued[link] = e
  queue[#queue + 1] = e
  if not armed then
    armed = true
    C_Timer.After(0, drain)
  end
end

-- A frame's read slice is wide enough for a whole bag of links, which is right for a fill that must arrive
-- in one picture but not for a verdict: one tooltip read is a client call, and after a skill-up a dozen
-- plans are re-read at once. The drain keeps its own, shorter slice so those land over a few frames
-- instead of one hitch; the answers are painted when the queue empties either way.
local DRAIN_SLICE = 0.0015

drain = function()
  armed = false
  ns.ReportEntry()
  -- The queue is what the client's own number sees as the frames after an open: every link it asks for is a
  -- read, and the slices bound how many of them land in one frame.
  local hit, done, hits = false, 0, nil
  local clock = _G.GetTimePreciseSec
  local startedAt = clock and clock() or nil
  while done < #queue and not ns.OutOfTime() do
    done = done + 1
    local e = queue[done]
    local bad
    if e.bag then bad = ns.IsItemUnusable(e.bag, e.slot, e.link)
    else bad = ns.IsLinkUnusable(e.link) end
    -- The links that came back bad are kept, not just the fact that one did: the ring they earn is
    -- drawn on the cells that hold them, and those cells are the whole of what has to paint.
    -- A link whose old answer was dropped for arriving data is painted whatever the new answer is: a verdict that
    -- changed from red to fine has a ring to take down, and one that stayed red is painted where it stands.
    if bad or stale[e.link] then hit = true; hits = hits or {}; hits[e.link] = true end
    stale[e.link] = nil
    queued[e.link] = nil
    if startedAt and (clock() - startedAt) >= DRAIN_SLICE then break end
  end
  if done > 0 then
    local rest = {}
    for i = done + 1, #queue do rest[#rest + 1] = queue[i] end
    queue = rest
  end
  if #queue > 0 then
    armed = true
    C_Timer.After(0, drain)
    return
  end
  if hit then
    -- A verdict that lands after the pass that asked for it changes one thing on one cell: the red ring of
    -- the unusable read. Painting the windows for it -- every cell of the bags and of the bank -- is what a
    -- bank open paid a second time once the queue emptied, a beat after the window was up, and it read as a
    -- second wave of cells arriving. The cells that hold the links are painted instead, and only those.
    if ns.PaintVerdicts then ns.PaintVerdicts(hits)
    elseif ns.RepaintSoon then ns.RepaintSoon() end
  end
end

-- An item the client has not described yet is not a verdict. Right after a login the bags can hold pieces
-- whose data has not streamed in, and GetItemInfoInstant answers nil for them -- and that nil was read as
-- "not equipment", which wrote a "fine" into the cache for the rest of the session. That is why the red
-- ring sometimes did not come at all until the next /reload, by which time the client knew the item: the
-- answer had already been given, and given wrongly, from an ignorance that looked like a fact. So an
-- item with no class is asked for its data and the link comes back a beat later, a few times at most:
-- a link the client never answers for is not a verdict either, and retrying it all session would be a
-- timer that never stops.
local RETRY_DELAY, RETRY_MAX = 1, 5

local function unknownItem(link)
  if select(6, ns.ItemInstant(link)) then return false end
  local id = tonumber((link or ""):match("item:(%d+)"))
  if id and C_Item.RequestLoadItemDataByID then
    pcall(C_Item.RequestLoadItemDataByID, id)
  end
  return true
end

local function retryLater(link, bag, slot)
  local n = (retries[link] or 0) + 1
  retries[link] = n
  noteKey(link)
  if n > RETRY_MAX then
    -- A plan is never written off: its tooltip is the only evidence there is, and a read that came back without
    -- the plan's own lines is not "the character can learn it". It stops asking until the next paint asks once.
    if select(6, ns.ItemInstant(link)) == Enum.ItemClass.Recipe then return end
    -- Asked as often as it is worth asking: the next paint must not pay another read for it.
    hopeless[link] = true
    noteKey(link)
    return
  end
  C_Timer.After(RETRY_DELAY, function() askNextFrame(link, bag, slot) end)
end

-- The client's own answer, when it has one: whether this character can use the item at all -- its level,
-- class, proficiency, profession and reputation in one call. C_PlayerInfo.CanUseItem is the modern name
-- (10.0.5+, and the 12.1 engine Forever runs has it too); C_Item.IsUsableItem and the bare global are the
-- older ones, and the global went away in 12.1.5. nil means no client API could answer, which is not a
-- verdict either way.
function clientCanUse(link)
  local id = tonumber((link or ""):match("item:(%d+)"))
  if not id then return nil end
  local info = _G.C_PlayerInfo
  local yes
  -- Only a real boolean is an answer. These calls return nil for an item whose data has not landed yet --
  -- which is most of a saved box on the first pass -- and reading that nil as `== true` turned "the client
  -- does not know this id" into "the client says no", ringing shirts and trinkets that were never refused.
  if info and info.CanUseItem then
    local ok, can = pcall(info.CanUseItem, id)
    if ok and type(can) == "boolean" then yes = can end
  elseif C_Item and C_Item.IsUsableItem then
    local ok, can = pcall(C_Item.IsUsableItem, link)
    if ok and type(can) == "boolean" then yes = can end
  elseif _G.IsUsableItem then
    local ok, can = pcall(_G.IsUsableItem, link)
    if ok and type(can) == "boolean" then yes = can end
  end
  return yes
end

-- The same yes/no for the character who is logged in, for the capture to write down: a snapshot is taken
-- while its character is the player, so this is the one moment the client can say what that character can
-- wear. Asked per item, no tooltip scan, and nil stays nil -- an item the client has not described yet is
-- not a verdict and must not be filed as one.
ns.ClientCanUse = clientCanUse

-- Red lines an item says for reasons that are not "you cannot wear this now". Everything else red is a
-- block, in whatever words the client chooses: the sentences a requirement is written in are the part of
-- a tooltip every patch rewrites, and a list of the ones we know is a list that is always one patch
-- behind -- which is how a piece that plainly says "requires" in red keeps its quality colour. So the few
-- red lines that mean something else are named and the rest are taken at their colour.
local notBlocking
local function nonBlocking()
  if notBlocking then return notBlocking end
  notBlocking = {}
  -- Read by name, not by value: a nil in a table constructor ends ipairs at that hole, so one missing
  -- global in one locale would silently drop every name after it.
  -- The CANNOT_UNEQUIP_ family is one meaning in several situations: combat, a keystone run, an arena, a rated
  -- battleground, Torghast. The client writes it in red on every piece the player could change, and it is never
  -- about wearing: a keystone ring read it as "cannot use" and painted a whole bag red, profession gear first.
  for _, key in ipairs({ "ITEM_SCRAPABLE_NOT", "CANNOT_UNEQUIP_COMBAT", "CANNOT_UNEQUIP_MYTHIC_PLUS",
                         "CANNOT_UNEQUIP_ARENA", "CANNOT_UNEQUIP_RATED_BATTLEGROUND", "CANNOT_UNEQUIP_TORGHAST",
                         "CANNOT_UNEQUIP_ERR", "ITEM_DISENCHANT_NOT_DISENCHANTABLE",
                         "ITEM_CANT_BE_DISENCHANTED", "ITEM_UNIQUE", "ITEM_UNIQUE_EQUIPPED",
                         "ITEM_ALREADY_KNOWN", "ITEM_CANT_BE_REFUNDED", "ITEM_WONT_BE_TRADABLE" }) do
    local g = _G[key]
    if type(g) == "string" and g ~= "" then
      notBlocking[g] = true
      notBlocking[(g:gsub("%s+$", ""))] = true
      notBlocking[(g:gsub("^%s+", ""))] = true
    end
  end
  return notBlocking
end

-- The effect lines: "Equip:", "Use:", "Chance on hit:", a set or socket bonus. They are printed in red while
-- the effect does not apply to this character -- a cloak whose attunement is for another specialization, a set
-- bonus that is not active yet -- and none of that is "you cannot wear this". Matched by prefix and in the
-- client's own wording, because the rest of the line is the effect's own text.
local notBlockingPrefix
local function nonBlockingPrefixes()
  if notBlockingPrefix then return notBlockingPrefix end
  notBlockingPrefix = {}
  for _, key in ipairs({ "ITEM_SPELL_TRIGGER_ONEQUIP", "ITEM_SPELL_TRIGGER_ONUSE", "ITEM_SPELL_TRIGGER_ONPROC",
                         "ITEM_SET_BONUS", "ITEM_SET_BONUS_GRAY", "ITEM_SOCKET_BONUS" }) do
    local g = _G[key]
    if type(g) == "string" then
      local p = (g:match("^(.-)%%") or g):gsub("%s+$", ""):lower()
      if #p >= 4 then notBlockingPrefix[#notBlockingPrefix + 1] = p end
    end
  end
  -- The enchant already on the piece: "Enchanted: Rune of Sanguination" and "Enchantment Requires Runeforging
  -- (1)" are the client marking an enchant it thinks the piece's owner cannot use, and they describe the
  -- piece's past, not the reader -- a runeforged sword the client says this character can carry was rung red
  -- for them, in the bags and not in a saved box, so the two readers disagreed too. Every global whose name
  -- says ENCHANT and whose value is a format is read: the constant names are the same in every language and
  -- the words inside them are the client's own.
  for k, v in pairs(_G) do
    if type(k) == "string" and k:find("ENCHANT", 1, true)
       and type(v) == "string" and v:find("%", 1, true) then
      local p = (v:match("^(.-)%%") or v):gsub("%s+$", ""):lower()
      if #p >= 4 then notBlockingPrefix[#notBlockingPrefix + 1] = p end
    end
  end
  return notBlockingPrefix
end

local function isNonBlocking(txt)
  local skip = nonBlocking()
  if skip[txt] then return true end
  local low = txt:lower()
  for _, p in ipairs(nonBlockingPrefixes()) do
    if low:find(p, 1, true) == 1 then return true end
  end
  return false
end

-- The broad read: any red line that is not one of the named non-blocks. It is deliberately independent of
-- how a requirement is phrased, and it runs on every item rather than only on the classes that usually
-- carry one -- a restriction is the item's own business, not its class's.
local function redBlocked(data)
  for _, line in ipairs(data.lines) do
    if line.leftColor == nil and TooltipUtil and TooltipUtil.SurfaceArgs then
      TooltipUtil.SurfaceArgs(line)
    end
    if not (levelMet(line.leftText) or levelMet(line.rightText)) then
      -- A red line with no words on it blocks nothing: the client draws such a line as a blank separator, and
      -- taken at its colour it rang whatever carried it (see the same guard in scanRequirements).
      local lt, rt = line.leftText or "", line.rightText or ""
      if lt ~= "" and lineRed(line.leftColor) and not isNonBlocking(lt) then return true end
      if rt ~= "" and lineRed(line.rightColor) and not isNonBlocking(rt) then return true end
    end
  end
  return false
end

-- A plan or a pattern is studied, not worn, so its ring answers one question: can this character learn it.
-- The profession and the skill level it asks for, a class, a reputation, a specialization, a level not yet
-- reached -- and nothing about the piece the plan makes. That last one is not a detail: a blacksmithing plan
-- for boots prints the crafted slot in red ("Feet") on a character who has the profession and the skill, and
-- read as a reason it rang plans that could be learned perfectly well.
-- The profession line is the client's own wording -- "Requires Midnight Leatherworking (50)", or the older
-- "Requires Skill: %s" -- so the test is not the rest of the sentence but its first word: the client's word
-- for "requires", taken off the same globals, which is the same word in every language.
local reqLead
local function requirementLead()
  if reqLead ~= nil then return reqLead end
  reqLead = ""
  for _, key in ipairs({ "ITEM_REQ_SKILL", "ITEM_MIN_SKILL", "ITEM_REQ_REPUTATION", "ITEM_MIN_LEVEL" }) do
    local g = _G[key]
    if type(g) == "string" then
      local w = (g:match("^(.-)%%") or g):match("^%s*(%S+)")
      if w then
        w = w:gsub("[%p%s]+$", ""):lower()
        if #w >= 4 then reqLead = w; break end
      end
    end
  end
  return reqLead
end

-- The item a recipe makes is printed inside the recipe's own tooltip, in a nested block: its slot, its
-- required level and its own restriction are the made piece's business, not the recipe's. Read as the
-- recipe's lines they ring a plan the character can learn -- a plan for boots whose product is above the
-- character's level, a plan whose product is class-restricted. The block runs from the NestedBlock line to
-- the recipe's own learn line, as the client orders them; on a client without either type nothing is cut.
local function nestedLines(lines)
  local types = Enum and Enum.TooltipDataLineType
  if not (types and types.NestedBlock) then return nil, nil end
  local first
  for i = 1, #lines do
    if lines[i].type == types.NestedBlock then first = i; break end
  end
  if not first then return nil, nil end
  local learn = types.ItemSpellTriggerLearn
  local last = #lines
  if learn then
    for i = #lines, first + 1, -1 do
      if lines[i].type == learn then last = i - 1; break end
    end
  end
  return first, last
end

-- The professions this character has, with the skill in each: a plan's requirement names a skill line, and
-- the number is weighed against the character's own. Read on every ask, because a skill-up moves the
-- number, and a verdict kept from before the skill-up would keep the ring past the skill. The skill line
-- is per expansion: the eleventh return of GetProfessionInfo is its full name with the expansion
-- ("Midnight Blacksmithing", "Dragon Isles Blacksmithing"), while the first is the base name; both are
-- kept so a requirement naming an expansion is weighed against that expansion's own line alone.
local function professions()
  local get, info = _G.GetProfessions, _G.GetProfessionInfo
  if not (get and info) then return nil end
  local out = {}
  for _, idx in pairs({ get() }) do
    local name, _, skill, _, _, _, _, _, _, _, line = info(idx)
    local tier = type(line) == "string" and line ~= "" and line or nil
    local full = tier or name
    if full and full ~= "" and skill then
      out[#out + 1] = { name = full, base = name, tier = tier ~= nil, skill = skill }
    end
  end
  return out
end

-- The words the client wraps a profession requirement line in, so the part left before the profession's
-- own word can be told from the line's own wording. Read from the same format globals skillNeed uses.
local function skillFormatWords()
  local wrap = {}
  local function add(s)
    if type(s) ~= "string" or s == "" then return end
    for w in s:gsub("%%%a", " "):lower():gmatch("[^%s%p%d]+") do wrap[w] = true end
  end
  add(_G.ITEM_MIN_SKILL)
  add(_G.ITEM_REQ_SKILL)
  local lead = requirementLead()
  if lead ~= "" then wrap[lead] = true end
  return wrap
end

-- Whether the skill line the line names is one of the character's, and at what skill. True when the skill
-- the line asks for is met, false when it is not -- or when the line names a profession the character has
-- never learned -- and nil when the client cannot say. A skill line is per expansion ("Midnight
-- Blacksmithing", "Dragon Isles Blacksmithing"), so the name is matched in full against one alternative
-- of the line: when only the client's own wording and the profession's base name are left, the line asks
-- for the profession without naming an expansion; any other word is an expansion's name, and only that
-- expansion's own line carries it. A line may offer two faction variants separated by a slash. The
-- client's wording is read from its own globals, so the rule holds in every language.
local function professionMet(txt, need)
  local list = professions()
  if not list then return nil end
  local low = txt:lower()
  local wrap = skillFormatWords()
  -- Whether an alternative is the client's wording plus this name alone: a leftover word is an
  -- expansion's name, which the name itself has to carry to match.
  local function fits(alt, name)
    local s, e = alt:find(name, 1, true)
    if not s then return false end
    local rest = alt:sub(1, s - 1) .. " " .. alt:sub(e + 1)
    for w in rest:gmatch("[^%s%p%d]+") do
      if not wrap[w] then return false end
    end
    return true
  end
  for alt in (low .. "/"):gmatch("([^/]*)/") do
    for _, p in ipairs(list) do
      local tier, base = p.name:lower(), (p.base or ""):lower()
      if tier ~= "" and fits(alt, tier) then return p.skill >= need end
      if base ~= "" and base ~= tier and fits(alt, base) then return p.skill >= need end
      -- A client that did not give the expansion name separately may still print one in the first return
      -- ("Midnight Blacksmithing"): its own word is tried as the base name, under the same rule.
      if not p.tier then
        local tail = tier:match("(%S+)$")
        if tail and #tail >= 3 and tail ~= tier and fits(alt, tail) then return p.skill >= need end
      end
    end
  end
  return false
end

-- The skill a profession requirement line asks for, or nil when the line is not one. The wording comes from
-- the client's format global, in whatever language: the two values are the profession's name and the
-- number, and the words around them are not repeated here.
local skillFormats
local function skillNeed(txt)
  if not skillFormats then
    skillFormats = {}
    local function escape(s)
      return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", function(c) return "%" .. c end))
    end
    for _, key in ipairs({ "ITEM_MIN_SKILL", "ITEM_REQ_SKILL" }) do
      local g = _G[key]
      if type(g) == "string" and g ~= "" then
        local s = escape(g)
        s = s:gsub("%%%%s", function() return "(.+)" end)
        s = s:gsub("%%%%d", function() return "(%d+)" end)
        s = s:gsub("%s", "%%s+")
        skillFormats[#skillFormats + 1] = "^" .. s .. "$"
      end
    end
  end
  for _, pat in ipairs(skillFormats) do
    local a, b = txt:match(pat)
    if a then
      -- A wording that names the profession and asks for no number still says "this profession", so 0 is
      -- returned: the character has it or does not, and the skill cannot be short of nothing.
      local n = tonumber(a) or tonumber(b)
      return n or 0
    end
  end
  -- A locale without the global, or a wording that moved: a requirement line with a number in parentheses
  -- still says a skill, and it is better read than left at its colour.
  local lead = requirementLead()
  if lead ~= "" and txt:lower():find(lead, 1, true) == 1 then
    return tonumber(txt:match("%((%d+)%)"))
  end
  return nil
end

-- A plan or a pattern is studied, not worn, so its ring answers one question: can this character learn it.
-- The profession and the skill it asks for, a class, a standing, a level not yet reached -- and nothing about
-- the piece the plan makes. The made piece used to be read as part of the plan; its block is now cut, and a
-- profession the character meets is weighed rather than taken at the colour the raw data keeps red.
local function recipeBlocked(data, own)
  if not (data and data.lines) then return false, false end
  local lines = data.lines
  local skipFirst, skipLast = nestedLines(lines)
  -- Any lines at all mean the plan's tooltip was read: an empty read is handled above and never decides, and
  -- a tooltip still assembling is reported by ns.TooltipDump itself. The learn line, the block of the piece it
  -- makes and a requirement of its own all live in these lines.
  local sure = #lines > 0
  for i = 1, #lines do
    local line = lines[i]
    -- The piece the plan makes is shown inside the plan's own tooltip: its lines are not the plan's.
    if not (skipFirst and i >= skipFirst and i <= skipLast) then
      if line.leftColor == nil and TooltipUtil and TooltipUtil.SurfaceArgs then
        pcall(TooltipUtil.SurfaceArgs, line)
      end
      local lt, rt = line.leftText or "", line.rightText or ""
      local txt = lt ~= "" and lt or rt
      if txt ~= "" and not isNonBlocking(txt)
         and (lineRed(line.leftColor) or lineRed(line.rightColor)) then
        local need = skillNeed(txt)
        if need then
          -- A profession the character meets is written red in the raw data all the same -- the default
          -- tooltip hides the line, the data keeps it. The skill number is what decides; only an unmet one
          -- is a reason. A record read for another character has no professions to weigh (the client can
          -- only speak about the character logged in), so its old read stands.
          if own == false or professionMet(txt, need) ~= true then return true end
        else
          local lvl = levelNeed(txt)
          if lvl and not levelMet(txt) then return true end
        end
        -- Anything else red -- a standing, a class, a specialization -- is not read here: a plan that asks
        -- for one cannot have been bought without it, and the line is not a skill this client can weigh.
        -- Reading it at its colour is what rang plans the character could learn.
      end
    end
  end
  return false, sure
end

-- The engine's own answer for the character logged in, used only where it can be trusted to mean "cannot
-- wear": a piece of armour or a weapon. A false there is a requirement this character does not meet -- level,
-- class or proficiency -- and it is language-independent, so it is the one verdict that does not depend on how
-- a tooltip phrases a restriction. It is never used as a yes (a yes on this engine once closed the question
-- for pieces the character plainly could not wear, which is what took the ring off every bag at once); a
-- false is added to what the item's data already said. Everything else is decided by its red requirement line.
local function engineCannotWear(link)
  local _, _, _, _, _, classID, subID = ns.ItemInstant(link)
  -- Only a worn or wielded piece in the ordinary sense: real armour or a weapon. A quest object, a bag, a toy,
  -- a treatise or a recipe can get a no from this engine for reasons that are not "you cannot wear it" -- a
  -- single use, an "already known", a profession the character does not have -- and so can a shirt, a tabard or
  -- a trinket, whose armour type the rank table does not name. Those are read from the item's own requirement
  -- line instead. A weapon or a piece of real armour has no such alternative reading: the no there is a class,
  -- proficiency or level this character does not meet.
  local worn = classID == Enum.ItemClass.Weapon
               or (classID == Enum.ItemClass.Armor
                   and (ARMOUR_RANK[subID] ~= nil or subID == SHIELD_SUB))
  if not worn then return false end
  return clientCanUse(link) == false
end

-- Profession equipment names the profession it asks for in the type line itself, and the client prints that
-- line red while the character lacks it: "Tailoring Tool" says nothing of the wording the scans below know,
-- and its type is only the last word ("Tool"), so the slot compare and the prefix list both walked past it --
-- a tailoring tool was the one piece of a box that never took the ring, in the bags and in another
-- character's snapshot alike. The slot is the giveaway: on a profession slot a red line has one meaning.
-- The slot, or the class the client files it under when the slot comes back empty: a profession tool is
-- "PROFESSION_TOOL" in one read and class 19 in another, and either one says the same thing.
local function professionGear(equipLoc, classID)
  if classID and Enum.ItemClass.Profession and classID == Enum.ItemClass.Profession then return true end
  return type(equipLoc) == "string" and equipLoc:find("PROFESSION", 1, true) ~= nil
end

local function scanRequirements(link, data)
  local _, _, subType, equipLoc, _, classID = ns.ItemInstant(link)
  -- The slot's own name, and only when it has one. "INVTYPE_NON_EQUIP_IGNORE" -- the slot of everything that is
  -- not equipment -- is labelled by the client with an empty string, and an empty name matched the empty left text
  -- of a red line that carries no words at all: a treasure's tooltip ends with a red line of that shape, and the
  -- compare rang the item as unwearable while its tooltip showed nothing red anywhere (Burbling Blob of Paint).
  local slotName = (equipLoc and equipLoc ~= "" and _G[equipLoc]) or nil
  if slotName == "" then slotName = nil end
  local byProfession = professionGear(equipLoc, classID)
  local prefixes = requirementPrefixes()
  for _, line in ipairs(data.lines) do
    if line.leftColor == nil and TooltipUtil and TooltipUtil.SurfaceArgs then
      TooltipUtil.SurfaceArgs(line)
    end
    local txt = line.leftText or ""
    -- A requirement line whose number the character has already passed is not a block, whatever colour the
    -- data carries. Everything else is read as before.
    if not (levelMet(txt) or levelMet(line.rightText)) then
      if slotName and txt ~= "" and txt == slotName and (lineRed(line.leftColor) or lineRed(line.rightColor)) then
        return true
      end
      if lineRed(line.rightColor) and typeMatch(line.rightText, subType) then return true end
      -- The profession line, before any wording: a red type line on a profession slot is the profession the
      -- slot needs, however the client words it. A line about this moment is not a profession, though: the
      -- keystone, arena and Torghast lock read in red on every piece, and taken here they rang profession gear
      -- all by itself.
      if byProfession and txt ~= "" and not isNonBlocking(txt)
         and (lineRed(line.leftColor) or lineRed(line.rightColor)) then return true end
      if lineRed(line.leftColor) then
        if subType and txt == subType then return true end
        local low = txt:lower()
        for _, pref in ipairs(prefixes) do
          if low:find(pref, 1, true) == 1 then return true end
        end
      end
    end
  end
  return false
end

-- Which red lines decide the ring for this link. Real armour and weapons keep the broad read (a red slot or
-- subtype line is a real block); everything else that can carry the ring -- a shirt, a trinket, a glyph, a toy,
-- a treatise -- is read for a requirement only, because "unique", "already known" and a cosmetic's own red
-- lines are red too and are not a wear requirement. requirementOnly is declared below and reached through this
-- forward local, since the reader here is defined before it.
local requirementOnly
function ringScan(link, data, own)
  -- A plan is learned, not worn: its own rule, and it never asks about the piece the plan makes. Its second
  -- answer says the read could decide at all; a read without the plan's own lines decides nothing.
  if select(6, ns.ItemInstant(link)) == Enum.ItemClass.Recipe then
    local blocked, sure = recipeBlocked(data, own)
    return blocked and true or false, sure
  end
  if scanRequirements(link, data) then return true, true end
  if ns.ScanLink(link) then return redBlocked(data) and true or false, true end
  return requirementOnly(link, data) and true or false, true
end

-- The verdict a capture writes down, for the character whose bags are being read: the same item data, read
-- off the slot the piece stands in, and nil when the answer would be a guess -- out of time, an item the
-- client has not described yet, a slot with no tooltip behind it. A record written with nil is rebuilt on the
-- next capture, which is how an old save fills itself in instead of being read for a verdict it never had.
function ns.CaptureCanUse(bag, slot, link)
  if not link then return nil end
  local hit = knownVerdict(link)
  if hit ~= nil then return hit end
  if hopeless[link] then return nil end
  if unknownItem(link) then return nil end
  -- A no the engine can give without any tooltip is written down as it stands: that is the answer a record
  -- saved on the character's own visit should carry, and waiting for a tooltip only left the field nil.
  if engineCannotWear(link) then keepVerdict(link, true); return true end
  if ns.OutOfTime() then return nil end
  local data = (bag and C_TooltipInfo and C_TooltipInfo.GetBagItem) and ns.TooltipDump(link, bag, slot) or nil
  if not (data and data.lines) then return nil end
  local bad, sure = ringScan(link, data, true)
  if sure == false then return nil end
  keepVerdict(link, bad)
  return bad
end

-- A piece the ring is not meant for can still answer no, but only on a requirement: a red line naming a level,
-- a class or a profession this character has not reached. "Unique", "already known" and an effect line never
-- decide it here, and neither does the engine -- a consumable's no can be about a stack or a use, not about the
-- character. This is what lets a toy the client files as a plain consumable (class 0) get its ring.
local skillPrefixes
local function nonLevelPrefixes()
  if skillPrefixes then return skillPrefixes end
  skillPrefixes = {}
  -- A profession, a class, a specialization, a reputation: the requirements that are about this character in a
  -- way no level answers. A red level line is left out on purpose -- a stack of food says one, and the ring is
  -- not for a single use -- and so is every line that is not a requirement at all.
  for _, key in ipairs({ "ITEM_REQ_SKILL", "ITEM_MIN_SKILL", "ITEM_CLASSES_ALLOWED", "ITEM_REQ_REPUTATION",
                         "ITEM_REQ_SPECIALIZATION", "ITEM_REQ_ARENA_RATING" }) do
    local g = _G[key]
    if type(g) == "string" then
      local p = (g:match("^(.-)%%") or g):gsub("%s+$", ""):lower()
      if #p >= 4 then skillPrefixes[#skillPrefixes + 1] = p end
    end
  end
  return skillPrefixes
end

requirementOnly = function(link, data)
  if not (data and data.lines) then return false end
  local prefixes = nonLevelPrefixes()
  -- The profession line of profession gear is a requirement without the wording of one: see scanRequirements.
  local _, _, _, pEquipLoc, _, pClassID = ns.ItemInstant(link)
  local byProfession = professionGear(pEquipLoc, pClassID)
  for _, line in ipairs(data.lines) do
    if line.leftColor == nil and TooltipUtil and TooltipUtil.SurfaceArgs then
      pcall(TooltipUtil.SurfaceArgs, line)
    end
    local txt = line.leftText or ""
    if txt ~= "" and lineRed(line.leftColor) then
      local low = txt:lower()
      for _, pref in ipairs(prefixes) do
        if low:find(pref, 1, true) == 1 then return true end
      end
    end
    if byProfession and txt ~= "" and not isNonBlocking(txt)
       and (lineRed(line.leftColor) or lineRed(line.rightColor)) then return true end
  end
  return false
end

function ns.IsItemUnusable(bag, slot, link)
  if not link then return false end
  -- The kept answer comes first, before the item is classified: the classification is a client read
  -- (ns.RedLink asks C_Item.GetItemInfoInstant, and a toy costs an extra pcall), and it ran on every cell of
  -- every pass even when the answer had been known for the whole session. Reading the cache first is what
  -- 12.4 did, and it is the reason a warm open there paid nothing for the ring.
  local hit = knownVerdict(link)
  if hit ~= nil then
    return hit
  end
  if hopeless[link] then return false end
  -- Only a piece that can carry the ring in the first place. A battle pet, a stack of food or a gem prints red
  -- lines about a single use ("already collected", "unique") and those are not "you cannot wear this" -- and
  -- because the verdict is cached, such a line used to ring the pet on arrival and on every move.
  if not ringableItem(link) then
    if unknownItem(link) then return false end
    -- A material, a gem, a bag, a quest object: no red line about a class or a profession can change what the
    -- player does with it, so its tooltip is never read. A bank of reagents used to pay one read per stack for
    -- an answer that is always no. A consumable keeps its read: the client files some toys as plain consumables,
    -- and a class or profession line on a use-item is a real block.
    if select(6, ns.ItemInstant(link)) ~= Enum.ItemClass.Consumable then
      keepVerdict(link, false)
      return false
    end
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return false end
    local data = ns.TooltipDump(link, bag, slot)
    -- No lines is not "answered": but it is also not worth a read on every repaint, and the event that fills the
    -- item in clears this cache anyway.
    local bad = requirementOnly(link, data)
    keepVerdict(link, bad)
    return bad
  end
  if unknownItem(link) then retryLater(link, bag, slot); return false end
  -- The engine's no comes first, before any tooltip exists: it needs only the item id, and the beat after a
  -- login is exactly when the tooltip is empty -- the requirement lines had not streamed in, the scan found
  -- nothing to complain about, and that "fine" was then kept for the session, which is the ring that only
  -- appeared once the player moved the piece. It is read as a no only: a yes on this engine has been wrong
  -- about pieces the character plainly cannot wear, so a yes decides nothing and the item's own data keeps
  -- the last word below.
  if engineCannotWear(link) then
    keepVerdict(link, true)
    return true
  end
  -- Everything past this point is the tooltip, and only gear and recipes may be judged by it. A treatise or a
  -- toy is answered by the client above; its "unique"/"already known" lines are not a wear requirement.
  if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return false end
  if ns.OutOfTime() then
    askNextFrame(link, bag, slot)
    return false
  end
  local data = ns.TooltipDump(link, bag, slot)
  -- No tooltip is not "usable" either: the read can come back empty while the client is still filling
  -- in the item, and a bare false here left the cell without its ring and nothing to paint it later.
  if not (data and data.lines) then
    retryLater(link, bag, slot); return false
  end
  -- The wording of a requirement is not something to depend on, so the broad read has the last word: the
  -- precise one still runs first for the cases it knows, and anything it does not recognise but the item
  -- prints in red counts as a block.
  local bad, sure = ringScan(link, data, true)
  if sure == false then retryLater(link, bag, slot); return false end
  keepVerdict(link, bad)
  return bad
end

-- The requirement scan alone, for a record that belongs to another character: those lines speak about
-- whoever reads them, so they answer for its owner too.
function ns.RequirementBlocked(link)
  if not link then return false end
  if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return false end
  return requirementOnly(link, ns.TooltipDump(link))
end

function ns.IsLinkUnusable(link)
  if not link then return false end
  -- Same order as the bag read, and for the same reason: the kept answer before anything that classifies the
  -- item, or every cell pays a client read for an answer it already has.
  local hit = knownVerdict(link)
  if hit ~= nil then return hit end
  if hopeless[link] then return false end
  if not ringableItem(link) then
    if unknownItem(link) then return false end
    -- Same rule as the bag read: only a consumable is worth a tooltip here. See ns.IsItemUnusable.
    if select(6, ns.ItemInstant(link)) ~= Enum.ItemClass.Consumable then
      keepVerdict(link, false)
      return false
    end
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return false end
    local bad = requirementOnly(link, ns.TooltipDump(link))
    keepVerdict(link, bad)
    return bad
  end
  if unknownItem(link) then retryLater(link); return false end
  -- Same rule as the bag read: see IsItemUnusable, engine's no first and no tooltip needed for it. A link is
  -- asked about for cells with no slot behind them, and the requirement lines live in its tooltip data too.
  if engineCannotWear(link) then keepVerdict(link, true); return true end
  if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return false end
  if ns.OutOfTime() then askNextFrame(link); return false end
  local data = ns.TooltipDump(link)
  if not (data and data.lines) then retryLater(link); return false end
  local bad, sure = ringScan(link, data, true)
  if sure == false then retryLater(link); return false end
  keepVerdict(link, bad)
  return bad
end

local wbLines
local function warboundLines()
  if wbLines then return wbLines end
  wbLines = {}
  for _, name in ipairs({ "ITEM_ACCOUNTBOUND_UNTIL_EQUIP", "ITEM_BIND_TO_ACCOUNT_UNTIL_EQUIP",
                          "ITEM_BNETACCOUNTBOUND_UNTIL_EQUIP", "ITEM_ACCOUNTBOUND",
                          "ITEM_BNETACCOUNTBOUND" }) do
    local g = _G[name]
    if type(g) == "string" and g ~= "" then wbLines[g:lower()] = true end
  end
  return wbLines
end

local function plainText(txt)
  if not txt then return nil end
  txt = txt:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  return txt:gsub("^%s+", ""):gsub("%s+$", ""):lower()
end

function ns.WarboundTooltip(data)
  if not (data and data.lines) then return false end
  local want = warboundLines()
  if not next(want) then return false end
  for _, line in ipairs(data.lines) do
    if line.leftText == nil and TooltipUtil and TooltipUtil.SurfaceArgs then
      TooltipUtil.SurfaceArgs(line)
    end
    local txt = plainText(line.leftText)
    if txt and want[txt] then return true end
  end
  return false
end

local ACCOUNT_BINDS
local function accountBinds()
  if ACCOUNT_BINDS then return ACCOUNT_BINDS end
  ACCOUNT_BINDS = {}
  local E = Enum and Enum.ItemBind
  if E then
    for _, key in ipairs({ "ToWoWAccount", "ToBnetAccount", "ToBnetAccountUntilEquipped",
                           "ToWoWAccountUntilEquipped" }) do
      if E[key] then ACCOUNT_BINDS[E[key]] = true end
    end
  end
  return ACCOUNT_BINDS
end

function ns.IsLinkWarbound(link)
  -- Forever retires the account-bound marker with the rest of the warband UI.
  if ns.IsForever then return false end
  if not link then return false end
  local hit = warboundCache[link]
  if hit ~= nil then return hit end
  local bad = false
  if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
    bad = ns.WarboundTooltip(ns.TooltipDump(link))
  end
  local bindType = select(14, C_Item.GetItemInfo(link))
  if not bad and bindType and accountBinds()[bindType] then bad = true end
  if bad or bindType then warboundCache[link] = bad; noteKey(link) end
  return bad
end
-- Item data arrives after the first paint. A cell drawn before the client has described the piece cannot be
-- answered for -- no type, no slot, no required level -- so it draws without its ring, and nothing used to ask
-- for it again: the ring appeared on a freshly looted item (its data was already there) and vanished after a
-- reload, where the grid was painted first and the data landed behind it. The arrival is what lets that link be
-- answered at last, so its saved answers are dropped and asked again.
--
-- Only that link's, though. A whole-cache wipe here is what a pointer moving across the bags showed as a
-- flicker: a login's worth of arrivals landed one after another, each one dropped every verdict in the addon,
-- and the repaint that followed painted cells whose answers were being computed again -- no ring for a beat, then
-- the answer lands and the ring is back. One item's data says nothing about another item's verdict.

-- The links whose answers this one item's data can change, with those answers dropped. Nothing else is touched:
-- a cell on the other side of the window keeps the verdict it had.
--
-- The keys are read from idKeys, not from the tables. The walk this used to do went over every key in every cache
-- ("does this key name this item id") and then scanned the snapshot table once per link found. A few hundred
-- links are left behind by a visit to the bank, and one bag open fires about forty-five load events, so it was
-- a tax on every open that began only after the bank had been opened once and never went away. The set it
-- reads now is the same set the scan would have found: it is built at the one place a key is written (noteKey),
-- and the id is read out of the key whole, so ids that prefix one another cannot be confused.
-- The link a cache key belongs to: a snapshot question is the link with "|class|level|side" on its end, and
-- the link itself carries "|" of its own (colour codes, "|H", "|h", "|r"). Cutting at the first bar chopped
-- the colour and the name off a full hyperlink, so the fragment matched no key and no cell: the arriving
-- item's answer was never dropped and its cell never asked again -- a class-restricted cloth piece read
-- "yes" while the data was cold and stayed unringed until the box was closed and opened.
local function baseKey(key)
  return key:match("^(.-)|[^|]+|[^|]+|[01]$") or key
end

-- One shared answer for an arrival that drops nothing: most load events name an item whose answers are
-- already final, and building a fresh table for each was pure garbage.
local NO_LINKS = {}

-- A skill-up can only move the verdict of a plan or a piece of profession gear: their tooltip scan weighs
-- the character's professions, while a worn piece's answer hangs on level, class and item data instead.
-- Dropping every verdict on SKILL_LINES_CHANGED was what made one craft skill-up re-read the whole bags.
local function skillDependent(link)
  if not link then return false end
  local _, _, _, equipLoc, _, classID = ns.ItemInstant(link)
  if classID == Enum.ItemClass.Recipe then return true end
  return professionGear(equipLoc, classID)
end

function ns.DropSkillVerdicts()
  local links, seen = nil, {}
  local function dropIndex(key)
    local id = itemIDOf(baseKey(key))
    if not id then return end
    local set = idKeys[tostring(id)]
    if set then
      set[key] = nil
      if not next(set) then idKeys[tostring(id)] = nil end
    end
  end
  for key in pairs(unusableCache) do
    if skillDependent(key) then
      unusableCache[key], loadedAt[key] = nil, nil
      dropIndex(key)
      links = links or {}
      links[key] = true
      seen[key] = true
    end
  end
  for key in pairs(snapCan) do
    local l = baseKey(key)
    if l then
      local dep = seen[l]
      if dep == nil then dep = skillDependent(l); seen[l] = dep end
      if dep then
        snapCan[key] = nil
        dropIndex(key)
        links = links or {}
        links[l] = true
      end
    end
  end
  if not links then return nil end
  for l in pairs(links) do
    hopeless[l], retries[l], snapAsked[l], loadedAt[l] = nil, nil, nil, nil
    dropIndex(l)
    ns.VerdictLinkGen[l] = (ns.VerdictLinkGen[l] or 0) + 1
    ns.VerdictTick = ns.VerdictTick + 1
  end
  return links
end

-- The answers a skill-up dropped are read through the same queue as the ones an item's arriving data
-- moves: the queue is sliced to the frame's time budget and repaints the cells only when the new answers
-- are in. Painting the dropped links the moment the skill moved read dozens of tooltips inside one frame,
-- ran out of time halfway through, and left the unanswered ones showing the old ring until the next ask.
-- A link whose old answer was red is marked stale so its cell is repainted when the new answer is fine.
function ns.QueueVerdictLinks(links)
  if not links then return end
  for l in pairs(links) do
    stale[l] = true
    askNextFrame(l)
  end
end

local function forgetItem(id)
  if not id then return nil end
  -- Built only when a key still waiting on the arrival names a link: the all-loaded case, which is the
  -- bulk of a craft or bag open, needs neither table.
  local links, seen
  local set = idKeys[tostring(id)]
  if set then
    local dead
    for key in pairs(set) do
      local la = loadedAt[key]
      -- An answer taken on a described item is final, and a load event naming it is not news: it is usually
      -- the load our own read asked for, arriving a beat later. Such a key only checks loadedAt -- its
      -- tables are not searched and its link is not matched. Only a key still waiting on the arrival is
      -- looked up and noted; one no table holds any more is dropped from the index.
      if la ~= true then
        if keyLive(key) then
          local l = baseKey(key)
          if not seen then seen = {}; links = {} end
          if not seen[l] then seen[l] = true; links[#links + 1] = l end
        else
          dead = dead or {}; dead[#dead + 1] = key
        end
      end
    end
    -- Keys whose answers were dropped by an earlier arrival: nothing holds them any more, and leaving them in the
    -- index would keep the set growing for the whole session.
    if dead then for _, key in ipairs(dead) do set[key] = nil end end
  end
  if links then
    -- A live verdict taken on a described item stands, but a saved box asking the same piece still has to
    -- read the tooltip that just arrived, not a dump kept from before.
    for _, l in ipairs(links) do
      if not loadedAt[l] then
        unusableCache[l], warboundCache[l], hopeless[l] = nil, nil, nil
        retries[l], snapAsked[l], loadedAt[l], tipDump[l], tipPending[l] = nil, nil, nil, nil, nil
      else
        tipDump[l], tipPending[l] = nil, nil
      end
    end
    -- The snapshot keeps one key per question ("link|class|level|side"), and the index holds every one of them under
    -- the same id, so they are dropped by address. The scan of the whole snapshot table that stood here ran once per
    -- link and was the other half of the cost this handler used to carry after a bank visit.
    if set then
      for key in pairs(set) do
        local l = baseKey(key)
        if l and seen[l] and not loadedAt[key] then
          for i = 1, #cacheTables do cacheTables[i][key] = nil end
          loadedAt[key] = nil
        end
      end
    end
    -- A cell that kept the answer it was given has to ask again, but only a cell holding this piece: each of these
    -- links moves its own number, and the cells of every other piece keep their answers. The whole-cache bump that
    -- stood here made one item's arrival re-read every cell of both windows, including a bank snapshot that was
    -- still on screen with nothing of its own to answer.
    for _, l in ipairs(links) do ns.DropVerdictLink(l) end
  end
  local out = links or NO_LINKS
  return out
end

local ringRepaint
local ringFrame = CreateFrame("Frame")
ringFrame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
ringFrame:SetScript("OnEvent", function(_, _, id)
  -- A craft or a bag open fires hundreds of these, and most name an item the addon never asked about:
  -- the index has nothing to forget for them, so the two tables forgetItem builds and its walk are pure
  -- cost. The miss is counted where forgetItem would have counted it.
  if id and not idKeys[tostring(id)] then
    return
  end
  local links = forgetItem(id)
  if links then
    -- Asked now, painted when the answer is in: the drain repaints the cells that hold these links, so a cell is
    -- never painted while its verdict is being computed, which is what the flicker was.
    for _, l in ipairs(links) do
      stale[l] = true
      askNextFrame(l)
    end
  else
    -- An event with no id names nothing, so nothing can be spared by name -- but only the guesses are actually
    -- invalid: an answer taken before the client described the item. Wiping the whole cache here is what refilled
    -- the verdict queue and painted a second wave of cells a beat after an open.
    ns.DropGuesses()
  end
  -- An item the client had already described drops nothing: forgetItem says so by handing back an empty list,
  -- so no cell of any window has a new answer to ask for. The pass was paid for every such event -- a bag open
  -- fires about forty-five loads, and most of them are the arrival of the very read our own paint asked for.
  if links and not next(links) then
    return
  end
  if ringRepaint then
    return
  end
  ringRepaint = true
  local tries = 0
  -- The arrival is not always the last word: one pass can still be too early for the item whose event fired it,
  -- and a saved box keeps no verdict on a cell it could not answer for, so nothing revisits it. The ring's own
  -- pass asks again and repaints the answer; a handful of later ones is what closes the gap.
  --
  -- That beat belongs to one of the two, not to both. A named event hands its links to ns.SnapRingSoon, which
  -- already retries while a cell of the window is still unanswered -- and that is the whole test of "too
  -- early". Retrying here on a blind schedule as well walked the saved box four times per arrival: one batch
  -- of fifteen item data events bought four walks of a box of hundreds of cells, for a picture the first pass
  -- had already drawn. An unnamed event
  -- still retries here: it names nothing, so nothing can tell the next pass whether another one is worth it.
  local named = links ~= nil
  local function pass()
    tries = tries + 1
    local B = ns.Bags
    if ns.SnapRingSoon then ns.SnapRingSoon() end
    -- A saved box is not re-laid out for this: that pass redraws every cell and the cells lose the craft tier
    -- the game had drawn on them, which is a box flickering and coming back plainer than it was. Its rings are
    -- painted on their own instead, over the picture that is already there. A live grid is not re-laid out
    -- either when the event named its item: those links are asked, and the drain paints the cells that hold them.
    if not named and B and B.frame and B.frame:IsShown() and not B.snap then
      if ns.RepaintSoon then ns.RepaintSoon() else B:Layout() end
    end
    if not named and tries < 4 then C_Timer.After(0.6 * tries, pass) else ringRepaint = nil end
  end
  C_Timer.After(0.2, pass)
end)
