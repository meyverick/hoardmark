-- ui-style-template.lua -- engine part 1 of 11: style.lua, copy as style.lua after core.lua
local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}

---@class UIStyle
---@field inputMode "mouse"|"pad"
---@field reduceMotion boolean
---@field MEDIA string
---@field FLAT string
---@field T table<string, number[]>
---@field SIZE { rhythm: number, target: number, gap: number }
---@field ROLES table<string, string>
---@field SOUNDS table<string, string>
local UIStyle = { inputMode = "mouse", reduceMotion = false }
ns.UIStyle = UIStyle
UIStyle.MEDIA = "Interface\\AddOns\\" .. (ADDON or ns.ADDON or "Hoardmark") .. "\\media\\"
UIStyle.FLAT = UIStyle.MEDIA .. "flat.tga"

local function shipped(name, r, g, b)
	local color = _G[name]
	return color and { color:GetRGB() } or { r, g, b }
end

local T = {
	voice = shipped("NORMAL_FONT_COLOR", 1, 0.82, 0),
	good = shipped("GREEN_FONT_COLOR", 0.1, 1, 0.1),
	bad = shipped("RED_FONT_COLOR", 1, 0.1, 0.1),
	text = { 0.95, 0.97, 0.98 },
	dim = { 0.65, 0.73, 0.78 },
	accent = { 0.55, 0.78, 0.91 },
	edge = { 0.55, 0.78, 0.91 },
	select = { 0.55, 0.78, 0.91, 0.18 },
	veil = { 0.06, 0.09, 0.13, 0.86 },
	veilRead = { 0.06, 0.09, 0.13, 0.95 },
}
UIStyle.T = T

---@param key string
---@return number, number, number, number
function UIStyle.Color(key)
	local c = T[key] or T.text
	return c[1], c[2], c[3], c[4] or 1
end

---@param quality number
---@return number, number, number, number
function UIStyle.Quality(quality)
	local r, g, b = C_Item.GetItemQualityColor(quality)
	return r, g, b, 1
end

---@param token string
---@return number, number, number, number
function UIStyle.Class(token)
	local color = _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[token]
	return color and color.r or T.text[1], color and color.g or T.text[2], color and color.b or T.text[3], 1
end

UIStyle.SIZE = { rhythm = 8, target = 28, gap = 6 }
UIStyle.ROLES = {
	small = "GameFontNormalSmall",
	body = "GameFontNormal",
	title = "GameFontNormalLarge",
	display = "GameFontNormalHuge",
	number = "NumberFontNormal",
}

---@param key "rhythm"|"target"|"gap"
---@return number
function UIStyle.Size(key)
	return UIStyle.SIZE[key]
end

local S = {
	windowOpen = "IG_CHARACTER_INFO_OPEN",
	windowClose = "IG_CHARACTER_INFO_CLOSE",
	hudOpen = "IG_MAINMENU_OPEN",
	hudClose = "IG_MAINMENU_CLOSE",
	tab = "IG_CHARACTER_INFO_TAB",
	click = "IG_MAINMENU_OPTION_CHECKBOX_ON",
	option = "IG_MAINMENU_OPTION",
	checkOn = "IG_MAINMENU_OPTION_CHECKBOX_ON",
	checkOff = "IG_MAINMENU_OPTION_CHECKBOX_OFF",
	select = "IG_QUEST_LIST_SELECT",
	complete = "IG_QUEST_LIST_COMPLETE",
	step = "U_CHAT_SCROLL_BUTTON",
}
UIStyle.SOUNDS = S

local lastPlayed, SOUND_COOLDOWN = {}, 0.04
-- Debounced, headless-safe cue player keyed by UIStyle.SOUNDS or raw _G.SOUNDKIT name.
---@param key string
function UIStyle.Play(key)
	if ns.sound and ns.sound.muted then
		return
	end
	local kit, name = _G.SOUNDKIT, S[key] or key
	local id = kit and kit[name]
	if not id or not (_G.C_Sound and _G.C_Sound.PlaySound) then
		return
	end
	local now = _G.GetTime and GetTime() or 0
	if now > 0 and lastPlayed[name] and (now - lastPlayed[name]) < SOUND_COOLDOWN then
		return
	end
	lastPlayed[name] = now
	C_Sound.PlaySound(id)
end

local painters = setmetatable({}, { __mode = "k" })
---@generic T : table
---@param obj T
---@param paint fun(obj: T)
---@return T
function UIStyle.Register(obj, paint)
	painters[obj] = paint
	paint(obj)
	return obj
end

function UIStyle.Repaint()
	for obj, paint in pairs(painters) do
		paint(obj)
	end
end

---@param mode "mouse"|"pad"
function UIStyle.SetInputMode(mode)
	if mode ~= UIStyle.inputMode then
		UIStyle.inputMode = mode
		UIStyle.Repaint()
	end
end

---@return boolean
function UIStyle.InCombat()
	return InCombatLockdown() or UnitAffectingCombat("player") or (ns.combat and ns.combat.muted == true) or false
end

---@return boolean
function UIStyle.CanAccess(...)
	if _G.canaccessallvalues then
		return _G.canaccessallvalues(...)
	end
	if _G.canaccessvalue then
		for i = 1, select("#", ...) do
			if not _G.canaccessvalue(select(i, ...)) then
				return false
			end
		end
	end
	return true
end

---@return boolean
function UIStyle.Locked()
	if UIStyle.InCombat() then
		if _G.UIErrorsFrame then
			UIErrorsFrame:AddMessage("Locked in combat", 1, 0.1, 0.1)
		end
		return true
	end
	return false
end

---@param fn fun(...)
---@return fun(...)
function UIStyle.Guard(fn)
	return function(...)
		if not UIStyle.Locked() then
			return fn(...)
		end
	end
end

---@param region table
---@param count number
---@return number
function UIStyle.Px(region, count)
	return _G.PixelUtil and _G.PixelUtil.GetNearestPixelSize(count, region:GetEffectiveScale(), 1) or count
end

local function noSnap(tex)
	tex:SetSnapToPixelGrid(false)
	tex:SetTexelSnappingBias(0)
	return tex
end
UIStyle.NoSnap = noSnap

-- A generated texture file tinted by a token. Returns the texture; it repaints with the palette.
function UIStyle.Tex(parent, file, key, alpha, layer, sub)
	local tex = noSnap(parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0))
	tex:SetTexture(UIStyle.MEDIA .. file)
	tex.tint, tex.alpha = key, alpha
	return UIStyle.Register(tex, function(self)
		local r, g, b, a = UIStyle.Color(self.tint)
		self:SetVertexColor(r, g, b, (self.alpha or a) * (self.mult or 1))
	end)
end

-- Nine-slice of a generated 64 texel sheet (edge, glow). opts: corner (source texels, default 16),
-- edge (on-screen corner size, default = corner), tint (token), alpha, layer, sub, outset, anchor, fill.
local CELL = { tl = 11, t = 21, tr = 31, l = 12, m = 22, r = 32, bl = 13, b = 23, br = 33 }
local CORNERS = { tl = "TOPLEFT", tr = "TOPRIGHT", bl = "BOTTOMLEFT", br = "BOTTOMRIGHT" }

local Slice = {}
Slice.__index = Slice

function Slice:SetTint(key, alpha)
	for _, tex in pairs(self.textures) do
		tex.tint, tex.alpha = key, alpha
		UIStyle.Repaint1(tex)
	end
end
function Slice:SetMult(mult)
	for _, tex in pairs(self.textures) do
		tex.mult = mult
		UIStyle.Repaint1(tex)
	end
end
function Slice:SetShown(shown)
	for _, tex in pairs(self.textures) do
		tex:SetShown(shown)
	end
end
function UIStyle.Repaint1(obj)
	if painters[obj] then
		painters[obj](obj)
	end
end

---@param parent table
---@param file string
---@param opts? { corner?: number, edge?: number, outset?: number, anchor?: table, tint?: string, alpha?: number, layer?: string, sub?: number, blend?: string, fill?: boolean }
---@return table
function UIStyle.Sheet(parent, file, opts)
	opts = opts or {}
	local corner, edge, out = opts.corner or 16, opts.edge or opts.corner or 16, opts.outset or 0
	local anchor = opts.anchor or parent
	local c = corner / 64
	local stops = { 0, c, 1 - c, 1 }
	local slice = setmetatable({ textures = {} }, Slice)
	local keys = { "tl", "tr", "bl", "br", "t", "b", "l", "r" }
	if opts.fill ~= false then
		keys[#keys + 1] = "m"
	end
	for _, key in ipairs(keys) do
		local tex = UIStyle.Tex(parent, file, opts.tint or "edge", opts.alpha, opts.layer, opts.sub)
		if opts.blend and tex.SetBlendMode then
			tex:SetBlendMode(opts.blend)
		end
		local col, row = math.floor(CELL[key] / 10), CELL[key] % 10
		tex:SetTexCoord(stops[col], stops[col + 1], stops[row], stops[row + 1])
		slice.textures[key] = tex
	end
	local t = slice.textures
	for key, point in pairs(CORNERS) do
		t[key]:SetSize(edge, edge)
		local sx = (key == "tl" or key == "bl") and -1 or 1
		local sy = (key == "tl" or key == "tr") and 1 or -1
		t[key]:SetPoint(point, anchor, point, sx * out, sy * out)
	end
	for _, e in ipairs({
		{ "t", "tl", "tr", "TOPRIGHT", "BOTTOMLEFT" },
		{ "b", "bl", "br", "TOPRIGHT", "BOTTOMLEFT" },
		{ "l", "tl", "bl", "BOTTOMLEFT", "TOPRIGHT" },
		{ "r", "tr", "br", "BOTTOMLEFT", "TOPRIGHT" },
	}) do
		t[e[1]]:SetPoint("TOPLEFT", t[e[2]], e[4])
		t[e[1]]:SetPoint("BOTTOMRIGHT", t[e[3]], e[5])
	end
	if t.m then
		t.m:SetPoint("TOPLEFT", t.tl, "BOTTOMRIGHT")
		t.m:SetPoint("BOTTOMRIGHT", t.br, "TOPLEFT")
	end
	return slice
end

-- The only SetColorTexture call of the addon: dividers and selection bands, never a surface.
---@param parent table
---@param layer? string
---@param key string
---@param alpha? number
---@param sub? number
---@return table
function UIStyle.Mark(parent, layer, key, alpha, sub)
	local tex = noSnap(parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0))
	tex.tint, tex.alpha = key, alpha
	return UIStyle.Register(tex, function(self)
		local r, g, b, a = UIStyle.Color(self.tint)
		self:SetColorTexture(r, g, b, (self.alpha or a) * (self.mult or 1))
	end)
end

-- A shipped icon centred in `parent`, with a text fallback when a patch renames or removes the atlas.
-- Tint it with icon:SetTint(r, g, b, a) so it follows the palette.
---@param parent table
---@param atlas string
---@param size number
---@param fallback string
---@return table
function UIStyle.Icon(parent, atlas, size, fallback)
	local icon = {}
	if C_Texture.GetAtlasInfo(atlas) then
		icon.region = parent:CreateTexture(nil, "OVERLAY")
		icon.region:SetAtlas(atlas, false)
		icon.region:SetDesaturated(true) -- so the tint is the colour, not a multiple of the art's own
		icon.region:SetSize(size, size)
		icon.region:SetPoint("CENTER")
	else
		icon.region = parent:CreateFontString(nil, "OVERLAY", UIStyle.ROLES.body)
		icon.region:SetText(fallback)
		icon.region:SetPoint("CENTER")
		icon.isText = true
	end
	function icon:SetTint(r, g, b, a)
		if self.isText then
			self.region:SetTextColor(r, g, b, a or 1)
		else
			self.region:SetVertexColor(r, g, b, a or 1)
		end
	end
	-- snap-ok: UIStyle.Icon alpha pass-through helper used by eased callbacks
	function icon:SetAlpha(alpha)
		-- snap-ok: UIStyle.Icon alpha pass-through helper used by eased callbacks
		self.region:SetAlpha(alpha)
	end
	return icon
end

-- True only when the cursor really moved since the last check (4 pixels). A frame can slide under a still cursor and
-- fire OnEnter, and a pad that is steering the game's own cursor moves it too: neither should flip the prompts from
-- glyphs to keys. Controls call this before they switch to mouse mode.
local cursorX, cursorY
if _G.GetCursorPosition then
	cursorX, cursorY = GetCursorPosition()
end

function UIStyle.MouseMoved()
	if _G.IsGamePadCursorControlEnabled and IsGamePadCursorControlEnabled() then
		return false
	end
	if not _G.GetCursorPosition then
		return true
	end
	local x, y = GetCursorPosition()
	local moved = cursorX == nil or math.abs(x - cursorX) + math.abs(y - cursorY) >= 4
	cursorX, cursorY = x, y
	return moved
end
