-- toolwindow_rail.lua -- Track B UI window registry, external LargeSideTabButtonTemplate rail, and dual-inset split helpers.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

ns.ui = ns.ui or { windows = {} }

function ns.ui.track(frame)
	for _, existing in ipairs(ns.ui.windows) do
		if existing == frame then
			return frame
		end
	end
	ns.ui.windows[#ns.ui.windows + 1] = frame
	return frame
end

function ns.ui.hideAll()
	for _, frame in ipairs(ns.ui.windows) do
		if frame:IsShown() then
			UIStyle.Dismiss(frame)
		end
	end
end

local railMod = {}
ns.toolrail = railMod

function railMod.build(window, tabs, tabWidth, onSwitch)
	local rail = CreateFrame("Frame", nil, window)
	rail:SetSize(tabWidth, 1)
	rail:SetPoint("TOPLEFT", window, "TOPRIGHT", -2, -56)
	rail.buttons, rail.order = {}, {}
	for _, tab in ipairs(tabs) do
		local btn = CreateFrame("Frame", nil, rail, "LargeSideTabButtonTemplate")
		btn.Icon:SetSize(30, 30)
		btn:SetFillToInterior(true)
		btn.Icon:SetTexture(tab.icon)
		btn.Icon:SetTexCoord(0.03125, 0.96875, 0.03125, 0.96875)
		btn.tooltipText = tab.label
		btn:SetChecked(false)
		btn:SetCustomOnMouseUpHandler(function(_, mouseBtn, upInside)
			if mouseBtn == "LeftButton" and upInside and tab.key ~= rail.active then
				UIStyle.Play("tab")
				onSwitch(tab.key)
			end
		end)
		rail[tab.key], rail.buttons[tab.key] = btn, btn
	end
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
	return rail
end

function railMod.sync(window, tabs, isVisible, activeTab)
	if not window or not window.rail then
		return
	end
	local rail, prev, order = window.rail, nil, {}
	for _, tab in ipairs(tabs) do
		local visible, btn = isVisible(tab.key), rail.buttons[tab.key]
		btn:SetShown(visible)
		if visible then
			btn:ClearAllPoints()
			btn:SetPoint("TOPLEFT", prev or rail, prev and "BOTTOMLEFT" or "TOPLEFT", 0, prev and -2 or 0)
			prev, order[#order + 1] = btn, tab.key
		end
	end
	rail.order = order
	rail:SetActive((activeTab and isVisible(activeTab)) and activeTab or order[1])
end

function railMod.createSplitPanes(page, window)
	local shell = window and window.shell
	local nsSlice = shell and type(shell.NineSlice) == "table" and shell.NineSlice or nil
	local base = (nsSlice and nsSlice.GetFrameLevel and nsSlice:GetFrameLevel())
		or (shell and shell:GetFrameLevel())
		or (window and window:GetFrameLevel())
		or 0
	local lvl = math.max(base + 2, page:GetFrameLevel())
	local left = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	local right = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	left:SetFrameLevel(lvl)
	right:SetFrameLevel(lvl)
	left:SetPoint("TOPLEFT", page, "TOPLEFT", -8, 8)
	left:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", -8, -8)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
	right:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 8, -8)
	return left, right
end

function railMod.layoutSplit(left, right, page, ratio, defaultWidth)
	local totalW = math.max(360, ((page and page:GetWidth()) or ((defaultWidth or 780) - 26)) + 16)
	left:SetWidth(math.max(220, math.floor((totalW - 8) * (ratio or 0.39))))
	if right then
		right:ClearAllPoints()
		right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
		right:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 8, -8)
	end
end

local HEADERS = {
	config = "Item Config Editor",
	standings = "EP / IP Standings",
	logs = "EP / IP Logs",
	settings = "Display & Controls",
	envelope = "Import / Export",
}

function railMod.attachHelpers(tool)
	function tool.visibleTabs()
		local list, host = {}, ns.canHost()
		for _, tab in ipairs(tool.TABS) do
			if host or not tab.host then
				list[#list + 1] = tab
			end
		end
		return list
	end
	function tool.isVisibleTab(key)
		for _, tab in ipairs(tool.visibleTabs()) do
			if tab.key == key then
				return true
			end
		end
		return false
	end
	function tool.creationHeader()
		return "Vote Creation - " .. (ns.draw and ns.draw.DURATION or 60) .. "s roll timer"
	end
	function tool.shouldCycle(focus)
		if UIStyle.keyboardTask then
			return false
		end
		-- keyboard-task: type check reading GetObjectType while another declared EditBox holds focus
		return not (focus and focus.GetObjectType and focus:GetObjectType() == "EditBox")
	end
	function tool.headerFor(key)
		return HEADERS[key] or ""
	end
	function tool.syncInset(key)
		local inset = tool.window and tool.window.insets and tool.window.insets[1]
		if inset then
			local view = tool.views[key or tool.active]
			local split = view and ((view.isSplit and view.isSplit()) or view.split == true)
			inset:SetShown(not split)
		end
	end
	function tool.createSplitPanes(page, window)
		return railMod.createSplitPanes(page, window)
	end
	function tool.layoutSplit(left, right, page, ratio)
		return railMod.layoutSplit(left, right, page, ratio, tool.WIDTH)
	end
	-- Shared right-anchored action pair: primary holds the corner anchor, secondary
	-- sits LEFT of it on the same baseline with a uniform gap and matching height.
	function tool.alignActions(primary, secondary, gap)
		gap = gap or 6
		if UIStyle and primary.SetHeight then
			primary:SetHeight(UIStyle.Size("target"))
		end
		if UIStyle and secondary.SetHeight then
			secondary:SetHeight(UIStyle.Size("target"))
		end
		for _, btn in ipairs({ primary, secondary }) do
			if btn.label and btn.label.ClearAllPoints and btn.label.SetPoint then
				btn.label:ClearAllPoints()
				btn.label:SetPoint("CENTER", btn, "CENTER", 0, 0)
			end
		end
		secondary:ClearAllPoints()
		secondary:SetPoint("RIGHT", primary, "LEFT", -gap, 0)
		return primary, secondary
	end
end
