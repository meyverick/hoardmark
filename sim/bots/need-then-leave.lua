-- Hoardmark bot: votes Need on every draw, then leaves the group during the second draw so
-- the host prunes him mid-draw and the raiders still online seal it without him.
local sim = ...

local draws = 0
sim.on("CHAT_MSG_ADDON", function(prefix, message)
	if prefix ~= "Hoardmark" then
		return
	end
	if message:find("HDM2|START|", 1, true) then
		draws = draws + 1
		sim.wait(1)
		if sim.shown("HoardmarkVoteCard") then
			sim.click("HoardmarkVoteCard.content.need")
		end
		if draws >= 2 then
			sim.wait(1)
			sim.leave()
		end
	end
end)
