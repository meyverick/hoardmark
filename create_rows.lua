-- create_rows.lua -- Shared rarity item sockets, ForeverDB attribution link, and ScrollBox
-- row builders/binders for Create (loot & queue lists) and Config (item template list).
-- The header card, list scaffold, and socket drop wiring live in create_panes.lua.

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

-- The item name without chat-link brackets: the text between the first `[` and the last `]`.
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

-- An item name in its quality colour. The painter sets the font object first and the colour last,
-- because SetFontObject resets the colour, so every repaint (bind, realm light, input mode, scale)
-- ends with the item's quality colour.
function rows.nameText(parent, role)
	local fs = UIStyle.Text(parent, role)
	return UIStyle.Register(fs, function(self)
		self:SetFontObject(UIStyle.ROLES[self.role])
		self:SetTextColor(UIStyle.Quality(self.quality or 1))
	end)
end

function rows.setQuality(fs, quality)
	fs.quality = quality
	UIStyle.Repaint1(fs)
end

-- Every quality border atlas is 41 texels with its visible frame on texels 5 to 36: 32 texels wide,
-- 3 thick, centred half a texel right of and below the atlas centre (spike 1.1). The holder is the
-- visible frame, so the border hangs its transparent padding outside it and the icon fills the
-- frame's interior.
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
	local box = UIStyle.CreateTextField(parent, 220, {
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
	box.onHot = function(self, hot)
		if hot then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(ns.ATTRIBUTION_URL)
			GameTooltip:Show()
		else
			GameTooltip:Hide()
		end
	end
	return box
end

-- Socket identity for persistent selection: itemId wins when both sides carry
-- one, otherwise the raw link decides. Absent sockets select nothing.
local function isPicked(entry, socketed)
	if socketed == nil or entry == nil then
		return false
	end
	if socketed.itemId ~= nil and entry.itemId ~= nil then
		return socketed.itemId == entry.itemId
	end
	return socketed.link ~= nil and socketed.link == entry.link
end

local function paintSelected(row, picked)
	if row.sel then
		row.sel:SetShown(picked)
	end
	if row.mark then
		row.mark:SetShown(picked)
	end
end

local function buildSelected(row, markX)
	row.sel = row:CreateTexture(nil, "OVERLAY", nil, 0)
	if _G.C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("groupfinder-highlightbar-yellow") then
		row.sel:SetAtlas("groupfinder-highlightbar-yellow")
	end
	row.sel:SetBlendMode("ADD")
	row.sel:SetPoint("TOPLEFT", row, "TOPLEFT", 3, -3)
	row.sel:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -3, -1)
	row.sel:Hide()
	row.mark = UIStyle.Mark(row, "ARTWORK", "accent", 1, 2)
	row.mark:SetSize(3, 18)
	row.mark:SetPoint("LEFT", row, "LEFT", markX, 0)
	row.mark:Hide()
end

function rows.buildLoot(row)
	buildSelected(row, 1)
	row.socket = rows.createSocketIcon(row, 20)
	row.socket:SetPoint("LEFT", 4, 0)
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

function rows.bindLoot(row, entry, socketed)
	row.link = entry.link
	row.socket:SetItem(entry.link)
	rows.setQuality(row.text, row.socket.quality)
	clipLine(row.text, rows.itemTitle(entry.link), row, 40)
	paintSelected(row, isPicked(entry, socketed))
end

function rows.buildQueue(row, onRemove)
	buildSelected(row, 1)
	row.position = UIStyle.Number(row, 16, "dim")
	row.position:SetPoint("LEFT", 4, 0)
	row.socket = rows.createSocketIcon(row, 20)
	row.socket:SetPoint("LEFT", 20, 0)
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
	row.remove.onHot = function(self, hot)
		if hot then
			ns.tooltips.queue(self, row.entry)
		else
			GameTooltip:Hide()
		end
	end
end

function rows.bindQueue(row, entry, index, locked, socketed)
	row.entry, row.index = entry, index
	row.position:SetText(tostring(index))
	row.socket:SetItem(entry.link or entry.itemId, entry.quality)
	rows.setQuality(row.text, row.socket.quality)
	clipLine(row.text, rows.itemTitle(entry.link or entry.name or ""), row, 78)
	row.remove:SetEnabled(not locked)
	paintSelected(row, isPicked(entry, socketed))
end

function rows.buildConfig(row)
	row.sel = row:CreateTexture(nil, "OVERLAY", nil, 0)
	row.sel:SetAtlas("groupfinder-highlightbar-yellow")
	row.sel:SetBlendMode("ADD")
	row.sel:SetPoint("TOPLEFT", row, "TOPLEFT", 3, -3)
	row.sel:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -3, -1)
	row.sel:Hide()
	row.mark = UIStyle.Mark(row, "ARTWORK", "accent", 1, 2)
	row.mark:SetSize(3, 18)
	row.mark:SetPoint("LEFT", row, "LEFT", 4, 0)
	row.mark:Hide()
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

function rows.bindConfig(row, entry, selectedId, label)
	row.entry = entry
	row.socket:SetItem(entry.link or entry.itemId, entry.quality)
	rows.setQuality(row.text, row.socket.quality)
	clipLine(row.text, label, row, 44)
	local picked = selectedId ~= nil and selectedId == entry.itemId
	row.mark:SetShown(picked)
	row.sel:SetShown(picked)
end
