local addonName, ns = ...
local Theme = ns.Theme

-- The currencies the client itself tracks ("show in backpack"), drawn as one row of slot-sized cells under the
-- grid, seamed off by the same hairline the sections wear. Icon and count per currency in the client's order,
-- wrapped to the grid's width -- nothing hides behind a "+N": what is tracked is what is drawn. The row grows
-- left to right, right to left or centred a line at a time; Measure answers its height and Place seats it.
-- Why the client's list and not an own one: the track flag lives in the character panel, and a second list beside
-- it means two editors that disagree -- a tick here the panel never saw, pins there returning next login after
-- being taken off here. So a tick here IS the client's flag, the row reads GetBackpackCurrencyInfo (what the
-- game's own strip reads), and the panel behind it ticks the same flag per row, with the transfer door on the
-- rows the client marks transferable. The row never walks the full list: that expands headers and fires
-- CURRENCY_DISPLAY_UPDATE, the event the row answers -- the walk lives in the picker, open and behind a flag.

local Cur = {}
ns.Cur = Cur
-- Bumped whenever a currency event or a tracking change may have moved what the header's currency switch
-- should say: the bags' HasCurrencies caches its answer against this number, so one open reads the client's
-- list once instead of once per header pass.
Cur.gen = 0

local CHIP_GAP  = 12   -- cell to cell, both ways
-- The compact row's own measure: one chip of a number and a sixteen-point icon, eight points of air
-- between chips and between lines. Same band of the window as the cells, half as tall. The width is what
-- the counted text needs with room to spare: Cur.CountText keeps five glyphs before it folds (a "9,999"
-- or the short "12.3k" past it), which is about 38 points at this face, so three points of air, the text,
-- two more, the icon and its two come to 68. Narrowing it to 56 cut the fourth digit down to an ellipsis,
-- so the air is what buys the number its width, not slack.
local CMP_W, CMP_H, CMP_GAP = 68, 20, 8
local MAX_WATCH = 40   -- the read stops at the first empty slot; this is only the ceiling it never climbs

local pending
-- A currency event moved the watched list since the last read. Until one does, the rows the row already
-- holds are current, and an open has no reason to ask the client for all of them again.
local dirty = true
-- A full read of the watched list has been paid this session. The one unnamed CURRENCY_DISPLAY_UPDATE that
-- the event handler takes covers the first list of a session; when a layout has already read the whole list,
-- that event has nothing left to answer and its read would be the second one of the same open.
local scannedLate = false
-- The read was paid off the open frame, a beat after the world was entered (Cur:Apply). It is the same
-- read, so it is only taken once: a tick while the window is shut has no row to update, and asking the
-- client for the whole list on every tick of a closed window is the cost this cache exists to avoid.
local warmed = false
-- One read, named by the pass that asked for it.
local function readList(why, out)
  local rows = Cur.ReadWatched(C_CurrencyInfo, out)
  return rows
end

------------------------------------------------------------------------------
-- Reading (pure: the API table is handed in)
------------------------------------------------------------------------------
-- The client's own tracking list, in its own order: the entry GetBackpackCurrencyInfo answers with.
-- Stops at the first slot the client leaves empty (it returns nothing past its list).
function Cur.ReadWatched(CI, out)
  wipe(out)
  if not (CI and CI.GetBackpackCurrencyInfo) then return out end
  for i = 1, MAX_WATCH do
    local pin = CI.GetBackpackCurrencyInfo(i)
    if not pin then break end
    local id = pin.currencyTypesID
    if id then
      out[#out + 1] = {
        id = id,
        name = pin.name or "",
        icon = pin.iconFileID,
        q = pin.quantity or 0,
      }
    end
  end
  return out
end

-- The client's whole currency list, walked with every collapsed header opened first, because
-- GetCurrencyListInfo only answers for the sections that are open. `expanded` comes back holding the
-- headers this had to open, so the caller can put the player's panel back the way it found it (see
-- Cur.RestoreList). Section names are kept as heading rows -- the panel draws them, the row ignores
-- them. Each row carries the client's own flags: `watched` is the backpack pin the row reads,
-- `transfer` marks a currency another character can send over.
function Cur.WalkList(CI, out, expanded)
  wipe(out)
  if not (CI and CI.GetCurrencyListSize and CI.GetCurrencyListInfo) then return out, expanded end
  -- First pass: open. The list grows as it opens, so the size is re-read on every step, which also walks
  -- the sections a section reveals (nested headers included).
  local i = 1
  while i <= (CI.GetCurrencyListSize() or 0) do
    local e = CI.GetCurrencyListInfo(i)
    if e and e.isHeader and not e.isHeaderExpanded and CI.ExpandCurrencyList then
      CI.ExpandCurrencyList(i, true)
      if expanded then expanded[#expanded + 1] = i end
    end
    i = i + 1
  end
  -- Second pass: read. Everything here is the client's own words and order, so the panel and the game's
  -- own currency tab can never disagree about a name or a count.
  --
  -- Depth rides alongside: the client answers a flat, already-ordered list, and `headerIndex` names the
  -- entry each row sits under -- for a header, its parent section, and for a currency, its section. One
  -- pass holds every parent's own depth before its children are read, so a header whose parent is a header
  -- is a subgroup (level two and deeper). The panel reads a level to tell a group from a subgroup; a client
  -- that answers no `headerIndex` leaves every header at level one, which is the flat list it always was.
  local level = {}
  for idx = 1, (CI.GetCurrencyListSize() or 0) do
    local e = CI.GetCurrencyListInfo(idx)
    if e then
      local lv = 1
      local parent = e.headerIndex
      if parent and parent > 0 and level[parent] then lv = level[parent] + 1 end
      level[idx] = lv
      if e.isHeader then
        if e.name and e.name ~= "" then out[#out + 1] = { header = true, name = e.name, level = lv } end
      elseif e.currencyID then
        out[#out + 1] = {
          id = e.currencyID,
          name = e.name or "",
          icon = e.iconFileID,
          q = e.quantity or 0,
          max = e.maxQuantity or 0,
          watched = e.isShowInBackpack and true or nil,
          transfer = e.isAccountTransferable and true or nil,
          found = e.discovered ~= false,
          level = lv,
        }
      end
    end
  end
  return out, expanded
end

-- Puts the client's sections back the way they stood. Reverse order on purpose: collapsing a later header
-- does not move the ones before it, so the recorded indices still point where they did.
function Cur.RestoreList(CI, expanded)
  if not (CI and CI.ExpandCurrencyList and expanded) then return end
  for k = #expanded, 1, -1 do CI.ExpandCurrencyList(expanded[k], false) end
end

-- The count as the client writes it in its own tracker: thousands separated, and folded once the line
-- would run past its budget. The fold is ns.ShortCount, the cell's own writing: exact to four digits,
-- one letter and never past three from ten thousand. The coin line is written with its own short form
-- (ns.ShortNumber); this badge only has to fit.
function Cur.CountText(q, budget)
  q = tonumber(q) or 0
  budget = tonumber(budget) or 5
  local text = (BreakUpLargeNumbers and BreakUpLargeNumbers(q)) or tostring(math.floor(q))
  if #text > budget then
    text = ns.ShortCount(q)
  end
  return text
end

------------------------------------------------------------------------------
-- The flag (both ways: a tick here is the character panel's own pin)
------------------------------------------------------------------------------
-- The player's own display order, kept by the profile: watched ids in the arrangement the cells were
-- dragged into. Ids the order does not know stand at the tail, in the client's order, so a fresh pin
-- lands right. A seat is forgotten the moment tracking stops, from either side -- a re-track is a new pin
-- and stands at the tail, never back where it stood.
function Cur.Order()
  if not (WarpeeDB and type(WarpeeDB.curOrder) == "table") then
    if WarpeeDB then WarpeeDB.curOrder = {} else return {} end
  end
  return WarpeeDB.curOrder
end

-- The way the row grows, the player's own pick: left to right the plain walk, right to left the mirror
-- (the first currency at the right edge, the row growing left), from the middle the block centred a line
-- at a time. Anything else -- an old profile, a stale value -- reads as the factory choice: from the middle.
function Cur.Dir()
  local d = WarpeeDB and WarpeeDB.curDir
  if d == "ltr" or d == "rtl" or d == "center" then return d end
  return "center"
end

-- The row's look: the shipped cells, or the narrow line of number and small icon. An unknown value --
-- an old profile, a typo -- reads as the shipped one.
function Cur.Style()
  local s = WarpeeDB and WarpeeDB.curStyle
  return s == "compact" and "compact" or "icons"
end

function Cur:Remember(id)
  if not id then return end
  local o = Cur.Order()
  for i = 1, #o do if o[i] == id then return end end
  o[#o + 1] = id           -- a fresh pin takes the tail
end

-- The seat is gone the moment tracking stops: a re-track is a new pin, not a homecoming.
function Cur.Forget(id)
  if not id then return end
  local o = Cur.Order()
  for i = #o, 1, -1 do if o[i] == id then table.remove(o, i) end end
end

-- Move the carried cell ahead of `target`, or to the end when it lands on bare content. A drop on
-- itself changes nothing.
function Cur:MoveOrder(from, target)
  if not from then return end
  local o = Cur.Order()
  for i = #o, 1, -1 do if o[i] == from then table.remove(o, i) end end
  if target and target ~= from then
    local to = #o + 1
    for i = 1, #o do if o[i] == target then to = i; break end end
    table.insert(o, to, from)
  else
    o[#o + 1] = from
  end
  Cur:Apply(true)
end

-- The player's own order over the client's: watched ids the order remembers keep their seats, and every
-- id the order has never met takes the tail after them, in the client's own order, so a fresh pin lands
-- at the right end of the row. Pruned first: an untrack from the character tab never passes this file, so
-- its seat would linger here and hand the re-track its old place, middle or tail included; forgetting it
-- here means a re-track stands fresh at the tail.
function Cur.Sort(rows)
  local order = Cur.Order()
  do
    local live = {}
    for i = 1, #rows do live[rows[i].id] = true end
    local k = 0
    for i = 1, #order do if live[order[i]] then k = k + 1; order[k] = order[i] end end
    for i = #order, k + 1, -1 do order[i] = nil end
  end
  local pos = {}
  for i = 1, #order do if pos[order[i]] == nil then pos[order[i]] = i end end
  local fresh = {}
  for i = 1, #rows do
    if not pos[rows[i].id] then fresh[#fresh + 1] = rows[i].id end
  end
  for i = 1, #fresh do order[#order + 1] = fresh[i] end
  if #fresh > 0 then
    wipe(pos)
    for i = 1, #order do if pos[order[i]] == nil then pos[order[i]] = i end end
  end
  table.sort(rows, function(a, b) return (pos[a.id] or 0) < (pos[b.id] or 0) end)
end

function Cur:SetWatched(id, on)
  if not (id and C_CurrencyInfo and C_CurrencyInfo.SetCurrencyBackpackByID) then return false end
  on = on and true or false
  -- No cap here on purpose: nobody keeps one -- the flag is set blind and the client sorts out what
  -- its own backpack fits.
  if on then Cur:Remember(id) end
  if not on then Cur.Forget(id) end
  C_CurrencyInfo.SetCurrencyBackpackByID(id, on)
  -- The client sends no event for a tracking change (its own frames repaint by hand after the same
  -- call), so the row and the panel repaint here, at once, instead of waiting for a reload.
  Cur:Apply(true)
  return true
end

------------------------------------------------------------------------------
-- The transfer door (a pointer, not a push: the window is protected)
------------------------------------------------------------------------------
-- The transfer itself (RequestCurrencyFromAccountCharacter) is a protected call: it only runs on an
-- untainted path, and opening the game's CurrencyTransferMenu from addon code taints that path -- the
-- game's own confirm button then dies with ADDON_ACTION_FORBIDDEN naming us. So the door only walks the
-- player to the game's own currency tab; the transfer click itself stays the player's own, untainted.
-- A transfer the client has just run is the rest of this Ctrl's business. Laying the client's list out
-- again to arm another row hides the panel the transfer menu hangs on, so the menu goes with it: the
-- window the player just opened vanishes under their own held key. One transfer per Ctrl press, then;
-- the key coming up is the player asking for the next one.
local xferSpent
-- Whether the client's transfer menu is standing right now. It hangs on the same panel the arming has to
-- hide, and it belongs to the currency it was opened for.
local function xferMenuUp()
  local popup = _G.TokenFramePopup
  return popup and popup.IsShown and popup:IsShown() and true or nil
end

function Cur:OpenTransfer(id)
  if not id then return end
  -- The door is a walk to the currency tab, and the tab is where the transfer menu stands: opening it
  -- under a menu that is already up puts a second, empty transfer panel over the one in hand. While the
  -- player is in the middle of a transfer the click answers nothing instead.
  if xferSpent or xferMenuUp() then return end
  -- The currency tab is protected, so walking to it is left alone in combat: a Ctrl-click there answers
  -- nothing rather than reaching for a frame the client will refuse.
  if InCombatLockdown and InCombatLockdown() then return end
  if not ToggleCharacter then return end
  -- The door only ever opens: pressing it with the tab already standing would shut the very window the
  -- player asked for, which is what a plain ToggleCharacter does.
  if TokenFrame and CharacterFrame and CharacterFrame:IsShown() and TokenFrame:IsShown() then return end
  ToggleCharacter("TokenFrame")
end

------------------------------------------------------------------------------
-- The quick transfer: Ctrl-click on a cell, done by the client's own buttons
------------------------------------------------------------------------------
-- C_CurrencyInfo.RequestCurrencyFromAccountCharacter is AllowedWhenUntainted: a currency id written by
-- addon Lua, or the transfer menu opened from it, taints the path and the game's own confirm button dies
-- with ADDON_ACTION_FORBIDDEN (the note above this section is that history). So nothing here touches
-- the client's state. The cell is an InsecureActionButtonTemplate, and a Ctrl-click asks the *client* to
-- click two of its own frames -- the currency's row in the character panel, which selects it and fills the
-- popup, and the popup's transfer toggle, which opens the menu -- both in the client's own, untainted
-- context. The addon only names frames.
local XFER_SOUNDS = { 567422, 567507, 567433 }   -- character info tab, open, close
local xferBusy, xferInCombat, watch, armWatch
local function xferLocked()
  return xferInCombat or InCombatLockdown()
end

local function xferMute()
  for i = 1, #XFER_SOUNDS do MuteSoundFile(XFER_SOUNDS[i]) end
end
local function xferUnmute()
  C_Timer.After(0, function()
    for i = 1, #XFER_SOUNDS do UnmuteSoundFile(XFER_SOUNDS[i]) end
  end)
end

-- The native list must be laid out to obtain a row without assigning its currency from addon Lua.
-- Each request owns its callback and timeout; cancelled rows must never become click targets later.
local function clientRow(request, onRow)
  local CI = C_CurrencyInfo
  local CF, TF, popup = _G.CharacterFrame, _G.TokenFrame, _G.TokenFramePopup
  local sb = TF and TF.ScrollBox
  local toggle = popup and popup.CurrencyTransferToggleButton
  if not (CI and CF and sb and toggle and sb.GetFrames
          and BaseScrollBoxEvents and sb.RegisterCallback and sb.UnregisterCallback) then
    onRow(nil)
    return
  end

  local row, settled, restored, staging, staged, subscribed, muted, waitFrame, waiting
  local alphaC, alphaT
  local characterParent, tokenParent, characterShown, tokenShown
  local function restore()
    if restored or not settled or staging then return end
    -- Combat may begin after the hover. SetParent/HideUIPanel on these native panels must wait for
    -- PLAYER_REGEN_ENABLED; abandoning restoration would leave the staged panels in the wrong parent.
    if staged and xferLocked() then
      request.cancelled = true
      request.restore = restore
      watch:RegisterEvent("PLAYER_REGEN_ENABLED")
      return
    end
    restored = true
    request.restore = nil
    if staged then
      local ok = pcall(function()
        if CF.SetAlpha then CF:SetAlpha(alphaC or 1) end
        if TF.SetAlpha then TF:SetAlpha(alphaT or 1) end
        sb:ClearAllPoints()
        sb:SetPoint("TOPLEFT", CF.Inset, 4, -4)
        sb:SetPoint("BOTTOMRIGHT", CF.Inset, -22, 2)
        CF.SetParent(CF, characterParent)
        TF.SetParent(TF, tokenParent)
        HideUIPanel(TF)
        HideUIPanel(CF)
        if tokenShown then ShowUIPanel(TF) end
        if characterShown then ShowUIPanel(CF) end
      end)
      if not ok then row = nil end
    end
    if request.cancelled then row = nil end
    onRow(row)
  end
  local function finish(result)
    if settled then return end
    settled, row = true, result
    if subscribed then
      subscribed = nil
      sb:UnregisterCallback(BaseScrollBoxEvents.OnLayout, request)
    end
    if waitFrame then
      waitFrame:UnregisterAllEvents()
      waitFrame = nil
    end
    if muted then muted = nil; xferUnmute() end
    restore()
  end
  request.cancel = function()
    request.cancelled = true
    finish(nil)
  end

  -- Where the currency sits in the client's own list. The list is the client's to fill, and on the
  -- first hover of a session it can still be empty.
  local function scan()
    local i = 0
    while i < (CI.GetCurrencyListSize() or 0) do
      i = i + 1
      local info = CI.GetCurrencyListInfo(i)
      if info then
        if info.isHeader then
          if not info.isHeaderExpanded and CI.ExpandCurrencyList then CI.ExpandCurrencyList(i, true) end
        else
          local link = CI.GetCurrencyListLink and CI.GetCurrencyListLink(i)
          local cid = link and CI.GetCurrencyIDFromLink and CI.GetCurrencyIDFromLink(link)
          if cid == request.id then return i end
        end
      end
    end
  end

  -- Laying the client's list out is the expensive half, and it is the half that has to be done before
  -- the press. Split out of the body so that a list with no data yet can be waited on and staged
  -- again, instead of giving up inside the frame the hover arrived in.
  local function stage()
    if settled or staged or xferLocked() then return end
    local index = scan()
    if not index then
      -- Nothing to arm yet: the client fills the list when its own data arrives. A hover that ran
      -- before that armed nothing, the click fell back to the currency tab, and the player had to
      -- press again -- the "it worked the second time" report. So wait for the data once, and give
      -- up if the second look finds nothing either: there is one wait per hover, not a queue of them.
      if waiting then finish(nil); return end
      waiting = true
      waitFrame = CreateFrame("Frame")
      local f = waitFrame
      -- By name and through a pcall: a client without one of these events must not fail to load.
      pcall(f.RegisterEvent, f, "CURRENCY_DISPLAY_UPDATE")
      pcall(f.RegisterEvent, f, "ACCOUNT_CHARACTER_CURRENCY_DATA_RECEIVED")
      f:SetScript("OnEvent", function(s)
        s:UnregisterAllEvents()
        if settled then return end
        -- The list is filled by the client's own handler, so the scan is asked for after it.
        C_Timer.After(0, function()
          if settled or staged then return end
          local queued = pcall(stage)
          if not queued then request.cancel() end
        end)
      end)
      -- A longer leash than the staging itself: nothing is on screen while waiting, and a cold list
      -- can take more than a couple of frames to arrive. The player's own click is not held by it.
      C_Timer.After(2.5, function() if not settled then finish(nil) end end)
      return
    end

    characterParent, tokenParent = CF:GetParent(), TF:GetParent()
    characterShown, tokenShown = CF:IsVisible(), TF:IsVisible()
    -- The client's list has to be on screen to be laid out, and a panel on screen is a panel the player
    -- sees: at the corner of the display it read as a stray window flying past on every hover. It stands
    -- at no alpha for the length of the staging and is handed back at its own.
    alphaC = CF.GetAlpha and CF:GetAlpha() or 1
    alphaT = TF.GetAlpha and TF:GetAlpha() or 1
    if CF.SetAlpha then CF:SetAlpha(0) end
    if TF.SetAlpha then TF:SetAlpha(0) end
    staged, muted = true, true
    xferMute()
    HideUIPanel(CF)
    HideUIPanel(TF)
    if settled or xferLocked() then finish(nil); return end
    CF.SetParent(CF, UIParent)
    TF.SetParent(TF, CF)
    sb:ClearAllPoints()
    sb:SetHeight(30 * (CI.GetCurrencyListSize() or 1))
    sb:SetWidth(200)
    sb:SetPoint("TOPLEFT", UIParent)
    subscribed = true
    sb:RegisterCallback(BaseScrollBoxEvents.OnLayout, function()
      if settled then return end
      if xferLocked() then request.cancel(); return end
      local read, found = pcall(function()
        for _, frame in ipairs(sb:GetFrames() or {}) do
          local data = frame.elementData
          if data and data.currencyID == request.id then return frame end
        end
      end)
      if not read then finish(nil) elseif found then finish(found) end
    end, request)
    if not settled then ShowUIPanel(CF) end
    if not settled then ShowUIPanel(TF) end
  end

  staging = true
  local ok = pcall(stage)
  staging = nil
  if not ok then request.cancel() end
  if settled then
    restore()
  elseif not waiting then
    -- Only the staged list needs a leash this short: it is on screen, off the corner. A wait for data
    -- has its own, and its own frame in which nothing is staged.
    C_Timer.After(0.5, function() finish(nil) end)
  end
end

-- The frames this chain names -- TokenFrame, TokenFramePopup, CurrencyTransferMenu -- live in
-- Blizzard_TokenUI, a load-on-demand addon the client only pulls in when the currency tab is first
-- opened. Before that the very first Ctrl-click found no frames to arm, fell back to the tab, and made
-- the player click twice: the first click loading the client's own UI, the second reaching the menu. So
-- the addon is pulled in quietly at login, and again, out of combat, on the hover that finds nothing.
local TOKEN_UI = "Blizzard_TokenUI"
local function tokenUI()
  if _G.TokenFramePopup then return true end
  if InCombatLockdown() then return nil end
  pcall(function()
    if C_AddOns and C_AddOns.LoadAddOn then C_AddOns.LoadAddOn(TOKEN_UI) end
  end)
  return _G.TokenFramePopup and true or nil
end

do
  local boot = CreateFrame("Frame")
  boot:RegisterEvent("ADDON_LOADED")
  local function ask()
    -- Quietly, before the first Ctrl-click ever needs it; never in combat.
    if InCombatLockdown() then return end
    pcall(function()
      if C_AddOns and C_AddOns.LoadAddOn then C_AddOns.LoadAddOn(TOKEN_UI) end
    end)
  end
  boot:SetScript("OnEvent", function(_, name)
    if name == addonName then
      boot:UnregisterEvent("ADDON_LOADED")
      ask()                       -- may be refused while the loading screen stands
    elseif name == "PLAYER_LOGIN" or name == "PLAYER_REGEN_ENABLED" then
      boot:UnregisterEvent("PLAYER_LOGIN")
      if InCombatLockdown() then
        boot:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
      end
      boot:UnregisterEvent("PLAYER_REGEN_ENABLED")
      if not _G.TokenFramePopup then ask() end   -- the second chance, now that the screen is down
      -- The hidden transfer button misses the first data-ready event; request before its first click.
      local CI = C_CurrencyInfo
      if CI and CI.RequestCurrencyDataForAccountCharacters then
        pcall(CI.RequestCurrencyDataForAccountCharacters)
      end
    end
  end)
  boot:RegisterEvent("PLAYER_LOGIN")
end

-- Arms one cell for the client's own click chain: the press clicks the currency's row in the character panel
-- (which selects it), the release clicks the popup's transfer toggle (which opens the menu). Both clicks are the
-- client's own, in the client's own context -- the addon only names the frames. It runs on the Ctrl-hover before
-- the press (arming lays the client's currency list out off screen, the expensive half), and a cell never armed
-- carries no attributes at all, so its click can never reach the transfer by accident.
-- Why the release is the plain clickbutton: a modifier-prefixed release dies the moment the player lets go of
-- Ctrl before the mouse button, which is most players -- the popup appeared alone, the toggle was never clicked.
-- The press target stays the Ctrl one, so a plain press never reaches the chain at all. One layout owns the
-- native panels until restoration; a newer hover starts after its dispatch returns.
local function transferTarget(cell, id)
  return cell and id and cell.SetAttribute and cell.wpeID == id
    and cell.IsVisible and cell:IsVisible()
end

-- The arm is normally made by the hover that comes first, but a pointer that did not move fires no
-- OnEnter: a strip or picker reopened under it, a row repainted, combat that ended with the pointer
-- still resting on the cell. The Ctrl press reads the region under the pointer itself, so that click
-- is not the unarmed fallback -- which opens the currency tab and leaves the menu for a second press.
-- The topmost region can be a child of the cell (a picker tick, a tooltip anchor), so each region's
-- parents are walked before the next one is tried.
local function hoveredCell()
  local foci = ns.MouseFoci()
  if not foci then return nil end
  for i = 1, #foci do
    local f = foci[i]
    for _ = 1, 4 do
      if not f then break end
      if f.wpeID and f.SetAttribute and f.IsVisible and f:IsVisible() then return f end
      -- A widget bar or a secure frame can be the focus, and GetParent throws on those; the guarded step
      -- ends the walk there, where nothing of ours can be above it.
      f = ns.ParentOf(f)
    end
  end
end

function Cur:ArmTransfer(cell, id)
  if not transferTarget(cell, id) or not IsControlKeyDown() or xferLocked() or not tokenUI() then return end
  -- The client's own answer first: a currency it would refuse has no arm to make, and the staging below is
  -- the expensive half of a press that could not land.
  if not Cur.TransferState(id) then return end
  -- The arming lays the client's whole currency list out on screen, which is the expensive half of it, so
  -- a cell that already carries the arm for this very currency asks for nothing. Without this every hover
  -- of the same row paid for the staging again, and the staged list was the flash the player saw.
  if Cur.armed == cell and cell.wpeArmed and cell.wpeID == id then return end
  -- A transfer already ran under this Ctrl: arming again would hide the panel its menu stands on (see
  -- xferSpent). The hover still remembers the want, so pressing Ctrl anew serves it without a second move.
  if xferSpent then return end
  local toggle = _G.TokenFramePopup and _G.TokenFramePopup.CurrencyTransferToggleButton
  if not toggle then return end
  Cur.wantArm = { cell = cell, id = id }
  if xferBusy then return end
  if Cur.armed and Cur.armed ~= cell then Cur:DisarmTransfer(Cur.armed, true) end
  local request = { cell = cell, id = id }
  xferBusy = request
  clientRow(request, function(row)
    if xferBusy ~= request then return end
    xferBusy = nil
    if xferLocked() or not IsControlKeyDown() then return end
    local want = Cur.wantArm
    if not (want and transferTarget(want.cell, want.id)) then return end
    if want.cell ~= cell or want.id ~= id then
      -- OnLayout registrations made during dispatch are deferred by the client until it returns.
      C_Timer.After(0, function()
        if Cur.wantArm == want and not xferBusy then Cur:ArmTransfer(want.cell, want.id) end
      end)
      return
    end
    if request.cancelled or not (row and row.elementData and row.elementData.currencyID == id) then return end
    cell:SetAttribute("pressAndHoldAction", true)
    cell:SetAttribute("clickbutton", toggle)
    cell:SetAttribute("ctrl-clickbutton-startup", row)
    cell.wpeArmed = true
    Cur.armed = cell
  end)
end

function Cur:DisarmTransfer(cell, leaving)
  local all = cell == nil
  local want = Cur.wantArm
  if leaving and want and (all or want.cell == cell) then Cur.wantArm = nil end
  local request = xferBusy
  if request and (all or request.cell == cell) and request.cancel then request.cancel() end
  cell = cell or Cur.armed
  if not cell then return end
  if cell.SetAttribute then
    cell:SetAttribute("clickbutton", nil)
    cell:SetAttribute("ctrl-clickbutton-startup", nil)
  end
  cell.wpeArmed = nil
  if Cur.armed == cell then Cur.armed = nil end
end

-- A hover wants the transfer whether or not Ctrl is down yet. The arm has to stand before the press, so a
-- player who hovers first and presses Ctrl after would otherwise be answered with the fallback -- the
-- currency tab -- for that one click, and would need a second press to reach the menu. So the want is
-- remembered, and the watcher above arms it the moment the key goes down.
function Cur:WantTransfer(cell, id)
  if not (cell and id) then return end
  -- Combat has no transfer door at all: the hover neither remembers a want nor arms the cell, so a
  -- Ctrl-press in combat can never reach the client's protected chain.
  if xferLocked() then return end
  if self.armed and (self.armed ~= cell or self.wantArm and self.wantArm.id ~= id) then
    self:DisarmTransfer(self.armed, true)
  end
  Cur.wantArm = { cell = cell, id = id }
  if IsControlKeyDown and IsControlKeyDown() then Cur:ArmTransfer(cell, id) end
end

-- The release target is the plain clickbutton, so the disarm follows the key rather than the pointer: the
-- moment Ctrl is let go, the armed cell loses its attributes. A plain press on a row whose holder stopped
-- holding Ctrl can then never open the client's menu on its own.
armWatch = function()
  if watch then return end
  watch = CreateFrame("Frame")
  watch:RegisterEvent("MODIFIER_STATE_CHANGED")
  -- An arm made before combat would keep its click attributes through the lockdown, and those would
  -- still ask the client's protected chain for a transfer. Entering combat drops the arm and the want.
  watch:RegisterEvent("PLAYER_REGEN_DISABLED")
  watch:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
      -- The event can arrive before InCombatLockdown turns true; cancellation must not restore panels here.
      xferInCombat = true
      watch:RegisterEvent("PLAYER_REGEN_ENABLED")
      Cur:DisarmTransfer(nil, true)
      return
    elseif event == "PLAYER_REGEN_ENABLED" then
      if InCombatLockdown() then return end
      xferInCombat = nil
      watch:UnregisterEvent("PLAYER_REGEN_ENABLED")
      local request = xferBusy
      if request and request.restore then request.restore() end
      -- A tip built in combat says nothing about the transfer and does not rebuild itself when the
      -- fight ends. Its own OnEnter is asked again, so the hint comes back with the rest of the tip
      -- and nothing here can drift from what a fresh hover would say.
      local tip = _G.GameTooltip
      local owner = tip and tip.IsShown and tip:IsShown() and tip.GetOwner and tip:GetOwner()
      if owner and owner.wpeID and owner.GetScript then
        local enter = owner:GetScript("OnEnter")
        if enter then pcall(enter, owner) end
      end
      return
    end
    local down = IsControlKeyDown and IsControlKeyDown()
    if not down then
      -- Letting the key go ends the request as well as the arm: the next transfer is the player asking
      -- again, and it may lay the client's list out for it (see xferSpent).
      xferSpent = nil
      Cur:DisarmTransfer()
      return
    end
    local want = Cur.wantArm
    if not want then
      local cell = hoveredCell()
      if cell and Cur.TransferState(cell.wpeID) then want = { cell = cell, id = cell.wpeID } end
    end
    if want and not Cur.armed then Cur:ArmTransfer(want.cell, want.id) end
  end)
end

-- The transfer's own outcome, which nothing else reports. An arm is a set of frames named by us: when the
-- client refuses a transfer, the row it named may be stale, and the next Ctrl-click would be led into a
-- dead menu with no second chance. So a failure drops the arm and the want and asks for the account data
-- again, and the next hover arms against a fresh list. The event is the only report of a refusal, so the
-- arm cannot be left standing on the strength of a click that never landed.
do
  local f = CreateFrame("Frame")
  pcall(f.RegisterEvent, f, "CURRENCY_TRANSFER_FAILED")
  f:SetScript("OnEvent", function()
    Cur:DisarmTransfer(nil, true)
    local CI = C_CurrencyInfo
    if CI and CI.RequestCurrencyDataForAccountCharacters then pcall(CI.RequestCurrencyDataForAccountCharacters) end
  end)
end

-- The watcher stands from the load, not from the first arm: the hover that wants the transfer is a hover
-- made with Ctrl still up, so the key-down is the only thing that can arm it -- and a watcher born inside
-- that same key-down would never hear it. Without this the first Ctrl-click of a session reaches the
-- fallback and opens the currency tab, and only the second one lands on the menu.
armWatch()

-- The client's transfer menu is a frame of its own and it stands while the transfer runs and after it;
-- what it cannot do on its own is stay off the currency tab it was born in, because that tab is hidden by
-- the arming. The menu is set beside the character panel and left to the client, so nothing closes it and
-- nothing taints the confirm.
function Cur:PlaceTransfer()
  -- The menu lives on the protected currency tab, so moving it is left alone in combat as well.
  if InCombatLockdown and InCombatLockdown() then return end
  local popup = _G.TokenFramePopup
  if not (popup and CharacterFrame and popup.SetPoint) then return end
  local function place()
    if xferLocked() or not popup:IsShown() then return end
    -- The menu is up, so this Ctrl press has had its transfer (see xferSpent).
    xferSpent = true
    if popup.ClearAllPoints then popup:ClearAllPoints() end
    popup:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", 3, -28)
  end
  -- The menu is filled inside the click's own frame, so the anchor is asked for twice: once now and once
  -- after the client has drawn it.
  place()
  if C_Timer and C_Timer.After then C_Timer.After(0, place) end
end

-- Only the client's own flag decides whether a cell offers the transfer at all.
function Cur.Transferable(id)
  local CI = C_CurrencyInfo
  return (id and CI and CI.IsAccountTransferableCurrency and CI.IsAccountTransferableCurrency(id)) and true or nil
end

-- The one line a refused transfer says, in our own words and in every language the addon ships. The
-- client's own sentence is the one it writes on its disabled Transfer button, and a client running the
-- game in a language the addon does not use leaves that sentence untranslated in the middle of our tip
-- (English text between two Russian hints). So nothing is taken from the client but the reason itself,
-- its own enum (DISABLED_ERROR_MESSAGE in Blizzard_CurrencyTransfer.lua); the wording is short, because
-- the line stands between two other hints, and the Warband wears the name our locales give it.
local function reasonText(reason)
  local E = Enum and Enum.AccountCurrencyTransferResult
  if not (E and reason) then return nil end
  local key = (reason == E.MaxQuantity and "You already hold the maximum")
    or (reason == E.NoValidSourceCharacter and "Not enough currency in the Warband to transfer")
    or (reason == E.CannotUseCurrency and "Not for this character")
    or (reason == E.TransactionInProgress and "Transfer in progress")
    or (reason == E.CurrencyTransferDisabled and "Transfers are off")
  return key and ns.L[key] or nil
end

-- Whether a Ctrl-click on this currency has anything to do right now, asked exactly the way the client's
-- own Transfer button asks it (CurrencyTransferToggleButtonMixin:UpdateEnabledState in
-- Blizzard_CurrencyTransfer.lua): the currency has to be the client's own Warband-transferable kind, the
-- account data the transfer menu is built from has to be in, no transfer of the client's may be running,
-- and CanTransferCurrency has to agree about this id. `true` means the press can be served. `nil` plus a
-- line is the client's answer that it would refuse -- its own button is greyed with those very words, and
-- ours must not promise a click the game would drop, nor walk the player to the currency tab for it.
local dataAsked = 0
function Cur.TransferState(id)
  -- The Forever build has no Warband: no other character to pull a currency from, no transfer menu to walk
  -- to, and nothing a hint could promise. Gated here instead of left to IsAccountTransferableCurrency,
  -- which is the client's own answer: a build that carries the question but not the door would otherwise
  -- print a key for a press it cannot serve. One gate covers the coin's tip, the picker's rows and the
  -- quick transfer's arm, because all three ask this function first.
  if ns.IsForever then return nil end
  if not Cur.Transferable(id) then return nil end
  local CI = C_CurrencyInfo
  -- A client that ships no such question keeps the old door: the flag alone decides, which is what the
  -- module did before the client started answering for itself.
  if not (CI and CI.CanTransferCurrency) then return true end
  if CI.IsCurrencyTransferInProgress and CI.IsCurrencyTransferInProgress() then
    return nil, ns.L["Transfer in progress"]
  end
  if CI.IsAccountCharacterCurrencyDataReady and not CI.IsAccountCharacterCurrencyDataReady() then
    -- The list behind the transfer menu is the client's to fetch; its own button asks for it the moment
    -- it is shown, and a hover is that same moment for us. Throttled, because a hover walks the whole row.
    local now = GetTime()
    if now - dataAsked > 2 and not (InCombatLockdown and InCombatLockdown())
       and CI.RequestCurrencyDataForAccountCharacters then
      dataAsked = now
      pcall(CI.RequestCurrencyDataForAccountCharacters)
    end
    return nil, ns.L["Loading transfer data"]
  end
  local ok, reason = CI.CanTransferCurrency(id)
  if ok then return true end
  return nil, reasonText(reason)
end

-- Writes one of the two transfer lines at the tip's cursor. The two are not the same line in different
-- words: the key to the press is a hint and wears the hints' grey, while the reason is the client saying
-- no to a press the player was about to make, and takes the kit's one red (Theme danger).
function Cur.AddTransferLine(text, refused)
  local r, g, b = 0.9, 0.9, 0.9
  if refused then r, g, b = Theme:C("danger") end
  GameTooltip:AddLine(ns.TipInk(text, r, g, b), r, g, b, true)
end

-- The one line a coin's tip says about the transfer, where the caller writes its lines in one run: the
-- key while the press can be served, the reason while it cannot, and nothing at all for a currency the
-- game never transfers. Combat keeps the whole thing out -- there is no door there (see Cur:WantTransfer).
-- Callers that place the line themselves (the coin's own tip, where a refusal steps ahead of the hints)
-- ask Cur.TransferState instead.
function Cur.AddTransferTip(id)
  if InCombatLockdown and InCombatLockdown() then return end
  local ok, why = Cur.TransferState(id)
  if ok then
    Cur.AddTransferLine(ns.L["Ctrl + LMB to transfer currency from another character"])
  elseif why then
    Cur.AddTransferLine(why, true)
  end
end

------------------------------------------------------------------------------
-- The cell
------------------------------------------------------------------------------
-- The window's own icon zoom, texcoords only: the cell keeps its anchors, only the crop moves --
-- the same unit the slots zoom by (see ApplyIconZoom), so a zoomed bag zooms its purse with it.
local ZOOM_UNIT = 1.19
local function zoomIcon(icon)
  local z = (ns.Bags and ns.Bags.iconZoom or 1) * ZOOM_UNIT
  if z > 1 then
    local t = (1 - 1 / z) / 2
    icon:SetTexCoord(t, 1 - t, t, 1 - t)
  else
    icon:SetTexCoord(0, 1, 0, 1)
  end
end

------------------------------------------------------------------------------
-- Carrying (the addon's own reorder language: lift, float, mark the seat)
------------------------------------------------------------------------------
-- The painters live below this pass, but the pass calls them: Lua does not hoist locals, so a
-- function declared up here would only see empty globals under those names. The seats are booked
-- here, the bodies fill them below.
local chipEdge, paintEdge, chipRing, chipKey, ringJob, paintRing, restEdge, hotEdge

-- How a currency that is not with you fades. The shipped cell halves its icon, as it always has. The
-- narrow chip keeps it whole: at sixteen points a half-faded icon did not read as a ghost but as a cell
-- whose alpha had been left out, and the nought in the gone ink already says there is none of it.
local function ghostAlpha(s)
  return (s and s.wpeCmp) and 1 or 0.55
end

-- The cursor, in the window frame's own coordinates: x from the left edge, y downward from the top.
-- nil while the scale is not ready, so every caller bails instead of guessing.
local function cursorAt(row)
  local frame = row.frame
  if not frame then return nil end
  local s = frame:GetEffectiveScale()
  if not s or s == 0 then return nil end
  local cx, cy = GetCursorPosition()
  local l, t = frame:GetLeft(), frame:GetTop()
  if not (cx and l and t) then return nil end
  return cx / s - l, t - cy / s
end

-- The cell count, wrapped: the tracked chips and the add door. The door always holds the seat past the
-- last coin, so it follows the row's growth like one more cell -- rightmost on a plain walk, leftmost
-- when mirrored, the right end of the block when the row grows from the middle. Without a currency the
-- row is no row at all (Measure answers zero), so the door never stands alone.
local function seats(row)
  return #(row.rows or {}) + (row.plus and 1 or 0)
end

-- How many seats one wrapped line carries: a full `cols` until the last line, which holds the remainder.
local function lineCount(n, cols, line)
  local c = n - line * cols
  if c > cols then c = cols end
  if c < 0 then c = 0 end
  return c
end

-- Where seat `k` (0-based) stands, in the window frame's own coordinates, for the row's growth direction.
-- Left to right is the plain walk; right to left right-aligns every line and reverses it, so the first
-- currency sits at the right edge and the row grows left; from the middle centres each line, so a short
-- last line stands centred rather than flush left.
local function seatAt(row, k)
  local stepX = row.stepX or ((row.size or 30) + (row.gap or CHIP_GAP))
  local stepY = row.stepY or stepX
  local cols = row.perLine or row.cols or 1
  local gapX = row.gapX or row.gap or CHIP_GAP
  local n = seats(row)
  local line = math.floor(k / cols)
  local p = k % cols
  local cnt = lineCount(n, cols, line)
  local gw = row.gridW or (cols * stepX - gapX)
  local blockW = cnt * stepX - gapX
  local dir = row.dir or "ltr"
  local off = 0
  if dir == "rtl" then off = gw - blockW; p = cnt - 1 - p
  elseif dir == "center" then off = (gw - blockW) / 2 end
  return (row.x0 or 0) + off + p * stepX, (row.top or 0) + line * stepY
end

-- The seat the held cell would land ahead of, read off the cursor over the wrapped grid: the line the
-- cursor's y falls in, then the column its x falls in out of the seats that line actually carries. Past
-- the seats the answer is one past them. The column is read back into the row's own order by the growth
-- direction, so a drop lands where the eye points whichever way the row grows. Shown seats only.
local function dropSlot(row)
  local cx, cy = cursorAt(row)
  if not cx then return nil end
  local stepX = row.stepX or ((row.size or 30) + (row.gap or CHIP_GAP))
  local stepY = row.stepY or stepX
  local gapX = row.gapX or row.gap or CHIP_GAP
  local gapY = row.gapY or gapX
  local cols = row.perLine or row.cols or 1
  local n = seats(row)
  local lastLine = math.floor((n - 1) / cols)
  local line = math.floor((cy - (row.top or 0) + gapY / 2) / stepY)
  if line < 0 then line = 0 elseif line > lastLine then line = lastLine end
  local cnt = lineCount(n, cols, line)
  local gw = row.gridW or (cols * stepX - gapX)
  local blockW = cnt * stepX - gapX
  local dir = row.dir or "ltr"
  local off = 0
  if dir == "rtl" then off = gw - blockW
  elseif dir == "center" then off = (gw - blockW) / 2 end
  -- The row starts at the content's left edge, not at the window's own: without taking `x0` out the
  -- whole index sat a fraction of a cell to the right of the hand, so the mark and the drop both landed
  -- one seat past the point the player was pointing at.
  -- Half a step, not half a gap: the boundary between two seats stands a hair past the middle of the
  -- seat under the pointer, so a carry crosses the same distance left and right. Measured from the gap,
  -- the left boundary sat on the near seat's trailing edge -- a third of a cell was enough to swap with
  -- the seat on the left -- while the right one sat past the far seat's edge, so the whole row had to be
  -- cleared to move it there.
  local p = math.floor((cx - (row.x0 or 0) - off + stepX / 2) / stepX)
  if p < 0 then p = 0 elseif p > cnt then p = cnt end
  local slot
  if dir == "rtl" then slot = line * cols + (cnt - p) + 1 else slot = line * cols + p + 1 end
  if slot > n + 1 then slot = n + 1 end
  return slot
end

-- The seat's mark, on its own thin frame lifted above the cells: a texture on the window would draw
-- under them and vanish on a cell's own edge.
local function dropMark(row)
  local m = row.dropMark
  if m then return m end
  m = CreateFrame("Frame", nil, row.frame)
  ns.SnapSize(m, 2, 30)
  m:SetFrameLevel((row.frame:GetFrameLevel() or 1) + 20)
  local line = Theme:Rect(m, "accent", "OVERLAY")
  line:SetAllPoints(m)
  m:Hide()
  row.dropMark = m
  return m
end

local function dragUpdate(row)
  local id = row.dragId
  if not id then return end
  local cx, cy = cursorAt(row)
  if cx then
    -- The floor the carried chip travels is the row's own grid: a compact line has chips of their own
    -- width and height and a per-line count read from the window, so its walls are cut from those and
    -- not from the square cell the icons view walks.
    local cols = row.perLine or row.cols or 1
    local stepX = row.stepX or ((row.size or 30) + (row.gap or CHIP_GAP))
    local stepY = row.stepY or stepX
    local gapX = row.gapX or row.gap or CHIP_GAP
    local halfW = (row.cmp and CMP_W or (row.size or 30)) / 2
    local halfH = (row.cmp and CMP_H or (row.size or 30)) / 2
    local fx = cx - (row.grabOff or 0)
    local fy = cy - (row.grabY or 0)
    -- Half a cell of overhang past the outer seats: the middle must cross the outer line, or the
    -- first and last seats stay unreachable no matter how far the eye pushes.
    local n = seats(row)
    local lastLine = math.floor((n - 1) / cols)
    local gw = row.gridW or (cols * stepX - gapX)
    local lo, hi
    if (row.dir or "ltr") == "ltr" then
      -- The right-hand wall is the last column the row actually fills: a row that does not fill its last
      -- line stops at its own last seat, so the carried cell travels right across the whole line instead
      -- of running off into the empty columns past the end of the row.
      local lastCol = math.min(cols - 1, n - 1)
      lo, hi = (row.x0 or 0) - halfW, (row.x0 or 0) + lastCol * stepX + halfW
    else
      -- A mirrored or centred row is read the other way: its cells span the width, so the wall is the
      -- row's own width, not a left column count.
      lo, hi = (row.x0 or 0) - halfW, (row.x0 or 0) + gw + halfW
    end
    local vo, vh = (row.top or 0) - halfH, (row.top or 0) + lastLine * stepY + halfH
    if fx < lo then fx = lo elseif fx > hi then fx = hi end
    if fy < vo then fy = vo elseif fy > vh then fy = vh end
    for i = 1, #row.chips do
      local c = row.chips[i]
      if c and c.wpeID == id then
        c:ClearAllPoints()
        ns.SnapPoint(c, "TOPLEFT", row.frame, "TOPLEFT", fx, -fy)
        break
      end
    end
  end
  local slot = dropSlot(row)
  local idx = row.dragIdx
  -- Its own seat takes no marker: a drop there moves nothing, and both edges of that seat are the same
  -- non-move, so the mark would read as two targets where it would land anyway.
  if idx and (slot == idx or slot == idx + 1) then slot = nil end
  row.dropTo = slot
  local m = dropMark(row)
  if slot then
    local cw = row.cmp and CMP_W or (row.size or 30)
    local ch = row.cmp and CMP_H or (row.size or 30)
    local gapX = row.gapX or row.gap or CHIP_GAP
    local n = seats(row)
    local bx, by
    if (row.dir or "ltr") == "rtl" then
      -- Mirrored: the boundary before a seat stands to the RIGHT of the cell that precedes it, and the
      -- boundary ahead of the first seat stands at the far right edge.
      local k = math.max(0, math.min(slot - 2, n - 1))
      bx, by = seatAt(row, k)
      if slot <= 1 then bx = bx + cw + gapX / 2 else bx = bx - gapX / 2 end
    else
      local k = math.min(slot - 1, n - 1)
      bx, by = seatAt(row, k)
      if slot > n then bx = bx + cw + gapX / 2 else bx = bx - gapX / 2 end
    end
    m:ClearAllPoints()
    -- The mark is drawn to the chip it points between, not to the square cell: a 22px mark over a 20px
    -- chip spilled onto the line above it.
    local mh = ch - 4
    ns.SnapSize(m, 2, mh)
    ns.SnapPoint(m, "TOPLEFT", row.frame, "TOPLEFT", bx - 1, -(by + (ch - mh) / 2))
    m:Show()
  else
    m:Hide()
  end
end

local function beginDrag(row, s)
  local id = s.wpeID
  if not id or row.dragId then return end
  local idx
  for i = 1, #(row.rows or {}) do if row.rows[i].id == id then idx = i; break end end
  if not idx then return end
  row.dragId, row.dragIdx = id, idx
  local cx, cy = cursorAt(row)
  row.grabOff = (cx or 0) - ((row.lefts or {})[idx] or 0)
  row.grabY = (cy or 0) - ((row.tops or {})[idx] or 0)
  -- Lifted so the held cell reads as picked up and is not drawn under the cells it passes.
  s.wpeLevel = s:GetFrameLevel()
  s:SetFrameLevel((row.frame:GetFrameLevel() or 1) + 10)
  s.icon:SetAlpha(0.5)
  hotEdge(s)   -- in the hand: the whole outline takes the accent, not just the edge
  row.frame:SetScript("OnUpdate", function() dragUpdate(row) end)
end

local function endDrag(row, s)
  row.frame:SetScript("OnUpdate", nil)
  if row.dropMark then row.dropMark:Hide() end
  local id, slot = row.dragId, row.dropTo
  row.dragId, row.dragIdx, row.dropTo, row.grabOff, row.grabY = nil, nil, nil, nil, nil
  if s then
    if s.wpeLevel then s:SetFrameLevel(s.wpeLevel); s.wpeLevel = nil end
    s.icon:SetAlpha(s.wpeGhost and ghostAlpha(s) or 1)
    restEdge(s)
    s.pressed = nil
  end
  row.dragJust = true
  -- Back on its own seat is not a move: the carry floats the cell under the hand and only a move
  -- rebuilds the row, so the float is put home here -- otherwise it is stranded where the hand let it
  -- go, its own seat left bare.
  if not id or not slot then Cur:Home(id); return end
  local target = (slot <= #(row.rows or {})) and row.rows[slot].id or nil
  Cur:MoveOrder(id, target)
end

-- One cell: the icon itself, edged -- a 1px outline over it, no plate under it. The number is the
-- window's own stack badge: its place and face come from the badge settings, so it sits where every
-- other count sits. A Ctrl-click transfers it where the client allows one, a shift-click stops tracking
-- the currency (the client's own pin, so the character panel agrees), and the panel behind the row is the
-- picker's own (Features/CurrencyPicker.lua) -- the tooltip is the game's own currency tooltip where it
-- exists. The cell follows the window's icon size, live: the row is a summary of the grid, not the grid.
-- The icon cell is its picture and nothing else: no plate, no keyline, only its own edge and the ring of
-- quality. A bag slot spends five points of its size on that furniture; this cell pays three, so its art
-- stands a touch prouder than the art inside an item -- which is what a coin or an emblem wants, being the
-- most detailed mark in the window. Both passes below take their size through here, so the cells and the
-- band they stand in cannot disagree.
local function cellSize(size)
  local s = tonumber(size) or 30
  -- Three points, at every size: what this cell spends on its own edge and ring, and the whole of its
  -- furniture. With one cut there is no ladder to keep, and no size can draw a smaller cell than the size
  -- below it. The floor keeps a tiny grid from cutting the art away entirely.
  return math.max(16, s - 3)
end

-- The cell's own drawn border, in the cell's own language: a 1px outer edge (the window's stroke,
-- the accent under the pointer or in the hand), the currency's quality as a ring on the very edge,
-- and a black keyline one pixel inside the ring, so the colour reads against any icon. A backdrop
-- edge would sit under the full-bleed icon and vanish into it, and the slot furniture would drag a
-- whole cell apparatus (levels, rings, badge strings) onto a cell. The ring and the keyline live and
-- die together -- a ring with no keyline smears into a warm icon.
chipEdge = function(c)
  if c.edge then return c.edge end
  -- A bare texture paints nothing: SetVertexColor only tints, so each line gets a white face first,
  -- the way the checkbox lights its own edges. Without it the border is four invisible nothings.
  local e = {}
  e[1] = c:CreateTexture(nil, "OVERLAY"); e[1]:SetPoint("TOPLEFT");     e[1]:SetPoint("TOPRIGHT");    e[1]:SetColorTexture(1, 1, 1, 1); ns.PixelLine(e[1], 1)
  e[2] = c:CreateTexture(nil, "OVERLAY"); e[2]:SetPoint("BOTTOMLEFT");  e[2]:SetPoint("BOTTOMRIGHT"); e[2]:SetColorTexture(1, 1, 1, 1); ns.PixelLine(e[2], 1)
  e[3] = c:CreateTexture(nil, "OVERLAY"); e[3]:SetPoint("TOPLEFT");     e[3]:SetPoint("BOTTOMLEFT");  e[3]:SetColorTexture(1, 1, 1, 1); ns.PixelLine(e[3], 1, "w")
  e[4] = c:CreateTexture(nil, "OVERLAY"); e[4]:SetPoint("TOPRIGHT");    e[4]:SetPoint("BOTTOMRIGHT"); e[4]:SetColorTexture(1, 1, 1, 1); ns.PixelLine(e[4], 1, "w")
  c.edge = e
  return e
end

paintEdge = function(c, r, g, b)
  for _, t in ipairs(chipEdge(c)) do t:Show(); t:SetVertexColor(r, g, b) end
end

-- The ring on the very edge, over the outer line the way a cell's ring sits over its edge. Inset
-- zero anchors never move; only the thickness follows the ring-width slider.
chipRing = function(c)
  if c.ring then return c.ring end
  local r = {}
  r[1] = c:CreateTexture(nil, "OVERLAY", nil, 1); r[1]:SetPoint("TOPLEFT");     r[1]:SetPoint("TOPRIGHT");     r[1]:SetColorTexture(1, 1, 1, 1); r[1]:Hide()
  r[2] = c:CreateTexture(nil, "OVERLAY", nil, 1); r[2]:SetPoint("BOTTOMLEFT");  r[2]:SetPoint("BOTTOMRIGHT");  r[2]:SetColorTexture(1, 1, 1, 1); r[2]:Hide()
  r[3] = c:CreateTexture(nil, "OVERLAY", nil, 1); r[3]:SetPoint("TOPLEFT");     r[3]:SetPoint("BOTTOMLEFT");   r[3]:SetColorTexture(1, 1, 1, 1); r[3]:Hide()
  r[4] = c:CreateTexture(nil, "OVERLAY", nil, 1); r[4]:SetPoint("TOPRIGHT");    r[4]:SetPoint("BOTTOMRIGHT");  r[4]:SetColorTexture(1, 1, 1, 1); r[4]:Hide()
  c.ring = r
  return r
end

-- The dark line the ring is read against, one pixel just inside it and one sublevel under it. Black
-- face baked at birth like the cell's own keyline; the painter only shows and hides.
chipKey = function(c)
  if c.key then return c.key end
  local k = {}
  for i = 1, 4 do
    k[i] = c:CreateTexture(nil, "OVERLAY")
    k[i]:SetColorTexture(0, 0, 0, 0.85)
    k[i]:Hide()
  end
  c.key = k
  return k
end

-- The ring's thickness and the keyline's offset from the snapped ring width, so a scale change or a
-- slider move cannot wedge them apart. Guarded on the snapped pixels: a repaint walks every cell.
ringJob = function(x)
  local ring, key = x.ring, x.key
  if not (ring and key) then return end
  local w = ns.PX(x, x.wpeRingW or 2)
  local kp = ns.PX(x, 1)
  if x.ringPx == w and x.keyPx == kp then return end
  x.ringPx, x.keyPx = w, kp
  ring[1]:SetHeight(w); ring[2]:SetHeight(w)
  ring[3]:SetWidth(w);  ring[4]:SetWidth(w)
  key[1]:ClearAllPoints(); key[1]:SetPoint("TOPLEFT", w, -w);     key[1]:SetPoint("TOPRIGHT", -w, -w);    key[1]:SetHeight(kp)
  key[2]:ClearAllPoints(); key[2]:SetPoint("BOTTOMLEFT", w, w);   key[2]:SetPoint("BOTTOMRIGHT", -w, w);  key[2]:SetHeight(kp)
  key[3]:ClearAllPoints(); key[3]:SetPoint("TOPLEFT", w, -w);     key[3]:SetPoint("BOTTOMLEFT", w, w);    key[3]:SetWidth(kp)
  key[4]:ClearAllPoints(); key[4]:SetPoint("TOPRIGHT", -w, -w);   key[4]:SetPoint("BOTTOMRIGHT", -w, w);  key[4]:SetWidth(kp)
end

-- One call is the whole state of the ring: a colour turns the four lines up with their keyline, nil
-- puts them away. The guard is about the colour, not the meaning -- a repaint walks every cell, and
-- the geometry follows through the job every time, slider or no slider.
paintRing = function(c, r, g, b)
  local ring, key = chipRing(c), chipKey(c)
  if not r then
    if c.ringOn == false then return end
    c.ringOn = false
    for i = 1, 4 do ring[i]:Hide(); key[i]:Hide() end
    return
  end
  for i = 1, 4 do ring[i]:Show(); key[i]:Show() end
  if c.ringOn and c.ringR == r and c.ringG == g and c.ringB == b then ringJob(c); return end
  c.ringOn, c.ringR, c.ringG, c.ringB = true, r, g, b
  for i = 1, 4 do ring[i]:SetColorTexture(r, g, b, 1) end
  ringJob(c)
end

-- The rest ink of the whole outline: the accent under the pointer or in the hand, the row's own coin ink
-- under it. One colour for the row -- edge and ring together -- because quality on a currency says little
-- and would put the grid's own language on a row that is not the grid; and the coin ink is the one tone in
-- the kit that is far from every chromatic quality colour and from every accent (see Core/Theme.lua). The
-- ring keeps the slots' width slider and the black keyline, so it still reads on a pale coin icon.
restEdge = function(s)
  local r, g, b
  if s.wpeCmp then
    -- The narrow chip's hairline is drawn in the seam ink: it is there to say where one count ends and
    -- the next begins, not to look lit. The coin ink it used to take was bright enough to read as a
    -- frame round every number and pulled the eye off the bags above.
    r, g, b = Theme:C("emptyLine")
  elseif s:IsMouseOver() then r, g, b = Theme:C("accent")
  else r, g, b = Theme:C("coin") end
  paintEdge(s, r, g, b)
  -- A compact chip carries the hairline alone: the ring and its keyline were measured for a full-bleed
  -- icon plate, and on a chip one ring's worth of frame a side ate a third of its height and read as a
  -- box drawn round the number. The hairline itself stays -- with no edge at all the chips read as loose
  -- numbers floating on the panel.
  if s.wpeCmp then paintRing(s, nil) else paintRing(s, r, g, b) end
end

-- The same outline under the hand or in it: both lines take the accent, since the ring is an accent, not
-- a quality that stays put. A hover runs no layout, so the pointer's own handler has to paint the ring too
-- -- painting only the edge would leave the coin ink standing next to an accent edge.
hotEdge = function(s)
  local r, g, b = Theme:C("accent")
  paintEdge(s, r, g, b)
  if s.wpeCmp then paintRing(s, nil) else paintRing(s, r, g, b) end
end

-- The door's one switch. Every hover on the band lands here: a cell, the door itself, or the bare seam
-- between them are one target to the eye, so the plus stands while the pointer is anywhere on the strip.
-- The band's own plate (Windows/Bags.lua) is the rectangle of record -- a few pixels of gap between two
-- cells are still the row, and asking a topmost frame per cell would make the door blink in every gap.
function Cur:LightDoor(on)
  if self.plus then self.plus:SetAlpha(on and 1 or 0) end
  local band = self.hover
  if not band then return end
  if on then
    -- A layout can slide the band out from under a still hand without sending the leave, and a cell that
    -- is hidden or reseated under the pointer sends none either. While the door is lit, ask the band's
    -- own rectangle once a frame: the first answer of no puts it out and stops the watch. It runs only
    -- while lit, so a row at rest costs nothing.
    if not band.wpeWatch then
      band.wpeWatch = true
      band:SetScript("OnUpdate", function(s)
        if not s:IsMouseOver() then
          s.wpeWatch = nil
          s:SetScript("OnUpdate", nil)
          Cur:LightDoor(false)
        end
      end)
    end
  elseif band.wpeWatch then
    band.wpeWatch = nil
    band:SetScript("OnUpdate", nil)
  end
end

-- Whether a frame that just lost the pointer was the band's last bit. A cell's leave is often not the
-- row's: the next thing under the hand can be the gap to the next coin, and the plate under the whole
-- band still answers its own rectangle there. Only a leave that stands outside it puts the door out.
local function unlight(row)
  local band = row.hover
  if not (band and band:IsMouseOver()) then row:LightDoor(false) end
end

-- The tip over one coin: the client's own currency lines where it has them, then the row's own lines in
-- one order for every currency -- reorder, transfer, untrack. The transfer line keeps that middle seat
-- whether the client serves the press or refuses it: a line that jumped to the top on a refusal would
-- read as a second, different line, and the eye that learned where it sits would lose it exactly when it
-- matters. What changes with the state is the ink, not the seat (Cur.AddTransferLine: hint grey, or the
-- kit's red when the client says no).
-- Kept in one place because a shift-untrack rebuilds the row under the pointer: the same physical cell can
-- come back carrying another currency, and the tip has to be re-owned for it without a new enter.
local function coinTip(c)
  if not (c and c.wpeID) then return end
  GameTooltip:SetOwner(c, "ANCHOR_TOP")
  if GameTooltip.SetCurrencyByID then
    GameTooltip:SetCurrencyByID(c.wpeID)
  else
    GameTooltip:SetText(c.wpeName or "")
  end
  GameTooltip:AddLine(ns.TipInk(ns.L["Drag to reorder"], 0.9, 0.9, 0.9), 0.9, 0.9, 0.9, true)
  Cur.AddTransferTip(c.wpeID)
  GameTooltip:AddLine(ns.TipInk(ns.L["Shift + LMB to stop tracking"], 0.9, 0.9, 0.9), 0.9, 0.9, 0.9, true)
  -- Which coin this seat's tip was last built for: a rebuild that hands the seat another coin is the
  -- only time the hover's transfer want has to move with it.
  c.wpeTipID = c.wpeID
  GameTooltip:Show()
end

-- A shift-untrack rebuilds the row under a still hand: the seat under the pointer is repainted with the
-- next coin -- or hidden, at the tail -- and no enter fires, so the old coin's tip would hang over the new
-- one. After the rebuild, re-own the tip for the coin the seat carries now, or put it away when the seat
-- is gone. A tip owned by any other frame is none of the row's business. The hover's transfer want is
-- re-bound too: a Ctrl press without moving must serve the coin under the hand, not the one just removed.
function Cur:RefreshTip()
  local tip = GameTooltip
  if not (tip and tip.GetOwner and tip.IsShown and tip:IsShown()) then return end
  local owner = tip:GetOwner()
  local c
  for i = 1, #(self.chips or {}) do
    if self.chips[i] == owner then c = owner; break end
  end
  if not c then return end
  if not (c:IsShown() and c:IsMouseOver() and c.wpeID) then tip:Hide(); return end
  if c.wpeTipID ~= c.wpeID then
    Cur:DisarmTransfer(c, true)
    if Cur.TransferState(c.wpeID) then Cur:WantTransfer(c, c.wpeID) end
  end
  coinTip(c)
end

-- One cell: the icon itself, edged in the cell's language -- outer line, one ring, keyline.
local function chip(row, i)
  row.chips = row.chips or {}
  local c = row.chips[i]
  if c then return c end
  -- An insecure action button, not a plain one: a Ctrl-click asks the client to run its own transfer
  -- chain (see Cur:ArmTransfer). A client that answers no such template still gets a plain cell, whose
  -- Ctrl-click only opens the currency tab.
  local made
  made, c = pcall(CreateFrame, "Button", nil, row.frame, "InsecureActionButtonTemplate")
  if not made or not c then
    c = CreateFrame("Button", nil, row.frame)
  else
    c:RegisterForClicks("AnyUp", "AnyDown")
    c:SetAttribute("type", "click")
    c:SetAttribute("downbutton", "startup")
    c:SetAttribute("typerelease", "click")
  end
  -- Above the window's grid plate, the way the old bar stood a level over the foot: the cells hang on
  -- the window frame, so the level has to be asked for rather than inherited from a row frame.
  c:SetFrameLevel((row.frame:GetFrameLevel() or 1) + 2)
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.icon:SetAllPoints(c)
  c.text = c:CreateFontString(nil, "OVERLAY")
  c.Count = c.text   -- the stack badge's own handle: ApplyBadge dresses it like every other count
  c.text:SetJustifyH("RIGHT")
  c.text:SetWordWrap(false)
  -- The compact line's number: the badge dress owns c.text and pins it to the cell's own corner, so a
  -- narrow chip keeps a second string instead of fighting that dress for the same points.
  c.cmpText = c:CreateFontString(nil, "OVERLAY")
  c.cmpText:SetJustifyH("RIGHT")
  c.cmpText:SetWordWrap(false)
  c.cmpText:Hide()
  c:RegisterForDrag("LeftButton")
  -- The ring geometry heals on a scale change without a layout, through the pixel pass.
  ns.PixelJob(c, ringJob, "ring")
  c:SetScript("OnDragStart", function(s) beginDrag(row, s) end)
  c:SetScript("OnDragStop", function(s) endDrag(row, s) end)
  -- A press released on its own cell says one thing: a shift takes the currency off the track. A press that
  -- became a carry says nothing -- the drop already landed it. The cell is not a door of its own: the row's
  -- add door past the last coin (and the header's currency switch) opens the panel, so a plain click has
  -- nothing to answer.
  c:SetScript("OnMouseDown", function(s, button)
    if button == "LeftButton" then s.pressed = true end
  end)
  c:SetScript("OnMouseUp", function(s, button)
    if row.dragJust then row.dragJust = nil; s.pressed = nil; return end
    if button ~= "LeftButton" or not s.pressed then s.pressed = nil; return end
    s.pressed = nil
    if not s.wpeID then return end
    -- Combat owns no Ctrl-click on a currency: the press is left unanswered, so nothing here may arm
    -- the client's chain or walk to its protected tab.
    if IsControlKeyDown and IsControlKeyDown() then
      if InCombatLockdown and InCombatLockdown() then return end
      -- Only a currency the client can transfer right now is caught: one it would refuse is left to the
      -- rest of the press (the Shift switch below), because walking to the currency tab for it only leaves
      -- the panel the staging parked at the top-left of the screen, hidden, with nothing to show for it.
      if Cur.TransferState(s.wpeID) then
        -- An armed cell has already had the client run its chain on the press; all that is left is to
        -- stand the menu beside the character panel. An unarmed one (a client without those frames)
        -- walks to the currency tab, where the same transfer waits.
        if s.wpeArmed then Cur:PlaceTransfer() else Cur:OpenTransfer(s.wpeID) end
        return
      end
    end
    if IsShiftKeyDown() then Cur:SetWatched(s.wpeID, false) end
  end)
  c:SetScript("OnEnter", function(s)
    hotEdge(s)
    -- The row is one target: a pointer anywhere on the band lights the add door at its tail.
    row:LightDoor(true)
    -- A ghost lifts toward the eye under the pointer, the way a pocket ghost does.
    -- The lift toward the eye is a ghost's own: a chip that never faded must not dim under the pointer.
    if s.wpeGhost and not s.wpeCmp and row.dragId ~= s.wpeID then s.icon:SetAlpha(0.85) end
    if not s.wpeID then return end
    -- Ctrl asks for the client's own transfer, and the arm has to be in place before the press: the cell
    -- wants it on every hover, and the key going down (see Cur:WantTransfer) is where the arm is made, so
    -- a player who presses Ctrl after hovering is served the same one-press menu.
    if Cur.TransferState(s.wpeID) then Cur:WantTransfer(s, s.wpeID) end
    coinTip(s)
  end)
  c:SetScript("OnLeave", function(s)
    restEdge(s)
    Cur:DisarmTransfer(s, true)
    if not row.dragId then s.icon:SetAlpha(s.wpeGhost and ghostAlpha(s) or 1) end
    -- Moving off a coin does not by itself mean the row is left: the next coin, the door or the bare
    -- seam between two cells is still the same band, and the plate knows its own rectangle. Only a leave
    -- that carries the pointer out of it puts the door out.
    unlight(row)
    GameTooltip:Hide()
  end)
  c:HookScript("OnHide", function(s) Cur:DisarmTransfer(s, true) end)
  row.chips[i] = c
  return c
end

-- The add door: one empty cell past the last tracked currency, the same size as a cell, carrying a plus.
-- It is the row's own way into the currency panel -- the header's currency switch (Windows/Bags.lua) stays
-- the other, and the only one while nothing is tracked. The door rests at alpha 0: a plus lit all the time
-- read as one more currency, and the row is meant to be a run of the player's own coins. A pointer anywhere
-- on the band -- a cell, the door, or the seam and gaps around them -- lights it; only leaving the band's
-- rectangle puts it out again (see Cur:LightDoor and Cur.hover). It is built on the window frame and
-- seated by Place, the way a cell is.
local function door(row)
  local d = row.plus
  if d then return d end
  d = ns.CreateGlyphButton(row.frame, "+", row.size or 30)
  d:SetFrameLevel((row.frame:GetFrameLevel() or 1) + 2)
  d:SetAlpha(0)
  d:SetScript("OnClick", function()
    local bags = ns.Bags
    -- The foot of the bags window: the panel stands at its lower-left corner, the way the row that holds
    -- this door sits at the window's foot. The header's switch keeps the head (see Pick:Toggle).
    if ns.CurPicker then ns.CurPicker:Toggle((bags and bags.frame) or row.frame, "bottom") end
  end)
  -- The door reveals itself the moment the pointer finds it, even from outside the row: it stands a full
  -- cell past the last coin, and a player who knows it is there must not have to cross a cell to see it.
  d:HookScript("OnEnter", function() row:LightDoor(true) end)
  d:HookScript("OnLeave", function() unlight(row) end)
  ns.AddTip(d, "Open currency list", "top")
  row.plus = d
  return d
end

-- Paints one cell for its tracked currency: icon, the row's one ring, count. Kept apart from seating so
-- a count change repaints in place without moving anything.
local function paintCell(row, c, r, sz)
  if c.wpeID ~= r.id then Cur:DisarmTransfer(c, true) end
  c.wpeID, c.wpeName = r.id, r.name
  -- Which shape this cell answers to, read by the outline painters and by the ghost fade below. Set
  -- before either of them runs, so a style change lands on the first repaint of a standing row.
  c.wpeCmp = row.cmp and true or false
  c.icon:SetTexture(r.icon)
  zoomIcon(c.icon)
  -- A ghost when there is nothing of it, the way the pocket draws a pin that is not with you: no
  -- desaturation, half alpha, and the nought written in the gone ink. The flag rides the cell, so
  -- hover and the drop know the resting alpha without a second lookup. The held cell keeps the
  -- drag's own alpha while it is in the air.
  c.wpeGhost = (r.q or 0) <= 0
  if row.dragId ~= r.id then c.icon:SetAlpha(c.wpeGhost and ghostAlpha(c) or 1) end
  -- The cell's outline, by its own hand: the accent under the pointer or in the hand, the row's coin ink at
  -- rest. The ring follows the same width slider as the slots, so the row and the grid speak one line.
  local hot = ((c:IsMouseOver() and true or false) or row.dragId == r.id) and true or false
  -- Read by the outline painters above: a compact chip takes no ring, in the hand or out of it.
  c.wpeRingW = (ns.Bags and ns.Bags.borderWidth) or 2
  if hot then hotEdge(c) else restEdge(c) end

  -- The compact chip draws its own way: the number on the left, a small icon at the right. The icon is
  -- re-anchored here rather than at birth, so a style change reaches a row that already stands.
  if row.cmp then
    c.text:Hide()
    c.cmpText:Show()
    c.icon:ClearAllPoints()
    -- Fourteen points, not sixteen: the small art is what tells one currency from another, and the count
    -- is what the eye should land on first. The two points the icon gives up are the number's.
    c.icon:SetSize(CMP_H - 6, CMP_H - 6)
    c.icon:SetPoint("RIGHT", c, "RIGHT", -2, 0)
    c.cmpText:ClearAllPoints()
    c.cmpText:SetPoint("LEFT", c, "LEFT", 3, 0)
    c.cmpText:SetPoint("RIGHT", c.icon, "LEFT", -2, 0)
    -- The face goes on before the text: a FontString made this line has none yet, and SetText on it
    -- throws "Font not set" on every cell of the first layout. Its size is the badge's own for this very
    -- cell, so the narrow line writes its counts exactly as the cells above it do -- only beside the icon
    -- instead of over it. A fixed twelve was a point larger than a badge, and that was enough to make the
    -- row shout louder than the bags.
    local txt = 11
    if ns.BadgeSize then
      local bs = ns.BadgeSize("count", row.size or 30)
      txt = math.max(9, math.min(11, math.floor((tonumber(bs) or 11) + 0.5)))
    end
    ns.SetOutlined(c.cmpText, txt)
    c.cmpText:SetText(Cur.CountText(r.q, 4))
    -- The number is measured once its face is on and written one size down rather than cut: the chip
    -- is wide for the counted text, but a locale's separator or a five-glyph fold can still push past
    -- it, and a truncated "4..." says less than a smaller "4,500".
    local fitW = CMP_W - 3 - 2 - (CMP_H - 6) - 2
    if c.cmpText.GetStringWidth and (c.cmpText:GetStringWidth() or 0) > fitW then
      ns.SetOutlined(c.cmpText, math.max(8, txt - 2))
    end
    c.cmpText:SetAlpha(1)
    local cr, cg, cb = Theme:C((r.q or 0) > 0 and "text" or "gone")
    c.cmpText:SetTextColor(cr, cg, cb)
    c.wpeCell = sz
    return
  end
  -- Back to the shipped cell: the badge string owns the corner again and the icon fills the frame.
  c.cmpText:Hide()
  c.text:Show()
  c.icon:ClearAllPoints()
  c.icon:SetAllPoints(c)
  -- No direct SetFont on this string, ever: the badge dress remembers faces by key, and a face set
  -- past it desyncs the cache -- every repaint after the first would keep the fallback size instead
  -- of the badge's. The fallback below goes through the same cache, so it stays consistent too.
  if ns.SetOutlined then
    ns.SetOutlined(c.text, sz)
  elseif c.text.SetFont then
    c.text:SetFont(ns.Fonts:Current(), sz, ns.OutlineFlags())
  end
  -- The nought is written, in the gone ink like a ghost's: an empty cell reads as empty, not as one
  -- owned and not as a breakage.
  c.text:SetText(Cur.CountText(r.q, 4))
  c.wpeCell = sz
  -- Dressed by the badge's own hand, with the size forced after it: whatever path the number took,
  -- it lands at the badge's own size -- a half-dressed badge can never leave it big.
  if ns.ApplyBadge then ns.ApplyBadge(c, "count") end
  if ns.BadgeSize and ns.SetOutlined then ns.SetOutlined(c.text, ns.BadgeSize("count", sz)) end
  c.text:SetAlpha(1)   -- the row's numbers always read: the badge toggle rules the slots, not this row
  -- The number has no ceiling warning of its own: at every value it reads in the ordinary ink, and at
  -- zero in the gone ink the way a ghost's nought does.
  local zr, zg, zb = Theme:C((r.q or 0) > 0 and "text" or "gone")
  c.text:SetTextColor(zr, zg, zb)
end

-- How tall the row stands for a given cell size and grid width, in pixels: every tracked currency and the
-- add door at their tail, wrapped onto the grid's columns. 0 when the row is switched off, and 0 when
-- nothing is tracked -- an empty row is no row at all, and the header's currency switch is what brings one
-- back. Reads the client's tracking list and remembers it, so the Place that follows a Measure needs no
-- second read.
function Cur:Measure(size, gap, gridW, cols)
  local B = ns.Bags
  if not self.frame then return 0 end
  -- The client's watched list is read only when a currency event has moved it. Every open used to read it
  -- again -- the row's OnShow asks for a pass -- and that read landed a beat after the window was up, after
  -- the paint the player is waiting on had already finished.
  self.cols = math.max(1, math.floor(tonumber(cols) or 1))
  self.gridW = gridW
  self.dir = Cur.Dir()
  self.cmp = Cur.Style() == "compact"
  -- The style decides the size: an icon cell is a picture, a compact chip has its own fixed measure.
  if not self.cmp then size = cellSize(size) end
  self.size, self.gap = size, gap
  -- A hidden band has no height to give and no counts to keep: with the strip switched off the read is
  -- pure cost, and it was paid on every layout anyway.
  if B and B.curStrip == false then
    self.sig = nil
    return 0
  end
  -- A layout sizes the band from the rows it already holds: the watched list moves only through the
  -- hooked setters, the named ticks and the world entry, and each of those marks the cache dirty. The read
  -- is paid once, not on every layout (a cold open ran two).
  local rows
  if dirty or not self.rows or self.ci ~= C_CurrencyInfo then
    rows = readList("layout", self.rows or {})
    self.ci = C_CurrencyInfo
    self.readAt = GetTime and GetTime() or nil
    scannedLate = true
    dirty = false
  else
    rows = self.rows
  end
  self.rows = rows
  -- These rows are current as of now: the pass the open request runs a beat later can repaint from them
  -- instead of asking the client for the whole list a second time.
  dirty = false
  if B and B.curStrip == false then
    self.sig = nil
    return 0
  end
  Cur.Sort(rows)
  self.sig = #rows
  if #rows == 0 then
    self.nRows = 0
    -- An empty row has no seats to place, so the layout has already settled it: leaving `placed` false made
    -- the OnShow request call B:Layout() again a beat after every open on a character that tracks no
    -- currency, repainting the whole grid for nothing.
    self.placed = true
    return 0
  end
  if self.cmp then
    -- The narrow line wraps by width, not by the grid's columns: one chip is its own measure, so the
    -- band knows how many of them the window holds before it has to grow a second line.
    self.stepX, self.stepY = CMP_W + CMP_GAP, CMP_H + CMP_GAP
    self.gapX, self.gapY = CMP_GAP, CMP_GAP
    self.perLine = math.max(1, math.floor((gridW + CMP_GAP) / (CMP_W + CMP_GAP)))
    -- The middle has nothing to anchor a run of numbers to: the width of a count moves with every
    -- coin spent, and a centred line would shift under the eye. It reads as the gold-side line.
    self.dir = self.dir == "center" and "rtl" or self.dir
    self.nRows = math.ceil((#rows + 1) / self.perLine)
    return self.nRows * self.stepY - CMP_GAP
  end
  self.stepX, self.stepY, self.perLine, self.gapX, self.gapY = nil, nil, nil, nil, nil
  local step = size + gap
  -- The door takes the seat after the last coin; when that seat is the first of a new line the row grows
  -- by it, so the empty cell never hangs off the band.
  self.nRows = math.ceil((#rows + 1) / self.cols)
  return self.nRows * step - gap
end

-- Seats every tracked currency inside the window frame, wrapped onto the columns the Measure above was
-- taken for and laid out the way the player chose: `x` is the left edge, `top` the top edge below the
-- frame's top. A light pass seats positions only -- what each cell shows is left for the trailing full
-- pass, as the grid does.
function Cur:Place(frame, x, top, size, gap, light)
  self.frame = frame
  self.x0, self.top = x, top
  -- Same reduction as the Measure above: the seats and the cells are drawn from one size.
  if Cur.Style() ~= "compact" then size = cellSize(size) end
  self.size, self.gap = size, gap
  self.lefts, self.tops = {}, {}
  local rows = self.rows or {}
  -- Built before the first seat is asked for: the door is one of the row's seats, and the centred and
  -- mirrored walks measure their blocks with it in the count.
  local plus = door(self)
  for i = 1, #rows do
    local c = chip(self, i)
    if not light then paintCell(self, c, rows[i], self.cmp and CMP_H or size) end
    local px, py = seatAt(self, i - 1)
    -- The held cell is placed by the drag pass while it is in the air; the next layout puts it back.
    if self.dragId ~= rows[i].id then
      c:ClearAllPoints()
      ns.SnapPoint(c, "TOPLEFT", frame, "TOPLEFT", px, -py)
    end
    if self.cmp then ns.SnapSize(c, CMP_W, CMP_H) else ns.SnapSize(c, size, size) end
    c:Show()
    self.lefts[i], self.tops[i] = ns.SnapValue(frame, px), ns.SnapValue(frame, py)
  end
  -- The door holds the seat past the last coin, or goes away with a row that carries none: a lone plus
  -- would be a row of its own, and the header's switch already stands for an empty track list.
  if #rows > 0 then
    local px, py = seatAt(self, #rows)
    plus:ClearAllPoints()
    ns.SnapPoint(plus, "TOPLEFT", frame, "TOPLEFT", px, -py)
    if self.cmp then ns.SnapSize(plus, CMP_W, CMP_H) else ns.SnapSize(plus, size, size) end
    plus:Show()
    -- A row laid out under the pointer keeps the door lit only if the pointer really stands on the band:
    -- a window that closed while the hand was over the door never sees its leave, so the next layout
    -- asks instead of trusting the last enter. The plate knows the whole rectangle; the cells are its
    -- fallback for a layout that ran before the window made one.
    local hot = (self.hover and self.hover:IsMouseOver()) and true or false
    if not hot then
      hot = plus:IsMouseOver()
      for i = 1, #rows do
        if hot then break end
        local c = self.chips[i]
        hot = (c and c:IsMouseOver()) and true or false
      end
    end
    self:LightDoor(hot)
  else
    plus:Hide()
  end
  for i = #rows + 1, #(self.chips or {}) do self.chips[i]:Hide() end
  self.hidden = nil
  self.placed = true
end

-- Everything a chip shows, in one string: the size and style it was drawn for, and the id and count of
-- every seated currency. The style generation covers a theme, a font or a size change that moved the colours
-- without moving a count.
function Cur:paintKey()
  local B = ns.Bags
  local rows = self.rows or {}
  local k = { tostring(self.size), self.cmp and "c" or "i", tostring(self.dir),
              tostring(B and B.styleGen or 0), tostring(#rows), tostring(self.dragId) }
  for i = 1, #rows do
    local r = rows[i]
    local c = self.chips and self.chips[i]
    -- A cell under the pointer is drawn in the accent ink: the hover is part of the picture, so a pointer
    -- that left has a paint owed to it even when no count moved.
    local hot = (c and c.IsMouseOver and c:IsMouseOver()) and "h" or "-"
    k[#k + 1] = tostring(r.id) .. ":" .. tostring(r.q) .. hot
  end
  return table.concat(k, "|")
end

-- Repaints the seated cells for their counts alone, without moving anything. Called when the set of
-- tracked currencies did not change, so the window needs no resize. The open asks for this pass every time
-- the window comes back, and a row nothing has touched since its last paint is left alone: the pass then
-- costs one string and no texture or text writes.
function Cur:Repaint()
  local size = self.size
  if not size or not self.chips then return end
  local key = self:paintKey()
  if key == self.paintedKey then return end
  self.paintedKey = key
  for i = 1, #(self.rows or {}) do
    local c = self.chips[i]
    if c then paintCell(self, c, self.rows[i], size) end
  end
end

-- Puts a carried cell back on its own recorded seat. The carry floats the cell under the hand and only a
-- move rebuilds the row, so a drop with no move -- the hand let go over its own seat -- would leave the
-- float stranded and the seat bare. This is that return trip, by hand.
function Cur:Home(id)
  if not id or not self.frame then return end
  local idx
  for i = 1, #(self.rows or {}) do if self.rows[i].id == id then idx = i; break end end
  if not idx then return end
  local c = (self.chips or {})[idx]
  local lx, ly = (self.lefts or {})[idx], (self.tops or {})[idx]
  if not (c and lx and ly) then return end
  c:ClearAllPoints()
  ns.SnapPoint(c, "TOPLEFT", self.frame, "TOPLEFT", lx, -ly)
end

-- Hides the whole row: every cell. The window does the same to the seam line.
function Cur:Hide()
  -- No armed cell outlives the row: its attributes name a row of the client's list, and nothing that is
  -- not on screen should still be able to ask for a transfer.
  Cur:DisarmTransfer(nil, true)
  for i = 1, #(self.chips or {}) do if self.chips[i] then self.chips[i]:Hide() end end
  -- The door goes with the row and comes back at rest: a layout that hid it under the pointer must not
  -- leave a lit plus waiting for the next time the row opens. The switch also stops the lit watch.
  if self.plus then self.plus:Hide(); self:LightDoor(false) end
  if self.dropMark then self.dropMark:Hide() end
  -- The seats stay: the chips are only hidden with the window. Clearing `placed` forced a full layout --
  -- and a fresh read of the whole watched list -- every time the window came back.
  self.hidden = true
end

-- Puts the row back after the window hid it, with every chip on the seat the last layout gave it. No
-- measuring, no client reads: the counts are repainted after this.
function Cur:Reveal()
  local rows = self.rows or {}
  for i = 1, #rows do
    local c = (self.chips or {})[i]
    if c then c:Show() end
  end
  for i = #rows + 1, #(self.chips or {}) do
    if self.chips[i] then self.chips[i]:Hide() end
  end
  if self.plus then
    if #rows > 0 then self.plus:Show() else self.plus:Hide() end
    self:LightDoor(false)
  end
  self.hidden = nil
  self.placed = true
end

-- Attach: the window hands the row its frame once (from the bags build), and the row reads the window's
-- icon size and columns each layout through Measure. Nothing is anchored here: the layout seats it.
function Cur:Attach(frame)
  if self.frame then return self end
  self.frame = frame
  self.bags = ns.Bags
  self.chips = self.chips or {}
  self.rows = self.rows or {}
  frame:HookScript("OnShow", function() Cur:Request() end)
  return self
end

------------------------------------------------------------------------------
-- The read
------------------------------------------------------------------------------
-- CURRENCY_DISPLAY_UPDATE arrives in bursts (one per currency on entering the world, several per change),
-- so the read is coalesced behind one timer: the flag means "a pass is already coming".
-- The rows are a cache of the client's watched list. Anything that can move the list itself calls this
-- before the next layout.
function Cur:Invalidate()
  dirty = true
  Cur.gen = Cur.gen + 1
end

-- Whether the rows in hand still answer the client's list: a currency event since the last read says they may
-- not. A reader that wants to borrow them (the picker) asks this instead of paying a read of its own.
function Cur:IsCurrent()
  return not dirty
end

function Cur:Request()
  if pending then return end
  pending = true
  C_Timer.After(0.2, function()
    pending = nil
    Cur:Apply()
  end)
end

function Cur:Apply(force)
  local B = self.bags
  if B and B.frame and B.frame:IsShown() then
    -- A foreign snapshot draws another character's bags, and this row is the client's list for the character
    -- logged in: it has no place under that grid, which is why the layout measures it at zero (Bags:CurrencyMeasure).
    -- Measuring is not enough on its own. A pass that never reaches the measurement -- a marker switch
    -- repainting the window calls Apply, not Layout -- fell to the repaint arm below and revealed the row with
    -- the seats a live layout had given it, so another character's snapshot showed this character's coins.
    if B.snap then
      if not self.hidden then self:Hide() end
      return
    end
    local on = B.curStrip ~= false
    local fresh
    if not on then
      -- The strip is off: no cell on screen reads a count, so the client is not asked for the list. The
      -- pass still runs for the header -- the first untracked currency can appear while the strip is away.
      fresh = self.rows or {}
    elseif force or dirty or not self.rows or self.ci ~= C_CurrencyInfo then
      fresh = Cur.ReadWatched(C_CurrencyInfo, {})
      self.readAt = GetTime and GetTime() or nil
      scannedLate = true
      self.ci = C_CurrencyInfo
      dirty = false
    else
      fresh = self.rows
    end
    -- The fresh rows are the row's cache from here on, so a layout running below reads these, not the
    -- ones it replaced.
    self.rows = fresh
    -- Only a change in how many are tracked moves the row's height, so only that asks the window to
    -- rebuild. A hidden row (curStrip off) has no height to move: it stays a repaint even though its
    -- count reads as nil, rather than asking for a full layout on every open through the OnShow request.
    if force or (on and (#fresh ~= (self.sig or -1) or not self.placed)) then
      B:Layout()
    else
      if on and self.hidden then self:Reveal() end
      Cur.Sort(self.rows)
      self:Repaint()
      -- The first untracked currency can reveal the header button without adding a watched row.
      if B.FitHeader then B:FitHeader() end
    end
    -- A repaint may have handed the seat under a still pointer another coin (a shift-untrack moves the
    -- whole tail down a seat) or a new count: re-own its tip for what it carries now, so the removed
    -- coin's lines cannot hang over the next currency.
    Cur:RefreshTip()
  elseif not warmed and ns.Bags and ns.Bags.curStrip ~= false
      and (dirty or not self.rows or self.ci ~= C_CurrencyInfo) then
    -- The first read of the watched list in a session is the most expensive read the band pays, and until now
    -- it landed on the first open: the band under the grid is measured by the layout, and the layout is the
    -- first thing
    -- that ever asks. Nothing in the read belongs to the window -- it is the client's own tracking list -- so
    -- it is paid here instead, a beat after the world is entered, with no window waiting on it. Reads once:
    -- `warmed` keeps a closed window from paying a read for every currency tick. An empty answer is not
    -- adopted -- the client may not have the list yet -- and the open is then the safer place for the read.
    -- scannedLate is deliberately left alone: a late unnamed update still marks the rows dirty, and the open
    -- reads again rather than drawing a list the client had not finished filling.
    warmed = true
    local rows = Cur.ReadWatched(C_CurrencyInfo, self.rows or {})
    if #rows > 0 then
      self.rows, self.ci = rows, C_CurrencyInfo
      self.readAt = GetTime and GetTime() or nil
      dirty = false
    end
  end
  if ns.CurPicker then ns.CurPicker:Refresh() end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("CURRENCY_DISPLAY_UPDATE")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event, currencyType)
  Cur.gen = Cur.gen + 1
  -- The client names the currency. When it is already on the row, only that one count is asked for and
  -- written in -- the same single read a bag cache takes. The event's own quantity is not used: it is wrong
  -- for some currencies (Conquest), and one GetCurrencyInfo is far cheaper than the whole watched list.
  if event == "CURRENCY_DISPLAY_UPDATE" then
    if currencyType then
      local rows = Cur.rows or {}
      for i = 1, #rows do
        if rows[i].id == currencyType then
          local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo
            and C_CurrencyInfo.GetCurrencyInfo(currencyType)
          if info and info.quantity then rows[i].q = info.quantity end
          if Cur.frame and Cur.frame:IsShown() then Cur:Repaint() end
          return
        end
      end
      -- A currency the row does not seat is a tick of something untracked: it cannot move a count on the
      -- row, and a fresh pin reaches this module through the hooked setters, so nothing is read for it.
      return
    end
    -- An unnamed pass says nothing about which row moved. One full read per session covers the first
    -- one; after that the named ticks and the hooked setters keep the row true.
    if scannedLate then return end
    scannedLate = true
    dirty = true
    Cur:Request()
    return
  end
  dirty = true
  Cur:Request()
end)

-- The tracking flag has no event of its own. The C setters are too broad a place to watch: the client
-- calls them itself while it refreshes the backpack list, so every such call marked the row dirty and the
-- next open read the whole list again. The UI's own callback fires only when the player moves a pin;
-- on a client without it, the setters are watched the old way.
local function watchTracking()
  dirty = true
  Cur.gen = Cur.gen + 1
  Cur:Request()
end
local watchedCallback = false
if EventRegistry and EventRegistry.RegisterCallback then
  local ok = pcall(function()
    EventRegistry:RegisterCallback("TokenFrame.OnTokenWatchChanged", watchTracking)
  end)
  watchedCallback = ok
end
if not watchedCallback and hooksecurefunc and C_CurrencyInfo then
  if C_CurrencyInfo.SetCurrencyBackpackByID then
    hooksecurefunc(C_CurrencyInfo, "SetCurrencyBackpackByID", watchTracking)
  end
  if C_CurrencyInfo.SetCurrencyBackpack then
    hooksecurefunc(C_CurrencyInfo, "SetCurrencyBackpack", watchTracking)
  end
end

-- The first read waits for the window to build: the row asks for its own pass when it attaches.
