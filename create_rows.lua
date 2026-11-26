-- create_rows.lua -- Shared rarity item sockets, ForeverDB attribution link, and ScrollBox
-- row builders/binders for Create (loot & queue lists) and Config (item template list).

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local rows = {}
ns.createRows = rows

local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

rows.QUALITY_BORDER = {
	[1] = "loottab-set-itemborder-white",
	[2] = "loottab-set-itemborder-green",
	[3] = "loottab-set-itemborder-blue",
	[4] = "loottab-set-itemborder-purple",
	[5] = "loottab-set-itemborder-orange",
	[6] = "loottab-set-itemborder-artifact",
}

function rows.itemVisual(linkOrId, qualityHint)
	local icon, quality
	if linkOrId then
		if _G.C_Item and C_Item.GetItemIconByID then
			icon = C_Item.GetItemIconByID(linkOrId)
		end
		if not icon and _G.C_Item and C_Item.GetItemInfoInstant then
			icon = select(5, C_Item.GetItemInfoInstant(linkOrId))
		end
		if _G.C_Item and C_Item.GetItemInfo then
			local _, _, q, _, _, _, _, _, _, infoIcon = C_Item.GetItemInfo(linkOrId)
			quality = quality or (UIStyle.CanAccess(q) and q or nil)
			icon = icon or (UIStyle.CanAccess(infoIcon) and infoIcon or nil)
		end
		if not quality and _G.C_Item and C_Item.GetItemQualityByID then
			local q = C_Item.GetItemQualityByID(linkOrId)
			quality = UIStyle.CanAccess(q) and q or nil
		end
	end
	quality = quality or qualityHint or 1
	local atlas = rows.QUALITY_BORDER[quality] or rows.QUALITY_BORDER[1]
	return icon or FALLBACK_ICON, atlas, quality
end

function rows.itemTitle(link)
	if link == nil then
		return ""
	end
	local inner = link:match("%[(.*)%]")
	if inner == nil then
		return link
	end
	return inner
end

function rows.nameText(parent, role)
	local fs = UIStyle.Text(parent, role, "LEFT")
	fs.role = role or "body"
	return fs
end

function rows.setQuality(fs, quality)
	fs.quality = quality
	fs:SetFontObject(UIStyle.ROLES[fs.role or "body"])
	fs:SetTextColor(UIStyle.Quality(quality or 1))
end

rows.BORDER_ATLAS, rows.BORDER_FRAME, rows.BORDER_THICK, rows.BORDER_SHIFT = 41, 32, 3, 0.5

function rows.createSocketIcon(parent, size)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(size, size)
	local texel = size / rows.BORDER_FRAME
	local inset = math.max(2, rows.BORDER_THICK * texel)
	holder.icon = holder:CreateTexture(nil, "ARTWORK")
	holder.icon:ClearAllPoints()
	holder.icon:SetPoint("TOPLEFT", holder, "TOPLEFT", inset, -inset)
	holder.icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -inset, inset)
	holder.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	holder.border = holder:CreateTexture(nil, "OVERLAY")
	holder.border:SetSize(rows.BORDER_ATLAS * texel, rows.BORDER_ATLAS * texel)
	holder.border:SetPoint("CENTER", holder, "CENTER", -rows.BORDER_SHIFT * texel, rows.BORDER_SHIFT * texel)
	function holder:SetItem(linkOrId, qualityHint)
		local icon, atlas, quality = rows.itemVisual(linkOrId, qualityHint)
		self.quality = quality
		self.icon:SetTexture(icon)
		self.icon:SetShown(linkOrId ~= nil)
		local valid = atlas and _G.C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
		if valid then
			self.border:SetAtlas(atlas, false)
			self.border:Show()
		else
			self.border:Hide()
		end
	end
	function holder:Clear()
		self.quality = nil
		self.icon:Hide()
		self.border:Hide()
	end
	holder:Clear()
	return holder
end

function rows.attachAttribution(parent)
	-- keyboard-task: ForeverDB attribution URL, read-only preselected field (no clipboard call).
	local box = UIStyle.CreateTextField(parent, 240, {
		placeholder = ns.ATTRIBUTION_URL,
		maxBytes = 0,
		onChange = function(text)
			if text ~= ns.ATTRIBUTION_URL and box then
				box:SetText(ns.ATTRIBUTION_URL)
			end
		end,
	})
	box:SetText(ns.ATTRIBUTION_URL)
	local function preselect(self)
		if self.HighlightText then
			self:HighlightText()
		end
	end
	box:HookScript("OnEditFocusGained", preselect)
	box:HookScript("OnMouseDown", preselect)
	ns.tooltips.bind(box, function(self)
		ns.tooltips.text(self, ns.ATTRIBUTION_URL, "ForeverDB item data attribution")
	end)
	return box
end

local function isPicked(entry, socketed)
	if socketed == nil or entry == nil then
		return false
	end
	if socketed.itemId ~= nil and entry.itemId ~= nil then
		return socketed.itemId == entry.itemId
	end
	return socketed.link ~= nil and socketed.link == entry.link
end

rows.isPicked = isPicked

function rows.buildLoot(row)
	row.socket = rows.createSocketIcon(row, 20)
	row.socket:SetPoint("LEFT", 10, 0)
	row.text = rows.nameText(row, "small")
	row.text:SetPoint("LEFT", row.socket, "RIGHT", 6, 0)
	row.text:SetPoint("RIGHT", -6, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row.onHot = function(self, hot)
		if hot then
			ns.tooltips.item(self, self.link)
		else
			GameTooltip:Hide()
		end
	end
end

local function clipLine(fs, text, row, reserve)
	fs:SetText(text or "")
	local w = row.GetWidth and row:GetWidth() or 0
	local cap = w > reserve and (w - reserve) or 0
	if cap > 0 and fs.GetStringWidth and fs:GetStringWidth() > cap then
		local s = text or ""
		while #s > 1 do
			s = s:sub(1, #s - 1)
			fs:SetText(s .. "...")
			if fs:GetStringWidth() <= cap then
				break
			end
		end
	end
end

function rows.bindLoot(row, entry, _socketed)
	row.link = entry.link
	row.socket:SetItem(entry.link)
	rows.setQuality(row.text, row.socket.quality)
	clipLine(row.text, rows.itemTitle(entry.link), row, 46)
end

function rows.buildQueue(row, onRemove)
	row.padChildren = true
	row.position = UIStyle.Text(row, "disableSmall", "RIGHT")
	row.position:SetWidth(16)
	row.position:SetPoint("LEFT", 10, 0)
	row.socket = rows.createSocketIcon(row, 20)
	row.socket:SetPoint("LEFT", 30, 0)
	row.text = rows.nameText(row, "small")
	row.text:SetPoint("LEFT", row.socket, "RIGHT", 4, 0)
	row.text:SetPoint("RIGHT", -34, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row.remove = UIStyle.CreateButton(row, "x", 28, function()
		if onRemove then
			onRemove(row.index)
		end
	end)
	row.remove:SetPoint("RIGHT", -2, 0)
	row.onHot = function(self, hot)
		if hot then
			ns.tooltips.queue(self, self.entry)
		else
			GameTooltip:Hide()
		end
	end
	ns.tooltips.bind(row.remove, function(self)
		ns.tooltips.queue(self, row.entry)
	end)
end

function rows.bindQueue(row, entry, index, locked, _socketed)
	row.entry, row.index = entry, index
	row.position:SetText(tostring(index))
	row.socket:SetItem(entry.link or entry.itemId, entry.quality)
	rows.setQuality(row.text, row.socket.quality)
	clipLine(row.text, rows.itemTitle(entry.link or entry.name or ""), row, 88)
	row.remove:SetEnabled(not locked)
end

function rows.buildConfig(row)
	row.socket = rows.createSocketIcon(row, 20)
	row.socket:SetPoint("LEFT", 10, 0)
	row.text = rows.nameText(row, "small")
	row.text:SetPoint("LEFT", row.socket, "RIGHT", 4, 0)
	row.text:SetPoint("RIGHT", -8, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row.onHot = function(self, hot)
		if hot then
			ns.tooltips.config(self, self.entry)
		else
			GameTooltip:Hide()
		end
	end
end

function rows.bindConfig(row, entry, _selectedId, label)
	row.entry = entry
	row.socket:SetItem(entry.link or entry.itemId, entry.quality)
	rows.setQuality(row.text, row.socket.quality)
	clipLine(row.text, label, row, 44)
end
