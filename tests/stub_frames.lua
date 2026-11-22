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

local M = {}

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
	return #tostring(self.text or "") * (self.glyphWidth or 6)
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

function M.Click(self, ...)
	if self.enabled ~= false and self.scripts.OnClick then
		self.scripts.OnClick(self, ...)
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
	self.allPoints = other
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

function M.GetValue(self)
	return self.barValue or 0
end
function M.GetParent(self)
	return self.parent
end
function M.SetSize(self, width, height)
	self.width, self.height = width, height
end
function M.GetWidth(self)
	return self.width or 0
end
function M.GetHeight(self)
	return self.height or 0
end
function M.SetPoint(self, ...)
	self.points[#self.points + 1] = { ... }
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
	return self.scale or 1
end
function M.GetEffectiveScale(self)
	local parentScale = (self.parent and self.parent.GetEffectiveScale and self.parent:GetEffectiveScale()) or 1
	return parentScale * (self.scale or 1)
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
	SetValue = "barValue",
	SetWidth = "width",
	SetWordWrap = "wordWrap",
	SetHeight = "height",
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
	local frame = setmetatable({ scripts = {}, events = {}, points = {}, text = "" }, { __index = frameMethods })
	for name, method in pairs(M) do
		frame[name] = method
	end
	frame.CreateTexture = newFrame
	frame.CreateMaskTexture = newFrame
	frame.CreateAnimationGroup = newFrame
	frame.CreateAnimation = newFrame
	frame.CreateFontString = newFrame
	return frame
end

return newFrame
