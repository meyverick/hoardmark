-- test_standings_toolbar.lua -- left-chained Verify/Sync/sort toolbar inside the left pane.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local function client(host)
	local ns = S.fullLoad()
	S.setGroup({ "Alice" })
	S.lootMethod = host and { 2, 0, nil } or { 2, 1, nil }
	S.login()
	return ns
end

-- Host: Verify starts the row, each control chains +6, the row ends inside the wrap.
local ns = client(true)
ns.tool.open("standings")
local page = ns.standingsView.page
local wrap = page.tableWrap
local function point(control)
	local pt, rel, relPt, x, y = control:GetPoint(1)
	return pt, rel, relPt, x, y
end
local pt, rel, _, x = point(page.verifyBtn)
check("Verify starts the header row", pt == "TOPLEFT" and rel == wrap and x == 0)
local _, relSync, _, xSync = point(page.syncBtn)
check("Sync chains off Verify", relSync == page.verifyBtn and xSync == 6)
local _, relCol, _, xCol = point(page.sortColDrop)
check("sort column chains off Sync", relCol == page.syncBtn and xCol == 6)
local _, relDir, _, xDir = point(page.sortDirDrop)
check("sort direction chains off the column", relDir == page.sortColDrop and xDir == 6)
local right = 60 + 6 + 52 + 6 + 112 + 6 + 108
check("toolbar fits the model wrap", right == 350 and right <= 365)
local _, _, _, hx = page.header:GetPoint(1)
check("toolbar left equals header left", hx == 0 and x == hx)
-- Host keeps the old top stack: status below the full toolbar row, header at -50.
local hpt, hprel, _, hpx, hpy = point(page.count)
check("host status sits below the toolbar row", hpt == "TOPLEFT" and hprel == wrap and hpx == 2 and hpy == -32)
local _, _, _, ohx, ohy = page.header:GetPoint(1)
check("host header keeps its offset", ohx == 0 and ohy == -50)
local _, _, _, hlx, hly = page.list:GetPoint(1)
check("host list keeps its offset", hlx == 0 and hly == -(52 + 28))

-- A grown window keeps the chain: the resize reflow re-anchors the same row.
ns.tool.window:SetSize(900, 600)
ns.standingsView.onResize()
local gpt, grel, _, gx = point(page.verifyBtn)
check("grown window keeps Verify at the header's left", gpt == "TOPLEFT" and grel == wrap and gx == 0)
local _, grelSync = point(page.syncBtn)
local _, grelCol = point(page.sortColDrop)
local _, grelDir = point(page.sortDirDrop)
check(
	"grown window keeps the whole chain",
	grelSync == page.verifyBtn and grelCol == page.syncBtn and grelDir == page.sortColDrop
)

-- Peer: sort controls sit top-right above the sortable columns while host controls hide.
local peer = client(false)
peer.tool.open("standings")
local ppage = peer.standingsView.page
check("peer hides host controls", ppage.syncBtn:IsShown() == false and ppage.verifyBtn:IsShown() == false)
local pdt, pdrel, _, pdx = ppage.sortDirDrop:GetPoint(1)
check("peer direction ends the row", pdt == "TOPRIGHT" and pdrel == ppage.tableWrap and pdx == 0)
local _, pcrel, _, pcx = ppage.sortColDrop:GetPoint(1)
check("peer column sits left of the direction", pcrel == ppage.sortDirDrop and pcx == -6)
-- The longest option ("iLvl: current", 13 chars at 6 units) needs 78 units;
-- the 112-wide dropdown leaves 34 for the template inset and arrow.
check("peer column fits the longest option", ppage.sortColDrop:GetWidth() == 112)
check("peer direction fits its longest option", ppage.sortDirDrop:GetWidth() == 108 and #"Descending" * 6 <= 108 - 34)
-- Label justification is native: WowStyle1DropdownTemplate declares justifyH="LEFT"
-- on its Text font string, so the engine sets no competing justification.
check("peer dropdowns keep native left alignment", ppage.sortColDrop.justifyH == nil)
check("host dropdowns keep native left alignment", page.sortColDrop.justifyH == nil)
-- One compact top row in peer view: the status line shares the 28-unit dropdown
-- row's center (-14), and the header sits directly below it instead of a full row down.
local cpt, crel, crp, ccx, ccy = point(ppage.count)
check(
	"status line shares the dropdown row",
	cpt == "LEFT" and crel == ppage.tableWrap and crp == "TOPLEFT" and ccx == 2 and ccy == -14
)
local _, _, _, hhx, hhy = ppage.header:GetPoint(1)
check("header sits below the shared row", hhx == 0 and hhy == -34)
local _, _, _, plx, ply = ppage.list:GetPoint(1)
check("peer list sits below the header", plx == 0 and ply == -(36 + 28))

S.realPrint("test_standings_toolbar ok")
