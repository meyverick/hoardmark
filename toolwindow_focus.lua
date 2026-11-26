-- toolwindow_focus.lua -- PadNav attachment and lifecycle wrapper for HoardmarkTool.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle
local PadNav = ns.PadNav

local focus = { fm = nil }
ns.toolfocus = focus

function focus.rebuild(_key, _keep)
	local w = ns.tool and ns.tool.window
	if w and w.padNav then
		w.padNav:Revalidate()
	end
end

function focus.refreshLegend()
	-- Hints bar updates automatically inside PadNav on focus/page/tab changes.
end

function focus.attach(tool)
	local window = tool.window
	local navHandle = PadNav.Attach(window, {
		close = function()
			if tool.isSubpage(tool.active) then
				tool.closeSubpage(true)
			elseif tool.active == "standings" and ns.standingsConfirm and ns.standingsConfirm.pending then
				ns.standingsConfirm.cancel()
			else
				UIStyle.Play("windowClose")
				window:Hide()
			end
		end,
		page = function(delta)
			if window.nav then
				window.nav:Step(delta)
			end
		end,
		tab = function(delta)
			if window.nav then
				window.nav:Step(delta)
			end
		end,
		padX = function()
			if tool.active == "logs" and ns.logsView then
				ns.logsView.cycleFilter()
			end
		end,
		hints = function()
			if tool.active == "logs" then
				return { UIStyle.KeyText("PAD3") .. " Filter" }
			end
		end,
		start = function()
			return window.pages and window.pages[tool.active]
		end,
	})
	focus.fm = navHandle
	return focus
end
