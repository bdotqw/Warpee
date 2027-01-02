local addonName, ns = ...
local Theme = ns.Theme

local ROW_H, HDR_H, HEAD_H, PAD = 27, 22, 32, 8
local MAX_ROWS = 18
local MIN_W, FONT = 265, 15
local BAR_W = 6
local PICK_ROWS = 10

local function ownerSize(src)
  if type(src) == "function" then return src() end
  return src
end

local function applyDensity(src)
  local d = ns.Density(ownerSize(src))
  PAD, ROW_H, HDR_H, HEAD_H = d.pickerPad, d.pickerRow, d.pickerHdr, d.pickerHead
  MIN_W, FONT = d.pickerMinW, d.font
  PICK_ROWS = d.pickerRows or 10
end

-- Where the top row (Hidden, search, close) sits under each skin. The Blizzard themes carry frame art
-- with a header band: the lifted one needs the row brought down into it, and the flat one keeps the row
-- where the title band ends -- at the last density step the taller row is raised so the buttons stay
-- inside that band.
local function topRowY(skin, pad, rowH)
  if skin == "blizzardflat" then
    return pad - (rowH >= 30 and 8 or 3)
  elseif skin == "blizzard" then
    return pad + 20
  end
  return pad
end

-- The list never grows past the window it opened beside: the same chrome arithmetic Paint lays the
-- panel out with -- both margins, the header block and the lifted Blizzard row, the top row and the air
-- under it -- leaving the owner's own height for the rows. Read on every paint, the way the currency
-- list reads its own owner (Features/CurrencyPicker.lua), so the list follows the window when it grows
-- or shrinks while the list stands.
local function ownerCap(win)
  local winH = win and win.GetHeight and win:GetHeight()
  if not (winH and winH > 0) then return nil end
  local top, drop = topRowY(Theme.skin, PAD, ROW_H), 0
  if Theme.skin == "blizzard" then drop = 12 end
  local extraTop, extraBottom = Theme:ContentPad("top"), Theme:ContentPad("bottom")
  top = top + extraTop
  local topH = math.max(23, ROW_H - 2)
  local extra = math.max(0, top + topH + 4 - (PAD + HEAD_H + drop + extraTop))
  local cap = winH - (PAD * 2 + HEAD_H + drop + extraTop + extraBottom + extra)
  -- Keep the capped list off the owner's edge: SnapValue rounds the frame's height to the nearest
  -- pixel, so a cap that lands just under the edge must not round back over it.
  local unit = ns.PixelUnit and ns.PixelUnit(win)
  if unit and unit > 0 and cap > 3 * ROW_H then
    cap = math.floor(cap / unit + 0.0001) * unit
  end
  return math.max(3 * ROW_H, cap)
end

local Picker = { rows = {} }
ns.CharPicker = Picker

function Picker:PaintBar()
  local sf, bar, thumb = self.sf, self.bar, self.thumb
  if not (sf and bar and thumb and self.frame) then return end
  local span = self:Span()
  local view = sf:GetHeight()
  if span <= 0 or not sf:IsShown() then bar:Hide(); return end
  bar:Show()
  bar:ClearAllPoints()
  bar:SetPoint("TOPLEFT", sf, "TOPRIGHT", 2, 0)
  bar:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 2, 0)
  local h = math.max(16, view * view / self.child:GetHeight())
  local frac = math.max(0, math.min(1, (self.scrollWant or 0) / span))
  ns.FitScrollThumb(thumb, bar, h, frac * (view - h))
end

function Picker:Span()
  if not (self.sf and self.child) then return 0 end
  return math.max(0, (self.child:GetHeight() or 0) - (self.sf:GetHeight() or 0))
end

-- The offset is not rounded. A wheel step is a row plus the gap under it, which is a whole number of pixels
-- only when the density happens to give one, and the rows inside are already placed on the grid -- rounding
-- the offset as well made the list land between the two positions it was meant to take. The viewport is
-- kept out of the pixel pass (wpePixelSkip, see Build) because that pass re-anchors and resizes what it
-- rounds, and this client takes a scroll frame's offset away when its points move: at a fractional UI
-- scale the pass moved the viewport on every snapshot and the list never got to hold an offset at all.
function Picker:ScrollTo(v)
  local sf = self.sf
  if not (sf and self.child) then return end
  local want = math.min(self:Span(), math.max(0, tonumber(v) or 0))
  self.scrollWant = want
  sf:SetVerticalScroll(want)
  -- The client drops a scroll frame's offset on its own terms -- a point move, a size change, the first layout
  -- after the frame is shown -- and says nothing about it, so the number the list holds and the number the
  -- viewport reads come apart. The offset is put back for a couple of seconds after every scroll; see the
  -- OnUpdate in Build. A list opened by a click and scrolled at once was dead until something else repainted it.
  self.holdUntil = (GetTime and GetTime() or 0) + 2
  self:PaintBar()
end

local function classColor(class)
  return class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] or nil
end

local function fontPath()
  return ns.Fonts:Current()
end

function Picker:Build()
  if self.frame then return self.frame end

  local m = CreateFrame("Frame", "WarpeeCharPicker", UIParent, "BackdropTemplate")
  m:Hide()
  local bgKey = Theme:IsLight() and "bg" or "deep"
  Theme:Panel(m, bgKey, "stroke")
  m:SetFrameStrata("MEDIUM")
  m:SetToplevel(true)
  -- Solid like the settings: this is a chooser read as rows of names, and every row is a strip of its own
  -- (Picker:Row) that the transparency pass cannot reach -- a faded body would leave those strips standing
  -- alone over the world, and the filter box and buttons with them. The plate stays: the rows stand on it.
  m.wpeSolid = true
  Theme:WindowArt(m)
  -- The list stands on the same plate as every other window; Paint sizes it and fits the plate again.
  Theme:Plate(m)
  m:EnableMouse(true)
  m:SetClampedToScreen(true)
  ns.EscClose(m)
  self.frame = m
  -- The pocket is a HUD the player placed; a list opened over it steps it aside and puts it back on the
  -- exact anchor when the list goes. Both exits run through Hide, so this one hook covers the x, Escape,
  -- the owner window closing and the other side panel taking this one down.
  m:HookScript("OnHide", function() if ns.Pocket then ns.Pocket:Unhold(m) end end)

  local hide = ns.CreateButton(m, ns.L["Hidden"], 68, 23)
  ns.LocalText(hide, "Hidden")
  hide:SetPoint("TOPLEFT", PAD, -PAD)
  hide:SetScript("OnEnter", function() self:UpdateHiddenBorder() end)
  hide:SetScript("OnLeave", function() self:UpdateHiddenBorder() end)
  hide:SetScript("OnClick", function()
    self.showHidden = not self.showHidden
    self:UpdateHiddenBorder()
    self:Paint(false)
  end)
  self.hideBtn = hide
  ns.AddTip(hide, "Show characters you hid", "bottom")

  local close = ns.CreateGlyphButton(m, "×", 23)
  close:SetPoint("TOPRIGHT", -PAD, -PAD)
  close:SetScript("OnClick", function() m:Hide() end)
  -- Quiet at rest, up to the white text ink under the pointer, the way the bags' header marks read.
  close.wpeIconPaint = function(s)
    ns.TintMarkX(s, (s.wpeHot and not s.offDuty) and "text" or "dim")
  end
  close.wpeIconPaint(close)
  self.close = close
  ns.AddTip(close, "Close", "bottom")

  local filter = ns.CreateSearchBox(m, function(text)
    self.query = (text or ""):lower()
    self:Paint(false)
  end)
  filter:SetPoint("LEFT", hide, "RIGHT", 4, 0)
  filter:SetPoint("RIGHT", close, "LEFT", -4, 0)
  filter:SetHeight(23)
  if filter.Hint then ns.LocalText(filter.Hint, "Search") end
  self.filter = filter

  -- A scroll frame, and the viewport is kept out of the pixel pass (wpePixelSkip): the pass re-anchors and
  -- resizes what it rounds, and this client drops a scroll frame's offset when its points move. At a whole
  -- UI scale the remainders were zero and a drag still looked off (every row was rounded on its own, under a
  -- moving origin); at a fractional one the viewport moved on every pass and the list could not hold an
  -- offset at all. The rows inside are placed on the grid once, and the offset slides that whole grid.
  local sf = CreateFrame("ScrollFrame", nil, m)
  sf.wpePixelSkip = true
  sf:SetPoint("TOPLEFT", PAD, -(PAD + HEAD_H))
  sf:SetPoint("BOTTOMRIGHT", -PAD, PAD)
  local child = CreateFrame("Frame", nil, sf)
  child:SetPoint("TOPLEFT")
  sf:SetScrollChild(child)
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(s, d)
    -- Where the viewport actually stands, not where the list last meant to put it: a reset offset is the one thing
    -- that makes a tick land nowhere, and reading it back costs one call.
    local cur = s.GetVerticalScroll and (s:GetVerticalScroll() or 0) or 0
    local want = self.scrollWant or 0
    if math.abs(cur - want) > 1 then want = cur end
    self:ScrollTo(want - d * ROW_H * 2)
  end)
  self.sf, self.child = sf, child
  -- Put back an offset the client dropped. Bounded to the couple of seconds after the last scroll and to a
  -- difference too big to be a rounding step, so a list the player left alone is never fought over.
  m:SetScript("OnUpdate", function()
    local until_ = self.holdUntil
    if not until_ then return end
    local now = GetTime and GetTime() or 0
    if now > until_ then self.holdUntil = nil; return end
    local want = self.scrollWant or 0
    if want <= 0 then return end
    local cur = self.sf.GetVerticalScroll and (self.sf:GetVerticalScroll() or 0) or 0
    if math.abs(cur - want) > 1 and self.sf.SetVerticalScroll then self.sf:SetVerticalScroll(want) end
  end)

  local bar = CreateFrame("Frame", nil, m)
  bar.wpePixelRect = true
  bar:SetWidth(BAR_W)
  local trackTex = Theme:Rect(bar, "panel", "BACKGROUND")
  trackTex:SetAllPoints(bar)
  local thumb = CreateFrame("Frame", nil, bar)
  thumb.wpePixelRect = true
  thumb:SetWidth(BAR_W)
  local thumbTex = Theme:Rect(thumb, "faint", "ARTWORK")
  thumbTex:SetAllPoints(thumb)
  bar:Hide()
  self.bar, self.thumb = bar, thumb
  -- The thumb drags the same number the wheel moves, and asks the list where it stands rather than the
  -- viewport, which no longer holds an offset of its own.
  thumb:EnableMouse(true)
  thumb:SetScript("OnMouseDown", function(t)
    t.grabY = select(2, GetCursorPosition()) / UIParent:GetEffectiveScale()
    t.grabWant = self.scrollWant or 0
    t:SetScript("OnUpdate", function(x)
      local y = select(2, GetCursorPosition()) / UIParent:GetEffectiveScale()
      local travel = (self.sf:GetHeight() or 0) - (x:GetHeight() or 0)
      local span = self:Span()
      if travel <= 0 or span <= 0 then return end
      self:ScrollTo(x.grabWant + (x.grabY - y) * span / travel)
    end)
    thumbTex:SetVertexColor(Theme:C("accent"))
  end)
  thumb:SetScript("OnMouseUp", function(t)
    t:SetScript("OnUpdate", nil)
    thumbTex:SetVertexColor(Theme:C("faint"))
  end)
  thumb:SetScript("OnEnter", function() thumbTex:SetVertexColor(Theme:C("dim")) end)
  thumb:SetScript("OnLeave", function(t)
    if not t:GetScript("OnUpdate") then thumbTex:SetVertexColor(Theme:C("faint")) end
  end)

  return m
end

function Picker:Row(i)
  local r = self.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, self.child)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local bg = Theme:Rect(r, "panelHi", "BACKGROUND")
  bg:SetAllPoints(r)
  bg:Hide()
  r.bg = bg
  local dot = Theme:Rect(r, "accent", "ARTWORK")
  dot:SetSize(3, ROW_H - 8)
  dot:SetPoint("LEFT", 1, 0)
  dot:Hide()
  r.dot = dot
  local fs = Theme:Label(r, FONT - 1, "text")
  fs:SetJustifyH("LEFT")
  Theme:Shadow(fs, true)
  r.Text = fs
  local line = Theme:Rect(r, "strokeSoft", "ARTWORK")
  ns.PixelLine(line, 1)
  line:SetPoint("BOTTOMLEFT", 0, 0)
  line:SetPoint("BOTTOMRIGHT", 0, 0)
  line:Hide()
  r.line = line
  r:SetScript("OnEnter", function(s) if s.kind == "char" then s.bg:SetAlpha(1); s.bg:Show() end end)
  r:SetScript("OnLeave", function(s) if s.kind == "char" then s.bg:SetAlpha(0.45); s.bg:Show() else s.bg:Hide() end end)
  r:SetScript("OnClick", function(s, button)
    if s.kind ~= "char" or not s.key then return end
    if button == "RightButton" then
      ns.Vault:SetHidden(s.key, not ns.Vault:Hidden(s.key))
      self:Paint(true)
      return
    end
    self.currentKey = s.key
    if self.onSelect then self.onSelect(s.key) end
    self:Paint(true)
  end)
  self.rows[i] = r
  ns.AddTip(r, function(s)
    if s.kind ~= "char" or not s.key then return nil end
    return ns.L["Left-click: show this character"]
  end, "left", function(s)
    if s.kind ~= "char" or not s.key then return nil end
    return { { text = ns.Vault:Hidden(s.key) and ns.L["Right-click: unhide"] or ns.L["Right-click: hide"],
               color = "dim" } }
  end)
  return r
end

function Picker:RealmRow(n, y, realm, path)
  local h = self:Row(n)
  h.kind, h.key = "realm", nil
  h:SetHeight(ns.SnapValue(h, HDR_H))
  h:ClearAllPoints()
  ns.SnapPoint(h, "TOPLEFT", self.child, "TOPLEFT", 0, -y)
  ns.SnapPoint(h, "TOPRIGHT", self.child, "TOPRIGHT", 0, -y)
  h:SetAlpha(1)
  h.dot:Hide(); h.bg:Hide(); h.line:Show()
  h.Text:ClearAllPoints()
  h.Text:SetPoint("LEFT", 2, 0)
  h.Text:SetPoint("RIGHT", -6, 0)
  h.Text:SetFont(path, FONT - 3, ns.OutlineFlags())
  h.Text:SetTextColor(Theme:C("faint"))
  h.Text:SetText(ns.Upper(ns.ShortRealm(realm) or "?"))
  h:Show()
end

function Picker:CharRow(n, y, e, path)
  local r = self:Row(n)
  r.kind, r.key = "char", e.key
  r:SetHeight(ns.SnapValue(r, ROW_H))
  ns.SnapSize(r.dot, 3, ROW_H - 8)
  r:ClearAllPoints()
  ns.SnapPoint(r, "TOPLEFT", self.child, "TOPLEFT", 0, -y)
  ns.SnapPoint(r, "TOPRIGHT", self.child, "TOPRIGHT", 0, -y)
  r.line:Hide()
  r.Text:ClearAllPoints()
  r.Text:SetPoint("LEFT", 8, 0)
  r.Text:SetPoint("RIGHT", -8, 0)
  r.Text:SetFont(path, FONT - 1, ns.OutlineFlags())
  local col = classColor(e.class)
  r.Text:SetText(ns.Vault:FullName(e))
  if col then r.Text:SetTextColor(col.r, col.g, col.b)
  else r.Text:SetTextColor(Theme:C("overlay")) end
  r:SetAlpha(e.hidden and 0.4 or 1)
  r.dot:SetShown(e.key == self.currentKey)
  r.bg:SetAlpha(0.45)
  r.bg:Show()
  r:Show()
  return math.ceil(r.Text:GetStringWidth()) + 24
end

function Picker:Paint(keepScroll)
  -- A repaint holds the scroll unless it is told not to. The list is long and a pass nobody asked for -- a
  -- theme move, a density change, the bags relaying a layout, the pocket stepping aside -- must not send the
  -- player back to the top; `false` is what the three passes that mean "start again" say: a new search, the
  -- hidden filter, and a fresh open.
  if keepScroll == nil then keepScroll = true end
  if not self.frame then return end
  applyDensity(self.size)
  local k = Theme:IsLight() and "bg" or "deep"
  -- The fill is re-asserted because the light and the dark half of a theme take a different key
  -- and the panel baked its own in at build time. The edge is left alone, or the repaint below
  -- would keep painting it in the fill's own colour and the window would stay without an
  -- outline on every plain theme, whatever key the panel was built with. The two Blizzard
  -- themes keep the old call: their frame art carries the border itself, and the plain backdrop
  -- that stands in for it, on the rare pass where the art is missing, has to blend away.
  ns.SetBg(self.frame, Theme:C(k))
  if Theme:Skinned() then ns.SetEdge(self.frame, Theme:C(k)) end
  -- The number is the list's, and a repaint only carries it over; it is never read back from anywhere.
  local scroll = keepScroll and (self.scrollWant or 0) or 0
  local path = fontPath()
  local list = ns.Vault:WithOwner(ns.Vault:Chars(self.showHidden, self.mode))
  local q = self.query
  local n, y, widest, realm = 0, 0, MIN_W, nil
  for _, e in ipairs(list) do
    local pass = not (q and q ~= "" and not ns.Vault:FullName(e):lower():find(q, 1, true))
    if pass then
      if e.realm ~= realm then
        realm = e.realm
        n = n + 1
        self:RealmRow(n, y, realm, path)
        y = ns.SnapValue(self.child, y + self.rows[n]:GetHeight() + 2)
      end
      n = n + 1
      widest = math.max(widest, self:CharRow(n, y, e, path))
      y = ns.SnapValue(self.child, y + self.rows[n]:GetHeight() + 3)
    end
  end
  for i = n + 1, #self.rows do self.rows[i]:Hide() end

  -- One height for the whole top row (the field and the two buttons beside it), so the placeholder sits
  -- level with them and the clear mark scales with the list. Compact keeps its old 23.
  local topH = math.max(23, ROW_H - 2)
  local fontKey = path .. "|" .. tostring(FONT - 2) .. "|" .. tostring(ns.OutlineFlags())
  if self.filter then
    if self.filter.wpeFilterH ~= topH then
      self.filter.wpeFilterH = topH
      self.filter:SetHeight(topH)
    end
    -- The face is only re-applied when it actually changes: a repaint runs on every wheel tick, and
    -- SetFont there re-laid the text out under the pointer for no reason.
    if self.filter.wpeFilterFont ~= fontKey then
      self.filter.wpeFilterFont = fontKey
      self.filter:SetFont(path, FONT - 2, ns.OutlineFlags())
      if self.filter.Hint then self.filter.Hint:SetFont(path, FONT - 2, ns.OutlineFlags()) end
    end
  end
  local skin = Theme.skin
  local outer = Theme:ContentPad("side")
  local extraTop, extraBottom = Theme:ContentPad("top"), Theme:ContentPad("bottom")
  local top, wide, drop, side = topRowY(skin, PAD, ROW_H), 0, 0, 0
  if skin == "blizzard" then wide = 16; drop = 12; side = 2 end
  top = top + extraTop
  if self.hideBtn then
    local b = self.hideBtn
    b:ClearAllPoints()
    ns.SnapPoint(b, "TOPLEFT", self.frame, "TOPLEFT", PAD + side + outer, -top)
    if b.wpeHideFont ~= fontKey then
      b.wpeHideFont = fontKey
      b.Text:SetFont(path, FONT - 2, ns.OutlineFlags())
      b.wpeHideW = nil
    end
    if not b.wpeHideW then
      b.wpeHideW = math.max(68, math.ceil(b.Text:GetStringWidth()) + 18)
    end
    -- Only resize when the box really changes: a repeated SnapBox re-runs AlignToScreen after the anchor
    -- was just reset, which made the word step back and forth on every repaint during a scroll.
    if b.wpeTopW ~= b.wpeHideW or b.wpeTopH ~= topH then
      b.wpeTopW, b.wpeTopH = b.wpeHideW, topH
      b.wpeBoxW = b.wpeHideW
      ns.SnapBox(b, b.wpeHideW, topH)
    end
  end
  if self.close then
    self.close:ClearAllPoints()
    self.close:SetPoint("TOPRIGHT", -PAD + side - outer, -top)
    ns.SizeGlyph(self.close, topH)
  end
  self:UpdateHiddenBorder()

  -- The list starts under the whole top row with a little air; the Blizzard skin lifts the row, so the
  -- scroll frame follows it rather than running under the close button at the compact step.
  local scrollTop = PAD + HEAD_H + drop + extraTop
  local extra = math.max(0, top + topH + 4 - scrollTop)
  scrollTop = scrollTop + extra
  self.sf:ClearAllPoints()
  ns.SnapPoint(self.sf, "TOPLEFT", self.frame, "TOPLEFT", PAD + outer, -scrollTop)
  ns.SnapPoint(self.sf, "BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -(PAD + BAR_W + 2 + outer), PAD + extraBottom)
  local maxRows = math.max(3, PICK_ROWS)
  local bodyH = math.max(ROW_H, math.min(y, MAX_ROWS * ROW_H, maxRows * ROW_H))
  local capH = ownerCap(self.win)
  self.capH = capH
  if capH then bodyH = math.min(bodyH, capH) end
  ns.SnapSize(self.frame, widest + PAD * 2 + wide + BAR_W + 2 + outer * 2,
    PAD * 2 + HEAD_H + bodyH + drop + extraTop + extraBottom + extra)
  Theme:FitPlateOf(self.frame)
  ns.SnapSize(self.child, widest + wide, math.max(1, y))
  -- This one takes its side of the window. The two side panels are mutually exclusive (Toggle takes the
  -- other down), so no sibling frame is handed to the helper -- anchoring to it is what built the cycle.
  if self.win then
    ns.SidePlace(self.frame, self.win, self.side or "left", "top")
  end
  -- A "start again" pass wins only when the list it would show is not the list already standing: a search, the
  -- hidden filter and a fresh open do change it, while a pass that keeps the same rows must not send the reader
  -- back to the top. This client's own repaint path asks for one on a wheel tick: every tick is followed by a
  -- `keep=false` pass, and that is the whole of why the list would not scroll -- the tick moved it and the pass
  -- put it back on the same frame. The signature is the rows' own count beside the three knobs that decide
  -- which rows they are.
  local sig = tostring(self.showHidden) .. "|" .. tostring(self.query) .. "|" .. tostring(self.mode) .. "|" .. n
  if not keepScroll and self.paintSig == sig and (self.scrollWant or 0) > 0 then scroll = self.scrollWant or 0 end
  self.paintSig = sig
  self:ScrollTo(scroll)
  -- Paint runs while the frame may still be hidden (the first open lays it out before Show), and a
  -- hidden frame has no rect to measure: only a standing list can ask the pocket to step aside.
  if ns.Pocket and self.frame:IsShown() then ns.Pocket:Hold(self.frame, self.win) end
end

function Picker:UpdateHiddenBorder()
  local b = self.hideBtn
  if not b then return end
  if self.showHidden then
    local r, g, b2 = Theme:C("accent")
    ns.SetBg(b, r, g, b2, b:IsMouseOver() and 0.32 or 0.22)
    ns.SetEdge(b, Theme:C("accent"))
    b.Text:SetTextColor(Theme:C("accentInk"))
  elseif b:IsMouseOver() then
    ns.SetBg(b, Theme:C("panelHi"))
    ns.SetEdge(b, Theme:C("accent"))
    b.Text:SetTextColor(Theme:C("accent"))
  else
    ns.SetBg(b, Theme:C("panel"))
    ns.SetEdge(b, Theme:C("stroke"))
    b.Text:SetTextColor(Theme:C("dim"))
  end
end

function Picker:Toggle(anchor, side, onSelect, currentKey, mode, size)
  self.size = size
  applyDensity(self.size)
  local m = self:Build()
  if m:IsShown() and self.anchor == anchor then m:Hide(); return end
  -- The two side panels never stand together: this one takes the currency panel down, so the pair can
  -- never crowd one flank or stack a second panel past the screen's own edge.
  if ns.CurPicker then ns.CurPicker:Close() end
  -- The Popular popup is a list too, in either face, and two lists never stand together: opening the
  -- character list puts it away outright. The pocket itself is stepped aside by Hold below, the way it
  -- is for every list, and comes back when the list goes (unless the bags are already closed -- see
  -- Pocket:Unhold).
  if ns.Pocket and ns.Pocket.ClosePicks then ns.Pocket:ClosePicks() end
  self.anchor, self.onSelect, self.currentKey = anchor, onSelect, currentKey
  self.mode = mode
  self.query, self.showHidden = nil, false
  -- A fresh open starts at the top, and its first pass is not compared against the list the last open left:
  -- both the offset and the signature it would be compared with are dropped here rather than in Paint.
  self.scrollWant, self.paintSig, self.holdUntil = 0, nil, nil
  if self.filter then self.filter:SetText(""); self.filter:ClearFocus() end
  self:UpdateHiddenBorder()
  local win = (anchor and anchor.GetParent and anchor:GetParent()) or anchor
  if not win then return end
  -- The list belongs to the window that opened it: when that window goes away, so does the list. The bank
  -- does not close the picker itself, so without the owner hook the list would stay standing beside a
  -- window that is no longer on screen, a whole column away from the bags that happened to be open.
  -- Hooking the owner covers every window, present and future, and is done once per frame: a second
  -- toggle on the same window must not stack hooks.
  if win.HookScript and not win.wpePickerOwner then
    win.wpePickerOwner = true
    win:HookScript("OnHide", function() Picker:Close() end)
    -- The owner resized with the list standing: paint again against the new height, so a shrinking
    -- bags or bank window carries the list down with it and a growing one gives the rows back. The
    -- currency panel follows the same window through the bags' relayout; the character list has no
    -- such relay, so the owner's own size hook is what carries it.
    win:HookScript("OnSizeChanged", function()
      if Picker.frame and Picker.frame:IsShown() and Picker.win == win then Picker:Paint(true) end
    end)
  end
  -- The wanted side is a preference, not an anchor: Paint places the panel through ns.SidePlace, which
  -- moves it to the other flank when the wanted one would run off the screen.
  self.win, self.side = win, side
  self:Paint(false)
  m:Show()
  if ns.Pocket then ns.Pocket:Hold(m, self.win) end
end

function Picker:Close()
  if self.frame then self.frame:Hide() end
end
