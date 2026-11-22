-- ui-legend-template.lua -- engine part 11 of 11: legend.lua, copy as legend.lua after focus.lua
-- `focus.lua`. Two to four live actions, each a glyph (controller) or a key hint plus a verb that names the result.

local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle

-- Legend: entries = { { button, key, verb, padOnly } }; glyphs (InputIconTextureFrameTemplate) or keys by input mode.
local function newItem(legend)
	local ok, icon = pcall(CreateFrame, "Frame", nil, legend, "InputIconTextureFrameTemplate")
	local item = { icon = ok and icon or nil, key = UIStyle.Text(legend, "small", "text") }
	item.verb = UIStyle.Text(legend, "small", "dim")
	if item.icon then
		item.icon:SetSize(20, 20)
	end
	return item
end

---@param parent table
---@return table legend
function UIStyle.CreateLegend(parent)
	local legend = CreateFrame("Frame", nil, parent)
	legend.items, legend.entries = {}, {}
	function legend:Set(entries)
		self.entries = entries
		self:Paint()
	end
	-- An entry with `padOnly = true` (a shoulder that switches tabs, say) shows only while a controller is in use.
	-- Each prompt reserves the wider of the glyph and its key text, so swapping glyphs for keys moves nothing.
	function legend:Paint()
		local x = 0
		local pad = UIStyle.inputMode == "pad"
		local visible = {}
		for _, entry in ipairs(self.entries) do
			if pad or not entry.padOnly then
				visible[#visible + 1] = entry
			end
		end
		for i = 1, math.max(#visible, #self.items) do
			local entry, item = visible[i], self.items[i] or newItem(self)
			self.items[i] = item
			-- keys when the glyph template is missing
			local glyph = pad and item.icon and item.icon.SetInputKey and item.icon
			item.key:SetShown(entry ~= nil and not glyph)
			item.verb:SetShown(entry ~= nil)
			if item.icon then
				item.icon:SetShown(entry ~= nil and not not glyph)
			end
			if entry then
				item.key:SetText(entry.key or "")
				local hint = glyph or item.key
				hint:SetPoint("LEFT", self, "LEFT", x, 0)
				local slot = math.max(20, item.key:GetStringWidth())
				item.verb:SetText(entry.verb)
				item.verb:SetPoint("LEFT", self, "LEFT", x + slot + 4, 0)
				if glyph then
					glyph:SetInputKey(entry.button)
				end
				x = x + slot + item.verb:GetStringWidth() + 16
			end
		end
		if (self.GetNumPoints and self:GetNumPoints() < 2) or (self.GetPoint and not self:GetPoint(2)) then
			self:SetWidth(math.max(1, x > 0 and (x - 16) or 1))
		end
	end
	legend:SetHeight(24)
	return UIStyle.Register(legend, legend.Paint)
end
