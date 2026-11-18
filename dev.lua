-- dev.lua -- development-only host override. Not product behaviour: it lets the owner host
-- draws in a group where the client's Master Looter is someone else. Presence of this file plus
-- its .toc line is the switch. Delete both before release (task 7.4); authority then returns to
-- the loot method with no logic change, because group.lua only reads the injected
-- `ns.hostOverride` and never this file.

local ns = _G.Hoardmark

local dev = {
	-- Empty means off, so a copied private build cannot host draws for anyone else.
	owner = _G.HoardmarkSim and "" or "Meyverick",
}
ns.dev = dev

local function bare(name)
	return ((name or ""):match("^[^-]+") or ""):lower()
end

function dev.isOwner(name)
	if type(name) ~= "string" or dev.owner == "" then
		return false
	end
	return bare(name) == bare(dev.owner)
end

-- Inject into the group layer; the layer never imports this file by name.
ns.hostOverride = {
	enabled = function()
		return dev.owner ~= ""
	end,
	isOwner = dev.isOwner,
}
