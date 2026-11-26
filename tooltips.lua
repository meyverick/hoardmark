-- tooltips.lua -- unified mouse-hover and PadNav-focus tooltips: items with note, queue rows,
-- socket, config rows, tiers (with missing requirement), and Standings IP/Tickets/iLvl headers.

local ns = _G.Hoardmark

local tips = {}
ns.tooltips = tips

tips.TIER = {
	N = {
		"Need",
		"Highest tier, for players who can use this item. Weighted ticket draw; costs up to 100 IP, set by competition.",
	},
	G = { "Greed", "A free roll for players who can use this item. Any Need ranks above it." },
	R = { "Roll", "A free roll open to everyone. Ranked below Need and Greed." },
	X = { "Pass", "You give up this item. Always available and costs no IP." },
}

local function open(owner)
	local cx = owner.GetCenter and owner:GetCenter()
	local ux = _G.UIParent and UIParent.GetWidth and UIParent:GetWidth()
	local side = (cx and ux and ux > 0 and cx > ux * 0.5) and "ANCHOR_LEFT" or "ANCHOR_RIGHT"
	GameTooltip:SetOwner(owner, side)
end

function tips.item(owner, link, note)
	if not link then
		return
	end
	open(owner)
	GameTooltip:SetHyperlink(link)
	if note and note ~= "" then
		GameTooltip:AddLine("Master Looter: " .. note)
	end
	GameTooltip:Show()
end

function tips.queue(owner, entry)
	if entry then
		tips.item(owner, entry.link, entry.note)
	end
end

function tips.socket(owner, item)
	if item then
		tips.item(owner, item.link, item.note)
	else
		open(owner)
		GameTooltip:SetText("Item socket")
		GameTooltip:AddLine("Click a loot row, or drop an item here, to set up a vote.")
		GameTooltip:Show()
	end
end

function tips.config(owner, entry)
	if entry and entry.link then
		tips.item(owner, entry.link, entry.note)
	elseif entry then
		open(owner)
		GameTooltip:SetText(entry.name or "Item")
		GameTooltip:AddLine(entry.saved and "Saved template" or "No template yet")
		GameTooltip:Show()
	end
end

local function openClear(owner)
	local place = owner.tipAnchor and owner.tipAnchor(owner)
	if not place then
		return open(owner)
	end
	GameTooltip:SetOwner(owner, "ANCHOR_NONE")
	GameTooltip:ClearAllPoints()
	GameTooltip:SetPoint(place.point, place.frame, place.relativePoint, 0, place.y)
end

function tips.tier(owner, tier, reason)
	local info = tips.TIER[tier]
	if not info then
		return
	end
	openClear(owner)
	GameTooltip:SetText(info[1])
	GameTooltip:AddLine(info[2])
	if reason then
		GameTooltip:AddLine(reason)
	end
	GameTooltip:Show()
end

function tips.header(owner, key)
	local tip = ns.standingsRows.HEADER_TIPS[key]
	if tip then
		open(owner)
		GameTooltip:SetText(tip[1])
		GameTooltip:AddLine(tip[2])
		GameTooltip:Show()
	end
end

function tips.beacon(owner, lines)
	GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
	GameTooltip:SetText("Hoardmark")
	for _, line in ipairs(lines or {}) do
		GameTooltip:AddLine(line)
	end
	GameTooltip:Show()
end

function tips.text(owner, title, body)
	open(owner)
	GameTooltip:SetText(title)
	if body and body ~= "" then
		GameTooltip:AddLine(body)
	end
	GameTooltip:Show()
end

-- Bind unified mouse-hover and PadNav-focus tooltip display via frame.onHot + OnEnter/OnLeave.
function tips.bind(frame, render)
	frame.onHot = function(self, hot)
		if hot then
			render(self)
		else
			GameTooltip:Hide()
		end
	end
	if not frame._tipHooked and frame.HookScript then
		frame._tipHooked = true
		frame:HookScript("OnEnter", function(self)
			if self.onHot then
				self:onHot(true)
			end
		end)
		frame:HookScript("OnLeave", function(self)
			if self.onHot then
				self:onHot(false)
			end
		end)
	end
end
