-- toolwindow_rail.lua -- FlareUI window registry, split dark-bronze pane builders, and
-- shared action-row alignment helpers for HoardmarkTool.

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
			frame:Hide()
		end
	end
end

local railMod = {}
ns.toolrail = railMod

function railMod.createSplitPanes(page, window, ratio, minLeft)
	return UIStyle.SplitPanes(page, window, {
		ratio = ratio or 0.39,
		minLeft = minLeft or ((ratio and ratio > 0.5) and 385 or 120),
		gap = 8,
		inset = 0,
		alpha = UIStyle.DRAWN.middleBoxAlpha,
		defaultWidth = 740,
	})
end

function railMod.layoutSplit(left, right, page, ratio, defaultWidth, minLeft)
	local pw = page and page:GetWidth()
	local totalW = (pw and pw > 40) and pw or ((defaultWidth or 1100) - 200)
	local gap = 8
	local minL = minLeft or ((ratio and ratio > 0.5) and 385 or 220)
	left:SetWidth(math.max(minL, math.floor((totalW - gap) * (ratio or 0.39))))
	if right then
		right:ClearAllPoints()
		right:SetPoint("TOPLEFT", left, "TOPRIGHT", gap, 0)
		right:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	end
end

local HEADERS = {
	config = "Item Config Editor",
	standings = "IP Standings",
	logs = "IP Logs",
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
	function tool.createSplitPanes(page, window, ratio, minLeft)
		return railMod.createSplitPanes(page, window, ratio, minLeft)
	end
	function tool.layoutSplit(left, right, page, ratio, minLeft)
		return railMod.layoutSplit(left, right, page, ratio, tool.WIDTH, minLeft)
	end
	function tool.alignActions(primary, secondary, gap)
		gap = gap or UIStyle.Size("gap")
		local h = (primary.GetHeight and primary:GetHeight()) or UIStyle.Size("target")
		for _, btn in ipairs({ primary, secondary }) do
			if btn.SetHeight then
				btn:SetHeight(h)
			end
			local label = btn.Text or btn.label or (btn.GetFontString and btn:GetFontString())
			if label and label.ClearAllPoints and label.SetPoint then
				label:ClearAllPoints()
				label:SetPoint("LEFT", btn, "LEFT", 8, 0)
				label:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
				if label.SetJustifyH then
					label:SetJustifyH("CENTER")
				end
			end
		end
		secondary:ClearAllPoints()
		secondary:SetPoint("RIGHT", primary, "LEFT", -gap, 0)
		return primary, secondary
	end
end
