-- cost.lua -- /simcost <n> prices every item staged after it at n IP; /simcost alone restores the
-- formula. Simulator item fixtures carry no item level or slot, so the formula prices them all in
-- single digits, and the strip's IP dock needs a long cost to prove it fits.

local shim = _G.HoardmarkSim

_G.SLASH_SIMCOST1 = "/simcost"
SlashCmdList["SIMCOST"] = function(input)
	local cost = _G.Hoardmark and _G.Hoardmark.cost
	if not cost then
		return
	end
	shim.formula = shim.formula or cost.resolve
	local fixed = tonumber(string.match(input or "", "%d+"))
	cost.resolve = fixed and function()
		return fixed
	end or shim.formula
end
