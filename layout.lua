-- Scale, viewport fit, side-tab clamping, resize pinning, and 9-point placement (`layout.lua`).
local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle

UIStyle.REF_HEIGHT, UIStyle.SCALE_MIN, UIStyle.SCALE_MAX = 1080, 0.45, 2.0
UIStyle.userScale, UIStyle.MOVE_STEP = 1, 8

local function clamp(v, lo, hi)
	return math.max(lo, math.min(hi, v))
end

function UIStyle.ScaleFor(uiParentScale, user)
	return clamp(768 / (UIStyle.REF_HEIGHT * uiParentScale) * (user or 1), UIStyle.SCALE_MIN, UIStyle.SCALE_MAX)
end

UIStyle.TEXT_FLOOR_PX = 9

function UIStyle.TextFloorScale(smallSize, physHeight)
	if not (smallSize and physHeight) or smallSize <= 0 or physHeight <= 0 then
		return 1
	end
	return UIStyle.TEXT_FLOOR_PX * UIStyle.REF_HEIGHT / (smallSize * physHeight)
end

function UIStyle.SuggestedScale(padEnabled, smallSize, physHeight)
	return math.max(padEnabled and 1.5 or 1, UIStyle.TextFloorScale(smallSize, physHeight))
end

local function smallFontSize()
	return _G.GameFontNormalSmall and select(2, _G.GameFontNormalSmall:GetFont())
end

local function physicalHeight()
	return _G.GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
end

-- The floor for this screen and font, and the scale a window really uses: the slider, but never under the floor.
function UIStyle.TextFloor()
	return UIStyle.TextFloorScale(smallFontSize(), physicalHeight())
end

function UIStyle.EffectiveUserScale(windowScale)
	return math.max(UIStyle.userScale * (windowScale or 1), UIStyle.TextFloor())
end

-- What to save as the slider on first run: call it once, when the addon has no saved scale.
function UIStyle.FirstRunScale()
	return UIStyle.SuggestedScale(false, smallFontSize(), physicalHeight())
end

local scaled = setmetatable({}, { __mode = "k" })
local placed = setmetatable({}, { __mode = "k" })

-- Register a top-level frame (`save.scale` multiplies global slider); returns applied frame scale.
function UIStyle.Scalable(frame, save)
	local prev = type(scaled[frame]) == "table" and scaled[frame] or nil
	scaled[frame] = { save = save or false, fitW = prev and prev.fitW, fitH = prev and prev.fitH }
	local scale = UIStyle.ScaleFor(UIParent:GetEffectiveScale(), UIStyle.EffectiveUserScale(save and save.scale))
	frame:SetScale(scale)
	return scale
end

-- Fit a wide/tall window inside the viewport without breaking the 9 px readable text floor.
function UIStyle.FitToScreen(frame, designW, designH, save)
	local baseScale = UIStyle.Scalable(frame, save)
	scaled[frame] = { save = save or false, fitW = designW, fitH = designH }
	local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
	if not (designW and designH and sw and sh and UIStyle.CanAccess(sw, sh)) or designW <= 0 or designH <= 0 then
		return baseScale
	end
	local margin = 1 - 2 * (UIStyle.safeMargin or 0)
	local maxS = math.min((sw * margin) / designW, (sh * margin) / designH)
	local floorS = UIStyle.ScaleFor(UIParent:GetEffectiveScale(), UIStyle.TextFloor())
	if maxS > 0 then
		local applied = math.min(baseScale, math.max(floorS, maxS))
		frame:SetScale(applied)
		return applied
	end
	return baseScale
end

-- Expand right clamp inset by protruding side-tab width so tabbed shells stay on screen.
function UIStyle.ClampSideTabs(frame, tabWidth)
	if frame.SetClampedToScreen then
		frame:SetClampedToScreen(true)
	end
	if frame.SetClampRectInsets and UIStyle.CanAccess(tabWidth) then
		frame:SetClampRectInsets(0, math.max(0, tonumber(tabWidth) or 0), 0, 0)
	end
end

-- Pin TOPLEFT anchor before bottom-right resizing so top-left never shifts.
function UIStyle.PinTopLeft(frame)
	local left, top, ph = frame:GetLeft(), frame:GetTop(), UIParent:GetHeight()
	if not (left and top and ph and UIStyle.CanAccess(left, top, ph)) then
		return false
	end
	local k = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left, top - ph / k)
	return true
end

function UIStyle.RefreshScale()
	for frame, entry in pairs(scaled) do
		local save = type(entry) == "table" and entry.save or entry
		if type(entry) == "table" and entry.fitW and entry.fitH then
			UIStyle.FitToScreen(frame, entry.fitW, entry.fitH, save or nil)
		else
			UIStyle.Scalable(frame, save or nil)
		end
		local p = placed[frame]
		if p then
			UIStyle.Place(frame, p.save, p.default)
		end
	end
	UIStyle.Repaint()
end

local events = CreateFrame("Frame")
events:RegisterEvent("DISPLAY_SIZE_CHANGED")
events:RegisterEvent("UI_SCALE_CHANGED")
events:SetScript("OnEvent", UIStyle.RefreshScale)

local NAMES = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
local NINE, POINTS = {}, {}
for i, name in ipairs(NAMES) do
	NINE[i], POINTS[name] = { name, ((i - 1) % 3) * 0.5, 1 - math.floor((i - 1) / 3) * 0.5 }, true
end

function UIStyle.NearestAnchor(fx, fy)
	local best, bestDistance = NINE[5], math.huge
	for _, anchor in ipairs(NINE) do
		local d = (anchor[2] - fx) ^ 2 + (anchor[3] - fy) ^ 2
		if d < bestDistance then
			best, bestDistance = anchor, d
		end
	end
	return best
end

function UIStyle.SavePlacement(frame, save)
	local l, b, w, h = frame:GetLeft(), frame:GetBottom(), frame:GetWidth(), frame:GetHeight()
	local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
	if not (l and b and w and h and sw and sh and UIStyle.CanAccess(l, b, w, h, sw, sh)) then
		return
	end
	local k = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
	l, b, w, h = l * k, b * k, w * k, h * k
	local anchor = UIStyle.NearestAnchor((l + w / 2) / sw, (b + h / 2) / sh)
	save.point, save.x = anchor[1], (l + w * anchor[2] - sw * anchor[2]) / k
	save.y = (b + h * anchor[3] - sh * anchor[3]) / k
end

local function valid(p)
	local ok = type(p) == "table" and POINTS[p.point] and type(p.x) == "number" and type(p.y) == "number"
	return ok and p.x == p.x and p.y == p.y and math.abs(p.x) < 100000 and math.abs(p.y) < 100000
end

function UIStyle.SafeShift(left, right, bottom, top, width, height, margin)
	local mx, my = width * margin, height * margin
	local dx = math.max(0, mx - left) - math.max(0, right - (width - mx))
	local dy = math.max(0, my - bottom) - math.max(0, top - (height - my))
	return dx, dy
end

UIStyle.safeMargin = 0

function UIStyle.Place(frame, save, default)
	local p = (valid(save) and save) or (valid(default) and default) or { point = "CENTER", x = 0, y = 0 }
	frame:ClearAllPoints()
	frame:SetPoint(p.point, UIParent, p.point, p.x, p.y)
	frame:SetClampedToScreen(true)
	if UIStyle.safeMargin > 0 then
		local l, r, b, t = frame:GetLeft(), frame:GetRight(), frame:GetBottom(), frame:GetTop()
		local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
		if l and r and b and t and sw and sh and UIStyle.CanAccess(l, r, b, t, sw, sh) then
			local k = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
			local dx, dy = UIStyle.SafeShift(l * k, r * k, b * k, t * k, sw, sh, UIStyle.safeMargin)
			if dx ~= 0 or dy ~= 0 then
				frame:SetPoint(p.point, UIParent, p.point, p.x + dx / k, p.y + dy / k)
			end
		end
	end
end

function UIStyle.ResetPlacement(frame, save, default)
	if UIStyle.Locked() then
		return false
	end
	save.point, save.x, save.y = nil, nil, nil
	UIStyle.Place(frame, nil, default)
	return true
end

local drags = setmetatable({}, { __mode = "k" })

local function restore(frame, origin, default)
	local save = origin.save
	save.point, save.x, save.y = origin.point, origin.x, origin.y
	UIStyle.Place(frame, save, default)
end

function UIStyle.MakeMovable(frame, grip, save, default)
	placed[frame] = { save = save, default = default }
	frame:SetMovable(true)
	UIStyle.Place(frame, save, default)
	grip:EnableMouse(true)
	-- parity-ok: UIStyle.MakeMovable engine pairs drag with UIFocus:BeginMove controller Move mode
	grip:RegisterForDrag("LeftButton")
	-- parity-ok: UIStyle.MakeMovable engine pairs drag with UIFocus:BeginMove controller Move mode
	grip:SetScript("OnDragStart", function()
		if not UIStyle.Locked() then
			drags[frame] = { save = save, point = save.point, x = save.x, y = save.y, default = default }
			-- parity-ok: UIStyle.MakeMovable engine guarded by UIStyle.Locked
			frame:StartMoving()
		end
	end)
	grip:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		local origin = drags[frame]
		drags[frame] = nil
		if not origin then
			return
		end
		if UIStyle.InCombat() then
			restore(frame, origin, default)
		else
			UIStyle.SavePlacement(frame, save)
			UIStyle.Place(frame, save, default)
		end
	end)
end

local function cancelDrags()
	for frame, origin in pairs(drags) do
		frame:StopMovingOrSizing()
		restore(frame, origin, origin.default)
		drags[frame] = nil
	end
end

local dragWatch = CreateFrame("Frame")
dragWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
dragWatch:SetScript("OnEvent", cancelDrags)
if ns.on then
	ns.on("COMBAT_FREEZE", cancelDrags)
end

-- Controller path: the focus manager calls nudge(dx, dy), confirm() and cancel() on the returned handle.
-- Cancel restores the position the window had when the move began.
function UIStyle.BeginMove(frame, save, default)
	if UIStyle.Locked() then
		return nil
	end
	local origin = { point = save.point, x = save.x, y = save.y }
	local handle = {}
	local current = { point = "CENTER", x = 0, y = 0 }
	local point, _, _, x, y = frame:GetPoint(1)
	if not point then
		return nil
	end
	current.point, current.x, current.y = point, x, y
	function handle.nudge(dx, dy)
		if UIStyle.InCombat() then
			handle.cancel()
			return
		end
		local l, r, b, t = frame:GetLeft(), frame:GetRight(), frame:GetBottom(), frame:GetTop()
		local w, h = UIParent:GetWidth(), UIParent:GetHeight()
		if l and r and b and t and w and h and UIStyle.CanAccess(l, r, b, t, w, h) then
			local k = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
			local step = UIStyle.MOVE_STEP * k
			local mx, my = w * UIStyle.safeMargin, h * UIStyle.safeMargin
			if (dx < 0 and l * k - step < mx) or (dx > 0 and r * k + step > w - mx) then
				dx = 0
			end
			if (dy < 0 and b * k - step < my) or (dy > 0 and t * k + step > h - my) then
				dy = 0
			end
		end
		current.x = current.x + dx * UIStyle.MOVE_STEP
		current.y = current.y + dy * UIStyle.MOVE_STEP
		UIStyle.Place(frame, current, default)
	end
	function handle.confirm()
		UIStyle.SavePlacement(frame, save)
	end
	function handle.cancel()
		save.point, save.x, save.y = origin.point, origin.x, origin.y
		UIStyle.Place(frame, save, default)
	end
	return handle
end
