-- ui-style-template.lua -- engine part 1 of 6: style.lua, copy as style.lua after core.lua
local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}

---@class UIStyle
---@field MEDIA string
---@field FLAT string
---@field THIN_BORDER string
---@field THICK_BORDER string
---@field ROUND_RECT string
---@field CHEVRON string
---@field CIRCLE string
---@field PICTURE_RIM string
---@field PICTURE_SHADE string
---@field RING string
---@field SPARK string
---@field PALETTE table<string, string>
---@field DRAWN table<string, number>
---@field T table<string, number[]>
---@field SIZE table<string, number>
---@field ROLES table<string, string>
---@field SOUNDS table<string, string>
---@field keyboardTask? table
local UIStyle = { reduceMotion = false }
ns.UIStyle = UIStyle

local addonName = ADDON or ns.ADDON or "Hoardmark"
local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\media\\"
UIStyle.MEDIA = MEDIA
UIStyle.FLAT = MEDIA .. "flat.tga"
UIStyle.THIN_BORDER = MEDIA .. "thin_border.tga"
UIStyle.THICK_BORDER = MEDIA .. "thick_border.tga"
UIStyle.ROUND_RECT = MEDIA .. "roundrect.tga"
UIStyle.CHEVRON = MEDIA .. "chevron.tga"
UIStyle.CIRCLE = MEDIA .. "circle.tga"
UIStyle.PICTURE_RIM = MEDIA .. "picture_rim.tga"
UIStyle.PICTURE_SHADE = MEDIA .. "picture_shade.tga"
UIStyle.RING = MEDIA .. "ring.tga"
UIStyle.SPARK = MEDIA .. "spark.tga"

-- Fixed FlareUI Bronze, Gold, and Charcoal palette (checked by scripts/check-contrast.rs).
UIStyle.PALETTE = {
	bronze1 = "#523D21",
	bronze2 = "#806136",
	bronze3 = "#A67D45",
	bronze4 = "#CC9957",
	bronze5 = "#D9AD78",
	parchment = "#EDD9AD",
	goldHighlight = "#FFD680",
	goldOn = "#FFD140",
	titleYellow = "#FFD100",
	text = "#FFFFFF",
	textSoft = "#D9D9D9",
	dim = "#A3998A",
	warmGrey = "#8F8275",
	disabled = "#808080",
	ground = "#0D0A08",
	infoBlue = "#4099FF",
	healthGreen = "#26D126",
	manaBlue = "#2E7AFF",
	bad = "#FF4033",
	good = "#19FF19",
	focusGrab = "#FF8C1A",
	navHeading = "#A88C5C",
	navText = "#D9CCB3",
	resetDisabled = "#6E6657",
	chevronDisabled = "#736B5C",
	cardPlateSelected = "#8C7D69",
	cardLabelSelected = "#FFE3A1",
	cardPlateHover = "#6B635C",
	cardLabelHover = "#EBD6B3",
	cardPlateIdle = "#4D4742",
	cardLabelIdle = "#D9C9A8",
}

UIStyle.DRAWN = {
	leftBoxAlpha = 0.40,
	middleBoxAlpha = 0.30,
	rightBoxAlpha = 0.40,
	sectionBoxAlpha = 0.25,
	overlayAlpha = 0.95,
	hoverWash = 0.26,
	navHover = 0.22,
	navSelectStart = 0.75,
	navSelectEnd = 0.40,
	divider = 0.60,
	disabledAlpha = 0.45,
}

local function hexToRgba(hex)
	local digits = hex:gsub("^#", "")
	local n = tonumber(digits, 16) or 0xffffff
	return {
		math.floor(n / 65536) % 256 / 255,
		math.floor(n / 256) % 256 / 255,
		n % 256 / 255,
		1,
	}
end

local T = {}
for k, hex in pairs(UIStyle.PALETTE) do
	T[k] = hexToRgba(hex)
end
T.voice = T.titleYellow
T.accent = T.bronze4
T.edge = T.bronze3
T.edgeHover = T.goldHighlight
T.select = { T.bronze4[1], T.bronze4[2], T.bronze4[3], UIStyle.DRAWN.navSelectStart }
UIStyle.T = T

---@param key string
---@param alphaOverride? number
---@return number, number, number, number
function UIStyle.Color(key, alphaOverride)
	local c = T[key] or T.text
	return c[1], c[2], c[3], alphaOverride or c[4] or 1
end

---@param key string
---@return table
function UIStyle.CreatePaletteColor(key, alphaOverride)
	local r, g, b, a = UIStyle.Color(key, alphaOverride)
	if _G.CreateColor then
		return CreateColor(r, g, b, a)
	end
	return {
		r = r,
		g = g,
		b = b,
		a = a,
		GetRGBA = function(s)
			return s.r, s.g, s.b, s.a
		end,
	}
end

-- Soft FlareUI HUD tones: 35% desaturated and mixed 25% toward warm light bronze.
local SOFT_DESAT, SOFT_MIX = 0.35, 0.25
local SOFT_WARM = { 0.85, 0.70, 0.50 }
---@param r number
---@param g number
---@param b number
---@return number, number, number
function UIStyle.SoftColor(r, g, b)
	local avg = (r + g + b) / 3
	r, g, b = r + (avg - r) * SOFT_DESAT, g + (avg - g) * SOFT_DESAT, b + (avg - b) * SOFT_DESAT
	return r * (1 - SOFT_MIX) + SOFT_WARM[1] * SOFT_MIX,
		g * (1 - SOFT_MIX) + SOFT_WARM[2] * SOFT_MIX,
		b * (1 - SOFT_MIX) + SOFT_WARM[3] * SOFT_MIX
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

UIStyle.SIZE = {
	rhythm = 8,
	target = 22,
	gap = 6,
	gutter = 9,
	row = 36,
	section = 34,
}

---@param key "rhythm"|"target"|"gap"|"gutter"|"row"|"section"
---@return number
function UIStyle.Size(key)
	return UIStyle.SIZE[key]
end

-- Shipped Blizzard font objects only (design-contract ban: zero literal file paths in SetFont).
UIStyle.ROLES = {
	small = "GameFontHighlightSmall",
	body = "GameFontHighlight",
	gold = "GameFontNormal",
	goldSmall = "GameFontNormalSmall",
	disable = "GameFontDisable",
	disableSmall = "GameFontDisableSmall",
	title = "GameFontNormalLarge",
	display = "GameFontNormalHuge",
	number = "NumberFontNormal",
}

local SOUNDS = {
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
UIStyle.SOUNDS = SOUNDS

local lastPlayed, SOUND_COOLDOWN = {}, 0.04
-- Debounced, headless-safe cue player keyed by UIStyle.SOUNDS or raw _G.SOUNDKIT name.
---@param key string
function UIStyle.Play(key)
	if ns.sound and ns.sound.muted then
		return
	end
	local kit, name = _G.SOUNDKIT, SOUNDS[key] or key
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

---@return boolean
function UIStyle.IsGamepadUI()
	local inputStyle = _G.C_InputInterfaceStyle
	if not (inputStyle and inputStyle.GetCurrentStyle) then
		return false
	end
	local padType = _G.Enum and _G.Enum.InputDeviceInterfaceType and _G.Enum.InputDeviceInterfaceType.Gamepad or 1
	return inputStyle.GetCurrentStyle() == padType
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
---@return number
function UIStyle.PixelSize(region)
	local factor = _G.PixelUtil and _G.PixelUtil.GetPixelToUIUnitFactor and _G.PixelUtil.GetPixelToUIUnitFactor()
	local scale = region and region.GetEffectiveScale and region:GetEffectiveScale()
	if not (factor and factor > 0 and factor < math.huge and scale and scale > 0) then
		return 1
	end
	return factor / scale
end

---@param region table
---@param count number
---@return number
function UIStyle.Px(region, count)
	return _G.PixelUtil and _G.PixelUtil.GetNearestPixelSize(count, region:GetEffectiveScale(), 1) or count
end

local function noSnap(tex)
	if tex.SetSnapToPixelGrid then
		tex:SetSnapToPixelGrid(false)
	end
	if tex.SetTexelSnappingBias then
		tex:SetTexelSnappingBias(0)
	end
	return tex
end
UIStyle.NoSnap = noSnap

-- Sole SetColorTexture callers in the addon (enforced by the design-contract gate scan).
---@param parent table
---@param layer? string
---@param key string
---@param alpha? number
---@param sub? number
---@return table
function UIStyle.Mark(parent, layer, key, alpha, sub)
	local tex = noSnap(parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0))
	local r, g, b, a = UIStyle.Color(key, alpha)
	tex:SetColorTexture(r, g, b, a)
	tex.tint, tex.alpha = key, alpha
	return tex
end

---@param tex table
---@param key string
---@param alpha? number
function UIStyle.SetMarkColor(tex, key, alpha)
	local r, g, b, a = UIStyle.Color(key, alpha)
	tex:SetColorTexture(r, g, b, a)
end

---@param parent table
---@param layer? string
---@param r number
---@param g number
---@param b number
---@param a? number
---@param sub? number
---@return table
function UIStyle.Wash(parent, layer, r, g, b, a, sub)
	local tex = noSnap(parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0))
	tex:SetColorTexture(r, g, b, a or 1)
	return tex
end

---@param parent table
---@param layer? string
---@param orientation "HORIZONTAL"|"VERTICAL"
---@param minColor table|string
---@param maxColor table|string
---@param sub? number
---@return table
function UIStyle.Gradient(parent, layer, orientation, minColor, maxColor, sub)
	local tex = noSnap(parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0))
	tex:SetColorTexture(1, 1, 1, 1)
	local c1 = type(minColor) == "string" and UIStyle.CreatePaletteColor(minColor)
		or (_G.CreateColor and CreateColor(minColor[1], minColor[2], minColor[3], minColor[4] or 1))
	local c2 = type(maxColor) == "string" and UIStyle.CreatePaletteColor(maxColor)
		or (_G.CreateColor and CreateColor(maxColor[1], maxColor[2], maxColor[3], maxColor[4] or 1))
	if tex.SetGradient and c1 and c2 then
		tex:SetGradient(orientation, c1, c2)
	end
	return tex
end

---@param parent table
---@param layer? string
---@param alpha? number
---@return table
function UIStyle.Line(parent, layer, alpha)
	local tex = UIStyle.Mark(parent, layer or "ARTWORK", "bronze3", alpha or UIStyle.DRAWN.divider)
	tex:SetHeight(1)
	return tex
end

---@param parent table
---@param role? string
---@param justify? "LEFT"|"CENTER"|"RIGHT"
---@return table
function UIStyle.Text(parent, role, justify)
	local fontObj = UIStyle.ROLES[role or "body"] or role or UIStyle.ROLES.body
	local fs = parent:CreateFontString(nil, "OVERLAY", fontObj)
	fs:SetJustifyH(justify or "LEFT")
	return fs
end

-- The longest byte prefix of `text` within `maxBytes` that never ends inside a
-- multi-byte UTF-8 character: an ellipsis after a half character renders garbage,
-- so every clip loop cuts through this helper instead of raw bytes. A cut at the
-- very end of the string is checked the same way: an incomplete final sequence
-- (trailing lead byte or missing continuations) is dropped, never returned.
---@param text string
---@param maxBytes number
---@return string
function UIStyle.Utf8Prefix(text, maxBytes)
	if type(text) ~= "string" then
		return ""
	end
	local n = math.min(math.max(0, math.floor(maxBytes or 0)), #text)
	while n > 0 do
		local lastByte = text:byte(n)
		if lastByte < 0x80 then
			break
		end
		-- Walk back over continuation bytes to the lead byte of the last character.
		local leadPos = n
		while leadPos > 0 do
			local byte = text:byte(leadPos)
			if byte < 0x80 or byte > 0xBF then
				break
			end
			leadPos = leadPos - 1
		end
		if leadPos == 0 then
			n = 0
			break
		end
		local lead = text:byte(leadPos)
		local expected = nil
		if lead >= 0xC0 and lead <= 0xDF then
			expected = 2
		elseif lead >= 0xE0 and lead <= 0xEF then
			expected = 3
		elseif lead >= 0xF0 and lead <= 0xF7 then
			expected = 4
		end
		if expected and leadPos + expected - 1 <= n then
			break
		end
		n = leadPos - 1
	end
	return text:sub(1, n)
end

local MIN_TEXT_SCALE = 0.7
---@param fs table
---@param width number
---@param maxLines? number
function UIStyle.FitText(fs, width, maxLines)
	if not (fs and width and width > 1) then
		return
	end
	maxLines = maxLines or 1
	if fs.SetTextScale then
		fs:SetTextScale(1)
	end
	local full = (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth())
		or (fs.GetStringWidth and fs:GetStringWidth())
		or 0
	if not UIStyle.CanAccess(full) or full <= width then
		return
	end
	if maxLines <= 1 then
		if fs.SetTextScale then
			fs:SetTextScale(math.max(MIN_TEXT_SCALE, width / full))
		end
		return
	end
	local longest = 0
	local rawText = fs:GetText() or ""
	if UIStyle.CanAccess(rawText) then
		for word in rawText:gmatch("%S+") do
			longest = math.max(longest, #word)
		end
	end
	local scale = 1
	while scale > MIN_TEXT_SCALE do
		if fs.SetTextScale then
			fs:SetTextScale(scale)
		end
		local lines = (fs.GetNumLines and fs:GetNumLines()) or 1
		local wordW = full * longest / math.max(1, #rawText)
		if lines <= maxLines and wordW * scale <= width then
			return
		end
		scale = scale - 0.05
	end
	if fs.SetTextScale then
		fs:SetTextScale(MIN_TEXT_SCALE)
	end
end

local KEY_SHORT = {
	PAD1 = "A",
	PAD2 = "B",
	PAD3 = "X",
	PAD4 = "Y",
	PADLSHOULDER = "LB",
	PADRSHOULDER = "RB",
	PADLTRIGGER = "LT",
	PADRTRIGGER = "RT",
	PADDUP = "Up",
	PADDDOWN = "Down",
	PADDLEFT = "Left",
	PADDRIGHT = "Right",
	PADLSTICK = "LS",
	PADRSTICK = "RS",
}

---@param key string
---@return string
function UIStyle.KeyText(key)
	if not key or key == "" then
		return ""
	end
	if _G.GetBindingText then
		local bound = GetBindingText(key, 1)
		if bound and bound ~= "" and bound ~= key then
			return bound
		end
	end
	return KEY_SHORT[key] or key
end

---@param tex table
---@param keyOrR? string|number
---@param g? number
---@param b? number
---@param a? number
---@return table
function UIStyle.Rounded(tex, keyOrR, g, b, a)
	noSnap(tex)
	tex:SetTexture(UIStyle.ROUND_RECT)
	if tex.SetTextureSliceMargins then
		tex:SetTextureSliceMargins(8, 8, 8, 8)
		if _G.Enum and _G.Enum.UITextureSliceMode then
			tex:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
		end
	end
	if type(keyOrR) == "string" then
		local r, gc, bc, ac = UIStyle.Color(keyOrR, g)
		tex:SetVertexColor(r, gc, bc, ac)
	elseif type(keyOrR) == "number" then
		tex:SetVertexColor(keyOrR, g, b, a or 1)
	end
	return tex
end

local THIN_EDGE, THIN_INSET = 8, 4
local THICK_EDGE = 12

---@param frame table
---@param withFill? boolean
function UIStyle.ThinBackdrop(frame, withFill)
	frame:SetBackdrop({
		bgFile = withFill and UIStyle.FLAT or nil,
		edgeFile = UIStyle.THIN_BORDER,
		edgeSize = THIN_EDGE,
		insets = { left = THIN_INSET, right = THIN_INSET, top = THIN_INSET, bottom = THIN_INSET },
	})
	frame:SetBackdropBorderColor(UIStyle.Color("bronze3"))
end

---@param frame table
---@return table
function UIStyle.ThinEdge(frame)
	local edge = CreateFrame("Frame", nil, frame, "BackdropTemplate")
	edge:SetAllPoints()
	edge:SetFrameLevel(frame:GetFrameLevel() + 1)
	UIStyle.ThinBackdrop(edge, false)
	frame.edge = edge
	return edge
end

---@param frame table
---@return table
function UIStyle.ThickEdge(frame)
	local edge = CreateFrame("Frame", nil, frame, "BackdropTemplate")
	edge:SetAllPoints()
	edge:SetFrameLevel(frame:GetFrameLevel() + 1)
	edge:SetBackdrop({ edgeFile = UIStyle.THICK_BORDER, edgeSize = THICK_EDGE })
	edge:SetBackdropBorderColor(UIStyle.Color("bronze3"))
	frame.edge = edge
	return edge
end

---@param frame table
---@param alpha? number
function UIStyle.Box(frame, alpha)
	UIStyle.ThinBackdrop(frame, true)
	frame:SetBackdropColor(0, 0, 0, alpha or 0.30)
end

---@param frame table
function UIStyle.IgnorePadNav(frame)
	if not frame then
		return
	end
	frame.ignorePadNav = true
	if _G.SmartNavigation_MarkFrameIgnored then
		_G.SmartNavigation_MarkFrameIgnored(frame)
	end
end

---@param parent table
---@param atlas string
---@param size number
---@param fallback string
---@return table
function UIStyle.Icon(parent, atlas, size, fallback)
	local icon = {}
	if _G.C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
		icon.region = parent:CreateTexture(nil, "OVERLAY")
		icon.region:SetAtlas(atlas, false)
		icon.region:SetDesaturated(true)
		icon.region:SetSize(size, size)
		icon.region:SetPoint("CENTER")
	else
		icon.region = UIStyle.Text(parent, "body", "CENTER")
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
	function icon:SetAlpha(alpha)
		self.region:SetAlpha(alpha)
	end
	return icon
end

local cursorX, cursorY
if _G.GetCursorPosition then
	cursorX, cursorY = GetCursorPosition()
end

---@return boolean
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
