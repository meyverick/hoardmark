-- ui-style-widgets-template.lua -- engine part 5 of 11: widgets.lua, copy as widgets.lua after layout.lua

local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle
local Size, Color, D = UIStyle.Size, UIStyle.Color, UIStyle.DRAWN

function UIStyle.BackSheet(f, file, tint, alpha, edge, sub, blend, anchor, inset)
	local o = { anchor = anchor, tint = tint, alpha = alpha, edge = edge, fill = false }
	o.layer = blend and "BACKGROUND" or (sub == "BORDER" and "BORDER" or "BACKGROUND")
	o.sub, o.blend = type(sub) == "number" and sub or nil, blend
	if file == "glow.tga" then
		o.corner, o.outset = edge == 24 and 32 or 16, (edge == 24 and 12 or 6) - (inset or 0)
	end
	return UIStyle.Sheet(f, file, o)
end
local sheet = UIStyle.BackSheet

function UIStyle.AttachHoverGlow(frame, opts)
	if opts and opts.noGlow then
		return nil
	end
	local glow = sheet(
		frame,
		"glow.tga",
		(opts and opts.tint) or "accent",
		(opts and opts.alpha) or D.buttonGlow,
		12,
		-1,
		"ADD",
		nil,
		6
	) -- inset 6 cancels the 6 halo outset: glow stays flush inside button bounds
	glow:SetMult(0)
	frame.hoverGlow = glow
	return glow
end

local function lerp(a, b, f)
	return a + (b - a) * f
end
UIStyle.Lerp = lerp

---@param parent table
---@param role "small"|"body"|"title"|"display"|"number"
---@param key? string
---@param layer? string
---@return table
function UIStyle.Text(parent, role, key, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY", UIStyle.ROLES[role])
	fs.role, fs.key = role, key
	function fs:SetKey(newKey)
		self.key = newKey
		UIStyle.Repaint1(self)
	end
	return UIStyle.Register(fs, function(self)
		self:SetFontObject(UIStyle.ROLES[self.role])
		if self.key then
			self:SetTextColor(Color(self.key))
		end
	end)
end

function UIStyle.Number(parent, width, key)
	local fs = UIStyle.Text(parent, "number", key or "text")
	fs:SetJustifyH("RIGHT")
	fs:SetWidth(width)
	return fs
end

local SMALLER = { display = "title", title = "body", body = "small" }
function UIStyle.FitText(fs, room)
	fs.baseRole = fs.baseRole or fs.role
	fs.role = fs.baseRole
	fs:SetFontObject(UIStyle.ROLES[fs.role])
	while fs:GetStringWidth() > room and SMALLER[fs.role] do
		fs.role = SMALLER[fs.role]
		fs:SetFontObject(UIStyle.ROLES[fs.role])
	end
	return fs:GetStringWidth() <= room
end

local function box(f, rel, x1, y1, x2, y2, br)
	f:SetPoint("TOPLEFT", rel, "TOPLEFT", x1, y1)
	f:SetPoint(br or "BOTTOMRIGHT", rel, br or "BOTTOMRIGHT", x2, y2)
end

local function call(obj, m, ...)
	return obj and obj[m] and obj[m](obj, ...)
end

local function present(window)
	local group = window:CreateAnimationGroup()
	local rise = group:CreateAnimation("Translation")
	rise:SetOffset(0, -8)
	rise:SetDuration(UIStyle.MOTION.open)
	rise:SetSmoothing("OUT")
	window:HookScript("OnShow", function(self)
		self.dismissing, self.presence = false, "active"
		UIStyle.StopTween(self, "dismiss")
		UIStyle.StopTween(self, "presence")
		if not UIStyle.reduceMotion then
			self:SetAlpha(0)
			group:Play(true)
		end
		UIStyle.TweenValue(self, "present", 0, 1, UIStyle.MOTION.open, function(a)
			self:SetAlpha(a)
		end)
		UIStyle.Play(self.track == "H" and "hudOpen" or "windowOpen")
	end)
	window:HookScript("OnHide", function(self)
		UIStyle.Play(self.track == "H" and "hudClose" or "windowClose")
	end)
end
UIStyle.Present = present

local function unlocked()
	return not UIStyle.Locked()
end

local function attachResize(window, width, height, opts)
	local minW, minH = opts.minWidth or width, opts.minHeight or height
	call(window, "SetResizable", true)
	call(window, "SetResizeBounds", minW, minH, opts.maxWidth, opts.maxHeight)
	local resize = CreateFrame("Button", nil, window, "PanelResizeButtonTemplate")
	resize:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -4, 4)
	call(resize, "Init", window, minW, minH, opts.maxWidth, opts.maxHeight)
	window.onResizeStartCallback = function()
		return unlocked() and UIStyle.PinTopLeft(window)
	end
	call(resize, "SetOnResizeStoppedCallback", function(t)
		if not UIStyle.InCombat() and t.save then
			t.save.w, t.save.h = t:GetWidth(), t:GetHeight()
			UIStyle.SavePlacement(t, t.save)
		end
		if opts.onResize then
			opts.onResize(t)
		end
	end)
	window.resize = resize
end

local function buildTrackB(window, width, height, title, opts, dismiss)
	local noPort = opts.portrait == false
	local shell =
		CreateFrame("Frame", nil, window, noPort and "DefaultPanelTemplate" or "PortraitFrameTemplateNoCloseButton")
	shell:SetAllPoints(window)
	window.shell = shell
	call(title and shell, "SetTitle", title)
	if type(opts.portrait) == "string" then
		local ok = _G.C_Texture and _G.C_Texture.GetAtlasInfo and _G.C_Texture.GetAtlasInfo(opts.portrait)
		call(shell, ok and "SetPortraitAtlasRaw" or "SetPortraitToAsset", opts.portrait)
	elseif opts.portrait == true then
		call(shell, "SetPortraitToUnit", opts.portraitUnit or "player")
	end
	local nativeTitle = type(shell.TitleContainer) == "table" and shell.TitleContainer.TitleText
	window.title = nativeTitle or UIStyle.Text(window, "title", "voice")
	if not nativeTitle then
		window.title:SetPoint("TOPLEFT", 18, -8)
		call(title and window.title, "SetText", title)
	end
	local lvl = (type(shell.NineSlice) == "table" and shell.NineSlice.GetFrameLevel and shell.NineSlice:GetFrameLevel())
		or shell:GetFrameLevel()
	local inset = CreateFrame("Frame", nil, window, "InsetFrameTemplate")
	inset:SetFrameLevel(lvl + 2)
	box(inset, window, noPort and 6 or 4, opts.insetTop or (noPort and -26 or -60), -6, 26)
	window.insets = { inset }
	if not opts.noClose then
		window.close = CreateFrame("Button", nil, window, "UIPanelCloseButtonNoScripts")
		window.close:SetFrameLevel(lvl + 10)
		window.close:SetSize(28, 28)
		window.close:SetPoint("TOPRIGHT", window, "TOPRIGHT", 0, 3)
		window.close:SetScript("OnClick", dismiss)
	end
	window.grip = CreateFrame("Button", nil, window, "PanelDragBarTemplate")
	box(window.grip, window, 0, 0, opts.noClose and 0 or -28, 0, "TOPRIGHT")
	window.grip:SetHeight(28)
	window.grip:SetFrameLevel(lvl + 9)
	call(window.grip, "Init", window)
	window.onDragStartCallback = unlocked -- parity-ok: Track B PanelDragBarTemplate guarded by UIStyle.Locked
	if opts.resizable then
		attachResize(window, width, height, opts)
		call(window.resize, "SetFrameLevel", lvl + 10)
	end
	window.content:SetFrameLevel(lvl + 6)
	box(window.content, inset, 8, -8, -8, 8)
end

local function toggleEscape(name, skip)
	if skip then
		return
	end
	_G.UISpecialFrames = _G.UISpecialFrames or {}
	for _, n in ipairs(_G.UISpecialFrames) do
		if n == name then
			return
		end
	end
	table.insert(_G.UISpecialFrames, name)
end
UIStyle.ToggleEscape = toggleEscape

-- Track H translucent veil overlay window (edge, corner brackets, combat-locked drag grip, icon close).
local function buildTrackH(window, _, _, title, opts, dismiss)
	window.track = "H"
	window._hasVeil = true
	local tint = opts.floating and "veil" or "veilRead"
	window.veil = UIStyle.Sheet(window, "veil.tga", { tint = tint, edge = 12, layer = "BACKGROUND", sub = -2 })
	window.edge = sheet(window, "edge.tga", "edge", D.windowEdge, 12, "BORDER")
	window.brackets = {}
	for _, corner in ipairs({
		{ "tl", "TOPLEFT", 2, -2 },
		{ "tr", "TOPRIGHT", -2, -2 },
		{ "bl", "BOTTOMLEFT", 2, 2 },
		{ "br", "BOTTOMRIGHT", -2, 2 },
	}) do
		local tex = UIStyle.Tex(window, "bracket.tga", "accent", 0.9, "OVERLAY")
		tex:SetSize(8, 8)
		tex:SetPoint(corner[2], window, corner[2], corner[3], corner[4])
		window.brackets[corner[1]] = tex
	end
	window.title = UIStyle.Text(window, "title", "voice")
	window.title:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -10)
	call(title and window.title, "SetText", title)
	local lvl = window:GetFrameLevel()
	window.grip = CreateFrame("Frame", nil, window)
	box(window.grip, window, 0, 0, opts.noClose and 0 or -32, 0, "TOPRIGHT")
	window.grip:SetHeight(36)
	window.grip:SetFrameLevel(lvl + 9)
	if not opts.noClose then
		window.close = CreateFrame("Button", nil, window)
		window.close:SetFrameLevel(lvl + 10)
		window.close:SetSize(28, 28)
		window.close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -4, -4)
		window.close.icon = UIStyle.Icon(window.close, "uitools-icon-close", 16, "X")
		window.close:SetScript("OnClick", dismiss)
	end
	window.content:SetFrameLevel(lvl + 6)
	box(window.content, window, 12, -36, -12, 12)
end

---@class UIStyleWindowOpts
---@field track? "B"|"H"
---@field hud? boolean
---@field floating? boolean
---@field portrait? boolean|string
---@field portraitUnit? string
---@field insetTop? number
---@field resizable? boolean
---@field minWidth? number
---@field minHeight? number
---@field maxWidth? number
---@field maxHeight? number
---@field onResize? fun(win: table)
---@field noClose? boolean
---@field noGlow? boolean
---@field noEscape? boolean

---@param name string
---@param width number
---@param height number
---@param title? string
---@param save? table
---@param default? { point: string, x: number, y: number }
---@param opts? UIStyleWindowOpts
---@return table window
function UIStyle.CreateWindow(name, width, height, title, save, default, opts)
	opts = opts or {}
	local window, rs = CreateFrame("Frame", name, UIParent), opts.resizable and save
	window.save, window.default = save or {}, default
	window.track = (opts.track == "H" or opts.hud == true) and "H" or "B"
	local w = math.max(opts.minWidth or 0, (rs and rs.w) or width)
	local h = math.max(opts.minHeight or 0, (rs and rs.h) or height)
	window:SetSize(w, h)
	window:SetFrameStrata("MEDIUM")
	window.content = CreateFrame("Frame", nil, window)
	if not opts.noGlow then
		window.glow = sheet(window, "glow.tga", "accent", D.windowGlow, 24, -8, "ADD")
		window.glow:SetMult(0)
	end
	local function dismiss()
		UIStyle.Dismiss(window)
	end
	if window.track == "H" then
		buildTrackH(window, width, height, title, opts, dismiss)
	else
		buildTrackB(window, width, height, title, opts, dismiss)
	end
	UIStyle.Scalable(window, window.save)
	UIStyle.MakeMovable(window, window.grip, window.save, default)
	window:Hide()
	present(window)
	toggleEscape(name, opts.noEscape)
	function window:SetFocused(focused)
		if self.glow then
			local a, b = focused and 0 or 1, focused and 1 or 0
			UIStyle.TweenValue(self, "glow", a, b, UIStyle.MOTION.hoverIn, function(m)
				self.glow:SetMult(m)
			end)
		end
	end
	return window
end

-- Single translucent Track H child panel (veil.tga + edge.tga); refuses nested veils.
---@param parent table
---@param width? number
---@param height? number
---@param opts? boolean|{ read?: boolean, edge?: number }
---@return table panel
function UIStyle.CreatePanel(parent, width, height, opts)
	local cur = parent
	while cur do
		assert(not cur._hasVeil, "nested Track H veils are forbidden")
		cur = cur.GetParent and cur:GetParent() or nil
	end
	local read = opts == true or (type(opts) == "table" and opts.read == true)
	local edgeSize = (type(opts) == "table" and opts.edge) or 8
	local panel = CreateFrame("Frame", nil, parent)
	panel.track, panel._hasVeil = "H", true
	if width and height then
		panel:SetSize(width, height)
	end
	panel.veil = UIStyle.Sheet(
		panel,
		"veil.tga",
		{ tint = read and "veilRead" or "veil", edge = edgeSize, layer = "BACKGROUND", sub = -1 }
	)
	panel.edge = sheet(panel, "edge.tga", "edge", D.panelEdge, edgeSize, "BORDER")
	return panel
end

-- Native Blizzard button chrome (UIPanelButtonTemplate, gold for primary) with additive glow and press feedback.
--
-- Gold crop provenance: the shipped `UI-DialogBox-goldbutton-{up,down,disabled}-{left,middle,right}`
-- textures carry transparent margins and a baked drop shadow. Decoded with `wow_texture_export`
-- (flavor forever, build 1.60.1.71037), the solid body (alpha above 200) is `Left` columns 15-63,
-- `Middle` all 64 columns, `Right` columns 0-13, rows 1-26 of 32 on all three textures, identical in
-- every state. Cropping to that body makes the visible gold fill the frame like the red art.
UIStyle.GOLD_CROP = {
	left = { tex = { 15 / 64, 1, 1 / 32, 27 / 32 }, width = 49 },
	middle = { tex = { 0, 1, 1 / 32, 27 / 32 } },
	right = { tex = { 0, 14 / 32, 1 / 32, 27 / 32 }, width = 14 },
}

---@param parent table
---@param text? string
---@param width number
---@param onClick? fun(btn: table, ...)
---@param opts? { primary?: boolean, combat?: boolean, silent?: boolean, noGlow?: boolean, tint?: string, alpha?: number }
---@return table button
function UIStyle.CreateButton(parent, text, width, onClick, opts)
	opts = opts or {}
	local template = opts.primary and "UIPanelGoldButtonTemplate" or "UIPanelButtonTemplate"
	local button = CreateFrame("Button", nil, parent, template)
	button.isPrimary = opts.primary == true
	button:SetSize(width, math.max(Size("target"), 28))
	button:SetText(text or "")
	if opts.primary then
		local crop = UIStyle.GOLD_CROP
		if button.Left and button.Left.SetTexCoord then
			local tex = crop.left.tex
			button.Left:SetTexCoord(tex[1], tex[2], tex[3], tex[4])
			button.Left:SetWidth(crop.left.width)
		end
		if button.Middle and button.Middle.SetTexCoord then
			local tex = crop.middle.tex
			button.Middle:SetTexCoord(tex[1], tex[2], tex[3], tex[4])
		end
		if button.Right and button.Right.SetTexCoord then
			local tex = crop.right.tex
			button.Right:SetTexCoord(tex[1], tex[2], tex[3], tex[4])
			button.Right:SetWidth(crop.right.width)
		end
		local glow = button.GetHighlightTexture and button:GetHighlightTexture() or nil
		if glow and glow.ClearAllPoints and glow.SetAllPoints then
			glow:ClearAllPoints()
			glow:SetAllPoints(button)
		end
	end
	UIStyle.AttachHoverGlow(button, opts)
	local fs = button.GetFontString and button:GetFontString() or nil
	if not fs then
		fs = UIStyle.Text(button, "body")
		fs:SetPoint("CENTER")
		fs:SetText(text or "")
	end
	button.label = fs
	if button.label and button.label.ClearAllPoints and button.label.SetPoint then
		button.label:ClearAllPoints()
		button.label:SetPoint("CENTER", button, "CENTER", 0, 0)
	end
	button.normalFont = fs.GetFontObject and fs:GetFontObject() or UIStyle.ROLES.body
	UIStyle.Interactive(button, function(self, hot)
		if self.hoverGlow then
			self.hoverGlow:SetMult(self:IsEnabled() and hot or 0)
		end
	end)
	UIStyle.Pressable(button, button.label)
	local function refit(self)
		UIStyle.Repaint1(self)
		if self.fit then
			UIStyle.FitButton(self, self.fit[1], self.fit[2])
		end
	end
	button:HookScript("OnEnable", refit)
	button:HookScript("OnDisable", refit)
	local handler = function(self, ...)
		if not opts.silent then
			UIStyle.Play("click")
		end
		if onClick then
			onClick(self, ...)
		end
	end
	button:SetScript("OnClick", opts.combat and handler or UIStyle.Guard(handler))
	return button
end
