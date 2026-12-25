-- test_history_view.lua -- the History tab view (design D10/D11): two panes for every
-- member, newest-first left list with time/bracket-less name/winner-tier and Voided mark,
-- `No rolls yet.` empty state, right detail header with result line and the frozen voters
-- table, rail visibility for peers, and combat inspection without mutation.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ITEM = "|cffa335ee|Hitem:20001::::::::60:::::|h[Epic A]|h|r"
S.items[ITEM] = { name = "Epic A", quality = 4, equipLoc = "", ilvl = 80, req = 60, class = 15, subclass = 0 }
S.items[20001] = S.items[ITEM]

local function group(names)
	local world = W.new(names, names[1])
	for _, name in ipairs(names) do
		world.classes[name] = "WARRIOR"
	end
	for _, name in ipairs(names) do
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(2)
	return world
end

local function sealNeed(world)
	local host = world.as("Me")
	host.draw.random = function()
		return 1
	end
	assert(host.queue.add(assert(host.lootintake.stage(ITEM, { specs = {}, professions = {} }, ""))))
	assert(host.drawhost.startQueue())
	world.flush()
	world.advance(1)
	for _, name in ipairs(world.names) do
		world.as(name).peerstate.declare("N")
	end
	world.flush()
	world.advance(3.5)
	world.flush()
	return world.as("Me")
end

-- check: history_view_two_panes_newest_first_detail
do
	S.combat, S.combatNames, S.offlineNames = false, {}, {}
	local world = group({ "Me", "Bob", "Cat" })
	sealNeed(world)
	local bob = world.as("Bob")
	check(
		"history_view_two_panes_newest_first_detail: History is a visible rail tab for a peer",
		bob.tool.isVisibleTab("history") and bob.tool.headerFor("history") == "Roll History"
	)
	bob.tool.build()
	bob.tool.open("history")
	local view = bob.historyView
	local page = view.page
	check(
		"history_view_two_panes_newest_first_detail: peer lands on History with both panes",
		bob.tool.active == "history"
			and page ~= nil
			and page.leftPane ~= nil
			and page.rightPane ~= nil
			and page.leftPane:GetWidth() >= 300
			and #page.list.items == 1
			and not page.empty:IsShown()
	)
	local row = page.list:RowForIndex(1)
	check(
		"history_view_two_panes_newest_first_detail: left row shows time, bracket-less quality name, winner and tier",
		row ~= nil
			and row.timeText.text:match("^%d%d:%d%d$") ~= nil
			and row.nameText.text == "Epic A"
			and row.nameText.colour[1] == 0.64
			and row.nameText.colour[2] == 0.21
			and row.nameText.colour[3] == 0.93
			and row.winnerText.text:find("Bob", 1, true) ~= nil
			and row.winnerText.text:find("Need", 1, true) ~= nil
	)
	check(
		"history_view_two_panes_newest_first_detail: detail shows header, result line and frozen voters",
		page.detail:IsShown()
			and page.itemName.text == "Epic A"
			and page.resultLine.text:find("lowest counter", 1, true) ~= nil
			and #page.voters.items == 3
	)
	local vrow = page.voters:RowForIndex(1)
	check(
		"history_view_two_panes_newest_first_detail: detail row shows vote and pre-roll counter",
		vrow ~= nil and vrow.voteText.text == "Need" and vrow.needText.text == "0"
	)
end

-- check: history_view_empty_state_and_voided_mark
do
	S.combat, S.combatNames, S.offlineNames = false, {}, {}
	local world = group({ "Me", "Bob" })
	local bob = world.as("Bob")
	bob.tool.build()
	bob.tool.open("history")
	local page = bob.historyView.page
	check(
		"history_view_empty_state_and_voided_mark: empty history reads No rolls yet with no detail",
		page.empty:IsShown() and page.empty.text == "No rolls yet." and not page.detail:IsShown()
	)
	-- The voided roll lands newest-first above the (empty) store.
	local stored, why = bob.history.storeRecord({
		rollSeq = 7,
		gen = bob.history.gen(),
		time = 100,
		drawId = "voided-draw",
		link = ITEM,
		itemId = 20001,
		note = "for the tank",
		winner = "Me-Realm",
		tier = "G",
		u = 1,
		tiedN = 1,
		counterBefore = 0,
		voided = true,
		voters = {
			{
				name = "Me-Realm",
				available = 3,
				need = 2,
				active = "Arms",
				second = false,
				professions = {},
				vote = "g",
			},
		},
	})
	check("history_view_empty_state_and_voided_mark: voided record stores", stored ~= nil, why)
	bob.historyView.refresh()
	local row = page.list:RowForIndex(1)
	check(
		"history_view_empty_state_and_voided_mark: voided row is marked apart from the winner text",
		#page.list.items == 1
			and row.winnerText.text:find("Voided", 1, true) ~= nil
			and row.winnerText.colour[1] == bob.UIStyle.T.bad[1]
			and page.voidMark:IsShown()
	)
	-- The ML note rides in the detail header under the item name, clear of the voters table.
	local _, _, _, votersY = page.voters:GetPoint(1)
	local _, _, _, noteY = page.noteText:GetPoint(1)
	check(
		"history detail header shows the Master Looter note without overlapping the voters table",
		page.noteText:IsShown() and page.noteText.text == "Master Looter: for the tank" and noteY > votersY
	)
	local vrow = page.voters:RowForIndex(1)
	check(
		"history_view_empty_state_and_voided_mark: detail keeps frozen vote, counter and specs",
		vrow.voteText.text == "Greed" and vrow.needText.text == "2" and vrow.specsText.text == "Arms / -"
	)
	-- Combat: inspection only, selection still works and nothing stored changes.
	S.combat = true
	bob.historyView.refresh()
	page.list:SelectIndex(1)
	check(
		"history_view_empty_state_and_voided_mark: combat allows inspection and mutates nothing",
		bob.historyView.selectedRoll == 7 and bob.history.count() == 1 and bob.history.get(7).voided == true
	)
	S.combat = false
end

print = S.realPrint
io.write("test_history_view ok\n")
