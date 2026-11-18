-- Hoardmark bot: votes Need on every draw, then leaves the group during the second draw so
-- the Master Looter must cancel unsealed, re-queue at head, and restart.
local sim = ...

local draws = 0
sim.on("CHAT_MSG_ADDON", function(prefix, message)
	if prefix ~= "Hoardmark" then
		return
	end
	if message:find("HDM1|START|", 1, true) and sim.shown("HoardmarkVoteCard") then
		draws = draws + 1
		sim.wait(1)
		sim.click("HoardmarkVoteCard.content.need")
		if draws >= 2 then
			sim.wait(1)
			sim.leave()
		end
	end
end)
