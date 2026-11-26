-- ui-padnav-template.lua -- engine part 6 of 6: padnav.lua, copy as padnav.lua after rows.lua
local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle

---@class PadNav
local PadNav = {}
ns.PadNav = PadNav
UIStyle.PadNav = PadNav

local KEY = {
	UP = "PADDUP",
	DOWN = "PADDDOWN",
	LEFT = "PADDLEFT",
	RIGHT = "PADDRIGHT",
	A = _G.GAMEPAD_FACE_BOTTOM or "PAD1",
	B = _G.GAMEPAD_FACE_RIGHT or "PAD2",
	X = _G.GAMEPAD_FACE_LEFT or "PAD3",
	Y = _G.GAMEPAD_FACE_TOP or "PAD4",
	LB = _G.GAMEPAD_SHOULDER_LEFT or "PADLSHOULDER",
	RB = _G.GAMEPAD_SHOULDER_RIGHT or "PADRSHOULDER",
	LT = "PADLTRIGGER",
	RT = "PADRTRIGGER",
}
local DIRECTIONS = {
	[KEY.UP] = { 0, 1 },
	[KEY.DOWN] = { 0, -1 },
	[KEY.LEFT] = { -1, 0 },
	[KEY.RIGHT] = { 1, 0 },
}
local REPEAT_DELAY, REPEAT_RATE = 0.35, 0.08
local SIDE_WEIGHT = 2.5
local REVEAL_MARGIN = 24
local CHECK_TEX = "Interface\\Buttons\\UI-CheckBox-Check"
local HIGHLIGHT_TEX = "Interface\\QuestFrame\\UI-QuestTitleHighlight"

local root, opts
local focus, focusX, focusY, grabbed
local repeatKey, nextRepeat
local listener, ring, hints

local function isStepper(obj)
	return (type(obj.Slider) == "table" and type(obj.Back) == "table" and type(obj.Forward) == "table")
		or (
			type(obj.IncrementButton) == "table"
			and type(obj.DecrementButton) == "table"
			and type(obj.Dropdown) == "table"
		)
end

local function isDropdown(obj)
	return obj.IsObjectType and obj:IsObjectType("DropdownButton")
end

local function adjustable(obj)
	if isStepper(obj) then
		return true
	end
	if obj.padCycle then
		return true
	end
	return false
end

local function usable(obj)
	if obj.padSkip or (obj.IsVisible and not obj:IsVisible()) then
		return false
	end
	local w, h = obj:GetSize()
	return w >= 8 and h >= 8
end

local function collect(obj, out)
	if not (obj and obj.GetChildren) then
		return out
	end
	for _, child in ipairs({ obj:GetChildren() }) do
		if (not child.IsVisible or child:IsVisible()) and not child.padSkip then
			if isStepper(child) then
				local slider = type(child.Slider) == "table" and child.Slider
				if not slider or not slider.IsEnabled or slider:IsEnabled() then
					out[#out + 1] = child
				end
			elseif child.IsObjectType and child:IsObjectType("Slider") then
				if (not child.IsEnabled or child:IsEnabled()) and usable(child) then
					out[#out + 1] = child
				end
			elseif child.IsObjectType and (child:IsObjectType("Button") or child:IsObjectType("EditBox")) then
				local mouseOk = child:IsObjectType("EditBox") or (not child.IsMouseEnabled or child:IsMouseEnabled())
				local enabledOk = (not child.IsEnabled or child:IsEnabled()) or child.padFocusDisabled == true
				if enabledOk and mouseOk and usable(child) then
					out[#out + 1] = child
				end
				if child.padChildren then
					collect(child, out)
				end
			else
				collect(child, out)
			end
		end
	end
	return out
end

local function controls()
	return root and collect(root, {}) or {}
end

local function center(obj)
	if not (obj and obj.GetCenter) then
		return nil
	end
	local x, y = obj:GetCenter()
	if not x or not y or not UIStyle.CanAccess(x, y) then
		return nil
	end
	local s = (obj.GetEffectiveScale and obj:GetEffectiveScale()) or 1
	return x * s, y * s
end

local function isInside(obj, ancestor)
	while obj do
		if obj == ancestor then
			return true
		end
		obj = obj.GetParent and obj:GetParent()
	end
	return false
end

local function hoverTarget(obj)
	if isStepper(obj) then
		return (type(obj.Slider) == "table" and obj.Slider) or (type(obj.Dropdown) == "table" and obj.Dropdown) or obj
	end
	return obj
end

local function runScript(obj, script)
	if not obj then
		return
	end
	if _G.ExecuteFrameScript then
		pcall(_G.ExecuteFrameScript, obj, script)
		return
	end
	local fn = obj.GetScript and obj:GetScript(script)
	if type(fn) == "function" then
		pcall(fn, obj)
	end
	local hooks = obj._hooks and obj._hooks[script]
	if hooks then
		for _, hook in ipairs(hooks) do
			pcall(hook, obj)
		end
	end
end

local function reveal(obj)
	local scroll = obj and obj.GetParent and obj:GetParent()
	while scroll and not (scroll.IsObjectType and scroll:IsObjectType("ScrollFrame")) do
		scroll = scroll.GetParent and scroll:GetParent()
	end
	local child = scroll and scroll.GetScrollChild and scroll:GetScrollChild()
	if not (child and child.GetTop and child:GetTop() and obj.GetTop and obj:GetTop()) then
		return
	end
	local top = child:GetTop() - obj:GetTop()
	local bottom = child:GetTop() - obj:GetBottom()
	local cur = scroll:GetVerticalScroll() or 0
	local view = scroll:GetHeight() or 0
	local range = scroll:GetVerticalScrollRange() or 0
	if top < cur + REVEAL_MARGIN then
		scroll:SetVerticalScroll(math.max(0, top - REVEAL_MARGIN))
	elseif bottom > cur + view - REVEAL_MARGIN then
		scroll:SetVerticalScroll(math.min(range, bottom - view + REVEAL_MARGIN))
	end
end

local function updateHints()
	if not hints then
		return
	end
	local K = UIStyle.KeyText
	if opts and opts.replaceHints and opts.hints then
		hints.text:SetText(table.concat(opts.hints(focus, grabbed) or {}, "     "))
		return
	end
	local parts = {}
	if not opts or opts.tab then
		parts[#parts + 1] = K(KEY.LB) .. " " .. K(KEY.RB) .. " Tabs"
	end
	if not opts or opts.page then
		parts[#parts + 1] = K(KEY.LT) .. " " .. K(KEY.RT) .. " Pages"
	end
	parts[#parts + 1] = K(KEY.A) .. " " .. (grabbed and "Done" or "Select")
	parts[#parts + 1] = K(KEY.B) .. " " .. (grabbed and "Done" or "Close")
	if focus and focus.padX then
		parts[#parts + 1] = K(KEY.X) .. " Remove"
	end
	if focus and (focus.padY or focus.padMove) then
		parts[#parts + 1] = K(KEY.Y) .. " " .. (grabbed and "Put Down" or "Move")
	end
	if opts and opts.hints then
		for _, extra in ipairs(opts.hints(focus, grabbed) or {}) do
			parts[#parts + 1] = extra
		end
	end
	hints.text:SetText(table.concat(parts, "     "))
end

local function placeRing()
	if not ring then
		return
	end
	if not (focus and listener and listener:IsShown()) then
		ring:Hide()
		return
	end
	ring:ClearAllPoints()
	ring:SetPoint("TOPLEFT", focus, "TOPLEFT", -3, 3)
	ring:SetPoint("BOTTOMRIGHT", focus, "BOTTOMRIGHT", 3, -3)
	local key = grabbed and "focusGrab" or "titleYellow"
	for _, edge in ipairs(ring.edges) do
		UIStyle.SetMarkColor(edge, key, 1)
	end
	ring:Show()
end

local function placeListRing(list)
	if not (list and ring and listener and listener:IsShown()) then
		if ring then
			ring:Hide()
		end
		return
	end
	local idx = list.padIdx or 1
	local rowBtn = list.rows[idx - (list.offset or 0)]
	if rowBtn and rowBtn:IsShown() then
		ring:ClearAllPoints()
		ring:SetPoint("TOPLEFT", rowBtn, "TOPLEFT", -2, 2)
		ring:SetPoint("BOTTOMRIGHT", rowBtn, "BOTTOMRIGHT", 2, -2)
		for _, edge in ipairs(ring.edges) do
			UIStyle.SetMarkColor(edge, "titleYellow", 1)
		end
		ring:Show()
	end
end

local function setFocus(obj)
	if not (listener and listener:IsShown()) then
		if focus then
			focus.padFocused = false
			runScript(hoverTarget(focus), "OnLeave")
		end
		focus, grabbed = nil, nil
		if ring then
			ring:Hide()
		end
		return
	end
	if obj == focus then
		placeRing()
		return
	end
	if focus then
		focus.padFocused = false
		runScript(hoverTarget(focus), "OnLeave")
	end
	focus, grabbed = obj, nil
	if obj then
		obj.padFocused = true
		reveal(obj)
		focusX, focusY = center(obj)
		runScript(hoverTarget(obj), "OnEnter")
	end
	placeRing()
	updateHints()
end

local function firstControlIn(list, container)
	if not container then
		return nil
	end
	local best, bestY, bestX
	for _, obj in ipairs(list) do
		if isInside(obj, container) then
			local x, y = center(obj)
			if x and (not best or y > bestY + 4 or (math.abs(y - bestY) <= 4 and x < bestX)) then
				best, bestX, bestY = obj, x, y
			end
		end
	end
	return best
end

local function firstControl(list)
	local start = opts and opts.start and opts.start()
	local inStart = firstControlIn(list, start)
	if inStart then
		return inStart
	end
	local best, bestY, bestX
	for _, obj in ipairs(list) do
		local x, y = center(obj)
		if x and (not best or y > bestY + 4 or (math.abs(y - bestY) <= 4 and x < bestX)) then
			best, bestX, bestY = obj, x, y
		end
	end
	return best
end

local function revalidate()
	local list = controls()
	if focus then
		for _, obj in ipairs(list) do
			if obj == focus then
				focusX, focusY = center(obj)
				placeRing()
				return
			end
		end
	end
	local startFrame = opts and opts.start and opts.start()
	local found = firstControlIn(list, startFrame)
	if not found and focusX and focusY then
		local bestD
		for _, obj in ipairs(list) do
			local x, y = center(obj)
			if x then
				local d = (x - focusX) ^ 2 + (y - focusY) ^ 2
				if not bestD or d < bestD then
					found, bestD = obj, d
				end
			end
		end
	end
	focus = nil
	setFocus(found or firstControl(list))
end

local function move(key)
	local dir = DIRECTIONS[key]
	if not focus then
		setFocus(firstControl(controls()))
		return
	end
	local fx, fy = center(focus)
	if not fx then
		return
	end
	local best, bestScore
	for _, obj in ipairs(controls()) do
		if obj ~= focus then
			local x, y = center(obj)
			if x then
				local dx, dy = x - fx, y - fy
				local along = dx * dir[1] + dy * dir[2]
				if along > 4 then
					local side = math.abs(dx * dir[2] - dy * dir[1])
					local score = along + side * SIDE_WEIGHT
					if not bestScore or score < bestScore then
						best, bestScore = obj, score
					end
				end
			end
		end
	end
	local list = focus.GetParent and focus:GetParent()
	if dir[1] == 0 and list and list.PadScroll and (not best or (best.GetParent and best:GetParent()) ~= list) then
		if list:PadScroll(-dir[2]) then
			runScript(hoverTarget(focus), "OnEnter")
			updateHints()
			return
		end
	end
	if best then
		setFocus(best)
	end
end

local function adjust(delta, big)
	local obj = focus
	if not obj then
		return
	end
	if isStepper(obj) then
		local slider = type(obj.Slider) == "table" and obj.Slider
		if slider and slider.padCycle then
			slider.padCycle(delta, big)
		else
			local arrow = delta > 0
					and ((type(obj.Forward) == "table" and obj.Forward) or (type(obj.IncrementButton) == "table" and obj.IncrementButton))
				or (
					(type(obj.Back) == "table" and obj.Back)
					or (type(obj.DecrementButton) == "table" and obj.DecrementButton)
				)
			if arrow and arrow.IsEnabled and arrow:IsEnabled() and arrow.Click then
				arrow:Click("LeftButton")
			end
		end
	elseif obj.padCycle then
		obj.padCycle(delta, big)
	end
	UIStyle.Play("step")
end

local function openDropdownList(obj)
	if obj.padCatcher and obj.padCatcher.Click then
		obj.padCatcher:Click("LeftButton")
		return true
	end
	if UIStyle.IsGamepadUI() and obj._padBuildList then
		PadNav.OpenList(obj, obj._padBuildList(), function()
			if obj._padCloseList then
				obj._padCloseList()
			end
			if obj.GenerateMenu then
				obj:GenerateMenu()
			end
		end)
		return true
	end
	return false
end

local function activate()
	local obj = focus
	if not obj then
		return
	end
	if grabbed then
		grabbed = nil
	elseif obj.padActivate then
		obj:padActivate()
	elseif obj.IsObjectType and obj:IsObjectType("EditBox") then
		if not UIStyle.Locked() and obj.SetFocus then
			obj:SetFocus()
		end
	elseif adjustable(obj) then
		grabbed = obj
	elseif isDropdown(obj) then
		if not openDropdownList(obj) then
			if UIStyle.IsGamepadUI() and _G.UIErrorsFrame then
				UIErrorsFrame:AddMessage("Use the mouse for this list.", 1, 0.25, 0.25)
			elseif obj.Click then
				obj:Click("LeftButton")
			end
		end
	elseif obj.Click then
		obj:Click("LeftButton")
	end
	if PadNav.list and PadNav.list:IsShown() then
		placeListRing(PadNav.list)
	else
		placeRing()
	end
	updateHints()
end

local function paused()
	return UIStyle.InCombat() or UIStyle.AnyDialogShown() or UIStyle.keyboardTask ~= nil
end

local function pressList(key)
	local list = PadNav.list
	if not (list and list:IsShown()) then
		return false
	end
	local entries = list.entries or {}
	local function stepList(delta)
		if #entries == 0 then
			return
		end
		local idx = list.padIdx or 1
		for _ = 1, #entries do
			idx = ((idx - 1 + delta) % #entries) + 1
			if entries[idx] and not entries[idx].divider then
				list.padIdx = idx
				if idx <= list.offset then
					list.offset = idx - 1
				elseif idx > list.offset + PadNav.LIST_ROWS then
					list.offset = idx - PadNav.LIST_ROWS
				end
				PadNav.FillList()
				placeListRing(list)
				return
			end
		end
	end
	if key == KEY.B then
		PadNav.CloseList()
		placeRing()
		updateHints()
		return true
	elseif key == KEY.UP then
		stepList(-1)
		return true
	elseif key == KEY.DOWN then
		stepList(1)
		return true
	elseif key == KEY.A then
		local idx = list.padIdx or 1
		local rowBtn = list.rows[idx - (list.offset or 0)]
		if rowBtn and rowBtn:IsShown() and rowBtn.Click then
			rowBtn:Click("LeftButton")
		end
		if not list:IsShown() then
			placeRing()
			updateHints()
		end
		return true
	end
	return true
end

local function press(key)
	if not (root and root:IsShown()) or paused() then
		return false
	end
	if PadNav.list and PadNav.list:IsShown() then
		return pressList(key)
	end
	if DIRECTIONS[key] then
		local dir = DIRECTIONS[key]
		if grabbed and grabbed.padMove and dir[1] == 0 then
			local moved = grabbed.padMove(-dir[2])
			if moved then
				setFocus(moved)
				grabbed = moved
				placeRing()
				updateHints()
			end
		elseif grabbed and dir[2] == 0 then
			adjust(dir[1])
		else
			grabbed = nil
			move(key)
		end
		return true
	elseif key == KEY.A then
		activate()
		return true
	elseif key == KEY.B then
		if grabbed then
			grabbed = nil
			placeRing()
			updateHints()
		elseif opts and opts.close then
			opts.close()
		end
		return true
	elseif key == KEY.X then
		if focus and focus.padX then
			focus.padX()
			if _G.C_Timer and C_Timer.After then
				C_Timer.After(0, revalidate)
			end
		elseif opts and opts.padX then
			opts.padX()
			if _G.C_Timer and C_Timer.After then
				C_Timer.After(0, revalidate)
			end
		end
		return true
	elseif key == KEY.Y then
		if grabbed then
			grabbed = nil
		elseif focus and focus.padMove then
			grabbed = focus
		elseif focus and focus.padY then
			focus.padY()
		end
		placeRing()
		updateHints()
		return true
	elseif key == KEY.LB or key == KEY.RB then
		grabbed = nil
		if opts and opts.tab then
			opts.tab(key == KEY.LB and -1 or 1)
		end
		if _G.C_Timer and C_Timer.After then
			C_Timer.After(0, revalidate)
		end
		return true
	elseif key == KEY.LT or key == KEY.RT then
		if grabbed and adjustable(grabbed) then
			adjust(key == KEY.LT and -1 or 1, true)
			return true
		end
		grabbed = nil
		if opts and opts.page then
			opts.page(key == KEY.LT and -1 or 1)
		end
		if _G.C_Timer and C_Timer.After then
			C_Timer.After(0, function()
				focus = nil
				setFocus(firstControl(controls()))
			end)
		end
		return true
	end
	return false
end

local function setListening(on)
	if not listener then
		return
	end
	listener.paused = on and paused() or false
	if listener.EnableGamePadButton then
		pcall(listener.EnableGamePadButton, listener, on and not listener.paused or false)
	end
	listener:SetShown(on)
	if on then
		updateHints()
	else
		if focus then
			focus.padFocused = false
			runScript(hoverTarget(focus), "OnLeave")
		end
		focus, grabbed, repeatKey = nil, nil, nil
		if ring then
			ring:Hide()
		end
	end
	if hints then
		hints:SetShown(on and UIStyle.IsGamepadUI())
	end
end

local function buildListener()
	listener = CreateFrame("Frame", (ADDON or "Hoardmark") .. "PadNav", UIParent)
	listener:SetFrameStrata("TOOLTIP")
	UIStyle.IgnorePadNav(listener)
	listener:Hide()
	listener:SetScript("OnGamePadButtonDown", function(_, key)
		local handled = press(key)
		if handled and DIRECTIONS[key] then
			repeatKey = key
			nextRepeat = (_G.GetTime and GetTime() or 0) + REPEAT_DELAY
		end
	end)
	listener:SetScript("OnGamePadButtonUp", function(_, key)
		if key == repeatKey then
			repeatKey = nil
		end
	end)
	local elapsed = 0
	listener:SetScript("OnUpdate", function(self, dt)
		local isPaused = paused() and true or false
		if isPaused ~= self.paused then
			self.paused = isPaused
			if self.EnableGamePadButton then
				pcall(self.EnableGamePadButton, self, not isPaused)
			end
		end
		local now = repeatKey and _G.GetTime and GetTime()
		if now and now >= nextRepeat then
			nextRepeat = now + REPEAT_RATE
			press(repeatKey)
		end
		elapsed = elapsed + (dt or 0)
		if elapsed < 0.15 then
			return
		end
		elapsed = 0
		if paused() then
			if ring then
				ring:Hide()
			end
			return
		end
		if PadNav.list and PadNav.list:IsShown() then
			return
		end
		if focus ~= nil or not (opts and opts.noAutoFocus) then
			revalidate()
			placeRing()
		end
	end)

	ring = CreateFrame("Frame", nil, UIParent)
	ring:SetFrameStrata("TOOLTIP")
	ring.edges = {}
	for i, pts in ipairs({
		{ "TOPLEFT", "TOPRIGHT" },
		{ "BOTTOMLEFT", "BOTTOMRIGHT" },
		{ "TOPLEFT", "BOTTOMLEFT" },
		{ "TOPRIGHT", "BOTTOMRIGHT" },
	}) do
		local edge = UIStyle.Mark(ring, "OVERLAY", "titleYellow", 1)
		edge:SetPoint(pts[1])
		edge:SetPoint(pts[2])
		if i <= 2 then
			edge:SetHeight(2)
		else
			edge:SetWidth(2)
		end
		ring.edges[i] = edge
	end
	ring:Hide()

	hints = CreateFrame("Frame", nil, UIParent)
	hints:SetSize(480, 22)
	hints:SetFrameStrata("TOOLTIP")
	hints.text = UIStyle.Text(hints, "small", "LEFT")
	hints.text:SetPoint("LEFT")
	hints:Hide()

	local combat = CreateFrame("Frame")
	combat:RegisterEvent("PLAYER_REGEN_DISABLED")
	combat:RegisterEvent("PLAYER_REGEN_ENABLED")
	combat:SetScript("OnEvent", function(_, event)
		if not root then
			return
		end
		if event == "PLAYER_REGEN_DISABLED" then
			setListening(false)
		elseif root:IsShown() and UIStyle.IsGamepadUI() then
			setListening(true)
			if _G.C_Timer and C_Timer.After then
				C_Timer.After(0, revalidate)
			end
		end
	end)
end

-- Attach FlareUI spatial controller navigation to a window.
---@param window table
---@param options? { close?: fun(), tab?: fun(delta: number), page?: fun(delta: number), start?: fun(): table? }
---@return table navHandle
function PadNav.Attach(window, options)
	if not window then
		return nil
	end
	if not listener then
		buildListener()
	end
	UIStyle.IgnorePadNav(window)
	local handle = { enabled = true }
	window.padNav = handle

	local function start()
		root, opts = window, options or {}
		hints:ClearAllPoints()
		hints:SetPoint("BOTTOMLEFT", window, "TOPLEFT", 8, 4)
		if UIStyle.InCombat() then
			return
		end
		local active = UIStyle.IsGamepadUI() or (options and options.forceGamepad == true)
		if active then
			if options and options.noAutoFocus then
				setListening(false)
			else
				setListening(true)
				local function pickInitial()
					if root == window and window:IsShown() then
						focus = nil
						setFocus(firstControl(controls()))
					end
				end
				if _G.C_Timer and C_Timer.After then
					C_Timer.After(0, pickInitial)
				else
					pickInitial()
				end
			end
		end
	end

	window:HookScript("OnShow", start)
	window:HookScript("OnHide", function()
		if root ~= window then
			return
		end
		PadNav.CloseList()
		setListening(false)
		root, opts = nil, nil
	end)
	if window:IsShown() then
		start()
	end

	function handle:Current()
		return focus
	end
	function handle:IsGrabbed()
		return grabbed ~= nil
	end
	function handle:Focus(obj)
		setFocus(obj)
	end
	function handle:Press(key)
		return press(key)
	end
	function handle:Controls()
		return controls()
	end
	function handle:Revalidate()
		if root ~= window or not (listener and listener:IsShown()) then
			return
		end
		revalidate()
	end
	function handle:HintsText()
		return hints and hints.text and hints.text:GetText() or ""
	end
	function handle:IsListening()
		return listener ~= nil and listener:IsShown() == true
	end
	function handle:SetListening(on)
		if on then
			root, opts = window, options or {}
			if hints then
				hints:ClearAllPoints()
				hints:SetPoint("BOTTOMLEFT", window, "TOPLEFT", 8, 4)
			end
		end
		setListening(on)
	end
	handle.ring = ring
	handle.hints = hints
	return handle
end

-- Gamepad-safe plain dropdown list popup (avoids Blizzard menu SetPreferredGamepadInteractTarget taint).
PadNav.LIST_ROWS, PadNav.LIST_ROW_H, PadNav.LIST_ROW_GAP = 16, 20, 4

function PadNav.CloseList()
	local list = PadNav.list
	if list and list:IsShown() then
		list:Hide()
	end
end

function PadNav.FillList()
	local list = PadNav.list
	if not list then
		return
	end
	for i, b in ipairs(list.rows) do
		local e = list.entries[list.offset + i]
		b.entry = e
		if e then
			b.line:SetShown(e.divider == true)
			b.text:SetShown(not e.divider)
			b.tick:SetShown((not e.divider and e.checked and e.checked()) and true or false)
			if not e.divider then
				b.text:SetText(e.text or "")
			end
			b:Show()
		else
			b:Hide()
		end
	end
end

---@param owner table
---@param entries table[]
---@param onClose? fun()
function PadNav.OpenList(owner, entries, onClose)
	local list = PadNav.list
	if not list then
		list = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
		list:SetFrameStrata("FULLSCREEN_DIALOG")
		list:SetClampedToScreen(true)
		list:EnableMouse(true)
		if list.EnableMouseWheel then
			list:EnableMouseWheel(true)
		end
		UIStyle.ThinBackdrop(list, true)
		list:SetBackdropColor(UIStyle.Color("ground", 0.97))
		list.rows = {}
		local stride = PadNav.LIST_ROW_H + PadNav.LIST_ROW_GAP
		for i = 1, PadNav.LIST_ROWS do
			local b = CreateFrame("Button", nil, list)
			b:SetHeight(PadNav.LIST_ROW_H)
			b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * stride)
			b:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * stride)
			if b.SetHighlightTexture then
				b:SetHighlightTexture(HIGHLIGHT_TEX, "ADD")
			end
			b.tick = b:CreateTexture(nil, "ARTWORK")
			b.tick:SetTexture(CHECK_TEX)
			b.tick:SetSize(16, 16)
			b.tick:SetPoint("LEFT", 2, 0)
			b.text = UIStyle.Text(b, "body", "LEFT")
			b.text:SetPoint("LEFT", 22, 0)
			b.text:SetPoint("RIGHT", -4, 0)
			if b.text.SetWordWrap then
				b.text:SetWordWrap(false)
			end
			b.line = UIStyle.Line(b, "ARTWORK", UIStyle.DRAWN.divider)
			b.line:SetPoint("LEFT", 6, 0)
			b.line:SetPoint("RIGHT", -6, 0)
			b:SetScript("OnClick", function(self)
				local e = self.entry
				if not e or e.divider then
					return
				end
				if e.pick then
					e.pick()
				end
				if e.multi then
					PadNav.FillList()
				else
					PadNav.CloseList()
				end
			end)
			b:SetScript("OnEnter", function(self)
				if self.entry and self.entry.onEnter then
					self.entry.onEnter()
				end
			end)
			b:SetScript("OnLeave", function(self)
				if self.entry and self.entry.onLeave then
					self.entry.onLeave()
				end
			end)
			list.rows[i] = b
		end
		list:SetScript("OnMouseWheel", function(_, delta)
			local maxOffset = math.max(0, #list.entries - PadNav.LIST_ROWS)
			list.offset = math.max(0, math.min(maxOffset, list.offset - delta * 3))
			PadNav.FillList()
		end)
		list:SetScript("OnEvent", function(self)
			if
				not (
					(self.IsMouseOver and self:IsMouseOver())
					or (self.owner and self.owner.IsMouseOver and self.owner:IsMouseOver())
				)
			then
				self:Hide()
			end
		end)
		list:SetScript("OnShow", function(self)
			self:RegisterEvent("GLOBAL_MOUSE_DOWN")
		end)
		list:SetScript("OnHide", function(self)
			self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
			local done = self.onClose
			self.onClose, self.owner = nil, nil
			if done then
				done()
			end
			if listener and listener:IsShown() and focus then
				placeRing()
				updateHints()
			end
		end)
		PadNav.list = list
	end
	if list:IsShown() then
		local same = list.owner == owner
		list:Hide()
		if same then
			return
		end
	end
	list.entries, list.offset, list.owner, list.onClose, list.padIdx = entries, 0, owner, onClose, 1
	for i, e in ipairs(entries) do
		if not e.divider then
			list.padIdx = i
			break
		end
	end
	for i, e in ipairs(entries) do
		if e.checked and e.checked() and not e.multi then
			list.offset = math.max(0, math.min(i - 1, #entries - PadNav.LIST_ROWS))
			list.padIdx = i
			break
		end
	end
	local visibleRows = math.min(#entries, PadNav.LIST_ROWS)
	list:SetWidth(math.max(160, owner:GetWidth()))
	list:SetHeight(
		math.max(24, visibleRows * PadNav.LIST_ROW_H + math.max(0, visibleRows - 1) * PadNav.LIST_ROW_GAP + 8)
	)
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
	PadNav.FillList()
	list:Show()
	placeListRing(list)
end

---@param dropdown table
---@param build fun(): table[]
---@param onClose? fun()
function PadNav.GuardDropdown(dropdown, build, onClose)
	if not UIStyle.IsGamepadUI() or dropdown.padCatcher then
		return
	end
	local catcher = CreateFrame("Button", nil, dropdown)
	catcher:SetAllPoints()
	catcher:SetFrameLevel(dropdown:GetFrameLevel() + 5)
	catcher:SetScript("OnClick", function()
		if dropdown.IsEnabled and not dropdown:IsEnabled() then
			return
		end
		PadNav.OpenList(dropdown, build(), function()
			if onClose then
				onClose()
			end
			if dropdown.GenerateMenu then
				dropdown:GenerateMenu()
			end
		end)
	end)
	catcher:SetScript("OnEnter", function()
		local s = dropdown.GetScript and dropdown:GetScript("OnEnter")
		if s then
			s(dropdown)
		end
	end)
	catcher:SetScript("OnLeave", function()
		local s = dropdown.GetScript and dropdown:GetScript("OnLeave")
		if s then
			s(dropdown)
		end
	end)
	local function syncCatcher(self)
		if catcher.SetEnabled then
			catcher:SetEnabled(not self.IsEnabled or self:IsEnabled())
		end
	end
	if dropdown.HookScript then
		dropdown:HookScript("OnEnable", syncCatcher)
		dropdown:HookScript("OnDisable", syncCatcher)
	end
	syncCatcher(dropdown)
	dropdown.padCatcher = catcher
end
