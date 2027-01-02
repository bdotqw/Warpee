local addonName, ns = ...
local Theme = ns.Theme

-- The regions under the pointer, topmost first. GetMouseFocus was removed from the modern client in
-- 11.0.0; GetMouseFoci replaced it and exists on the Forever client too (1.60.1+). The old call stays
-- for a client that still has it. An empty list is a real answer: the pointer is off-screen or over the
-- world, where the client reports no region at all.
function ns.MouseFoci()
  if GetMouseFoci then
    local ok, list = pcall(GetMouseFoci)
    if ok and type(list) == "table" then return list end
  end
  if GetMouseFocus then
    local ok, f = pcall(GetMouseFocus)
    if ok and f then return { f } end
  end
  return nil
end

-- A frame's parent, read through the client's own guard. A region under the pointer is not always ours: a UI
-- widget's bar, a secure frame, anything the game owns can be the focus (the client's own docs make it a
-- precondition of some APIs that "all mouse foci are not forbidden"), and a forbidden object refuses every
-- method call from a tainted addon -- "attempt to access forbidden object from code tainted by an AddOn" --
-- which took the bags window down mid-layout when the pointer happened to rest on a widget bar while a pass
-- repainted the cells. A step can fail for two reasons: the frame itself is forbidden, or its parent is (the
-- client raises on GetParent rather than handing a forbidden object out).
--
-- The wiki's sanctioned query, IsForbidden(), is not usable as the guard here: on 12.x its return is tied to
-- the ObjectSecurity secret aspect, so in exactly the combat states where such frames appear tainted code may
-- not branch on the boolean it gives back. Catching the call itself answers both cases and cannot be turned
-- into a secret. Nothing of ours ever hangs under a forbidden frame, so a walk that cannot read a parent has
-- already left our tree and answers nil: the same "no" the caller would have got a step later.
function ns.ParentOf(f)
  if not (f and f.GetParent) then return nil end
  local ok, p = pcall(f.GetParent, f)
  if ok then return p end
  return nil
end

local TRI = {
  up    = { { 1, 1, 0 }, { 3, -1, 0 } },
  down  = { { 2, 1, 0 }, { 4, -1, 0 } },
  left  = { { 1, 0, -1 }, { 2, 0, 1 } },
  right = { { 3, 0, -1 }, { 4, 0, 1 } },
}

local function applyTri(t)
  local host = t:GetParent() or t
  local side = (t.wpeDir == "left" or t.wpeDir == "right")
  local w = side and ns.PX(host, t.wpeW or 8) or ns.SnapOdd(host, t.wpeW or 8)
  local h = side and ns.SnapOdd(host, t.wpeH or 8) or ns.PX(host, t.wpeH or 8)
  t:SetSize(w, h)
  for i = 1, 4 do t:SetVertexOffset(i, 0, 0) end
  for _, v in ipairs(TRI[t.wpeDir] or TRI.down) do
    t:SetVertexOffset(v[1], v[2] * w * 0.5, v[3] * h * 0.5)
  end
end

function ns.Triangle(parent, dir, w, h, colorKey, layer, sub)
  local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub)
  t:SetColorTexture(1, 1, 1, 1)
  t.wpeDir = TRI[dir] and dir or "down"
  t.wpeW, t.wpeH = w or 8, h or w or 8
  t.wpeKey = colorKey or "dim"
  t:SetVertexColor(Theme:C(t.wpeKey))
  t.SetTint = function(s, key)
    s.wpeKey = key or s.wpeKey
    s:SetVertexColor(Theme:C(s.wpeKey))
  end
  t.SetDir = function(s, d)
    if TRI[d] then s.wpeDir = d end
    applyTri(s)
  end
  t.SetSpan = function(s, ww, hh)
    s.wpeW, s.wpeH = ww or s.wpeW, hh or s.wpeH
    applyTri(s)
  end
  Theme:Track(t, function(s) s:SetVertexColor(Theme:C(s.wpeKey)) end)
  ns.PixelJob(t, applyTri, "tri")
  return t
end

function ns.ArrowGlyph(parent, dir, size)
  local d = TRI[dir] and dir or "down"
  local side = (d == "left" or d == "right")
  local n = math.max(4, size or 9)
  local minor = math.max(3, math.floor(n * 0.62 + 0.5))
  local w, h = side and minor or n, side and n or minor
  local f = CreateFrame("Frame", nil, parent)
  local t = ns.Triangle(f, d, w, h, "dim")
  t:SetPoint("TOPLEFT")
  ns.PixelJob(f, function(s)
    t:SetSpan()
    s:SetSize(t:GetWidth(), t:GetHeight())
  end, "fit")
  f.tri, f.parts = t, { t }
  f.Tint = function(_, key) t:SetTint(key) end
  f.SetTint = function(s, key) s.wpeTint = key; t:SetTint(key) end
  f.SetDir = function(_, nd) t:SetDir(nd) end
  return f
end

function ns.CreateCharTag(parent, height, dir)
  local PADX, GAP = 8, 6
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  ns.SnapBox(b, nil, height or 22)
  ns.PixelBackdrop(b)
  local bgKey = "panel"
  b.wpeInkKey = "text"

  local side = (dir == "left" or dir == "right")
  local caret = ns.ArrowGlyph(b, side and dir or "down", side and 11 or 8)
  b.caret = caret

  local fs = Theme:Label(b, 12, "text")
  fs:SetJustifyH("LEFT")
  fs:SetFont(ns.Fonts:Current(), 12, ns.OutlineFlags())
  b.Text = fs
  local function paintText(s)
    local p = s:GetParent()
    local col = p and p.wpeClassColor
    if col then s:SetTextColor(col.r, col.g, col.b)
    else s:SetTextColor(Theme:C((p and p.wpeInkKey) or "text")) end
  end
  b.TextPaint = paintText
  paintText(fs)
  Theme:Track(fs, paintText)

  local function repaint(s)
    local hot = s.wpeHot and s:IsEnabled()
    ns.SetBg(s, Theme:C(hot and "panelHi" or bgKey))
    ns.SetEdge(s, Theme:C(hot and "accent" or "stroke"))
    s.caret:SetTint(hot and "accent" or (s:IsEnabled() and "dim" or "faint"))
    if s.TextPaint then s.TextPaint(s.Text) end
  end
  b.Repaint = repaint
  b:SetMotionScriptsWhileDisabled(true)
  repaint(b)
  Theme:Track(b, repaint)

  if dir == "left" then
    caret:SetPoint("LEFT", PADX, 0)
    fs:SetPoint("LEFT", caret, "RIGHT", GAP, 0)
    fs:SetPoint("RIGHT", -PADX, 0)
  else
    fs:SetPoint("LEFT", PADX, 0)
    caret:SetPoint("RIGHT", -PADX, 0)
    fs:SetPoint("RIGHT", caret, "LEFT", -GAP, 0)
  end
  b:SetScript("OnEnter", function(s)
    if not s:IsEnabled() then return end
    s.wpeHot = true
    s:Repaint()
  end)
  b:SetScript("OnLeave", function(s)
    s.wpeHot = nil
    s:Repaint()
  end)
  return b
end

function ns.PaintCharTag(b, name, class)
  if not b then return end
  -- The text is written only when it differs: a SetText re-lays the glyphs, the width measured below is
  -- the RIGHT edge the slot count and the currency switch are chained off, and a re-layout that lands the
  -- run on the neighbour pixel moves that whole line. Nothing on the tag changed between two passes of the
  -- same window (see ns.FontOnce for the same fault in the face).
  local text = name or "?"
  if b.Text:GetText() ~= text then b.Text:SetText(text) end
  local col = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  b.wpeClassColor = col
  if col then b.Text:SetTextColor(col.r, col.g, col.b) else b.Text:SetTextColor(Theme:C(b.wpeInkKey or "text")) end
  local caret = math.ceil((b.caret and b.caret:GetWidth()) or 8)
  if caret <= 0 then caret = 8 end
  local extra = 8 + 6 + 8 + caret + 2
  local w = math.max(78, math.ceil(b.Text:GetStringWidth()) + extra)
  -- The width is measured, so it is put on the pixel grid here and handed to the box job as
  -- well: the job is what re-fits it when the ui scale moves, and a measured width set raw
  -- leaves one border of the tag between two physical pixels.
  b.wpeBoxW = w
  b:SetWidth(ns.SnapValue(b, w))
end

function ns.WindowsLocked()
  return (WarpeeDB and WarpeeDB.lockWindows) and true or false
end

function ns.MoveFieldsHidden()
  return (WarpeeDB and WarpeeDB.hideMoveFields) and true or false
end

function ns.MoveBarsVisible()
  return not ns.WindowsLocked() and not ns.MoveFieldsHidden()
end

function ns.DragStart(frame)
  if ns.WindowsLocked() then return end
  ns.DragMove(frame)
end

-- The mechanical half of a drag, without the lock check: the pocket keeps its own lock rather
-- than the one that governs the bags and the bank, and it decides for itself when to start.
function ns.DragMove(frame)
  -- Read before the frame moves: the carry is the delta of this move, not a relation to be worked out
  -- afterwards, when the window is already somewhere else.
  ns.CarryLift(frame)
  frame:StartMoving()
  frame.wpeMoving = true
  Theme:LiftArt(frame)
  if not frame.wpeDropHook then
    frame.wpeDropHook = true
    frame:HookScript("OnDragStop", function(s) Theme:DropArt(s) end)
  end
end

function ns.MoveWindowTo(frame, dbKey, nx, ny)
  local l, b = frame:GetLeft(), frame:GetBottom()
  if not (l and b) then return end
  -- The arrow row and the typed coordinates are the same move without a release to report it.
  ns.CarryLift(frame)
  ns.PlaceRect(frame, dbKey, nil, nx or l, ny or b)
  ns.CarrySettle(frame)
  if ns.Profiles and ns.Profiles.SyncActive then ns.Profiles:SyncActive() end
end

function ns.NudgeWindow(frame, dbKey, dx, dy)
  local l, b = frame:GetLeft(), frame:GetBottom()
  if not (l and b) then return end
  -- From the rectangle the window really has, not from the whole number its field shows. Where a pixel is wider
  -- than a point (0.64 ui scale: 1.11 points), the rounded number plus one can fall back onto the pixel the
  -- window is already standing on, and then every press of the arrow does nothing at all -- the window was stuck
  -- at what its field read, in one direction only, for good.
  ns.MoveWindowTo(frame, dbKey, l + dx, b + dy)
end

local moveBars = {}
local barFace

local function barArrow(bar, dir, fn)
  local b = CreateFrame("Button", nil, bar)
  ns.SnapBox(b, 16, 16)
  local glyph = ns.ArrowGlyph(b, dir, 11)
  glyph:SetPoint("CENTER")
  b.wpeGlyph, b.wpeDir = glyph, dir
  b:SetScript("OnEnter", function(s) s.hover = true; glyph:SetTint("accent") end)
  b:SetScript("OnLeave", function(s) s.hover = nil; glyph:SetTint("dim") end)
  b:SetScript("OnClick", function() fn(IsShiftKeyDown() and 10 or 1) end)
  return b
end

function ns.SizeArrow(b, px)
  if not (b and b.wpeGlyph) then return end
  px = math.max(12, px or 16)
  if b.wpeArrowSize == px then return end
  b.wpeArrowSize = px
  ns.SnapBox(b, px, px)
  local n = math.max(7, px - 5)
  local minor = math.max(3, math.floor(n * 0.62 + 0.5))
  local t = b.wpeGlyph.tri
  if b.wpeDir == "left" or b.wpeDir == "right" then t:SetSpan(minor, n)
  else t:SetSpan(n, minor) end
  b.wpeGlyph:SetSize(t:GetWidth(), t:GetHeight())
end

-- The drag half of a scrollbar: press plants the thumb, the cursor carries it, release lets go, and the
-- thumb wears three tints on the way (resting, hovered, held). Four scrollbars in the addon had these ten
-- lines each -- the settings dropdown, a settings page, the help sheet and the character picker -- and they
-- differed only in what a scroll means to their own list. So the two halves that are the caller's are
-- handed in: `scrollTo(v)` moves the list (and usually repaints it), `span()` is how far it can travel.
-- The caller clamps v itself; this only says where the cursor went.
function ns.ScrollThumb(thumb, tex, sf, scrollTo, span)
  thumb:EnableMouse(true)
  thumb:SetScript("OnMouseDown", function(s)
    -- A held thumb is a running gesture, not a settled layout: whatever a scroll area wants to do per frame
    -- reads this and waits, rather than repainting the rows the drag is carrying.
    sf.wpeScrolling = true
    s.grabY = select(2, GetCursorPosition()) / UIParent:GetEffectiveScale()
    s.grabScroll = sf:GetVerticalScroll() or 0
    s:SetScript("OnUpdate", function(t)
      local y = select(2, GetCursorPosition()) / UIParent:GetEffectiveScale()
      local travel = sf:GetHeight() - t:GetHeight()
      if travel <= 0 then return end
      scrollTo(t.grabScroll + (t.grabY - y) * span() / travel)
    end)
    tex:SetVertexColor(Theme:C("accent"))
  end)
  thumb:SetScript("OnMouseUp", function(s)
    s:SetScript("OnUpdate", nil)
    sf.wpeScrolling = nil
    -- The drag's last answer was measured against where the child stood mid-gesture: drop it, so the next
    -- scroll measures the settled page instead of reusing a stale offset.
    ns.SnapScrollForget(sf)
    if sf.ScrollSettled then sf:ScrollSettled() end
    tex:SetVertexColor(Theme:C("faint"))
  end)
  thumb:SetScript("OnEnter", function() tex:SetVertexColor(Theme:C("dim")) end)
  thumb:SetScript("OnLeave", function(s)
    if not s:GetScript("OnUpdate") then tex:SetVertexColor(Theme:C("faint")) end
  end)
end

-- side-fit:begin
-- Where a side panel stands, as arithmetic only: the rect a panel of `w` x `h`
-- takes beside the window rect `win` on one side, whether that rect is apart from the other panel's rect,
-- and which of the four answers is taken -- the wanted side, the flipped side, over `other`, under it.
-- `side` is "left"/"right" (which edge of the window the panel shares), `align` "top"/"bottom".
local PANEL_GAP = 6

local function sideRect(win, side, align, w, h, gap)
  local l = (side == "left") and (win.l - gap - w) or (win.r + gap)
  local t = (align == "bottom") and (win.b + h) or win.t
  return { l = l, r = l + w, t = t, b = t - h }
end

local function apart(a, b)
  return a.r <= b.l or b.r <= a.l or a.t <= b.b or b.t <= a.b
end

local function onScreen(r, sw, sh)
  return r.l >= 0 and r.r <= sw and r.b >= 0 and r.t <= sh
end

-- The wanted side if it is free, else the other one, else over the other panel, else under it. Free
-- means two things at once: wholly on the screen (a side that hangs off the edge would be pushed back
-- onto the window by the clamp) and clear of the panel already standing there. A stacked answer also
-- names the edge the two panels share -- "right" when the other one stands left of the window, "left"
-- when it stands right -- so the pair reads as one column beside the window.
function ns.SideFit(win, side, align, w, h, other, sw, sh, gap)
  gap = gap or PANEL_GAP
  local flip = (side == "left") and "right" or "left"
  local function free(s)
    local r = sideRect(win, s, align, w, h, gap)
    return onScreen(r, sw, sh) and not (other and not apart(r, other))
  end
  if free(side) then return side, align end
  if free(flip) then return flip, align end
  if other then
    -- Stacked in the other panel's column, sharing the edge that faces the window. Two panels of
    -- different widths lined up by their far edge leave the narrower one stranded out in the empty
    -- screen -- the character picker standing a whole panel's width away from the window it belongs to --
    -- so the near edge is the one they have in common.
    -- The flank the pair is standing on says which edge faces the window: a left-side panel keeps its
    -- right edge, a right-side one its left. The other panel's own x cannot say it -- with a window that
    -- spans the screen there is no "left of the window" to measure.
    local share = (side == "left") and "right" or "left"
    local l = (share == "right") and (other.r - w) or other.l
    local over  = { l = l, r = l + w, t = other.t + gap + h, b = other.t + gap }
    local under = { l = l, r = l + w, t = other.b - gap,     b = other.b - gap - h }
    local up, down = onScreen(over, sw, sh), onScreen(under, sw, sh)
    -- The roomier half wins: a panel goes where the window is not already crowding the screen's edge.
    if up and (not down or other.t >= sh - other.b) then return "above", align, share end
    if down then return "below", align, share end
    if up then return "above", align, share end
  end
  -- A window wider than both margins leaves nowhere to stand: the wanted side, and the screen clamp is
  -- the last word. Nothing else can be done without closing one of the two panels.
  return side, align
end
-- side-fit:end

-- Places `panel` by the answer above and returns which answer it took. Both pickers go through this, so
-- whichever is placed last is the one that steps aside: two panels cannot be left standing on one another
-- however the window is dragged, resized, or re-scaled by a density step.
function ns.SidePlace(panel, win, side, align, other, gap)
  if not (panel and win and win.GetLeft) then return nil end
  local wl, wr, wt, wb = win:GetLeft(), win:GetRight(), win:GetTop(), win:GetBottom()
  local pw, ph = panel:GetWidth(), panel:GetHeight()
  if not (wl and wr and wt and wb and pw and ph) then return nil end
  local orc
  if other and other.IsShown and other:IsShown() then
    local l, r, t, b = other:GetLeft(), other:GetRight(), other:GetTop(), other:GetBottom()
    if l and r and t and b then orc = { l = l, r = r, t = t, b = b } end
  end
  local sw = (UIParent and UIParent:GetWidth()) or 0
  local sh = (UIParent and UIParent:GetHeight()) or 0
  local place, useAlign, share = ns.SideFit({ l = wl, r = wr, t = wt, b = wb }, side or "left", align or "top",
                                            pw, ph, orc, sw, sh, gap)
  panel:ClearAllPoints()
  -- A stacked panel shares the other's window-facing edge, the same edge SideFit measured with.
  local nearRight = (share == "right")
  if place == "above" then
    if nearRight then panel:SetPoint("BOTTOMRIGHT", other, "TOPRIGHT", 0, PANEL_GAP)
    else panel:SetPoint("BOTTOMLEFT", other, "TOPLEFT", 0, PANEL_GAP) end
  elseif place == "below" then
    if nearRight then panel:SetPoint("TOPRIGHT", other, "BOTTOMRIGHT", 0, -PANEL_GAP)
    else panel:SetPoint("TOPLEFT", other, "BOTTOMLEFT", 0, -PANEL_GAP) end
  elseif place == "left" then
    if useAlign == "bottom" then panel:SetPoint("BOTTOMRIGHT", win, "BOTTOMLEFT", -PANEL_GAP, 0)
    else panel:SetPoint("TOPRIGHT", win, "TOPLEFT", -PANEL_GAP, 0) end
  else
    if useAlign == "bottom" then panel:SetPoint("BOTTOMLEFT", win, "BOTTOMRIGHT", PANEL_GAP, 0)
    else panel:SetPoint("TOPLEFT", win, "TOPRIGHT", PANEL_GAP, 0) end
  end
  return place
end

local function barField(bar, apply)
  local e = CreateFrame("EditBox", nil, bar, "BackdropTemplate")
  ns.SnapBox(e, 40, 16)
  ns.PixelBackdrop(e)
  ns.SetBg(e, Theme:C("slot"))
  ns.SetEdge(e, Theme:C("stroke"))
  e:SetFontObject(ns.Fonts:Object(11, ns.OutlineFlags()))
  e:SetTextColor(Theme:C("text"))
  e:SetJustifyH("CENTER")
  e:SetAutoFocus(false)
  e:SetMaxLetters(6)
  Theme:Track(e, function(s)
    ns.SetBg(s, Theme:C("slot"))
    ns.SetEdge(s, Theme:C(s:HasFocus() and "accent" or "stroke"))
    s:SetTextColor(Theme:C("text"))
  end)
  e:SetScript("OnEditFocusGained", function(s) ns.SetEdge(s, Theme:C("accent")) end)
  e:SetScript("OnEditFocusLost", function(s)
    ns.SetEdge(s, Theme:C("stroke"))
    apply(tonumber(s:GetText()))
  end)
  e:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
  e:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
  return e
end

-- A window is stored as the corner it hangs from plus the offset of that corner from the
-- same corner of the screen. The corner is what decides which way the window grows when its
-- contents change, so it is picked and never guessed: every move re-anchors on the rectangle
-- the window already occupies and leaves the corner alone. Only a record that carries no
-- usable corner falls back to the half of the screen the window is standing on.
function ns.CornerOk(a)
  if a == "CENTER" or a == "TOPLEFT" or a == "TOPRIGHT" or a == "BOTTOMLEFT"
     or a == "BOTTOMRIGHT" then return a end
end

local function cornerOffsets(angle, l, b, w, h, sw, sh)
  if angle == "TOPLEFT" then return l, b + h - sh end
  if angle == "TOPRIGHT" then return l + w - sw, b + h - sh end
  if angle == "BOTTOMRIGHT" then return l + w - sw, b end
  if angle == "CENTER" then return l + w * 0.5 - sw * 0.5, b + h * 0.5 - sh * 0.5 end
  return l, b
end

-- The spot a record describes, as the one string the two halves of placement compare: PlaceWindow applies a
-- record and keeps this on the frame so a pass asking for the spot the window already stands on costs nothing,
-- and PlaceRect writes a record and keeps the same string, because a window the player just dragged *is*
-- standing on the spot that record now holds. The two used to be written under different field names, so a drag
-- left PlaceWindow believing the spot from login was still applied -- and a reset, or another profile asking for
-- that same spot, was told the window was already there and never moved it.
local function placeSig(dbKey, angle, rp, x, y)
  return ("%s|%s|%s|%s|%s|%.1f|%.1f"):format(dbKey or "", angle or "", rp or "",
    tostring(x), tostring(y), UIParent:GetWidth(), UIParent:GetHeight())
end

-- The rectangle a record describes, for a window that cannot be measured where it stands:
-- the pocket is usually closed when its corner is changed, and a closed frame has no rect.
local function recordRect(frame, rec, sw, sh)
  if not (frame and rec) then return nil end
  local w, h = frame:GetWidth() or 0, frame:GetHeight() or 0
  local x, y = tonumber(rec.x) or 0, tonumber(rec.y) or 0
  local a = ns.CornerOk(rec.p) or "CENTER"
  if a == "TOPLEFT" then return x, sh - h + y end
  if a == "TOPRIGHT" then return sw - w + x, sh - h + y end
  if a == "BOTTOMRIGHT" then return sw - w + x, y end
  if a == "CENTER" then return sw * 0.5 - w * 0.5 + x, sh * 0.5 - h * 0.5 + y end
  return x, y
end

function ns.PlaceRect(frame, dbKey, angle, l, b, fallback)
  if not (frame and l and b) then return end
  local sw, sh = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
  if sw <= 0 or sh <= 0 then return end
  local rec = WarpeeDB and WarpeeDB[dbKey]
  local w, h = frame:GetWidth() or 0, frame:GetHeight() or 0
  angle = ns.CornerOk(angle) or (rec and ns.CornerOk(rec.p)) or ns.CornerOk(fallback)
  if not angle then angle = (l + w * 0.5) > sw * 0.5 and "BOTTOMRIGHT" or "BOTTOMLEFT" end
  -- The rectangle is put on the pixel grid once, here, and the anchor is then set from the numbers that describe
  -- that rectangle. Snapping the *offset* instead measures the grid from the corner the window hangs on, and the
  -- screen's far edge is not a whole number of pixels at every ui scale -- at 0.64 on a 1080 tall screen the
  -- height is 1518.75 of them -- so a window hanging from the top sat on a grid a fraction of a pixel away from
  -- one hanging from the bottom. The same y was then two different places: the bank landed on 124 and the bags
  -- on 126, and every nudge of one point from the rounded number fell back onto the pixel it started from.
  l, b = ns.SnapValue(frame, l), ns.SnapValue(frame, b)
  local x, y = cornerOffsets(angle, l, b, w, h, sw, sh)
  -- A rectangle the window already stands on is not applied again. Clearing and setting the points makes the
  -- client resolve every anchor under the window once more, and that is the expensive part of a Show: a Show
  -- with nothing to re-anchor is cheap, the same Show after a placement is not (see PlaceWindow), and a window
  -- anchored by its right edge derives its left edge -- the edge every cell and
  -- every caption starts from -- out of that subtraction. The screen's far edge is not a whole number of
  -- pixels at a fractional ui scale, so the offset the same rectangle asks for is never bit-identical to the
  -- one it carries and the re-place ran on every pass: that is the reported one-pixel step of the labels, and
  -- it was seen in the two right-hand corners only. The record is the spot last applied, with the screen it
  -- was measured on. Answers false when it left the window where it stood.
  local sig = ("%s|%.2f|%.2f|%.3f|%.3f"):format(angle, x, y, sw, sh)
  local anchored = not frame.GetNumPoints or frame:GetNumPoints() > 0
  if frame.wpeRectSig == sig and anchored then return false end
  frame.wpeRectSig = sig
  frame:ClearAllPoints()
  frame:SetPoint(angle, UIParent, angle, x, y)
  ns.AlignToScreen(frame)
  local _, _, _, rx, ry = frame:GetPoint()
  -- Layout also calls this after a resize, and the window is still standing where the
  -- previous profile left it at that point. Saving that would overwrite the position the
  -- profile switch has just loaded, before ApplyAll gets to place the window. The offsets
  -- are read back after the clamp and the sub-pixel pass, so what is stored is the
  -- rectangle that is on screen rather than the one that was asked for.
  if WarpeeDB and not ns.Applying then
    -- The dock of a pocket (see PocketDockPlace) rides along with the corner it was filed under: writing the
    -- rectangle must not throw away what the pair of windows is, or every re-place would erase the very
    -- memory it was placed from.
    local prev = WarpeeDB[dbKey]
    local dock = (dbKey == "pocketPos" and prev and prev.dock) or nil
    WarpeeDB[dbKey] = { p = angle, rp = angle, x = rx or x, y = ry or y, dock = dock }
    -- The frame stands on the spot this record now names, so the placement cache is told as much: a later
    -- PlaceWindow asking for that same spot has nothing to do, and one asking for any other -- a reset, a
    -- profile, a corner pick -- finds the cache stale and moves the window.
    frame.wpePlaceSig = placeSig(dbKey, angle, angle, rx or x, ry or y)
  end
  if frame.wpeBar then frame.wpeBar:Refresh() end
  ns.SnapWindowSoon(frame)
end

-- The record a window standing on `l, b` would be filed under, under the corner it already
-- carries. Profiles read a live rectangle through this for a window nothing has saved yet,
-- and a corner written here is one the window keeps.
function ns.RectRecord(frame, dbKey, l, b)
  if not (frame and l and b) then return nil end
  local sw, sh = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
  if sw <= 0 or sh <= 0 then return nil end
  local rec = WarpeeDB and WarpeeDB[dbKey]
  local angle = ns.CornerOk(rec and rec.p) or "BOTTOMLEFT"
  -- The rectangle is put on the grid the way PlaceRect puts it (there, and not by snapping the offset), so a
  -- profile is written from the same numbers the window is placed with and reads back onto the pixel it left.
  l, b = ns.SnapValue(frame, l), ns.SnapValue(frame, b)
  local x, y = cornerOffsets(angle, l, b, frame:GetWidth() or 0, frame:GetHeight() or 0, sw, sh)
  return { p = angle, rp = angle, x = x, y = y }
end

function ns.Rebase(frame, dbKey, fallback)
  if not frame then return end
  local l, b = frame:GetLeft(), frame:GetBottom()
  if not (l and b) then return end
  -- Rebase is called from every layout pass, and the rectangle it works out is read off the window itself,
  -- so on a pass that changed nothing it is the one the window already stands on: PlaceRect then leaves it
  -- alone and there is nothing for a profile to be told about. A pass that really moved it still goes through.
  if ns.PlaceRect(frame, dbKey, nil, ns.SnapValue(frame, l), ns.SnapValue(frame, b), fallback) == false then return end
  if ns.Profiles and ns.Profiles.SyncActive then ns.Profiles:SyncActive() end
end

-- ── A window with more in it than the screen can hold ────────────────────────────────────────────────
-- A full vault opened up in categories is taller than any monitor: the window grew to its content and took
-- its own header -- the drag bar, the tabs, the search box -- off the top edge with it, where nothing can be
-- reached. So a window stops at a share of the screen and what does not fit scrolls inside it. A share and
-- not the whole screen, because a window pressed against both edges has no room left for the window behind
-- it and nowhere left to be grabbed.
--
-- The share is the one number to turn. Nothing here touches the cells: they are as large as the profile says,
-- and a window that fits shows no bar at all -- exactly the picture it showed before.
local SCROLL_SHARE = 0.78
local SCROLL_MARGIN = 10
local BAR_W = 4

-- The screen in the frame's own units: every size in these windows is the frame's, and UIParent's rectangle
-- is the screen only at the scale the frame carries.
function ns.ScreenUnits(frame)
  local su = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
  local sf = (frame and frame.GetEffectiveScale and frame:GetEffectiveScale()) or su
  if not su or su <= 0 then su = 1 end
  if not sf or sf <= 0 then sf = su end
  local k = su / sf
  local sw = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 0
  local sh = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 0
  return sw * k, sh * k, k
end

-- The height a window may take: its share of the screen, and never more than the screen leaves with a margin
-- on both sides. A window that wants less keeps what it wants.
function ns.CapHeight(frame, h)
  local _, sh = ns.ScreenUnits(frame)
  if not sh or sh <= 0 then return h end
  return math.min(h, math.min(sh * SCROLL_SHARE, sh - SCROLL_MARGIN * 2))
end

local function scrollBarThumb(host, y)
  local bar = host.bar
  if not (bar and bar.thumb) then return end
  local viewH, contentH, max = host.viewH or 0, host.contentH or 0, host.max or 0
  if viewH <= 0 or max <= 0 then return end
  local th = math.floor(viewH * viewH / math.max(viewH, contentH) + 0.5)
  if th < 20 then th = 20 end
  if th > viewH then th = viewH end
  local span = math.max(0, viewH - th)
  local t = math.max(0, math.min(1, (y or 0) / max))
  bar.thumb:SetHeight(th)
  bar.thumb:ClearAllPoints()
  ns.SnapPoint(bar.thumb, "TOP", bar, "TOP", 0, -math.floor(span * t + 0.5))
end

function ns.ScrollTo(frame, y, snap)
  local host = frame and frame.wpeScroll
  if not (host and host.SetVerticalScroll) then return end
  local step = host.step or 0
  y = tonumber(y) or 0
  if snap and step > 0 then y = math.floor(y / step + 0.5) * step end
  y = math.max(0, math.min(y, host.max or 0))
  -- The offset is put on the pixel grid, which is what the settings' own lists have always done (see
  -- ScrollPixels). Every cell is placed at a whole-pixel offset from the content, so an offset between two
  -- pixels smears the borders of all of them -- a square 1 point on one side and 2 on the other, or 1 and 0 --
  -- and the end of the list is where it showed worst: the clamp lands on a fractional maximum. A wheel tick
  -- already lands on a whole row, so this is a no-op for it; a drag of the bar is what it fixes.
  y = ns.PixelFloor(frame, y)
  -- The offset is kept here rather than read back: this client drops what a scroll frame is holding when its
  -- points move, and they move on every layout -- a deposit would otherwise put the grid back at its top.
  host.y = y
  host:SetVerticalScroll(y)
  scrollBarThumb(host, y)
end

-- A wheel tick moves three rows and lands on a row edge: half an icon hanging at the top of the viewport reads
-- as a mistake rather than as a position.
function ns.ScrollBy(frame, d)
  local host = frame and frame.wpeScroll
  if not host then return end
  ns.ScrollTo(frame, (host.y or 0) + (d or 0) * (host.step or 20), true)
end

-- The viewport and its bar, built once per window. An old client, or a frame that has no scroll API, gets nil
-- and the caller keeps the old shape (the content placed directly), so nothing here is load-bearing for a
-- window that fits.
function ns.ScrollView(frame, content, step)
  local host = frame and frame.wpeScroll
  if not host then
    if not (frame and content and CreateFrame) then return nil end
    local ok, made = pcall(CreateFrame, "ScrollFrame", nil, frame)
    if not ok or not made then return nil end
    if not (made.SetScrollChild and made.SetVerticalScroll and made.GetVerticalScroll) then return nil end
    host = made
    host.wpePixelSkip = true
    frame.wpeScroll = host
    if host.EnableMouseWheel then
      host:EnableMouseWheel(true)
      host:SetScript("OnMouseWheel", function(_, d) ns.ScrollBy(frame, -d) end)
    end
    -- The wheel is taken by the window as well as by the viewport: over a cell it bubbles up to the viewport,
    -- but over the header, the tabs or the footer it would otherwise do nothing at all.
    if frame.EnableMouseWheel then
      frame:EnableMouseWheel(true)
      if not (frame.GetScript and frame:GetScript("OnMouseWheel")) then
        frame:SetScript("OnMouseWheel", function(_, d) ns.ScrollBy(frame, -d) end)
      end
    end
    local bar = CreateFrame("Frame", nil, frame)
    bar.wpePixelSkip = true
    bar:SetFrameLevel((frame.GetFrameLevel and frame:GetFrameLevel() or 0) + 40)
    if bar.EnableMouse then bar:EnableMouse(true) end
    bar.track = bar:CreateTexture(nil, "ARTWORK")
    bar.track:SetAllPoints()
    if bar.track.SetColorTexture then bar.track:SetColorTexture(1, 1, 1, 0.05) end
    bar.thumb = bar:CreateTexture(nil, "OVERLAY")
    bar.thumb:SetWidth(BAR_W)
    if bar.thumb.SetColorTexture then bar.thumb:SetColorTexture(1, 1, 1, 0.3) end
    bar:Hide()
    -- A thumb follows the cursor as a whole share of the distance it is dragged, in the window's own units.
    if bar.SetScript and GetCursorPosition then
      bar:SetScript("OnMouseDown", function(s)
        if not s.SetScript then return end
        s:SetScript("OnUpdate", function(self)
          local h = frame.wpeScroll
          if not h then return end
          local _, cy = GetCursorPosition()
          cy = cy / ((self.GetEffectiveScale and self:GetEffectiveScale()) or 1)
          local top = self.GetTop and self:GetTop() or 0
          local th = self.thumb:GetHeight() or 20
          local span = math.max(1, (h.viewH or 1) - th)
          local t = ((top - cy) - th * 0.5) / span
          ns.ScrollTo(frame, t * math.max(0, (h.contentH or 1) - (h.viewH or 1)))
        end)
      end)
      bar:SetScript("OnMouseUp", function(s) s:SetScript("OnUpdate", nil) end)
    end
    host.bar = bar
    -- An opened window starts at its top, whatever it was scrolled to when it was shut.
    if frame.HookScript then
      frame:HookScript("OnShow", function() ns.ScrollTo(frame, 0) end)
    end
  end
  host.step = step or host.step
  if host.content ~= content then
    host.content = content
    content:SetParent(host)
    content:ClearAllPoints()
    content:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    host:SetScrollChild(content)
    content:Show()
  end
  return host
end

-- Put the viewport where the content used to stand, size the content to all of it and the viewport to the part
-- that fits, and show the bar only when there is something left over. Returns the visible height.
function ns.ScrollLayout(frame, content, x, y, w, viewH, contentH, step)
  if not (frame and content) then return viewH end
  viewH = math.max(1, viewH or 1)
  contentH = math.max(viewH, contentH or viewH)
  -- A scroll child swapped in while the viewport is already on screen leaves the client's clip region on the
  -- old child's rectangle: after a round trip the bank's grid was clipped to the warband's narrower window,
  -- and the last section's 1px border fell outside it. The swap forgets the layout signature, and the
  -- viewport is hidden across the swap and the geometry write and shown once the new rectangle is in place,
  -- which is what makes the client rebuild the clip. A pass with the same content at the same rectangle is
  -- left alone, so ordinary relayouts do not blink.
  local prev = frame and frame.wpeScroll
  local swapped = (not prev) or (prev.content ~= content)
  local host = ns.ScrollView(frame, content, step)
  if host and swapped then
    host:Hide()
    host.wpeLayoutSig = nil
  end
  -- Everything this window draws -- every cell, every caption -- is a child of the content frame, and a point
  -- or a size written to it makes the client resolve that whole subtree again. On a window that grows from its
  -- right edge the content's own left edge comes out of that resolve, a fraction of a pixel off at a ui scale
  -- that is not a whole number of pixels per point, and the glyph runs are laid out again from it: that is the
  -- reported one-pixel step, and it was seen in the two right-hand corners only. This pass runs on every
  -- layout, so the same numbers are not written twice; the signature is over the numbers themselves, so a pass
  -- that changed anything still writes them.
  local sig = ("%.4f|%.4f|%.4f|%.4f|%.4f"):format(x, y, w, viewH, contentH)
  if not host then
    if content.wpeLayoutSig ~= sig then
      content.wpeLayoutSig = sig
      content:ClearAllPoints()
      ns.SnapPoint(content, "TOPLEFT", frame, "TOPLEFT", x, y)
      ns.SnapSize(content, w, contentH)
    end
    return viewH
  end
  if host.wpeLayoutSig ~= sig then
    host.wpeLayoutSig = sig
    ns.SnapPoint(host, "TOPLEFT", frame, "TOPLEFT", x, y)
    ns.SnapSize(host, w, viewH)
    ns.SnapSize(content, w, contentH)
    -- A range calculated before pixel snapping can stop one pixel short of the last slot's border.
    viewH, contentH = host:GetHeight(), content:GetHeight()
    host.viewH, host.contentH = viewH, contentH
    host.max = math.max(0, contentH - viewH)
    if host.bar and host.max > 0 then
      host.bar:ClearAllPoints()
      ns.SnapPoint(host.bar, "TOPRIGHT", frame, "TOPRIGHT", -3, y)
      ns.SnapSize(host.bar, BAR_W, viewH)
    end
  else
    -- Nothing was written, so the rectangle the last pass measured is still the one on screen.
    viewH, contentH = host.viewH or viewH, host.contentH or contentH
    host.max = math.max(0, contentH - viewH)
  end
  host:Show()
  if host.bar then
    if host.max > 0 then host.bar:Show() else host.bar:Hide() end
  end
  ns.ScrollTo(frame, host.y or 0)
  return viewH
end

-- Growing is anchored on one corner, so a window left high on the screen used to push its own header off the
-- top: the cap made that shorter, not impossible. The rectangle is moved back inside the screen and written
-- down the way any other placement is -- a spot the window cannot stand at is not a spot worth remembering.
function ns.FitOnScreen(frame, dbKey, extraTop, extraRight)
  if not (frame and frame.GetLeft and frame.GetBottom and UIParent) then return false end
  local _, _, k = ns.ScreenUnits(frame)
  local sw, sh = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
  if sw <= 0 or sh <= 0 or not k or k <= 0 then return false end
  local l, b = frame:GetLeft(), frame:GetBottom()
  local w, h = (frame:GetWidth() or 0) / k, (frame:GetHeight() or 0) / k
  if not (l and b) or w <= 0 or h <= 0 then return false end
  local m = SCROLL_MARGIN
  -- A window can have something hanging off it -- the bank's strip of tabs stands above its top edge -- and that
  -- part of the footprint has to stay on screen too, so the room it takes is taken off the screen's own edges.
  local et = extraTop or 0
  local er = extraRight or 0
  local nl = math.max(m, math.min(l, sw - m - w - er))
  local nb = math.max(m, math.min(b, sh - m - h - et))
  if math.abs(nl - l) < 0.5 and math.abs(nb - b) < 0.5 then return false end
  ns.PlaceRect(frame, dbKey, nil, nl, nb)
  return true
end

-- Changing the corner is a statement about growth, not about position: the window stays on
-- the rectangle it holds and only the numbers that describe it are rewritten.
function ns.SetAngle(frame, dbKey, angle)
  if not (frame and ns.CornerOk(angle)) then return end
  if ns.Applying then return end
  if not (WarpeeDB and WarpeeDB[dbKey]) then return end
  local sw, sh = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
  if sw <= 0 or sh <= 0 then return end
  local l, b = frame:GetLeft(), frame:GetBottom()
  if not (l and b) then l, b = recordRect(frame, WarpeeDB[dbKey], sw, sh) end
  if not (l and b) then return end
  ns.PlaceRect(frame, dbKey, angle, l, b)
  if ns.Options and ns.Options.RefreshSoon then ns.Options:RefreshSoon() end
  if ns.Profiles and ns.Profiles.SyncActive then ns.Profiles:SyncActive() end
end

function ns.PlaceWindow(frame, dbKey, def)
  local p = WarpeeDB and WarpeeDB[dbKey]
  local stored = p and ns.CornerOk(p.p)
  local rec = stored and p or def
  local angle = rec and ns.CornerOk(rec.p)
  local rp = angle and (ns.CornerOk(rec.rp) or angle)
  local x, y = (rec and rec.x) or 0, (rec and rec.y) or 0
  -- Putting a window back in place clears its anchors and sets them again, and the client answers that by
  -- resolving every anchor under it on the next Show. On the bag window that is thousands of regions, and the
  -- Show after a placement is the expensive one. So the
  -- placement only runs when the spot it would apply is not the one the window already has -- the record it
  -- last applied is kept on the frame, with the screen size beside it, since a resolution change moves every
  -- window. A drag writes the new spot to the record and the frame is already there, which costs one placement
  -- the next time and none after it.
  local sig = placeSig(dbKey, angle, rp, x, y)
  -- A frame that has no anchors is not standing at that spot, whatever the record says: a caller that
  -- cleared its points and asked again (the pocket does, on every open) would otherwise be told the window
  -- was already placed and left with nothing to place it with. The gap between the two is a window that
  -- reports itself shown and is nowhere on the screen.
  local anchored = not frame.GetNumPoints or frame:GetNumPoints() > 0
  if frame.wpePlaceSig == sig and not frame.wpeMoving and anchored then return end
  frame.wpePlaceSig = sig
  frame:ClearAllPoints()
  if angle then
    -- The offsets are the ones PlaceRect wrote down, and they describe a rectangle already on the grid (see the
    -- note there): snapping them again here would measure the grid from this window's corner instead and move the
    -- window by a fraction of a pixel on every open, which is the half of the same bug that outlived a reload.
    frame:SetPoint(angle, UIParent, rp, x, y)
  else
    frame:SetPoint("CENTER")
  end
  ns.AlignToScreen(frame)
  if frame.wpeBar then frame.wpeBar:Refresh() end
end

function ns.CreateMoveBar(frame, dbKey)
  if frame.wpeBar then return frame.wpeBar end
  local bar = CreateFrame("Frame", nil, frame)
  bar:SetHeight(16)
  bar:SetPoint("BOTTOM", frame, "BOTTOM", 0, 6 + Theme:ContentPad("bottom"))
  bar:SetFrameLevel(frame:GetFrameLevel() + 20)
  bar.key = dbKey

  local xl = Theme:Label(bar, 11, "dim")
  xl:SetPoint("LEFT", 1, 0)
  xl:SetText("X")
  bar.xLabel = xl
  local xf = barField(bar, function(v) ns.MoveWindowTo(frame, dbKey, v, nil) end)
  xf:SetPoint("LEFT", xl, "RIGHT", 4, 0)
  bar.xField = xf
  local xm = barArrow(bar, "left", function(step) ns.NudgeWindow(frame, dbKey, -step, 0) end)
  xm:SetPoint("LEFT", xf, "RIGHT", 2, 0)
  local xp = barArrow(bar, "right", function(step) ns.NudgeWindow(frame, dbKey, step, 0) end)
  xp:SetPoint("LEFT", xm, "RIGHT", 0, 0)

  local yl = Theme:Label(bar, 11, "dim")
  yl:SetPoint("LEFT", xp, "RIGHT", 10, 0)
  yl:SetText("Y")
  bar.yLabel = yl
  local yf = barField(bar, function(v) ns.MoveWindowTo(frame, dbKey, nil, v) end)
  yf:SetPoint("LEFT", yl, "RIGHT", 4, 0)
  bar.yField = yf
  local ym = barArrow(bar, "down", function(step) ns.NudgeWindow(frame, dbKey, 0, -step) end)
  ym:SetPoint("LEFT", yf, "RIGHT", 2, 0)
  local yp = barArrow(bar, "up", function(step) ns.NudgeWindow(frame, dbKey, 0, step) end)
  yp:SetPoint("LEFT", ym, "RIGHT", 0, 0)
  bar:SetWidth(176)

  bar.Refresh = function(s)
    local l, b = frame:GetLeft(), frame:GetBottom()
    if not (l and b) then return end
    if not s.xField:HasFocus() then s.xField:SetText(tostring(math.floor(l + 0.5))) end
    if not s.yField:HasFocus() then s.yField:SetText(tostring(math.floor(b + 0.5))) end
  end

  bar.Fonts = function(s, path, size)
    size = math.max(8, size or 11)
    local key = path .. ":" .. size
    -- Only when the face or the size moves: SetFont re-lays the text out on every call, and a
    -- relayout that changes neither would pay for it on each pass.
    if s.wpeFace ~= key then
      s.wpeFace = key
      -- Both halves take the file, not a font object, for the reason the header glyphs do: a
      -- string riding an object draws the face that object held when its text was written.
      s.xLabel:SetFont(path, size, ns.OutlineFlags())
      s.yLabel:SetFont(path, size, ns.OutlineFlags())
      s.xField:SetFont(path, size, ns.OutlineFlags())
      s.yField:SetFont(path, size, ns.OutlineFlags())
    end
    s:Refresh()
  end

  bar.Size = function(s, h)
    h = math.max(12, h or 16)
    s:ClearAllPoints()
    s:SetPoint("BOTTOM", frame, "BOTTOM", 0, 6 + Theme:ContentPad("bottom"))
    s:SetHeight(h)
    for _, b in ipairs({ xm, xp, ym, yp }) do ns.SizeArrow(b, h) end
    local fw = math.floor(h * 2.5 + 0.5)
    ns.SnapBox(xf, fw, h)
    ns.SnapBox(yf, fw, h)
    s:SetWidth(ns.SnapValue(s, fw * 2 + h * 4 + 32))
  end

  bar:SetShown(ns.MoveBarsVisible())
  frame.wpeBar = bar
  moveBars[#moveBars + 1] = bar
  return bar
end

function ns.ApplyWindowLock()
  local show = ns.MoveBarsVisible()
  for _, bar in ipairs(moveBars) do
    bar:SetShown(show)
    if show then bar:Refresh() end
  end
end

-- An edit box does not take a new face while it lives. The file reaches GetFont and the pixels
-- stay as they were: writing the values again does not move them, and neither does a size the
-- box has already drawn. What draws the new face is a box built after the change, which is why
-- a reload put the digits right and why the bank's bar, built on its first open, was never the
-- one complained about. The bars are therefore built again on a face change, by the same code
-- that built them the first time. Only the face is compared, so a relayout or a theme change
-- leaves them alone, and a font picked a handful of times a session costs a handful of bars.
function ns.RebuildMoveBars()
  if #moveBars == 0 then return end
  local old = moveBars
  moveBars = {}
  for _, bar in ipairs(old) do
    local parent, key = bar:GetParent(), bar.key
    bar:Hide()
    if parent and key then
      parent.wpeBar = nil
      ns.CreateMoveBar(parent, key)
    end
  end
end

function ns.RefreshMoveBars()
  local path = ns.Fonts and ns.Fonts:Current()
  if not path then return end
  if barFace and barFace ~= path then ns.RebuildMoveBars() end
  barFace = path
  for _, bar in ipairs(moveBars) do
    local size
    if bar.key == "bankPos" and ns.Bank and ns.Bank.CellSize then
      size = ns.Bank:CellSize()
    elseif ns.Bags then
      size = ns.Bags.iconSize
    end
    local d = ns.Density(size)
    bar:Fonts(path, d.font - 4)
    bar:Size(d.moveH)
  end
end

-- The pocket is nudged far more often than it is typed at, and its window can be too narrow
-- for the band the other two carry. Labels and fields come to about 185px, and a pocket four
-- columns wide is 180 at factory sizes and 132 at the smallest icon, so the numbers would
-- hang off both edges. Four arrows come to 70 and fit any width, and the coordinates live in
-- the settings instead. Nothing here follows the global lock: the pocket decides that itself.
function ns.CreateNudgeRow(frame, dbKey)
  if frame.wpeNudge then return frame.wpeNudge end
  local row = CreateFrame("Frame", nil, frame)
  row:SetPoint("BOTTOM", frame, "BOTTOM", 0, 6 + Theme:ContentPad("bottom"))
  row:SetFrameLevel(frame:GetFrameLevel() + 20)
  row:SetHeight(16)
  row:SetWidth(70)
  row.wpeArrows = {}

  local prev
  for _, spec in ipairs({ { "left", -1, 0 }, { "right", 1, 0 },
                           { "down", 0, -1 }, { "up", 0, 1 } }) do
    local dir, dx, dy = spec[1], spec[2], spec[3]
    local b = barArrow(row, dir, function(step)
      ns.NudgeWindow(frame, dbKey, dx * step, dy * step)
    end)
    row.wpeArrows[#row.wpeArrows + 1] = b
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 2, 0) else b:SetPoint("LEFT", 0, 0) end
    prev = b
  end
  row.Size = function(s, px)
    px = math.max(12, px or 16)
    s:ClearAllPoints()
    s:SetPoint("BOTTOM", frame, "BOTTOM", 0, 6 + Theme:ContentPad("bottom"))
    for _, b in ipairs(s.wpeArrows or {}) do ns.SizeArrow(b, px) end
    s:SetHeight(px)
    s:SetWidth(px * 4 + 6)
  end
  frame.wpeNudge = row
  return row
end

-- The seam is the gap two windows hold when they stand against each other. It is measured
-- between rectangles, so the art that hangs past a rectangle is not part of it; the number
-- below is what is left over after both skins have had their overhang, and is the one knob
-- to turn if the gap reads wrong on a theme. Recognition is a window around it, wide enough
-- to catch a window dropped by hand and narrow enough to leave alone one parked well away.
ns.SEAM_GAP = 4
local SEAM_TOL = 14
local seamBusy = false

-- Stacked windows on a skinned theme need a little more air than side-by-side ones: the Blizzard rim is drawn on
-- both the top and the bottom of its frame, so rims facing each other across a gap sized for a flat one-pixel edge
-- read as one window standing on the other. Side by side that same rim reads as a gap, which is why only the
-- vertical stacks get the extra -- six points unless the skin says otherwise.
function ns.SeamGap(frame, side)
  local gap = ns.SEAM_GAP
  if side == "above" or side == "below" then
    local T = ns.Theme
    if T and T.Skinned and T:Skinned() then
      local def = T:SkinDef()
      gap = gap + ((def and (def.seamGap or def.seamOverhang)) or 6)
    end
  end
  return ns.SnapValue(frame, gap)
end

local function seamRect(f)
  if not (f and f:IsShown()) then return nil end
  local l, b = f:GetLeft(), f:GetBottom()
  local w, h = f:GetWidth(), f:GetHeight()
  if not (l and b and w and h) then return nil end
  return l, b, l + w, b + h
end

local function pocketFrame()
  local f = ns.Pocket and ns.Pocket.frame
  if f and f:IsShown() and not f.wpeMoving then return f end
end

-- The only window a pocket may stand against, ride with or be pulled onto: the bags. The bank is not a partner,
-- on purpose. It is opened around a trip to a vault and shut again, its height is the height of whichever tab is
-- picked, and while both were up a pocket near it was clamped onto its edge on every resize and towed along with
-- its drag -- which read as the pocket belonging to the bank after all. A partner is named here once, so the seam
-- and the carry cannot drift apart on it.
local function seamWindow(frame)
  local B = ns.Bags and ns.Bags.frame
  if frame and B and frame == B then return B end
end

function ns.PocketSnapOn()
  return (WarpeeDB == nil) or WarpeeDB.pocketSnap ~= false
end

-- Which side of `mover` the pocket holds a seam on, and which edge of the mover it is lined
-- up with on the other axis. Read before a resize and replayed after it, so a size change
-- repairs a seam that already held instead of inventing one.
local function seamOf(mover, partner)
  if not seamWindow(mover) then return nil end
  local ml, mb, mr, mt = seamRect(mover)
  local pl, pb, pr, pt = seamRect(partner)
  if not (ml and pl) then return nil end
  local gapH = ns.SeamGap(partner, "right")
  local gapV = ns.SeamGap(partner, "above")
  local tolH = gapH + SEAM_TOL
  local tolV = gapV + SEAM_TOL
  local side
  if mt > pb and mb < pt then
    if math.abs(pl - mr - gapH) <= tolH then side = "right"
    elseif math.abs(ml - pr - gapH) <= tolH then side = "left" end
  end
  if not side and mr > pl and ml < pr then
    if math.abs(pb - mt - gapV) <= tolV then side = "above"
    elseif math.abs(mb - pt - gapV) <= tolV then side = "below" end
  end
  if not side then return nil end
  local align
  -- The alignment is read on the other axis than the side: a stack above or below is lined up left, right or
  -- centred horizontally, a pair beside each other top, bottom or centred vertically. Each axis carries its own
  -- tolerance, so a looser vertical gap does not loosen the horizontal one.
  if side == "above" or side == "below" then
    if math.abs(pl - ml) <= tolH then align = "left"
    elseif math.abs(pr - mr) <= tolH then align = "right"
    elseif math.abs(pl + pr - ml - mr) <= tolH then align = "center" end
  else
    if math.abs(pt - mt) <= tolV then align = "top"
    elseif math.abs(pb - mb) <= tolV then align = "bottom"
    elseif math.abs(pt + pb - mt - mb) <= tolV then align = "center" end
  end
  return { side = side, align = align }
end

-- The corner that keeps the pocket on its side of the seam while its own contents change:
-- the edge it shares with the mover stays put, and the pocket grows away from it.
local function seamCorner(rel)
  if rel.side == "right" then return rel.align == "bottom" and "BOTTOMLEFT" or "TOPLEFT" end
  if rel.side == "left" then return rel.align == "bottom" and "BOTTOMRIGHT" or "TOPRIGHT" end
  if rel.side == "above" then return rel.align == "right" and "BOTTOMRIGHT" or "BOTTOMLEFT" end
  return rel.align == "right" and "TOPRIGHT" or "TOPLEFT"
end

local function seamFix(mover, partner, rel, dbKey, fallback)
  local ml, mb, mr, mt = seamRect(mover)
  local pl, pb, pr, pt = seamRect(partner)
  if not (ml and pl) then return false end
  local gap = ns.SeamGap(partner, rel.side)
  local dx, dy = 0, 0
  local vertical = (rel.side == "left" or rel.side == "right")
  if rel.side == "right" then dx = mr + gap - pl
  elseif rel.side == "left" then dx = ml - gap - pr
  elseif rel.side == "above" then dy = mt + gap - pb
  elseif rel.side == "below" then dy = mb - gap - pt
  else return false end
  if vertical then
    if rel.align == "top" then dy = mt - pt
    elseif rel.align == "bottom" then dy = mb - pb
    elseif rel.align == "center" then dy = (mt + mb - pt - pb) * 0.5 end
  else
    if rel.align == "left" then dx = ml - pl
    elseif rel.align == "right" then dx = mr - pr
    elseif rel.align == "center" then dx = (ml + mr - pl - pr) * 0.5 end
  end
  if math.abs(dx) < 0.01 and math.abs(dy) < 0.01 then return false end
  ns.PlaceRect(partner, dbKey, nil, pl + dx, pb + dy, fallback)
  return true
end

-- The pocket rides with the window it belongs beside. Not a seam: the pocket is not aligned, not pulled
-- to the nominal gap and not asked to look docked -- it keeps exactly the offset the player gave it and
-- travels by the same delta the window travelled. Measured from the two rectangles on the way up and
-- replayed on the way down, because after the move the window is elsewhere and there is nothing left to
-- measure against.
local carryFrom, carryTicker

-- The carry has to be seen while it happens. Working the delta out once, on the release, is the same
-- result on paper and a bad one on screen: the window slides and the pocket stands still until it is
-- dropped, then appears somewhere else. So the pocket is walked a frame at a time, by whatever the
-- window moved since the previous frame, and by the time the drag ends it is already there.
local function carryStop()
  carryFrom = nil
  if carryTicker then carryTicker:Hide() end
end

local function carryWalk(c, w)
  local l, b = c.frame:GetLeft(), c.frame:GetBottom()
  if not (l and b) then return end
  local dx, dy = l - c.l, b - c.b
  if math.abs(dx) < 0.001 and math.abs(dy) < 0.001 then return end
  -- The remembered corner moves by the same delta as the pocket, so the next frame measures against
  -- where the window really is rather than against the start of the drag: no drift over a long pull.
  c.l, c.b = l, b
  c.pl, c.pb = c.pl + dx, c.pb + dy
  c.moved = true
  -- Raw point, no record and no snap pass: this runs every frame of the drag, and the saved rectangle
  -- is written once on the release. Snapping here would also make the pocket stutter against the
  -- window on a fractional move.
  w:ClearAllPoints()
  w:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", c.pl, c.pb)
end

local function carryTick()
  local c = carryFrom
  local w = c and ns.Pocket and ns.Pocket.frame
  if not (c and w and w:IsShown() and c.frame.wpeMoving) then carryStop() return end
  carryWalk(c, w)
end

-- How close the pocket stands for the window to tow it. A pocket beside the bags is part of the pair the player
-- arranged on screen, and one parked a screen away is its own HUD: dragging the window must not drag it back
-- across the display by a delta it was never part of. Twenty points covers the seam the snap uses and the air
-- either side of it. Diagonal air is not a seam: a corner-to-corner pair is two windows, not one block.
local CARRY_REACH = 20
local function carryNear(a, w)
  local al, ar, at, ab = a:GetLeft(), a:GetRight(), a:GetTop(), a:GetBottom()
  local wl, wr, wt, wb = w:GetLeft(), w:GetRight(), w:GetTop(), w:GetBottom()
  if not (al and ar and at and ab and wl and wr and wt and wb) then return false end
  local dx = math.max(0, wl - ar, al - wr)
  local dy = math.max(0, wb - at, ab - wt)
  if dx > 0 and dy > 0 then return false end
  return math.max(dx, dy) <= CARRY_REACH
end

function ns.CarryLift(frame)
  carryStop()
  -- Only the bags carry the pocket: a panel, a list dragged past it, or the bank must not take it along.
  if not seamWindow(frame) then return end
  local P = ns.Pocket
  local w = P and P.frame
  if not (w and w:IsShown()) then return end
  -- A pocket hidden by an open list is not carried: it is not on screen, and its corner is corrected on
  -- the way back by the window's own delta.
  -- Standing against the window is the whole condition, and the player owns it twice: the snap switch says
  -- whether the pocket belongs to the window at all, and the distance says whether it still stands there.
  -- A pocket across the display keeps its own corner through a drag, however the switch is set.
  if not ns.PocketSnapOn() then return end
  if not carryNear(w, frame) then return end
  local l, b = frame:GetLeft(), frame:GetBottom()
  local pl, pb = w:GetLeft(), w:GetBottom()
  if not (l and b and pl and pb) then return end
  carryFrom = { frame = frame, l = l, b = b, pl = pl, pb = pb }
  if not carryTicker then
    carryTicker = CreateFrame("Frame")
    carryTicker:Hide()
    carryTicker:SetScript("OnUpdate", carryTick)
  end
  carryTicker:Show()
end

-- The pocket asks the same question on the way back from a list: a pocket parked elsewhere, or with
-- snap off, is not carried then either.
function ns.CarryNear(a, w) return carryNear(a, w) end

function ns.CarrySettle(frame)
  local c = carryFrom
  if not (c and c.frame == frame) then carryStop() return false end
  local w = ns.Pocket and ns.Pocket.frame
  if not (w and w:IsShown()) then carryStop() return false end
  -- One last step, so a move that ends between two frames is not lost with the ticker.
  carryWalk(c, w)
  local moved, pl, pb = c.moved, c.pl, c.pb
  carryStop()
  if not moved then return false end
  -- The record is written here rather than per frame: the same call the window goes through, so the
  -- corner it grows from and the saved rectangle are both right, and the pocket is where it stood
  -- before the reload too. It is already on that rectangle, so this writes without moving anything.
  ns.PlaceRect(w, "pocketPos", nil, pl, pb)
  return true
end

function ns.SeamWatch(mover)
  if seamBusy or not ns.PocketSnapOn() then return nil end
  local partner = pocketFrame()
  if not (partner and mover and partner ~= mover) then return nil end
  local rel = seamOf(mover, partner)
  if not rel then return nil end
  return { mover = mover, partner = partner, rel = rel }
end

function ns.SeamHeal(watch)
  if not (watch and watch.rel) or seamBusy then return end
  seamBusy = true
  seamFix(watch.mover, watch.partner, watch.rel, "pocketPos", "CENTER")
  seamBusy = false
end

-- The saved corner alone cannot remember a dock: it is measured from the corner of the screen, so a
-- window that reopens at another height -- or a corner nudged while the pair was off screen -- leaves
-- the pocket standing a few points off the edge it was sharing. Asking the seam question once after
-- the piece is placed puts the pocket back on its seam, and a pocket parked away from the lists, or
-- one with snapping off, is left alone: both are the conditions the seam has always used.
function ns.PocketSeam()
  if seamBusy or not ns.PocketSnapOn() then return false end
  local f = ns.Bags and ns.Bags.frame
  if f and f:IsShown() then
    local watch = ns.SeamWatch(f)
    if watch then ns.SeamHeal(watch) return true end
  end
  return false
end

-- A saved corner is a point on the screen, and a point is the one thing a pair of windows cannot keep across
-- characters: the bags of a character with fewer slots make a shorter window, the pocket's point then stands
-- further from the edge than the seam is allowed to heal, and an arrangement made once comes apart on every
-- character but the first. What the pair really is -- which window, on which side of it, lined up with which
-- edge -- is small enough to keep and survives any height the window may take.
--
-- The dock lives inside the pocket's own position record rather than beside it: it is the same window, written
-- by the same calls, copied into a profile by the same pass and wiped by the same reset. It is only ever
-- written when a seam really held, so a pocket parked in open air keeps its corner and nothing else.
-- The window a pocket may stand against. The bags are that window; the bank is not, on purpose: it is a
-- window opened around a trip to a vault and shut again, its height is the height of whichever tab is picked,
-- and a pocket that had been filed against it came back from a save standing beside a window that was not
-- there any more -- or worse, off screen once the bank's shorter tab was picked. A stale dock naming the bank
-- is forgotten rather than carried (see PocketDockPlace).
local function dockWindow(key)
  if key == "bags" then return ns.Bags and ns.Bags.frame end
end

local function dockName(frame)
  local B = ns.Bags and ns.Bags.frame
  if frame and B and frame == B then return "bags" end
end

-- The dock a drop leaves behind: written when the pocket is standing on a seam once the drop has had its
-- say, cleared when it was let go in open air. Reading it from the two rectangles rather than from the drop
-- itself keeps one rule for every way the pocket can arrive -- the player dragging it, the window dragged
-- with the pocket carried along, or a profile that puts both windows down at once.
function ns.PocketDockFromSeam()
  local rec = WarpeeDB and WarpeeDB.pocketPos
  local w = pocketFrame()
  if not (rec and w) or not ns.PocketSnapOn() then return false end
  local f = ns.Bags and ns.Bags.frame
  local key = f and dockName(f)
  if key and f:IsShown() then
    local rel = seamOf(f, w)
    if rel then
      rec.dock = { win = key, side = rel.side, align = rel.align }
      return true
    end
  end
  rec.dock = nil
  return false
end

-- Put the pocket back on the window it was docked to, at whatever height that window has now: the arithmetic
-- seamFix replays, run from the dock instead of from where the pocket happens to stand, which is the whole
-- point -- the corner the pocket was left at may be anywhere by now.
function ns.PocketDockPlace(w)
  local rec = WarpeeDB and WarpeeDB.pocketPos
  local d = rec and rec.dock
  local frame = w or pocketFrame()
  -- Snapping is the player's switch over whether the pocket belongs to the window at all, and a dock is only
  -- that same belonging remembered: with it off the pocket is its own piece of screen, dock or no dock.
  if not (frame and d and d.side) or not ns.PocketSnapOn() then return false end
  if not dockWindow(d.win) then
    -- The dock names a window that is not a partner any more -- the bank was one -- so it is forgotten here
    -- instead of being carried for the session and read again on every place.
    rec.dock = nil
    return false
  end
  local ml, mb, mr, mt = seamRect(dockWindow(d.win))
  if not ml then return false end
  local pw, ph = frame:GetWidth() or 0, frame:GetHeight() or 0
  if pw <= 0 or ph <= 0 then return false end
  -- An axis the seam could not read an alignment on keeps the pocket where it already stands on that axis:
  -- a dock remembers a side, not a licence to slide a window the player lined up some other way.
  local cl, cb = frame:GetLeft(), frame:GetBottom()
  local gap = ns.SeamGap(frame, d.side)
  local pl, pb
  if d.side == "right" then pl = mr + gap
  elseif d.side == "left" then pl = ml - gap - pw
  elseif d.side == "above" then pb = mt + gap
  elseif d.side == "below" then pb = mb - gap - ph
  else return false end
  local vertical = (d.side == "left" or d.side == "right")
  if vertical then
    if d.align == "top" then pb = mt - ph
    elseif d.align == "bottom" then pb = mb
    elseif d.align == "center" then pb = (mt + mb - ph) * 0.5
    else pb = cb end
  else
    if d.align == "left" then pl = ml
    elseif d.align == "right" then pl = mr - pw
    elseif d.align == "center" then pl = (ml + mr - pw) * 0.5
    else pl = cl end
  end
  if not (pl and pb) then return false end
  ns.SetAngle(frame, "pocketPos", seamCorner(d))
  ns.PlaceRect(frame, "pocketPos", nil, pl, pb)
  return true
end

-- A window that changes size -- another bag, another tab of the bank, another icon size -- moves the edge a
-- docked pocket is measured against, so the pair is put back together once the window has its new rectangle.
-- A pocket docked to the other list, or to nothing, is left alone.
function ns.PocketDockFollow(mover)
  local rec = WarpeeDB and WarpeeDB.pocketPos
  local d = rec and rec.dock
  if not (d and mover and dockName(mover) == d.win) then return false end
  return ns.PocketDockPlace()
end

-- On a drop the pocket is the one that gives way, whichever of the two was just put down.
-- Dragging the bags does not carry it, and it is never dragged along by a window it is not
-- standing against.
function ns.SeamDrop(mover)
  -- The pocket came along with the window, so the seam it held is the seam it still holds: repairing it
  -- here would pull the offset the player chose to the nominal gap, which is the snapping that reads as
  -- a jolt on the way out of a drag.
  if ns.CarrySettle(mover) then return end
  if seamBusy or not ns.PocketSnapOn() then return end
  local partner = pocketFrame()
  if not partner then return end
  if partner ~= mover then
    local rel = seamOf(mover, partner)
    if not rel then return end
    seamBusy = true
    ns.SetAngle(partner, "pocketPos", seamCorner(rel))
    seamFix(mover, partner, rel, "pocketPos", "CENTER")
    seamBusy = false
    return
  end
  local f = ns.Bags and ns.Bags.frame
  if f and f ~= partner and f:IsShown() then
    local rel = seamOf(f, partner)
    if rel then
      seamBusy = true
      ns.SetAngle(partner, "pocketPos", seamCorner(rel))
      seamFix(f, partner, rel, "pocketPos", "CENTER")
      seamBusy = false
      return
    end
  end
end

function ns.CreateButton(parent, text, width, height, template, dark)
  local b
  if template then
    local ok, made = pcall(CreateFrame, "Button", nil, parent, "BackdropTemplate," .. template)
    if not ok or not made then return nil end
    b = made
  else
    b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  end
  ns.SnapBox(b, width or 78, height or 22)
  if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
  ns.PixelBackdrop(b)
  local lightInk = dark == true or dark == "icon"
  local function repaint(s)
    local hot = s.wpeHot and not s.offDuty
    local bg = hot and "panelHi" or "panel"
    -- The hover shows in the plate and the border, never in the ink: a label kept its colour under the
    -- pointer and only the box around it lights. Accent on the text itself read as the word being painted
    -- over, which is not wanted anywhere the window puts a control.
    local ink = s.offDuty and "faint" or (lightInk and "overlay" or "text")
    ns.SetBg(s, Theme:C(bg))
    ns.SetEdge(s, Theme:C(hot and "accent" or (s.offDuty and "strokeSoft" or "stroke")))
    if s.Text then s.Text:SetTextColor(Theme:C(ink)) end
    if s.wpeIconPaint then s.wpeIconPaint(s) end
  end
  b.Repaint = repaint
  repaint(b)
  Theme:Track(b, repaint)
  local fs = Theme:Label(b, 12, lightInk and "overlay" or "text")
  Theme:Track(fs, function(s)
    local p = s:GetParent()
    local key = (p and p.offDuty) and "faint" or (lightInk and "overlay" or "text")
    s:SetTextColor(Theme:C(key))
  end)
  fs:SetPoint("CENTER")
  fs:SetText(text)
  b.Text = fs
  local hook = template and b.HookScript or b.SetScript
  hook(b, "OnEnter", function(s)
    if s.offDuty then return end
    s.wpeHot = true
    s:Repaint()
  end)
  hook(b, "OnLeave", function(s)
    s.wpeHot = nil
    s:Repaint()
  end)
  return b
end

function ns.SetButtonEnabled(b, on)
  if not b then return end
  on = on and true or false
  b.offDuty = not on
  b:SetEnabled(on)
  b:Repaint()
end

-- Drawn X mark: two diagonal strokes, no font involved, so the mark never
-- depends on the font file picked in the settings. Each stroke wears a 1px
-- outline all around it, the way the old glyph's outline kept it readable on
-- any panel, lit or not -- and centred, so no side loses a pixel to a shadow.
local function addArm(mark, host, angleDeg, shadow)
  local sh
  if shadow then
    sh = host:CreateTexture(nil, "ARTWORK")
    sh:SetDrawLayer("ARTWORK", -1)
    sh:SetColorTexture(0, 0, 0, 0.85)
    mark.shadow[#mark.shadow + 1] = sh
    sh.wpeAngle = angleDeg
  end
  local d = host:CreateTexture(nil, "ARTWORK")
  d:SetDrawLayer("ARTWORK", 0)
  d:SetColorTexture(1, 1, 1, 1)
  mark[#mark + 1] = d
  d.wpeAngle = angleDeg
  return d
end
-- An arm is a rectangle centred in the host's box, so the grid position of its edges is decided
-- by the box: a box of even size across an axis puts that centre on a pixel boundary and wants an
-- even extent there, an odd one puts it between two pixels and wants an odd extent. The question
-- is asked of an arm's length and of its thickness alike, each on the axis it runs across.
local function snapParity(host, v, axis)
  local u = ns.PX(host, 1)
  local box = (axis == "y") and (host:GetHeight() or 0) or (host:GetWidth() or 0)
  local bpx = math.floor(box / u + 0.5)
  local n = math.max(2, math.floor((tonumber(v) or 0) / u + 0.5))
  if (n % 2 == 1) ~= (bpx % 2 == 1) then n = n + 1 end
  return n * u
end
-- A measure that a mark is laid out by, in whole physical pixels and always an even count. The marks
-- that are built from axis-aligned rectangles rather than turned arms -- the padlock and the question
-- mark -- lay every one of their parts out from the centre of the box, and half of an odd measure is a
-- half pixel that would put an edge between two of them. Even measures keep every edge on a boundary
-- with that centre, and the parity shift those two fits apply keeps them there when the box itself is
-- an odd count of pixels across.
local function evenCount(v, least)
  local n = math.max(least or 2, math.floor(v + 0.5))
  return n + (n % 2)
end
-- The cross is a picture now, not two strokes. The strokes were drawn at 45 degrees with a fixed weight and a
-- length taken as a share of the box they sat in, so the same cross came out longer and heavier in a bag header
-- than in a bank one, and its ground carried a diagonal that had to stay whole on a pixel grid the window may not
-- sit on. One 32-pixel cross, white with its edges in the alpha, keeps its shape at every box the addon sizes a
-- close to, and its weight follows the box the way a letter's does instead of fighting the screen.
--
-- It is tinted like the drawn marks -- SetVertexColor over the whole texture -- so the ink still comes from the
-- theme, hover and off-duty included.
local CLOSE_PATH = "Interface\\AddOns\\Warpee\\Media\\Icons\\close"
local CLOSE_RATIO = 0.58

function ns.MarkX(host)
  local mark = host.wpeMarkX
  if not mark then
    local shadow = host:CreateTexture(nil, "ARTWORK")
    shadow:SetDrawLayer("ARTWORK", -1)
    shadow:SetTexture(CLOSE_PATH)
    shadow:SetVertexColor(0, 0, 0, 0.85)
    ns.NoPixelSnap(shadow)
    local tex = host:CreateTexture(nil, "ARTWORK")
    tex:SetTexture(CLOSE_PATH)
    ns.NoPixelSnap(tex)
    mark = { tex, shadow = { shadow } }
    host.wpeMarkX = mark
    host:HookScript("OnSizeChanged", function(s) ns.FitMarkX(s) end)
  end
  ns.FitMarkX(host)
  return mark
end
function ns.FitMarkX(host)
  local mark = host.wpeMarkX
  local tex = mark and mark[1]
  if not tex then return end
  local w = host:GetWidth() or 0
  if w <= 0 then return end
  local side = math.max(8, math.floor(w * CLOSE_RATIO + 0.5))
  local u = ns.PX(host, 1)
  tex:ClearAllPoints()
  tex:SetPoint("CENTER", host, "CENTER", 0, 0)
  tex:SetSize(side, side)
  local sh = mark.shadow[1]
  if sh then
    sh:ClearAllPoints()
    sh:SetPoint("CENTER", host, "CENTER", 0, 0)
    sh:SetSize(side + 2 * u, side + 2 * u)
  end
end
function ns.TintMarkX(host, key)
  local mark = host.wpeMarkX or host.wpeMarkPlus or host.wpeMarkMinus or host.wpeMarkLock or host.wpeMarkCaret
     or host.wpeMarkHelp or host.wpeMarkArrow
  if not mark then return end
  local r, g, b = Theme:C(key or "text")
  for _, d in ipairs(mark) do d:SetVertexColor(r, g, b) end
end
-- Drawn plus mark: horizontal and vertical strokes, same reason as MarkX.
-- No outline: at 2-3px a 1px rim rasterises unevenly and reads as a stray
-- pixel on one side, so the plus stays a clean bar.
function ns.MarkPlus(host, shadow)
  local mark = host.wpeMarkPlus
  if not mark then
    mark = { shadow = {} }
    addArm(mark, host, 0, shadow)
    addArm(mark, host, 90, shadow)
    -- The two strokes are never snapped to the pixel grid. The grid rounds every texture on its
    -- own, so the moment the window sits off the grid -- being dragged, or landed a fraction of a
    -- pixel away -- one bar rounds its edges out and the other rounds them in, and the arms stop
    -- being congruent: the plus reads 2px one way round and 4px the other. Left alone, both bars
    -- carry the same fractional offset and the mark stays square while the window moves, and exact
    -- the moment it lands, because the fit below already puts every edge on the grid for a box
    -- that sits on it.
    for _, d in ipairs(mark) do ns.NoPixelSnap(d) end
    for _, sh in ipairs(mark.shadow) do ns.NoPixelSnap(sh) end
    host.wpeMarkPlus = mark
    host:HookScript("OnSizeChanged", function(s) ns.FitMarkPlus(s) end)
  end
  ns.FitMarkPlus(host)
  return mark
end
function ns.FitMarkPlus(host)
  local mark = host.wpeMarkPlus
  if not (mark and mark[1] and mark[2]) then return end
  local w, h = host:GetWidth() or 0, host:GetHeight() or 0
  if w <= 0 or h <= 0 then return end
  -- A plus is read off its short side, not its width: a box that is not square -- the compact currency
  -- door is more than three times as wide as it is tall -- grew arms as long as 45% of the width, and the
  -- mark spilled over the box's own edges into the line above and below. A square box answers the same
  -- either way, so every other plus on the kit is untouched.
  local side = math.min(w, h)
  local span = side * 0.45
  local want = ns.PX(host, host.wpeMarkW or 3)
  -- Read off the short side too: a 3px bar across a 9px arm is a slab, not a plus.
  if h < w then want = math.min(want, math.max(1, side / 9)) end
  -- Each bar is measured on both axes: its length runs along one and its thickness across the
  -- other, and each wants the parity of the box on the axis it reads (see snapParity). Asking the
  -- thickness the same question as the length keeps a 2px bar from rounding one edge out and the
  -- other in on a box whose centre sits between two pixels.
  local lenX, lenY = snapParity(host, span, "x"), snapParity(host, span, "y")
  local thX, thY = snapParity(host, want, "x"), snapParity(host, want, "y")
  local u = ns.PX(host, 1)
  for i, d in ipairs(mark) do
    d:ClearAllPoints()
    d:SetPoint("CENTER", host, "CENTER", 0, 0)
    local sh = mark.shadow[i]
    if d.wpeAngle == 90 then
      d:SetSize(thX, lenY)
      -- Proud by a pixel on every side, the ends included, so the plus reads against a lit panel the
      -- same way the X's shadow carries it. Axis-aligned, never rotated: the plus bars are not either.
      if sh then sh:ClearAllPoints(); sh:SetPoint("CENTER", host, "CENTER", 0, 0); sh:SetSize(thX + 2 * u, lenY + 2 * u) end
    else
      d:SetSize(lenX, thY)
      if sh then sh:ClearAllPoints(); sh:SetPoint("CENTER", host, "CENTER", 0, 0); sh:SetSize(lenX + 2 * u, thY + 2 * u) end
    end
  end
end
-- Drawn minus, for the delete buttons of the settings lists (the category rows and the vendor list). It
-- replaces the cross there, and the reason is geometric: a cross is two strokes turned 45 degrees, and a two
-- pixel bar on a diagonal lands between pixels depending on where its row happens to sit -- so its
-- thickness reads two pixels on one row and three on the next, and changes again the moment the list around
-- it is laid out. A minus is one axis-aligned bar whose two long edges are the box's own pixel boundaries:
-- it has no phase to lose, so it reads the same on every row and stays put while the list moves.
-- Built like the plus, ground and all: the bar grows by a pixel on each side, which an axis-aligned
-- rectangle can do evenly.
function ns.MarkMinus(host, shadow)
  local mark = host.wpeMarkMinus
  if not mark then
    mark = { shadow = {} }
    addArm(mark, host, 0, shadow)
    for _, d in ipairs(mark) do ns.NoPixelSnap(d) end
    for _, sh in ipairs(mark.shadow) do ns.NoPixelSnap(sh) end
    host.wpeMarkMinus = mark
    host:HookScript("OnSizeChanged", function(s) ns.FitMarkMinus(s) end)
  end
  ns.FitMarkMinus(host)
  return mark
end
function ns.FitMarkMinus(host)
  local mark = host.wpeMarkMinus
  if not (mark and mark[1]) then return end
  local w, h = host:GetWidth() or 0, host:GetHeight() or 0
  if w <= 0 or h <= 0 then return end
  -- Measured off the short side, the way the plus is, so a box that is not square does not grow a bar past
  -- its own edges. Length and thickness are each asked the parity of the axis they run across.
  local u = ns.PX(host, 1)
  local side = math.min(w, h)
  -- As long as the plus is wide (the same 45% of the short side), so the delete mark beside a "+" reads as
  -- its pair rather than as a bar running the width of the box.
  local lenX = snapParity(host, side * 0.45, "x")
  local thY = snapParity(host, ns.PX(host, host.wpeMarkW or 2), "y")
  local d = mark[1]
  d:ClearAllPoints()
  d:SetPoint("CENTER", host, "CENTER", 0, 0)
  d:SetSize(lenX, thY)
  local sh = mark.shadow[1]
  if sh then
    sh:ClearAllPoints()
    sh:SetPoint("CENTER", host, "CENTER", 0, 0)
    sh:SetSize(lenX + 2 * u, thY + 2 * u)
  end
end

-- Drawn padlock, for the same reason as the X and the plus: a mark drawn here can never be missing from the font
-- the player picked, and it needs no ground built for it, because its own shadow travels with it (IconSilhouette
-- is what an art mark needs instead). Six marks, every one axis aligned: the four bars (body, the two legs of the
-- shackle, the bar closing them) plus the two dark marks the keyhole is built from -- the only arc this file can
-- draw is a turned bar, and at header size that is a staircase where right angles stay crisp. The shadow is a
-- silhouette, not an outline: one pixel of black outside the shape, because an outline spends half of itself
-- inside the mark and the shackle is where that shows.
function ns.MarkLock(host, shadow)
  local mark = host.wpeMarkLock
  if not mark then
    mark = { shadow = {}, hole = {} }
    for _ = 1, 4 do
      local sh
      if shadow then
        sh = host:CreateTexture(nil, "ARTWORK")
        sh:SetDrawLayer("ARTWORK", -1)
        sh:SetColorTexture(0, 0, 0, 0.85)
        ns.NoPixelSnap(sh)
        mark.shadow[#mark.shadow + 1] = sh
      end
      local d = host:CreateTexture(nil, "ARTWORK")
      d:SetDrawLayer("ARTWORK", 0)
      d:SetColorTexture(1, 1, 1, 1)
      -- Never snapped to the pixel grid, the same call the plus makes on its two strokes: the bars
      -- carry the fractional offset the parity shift below hands them, and a grid that rounds each
      -- texture on its own would round them apart from each other and from the box.
      ns.NoPixelSnap(d)
      d.wpeShadow = sh
      mark[#mark + 1] = d
    end
    -- The keyhole, and the reason the shape reads as a padlock and not as a letter: without it the
    -- body is a closed block with an arch over it and the eye has to guess. A hole cannot be punched
    -- through a colour texture -- there is no alpha to cut away -- so these two sit over the body in
    -- the same near-black the outline bars wear, which is what the header behind the mark already is.
    -- They are kept in their own list so the ink pass (TintMarkX) never reaches them: the keyhole
    -- stays dark whatever colour the lock itself takes, the way a real hole would.
    for _ = 1, 2 do
      local d = host:CreateTexture(nil, "ARTWORK")
      -- Over the bars, since sitting on the body is the whole point of them.
      d:SetDrawLayer("ARTWORK", 1)
      d:SetColorTexture(0, 0, 0, 0.85)
      ns.NoPixelSnap(d)
      mark.hole[#mark.hole + 1] = d
    end
    host.wpeMarkLock = mark
    host:HookScript("OnSizeChanged", function(s) ns.FitMarkLock(s) end)
  end
  ns.FitMarkLock(host)
  return mark
end

-- Every measure is a whole number of physical pixels, and every one of them even: the bars are laid
-- out from the box centre, so half of an odd measure is a half pixel and would put a bar's edge
-- between two of them. Even measures keep every edge on a boundary with the centre, and the parity
-- shift below keeps them there when the box itself is an odd count of pixels across.
function ns.FitMarkLock(host)
  local mark = host and host.wpeMarkLock
  if not (mark and mark[1]) then return end
  local w, h = host:GetWidth() or 0, host:GetHeight() or 0
  if w <= 0 or h <= 0 then return end
  local u = ns.PX(host, 1)
  local bw = math.max(8, math.floor(w / u + 0.5))
  local bh = math.max(8, math.floor(h / u + 0.5))
  -- Drawn a shade inside its box rather than across it. At the box's own width the body came out as
  -- wide as the gear standing beside it and the mark read as the heaviest thing in the row; pulled
  -- in, it sits with the plus and the X instead of over them.
  local stroke = evenCount(bh * 0.075, 2)  -- what the shackle and the bar over it are drawn with
  local bodyW = evenCount(bw * 0.44, 10)
  local bodyH = evenCount(bh * 0.28, 6)
  local legH = evenCount(bh * 0.18, 4)
  -- The opening the shackle is read by, and the one measure the ground presses on. The silhouette
  -- stands a pixel proud of everything the mark is made of, so the bar above the gap and the body
  -- under it each spend one of those pixels inside the gap. A gap of two -- what the shackle had --
  -- loses both rows to them and the opening becomes a black bar, which is the shape the eye then
  -- reads as one solid block. Four leaves two whole rows of the panel showing through.
  local gapW = evenCount(bw * 0.18, 4)
  local shW = stroke * 2 + gapW
  -- The body has to stay wider than the shackle standing on it, or their edges line up and the
  -- shackle stops reading as a handle over a plate. One pixel of shoulder is what a small box can
  -- pay for that, and the width pass below takes the opening in first if even that is too much.
  bodyW = math.max(bodyW, shW + 2)
  -- A box too small for these proportions gets a smaller lock rather than one that runs over it: the
  -- opening goes first -- two pixels is still an opening -- and then the body comes in.
  while bodyW + 2 > bw - 2 and gapW > 2 do
    gapW = gapW - 2
    shW = stroke * 2 + gapW
    bodyW = math.max(bodyW, shW + 2)
  end
  while bodyW + 2 > bw - 2 and bodyW > 6 do bodyW = bodyW - 2 end
  -- A lock that can open (the pocket's) reserves headroom above the closed shackle so the body never
  -- jumps when it toggles: the shackle lifts into room that was already held empty, in both states. The
  -- badge's lock cannot open (no flag) and so reserves nothing, which keeps it byte-for-byte the shape
  -- it was. rise is one shackle-stroke and the opening it leaves above the body.
  local rise = host.wpeLockHinge and evenCount(bh * 0.14, 2) or 0
  -- What the box has to hold is the BLOCK: the closed shape with the room the opening shackle lifts
  -- into. It has to hold it with the ground on -- the ground is the mark's silhouette, a pixel proud on
  -- every side (see the shadow pass) -- so a block of bh - 2 is a block whose ground lands on the box's
  -- own edge rows, and the button paints its frame there. That is what happened at the smallest step of
  -- the pocket's header: the lock's ground painted over the bottom edge of its own square (owner, in
  -- game). A step further down the ink left the box as well, because the guard asked for bh - 3 - rise
  -- and then floored every measure: a box too small to pay for the floors kept the full-size lock and
  -- hung it outside its square.
  local block = function() return stroke + legH + bodyH + rise end
  -- So the block is fitted to the box in three passes: what the mark wants first (a clear pixel of
  -- frame all round the ground, which is how the plus and the X sit in their squares), then the clear
  -- pixel alone for a box the shape's own floors cannot come in far enough for (the ground then lands
  -- on the box's edge rows, which is inside), and the ground itself last, for a box too small even for
  -- that -- a lock badge on the smallest item cell can land at ten pixels across, where the mark is a
  -- speck and the ground is what was hanging outside. The measures give way in the order that costs the
  -- mark least: the reserved rise first (two is still room for the shackle to lift into, and the pose is
  -- what the state is read by), then the legs, then the body, then the stroke. Every step is two pixels,
  -- so the measures stay even and every edge stays on a boundary.
  local function shrink(target)
    while block() > target do
      if rise > 2 then rise = rise - 2
      elseif legH > 2 then legH = legH - 2
      elseif bodyH > 4 then bodyH = bodyH - 2
      elseif stroke > 2 then stroke = stroke - 2
      elseif bodyH > 2 then bodyH = bodyH - 2
      else break end
    end
  end
  shrink(math.max(4, bh - 4))
  if block() + 2 > bh - 2 then shrink(math.max(2, bh - 2)) end
  local GROUND = (block() + 2 <= bh) and 1 or 0
  -- The reserved rise is centred into the box with the lock, so the closed shackle sits the same whether
  -- or not the lock can open, and the body keeps its place when the shackle rises into the held room.
  local top = block() / 2 - rise
  local shiftX = (bw % 2 == 0) and 0 or 0.5
  local shiftY = (bh % 2 == 0) and 0 or 0.5
  local legX = (shW - stroke) / 2
  local bodyY = top - stroke - legH - bodyH / 2
  -- The keyhole: the round part high in the body and the slot under it, touching, so the two read as
  -- one shape. Both are an even count of pixels, the same parity the bars are held to, and one pixel
  -- of body is left above the hole and below the slot -- that margin is what makes it a hole in a
  -- plate instead of a gap splitting it.
  local holeW = evenCount(bodyW * 0.36, 2)
  local holeH = evenCount(bodyH * 0.30, 2)
  local slotW = evenCount(holeW * 0.5, 2)
  local slotH = evenCount(bodyH * 0.34, 2)
  -- A plate keeps a pixel of itself above and below what is cut out of it, or the keyhole reads as a gap
  -- splitting the plate rather than a hole in it. Six pixels of plate and up pay for both parts of the
  -- keyhole; four -- the smallest the fit takes the body to while it is a plate at all -- keep the round
  -- hole alone; and the two-pixel stub the smallest boxes end at gets no keyhole, because at that size
  -- the cut is the whole plate and the mark is read by its shackle and its body alone.
  if bodyH < 4 then holeH = 0 end
  if holeH == 0 then slotH = 0
  elseif holeH + slotH > bodyH - 2 then slotH = bodyH - 2 - holeH end
  local holeY = bodyY + bodyH / 2 - holeH / 2 - 1
  local slotY = holeY - holeH / 2 - slotH / 2
  -- The body first, then the two legs, then the bar: left and right, the legs stand at the shackle's
  -- own width and the bar spans their outer edges, so the three read as one shape over the body. The
  -- keyhole closes the list. Open (the pocket unlocked), the shackle hinges on the left: the left leg
  -- keeps its foot on the body and grows up to the raised bar, the bar lifts by the reserved rise, and
  -- the right leg hangs from the raised bar with its foot lifted clear of the body -- the universal
  -- open-padlock shape, read without any colour change.
  local legMidY = top - stroke - legH / 2
  local barY = top - stroke / 2
  local legs
  if host.wpeLockHinge and host.wpeLockOpen and rise > 0 then
    -- The shackle lifts a pixel short of the reserved headroom, so the open lock sits a touch lower in
    -- the box instead of pinned to its top edge. The body is left where the closed shape has it, so the
    -- toggle still moves nothing but the shackle.
    local lift = rise - 1
    local barHi = barY + lift
    legs = {
      { stroke, legH + lift, -legX, legMidY + lift / 2, -1, 0 },
      { stroke, legH, legX, barHi - stroke / 2 - legH / 2, 1, 0 },
      { shW, stroke, 0, barHi },
    }
  else
    legs = {
      { stroke, legH, -legX, legMidY, -1, 0 },
      { stroke, legH, legX, legMidY, 1, 0 },
      { shW, stroke, 0, barY },
    }
  end
  local parts = {
    { bodyW, bodyH, 0, bodyY },
    -- The fifth number is how far the part's ground is pushed sideways and the sixth how much it is
    -- allowed to grow (see the shadow pass).
    legs[1],
    legs[2],
    legs[3],
    { holeW, holeH, 0, holeY },
    { slotW, slotH, 0, slotY },
  }
  for i = 1, #parts do
    -- The keyhole's two marks live in a list of their own, so they take the last two entries of the
    -- parts table -- and no shadow: an outline drawn around a hole would fill it back in.
    local d = mark[i] or mark.hole[i - 4]
    local sh = (i <= 4) and mark.shadow[i] or nil
    local p = parts[i]
    if d then
      local x, y = (p[3] + shiftX) * u, (p[4] + shiftY) * u
      d:ClearAllPoints()
      d:SetPoint("CENTER", host, "CENTER", x, y)
      d:SetSize(p[1] * u, p[2] * u)
      d:SetShown(p[1] > 0 and p[2] > 0)
      if sh then
        -- The ground is the mark's silhouette, and the one rule it keeps is a pixel of it outside
        -- the shape and never a pixel inside. Grown on every side, that is what the body and the bar
        -- over the shackle get. The two legs cannot be grown that way: a pixel of theirs on the
        -- inner side lands between them and eats the opening the shackle is read by -- and the push
        -- alone, on a leg still grown, is worse, because it leaves two pixels of black hanging on
        -- the outside of each leg while the opening it was meant to save is spent anyway. They take
        -- their pixel sideways instead, the same rect moved out by one (p[6] = 0, p[5] = the push),
        -- which is a pixel of ground on the outside of each leg and none on the inside. The outer
        -- edge is then one pixel wide all the way round the mark, and the opening stays open.
        local grow = p[6] or GROUND
        sh:ClearAllPoints()
        sh:SetPoint("CENTER", host, "CENTER", x + (p[5] or 0) * u, y)
        sh:SetSize((p[1] + 2 * grow) * u, (p[2] + 2 * grow) * u)
        sh:SetShown(p[1] > 0 and p[2] > 0)
      end
    end
  end
end

-- Drawn text caret: a bar with a serif at each end, the shape the pointer takes over editable text in
-- every system there is. It is drawn for the same reason the X, the plus and the lock are, and for
-- one more: a letter says nothing where the alphabet is another one (the rule editor is read in
-- Chinese and Korean too, where a "T" is a shape and nothing else). The caret is furniture rather
-- than a word: nobody reads it as text in one language and as something else in another, and three
-- rectangles of the furniture this file already has are the whole of it.
function ns.MarkCaret(host, shadow)
  local mark = host.wpeMarkCaret
  if not mark then
    mark = { shadow = {} }
    -- Three marks: the bar and the two serifs that cap it.
    for _ = 1, 3 do
      local sh
      if shadow then
        sh = host:CreateTexture(nil, "ARTWORK")
        sh:SetDrawLayer("ARTWORK", -1)
        sh:SetColorTexture(0, 0, 0, 0.85)
        ns.NoPixelSnap(sh)
        mark.shadow[#mark.shadow + 1] = sh
      end
      local d = host:CreateTexture(nil, "ARTWORK")
      d:SetDrawLayer("ARTWORK", 0)
      d:SetColorTexture(1, 1, 1, 1)
      ns.NoPixelSnap(d)
      d.wpeShadow = sh
      mark[#mark + 1] = d
    end
    host.wpeMarkCaret = mark
    host:HookScript("OnSizeChanged", function(s) ns.FitMarkCaret(s) end)
  end
  ns.FitMarkCaret(host)
  return mark
end

-- The bar stands on the box centre and the two serifs cap it, each of them drawn at the bar's own
-- end rather than past it, so the three read as one piece of furniture: a bar with a foot and a head.
-- Every measure comes from snapParity, which asks the box and hands back a measure of that box's own
-- parity -- so on a box of an odd count of pixels across, where the centre sits between two of them,
-- the bar comes out that one pixel wider and every edge still lands on a boundary.
function ns.FitMarkCaret(host)
  local mark = host and host.wpeMarkCaret
  if not (mark and mark[1]) then return end
  local w, h = host:GetWidth() or 0, host:GetHeight() or 0
  if w <= 0 or h <= 0 then return end
  local u = ns.PX(host, 1)
  local t = snapParity(host, h * 0.09, "y")        -- the bar, and the serifs with it
  local len = snapParity(host, h * 0.55, "y")      -- how far the bar stands
  -- A box short of the caret's own height gets a shorter bar rather than one running over the edge.
  while len > 4 * u and len + 2 * u > h - 2 * u do len = len - 2 * u end
  local capW = snapParity(host, w * 0.27, "x")
  local capY = len / 2 - t / 2
  -- [width, height, x, y], the bar first and then the serif at each end of it.
  local parts = {
    { t, len, 0, 0 },
    { capW, t, 0, capY },
    { capW, t, 0, -capY },
  }
  for i, d in ipairs(mark) do
    local p = parts[i]
    d:ClearAllPoints()
    d:SetPoint("CENTER", host, "CENTER", p[3], p[4])
    d:SetSize(p[1], p[2])
    d:Show()
    local sh = mark.shadow[i]
    if sh then
      -- A pixel of ground on every side, the ends included, the same rule the plus and the lock
      -- follow. The serifs stand wide enough that the bar's own ground is hidden behind them at the
      -- two ends, so the band that reads is the one around the whole caret and nothing else.
      sh:ClearAllPoints()
      sh:SetPoint("CENTER", host, "CENTER", p[3], p[4])
      sh:SetSize(p[1] + 2 * u, p[2] + 2 * u)
      sh:Show()
    end
  end
end

-- Drawn question mark, for the same reason as the X, the plus, the lock and the caret: furniture of the addon, not
-- a glyph out of whatever font the player picked, so it is the same shape on every client and at every scale, and
-- it wears its own ground instead of borrowing the font's outline. Every stroke is axis aligned and a whole count
-- of pixels wide, and no two parts meet at a corner: the bar over the bowl carries the leg under its left end and
-- the side under its right one, two steps bring the tail back to the centre column, and the dot sits below with a
-- gap of its own. Corner-to-corner is how a pixel font draws a curve, which works because a glyph's cells are flat
-- ink; here each part stands on its own pixel of ground, so parts meeting at corners would read as separate
-- blocks. The bowl is four strokes wide and the leg two deep, which leaves an opening rather than a slot.
function ns.MarkHelp(host, shadow)
  local mark = host.wpeMarkHelp
  if not mark then
    mark = { shadow = {} }
    for _ = 1, 6 do
      local sh
      if shadow then
        sh = host:CreateTexture(nil, "ARTWORK")
        sh:SetDrawLayer("ARTWORK", -1)
        sh:SetColorTexture(0, 0, 0, 0.85)
        mark.shadow[#mark.shadow + 1] = sh
      end
      local d = host:CreateTexture(nil, "ARTWORK")
      d:SetDrawLayer("ARTWORK", 0)
      d:SetColorTexture(1, 1, 1, 1)
      d.wpeShadow = sh
      mark[#mark + 1] = d
    end
    host.wpeMarkHelp = mark
    host:HookScript("OnSizeChanged", function(s) ns.FitMarkHelp(s) end)
  end
  ns.FitMarkHelp(host)
  return mark
end

-- The glyph is four strokes wide and eight tall, and the stroke is the one measure all of it follows:
-- every offset is a whole multiple of half of one and every part is one, two, three or four, which is
-- what keeps the whole mark on the pixel grid through the parity shift below. A box that cannot pay
-- for that at this thickness gets a thinner stroke, and one that cannot even for that loses the dot
-- and comes down to the hook -- which still reads as the mark, where a mark running over the edge of
-- its button does not.
function ns.FitMarkHelp(host)
  local mark = host and host.wpeMarkHelp
  if not (mark and mark[1]) then return end
  local w, h = host:GetWidth() or 0, host:GetHeight() or 0
  if w <= 0 or h <= 0 then return end
  local u = ns.PX(host, 1)
  local bw = math.max(8, math.floor(w / u + 0.5))
  local bh = math.max(8, math.floor(h / u + 0.5))
  local stroke = evenCount(bh * 0.09, 2)
  -- Eight strokes and the pixel of ground above and below them are what the glyph needs of the box.
  while stroke > 2 and (8 * stroke + 2 > bh - 2 or 4 * stroke + 2 > bw - 2) do stroke = stroke - 2 end
  local full = 8 * stroke + 2 <= bh - 2
  -- With the dot gone the hook sits high in its box, so the rest of the glyph comes down by a stroke
  -- and the mark stays centred on the plate it is drawn on.
  local drop = full and 0 or -stroke
  local parts = {
    { 4 * stroke, stroke, 0, 3.5 * stroke + drop },            -- the bar over the bowl
    { stroke, 2 * stroke, -1.5 * stroke, 2 * stroke + drop },  -- the leg under its left end
    { stroke, 3 * stroke, 1.5 * stroke, 1.5 * stroke + drop }, -- the side under its right one
    { 2 * stroke, stroke, stroke, -0.5 * stroke + drop },      -- the tail's first step to the centre
    { 2 * stroke, stroke, 0, -1.5 * stroke + drop },           -- and the second, under the first
  }
  if full then parts[#parts + 1] = { 2 * stroke, stroke, 0, -3.5 * stroke } end  -- the dot
  local shiftX = (bw % 2 == 0) and 0 or 0.5
  local shiftY = (bh % 2 == 0) and 0 or 0.5
  for i, d in ipairs(mark) do
    local p = parts[i]
    if p then
      local x, y = (p[3] + shiftX) * u, (p[4] + shiftY) * u
      d:ClearAllPoints()
      d:SetPoint("CENTER", host, "CENTER", x, y)
      d:SetSize(p[1] * u, p[2] * u)
      d:Show()
      local sh = mark.shadow[i]
      if sh then
        -- A pixel of ground on every side, the ends included, the same rule the other drawn marks
        -- follow. The bowl's ground eats one of the pixels inside its own opening from every side, the
        -- way the shackle's does, and the four that are left are what the hook is read by. The parts
        -- of the tail share their edges with the side above them and with each other, so the grounds
        -- they lay over one another are hidden behind the ink and the band that reads is the one
        -- around the whole shape and nothing else.
        sh:ClearAllPoints()
        sh:SetPoint("CENTER", host, "CENTER", x, y)
        sh:SetSize((p[1] + 2) * u, (p[2] + 2) * u)
        sh:Show()
      end
    else
      d:Hide()
      if mark.shadow[i] then mark.shadow[i]:Hide() end
    end
  end
end

-- Drawn down-arrow (the clean-up / sort action), for the same reason as the X, the plus and the lock:
-- a mark drawn here can never be missing from the font the player picked, and it carries its own ground.
-- The head is a stack of 1px-tall bars whose width grows by two a row -- the staircase a pixel font draws
-- a 45-degree edge as, and the only diagonal this file makes without turning a bar. The stem is one
-- vertical bar from a row inside the head up to the top. Each white part grows a 1px silhouette on every
-- side, the lock's rule, and the parts share edges so the grounds merge into one outline.
-- The head's row count follows the box, so the textures are pooled and reused per fit, not made once like
-- the lock's four: a fit shows the ones it used and hides the rest. The ink lives in mark's own array so
-- TintMarkX and ShowMark reach it over ipairs, exactly as the lock's bars do.
function ns.MarkArrow(host, shadow)
  local mark = host.wpeMarkArrow
  if not mark then
    mark = { shadow = {} }
    mark.wantShadow = shadow and true or false
    host.wpeMarkArrow = mark
    host:HookScript("OnSizeChanged", function(s) ns.FitMarkArrow(s) end)
  end
  ns.FitMarkArrow(host)
  return mark
end

-- One pooled texture of a layer, made on first need. The ink pool IS mark (numeric keys), so the tint and
-- show passes walk it with ipairs; the shadow pool is mark.shadow, which ShowMark already walks. No
-- NoPixelSnap: like the question mark, the many overlapping grounds must round to the grid together, or a
-- window landed off the grid rounds them apart and the outline frays. (The plus keeps snap off for the
-- opposite reason -- two congruent bars that must share one fractional offset -- but a stack of grounds is
-- the help mark's case, not the plus'.)
local function arrowPool(host, mark, layer, i)
  local pool = (layer == "shadow") and mark.shadow or mark
  local t = pool[i]
  if not t then
    t = host:CreateTexture(nil, "ARTWORK")
    if layer == "shadow" then
      t:SetDrawLayer("ARTWORK", -1); t:SetColorTexture(0, 0, 0, 0.85)
    else
      t:SetDrawLayer("ARTWORK", 0); t:SetColorTexture(1, 1, 1, 1)
    end
    pool[i] = t
  end
  return t
end

-- Every measure is a whole count of physical pixels. The footprint matches the atlas arrow this replaces
-- (it sat at 58% of the box wide, 66% tall), so the drawn mark drops into the header at the same weight
-- and stands level with the lock and the gear. The head is even-wide so its tip lands on the box centre
-- column; the parity shift keeps every edge on the grid when the box is an odd count across.
function ns.FitMarkArrow(host)
  local mark = host and host.wpeMarkArrow
  if not mark then return end
  local w, h = host:GetWidth() or 0, host:GetHeight() or 0
  if w <= 0 or h <= 0 then return end
  local u = ns.PX(host, 1)
  local bw = math.max(8, math.floor(w / u + 0.5))
  local bh = math.max(8, math.floor(h / u + 0.5))

  -- A per-button scale changes only the mark, not its hit box or the other arrows.
  local scale = host.wpeArrowScale or 1
  local headW = evenCount(bw * 0.34 * scale, 6)
  if headW > bw - 2 then headW = headW - 2 end
  local rows = headW / 2                         -- widths 2,4,...,headW over `rows` rows -> 45-degree sides
  local height = evenCount(bh * 0.40 * scale, rows + 2)  -- total height, floored so a little stem always clears the head
  if height > bh - 2 then height = height - 2 end
  local halfH = height / 2
  local stemW = evenCount(bw * 0.14 * scale, 2)

  local shiftX = (bw % 2 == 0) and 0 or 0.5
  local shiftY = (bh % 2 == 0) and 0 or 0.5

  local ni, ng = 0, 0
  local function place(wd, ht, x, y)
    ni = ni + 1
    local d = arrowPool(host, mark, "ink", ni)
    d:ClearAllPoints()
    d:SetPoint("CENTER", host, "CENTER", (x + shiftX) * u, (y + shiftY) * u)
    d:SetSize(wd * u, ht * u); d:Show()
    if mark.wantShadow then
      ng = ng + 1
      local sh = arrowPool(host, mark, "shadow", ng)
      sh:ClearAllPoints()
      sh:SetPoint("CENTER", host, "CENTER", (x + shiftX) * u, (y + shiftY) * u)
      sh:SetSize((wd + 2) * u, (ht + 2) * u); sh:Show()
    end
  end

  -- Head: row 0 is the tip (narrow, at the bottom), the last row is the widest (the shoulders). y runs up
  -- from the box centre, so the tip sits at -halfH and the head climbs from there.
  for r = 0, rows - 1 do
    place(2 + 2 * r, 1, 0, -halfH + 0.5 + r)
  end
  -- Stem: from one row up into the head (so it overlaps and the grounds merge) to the top edge.
  local stemBottom = (-halfH + rows) - 1
  local stemTop = halfH
  place(stemW, stemTop - stemBottom, 0, (stemTop + stemBottom) / 2)

  for i = ni + 1, #mark        do mark[i]:Hide() end
  for i = ng + 1, #mark.shadow do mark.shadow[i]:Hide() end
end

function ns.ShowMark(host, on)
  local mark = host.wpeMarkX or host.wpeMarkPlus or host.wpeMarkMinus or host.wpeMarkLock or host.wpeMarkCaret
     or host.wpeMarkHelp or host.wpeMarkArrow
  if not mark then return end
  on = on and true or false
  for _, d in ipairs(mark) do d:SetShown(on) end
  if mark.shadow then for _, sh in ipairs(mark.shadow) do sh:SetShown(on and not mark.bare) end end
  if mark.hole then for _, d in ipairs(mark.hole) do d:SetShown(on) end end
end

-- The dark ground a header mark is read against. Text gets one from the font's outline, drawn marks from their
-- shadow bars, a texture from neither: of the header's six art marks only the two whose atlas carries a baked
-- shadow had any ground, so the rest sat flat beside a row of outlined marks. This is the same separator drawn
-- under an icon -- a black copy of the icon's own art, one pixel proud on every side. The copy takes the icon's
-- alpha on every repaint, so a dimmed mark dims its ground with it; the art is never touched, and the ground is
-- tied to the icon's centre, so whatever moves or resizes the art carries it along.
function ns.IconSilhouette(host, icon)
  if not (host and icon) then return end
  local sh = host.wpeIconShadow
  if not sh then
    sh = host:CreateTexture(nil, "ARTWORK")
    sh:SetDrawLayer("ARTWORK", -1)
    sh:SetColorTexture(0, 0, 0, 0.85)
    host.wpeIconShadow = sh
    local atlas = icon.GetAtlas and icon:GetAtlas()
    if atlas then
      sh:SetAtlas(atlas, false)
    else
      local file = icon:GetTexture()
      if file then sh:SetTexture(file) else sh:Hide() end
    end
    -- The art assignment above replaces the black fill, so the copy is
    -- blackened back here: without this the "silhouette" is a full-colour
    -- duplicate peeking out, which reads as a lit rim (the sell coin looked
    -- active at rest for exactly this reason).
    sh:SetVertexColor(0, 0, 0)
    sh:SetAlpha(icon:GetAlpha())
    sh:SetPoint("CENTER", icon, "CENTER")
    local paint = host.wpeIconPaint
    host.wpeIconPaint = function(s)
      if paint then paint(s) end
      sh:SetAlpha(icon:GetAlpha())
      ns.FitIconShadow(s)
    end
    host:HookScript("OnSizeChanged", function(s) ns.FitIconShadow(s) end)
  end
  ns.FitIconShadow(host)
  return sh
end

-- Proud of the art on every side, the ends included, the way the marks' bars grow over their
-- strokes. The size is put back on the pixel grid after the growth: an odd icon plus two physical
-- pixels is not a whole number of pixels, and a copy left between two of them is a grey edge the
-- mark around it does not have.
function ns.FitIconShadow(host)
  local sh = host and host.wpeIconShadow
  local icon = host and host.icon
  if not (sh and icon) then return end
  local w, h = icon:GetWidth() or 0, icon:GetHeight() or 0
  if w <= 0 or h <= 0 then return end
  local u = ns.PX(host, 1)
  sh:SetSize(ns.SnapValue(host, w + 2 * u), ns.SnapValue(host, h + 2 * u))
end

function ns.CreateGlyphButton(parent, glyph, size, dark)
  local b = ns.CreateButton(parent, glyph, size or 22, size or 22, nil, dark)
  -- The face is handed over as a file and never as a font object. A string that rides an
  -- object goes on drawing the face that object held when its text was written, so a font
  -- picked in the settings reached these buttons only after a reload: GetFont answered with
  -- the new file while the mark on screen stayed in the old one. This is the dress at
  -- creation; the size pass over the header applies the file again on every font change,
  -- which is what keeps the mark in step with the rest of the window. Repaint puts the ink
  -- back, since a face change can take the colour with it.
  b.Text:SetFont(ns.Fonts:Current(), math.max(16, math.floor((size or 22) * 0.74)), ns.OutlineFlags())
  b:Repaint()
  if glyph == "×" or glyph == "+" or glyph == "-" or glyph == "lock" or glyph == "?" or glyph == "arrow" then
    b.Text:SetText("")
    if glyph == "lock" then ns.MarkLock(b, true)
    elseif glyph == "+" then ns.MarkPlus(b, true)
    elseif glyph == "-" then ns.MarkMinus(b, true)
    elseif glyph == "?" then ns.MarkHelp(b, true)
    elseif glyph == "arrow" then ns.MarkArrow(b, true)
    else ns.MarkX(b) end
    -- The hover shows in the box edge (SetEdge above), never in the mark ink: a cross or a plus kept its
    -- colour under the pointer instead of flashing accent, which read as the mark being painted over. The
    -- rest colour is the state's -- faint when off duty, the window's own ink otherwise.
    b.wpeIconPaint = function(s)
      ns.TintMarkX(s, s.offDuty and "faint" or ((dark == true or dark == "icon") and "overlay" or "text"))
    end
    b.wpeIconPaint(b)
  end
  return b
end

-- The cog that opens the settings: the same art in all three windows, the same share of the header box,
-- the same pointer ink. The bags and the bank chain it to the close button; the pocket places it in its
-- own layout, so the anchor is optional.
-- Why a texture and not a |T...|t escape inside the label: a texture inside a string has no shadow to be
-- given, so the art sat flat on the band while every mark around it carried its own ground. On the icon
-- path IconSilhouette can lay that ground.
-- The art is 128x128 like the bag and the chest beside it, not the 16x16 pixel sprite it used to be: same soft
-- silhouette, a white face with a diagonal fall-off, a grey slab under it and the rim picked out only on the lit
-- side, so the three marks read as one set. Six wide teeth, not eight narrow ones -- at 22 physical pixels eight
-- teeth dissolve into a dashed circle, which is why the old sprite had to be blocky to stay legible.
-- The tip takes the key, not the word, so a language switch reaches it without a reload.
function ns.GearButton(parent, close, box)
  local gear = ns.CreateGlyphButton(parent, "", box, "icon")
  if close then gear:SetPoint("TOPRIGHT", close, "TOPLEFT", -4, 0) end
  gear:SetScript("OnClick", function() if ns.Options then ns.Options:Toggle() end end)
  ns.AddTip(gear, "Settings", "top")
  local icon = gear:CreateTexture(nil, "ARTWORK")
  icon:SetTexture([[Interface\AddOns\Warpee\Media\Icons\gear.tga]])
  icon:SetPoint("CENTER")
  gear.icon = icon
  gear.iconPct = 70
  gear.wpeIconPaint = function(s)
    if not s.icon then return end
    local hot = s.wpeHot and not s.offDuty
    s.icon:SetVertexColor(Theme:C(hot and "text" or "dim"))
  end
  gear.wpeIconPaint(gear)
  ns.IconSilhouette(gear, icon)
  return gear
end

-- The heading of a category group, drawn the same way over the bags' own content and the bank's. A click
-- folds the group; Shift folds or unfolds every group at once. `relayout` is the window's own pass, run
-- after the fold changed, so the two windows need not share anything else about their layout.
function ns.CreateSectionHead(parent, relayout)
  local b = CreateFrame("Button", nil, parent)
  b:RegisterForClicks("LeftButtonUp")
  b:SetScript("OnClick", function(s)
    if not s.wpeEntry then return end
    if IsShiftKeyDown() then
      ns.Categories:SetAllFolded(not ns.Categories:Folded(s.wpeEntry))
    else
      ns.Categories:ToggleFold(s.wpeEntry)
    end
    if relayout then relayout() end
  end)
  -- No hover recolour. Enter used to lift the caret to the accent and repaint the label accentInk, and
  -- leave painted the label azure -- a hard-coded blue that then stayed until the next layout repainted
  -- it, so a group name went pink on the way in and blue on the way out. The label keeps whatever ink the
  -- window painted, which for the bags is the accent at CAT_INK, and the caret keeps its resting tint.
  return b
end

-- A header row is chained button to button, and a hidden frame keeps its points, so a
-- gap stays where it was. Re-chain the row through the shown ones only and hand back the
-- last one, which is the left edge whatever is hidden.
-- The list must have no nil holes: ipairs stops at the first one, leaving every button
-- behind it at its old anchor. Callers build the row as they go and skip absent buttons.
function ns.FlowRow(host, x, y, gap, list)
  local prev
  for _, b in ipairs(list) do
    if b and b:IsShown() then
      b:ClearAllPoints()
      if prev then
        ns.SnapPoint(b, "TOPRIGHT", prev, "TOPLEFT", -(gap or 4), 0)
      else
        ns.SnapPoint(b, "TOPRIGHT", host, "TOPRIGHT", x, y)
      end
      prev = b
    end
  end
  return prev
end

local function boxTex(box, layer)
  local t = box:CreateTexture(nil, layer or "BORDER")
  t:SetColorTexture(1, 1, 1, 1)
  return t
end

function ns.CreateCheckBox(parent, side)
  local box = CreateFrame("Frame", nil, parent)
  ns.SnapBox(box, side or 18, side or 18, true)
  local fill = boxTex(box, "BACKGROUND")
  fill:SetAllPoints(box)
  local mark = boxTex(box, "ARTWORK")
  mark:SetAllPoints(box)
  mark:Hide()
  local e = {}
  e[1] = boxTex(box, "OVERLAY"); e[1]:SetPoint("TOPLEFT");    e[1]:SetPoint("TOPRIGHT");    ns.PixelLine(e[1], 1)
  e[2] = boxTex(box, "OVERLAY"); e[2]:SetPoint("BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT"); ns.PixelLine(e[2], 1)
  e[3] = boxTex(box, "OVERLAY"); e[3]:SetPoint("TOPLEFT");    e[3]:SetPoint("BOTTOMLEFT");  ns.PixelLine(e[3], 1, "w")
  e[4] = boxTex(box, "OVERLAY"); e[4]:SetPoint("TOPRIGHT");   e[4]:SetPoint("BOTTOMRIGHT"); ns.PixelLine(e[4], 1, "w")
  box.fill, box.edges, box.mark = fill, e, mark
  box.fillKey, box.edgeKey, box.markKey = "slot", "stroke", "accent"
  box.Repaint = function(s)
    s.fill:SetVertexColor(Theme:C(s.fillKey))
    for _, x in ipairs(s.edges) do x:SetVertexColor(Theme:C(s.edgeKey)) end
    s.mark:SetVertexColor(Theme:C(s.markKey))
  end
  box.SetKeys = function(s, fillKey, edgeKey, markKey)
    s.fillKey = fillKey or s.fillKey
    s.edgeKey = edgeKey or s.edgeKey
    s.markKey = markKey or s.markKey
    s:Repaint()
  end
  ns.PixelJob(box, function(s) s:Repaint() end, "checkbox")
  Theme:Track(box, function(s) s:Repaint() end)
  return box
end

function ns.CreateTextButton(parent, size)
  local b = CreateFrame("Button", nil, parent)
  local fs = b:CreateFontString(nil, "OVERLAY")
  fs:SetFontObject(ns.Fonts:Object(size or 10, ns.OutlineFlags()))
  fs:SetPoint("CENTER")
  b.Text = fs
  b.Paint = function(s)
    local key = (not s.wpeOn and "faint") or (s.wpeHot and "accent") or "azure"
    -- A verb set on a heading's own line borrows the heading's ink: azure lifted where it would otherwise
    -- read as an item number under the caption beside it. Only the resting colour is lifted; hover and the
    -- off state keep the colours that make them read as states.
    if s.wpeHeadingInk and key == "azure" then s.Text:SetTextColor(ns.HeadingInk(key))
    else s.Text:SetTextColor(Theme:C(key)) end
  end
  b.SetOn = function(s, on)
    s.wpeOn = on and true or nil
    s:Paint()
  end
  b:SetScript("OnEnter", function(s) s.wpeHot = true; s:Paint() end)
  b:SetScript("OnLeave", function(s) s.wpeHot = nil; s:Paint() end)
  Theme:Track(b, function(s) s:Paint() end)
  b:Paint()
  return b
end

local linkBoxes = {}

-- Link insertion rides the game's dispatcher. The item modified click goes through
-- ChatFrameUtil.InsertLink, which hands the link to whichever frame it knows about: the macro
-- editor, the professions search, the communities chat, the chat itself, the auction house. The
-- hook sits on that dispatcher and keeps the older ChatEdit_InsertLink global as a fallback. Both
-- are hooksecurefunc: the game's function runs first and untouched, ours only reads its argument
-- afterwards.
local function linkInto(text)
  if type(text) ~= "string" then return false end
  for _, box in ipairs(linkBoxes) do
    if box:IsVisible() and box:HasFocus() then
      local out
      if box.wpeLinkID then
        -- The bare numeric item id: the only id-mode box (the category pin adder) is numeric, so it takes
        -- the number itself, not the item:… string a shift-click carries.
        local link = text:match("|H(item:[^|]+)|h") or text:match("^(item:[^|%s]+)")
        out = link and link:match("^item:(%d+)")
      else
        out = text:match("%[(.-)%]")
      end
      if not out or out == "" then return false end
      box:SetText(out)
      return true
    end
  end
  return false
end

if ChatFrameUtil and ChatFrameUtil.InsertLink then
  hooksecurefunc(ChatFrameUtil, "InsertLink", linkInto)
end
if ChatEdit_InsertLink then
  hooksecurefunc("ChatEdit_InsertLink", linkInto)
end

-- Register any edit box built outside CreateSearchBox to take a shift-clicked item link off the same
-- dispatcher. idMode true hands the box the bare item:... string, for a caller that wants the id;
-- false the bracketed name, like the search boxes. The category pin adder uses the id mode so a
-- shift-click on a bag item files it, no id typed by hand.
function ns.RegisterLinkBox(box, idMode)
  box.wpeLinkID = idMode and true or nil
  linkBoxes[#linkBoxes + 1] = box
end

-- The typed fields share one empty-state rule and one clear control. The hint is a caption for an
-- empty, unfocused field: it leaves as soon as the caret lands in the box and comes back only if the box
-- is still empty when the focus leaves, so the caret never sits on top of it. The clear mark is the small
-- ringed cross at the field's trailing edge, shown only while there is text to clear; it is this addon's
-- own raster glyph (Media\Icons\clear.tga), tinted from the theme like the other marks.
local CLEAR_PATH = "Interface\\AddOns\\Warpee\\Media\\Icons\\clear"

-- The clear mark's side follows the field's density step: compact and medium fields keep 14, the roomy
-- field (icon size 44-56) takes 18. 12 washed out on the compact field; 16 still read small on the roomy one.
local function fieldClearSide(h)
  if (h or 22) >= 24 then return 18 end
  return 14
end

function ns.SetupField(box, hint, opts)
  opts = opts or {}
  hint = hint or box.Hint
  if hint then box.Hint = hint end
  if not box.wpeClear then
    local host = opts.host or box
    local clear = CreateFrame("Button", nil, host)
    if opts.anchor then
      opts.anchor(clear)
    else
      ns.SnapPoint(clear, "RIGHT", box, "RIGHT", -5, 0)
    end
    -- The mark follows the field's density step and resizes with it (12 washed out on the compact field).
    local function sizeClear()
      local side = fieldClearSide(box:GetHeight())
      ns.SnapSize(clear, side, side)
    end
    sizeClear()
    box:HookScript("OnSizeChanged", sizeClear)
    clear:RegisterForClicks("LeftButtonUp")
    local tex = clear:CreateTexture(nil, "ARTWORK")
    tex:SetTexture(CLEAR_PATH)
    tex:SetAllPoints(clear)
    clear.icon = tex
    local function paint()
      local r, g, b = Theme:C(clear.wpeHot and "text" or "dim")
      tex:SetVertexColor(r, g, b)
    end
    clear.Repaint = paint
    Theme:Track(clear, paint)
    paint()
    clear:SetScript("OnEnter", function(s) s.wpeHot = true; paint() end)
    clear:SetScript("OnLeave", function(s) s.wpeHot = nil; paint() end)
    clear:SetScript("OnClick", function()
      box:SetText("")
      if box.SetFocus then box:SetFocus() end
      if box.RefreshField then box:RefreshField() end
    end)
    clear:Hide()
    box.wpeClear = clear
  end
  local function refresh(s)
    local empty = (s:GetText() or "") == ""
    if hint then hint:SetShown(empty and not s:HasFocus()) end
    if box.wpeClear then box.wpeClear:SetShown(not empty) end
  end
  box.RefreshField = refresh
  box:HookScript("OnTextChanged", refresh)
  box:HookScript("OnEditFocusGained", refresh)
  box:HookScript("OnEditFocusLost", refresh)
  refresh(box)
  return box.wpeClear
end

function ns.CreateSearchBox(parent, onChanged, hintKey)
  local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
  ns.SnapBox(box, nil, 22)
  ns.PixelBackdrop(box)
  ns.SetBg(box, Theme:C(Theme:IsLight() and "slot" or "bg"))
  ns.SetEdge(box, Theme:C("stroke"))
  Theme:Track(box, function(s)
    ns.SetBg(s, Theme:C(Theme:IsLight() and "slot" or "bg"))
    s:SetTextColor(Theme:C("text"))
    if not s:HasFocus() then ns.SetEdge(s, Theme:C("stroke")) end
  end)
  box:SetFont(ns.Fonts:Current(), 13, ns.OutlineFlags())
  box:SetTextColor(Theme:C("text"))
  box:SetTextInsets(8, 28, 0, 0)
  box:SetAutoFocus(false)

  -- The hint sits in the faint ink the settings search uses: it is a prompt, not text already typed.
  local hint = Theme:Label(box, 13, "faint")
  hint:SetPoint("LEFT", 8, 0)
  ns.LocalText(hint, hintKey or "Search")
  box.Hint = hint

  box:SetScript("OnTextChanged", function(s)
    if onChanged then onChanged(s:GetText()) end
  end)
  box:SetScript("OnEditFocusGained", function(s) ns.SetEdge(s, Theme:C("accent")) end)
  box:SetScript("OnEditFocusLost", function(s) ns.SetEdge(s, Theme:C("stroke")) end)
  box:SetScript("OnEscapePressed", function(s) s:SetText(""); s:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
  ns.SetupField(box, hint)
  linkBoxes[#linkBoxes + 1] = box
  return box
end

-- An item-id field: a number box that takes digits only, with a live preview of the item the id names -- its
-- icon, then its name -- so what was typed is seen to resolve before it is committed. The "+" plate beside it is
-- the same "add one of these" control the racks lead with, and Enter does the same; a shift-clicked item link
-- lands as its bare id (RegisterLinkBox above). Two callers read it, the category editor's pin entry and the
-- pocket's picks panel, written once here so the two cannot drift into two different fields.
-- opts: hint (localized empty-state key, which owns the field until a digit lands), height (the frame stands 6
-- taller), boxWidth, font, smallFont (default one less than font), onCommit(id) from Enter and from "+".
function ns.CreateIdField(parent, opts)
  opts = opts or {}
  local boxW = opts.boxWidth or 56
  local boxH = opts.height or 22
  local numSize = opts.font or 14
  local small = opts.smallFont or (numSize - 1)
  local clearSide = fieldClearSide(boxH)

  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  ns.SnapBox(f, nil, boxH + 6)
  ns.PixelBackdrop(f)
  -- The whole field carries a field/drop-zone border, so at rest it reads as "put something here" rather
  -- than as a bare label: it brightens on hover and while a piece rides the cursor, the two ways in.
  local function paint(s)
    local live = s.wpeHot or s.wpeDrag
    ns.SetBg(s, Theme:C(live and "panelHi" or "bg"))
    -- Focus lights only the border: the fill stays the resting one, the way the search fields read.
    local lit = live or s.wpeFocus
    local er, eg, eb = Theme:C(lit and "accent" or "strokeSoft")
    ns.SetEdge(s, er, eg, eb, lit and 1 or 0.6)
  end
  f.Repaint = paint
  paint(f)
  Theme:Track(f, paint)
  f:EnableMouse(true)
  f:SetScript("OnEnter", function(s) s.wpeHot = true; paint(s) end)
  f:SetScript("OnLeave", function(s) s.wpeHot = nil; paint(s) end)
  -- The number box is only as wide as the digits need, so a click anywhere else on the field
  -- would land on the frame and never reach it: hand the focus over instead.
  f:SetScript("OnMouseDown", function(s, btn) if btn == "LeftButton" then s.box:SetFocus() end end)

  -- Left: the number box, borderless — the frame is the field, this is only where the digits land. Numeric,
  -- so a stray letter never sits in a field that means an item id, and the preview never eats the width the
  -- typed number needs.
  local box = CreateFrame("EditBox", nil, f)
  box:SetPoint("LEFT", 10, 0)
  box:SetWidth(boxW)
  box:SetHeight(boxH)
  box:SetFont(ns.Fonts:Current(), numSize, ns.OutlineFlags())
  box:SetTextColor(Theme:C("text"))
  box:SetAutoFocus(false)
  box:SetNumeric(true)
  box:SetMaxLetters(6)
  box:SetScript("OnEditFocusGained", function() f.wpeFocus = true; paint(f) end)
  box:SetScript("OnEditFocusLost", function() f.wpeFocus = nil; paint(f) end)
  f.box = box

  -- One empty-state hint that names the way in, spanning the field so a long translation has room: it owns
  -- the field until a digit lands.
  local ph = Theme:Label(f, small, "faint")
  ph:SetPoint("LEFT", box, "LEFT", 0, 0)
  ph:SetPoint("RIGHT", f, "RIGHT", -8, 0)
  ph:SetJustifyH("LEFT")
  ph:SetWordWrap(false)
  ns.LocalText(ph, opts.hint or "Add ID")
  f.hint = ph

  -- The hairline shows only once something is typed: while the field is empty the hint owns the whole
  -- width, so a divider mid-hint would read as a break in the sentence.
  local div = Theme:Rect(f, "strokeSoft", "ARTWORK")
  ns.PixelLine(div, 1, "w")
  -- The clear mark sits in the flow right after the digits, so the divider and the preview follow it:
  -- digits, a small gap, the cross, then the hairline and the item preview.
  local clearGap = 5
  div:Hide()
  f.div = div

  -- Right of the divider: the live preview of the item the id names — its icon, then its name. Empty until
  -- a valid id resolves.
  local ic = f:CreateTexture(nil, "ARTWORK")
  ns.SnapSize(ic, boxH - 6, boxH - 6)
  ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  ic:Hide()
  f.ic = ic

  -- The divider and the preview follow the clear mark, and the mark changes side with the field's
  -- density step: keep both points together so a taller box moves them out with the larger mark.
  local function positionFlow()
    div:SetPoint("TOPLEFT", box, "TOPRIGHT", clearSide + 10, -2)
    div:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", clearSide + 10, 2)
    ic:SetPoint("LEFT", box, "RIGHT", clearSide + 18, 0)
  end
  positionFlow()
  local name = Theme:Label(f, small, "text")
  name:SetPoint("LEFT", ic, "RIGHT", 5, 0)
  name:SetPoint("RIGHT", f, "RIGHT", -30, 0)
  name:SetJustifyH("LEFT")
  name:SetWordWrap(false)
  name:Hide()
  f.name = name

  -- The commit control, lit once the id resolves. A "+" plate, the same "add one" affordance the rule row
  -- and the rack lead with, so it reads without a glyph the addon font may not carry.
  local ok = ns.CreateGlyphButton(f, "+", 16)
  -- 2px arms. The 16px plate is even, so snapParity keeps an even arm clean at 2 (an odd 3 would round up
  -- to 4 on this plate -- the symmetry trap the chip-add plus dodges with an odd plate).
  ok.wpeMarkW = 2
  ns.FitMarkPlus(ok)
  ns.SnapPoint(ok, "RIGHT", f, "RIGHT", -3, 0)
  ok:Hide()
  f.ok = ok

  -- Hidden ruler in the number's own font. The field reserves the width of six digits from the start,
  -- so the cross and the divider stay put while a full id is typed.
  local measure = Theme:Label(f, numSize, "text")
  measure:Hide()

  local function fitBox()
    measure:SetText(box:GetText() or "")
    local want = measure:GetStringWidth() + 14
    measure:SetText("000000")
    want = math.max(want, measure:GetStringWidth() + 14)
    local room = (f:GetWidth() or 0) - (114 + clearSide)
    if room < boxW then room = boxW end
    if want < boxW then want = boxW end
    if want > room then want = room end
    box:SetWidth(want)
  end

  local function preview()
    local text = box:GetText() or ""
    fitBox()
    local id = tonumber(text)
    if not id and text ~= "" then id = C_Item.GetItemInfoInstant(text) end
    local empty = text == ""
    if box.RefreshField then box:RefreshField() else ph:SetShown(empty) end
    div:SetShown(not empty)
    if id and id > 0 then
      local tex = ns.PinIcon(id)
      local nm = ns.PinName(id)
      if tex and nm then
        ic:SetTexture(tex); ic:Show()
        name:SetText(nm); name:Show()
        ok:Show()
        f.wpeId = id
        return
      end
    end
    -- Nothing valid yet: no icon, no name, no tick.
    ic:Hide(); name:Hide(); ok:Hide()
    f.wpeId = nil
  end
  f.Preview = preview

  local function commit()
    local id = f.wpeId
    if id and opts.onCommit then opts.onCommit(id) end
    box:SetText(""); box:ClearFocus(); preview()
  end
  f.Commit = commit
  box:SetScript("OnTextChanged", preview)
  box:SetScript("OnEnterPressed", commit)
  box:SetScript("OnEscapePressed", function(s) s:SetText(""); s:ClearFocus(); preview() end)
  ok:SetScript("OnClick", commit)
  ns.RegisterLinkBox(box, true)
  ns.SetupField(box, ph, {
    host = f,
    anchor = function(b) ns.SnapPoint(b, "LEFT", box, "RIGHT", clearGap, 0) end,
  })
  f.clear = box.wpeClear

  -- The face travels with the call: a pin entry is rebuilt with its page, but the pocket's panel is not, so
  -- the pocket hands its density font through on every paint.
  f.ApplyFont = function(s, path, num, sm)
    numSize, small = num or numSize, sm or small
    local fp = path or ns.Fonts:Current()
    box:SetFont(fp, numSize, ns.OutlineFlags())
    measure:SetFont(fp, numSize, ns.OutlineFlags())
    ph:SetFont(fp, small, ns.OutlineFlags())
    name:SetFont(fp, small, ns.OutlineFlags())
    fitBox()
  end
  -- The box height again, for a caller whose density moves: the pocket's panel is laid out on every paint
  -- and its step changes with the pocket's size, so the frame and the preview icon follow the box.
  f.SetBoxHeight = function(s, h)
    boxH = h
    clearSide = fieldClearSide(h)
    box:SetHeight(h)
    ns.SnapSize(ic, h - 6, h - 6)
    positionFlow()
    ns.SnapBox(s, nil, h + 6)
    fitBox()
  end
  fitBox()
  return f
end

function ns.MirrorSearch(from, text)
  if ns.searchSyncing then return end
  if not (WarpeeDB and WarpeeDB.searchLink) then return end
  local B, K = ns.Bags, ns.Bank
  local other
  if from == "bags" then
    other = K and K.frame and K.frame:IsShown() and K.search
  else
    other = B and B.frame and B.frame:IsShown() and B.search
  end
  if not other then return end
  text = text or ""
  if other:GetText() == text then return end
  ns.searchSyncing = true
  other:SetText(text)
  ns.searchSyncing = false
end

function ns.ClearSearch(box)
  if not (box and WarpeeDB and WarpeeDB.searchClear) then return end
  if box:GetText() == "" then return end
  box:SetText("")
  box:ClearFocus()
end
