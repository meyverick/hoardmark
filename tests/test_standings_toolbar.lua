-- test_standings_toolbar.lua -- left-chained Verify/sort toolbar inside the left pane (no Sync).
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
check("no Sync control exists", page.syncBtn == nil)
local _, relCol, _, xCol = point(page.sortColDrop)
check("sort column chains off Verify", relCol == page.verifyBtn and xCol == 6)
local _, relDir, _, xDir = point(page.sortDirDrop)
check("sort direction chains off the column", relDir == page.sortColDrop and xDir == 6)
local right = 60 + 6 + 112 + 6 + 108
-- Host-minimum left pane is 593u wide (1100x540, 0.665 split); its wrap is 577u.
check("toolbar fits the host-minimum wrap", right == 292 and right <= 577)
local _, _, _, hx = page.header:GetPoint(1)
check("toolbar left equals header left", hx == 0 and x == hx)
-- Host keeps the old top stack: status below the full toolbar row, header at -50.
local hpt, hprel, _, hpx, hpy = point(page.count)
check("host status sits below the toolbar row", hpt == "TOPLEFT" and hprel == wrap and hpx == 2 and hpy == -32)
local _, _, _, ohx, ohy = page.header:GetPoint(1)
check("host header keeps its offset", ohx == 0 and ohy == -50)
local _, _, _, hlx, hly = page.list:GetPoint(1)
check("host list keeps its offset", hlx == 0 and hly == -(52 + 22))

-- A grown window keeps the chain: the resize reflow re-anchors the same row.
ns.tool.window:SetSize(1200, 600)
ns.standingsView.onResize()
local gpt, grel, _, gx = point(page.verifyBtn)
check("grown window keeps Verify at the header's left", gpt == "TOPLEFT" and grel == wrap and gx == 0)
local _, grelCol = point(page.sortColDrop)
local _, grelDir = point(page.sortDirDrop)
check("grown window keeps the whole chain", grelCol == page.verifyBtn and grelDir == page.sortColDrop)

-- Peer: sort controls sit top-right above the sortable columns while host controls hide.
local peer = client(false)
peer.tool.open("standings")
local ppage = peer.standingsView.page
check("peer hides host controls", ppage.syncBtn == nil and ppage.verifyBtn:IsShown() == false)
local pdt, pdrel, _, pdx = ppage.sortDirDrop:GetPoint(1)
check("peer direction ends the row", pdt == "TOPRIGHT" and pdrel == ppage.tableWrap and pdx == 0)
local _, pcrel, _, pcx = ppage.sortColDrop:GetPoint(1)
check("peer column sits left of the direction", pcrel == ppage.sortDirDrop and pcx == -6)
-- The longest column option ("Need"/"iLvl"/"Name") needs 24 units;
-- the 112-wide dropdown leaves room for the template inset and arrow.
check("peer column fits the longest option", ppage.sortColDrop:GetWidth() == 112)
check("peer direction fits its longest option", ppage.sortDirDrop:GetWidth() == 108 and #"Descending" * 6 <= 108 - 34)
-- Sort labels left-align with rhythm padding in toolbar.build (chevron kept right).
check(
	"sort labels left-align",
	ppage.sortColDrop.Text:GetJustifyH() == "LEFT"
		and ppage.sortDirDrop.Text:GetJustifyH() == "LEFT"
		and page.sortColDrop.Text:GetJustifyH() == "LEFT"
)
local tpt, trel, _, tx = ppage.sortColDrop.Text:GetPoint(1)
check("sort label padded from the left edge", tpt == "LEFT" and trel == ppage.sortColDrop and tx == 8)
-- check: sort_choices_exact
-- The sort choices are exactly Need, iLvl, Name, for a Master Looter and for a peer alike.
do
	local function labels(drop)
		drop:GenerateMenu()
		local out = {}
		for _, box in ipairs(drop._menu.boxes or {}) do
			out[#out + 1] = box.label
		end
		return out
	end
	local function exact(list)
		return #list == 3 and list[1] == "Need" and list[2] == "iLvl" and list[3] == "Name"
	end
	check(
		"sort_choices_exact: choices are exactly Need, iLvl, Name for host and peer",
		exact(labels(page.sortColDrop)) and exact(labels(ppage.sortColDrop))
	)
end
-- One compact top row in peer view: the status line shares the 22-unit dropdown
-- row's center (-11), and the header sits directly below it instead of a full row down.
-- check: peer_status_centred_on_dropdown_row
local cpt, crel, crp, ccx, ccy = point(ppage.count)
check(
	"peer_status_centred_on_dropdown_row: status line centred on the real dropdown row",
	cpt == "LEFT"
		and crel == ppage.tableWrap
		and crp == "TOPLEFT"
		and ccx == 2
		and ccy == -(ns.UIStyle.Size("target") / 2)
)
local _, _, _, hhx, hhy = ppage.header:GetPoint(1)
check("header sits below the shared row", hhx == 0 and hhy == -34)
local _, _, _, plx, ply = ppage.list:GetPoint(1)
check("peer list sits below the header", plx == 0 and ply == -(36 + 22))

-- check: combat_blocks_verify
-- Combat blocks Verify: no version pull is transmitted and the refusal is named.
do
	local verifyCalls = 0
	local origVerify = ns.ilvl.requestVerify
	ns.ilvl.requestVerify = function()
		verifyCalls = verifyCalls + 1
		return true
	end
	S.combat = true
	-- Combat muting disables the plate; re-enable so the activation attempt
	-- reaches the handler, whose own Locked() guard must refuse it.
	page.verifyBtn:SetEnabled(true)
	local chatBefore = #S.chat
	page.verifyBtn:Click()
	S.combat = false
	local refusal = false
	for i = chatBefore + 1, #S.chat do
		if S.chat[i]:find("not available in combat", 1, true) then
			refusal = true
		end
	end
	check("combat_blocks_verify: combat transmits no Verify pull", verifyCalls == 0)
	check("combat_blocks_verify: refusal is named", refusal)
	page.verifyBtn:Click()
	check("combat_blocks_verify: out of combat Verify pulls again", verifyCalls == 1)
	ns.ilvl.requestVerify = origVerify
end

-- check: verify_refreshes_badges
-- Verify re-requests versions and the standings rows refresh their outdated badges.
do
	S.addonVersion = "0.3.1"
	S.lootMethod = { 2, 0, nil } -- back to the host client this page was built for
	ns.ilvl.entries["Alice-Realm"] = { version = "0.1.0" }
	local sentBefore = #S.sent
	page.verifyBtn:Click()
	S.advance(2) -- drain the tx queue so REQVER reaches the wire stub
	local sentVerify = false
	for i = sentBefore + 1, #S.sent do
		if tostring(S.sent[i].text or ""):find("REQVER", 1, true) then
			sentVerify = true
		end
	end
	local alice
	for _, item in ipairs(ns.standingsView.items()) do
		if item.name == "Alice-Realm" then
			alice = item
		end
	end
	check(
		"verify_refreshes_badges: versions re-requested and outdated badge refreshed",
		sentVerify and alice ~= nil and alice.outdated == true
	)
end

-- Window version follows addon metadata: "v" .. ownVersion(), empty when absent.
do
	S.addonVersion = "9.9.9"
	local vns = client(true)
	vns.tool.open("standings")
	check("window version follows addon metadata", vns.tool.window.version:GetText() == "v9.9.9")
	S.addonVersion = ""
	local ens = client(true)
	ens.tool.open("standings")
	check("window version empty when metadata absent", ens.tool.window.version:GetText() == "")
	S.addonVersion = nil
end

S.realPrint("test_standings_toolbar ok")
