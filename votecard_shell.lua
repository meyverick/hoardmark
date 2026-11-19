-- votecard_shell.lua -- the vote strip's native loot-roll shell: a DefaultDialogPanelTemplate frame
-- dressed with the client's own LootToast background and border art (no title bar, no close button,
-- no veil), a docked Tickets tab, and the same scale, drag, presence and Escape wiring every window gets.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local shell = {
	NAME = "HoardmarkVoteCard",
	WIDTH = 340,
	HEIGHT = 108,
	-- The docked Tickets tab protrudes 63 units past the right edge (72 width minus the 9-unit
	-- shared-border overlap), so the strip rests that much further in.
	DEFAULT_POS = { point = "TOPRIGHT", x = -102, y = -172 },
	TAB_WIDTH = 72,
	TAB_HEIGHT = 76,
	-- The legend plate shares the strip's bottom border like the tab shares the right one: its
	-- background starts PLATE_TUCK under the strip border and LEGEND_ROOM stays visible below it.
	LEGEND_ROOM = 28,
	PLATE_TUCK = 12,
	-- Clean patch 289,79,335,120 texels (fractions 0.28222656, 0.32714844, 0.30859375, 0.46875):
	-- dark leather left of the inner outline, above the light progress strip (spike 1.1). The patch is
	-- about 87 percent opaque, so dress() stacks it twice (about 98 percent) and text never sits on a
	-- surface that shows the world through. Rejected: current 289,79,566,146 (rounded inner outline,
	-- light strip, transparent edges) and the 300,160,548,238 panel top-left (inner outline).
	-- Interface\LootFrame\LootToast, a 1024x256 sheet; the simulator resolves FileDataIDs, not paths.
	TEXTURE = 609618,
	BACKGROUND = { 0.28222656, 0.32714844, 0.30859375, 0.46875 },
	-- The native border region in texels (x 1..287, y 112..188), cut as four corners and four edges.
	-- Its line runs from `line` to `overhang` units outside the frame with nothing drawn inside that,
	-- so the background reaches `under` units out on every bordered side and no world shows between.
	BORDER = { x0 = 1, x1 = 287, y0 = 112, y1 = 188, cap = 12, overhang = 9, line = 2, under = 3 },
}
ns.cardShell = shell

-- The dock's visible body runs from the strip border's outer edge (2 * overhang into the tab) to
-- where the tab's own right line starts (`line` units past the tab's right edge).
do
	local B = shell.BORDER
	local left, right = 2 * B.overhang, shell.TAB_WIDTH + B.line
	shell.TAB_BODY_WIDTH = right - left
	shell.TAB_BODY_CENTER = (left + right - shell.TAB_WIDTH) / 2
end

local SHEET_W, SHEET_H = 1024, 256

-- Every piece renders unsnapped, as Blizzard's NineSlice does, so corners and edges never part by a
-- pixel at fractional UI scales.
local function piece(frame, l, r, t, b)
	local texture = UIStyle.NoSnap(frame:CreateTexture(nil, "BORDER"))
	texture:SetTexture(shell.TEXTURE)
	texture:SetTexCoord(l / SHEET_W, r / SHEET_W, t / SHEET_H, b / SHEET_H)
	return texture
end

-- box: the TOPLEFT x, y and BOTTOMRIGHT x, y offsets of the background from the frame's corners.
local function backing(frame, sub, box)
	local texture = UIStyle.NoSnap(frame:CreateTexture(nil, "BACKGROUND", nil, sub))
	texture:SetTexture(shell.TEXTURE)
	local uv = shell.BACKGROUND
	texture:SetTexCoord(uv[1], uv[2], uv[3], uv[4])
	texture:SetPoint("TOPLEFT", frame, "TOPLEFT", box[1], box[2])
	texture:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", box[3], box[4])
	return texture
end

-- The loot-toast look on any frame: stretched background plus the nine-slice border.
-- opts.sides lists the drawn edges (default all four); only listed edges are drawn and only
-- the corners where two listed edges meet are drawn. A frame docked under a neighbour's border
-- says where its edges and background begin on its side-less side: opts.leftInset moves the start
-- of a side-less left's top and bottom edges right, opts.topInset moves the start of a side-less
-- top's left and right edges down, and opts.backInset moves the background's start in from the
-- side-less side, so it begins where the neighbour's background ends and the two never stack.
function shell.dress(frame, opts)
	opts = opts or {}
	local sides = { top = true, right = true, bottom = true, left = true }
	if opts.sides then
		sides = {}
		for _, name in ipairs(opts.sides) do
			sides[name] = true
		end
	end
	local B = shell.BORDER
	local c, o, u = B.cap, B.overhang, B.under
	local leftInset, topInset, backInset = opts.leftInset or 0, opts.topInset or 0, opts.backInset or 0
	local box = {
		sides.left and -u or backInset,
		sides.top and u or -backInset,
		sides.right and u or 0,
		sides.bottom and -u or 0,
	}
	local bg = backing(frame, 0, box)
	local under = backing(frame, -1, box)
	local tl, tr, bl, br
	if sides.top and sides.left then
		tl = piece(frame, B.x0, B.x0 + c, B.y0, B.y0 + c)
		tl:SetSize(c, c)
		tl:SetPoint("TOPLEFT", frame, "TOPLEFT", -o, o)
	end
	if sides.top and sides.right then
		tr = piece(frame, B.x1 - c, B.x1, B.y0, B.y0 + c)
		tr:SetSize(c, c)
		tr:SetPoint("TOPRIGHT", frame, "TOPRIGHT", o, o)
	end
	if sides.bottom and sides.left then
		bl = piece(frame, B.x0, B.x0 + c, B.y1 - c, B.y1)
		bl:SetSize(c, c)
		bl:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -o, -o)
	end
	if sides.bottom and sides.right then
		br = piece(frame, B.x1 - c, B.x1, B.y1 - c, B.y1)
		br:SetSize(c, c)
		br:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", o, -o)
	end
	local top, bottom, left, right
	if sides.top then
		top = piece(frame, B.x0 + c, B.x1 - c, B.y0, B.y0 + c)
		if tl then
			top:SetPoint("TOPLEFT", tl, "TOPRIGHT")
		else
			top:SetPoint("TOPLEFT", frame, "TOPLEFT", leftInset, o)
		end
		if tr then
			top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
		else
			top:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 0, o - c)
		end
	end
	if sides.bottom then
		bottom = piece(frame, B.x0 + c, B.x1 - c, B.y1 - c, B.y1)
		if bl then
			bottom:SetPoint("TOPLEFT", bl, "TOPRIGHT")
		else
			bottom:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", leftInset, -(o - c))
		end
		if br then
			bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
		else
			bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, -o)
		end
	end
	if sides.left then
		left = piece(frame, B.x0, B.x0 + c, B.y0 + c, B.y1 - c)
		if tl then
			left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
		else
			left:SetPoint("TOPLEFT", frame, "TOPLEFT", -o, -topInset)
		end
		if bl then
			left:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
		else
			left:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", c - o, 0)
		end
	end
	if sides.right then
		right = piece(frame, B.x1 - c, B.x1, B.y0 + c, B.y1 - c)
		if tr then
			right:SetPoint("TOPLEFT", tr, "BOTTOMLEFT")
		else
			right:SetPoint("TOPLEFT", frame, "TOPRIGHT", o - c, -topInset)
		end
		if br then
			right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
		else
			right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", o - c, 0)
		end
	end
	local corners, edges = {}, {}
	if tl then
		corners[#corners + 1], corners.tl = tl, tl
	end
	if tr then
		corners[#corners + 1], corners.tr = tr, tr
	end
	if bl then
		corners[#corners + 1], corners.bl = bl, bl
	end
	if br then
		corners[#corners + 1], corners.br = br, br
	end
	if top then
		edges[#edges + 1], edges.top = top, top
	end
	if bottom then
		edges[#edges + 1], edges.bottom = bottom, bottom
	end
	if left then
		edges[#edges + 1], edges.left = left, left
	end
	if right then
		edges[#edges + 1], edges.right = right, right
	end
	frame.art = { background = bg, backing = under, corners = corners, edges = edges }
	return frame
end

local function buildTab(frame)
	local tab = CreateFrame("Frame", nil, frame)
	tab:SetSize(shell.TAB_WIDTH, shell.TAB_HEIGHT)
	tab:SetPoint("LEFT", frame, "RIGHT", -shell.BORDER.overhang, 0)
	tab:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
	-- The strip's right border ends 2 * overhang into the tab and its line fades over the last units:
	-- the tab's edges start `under` inside that, beneath the line, so they meet it as a T with no
	-- notch. The strip's background ends overhang + under into the tab, where the tab's begins.
	local B = shell.BORDER
	shell.dress(tab, {
		sides = { "top", "right", "bottom" },
		leftInset = 2 * B.overhang - B.under,
		backInset = B.overhang + B.under,
	})
	frame.tab = tab
end

-- Distance from the strip's bottom edge to the lowest legend pixel, border included.
function shell.legendDepth()
	local B = shell.BORDER
	return shell.LEGEND_ROOM + shell.PLATE_TUCK - (B.cap - B.overhang) + B.overhang
end

-- The legend and its plate: the plate tucks under the strip's bottom border and draws only its left,
-- right and bottom sides, so one border runs between strip and plate.
function shell.dockLegend(frame)
	local plate = CreateFrame("Frame", nil, frame)
	plate:SetSize(shell.WIDTH, shell.LEGEND_ROOM + shell.PLATE_TUCK)
	plate:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, shell.BORDER.cap - shell.BORDER.overhang)
	plate:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
	-- The plate's sides meet the strip's rounded bottom corners, so they run up under them from the
	-- plate's top and fill the corners' rounded outer edge with a straight line. Its top sits
	-- cap - overhang above the strip's bottom edge; the strip's background ends `under` below that
	-- edge, where the plate's begins.
	local B = shell.BORDER
	shell.dress(plate, { sides = { "left", "right", "bottom" }, backInset = B.cap - B.overhang + B.under })
	frame.legendPlate = plate
	frame.legend = UIStyle.CreateLegend(plate)
	frame.legend:SetPoint("TOPLEFT", plate, "TOPLEFT", 0, -(shell.PLATE_TUCK + 2))
	frame.legend:SetPoint("BOTTOMRIGHT", plate, "BOTTOMRIGHT", 0, 2)
	return plate
end

-- Build the frame once: native dialog base, art, tab, scale, drag, presence, Escape and focus glow.
function shell.build(save)
	local frame = CreateFrame("Frame", shell.NAME, UIParent, "DefaultDialogPanelTemplate")
	frame.save, frame.default, frame.track = save or {}, shell.DEFAULT_POS, "B"
	frame:SetSize(shell.WIDTH, shell.HEIGHT)
	frame:SetFrameStrata("HIGH")
	shell.dress(frame)
	buildTab(frame)
	frame.content = CreateFrame("Frame", nil, frame)
	frame.content:SetAllPoints(frame)
	frame.content:SetFrameLevel(frame:GetFrameLevel() + 2)
	frame.glow = UIStyle.BackSheet(frame, "glow.tga", "accent", UIStyle.DRAWN.windowGlow, 24, -8, "ADD")
	frame.glow:SetMult(0)
	function frame:SetFocused(focused)
		local from, to = focused and 0 or 1, focused and 1 or 0
		UIStyle.TweenValue(self, "glow", from, to, UIStyle.MOTION.hoverIn, function(mult)
			self.glow:SetMult(mult)
		end)
	end
	local protrusion = shell.TAB_WIDTH - shell.BORDER.overhang
	local width = shell.WIDTH + protrusion
	UIStyle.FitToScreen(frame, width, shell.HEIGHT + shell.legendDepth() - shell.DEFAULT_POS.y, frame.save)
	UIStyle.ClampSideTabs(frame, protrusion)
	UIStyle.MakeMovable(frame, frame, frame.save, shell.DEFAULT_POS)
	UIStyle.Present(frame)
	UIStyle.ToggleEscape(shell.NAME)
	return frame
end
