-- test_votecard_shell.lua -- the native loot-roll strip shell: no title bar, no close control, no
-- Track B window parts, the loot-toast art, a docked IP tab, Escape registration, combat-locked drag.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local shell = ns.cardShell
local frame = shell.build({})

check("native dialog base", frame.template == "DefaultDialogPanelTemplate")
check(
	"no title, close, portrait shell, insets or drag bar",
	frame.title == nil and frame.close == nil and frame.shell == nil and frame.insets == nil and frame.grip == nil
)
check("strip size", frame:GetWidth() == shell.WIDTH and frame:GetHeight() == shell.HEIGHT)
check(
	"strip owns all eight border pieces",
	frame.art.background ~= nil
		and #frame.art.corners == 4
		and #frame.art.edges == 4
		and frame.art.corners.tl ~= nil
		and frame.art.corners.tr ~= nil
		and frame.art.corners.bl ~= nil
		and frame.art.corners.br ~= nil
		and frame.art.edges.top ~= nil
		and frame.art.edges.bottom ~= nil
		and frame.art.edges.left ~= nil
		and frame.art.edges.right ~= nil
)
check(
	"clean background patch without the outline or progress strip",
	shell.BACKGROUND[1] == 0.28222656
		and shell.BACKGROUND[2] == 0.32714844
		and shell.BACKGROUND[3] == 0.30859375
		and shell.BACKGROUND[4] == 0.46875
)
check(
	"art uses the LootToast FileDataID",
	frame.art.corners[1].texture == 609618 and frame.art.background.texture == 609618
)
check("tab is docked and dressed", frame.tab ~= nil and frame.tab.art ~= nil and frame.tab.width == shell.TAB_WIDTH)
check(
	"tab shares the strip border: no left edge or left corners",
	frame.tab.art.edges.left == nil
		and frame.tab.art.corners.tl == nil
		and frame.tab.art.corners.bl == nil
		and #frame.tab.art.corners == 2
		and #frame.tab.art.edges == 3
		and frame.tab.art.edges.top ~= nil
		and frame.tab.art.edges.bottom ~= nil
		and frame.tab.art.edges.right ~= nil
)
check(
	"tab anchor overlap equals the border overhang",
	frame.tab.points[1][1] == "LEFT"
		and frame.tab.points[1][3] == "RIGHT"
		and frame.tab.points[1][4] == -shell.BORDER.overhang
)
check("tab sits behind the strip", frame.tab:GetFrameLevel() < frame:GetFrameLevel() + 1)
-- The strip's right border ends at strip right + overhang (its top-right corner's offset) and its line
-- fades out over the last units; the tab's top and bottom edges start `under` units inside that outer
-- edge, beneath the line, so they meet it as a T with no notch instead of hiding under the whole border.
do
	local B, tab = shell.BORDER, frame.tab
	local borderOuter = frame.art.corners.tr.points[1][4]
	local tabLeft = tab.points[1][4]
	local top, bottom = tab.art.edges.top.points[1], tab.art.edges.bottom.points[1]
	check("strip border outer edge is one overhang out", borderOuter == B.overhang)
	check(
		"tab top edge starts at the strip border's outer edge",
		top[1] == "TOPLEFT" and top[2] == tab and top[3] == "TOPLEFT" and tabLeft + top[4] == borderOuter - B.under
	)
	check(
		"tab bottom edge starts at the strip border's outer edge",
		bottom[1] == "TOPLEFT" and bottom[3] == "BOTTOMLEFT" and tabLeft + bottom[4] == borderOuter - B.under
	)
	-- Backgrounds reach under their own border line on every bordered side; the tab's starts where the
	-- strip's ends, under the strip's line, so the two translucent patches never stack.
	local stripTL, stripBR = frame.art.background.points[1], frame.art.background.points[2]
	check(
		"strip background reaches under its border line",
		stripTL[4] == -B.under and stripTL[5] == B.under and stripBR[4] == B.under and stripBR[5] == -B.under
	)
	local tabTL, tabBR = tab.art.background.points[1], tab.art.background.points[2]
	check("tab background starts where the strip's ends", tabLeft + tabTL[4] == stripBR[4])
	check(
		"tab background reaches under its own top, right and bottom lines",
		tabTL[5] == B.under and tabBR[4] == B.under and tabBR[5] == -B.under
	)
	check("backing matches the background", tab.art.backing.points[1][4] == tabTL[4])
end
check("content parent exists", frame.content ~= nil)
local escaped = false
for _, name in ipairs(_G.UISpecialFrames) do
	escaped = escaped or name == shell.NAME
end
check("registered for Escape", escaped)

-- Drag is the strip's own body and refused in combat.
frame.moves = 0
frame.StartMoving = function(self)
	self.moves = self.moves + 1
end
S.combat = true
frame.scripts.OnDragStart(frame)
check("combat blocks drag start", frame.moves == 0)
S.combat = false
frame.scripts.OnDragStart(frame)
check("out of combat the body drags", frame.moves == 1)
frame.scripts.OnDragStop(frame)

check("focus glow starts off and SetFocused exists", frame.glow ~= nil and type(frame.SetFocused) == "function")

-- The legend plate docks on the strip's bottom border: left, right and bottom sides only, every
-- edge piece spans a real width, and the background is stacked twice so it is not translucent.
do
	local plate = shell.dockLegend(frame)
	local B = shell.BORDER
	check("plate draws left, right and bottom only", plate.art.edges.top == nil and plate.art.edges.left ~= nil)
	check("plate has both bottom corners", plate.art.corners.bl ~= nil and plate.art.corners.br ~= nil)
	check("plate has no top corners", plate.art.corners.tl == nil and plate.art.corners.tr == nil)
	check("plate right edge keeps a corner-wide span", plate.art.edges.right.points[1][4] == B.overhang - B.cap)
	check("plate tucks under the strip border", plate.points[1][5] == B.cap - B.overhang)
	check("background is stacked for opacity", plate.art.backing ~= nil and frame.art.backing ~= nil)
	check("legend depth clears the plate border", shell.legendDepth() > shell.LEGEND_ROOM)
	-- The plate's sides meet the strip's rounded bottom corners, so they run up under them from the
	-- plate's top; the plate's background starts where the strip's ends.
	local plateTop = plate.points[1][5]
	check(
		"plate sides run up under the strip's bottom corners",
		plate.art.edges.left.points[1][5] == 0 and plate.art.edges.right.points[1][5] == 0
	)
	check(
		"plate background starts where the strip's ends",
		plateTop + plate.art.background.points[1][5] == frame.art.background.points[2][5]
	)
	-- Every piece of the strip, the tab and the plate renders unsnapped, as Blizzard's NineSlice does.
	local function unsnapped(art)
		local pieces = { art.background, art.backing }
		for _, list in ipairs({ art.corners, art.edges }) do
			for _, texture in ipairs(list) do
				pieces[#pieces + 1] = texture
			end
		end
		for _, texture in ipairs(pieces) do
			if texture.snap ~= false or texture.bias ~= 0 then
				return false
			end
		end
		return #pieces >= 2
	end
	check("strip pieces render unsnapped", unsnapped(frame.art))
	check("tab pieces render unsnapped", unsnapped(frame.tab.art))
	check("plate pieces render unsnapped", unsnapped(plate.art))
end

print = S.realPrint
io.write("test_votecard_shell ok\n")
