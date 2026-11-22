-- ui-widgets-more-template.lua -- engine part 7 of 11: widgets_more.lua, copy as widgets_more.lua after button_fit.lua

local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle
local Size, Color, lerp, back = UIStyle.Size, UIStyle.Color, UIStyle.Lerp, UIStyle.BackSheet

-- Focusable numeric stepper row supporting D-pad, triggers (big step), click arrows, and wheel.
---@param parent table
---@param label string
---@param opts { get: fun(): number, set: fun(v: number), min?: number, max?: number, step?: number, big?: number, decimals?: number, combat?: boolean, silent?: boolean }
---@return table row
function UIStyle.CreateValueRow(parent, label, opts)
	local row = CreateFrame("Button", nil, parent)
	row.opts = opts
	row:SetHeight(Size("target"))
	local D = UIStyle.DRAWN
	row.ResultBG = row:CreateTexture(nil, "BACKGROUND", nil, -1)
	row.ResultBG:SetAtlas("groupfinder-highlightbar")
	row.ResultBG:SetPoint("TOPLEFT", row, "TOPLEFT", 3, -2)
	row.ResultBG:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -3, 0)
	row.back = row.ResultBG
	row.Highlight = row:CreateTexture(nil, "HIGHLIGHT", nil, 0)
	row.Highlight:SetAtlas("groupfinder-highlightbar-blue")
	row.Highlight:SetBlendMode("ADD")
	row.Highlight:SetPoint("TOPLEFT", row, "TOPLEFT", 3, -2)
	row.Highlight:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -3, 0)
	row.highlight = row.Highlight
	row.highlight:SetVertexColor(1, 1, 1, 0)
	row.label = UIStyle.Text(row, "body")
	row.label:SetPoint("LEFT", 10, 0)
	row.label:SetText(label)
	row.value = UIStyle.Number(row, 48, "text")
	row.value:SetPoint("RIGHT", -34, 0)
	row.arrows = {}
	local ARROWS = { [-1] = { "common-icon-backarrow", "<" }, [1] = { "common-icon-forwardarrow", ">" } }
	for dir, art in pairs(ARROWS) do
		local arrow = CreateFrame("Button", nil, row)
		arrow:SetSize(Size("target"), Size("target"))
		arrow:SetPoint("RIGHT", dir < 0 and -86 or -2, 0)
		arrow.icon = UIStyle.Icon(arrow, art[1], 16, art[2])
		arrow:SetScript("OnClick", function()
			row:Step(dir)
		end)
		row.arrows[dir] = arrow
		row[dir < 0 and "dec" or "inc"] = arrow
	end
	-- snap-ok: value row method that animates readout via UIStyle.CountTo
	function row:SetValue(value)
		if not self:IsEnabled() or (not opts.combat and UIStyle.Locked()) then
			return
		end
		local prev = opts.get()
		value = math.max(opts.min or 0, math.min(opts.max or math.huge, value))
		opts.set(value)
		UIStyle.CountTo(self.value, value, opts.decimals)
		if value ~= prev and not opts.silent then
			UIStyle.Play("step")
		end
	end
	function row:Step(dir, big)
		-- snap-ok: calls row:SetValue which animates readout via UIStyle.CountTo
		self:SetValue(opts.get() + dir * (big and opts.big or opts.step or 1))
	end
	row:EnableMouseWheel(true)
	-- parity-ok: CreateValueRow pairs mouse wheel with D-pad/trigger Step and arrow buttons
	row:SetScript("OnMouseWheel", function(self, delta)
		self:Step(delta > 0 and 1 or -1)
	end)
	UIStyle.Interactive(row, function(self, hot)
		local enabled = self:IsEnabled()
		self.highlight:SetVertexColor(1, 1, 1, enabled and (0.75 * hot) or 0)
		local r1, g1, b1 = Color("dim")
		local r2, g2, b2 = Color("voice")
		self.label:SetTextColor(lerp(r1, r2, hot), lerp(g1, g2, hot), lerp(b1, b2, hot), enabled and 1 or 0.65)
		for _, arrow in pairs(self.arrows) do
			arrow:SetEnabled(enabled)
			arrow.icon:SetTint(Color("accent"))
			-- snap-ok: driven by eased UIStyle.Interactive hot value
			arrow.icon:SetAlpha(enabled and lerp(D.arrowRest, 1, hot) or 0.45)
		end
	end)
	row:HookScript("OnEnable", UIStyle.Repaint1)
	row:HookScript("OnDisable", UIStyle.Repaint1)
	row.value:SetText(string.format("%." .. (opts.decimals or 0) .. "f", opts.get()))
	return row
end

-- Forever casting-bar art under its AtlasInfo spelling (atlas lookups ignore case, so Blizzard's
-- lowercase "ui-castingbar-*" names the same art). Returns nil when the client lacks it, keeping
-- the flat track.
function UIStyle.CastAtlas(name)
	local info = _G.C_Texture and _G.C_Texture.GetAtlasInfo
	if info and info(name) then
		return name
	end
	return nil
end

-- Thin status bar supporting smooth transitions and sealed combat durations.
local KIND = { accent = "accent", good = "good", bad = "bad", voice = "voice" }

---@param parent table
---@param width number
---@param height number
---@return table bar
function UIStyle.CreateBar(parent, width, height)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetSize(width, height)
	bar:SetStatusBarTexture(UIStyle.FLAT)
	bar:SetMinMaxValues(0, 1)
	-- snap-ok: initial bar fill at build before show
	bar:SetValue(0)
	bar.track = UIStyle.Mark(bar, "BACKGROUND", "edge", UIStyle.DRAWN.barTrack)
	bar.track:SetAllPoints()
	-- Forever casting-bar chrome when the client ships it, flat track otherwise.
	local chromeBg = UIStyle.CastAtlas("UI-CastingBar-Background")
	local chromeFrame = UIStyle.CastAtlas("UI-CastingBar-Frame")
	local chromePip = UIStyle.CastAtlas("UI-CastingBar-Pip")
	if chromeBg or chromeFrame then
		bar.track:Hide()
		if chromeBg then
			bar.backdrop = bar:CreateTexture(nil, "BACKGROUND")
			bar.backdrop:SetAtlas(chromeBg)
			bar.backdrop:SetAllPoints()
		end
		if chromeFrame then
			bar.border = bar:CreateTexture(nil, "OVERLAY")
			bar.border:SetAtlas(chromeFrame)
			bar.border:SetAllPoints()
		end
	end
	bar.kind = "accent"
	bar.spark = UIStyle.Tex(bar, "spark.tga", "text", UIStyle.DRAWN.barSpark, "OVERLAY")
	if bar.spark.SetBlendMode then
		bar.spark:SetBlendMode("ADD")
	end
	if chromePip and bar.spark.SetAtlas then
		bar.spark:SetAtlas(chromePip)
		bar.spark:SetSize(6, height + 6)
	else
		bar.spark:SetSize(10, height * 3)
	end
	bar.spark:SetPoint("CENTER", bar:GetStatusBarTexture(), "RIGHT", 0, 0)
	UIStyle.Register(bar, function(self)
		self:SetStatusBarColor(Color(KIND[self.kind] or "accent"))
	end)
	function bar:SetProgress(value, kind)
		self.kind = kind or self.kind
		UIStyle.Repaint1(self)
		self:SetMinMaxValues(0, 1) -- undo any earlier SetSealed range
		value = math.max(0, math.min(1, value or 0))
		UIStyle.TweenValue(self, "fill", self:GetValue(), value, UIStyle.MOTION.bar, function(v)
			self:SetValue(v)
		end)
	end
	function bar:SetSealed(value, minValue, maxValue)
		UIStyle.StopTween(self, "fill")
		self:SetMinMaxValues(minValue, maxValue)
		self:SetValue(value)
	end
	return bar
end

-- Row pool + tab rail + page switcher.
function UIStyle.CreatePool(parent, build)
	local pool = { rows = {} }
	function pool:Get(index)
		local row = self.rows[index]
		if not row then
			row = build(parent, index)
			self.rows[index] = row
		end
		row:Show()
		return row
	end
	function pool:Trim(count)
		for i = count + 1, #self.rows do
			local row = self.rows[i]
			if row.SetHot then
				row:SetHot(false)
			end
			row:Hide()
		end
	end
	return pool
end

---@param parent table
---@param tabs { key: string, label: string }[]
---@param onSwitch fun(key: string)
---@return table rail
function UIStyle.CreateTabRail(parent, tabs, onSwitch)
	local rail, width, y, gap = CreateFrame("Frame", nil, parent), 84, 0, UIStyle.Size("gap")
	parent.rail, rail.buttons, rail.order = rail, {}, {}
	rail:SetWidth(width)
	for _, tab in ipairs(tabs) do
		local btn = UIStyle.CreateButton(rail, tab.label, width, function()
			if tab.key ~= rail.active then
				UIStyle.Play("tab")
				onSwitch(tab.key)
			end
		end, { combat = true, silent = true })
		btn:SetPoint("TOPLEFT", rail, "TOPLEFT", 0, -y)
		rail[tab.key], rail.buttons[tab.key], rail.order[#rail.order + 1] = btn, btn, tab.key
		y = y + Size("target") + gap
	end
	rail:SetHeight(math.max(1, y - gap))
	rail.marker = UIStyle.Mark(rail, "OVERLAY", "accent", UIStyle.DRAWN.railMarker)
	rail.marker:SetSize(2, Size("target"))
	rail.markerY = 0
	function rail:SetActive(key)
		local from, to = self.markerY, (self:IndexOf(key) - 1) * (Size("target") + gap)
		self.active = key
		UIStyle.TweenValue(self, "marker", from, to, UIStyle.MOTION.tab, function(v)
			self.markerY = v
			self.marker:ClearAllPoints()
			self.marker:SetPoint("TOPLEFT", self, "TOPLEFT", -6, -v)
		end)
	end
	function rail:IndexOf(key)
		for i, k in ipairs(self.order) do
			if k == key then
				return i
			end
		end
		return 1
	end
	function rail:Step(dir)
		local nextKey = self.order[math.max(1, math.min(#self.order, self:IndexOf(self.active) + dir))]
		if nextKey and nextKey ~= self.active then
			UIStyle.Play("tab")
			onSwitch(nextKey)
		end
	end
	if tabs[1] then
		rail:SetActive(tabs[1].key)
	end
	return rail
end

-- External LargeSideTabButtonTemplate rail for Track B shells, expanding screen-clamp insets automatically.
---@param window table
---@param tabs { key: string, label: string, icon?: string, atlas?: string }[]
---@param onSwitch fun(key: string)
---@param opts? { tabWidth?: number, topOffset?: number }
---@return table rail
function UIStyle.CreateSideTabRail(window, tabs, onSwitch, opts)
	opts = opts or {}
	local tabWidth = opts.tabWidth or 56
	local rail = CreateFrame("Frame", nil, window)
	window.rail, rail.buttons, rail.order = rail, {}, {}
	rail:SetSize(tabWidth, math.max(1, #tabs * 52))
	rail:SetPoint("TOPLEFT", window, "TOPRIGHT", -2, opts.topOffset or -56)
	local prev
	for _, tab in ipairs(tabs) do
		local btn = CreateFrame("Frame", nil, rail, "LargeSideTabButtonTemplate")
		btn.Icon:SetSize(30, 30)
		btn:SetFillToInterior(true)
		if tab.atlas and btn.Icon.SetAtlas then
			btn.Icon:SetAtlas(tab.atlas)
		elseif tab.icon and btn.Icon.SetTexture then
			btn.Icon:SetTexture(tab.icon)
			btn.Icon:SetTexCoord(0.03125, 0.96875, 0.03125, 0.96875)
		end
		btn.tooltipText = tab.label
		btn:SetChecked(false)
		btn:SetCustomOnMouseUpHandler(function(_, mouseBtn, upInside)
			if mouseBtn == "LeftButton" and upInside and tab.key ~= rail.active then
				UIStyle.Play("tab")
				onSwitch(tab.key)
			end
		end)
		btn:SetPoint("TOPLEFT", prev or rail, prev and "BOTTOMLEFT" or "TOPLEFT", 0, prev and -2 or 0)
		rail[tab.key], rail.buttons[tab.key], rail.order[#rail.order + 1] = btn, btn, tab.key
		prev = btn
	end
	UIStyle.ClampSideTabs(window, tabWidth)
	function rail:SetActive(key)
		self.active = key
		for k, btn in pairs(self.buttons) do
			btn:SetChecked(k == key)
		end
	end
	function rail:IndexOf(key)
		for i, k in ipairs(self.order) do
			if k == key then
				return i
			end
		end
		return 1
	end
	function rail:Step(dir)
		local nextKey = self.order[math.max(1, math.min(#self.order, self:IndexOf(self.active) + dir))]
		if nextKey and nextKey ~= self.active then
			UIStyle.Play("tab")
			onSwitch(nextKey)
		end
	end
	if tabs[1] then
		rail:SetActive(tabs[1].key)
	end
	return rail
end

function UIStyle.ShowPage(pages, key)
	local to = pages[key]
	if to and pages.current ~= to then
		for k, page in pairs(pages) do
			if k ~= "current" and page ~= pages.current and page ~= to and type(page) == "table" and page.Hide then
				UIStyle.StopTween(page, "fade")
				page:Hide()
				page:SetAlpha(1)
			end
		end
		UIStyle.Crossfade(pages.current, to)
		pages.current = to
	end
end

-- Declared keyboard task (`UIStyle.keyboardTask`), auto-cleared in combat via PLAYER_REGEN_DISABLED.
UIStyle.keyboardTask, UIStyle.keyboardListeners = false, {}

local function announce(active)
	UIStyle.keyboardTask = active
	for _, listener in ipairs(UIStyle.keyboardListeners) do
		listener(active)
	end
end

local fields = setmetatable({}, { __mode = "k" })
local function blurFields()
	for field, combat in pairs(fields) do
		if not combat and field:HasFocus() then
			field:ClearFocus()
		end
	end
end

local combatWatch = CreateFrame("Frame")
combatWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
combatWatch:SetScript("OnEvent", blurFields)
if ns.on then
	ns.on("COMBAT_FREEZE", blurFields)
end

-- Free-text EditBox on native marble backing inside insets; `-- keyboard-task` at call sites.
---@param parent table
---@param width number
---@param opts? { placeholder?: string, maxBytes?: number, onChange?: fun(text: string), combat?: boolean, inset?: boolean, frame?: table }
---@return table editBox
function UIStyle.CreateTextField(parent, width, opts)
	opts = opts or {}
	local box = CreateFrame("EditBox", nil, parent) -- keyboard-task: the field itself
	box:SetSize(width, Size("target"))
	box:SetAutoFocus(false)
	box:SetFontObject(UIStyle.ROLES.body)
	if box.SetJustifyH then
		box:SetJustifyH("LEFT")
	end
	box:SetTextInsets(opts.inset and 0 or 10, opts.inset and 0 or 10, 0, 0)
	if opts.maxBytes then
		box:SetMaxBytes(opts.maxBytes)
	end
	fields[box] = opts.combat == true
	local D, a = UIStyle.DRAWN, opts.frame or box

	box.edge = back(a, "edge.tga", "edge", D.fieldEdge, 8, "BORDER", nil, a)
	box.hint = UIStyle.Text(box, "small", "dim")
	box.hint:SetPoint(opts.inset and "TOPLEFT" or "LEFT", opts.inset and 0 or 10, 0)
	UIStyle.Register(box, function(self)
		self:SetTextColor(Color("text"))
		self.hint:SetText(UIStyle.inputMode == "pad" and "Keyboard needed" or (opts.placeholder or ""))
		self.hint:SetShown(self:GetText() == "" and not self:HasFocus())
	end)
	box:SetScript("OnEditFocusGained", function(self)
		if not opts.combat and UIStyle.Locked() then
			self:ClearFocus()
			return
		end
		self.edge:SetMult(1 / D.fieldEdge)
		self.hint:Hide()
		self:EnableGamePadButton(true)
		announce(true)
	end)
	box:SetScript("OnEditFocusLost", function(self)
		self.edge:SetMult(1)
		UIStyle.Repaint1(self)
		self:EnableGamePadButton(false)
		announce(false)
	end)
	box:SetScript("OnTextChanged", function(self, user)
		UIStyle.Repaint1(self)
		if user and opts.onChange then
			opts.onChange(self:GetText())
		end
	end)
	box:SetScript("OnGamePadButtonDown", function(self, button)
		if button == "PAD2" then
			self:ClearFocus()
		end
	end)
	box:SetScript("OnEscapePressed", box.ClearFocus)
	box:SetScript("OnEnterPressed", box.ClearFocus)
	return box
end

-- Masked circular icon inside the native UI-HUD-Minimap-Frame-Cycle ring (fallback ring.tga).
---@param parent table
---@param spec? { texture: number|string, coords?: number[], disc?: number, ring?: number, accent?: number, tint?: string }
---@return table round
function UIStyle.RoundIcon(parent, spec)
	spec = spec or {}
	local disc, ringSize = spec.disc or 20, spec.ring or 28
	local accentSize, tint = spec.accent or ringSize, spec.tint or "accent"
	local round = {}
	local icon = parent:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(spec.texture)
	if spec.coords then
		icon:SetTexCoord(spec.coords[1], spec.coords[2], spec.coords[3], spec.coords[4])
	end
	icon:SetSize(disc, disc)
	icon:SetPoint("CENTER", parent, "CENTER", 0, 0)
	round.icon = icon
	local mask = parent.CreateMaskTexture and icon.AddMaskTexture and parent:CreateMaskTexture()
	if mask then
		mask:SetAllPoints(icon)
		local hasMask = _G.C_Texture
			and _G.C_Texture.GetAtlasInfo
			and _G.C_Texture.GetAtlasInfo("ui-hud-minimap-frame-generic-mask")
		if hasMask and mask.SetAtlas then
			mask:SetAtlas("ui-hud-minimap-frame-generic-mask")
		else
			mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		end
		icon:AddMaskTexture(mask)
		round.mask = mask
	end
	local ring, native = nil, false
	local hasRing = _G.C_Texture
		and _G.C_Texture.GetAtlasInfo
		and _G.C_Texture.GetAtlasInfo("UI-HUD-Minimap-Frame-Cycle")
	if hasRing and parent.CreateTexture then
		ring = UIStyle.NoSnap(parent:CreateTexture(nil, "OVERLAY", nil, 1))
		ring:SetAtlas("UI-HUD-Minimap-Frame-Cycle")
		ring:SetSize(ringSize, ringSize)
		ring:SetPoint("CENTER", parent, "CENTER", 0, 0)
		ring:SetVertexColor(1, 1, 1, 0.96)
		native = true
	else
		ring = UIStyle.Tex(parent, "ring.tga", "edge", 0.9, "OVERLAY", 1)
		ring:SetAllPoints(parent)
	end
	round.ring, round.nativeRing = ring, native
	local accent = UIStyle.Tex(parent, "ring.tga", tint, 0, "OVERLAY", 2)
	accent:SetSize(accentSize, accentSize)
	accent:SetPoint("CENTER", parent, "CENTER", 0, 0)
	round.accent = accent
	function round:SetHot(hot)
		local r, g, b = Color(tint)
		accent:SetVertexColor(r, g, b, hot * 0.85)
		accent.alpha = hot * 0.85
	end
	function round:SetDesaturated(flag)
		icon:SetDesaturated(flag)
		ring:SetDesaturated(flag)
	end
	-- snap-ok: state paint entry, repainted once per refresh
	function round:SetAlpha(alpha)
		icon:SetAlpha(alpha) -- snap-ok: state paint
		ring:SetAlpha(alpha) -- snap-ok: state paint
	end
	function round:ClearAllPoints()
		icon:ClearAllPoints()
		ring:ClearAllPoints()
		accent:ClearAllPoints()
	end
	function round:SetPoint(point, rel, relPoint, x, y)
		icon:SetPoint(point, rel, relPoint, x, y)
		ring:SetPoint(point, rel, relPoint, x, y)
		accent:SetPoint(point, rel, relPoint, x, y)
	end
	return round
end
