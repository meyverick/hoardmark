-- stub_frames.lua -- the recording frame double behind tests/stub.lua: scripts, events, text, size,
-- anchors, visibility and controller ownership, with every other widget method a no-op. Split from
-- stub.lua so both stay inside the cohesive size ceiling.

local function noop() end

-- Any widget method the double does not record is a no-op, recognised by the verb the widget API
-- starts its method names with. Every other unknown key reads nil, as a field does on the client, so
-- duck-typed fields (`control.Step`, `window.title`) are absent until the addon sets them.
local VERBS = { "Set", "Get", "Is", "Has", "Enable", "Disable", "Register", "Unregister", "Create", "Clear" }
for _, verb in ipairs({ "Hook", "Start", "Stop", "Show", "Hide", "Raise", "Lower", "Add", "Remove", "Play" }) do
	VERBS[#VERBS + 1] = verb
end
local frameMethods = setmetatable({}, {
	__index = function(_, key)
		for _, verb in ipairs(VERBS) do
			if type(key) == "string" and key:sub(1, #verb) == verb then
				return noop
			end
		end
		return nil
	end,
})

local FACTORS = {
	TOPLEFT = { 0, 1 },
	TOP = { 0.5, 1 },
	TOPRIGHT = { 1, 1 },
	LEFT = { 0, 0.5 },
	CENTER = { 0.5, 0.5 },
	RIGHT = { 1, 0.5 },
	BOTTOMLEFT = { 0, 0 },
	BOTTOM = { 0.5, 0 },
	BOTTOMRIGHT = { 1, 0 },
}

local function normalizePoint(self, point, a, b, c, d)
	local rel = self.parent or _G.UIParent
	local relPoint, ox, oy = point, 0, 0
	if type(a) == "number" then
		ox, oy = a, b or 0
	elseif type(a) == "table" then
		rel = a
		if type(b) == "number" then
			ox, oy = b, c or 0
		elseif type(b) == "string" then
			relPoint = b
			ox, oy = c or 0, d or 0
		end
	elseif type(a) == "string" then
		rel = _G[a] or rel
		if type(b) == "string" then
			relPoint = b
			ox, oy = c or 0, d or 0
		elseif type(b) == "number" then
			ox, oy = b, c or 0
		end
	end
	return { point, rel, relPoint, ox, oy }
end

local function frameRect(self, seen)
	if self == _G.UIParent then
		return 0, 0, self.width or 1920, self.height or 1080
	end
	seen = seen or {}
	if seen[self] or not self.points or #self.points == 0 then
		return nil
	end
	seen[self] = true
	local xs, ys = {}, {}
	for _, p in ipairs(self.points) do
		local pf = FACTORS[p[1]]
		local rel = type(p[2]) == "table" and p[2]
			or (type(p[2]) == "string" and _G[p[2]])
			or self.parent
			or _G.UIParent
		local relPoint = type(p[3]) == "string" and p[3] or p[1]
		local ox = type(p[2]) == "number" and p[2] or (type(p[3]) == "number" and p[3] or p[4] or 0)
		local oy = type(p[2]) == "number" and (p[3] or 0) or (type(p[3]) == "number" and (p[4] or 0) or p[5] or 0)
		local rf = FACTORS[relPoint]
		if pf and rf and rel then
			local rl, rb, rw, rh = frameRect(rel, seen)
			if rl then
				xs[#xs + 1] = { pf[1], rl + rf[1] * rw + ox }
				ys[#ys + 1] = { pf[2], rb + rf[2] * rh + oy }
			end
		end
	end
	seen[self] = nil
	if #xs == 0 or #ys == 0 then
		return nil
	end
	local function solveAxis(constraints, fallbackLen)
		local lo, hi = constraints[1], constraints[1]
		for i = 2, #constraints do
			if constraints[i][1] < lo[1] then
				lo = constraints[i]
			end
			if constraints[i][1] > hi[1] then
				hi = constraints[i]
			end
		end
		if hi[1] - lo[1] > 1e-6 then
			local len = math.max(0, (hi[2] - lo[2]) / (hi[1] - lo[1]))
			return lo[2] - lo[1] * len, len
		end
		local len = math.max(0, fallbackLen or 0)
		return lo[2] - lo[1] * len, len
	end
	local left, width = solveAxis(xs, self.width or 100)
	local bottom, height = solveAxis(ys, self.height or 22)
	return left, bottom, width, height
end

local M = {}

function M.IsObjectType(self, t)
	if self.kind == t then
		return true
	end
	if t == "Button" and (self.kind == "CheckButton" or self.kind == "DropdownButton") then
		return true
	end
	return false
end

function M.SetParent(self, p)
	self.parent = p
	if p and p._children then
		p._children[#p._children + 1] = self
	end
end

function M.GetChildren(self)
	return unpack(self._children or {})
end

function M.GetRegions(self)
	return unpack(self._regions or {})
end

function M.IsVisible(self)
	local cur = self
	while cur do
		if cur.shown == false then
			return false
		end
		cur = cur.parent
	end
	return true
end

function M.SetScript(self, script, handler)
	-- The client rejects script types the widget does not support: the outer
	-- ScrollingEditBoxTemplate frame is not an EditBox, so OnTextChanged throws there
	-- while the inner edit box accepts it.
	if script == "OnTextChanged" and self.template == "ScrollingEditBoxTemplate" then
		error("Frame:SetScript(): Cannot assign script handler for 'ontextchanged'", 2)
	end
	self.scripts[script] = handler
end

-- CallbackRegistryMixin surface the outer scrolling box carries on the client. Records so
-- a regression case can assert which vehicle a wiring took.
function M.RegisterCallback(self, event, handler)
	self.registered = self.registered or {}
	self.registered[event] = handler
end

-- The outer scrolling box delegates text and focus to its inner edit box, as
-- ScrollingEditBoxMixin does on the client.
function M.GetEditBox(self)
	return rawget(self, "innerBox")
end

function M.HighlightText(self)
	self.highlighted = true
end

-- Hooks run after the script they wrap, as on the client.
function M.HookScript(self, script, handler)
	local previous = self.scripts[script]
	self.scripts[script] = previous and function(...)
		previous(...)
		handler(...)
	end or handler
end

function M.GetScript(self, script)
	return self.scripts[script]
end

function M.RegisterEvent(self, event)
	self.events[event] = true
end

function M.SetText(self, text)
	-- A bare EditBox renders nothing readable: the addon builds every input with
	-- ui.input (InputBoxTemplate), so a template-less, font-less box is a bug.
	if self.kind == "EditBox" and self.template == nil and self.font == nil then
		error("EditBox:SetText with no template or font: construct it with ui.input", 2)
	end
	local inner = rawget(self, "innerBox")
	if inner then
		inner.text = text
		if inner.scripts.OnTextChanged then
			inner.scripts.OnTextChanged(inner, false)
		end
		return
	end
	self.text = text
	if (self.kind == "Button" or self.kind == "CheckButton") and type(self.Text) == "table" and self.Text.SetText then
		self.Text:SetText(text)
	end
	-- The client fires OnTextChanged for programmatic SetText on an edit box too.
	if self.kind == "EditBox" and self.scripts.OnTextChanged then
		self.scripts.OnTextChanged(self, false)
	end
end

function M.GetText(self)
	local inner = rawget(self, "innerBox")
	if inner then
		return inner.text
	end
	return self.text
end

function M.GetStringWidth(self)
	return #tostring(self.text or "") * (self.glyphWidth or 6) * (self.textScale or 1)
end

function M.GetUnboundedStringWidth(self)
	return #tostring(self.text or "") * (self.glyphWidth or 6)
end

function M.SetTextScale(self, s)
	self.textScale = s
end

function M.GetTextScale(self)
	return self.textScale or 1
end

function M.GetStringHeight(self)
	return 14 * (self.textScale or 1)
end

function M.GetNumLines(self)
	local w = self.width or 200
	if w <= 0 then
		return 1
	end
	return math.max(1, math.ceil((#tostring(self.text or "") * (self.glyphWidth or 6) * (self.textScale or 1)) / w))
end

function M.SetEnabled(self, value)
	local was = self.enabled ~= false
	self.enabled = value
	local now = self.enabled ~= false
	if was ~= now then
		local script = self.scripts[now and "OnEnable" or "OnDisable"]
		if script then
			script(self)
		end
	end
end

function M.IsEnabled(self)
	return self.enabled ~= false
end

function M.SetFocus(self)
	local inner = rawget(self, "innerBox")
	if inner then
		inner:SetFocus()
		return
	end
	if not self.focused then
		self.focused = true
		if self.scripts.OnEditFocusGained then
			self.scripts.OnEditFocusGained(self)
		end
	end
end

function M.ClearFocus(self)
	local inner = rawget(self, "innerBox")
	if inner then
		inner:ClearFocus()
		return
	end
	if self.focused then
		self.focused = false
		if self.scripts.OnEditFocusLost then
			self.scripts.OnEditFocusLost(self)
		end
	end
end

function M.HasFocus(self)
	local inner = rawget(self, "innerBox")
	if inner then
		return inner.focused == true
	end
	return self.focused == true
end

function M.SetChecked(self, v)
	self._checked = v and true or false
end

function M.GetChecked(self)
	return self._checked == true
end

function M.Click(self, ...)
	if self.enabled ~= false then
		if self.kind == "CheckButton" then
			self._checked = not (self._checked == true)
		end
		if self.scripts.OnClick then
			self.scripts.OnClick(self, ...)
		end
	end
end

function M.SetFont(self, font)
	self.font = font
end

function M.SetFontObject(self, font)
	self.font = font
	self.colour = nil -- the client resets the text colour to the font's own
end

function M.SetTextColor(self, r, g, b, a)
	self.colour = { r, g, b, a }
end

-- Texture crops and full-frame anchors record their arguments so widget code can adjust
-- native chrome like the client art: SetTexCoord keeps the crop tuple, SetAllPoints the anchor.
function M.SetTexCoord(self, left, right, top, bottom)
	self.texCoords = { left, right, top, bottom }
end

function M.SetAllPoints(self, other)
	local rel = other or self.parent or _G.UIParent
	self.allPoints = other
	self.points = {
		{ "TOPLEFT", rel, "TOPLEFT", 0, 0 },
		{ "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0 },
	}
end

-- Mask attachment and desaturation record their state so round-icon and dimming code
-- can be asserted headless: AddMaskTexture keeps the masks, SetDesaturated the flag.
function M.AddMaskTexture(self, mask)
	self.masks = self.masks or {}
	self.masks[#self.masks + 1] = mask
end

function M.SetDesaturated(self, value)
	self.desaturated = value
end

-- Mouse capture records its state so hit-testing regressions are assertable headless:
-- EnableMouse(false) sticks, and IsMouseEnabled defaults to enabled like client buttons.
function M.EnableMouse(self, enabled)
	self.mouseEnabled = enabled ~= false
end

function M.IsMouseEnabled(self)
	return self.mouseEnabled ~= false
end

-- Showing and hiding run OnShow and OnHide on a real change only, as on the client.
function M.SetShown(self, value)
	local was = self.shown ~= false
	self.shown = value and true or false
	local script = self.scripts[self.shown and "OnShow" or "OnHide"]
	if was ~= self.shown and script then
		script(self)
	end
end

function M.Show(self)
	self:SetShown(true)
end

function M.Hide(self)
	self:SetShown(false)
end

function M.IsShown(self)
	return self.shown ~= false
end

function M.SetValueStep(self, step)
	self.valueStep = step
end
function M.GetValueStep(self)
	return self.valueStep or 1
end
function M.GetValue(self)
	return self.barValue or 0
end
function M.SetValue(self, value)
	self.barValue = value
	if self.kind == "Slider" and self.scripts.OnValueChanged then
		self.scripts.OnValueChanged(self, value)
	end
end
function M.SetMinMaxValues(self, lo, hi)
	self.minV, self.maxV = lo, hi
end
function M.GetMinMaxValues(self)
	return self.minV or 0, self.maxV or 100
end
function M.GetParent(self)
	return self.parent
end
function M.SetSize(self, width, height)
	local pw, ph = self.width, self.height
	self.width, self.height = width, height
	if (pw ~= width or ph ~= height) and self.scripts.OnSizeChanged then
		self.scripts.OnSizeChanged(self, width, height)
	end
end
function M.SetWidth(self, width)
	local pw = self.width
	self.width = width
	if pw ~= width and self.scripts.OnSizeChanged then
		self.scripts.OnSizeChanged(self, width, self.height or 22)
	end
end
function M.SetHeight(self, height)
	local ph = self.height
	self.height = height
	if ph ~= height and self.scripts.OnSizeChanged then
		self.scripts.OnSizeChanged(self, self.width or 100, height)
	end
end
function M.GetSize(self)
	return self.width or 100, self.height or 22
end
function M.GetWidth(self)
	local _, _, w = frameRect(self)
	return w or self.width or 0
end
function M.GetHeight(self)
	local _, _, _, h = frameRect(self)
	return h or self.height or 0
end
function M.GetLeft(self)
	local l = frameRect(self)
	return l
end
function M.GetRight(self)
	local l, _, w = frameRect(self)
	return l and (l + w) or nil
end
function M.GetBottom(self)
	local _, b = frameRect(self)
	return b
end
function M.GetTop(self)
	local _, b, _, h = frameRect(self)
	return b and (b + h) or nil
end
function M.GetCenter(self)
	local l, b, w, h = frameRect(self)
	if l then
		return l + w / 2, b + h / 2
	end
	return 0, 0
end
function M.SetPoint(self, point, ...)
	local parsed = normalizePoint(self, point, ...)
	for i = #self.points, 1, -1 do
		if self.points[i][1] == point then
			table.remove(self.points, i)
		end
	end
	self.points[#self.points + 1] = parsed
end
function M.ClearAllPoints(self)
	self.points = {}
end
function M.GetPoint(self, index)
	local point = self.points[index or 1]
	if point then
		return unpack(point)
	end
end
function M.GetNumPoints(self)
	return #self.points
end
function M.GetFrameLevel(self)
	return self.frameLevel or 1
end
function M.GetFrameStrata(self)
	return self.frameStrata or "MEDIUM"
end
function M.GetScale(self)
	return type(self.scale) == "number" and self.scale or 1
end
function M.GetEffectiveScale(self)
	local parentScale = (self.parent and self.parent.GetEffectiveScale and self.parent:GetEffectiveScale()) or 1
	local s = type(self.scale) == "number" and self.scale or 1
	return parentScale * s
end
function M.GetAlpha(self)
	return self.alpha == nil and 1 or self.alpha
end
function M.SetBackdrop(self, backdrop)
	if not self.template or not self.template:find("BackdropTemplate", 1, true) then
		error("SetBackdrop on a frame that does not inherit BackdropTemplate", 2)
	end
	self.backdrop = backdrop
end
function M.GetBlendMode(self)
	return self.blend
end
function M.SetVertexColor(self, r, g, b, a)
	self.vr, self.vg, self.vb, self.va = r, g, b, a
end

-- Plain setters record their one argument on the named field.
local RECORD = {
	SetWordWrap = "wordWrap",
	SetFrameLevel = "frameLevel",
	SetFrameStrata = "frameStrata",
	SetScale = "scale",
	SetAlpha = "alpha",
	SetDefaultText = "defaultText",
	SetTexture = "texture",
	SetAtlas = "atlas",
	SetBlendMode = "blend",
	SetJustifyV = "justifyV",
	SetSnapToPixelGrid = "snap",
	SetTexelSnappingBias = "bias",
	EnableGamePadButton = "padEnabled",
	EnableKeyboard = "keyboardEnabled",
	SetPropagateKeyboardInput = "propagate",
}
for method, field in pairs(RECORD) do
	M[method] = function(self, value)
		self[field] = value
	end
end

local function newFrame()
	local frame = setmetatable(
		{ scripts = {}, events = {}, points = {}, _children = {}, text = "" },
		{ __index = frameMethods }
	)
	for name, method in pairs(M) do
		frame[name] = method
	end
	frame.CreateTexture = function(parent)
		local tex = newFrame()
		tex.parent, tex.kind = parent, "Texture"
		return tex
	end
	frame.CreateMaskTexture = function(parent)
		local mask = newFrame()
		mask.parent, mask.kind = parent, "MaskTexture"
		return mask
	end
	frame.CreateAnimationGroup = newFrame
	frame.CreateAnimation = newFrame
	frame.CreateFontString = function(parent)
		local fs = newFrame()
		fs.parent, fs.kind = parent, "FontString"
		return fs
	end
	return frame
end

return newFrame
