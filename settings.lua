-- settings.lua -- persisted Projected HUD calibration & preferences: Realm Palette Pin (Auto /
-- Dawn / Day / Dusk / Night), HUD Scale (70%..150%, first-run 100% via FirstRunScale),
-- TV Safe Margin (0% / 3.5% / 5%), Reset Window Placements, and the registered "settings" tab.

local ns = _G.Hoardmark

local settings = {
	DEFAULTS = { palette = "auto", safeMargin = 0 },
	PALETTES = { "auto", "dawn", "day", "dusk", "night" },
	PALETTE_LABELS = { auto = "Auto (Realm)", dawn = "Dawn", day = "Day", dusk = "Dusk", night = "Night" },
	SAFE_MARGINS = { 0, 0.035, 0.05 },
	SAFE_LABELS = { "Off (0%)", "Action (3.5%)", "Title (5%)" },
	view = {},
}
ns.settings = settings

local store = { positions = {} }

local function paletteIndexFor(name)
	for i, key in ipairs(settings.PALETTES) do
		if key == name then
			return i - 1
		end
	end
	return 0
end

local function clampScale(value)
	local n = math.floor((tonumber(value) or 100) + 0.5)
	return math.max(70, math.min(150, n))
end

local function normalize(db)
	db.settings = db.settings or {}
	local saved = db.settings
	saved.positions = saved.positions or {}
	for key, value in pairs(settings.DEFAULTS) do
		if saved[key] == nil then
			saved[key] = value
		end
	end
	if not settings.PALETTE_LABELS[saved.palette] then
		saved.palette = "auto"
	end
	local idx = tonumber(saved.safeMargin) or 0
	if idx < 0 or idx > 2 then
		saved.safeMargin = 0
	end
	if saved.scale == nil then
		local UIStyle = ns.UIStyle
		local suggested = UIStyle and UIStyle.FirstRunScale and UIStyle.FirstRunScale() or 1
		saved.scale = clampScale(suggested * 100)
	else
		saved.scale = clampScale(saved.scale)
	end
	return saved
end

function settings.get(key)
	return store[key]
end

function settings.set(key, value)
	store[key] = value
end

function settings.windowSave(name)
	store.positions[name] = store.positions[name] or {}
	return store.positions[name]
end

function settings.apply()
	local UIStyle = ns.UIStyle
	if UIStyle then
		UIStyle.reduceMotion = false
		UIStyle.userScale = clampScale(store.scale) / 100
		UIStyle.safeMargin = settings.SAFE_MARGINS[(store.safeMargin or 0) + 1] or 0
		if UIStyle.SetPalettePin then
			UIStyle.SetPalettePin(store.palette ~= "auto" and store.palette or nil)
		end
		if UIStyle.RefreshScale then
			UIStyle.RefreshScale()
		end
	end
	if ns.sound then
		ns.sound.muted = false
	end
end

function settings.setPalettePin(name)
	if not settings.PALETTE_LABELS[name] then
		return false
	end
	store.palette = name
	local UIStyle = ns.UIStyle
	if UIStyle and UIStyle.SetPalettePin then
		UIStyle.SetPalettePin(name ~= "auto" and name or nil)
	end
	settings.view.refresh()
	return true
end

function settings.setScale(percent)
	if ns.UIStyle and ns.UIStyle.Locked and ns.UIStyle.Locked() then
		return false
	end
	store.scale = clampScale(percent)
	if ns.UIStyle then
		ns.UIStyle.userScale = store.scale / 100
		if ns.UIStyle.RefreshScale then
			ns.UIStyle.RefreshScale()
		end
	end
	settings.view.refresh()
	return true
end

function settings.setSafeMargin(index)
	if ns.UIStyle and ns.UIStyle.Locked and ns.UIStyle.Locked() then
		return false
	end
	local idx = math.max(0, math.min(2, math.floor(tonumber(index) or 0)))
	store.safeMargin = idx
	if ns.UIStyle then
		ns.UIStyle.safeMargin = settings.SAFE_MARGINS[idx + 1] or 0
		if ns.UIStyle.RefreshScale then
			ns.UIStyle.RefreshScale()
		end
	end
	settings.view.refresh()
	return true
end

function settings.resetPlacements()
	local UIStyle = ns.UIStyle
	if UIStyle and UIStyle.Locked and UIStyle.Locked() then
		return false
	end
	local targets = {
		{ name = "tool", frame = ns.tool and ns.tool.window, default = ns.tool and ns.tool.DEFAULT_POS },
		{
			name = "card",
			frame = ns.cardView and ns.cardView.frame,
			default = ns.cardView and ns.cardView.DEFAULT_POS,
		},
		{
			name = "recovery",
			frame = ns.recoveryPrompt and ns.recoveryPrompt.window,
			default = ns.recoveryPrompt and ns.recoveryPrompt.DEFAULT_POS,
		},
		{
			name = "minimap",
			frame = ns.minimapButton and ns.minimapButton.frame,
			default = ns.minimapButton and ns.minimapButton.DEFAULT_POS,
		},
	}
	for _, entry in ipairs(targets) do
		local save = settings.windowSave(entry.name)
		if entry.frame and UIStyle and UIStyle.ResetPlacement then
			UIStyle.ResetPlacement(entry.frame, save, entry.default)
		else
			save.point, save.x, save.y = nil, nil, nil
		end
	end
	return true
end

local function onLoaded(db)
	store = normalize(db)
	settings.apply()
end
ns.on("ADDON_LOADED", onLoaded)

-- Built inside the Tool Window full-width InsetFrameTemplate "settings" tab.
local function addRow(page, title, y, min, max, step, big, get, set)
	local r =
		ns.UIStyle.CreateValueRow(page, title, { min = min, max = max, step = step, big = big, get = get, set = set })
	r:SetPoint("TOPLEFT", page, "TOPLEFT", 0, y)
	r:SetWidth(290)
	return r
end

function settings.view.build(page)
	local UIStyle = ns.UIStyle
	settings.view.page = page
	page.heading = UIStyle.Text(page, "body", "voice")
	page.heading:SetText("Projected HUD Calibration")
	page.heading:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -2)
	page.palette = addRow(page, "Realm Palette", -28, 0, #settings.PALETTES - 1, 1, 1, function()
		return paletteIndexFor(store.palette)
	end, function(value)
		settings.setPalettePin(settings.PALETTES[math.floor(value + 0.5) + 1] or "auto")
	end)
	page.paletteLabel = UIStyle.Text(page, "body", "voice")
	page.paletteLabel:SetPoint("LEFT", page.palette, "RIGHT", 12, 0)
	page.scale = addRow(page, "HUD Scale (%)", -68, 70, 150, 5, 10, function()
		return store.scale or 100
	end, settings.setScale)
	page.scaleNote = UIStyle.Text(page, "small", "dim")
	page.scaleNote:SetText("100% default / 9px physical floor")
	page.scaleNote:SetPoint("LEFT", page.scale, "RIGHT", 12, 0)
	page.margin = addRow(page, "TV Safe Margin", -108, 0, 2, 1, 1, function()
		return store.safeMargin or 0
	end, settings.setSafeMargin)
	page.marginLabel = UIStyle.Text(page, "body", "dim")
	page.marginLabel:SetPoint("LEFT", page.margin, "RIGHT", 12, 0)
	page.resetPos = UIStyle.CreateRedButton(page, "Reset Placements", 170, function()
		if settings.resetPlacements() then
			ns.print("window placements reset")
		end
	end)
	page.resetPos:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -156)
	page.note = UIStyle.Text(page, "small", "dim")
	page.note:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -206)
	page.note:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -206)
	page.note:SetJustifyH("LEFT")
	page.note:SetText("Realm clock blends dawn, day, dusk and night 30 minutes around transitions.")
	-- keyboard-task: ForeverDB attribution, read-only preselected field (no clipboard call).
	-- Sole attribution surface: Create, Config and the vote card carry none.
	page.attribution = ns.createRows.attachAttribution(page)
	page.attribution:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -228)
	settings.view.refresh()
end

function settings.view.refresh()
	local page = settings.view.page
	if not page then
		return
	end
	page.palette.value:SetText(tostring(paletteIndexFor(store.palette)))
	page.paletteLabel:SetText(settings.PALETTE_LABELS[store.palette] or "Auto (Realm)")
	page.scale.value:SetText(tostring(store.scale or 100))
	page.margin.value:SetText(tostring(store.safeMargin or 0))
	page.marginLabel:SetText(settings.SAFE_LABELS[(store.safeMargin or 0) + 1] or "Off (0%)")
	local locked = ns.UIStyle and ns.UIStyle.Locked and ns.UIStyle.Locked()
	page.palette:SetEnabled(not locked)
	page.scale:SetEnabled(not locked)
	page.margin:SetEnabled(not locked)
	page.resetPos:SetEnabled(not locked)
end

function settings.view.zones()
	local page = settings.view.page
	return {
		{ name = "sliders", controls = { page.palette, page.scale, page.margin }, columns = 1 },
		{ name = "actions", controls = { page.resetPos, page.attribution }, columns = 1 },
	}
end

function settings.view.default()
	return settings.view.page and settings.view.page.palette
end

function settings.view.legend()
	return { { button = "PADLTRIGGER", key = "Wheel", verb = "Big Step" } }
end

if ns.tool then
	ns.tool.register("settings", settings.view)
end
