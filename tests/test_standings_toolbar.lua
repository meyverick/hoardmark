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
local right = 60 + 6 + 52 + 6 + 92 + 6 + 108
check("toolbar fits the model wrap", right == 330 and right <= 365)
local _, _, _, hx = page.header:GetPoint(1)
check("toolbar left equals header left", hx == 0 and x == hx)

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

-- Peer: sort controls keep the left position while host controls hide.
local peer = client(false)
peer.tool.open("standings")
local ppage = peer.standingsView.page
check("peer hides host controls", ppage.syncBtn:IsShown() == false and ppage.verifyBtn:IsShown() == false)
local ppt, prel = ppage.sortColDrop:GetPoint(1)
check("peer column starts the row", ppt == "TOPLEFT" and prel == ppage.tableWrap)
local _, prelDir = ppage.sortDirDrop:GetPoint(1)
check("peer direction chains off the column", prelDir == ppage.sortColDrop)

S.realPrint("test_standings_toolbar ok")
