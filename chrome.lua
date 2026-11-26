-- ui-chrome-template.lua -- engine part 3 of 6: chrome.lua, copy as chrome.lua after layout.lua
local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle
local D = UIStyle.DRAWN

local ROCK_TEX = "Interface\\FrameGeneral\\UI-Background-Rock"
local MASK_CIRCLE = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local ALERT_ICON = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"

local function registerEscape(name, skip)
	if skip or not name then
		return
	end
	_G.UISpecialFrames = _G.UISpecialFrames or {}
	for _, existing in ipairs(_G.UISpecialFrames) do
		if existing == name then
			return
		end
	end
	table.insert(_G.UISpecialFrames, name)
end
UIStyle.RegisterEscape = registerEscape

-- Dress a frame in FlareUI natural tiled stone + Heavy Bronze frame + combat-safe close button.
---@param frame table
---@param opts? { noClose?: boolean, clampExtra?: number }
---@return table close
function UIStyle.DressWindow(frame, opts)
	opts = opts or {}
	if frame.SetBackdrop then
		frame:SetBackdrop(nil)
	end
	local art = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	art:SetPoint("TOPLEFT", 3, 8)
	art:SetPoint("BOTTOMRIGHT", -3, -8)
	art:SetTexture(ROCK_TEX, "REPEAT", "REPEAT")
	art:SetHorizTile(true)
	art:SetVertTile(true)
	frame.bgArt = art

	local shade = UIStyle.Gradient(frame, "BACKGROUND", "VERTICAL", { 0, 0, 0, 0.5 }, { 0, 0, 0, 0 }, 3)
	shade:SetPoint("BOTTOMLEFT", art)
	shade:SetPoint("BOTTOMRIGHT", art)
	shade:SetHeight(240)
	frame.bgShade = shade

	local edge
	local hasBronze = _G.C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("heavybronze-frame-basic")
	if hasBronze then
		local borderHost = CreateFrame("Frame", nil, frame)
		borderHost:SetAllPoints()
		borderHost:SetFrameLevel(frame:GetFrameLevel() + 30)
		edge = borderHost:CreateTexture(nil, "BORDER")
		edge:SetAtlas("heavybronze-frame-basic")
		edge:SetPoint("TOPLEFT", -9, 15)
		edge:SetPoint("BOTTOMRIGHT", 9, -15)
		local tl = borderHost:CreateTexture(nil, "ARTWORK")
		tl:SetAtlas("heavybronze-horz-cornerbracket-TL", true)
		tl:SetPoint("TOPLEFT", edge, "TOPLEFT")
		local br = borderHost:CreateTexture(nil, "ARTWORK")
		br:SetAtlas("heavybronze-horz-cornerbracket-BR", true)
		br:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT")
		UIStyle.ClampInsets(frame, -9, 9 + (opts.clampExtra or 0), 15, -15)
		frame.bronzeHost = borderHost
		frame.bronzeEdge = edge
	else
		art:SetPoint("TOPLEFT", 3, -3)
		art:SetPoint("BOTTOMRIGHT", -3, 3)
		if frame.SetBackdrop then
			frame:SetBackdrop({ edgeFile = UIStyle.THICK_BORDER, edgeSize = 16 })
			frame:SetBackdropBorderColor(UIStyle.Color("bronze3"))
		end
	end

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButtonNoScripts")
	close:SetSize(28, 28)
	close:SetFrameLevel(frame:GetFrameLevel() + 40)
	if edge then
		close:SetPoint("TOPRIGHT", edge, "TOPRIGHT", -2, -2)
	else
		close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
	end
	close:SetScript("OnClick", function()
		UIStyle.Play("windowClose")
		frame:Hide()
	end)
	frame.close = close
	if opts.noClose then
		close:Hide()
	end
	return close
end

local function attachResize(window, width, height, opts)
	local minW, minH = opts.minWidth or width, opts.minHeight or height
	if window.SetResizable then
		window:SetResizable(true)
	end
	if window.SetResizeBounds then
		window:SetResizeBounds(minW, minH, opts.maxWidth, opts.maxHeight)
	end
	local resize = CreateFrame("Button", nil, window, "PanelResizeButtonTemplate")
	resize:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -4, 4)
	resize:SetFrameLevel(window:GetFrameLevel() + 40)
	if resize.Init then
		resize:Init(window, minW, minH, opts.maxWidth, opts.maxHeight)
	end
	window.onResizeStartCallback = function()
		return (not UIStyle.Locked()) and UIStyle.PinTopLeft(window)
	end
	if resize.SetOnResizeStoppedCallback then
		resize:SetOnResizeStoppedCallback(function(t)
			if not UIStyle.InCombat() and t.save then
				t.save.w, t.save.h = t:GetWidth(), t:GetHeight()
				UIStyle.FitToScreen(t, math.max(minW, t.save.w or width), math.max(minH, t.save.h or height), t.save)
				UIStyle.SavePlacement(t, t.save)
			end
			if opts.onResize then
				opts.onResize(t)
			end
		end)
	end
	window.resize = resize
end

local function buildHeaderLogo(window, texturePath, edge, headerRowY)
	local logo = window:CreateTexture(nil, "ARTWORK", nil, 2)
	logo:SetTexture(texturePath or "Interface\\Icons\\INV_Misc_Book_09")
	logo:SetSize(38, 38)
	logo:SetPoint("TOPLEFT", edge + 6, -(headerRowY - 19))
	local mask = window:CreateMaskTexture()
	mask:SetTexture(MASK_CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(logo)
	logo:AddMaskTexture(mask)
	local rim = window:CreateTexture(nil, "ARTWORK", nil, 1)
	rim:SetTexture(UIStyle.CIRCLE)
	rim:SetSize(44, 44)
	rim:SetPoint("CENTER", logo)
	rim:SetVertexColor(UIStyle.Color("bronze4"))
	local shade = window:CreateTexture(nil, "ARTWORK", nil, 0)
	shade:SetTexture(UIStyle.CIRCLE)
	shade:SetSize(46, 46)
	shade:SetPoint("CENTER", logo)
	shade:SetVertexColor(0, 0, 0, 0.6)
	window.logo, window.logoRim, window.logoShade = logo, rim, shade
	return logo
end

-- Build a standalone Heavy Bronze FlareUI window (optionally with FlareUI's 3-column body).
---@param name string
---@param width number
---@param height number
---@param title string
---@param save? table
---@param default? table
---@param opts? table
---@return table window
function UIStyle.CreateWindow(name, width, height, title, save, default, opts)
	opts = opts or {}
	save = save or {}
	local window = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
	window:SetSize(width, height)
	window:SetFrameStrata(opts.strata or "DIALOG")
	window:SetToplevel(true)
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window.save = save
	window.defaultW, window.defaultH = width, height

	UIStyle.DressWindow(window, opts)
	registerEscape(name, opts.noEscape)
	local initW = math.max(opts.minWidth or width, save.w or width)
	local initH = math.max(opts.minHeight or height, save.h or height)
	window:SetSize(initW, initH)
	UIStyle.FitToScreen(window, initW, initH, save)

	local EDGE, HEADER_H, GAP, INNER = 14, 46, 8, 10
	local HEADER_ROW_Y = math.floor((4 + HEADER_H + EDGE) / 2) + 1
	local body = CreateFrame("Frame", nil, window)
	body:SetPoint("TOPLEFT", EDGE, -(HEADER_H + EDGE))
	body:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
	window.body = body

	if opts.columns then
		local leftW = opts.leftWidth or 200
		local rightW = opts.rightWidth ~= nil and opts.rightWidth or 280
		local logo = buildHeaderLogo(window, opts.logo, EDGE, HEADER_ROW_Y)

		window.title = UIStyle.Text(window, "display", "LEFT")
		window.title:SetPoint("LEFT", logo, "RIGHT", 10, 1)
		window.title:SetText(title or "")
		if opts.version then
			window.version = UIStyle.Text(window, "disableSmall", "LEFT")
			window.version:SetPoint("LEFT", window.title, "RIGHT", 8, -2)
			window.version:SetText(opts.version)
		end

		local leftBox = CreateFrame("Frame", nil, body, "BackdropTemplate")
		leftBox:SetPoint("TOPLEFT")
		leftBox:SetPoint("BOTTOMLEFT")
		leftBox:SetWidth(leftW)
		UIStyle.Box(leftBox, D.leftBoxAlpha)

		local rightBox
		if rightW > 0 then
			rightBox = CreateFrame("Frame", nil, body, "BackdropTemplate")
			rightBox:SetPoint("TOPRIGHT")
			rightBox:SetPoint("BOTTOMRIGHT")
			rightBox:SetWidth(rightW)
			UIStyle.Box(rightBox, D.rightBoxAlpha)
		end

		local middleBox
		if opts.bareMiddle then
			middleBox = CreateFrame("Frame", nil, body)
		else
			middleBox = CreateFrame("Frame", nil, body, "BackdropTemplate")
			UIStyle.Box(middleBox, D.middleBoxAlpha)
		end
		middleBox:SetPoint("TOPLEFT", leftBox, "TOPRIGHT", GAP, 0)
		if rightBox then
			middleBox:SetPoint("BOTTOMRIGHT", rightBox, "BOTTOMLEFT", -GAP, 0)
		else
			middleBox:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
		end

		local innerPad = opts.bareMiddle and 0 or INNER
		local middle = CreateFrame("Frame", nil, middleBox)
		middle:SetPoint("TOPLEFT", innerPad, -innerPad)
		middle:SetPoint("BOTTOMRIGHT", -innerPad, innerPad)

		body.leftBox, body.rightBox, body.middleBox = leftBox, rightBox, middleBox
		middleBox.content = middle
		window.leftBox = leftBox
		window.rightBox = rightBox
		window.middleBox = middleBox
		window.content = middle
		window.headerRowY = HEADER_ROW_Y
		window.colMeta = {
			edge = EDGE,
			headerH = HEADER_H,
			gap = GAP,
			inner = innerPad,
			leftW = leftW,
			rightW = rightW,
		}
	else
		window.title = UIStyle.Text(window, "title", "LEFT")
		window.title:SetPoint("TOPLEFT", EDGE + 4, -14)
		window.title:SetText(title or "")
		local content = CreateFrame("Frame", nil, body)
		content:SetAllPoints()
		window.content = content
	end

	local grip = CreateFrame("Frame", nil, window)
	grip:SetPoint("TOPLEFT", window, "TOPLEFT", 0, 0)
	grip:SetPoint("TOPRIGHT", window, "TOPRIGHT", opts.noClose and 0 or -32, 0)
	grip:SetHeight(HEADER_H)
	grip:SetFrameLevel(window:GetFrameLevel() + 20)
	UIStyle.MakeMovable(window, grip, save, default or { point = "CENTER", x = 0, y = 0 })
	window.grip = grip

	if opts.resizable then
		attachResize(window, width, height, opts)
	end

	window:HookScript("OnShow", function()
		UIStyle.Play("windowOpen")
		local fitW = math.max(opts.minWidth or width, save.w or width)
		local fitH = math.max(opts.minHeight or height, save.h or height)
		UIStyle.FitToScreen(window, fitW, fitH, save)
	end)
	window:Hide()
	return window
end

-- Unified dark bronze overlay/toast/HUD card (`#0D0A08` ground @ 0.95 + thick chamfered bronze border).
---@param parent table
---@param width number
---@param height number
---@param opts? { alpha?: number, rock?: boolean, strata?: string, pad?: number }
---@return table overlay
function UIStyle.CreateOverlay(parent, width, height, opts)
	opts = opts or {}
	local overlay = CreateFrame("Frame", opts.name, parent or UIParent, "BackdropTemplate")
	overlay:SetSize(width, height)
	if opts.strata then
		overlay:SetFrameStrata(opts.strata)
	end
	overlay.isOverlay = true
	local r, g, b = UIStyle.Color("ground")
	overlay:SetBackdrop({
		bgFile = opts.rock and ROCK_TEX or UIStyle.FLAT,
		edgeFile = UIStyle.THICK_BORDER,
		edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	if opts.rock then
		overlay:SetBackdropColor(0.28, 0.25, 0.22, opts.alpha or D.overlayAlpha)
	else
		overlay:SetBackdropColor(r, g, b, opts.alpha or D.overlayAlpha)
	end
	overlay:SetBackdropBorderColor(UIStyle.Color("bronze3"))
	return overlay
end

-- Gamepad-safe FlareUI modal confirmation dialogs (replaces Blizzard StaticPopup).
UIStyle.Dialogs = UIStyle.Dialogs or {}
local dialogFrame, dialogCurrent, dialogData

local function dialogPadLabel(key, label, forcePad)
	if not (UIStyle.IsGamepadUI() or forcePad) then
		return label
	end
	local glyph = UIStyle.KeyText(key)
	if not glyph or glyph == "" then
		return label
	end
	return glyph .. " " .. label
end

local function closeDialog()
	if dialogFrame then
		dialogFrame:Hide()
	end
end

local function answerDialog(yes)
	local def, data = dialogCurrent, dialogData
	if not def then
		closeDialog()
		return
	end
	local text = def.hasEditBox and dialogFrame.editBox and dialogFrame.editBox:GetText() or nil
	dialogCurrent, dialogData = nil, nil
	closeDialog()
	UIStyle.Play("click")
	if yes then
		if def.OnAccept then
			def.OnAccept(data, text)
		end
	elseif def.OnCancel then
		def.OnCancel(data)
	end
end

local function answerAltDialog()
	local def, data = dialogCurrent, dialogData
	dialogCurrent, dialogData = nil, nil
	closeDialog()
	UIStyle.Play("click")
	if def and def.OnAlt then
		def.OnAlt(data)
	end
end

local function buildDialog()
	local f = UIStyle.CreateOverlay(UIParent, 360, 140, { strata = "FULLSCREEN_DIALOG" })
	f:SetPoint("TOP", UIParent, "TOP", 0, -135)
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	UIStyle.IgnorePadNav(f)
	f:Hide()

	f.alert = f:CreateTexture(nil, "ARTWORK")
	f.alert:SetTexture(ALERT_ICON)
	f.alert:SetSize(32, 32)
	f.alert:SetPoint("TOPLEFT", 18, -14)

	f.text = UIStyle.Text(f, "body", "CENTER")
	f.text:SetSpacing(2)

	-- keyboard-task: modal dialog input
	f.editBox = CreateFrame("EditBox", nil, f, "BackdropTemplate")
	f.editBox:SetSize(314, 24)
	UIStyle.Box(f.editBox, 0.90)
	if f.editBox.SetFontObject then
		f.editBox:SetFontObject(UIStyle.ROLES.body)
	end
	if f.editBox.SetTextInsets then
		f.editBox:SetTextInsets(8, 8, 2, 2)
	end
	if f.editBox.SetAutoFocus then
		f.editBox:SetAutoFocus(false)
	end
	f.editBox:SetScript("OnEnterPressed", function()
		answerDialog(true)
	end)
	f.editBox:SetScript("OnEscapePressed", function()
		answerDialog(false)
	end)
	f.editBox:SetScript("OnEditFocusGained", function(self)
		UIStyle.keyboardTask = self
		if self.SetBackdropBorderColor then
			self:SetBackdropBorderColor(UIStyle.Color("goldHighlight"))
		end
	end)
	f.editBox:SetScript("OnEditFocusLost", function(self)
		if UIStyle.keyboardTask == self then
			UIStyle.keyboardTask = nil
		end
		if self.SetBackdropBorderColor then
			self:SetBackdropBorderColor(UIStyle.Color("bronze3"))
		end
	end)

	local function makeAction(onClick)
		if UIStyle.CreateButton then
			return UIStyle.CreateButton(f, "", 120, onClick, { combat = true, height = 24 })
		end
		local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		b:SetSize(120, 24)
		b:SetScript("OnClick", onClick)
		return b
	end
	f.button1 = makeAction(function()
		answerDialog(true)
	end)
	f.button2 = makeAction(function()
		answerDialog(false)
	end)
	f.button3 = makeAction(answerAltDialog)

	f:SetScript("OnKeyDown", function(self, key)
		if InCombatLockdown() and self:GetPropagateKeyboardInput() then
			return
		end
		local handled = (key == "ESCAPE" and dialogCurrent and dialogCurrent.hideOnEscape) or key == "ENTER"
		if not InCombatLockdown() and self.SetPropagateKeyboardInput then
			self:SetPropagateKeyboardInput(not handled)
		end
		if key == "ESCAPE" and handled then
			answerDialog(false)
		elseif key == "ENTER" and handled then
			answerDialog(true)
		end
	end)

	f.pad = CreateFrame("Frame", nil, f)
	f.pad:SetScript("OnGamePadButtonDown", function(_, key)
		if UIStyle.InCombat() then
			return
		end
		if key == "PAD1" then
			answerDialog(true)
		elseif key == "PAD2" and dialogCurrent and (dialogCurrent.hideOnEscape or dialogCurrent.button2) then
			answerDialog(false)
		elseif key == "PAD3" and dialogCurrent and dialogCurrent.button3 then
			answerAltDialog()
		end
	end)
	f.pad:RegisterEvent("PLAYER_REGEN_DISABLED")
	f.pad:RegisterEvent("PLAYER_REGEN_ENABLED")
	f.pad:SetScript("OnEvent", function(self, event)
		if event == "PLAYER_REGEN_DISABLED" and f.editBox then
			f.editBox:ClearFocus()
		end
		if self.EnableGamePadButton then
			self:EnableGamePadButton(f.padWanted == true and f:IsShown() and event == "PLAYER_REGEN_ENABLED")
		end
	end)
	f:SetScript("OnShow", function()
		UIStyle.Play("windowOpen")
	end)
	f:SetScript("OnHide", function(self)
		if self.editBox then
			self.editBox:ClearFocus()
		end
		self.padWanted = false
		if self.pad.EnableGamePadButton then
			self.pad:EnableGamePadButton(false)
		end
		if not InCombatLockdown() and self.SetPropagateKeyboardInput then
			self:SetPropagateKeyboardInput(true)
		end
		dialogCurrent, dialogData = nil, nil
	end)
	dialogFrame = f
	return f
end

---@param key string
---@param def table
function UIStyle.RegisterDialog(key, def)
	UIStyle.Dialogs[key] = def
end

---@param key string
---@param textArg? any
---@param data? any
---@return table? dialog
function UIStyle.ShowDialog(key, textArg, data)
	local def = UIStyle.Dialogs[key]
	if not def then
		return nil
	end
	local f = dialogFrame or buildDialog()
	dialogCurrent, dialogData = def, data
	local text = def.text or ""
	if textArg ~= nil then
		text = string.format(text, textArg)
	end
	local PADDING, GAP = 18, 12
	f.button1:SetText(dialogPadLabel("PAD1", def.button1 or "Okay", def.padInput))
	local w1 = UIStyle.ButtonWidthForText and UIStyle.ButtonWidthForText(f.button1, 120) or 120
	f.button1:SetWidth(w1)
	local extraW = 0
	if def.button2 then
		f.button2:SetText(dialogPadLabel("PAD2", def.button2, def.padInput))
		local w2 = UIStyle.ButtonWidthForText and UIStyle.ButtonWidthForText(f.button2, 120) or 120
		f.button2:SetWidth(w2)
		extraW = GAP + w2
	end
	if def.button3 then
		f.button3:SetText(dialogPadLabel("PAD3", def.button3, def.padInput))
		local w3 = UIStyle.ButtonWidthForText and UIStyle.ButtonWidthForText(f.button3, 120) or 120
		f.button3:SetWidth(w3)
		extraW = extraW + GAP + w3
	end
	local alertOffset = def.showAlert and 20 or 0
	local width = math.max(360, 2 * (PADDING + alertOffset) + w1 + extraW)
	f:SetWidth(width)
	f.alert:SetShown(def.showAlert == true)
	f.text:ClearAllPoints()
	f.text:SetPoint("TOP", f, "TOP", alertOffset, -PADDING)
	f.text:SetWidth(width - 2 * (PADDING + alertOffset))
	f.text:SetText(text)
	local h = PADDING + (f.text:GetStringHeight() or 18)
	if def.hasEditBox then
		f.editBox:ClearAllPoints()
		f.editBox:SetPoint("TOP", f.text, "BOTTOM", 0, -12)
		f.editBox:Show()
		f.editBox:SetText(def.editText and def.editText(data) or "")
		h = h + 12 + f.editBox:GetHeight()
	else
		f.editBox:Hide()
	end
	f.button1:ClearAllPoints()
	f.button1:SetPoint("TOP", f, "TOP", alertOffset - extraW / 2, -h - 16)
	f.button1:Show()
	if def.button2 then
		f.button2:ClearAllPoints()
		f.button2:SetPoint("LEFT", f.button1, "RIGHT", GAP, 0)
		f.button2:Show()
	else
		f.button2:Hide()
	end
	if def.button3 then
		f.button3:ClearAllPoints()
		f.button3:SetPoint("LEFT", def.button2 and f.button2 or f.button1, "RIGHT", GAP, 0)
		f.button3:Show()
	else
		f.button3:Hide()
	end
	f:SetHeight(h + 16 + 24 + PADDING)
	f.padWanted = UIStyle.IsGamepadUI() or def.padInput == true
	if f.pad.EnableGamePadButton then
		f.pad:EnableGamePadButton(f.padWanted and not UIStyle.InCombat())
	end
	f:Show()
	if f.Raise then
		f:Raise()
	end
	if def.hasEditBox and not UIStyle.InCombat() and f.editBox.SetFocus then
		f.editBox:SetFocus()
	end
	return f
end

---@param key string
function UIStyle.CancelDialog(key)
	if dialogFrame and dialogFrame:IsShown() and dialogCurrent and dialogCurrent == UIStyle.Dialogs[key] then
		answerDialog(false)
	end
end

---@return boolean
function UIStyle.AnyDialogShown()
	return dialogFrame ~= nil and dialogFrame:IsShown()
end

-- Mask an icon texture to a clean circle with a bronze talent-node ring strictly inside its footprint.
---@param tex table
---@param parent table
---@param opts? { tint?: string }
---@return table tex
function UIStyle.RingIcon(tex, parent, opts)
	opts = opts or {}
	local hasAtlas = _G.C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("talents-node-circle-mask")
	if not tex.ftRingMask then
		tex.ftRingMask = parent:CreateMaskTexture()
		if hasAtlas and tex.ftRingMask.SetAtlas then
			tex.ftRingMask:SetAtlas("talents-node-circle-mask", false)
		else
			tex.ftRingMask:SetTexture(MASK_CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		end
		tex.ftRingMask:SetAllPoints(tex)
		tex:AddMaskTexture(tex.ftRingMask)
		tex.ftRing = parent:CreateTexture(nil, "OVERLAY")
		if hasAtlas and tex.ftRing.SetAtlas then
			tex.ftRing:SetAtlas("talents-node-circle-gray", false)
		else
			tex.ftRing:SetTexture(UIStyle.RING)
		end
		tex.ftRing:SetAllPoints(tex)
	end
	tex.ftRing:SetVertexColor(UIStyle.Color(opts.tint or "bronze4"))
	tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	tex.ftRing:Show()
	return tex
end

---@param parent table
---@param tex table
---@param pad? number
---@return table rim, table shade
function UIStyle.RimPicture(parent, tex, pad)
	pad = pad or 4
	local w, h = tex:GetSize()
	local rim = parent:CreateTexture(nil, "ARTWORK", nil, -2)
	rim:SetTexture(UIStyle.PICTURE_RIM)
	rim:SetPoint("CENTER", tex, "CENTER")
	rim:SetSize(w + pad, h + pad)
	rim:SetVertexColor(UIStyle.Color("bronze4"))
	local shade = parent:CreateTexture(nil, "ARTWORK", nil, -3)
	shade:SetTexture(UIStyle.PICTURE_SHADE)
	shade:SetPoint("CENTER", tex, "CENTER")
	shade:SetSize(w + pad + 14, h + pad + 14)
	shade:SetVertexColor(0, 0, 0, 1)
	return rim, shade
end

---@param parent table
---@return table badge
function UIStyle.NewBadge(parent)
	local badge = CreateFrame("Frame", nil, parent, "NewFeatureLabelNoAnimateTemplate")
	badge:SetScale(0.65)
	if badge.Label and badge.Label.ClearAllPoints then
		badge.Label:ClearAllPoints()
		badge.Label:SetPoint("LEFT")
		if badge.BGLabel then
			badge.BGLabel:ClearAllPoints()
			badge.BGLabel:SetPoint("LEFT", 0.5, -0.5)
		end
		if badge.Glow then
			badge.Glow:ClearAllPoints()
			badge.Glow:SetPoint("TOPLEFT", badge.Label, -6, 4)
			badge.Glow:SetPoint("BOTTOMRIGHT", badge.Label, 6, -4)
		end
	else
		badge.Label = UIStyle.Text(badge, "goldSmall", "LEFT")
		badge.Label:SetPoint("LEFT")
		badge.Label:SetText("NEW")
		badge:SetSize(28, 14)
	end
	return badge
end

local SCROLL_SCALE = 0.7
---@param parent table
---@return table line
function UIStyle.ScrollLine(parent)
	local line = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
	line:SetScale(SCROLL_SCALE)
	line.padSkip = true
	line.visible, line.position = 1, 0
	local setting = false
	function line:SetValues(visible, position)
		self.visible = visible or 1
		self.position = math.max(0, math.min(1, position or 0))
		if self.visible >= 0.999 then
			self:Hide()
			return
		end
		self:Show()
		setting = true
		if self.SetVisibleExtentPercentage then
			self:SetVisibleExtentPercentage(self.visible)
		end
		if self.SetPanExtentPercentage then
			self:SetPanExtentPercentage(math.max(0.01, self.visible * 0.25))
		end
		if self.SetScrollPercentage then
			self:SetScrollPercentage(self.position, true)
		end
		setting = false
	end
	if line.RegisterCallback then
		line:RegisterCallback("OnScroll", function(_, pos)
			if setting or not line.onScroll then
				return
			end
			line.onScroll(math.max(0, math.min(1, pos or 0)))
		end, line)
	end
	return line
end

---@param scroll table
---@param parent table
---@param step? number
---@return table line
function UIStyle.AttachScrollLine(scroll, parent, step)
	local line = UIStyle.ScrollLine(parent)
	line:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 5 / SCROLL_SCALE, 0)
	line:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 5 / SCROLL_SCALE, 0)
	local function update()
		local range = (scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange()) or 0
		local h = (scroll.GetHeight and scroll:GetHeight()) or 0
		if not scroll:IsShown() or range <= 0.5 or h <= 0 then
			line:Hide()
			return
		end
		line:SetValues(h / (h + range), (scroll:GetVerticalScroll() or 0) / range)
	end
	line.onScroll = function(position)
		scroll:SetVerticalScroll(position * (scroll:GetVerticalScrollRange() or 0))
	end
	if scroll.EnableMouseWheel then
		scroll:EnableMouseWheel(true)
	end
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local range = (self.GetVerticalScrollRange and self:GetVerticalScrollRange()) or 0
		local cur = (self.GetVerticalScroll and self:GetVerticalScroll()) or 0
		self:SetVerticalScroll(math.max(0, math.min(range, cur - delta * (step or 40))))
	end)
	for _, ev in ipairs({ "OnVerticalScroll", "OnScrollRangeChanged", "OnSizeChanged", "OnShow", "OnHide" }) do
		if scroll.HookScript then
			scroll:HookScript(ev, update)
		end
	end
	update()
	return line
end

---@param scroll table
---@param fullWidth number
---@param layoutFn fun(width: number): number
---@param gutter? number
---@return number inset
function UIStyle.LayoutScrollContent(scroll, fullWidth, layoutFn, gutter)
	local content = scroll:GetScrollChild()
	local viewH = (scroll.GetHeight and scroll:GetHeight()) or 0
	local offset = (scroll.GetVerticalScroll and scroll:GetVerticalScroll()) or 0
	content:SetWidth(fullWidth)
	local height = math.max(1, layoutFn(fullWidth))
	local inset = 0
	if viewH > 0 and height - viewH > 0.5 and viewH / height < 0.999 then
		inset = gutter or 14
		content:SetWidth(fullWidth - inset)
		height = math.max(1, layoutFn(fullWidth - inset))
	end
	content:SetHeight(height)
	if scroll.UpdateScrollChildRect then
		scroll:UpdateScrollChildRect()
	end
	offset = math.min(offset, math.max(0, height - viewH))
	if scroll.GetVerticalScroll and scroll:GetVerticalScroll() ~= offset then
		scroll:SetVerticalScroll(offset)
	end
	return inset
end

-- Optional combat presence watcher for HUD panels (immediate fade to 0.25 in combat unless fightTool).
local watched = setmetatable({}, { __mode = "k" })
---@param frame table
---@param isFightTool? boolean
---@return table frame
function UIStyle.Watch(frame, isFightTool)
	watched[frame] = isFightTool == true
	return frame
end

local combatWatch = CreateFrame("Frame")
combatWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
combatWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
combatWatch:SetScript("OnEvent", function(_, event)
	local inCombat = event == "PLAYER_REGEN_DISABLED"
	for frame, isFightTool in pairs(watched) do
		if inCombat and frame.CancelDrag then
			frame:CancelDrag()
		end
		if not isFightTool and frame.SetAlpha then
			frame:SetAlpha(inCombat and 0.25 or 1)
		end
	end
end)

---@param frame table
function UIStyle.Flash(frame)
	if not frame then
		return
	end
	if not frame.flashTex then
		frame.flashTex = UIStyle.Wash(frame, "BACKGROUND", 1, 0.82, 0.25, 0.30, 1)
		frame.flashTex:SetAllPoints()
	end
	frame.flashTex:Show()
	if _G.C_Timer and C_Timer.After then
		C_Timer.After(0.45, function()
			if frame.flashTex then
				frame.flashTex:Hide()
			end
		end)
	end
end

-- Claim GameTooltip cleanly: hides prior unrelated owners and stale GameTooltipStatusBar before anchoring.
---@param owner table
---@param anchor? string
---@return table|nil tooltip
function UIStyle.OwnGameTooltip(owner, anchor)
	local tip = _G.GameTooltip
	if not (tip and owner) then
		return nil
	end
	if tip.IsOwned and not tip:IsOwned(owner) and tip.Hide then
		tip:Hide()
	end
	local bar = _G.GameTooltipStatusBar
	if bar and bar.Hide then
		bar:Hide()
	end
	tip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
	return tip
end

-- Bind unified mouse-hover and PadNav-focus tooltip display onto a frame or control.
---@param frame table
---@param render fun(tip: table, owner: table)
---@param anchor? string
function UIStyle.BindTooltip(frame, render, anchor)
	if not (frame and type(render) == "function") then
		return
	end
	local function showTip(self)
		local tip = UIStyle.OwnGameTooltip(self, anchor)
		if not tip then
			return
		end
		render(tip, self)
		if tip.Show then
			tip:Show()
		end
	end
	local function hideTip(self)
		local tip = _G.GameTooltip
		if not tip then
			return
		end
		local owned = (tip.IsOwned and tip:IsOwned(self)) or (tip.GetOwner and tip:GetOwner() == self)
		if owned and tip.Hide then
			tip:Hide()
		end
	end
	frame.onHot = function(self, hot)
		if hot then
			showTip(self)
		else
			hideTip(self)
		end
	end
	local target = (type(frame.slider) == "table" and frame.slider) or frame
	if target.HookScript then
		target:HookScript("OnEnter", function()
			showTip(frame)
		end)
		target:HookScript("OnLeave", function()
			hideTip(frame)
		end)
	end
end

-- Create a real Minimap-child rim-orbiting button (collector-safe, combat-locked drag, Bronze/Gold ring).
---@param name string
---@param opts? { icon?: string|number, size?: number, iconSize?: number, defaultAngle?: number, offset?: number, save?: table, parent?: table, tint?: string, hoverTint?: string, strata?: string, frameLevel?: number, watch?: boolean, combat?: boolean, onClick?: fun(self: table, buttonName: string), onEnter?: fun(self: table), onLeave?: fun(self: table), onAngle?: fun(angle: number), tooltip?: fun(tip: table, owner: table), tooltipAnchor?: string }
---@return table button
function UIStyle.CreateMinimapButton(name, opts)
	opts = opts or {}
	local host = opts.parent or _G.Minimap or _G.UIParent
	local size = opts.size or 32
	local iconSize = opts.iconSize or math.max(18, size - 8)
	local defaultAngle = (opts.defaultAngle or 225) % 360
	local offset = opts.offset or 5
	local restTint = opts.tint or "bronze4"
	local hotTint = opts.hoverTint or "goldHighlight"
	local save = type(opts.save) == "table" and opts.save or nil

	local btn = CreateFrame("Button", name, host)
	btn.isMinimapButton = true
	btn:SetSize(size, size)
	btn:SetFrameStrata(opts.strata or "MEDIUM")
	btn:SetFrameLevel(opts.frameLevel or 8)
	if btn.SetClampedToScreen then
		btn:SetClampedToScreen(true)
	end
	if btn.EnableMouse then
		btn:EnableMouse(true)
	end
	if btn.RegisterForClicks then
		btn:RegisterForClicks("AnyUp")
	end
	if btn.RegisterForDrag then
		btn:RegisterForDrag("LeftButton")
	end

	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetSize(iconSize, iconSize)
	icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
	if opts.icon then
		icon:SetTexture(opts.icon)
	end
	UIStyle.RingIcon(icon, btn, { tint = restTint })
	btn.icon = icon
	btn.ring = icon.ftRing

	local currentAngle = (save and type(save.angle) == "number" and (save.angle % 360)) or defaultAngle
	local dragging, preDragAngle = false, currentAngle

	local function orbitRadius()
		local rawW = host and host.GetWidth and host:GetWidth()
		local width = (UIStyle.CanAccess(rawW) and type(rawW) == "number" and rawW > 0) and rawW or 140
		return width / 2 + offset
	end

	local function applyAngle(deg)
		currentAngle = deg % 360
		-- Yield placement whenever a collector (e.g. FlareUI MinimapBag) reparents the button.
		if not host or (btn.GetParent and btn:GetParent() ~= host) then
			return
		end
		local rad = math.rad(currentAngle)
		local radius = orbitRadius()
		btn:ClearAllPoints()
		btn:SetPoint("CENTER", host, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
	end

	local function cursorAngle()
		if not (host and host.GetCenter and host.GetEffectiveScale and _G.GetCursorPosition) then
			return nil
		end
		local mx, my = host:GetCenter()
		local scale = host:GetEffectiveScale()
		local cx, cy = _G.GetCursorPosition()
		if not (UIStyle.CanAccess(mx, my, scale, cx, cy) and type(scale) == "number" and scale > 0) then
			return nil
		end
		if type(mx) ~= "number" or type(my) ~= "number" or type(cx) ~= "number" or type(cy) ~= "number" then
			return nil
		end
		return math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
	end

	local function stopDrag(commit)
		if not dragging then
			btn:SetScript("OnUpdate", nil)
			return
		end
		dragging = false
		btn:SetScript("OnUpdate", nil)
		if not commit then
			applyAngle(preDragAngle)
			return
		end
		if save then
			save.angle = currentAngle
			save.point, save.x, save.y = nil, nil, nil
		end
		if opts.onAngle then
			opts.onAngle(currentAngle)
		end
	end

	function btn:GetAngle()
		return currentAngle
	end

	function btn:SetAngle(deg, persist)
		if type(deg) ~= "number" then
			return
		end
		applyAngle(deg)
		if persist and save then
			save.angle = currentAngle
			save.point, save.x, save.y = nil, nil, nil
		end
	end

	function btn:Place()
		local deg = (save and type(save.angle) == "number" and save.angle) or defaultAngle
		applyAngle(deg)
	end

	function btn:ResetAngle()
		if save then
			save.angle, save.point, save.x, save.y = nil, nil, nil, nil
		end
		applyAngle(defaultAngle)
	end

	function btn:CancelDrag()
		stopDrag(false)
	end

	if type(opts.tooltip) == "function" then
		local renderTip = opts.tooltip
		local tipAnchor = opts.tooltipAnchor or "ANCHOR_BOTTOMLEFT"
		btn.onHot = function(self, hot)
			if hot then
				local tip = UIStyle.OwnGameTooltip(self, tipAnchor)
				if not tip then
					return
				end
				renderTip(tip, self)
				if tip.Show then
					tip:Show()
				end
			else
				local tip = _G.GameTooltip
				if not tip then
					return
				end
				local owned = (tip.IsOwned and tip:IsOwned(self))
					or (tip.GetOwner and tip:GetOwner() == self)
					or (tip.IsOwned == nil and tip.GetOwner == nil)
				if owned and tip.Hide then
					tip:Hide()
				end
			end
		end
	end

	btn:SetScript("OnEnter", function(self)
		self.isHot = true
		if self.ring and self.ring.SetVertexColor then
			self.ring:SetVertexColor(UIStyle.Color(hotTint))
		end
		if opts.onEnter then
			opts.onEnter(self)
		end
		if self.onHot then
			self:onHot(true)
		end
	end)
	btn:SetScript("OnLeave", function(self)
		self.isHot = false
		if self.ring and self.ring.SetVertexColor then
			self.ring:SetVertexColor(UIStyle.Color(restTint))
		end
		if opts.onLeave then
			opts.onLeave(self)
		end
		if self.onHot then
			self:onHot(false)
		end
	end)
	btn:SetScript("OnMouseDown", function()
		if icon.ClearAllPoints then
			icon:ClearAllPoints()
			icon:SetPoint("CENTER", btn, "CENTER", 1, -1)
		end
	end)
	btn:SetScript("OnMouseUp", function()
		if icon.ClearAllPoints then
			icon:ClearAllPoints()
			icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
		end
	end)
	btn:SetScript("OnHide", function(self)
		stopDrag(false)
		self.isHot = false
		if icon.ClearAllPoints then
			icon:ClearAllPoints()
			icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
		end
		if self.ring and self.ring.SetVertexColor then
			self.ring:SetVertexColor(UIStyle.Color(restTint))
		end
		if self.onHot then
			self:onHot(false)
		end
	end)
	btn:SetScript("OnDragStart", function()
		if UIStyle.Locked() or (btn.GetParent and btn:GetParent() ~= host) then
			return
		end
		preDragAngle = currentAngle
		dragging = true
		btn:SetScript("OnUpdate", function()
			if UIStyle.InCombat() then
				stopDrag(false)
				return
			end
			local deg = cursorAngle()
			if deg then
				applyAngle(deg)
			end
		end)
	end)
	btn:SetScript("OnDragStop", function()
		stopDrag(not UIStyle.InCombat())
	end)
	if opts.onClick then
		local handleClick = opts.onClick
		btn:SetScript("OnClick", function(self, buttonName)
			handleClick(self, buttonName)
		end)
	end

	if opts.watch ~= false then
		UIStyle.Watch(btn, opts.combat == true)
	end
	btn:Place()
	return btn
end
