-- create_panes.lua -- FlareUI dark chamfered pane scaffolding shared by Create and Config:
-- item header card (socket icon, name, badge, empty hint), labelled scroll list, and socket drop.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle
local rows = ns.createRows

function rows.buildHeader(parent, onClear)
	local panel = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	panel:SetSize(440, 52)
	UIStyle.Box(panel, 0.35)
	local card = CreateFrame("Button", nil, panel)
	card:SetAllPoints(panel)
	card.hover = card:CreateTexture(nil, "BACKGROUND")
	card.hover:SetAllPoints()
	UIStyle.Rounded(card.hover, "goldHighlight", UIStyle.DRAWN.hoverWash)
	card.hover:Hide()
	card.highlight = UIStyle.Mark(card, "OVERLAY", "goldHighlight", 0.35)
	card.highlight:SetAllPoints(card)
	card.highlight:Hide()
	card.icon = rows.createSocketIcon(card, 32)
	card.icon:SetPoint("LEFT", 6, 0)
	if onClear then
		card.padChildren = true
		card.clear = UIStyle.CreateButton(card, "Clear", 56, onClear)
		card.clear:SetPoint("RIGHT", -6, 0)
	end
	card.name = rows.nameText(card, "body")
	card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 8, 2)
	if card.clear then
		card.name:SetPoint("TOPRIGHT", card.clear, "TOPLEFT", -6, 2)
	else
		card.name:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -8)
	end
	card.name:SetJustifyH("LEFT")
	card.name:SetWordWrap(false)
	card.badge = UIStyle.Text(card, "small", "LEFT")
	card.badge:SetTextColor(UIStyle.Color("dim"))
	card.badge:SetPoint("BOTTOMLEFT", card.icon, "BOTTOMRIGHT", 8, -2)
	if card.clear then
		card.badge:SetPoint("BOTTOMRIGHT", card.clear, "BOTTOMLEFT", -6, -2)
	else
		card.badge:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 8)
	end
	card.badge:SetWordWrap(false)
	card.hint = UIStyle.Text(card, "small", "CENTER")
	card.hint:SetTextColor(UIStyle.Color("dim"))
	card.hint:SetPoint("CENTER", 0, 0)
	function card:SetEntry(linkOrId, displayName, badgeText, emptyHint, qualityHint)
		if linkOrId then
			self.icon:SetItem(linkOrId, qualityHint)
		else
			self.icon:Clear()
		end
		rows.setQuality(self.name, linkOrId and self.icon.quality or nil)
		self.name:SetText(rows.itemTitle(displayName or ""))
		self.badge:SetText(badgeText or "")
		self.hint:SetText(linkOrId and "" or (emptyHint or ""))
		if self.clear then
			self.clear:SetShown(linkOrId ~= nil)
		end
	end
	card:HookScript("OnEnter", function(self)
		self.hover:Show()
		if self.onHot then
			self:onHot(true)
		end
	end)
	card:HookScript("OnLeave", function(self)
		self.hover:Hide()
		if self.onHot then
			self:onHot(false)
		end
	end)
	return card, panel
end

function rows.makeList(parent, labelText, emptyText, opts)
	opts.rowHeight = opts.rowHeight or UIStyle.Size("target")
	opts.spacing, opts.padding, opts.barGap = opts.spacing or 4, opts.padding or 4, opts.barGap or 16
	local label = UIStyle.Text(parent, "goldSmall", "LEFT")
	if labelText then
		label:SetText(labelText)
	end
	local list = UIStyle.CreateScrollList(parent, opts)
	local empty = UIStyle.Text(list, "small", "CENTER")
	empty:SetTextColor(UIStyle.Color("dim"))
	empty:SetPoint("CENTER", 0, 0)
	empty:SetText(emptyText)
	return list, label, empty
end

function rows.bindSocket(card, panel, right, onDrop, getItem)
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", right, "TOPLEFT", 10, -10)
	panel:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, -10)
	local function receive()
		local link = ns.lootintake.cursorItem()
		if link then
			onDrop(link)
			ClearCursor()
		end
	end
	card:SetScript("OnReceiveDrag", receive)
	card:SetScript("OnClick", receive)
	card.onHot = function(self, hot)
		self.highlight:SetShown(hot and ns.lootintake.cursorItem() ~= nil)
		if hot then
			ns.tooltips.socket(self, getItem())
		else
			GameTooltip:Hide()
		end
	end
end
