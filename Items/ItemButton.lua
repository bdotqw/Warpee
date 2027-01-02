local addonName, ns = ...
local Theme = ns.Theme

ns.CLICKS_SLOT = { "LeftButtonUp", "RightButtonUp" }
ns.CLICKS_USE = { "RightButtonUp" }

function ns.ItemTargeting()
  local f, g = SpellCanTargetItem, SpellCanTargetItemID
  return ((f and f()) or (g and g())) and true or false
end

function ns.ItemStub(link)
  if type(link) ~= "string" then return nil end
  return link:match("|H(item:[^|]+)|h") or link:match("^(item:[^|]+)")
end

function ns.ItemStubID(pin)
  if type(pin) == "number" then return pin end
  if type(pin) ~= "string" then return nil end
  return tonumber(pin:match("item:(%d+)"))
end

-- Whether the cell wearing this link carries the mark named by key. A mark names gear by its folded item
-- string and everything else by its bare id (see Vendor's sellKey), so this is that rule read backwards;
-- it is what lets a changed mark paint the few cells that item sits in instead of a whole window.
function ns.MarkCarries(link, key)
  if not (link and key) then return false end
  local id = tonumber(key)
  if id then return ns.ItemStubID(link) == id end
  return ns.ItemKey(link) == key
end

-- Two copies of one item share an itemID, so a cell that keys on the id alone binds to
-- the wrong ring, the unenchanted one or the lower track. The durable part of the item
-- string is the id, the enchant, the gems, the suffix and the bonus ids; the level, the
-- spec and the unique field drift on their own and are left out.
-- Drawing one pinned cell asks for the same key five times over, and the answer is a pure
-- function of the pin, so the parse and the sort are worth a table. The pin string cannot
-- change under an entry, so nothing here ever goes stale; the cap is only there so a long
-- session cannot grow the table forever.
local keyCache, keyN = {}, 0

function ns.ItemKey(pin)
  local hit = keyCache[pin]
  if hit then return hit end
  local k
  if type(pin) == "number" then
    k = tostring(pin)
  else
    local s = ns.ItemStub(pin)
    if s then
      local f = {}
      for v in (s .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
      local bon = {}
      for i = 1, (tonumber(f[14]) or 0) do bon[i] = f[14 + i] or "" end
      table.sort(bon)
      k = table.concat({ f[2] or "", f[3] or "", f[4] or "", f[5] or "", f[6] or "",
                         f[7] or "", f[8] or "", table.concat(bon, ",") }, ":")
    end
  end
  if k then
    if keyN >= 4096 then wipe(keyCache); keyN = 0 end
    if keyCache[pin] == nil then keyN = keyN + 1 end
    keyCache[pin] = k
  end
  return k
end

-- A key with nothing after the id names no copy: no enchant, no gem, no suffix, no bonus ids.
-- That is what an item link spells when the client resolved the item by its bare id alone -- the
-- way it answers a pickup of an equipped copy it cannot take exactly -- and it is the one key that
-- must never replace a pin naming a particular copy: an enchanted ring would come back bare.
function ns.ItemPlain(pin)
  local k = ns.ItemKey(pin)
  if not k then return false end
  local f = {}
  for v in (k .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
  for i = 2, 7 do
    local v = f[i]
    if v and v ~= "" and v ~= "0" then return false end
  end
  return (f[8] or "") == ""
end

-- The stem of a key is that key without its bonus ids: the id, the enchant, the gems and the suffix,
-- the parts the owner chose by hand. Two links that differ in the bonus list alone -- an upgrade, a
-- recraft, or the "...:Player-..." tail some bound items carry -- name the same copy, so a drag of
-- either has to find the pin of the other instead of standing beside it as a second pin.
function ns.ItemStem(pin)
  local k = ns.ItemKey(pin)
  return (type(k) == "string" and k:match("^(.*):")) or nil
end

local SLOT_STYLES = {
  flat  = function() return 0, 0, 0, 0 end,
  plate = function() return Theme:C("panelHi") end,
  tile  = function() return Theme:C("slot") end,
  deep  = function()
    local r, g, b = Theme:C("slot")
    local k = Theme:IsLight() and 0.88 or 0.45
    return r * k, g * k, b * k, 1
  end,
}

local SLOT_TEXTURE = [[Interface\Buttons\UI-Slot-Background]]

-- Which fill a cell wears: the theme's slot art where the theme carries one, a flat colour
-- otherwise, both picked by the slot style. It stands apart from either surface because the
-- empty cells of the recent and favourite rows wear it too, and those are not item buttons.
function ns.PaintCellFill(tex)
  if not tex then return end
  local style = ns.Bags.slotStyle or "tile"
  tex:SetTexCoord(0, 1, 0, 1)
  tex:SetVertexColor(1, 1, 1, 1)
  local def = Theme.SkinDef and Theme:SkinDef()
  if style ~= "flat" and not Theme:IsLight() and Theme.Skinned and Theme:Skinned()
     and not (def and def.flatSlots) then
    local atlas = Theme.SlotAtlas and Theme:SlotAtlas()
    if atlas and tex.SetAtlas and pcall(tex.SetAtlas, tex, atlas) then
      if style == "deep" then
        local k = Theme:IsLight() and 0.82 or 0.52
        tex:SetVertexColor(k, k, k, 1)
      end
      return
    end
    if pcall(tex.SetTexture, tex, SLOT_TEXTURE) then
      tex:SetTexCoord(0, 0.578125, 0, 0.578125)
      return
    end
  end
  local fn = SLOT_STYLES[style] or SLOT_STYLES.tile
  tex:SetColorTexture(fn())
end

function ns.PaintCellBase(tex)
  if not tex then return end
  if (ns.Bags.slotStyle or "tile") == "flat" then tex:SetColorTexture(0, 0, 0, 0); return end
  tex:SetColorTexture(SLOT_STYLES.deep())
end

-- Everything the fill is read from, so a surface can tell a stale paint from a fresh one. The
-- theme name carries its palette, its skin and its light or dark half along with it, and the
-- slot style is the one option that moves the key without a theme switch.
function ns.CellFillKey()
  return table.concat({ tostring(Theme.active), tostring(Theme.skin),
                        tostring(ns.Bags.slotStyle or "tile"), tostring(Theme:IsLight()),
                        tostring(Theme.SlotAtlas and Theme:SlotAtlas()) }, ":")
end

-- A ghost hangs on the window rather than in the content, so the grid's own pass never reaches
-- it and it asks for its fill here instead, only when the key has moved.
function ns.PaintGhostBg(g)
  if not (g and g.bg) then return end
  local key = ns.CellFillKey()
  if g.fillKey == key then return end
  g.fillKey = key
  ns.PaintCellFill(g.bg)
  ns.PaintCellBase(g.bgBase)
end

function ns.PaintSlotBg(b)
  if not (b and b.bg) then return end
  ns.PaintCellFill(b.bg)
  ns.PaintCellBase(b.bgBase)
end

-- The client paints its own picture of an empty slot into the cell's icon region on an empty update, and
-- that picture is a slot of the game's own -- a full-size atlas with a slot drawn inside it. An empty cell
-- here carries the theme's fill instead, so the region is cleared of both the file and the atlas; the
-- region itself stays, since the same one shows an item on the next update. Left alone, that picture was
-- the whole of an empty cell on Transparent and was what read as the game's slots on every theme.
function ns.ClearCellIcon(b)
  local ic = b and (b.icon or _G[(b:GetName() or "") .. "IconTexture"])
  if not ic then return end
  ic:SetTexture(nil)
  if ic.SetAtlas then pcall(ic.SetAtlas, ic, nil) end
  ic:SetTexCoord(0, 1, 0, 1)
end

-- Ring tones. At full strength a full page is a wall of strips: the quality ring is a frame around the
-- item, not a badge on it, and the icon is what is meant to be looked at. Held back to nine tenths a
-- ring still names its quality and stops a page of them reading as stickers. Quest yellow keeps a
-- little more, being a job rather than a grade, and the unusable red keeps all of it, being a warning.
local RING_A = 0.9
local RING_QUEST_A = 0.95
-- The ink of the item level. It is the one badge printed on nearly every cell of a gear page, and at the
-- white the badge shipped in it was the loudest thing left once the rings came down: a hundred "321"s
-- over icons that are the actual content. Cooled a touch and held just off full, it reads as a note on
-- the cell. The stack count is deliberately not here: the client owns that string's colour and turns it
-- red when the bag is full, which is a warning worth more than the tone.
local ILVL_INK = { 0.88, 0.89, 0.92, 0.95 }
local RING_INSET = 0
local RING_WIDTH = 2
local function borderLine(bf, sub, layer)
  local t = bf:CreateTexture(nil, layer or "OVERLAY", nil, sub)
  t:SetColorTexture(1, 1, 1, 1)
  return t
end
local ringWidth
local function ringTextures(b)
  if b.iT then return end
  local bf, I, W = b.ringFrame, RING_INSET, RING_WIDTH
  b.iT = borderLine(bf, 4, "ARTWORK"); b.iT:SetPoint("TOPLEFT",I,-I);   b.iT:SetPoint("TOPRIGHT",-I,-I);   b.iT:SetHeight(ns.PX(bf, W))
  b.iB = borderLine(bf, 4, "ARTWORK"); b.iB:SetPoint("BOTTOMLEFT",I,I); b.iB:SetPoint("BOTTOMRIGHT",-I,I); b.iB:SetHeight(ns.PX(bf, W))
  b.iL = borderLine(bf, 4, "ARTWORK"); b.iL:SetPoint("TOPLEFT",I,-I);   b.iL:SetPoint("BOTTOMLEFT",I,I);   b.iL:SetWidth(ns.PX(bf, W))
  b.iR = borderLine(bf, 4, "ARTWORK"); b.iR:SetPoint("TOPRIGHT",-I,-I); b.iR:SetPoint("BOTTOMRIGHT",-I,I); b.iR:SetWidth(ns.PX(bf, W))
  -- The dark line a ring is read against, one pixel just inside it and one sublevel under it.
  -- The ring sits on the very edge of the cell with the icon a pixel in, so the colour touches the
  -- icon directly, and on a warm icon the two run together and the ring stops reading: the red of a
  -- thing this character cannot wear as much as an epic purple, a quest yellow or the reagent tint.
  -- It is the same separator the sale badge's coin and the close mark wear, and every ring the
  -- addon draws wears it -- the ring is a line one pixel wide on top of art that can be any colour,
  -- so a separator is the only thing that keeps it a line rather than a smear.
  b.kT = borderLine(bf, 3, "ARTWORK")
  b.kB = borderLine(bf, 3, "ARTWORK")
  b.kL = borderLine(bf, 3, "ARTWORK")
  b.kR = borderLine(bf, 3, "ARTWORK")
  for _, t in ipairs({ b.kT, b.kB, b.kL, b.kR }) do
    t:SetColorTexture(0, 0, 0, 0.85)
    t:Hide()
  end
  b.ringW = W
  ns.PixelJob(b.ringFrame, function() b.ringW = nil; ringWidth(b) end)
end
function ringWidth(b)
  local w = ns.Bags.borderWidth or RING_WIDTH
  if b.ringW == w then return end
  b.ringW = w
  local px = ns.PX(b.ringFrame or b, w)
  b.iT:SetHeight(px); b.iB:SetHeight(px)
  b.iL:SetWidth(px);  b.iR:SetWidth(px)
  -- The keyline follows the ring's thickness, since it starts where the ring ends: the slider that
  -- thickens the ring has to push the dark line in with it, or the colour lands on the icon again.
  if b.kT then
    local k, kp = RING_INSET + px, ns.PX(b.ringFrame or b, 1)
    b.kT:ClearAllPoints()
    b.kT:SetPoint("TOPLEFT", k, -k); b.kT:SetPoint("TOPRIGHT", -k, -k); b.kT:SetHeight(kp)
    b.kB:ClearAllPoints()
    b.kB:SetPoint("BOTTOMLEFT", k, k); b.kB:SetPoint("BOTTOMRIGHT", -k, k); b.kB:SetHeight(kp)
    b.kL:ClearAllPoints()
    b.kL:SetPoint("TOPLEFT", k, -k); b.kL:SetPoint("BOTTOMLEFT", k, k); b.kL:SetWidth(kp)
    b.kR:ClearAllPoints()
    b.kR:SetPoint("TOPRIGHT", -k, -k); b.kR:SetPoint("BOTTOMRIGHT", -k, k); b.kR:SetWidth(kp)
  end
end

-- One call is the whole state of the keyline: on turns the four lines up, nil puts them away, and
-- the alpha rides the ring's own, so a cell dimmed by a search dims both together.
local function setKeyline(b, on, alpha)
  if not b.kT then return end
  on = on and true or nil
  if b.kOn ~= on then
    b.kOn = on
    if on then b.kT:Show(); b.kB:Show(); b.kL:Show(); b.kR:Show()
    else b.kT:Hide(); b.kB:Hide(); b.kL:Hide(); b.kR:Hide() end
  end
  if on then
    b.kT:SetAlpha(alpha); b.kB:SetAlpha(alpha)
    b.kL:SetAlpha(alpha); b.kR:SetAlpha(alpha)
  end
end

-- Every badge the player can put in an order gets a frame of its own to live in. The region inside keeps
-- its size, point and layer untouched; only the frame's level moves, because the level is the one
-- ordering that holds between a word and a picture and no setting can get it wrong. The stack count has
-- no frame: it is the game's own string on the button, under every frame of ours already. The badge panel
-- keeps its preview in the same frames, so the cell and the preview cannot disagree.
-- The order that used to be a frame level is a draw sublevel now (ns.BadgeSub). The name stays:
-- every badge is created through it, and it answers with the cell.
function ns.BadgeFrame(b, key)
  return b
end

-- Where a badge's frame sits inside its owner: the count lowest of all, the ordered five above it, and
-- the one the panel is editing on top of every other, since a badge you cannot see is a badge you cannot
-- drag. `n` is the length of the order, `at` the badge's place in it (1 = top of the list). On a cell the
-- whole run stays under the border frame twenty levels up, where the quest mark and the cooldown digits
-- live, so nothing there has to move for this.
-- Where a badge draws in the stack, as an OVERLAY sublevel: the top of the list is 7, the bottom of it 2,
-- and a badge with no place in the order at all (the stack count) sits under the lot at 1. The whole run stays
-- over the icon, which is on ARTWORK, and under the border frame, where the quest mark and the cooldown digits
-- live. `lifted` is the panel's own badge, which has to stand over every other one while it is being dragged.
function ns.BadgeSub(at, n, lifted)
  if lifted then return 7 end
  if not at then return 1 end
  return math.max(2, 8 - at)
end

local function attachBorder(b)
  local bf = CreateFrame("Frame", nil, b)
  bf:SetAllPoints(b)
  bf:SetFrameLevel(b:GetFrameLevel() + 20)
  b.borderFrame = bf
  local rf = CreateFrame("Frame", nil, b)
  rf:SetAllPoints(b)
  rf:SetFrameLevel(b:GetFrameLevel())
  b.ringFrame = rf
  b.bT = borderLine(rf, 2, "ARTWORK"); b.bT:SetPoint("TOPLEFT");    b.bT:SetPoint("TOPRIGHT");    ns.PixelLine(b.bT, 1)
  b.bB = borderLine(rf, 2, "ARTWORK"); b.bB:SetPoint("BOTTOMLEFT"); b.bB:SetPoint("BOTTOMRIGHT"); ns.PixelLine(b.bB, 1)
  b.bL = borderLine(rf, 2, "ARTWORK"); b.bL:SetPoint("TOPLEFT");    b.bL:SetPoint("BOTTOMLEFT");  ns.PixelLine(b.bL, 1, "w")
  b.bR = borderLine(rf, 2, "ARTWORK"); b.bR:SetPoint("TOPRIGHT");   b.bR:SetPoint("BOTTOMRIGHT"); ns.PixelLine(b.bR, 1, "w")
  b.ilvl = ns.BadgeFrame(b, "ilvl"):CreateFontString(nil, "OVERLAY")
  b.ilvl:SetDrawLayer("OVERLAY", 6)
  b.ilvl:SetFontObject(ns.Fonts:Object(12, ns.OutlineFlags()))
  b.ilvl:SetPoint("TOPLEFT", 3, -3)
  b.ilvl:SetTextColor(Theme:C("overlay"))
  b.bind = ns.BadgeFrame(b, "bind"):CreateFontString(nil, "OVERLAY")
  b.bind:SetDrawLayer("OVERLAY", 6)
  b.bind:SetFontObject(ns.Fonts:Object(12, ns.OutlineFlags()))
  b.bind:SetPoint("TOPLEFT", 2, -2)
  b.bind:SetTextColor(Theme:C("azure"))
  b.outfit = ns.BadgeFrame(b, "outfit"):CreateFontString(nil, "OVERLAY")
  b.outfit:SetDrawLayer("OVERLAY", 6)
  b.outfit:SetFontObject(ns.Fonts:Object(11, ns.OutlineFlags()))
  b.outfit:SetPoint("BOTTOMLEFT", 2, 2)
  b.outfit:SetTextColor(Theme:C("overlay"))
end

-- The client's own helper reads the same three keys in this order. `Icon` is the one a widget built from nothing
-- carries: a template names its icon region, an intrinsic button does not.
local function iconOf(b)
  return b.Icon or b.icon or _G[(b:GetName() or "") .. "IconTexture"]
end

local function fitToIcon(t, ic)
  if not (t and ic) then return end
  t:ClearAllPoints()
  t:SetAllPoints(ic)
end

local function questTex(b)
  return b.wpeQuest
end

function ns.QuestMarked(b)
  local t = questTex(b)
  return (t and t:IsShown()) and true or false
end

-- The quest ring colour, on ns so GuildBank can read the same value: a file-local would be invisible
-- there (every .lua is its own chunk), and GuildBank's paintRing reads this one directly.
ns.QUEST_YELLOW = { 1, 0.82, 0 }
local QUEST_YELLOW = ns.QUEST_YELLOW

function ns.MarkQuestItem(b, questID, isActive)
  local t = questTex(b)
  if not t then return end
  if ns.Bags.questMarks and questID and not isActive then
    t:Show()
  else
    t:Hide()
  end
end

function ns.SyncQuestMark(b)
  if not b.wpeBagID then return false end
  local was = ns.QuestMarked(b)
  if ns.Bags.questMarks and C_Container.GetContainerItemQuestInfo then
    local qi = C_Container.GetContainerItemQuestInfo(b.wpeBagID, b:GetID())
    ns.MarkQuestItem(b, qi and qi.questID, qi and qi.isActive)
  else
    ns.MarkQuestItem(b)
  end
  return ns.QuestMarked(b) ~= was
end

-- The search dim is one alpha on the cell, not a value per ring or badge: a frame's alpha multiplies
-- into everything inside it, so SEARCH_DIM dims the icon, the ring's textures and every badge together.
-- The badge shade on top is ns.BADGE_DIM, hung in the same pass by PaintBadgeDim, on the cells the
-- picture moved on and no others.

function ns.MarkNewItem(b, bagID, slot, quality)
  local nt, bp = b.NewItemTexture, b.BattlepayItemTexture
  if not (nt or bp) then return end
  local state, atlas = "none", nil
  if not b.wpeNoNew and C_NewItems and C_NewItems.IsNewItem and C_NewItems.IsNewItem(bagID, slot) then
    if C_Container.IsBattlePayItem and C_Container.IsBattlePayItem(bagID, slot) then
      state = "bp"
    elseif nt and ns.Bags.newItemGlow then
      state = "glow"
      -- The quality only colours the glow, and most cells are not new: the caller can hand nil and the
      -- slot is read here for the rare cell that is, so a pass over a full window pays no container read
      -- for the glow to stay off.
      if quality == nil then
        local info = C_Container and C_Container.GetContainerItemInfo
                     and C_Container.GetContainerItemInfo(bagID, slot)
        quality = info and info.quality
      end
      atlas = (ColorManager and ColorManager.GetAtlasDataForNewItemQuality
               and ColorManager.GetAtlasDataForNewItemQuality(quality))
              or (NEW_ITEM_ATLAS_BY_QUALITY and quality and NEW_ITEM_ATLAS_BY_QUALITY[quality])
              or "bags-glow-white"
    end
  end
  -- The glow is the one badge that moves without a paint. When the state is the same one the cell
  -- already wears, the search record stays valid as well: most cells in a new-item pass are unchanged,
  -- and dropping their record for every sync made the next search pass redraw them for nothing.
  if b.wpeNewState == state and (state ~= "glow" or b.wpeNewAtlas == atlas) then return end
  b.wpeNewState, b.wpeNewAtlas = state, atlas
  -- The new-item glow is the one badge that can turn on or off without a paint (SyncNewItem), and the
  -- search pass reaches for it by name. Dropping the record here makes the next pass dress the cell again
  -- instead of trusting a picture this glow has just moved under. What was PAINTED goes with it, or the
  -- next pass would read the old picture as still standing (see ApplySearchToButton): this is one of the
  -- two edges after which a texture on the cell can move.
  b.wpeSearchSet, b.wpeSearchPainted = nil, nil
  if state == "none" then
    if nt then nt:Hide() end
    if bp then bp:Hide() end
  elseif state == "bp" then
    if nt then nt:Hide() end
    if bp then
      fitToIcon(bp, iconOf(b))
      bp:SetAlpha((b.searchMiss or b.bagMiss) and ns.BADGE_DIM or 1)
      bp:Show()
    end
  else
    if bp then bp:Hide() end
    nt:SetAtlas(atlas)
    fitToIcon(nt, iconOf(b))
    nt:SetAlpha((b.searchMiss or b.bagMiss) and ns.BADGE_DIM or 1)
    nt:Show()
  end
end

function ns.SyncNewItem(b)
  if not b.wpeBagID then return end
  -- MarkNewItem asks the new-item flag first and reads the slot's quality only for a cell that really
  -- is new, so a pass over unchanged cells no longer pays one GetContainerItemInfo each.
  ns.MarkNewItem(b, b.wpeBagID, b:GetID())
end

-- Where the marker in Items > Markers decides a rank: armor, weapons, and the profession equipment. Everything
-- else keeps the rank the game gives it -- a crafted reagent wears one, and it is not the marker's to take.
-- "Non-equip" is a slot value as well: every consumable, gem and reagent carries INVTYPE_NON_EQUIP_IGNORE, so a
-- slot name on its own is not equipment (see ns.GearLink in Items/ItemRules.lua).
local function rankSlotGear(classGear, equipLoc, classID)
  if classGear then return true end
  if type(equipLoc) == "string" and equipLoc ~= "" then
    if equipLoc:find("PROFESSION", 1, true) or equipLoc == "INVTYPE_COOKING_TOOL" then return true end
  end
  -- A profession tool names its slot on one read and comes back empty on another, and the class the client files
  -- it under says the same thing then (see professionGear in Items/ItemRules.lua). A reagent is another class,
  -- so it never takes this branch.
  local P = Enum and Enum.ItemClass and Enum.ItemClass.Profession
  return (P ~= nil and classID == P) and true or false
end

local function tierAtlas(t)
  local a = t and t.GetAtlas and t:GetAtlas()
  return (a and a:lower():find("quality%-.*tier%d")) and true or false
end

-- The craft tier is drawn by the game on a texture of its own making, at the atlas's own
-- size and never resized, so the rhombus misses the cell by however much the cell has
-- moved: it hangs over a small one and drowns in a large one. The mark is mirrored and
-- not recomputed, because a crafted item carries its rhombus only while the professions
-- window is open and a second opinion would draw it where the game does not. The game's
-- texture is put away and not silenced: decorated() reads a hidden overlay and one that
-- carries a tier atlas the same way, so the quality ring keeps the verdict it has today.
-- The two neighbours are in the list to be safe, not because they carry tiers: the gate
-- never opens on the decor frames they hold, and those are left exactly as they are.
local TIER_KEYS = { "ProfessionQualityOverlay", "IconOverlay", "IconOverlay2" }

local function tierTex(b)
  local t = b.wpeTier
  if not t then
    t = b:CreateTexture(nil, "OVERLAY")
    t:SetDrawLayer("OVERLAY", 7)
    t:Hide()
    b.wpeTier = t
  end
  return t
end

local function tierFit(b)
  local t = b.wpeTier
  if not (t and t:IsShown() and t.wpeW0) then return end
  local src = t.wpeSrc
  if not (src and tierAtlas(src)) then t:Hide(); return end
  local k = (b:GetHeight() or 37) / 37
  t:SetSize(math.max(1, t.wpeW0 * k), math.max(1, t.wpeH0 * k))
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", b, "TOPLEFT", -3 * k, 2 * k)
end

local function tierTake(b, src)
  if not b.wpeTierSize then
    b.wpeTierSize = true
    b:HookScript("OnSizeChanged", function(s) tierFit(s) end)
  end
  local t = tierTex(b)
  local k = (b:GetHeight() or 37) / 37
  t:SetAtlas(src:GetAtlas(), true)
  -- Stamped with the link the cell handed the game this pass, not read back off the cell: the game shows
  -- this atlas from inside the quality call, when the cell still holds the piece it drew last, so a stamp
  -- read off the cell named the previous item and the pass dropped the mirror it had just taken. The link
  -- also tells two copies of one item apart where an itemID cannot (a crafted copy carries its rank), which
  -- a whole-category transfer needs, since it sends several copies through one cell.
  b.wpeTierSeen, b.wpeTierShown, t.wpeLink = true, b.wpeQualityLink, b.wpeQualityLink
  local w0, h0 = t:GetWidth() or 0, t:GetHeight() or 0
  if w0 > 0 and h0 > 0 then
    t.wpeW0, t.wpeH0, t.wpeSrc = w0, h0, src
    t:SetSize(math.max(1, w0 * k), math.max(1, h0 * k))
  end
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", b, "TOPLEFT", -3 * k, 2 * k)
  t:SetAlpha((b.searchMiss or b.bagMiss) and ns.BADGE_DIM or 1)
  t:Show()
  -- Taking the atlas away is part of the take, not a word that the rhombus is gone: the hide hook below
  -- is told so, or it would drop the mirror that was just put up.
  src.wpeTierOwn = true
  src:Hide()
  src.wpeTierOwn = nil
end

-- The game takes its rhombus down the same way it puts it up: closing the professions window runs the same
-- pass that showed it, and the texture is hidden by that pass. A mirror that only listened for the show
-- stayed behind, and the bags kept a craft rank on a piece after the window that drew it was gone. The
-- mirror is dropped with its source, and only its own source can drop it.
local function tierDrop(b, src)
  local t = b and b.wpeTier
  if not (t and t.wpeSrc == src) then return end
  t:Hide()
  t.wpeSrc, t.wpeLink, t.wpeW0, t.wpeH0 = nil, nil, nil, nil
  b.wpeTierShown = nil
end

-- Puts the rank of one cell down when the marker in Items > Markers does not ask for one. The flag handed to
-- the quality call is not enough on its own: the game leaves its own atlas standing on the textures when the
-- cell moves to another piece, and a box opened on another character after the marker was put out kept the
-- rhombus -- and no later flip of the marker took it away, since the cell's own stamp already said "seen".
-- Only the textures that carry a tier atlas are touched: the neighbours in the list hold overlays that are
-- nothing to do with the rank.
function ns.TierClear(b)
  if not b then return end
  for i = 1, #TIER_KEYS do
    local t = b[TIER_KEYS[i]]
    if t and t.IsShown and t:IsShown() and tierAtlas(t) then t:Hide() end
  end
  if b.wpeTier then b.wpeTier:Hide() end
  b.wpeTierShown = nil
end

-- The professions window opening or closing shows and hides the game's rhombus on its own, on a pass
-- of ours that never runs, so the texture is watched for both directions rather than for the pass.
local function tierHook(t)
  if t.wpeTierHook then return end
  t.wpeTierHook = true
  local function shown(s)
    if tierAtlas(s) then tierTake(s:GetParent(), s) end
  end
  local function hidden(s)
    if s.wpeTierOwn then return end
    tierDrop(s:GetParent(), s)
  end
  hooksecurefunc(t, "Show", shown)
  hooksecurefunc(t, "Hide", hidden)
  if t.SetShown then
    hooksecurefunc(t, "SetShown", function(s, on)
      if on then shown(s) else hidden(s) end
    end)
  end
end

local function clearOverlays(b)
  if b.IconOverlay then b.IconOverlay:Hide() end
  if b.IconOverlay2 then b.IconOverlay2:Hide() end
  if b.ProfessionQualityOverlay then b.ProfessionQualityOverlay:Hide() end
  if b.wpeTier then b.wpeTier:Hide() end
  if b.bind then b.bind:SetText("") end
  if b.outfit then b.outfit:SetText("") end
  if b.junk then b.junk:Hide() end
  if b.junkBg then b.junkBg:Hide() end
  if b.sell then b.sell:Hide() end
  if b.sellBg then b.sellBg:Hide() end
  if b.sellLock then b.sellLock:Hide() end
  b.wpeLocked = nil
  b.wpeSell = nil
end
local muted = setmetatable({}, { __mode = "k" })

local function suppress(t)
  if not t or muted[t] then return end
  muted[t] = true
  t:SetAlpha(0)
  t:Hide()
  hooksecurefunc(t, "Show", function(s) s:SetAlpha(0); s:Hide() end)
  hooksecurefunc(t, "SetAlpha", function(s, a) if a and a ~= 0 then s:SetAlpha(0) end end)
  if t.SetShown then
    hooksecurefunc(t, "SetShown", function(s, on) if on then s:SetAlpha(0); s:Hide() end end)
  end
end

local function clearAnim(ag)
  if not ag.GetAnimations then return end
  for _, a in ipairs({ ag:GetAnimations() }) do
    local t = a.GetTarget and a:GetTarget()
    if t and t.SetAlpha then t:SetAlpha(0) end
  end
end

local function muteAnim(ag)
  if not ag or muted[ag] then return end
  muted[ag] = true
  if ag.IsPlaying and ag:IsPlaying() then ag:Stop() end
  hooksecurefunc(ag, "Play", function(s)
    s:Stop()
    pcall(clearAnim, s)
  end)
end

local function writeEdge(b, r, g, bl, a)
  if b.edgeR == r and b.edgeG == g and b.edgeB == bl and b.edgeA == a then return end
  b.edgeR, b.edgeG, b.edgeB, b.edgeA = r, g, bl, a
  b.bT:SetColorTexture(r, g, bl, a); b.bB:SetColorTexture(r, g, bl, a)
  b.bL:SetColorTexture(r, g, bl, a); b.bR:SetColorTexture(r, g, bl, a)
end

function ns.SetSlotBorder(b, r, g, bl, a)
  a = a or 1
  -- While a ring stands on the edge lines, the slot's own base colour is remembered under it and not
  -- drawn: the ring owns the lines until it leaves, and it must come off into the base the latest paint
  -- asked for, not the one it found when it started. Writing the base through while the ring stood (and
  -- leaving its remembered copy stale) was what put an old palette's line -- violet in some themes -- back
  -- on the cell the moment the ring left.
  if b.edgeRing then
    local base = b.edgeBase
    if base then base[1], base[2], base[3], base[4] = r, g, bl, a
    else b.edgeBase = { r, g, bl, a } end
    return
  end
  writeEdge(b, r, g, bl, a)
end

-- The ring on the cell's own four edge lines. Those sit on the very edge already (RING_INSET is 0); while
-- a ring stands they grow from the slot's one pixel to the ring's width, and go back when it leaves. The
-- eight textures the old path created per cell -- four colour lines and four dark keylines -- are not made
-- at all: their creation was about half of a cold open.
local function edgeRingWidth(b)
  return ns.PX(b.ringFrame or b, ns.Bags.borderWidth or RING_WIDTH)
end
local function edgeRingThickness(b, px)
  b.bT:SetHeight(px); b.bB:SetHeight(px)
  b.bL:SetWidth(px);  b.bR:SetWidth(px)
  b.edgeW = px
end
local function edgeRarityRing(b, r, g, bl, a)
  if not r then
    if b.edgeRing then
      b.edgeRing = nil
      edgeRingThickness(b, ns.PX(b.ringFrame or b, 1))
      -- The colour it wears under the ring: the empty line on a grid cell, nothing on a guild-bank
      -- button, kept current by SetSlotBorder while the ring stood.
      local base = b.edgeBase
      if base then writeEdge(b, base[1], base[2], base[3], base[4]) end
    end
    b.ringOn = false
    return
  end
  a = a or 1
  local ra = (b.searchMiss or b.bagMiss) and ns.BADGE_DIM or a
  if not b.edgeRing then
    b.edgeBase = { b.edgeR or 0, b.edgeG or 0, b.edgeB or 0, b.edgeA or 0 }
    b.edgeRing = true
  end
  local px = edgeRingWidth(b)
  if b.edgeW ~= px then edgeRingThickness(b, px) end
  writeEdge(b, r, g, bl, ra)
  b.ringOn, b.ringR, b.ringG, b.ringB, b.ringA = true, r, g, bl, a
end

function ns.SetRarityRing(b, r, g, bl, a)
  -- Every cell this addon builds, and every button it dresses with BadgeFurniture, has the four edge lines.
  -- The texture path below stays for a button that somehow has none.
  if b.bT and b.bB and b.bL and b.bR then return edgeRarityRing(b, r, g, bl, a) end
  if not r then
    if b.ringOn == false and not b.kOn then b.ringOn = false; return end
    b.ringOn = false
    if b.iT then b.iT:Hide(); b.iB:Hide(); b.iL:Hide(); b.iR:Hide() end
    setKeyline(b, nil)
    return
  end
  a = a or 1
  ringTextures(b)
  ringWidth(b)
  -- The ring carries its own alpha on top of the cell's: a dimmed cell dims these four textures through
  -- its own alpha, and the shade here doubles it down to the old double dim, so the ring is not the one
  -- bright thing left on the cell.
  local ra = (b.searchMiss or b.bagMiss) and ns.BADGE_DIM or a
  -- Every ring gets the keyline, and there is no argument about which kind of ring it is: the
  -- quality colours, the quest yellow and the reagent tint need the same separator the red does,
  -- and a cell is repainted with a different ring colour all the time, so the line belongs to the
  -- ring rather than to the meaning of one colour.
  -- Set before the same-colour guard below, which a search dim across a grid walks into on every
  -- pass: the guard is about the ring's colour and not about what the ring means.
  setKeyline(b, true, ra)
  if b.ringOn and b.ringR == r and b.ringG == g and b.ringB == bl and b.ringA == a then return end
  b.ringOn, b.ringR, b.ringG, b.ringB, b.ringA = true, r, g, bl, a
  b.iT:SetColorTexture(r, g, bl, a); b.iB:SetColorTexture(r, g, bl, a)
  b.iL:SetColorTexture(r, g, bl, a); b.iR:SetColorTexture(r, g, bl, a)
  b.iT:Show(); b.iB:Show(); b.iL:Show(); b.iR:Show()
  b.iT:SetAlpha(ra); b.iB:SetAlpha(ra); b.iL:SetAlpha(ra); b.iR:SetAlpha(ra)
end

-- The badges of a cell the addon did not build. The guild bank shows the game's own item
-- buttons, and the same strings go on them, in the same places, dressed by the same settings:
-- only the furniture has to be put up first, and this is that. The four edge lines that come
-- with it stay dark, because that window draws its own edge on the plate under the slot.
function ns.BadgeFurniture(b)
  if not b or b.borderFrame then return end
  attachBorder(b)
  ns.SetSlotBorder(b, 0, 0, 0, 0)
end

-- The tooltip build is the expensive half of this and the answer only moves when the item
-- gets bound, so the verdict is kept here, keyed on the item and on whether it is bound.
-- It cannot live on the cell meta: every repaint throws the meta's copy away, and while a
-- "warbound" search token sits in the box, every layout of the bags asked again per cell.
local wbMeta = {}

function ns.ClearWarboundMeta()
  wipe(wbMeta)
end

function ns.IsWarbound(bagID, slot, loc, bound, link)
  -- Forever has no account bindings: answered once here instead of letting every cell scan a tooltip
  -- line the client never writes.
  if ns.IsForever then return false end
  if not bound and loc and C_Item.DoesItemExist(loc) and C_Item.IsBoundToAccountUntilEquip
     and C_Item.IsBoundToAccountUntilEquip(loc) then
    return true
  end
  local key = link and (bound and (link .. "\1") or link) or nil
  local hit = key and wbMeta[key]
  if hit ~= nil then return hit end
  local bad = false
  -- The ring's own scan wants the very same tooltip for this piece, and it is read once: ns.TooltipDump keeps
  -- the answer for the link (see Items/ItemRules.lua), so whichever reader gets there first pays for it.
  if link and ns.TooltipDump then
    bad = ns.WarboundTooltip(ns.TooltipDump(link, bagID, slot)) and true or false
  end
  -- A slot whose item data has not landed scans as a plain item, so only a verdict read
  -- off a loaded item is worth keeping.
  if key and loc and C_Item.DoesItemExist(loc) then wbMeta[key] = bad end
  return bad
end

-- Empty cells of the recent rows look exactly like the grid, and the row label alone
-- was not enough to tell them apart. Only the empty ones carry the mark: an accent
-- line along the top edge of the ghost. A cell that holds an item shows nothing but
-- the item, its rarity border keeps its own color and nothing draws over it.
function ns.RecMark(b)
  if b.wpeRecMark then return end
  local t = b:CreateTexture(nil, "ARTWORK", nil, 5)
  t:SetColorTexture(Theme:C("accent"))
  Theme:Track(t, function(x) x:SetColorTexture(Theme:C("accent")) end)
  t:SetPoint("TOPLEFT")
  t:SetPoint("TOPRIGHT")
  ns.PixelLine(t, 1)
  b.wpeRecMark = t
end

function ns.SetSlotHighlight(b, on, alpha)
  if not on then
    if b.hl then b.hl:Hide() end
    return
  end
  if not b.hl then
    if not b.ringFrame then return end
    -- On the ring frame, above the border lines and the rarity ring it has always covered, and under
    -- every badge frame: the badges live on frames of their own now, and a highlight twenty levels up
    -- would wash them instead of the cell.
    b.hl = b.ringFrame:CreateTexture(nil, "ARTWORK", nil, 6)
    b.hl:SetAllPoints(b)
  end
  local a = Theme.colors.accent
  b.hl:SetColorTexture(a[1], a[2], a[3], alpha or 0.30); b.hl:Show()
end

-- The right click that uses an item runs in the game's own secure handler on
-- ContainerFrameItemButtonTemplate. That handler reads state off the button and
-- calls a protected function at the end, so one tainted read anywhere on its path
-- turns every later use into ADDON_ACTION_FORBIDDEN until the ui is reloaded, for
-- every container, not just the slot that was clicked. Never do any of this to a
-- button made from that template:
--   create it while InCombatLockdown() is true. Warm a pool out of combat instead.
--   SetScript any handler on it, or on its Cooldown child. HookScript only.
--   write a field the game's own item button owns. The template hands out plenty of them
--     by parentKey: Count, Stock, icon, IconOverlay, IconOverlay2, IconBorder,
--     IconQuestTexture, NormalTexture, HighlightTexture, Cooldown, JunkIcon, UpgradeIcon,
--     searchOverlay, ItemContextOverlay, flash, ExtendedSlot, plus its mixin methods and
--     the fields the game writes on the button itself, bagID, slotID and SplitStack among
--     them. Read the template xml for the patch you are writing for before you add a
--     name; that list is not complete and is not meant as a checklist.
--     Our own names sit beside them and are safe: holder, bg, cd, cdText, hl, ilvl, bind,
--     outfit, junk, blocked, searchMiss, styleGen, loc, link, meta, itemName, view,
--     and anything under the wpe prefix. Never a name that could belong to the template.
--     emptyBackgroundAtlas is the one sanctioned exception: it is the template's own
--     knob for the empty-slot watermark, only insecure paint code reads it, and there
--     is no other way to switch that watermark off. Clearing it is not always enough
--     on its own -- the client has already drawn the picture by then -- see the bare
--     cell below, which also takes the icon region down.
--   call SetBagID. The holder's SetID carries the bag id, GetBagID falls back to it.
-- Safe in and out of combat: SetID on the button and on the holder, RegisterForClicks,
-- RegisterForDrag, hooksecurefunc on child regions and animations, new wpe* fields.
-- Frames the game owns are the same story one level up, and the bank tab block in Bank.lua
-- holds those rules: no SetScript on them either, and never reparent one whose own code
-- finds its way about with GetParent.
local btnCount = 0
function ns.CreateItemButton(parent, bagID, slotIndex)
  btnCount = btnCount + 1
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetID(bagID)
  holder:SetSize(37, 37)
  local b = CreateFrame("ItemButton", "WarpeeItem"..btnCount, holder,
    "ContainerFrameItemButtonTemplate")
  b:SetID(slotIndex)
  b:SetAllPoints(holder)
  b.holder = holder
  b.wpeBagID = bagID
  b.bg = b:CreateTexture(nil, "BACKGROUND", nil, -1)
  b.bg:SetAllPoints(b)
  b.bg:SetColorTexture(Theme:C("slot"))
  b.bgBase = b:CreateTexture(nil, "BACKGROUND", nil, -2)
  b.bgBase:SetAllPoints(b)
  b.bgBase:SetColorTexture(Theme:C("slot"))
  local nt = b:GetNormalTexture()
  if nt then nt:SetAlpha(0) end
  b.emptyBackgroundAtlas = nil
  local ic = b.icon or _G[(b:GetName() or "").."IconTexture"]
  if ic then ic:ClearAllPoints(); ic:SetAllPoints(b) end
  attachBorder(b)
  local nm = b:GetName() or ""
  suppress(b.IconBorder);   suppress(_G[nm.."IconBorder"])
  -- EmptyBagIcon is the client's own picture of an empty slot, which the bag template brings in with it.
  -- An empty cell here wears the theme's fill instead, and a second picture of a slot over that fill is
  -- neither the theme's colour nor the style's: with the slot style on Transparent that picture was all
  -- that was left to see, and on every theme the cell read as the game's own. The fill is the slot's
  -- picture; the client's is taken down like the borders and the quest mark.
  suppress(b.EmptyBagIcon);  suppress(_G[nm.."EmptyBagIcon"])
  -- IconQuestTexture is the template's own field, so it is never written: it is killed on the
  -- button instead, which takes the game's animated quest border off a quest item. The mark is
  -- taken from the atlas sheet and not from the game's own quest picture: that picture has a
  -- glow painted around the glyph, and a glow baked into the art cannot be switched off.
  -- Size and nudge are the share of a slot the game's own mark holds; FitOverlays lays them on
  -- again on every pass, so the mark is cut for our slot at whatever size that slot is.
  suppress(b.IconQuestTexture);   suppress(_G[nm.."IconQuestTexture"])
  -- The template paints its own context fade in the game's interaction windows (item upgrade, the
  -- scrapper, a gem socket, the runeforge, void storage): a flat black at 0.8 over any cell the open
  -- window rejects. We already dim those cells ourselves through ContextBlocked, the same grey the bank
  -- and a search miss use, so the template's overlay only stacks a second, darker fade on top and the
  -- two windows end up looking different. Suppressed so one dim, ours, shows in every context. The bank
  -- never triggered it (its own path is not an ItemButtonUtil context), which is why it looked right.
  suppress(b.ItemContextOverlay)
  local quest = b.borderFrame:CreateTexture(nil, "OVERLAY", nil, 6)
  quest:SetAtlas("Crosshair_Quest_64")
  quest:SetSize(28, 28)
  quest:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", -5, 1)
  quest:Hide()
  b.wpeQuest = quest
  muteAnim(b.flashAnim)
  muteAnim(b.newitemglowAnim)
  local cd = b.Cooldown or _G[nm .. "Cooldown"]
  if cd then
    b.cd = cd
    -- The digit is the client's own countdown text and not a string of ours: it is drawn from the
    -- cooldown's start and duration by the game, so it is correct the moment a cell is shown again
    -- after the window was shut, it costs nothing per tick in Lua, and a cell keeps no state of its
    -- own to lose. A string of ours had to be fed by a ticker that stopped with the window, and a
    -- long cooldown answers no event while the window is away -- the client only speaks when one
    -- starts or ends -- so the number stayed gone until something else repainted the cell. What is
    -- ours is only how it looks (colour, font, outline and size, all in cdFont), plus the one case
    -- where the number goes away: the wand's own global cooldown, cleared with the swirl.
    cd:SetHideCountdownNumbers(false)
    cd:SetDrawEdge(true)
    cd:Clear()
    -- The countdown text itself is looked for on the first paint (cdFont), not here: some clients
    -- create it only once a cooldown has been set, and a cell is built before that ever happens.
  end
  b:RegisterForClicks(unpack(ns.CLICKS_SLOT))
  b.wpeClicks = ns.CLICKS_SLOT
  b.wpeNoSell = false
  b.wpeLockable = true
  b:RegisterForDrag("LeftButton")
  return b
end

-- Show the hover tip of the cell already under the pointer after a pass repaints it. A move that lands
-- an item in the cell under a resting cursor never makes the mouse enter that cell -- it was entered
-- while the cell was empty or bare -- so the template's OnEnter has already run and the tip stays down
-- until the pointer leaves and comes back. A cursor holding a piece is mid drag and keeps the tip
-- hidden, as the template does. The caller may name the cell it found under the pointer (the grouped view
-- covers the cells with a drop zone, where mouse focus is the zone and no cell is under it); otherwise the
-- cell is read off the mouse focus so a window lying underneath another cannot answer for it.
function ns.RefreshCellTip(frame, cell)
  if not (frame and frame:IsShown()) then return end
  if CursorHasItem() then return end
  -- GetMouseFocus is gone from the modern client (11.0.0); ns.MouseFoci reads the replacement and the
  -- old call alike. Any region inside this window means the pointer is over it; a window lying under
  -- another one is not answered for.
  local foci = ns.MouseFoci()
  if foci then
    local over = false
    for i = 1, #foci do
      local p = foci[i]
      -- The focus itself can be a frame the game keeps forbidden to addons (a UI widget's bar from a world
      -- quest, a secure frame), where GetParent throws; ns.ParentOf reads the step through the client's guard
      -- and gives nil there, which ends the walk on the "not ours" answer instead of taking the window down.
      while p and p ~= frame do p = ns.ParentOf(p) end
      if p == frame then over = true; break end
    end
    if not over then return end
  end
  local b = cell
  if not b then
    for i = 1, #(foci or {}) do
      local p = foci[i]
      while p and p ~= frame do
        if p.wpeBagID and not p.wpeBare and p.GetID then b = p; break end
        p = ns.ParentOf(p)
      end
      if b then break end
    end
  end
  if not b or b == frame then return end
  -- A cell with no container behind it cannot answer, and the caller that named it may not know that:
  -- a snapshot cell is a record key drawn from what another character had, so it carries no wpeBagID,
  -- and the bags' own hit test reads rectangles, not containers -- it names the snapshot pool all the
  -- same. The same guard the focus walk above uses. Without it the read below asks C_Container for a
  -- bag of nil and throws on every pass that runs while the pointer rests over an alt's cell.
  if not b.wpeBagID then return end
  local info = C_Container.GetContainerItemInfo(b.wpeBagID, b:GetID())
  if not (info and (info.hyperlink or info.itemID)) then return end
  if GameTooltip:IsShown() and GameTooltip:GetOwner() == b then return end
  -- The entry rebuilds the whole tip through the game's own UpdateTooltip, and a recipe's materials and
  -- requirement lines are streamed in after that build: calling it again on the next pass wipes them and the
  -- tip visibly jumps. A resting pointer over a repainting grid asks for this many times a second, so a cell
  -- gets one build per window and keeps it.
  local now = GetTime and GetTime() or 0
  if b.wpeTipAt and now - b.wpeTipAt < 0.5 then return end
  b.wpeTipAt = now
  local enter = b.GetScript and b:GetScript("OnEnter")
  if enter then enter(b) end
  -- A tip that is already up is left alone, whoever owns it. Rebuilding it a frame after it appeared costs
  -- more than a redraw: the client fills the crafting half of a recipe's tip asynchronously (the materials
  -- list, the profession requirement), and a rebuild that lands before those lines stream in shows the tip
  -- without them -- which is the line that jumps while the pointer rests on a recipe.
  if GameTooltip:IsShown() then return end
  GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
  GameTooltip:SetBagItem(b.wpeBagID, b:GetID())
  GameTooltip:Show()
end

local vaultCount = 0
function ns.CreateVaultButton(parent)
  vaultCount = vaultCount + 1
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(37, 37)
  local b = CreateFrame("ItemButton", "WarpeeVault" .. vaultCount, holder)
  b:SetAllPoints(holder)
  b.holder = holder
  b.vault = true
  b.bg = b:CreateTexture(nil, "BACKGROUND", nil, -1)
  b.bg:SetAllPoints(b)
  b.bg:SetColorTexture(Theme:C("slot"))
  b.bgBase = b:CreateTexture(nil, "BACKGROUND", nil, -2)
  b.bgBase:SetAllPoints(b)
  b.bgBase:SetColorTexture(Theme:C("slot"))
  local nt = b:GetNormalTexture()
  if nt then nt:SetAlpha(0) end
  local ic = b.icon or _G[(b:GetName() or "") .. "IconTexture"]
  if ic then ic:ClearAllPoints(); ic:SetAllPoints(b) end
  attachBorder(b)
  local nm = b:GetName() or ""
  suppress(b.IconBorder);   suppress(_G[nm .. "IconBorder"])
  b:RegisterForClicks("AnyUp")
  b:SetScript("OnClick", function(s)
    if s.vaultLink then HandleModifiedItemClick(s.vaultLink) end
  end)
  b:SetScript("OnEnter", function(s)
    ns.SetSlotHighlight(s, true)
    if not s.vaultLink then return end
    GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
    if s.vaultLink:find("battlepet:", 1, true) and BattlePetToolTip_ShowLink then
      BattlePetToolTip_ShowLink(s.vaultLink)
    else
      GameTooltip:SetHyperlink(s.vaultLink)
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function(s)
    ns.SetSlotHighlight(s, false)
    GameTooltip:Hide()
    if BattlePetTooltip then BattlePetTooltip:Hide() end
  end)
  return b
end
-- A cell for a slot the container answers nothing for. An empty slot holds no item, so it needs nothing
-- the template exists for: no secure click handler to use one, no cooldown to time it, no quest mark, no
-- count, no badge, no flash -- and none of the regions, texts and animations that carry them. What is left
-- of a slot's look is ours: the fill, the base under the tiles, four lines of edge. The mouseover
-- highlight is not the template's either -- it belongs to the client's own ItemButton widget, which every
-- cell here is built from -- so a bare cell lights up on hover, and presses down, with the same pictures a
-- heavy one does.
--
-- Nothing may hand this cell a slot that holds something. Which kind draws a slot is the pass's choice (see
-- Acquire in Bank.lua, which reads the slot once and sends the plan entry to one pool or the other), and
-- every path that repaints a single cell in place asks for a pass instead when the cell it found is bare:
-- an item has arrived in that slot and this cell has no way to draw it.
local bareCount = 0
local function bareLine(bf)
  return borderLine(bf, 2, "ARTWORK")
end

-- What an empty slot answers, since no template answers for it. The game's own cell handles both gestures in
-- ContainerFrameItemButton_OnClick, and this is that behaviour narrowed to what an empty slot can mean: a
-- left click with a piece held -- and equally a drag released over the cell, which the template routes
-- through that same handler -- is a "set it here", so it goes to the View's exact-slot placement
-- (PlaceInSlot: the same forward the grouped view gives a release over a live cell, so a grid drop and a
-- grouped drop land alike), while a click with nothing held has nothing to pick up and a right click on an
-- empty slot means nothing at all. Shared by every cell of the pool, so a cold open pays no closure per cell.
local function bareDrop(cell)
  ns.Bank:PlaceInSlot(cell.wpeBag, cell.wpeSlot)
end
local function bareClick(cell, button)
  if button == "LeftButton" then bareDrop(cell) end
end

function ns.CreateBareCell(parent)
  bareCount = bareCount + 1
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(37, 37)
  local b = CreateFrame("ItemButton", nil, holder)
  b:SetAllPoints(holder)
  b.holder = holder
  b.wpeBare = true
  b.bg = b:CreateTexture(nil, "BACKGROUND", nil, -1)
  b.bg:SetAllPoints(b)
  b.bgBase = b:CreateTexture(nil, "BACKGROUND", nil, -2)
  b.bgBase:SetAllPoints(b)
  local nt = b:GetNormalTexture()
  if nt then nt:SetAlpha(0) end
  -- The widget's own watermark for an empty slot, switched off the way the heavy factory switches it off:
  -- the fill under it is the picture of a slot, and a second picture over the same square is neither one.
  b.emptyBackgroundAtlas = nil
  -- The field alone is not enough on a cell that never hands the widget an item. The watermark is not a
  -- region of its own: the client paints it into the icon from the empty atlas the button carries, and
  -- clearing the field only tells the next SetItemButtonTexture that there is nothing to draw. The heavy
  -- factory gets that next call on
  -- every pass; nothing paints a bare cell after it is built, so the picture drawn at build time stood over
  -- the theme's fill and every theme there looked like Blizzard's. The region is taken down by hand here --
  -- an empty cell never draws an icon, so nothing is lost by it.
  local ic = iconOf(b)
  if ic then
    ic:ClearAllPoints(); ic:SetAllPoints(b)
    if ic.SetTexture then pcall(ic.SetTexture, ic, nil) end
    if ic.SetAtlas then pcall(ic.SetAtlas, ic, nil) end
    ic:Hide()
  end
  -- The four lines of the empty look, on the cell itself. A heavy cell hangs them on a ring frame of its
  -- own, since the ring of a rarity and its keyline live there too; an empty slot wears no ring, so that
  -- frame would hold these four and nothing else, and every frame of the pool is paid for on a cold open.
  -- The shared highlight and the drop wash both reach for ringFrame, so the cell answers for that frame.
  b.ringFrame = b
  b.bT = bareLine(b); b.bT:SetPoint("TOPLEFT");    b.bT:SetPoint("TOPRIGHT");    ns.PixelLine(b.bT, 1)
  b.bB = bareLine(b); b.bB:SetPoint("BOTTOMLEFT"); b.bB:SetPoint("BOTTOMRIGHT"); ns.PixelLine(b.bB, 1)
  b.bL = bareLine(b); b.bL:SetPoint("TOPLEFT");    b.bL:SetPoint("BOTTOMLEFT");  ns.PixelLine(b.bL, 1, "w")
  b.bR = bareLine(b); b.bR:SetPoint("TOPRIGHT");   b.bR:SetPoint("BOTTOMRIGHT"); ns.PixelLine(b.bR, 1, "w")
  b:RegisterForClicks(unpack(ns.CLICKS_SLOT))
  b.wpeClicks = ns.CLICKS_SLOT
  b:RegisterForDrag("LeftButton")
  -- The two gestures an empty slot owes a live cell, in place of the template's: a release and a left click
  -- both mean "set it here" (bareDrop above), and the right click keeps meaning nothing.
  b:SetScript("OnReceiveDrag", bareDrop)
  b:SetScript("OnClick", bareClick)
  return b
end

-- The whole picture of an empty slot: the two calls the heavy cell's own empty branch makes, and the same
-- colours it makes them in. No guard and no record -- the edge carries its own colour guard on the cell,
-- and a bare cell is painted only by a pass that reached it at all.
function ns.PaintBareCell(b)
  ns.PaintSlotBg(b)
  ns.SetSlotBorder(b, Theme:C("emptyLine"))
  if b:GetAlpha() ~= 1 then b:SetAlpha(1) end
end

-- The cell the badge numbers below are written for, and the one every window scales away
-- from. It is not the bags' own default size (DEFAULTS.iconSize): that one is a setting a
-- player can move, and a reference that moved with it would drag every other window along
-- the moment the bags were resized. This one is a constant, so a badge tuned to 13px stays
-- 13px in the bags whatever the bags are set to, and reads as the same share of the cell
-- everywhere else.
ns.DEFAULT_CELL = 37
local DEFAULT_CELL = ns.DEFAULT_CELL
-- Outside this a number is not a cell size but a broken save or a profile code written by
-- hand, and it would end up as a divisor.
local REF_MIN, REF_MAX = 16, 64

local function validRef(r)
  return type(r) == "number" and r == r and r >= REF_MIN and r <= REF_MAX
end

local function cellOf(b)
  -- pxSize is the size the grid settled on after pixel snapping, which is the cell the badge
  -- is actually drawn in; the setting it came from can be half a pixel away from it. wpeCell is
  -- for a window whose cells are neither the bags' nor its own view's, which is the pocket: a
  -- pocket set to another size would otherwise have its badges measured against the bags.
  return b.wpeCell or (b.view and b.view.iconSize)
         or ns.Bags.pxSize or ns.Bags.iconSize or DEFAULT_CELL
end

-- The placement and size columns here are the factory values themselves, not a second opinion
-- about them: Core.lua builds DEFAULTS.badge out of ns.BadgeDefaults(), the panel draws its
-- preview from the same rows, and ns.BadgeMigrate back-fills a partial saved table from them.
-- Change a number here and every one of those paths moves together, so a profile created before
-- a badge key existed lands on the same placement as a freshly installed one.
-- m is the smallest size the badge may be drawn at, the same kind of floor the two textures
-- below already had, and ref is the cell their s, x and y are written against. Read the pair
-- together: s is pixels at a cell of ref, and ns.BadgeSize turns that into pixels at the cell
-- the badge actually lands in.
local BADGES = {
  -- The two numbers ship as they are worn on the default cells: 12px, centred on the bottom-right
  -- corner of the cell, eighteen pixels in and two pixels up. a = "center" is what makes the number
  -- grow both ways from that point rather than away from the corner alone.
  { key = "ilvl",   n = "Item level",  p = "447",  c = "BOTTOMRIGHT", x = -18, y = 2, s = 12,
    a = "center", m = 8, ref = DEFAULT_CELL,
    t = "Item level on gear, and a keystone's level." },
  { key = "count",  n = "Stack count", p = "1000", c = "BOTTOMRIGHT", x = -18, y = 2, s = 12,
    a = "center", m = 8, ref = DEFAULT_CELL,
    t = "How many items the stack holds." },
  { key = "bind",   n = "Binding",     p = "BoE",  c = "TOPLEFT",     x = 14, y = -2, s = 10,
    a = "center", m = 8, ref = DEFAULT_CELL,
    t = "BoE while unbound, WuE for warbound until equipped, BoA for account bound." },
  { key = "outfit", n = "Gear set",    p = "Myth", c = "TOPLEFT",     x = 2,  y = -2, s = 10,
    k = 4, a = "left", m = 8, ref = DEFAULT_CELL,
    t = "The equipment set the item belongs to, cut to a few letters." },
  -- The coin and the padlock are two states of one carousel and never share a cell, so they share one
  -- badge row. fixed: the badge is the only sign an alt-click landed, so the panel cannot hide it.
  { key = "sell",    n = "Sale mark", tex = true, fixed = true,
    -- Half the cell, not two fifths: the padlock's keyhole is the only part of the art that cannot be read
    -- at 15 points (1.9px of hole, then the client's mip level turns it to mush), and the mark is the one
    -- badge whose whole meaning rides on that hole. At 0.5 the same art reads at every cell size the grid
    -- ships, and the coin on the other face of the carousel grows with it, as it always has.
    c = "TOPRIGHT", x = -1, y = -1, s = 0.5, m = 10,
    t = "A coin on the items you marked for sale. The junk coin sits in the same spot." },
}
-- The junk coin is not an editable badge: no chip, no place in the draw order, just a marker toggled in
-- Items > Markers that wears the same coin on grey items. Its def exists so MarkJunk can size and place it
-- through the shared badge path, with on held true because the real gate is ns.Bags.junkCoin. It follows the
-- sale mark's record -- the two coins are one mark on two triggers -- so resizing or dragging cannot drift them
-- apart, and the s/m below are only the fallback when that record is missing.
local JUNK = { key = "junk", n = "Junk coin", tex = true, on = true, follow = "sell",
  c = "TOPRIGHT", x = -1, y = -1, s = 0.4, m = 8 }
local BADGE = {}
for _, d in ipairs(BADGES) do BADGE[d.key] = d end
BADGE[JUNK.key] = JUNK
ns.BADGES, ns.BADGE = BADGES, BADGE
ns.BADGE_CORNERS = { TOPLEFT = true, TOPRIGHT = true,
                     BOTTOMLEFT = true, BOTTOMRIGHT = true }
ns.BADGE_ALIGNS = { left = true, center = true, right = true }

local ALIGN_POINT = {
  TOP    = { left = "TOPLEFT",    center = "TOP",    right = "TOPRIGHT" },
  BOTTOM = { left = "BOTTOMLEFT", center = "BOTTOM", right = "BOTTOMRIGHT" },
}

-- The order the badges the player can edit draw in, the first being over the rest. The stack count is
-- not in it: it is the game's own string on the button, under every frame of ours, and putting it in the
-- order would mean drawing a number of our own. The junk coin left the panel for its own marker toggle,
-- so it is not here either: it draws in the place its follower gives it (ns.BadgeOrderSlot), and a saved
-- order that still lists it has the key dropped by ns.BadgeOrder.
ns.BADGE_ORDER = { "sell", "outfit", "bind", "ilvl" }
local ORDER_SET = {}
for _, k in ipairs(ns.BADGE_ORDER) do ORDER_SET[k] = true end

-- The player's order, normalized: keys that are no longer badges dropped, anything missing appended in the
-- shipped order, so a profile written before a badge existed still answers for every one of them. Always a
-- fresh list, since the caller that reorders writes into it and the shipped order is not the player's.
function ns.BadgeOrder()
  local t = WarpeeDB and WarpeeDB.badgeOrder
  local out, seen = {}, {}
  if type(t) == "table" then
    for _, k in ipairs(t) do
      if ORDER_SET[k] and not seen[k] then seen[k] = true; out[#out + 1] = k end
    end
  end
  for _, k in ipairs(ns.BADGE_ORDER) do if not seen[k] then out[#out + 1] = k end end
  return out
end

-- Read once and kept, because the paint path asks it per badge per cell and the walk allocates. Bumped
-- wherever the order is written or the profile changes.
local ORDER, ORDER_AT
function ns.BadgeOrderBump() ORDER, ORDER_AT = nil, nil end
function ns.BadgeOrderAt(key)
  if not ORDER then
    ORDER = ns.BadgeOrder()
    ORDER_AT = {}
    for i, k in ipairs(ORDER) do ORDER_AT[k] = i end
  end
  return ORDER_AT[key], #ORDER
end

-- Where a badge draws in the stack, for a badge the player cannot order at all. One with a row of its own
-- answers from the order; the junk coin has no row, and falling through to the floor put it under every
-- badge -- including the plain numbers -- while the sale mark it belongs to could be anywhere. So it takes
-- the place just under the badge it follows: one mark on two triggers, and the coin the player moved is
-- still the one it sits under. At the bottom of the order that place is the floor, which is where it was.
function ns.BadgeOrderSlot(key)
  local at, n = ns.BadgeOrderAt(key)
  if at then return at, n end
  local d = BADGE[key]
  local f = d and d.follow
  if f then
    local fat = ns.BadgeOrderAt(f)
    if fat then return fat + 1, n end
  end
  return at, n
end

function ns.BadgePoint(g)
  local c = g.c or "TOPLEFT"
  local row = ALIGN_POINT[c:find("TOP") and "TOP" or "BOTTOM"]
  return row[g.a or ""] or c
end

local BADGE_FIELDS = { "c", "x", "y", "s", "ref" }
local BADGE_LEGACY = {
  ilvl  = { c = "ilvlAnchor",  x = "ilvlX",  y = "ilvlY",  s = "ilvlSize"  },
  count = { c = "countAnchor", x = "countX", y = "countY", s = "countSize" },
}

function ns.BadgeDefaults()
  local t = {}
  for _, d in ipairs(BADGES) do
    t[d.key] = { c = d.c, x = d.x, y = d.y, s = d.s, k = d.k, a = d.a, ref = d.ref, on = true }
  end
  return t
end

function ns.BadgeMigrate(db, t)
  for _, d in ipairs(BADGES) do
    local g = t[d.key]
    if type(g) ~= "table" then g = {}; t[d.key] = g end
    local old = BADGE_LEGACY[d.key]
    -- ref is not in BADGE_LEGACY and never had a top-level key of its own, so the legacy
    -- read below has to ask whether this field has one before it indexes with it.
    local hadRef = g.ref ~= nil
    for _, f in ipairs(BADGE_FIELDS) do
      if g[f] == nil and old and old[f] then g[f] = db[old[f]] end
      if g[f] == nil then g[f] = d[f] end
    end
    if not d.tex then
      -- A badge saved before the column existed was written while looking at the bags, and
      -- the bags of that profile are its own iconSize. Read it from the profile and not from
      -- the live grid: this runs before Core.lua pushes a profile into Bags, so the live
      -- number still belongs to the profile being left.
      if not hadRef then
        local r = tonumber(db and db.iconSize)
        g.ref = validRef(r) and r or DEFAULT_CELL
      end
      -- The other way in is a profile code pasted by hand, and this number becomes a divisor.
      if not validRef(g.ref) then g.ref = DEFAULT_CELL end
    end
    if not ns.BADGE_CORNERS[g.c] then g.c = d.c end
    if d.a then
      if g.a == nil then
        g.a = (g.c):find("LEFT") and "left" or "right"
      elseif not ns.BADGE_ALIGNS[g.a] then
        g.a = d.a
      end
    end
    g.x, g.y = tonumber(g.x) or d.x, tonumber(g.y) or d.y
    g.s = tonumber(g.s) or d.s
    if d.k then g.k = tonumber(g.k) or d.k end
    g.on = g.on ~= false
  end
end

function ns.Badge(key)
  local d = BADGE[key]
  local t = ns.Bags and ns.Bags.badge
  local g = (t and t[key]) or d
  -- fixed: a profile still carrying "off" for the sale badge is overruled on every read.
  if d and d.fixed and not g.on then g.on = true end
  return g
end

-- The cell a badge's numbers were written for. Asked twice in a row it answers the same
-- thing, so nothing downstream can move on its own.
function ns.BadgeRef(d, g)
  local r = g and tonumber(g.ref)
  if not validRef(r) then r = d and tonumber(d.ref) end
  if not validRef(r) then r = DEFAULT_CELL end
  return r
end

-- The def and the record a badge takes its size, floor and reference cell from. A def carrying `follow`
-- borrows them from another badge instead of its own: the junk coin is the sale mark's coin on a different
-- trigger, it has no row in the editor to hold a share of its own, and without this the two coins drift
-- apart the first time the sale mark is resized. Everything else about the follower -- its corner, its
-- offsets -- still comes from its own def.
local function sizeSrc(key, g)
  local d = BADGE[key]
  if not d then return nil end
  local f = d.follow
  if f then
    local fd = BADGE[f]
    if fd then return fd, ns.Badge(f) end
  end
  return d, g or ns.Badge(key)
end

-- The only place a text badge's pixel size is worked out, so the grid, the panel preview and
-- the panel's hint cannot come apart. The second return says whether the floor is what holds
-- it: at or under the floor the badge stops shrinking with the cell, which is the one case
-- where the drawing parts company with the share of the cell everything else here follows.
function ns.BadgeSize(key, cell, g)
  local d, src = sizeSrc(key, g)
  if not d then return 0, false end
  if not (cell and cell > 0) then cell = DEFAULT_CELL end
  local raw = (tonumber(src and src.s) or d.s) * cell / ns.BadgeRef(d, src)
  local m = d.m or 8
  local px = math.floor(raw + 0.5)
  -- At the floor as well as under it: a badge drawn at the floor is one that will not shrink
  -- with the next smaller cell, whether the floor raised it or the share happened to land on it.
  if px <= m then return m, true end
  return px, false
end

-- How far the stored offsets travel with the cell. It is the cell's own ratio and not the one
-- the finished font size works out to: at a cell small enough to reach the floor the glyphs
-- stop shrinking while the cell keeps going, and a badge pinned to a corner has to keep going
-- with the cell or it drifts inwards. What it must not do is vanish, so the offset itself is
-- brought to the cell by ns.BadgeOffset, which keeps the floor of one pixel.
-- Textures keep their own offsets, which are the one-pixel nudges they are drawn with.
function ns.BadgeScale(cell, key, g)
  local d = BADGE[key]
  -- A share badge's offsets are the one-pixel nudges it is drawn with; a pixel badge's are written at the
  -- reference cell like a text badge's, so they travel with the cell the same way.
  if not d or (d.tex and not d.px) then return 1 end
  if not (cell and cell > 0) then return 1 end
  return cell / ns.BadgeRef(d, g or ns.Badge(key))
end

-- One stored offset, brought to the cell it is drawn in. It travels with the cell the way the size
-- does, but it never rounds away to nothing: an inset the player asked for stays an inset, so the
-- magnitude has a floor of one pixel. Rounding the product like any other number did the opposite --
-- both insets of a badge collapsed on the same tick, the moment the cell passed half the reference,
-- and the badge jumped a pixel down and a pixel into its corner, with its outline left on the border.
function ns.BadgeOffset(v, k)
  v = tonumber(v) or 0
  if v == 0 then return 0 end
  local n = math.floor(math.abs(v) * (tonumber(k) or 1) + 0.5)
  if n < 1 then n = 1 end
  return v < 0 and -n or n
end

local function utf8cut(s, n)
  local i, out, len = 1, 0, #s
  while i <= len and out < n do
    local c = s:byte(i)
    local step = 1
    if c >= 240 then step = 4 elseif c >= 224 then step = 3 elseif c >= 192 then step = 2 end
    i = i + step
    out = out + 1
  end
  return s:sub(1, i - 1)
end

function ns.BadgeSample(key)
  local d = BADGE[key]
  if not (d and d.p) then return nil end
  if d.k then
    local k = ns.Badge(key).k or d.k
    return utf8cut(ns.L["Mythical"], math.max(2, k))
  end
  return ns.L[d.p]
end

-- Every string a text badge can draw. One record is BoE on one piece, WuE on the next and BoA on an
-- account-bound one, and they are not the same width: a placement tuned on the narrow sample (BoE) let the
-- wide one (WuE) cross the cell's edge. The panel measures and shows all of them, so what is saved there fits
-- whichever one a piece wears (see OptionBadges).
local BIND_SAMPLES = { "BoE", "WuE", "BoA" }

function ns.BadgeSamples(key)
  local d = BADGE[key]
  if not (d and d.p) then return nil end
  if key == "bind" then
    local out = {}
    for _, k in ipairs(BIND_SAMPLES) do out[#out + 1] = ns.L[k] end
    return out
  end
  return { ns.BadgeSample(key) }
end

local function badgeObj(b, key)
  if key == "count" then return b.Count or _G[(b:GetName() or "") .. "Count"] end
  return b[key]
end

-- The rank's art fitted into one box. A rank is drawn on its own rectangle in the atlas -- two diamonds,
-- three, one -- so drawing every rank at one width (or at the atlas's own size) made the biggest one read
-- twice the smallest. Here the longest side is the pixel number the panel holds and the other follows the
-- art's own proportions, in whole pixels: the art is pixel-drawn, and a fractional size turns it to mush.
function ns.FitArt(t, px)
  if not t then return end
  px = tonumber(px) or 0
  if px < 1 then px = 1 end
  local w0, h0 = tonumber(t.wpeW0), tonumber(t.wpeH0)
  if not (w0 and h0 and w0 > 0 and h0 > 0) then
    t:SetSize(px, px)
    return
  end
  local k = px / math.max(w0, h0)
  t:SetSize(math.max(1, math.floor(w0 * k + 0.5)), math.max(1, math.floor(h0 * k + 0.5)))
end

function ns.ApplyBadge(b, key)
  local o = badgeObj(b, key)
  if not o then return end
  local d, g = BADGE[key], ns.Badge(key)
  local cell = cellOf(b)
  -- Everything below writes values that follow from the cell, the badge's own record, the point it hangs on and
  -- the cell's dim. While none of those moved, the anchor, the size and the draw sublevel are already what this
  -- call would write -- and re-writing them is what a warm open paid on every cell, four badges a cell:
  -- ClearAllPoints and SetPoint on 160 badges for a grid of forty. The signature is the list of values the dress
  -- sets, so a slider that moves or a cell that resizes makes it differ and the dress runs as it always did.
  local dimDress = (b.searchMiss or b.bagMiss) and true or false
  local k = 1
  local size
  if d.tex and d.px then
    -- As many pixels as the slider says at the cell in front of it, fitted into one box whatever the art's
    -- own rectangle is (ns.FitArt). Read through ns.BadgeSize, the same call the text badges use, so the
    -- share of the cell and the floor are worked out in one place only.
    size = ns.BadgeSize(key, cell, g)
    k = ns.BadgeScale(cell, key, g)
  elseif d.tex then
    -- The share comes through sizeSrc and not off this badge's own record: the junk coin follows the sale
    -- mark, and a follower reading its own def would ignore that and drift the moment the sale mark's
    -- slider moves. Its own floor still holds. No ref cell here -- a texture's size is already a share of
    -- the cell, which is what the ratio of one below keeps.
    local _, src = sizeSrc(key, g)
    size = math.max(d.m or 8, math.floor(cell * ((src and src.s) or d.s) + 0.5))
  else
    k = ns.BadgeScale(cell, key, g)
    size = ns.BadgeSize(key, cell, g)
  end
  local px, py = ns.BadgeOffset(g.x, k), ns.BadgeOffset(g.y, k)
  local pt = ns.BadgePoint(g)
  -- The player's order, carried as a draw sublevel on the badge itself (see ns.BadgeSub): no frame of its own,
  -- so the client's layout of the window has one fewer child per badge to walk. The coin's black copy goes one
  -- sublevel under its coin, and the padlock that stands in for the coin shares the coin's place.
  local at, n = ns.BadgeOrderSlot(key)
  local sub = ns.BadgeSub(at, n)
  local bg
  if key == "sell" then bg = b.sellBg elseif key == "junk" then bg = b.junkBg end
  local lk = (key == "sell") and b.sellLock
  -- ns.BlockGen is not in here: it is bumped on every pass, so a signature that carried it would differ every
  -- time and the dress would run as before -- which is exactly how the first cut of this changed nothing.
  local sig = ("%s|%.0f|%.0f|%s|%s|%s|%s|%s"):format(pt, px, py, tostring(size), sub,
    g.on and "1" or "0", dimDress and "1" or "0", tostring(cell or 0))
  local sigs = b.wpeBadgeSig
  if sigs and sigs[key] == sig then
    -- The dim record still rides along: the search pass reads it to decide whether a cell needs repainting, and
    -- a dress that matched has already left the dimension this call would write.
    b.wpeBadgeDim, b.wpeBadgeDimGen = dimDress, (ns.BlockGen or 0)
    return
  end
  if not sigs then
    sigs = {}
    b.wpeBadgeSig = sigs
  end
  sigs[key] = sig
  if d.tex and d.px then
    ns.FitArt(o, size)
  elseif d.tex then
    o:SetSize(size, size)
  else
    ns.SetOutlined(o, size)
    -- Dressed with the size rather than once at birth: a badge is handed a new face and a new place on
    -- every pass, so the tone rides the same call and nothing has to remember it went dim.
    if key == "ilvl" then o:SetTextColor(ILVL_INK[1], ILVL_INK[2], ILVL_INK[3], ILVL_INK[4]) end
  end
  o:ClearAllPoints()
  o:SetPoint(pt, b, g.c, px, py)
  -- Dim-aware for free: this call is paid by every dress anyway, so the value it carries follows the
  -- cell's dim and a badge dressed onto a dimmed cell lands dimmed. The record rides along, so the
  -- search pass (PaintBadgeDim) does not re-hang what the dress just hung; the coin shadow below mirrors
  -- the coin's own alpha and follows it with no call of its own.
  o:SetAlpha(g.on and (dimDress and ns.BADGE_DIM or 1) or 0)
  b.wpeBadgeDim, b.wpeBadgeDimGen = dimDress, (ns.BlockGen or 0)
  -- The black copy under a coin badge: the mark lands on the item's own art, and on a bright icon the rim
  -- struck in the bake is not enough to hold it off the picture, so the same art is painted black
  -- underneath, one whole physical pixel proud on every side. A whole pixel and not a share of the badge:
  -- a share steps between one and two as the cell resizes, and the halo it threw drifted with the step.
  -- A texture cannot be a parent, so the copy is placed off the coin's own centre instead.
  if bg then
    local u = ns.PX(b, 1)
    bg:SetSize(ns.SnapValue(b, o:GetWidth() + 2 * u), ns.SnapValue(b, o:GetHeight() + 2 * u))
    bg:ClearAllPoints()
    bg:SetPoint("CENTER", o, "CENTER", 0, 0)
    bg:SetAlpha(o:GetAlpha())
  end
  -- The padlock shares the sell badge's rect: it is sized and placed to the coin it stands in for.
  if lk then
    local w, h = o:GetWidth(), o:GetHeight()
    lk:SetSize(w, h)
    lk:ClearAllPoints()
    lk:SetPoint("CENTER", o, "CENTER", 0, 0)
  end
  o:SetDrawLayer("OVERLAY", sub)
  if bg then bg:SetDrawLayer("OVERLAY", math.max(0, sub - 1)) end
  if lk then lk:SetDrawLayer("OVERLAY", sub) end
end

-- A window that lands on a new cell size has to ask for a re-dress, because the badges are
-- dressed behind this counter: without the bump a window that resized its cells keeps its
-- badges drawn for the size it had before.
function ns.BumpCellSize()
  if ns.Bags then ns.Bags.styleGen = (ns.Bags.styleGen or 0) + 1 end
end

local function decorated(t)
  if not (t and t:IsShown()) then return false end
  return not tierAtlas(t)
end

-- The zoom unit was re-scaled once: one now draws the icon 8% over each side, which is
-- what the old 1.19 drew, and a decoration zooms exactly like everything else.
local ZOOM_UNIT = 1.19

-- The crop last written is read back before it is trusted. The cell is cast from the client's own item
-- button, and that button stamps its default rectangle on the icon whenever it is handed an item -- on
-- some builds after this pass has already run. The remembered zoom is then a statement about what was
-- asked for, not about what is on screen, and a session could open with the client's crop standing in for
-- the setting until some later change moved the zoom and forced a second pass.
local function cropIs(ic, crop)
  if not crop then return false end
  local l, r, t, bo = ic:GetTexCoord()
  -- Nothing to compare when the texture will not say: the record below is then the only word there is.
  if not (l and r and t and bo) then return true end
  local eps = 1e-4
  return math.abs(l - crop[1]) <= eps and math.abs(r - crop[2]) <= eps
     and math.abs(t - crop[3]) <= eps and math.abs(bo - crop[4]) <= eps
end

function ns.ApplyIconZoom(b)
  local ic = b.icon or _G[(b:GetName() or "") .. "IconTexture"]
  if not ic then return end
  local z = (ns.Bags.iconZoom or 1) * ZOOM_UNIT
  local sz = cellOf(b)
  if b.zoomFor == z and b.zoomSize == sz and cropIs(ic, b.zoomCrop) then return end
  b.zoomFor, b.zoomSize = z, sz
  ic:ClearAllPoints()
  if z > 1 then
    local t = (1 - 1 / z) / 2
    ic:SetTexCoord(t, 1 - t, t, 1 - t)
    ic:SetAllPoints(b)
  elseif z < 1 then
    local inset = math.max(ns.PX(b, 1), ns.SnapValue(b, (1 - z) * sz / 2))
    ic:SetTexCoord(0, 1, 0, 1)
    ic:SetPoint("TOPLEFT", b, "TOPLEFT", inset, -inset)
    ic:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -inset, inset)
  else
    ic:SetTexCoord(0, 1, 0, 1)
    ic:SetAllPoints(b)
  end
  local tc = { ic:GetTexCoord() }
  b.zoomCrop = (tc[4] ~= nil) and tc or nil
end

function ns.FitOverlays(b)
  local ic = iconOf(b)
  if not ic then return end
  local nm = b:GetName() or ""
  -- The two decor overlays follow the icon, so a zoomed icon carries the art with it.
  -- The craft tier is the exception: it is a small corner badge, not art that fills the
  -- icon, so whenever one of these overlays carries a tier atlas it is pinned to the
  -- badge place instead, the same TOPLEFT (-3, 2) at the atlas's own size the game
  -- gives its own quality badge.
  local function fit(t)
    if not t then return end
    local da = (b.searchMiss or b.bagMiss) and ns.BADGE_DIM or 1
    if tierAtlas(t) then
      local art = t:GetAtlas()
      local h = b:GetHeight() or 37
      local k = h / 37
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", b, "TOPLEFT", -3 * k, 2 * k)
      t:SetAtlas(art, true)
      local w0, h0 = t:GetWidth() or 0, t:GetHeight() or 0
      if w0 > 0 and h0 > 0 then t:SetSize(math.max(1, w0 * k), math.max(1, h0 * k)) end
      t:SetAlpha(da)
      return
    end
    fitToIcon(t, ic)
    t:SetAlpha(da)
  end
  fit(b.IconOverlay or _G[nm .. "IconOverlay"])
  fit(b.IconOverlay2 or _G[nm .. "IconOverlay2"])
  local took = nil
  for _, key in ipairs(TIER_KEYS) do
    local t = b[key] or _G[nm .. key]
    if t then
      tierHook(t)
      -- The atlas the game is showing belongs to the link its own quality call was last given, and a cell
      -- moves on between calls, so a source is read as this cell's only when the show it carries was seen
      -- for the link the cell hands over now. A source that was here before any show was seen is the
      -- cell's first pass, which is this pass's own call and so this pass's own link. Otherwise the
      -- overlay belongs to the piece before, and taking it puts a rank on a piece that never had one.
      local stale = b.wpeTierSeen and b.wpeTierShown ~= b.wpeQualityLink
      if not took and not stale and t:IsShown() and tierAtlas(t) then took = t end
    end
  end
  if took then tierTake(b, took)
  elseif b.wpeTier then
    local t, src = b.wpeTier, b.wpeTier.wpeSrc
    -- The mirror belongs to the piece it was taken for. The game leaves its own atlas sitting on its
    -- texture when the cell moves to another item, so the source alone is not enough: without the link
    -- check the cell can keep a tier the new item never had.
    if b.wpeQualityLink and t:IsShown() and t.wpeW0 and src and tierAtlas(src)
       and t.wpeLink == b.wpeQualityLink then
      tierFit(b)
    else
      t:Hide()
      t.wpeSrc, t.wpeLink, t.wpeW0 = nil, nil, nil
    end
  end
  -- The cell changes size with the window setting, so the mark is measured off the cell on every
  -- pass. The atlas carries a margin of its own, so the texture is laid under the cell at a share
  -- of it rather than at full size: the glyph then lands at the two thirds of the cell the game's
  -- own mark takes. The nudge puts the middle of the mark where the game's own middle sits, 24% in
  -- from the left edge and 41% up from the bottom, both as a share of the cell, so neither the size
  -- nor the place drifts when the cell is resized.
  if b.wpeQuest then
    local h = b:GetHeight() or 37
    local s = math.max(10, math.floor(h * 0.76 + 0.5))
    b.wpeQuest:SetSize(s, s)
    b.wpeQuest:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", -0.14 * h, 0.03 * h)
  end
  fitToIcon(b.NewItemTexture or _G[nm .. "NewItemTexture"], ic)
  fitToIcon(b.BattlepayItemTexture or _G[nm .. "BattlepayItemTexture"], ic)
  if b.cd then fitToIcon(b.cd, ic) end
end

function ns.ApplyItemFont(b)
  if b.styleGen == ns.Bags.styleGen then return end
  b.styleGen = ns.Bags.styleGen
  for _, d in ipairs(BADGES) do ns.ApplyBadge(b, d.key) end
end

-- SetFont re-resolves the face and re-lays out the string every call, and the badges ask
-- for it far more often than they change: the cooldown digits alone would do it ten times
-- a second per slot. The last font that landed is remembered, so an unchanged one costs a
-- string compare. A new font path or size makes a new key on its own, so nothing has to be
-- told when the font changes.
function ns.SetOutlined(fs, size)
  if not fs then return end
  local path = ns.Fonts:Current()
  local key = path .. ":" .. tostring(size)
  if fs.wpeFontKey == key then return end
  fs.wpeFontKey = key
  fs:SetFont(path, size, ns.OutlineFlags())
end

function ns.FitCount(b, count)
  local c = b.Count or _G[(b:GetName() or "") .. "Count"]
  if not c then return end
  -- Size through the same call the badge is placed by. Writing the stored number straight onto
  -- the string would be the size for the reference cell, not the cell in front of them, and
  -- whichever of the two passes ran last is what the player saw.
  ns.SetOutlined(c, ns.BadgeSize("count", cellOf(b)))
  if not ns.Badge("count").on then c:SetText(""); return end
  -- A count past a stack can only come from a fold or a watched amount, and the game writes such a
  -- number with its own abbreviator: the suffix is the client's and the rounding is its own. Ours is
  -- the cell's own writing (see ns.ShortCount): exact up to four digits (a fold of 1500 says 1500),
  -- folded to a one-letter token from ten thousand, never past three digits, so however big a fold
  -- grows the corner holds it -- the exact figure stays with the stacks themselves. A plain stack
  -- stays exactly as the game wrote it -- it never passes a thousand.
  if (b.wpeForce or b.wpeTotal) and (tonumber(count) or 0) > 1000 then
    c:SetText(ns.ShortCount(count))
  end
end

function ns.FitIlvl(b, lvl)
  if not b.ilvl then return end
  ns.SetOutlined(b.ilvl, ns.BadgeSize("ilvl", cellOf(b)))
end

-- The countdown text is the client's, restyled to the cell it sits in: the font and outline come
-- from the badge size of the cell, which the player can change at any moment, so this is written on
-- every paint. ns.SetOutlined carries its own cache, so an unchanged font costs one table lookup, and
-- the number itself is never touched here -- the client keeps it current, which is also why a cell
-- that comes back after the window was shut shows the right time with no state of its own to restore.
local function cdFont(b)
  local fs = b.cdText
  if not fs and b.cd then
    -- The frame hands back the swipe and the countdown text, and the text can be created late (on
    -- some clients only once a cooldown has been set), so it is looked for again until it turns up.
    -- A client that keeps it elsewhere leaves the number in the game's own look, which is the way it
    -- looked before this restyle: nothing breaks, nothing is hidden.
    for _, r in ipairs({ b.cd:GetRegions() }) do
      if r and r.GetObjectType and r:GetObjectType() == "FontString" then fs = r; break end
    end
    fs = fs or b.cd.cooldownText
    if fs then
      b.cdText = fs
      fs:SetTextColor(Theme:C("text"))
    end
  end
  if fs then ns.SetOutlined(fs, ns.BadgeSize("count", cellOf(b))) end
end

-- Which cells may show a cooldown at all. GetContainerItemCooldown answers for every slot it is
-- asked about, and on this client it hands the global cooldown to gear and materials as readily as
-- to a potion: an item with no use spell can never start a cooldown of its own, so a swirl on such a
-- cell is always the global one borrowed from a spell just cast -- a wand's shot, a heal, anything --
-- and that is the swirl the bags must not draw. An item that can be used keeps whatever the client
-- reports, global or not: that countdown belongs to the thing the player is looking at, and hiding it
-- while a wand fires was hiding a real answer. The question is about the item, not the slot, so the
-- answer is kept by item id; the cooldown call itself is skipped for the cells that fail it.
local SPELL = {}
local function canCooldown(id)
  if not id then return true end
  local v = SPELL[id]
  if v ~= nil then return v end
  -- The item's data arrives on its own schedule; until it does, the cell is left with what it shows
  -- rather than losing a cooldown the item may really have.
  if not C_Item.GetItemInfo(id) then return true end
  v = (C_Item.GetItemSpell(id) and true) or false
  SPELL[id] = v
  return v
end

-- Using one item puts every item that shares its cooldown category on cooldown too, so a
-- single potion brings one of these calls for each of them, and the row keeps calling on every
-- SPELL_UPDATE_COOLDOWN after that. Restarting a swirl that is already running the same
-- countdown costs the same as starting it, so an unchanged pair is left alone.
function ns.UpdateCooldown(b)
  local cd = b.cd
  if not cd then return end
  -- An item that cannot be used never carries a cooldown of its own, so its slot is not even asked
  -- (below): the client would only report someone else's global cooldown there.
  -- The cell already carries the id of the piece it was painted with, so the cooldown pass does not
  -- have to ask the container who is in the slot again; only a cell with no matching meta falls back.
  local m = b.meta
  local id
  if m and m.id and m.link and m.link == b.link then id = m.id
  else id = C_Container.GetContainerItemID and C_Container.GetContainerItemID(b.wpeBagID, b:GetID()) end
  local start, duration, enable
  if canCooldown(id) then
    start, duration, enable = C_Container.GetContainerItemCooldown(b.wpeBagID, b:GetID())
  end
  if start and start > 0 and duration and duration > 0 and enable and enable ~= 0 then
    if b.wpeCdStart ~= start or b.wpeCdDur ~= duration then
      b.wpeCdStart, b.wpeCdDur = start, duration
      cd:SetCooldown(start, duration)
    end
    cdFont(b)
  elseif b.wpeCdStart then
    cd:Clear()
    b.wpeCdStart, b.wpeCdDur = nil, nil
  end
end

function ns.StopCooldown(b)
  if not b.cd then return end
  b.cd:Clear()
  b.wpeCdStart, b.wpeCdDur = nil, nil
end

local LOCK_ATLAS = { "bags-icon-lock", "Garr_LockedBuilding" }

function ns.BadgeArt(t, key)
  if not t then return end
  if key == "junk" then
  elseif key == "junk" then
    t:SetTexture([[Interface\AddOns\Warpee\Media\Icons\coin.tga]])
  elseif key == "lock" then
    if C_Texture and C_Texture.GetAtlasInfo then
      for _, a in ipairs(LOCK_ATLAS) do
        if C_Texture.GetAtlasInfo(a) then t:SetAtlas(a); return end
      end
    end
    t:SetTexture("Interface\\PetBattles\\PetBattle-LockIcon")
  elseif key == "sell" then
    -- Warpee's own coin, the one mark for the junk badge, the alt-click sale mark and the header's sell
    -- button alike. White metal with its rings struck black in the texel RGB, so one gold tint colours
    -- the body while the baked rings stay dark at any size -- the same two-channel trick the padlock uses.
    t:SetTexture([[Interface\AddOns\Warpee\Media\Icons\coin.tga]])
  end
end

local BIND_CACHE = {}
local ACCOUNT_BIND

local function accountBind(bt)
  if not ACCOUNT_BIND then
    ACCOUNT_BIND = {}
    local E = Enum and Enum.ItemBind
    if E then
      if E.ToWoWAccount then ACCOUNT_BIND[E.ToWoWAccount] = true end
      if E.ToBnetAccount then ACCOUNT_BIND[E.ToBnetAccount] = true end
    end
  end
  return bt ~= nil and ACCOUNT_BIND[bt] == true
end

local function bindType(link, itemID)
  if not link then return nil end
  local instant = ns.ItemInstant or (C_Item and C_Item.GetItemInfoInstant)
  local id = itemID or instant(link)
  if not id then return nil end
  local v = BIND_CACHE[id]
  if v ~= nil then return v end
  local bt = select(14, C_Item.GetItemInfo(link))
  if bt == nil then return nil end
  BIND_CACHE[id] = bt
  return bt
end

-- Account bound in the Battle.net or WoW-account sense, told apart from warbound-until-equipped.
-- The category engine reads this for its BoA rule; the bind lookup and its cache are shared with
-- the badge, so no second per-item call is spent.
function ns.IsAccountBound(link, itemID)
  return accountBind(bindType(link, itemID))
end

-- Warbound until equipped, told apart from plain account binding. ns.IsLinkWarbound answers
-- yes to both, so the plain account binds are subtracted. Only a reader holding a record that
-- predates the stored flag needs this: the badge asks the same question on the screen.
function ns.IsWueGear(link, itemID)
  if not link then return false end
  if accountBind(bindType(link, itemID)) then return false end
  return ns.IsLinkWarbound(link) and true or false
end

-- The three abbreviations are looked up rather than spelled out, so a locale can shorten
-- them its own way. Nothing ships the keys yet, and ns.L hands back the key itself when a
-- table has none, so today every client still draws BoE, WuE and BoA.
function ns.BindLabel(link, itemID, bound, wue)
  if not ns.Badge("bind").on then return nil end
  if wue and not bound then return ns.L["WuE"] end
  local bt = bindType(link, itemID)
  if accountBind(bt) then return ns.L["BoA"] end
  local E = Enum and Enum.ItemBind
  if not bound and E and E.OnEquip and bt == E.OnEquip then return ns.L["BoE"] end
  return nil
end

function ns.MarkBind(b, label, quality)
  local fs = b.bind
  if not fs then return end
  if not label then fs:SetText(""); return end
  ns.SetOutlined(fs, ns.BadgeSize("bind", cellOf(b)))
  fs:SetText(label)
  if label == ns.L["BoE"] and quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] then
    local c = ITEM_QUALITY_COLORS[quality]
    fs:SetTextColor(c.r, c.g, c.b)
  else
    fs:SetTextColor(Theme:C("azure"))
  end
end

local CUT, CUT_N = {}, nil

local function abbrev(name, n)
  if CUT_N ~= n then CUT, CUT_N = {}, n end
  local v = CUT[name]
  if not v then v = utf8cut(name, n); CUT[name] = v end
  return v
end

local function setLoc(packed)
  if type(packed) ~= "number" or packed <= 1 or not ItemLocation then return nil end
  local player, bank, bags, void, slot, bag
  if EquipmentManager_GetLocationData then
    local d = EquipmentManager_GetLocationData(packed)
    if not d then return nil end
    player, bank, bags, void = d.isPlayer, d.isBank, d.isBags, d.isVoidStorage
    slot, bag = d.slot, d.bag
  elseif EquipmentManager_UnpackLocation then
    player, bank, bags, void, slot, bag = EquipmentManager_UnpackLocation(packed)
  else
    return nil
  end
  if void or not slot then return nil end
  if bags and bag then return ItemLocation:CreateFromBagAndSlot(bag, slot) end
  if bank then
    local base = BankButtonIDToInvSlotID and BankButtonIDToInvSlotID(0)
    if not base then return nil end
    return ItemLocation:CreateFromBagAndSlot(-1, slot - base)
  end
  if player then return ItemLocation:CreateFromEquipmentSlot(slot) end
  return nil
end

local Sets = { map = {}, dirty = true, epoch = 0 }
ns.Sets = Sets

-- A renamed set moves no link, no count and no key on any cell: the map is rebuilt, but every cell that wears a
-- set name answers the paint guard with the same facts as before and keeps the old name until something else
-- moves the piece, which is why a rename sat on the row until a reload or an unequip. The epoch is that fact: it
-- moves whenever the sets can have changed, and a gear cell whose stamp is behind it is painted again. Only gear
-- can wear the name, so the other cells of the window pay one comparison and nothing else.
function Sets:Dirty()
  self.dirty = true
  self.epoch = self.epoch + 1
end

function Sets:Map()
  if not self.dirty then return self.map end
  self.dirty = false
  local m = self.map
  for k in pairs(m) do m[k] = nil end
  local E = C_EquipmentSet
  local G = C_Item and C_Item.GetItemGUID
  if not (E and G and E.GetEquipmentSetIDs and E.GetItemLocations) then return m end
  for _, id in ipairs(E.GetEquipmentSetIDs()) do
    local name = E.GetEquipmentSetInfo(id)
    local locs = name and E.GetItemLocations(id)
    if locs then
      for _, packed in pairs(locs) do
        local loc = setLoc(packed)
        if loc and C_Item.DoesItemExist(loc) then
          local ok, guid = pcall(G, loc)
          if ok and guid and not m[guid] then m[guid] = name end
        end
      end
    end
  end
  return m
end

function ns.OutfitLabel(loc, itemID)
  local g = ns.Badge("outfit")
  if not (g.on and loc and itemID and ns.GearItem(itemID)) then return nil end
  local m = Sets:Map()
  if not next(m) then return nil end
  local G = C_Item and C_Item.GetItemGUID
  if not G then return nil end
  local ok, guid = pcall(G, loc)
  local name = (ok and guid) and m[guid] or nil
  if not name then return nil end
  return abbrev(name, g.k or 4)
end

function ns.MarkOutfit(b, label)
  if not b.outfit then return end
  if label then ns.SetOutlined(b.outfit, ns.BadgeSize("outfit", cellOf(b))) end
  b.outfit:SetText(label or "")
end

-- The one gold the carousel wears: the sell coin, the junk coin and the padlock are all tinted with it,
-- so the two faces of the mark and the junk marker read as one trade told apart by shape, not colour. A
-- flat literal and not a theme key: these sit on item icons, not themed chrome, and the three must match
-- each other exactly rather than the window ink.
-- The game's own money gold -- GOLD_COLOR in Blizzard's constants, the |cffffd100 every gold amount in
-- the UI is written in. The blue channel must be zero: any blue washes the coin to a pale cream next
-- to the client's own gold, and it stops reading as gold.
local COIN_GOLD = { 1.0, 0.82, 0.0 }
-- Exported so the header's sell coin can wear the very same gold as the two marks on the items: a second
-- literal in Bags.lua would drift from this one on the next tweak.
ns.COIN_GOLD = COIN_GOLD
-- The header coin's hover: the same gold lifted toward white, not a different hue -- under the pointer
-- the mark still has to be the yellow of the badge on the item beside it.
ns.COIN_GOLD_HOT = { 1, 0.92, 0.30 }

-- The junk coin wears the game's own COPPER -- eda55f, the colour every copper amount in the UI is
-- written in, and the same copper the addon's money text is painted with (ns.COIN_HEX.c, spelled out here
-- because Bags.lua loads after this file; the two must be changed together). It says what the mark means:
-- a piece the RULES would sell is worth coppers, one the player marked by hand is worth gold -- and at
-- badge size a copper coin and a gold coin are told apart at a glance; a deeper gold is not distinct
-- enough. The mark is one coin; its metal says which of the two triggers put it there.
local COIN_COPPER = { 0.929, 0.647, 0.373 }
ns.COIN_COPPER = COIN_COPPER

-- A coin and the black copy under it are one mark: showing or hiding the coin moves the copy with it, so
-- the two can never come apart and leave a black coin on a cell whose mark has gone.
local function showCoin(main, bg, on)
  if main then main:SetShown(on) end
  if bg then bg:SetShown(on) end
end

function ns.MarkJunk(b, quality)
  -- The carousel is the older claim on this corner: a piece it holds -- marked or locked -- is never also
  -- drawn as "the rules would sell it". Without this the junk coin stayed under the sale coin or the
  -- padlock and the two read as one fat mark (gold multiplies over gold), which is what the owner saw.
  -- wpeLocked is asked as well as wpeSell so a locked piece keeps its corner bare even with the sale mark
  -- switched off in the panel: the rules are not going to sell it, and the coin would say they were.
  -- Asked off the cell because MarkSell runs first and leaves both verdicts there.
  if not (ns.Bags.junkCoin and quality == 0 and not b.wpeSell and not b.wpeLocked) then
    showCoin(b.junk, b.junkBg, false)
    return
  end
  if not b.junk then
    if not b.borderFrame then return end
    local f = ns.BadgeFrame(b, "junk")
    b.junkBg = f:CreateTexture(nil, "OVERLAY", nil, 4)
    ns.BadgeArt(b.junkBg, "junk")
    b.junkBg:SetVertexColor(0, 0, 0)
    b.junk = f:CreateTexture(nil, "OVERLAY", nil, 5)
    ns.BadgeArt(b.junk, "junk")
  end
  -- Written on every paint, not once when the texture is built: the tone is part of the mark's meaning,
  -- and a tone set only at creation is one that cannot change without a reload -- which is exactly how a
  -- colour change ships and still looks like it never arrived.
  b.junk:SetVertexColor(COIN_COPPER[1], COIN_COPPER[2], COIN_COPPER[3])
  ns.ApplyBadge(b, "junk")
  showCoin(b.junk, b.junkBg, true)
end

local function lockClicks(b, locked)
  if not ns.IsPlayerBag(b.wpeBagID) then return end
  local V = ns.Vendor
  local block = (locked and V and V:IsOpen()) and true or false
  if b.wpeNoSell == block or InCombatLockdown() then return end
  b.wpeNoSell = block
  local list = b.wpeClicks or ns.CLICKS_SLOT
  if not block then b:RegisterForClicks(unpack(list)); return end
  local keep, n = {}, 0
  for _, c in ipairs(list) do
    if c:find("Left", 1, true) then n = n + 1; keep[n] = c end
  end
  b:RegisterForClicks(unpack(keep, 1, n))
end

function ns.LockClicks(b)
  if b then lockClicks(b, b.wpeLocked) end
end

-- The sale carousel on the cell: alt-click marks, alt-click again locks, a third clears it
-- (Features/Vendor.lua keeps the store). The lock state also stops the cell's clicks at a merchant.
-- Both faces are Warpee's own textures (coin.tga, lock.tga) rather than the game's atlases, each baked
-- white with its rim struck black, and the coin takes a black copy under it for the item art behind.
function ns.MarkSell(b, itemID, link)
  local V = ns.Vendor
  local state = (itemID and V and V.SellState) and V:SellState(itemID, link) or nil
  -- wpeSell answers one question for the rest of the paint: does the carousel hold this cell's corner? A
  -- state the panel has switched the sale mark off for is not drawn, so the corner is not the carousel's
  -- and the junk coin keeps it -- which is the read MarkJunk makes. The true state is kept for the lock
  -- below, which holds regardless: it is the store's answer and what stops a click at a merchant.
  b.wpeSell = (state and ns.Badge("sell").on) and state or nil
  b.wpeLocked = (state == "lock") or nil
  ns.LockClicks(b)
  if not b.wpeSell then
    showCoin(b.sell, b.sellBg, false)
    if b.sellLock then b.sellLock:Hide() end
    return
  end
  if not b.sell then
    if not b.borderFrame then return end
    -- Both textures ride one frame, so the outline and the coin share the badge's place in the order.
    local f = ns.BadgeFrame(b, "sell")
    -- The black copy under the coin: same art, painted black, one sublayer down. ApplyBadge sizes and
    -- places it off the coin, so it follows every cell size and offset the coin does.
    b.sellBg = f:CreateTexture(nil, "OVERLAY", nil, 4)
    ns.BadgeArt(b.sellBg, "sell")
    b.sellBg:SetVertexColor(0, 0, 0)
    b.sell = f:CreateTexture(nil, "OVERLAY", nil, 6)
    ns.BadgeArt(b.sell, "sell")
    -- Gold on the coin: the art is white metal with its rings struck black, so one gold multiply colours
    -- the body and leaves the rings dark. The same gold the header coin and the padlock wear.
    b.sell:SetVertexColor(COIN_GOLD[1], COIN_GOLD[2], COIN_GOLD[3])
    -- Warpee's own padlock, a texture on the same frame as the coin -- the two carousel faces never show
    -- at once, so they share one slot in the badge order. The art is white with its rim and keyhole baked
    -- black, so one gold tint colours the body while the baked edge stays dark. Gold to match the coin it
    -- stands in for -- the carousel's two faces read as one trade, told apart by the shape, not the colour.
    -- It is the one face with no black copy under it: its rim is baked thick enough to seal the mark
    -- against any item icon on its own, so the coin's copy is simply hidden while the lock is up.
    b.sellLock = f:CreateTexture(nil, "OVERLAY", nil, 6)
    b.sellLock:SetTexture([[Interface\AddOns\Warpee\Media\Icons\lock.tga]])
    b.sellLock:SetVertexColor(COIN_GOLD[1], COIN_GOLD[2], COIN_GOLD[3])
  end
  ns.ApplyBadge(b, "sell")
  if state == "lock" then
    showCoin(b.sell, b.sellBg, false)
    -- The lock is one texture now, and its dim rides the sell shade the late pass hangs: dressed here
    -- dim-aware for free, like the coin's, instead of trusting the cell's alpha alone.
    b.sellLock:SetAlpha((b.searchMiss or b.bagMiss) and ns.BADGE_DIM or 1)
    b.sellLock:Show()
  else
    b.sellLock:Hide()
    showCoin(b.sell, b.sellBg, true)
  end
end

local function slotLoc(b, bag, slot)
  local loc = b.loc
  if loc and loc.SetBagAndSlot then loc:SetBagAndSlot(bag, slot); return loc end
  loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
  b.loc = loc
  return loc
end

local KEYSTONE_LINK = "item:180653"

local function keystoneMark(link)
  if type(link) ~= "string" or not link:find(KEYSTONE_LINK, 1, true) then return nil end
  local get = C_MythicPlus and C_MythicPlus.GetOwnedKeystoneLevel
  return get and get() or nil
end

-- What a cell drew, remembered off the button itself. A pass clears a cell's link to make it look again, and
-- the pool and the rows clear whole runs of them; a field on the button is what those clears reach, so the
-- picture is remembered here instead, keyed by the button and holding nothing alive of its own.
--
-- The record is four facts compared one by one, not a stamped string: the link is 150-250 characters, and
-- building a copy of it per cell on every call of the paint was the one cost of the guard that grew with the
-- length of a link and showed up as a slower open with nothing on screen changed. Besides the link it carries
-- the generations a repaint must answer for (a theme, a face, a language the ClearItemPaint path bumps), which
-- are the changes no comparison of the slot's own facts can see. The table is made once per cell and rewritten.
ns.PaintGen = ns.PaintGen or 0
local paintSeen = setmetatable({}, { __mode = "k" })

local function paintSeenSame(b, link)
  local s = paintSeen[b]
  if not s then return false end
  local B = ns.Bags
  return s.link == link and s.gen == (ns.PaintGen or 0)
     and s.style == (B and B.styleGen or 0) and s.font == (B and B.fontPath or "")
     -- The recipe facts the caller drops the link for: a cell handed to another view, run or kind keeps
     -- the same item and the same generations, so without these the guard took the dropped link straight
     -- back and left it wearing the ring of the view it was painted in.
     and s.cat == (b.wpeCat or false) and s.run == (b.wpeRun or false)
     and s.kind == (b.wpeKind or false) and s.force == (b.wpeForce or false)
end

local function paintSeenMark(b, link)
  local s = paintSeen[b]
  if not s then s = {}; paintSeen[b] = s end
  local B = ns.Bags
  s.link, s.gen, s.style, s.font = link, ns.PaintGen or 0, B and B.styleGen or 0, B and B.fontPath or ""
  s.cat, s.run, s.kind, s.force = b.wpeCat or false, b.wpeRun or false, b.wpeKind or false, b.wpeForce or false
end

-- Whether a cell that kept its piece but changed container has to answer for the reagent ring: only the
-- grid rings by the bag a cell stands in, and only the reagent bag (or a profession bag, whose kind is
-- already part of the cell's own key) changes that ring. In the grouped view the ring reads the item's
-- class, so the container moving means nothing there.
local function ringBagChanged(b, bagID)
  if b.wpeCat then return false end
  return b.wpeRingBag ~= bagID and (bagID == ns.reagentBag or b.wpeRingBag == ns.reagentBag)
end

function ns.ClearItemPaint()
  ns.PaintGen = (ns.PaintGen or 0) + 1
  local B = ns.Bags
  if B and B.pool then
    for _, b in ipairs(B.pool) do b.link = nil end
  end
  local F = ns.Fav
  if F and F.slots then for _, b in pairs(F.slots) do b.link = nil end end
  local R = ns.Recent
  if R and R.slots then for _, b in pairs(R.slots) do b.link = nil end end
  local P = ns.Pocket
  if P and P.slots then for _, b in pairs(P.slots) do b.link = nil end end
  if P and P.recSlots then for _, b in pairs(P.recSlots) do b.link = nil end end
end

local gearMemo = {}
local GEAR_CLASS = {}
do
  local C = Enum and Enum.ItemClass
  for _, k in ipairs({ "Armor", "Weapon", "Profession" }) do
    if C and C[k] then GEAR_CLASS[C[k]] = true end
  end
end

function ns.GearItem(id)
  id = tonumber(id)
  if not id then return false end
  local v = gearMemo[id]
  if v == nil then
    local instant = ns.ItemInstant or (C_Item and C_Item.GetItemInfoInstant)
    local cls = select(6, instant(id))
    if cls == nil then return false end
    v = GEAR_CLASS[cls] and true or false
    gearMemo[id] = v
  end
  return v
end

-- Items the rows count across the bags although they do not stack. A cell's badge is its own stack, so an
-- item that never stacks shows 1 however many the player carries -- and a row that answers "how many of
-- these do I have" read that 1. The sum across the bags was refused for them by the max-stack test below,
-- which is right for gear and wrong for a thing like a shard: one per slot, five slots, five of them.
-- Keys are ids, so the test is one lookup and costs nothing on the items that are not here.
local COUNT_MANY = {
  [6265] = true, -- Soul Shard: one per slot, and a warlock carries a bag of them
}
function ns.CountMany(id) return COUNT_MANY[tonumber(id) or 0] and true or false end

local function bagTotal(info, count)
  -- The bare GetItemCount is gone as of 12.1.5 and no fallback is worth keeping for it.
  local get = C_Item and C_Item.GetItemCount
  local id = info and info.itemID
  if not (get and id) then return count end
  local all = get(id) or count
  if all <= count then return count end
  if count > 1 then return all end
  if not COUNT_MANY[id] then
    local max = (C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id))
                or select(8, C_Item.GetItemInfo(id))
    if (tonumber(max) or 1) <= 1 then return count end
  end
  return all
end

-- The ring a cell wears, drawn on its own for a cell whose picture already stands: the guard sends a cell
-- here when the only fact that moved is the unusable verdict, so the textures, the quality overlay and the
-- badges stay as they were painted and only the edge is redrawn.
local function paintCellRing(b, bagID, info, iClassID, qi, hl, unusable)
  local q = info and info.quality
  b.wpeRingBag = bagID
  ns.SetSlotBorder(b, Theme:C("emptyLine"))
  -- In the grid the reagent ring means "sits in the reagent bag"; in the grouped view it means "is a
  -- reagent" by item class, so a Reagents section reads with one ring whatever bag each item came from.
  -- A profession bag is the same cell as the reagent bag's: its slots take their own kind and refuse the
  -- rest, so they wear the reagent ring too, and the switch that turns that ring off turns both off.
  local kind = ns.BagKind and ns.BagKind(bagID)
  local reagentRing
  if b.wpeCat then
    reagentRing = (iClassID == Enum.ItemClass.Tradegoods or iClassID == Enum.ItemClass.Reagent)
  else
    reagentRing = (bagID == ns.reagentBag or kind == "prof")
  end
  if ns.Bags.ammoTint and not (WarpeeDB and WarpeeDB.hideAmmo)
     and (kind == "ammo" or kind == "soul") then
    -- The ammo run's hue, ahead of every other ring: a quiver or an ammo pouch is a container the player
    -- pointed at on purpose, and the run it makes is what the cells in it belong to. Same colour the empty
    -- cells of that run wear, so a half-filled quiver reads as one block. The grouped view keeps it as
    -- well: its cells are filed by category, and this is the one ring that still says which bag an item
    -- came out of.
    local r = Theme.colors.ammo
    ns.SetRarityRing(b, r[1], r[2], r[3], RING_A)
  elseif ns.Bags.reagentTint and not b.wpeNoReagent and reagentRing then
    local r = Theme.colors.reagent
    ns.SetRarityRing(b, r[1], r[2], r[3], RING_A)
  elseif ns.Bags.unusableBorder and unusable then
    local R = RED_FONT_COLOR
    ns.SetRarityRing(b, R.r, R.g, R.b, 1)
    -- The stamp beside the ring: a cell painted through this path can be a snapshot cell, and the correction
    -- pass reads the stamp. The ring itself is what it decides on, but a stamp that lies about this pass is
    -- what the next reader believes.
    b.wpeSnapRed = hl
  elseif ns.Bags.qualityBorder
         -- A quest item ranks above its quality, and it is named as one two ways: the container says so for
         -- a live slot (qi), and the item's own class says so wherever the container cannot be asked. Only
         -- the container query was read here, so a class-Questitem piece whose slot the API answers nothing
         -- for (a bank slot, a pocket cell, an item the client has not described yet) fell through to the
         -- quality ring -- yellow in the vault, where the class is the test, and a quality colour here.
         and ((qi and (qi.questID or qi.isQuestItem)) or iClassID == Enum.ItemClass.Questitem) then
    ns.SetRarityRing(b, QUEST_YELLOW[1], QUEST_YELLOW[2], QUEST_YELLOW[3], RING_QUEST_A)
  elseif ns.Bags.qualityBorder and q and q >= 0 and ITEM_QUALITY_COLORS[q]
         and not decorated(b.IconOverlay) and not decorated(b.IconOverlay2) then
    local c = ITEM_QUALITY_COLORS[q]
    ns.SetRarityRing(b, c.r, c.g, c.b, RING_A)
  else
    ns.SetRarityRing(b)
  end
  -- Any other ring means this paint did not draw the red, and the pass that corrects a stale one has to know
  -- that: a cell painted back to its quality colour keeps no claim on the red it wore before.
  if not (ns.Bags.unusableBorder and unusable) then b.wpeSnapRed = nil end
end

function ns.UpdateItemButton(b, force)
  local instant = ns.ItemInstant or (C_Item and C_Item.GetItemInfoInstant)
  local bagID, slot = b.wpeBagID, b:GetID()
  local slotMoved = b.wpeLocBag ~= bagID or b.wpeLocSlot ~= slot
  local info = (ns.ContainerInfo or C_Container.GetContainerItemInfo)(bagID, slot)
  local link = info and (info.hyperlink or info.iconFileID) or false
  local count = info and info.stackCount or 0
  if b.wpeForce or b.wpeTotal then
    local one = info and ns.GearItem(info.itemID)
    if b.wpeForce and not one then
      count = b.wpeForce
    elseif b.wpeTotal and not one then
      count = bagTotal(info, count)
    end
  end
  local mark = keystoneMark(link)
  -- The quest marker is read before the guard rather than after it. The bags rebuild every
  -- cell on a layout, but the bank repaints one only when its plan moved, so reading it after
  -- the guard would leave a quest taken or dropped while the bank was shut on the old marker.
  local qi
  if (ns.Bags.qualityBorder or ns.Bags.questMarks)
     and C_Container.GetContainerItemQuestInfo then
    qi = C_Container.GetContainerItemQuestInfo(bagID, slot)
  end
  local qkey = qi and ((qi.questID or 0) .. (qi.isQuestItem and "|q" or "|")
                       .. (qi.isActive and "|a" or "|")) or false
  -- isBound is part of the key: a BoE that binds in place (equipped then returned to the same slot)
  -- keeps its link and count, so without this the early return would leave the "BoE" bind badge and
  -- m.bound reading unbound after it has actually bound.
  local bound = info and info.isBound and true or false
  -- The lock rides the guard as well, though it is a fact about the *slot* and not the item: a cell handed
  -- to another slot (a window's order shifting under a transfer) can land on a locked one with the same item
  -- in it, and without this the grey the slot has earned would be left with the cell it came from.
  local locked = (info and info.isLocked) and true or false
  -- The red edge is part of what a cell wears, so its verdict belongs in the key compared below. A verdict
  -- that lands while the window is shut used to be answered by dropping every link in the pool, and the next
  -- open then repainted the whole window for one changed ring. A cell painted
  -- from a record is not a live slot: the container may hold nothing there or another item entirely, so asking
  -- it would answer about the wrong piece -- which is why a whole snapshot of another character wore no rings at
  -- all. The record's own verdict through the same function is what the ring means.
  -- The reader is the expensive half of this line: it asks the client what the piece is, before it can even
  -- look the answer up. A cell that already holds a final answer for this link and this generation keeps it,
  -- and asks again only when the piece under it changes, the answers are dropped wholesale (a level, a
  -- reputation, a spec -- all of them move ns.VerdictGen), or this link's own answer was dropped (an item's
  -- data landing moves only that link's number). An answer that is still waiting its turn is not kept: nothing
  -- bumps a generation when it lands, so the cell has to ask again.
  local hl = info and info.hyperlink
  local gen = ns.VerdictGen or 0
  local lgen = (hl and ns.VerdictGenFor and ns.VerdictGenFor(hl)) or 0
  local unusable = false
  -- The setting is the ring's own switch, so with it off the reader is not called at all: it asks the client
  -- what the piece is before it can look an answer up, and an answer nothing on screen can show is work for
  -- nothing. Flipping the box is safe in both directions -- it is a style field (Features/Options.lua), and a
  -- style field bumps Bags.styleGen, which is part of what a cell remembers and of the bank's own key, so every
  -- cell is
  -- painted again the moment it is clicked and the rings appear or go with it.
  if hl and ns.Bags and ns.Bags.unusableBorder then
    if b.wpeUnusableLink == hl and b.wpeUnusableGen == gen and (b.wpeUnusableLinkGen or 0) == lgen then
      unusable = b.wpeUnusable and true or false
    else
      -- The hyperlink was read off this very slot by GetContainerItemInfo a moment ago, so it is the
      -- live link already: a second container read to confirm it (and the record branch behind it) could
      -- only ever agree with it on a live cell.
      unusable = ns.IsItemUnusable(bagID, slot, hl) and true or false
      local settled = ns.VerdictSettled and ns.VerdictSettled(hl)
      if settled then b.wpeUnusableLink, b.wpeUnusableGen, b.wpeUnusableLinkGen = hl, gen, lgen end
    end
  end
  -- Which fact moved, when one did: the guard is the whole of the reuse, and a pass that repaints every cell
  -- is answering one of these questions wrong rather than being slow.
  -- A link that moved is three different stories, and they point at three different fixes: the cell was never
  -- painted (no link yet), it stood for an empty slot (false), or it held another piece and the layout handed
  -- it a new one.
  local why
  if b.link ~= link then
    -- A cell whose link was cleared but whose picture is the one this pass would draw is left alone: the clear
    -- undid nothing on screen. Anything the picture cannot show -- a theme, a face, a language -- moves the
    -- remembered generations, so those still repaint.
    if paintSeenSame(b, link) then
      b.link = link
    else
      why = (b.link == nil and "link-new") or (b.link == false and "link-blank") or "link-other"
    end
  end
  -- The rest of the facts are compared whether the key matched, was taken back or was missing: a ring that
  -- moved (the red edge of a recipe the game will not let the player use) is not in the link, so a cell that
  -- adopted its key back still has to answer for it.
  if not why then
    if b.wpeCount ~= count then why = "count"
    elseif b.wpeMark ~= mark then why = "mark"
    elseif b.wpeQuestKey ~= qkey then why = "quest"
    elseif b.wpeBound ~= bound then why = "bound"
    elseif b.wpeItemLocked ~= locked then why = "lock"
    elseif b.wpeUnusable ~= unusable then why = "verdict"
    elseif unusable and not (b.ringOn and b.ringR == RED_FONT_COLOR.r
                             and b.ringG == RED_FONT_COLOR.g
                             and b.ringB == RED_FONT_COLOR.b) then
      -- The verdict is a no but the cell is not wearing the red: a draw after the paint took the ring back
      -- (a quality ring stamped on the cell, a cell handed back by the pool), and the guard would keep it in
      -- its quality colour until the player touched the piece. The ring is what the player reads, so a ring
      -- that disagrees with the verdict is a reason to draw the cell again.
      why = "verdict"
    elseif b.meta and b.meta.isGear and b.wpeSetEpoch ~= Sets.epoch then why = "outfit"
    -- The grid's reagent ring reads the bag a cell stands in, and a cell handed another slot with the
    -- same piece keeps its link and every slot fact the key compares -- only the container moved. A cell
    -- from a plain bag landing on a reagent bag slot (or the other way) has to answer for the ring, and
    -- an empty cell handed the same way has no link at all to pull it through the guard.
    elseif ringBagChanged(b, bagID) then
      why = "ring"
    elseif force then why = "force"
    end
  end
  -- A cell handed another slot with the same piece skips the full paint below, but the facts read off the
  -- slot still have to follow it: the location the bank asks about, the bag the reagent test reads and the
  -- blocked answer that depends on both. Kept out of the paint so the hand-off keeps its cheap path.
  local function syncSlot()
    if not slotMoved then return end
    slotMoved = false
    b.wpeLocBag, b.wpeLocSlot = bagID, slot
    b.wpeBlockGen, b.wpeSearchSet = nil, nil
    local m = b.meta
    if m then
      local loc = slotLoc(b, bagID, slot)
      m.bag, m.slot, m.loc = bagID, slot, loc
      m.reagent = (bagID == ns.reagentBag) or m.classID == Enum.ItemClass.Tradegoods
                  or m.classID == Enum.ItemClass.Reagent
    end
  end
  if not why then
    -- The crop is the one drawing the client can take away without any of the facts above moving: its
    -- own button stamps a rectangle on the icon when it is handed an item, and on some builds that lands
    -- after this pass has already run. Verifying it here costs two reads and leaves the cell alone when
    -- the rectangle is still the one the setting asks for.
    syncSlot()
    ns.ApplyIconZoom(b)
    return b.itemName
  end
  -- A cell whose only moved fact is the verdict keeps its picture: the red edge is the one thing the read
  -- changes, and redrawing the textures, the quality overlay and the badges for it was most of the frame a
  -- skill-up cost. A forced pass and a moved outfit epoch still take the full paint below.
  if (why == "verdict" or why == "ring") and not force and info and hl
     and not (b.meta and b.meta.isGear and b.wpeSetEpoch ~= Sets.epoch) then
    paintSeenMark(b, link)
    b.link, b.wpeCount, b.wpeMark, b.wpeQuestKey, b.wpeBound, b.wpeSetEpoch =
      link, count, mark, qkey, bound, Sets.epoch
    b.wpeUnusable = unusable
    b.wpeSearchSet, b.wpeSearchPainted = nil, nil
    syncSlot()
    local _, _, _, _, _, iClassID = instant(hl)
    paintCellRing(b, bagID, info, iClassID, qi, hl, unusable)
    return b.itemName, true
  end
  paintSeenMark(b, link)
  b.link, b.wpeCount, b.wpeMark, b.wpeQuestKey, b.wpeBound, b.wpeSetEpoch =
    link, count, mark, qkey, bound, Sets.epoch
  b.wpeUnusable = unusable
  b.wpeLocBag, b.wpeLocSlot = bagID, slot
  -- The cell is about to be drawn, so what the search pass applied to it no longer describes it: a paint
  -- can move or clear any badge its alphas reach for, and its meta is rewritten below. The record is
  -- dropped here, where the paint is committed, so the next search pass runs in full (see
  -- ApplySearchToButton, which skips a cell still carrying the exact state it was given and whose picture
  -- the new pass would leave alone).
  b.wpeSearchSet, b.wpeSearchPainted = nil, nil
  if not info then
    -- An empty slot hands the game no link at all, so the cell keeps no craft-tier identity either.
    b.wpeQualityLink, b.wpeTierShown = nil, nil
    -- false, not nil: the guard above compares wpeItemLocked against a boolean (locked), and nil ~= false
    -- always, so a nil here meant a re-empty cell never took the early return and repainted every pass. The
    -- verdict is kept the same way, for the same reason: an empty slot wears no red edge.
    b.wpeItemLocked = false
    b.wpeUnusable, b.wpeUnusableLink, b.wpeUnusableGen, b.wpeUnusableLinkGen = false, nil, nil, nil
    b.wpeRingBag = bagID
    SetItemButtonTexture(b, nil)
    ns.ClearCellIcon(b)
    SetItemButtonCount(b, 0)
    b.wpeLockShade = false
    SetItemButtonDesaturated(b, false)
    if b.ilvl then b.ilvl:SetText("") end
    clearOverlays(b)
    SetItemButtonQuality(b, nil)
    if b.cd then ns.StopCooldown(b) end
    ns.MarkQuestItem(b)
    ns.MarkNewItem(b, bagID, slot)
    local nt = b:GetNormalTexture()
    if nt then nt:SetAlpha(0) end
    -- The template brings its own picture of an empty slot and shows it here, when the cell becomes
    -- empty -- not only when the cell is built. An empty cell wears the theme's fill instead, so the
    -- picture is taken down again on this path; suppress is idempotent, so a cell that already had it
    -- killed at build time pays one table read.
    suppress(b.EmptyBagIcon); suppress(_G[(b:GetName() or "") .. "EmptyBagIcon"])
    ns.SetSlotBorder(b, Theme:C("emptyLine"))
    -- The bag the cell stands in, read once for both rings below: what kind of container it is, nil for an
    -- ordinary bag and for a cell that stands in no container of the player's.
    local kind = ns.BagKind and ns.BagKind(bagID)
    -- The ammo run is a container of its own, so its cells wear an outline of its own rather than the empty
    -- line: the bronze is what tells a quiver's slots from the sheet's at a glance, and it holds whether the
    -- run stands under its caption or is laid out with the bags. An empty cell in it is still a cell of that
    -- run, so it is drawn like the full ones rather than left bare. The grouped view wears it too: a cell
    -- there is still the quiver's own slot, wherever its item has been filed. The keyring keeps no ring at
    -- all: its cells are never part of the sheet, so the violet on its caption is the whole of the marking
    -- it needs. On a client without a quiver no bag can be named, and the branch never opens. The ring is a
    -- marker like the reagent bag's, so it has a switch of its own in the Markers page: off, the run's cells
    -- wear whatever every other cell wears, and Hide ammo / souls still takes the run out of the window.
    if ns.Bags.ammoTint and not (WarpeeDB and WarpeeDB.hideAmmo)
       and (kind == "ammo" or kind == "soul") then
      local r = Theme.colors.ammo
      ns.SetRarityRing(b, r[1], r[2], r[3], RING_A)
    -- An empty slot has no class to read, so the reagent ring on it only ever means the bag it stands in: the
    -- reagent bag, or a bag the client built for one trade, whose slots take their own kind and refuse the
    -- rest just the same. That is a grid idea -- the grouped view rings by class and never tints an empty
    -- cell.
    elseif ns.Bags.reagentTint and not b.wpeCat
           and (bagID == ns.reagentBag or kind == "prof") then
      local r = Theme.colors.reagent
      ns.SetRarityRing(b, r[1], r[2], r[3], RING_A)
    else
      ns.SetRarityRing(b)
    end
    ns.PaintSlotBg(b)
    b.itemName, b.meta = nil, nil
    b.searchMiss = nil
    b.bagMiss = nil
    b:SetAlpha(1)
    return nil, true
  end
  local iItemID, iType, iSub, iEquipLoc, iIcon, iClassID, iSubID
  if hl then
    iItemID, iType, iSub, iEquipLoc, iIcon, iClassID, iSubID = instant(hl)
  end
  local isGear = iClassID == Enum.ItemClass.Armor or iClassID == Enum.ItemClass.Weapon
  local texture = info and info.iconFileID
  SetItemButtonTexture(b, texture)
  SetItemButtonCount(b, count)
  ns.ApplyItemFont(b)
  ns.FitCount(b, count)
  local gearIlvl
  if b.ilvl then
    local lvl, isKey
    if hl then
      local kl = hl:match("keystone:[^:]*:[^:]*:(%d+)")
      if kl then
        lvl, isKey = tonumber(kl), true
      else
        if iItemID == 180653 then
          lvl, isKey = (C_MythicPlus and C_MythicPlus.GetOwnedKeystoneLevel and C_MythicPlus.GetOwnedKeystoneLevel()), true
        elseif isGear then
          local loc = slotLoc(b, bagID, slot)
          if C_Item.DoesItemExist(loc) then lvl = C_Item.GetCurrentItemLevel(loc) end
          gearIlvl = lvl
        end
      end
    end
    local shown = (lvl and lvl > 1) and ns.Badge("ilvl").on and lvl or nil
    b.ilvl:SetText(shown or "")
    ns.FitIlvl(b, shown)
    local kc
    if isKey and shown then
      local rarity = C_ChallengeMode and C_ChallengeMode.GetKeystoneLevelRarityColor
      if rarity then
        local ok, c = pcall(rarity, shown)
        if ok and type(c) == "table" and c.r then kc = c end
      end
      kc = kc or (ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[4])
    end
    local iq = info and info.quality
    if kc then
      b.ilvl:SetTextColor(kc.r, kc.g, kc.b)
    else
      local c = ns.IlvlHue(hl, iq)
      if c then b.ilvl:SetTextColor(c.r, c.g, c.b) else b.ilvl:SetTextColor(Theme:C("overlay")) end
    end
  end
  -- The link the game's own quality call is about to be given: what the craft tier mirror below is stamped
  -- and verified against. Moving to another link also drops what the cell has seen of the game's overlay,
  -- since the atlas standing on it now says nothing about the piece arriving.
  if b.wpeQualityLink ~= hl then b.wpeQualityLink, b.wpeTierShown = hl, nil end
  -- The rank the game draws is the button's own overlay, and the professions window is its switch: a crafted
  -- piece carries the rhombus only while that window stands. Its item button has a flag that outranks the
  -- window -- the profession UI itself uses it where a rank has to stay up -- and the quality call below
  -- spends it. So the answer is handed down here, before that call: armor, weapons and the profession
  -- equipment follow the marker in Items > Markers, and everything else -- a consumable, a reagent, a
  -- material a profession crafts -- keeps the rank on whether the marker is ticked or not, which is the look
  -- those cells have always had.
  local rankGear = rankSlotGear(isGear, iEquipLoc, iClassID)
  b.alwaysShowProfessionsQuality = (not rankGear) or (ns.Bags.craftTier and true or false)
  SetItemButtonQuality(b, info and info.quality, hl, false, info and info.isBound)
  ns.FitOverlays(b)
  ns.ApplyIconZoom(b)
  ns.MarkQuestItem(b, qi and qi.questID, qi and qi.isActive)
  ns.MarkNewItem(b, bagID, slot, info and info.quality)
  -- The sale mark is asked first: it is the older of the two, and MarkJunk reads its verdict off the
  -- cell (a piece the carousel holds is not the junk rule's to draw).
  ns.MarkSell(b, info and info.itemID, hl)
  ns.MarkJunk(b, info and info.quality)
  -- The game locks a slot the instant a move is issued and unlocks it when it lands; a locked cell greys,
  -- the same read Blizzard's own bags show. Stashed on the cell (wpeItemLocked) because ApplySearchToButton
  -- runs right after every layout and sets desaturation from the search miss alone: without the piece here
  -- it would clear the lock grey the moment it was set, which is why a mid-transfer cell never looked
  -- locked. The three (lock, search miss, bag-hover miss) are ORed everywhere that paints, so
  -- whichever paints last is right.
  b.wpeItemLocked = (info and info.isLocked) and true or false
  b.wpeLockShade = b.wpeItemLocked
  SetItemButtonDesaturated(b, b.wpeItemLocked)
  local icon = b.icon or _G[(b:GetName() or "").."IconTexture"]
  if icon then icon:SetVertexColor(1, 1, 1, 1) end
  local nt = b:GetNormalTexture()
  if nt then nt:SetAlpha(0) end
  paintCellRing(b, bagID, info, iClassID, qi, hl, unusable)
  ns.PaintSlotBg(b)
  local nm = hl and hl:match("%[(.-)%]") or nil
  b.itemName = nm
  if nm then
    local loc = slotLoc(b, bagID, slot)
    local wue = ns.Badge("bind").on and not info.isBound
                and iEquipLoc and iEquipLoc ~= ""
                and C_Item.IsBoundToAccountUntilEquip
                and C_Item.DoesItemExist(loc)
                and C_Item.IsBoundToAccountUntilEquip(loc) or false
    ns.MarkBind(b, ns.BindLabel(hl, iItemID, info.isBound, wue), info.quality)
    ns.MarkOutfit(b, ns.OutfitLabel(loc, iItemID))
    local il = isGear and gearIlvl or nil
    if isGear and not il then
      il = C_Item.DoesItemExist(loc) and C_Item.GetCurrentItemLevel(loc) or nil
      -- The bare GetDetailedItemLevelInfo went with 12.1.5; the namespace is all that is left.
      local getIL = C_Item.GetDetailedItemLevelInfo
      if not il and getIL then il = getIL(hl) end
    end
    local m = b.meta or {}
    m.text = (nm .. " " .. (iType or "") .. " " .. (iSub or "")):lower()
    m.q = info.quality
    m.ilvl = il
    m.classID = iClassID
    m.subID = iSubID
    m.id = iItemID
    m.equipLoc = iEquipLoc
    m.bag, m.slot, m.loc, m.isGear = bagID, slot, loc, isGear
    m.link = hl
    m.bound = info.isBound and true or false
    m.wb = nil
    m.exp = nil
    m.statset = nil
    m.reagent = (bagID == ns.reagentBag) or iClassID == Enum.ItemClass.Tradegoods
                or iClassID == Enum.ItemClass.Reagent
    m.keystone = hl:find("keystone:", 1, true) ~= nil
    m.cosmetic = (C_Item and C_Item.IsCosmeticItem and C_Item.IsCosmeticItem(hl)) and true or false
    b.meta = m
  else
    b.meta = nil
    if b.bind then b.bind:SetText("") end
    if b.outfit then b.outfit:SetText("") end
  end
  ns.UpdateCooldown(b)
  return b.itemName, true
end

-- A saved cell painted before the client described its item keeps no verdict, and nothing asks it again: the
-- pass that asked ran once, and the event about the data may have fired long before the view was opened. This
-- queues a few passes of its own -- the link is dropped so the paint really re-asks -- and stops when nothing is
-- left unanswered. A link the client never describes costs those few passes and no more.
-- Whose answer the ring draws: the character logged in, whichever saved box is on screen. The class weighs
-- the armour type, the level weighs a required level, and `own` lets the verdict use the client's own can-use.
-- The stamp the callers build from these three is what makes a cell re-ask when the character levels up.
local function snapViewer()
  return select(2, UnitClass("player")), (UnitLevel and UnitLevel("player") or nil), true
end

-- One saved cell: the verdict for the character logged in, and the ring that verdict earns -- shared by the
-- bags and the bank, so a record cannot be answered one way in one window and another in the other. Returns
-- "left" when the client has not described the item yet, "drawn" when the ring was set, nil when there was
-- nothing to do.
-- Whether the cell is wearing the red ring now, read from the cell and not from a stamp: a red can be put there
-- by the window's own paint (a verdict that said no while the data was still streaming) and by a cell handed
-- another record out of the pool, and neither writes the stamp -- a correction that trusted it left the red
-- standing until the cell's paint key changed.
local function ringIsRed(cell)
  local R = RED_FONT_COLOR
  return cell.ringOn and cell.ringR == R.r and cell.ringG == R.g and cell.ringB == R.b
end

local function ringSavedCell(cell, mode, key, whoClass, whoLvl, own, sig)
  if not (cell and cell.link) then return nil end
  local V = ns.Vault
  local canUse = cell.wpeCU
  -- A verdict belongs to the item it was made for: a cell the layout handed another piece is asked again,
  -- or it would wear the answer for whatever stood there before. And it belongs to a class and a level: a
  -- level gained since the cell was painted changes the answer for the very same link, so the stamp is part
  -- of the question, not only the link. And it belongs to the answers the readers hold: the item's data
  -- landing drops the verdicts taken before the client described it and moves that link's number, and a cell
  -- that kept the old answer kept a guess -- a warlock-only cloth piece read "yes" on its type alone while the
  -- data was cold, and stayed unringed for the hunter after the client knew it, until the box was closed and
  -- opened.
  local gen = ns.VerdictGen or 0
  local lgen = (ns.VerdictGenFor and ns.VerdictGenFor(cell.link)) or 0
  if canUse == nil or cell.wpeSnapFor ~= cell.link or cell.wpeSnapWho ~= sig
     or cell.wpeSnapGen ~= gen or (cell.wpeSnapLinkGen or 0) ~= lgen then
    canUse = ns.SnapshotCanUse and ns.SnapshotCanUse(cell.link, whoClass, whoLvl, own)
    cell.wpeSnapFor, cell.wpeSnapWho, cell.wpeCU, cell.wpeCanUse = cell.link, sig, canUse, canUse
    cell.wpeSnapGen, cell.wpeSnapLinkGen = gen, lgen
    -- The whole paint key, not just the verdict: the layout's own paint compares link, count and answer, and
    -- a cell missing its count looked like one never drawn -- it was redrawn, the quality ring came back over
    -- the red, and this pass put the red back, which is a ring flickering.
    if cell.wpeCount == nil then
      local bag, slot = math.floor(key / 1000), key % 1000
      local rec = V and V.Slot and V:Slot(mode, bag, slot) or nil
      cell.wpeCount = cell.wpeForce or (rec and rec.c) or 0
    end
  end
  if canUse == nil then return "left" end
  -- A kind the ring is not judged for at all: settled, and never red. Not "left": that is what kept this
  -- window's ring pass coming back to it.
  if canUse == ns.NotCandidate then return nil end
  if canUse == false then
    -- The ring is what decides, not the stamp: a cell handed back by the pool keeps whatever ring it wore, and
    -- a pass that trusts its own stamp leaves a quality ring on a piece that is owed a red one. A cell already
    -- wearing exactly this red is left alone: writing it again changes nothing the player sees.
    if not ringIsRed(cell) then
      local R = RED_FONT_COLOR
      ns.SetRarityRing(cell, R.r, R.g, R.b, 1)
    end
    cell.wpeSnapRed = cell.link
    return "drawn"
  end
  if ringIsRed(cell) then
    -- The answer is yes, so the cell must not wear the red: the paint that draws a quality ring ran before the
    -- answer changed, or the red came from the window's own paint or from another record's pool cell. Whichever
    -- of the three drew it, the ring is what the player sees -- so the test is the ring, not a stamp of what this
    -- pass drew. Put the cell back through its own paint so the red is replaced by the ring the record deserves.
    cell.wpeSnapRed = nil
    local bag, slot = math.floor(key / 1000), key % 1000
    local rec = V and V.Slot and V:Slot(mode, bag, slot) or nil
    if rec and rec.l == cell.link then
      cell.link = nil
      ns.PaintVaultButton(cell, rec, bag, cell.wpeForce, cell.wpeKind)
      return "drawn"
    end
  end
  return nil
end

-- The ring of every cell of the box on screen, drawn from the verdict for the character logged in. Called at
-- the end of the layout, in the same frame as the cells themselves, so a piece is never shown in its quality
-- colour first and turned red a moment later. Only the ring is touched: the picture, the badges and the craft
-- tier the game drew on the cell stay exactly as they are.
-- Returns how many cells still have no answer, which is what the deferred pass waits for.
function ns.SnapRingFill()
  local B = ns.Bags
  if not (B and B.byKey and B.snap) then return 0 end
  -- The border's switch is the only reason this pass exists: with it off no cell is owed a red one, and
  -- walking the box to decide one would be the very work the switch was turned off to stop.
  if not B.unusableBorder then return 0 end
  -- A box that is not on screen is not something the player is reading, and its cells keep the rings they were
  -- drawn with: the hook at the end of the layout asks for this pass again when the window comes back. Walking
  -- it while shut is what an arriving item used to pay for -- every load event asks for the pass, and a snapshot
  -- looked at once stays the loaded box for the rest of the session, because Bags.snap is not cleared on close
  -- (only a /reload empties it, which is why the spikes went away after one). The bank's saved box has had this
  -- gate since its own spike; this is the same gate, and it is the same reason.
  if not (B.frame and B.frame:IsShown()) then return 0 end
  local mode = (ns.Vault and ns.Vault.LastMode and ns.Vault:LastMode()) or "bags"
  local whoClass, whoLvl, own = snapViewer()
  local sig = tostring(whoClass) .. "|" .. tostring(whoLvl) .. "|" .. tostring(own)
  local painted, left = 0, 0
  for key, cell in pairs(B.byKey) do
    local r = ringSavedCell(cell, mode, key, whoClass, whoLvl, own, sig)
    if r == "left" then left = left + 1 elseif r == "drawn" then painted = painted + 1 end
  end
  return left
end

-- The bags' live ring pass, the bank's own (ns.BankRingFill) written across the pool the bags draw: a cell
-- the paint left in its quality colour is corrected here when the verdict says no, and a red the answer has
-- since taken back goes through the cell's own paint. Only the four edge lines are touched -- no redraw, no
-- flicker -- and the pass is cheap: an answer already taken is a cache lookup. Without it a verdict that
-- landed after the paint kept the cell in its quality colour until the player touched the piece.
function ns.BagsRingFill()
  local B = ns.Bags
  if not (B and B.pool and B.frame and B.frame:IsShown() and not B.snap
          and B.unusableBorder) then return 0 end
  local R = RED_FONT_COLOR
  local painted, left = 0, 0
  for i = 1, #B.pool do
    local b = B.pool[i]
    if b and b.link and b.holder and b.holder:IsShown() and b.wpeBagID and b.GetID then
      -- A settled answer is a cache lookup: the ring pass uses it and never asks the client again for a
      -- cell whose verdict is known. Only a link with no answer is read, and only it keeps the pass coming
      -- back -- the whole point of the settle beat.
      local want = ns.SettledVerdict and ns.SettledVerdict(b.link)
      if want == nil then
        local bag, slot = b.wpeBagID, b:GetID()
        want = (slot and ns.IsItemUnusable(bag, slot, b.link)) and true or false
        if ns.VerdictSettled and not ns.VerdictSettled(b.link) then left = left + 1 end
      end
      local red = (b.ringOn and b.ringR == R.r and b.ringG == R.g and b.ringB == R.b) and true or false
      if want and not red then
        ns.SetRarityRing(b, R.r, R.g, R.b, 1)
        b.wpeLiveRed = b.link
        painted = painted + 1
      elseif red and not want and b.wpeLiveRed == b.link then
        -- Ours to take back: the answer moved from no to yes, and the paint that would draw the quality ring
        -- ran before it changed. The red has no other owner, so the cell goes back through its own paint once.
        b.wpeLiveRed = nil
        b.link = nil
        ns.UpdateItemButton(b)
        painted = painted + 1
      end
    end
  end
  return painted, left
end

-- The bank's own saved box: the same question asked of the cells the bank laid out, per state (character bank
-- and warband), each with its own pool, byKey and mode. Covered here because this window painted those cells
-- and nothing asked them again when the client had not described the item at paint time. Not a repaint: only
-- the four edge lines are touched, so a late verdict lands without the flicker a redraw costs -- the paint guard
-- compares the link and the count and nothing about the verdict. Returns how many cells it corrected.
function ns.BankRingFill(needOnly)
  local K = ns.Bank
  local st = K and K.cur
  if not (st and st.live and not K.snap and K.frame and K.frame:IsShown() and ns.Bags.unusableBorder) then return 0 end
  local R = RED_FONT_COLOR
  local painted, left = 0, 0
  -- A layout pass hands the cells it actually repainted, so the end-of-pass call does not walk a whole
  -- bank whose untouched cells already wear the ring they were drawn with. No argument stays the full
  -- walk the settle beat needs for verdicts that land later.
  local list = needOnly and st.ringNeed or st.live
  local count = needOnly and (list and #list or 0) or (st.shown or 0)
  for i = 1, count do
    local b = list[i]
    if needOnly and b then b.wpeRingNeed = nil end
    if b and b.link and b.holder and b.holder:IsShown() and b.wpeBagID then
      local want = ns.SettledVerdict and ns.SettledVerdict(b.link)
      if want == nil then
        local bag, slot = b.wpeBagID, b.GetID and b:GetID()
        want = (bag and slot and ns.IsItemUnusable(bag, slot, b.link)) and true or false
        if ns.VerdictSettled and not ns.VerdictSettled(b.link) then left = left + 1 end
      end
      local red = (b.ringOn and b.ringR == R.r and b.ringG == R.g and b.ringB == R.b) and true or false
      if want and not red then
        ns.SetRarityRing(b, R.r, R.g, R.b, 1)
        b.wpeLiveRed = b.link
        painted = painted + 1
      elseif red and not want and b.wpeLiveRed == b.link then
        -- Ours to take back: the answer moved from no to yes, and the paint that would draw the quality ring ran
        -- before it changed. The red has no other owner, so the cell goes back through its own paint once.
        b.wpeLiveRed = nil
        b.link = nil
        ns.UpdateItemButton(b)
        painted = painted + 1
      end
    end
  end
  if needOnly then st.ringNeed = nil end
  return painted, left
end

function ns.BankSnapRingFill()
  local K = ns.Bank
  local st = K and K.cur
  if not (st and st.byKey and st.mode and K.snap and K.frame and K.frame:IsShown()) then return 0 end
  -- One switch for both windows (Items > Markers), and the same reason as the bags' pass: off means no red
  -- is owed, so the box is not walked at all.
  if not (ns.Bags and ns.Bags.unusableBorder) then return 0 end
  local whoClass, whoLvl, own = snapViewer()
  local sig = tostring(whoClass) .. "|" .. tostring(whoLvl) .. "|" .. tostring(own)
  local painted, left = 0, 0
  for key, cell in pairs(st.byKey) do
    -- Only what is on screen: a cell the pass could not place is not something the player is reading.
    if cell and cell.holder and cell.holder:IsShown() then
      local r = ringSavedCell(cell, st.mode, key, whoClass, whoLvl, own, sig)
      if r == "left" then left = left + 1 elseif r == "drawn" then painted = painted + 1 end
    end
  end
  return left
end

-- Cells the client had not described when the box was drawn: the layout runs again a few times, since the item's
-- data can land between two passes, and stops once nothing is left unanswered.
local snapRingQ, snapRingTries, snapRingSeen
function ns.SnapRingSoon()
  -- The border's switch is the only reason the beat exists. With it off no cell is waiting for an answer, so
  -- the arm is not taken at all -- an item's data landing would otherwise start a chain of timers that each
  -- walk nothing until the chain runs out.
  if ns.Bags and not ns.Bags.unusableBorder then return end
  if snapRingQ then return end
  snapRingQ = true
  C_Timer.After(0.25, function()
    snapRingQ = nil
    -- Both boxes: only one of them can be on screen at a time, and the window that is not up answers zero.
    local left = (ns.SnapRingFill and ns.SnapRingFill() or 0)
                 + (ns.BankSnapRingFill and ns.BankSnapRingFill() or 0)
    if left == 0 then
      snapRingTries, snapRingSeen = nil, nil
      return
    end
    local prev, tries = snapRingSeen, (snapRingTries or 0) + 1
    snapRingTries, snapRingSeen = tries, left
    -- The chain stops when a beat brought nothing new. It used to walk the box eight times whatever happened,
    -- and the cells that never answer -- a piece of another character's bank the client does not describe, a
    -- plan whose tooltip carries none of the lines the ring is judged by -- kept that at eight walks per arm,
    -- armed again by every layout and every arrival. Nothing is lost by stopping: an answer that really does
    -- land later arrives with an item data event, and that arms a fresh chain of its own.
    local progress = prev ~= nil and left < prev
    if tries < 8 and (tries < 3 or progress) then
      ns.SnapRingSoon()
    else
      snapRingTries, snapRingSeen = nil, nil
    end
  end)
end

-- The rings of a window that is already drawn: a verdict that lands after the paint, a cell the verdict's
-- link no longer matched, or a ring another draw took back. ns.BagsRingFill and ns.BankRingFill only correct
-- the edge lines, so the pass is cheap enough for a few beats after every layout and after every late
-- verdict -- and a warm answer is a cache lookup. Without it the cell kept its quality ring until the player
-- touched the piece.
--
-- The beat is kept per window. A layout of the bags used to start the walk of the bank's pools as well, and a
-- snapshot of the bank stays on screen after the banker goes away (View:OnBankClosed) -- so every open of the
-- bags paid for a walk of a window that had not changed. A pass now covers only the window that asked for it;
-- a verdict that names no cell still asks both (see ns.PaintVerdicts).
local ringSettle = { bags = { q = false, tries = 0 }, bank = { q = false, tries = 0 } }
local ringSettleSoon

local function ringSettleRun(scope)
  local s = ringSettle[scope]
  if not s then return end
  s.q = false
  local painted, left, p, l = 0, 0
  -- A saved box is walked by its own beat (ns.SnapRingSoon), armed by the paint that found a cell unanswered
  -- and by every item data arrival. This beat walking it as well is what an idle account bank paid for twice
  -- over: eight walks of a box of hundreds of cells in one second -- one chain from each -- with nothing being
  -- done and every ring already drawn. The settle beat is for the live grids, whose verdicts
  -- land from the reader; a saved box has nothing to ask a reader that SnapRingSoon does not.
  local K, B = ns.Bank, ns.Bags
  if scope == "bank" then
    if ns.BankRingFill then p, l = ns.BankRingFill(); painted, left = painted + (p or 0), left + (l or 0) end
    if ns.BankSnapRingFill and not (K and K.snap) then left = left + (ns.BankSnapRingFill() or 0) end
  else
    if ns.BagsRingFill then p, l = ns.BagsRingFill(); painted, left = painted + (p or 0), left + (l or 0) end
    if ns.SnapRingFill and not (B and B.snap) then left = left + (ns.SnapRingFill() or 0) end
  end
  s.tries = s.tries + 1
  -- A pass that corrected nothing and left no link unanswered has nothing to do on the next beat. The
  -- ticks existed for late item data, and a late verdict asks for this pass again itself
  -- (ns.PaintVerdicts). Eight walks of the window's pools after every layout is what a window that sat still
  -- was paying for.
  if (painted == 0 and left == 0) or s.tries >= 8 then
    s.tries = 0
  else
    ringSettleSoon(scope)
  end
end

ringSettleSoon = function(scope)
  local s = ringSettle[scope]
  if not s or s.q then return end
  s.q = true
  C_Timer.After(0.25, function() ringSettleRun(scope) end)
end

-- A scope is one window ("bags" or "bank"). No scope means the answers can belong to either one -- a verdict
-- arriving from the reader names no window -- so both are asked.
function ns.RingSettleSoon(scope)
  if scope == "bags" or scope == "bank" then
    ringSettleSoon(scope)
    return
  end
  ringSettleSoon("bags")
  ringSettleSoon("bank")
end

function ns.PaintVaultButton(b, d, bagID, forceCount, kind)
  local link = (d and d.l) or false
  local instant = ns.ItemInstant or (C_Item and C_Item.GetItemInfoInstant)
  -- The answer is computed for whoever is looking, out of the item's own facts: its class, its slot, the
  -- required level against this character, and the client's own can-use. The verdict a capture once wrote
  -- down is deliberately not read -- it described the character at the moment it was taken, so after a level
  -- it is a lie about a piece the character can now wear. Nothing about the record can be stale if the record
  -- is not asked.
  local mode = (ns.Vault and ns.Vault.LastMode and ns.Vault:LastMode()) or nil
  -- The ring answers for the character logged in, whichever bags are on screen: its class weighs the armour
  -- type, its level weighs a required level, and the client's own can-use is asked about it too. A snapshot of
  -- another character is shown so the player can decide what to send or keep, and the question it answers is
  -- still "could I wear this".
  local myClass, myLvl, ownBox = snapViewer()
  -- The switch in Items > Markers decides whether the question is asked at all: the ring is the only thing the
  -- answer is for, so with the border off a saved box of two hundred cells reads nothing. The switch is part of
  -- the paint key below as well, or a cell would keep the red it was drawn with -- the key compares the answer,
  -- and "not asked" used to look exactly like "asked, and not answered yet".
  local wantRed = ns.Bags.unusableBorder and true or false
  local canUse
  if wantRed and link and ns.SnapshotCanUse then
    canUse = ns.SnapshotCanUse(link, myClass, myLvl, ownBox)
  end
  -- No answer is left as no answer, deliberately. The live rule reads every red line of the tooltip broadly and
  -- would ring a worn piece whose restriction the character has already met -- the raw data keeps such a line,
  -- and keeps it red. The saved-box rule above names the evidence it uses, so an answer it does not have is a
  -- ring that waits for the data instead of a ring that is wrong.
  -- forceCount is the combine-stacks sum a grouped snapshot cell draws in place of its own slot count;
  -- it joins the paint key so a fold whose total changed repaints even when the bound slot's own count did
  -- not. nil falls back to the record's stored count, the plain per-slot number.
  local count = forceCount or (d and d.c) or 0
  -- The verdict belongs to the key: a cell first painted while the item's data was still streaming in has no
  -- ring, and the same link and count afterwards looked like "already drawn" -- which is how a whole snapshot
  -- stayed quietly unringed. Redrawing on a changed answer is what puts the ring on without a move.
  -- The raw answer is kept beside the key so the correction passes can tell a cell that decided "cannot use"
  -- from one that never got an answer.
  b.wpeCU = canUse
  if canUse == nil and wantRed then ns.SnapRingSoon() end
  -- The border's switch and the craft rank's are part of the key. Neither moves the link or the count the cell
  -- is guarded by, and both decide what this paint draws: with the border off no red is owed, and a rank
  -- switch lit or put out has to reach the cells already drawn.
  local rankMark = ns.Bags.craftTier and true or false
  -- The record, the bag and the style generation are part of the key as well: a capture that changed a slot
  -- hands over a fresh record, a cell that moved bags can change its reagent ring, and a restyle redraws the
  -- whole saved box. A nil answer is the picture the cell is owed already (the quality ring): the saved-box
  -- ring pass redraws the edge lines when the answer lands, so the cell is settled like any other.
  local vaultRec = d or false
  local vaultGen = ns.Bags.styleGen or 0
  if b.link == link and b.wpeCount == count
     and b.wpeCanUse == canUse and b.wpeRedOn == wantRed and b.wpeRankMark == rankMark
     and b.wpeVaultRec == vaultRec and b.wpeVaultBag == bagID and b.wpeVaultGen == vaultGen then
    return b.itemName
  end
  b.wpeRedOn, b.wpeRankMark = wantRed, rankMark
  b.link, b.wpeCount, b.wpeCanUse = link, count, canUse
  b.wpeVaultRec, b.wpeVaultBag, b.wpeVaultGen = vaultRec, bagID, vaultGen
  b.vaultLink = d and d.l or nil
  local q = d and d.q
  local iconID, classID, gear, subID, itemID, equipLoc, iType, iSub
  if link then
    local iid, ity, isub, iloc, ic, cid, sid = instant(link)
    iconID, classID, subID, itemID = ic, cid, sid, iid
    iType, iSub, equipLoc = ity, isub, iloc
    gear = (cid == Enum.ItemClass.Armor or cid == Enum.ItemClass.Weapon)
    -- A keystone is a keystone: hyperlink, not an item: one, so GetItemInfoInstant answers nothing
    -- by it and the snapshot cell drew with no icon. The live grid gets the icon from the container;
    -- here the item id is the first field of the link (the 180653 the cursor also hands us), so read
    -- it out and take the item's own icon from it, the generic keystone art every keystone shares.
    if not iconID and link:find("keystone:", 1, true) then
      itemID = itemID or tonumber(link:match("keystone:(%d+)"))
      if itemID then iconID = ns.PinIcon(itemID) end
    end
    -- A caged battle pet is a battlepet: hyperlink, not an item: one, so GetItemInfoInstant answers
    -- nothing by it and the snapshot cell drew empty the same way the keystone did. The species id is
    -- the first field of the link; the pet journal keeps that species' own icon (the second return),
    -- which is the picture the live grid shows off the container.
    if not iconID and link:find("battlepet:", 1, true) then
      local species = tonumber(link:match("battlepet:(%d+)"))
      if species and C_PetJournal and C_PetJournal.GetPetInfoBySpeciesID then
        local ok, _, icon = pcall(C_PetJournal.GetPetInfoBySpeciesID, species)
        if ok and icon then iconID = icon end
      end
    end
  end
  SetItemButtonTexture(b, iconID)
  SetItemButtonCount(b, count)
  b.wpeLockShade = false
  SetItemButtonDesaturated(b, false)
  -- A snapshot has no live container, so nothing is ever locked here; clear any lock grey a cell carried
  -- over from a live paint, or ApplySearchToButton would OR it back on over a cached character's item.
  b.wpeItemLocked = nil
  if link then
    -- The link the cell's own rank is read from, written before the quality call the same way the live paint
    -- writes it: a snapshot draws the rank of the piece it holds, not the one the cell wore before. Moving to
    -- another link also drops what the cell has seen of the game's overlay, since the atlas standing on it now
    -- says nothing about the piece arriving.
    if b.wpeQualityLink ~= link then b.wpeQualityLink, b.wpeTierShown = link, nil end
    -- The rank the game draws is the button's overlay, and the professions window is its switch: the flag
    -- outranks that window, and the quality call below spends it. The live paint hands it down at the same
    -- point by the same rule (ns.UpdateItemButton); a saved cell without it drew no rank for gear at all,
    -- whichever way the marker in Items > Markers stood. The same three things answer to the marker here as
    -- there -- armor, weapons and the profession equipment -- and a crafted reagent keeps its rank: a saved
    -- cell that took the class alone kept its rank with the marker out, and one that took any slot name
    -- turned a reagent's off.
    local rankGear = rankSlotGear(gear, equipLoc, classID)
    b.alwaysShowProfessionsQuality = (not rankGear) or (ns.Bags.craftTier and true or false)
    SetItemButtonQuality(b, q, link, false, d.b)
    -- Gear carries its rank only while the marker asks for it, and the switch is made to win here rather than
    -- trusted to the call above: a cell that moves between two saved boxes keeps the atlas it held, so the
    -- rhombus stood on another character's gear with the marker out.
    if rankGear and not rankMark then ns.TierClear(b) end
    ns.FitOverlays(b)
    ns.MarkQuestItem(b)
    ns.MarkSell(b, (instant(link)), link)
    ns.MarkJunk(b, q)
    -- A record written before the flag existed carries no w, and reading that as "not
    -- warbound until equipped" is what turns such a piece into a green BoE badge. The strict
    -- question is asked instead: warbound on the link and not plain account binding. Only the
    -- records that predate the flag pay for it, since a fresh capture writes the answer.
    local vaultWue = d.w
    if vaultWue == nil then vaultWue = ns.IsWueGear(link, itemID) end
    ns.MarkBind(b, ns.BindLabel(link, itemID, d.b, vaultWue), q)
    ns.MarkOutfit(b, nil)
  else
    clearOverlays(b)
    SetItemButtonQuality(b, nil)
    ns.MarkQuestItem(b)
  end
  ns.ApplyIconZoom(b)
  ns.ApplyItemFont(b)
  ns.FitCount(b, count)
  local icon = b.icon or _G[(b:GetName() or "") .. "IconTexture"]
  if icon then icon:SetVertexColor(1, 1, 1, 1) end
  local nt = b:GetNormalTexture()
  if nt then nt:SetAlpha(0) end
  if b.ilvl then
    local lvl = d and d.v
    local shown = (lvl and lvl > 1) and ns.Badge("ilvl").on and lvl or nil
    b.ilvl:SetText(shown or "")
    ns.FitIlvl(b, shown)
    local c = ns.IlvlHue(link, q)
    if c then b.ilvl:SetTextColor(c.r, c.g, c.b) else b.ilvl:SetTextColor(Theme:C("overlay")) end
  end
  ns.SetSlotBorder(b, Theme:C("emptyLine"))
  -- Grouped view rings a reagent by its item class; the grid rings the bag the cell stands in. A snapshot cell
  -- has no live container to read, so the kind of bag comes in from the layout, which classified it off the
  -- item the record remembered; the reagent bag itself is still read by the slot it stands in.
  local reagentRing
  if b.wpeCat then
    reagentRing = (classID == Enum.ItemClass.Tradegoods or classID == Enum.ItemClass.Reagent)
  else
    reagentRing = (bagID == ns.reagentBag or kind == "prof")
  end
  -- The stamp beside the ring: the red below sets it, and every other branch leaves it cleared, so a cell the
  -- pass put back to its quality colour keeps no claim on the red it wore before.
  b.wpeSnapRed = nil
  if ns.Bags.reagentTint and reagentRing then
    local r = Theme.colors.reagent
    ns.SetRarityRing(b, r[1], r[2], r[3], RING_A)
  -- The unusable ring on a snapshot, judged for the character logged in, whichever record is on screen: the
  -- question a saved box answers here is "could I wear this". The record's own verdict is not read, since it
  -- described whoever was logged in when the capture was taken.
  elseif wantRed and canUse == false then
    local R = RED_FONT_COLOR
    ns.SetRarityRing(b, R.r, R.g, R.b, 1)
    -- The ring and the stamp go together: ns.SnapRingFill/BankSnapRingFill read the stamp, and the correction
    -- they make is safe either way now, but a stamp that lies about this pass is what the next reader believes.
    b.wpeSnapRed = link
  elseif ns.Bags.qualityBorder and classID == Enum.ItemClass.Questitem then
    ns.SetRarityRing(b, QUEST_YELLOW[1], QUEST_YELLOW[2], QUEST_YELLOW[3], RING_QUEST_A)
  elseif ns.Bags.qualityBorder and q and q >= 0 and ITEM_QUALITY_COLORS[q]
         and not decorated(b.IconOverlay) and not decorated(b.IconOverlay2) then
    local c = ITEM_QUALITY_COLORS[q]
    ns.SetRarityRing(b, c.r, c.g, c.b, RING_A)
  else
    ns.SetRarityRing(b)
  end
  ns.PaintSlotBg(b)
  if link then
    local name = link:match("%[(.-)%]")
    local m = b.meta or {}
    m.text = ((name or "") .. " " .. (iType or "") .. " " .. (iSub or "")):lower()
    m.q, m.ilvl, m.classID = q, d.v, classID
    m.subID, m.id = subID, itemID
    m.equipLoc, m.isGear = equipLoc, gear and true or false
    m.bag, m.slot, m.loc = nil, nil, nil
    m.link = link
    m.bound = d.b and true or false
    m.wb = nil
    m.exp = nil
    m.statset = nil
    m.reagent = classID == Enum.ItemClass.Tradegoods
                or classID == Enum.ItemClass.Reagent
    m.keystone = link:find("keystone:", 1, true) ~= nil
    -- Cosmetic is read from the game's own flag, not the armor subclass: Blizzard tags many cosmetic
    -- appearances as Armor/Miscellaneous (sub 0) or other subclasses rather than the Cosmetic subclass
    -- (5), so a subclass match caught almost nothing. IsCosmeticItem is the same test the tooltip's
    -- "Cosmetic" line uses. Nil-safe on a client without the API.
    m.cosmetic = (C_Item and C_Item.IsCosmeticItem and C_Item.IsCosmeticItem(link)) and true or false
    b.meta = m
    b.itemName = name
  else
    b.meta, b.itemName = nil, nil
  end
  return b.itemName
end

-- The search dim, in one number: the alpha a cell wears when the query does not match it (a bag hover
-- greys a cell the same way). Nothing else in the pass carries a dim of its own -- the note inside
-- ApplySearchToButton says why the badges and the ring ride this one -- so raised or lowered, it is raised
-- or lowered here and nowhere else. Too low a value makes a miss look like an empty slot, the icon all
-- but gone; 0.25 keeps the picture plainly there under the grey, and the badges' own shade on top still
-- flattens the cell.
local SEARCH_DIM = 0.25

-- The badge shade the misses wear on top of the cell's own: it is hung in the same pass that moves the
-- cell -- PaintBadgeDim, called from the moved-cell block of the search walk -- so the shade lands with
-- the dim and nothing catches up behind it. Only the movers are reached for: a pass that leaves a cell
-- the same colour never touches its badges. On ns. and not
-- file-local so the dress path, which sits hundreds of lines ahead, reads the same number without a
-- forward declaration.
ns.BADGE_DIM = 0.30

function ns.ApplySearchToButton(b, filters, blocked)
  if not b then return end
  -- A bare cell has nothing to walk: no icon to desaturate, no ring, no badge, and the one thing the walk
  -- below is for -- the cell's own alpha -- is written here from the same answer. The filters are still
  -- asked, through the same match, so an empty slot dims exactly when it always did: a slot with no meta
  -- matches a query never, and an empty query matches everything. The record is one boolean, since the dim
  -- is the whole of what this cell's picture turns on.
  if b.wpeBare then
    local miss = (blocked or (filters and not ns.MatchSearch(nil, filters))) and true or false
    local dim = (miss or b.bagMiss) and true or false
    if b.wpeBareDim ~= dim then
      b.wpeBareDim = dim
      b:SetAlpha(dim and SEARCH_DIM or 1)
    end
    return
  end
  -- Everything this pass does is a function of the five things below: the filters it was handed, whether
  -- the caller blocked the cell, the meta the match reads, the slot's own lock and the bag-hover flag. A
  -- cell still carrying all five has the picture it would be given, so the walk over the badges below is
  -- skipped for it. That matters because every pass of the layout and every in-place repaint visits every
  -- cell, and the badges are reached for by name (a string build and a global lookup each). A paint drops
  -- the record (see UpdateItemButton), since it can move the very badges the alphas reach for.
  blocked = blocked and true or false
  if b.wpeSearchSet and b.wpeSearchMeta == b.meta and b.wpeSearchFilters == filters
     and b.wpeSearchBlocked == blocked and b.wpeSearchLock == b.wpeItemLocked
     and b.wpeSearchBag == b.bagMiss then
    return
  end
  local miss = (blocked or (filters and not ns.MatchSearch(b.meta, filters))) and true or false
  b.searchMiss = miss
  -- A bag hover dims the same way: bagMiss rides along without touching the search flag, so a
  -- search and a hover combine and the leave pass restores whichever is still on.
  local dim = miss or b.bagMiss
  -- A keystroke hands in a fresh filter, so the match is asked again; the drawing need not be, because it is a
  -- function of the dim and the one flag it greys with. A cell that keeps its colour costs one match, which is
  -- what makes a query over three hundred cells cheap. A cell that moves pays six client calls: its alpha, one
  -- desaturation for the icon, and the ring's four -- desaturation is what a frame's alpha cannot carry, which is
  -- why the ring is written by hand. Everything else follows the alpha: ring textures, the addon's badges and the
  -- game's own. The badges' own shade is hung in this same pass, for this mover only, so the cells it did not
  -- move pay nothing. The generation ns.RefreshBagDim moves stays in the record, so a badge switched on or off,
  -- or a cell whose blockedness moved, re-dresses.
  local gen = ns.BlockGen or 0
  if b.wpeSearchPainted and b.wpeSearchDim == dim and b.wpeSearchGen == gen
     and b.wpeSearchPaintLock == b.wpeItemLocked and b.wpeSearchPaintBag == b.bagMiss then
    b.wpeSearchSet, b.wpeSearchMeta, b.wpeSearchFilters = true, b.meta, filters
    b.wpeSearchBlocked, b.wpeSearchLock, b.wpeSearchBag = blocked, b.wpeItemLocked, b.bagMiss
    return
  end
  b.wpeSearchSet, b.wpeSearchMeta, b.wpeSearchFilters = true, b.meta, filters
  b.wpeSearchBlocked, b.wpeSearchLock, b.wpeSearchBag = blocked, b.wpeItemLocked, b.bagMiss
  b.wpeSearchPainted = true
  b.wpeSearchDim, b.wpeSearchGen = dim, gen
  b.wpeSearchPaintLock, b.wpeSearchPaintBag = b.wpeItemLocked, b.bagMiss
  b:SetAlpha(dim and SEARCH_DIM or 1)
  -- A locked slot (a move in flight) greys the same as a search miss, so the two are ORed: this pass runs
  -- right after every layout, and setting desaturation from the miss alone would wipe the lock grey that
  -- UpdateItemButton/UpdateItemLock just set. The lock does not dim the whole cell (no alpha from
  -- SEARCH_DIM), only greys the art, so a locked-but-matching cell stays readable while it shows it is busy.
  local grey = dim or (b.wpeItemLocked and true or false)
  b.wpeLockShade = grey
  SetItemButtonDesaturated(b, grey)
  -- Desaturation reaches the icon alone, so the quality ring kept its hue on a dimmed
  -- cell and stayed the one colored thing on it. A color texture greys out under
  -- SetDesaturated the same way, and the flag survives a SetColorTexture repaint.
  if b.iT then
    b.iT:SetDesaturated(dim); b.iB:SetDesaturated(dim)
    b.iL:SetDesaturated(dim); b.iR:SetDesaturated(dim)
  end
  -- The cell moved, so its badges want their shade re-hung -- and they get it now, in this same pass,
  -- for this mover only: the pass already knows the picture changed here, so the shade costs one
  -- guarded walk over the badges of the moved cell and nothing anywhere else.
  ns.PaintBadgeDim(b)
end

-- The badge shade, hung in the same pass as the cell that moved (this is ApplySearchToButton's only
-- caller): one guarded pass over the addon's own badge objects, the count (the game's
-- own string, held by field or by name), the two coin shadows that mirror their coin, the lock that rides
-- the sell badge, and the game's own extras the old walk hung -- the quest mark, the taken tier mirror,
-- the new-item glow in both faces, the cooldown digits, and the three quality overlays (the white outline
-- among them). The game's other marks (new-item glow visibility, quest mark show) ride Show/Hide and want
-- nothing here.
local DIMKEYS = { "count", "ilvl", "bind", "outfit", "sell", "junk" }
local DIMEXTRA = { "wpeTier", "NewItemTexture", "BattlepayItemTexture", "cdText",
                   "IconOverlay", "IconOverlay2", "ProfessionQualityOverlay" }
function ns.PaintBadgeDim(b)
  if not b then return false end
  local dim = (b.searchMiss or b.bagMiss) and true or false
  local gen = ns.BlockGen or 0
  if b.wpeBadgeDim == dim and b.wpeBadgeDimGen == gen then return false end
  b.wpeBadgeDim, b.wpeBadgeDimGen = dim, gen
  local shade = dim and ns.BADGE_DIM or 1
  -- The ring's own alpha, the way the old double dim hung it: the parent's shade alone leaves the one
  -- colored thing on a dimmed cell brighter than everything around it.
  if b.iT then
    b.iT:SetAlpha(shade); b.iB:SetAlpha(shade); b.iL:SetAlpha(shade); b.iR:SetAlpha(shade)
  end
  -- The ring a cell wears is on its own edge lines (see edgeRarityRing), and those live in a frame of their
  -- own, so the button's alpha never reaches them: the shade has to be written here, exactly as it is for the
  -- texture path above. Without this the ring kept the shade of the paint that last drew it -- a ring drawn
  -- while a search was up stayed at BADGE_DIM after the search was cleared (the border read as gone), and a
  -- cell dimmed after its paint kept a ring at full strength on a faded cell.
  if b.edgeRing then
    writeEdge(b, b.ringR or 0, b.ringG or 0, b.ringB or 0,
              (dim and ns.BADGE_DIM or 1) * (b.ringA or 1))
  end
  for i = 1, #DIMKEYS do
    local key = DIMKEYS[i]
    local o
    if key == "count" then
      o = b.Count or (b.GetName and _G[(b:GetName() or "") .. "Count"])
    else
      o = b[key]
    end
    if o then
      local g = ns.Badge(key)
      local a = (g and g.on) and shade or 0
      o:SetAlpha(a)
      local bg = nil
      if key == "sell" then bg = b.sellBg elseif key == "junk" then bg = b.junkBg end
      if bg then bg:SetAlpha(a) end
    end
  end
  -- The lock rides the sell badge's shade; which face shows is Show/Hide, not this alpha.
  if b.sellLock then b.sellLock:SetAlpha(shade) end
  local q = b.wpeQuest
  if q then q:SetAlpha(shade) end
  local nm = nil
  for i = 1, #DIMEXTRA do
    local key = DIMEXTRA[i]
    local o = b[key]
    if not o then
      if nm == nil then nm = (b.GetName and b:GetName()) or "" end
      o = _G[nm .. key]
    end
    if o then o:SetAlpha(shade) end
  end
  return true
end

function ns.UpdateItemLock(b)
  if not (b and b.wpeBagID) then return end
  local info = (ns.ContainerInfo or C_Container.GetContainerItemInfo)(b.wpeBagID, b:GetID())
  b.wpeItemLocked = (info and info.isLocked) and true or false
  local shade = (b.wpeItemLocked or b.searchMiss or b.bagMiss) and true or false
  -- The grey is a texture job on the icon and its corners, and a lock refresh walks every cell of the tab
  -- the event named; asking for the shade the cell already wears is the whole of that walk's cost.
  if b.wpeLockShade == shade then return end
  b.wpeLockShade = shade
  SetItemButtonDesaturated(b, shade)
end

-- The slot flags live on the server: a Set comes back through BAG_SLOT_FLAGS_UPDATED, so a
-- menu reopened in the same breath still reads the old value. This remembers what was set and
-- answers that until the server confirms or three seconds pass -- the same optimistic read
-- Blizzard's own settings manager keeps. The event carries the bag, so only that bag's entries
-- (plus the backpack's, which rides along as bag 0 traffic) are dropped on it.
local flagCache = {}
local FLAG_CACHE_TTL = 3
do
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("BAG_SLOT_FLAGS_UPDATED")
  ev:SetScript("OnEvent", function(_, _, bagID)
    for k in pairs(flagCache) do
      local b = k:match("^(.-):")
      if b == nil or tonumber(b) == bagID or bagID == 0 then flagCache[k] = nil end
    end
  end)
end
local function flagGet(key, read)
  local e = flagCache[key]
  if e and (GetTime() - e.at) < FLAG_CACHE_TTL then return e.v end
  flagCache[key] = nil
  return read()
end
local function flagSet(key, write, v)
  write(v)
  flagCache[key] = { v = v, at = GetTime() }
end

-- Blizzard's own bag menu (Assign to Bag / Ignore this bag) on our bar buttons. The builders in
-- ContainerFrame.lua are file-locals, so this rebuilds the same menu out of the same public
-- pieces: the same slot flags, the same global strings, closing on click the same way. Nothing
-- of ours in it, so it reads, translates and behaves exactly like the game's own. The gate is
-- the game's too: filters only on plain bags, cleanup everywhere.
function ns.OpenBagFilterMenu(owner, bagID)
  if not (owner and MenuUtil and MenuUtil.CreateContextMenu) then return end
  if type(bagID) ~= "number" then return end
  if type(C_Container.GetBagSlotFlag) ~= "function"
      or type(C_Container.SetBagSlotFlag) ~= "function" then return end
  if not (Enum and Enum.BagSlotFlags) then return end
  local backID = Enum and Enum.BagIndex and Enum.BagIndex.Backpack or 0
  local isBack = (bagID == backID)
  local canFilter
  if type(ContainerFrame_CanContainerUseFilterMenu) == "function" then
    canFilter = ContainerFrame_CanContainerUseFilterMenu(bagID) and true or false
  else
    -- Same rule by hand: no backpack, no reagent bag, no profession bag.
    canFilter = bagID ~= backID and bagID ~= 5
    if canFilter and type(IsInventoryItemProfessionBag) == "function"
        and type(C_Container.ContainerIDToInventoryID) == "function" then
      local inv = C_Container.ContainerIDToInventoryID(bagID)
      if inv and IsInventoryItemProfessionBag("player", inv) then canFilter = false end
    end
  end
  local close = MenuResponse and MenuResponse.Close
  MenuUtil.CreateContextMenu(owner, function(_, root)
    if canFilter and BAG_FILTER_ASSIGN_TO
        and type(ContainerFrameUtil_EnumerateBagGearFilters) == "function"
        and type(BAG_FILTER_LABELS) == "table" then
      root:CreateTitle(BAG_FILTER_ASSIGN_TO)
      local function isSet(flag)
        return flagGet(bagID .. ":" .. tostring(flag),
          function() return C_Container.GetBagSlotFlag(bagID, flag) end)
      end
      local function flip(flag)
        local v = not isSet(flag)
        flagSet(bagID .. ":" .. tostring(flag),
          function(val) C_Container.SetBagSlotFlag(bagID, flag, val) end, v)
      end
      for _, flag in ContainerFrameUtil_EnumerateBagGearFilters() do
        if BAG_FILTER_LABELS[flag] then
          local box = root:CreateCheckbox(BAG_FILTER_LABELS[flag], isSet, flip, flag)
          if close and box then box:SetResponse(close) end
        end
      end
    end
    if BAG_FILTER_IGNORE then
      root:CreateTitle(BAG_FILTER_IGNORE)
      -- Cleanup: the backpack keeps its own CVar-style switch, every other bag a slot flag.
      if BAG_FILTER_CLEANUP then
        local function cleanRead()
          if isBack and type(C_Container.GetBackpackAutosortDisabled) == "function" then
            return C_Container.GetBackpackAutosortDisabled()
          end
          return C_Container.GetBagSlotFlag(bagID, Enum.BagSlotFlags.DisableAutoSort)
        end
        local function cleanWrite(v)
          if isBack and type(C_Container.SetBackpackAutosortDisabled) == "function" then
            C_Container.SetBackpackAutosortDisabled(v)
          else
            C_Container.SetBagSlotFlag(bagID, Enum.BagSlotFlags.DisableAutoSort, v)
          end
        end
        local function cleanIs() return flagGet(bagID .. ":clean", cleanRead) end
        local function cleanFlip()
          flagSet(bagID .. ":clean", cleanWrite, not cleanIs())
        end
        local box = root:CreateCheckbox(BAG_FILTER_CLEANUP, cleanIs, cleanFlip)
        if close and box then box:SetResponse(close) end
      end
      -- Sell Junk: same split, backpack switch versus the ExcludeJunkSell flag.
      if SELL_ALL_JUNK_ITEMS_EXCLUDE_FLAG then
        local function junkRead()
          if isBack and type(C_Container.GetBackpackSellJunkDisabled) == "function" then
            return C_Container.GetBackpackSellJunkDisabled()
          end
          return C_Container.GetBagSlotFlag(bagID, Enum.BagSlotFlags.ExcludeJunkSell)
        end
        local function junkWrite(v)
          if isBack and type(C_Container.SetBackpackSellJunkDisabled) == "function" then
            C_Container.SetBackpackSellJunkDisabled(v)
          else
            C_Container.SetBagSlotFlag(bagID, Enum.BagSlotFlags.ExcludeJunkSell, v)
          end
        end
        local function junkIs() return flagGet(bagID .. ":junk", junkRead) end
        local function junkFlip()
          flagSet(bagID .. ":junk", junkWrite, not junkIs())
        end
        local box = root:CreateCheckbox(SELL_ALL_JUNK_ITEMS_EXCLUDE_FLAG, junkIs, junkFlip)
        if close and box then box:SetResponse(close) end
      end
    end
  end)
end

function ns.CreateBagButton(parent, bagID, size)
  size = size or 22
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  ns.SnapBox(b, size, size)
  ns.PixelBackdrop(b)
  ns.SetBg(b, Theme:C("slot"))
  ns.SetEdge(b, Theme:C("stroke"))
  Theme:Track(b, function(s)
    ns.SetBg(s, Theme:C("slot"))
    ns.SetEdge(s, Theme:C(s.wpeHover and "accent" or "stroke"))
  end)
  b.wpeBagID = bagID
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetPoint("TOPLEFT", 1, -1); icon:SetPoint("BOTTOMRIGHT", -1, 1)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.icon = icon
  -- The free-slot number wears the stack count badge: its size and corner come from the same
  -- settings the item counts use, measured against this button's own cell size.
  local cf = math.max(10, math.floor(size * 0.30))
  local cnt = Theme:Label(b, cf, "text")
  b.count, b.Count = cnt, cnt
  b.wpeCell = size
  b:SetScript("OnEnter", function(s)
    s.wpeHover = true
    ns.SetEdge(s, Theme:C("accent"))
    if ns.Bags.HighlightBag then ns.Bags:HighlightBag(bagID) end
    GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
    if bagID == 0 then
      GameTooltip:SetText(BACKPACK_TOOLTIP or "Backpack")
    else
      GameTooltip:SetInventoryItem("player", C_Container.ContainerIDToInventoryID(bagID))
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(s)
    s.wpeHover = nil
    ns.SetEdge(s, Theme:C("stroke"))
    if ns.Bags.ClearBagHighlight then ns.Bags:ClearBagHighlight() end
    GameTooltip:Hide()
  end)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnDragStart", function(s)
    if s.wpeBagID ~= 0 then PickupBagFromSlot(C_Container.ContainerIDToInventoryID(s.wpeBagID)) end
  end)
  b:SetScript("OnReceiveDrag", function(s) ns.Bags:PlaceBagFromCursor(s.wpeBagID) end)
  b:SetScript("OnClick", function(s, button)
    if CursorHasItem() then
      ns.Bags:PlaceBagFromCursor(s.wpeBagID)
    elseif button == "LeftButton" and IsModifiedClick("PICKUPITEM") and s.wpeBagID ~= 0 then
      PickupBagFromSlot(C_Container.ContainerIDToInventoryID(s.wpeBagID))
    elseif button == "LeftButton" then
      -- A bare click is Blizzard's own bag menu (Assign to Bag / Ignore this bag), the same
      -- one the portrait button opens: the cursor and the pickup modifier keep their jobs.
      ns.OpenBagFilterMenu(s, s.wpeBagID)
    end
  end)
  return b
end

-- A bank bag slot on the client whose bank tabs are bag slots (Forever). The bag is not worn and has
-- no bag id of its own: it is an item in the container the client keeps for those slots, one slot per
-- tab, with the first tab being the bank itself and needing no bag. The cell is the bag window's own
-- shape (ns.CreateBagButton) and asks the same client, so the two read alike; what differs is that a
-- slot can be unbought, and the game moves a bag in or out of it through the container, not through
-- PutItemInBag. Read-only everywhere: no protected call, and the click is the game's own pickup.
local CB = Enum and Enum.BagIndex
local BANK_SLOTS = CB and CB.Characterbanktab
local BANK_TAB_1 = CB and CB.CharacterBankTab_1

function ns.BankSlotBought(slot)
  if not (BANK_SLOTS and C_Bank and C_Bank.FetchPurchasedBankTabData and Enum.BankType) then return false end
  local ok, data = pcall(C_Bank.FetchPurchasedBankTabData, Enum.BankType.Character)
  if not (ok and data) then return false end
  return data[slot] ~= nil
end

function ns.UpdateBankBagSlot(b)
  if not b or not b.slot then return end
  local bought = ns.BankSlotBought(b.slot)
  local info = bought and C_Container.GetContainerItemInfo(BANK_SLOTS, b.slot) or nil
  b.hasBag = info and true or false
  b.icon:SetTexture(info and info.iconFileID or [[Interface\PaperDoll\UI-PaperDoll-Slot-Bag]])
  b.icon:SetDesaturated(not bought)
  b.icon:SetAlpha(bought and 1 or 0.35)
  local free = info and BANK_TAB_1 and select(1, C_Container.GetContainerNumFreeSlots(BANK_TAB_1 + b.slot - 1))
  b.count:SetText((free and free > 0) and free or "")
end

function ns.CreateBankBagSlot(parent, slot, size)
  size = size or 22
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  ns.SnapBox(b, size, size)
  ns.PixelBackdrop(b)
  ns.SetBg(b, Theme:C("slot"))
  ns.SetEdge(b, Theme:C("stroke"))
  Theme:Track(b, function(s)
    ns.SetBg(s, Theme:C("slot"))
    ns.SetEdge(s, Theme:C(s.wpeHover and "accent" or "stroke"))
  end)
  b.slot = slot
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetPoint("TOPLEFT", 1, -1); icon:SetPoint("BOTTOMRIGHT", -1, 1)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.icon = icon
  local cf = math.max(10, math.floor(size * 0.30))
  local cnt = Theme:Label(b, cf, "text")
  cnt:SetPoint("BOTTOMRIGHT", -1, 1)
  b.count = cnt
  b.cntFontSize = cf
  -- One gesture in both directions: with a bag under the cursor the game swaps it into the slot, and with
  -- a bag already there it comes up on the cursor instead. Nothing is picked up from an unbought tab.
  local function take()
    if ns.BankSlotBought(slot) then C_Container.PickupContainerItem(BANK_SLOTS, slot) end
  end
  b:SetScript("OnEnter", function(s)
    s.wpeHover = true
    ns.SetEdge(s, Theme:C("accent"))
    -- Over the cell rather than beside it: the row is a strip at the top of the screen as often as not,
    -- and a tooltip hanging to the right runs off the edge there.
    GameTooltip:SetOwner(s, "ANCHOR_TOP")
    if s.hasBag then
      GameTooltip:SetBagItem(BANK_SLOTS, slot)
    elseif ns.BankSlotBought(slot) then
      GameTooltip:SetText(_G.BANK_BAG or "Empty bank bag slot")
    else
      GameTooltip:SetText(_G.BANK_BAG_PURCHASE or "Buy bank bag slot")
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(s)
    s.wpeHover = nil
    ns.SetEdge(s, Theme:C("stroke"))
    GameTooltip:Hide()
  end)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnClick", take)
  b:SetScript("OnDragStart", take)
  b:SetScript("OnReceiveDrag", take)
  ns.UpdateBankBagSlot(b)
  return b
end

-- Pinned cells: the favorites row and the pocket both draw them, and what a pinned cell knows or shows lives
-- here, once. The two lists stay apart -- each row keeps its own saved list and lookups -- and only the behaviour
-- is shared, on purpose: the pocket once learned exact item keys, ghost edges, level and craft tier while the
-- favorites row sat on bare item ids and bound itself to the wrong copy of a ring. Anything new about a pinned
-- cell goes into these functions, never into one of the two files. Nothing here asks the bank anything. A row that
-- draws pinned cells has to hear bag updates, equipment changes, gear set changes and ITEM_CHANGED.
function ns.PinArg(pin)
  if type(pin) == "number" then return pin end
  return ns.ItemStub(pin)
end

-- An equippable that does not stack is kept as its own item string, so the cell finds that
-- copy and not the twin with different bonus ids. Everything else is kept as a plain id.
-- One id fits every copy of an item, which is right for a stackable and wrong for gear:
-- two rings with the same id can differ in enchant, gems or track. This test is what
-- decides between a bare id pin and an exact item string pin.
function ns.GearID(id)
  local instant = ns.ItemInstant or (C_Item and C_Item.GetItemInfoInstant)
  local loc = id and select(4, instant(id))
  if not (loc and loc ~= "") then return false end
  local max = C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
  return (tonumber(max) or 1) <= 1
end

function ns.PinFor(id, link)
  local stub = ns.ItemStub(link)
  if not (id and stub) then return id end
  if ns.GearID(id) then return stub end
  return id
end

-- Put the item a pin names on the cursor, so the game's own drop targets take it the way they take a
-- bag item: a cell of the bar writes its item action (ActionButton's OnReceiveDrag calls PlaceAction on
-- whatever the cursor holds), a bag slot moves the piece itself, another pin takes the reference. The
-- pin is a reference and stays in its seat either way, so this is a copy in the only sense that
-- matters. A live cell knows the bag and the slot the pin is bound to, and the container reader takes
-- exactly that copy; C_Item.PickupItem reads a link and may resolve it by id alone, which is the wrong
-- ring when two share one and the wrong stack when two do. That reader stays for a pin with no slot
-- behind it -- a ghost has only its id or its stub to go by. Both stay inside a pcall because an id
-- the client has never seen answers with an error rather than an empty cursor; false means nothing
-- was picked up and the caller keeps its own drag.
function ns.PinPickup(pin, bag, slot)
  local held = C_Container and C_Container.PickupContainerItem
  if bag and slot and held then
    pcall(held, bag, slot)
    if CursorHasItem() then return true end
  end
  local pick = C_Item and C_Item.PickupItem
  if not (pick and pin) then return false end
  local info = ns.ItemStub(pin) or ns.ItemStubID(pin)
  if not info then return false end
  pcall(pick, info)
  return CursorHasItem()
end

function ns.PinIcon(id)
  -- C_Item.GetItemIconByID is the only reader: 12.1.5 removed the shim behind the bare GetItemIcon.
  -- The call stays inside a pcall because an id the client has never seen answers with an error rather
  -- than nil, and the default icon is the last answer either way.
  if C_Item and C_Item.GetItemIconByID then
    local ok, tex = pcall(C_Item.GetItemIconByID, id)
    if ok and tex then return tex end
  end
  return 134400
end

-- The name an id resolves to, or nil while the client has not answered for it yet: an id field prints
-- this beside the icon, and nil is what keeps the empty state empty.
function ns.PinName(id)
  local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
  -- The second reader is the namespace too: the bare GetItemInfo lost its shim in 12.1.5. It is a cached
  -- read and answers nil while the client has not answered for the id yet, which is what the caller wants.
  if type(name) ~= "string" or name == "" then
    name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  end
  if type(name) ~= "string" or name == "" then return nil end
  return name
end

-- Two keys have the same stem when they differ in bonus ids alone. Bonus ids are where an
-- upgrade lands, so a same stem candidate is the same item changed; a different stem means
-- something the owner chose by hand is different, the enchant, a gem or the suffix, and that
-- is a different copy that must never be adopted.
local function pinStem(k)
  return (type(k) == "string" and k:match("^(.*):")) or nil
end

-- The worn half of the scan is the expensive half: an ItemLocation per slot, the item's level, the set each
-- piece belongs to -- and the scan runs when a bag changes, which says nothing about gear. The answer is kept
-- with the links it was taken for: a piece equipped, swapped, enchanted or upgraded changes its link, the
-- signature moves with it, and the half is read again. A slot with no link is not read at all.
local wornCache = { sig = false, key = {}, ilvl = {}, set = {}, byID = {}, stub = {} }

-- One pass over the bags per row, filling that row's own tables: every item id, so a
-- stackable pin finds any copy; the exact key of the copies this row actually pins, so a
-- gear pin finds its own; and what is worn, with the item level and gear set of each piece.
function ns.PinScan(list, n, t)
  local function tab(k)
    t[k] = t[k] or {}
    wipe(t[k])
    return t[k]
  end
  local idBag, idSlot = tab("idBag"), tab("idSlot")
  local keyBag, keySlot = tab("keyBag"), tab("keySlot")
  -- Fresh tables every pass: the cached worn answer is shared by reference when nothing moved, so the tables
  -- stored on the caller's box must not be the ones a later pass wipes.
  local wornKey, wornIlvl, wornSet = {}, {}, {}
  t.wornKey, t.wornIlvl, t.wornSet = wornKey, wornIlvl, wornSet
  -- Nothing pinned: there is no question to answer, and a walk of every slot for it would be work the window
  -- never reads. The tables above are left empty, so a list emptied by a removal cannot answer from stale keys.
  if not n or n == 0 then return end
  local want, byKey, gear = {}, false, false
  for i = 1, (n or 0) do
    local pin = list and list[i]
    local id = ns.ItemStubID(pin)
    if id and type(pin) == "string" then want[id] = true; byKey = true end
    if id and ns.GearItem(id) then gear = true end
  end
  local bagKeys, wornKeys, stubFor = {}, {}, {}
  local function note(where, id, k)
    local a = where[id]
    if not a then a = {}; where[id] = a end
    a[#a + 1] = k
  end
  local function sweep(bag)
    for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
      local id = C_Container.GetContainerItemID(bag, slot)
      if id then
        if not idBag[id] then idBag[id], idSlot[id] = bag, slot end
        if want[id] then
          local info = C_Container.GetContainerItemInfo(bag, slot)
          local k = info and ns.ItemKey(info.hyperlink)
          if k then
            if not keyBag[k] then keyBag[k], keySlot[k] = bag, slot end
            if not stubFor[k] then stubFor[k] = ns.ItemStub(info.hyperlink) end
            note(bagKeys, id, k)
          end
        end
      end
    end
  end
  for _, bag in ipairs(ns.playerBags) do sweep(bag) end
  if ns.reagentBag then sweep(ns.reagentBag) end
  if not (byKey or gear) then return end
  local function addWorn(link, lvl, set)
    local id = tonumber(link:match("item:(%d+)"))
    local k = ns.ItemKey(link)
    if k then
      wornKey[k] = true
      if lvl then wornIlvl[k] = lvl end
      if set then wornSet[k] = set end
      if not stubFor[k] then stubFor[k] = ns.ItemStub(link) end
      if id then note(wornKeys, id, k) end
    end
    if id then
      local is = tostring(id)
      wornKey[is] = true
      if lvl then wornIlvl[is] = lvl end
      if set then wornSet[is] = set end
    end
  end
  local inv = GetInventoryItemLink
  if not inv then
    -- A client without the bare link reader: the per-slot read, once per scan. Nothing is cached, since the
    -- links were not read without a location to name them.
    local get = C_Item and C_Item.GetItemLink
    if get and ItemLocation then
      for slot = 1, 19 do
        local loc = ItemLocation:CreateFromEquipmentSlot(slot)
        if loc and C_Item.DoesItemExist(loc) then
          local link = get(loc)
          if link then
            addWorn(link,
              C_Item.GetCurrentItemLevel and C_Item.GetCurrentItemLevel(loc),
              ns.OutfitLabel(loc, tonumber(link:match("item:(%d+)"))))
          end
        end
      end
    end
  else
    -- Read the equipment half from the links first: a slot with no link has no item to describe, so it is not
    -- read at all, and the links are the signature of the whole answer. ItemLocation is made once and
    -- re-pointed, not made per slot; it is the expensive object of this loop.
    local slots, anyWorn = {}, false
    for slot = 1, 19 do
      local link = inv("player", slot)
      slots[slot] = link or ""
      if link then anyWorn = true end
    end
    if anyWorn then
      local sig = tostring(Sets.epoch or 0) .. "|" .. tostring(ns.Badge and ns.Badge("outfit").on)
                  .. "|" .. table.concat(slots, "|")
      if wornCache.sig == sig then
        wornKey, wornIlvl, wornSet = wornCache.key, wornCache.ilvl, wornCache.set
        t.wornKey, t.wornIlvl, t.wornSet = wornKey, wornIlvl, wornSet
        wornKeys = wornCache.byID
        for k, stub in pairs(wornCache.stub) do
          if not stubFor[k] then stubFor[k] = stub end
        end
      else
        local loc = ItemLocation and ItemLocation.CreateEmpty and ItemLocation:CreateEmpty()
        for slot = 1, 19 do
          local link = slots[slot]
          if link ~= "" then
            local lvl, set
            if loc then
              loc:SetEquipmentSlot(slot)
              lvl = C_Item.GetCurrentItemLevel and C_Item.GetCurrentItemLevel(loc)
              set = ns.OutfitLabel(loc, tonumber(link:match("item:(%d+)")))
            end
            addWorn(link, lvl, set)
          end
        end
        wornCache.sig = sig
        wornCache.key, wornCache.ilvl, wornCache.set = wornKey, wornIlvl, wornSet
        wornCache.byID = wornKeys
        wipe(wornCache.stub)
        for k, stub in pairs(stubFor) do wornCache.stub[k] = stub end
      end
    end
  end
  -- The body is only half the scan. An upgrade in the bags, or a copy that changed while nothing is worn,
  -- still has to reach the adoption below; the worn tables are simply empty when that half was not read.
  if not byKey then return end
  -- Second chance for a pin whose exact copy is nowhere: an upgrade, a gem or an enchant
  -- rewrites the bonus ids, and ITEM_CHANGED is not proven to arrive for every one of them.
  -- So a stale pin looks at what copies of that item exist and adopts one only when there is
  -- no choice to make: a single worn copy first, since a pin on gear is nearly always the
  -- piece being worn, otherwise a single copy in the bags. Two copies and it stays a ghost
  -- rather than guess, which is the whole reason the exact key exists. The candidate also has
  -- to share the stem, so a pinned copy resting in the bank cannot be replaced by the plain
  -- twin lying in the bags: that twin differs by its enchant, not by an upgrade.
  for i = 1, (n or 0) do
    local pin = list and list[i]
    if type(pin) == "string" then
      local k = ns.ItemKey(pin)
      if k and not keyBag[k] and not wornKey[k] then
        local id = ns.ItemStubID(pin)
        local w, b = wornKeys[id], bagKeys[id]
        local pick
        if w and #w == 1 then
          pick = w[1]
        elseif (not w or #w == 0) and b and #b == 1 then
          pick = b[1]
        end
        if pick and pinStem(pick) ~= pinStem(k) then pick = nil end
        local stub = pick and stubFor[pick]
        if stub then list[i] = stub end
      end
    end
  end
end

function ns.PinLocate(pin, t)
  if pin == nil or not t then return nil end
  if type(pin) == "number" then return t.idBag and t.idBag[pin], t.idSlot and t.idSlot[pin] end
  if type(pin) ~= "string" then return nil end
  local k = ns.ItemKey(pin)
  if not (k and t.keyBag) then return nil end
  return t.keyBag[k], t.keySlot[k]
end

function ns.PinWorn(pin, t)
  if pin == nil then return false end
  local k = ns.ItemKey(pin)
  if k and t and t.wornKey and t.wornKey[k] then return true end
  if type(pin) == "number" then
    -- 12.1.5 removed the shim behind the bare IsEquippedItem; the namespace is all that is left.
    local f = C_Item and C_Item.IsEquippedItem
    return (pin and f and f(pin)) and true or false
  end
  return false
end

function ns.PinIlvl(pin, t)
  local k = ns.ItemKey(pin)
  local lvl = k and t and t.wornIlvl and t.wornIlvl[k]
  if lvl then return lvl end
  -- The bare GetDetailedItemLevelInfo went with 12.1.5; the namespace is all that is left.
  local f = C_Item and C_Item.GetDetailedItemLevelInfo
  local arg = ns.PinArg(pin)
  if not (f and arg) then return nil end
  local ok, v = pcall(f, arg)
  return (ok and tonumber(v)) or nil
end

function ns.PinSet(pin, t)
  local k = ns.ItemKey(pin)
  return (k and t and t.wornSet and t.wornSet[k]) or nil
end

-- An upgrade, a gem, an enchant or a recraft rewrites the bonus ids of the item, so the exact
-- key of a pinned copy stops matching: the cell would sit on a ghost for good and print the
-- item level the piece had before. The game announces the change itself, and ITEM_CHANGED
-- carries the link from before and after, so the pin is moved onto the new link and stays
-- exact. Only a pin kept as an item string can go stale; a plain id never does.
function ns.PinRetarget(list, n, prev, new)
  local from, to = ns.ItemKey(prev), ns.ItemStub(new)
  if not (list and from and to) then return false end
  local hit = false
  for i = 1, (n or 0) do
    local pin = list[i]
    if type(pin) == "string" and ns.ItemKey(pin) == from then
      list[i] = to
      hit = true
    end
  end
  return hit
end

local function pinQuality(pin)
  local f = C_Item and C_Item.GetItemQualityByID
  local arg = ns.PinArg(pin)
  if not (f and arg) then return nil end
  local ok, q = pcall(f, arg)
  return (ok and tonumber(q)) or nil
end

-- Midnight dropped the two lowest crafting ranks, so building an atlas name out of the
-- quality number points at the wrong metal. Patch 12.0.0 added the pair of quality info
-- calls that hand back the atlas of the item itself, and asking the game is the only mapping
-- that stays right when the ranks are renamed or renumbered again. Reagent quality is asked
-- first and crafted second, the order the game uses on its own item buttons.
function ns.PinTier(pin)
  if ns.IsForever then return nil end
  local T = C_TradeSkillUI
  local arg = ns.PinArg(pin)
  if not (T and arg) then return nil end
  for _, name in ipairs({ "GetItemReagentQualityInfo", "GetItemCraftedQualityInfo" }) do
    local f = T[name]
    if f then
      local ok, info = pcall(f, arg)
      if ok and type(info) == "table" then
        local art = info.iconInventory or info.icon or info.iconSmall
        if art then return art end
      end
    end
  end
  return nil
end

function ns.PinGhost(parent)
  local g = ns.SlotGhost(parent)
  local tier = g:CreateTexture(nil, "OVERLAY")
  tier:SetDrawLayer("OVERLAY", 7)
  tier:Hide()
  g.tier = tier
  local cnt = Theme:Label(g, 11, "gone")
  cnt:SetPoint("BOTTOMRIGHT", -2, 2)
  cnt:Hide()
  g.cnt = cnt
  local ilvl = g:CreateFontString(nil, "OVERLAY")
  ilvl:SetDrawLayer("OVERLAY", 6)
  ilvl:SetTextColor(Theme:C("overlay"))
  ilvl:Hide()
  g.ilvl = ilvl
  local outfit = g:CreateFontString(nil, "OVERLAY")
  outfit:SetDrawLayer("OVERLAY", 6)
  outfit:SetTextColor(Theme:C("overlay"))
  outfit:Hide()
  g.outfit = outfit
  return g
end

-- The game's own badge is written out in Blizzard_ItemButton/Mainline/ItemButtonTemplate.lua:
-- anchored TOPLEFT at (-3, 2) on the button, drawn from the iconInventory atlas at the
-- atlas's own size, at OVERLAY sublevel 7. A runtime copy of that anchor off a row button
-- read whichever overlay happened to exist, ours as often as theirs, so the numbers come
-- from the source instead.
function ns.PinTierFit(g)
  if g.tierFit then return end
  g.tierFit = true
  g.tier:ClearAllPoints()
  g.tier:SetPoint("TOPLEFT", g, "TOPLEFT", -3, 2)
end



-- Blue edge means the item is on you, gold means it is not with you at all. Gear
-- carries its item level and its gear set instead of a count; the craft rank is
-- drawn on gear too, since the item level says how strong a piece is and the rank
-- says what it rolled. A missing stackable keeps its colours at half alpha so it
-- stays recognisable, the gold edge already says it is not with you.
function ns.PaintPin(g, pin, t, btn)
  if not g then return end
  ns.PaintGhostBg(g)
  if not pin then
    if g.icon then g.icon:Hide() end
    if g.tier then g.tier:Hide() end
    if g.cnt then g.cnt:Hide() end
    if g.ilvl then g.ilvl:Hide() end
    if g.outfit then g.outfit:Hide() end
    ns.SetEdge(g, Theme:C("emptyLine"))
    if g.SetRing then g:SetRing(nil) end
    return
  end
  local id = ns.ItemStubID(pin)
  local gear = ns.GearItem(id)
  g.icon:SetTexture(ns.PinIcon(id)); g.icon:Show()
  g.icon:SetDesaturated(gear)
  g.icon:SetAlpha(gear and 1 or 0.55)
  -- The ring is the ghost's own and sits over the cell art, since the backdrop's edge under that art is
  -- covered. Both are set from the one key so the two can never tell different stories.
  local edgeKey = ns.PinWorn(pin, t) and "worn" or "gone"
  ns.SetEdge(g, Theme:C(edgeKey))
  if g.SetRing then g:SetRing(edgeKey) end
  local art = ns.PinTier(pin)
  if g.tier then
    if art then
      ns.PinTierFit(g)
      g.tier:SetAtlas(art, true)
      local w0, h0 = g.tier:GetWidth() or 0, g.tier:GetHeight() or 0
      if w0 > 0 and h0 > 0 then
        local k = (g:GetWidth() or DEFAULT_CELL) / DEFAULT_CELL
        g.tier:SetSize(math.max(1, w0 * k), math.max(1, h0 * k))
      end
      g.tier:Show()
    else
      g.tier:Hide()
    end
  end
  if gear then
    if g.cnt then g.cnt:Hide() end
    local lvl = ns.Badge("ilvl").on and ns.PinIlvl(pin, t) or nil
    if g.ilvl then
      if lvl and lvl > 1 then
        ns.ApplyBadge(g, "ilvl")
        -- A pin kept as a plain id has no link to read a track from, so it wears whatever the
        -- quality switch says, the way the badge wore before tracks were read at all.
        local qc = ns.IlvlHue(type(pin) == "string" and pin or nil, pinQuality(pin))
        if qc then
          g.ilvl:SetTextColor(qc.r, qc.g, qc.b)
        else
          g.ilvl:SetTextColor(Theme:C("overlay"))
        end
        g.ilvl:SetText(lvl)
        g.ilvl:Show()
      else
        g.ilvl:Hide()
      end
    end
    local set = ns.PinSet(pin, t)
    if g.outfit then
      if set then
        ns.ApplyBadge(g, "outfit")
        g.outfit:SetText(set)
        g.outfit:Show()
      else
        g.outfit:Hide()
      end
    end
  else
    if g.ilvl then g.ilvl:Hide() end
    if g.outfit then g.outfit:Hide() end
    if g.cnt then
      local cb = ns.Badge("count")
      local cell = cellOf(g)
      local k = ns.BadgeScale(cell, "count", cb)
      -- The count on a ghost is its own string and not the one badgeObj looks for, so it is
      -- placed by hand here and has to take the same two numbers the badge would have.
      ns.SetOutlined(g.cnt, ns.BadgeSize("count", cell, cb))
      g.cnt:ClearAllPoints()
      g.cnt:SetPoint(ns.BadgePoint(cb), g, cb.c,
                     ns.BadgeOffset(cb.x, k), ns.BadgeOffset(cb.y, k))
      g.cnt:SetText("0")
      g.cnt:Show()
    end
  end
end

-- The overlay above a pinned cell owns the left button, so the game's own modified click
-- never runs on a pinned cell and dress-up has to be finished by hand. HandleModifiedItemClick
-- is not a protected call, and its dress-up branch is the very one the container template
-- reaches with the same arguments, so the cell asks for it directly and gets what the grid
-- would have got. A live pin asks with its location as well as its link, which is what the
-- branch prefers; a ghost has no slot to point at and asks with the link alone. An item the
-- client has never cached has neither, and then nothing happens -- there is nothing honest
-- to show, and a picture of an item nobody can name would not be one.
function ns.PinDressUp(bag, slot, pin)
  if not HandleModifiedItemClick then return end
  if bag and slot and C_Container and C_Container.GetContainerItemLink then
    local link = C_Container.GetContainerItemLink(bag, slot)
    if link then
      local loc
      if ItemLocation and ItemLocation.CreateFromBagAndSlot then
        loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
      end
      HandleModifiedItemClick(link, loc)
      return
    end
  end
  local id = ns.ItemStubID(pin)
  local link = id and select(2, C_Item.GetItemInfo(id))
  if link then HandleModifiedItemClick(link) end
end

-- Emptying a pinned cell lives on a key and not on a modifier: the left button of a pinned cell already
-- carries the gestures it can, and a fourth modifier would have to be taken from the three that are spoken for
-- (Ctrl is the game's own dress-up). The key is a real binding, owned by the client: it shows in the game's key
-- list, the player can move it there, and one press fires one binding, so a watched key's double hit is
-- impossible by construction. The action is called by the client, so the guards sit here: a fight, and a
-- keyboard in use for something else -- an edit box with focus owns the keystroke, and the chat line and an IME
-- composing in one are both edit boxes.
ns.LocalGlobal("BINDING_NAME_WARPEE_UNPIN", "Clear favorite or pocket cell")

-- The key as the player reads it, or nil when nothing is bound. Read at the moment it is
-- asked for and never kept: the binding can move at any time and a name captured at load
-- would go on naming the old key. The client hands a chord back in one piece, "SHIFT-BUTTON4"
-- or "ALT-R", which is how it is stored and not how a key is written out, so the parts are
-- asked one at a time and joined with a plus: "SHIFT + BUTTON4" rather than "S-B4".
local MODS = { SHIFT = true, CTRL = true, ALT = true, META = true }

-- The client writes a mouse button out in full -- "Mouse Button 5" -- and that is half a tooltip line, so the
-- row read as a sentence from the game's own settings rather than as a key. The short form is what a player
-- says anyway. The first three have a word in every language and are translated; MB4 and MB5 are read the same
-- way everywhere, and inventing a local spelling for them would only make the line longer and stranger.
local MOUSE_SHORT = {
  BUTTON1 = "LMB", BUTTON2 = "RMB", BUTTON3 = "MMB", BUTTON4 = "MB4", BUTTON5 = "MB5",
}
local MOUSE_TEXT = { LMB = true, RMB = true, MMB = true }

local function keyWord(part)
  local s = GetBindingText and GetBindingText(part)
  if type(s) ~= "string" or s == "" or s == part then return nil end
  return s
end

function ns.PinKeyName()
  -- Both slots: the key settings hand a second binding a slot of its own, and a player who
  -- put theirs in the second one is as bound as any other. Read through the one reader that asks
  -- the client on its own line, because the `and` form of the call keeps a single value.
  if not GetBindingKey then return nil end
  local k1, k2 = GetBindingKey("WARPEE_UNPIN")
  local k = (k1 and k1 ~= "" and k1) or (k2 and k2 ~= "" and k2) or nil
  if not k then return nil end
  local out = {}
  for part in tostring(k):gmatch("[^-]+") do
    local short = MOUSE_SHORT[part]
    if short then
      local txt = MOUSE_TEXT[short] and ns.L[short]
      out[#out + 1] = (type(txt) == "string" and txt ~= "" and txt) or short
    else
      local word = keyWord(part)
      -- A single letter is the client's own shorthand for a modifier, and this line is not the place for it:
      -- the token itself is the word the game writes.
      if MODS[part] and (not word or #word < 2) then word = part end
      out[#out + 1] = word or part
    end
  end
  if #out == 0 then return nil end
  return table.concat(out, " + ")
end

function ns.PinUnpin()
  if InCombatLockdown() then return end
  if GetCurrentKeyBoardFocus() then return end
  -- The hover first: a mouse-button press re-resolves what is under it for the buttons the
  -- frames listen to, so asking at press time stops seeing a catcher that never signed up
  -- for that button, while a keypress asks nothing and leaves a stale answer behind. Enter
  -- and Leave come from motion and not from presses, so they read the same for either.
  local over = ns.PinHover
  if not (over and over:IsShown() and over:IsMouseOver()) then over = nil end
  if not over and GetMouseFoci then
    local foci = GetMouseFoci()
    over = (type(foci) == "table") and foci[1] or nil
  end
  local remove = over and over.wpeUnpin
  if remove then remove() end
end

-- Bindings.xml can only call a global, and the two rows that draw pinned cells cannot call
-- each other, so the binding lands here and the row that owns the cell answers through
-- wpeUnpin.
function WarpeeUnpin()
  ns.PinUnpin()
end

-- The catcher hands over both the fact that it is a pinned cell and what emptying it means,
-- so the two rows that draw them share the one key and neither has to know about the other.
-- It also reports its own hover: motion, unlike presses, reads the same for keys and buttons.
function ns.PinWatch(catcher, remove)
  catcher.wpeUnpin = remove
  if catcher.HookScript then
    catcher:HookScript("OnEnter", function(s) ns.PinHover = s end)
    catcher:HookScript("OnLeave", function(s) if ns.PinHover == s then ns.PinHover = nil end end)
  end
end

-- An action nobody has bound comes back as nothing at all on one build and as the empty string on
-- another, and an empty string is true in Lua: read that way, a row with no key on it answers as
-- bound. One reading for both builds, both slots, so "no key" never passes for a key.
local function pinKeys()
  -- Called on its own line and not through `and`: that form keeps one value of a call, and the second
  -- slot of a binding would be dropped on the floor with it.
  if not GetBindingKey then return nil end
  local k1, k2 = GetBindingKey("WARPEE_UNPIN")
  if k1 == "" then k1 = nil end
  if k2 == "" then k2 = nil end
  return k1, k2
end

-- Either slot: a key the game keeps in the second one is as bound as the first, and a check that looked
-- at the first alone read that row as empty.
local function pinBound()
  local k1, k2 = pinKeys()
  return k1 or k2
end

-- The key arrives set on the first login that has this code: the middle button, then Delete, then the Alt+R
-- chord. The order is the client's defaults, not ours -- the camera holds BUTTON3 on some clients (pitch
-- down, move and steer) and Delete is spoken for just as often -- so a fresh client can refuse every mouse
-- and keyboard default this row has ever had, and the chord is the one key left that is free of both.
-- Nothing is taken from somebody else: a key is used only when its action comes back empty.
-- The mark is written only once a key is really on the row, because the binding itself lives in the client's
-- own cache and not in this addon's saved variables: a profile carried to another client brings the mark and
-- no key, and a mark written before an attempt that did not land left the row empty for good. Until a key is
-- there, every login asks again.
local DEFAULT_PIN_KEYS = { "BUTTON3", "DELETE", "ALT-R" }

local function defaultPinKey()
  if not WarpeeDB then return end
  if InCombatLockdown() then return end
  if not (GetBindingKey and GetBindingAction and SetBinding and SaveBindings) then return end
  -- A row this addon defaulted is put back on the middle button the moment that button is free: the fallback
  -- was chosen for a reason that has since passed, and it was never the player's choice. A player who moved
  -- the key himself has a key that is not the one written here, so his is left exactly where he put it.
  local cur, mine = pinBound(), WarpeeDB.pinKey
  -- Profiles written before the Alt+R ask. On a client whose middle button belongs to the camera and whose
  -- Delete is spoken for as well, the old ladder ran out of keys and left the row empty for good, with the mark
  -- that says the question was answered. The stamp is written once and drops that mark, so the ladder runs
  -- again and lands on the chord. A row that already holds a key keeps it -- a working key is not something to
  -- take away -- and only a row on the Delete this addon chose is recorded as ours, so the move to the middle
  -- button can still happen the day that button is free.
  if (WarpeeDB.pinVer or 0) < 1 then
    WarpeeDB.pinVer = 1
    if cur then
      -- Delete is read as this addon's own only where the old build had marked the row as its own: a key the
      -- player put there himself carries no mark, and a key of the player's is never moved or recorded.
      if WarpeeDB.pinBind and not WarpeeDB.pinKey and cur == "DELETE" then
        WarpeeDB.pinKey, mine = "DELETE", "DELETE"
      end
      WarpeeDB.pinBind = true
    else
      WarpeeDB.pinBind, WarpeeDB.pinKey, WarpeeDB.pinFix = nil, nil, nil
    end
  end
  if WarpeeDB.pinBind and cur and mine and cur == mine and cur ~= "BUTTON3"
     and (GetBindingAction("BUTTON3") or "") == "" then
    SetBinding(cur)
    cur = nil
  end
  if WarpeeDB.pinBind then
    if cur then return end
    -- A profile that carries the mark without a key: it was written by a build that read an empty
    -- binding as a bound one, and the row it left empty has to fill in without the profile being
    -- wiped. Asked once, so a player who clears the key himself keeps it cleared.
    if WarpeeDB.pinFix then return end
    WarpeeDB.pinFix = true
    WarpeeDB.pinBind = nil
  end
  if cur then WarpeeDB.pinBind = true; return end
  for _, key in ipairs(DEFAULT_PIN_KEYS) do
    if (GetBindingAction(key) or "") == "" then
      SetBinding(key, "WARPEE_UNPIN")
      SaveBindings((GetCurrentBindingSet and GetCurrentBindingSet()) or 1)
      -- What was written, so a later login can tell this addon's own default from a key the player chose.
      WarpeeDB.pinKey = key
      break
    end
  end
  if pinBound() then WarpeeDB.pinBind = true end
end

-- A profile reset asks this question again in the same session, not on the next login.
ns.PinDefaultKey = defaultPinKey

-- A mouse button over a pinned cell never reaches the game's binding: the cell's own catcher takes the click,
-- so the cell has to answer it. The click arrives with the frame's name of the button -- MiddleButton,
-- Button4, Button5 -- while a binding calls the same buttons BUTTON3..5, and a modifier is part of the key the
-- game stores ("SHIFT-BUTTON4"), so the whole chord is asked for. The click is taken only when that chord is
-- free or holds this addon's own action: a button somebody else has spoken for stays theirs, exactly as it
-- does in the default. The wheel is not one of these -- a wheel binding fires over any frame.
local CLICK_BINDS = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

local function chordKey(key, mods)
  if #mods == 0 then return key end
  return table.concat(mods, "-") .. "-" .. key
end

function ns.PinMouseClear(button)
  local key = CLICK_BINDS[button]
  if not key or not GetBindingAction then return false end
  local mods = {}
  if IsShiftKeyDown and IsShiftKeyDown() then mods[#mods + 1] = "SHIFT" end
  if IsControlKeyDown and IsControlKeyDown() then mods[#mods + 1] = "CTRL" end
  if IsAltKeyDown and IsAltKeyDown() then mods[#mods + 1] = "ALT" end
  local rev = {}
  for i = #mods, 1, -1 do rev[#rev + 1] = mods[i] end
  local function ours(k)
    local act = (GetBindingAction(k) or "")
    return act == "" or act == "WARPEE_UNPIN"
  end
  -- A chord's modifiers are written in the client's own order and this reads somebody else's string, so both
  -- orders are asked, and both have to come back free or holding this addon's action.
  return ours(chordKey(key, mods)) and ours(chordKey(key, rev))
end

-- The rings of a saved box are drawn at the end of the layout that placed its cells, in the same frame: the
-- window never shows a piece in its quality colour and turns it red a moment later. The call is a hook, not an
-- edit, because the layout is the bags window's own.
local snapRingEv = CreateFrame("Frame")
snapRingEv:RegisterEvent("PLAYER_LOGIN")
snapRingEv:SetScript("OnEvent", function()
  local B = ns.Bags
  if not (B and ns.SnapRingFill) then return end
  -- Every way a saved box can come back on screen: the layout that places its cells, and the resume that draws
  -- one already open. The ring is set at the end of each, in the same frame, and a deferred pass covers the items
  -- whose data is still on its way.
  local function after()
    if B.snap then
      local left = ns.SnapRingFill()
      if left and left > 0 then ns.SnapRingSoon() end
    elseif ns.BagsRingFill then
      local painted, left = ns.BagsRingFill()
      if ((painted or 0) > 0 or (left or 0) > 0) and ns.RingSettleSoon then
        ns.RingSettleSoon("bags")
      end
    end
  end
  if B.Layout then hooksecurefunc(B, "Layout", after) end
  if B.Resume then hooksecurefunc(B, "Resume", after) end
  -- The bank and the warband draw their saved box with the same paint and had no pass of their own: a cell
  -- painted while the client had not described its item stayed unringed, and nothing ever asked it again. Its
  -- cells are placed a slice at a time, so the hook is the end of the pass (HideUnclaimed) rather than its
  -- start -- by then every cell of the plan has been drawn.
  local K = ns.Bank
  if K and ns.BankSnapRingFill then
    local function afterBank()
      if K.snap then
        local left = ns.BankSnapRingFill()
        if left and left > 0 then ns.SnapRingSoon() end
      elseif ns.BankRingFill then
        -- The live grid: the ring each cell should wear now, drawn on the cell that already stands there (see
        -- ns.BankRingFill for why the paint guard cannot answer this on its own).
        local painted, left = ns.BankRingFill(true)
        if ((painted or 0) > 0 or (left or 0) > 0) and ns.RingSettleSoon then
          ns.RingSettleSoon("bank")
        end
      end
    end
    if K.HideUnclaimed then hooksecurefunc(K, "HideUnclaimed", afterBank) end
  end
end)

local pinEv = CreateFrame("Frame")
pinEv:RegisterEvent("PLAYER_LOGIN")
pinEv:SetScript("OnEvent", function()
  C_Timer.After(1, defaultPinKey)
end)
