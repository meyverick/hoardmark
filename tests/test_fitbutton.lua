-- test_fitbutton.lua -- FitButton: width follows the label between a floor and a ceiling, the
-- ceiling shrinks the font, and the label font follows the enabled state through repeated fits.
local S = assert(loadfile("tests/stub.lua"))()
local ns = S.load("core.lua", "style.lua", "button_fit.lua")
local U = ns.UIStyle

-- Width follows the label between a floor and a ceiling; the ceiling shrinks the font.
do
	local function fake(text)
		local label = { text = text, font = "base" }
		function label:GetStringWidth()
			return #self.text * (self.font == "base" and 6 or 4)
		end
		function label:SetFontObject(font)
			self.font = font == U.ROLES.small and "small" or "base"
		end
		return {
			label = label,
			SetWidth = function(self, w)
				self.width = w
			end,
		}
	end
	local pad = U.BUTTON_PAD
	local short = fake("Start")
	assert(U.FitButton(short, 124, 220) == 124 and short.width == 124, "short label keeps the floor")
	local mid = fake("Start Queue (12)")
	assert(U.FitButton(mid, 124, 220) == 16 * 6 + 2 * pad and mid.width == 144, "label plus padding sets the width")
	local long = fake(("x"):rep(60))
	assert(U.FitButton(long, 124, 220) == 220 and long.label.font == "small", "ceiling caps and shrinks the font")
	long.label.text = "Start"
	assert(U.FitButton(long, 124, 220) == 124 and long.label.font == "base", "shorter label restores floor and font")
end

-- State fonts: disabled actions keep the disabled colour through repeats, even on a client that
-- applies the state font only when the enabled state changes.
do
	_G.GameFontDisable, _G.GameFontDisableSmall = "disable", "disableSmall"
	local function stateful(t, normal)
		local label = { text = t, font = normal }
		function label:GetStringWidth()
			return #self.text * ((self.font == U.ROLES.small or self.font == "disableSmall") and 4 or 6)
		end
		function label:SetFontObject(f)
			self.font = f
		end
		function label:SetText(s)
			self.text = s
		end
		function label:ClearAllPoints() end
		function label:SetPoint() end
		local b = { label = label, normalFont = normal, enabled = true }
		function b:IsEnabled()
			return self.enabled
		end
		function b:SetEnabled(v)
			local now = v ~= false
			if self.enabled ~= now then
				self.enabled = now
				self.label:SetFontObject(now and self.normalFont or "disable")
			end
		end
		function b:SetText(s)
			self.label.text = s
		end
		function b:SetWidth(w)
			self.width = w
		end
		return b
	end
	local function repeats(b, t)
		for _ = 1, 10 do
			U.SetButtonText(b, t)
			U.FitButton(b, 124, 220)
			b:SetEnabled(false)
		end
	end
	local gold = stateful("Start", "normalGold")
	gold:SetEnabled(false)
	repeats(gold, "Start")
	assert(gold.label.font == "disable", "disabled gold keeps the disabled font through repeats")
	gold:SetEnabled(true)
	U.FitButton(gold, 124, 220)
	assert(gold.label.font == "normalGold", "enabling returns the normal font")
	gold.label.text = ("x"):rep(60)
	gold:SetEnabled(false)
	U.FitButton(gold, 124, 220)
	assert(gold.label.font == "disableSmall", "ceiling uses the disabled small variant")
	gold:SetEnabled(true)
	U.FitButton(gold, 124, 220)
	assert(gold.label.font == U.ROLES.small, "ceiling uses the small variant when enabled")
	local plain = stateful("Act", "normalPlain")
	plain:SetEnabled(false)
	repeats(plain, "Act")
	assert(plain.label.font == "disable", "plain buttons behave the same")
	_G.GameFontDisable, _G.GameFontDisableSmall = nil, nil
end

S.realPrint("test_fitbutton ok")
