-- test_utf8_clip.lua -- ellipsis clipping never splits a multi-byte character: every
-- clip loop (standings rows, voter rows, create roll rows, logs, history, handoffs and
-- the live-card status line) feeds accented names and notes through the one shared
-- UTF-8-safe prefix helper at several widths.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local function validUtf8(s)
	if type(s) ~= "string" then
		return false
	end
	local i, n = 1, #s
	while i <= n do
		local b = s:byte(i)
		local len, min = 1, 0
		if b < 0x80 then
			len, min = 1, 0
		elseif b >= 0xC2 and b <= 0xDF then
			len, min = 2, 0x80
		elseif b >= 0xE0 and b <= 0xEF then
			len, min = 3, 0x800
		elseif b >= 0xF0 and b <= 0xF4 then
			len, min = 4, 0x10000
		else
			return false
		end
		if i + len - 1 > n then
			return false
		end
		local cp = b % (2 ^ (8 - len))
		for j = 1, len - 1 do
			local cb = s:byte(i + j)
			if cb < 0x80 or cb > 0xBF then
				return false
			end
			cp = cp * 64 + (cb % 64)
		end
		if cp < min or cp > 0x10FFFF or (cp >= 0xD800 and cp <= 0xDFFF) then
			return false
		end
		i = i + len
	end
	return true
end

local ns = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 0, nil }
S.classes = { player = "WARRIOR", party1 = "MAGE", party2 = "PRIEST" }
S.login()

local LONG = "ÉÉÉÉÉÉÉÉÉÉÉÉÉÉÉÉÉÉÉÉ" -- 20 two-byte glyphs = 40 bytes
local NOTE42B = string.rep("é", 21) -- exactly 42 bytes of accented note text
local NOTE42C = string.rep("é", 42) -- a 42-character accented note (84 bytes)

local clipped = {}
local function assertClippedValid(site, text)
	if text:sub(-3) == "..." then
		clipped[site] = true
	end
	check("clipped_text_stays_valid_utf8: " .. site .. " result is valid UTF-8", validUtf8(text))
end

-- Standings name column (binary-search clip at the explicit name room).
do
	local rows = ns.standingsRows
	for _, w in ipairs({ 420, 427, 434, 441, 448, 455, 462, 469, 476, 483, 490 }) do
		local row = CreateFrame("Frame")
		rows.buildRow(row)
		row.name.glyphWidth = 9
		rows.bindRow(row, { name = LONG, need = 1, ilvlState = "noaddon" }, nil, w)
		assertClippedValid("standings_rows", row.name.text)
	end
end

-- Live-card and history voter rows (binary-search clip over the name cell).
do
	for _, w in ipairs({ 400, 430, 460, 490, 520, 536, 560 }) do
		local row = CreateFrame("Frame")
		row:SetWidth(w)
		ns.voterRows.buildCardRow(row)
		ns.voterRows.bindCardRow(row, { name = LONG .. "-Realm", need = 0, available = 3 })
		assertClippedValid("voterrows", row.nameText.text)
	end
end

-- Create roll rows (shrink-loop clip against the row width).
do
	for _, w in ipairs({ 200, 240, 280, 320, 360, 420 }) do
		local row = CreateFrame("Frame")
		row:SetWidth(w)
		ns.createRows.buildRollRow(row)
		ns.createRows.bindRollRow(row, { name = LONG .. LONG, quality = 1 }, 1, false)
		assertClippedValid("create_rows", row.text.text)
	end
end

-- Logs feed rows (binary-search clip over the formatted entry line).
do
	ns.tool.open("logs")
	local lv, page = ns.logsView, ns.logsView.page
	ns.logs.clear()
	ns.logs.append({
		epoch = 1,
		seq = 1,
		time = 0,
		category = "award",
		actor = "Me",
		target = LONG .. LONG,
		delta = "+5 Need",
		reason = NOTE42C,
	})
	lv.refresh()
	local row = page.list:RowForIndex(1)
	for _, gw in ipairs({ 6, 7, 8, 9, 10, 12 }) do
		row.text.glyphWidth = gw
		lv.refresh()
		assertClippedValid("logs_view", row.text.text)
	end
end

-- History list rows: item name and winner cells (binary-search clip).
do
	ns.tool.open("history")
	local hv, page = ns.historyView, ns.historyView.page
	local recs = ns.history.records()
	for i = #recs, 1, -1 do
		recs[i] = nil
	end
	recs[#recs + 1] = {
		rollSeq = 1,
		gen = 1,
		time = 3600,
		drawId = "1:1",
		link = LONG .. LONG,
		note = NOTE42C,
		itemId = 1,
		winner = LONG .. "-Realm",
		tier = "Need",
		voters = {},
	}
	hv.refresh()
	local row = page.list:RowForIndex(1)
	for _, gw in ipairs({ 6, 9, 12 }) do
		row.nameText.glyphWidth = gw
		row.winnerText.glyphWidth = gw
		hv.refresh()
		assertClippedValid("history_view name", row.nameText.text)
		assertClippedValid("history_view winner", row.winnerText.text)
	end
end

-- Handoff overlay rows (shrink-loop clip over title and subtitle).
do
	local hv = ns.handoffView
	hv.build()
	ns.handoff.add({ winner = LONG, itemId = 19019, name = LONG .. LONG, quality = 4, tier = "N", charged = 1 })
	hv.refresh()
	local row = hv.frame.list:RowForIndex(1)
	for _, gw in ipairs({ 6, 7, 8, 9, 10 }) do
		row.title.glyphWidth = gw
		row.sub.glyphWidth = gw
		hv.refresh()
		assertClippedValid("handoff_view title", row.title.text)
		assertClippedValid("handoff_view subtitle", row.sub.text)
	end
end

-- Live-card status line: the quoted loot note, 42 bytes and 42 glyphs of it.
do
	local vv = ns.cardView
	vv.build()
	ns.draw.current = {
		phase = "open",
		note = NOTE42B,
		remaining = 30,
		duration = 60,
		link = "x",
		quality = 1,
		filter = ns.filter.empty(),
	}
	for _, gw in ipairs({ 6, 7, 8, 9, 10, 12 }) do
		vv.frame.status.glyphWidth = gw
		vv.paintStatus()
		assertClippedValid("votecard_view 42-byte note", vv.frame.status.text)
	end
	ns.draw.current.note = NOTE42C
	for _, gw in ipairs({ 6, 7, 8, 9, 10, 12 }) do
		vv.frame.status.glyphWidth = gw
		vv.paintStatus()
		assertClippedValid("votecard_view 42-char note", vv.frame.status.text)
	end
	ns.draw.current = nil
end

-- check: clipped_text_stays_valid_utf8
for _, site in ipairs({
	"standings_rows",
	"voterrows",
	"create_rows",
	"logs_view",
	"history_view name",
	"history_view winner",
	"handoff_view title",
	"handoff_view subtitle",
	"votecard_view 42-byte note",
	"votecard_view 42-char note",
}) do
	check("clipped_text_stays_valid_utf8: " .. site .. " actually clipped at some width", clipped[site] == true)
end

-- The one shared helper itself: byte prefixes that never end inside a character.
do
	local prefix = ns.UIStyle.Utf8Prefix
	check("clipped_text_stays_valid_utf8: helper exists on UIStyle", type(prefix) == "function")
	check("helper keeps whole characters", prefix("ÉÉÉ", 6) == "ÉÉÉ" and prefix("ÉÉÉ", 4) == "ÉÉ")
	check("helper backs off a split character", prefix("ÉÉÉ", 5) == "ÉÉ" and prefix("ÉÉÉ", 1) == "")
	check("helper handles mixed widths", prefix("aébc", 2) == "a" and prefix("aébc", 3) == "aé")
	check("helper clamps its budget", prefix("abc", 0) == "" and prefix("abc", 99) == "abc" and prefix("", 3) == "")
	check(
		"helper keeps ASCII byte-identical",
		prefix("Thunderfury", 5) == "Thund" and prefix("Thunderfury", 11) == "Thunderfury"
	)
	for n = 0, #LONG + 3 do
		check("helper prefix is valid at byte budget " .. n, validUtf8(prefix(LONG, n)))
	end
end

-- check: storage_cuts_stay_valid_utf8
-- The byte-capped storage truncations (history note, restore/void reasons,
-- profession abbreviations) go through the same UTF-8-safe prefix.
do
	local rec = ns.history.storeRecord({
		rollSeq = 77,
		gen = 1,
		time = 3600,
		drawId = "9:9",
		link = "x",
		itemId = 1,
		winner = "Me-Realm",
		tier = "Need",
		u = 1,
		tiedN = 1,
		counterBefore = 0,
		note = "X" .. string.rep("é", 30), -- 61 bytes: the 42-byte cut lands mid-character raw
		voters = {},
	})
	local profName = "ÉÉÉÉÉÉ" -- 12 bytes: the 5-byte abbreviation cut lands mid-character raw
	local rowsText = ns.standingsRows.profsCell({ professions = { { name = profName } } }, "known")
	local voterText = ns.voterRows.profsText({ professions = { { name = profName } } })
	check(
		"storage_cuts_stay_valid_utf8: history note cut stays valid UTF-8 within 42 bytes",
		rec ~= nil and validUtf8(rec.note) and #rec.note <= 42
	)
	check(
		"storage_cuts_stay_valid_utf8: profession abbreviations stay valid UTF-8 within 5 bytes",
		validUtf8(rowsText) and validUtf8(voterText) and #rowsText <= 5 and #voterText <= 5,
		rowsText .. " / " .. voterText
	)
	-- Restore reason cut (backed-up reason over the 80-byte cap). Clear the
	-- handoff left pending by the handoff_view block above so bulkRefusal passes.
	ns.session.state.pendingHandoffs = {}
	ns.backups.save("session", string.rep("é", 50))
	local restored = ns.mut.restoreLastBackup()
	check(
		"storage_cuts_stay_valid_utf8: restore reason cut stays valid UTF-8 within 80 bytes",
		restored ~= nil and validUtf8(restored.entry.reason) and #restored.entry.reason <= 80
	)
	-- Void-refund reason cut: "Void handoff: X" + euro signs crosses 80 mid-character raw.
	local entry = ns.handoff.add({
		winner = "Bob-Realm",
		itemId = 19019,
		name = "X" .. string.rep("€", 40),
		quality = 4,
		tier = "N",
		charged = 1,
		drawId = "utf8void",
	})
	local voided = entry and ns.handoff.void(entry)
	local adjustReason = nil
	for _, logEntry in ipairs(ns.logs.newestFirst()) do
		if logEntry.category == "adjust" and (logEntry.reason or ""):find("Void handoff", 1, true) then
			adjustReason = logEntry.reason
			break
		end
	end
	check(
		"storage_cuts_stay_valid_utf8: void refund reason cut stays valid UTF-8",
		voided ~= nil and adjustReason ~= nil and validUtf8(adjustReason)
	)
end

-- check: utf8_prefix_never_ends_incomplete
-- Direct helper cases (the clip loops above only cut mid-string): an incomplete
-- final sequence at the very end of the string is dropped, a complete final
-- multi-byte character is kept whole.
do
	local prefix = ns.UIStyle.Utf8Prefix
	local cases = {
		{ "ab\195", 3, "ab" },
		{ "ab\226\130", 4, "ab" },
		{ "ab\240\159\152", 5, "ab" },
		{ "a\195\169", 3, "a\195\169" },
		{ "\226\130\172", 3, "\226\130\172" },
		{ "ab\195\169", 3, "ab" },
		{ "ab\195\169", 4, "ab\195\169" },
	}
	for _, case in ipairs(cases) do
		local got = prefix(case[1], case[2])
		check(
			"utf8_prefix_never_ends_incomplete: cut at string end drops a partial final sequence, keeps a whole one",
			got == case[3] and validUtf8(got)
		)
	end
end

S.realPrint("test_utf8_clip ok")
