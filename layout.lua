-- ui-layout-template.lua -- engine part 2 of 6: layout.lua, copy as layout.lua after style.lua
local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle

UIStyle.REF_HEIGHT, UIStyle.SCALE_MIN, UIStyle.SCALE_MAX = 1080, 0.45, 2.0
UIStyle.userScale, UIStyle.MOVE_STEP = 1, 8

local function clamp(v, lo, hi)
	return math.max(lo, math.min(hi, v))
end

---@param uiParentScale number
---@param user? number
---@return number
function UIStyle.ScaleFor(uiParentScale, user)
	return clamp(768 / (UIStyle.REF_HEIGHT * uiParentScale) * (user or 1), UIStyle.SCALE_MIN, UIStyle.SCALE_MAX)
end

UIStyle.TEXT_FLOOR_PX = 9

---@param smallSize? number
---@param physHeight? number
---@return number
function UIStyle.TextFloorScale(smallSize, physHeight)
	if not (smallSize and physHeight) or smallSize <= 0 or physHeight <= 0 then
		return 1
	end
	return UIStyle.TEXT_FLOOR_PX * UIStyle.REF_HEIGHT / (smallSize * physHeight)
end

---@param padEnabled boolean
---@param smallSize? number
---@param physHeight? number
---@return number
function UIStyle.SuggestedScale(padEnabled, smallSize, physHeight)
	return math.max(padEnabled and 1.5 or 1, UIStyle.TextFloorScale(smallSize, physHeight))
end

local function smallFontSize()
	return _G.GameFontNormalSmall and select(2, _G.GameFontNormalSmall:GetFont())
end

local function physicalHeight()
	return _G.GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
end

---@return number
function UIStyle.TextFloor()
	return UIStyle.TextFloorScale(smallFontSize(), physicalHeight())
end

---@param windowScale? number
---@return number
function UIStyle.EffectiveUserScale(windowScale)
	return math.max(UIStyle.userScale * (windowScale or 1), UIStyle.TextFloor())
end

---@return number
function UIStyle.FirstRunScale()
	return UIStyle.SuggestedScale(false, smallFontSize(), physicalHeight())
end

local scaled = setmetatable({}, { __mode = "k" })
local placed = setmetatable({}, { __mode = "k" })

---@param frame table
---@param save? table
---@return number
function UIStyle.Scalable(frame, save)
	local prev = type(scaled[frame]) == "table" and scaled[frame] or nil
	scaled[frame] = { save = save or false, fitW = prev and prev.fitW, fitH = prev and prev.fitH }
	local scale = UIStyle.ScaleFor(UIParent:GetEffectiveScale(), UIStyle.EffectiveUserScale(save and save.scale))
	frame:SetScale(scale)
	return scale
end

-- Fit a wide/tall window inside the viewport without breaking the 9 px readable text floor.
---@param frame table
---@param designW number
---@param designH number
---@param save? table
---@return number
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

---@param frame table
---@param width number
---@param height number
---@return number
function UIStyle.FitScale(frame, width, height, userScale)
	return UIStyle.FitToScreen(frame, width, height, { scale = userScale or 1 })
end

---@param frame table
---@param left number
---@param right number
---@param top number
---@param bottom number
function UIStyle.ClampInsets(frame, left, right, top, bottom)
	if frame.SetClampedToScreen then
		frame:SetClampedToScreen(true)
	end
	if frame.SetClampRectInsets and UIStyle.CanAccess(left, right, top, bottom) then
		frame:SetClampRectInsets(left or 0, right or 0, top or 0, bottom or 0)
	end
end

-- Pin TOPLEFT anchor before bottom-right resizing so top-left never shifts.
---@param frame table
---@return boolean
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

---@param fx number
---@param fy number
---@return table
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

---@param frame table
---@param save table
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

---@param left number
---@param right number
---@param bottom number
---@param top number
---@param width number
---@param height number
---@param margin number
---@return number, number
function UIStyle.SafeShift(left, right, bottom, top, width, height, margin)
	local mx, my = width * margin, height * margin
	local dx = math.max(0, mx - left) - math.max(0, right - (width - mx))
	local dy = math.max(0, my - bottom) - math.max(0, top - (height - my))
	return dx, dy
end

UIStyle.safeMargin = 0

---@param frame table
---@param save? table
---@param default? table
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

---@param frame table
---@param save table
---@param default? table
---@return boolean
function UIStyle.ResetPlacement(frame, save, default)
	if UIStyle.Locked() then
		return false
	end
	save.point, save.x, save.y, save.w, save.h, save.angle = nil, nil, nil, nil, nil, nil
	if frame and frame.isMinimapButton and type(frame.ResetAngle) == "function" then
		frame:ResetAngle()
		return true
	end
	local defaultW = (default and default.w) or frame.defaultW
	local defaultH = (default and default.h) or frame.defaultH
	if defaultW and defaultH and frame.SetSize then
		frame:SetSize(defaultW, defaultH)
		UIStyle.FitToScreen(frame, defaultW, defaultH, save)
	end
	UIStyle.Place(frame, nil, default)
	return true
end

local drags = setmetatable({}, { __mode = "k" })

local function restore(frame, origin, default)
	local save = origin.save
	save.point, save.x, save.y = origin.point, origin.x, origin.y
	UIStyle.Place(frame, save, default)
end

---@param frame table
---@param grip table
---@param save table
---@param default? table
function UIStyle.MakeMovable(frame, grip, save, default)
	placed[frame] = { save = save, default = default }
	frame:SetMovable(true)
	UIStyle.Place(frame, save, default)
	grip:EnableMouse(true)
	grip:RegisterForDrag("LeftButton")
	grip:SetScript("OnDragStart", function()
		if not UIStyle.Locked() then
			drags[frame] = { save = save, point = save.point, x = save.x, y = save.y, default = default }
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

-- Declarative split panes: two dark bronze boxes (or bare panes) anchored across opposing edges.
---@param parent table
---@param window? table
---@param opts? { ratio?: number, minLeft?: number, minRight?: number, gap?: number, inset?: number, top?: number, bottom?: number, bare?: boolean, alpha?: number, defaultWidth?: number }
---@return table left
---@return table right
---@return fun() relayout
function UIStyle.SplitPanes(parent, window, opts)
	opts = opts or {}
	local ratio, minLeft, minRight = opts.ratio or 0.39, opts.minLeft or 120, opts.minRight or 60
	local gap, inset = opts.gap or 8, opts.inset or 0
	local top, bottom = opts.top or inset, opts.bottom or inset
	local left = CreateFrame("Frame", nil, parent, not opts.bare and "BackdropTemplate" or nil)
	local right = CreateFrame("Frame", nil, parent, not opts.bare and "BackdropTemplate" or nil)
	if not opts.bare then
		UIStyle.Box(left, opts.alpha or UIStyle.DRAWN.middleBoxAlpha)
		UIStyle.Box(right, opts.alpha or UIStyle.DRAWN.middleBoxAlpha)
	end
	local base = (window and window.GetFrameLevel and window:GetFrameLevel())
		or (parent.GetFrameLevel and parent:GetFrameLevel())
		or 0
	local lvl = math.max(base + 2, (parent.GetFrameLevel and parent:GetFrameLevel()) or 0)
	left:SetFrameLevel(lvl)
	right:SetFrameLevel(lvl)
	left:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -top)
	left:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", inset, bottom)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", gap, 0)
	right:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, bottom)
	local function relayout(_, width)
		local raw = (type(width) == "number" and width) or (parent.GetWidth and parent:GetWidth()) or 0
		local totalW = (UIStyle.CanAccess(raw) and type(raw) == "number" and raw > 0) and raw
			or (opts.defaultWidth or 340)
		local avail = math.max(minLeft + gap + minRight, totalW - inset * 2)
		left:SetWidth(math.max(minLeft, math.floor((avail - gap) * ratio)))
	end
	if parent.HookScript then
		parent:HookScript("OnSizeChanged", relayout)
	end
	relayout()
	return left, right, relayout
end

-- Declarative equal-column grid: computes column chip width from parent width and reflows on resize.
---@param parent table
---@param children table[]
---@param opts? { cols?: number, gap?: number, gutter?: number, rowHeight?: number, minCol?: number, width?: number, autoHeight?: boolean }
---@return fun(self?: table, width?: number): number, number
---@return number totalHeight
function UIStyle.Grid(parent, children, opts)
	opts = opts or {}
	local cols = math.max(1, opts.cols or 3)
	local gap = opts.gap or UIStyle.Size("gap")
	local gutter = opts.gutter ~= nil and opts.gutter or 9
	local rowH = opts.rowHeight or UIStyle.Size("target")
	local minCol = opts.minCol or 48
	local function relayout(_, width)
		local raw = (type(width) == "number" and width) or (parent.GetWidth and parent:GetWidth()) or 0
		local paneW = (UIStyle.CanAccess(raw) and type(raw) == "number" and raw > 0) and raw or (opts.width or 300)
		local chipW = math.max(minCol, math.floor((paneW - gutter * 2 - gap * (cols - 1)) / cols))
		for index, child in ipairs(children or {}) do
			local col = (index - 1) % cols
			local row = math.floor((index - 1) / cols)
			child:ClearAllPoints()
			child:SetPoint("TOPLEFT", parent, "TOPLEFT", gutter + col * (chipW + gap), -(gutter + row * (rowH + gap)))
			child:SetSize(chipW, rowH)
		end
		local rows = #(children or {}) > 0 and math.ceil(#children / cols) or 0
		local totalH = rows > 0 and (gutter * 2 + rows * rowH + (rows - 1) * gap) or (gutter * 2)
		if opts.autoHeight ~= false and parent.SetHeight then
			parent:SetHeight(totalH)
		end
		return chipW, totalH
	end
	if parent.HookScript then
		parent:HookScript("OnSizeChanged", relayout)
	end
	local _, totalH = relayout(nil, opts.width)
	return relayout, totalH
end

-- Declarative vertical stack: anchors children top-to-bottom, dual-anchors stretch rows, returns height.
---@param parent table
---@param children table[]
---@param opts? { gap?: number, gutter?: number, top?: number, stretch?: boolean, autoHeight?: boolean }
---@return number totalHeight
function UIStyle.Stack(parent, children, opts)
	opts = opts or {}
	local gap = opts.gap or UIStyle.Size("gap")
	local gutter = opts.gutter ~= nil and opts.gutter or 9
	local y = opts.top ~= nil and opts.top or gutter
	local count = #(children or {})
	for _, child in ipairs(children or {}) do
		child:ClearAllPoints()
		child:SetPoint("TOPLEFT", parent, "TOPLEFT", gutter, -y)
		if child.stretch or opts.stretch then
			child:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -gutter, -y)
		end
		local h = (child.GetHeight and child:GetHeight()) or 0
		if not UIStyle.CanAccess(h) or type(h) ~= "number" or h <= 0 then
			h = UIStyle.Size("target")
		end
		y = y + h + gap
	end
	local totalH = count > 0 and (y - gap + gutter) or (gutter * 2)
	if opts.autoHeight and parent.SetHeight then
		parent:SetHeight(totalH)
	end
	return totalH
end

-- Right-anchored primary action with secondary buttons aligned LEFT of it on a shared center baseline.
---@param parent table
---@param primary table
---@param secondaries? table|table[]
---@param opts? { gap?: number, right?: number, bottom?: number, height?: number, minWidth?: number, maxWidth?: number }
---@return table primary
function UIStyle.ActionRow(parent, primary, secondaries, opts)
	opts = opts or {}
	local gap, right, bottom = opts.gap or UIStyle.Size("gap"), opts.right or -10, opts.bottom or 8
	local list = {}
	if secondaries then
		list = secondaries.SetPoint and { secondaries } or secondaries
	end
	local rowH = opts.height or UIStyle.Size("target")
	local function alignButton(btn)
		if btn.SetHeight then
			btn:SetHeight(rowH)
		end
		local label = btn.Text or btn.label or (btn.GetFontString and btn:GetFontString())
		if label and label.ClearAllPoints and label.SetPoint then
			label:ClearAllPoints()
			label:SetPoint("LEFT", btn, "LEFT", 8, 0)
			label:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
			if label.SetJustifyH then
				label:SetJustifyH("CENTER")
			end
		end
	end
	alignButton(primary)
	primary:ClearAllPoints()
	primary:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", right, bottom)
	if opts.minWidth and opts.maxWidth and UIStyle.FitButton then
		UIStyle.FitButton(primary, opts.minWidth, opts.maxWidth)
	end
	local prev = primary
	for _, btn in ipairs(list) do
		alignButton(btn)
		btn:ClearAllPoints()
		btn:SetPoint("RIGHT", prev, "LEFT", -gap, 0)
		prev = btn
	end
	return primary
end

-- Fit a horizontal group of buttons within groupWidth, wrapping into two rows only if labels overflow.
---@param parent table
---@param buttons table[]
---@param groupWidth number
---@param opts? { gap?: number, height?: number, rightInset?: number }
---@return number totalHeight
function UIStyle.FitButtonGroup(parent, buttons, groupWidth, opts)
	opts = opts or {}
	local count = #(buttons or {})
	if count == 0 then
		return 0
	end
	local gap = opts.gap or UIStyle.Size("gap")
	local height = opts.height or UIStyle.Size("target")
	local rightInset = opts.rightInset or -4
	local widths, total, widest = {}, 0, 0
	for i = 1, count do
		local w = UIStyle.ButtonWidthForText and UIStyle.ButtonWidthForText(buttons[i], 40)
			or ((buttons[i].GetWidth and buttons[i]:GetWidth()) or 80)
		widths[i], total, widest = w, total + w, math.max(widest, w)
	end
	local available = math.max(40, groupWidth - gap * (count - 1))
	local split = widest > available / count and total > available
	local perRow = split and math.ceil(count / 2) or count
	local rowStep = height + gap
	for first = 1, count, perRow do
		local last = math.min(first + perRow - 1, count)
		local slots = last - first + 1
		local lineWidth = math.max(40, groupWidth - gap * (slots - 1))
		local equalWidth = lineWidth / slots
		local needed, largest = 0, 0
		for i = first, last do
			needed = needed + widths[i]
			largest = math.max(largest, widths[i])
		end
		local extra = (lineWidth - needed) / slots
		local redistribute = largest > equalWidth and extra >= 0
		local y = split and (first == 1 and rowStep / 2 or -rowStep / 2) or 0
		local previous
		for i = last, first, -1 do
			local btn = buttons[i]
			btn:SetHeight(height)
			btn:SetWidth(redistribute and widths[i] + extra or equalWidth)
			btn:ClearAllPoints()
			btn:SetPoint(
				"RIGHT",
				previous or parent,
				previous and "LEFT" or "RIGHT",
				previous and -gap or rightInset,
				previous and 0 or y
			)
			previous = btn
		end
	end
	return split and (height * 2 + gap) or height
end

-- Derive window minimum width and height from the largest registered page content plus chrome gutters.
---@param pages table
---@param chromeW? number
---@param chromeH? number
---@return number minWidth
---@return number minHeight
function UIStyle.DeriveMinSize(pages, chromeW, chromeH)
	local minW, minH = 0, 0
	for _, page in pairs(pages or {}) do
		if type(page) == "table" then
			minW = math.max(minW, page.minW or 0)
			minH = math.max(minH, page.minH or 0)
		end
	end
	return minW + (chromeW or 0), minH + (chromeH or 0)
end
