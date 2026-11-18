-- blizzard_controls.lua -- Official Blizzard UIPanelButtonTemplate (red) and WowStyle1DropdownTemplate wrappers.

local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle
local Size = UIStyle.Size

function UIStyle.CreateRedButton(parent, text, width, onClick, opts)
	opts = opts or {}
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, math.max(Size("target"), 28))
	button:SetText(text or "")
	UIStyle.AttachHoverGlow(button, opts)
	UIStyle.Interactive(button, function(self, hot)
		if self.hoverGlow then
			self.hoverGlow:SetMult(self:IsEnabled() and hot or 0)
		end
	end)
	local fs = button.GetFontString and button:GetFontString() or nil
	UIStyle.Pressable(button, fs)
	local handler = function(self, ...)
		if not opts.silent then
			UIStyle.Play("click")
		end
		if onClick then
			onClick(self, ...)
		end
	end
	button:SetScript("OnClick", opts.combat and handler or UIStyle.Guard(handler))
	return button
end

function UIStyle.CreateDropdown(parent, width, opts)
	opts = opts or {}
	local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	dd:SetSize(width, math.max(Size("target"), 28))
	if dd.SetDefaultText and opts.defaultText then
		dd:SetDefaultText(opts.defaultText)
	end
	UIStyle.AttachHoverGlow(dd, opts)
	UIStyle.Interactive(dd, function(self, hot)
		if self.hoverGlow then
			self.hoverGlow:SetMult(self:IsEnabled() and hot or 0)
		end
	end)
	local choices = opts.choices or {}
	local function applyChoice(key)
		if opts.onSelect then
			opts.onSelect(key)
		end
		if dd.GenerateMenu then
			dd:GenerateMenu()
		end
		UIStyle.Play("click")
	end
	if dd.SetupMenu then
		dd:SetupMenu(function(_, rootDescription)
			if opts.tag and rootDescription.SetTag then
				rootDescription:SetTag(opts.tag)
			end
			for _, choice in ipairs(choices) do
				rootDescription:CreateRadio(choice.label, function(v)
					return opts.getSelected and opts.getSelected() == v
				end, function(v)
					applyChoice(v)
				end, choice.key)
			end
		end)
	end
	function dd:SelectKey(key)
		applyChoice(key)
	end
	return dd
end
