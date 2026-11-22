-- ui-palette-template.lua -- engine part 3 of 11: palette.lua, copy as palette.lua after motion.lua
-- after `motion.lua`. Realm light tints text and light; Track B tints light, divider, glow and accent controls
-- while keeping marble, rock and native shell frames untinted. Meaning colours (rarity, class, reaction) never change.
-- PALETTES is also read by scripts/check-contrast.rs: keep one `name = {` header per palette at one tab,
-- one `key = "#RRGGBB"` or `key = number` per line at two tabs, and nothing else inside the block.

local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle

-- Track H overlays read veil/floatAlpha/readAlpha via UIStyle.T.
UIStyle.PALETTES = {
	dawn = {
		veil = "#1A1522",
		text = "#F6EEF2",
		dim = "#CEC2CD",
		accent = "#F2B880",
		edge = "#F2B880",
		floatAlpha = 0.82,
		readAlpha = 0.95,
	},
	day = {
		veil = "#0F1822",
		text = "#F1F6FA",
		dim = "#C1CFD8",
		accent = "#8CC8E8",
		edge = "#8CC8E8",
		floatAlpha = 0.86,
		readAlpha = 0.95,
	},
	dusk = {
		veil = "#1C1318",
		text = "#F8EEE9",
		dim = "#D2C1BD",
		accent = "#E89C86",
		edge = "#E89C86",
		floatAlpha = 0.82,
		readAlpha = 0.95,
	},
	night = {
		veil = "#0A0D18",
		text = "#E3E9F5",
		dim = "#B2BCD1",
		accent = "#93A8F0",
		edge = "#93A8F0",
		floatAlpha = 0.82,
		readAlpha = 0.95,
	},
}

-- The opacities the widgets draw, as fractions of the accent over the surface behind. One source of truth:
-- widgets.lua and focus.lua read them, and scripts/check-contrast.rs checks the drawn colours, not only the tokens.
-- Same shape as PALETTES: one `key = number` per line at one tab, nothing else inside the block.
UIStyle.DRAWN = {
	buttonFill = 0.06,
	buttonFillHover = 0.14,
	primaryFill = 0.12,
	primaryFillHover = 0.20,
	fieldFill = 0.05,
	fieldEdge = 0.75,
	buttonEdge = 0.45,
	buttonEdgeHover = 0.90,
	markerAlpha = 0.95,
	windowEdge = 0.45,
	panelEdge = 0.30,
	arrowRest = 0.80,
	selectBand = 0.12,
	windowGlow = 0.55,
	buttonGlow = 0.28,
	divider = 0.18,
	barTrack = 0.16,
	barSpark = 0.90,
	railMarker = 0.90,
	markerGlow = 0.50,
}

-- Realm-clock boundaries in minutes after midnight; each blends over 2 * BLEND minutes.
UIStyle.BOUNDARIES = {
	{ 300, "night", "dawn" },
	{ 480, "dawn", "day" },
	{ 1020, "day", "dusk" },
	{ 1200, "dusk", "night" },
}
UIStyle.BLEND = 30
-- Track B native chrome (marble insets, stone/rock panel backgrounds, bronze frame trim) stays untinted.
UIStyle.TRACK_B_LOCKED_SURFACES = { marble = true, rock = true, frame = true }
local DAY = 1440

local function hex(value)
	local n = tonumber(value:sub(2), 16)
	return { math.floor(n / 65536) / 255, math.floor(n / 256) % 256 / 255, n % 256 / 255 }
end

local parsed = {}
for name, palette in pairs(UIStyle.PALETTES) do
	parsed[name] = {}
	for key, value in pairs(palette) do
		parsed[name][key] = type(value) == "string" and hex(value) or value
	end
end

local function lerp(a, b, f)
	return a + (b - a) * f
end

local function mixValue(a, b, f)
	if type(a) == "table" then
		return { lerp(a[1], b[1], f), lerp(a[2], b[2], f), lerp(a[3], b[3], f) }
	end
	return lerp(a, b, f)
end

local function blend(from, to, f)
	local out = {}
	for key, value in pairs(parsed[from]) do
		out[key] = mixValue(value, parsed[to][key], f)
	end
	return out
end

-- Pure: the palette for a realm time in minutes after midnight (0 to 1439).
---@param minutes number
---@return table
function UIStyle.PaletteAt(minutes)
	local nearest, behind = nil, DAY
	for _, boundary in ipairs(UIStyle.BOUNDARIES) do
		local delta = (minutes - boundary[1] + DAY / 2) % DAY - DAY / 2
		if math.abs(delta) <= UIStyle.BLEND then
			local f = (delta + UIStyle.BLEND) / (2 * UIStyle.BLEND)
			return blend(boundary[2], boundary[3], f * f * (3 - 2 * f))
		end
		local since = (minutes - boundary[1]) % DAY
		if since < behind then
			behind, nearest = since, boundary[3]
		end
	end
	return parsed[nearest]
end

local function realmMinutes()
	local hour, minute = 12, 0
	if GetGameTime then
		hour, minute = GetGameTime()
	end
	return (hour or 12) * 60 + (minute or 0)
end

local shown -- the palette table the tokens currently hold

-- Write a palette into the tokens, then repaint every registered widget.
local function write(p)
	local T = UIStyle.T
	T.text, T.dim, T.accent, T.edge = p.text, p.dim, p.accent, p.edge
	T.select = { p.accent[1], p.accent[2], p.accent[3], UIStyle.DRAWN.selectBand }
	T.veil = { p.veil[1], p.veil[2], p.veil[3], p.floatAlpha }
	T.veilRead = { p.veil[1], p.veil[2], p.veil[3], p.readAlpha }
	shown = p
	UIStyle.Repaint()
end

-- The realm clock moves slowly, so clock steps apply directly; a pin change eases over a second.
---@param animate? boolean
function UIStyle.ApplyPalette(animate)
	local target = UIStyle.pin and parsed[UIStyle.pin] or UIStyle.PaletteAt(realmMinutes())
	local from = shown
	if not (animate and from) then
		write(target)
		return
	end
	UIStyle.Tween(UIStyle, "palette", UIStyle.MOTION.palette, function(t)
		local out = {}
		for key, value in pairs(target) do
			out[key] = mixValue(from[key], value, t)
		end
		write(out)
	end, nil, UIStyle.EASE.inOut)
end

-- Pin a palette by name, or nil to follow the realm clock again. The addon persists the choice: set
-- `UIStyle.onPin = function(name) db.palette = name end` and call `UIStyle.SetPalettePin(db.palette)` on ADDON_LOADED.
---@param name? "dawn"|"day"|"dusk"|"night"
function UIStyle.SetPalettePin(name)
	UIStyle.pin = parsed[name] and name or nil
	UIStyle.ApplyPalette(true)
	if UIStyle.onPin then
		UIStyle.onPin(UIStyle.pin)
	end
end

-- The realm clock moves slowly: check twice a minute, repaint only when the minute changes.
local clock, last, elapsed = CreateFrame("Frame"), nil, 0
clock:SetScript("OnUpdate", function(_, dt)
	elapsed = elapsed + dt
	if elapsed < 30 then
		return
	end
	elapsed = 0
	local now = realmMinutes()
	if now ~= last and not UIStyle.pin then
		last = now
		UIStyle.ApplyPalette()
	end
end)

-- Tokens hold the current palette from the first widget on.
UIStyle.ApplyPalette()
