-- stub_frames.lua -- the recording widget double behind tests/stub.lua. Split from stub.lua so
-- both stay inside the cohesive size ceiling. Objects carry only the methods their kind has on
-- the client (see the per-kind sets at the bottom): a FontString or Texture has no SetScript,
-- EnableMouse or child-creation methods, so calling one raises the client's own
-- "attempt to call method 'X' (a nil value)" instead of being silently absorbed. There is no
-- permissive __index fallback; unknown keys read nil, as fields do on the client, so duck-typed
-- fields (`control.Step`, `window.title`) stay absent until the addon sets them.

local function noop() end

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

-- Kind-faithful method sets, grounded in wow-api/widgets.lua (Forever) and the raw WidgetAPI
-- hierarchy: FontString: Region+FontInstance, Texture/MaskTexture/Line: TextureBase: Region,
-- Animation/AnimationGroup: Object+ScriptObject (raw WidgetAPI; generated widgets.lua drops
-- the ScriptObject inheritance there), Frame: ScriptRegion. Region kinds share the anchor, size
-- and visibility surface with frames (Blizzard source anchors and shows FontStrings and
-- Textures) but carry NO script, mouse, event or child-creation methods. Frame kinds keep the
-- full ScriptRegion surface (the stub does not split Button/EditBox/Slider subtypes).
local function pick(source, names)
	local set = {}
	for _, name in ipairs(names) do
		set[name] = source[name]
	end
	return set
end

local function merge(...)
	local set = {}
	for i = 1, select("#", ...) do
		for name, method in pairs(select(i, ...)) do
			set[name] = method
		end
	end
	return set
end

local function recorder(field)
	return function(self, value)
		self[field] = value
	end
end

local function recordSet(fields)
	local set = {}
	for method, field in pairs(fields) do
		set[method] = recorder(field)
	end
	return set
end

local function noopSet(names)
	local set = {}
	for _, name in ipairs(names) do
		set[name] = noop
	end
	return set
end

local objectSurface = {
	GetName = function(self)
		return self.name
	end,
	GetObjectType = function(self)
		return self.kind
	end,
}

local regionSurface = merge(
	pick(M, {
		"IsObjectType",
		"SetParent",
		"GetParent",
		"IsVisible",
		"SetShown",
		"Show",
		"Hide",
		"IsShown",
		"SetAllPoints",
		"SetSize",
		"SetWidth",
		"SetHeight",
		"GetSize",
		"GetWidth",
		"GetHeight",
		"GetLeft",
		"GetRight",
		"GetBottom",
		"GetTop",
		"GetCenter",
		"SetPoint",
		"ClearAllPoints",
		"GetPoint",
		"GetNumPoints",
		"GetScale",
		"GetEffectiveScale",
		"GetAlpha",
		"SetAlpha",
		"SetScale",
		"SetVertexColor",
	}),
	objectSurface,
	{
		GetVertexColor = function(self)
			return self.vr, self.vg, self.vb, self.va
		end,
		SetDrawLayer = function(self, layer, sublevel)
			self.drawLayer, self.drawSubLevel = layer, sublevel
		end,
		GetDrawLayer = function(self)
			return self.drawLayer or "BACKGROUND", self.drawSubLevel or 0
		end,
		SetRotation = recorder("rotation"),
		GetRotation = function(self)
			return self.rotation or 0
		end,
		SetAlphaGradient = function(self, ...)
			self.alphaGradient = { ... }
		end,
		ClearAlphaGradient = function(self)
			self.alphaGradient = nil
		end,
		HasAlphaGradient = function(self)
			return self.alphaGradient ~= nil
		end,
	}
)

local fontStringSurface = merge(
	regionSurface,
	pick(M, {
		"SetText",
		"GetText",
		"GetStringWidth",
		"GetUnboundedStringWidth",
		"SetTextScale",
		"GetTextScale",
		"GetStringHeight",
		"GetNumLines",
		"SetFont",
		"SetFontObject",
		"SetTextColor",
		"SetWordWrap",
		"SetJustifyV",
	}),
	recordSet({
		SetJustifyH = "justifyH",
		SetMaxLines = "maxLines",
		SetSpacing = "textSpacing",
		SetShadowColor = "shadowColor",
		SetShadowOffset = "shadowOffset",
		SetTextHeight = "textHeight",
		SetFontHeight = "fontHeight",
	}),
	{
		GetFont = function(self)
			return self.font
		end,
		GetFontObject = function(self)
			return self.font
		end,
		GetTextColor = function(self)
			if self.colour then
				return unpack(self.colour)
			end
		end,
		GetJustifyH = function(self)
			return self.justifyH
		end,
		GetMaxLines = function(self)
			return self.maxLines or 0
		end,
		GetSpacing = function(self)
			return self.textSpacing or 0
		end,
		SetFormattedText = function(self, formatText, ...)
			if type(formatText) == "string" then
				if select("#", ...) > 0 then
					M.SetText(self, formatText:format(...))
				else
					M.SetText(self, formatText)
				end
			end
		end,
		ClearText = function(self)
			M.SetText(self, "")
		end,
		GetFontHeight = function(self)
			return 14 * (self.textScale or 1)
		end,
		GetLineHeight = function(self)
			return 14 * (self.textScale or 1)
		end,
	}
)

local textureBaseSurface = merge(
	pick(M, {
		"SetTexCoord",
		"SetDesaturated",
		"GetBlendMode",
		"SetTexture",
		"SetAtlas",
		"SetBlendMode",
		"SetSnapToPixelGrid",
		"SetTexelSnappingBias",
	}),
	recordSet({
		SetHorizTile = "horizTile",
		SetVertTile = "vertTile",
		SetTextureSliceMode = "sliceMode",
		SetDesaturation = "desaturation",
		SetMask = "maskPath",
	}),
	{
		GetTexture = function(self)
			return self.texture
		end,
		GetAtlas = function(self)
			return self.atlas
		end,
		GetHorizTile = function(self)
			return self.horizTile == true
		end,
		GetVertTile = function(self)
			return self.vertTile == true
		end,
		GetTexelSnappingBias = function(self)
			return self.bias or 0
		end,
		IsDesaturated = function(self)
			return self.desaturated == true
		end,
		GetDesaturation = function(self)
			return self.desaturation or 0
		end,
		SetColorTexture = function(self, r, g, b, a)
			self.colorTexture = { r, g, b, a }
		end,
		SetGradient = function(self, ...)
			self.gradient = { ... }
		end,
		SetTextureSliceMargins = function(self, left, right, top, bottom)
			self.sliceMargins = { left, right, top, bottom }
		end,
		GetTexCoord = function(self)
			if self.texCoords then
				return unpack(self.texCoords)
			end
		end,
	}
)

local textureSurface = merge(regionSurface, textureBaseSurface, pick(M, { "AddMaskTexture" }), {
	GetNumMaskTextures = function(self)
		return #(self.masks or {})
	end,
	GetMaskTexture = function(self, index)
		return self.masks and self.masks[index]
	end,
	RemoveMaskTexture = function(self, mask)
		if self.masks then
			for i, held in ipairs(self.masks) do
				if held == mask then
					table.remove(self.masks, i)
					break
				end
			end
		end
	end,
})

local lineSurface = merge(regionSurface, textureBaseSurface, {
	SetStartPoint = function(self, ...)
		self.startPoint = { ... }
	end,
	GetStartPoint = function(self)
		if self.startPoint then
			return unpack(self.startPoint)
		end
	end,
	SetEndPoint = function(self, ...)
		self.endPoint = { ... }
	end,
	GetEndPoint = function(self)
		if self.endPoint then
			return unpack(self.endPoint)
		end
	end,
	SetThickness = recorder("thickness"),
	GetThickness = function(self)
		return self.thickness or 0
	end,
	SetHitRectThickness = recorder("hitRectThickness"),
	GetHitRectThickness = function(self)
		return self.hitRectThickness or 0
	end,
})

local newObject

local animTransport = {
	Play = function(self)
		self.playing, self.paused = true, false
	end,
	Stop = function(self)
		self.playing = false
	end,
	Pause = function(self)
		self.paused = true
	end,
	Restart = function(self)
		self.playing, self.paused = true, false
	end,
	IsPlaying = function(self)
		return self.playing == true
	end,
	IsPaused = function(self)
		return self.paused == true
	end,
	IsDone = function(self)
		return self.playing ~= true
	end,
	SetPlaying = function(self, value)
		self.playing = value == true
	end,
	SetDuration = recorder("duration"),
	GetDuration = function(self)
		return self.duration
	end,
}

local animationSurface = merge(
	pick(M, { "IsObjectType", "GetParent", "SetScript", "GetScript", "HookScript" }),
	objectSurface,
	animTransport,
	{
		HasScript = function(self, script)
			return self.scripts[script] ~= nil
		end,
		SetFromAlpha = recorder("fromAlpha"),
		GetFromAlpha = function(self)
			return self.fromAlpha or 1
		end,
		SetToAlpha = recorder("toAlpha"),
		GetToAlpha = function(self)
			return self.toAlpha or 1
		end,
		SetOffset = function(self, x, y)
			self.offsetX, self.offsetY = x, y
		end,
		GetOffset = function(self)
			return self.offsetX or 0, self.offsetY or 0
		end,
		SetTarget = recorder("animTarget"),
		GetTarget = function(self)
			return self.animTarget
		end,
		SetOrder = recorder("animOrder"),
		GetOrder = function(self)
			return self.animOrder or 0
		end,
		SetParent = function(self, parent)
			self.animParent = parent
		end,
	}
)

local animationGroupSurface = merge(
	pick(M, { "IsObjectType", "GetParent", "SetScript", "GetScript", "HookScript" }),
	objectSurface,
	animTransport,
	{
		HasScript = function(self, script)
			return self.scripts[script] ~= nil
		end,
		CreateAnimation = function(self)
			local anim = newObject("Animation")
			anim.parent = self
			return anim
		end,
		Finish = function(self)
			self.playing = false
		end,
		SetLooping = recorder("looping"),
		GetLooping = function(self)
			return self.looping
		end,
	}
)

local childFactories = {
	CreateTexture = function(self)
		local tex = newObject("Texture")
		tex.parent = self
		return tex
	end,
	CreateMaskTexture = function(self)
		local mask = newObject("MaskTexture")
		mask.parent = self
		return mask
	end,
	CreateFontString = function(self)
		local fs = newObject("FontString")
		fs.parent = self
		return fs
	end,
	CreateLine = function(self)
		local line = newObject("Line")
		line.parent = self
		return line
	end,
	CreateAnimationGroup = function(self)
		local group = newObject("AnimationGroup")
		group.parent = self
		return group
	end,
}

local frameSurface = merge(
	M,
	regionSurface,
	childFactories,
	recordSet({
		SetBackdropColor = "backdropColor",
		SetBackdropBorderColor = "backdropBorderColor",
		SetClampedToScreen = "clampedToScreen",
		SetMovable = "movable",
		SetToplevel = "toplevel",
		SetResizable = "resizable",
		SetClipsChildren = "clipsChildren",
		EnableMouseWheel = "mouseWheelEnabled",
		EnableMouseMotion = "mouseMotionEnabled",
		SetAutoFocus = "autoFocus",
		SetMaxLetters = "maxLetters",
		SetMaxBytes = "maxBytes",
		SetMultiLine = "multiLine",
		SetEditable = "editable",
		SetOrientation = "orientation",
		SetStatusBarColor = "statusBarColor",
		SetBarColor = "barColor",
		SetStatusBarTexture = "statusBarTexture",
		SetVerticalScroll = "scrollY",
		SetHorizontalScroll = "scrollX",
		SetScrollChild = "scrollChild",
		SetID = "widgetID",
		SetParentKey = "parentKey",
		SetNormalTexture = "normalTexture",
		SetPushedTexture = "pushedTexture",
		SetDisabledTexture = "disabledTexture",
		SetNormalAtlas = "normalAtlas",
		SetPushedAtlas = "pushedAtlas",
		SetHighlightAtlas = "highlightAtlas",
		SetDisabledCheckedTexture = "disabledCheckedTexture",
		SetCheckedTexture = "checkedTexture",
		SetHighlightTexture = "highlightTexture",
	}),
	noopSet({
		"StartMoving",
		"StopMovingOrSizing",
		"Raise",
		"Lower",
		"LockHighlight",
		"UnlockHighlight",
		"RegisterForDrag",
		"DesaturateHierarchy",
		"UpdateScrollChildRect",
		"SelectAll",
		"SetCursorPosition",
		"AddHistoryLine",
		"SetCooldownFromDurationObject",
		"SetSwipeTexture",
		"SetBlingTexture",
		"SetEdgeTexture",
		"RegisterAllEvents",
	}),
	{
		UnregisterEvent = function(self, event)
			self.events[event] = nil
		end,
		IsEventRegistered = function(self, event)
			return self.events[event] == true
		end,
		GetNumChildren = function(self)
			return #self._children
		end,
		GetNumRegions = function(self)
			return #self._regions
		end,
		GetID = function(self)
			return self.widgetID or 0
		end,
		GetParentKey = function(self)
			return self.parentKey
		end,
		ClearParentKey = function(self)
			self.parentKey = nil
		end,
		HasScript = function(self, script)
			return self.scripts[script] ~= nil
		end,
		ClearScripts = function(self)
			for key in pairs(self.scripts) do
				self.scripts[key] = nil
			end
		end,
		GetBackdrop = function(self)
			return self.backdrop
		end,
		IsMovable = function(self)
			return self.movable == true
		end,
		IsResizable = function(self)
			return self.resizable == true
		end,
		IsClampedToScreen = function(self)
			return self.clampedToScreen == true
		end,
		IsMouseWheelEnabled = function(self)
			return self.mouseWheelEnabled == true
		end,
		IsMouseOver = function()
			return false
		end,
		SetTextInsets = function(self, left, right, top, bottom)
			self.textInsets = { left, right, top, bottom }
		end,
		GetTextInsets = function(self)
			if self.textInsets then
				return unpack(self.textInsets)
			end
		end,
		GetFontString = function(self)
			local text = rawget(self, "Text")
			if type(text) == "table" then
				return text
			end
		end,
		SetFontString = function(self, fontString)
			self.Text = fontString
		end,
		GetHighlightTexture = function(self)
			return self.highlightTexture
		end,
		GetNormalTexture = function(self)
			return self.normalTexture
		end,
		GetOrientation = function(self)
			return self.orientation
		end,
		GetVerticalScroll = function(self)
			return self.scrollY or 0
		end,
		GetHorizontalScroll = function(self)
			return self.scrollX or 0
		end,
		GetVerticalScrollRange = function(self)
			return self._vRange or 0
		end,
		GetScrollChild = function(self)
			return self.scrollChild
		end,
	}
)

local SETS = {
	Frame = frameSurface,
	FontString = fontStringSurface,
	Texture = textureSurface,
	MaskTexture = merge(regionSurface, textureBaseSurface),
	Line = lineSurface,
	Animation = animationSurface,
	AnimationGroup = animationGroupSurface,
}

function newObject(kind)
	local object =
		{ scripts = {}, events = {}, points = {}, _children = {}, _regions = {}, text = "", kind = kind or "Frame" }
	local set = SETS[object.kind] or SETS.Frame
	for name, method in pairs(set) do
		object[name] = method
	end
	return object
end

return newObject
