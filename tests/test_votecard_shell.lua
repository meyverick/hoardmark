-- test_votecard_shell.lua -- FlareUI dark chamfered bronze live vote card overlay (560 wide,
-- no ticket dock or divider), combat mute, drag positioning, and Escape/PadNav support.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local shell = ns.cardShell
local frame = shell.build({})

check("overlay is 560 wide", shell.WIDTH == 560 and frame:GetWidth() == 560)
check(
	"no title, close, ticket dock, divider, or external docked legend",
	frame.title == nil
		and frame.close == nil
		and frame.shell == nil
		and frame.legendPlate == nil
		and frame.tab == nil
		and frame.divider == nil
		and frame.costNum == nil
)
check("content exists covering the whole card", frame.content ~= nil)
check("high strata for peripheral overlay", frame:GetFrameStrata() == "HIGH")
check(
	"default anchor is top right growing downward",
	shell.DEFAULT_POS.point == "TOPRIGHT" and frame.default.point == "TOPRIGHT"
)

frame:Show()
S.combat = true
S.fire("PLAYER_REGEN_DISABLED")
check("combat mutes vote card to 0.25 alpha", math.abs(frame:GetAlpha() - 0.25) < 0.05)
S.combat = false
S.fire("PLAYER_REGEN_ENABLED")
check("leaving combat restores resting alpha", frame:GetAlpha() > 0.85)

-- Reload restore (proven headlessly; wow-ui-sim does not keep SavedVariables across reload):
-- preset positions.card in HoardmarkDB after fullLoad (which wipes it) and before ADDON_LOADED,
-- then the rebuilt card must reopen at the saved anchor, not DEFAULT_POS.
do
	local ns2 = S.fullLoad()
	_G.HoardmarkDB = {
		settings = { positions = { card = { point = "TOPRIGHT", x = -120, y = -420 } } },
	}
	S.login()
	local save = ns2.settings.windowSave("card")
	check("saved card anchor survives into windowSave", save.point == "TOPRIGHT" and save.x == -120 and save.y == -420)
	local frame2 = ns2.cardShell.build(save)
	frame2:Show()
	local point, _, _, x, y = frame2:GetPoint()
	check("card reopened at the saved drag anchor after reload", point == "TOPRIGHT" and x == -120 and y == -420)
end

io.write("test_votecard_shell ok\n")
