-- settings.lua -- persisted FlareUI display calibration & ForeverDB attribution: HUD Scale
-- (70%..150%, first-run 100% via FirstRunScale), TV Safe Margin (0% / 3.5% / 5%), Reset Window
-- Placements, and the sole read-only ForeverDB attribution field inside dark bronze section cards.

local ns = _G.Hoardmark

local settings = {
	DEFAULTS = { safeMargin = 0 },
	SAFE_MARGINS = { 0, 0.035, 0.05 },
	SAFE_LABELS = { "Off (0%)", "Action (3.5%)", "Title (5%)" },
	view = {},
}
ns.settings = settings

local store = { positions = {} }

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
	-- Legacy circadian palette keys are ignored safely on load.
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
		if UIStyle.RefreshScale then
			UIStyle.RefreshScale()
		end
	end
	if ns.sound then
		ns.sound.muted = false
	end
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
			name = "handoff",
			frame = ns.handoffView and (ns.handoffView.frame or ns.handoffView.window),
			default = ns.handoffView and ns.handoffView.DEFAULT_POS,
		},
		{
			name = "minimap",
			frame = ns.minimapButton and ns.minimapButton.frame,
			default = ns.minimapButton and { angle = ns.minimapButton.DEFAULT_ANGLE },
		},
	}
	for _, entry in ipairs(targets) do
		local save = settings.windowSave(entry.name)
		if entry.frame and UIStyle and UIStyle.ResetPlacement then
			UIStyle.ResetPlacement(entry.frame, save, entry.default)
		else
			save.point, save.x, save.y, save.w, save.h, save.angle = nil, nil, nil, nil, nil, nil
		end
	end
	return true
end

local function onLoaded(db)
	store = normalize(db)
	settings.apply()
end
ns.on("ADDON_LOADED", onLoaded)

function settings.view.build(page)
	local UIStyle = ns.UIStyle
	settings.view.page = page

	local displaySec = UIStyle.CreateSectionBox(page, "Display & Scaling", { collapsible = false })
	displaySec:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	displaySec:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
	page.displaySec = displaySec

	local scaleRow = UIStyle.CreateRow(displaySec.body, { label = "HUD Scale (%)" })
	page.scale = scaleRow:AttachControl(UIStyle.CreateSlider(scaleRow, {
		min = 70,
		max = 150,
		step = 5,
		big = 10,
		format = function(v)
			return tostring(v) .. "%"
		end,
		get = function()
			return store.scale or 100
		end,
		set = settings.setScale,
	}))
	page.scaleRow = scaleRow

	local marginRow = UIStyle.CreateRow(displaySec.body, { label = "TV Safe Margin" })
	page.margin = marginRow:AttachControl(UIStyle.CreateSlider(marginRow, {
		choices = {
			{ value = 0, text = "Off (0%)" },
			{ value = 1, text = "Action (3.5%)" },
			{ value = 2, text = "Title (5%)" },
		},
		get = function()
			return store.safeMargin or 0
		end,
		set = settings.setSafeMargin,
	}))
	page.marginRow = marginRow

	local resetRow = UIStyle.CreateRow(displaySec.body, { label = "Window Positions" })
	page.resetPos = resetRow:AttachControl(UIStyle.CreateButton(resetRow, "Reset Placements", 148, function()
		if settings.resetPlacements() then
			ns.print("window placements reset")
		end
	end, { danger = true }))
	page.resetRow = resetRow

	local bodyH = UIStyle.Stack(displaySec.body, { scaleRow, marginRow, resetRow }, {
		gap = 6,
		gutter = 0,
		top = 4,
		stretch = true,
	})
	displaySec:SetBodyHeight(bodyH)

	local attrSec = UIStyle.CreateSectionBox(page, "Attribution", { collapsible = false })
	attrSec:SetPoint("TOPLEFT", displaySec, "BOTTOMLEFT", 0, -8)
	attrSec:SetPoint("TOPRIGHT", displaySec, "BOTTOMRIGHT", 0, -8)
	page.attrSec = attrSec

	page.note = UIStyle.Text(attrSec.body, "small", "LEFT")
	page.note:SetTextColor(UIStyle.Color("dim"))
	page.note:SetPoint("TOPLEFT", attrSec.body, "TOPLEFT", 8, -4)
	page.note:SetPoint("TOPRIGHT", attrSec.body, "TOPRIGHT", -8, -4)
	page.note:SetText("Item data comes from ForeverDB.net. Activate the field below to select the URL.")

	-- keyboard-task: ForeverDB attribution, read-only preselected field (no clipboard call).
	-- Sole attribution surface: Create, Config and the vote card carry none.
	page.attribution = ns.createRows.attachAttribution(attrSec.body)
	page.attribution:SetPoint("TOPLEFT", page.note, "BOTTOMLEFT", 0, -8)
	attrSec:SetBodyHeight(62)

	settings.view.refresh()
end

function settings.view.refresh()
	local page = settings.view.page
	if not page then
		return
	end
	if page.scale and page.scale.Refresh then
		page.scale:Refresh()
	end
	if page.margin and page.margin.Refresh then
		page.margin:Refresh()
	end
	local locked = ns.UIStyle and ns.UIStyle.InCombat and ns.UIStyle.InCombat()
	if page.scale then
		page.scale:SetEnabled(not locked)
	end
	if page.margin then
		page.margin:SetEnabled(not locked)
	end
	if page.resetPos then
		page.resetPos:SetEnabled(not locked)
	end
end

if ns.tool then
	ns.tool.register("settings", settings.view)
end
