-- tooltips.lua -- hover and focus tooltips: items with cost and note, queue rows, the socket,
-- config rows, tiers (with the missing requirement named) and the EP/IP/PR headers.

local ns = _G.Hoardmark

local tips = {}
ns.tooltips = tips

tips.TIER = {
	N = { "Need", "You will use this item. Highest priority tier; ties go to the higher PR." },
	S = { "Specs", "An item for your class as tagged by the Master Looter. Ranked by PR." },
	P = { "Profession", "For crafters holding a tagged profession. Ranked by PR." },
	R = { "Roll", "A plain 1-100 roll. Free: a Roll win costs no IP." },
	X = { "Pass", "You give up this item. Always available and costs no IP." },
}

local function open(owner)
	local cx = owner.GetCenter and owner:GetCenter()
	local ux = _G.UIParent and UIParent.GetWidth and UIParent:GetWidth()
	local side = (cx and ux and ux > 0 and cx > ux * 0.5) and "ANCHOR_LEFT" or "ANCHOR_RIGHT"
	GameTooltip:SetOwner(owner, side)
end

function tips.item(owner, link, cost, note)
	if not link then
		return
	end
	open(owner)
	GameTooltip:SetHyperlink(link)
	if cost then
		GameTooltip:AddLine("Cost: " .. cost .. " IP")
	end
	if note and note ~= "" then
		GameTooltip:AddLine("Master Looter: " .. note)
	end
	GameTooltip:Show()
end

function tips.queue(owner, entry)
	if entry then
		tips.item(owner, entry.link, entry.cost, entry.note)
	end
end

function tips.socket(owner, item)
	if item then
		tips.item(owner, item.link, item.cost, item.note)
	else
		open(owner)
		GameTooltip:SetText("Item socket")
		GameTooltip:AddLine("Click a loot row, or drop an item here, to set up a vote.")
		GameTooltip:Show()
	end
end

function tips.config(owner, entry)
	if entry and entry.link then
		tips.item(owner, entry.link, entry.cost, entry.note)
	elseif entry then
		open(owner)
		GameTooltip:SetText(entry.name or "Item")
		GameTooltip:AddLine(entry.saved and "Saved template" or "No template yet")
		GameTooltip:Show()
	end
end

-- Where a tier tooltip opens: clear of the strip when the owner supplies tipAnchor (the strip's
-- placement), else beside the owner like every other tooltip.
local function openClear(owner)
	local place = owner.tipAnchor and owner.tipAnchor(owner)
	if not place then
		return open(owner)
	end
	GameTooltip:SetOwner(owner, "ANCHOR_NONE")
	GameTooltip:ClearAllPoints()
	GameTooltip:SetPoint(place.point, place.frame, place.relativePoint, 0, place.y)
end

-- A tier button's tooltip; a disabled tier names what it is missing.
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

-- Bind unified mouse-hover and controller-focus tooltip display via UIStyle.Interactive onHot.
function tips.bind(frame, render)
	frame.onHot = function(self, hot)
		if hot then
			render(self)
		else
			GameTooltip:Hide()
		end
	end
end
