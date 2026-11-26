-- test_votecard_shell.lua -- FlareUI dark chamfered bronze vote overlay (416x114) with
-- integrated right Tickets column, combat mute, drag positioning, and Escape/PadNav support.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local shell = ns.cardShell
local frame = shell.build({})

check("overlay size is 416x114", frame:GetWidth() == 416 and frame:GetHeight() == 114)
check(
	"no title, close, portrait shell, or external docked legend",
	frame.title == nil and frame.close == nil and frame.shell == nil and frame.legendPlate == nil
)
check(
	"content and integrated right Tickets column exist",
	frame.content ~= nil and frame.tab ~= nil and frame.divider ~= nil
)
check("high strata for peripheral overlay", frame:GetFrameStrata() == "HIGH")

frame:Show()
S.combat = true
S.fire("PLAYER_REGEN_DISABLED")
check("combat mutes vote overlay to 0.25 alpha", math.abs(frame:GetAlpha() - 0.25) < 0.05)
S.combat = false
S.fire("PLAYER_REGEN_ENABLED")
check("leaving combat restores resting alpha", frame:GetAlpha() > 0.85)

io.write("test_votecard_shell ok\n")
