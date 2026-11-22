-- ui-button-fit-template.lua -- engine part 6 of 11: button_fit.lua, copy as button_fit.lua after widgets.lua
-- it and keeps the label font in step with the enabled state.

local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle

-- Single path for dynamic button labels: keeps native template bookkeeping via
-- button:SetText, then re-seats the label on the shared center baseline. Call this
-- (then FitButton) after every label change instead of touching label:SetText.
---@param button table
---@param text? string
function UIStyle.SetButtonText(button, text)
	if button.SetText then
		button:SetText(text or "")
	end
	local label = button.label
	if label and label.SetText then
		label:SetText(text or "")
	end
	if label and label.ClearAllPoints and label.SetPoint then
		label:ClearAllPoints()
		label:SetPoint("CENTER", button, "CENTER", 0, 0)
	end
end

-- Side art of the native button (16) plus breathing room (8) the label must clear on each side.
UIStyle.BUTTON_PAD = 24

-- State font for a fitted button: the recorded normal font when enabled, the shipped
-- disabled font when disabled, and the small variants at the width ceiling.
local function fitFont(button, atCeiling)
	local disabled = button.IsEnabled and not button:IsEnabled()
	if atCeiling then
		if disabled then
			return _G.GameFontDisableSmall or UIStyle.ROLES.small
		end
		return UIStyle.ROLES.small
	end
	if disabled then
		return _G.GameFontDisable or button.normalFont or UIStyle.ROLES.body
	end
	return button.normalFont or UIStyle.ROLES.body
end

-- Size a button to its current label: never under minWidth, never over maxWidth. The label
-- font follows the enabled state on every call; at the ceiling it drops to the small role.
---@param button table
---@param minWidth number
---@param maxWidth number
---@return number width
function UIStyle.FitButton(button, minWidth, maxWidth)
	button.fit = { minWidth, maxWidth }
	local label, room = button.label, maxWidth - 2 * UIStyle.BUTTON_PAD
	label:SetFontObject(fitFont(button, false))
	if label:GetStringWidth() > room then
		label:SetFontObject(fitFont(button, true))
	end
	local width = math.min(maxWidth, math.max(minWidth, label:GetStringWidth() + 2 * UIStyle.BUTTON_PAD))
	button:SetWidth(width)
	return width
end
