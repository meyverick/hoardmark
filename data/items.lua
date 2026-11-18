-- data/items.lua -- shipped item catalog backing the config editor. Content only: every entry is
-- verified against ForeverDB before it ships, and any UI listing it shows the foreverdb.net link.
-- Add entries here; no logic reads a specific id.

local ns = _G.Hoardmark

ns.items = {
	-- Verified 2026-11-14 against ForeverDB build 1.60.1.70938 (https://foreverdb.net).
	{
		id = 19019,
		name = "Thunderfury, Blessed Blade of the Windseeker",
		quality = 5,
		itemLevel = 80,
		requiredLevel = 60,
		classId = 2,
		subclassId = 7,
		inventoryType = 13,
	},
}

ns.ATTRIBUTION_URL = "https://foreverdb.net"

function ns.itemEntry(id)
	for _, entry in ipairs(ns.items) do
		if entry.id == id then
			return entry
		end
	end
	return nil
end
