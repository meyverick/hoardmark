-- test_standings_rows.lua -- name column room, ellipsis rule, header/cell alignment,
-- and the compact Specs/Profs profile cells (1100x540 host split, NAME_RESERVE 412).
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice" })
S.lootMethod = { 2, 0, nil }
local rows = ns.standingsRows

check("nameRoom(553) == 109", rows.nameRoom(553) == 109)
check("nameRoom(40) == 0", rows.nameRoom(40) == 0)
check("name reserve is 412", rows.NAME_RESERVE == 412 and rows.NAME_LEFT == 32)

-- Column table (D5): right-to-left tickets/ip/ilvl then profs/specs, every gap 8u.
local COL = {}
for _, col in ipairs(rows.COLUMNS) do
	COL[col.key] = col
end
check(
	"specs_and_profs_compact_formatting: column widths and offsets",
	COL.specs ~= nil
		and COL.specs.width == 100
		and COL.specs.offset == 304
		and COL.profs ~= nil
		and COL.profs.width == 88
		and COL.profs.offset == 208
		and COL.tickets.width == 50
		and COL.tickets.offset == 10
		and COL.ip.width == 44
		and COL.ip.offset == 68
		and COL.ilvl.width == 80
		and COL.ilvl.offset == 120
)
do
	local ordered = { COL.tickets, COL.ip, COL.ilvl, COL.profs, COL.specs }
	local prevEnd = nil
	for _, col in ipairs(ordered) do
		if prevEnd ~= nil then
			check("column gap before " .. col.key .. " is 8u", col.offset - prevEnd == 8)
		end
		prevEnd = col.offset + col.width
	end
	-- The name region ends exactly one 8u gap before the Specs column starts.
	check("name region ends 8u before specs", rows.NAME_RESERVE - (COL.specs.offset + COL.specs.width) == 8)
end

local function bindRow(name, rowWidth, extra)
	local row = CreateFrame("Frame")
	rows.buildRow(row)
	row.name.glyphWidth = 9
	row.specs.glyphWidth = 6
	row.profs.glyphWidth = 6
	local item = {
		name = name,
		ip = 100,
		tickets = 100,
		ilvlCur = nil,
		ilvlMax = nil,
		ilvlState = "noaddon",
		outdated = false,
	}
	if extra then
		for k, v in pairs(extra) do
			item[k] = v
		end
	end
	rows.bindRow(row, item, nil, rowWidth or 553)
	return row, item
end

local nine = bindRow("Meyverick", 553)
check("nine_char_name_unclipped_at_default: nine characters show in full", nine.name.text == "Meyverick")
check("nine_char_name_unclipped_at_default: name room is at least 109", rows.nameRoom(553) >= 109)
check("word wrap off on bound rows", nine.name.wordWrap == false)

local thirteen = bindRow("Thalassianxxx", 553)
check("thirteen characters truncate", thirteen.name.text:sub(-3) == "...")
check("truncated width fits the room", thirteen.name:GetStringWidth() <= rows.nameRoom(553))
check("word wrap off when truncated", thirteen.name.wordWrap == false)

local zero = bindRow("Meyverick", 40)
check("a room of 0 shows ...", zero.name.text == "...")

-- A name that fits even a tiny room stays whole; only a name that does not fit becomes `...`.
local tiny = bindRow("A", rows.NAME_LEFT + rows.NAME_RESERVE + 12)
check("a one-glyph name fits a room of 12", tiny.name.text == "A")
local tinyLong = bindRow("Al", rows.NAME_LEFT + rows.NAME_RESERVE + 12)
check("a name wider than a room of 12 shows ...", tinyLong.name.text == "...")

local header = CreateFrame("Frame")
for _, col in ipairs(rows.COLUMNS) do
	local label = rows.buildHeaderLabel(header, col)
	local _, _, _, hx = label:GetPoint(1)
	local row = CreateFrame("Frame")
	rows.buildRow(row)
	local _, _, _, cx = row[col.key]:GetPoint(1)
	check(
		"column_headers_align_with_cells: " .. col.key .. " header and cell share the right distance",
		hx == cx and hx == -col.offset
	)
	check(
		"column_headers_align_with_cells: " .. col.key .. " header width matches cell width",
		label:GetWidth() == col.width and row[col.key]:GetWidth() == col.width
	)
	check("column_headers_align_with_cells: " .. col.key .. " header is centred", label.justifyH == "CENTER")
	local wantJustify = (col.key == "specs" or col.key == "profs") and "CENTER" or "RIGHT"
	check("column_headers_align_with_cells: " .. col.key .. " cell justification", row[col.key].justifyH == wantJustify)
	if col.key == "specs" or col.key == "profs" then
		check(col.key .. " cell never wraps", row[col.key].wordWrap == false)
	end
end

-- Leading offset: role icon sits at LEFT 10, leaving a 4-unit gap after the 3..6 mark.
local offRow = CreateFrame("Frame")
rows.buildRow(offRow)
local _, _, _, offX = offRow.roleIcon:GetPoint(1)
check("role icon at LEFT 10 for 4px gap after mark", offX == 10)

-- Persistent selected wash via built-in scrolllist chrome (isSelected).
local selItem = {
	name = "Meyverick",
	ip = 100,
	tickets = 100,
	ilvlCur = nil,
	ilvlMax = nil,
	ilvlState = "noaddon",
	outdated = false,
}
local U = ns.UIStyle
local selList = U.CreateScrollList(UIParent, {
	rowHeight = 30,
	isSelected = function(item)
		return item.name == "Meyverick"
	end,
	buildRow = rows.buildRow,
	bindRow = function(row, item)
		row.name.glyphWidth = 9
		rows.bindRow(row, item, nil, 553)
	end,
})
selList:SetItems({
	selItem,
	{
		name = "Alice",
		ip = 50,
		tickets = 50,
		ilvlCur = nil,
		ilvlMax = nil,
		ilvlState = "noaddon",
		outdated = false,
	},
})
local selRow = selList:RowForIndex(1)
local otherRow = selList:RowForIndex(2)
check("picked row shows mark", selRow.mark:IsShown())
check("picked row shows selected highlight", selRow.sel:IsShown())
check("unpicked row hides mark", not otherRow.mark:IsShown())
check("unpicked row hides selected highlight", not otherRow.sel:IsShown())
check(
	"tickets column wears titleYellow (not white fallback)",
	selRow.tickets.colour[1] == U.T.titleYellow[1] and selRow.tickets.colour[3] == U.T.titleYellow[3]
)

-- Selected-row contrast (NOTE B): textSoft/dim fall below 4.5:1 over the bronze
-- selection band (measured on pixels: Specs cell textSoft min 4.17, dim 2.10), so a
-- selected row binds Specs/Profs in the white 'text' token (5.88:1) instead.
do
	local selBindItem = {
		name = "Bob-Realm",
		ip = 0,
		tickets = 100,
		ilvlCur = 100,
		ilvlMax = 100,
		ilvlState = "ok",
		outdated = false,
		profile = {
			specName = "Protection",
			secondSpec = "Fury",
			professions = { Mining = 200 },
			source = "profile",
		},
		profileState = "ok",
	}
	local function bindSelected(row, target)
		rows.buildRow(row)
		row.specs.glyphWidth = 6
		row.profs.glyphWidth = 6
		rows.bindRow(row, selBindItem, target, 553)
	end
	local tr, tg, tb = U.Color("text")
	local sr, sg, sb = U.Color("textSoft")
	local picked = CreateFrame("Frame")
	bindSelected(picked, "Bob-Realm")
	check(
		"selected_row_specs_profs_stay_readable: selected row binds text token",
		picked.specs.colour[1] == tr
			and picked.specs.colour[2] == tg
			and picked.specs.colour[3] == tb
			and picked.profs.colour[1] == tr
			and picked.profs.colour[2] == tg
			and picked.profs.colour[3] == tb
	)
	local unpicked = CreateFrame("Frame")
	bindSelected(unpicked, nil)
	check(
		"selected_row_specs_profs_stay_readable: unselected row keeps textSoft",
		unpicked.specs.colour[1] == sr and unpicked.specs.colour[2] == sg and unpicked.specs.colour[3] == sb
	)
end

-- Compact formatting (D5): abbreviated specs/profs, "+" for tied trees, " / " for Dual Spec,
-- professions sorted alphabetically by FULL name, unknown professions fall back to 5 chars.
local profEntry = {
	specName = "Protection",
	secondSpec = "Fury",
	professions = { Blacksmithing = 300, Engineering = 285 },
	source = "profile",
}
check(
	"specs_and_profs_compact_formatting: Prot / Fury and BS / Eng",
	rows.specsCell(profEntry, "ok") == "Prot / Fury" and rows.profsCell(profEntry, "ok") == "BS / Eng"
)
local tiedEntry = {
	specName = "Arms/Fury",
	secondSpec = "Protection",
	professions = {},
	source = "profile",
}
check(
	"specs_and_profs_compact_formatting: tied trees join with +",
	rows.specsCell(tiedEntry, "ok") == "Arms+Fury / Prot" and rows.profsCell(tiedEntry, "ok") == "-"
)
check(
	"specs_and_profs_compact_formatting: Resto / Feral",
	rows.specsCell({ specName = "Restoration", secondSpec = "Feral Combat", source = "profile" }, "ok")
		== "Resto / Feral"
)
check(
	"specs_and_profs_compact_formatting: Destro / Demo",
	rows.specsCell({ specName = "Destruction", secondSpec = "Demonology", source = "profile" }, "ok") == "Destro / Demo"
)
-- Every Forever tree renders its D5 abbreviation: Arms/Fury/Holy/Fire/Frost stay
-- full by design, the other 19 unique trees abbreviate. Iterating all 27 class
-- entries pins a future omission (Elemental was missing: "Elemental / Resto").
local SPEC_ABBR_EXPECTED = {
	Arms = "Arms",
	Fury = "Fury",
	Protection = "Prot",
	Holy = "Holy",
	Retribution = "Ret",
	["Beast Mastery"] = "BM",
	Marksmanship = "MM",
	Survival = "Surv",
	Assassination = "Assa",
	Combat = "Comb",
	Subtlety = "Sub",
	Discipline = "Disc",
	Shadow = "Shad",
	Elemental = "Ele",
	Enhancement = "Enh",
	Restoration = "Resto",
	Arcane = "Arc",
	Fire = "Fire",
	Frost = "Frost",
	Affliction = "Affl",
	Demonology = "Demo",
	Destruction = "Destro",
	Balance = "Bal",
	["Feral Combat"] = "Feral",
}
do
	local treeCount = 0
	for _, trees in pairs(ns.tagpanelSpecs.FOREVER_TREES) do
		for _, tree in ipairs(trees) do
			treeCount = treeCount + 1
			check(
				"specs_and_profs_compact_formatting: D5 abbreviation for " .. tree,
				SPEC_ABBR_EXPECTED[tree] ~= nil
					and rows.specsCell({ specName = tree, source = "profile" }, "ok") == SPEC_ABBR_EXPECTED[tree]
			)
		end
	end
	check("specs_and_profs_compact_formatting: all 27 Forever trees iterated", treeCount == 27)
end
local reversedProfs = { specName = "Fire", professions = { Tailoring = 300, Enchanting = 285 }, source = "profile" }
check(
	"specs_and_profs_compact_formatting: professions sort by full name, not abbreviation",
	rows.profsCell(reversedProfs, "ok") == "Ench / Tailor"
)
check("specs_and_profs_compact_formatting: every primary profession abbreviation", rows.profsCell({
	professions = {
		Alchemy = 1,
		Blacksmithing = 1,
		Enchanting = 1,
		Engineering = 1,
		Herbalism = 1,
		Leatherworking = 1,
		Mining = 1,
		Skinning = 1,
		Tailoring = 1,
	},
}, "ok") == "Alch / BS / Ench / Eng / Herb / LW / Mine / Skin / Tailor")
check(
	"specs_and_profs_compact_formatting: unknown profession falls back to first 5 chars",
	rows.profsCell({ professions = { Jewelcrafting = 200 } }, "ok") == "Jewel"
)
check(
	"specs_and_profs_compact_formatting: known none spells and professions",
	rows.specsCell({ specName = false, secondSpec = false, source = "profile" }, "ok") == "-"
		and rows.specLine({ specName = false, secondSpec = false, source = "profile" }, "ok") == "Spec: None (Dual: None)"
		and rows.profsLine({ professions = {}, source = "profile" }, "ok") == "Professions: None"
)
check(
	"specs_and_profs_compact_formatting: full tooltip spellings",
	rows.specLine(profEntry, "ok") == "Spec: Protection (Dual: Fury)"
		and rows.profsLine(profEntry, "ok") == "Professions: Blacksmithing 300, Engineering 285"
)

-- Realistic worst cases fit their leaf columns untruncated at 6u/glyph (the stub's
-- conservative advance; the sim's 10pt small font advances less per glyph on average).
local function leafRow(entry)
	return bindRow(entry.name or "Meyverick", 553, {
		profile = entry,
		profileState = "ok",
		ilvlState = "ok",
		ilvlCur = 100,
		ilvlMax = 100,
	})
end
local worstSpecs = {
	{ specName = "Arms/Fury", secondSpec = "Protection" },
	{ specName = "Restoration", secondSpec = "Feral Combat" },
	{ specName = "Destruction", secondSpec = "Demonology" },
}
for _, entry in ipairs(worstSpecs) do
	entry.source = "profile"
	local row = leafRow(entry)
	check(
		"specs_and_profs_compact_formatting: worst-case spec fits 100u leaf: " .. row.specs.text,
		row.specs:GetStringWidth() <= COL.specs.width and row.specs.text:sub(-3) ~= "..."
	)
end
local worstProfs =
	leafRow({ specName = "Fire", professions = { Tailoring = 300, Enchanting = 285 }, source = "profile" })
check(
	"specs_and_profs_compact_formatting: worst-case profs fit 88u leaf",
	worstProfs.profs.text == "Ench / Tailor" and worstProfs.profs:GetStringWidth() <= COL.profs.width
)
-- Confirmed absent Dual Spec (secondSpec == false) is marked distinctly from
-- unknown/inspected (secondSpec == nil) in both the cell and the full line.
check(
	"no_second_spec_marked_distinctly: Balance with confirmed no dual",
	rows.specsCell({ specName = "Balance", secondSpec = false, source = "profile" }, "ok") == "Bal / -"
		and rows.specLine({ specName = "Balance", secondSpec = false, source = "profile" }, "ok")
			== "Spec: Balance (Dual: None)"
)
check(
	"no_second_spec_marked_distinctly: tied trees with confirmed no dual",
	rows.specsCell({ specName = "Arms/Fury", secondSpec = false, source = "profile" }, "ok") == "Arms+Fury / -"
		and rows.specLine({ specName = "Arms/Fury", secondSpec = false, source = "profile" }, "ok")
			== "Spec: Arms/Fury (Dual: None)"
)
check(
	"no_second_spec_marked_distinctly: unspecialised active with dual",
	rows.specsCell({ specName = false, secondSpec = "Restoration", source = "profile" }, "ok") == "- / Resto"
		and rows.specLine({ specName = false, secondSpec = "Restoration", source = "profile" }, "ok")
			== "Spec: None (Dual: Restoration)"
)
check(
	"no_second_spec_marked_distinctly: unspecialised with confirmed no dual",
	rows.specsCell({ specName = false, secondSpec = false, source = "profile" }, "ok") == "-"
		and rows.specLine({ specName = false, secondSpec = false, source = "profile" }, "ok")
			== "Spec: None (Dual: None)"
)
check(
	"no_second_spec_marked_distinctly: inspected keeps inspected wording",
	rows.specsCell({ specName = "Fury", source = "inspect" }, "inspected") == "Fury"
		and rows.specLine({ specName = "Fury", source = "inspect" }, "inspected") == "Spec: Fury (inspected)"
		and rows.specsCell({ specName = false, source = "inspect" }, "inspected") == "-"
		and rows.specLine({ specName = false, source = "inspect" }, "inspected") == "Spec: None (inspected)"
)
check(
	"no_second_spec_marked_distinctly: legacy reporting unknown dual stays bare",
	rows.specsCell({ specName = "Arms", source = "profile" }, "ok") == "Arms"
		and rows.specLine({ specName = "Arms", source = "profile" }, "ok") == "Spec: Arms"
		and rows.specsCell({ specName = false, source = "profile" }, "ok") == "-"
		and rows.specLine({ specName = false, source = "profile" }, "ok") == "Spec: None"
)
check(
	"no_second_spec_marked_distinctly: no entry keeps no-addon and waiting wording",
	rows.specsCell(nil, "noaddon") == "-"
		and rows.specLine(nil, "noaddon") == "Spec: no reply yet"
		and rows.specsCell(nil, "waiting") == "?"
		and rows.specLine(nil, "waiting") == "Spec: not reported yet"
)
do
	local noDualRow = leafRow({ specName = "Arms/Fury", secondSpec = false, source = "profile" })
	check(
		"no_second_spec_marked_distinctly: worst new string fits the 100u leaf",
		noDualRow.specs.text == "Arms+Fury / -"
			and noDualRow.specs:GetStringWidth() <= COL.specs.width
			and noDualRow.specs.text:sub(-3) ~= "..."
	)
	local balRow = leafRow({ specName = "Balance", secondSpec = false, source = "profile" })
	check(
		"no_second_spec_marked_distinctly: Bal / - fits the 100u leaf",
		balRow.specs.text == "Bal / -"
			and balRow.specs:GetStringWidth() <= COL.specs.width
			and balRow.specLine == "Spec: Balance (Dual: None)"
	)
end
-- Pathological 3-way ties may ellipsize the CELL; the tooltip keeps the full text.
local pathological = leafRow({
	specName = "Arms/Fury/Protection",
	secondSpec = "Protection",
	professions = {},
	source = "profile",
})
check(
	"specs_and_profs_compact_formatting: pathological tie ellipsises inside the leaf",
	pathological.specs.text:sub(-3) == "..." and pathological.specs:GetStringWidth() <= COL.specs.width
)
check(
	"specs_and_profs_compact_formatting: pathological tie keeps full tooltip",
	pathological.specLine == "Spec: Arms/Fury/Protection (Dual: Protection)"
)

-- Missing / waiting / inspected states (lead state mapping).
ns.profile = {
	entries = {
		["Silent-Realm"] = nil,
		["Rep-Realm"] = { specName = "Arms", professions = { Mining = 200 }, source = "facts" },
		["Waited-Realm"] = { source = "profile" },
		["Seen-Realm"] = { specName = "Fury", source = "inspect" },
		["None-Realm"] = {
			specName = false,
			secondSpec = false,
			professions = {},
			source = "profile",
		},
	},
}
ns.ilvl.entries["Waited-Realm"] = { version = "0.3.1" }
ns.ilvl.entries["None-Realm"] = { cur = 100, max = 100 }

local function builtRow(name)
	local list = rows.build({ name })
	local item = list[1]
	local row, _ = bindRow(name, 553, item)
	-- bindRow in this file rebuilds a bare item; rebind the built item so the
	-- profile/ilvl state derivation in rows.build is what the cells show.
	rows.bindRow(row, item, nil, 553)
	return row, item
end

local silentRow, silentItem = builtRow("Silent-Realm")
check(
	"profile_missing_waiting_and_inspected_states: silent member is no-addon",
	silentItem.profileState == "noaddon"
		and silentRow.specs.text == "-"
		and silentRow.profs.text == "-"
		and silentRow.specLine == "Spec: no reply yet"
		and silentRow.profsLine == "Professions: no reply yet"
)
local waitedRow, waitedItem = builtRow("Waited-Realm")
check(
	"profile_missing_waiting_and_inspected_states: addon present but profile pending waits",
	waitedItem.profileState == "waiting"
		and waitedRow.specs.text == "?"
		and waitedRow.profs.text == "?"
		and waitedRow.specLine == "Spec: not reported yet"
		and waitedRow.profsLine == "Professions: not reported yet"
)
local repRow, repItem = builtRow("Rep-Realm")
check(
	"profile_missing_waiting_and_inspected_states: reporting profile without ilvl waits, never no-addon",
	repItem.ilvlState == "waiting"
		and repItem.profileState == "ok"
		and repRow.waitMark.shown == true
		and repRow.noAddonMark.shown == false
		and repRow.ilvlLine == "iLvl: not reported yet"
		and repRow.specs.text == "Arms"
		and repRow.profs.text == "Mine"
)
check(
	"profile_missing_waiting_and_inspected_states: silent and inspected keep no-addon ilvl",
	silentItem.ilvlState == "noaddon"
)
local seenRow, seenItem = builtRow("Seen-Realm")
-- Inspected AND never answered (ilvlState noaddon): the whole row reads as
-- no-reply -- Profs dash + "no reply yet", matching the iLvl red X -- while
-- Specs still shows the inspected active spec.
check(
	"profile_missing_waiting_and_inspected_states: host-inspected addon-less spec shows, profs no reply",
	seenItem.profileState == "inspected"
		and seenItem.ilvlState == "noaddon"
		and seenRow.specs.text == "Fury"
		and seenRow.profs.text == "-"
		and seenRow.specLine == "Spec: Fury (inspected)"
		and seenRow.profsLine == "Professions: no reply yet"
)
local _, _, seenProfsState = rows.profileFor(seenItem)
check(
	"profile_missing_waiting_and_inspected_states: effective profs state for inspected addon-less is noaddon",
	seenProfsState == "noaddon"
)
-- Inspected source but the member DID answer something (ilvl waiting/ok): the
-- profile may still arrive, so Profs stays pending "?" / "not reported yet".
ns.profile.entries["SeenAnswered-Realm"] = { specName = "Fury", source = "inspect" }
ns.ilvl.entries["SeenAnswered-Realm"] = { version = "0.3.1" }
local seenAnsweredRow, seenAnsweredItem = builtRow("SeenAnswered-Realm")
check(
	"profile_missing_waiting_and_inspected_states: inspected member who answered waiting keeps profs pending",
	seenAnsweredItem.profileState == "inspected"
		and seenAnsweredItem.ilvlState == "waiting"
		and seenAnsweredRow.specs.text == "Fury"
		and seenAnsweredRow.profs.text == "?"
		and seenAnsweredRow.specLine == "Spec: Fury (inspected)"
		and seenAnsweredRow.profsLine == "Professions: not reported yet"
)
ns.profile.entries["SeenOk-Realm"] = { specName = "Arms", source = "inspect" }
ns.ilvl.entries["SeenOk-Realm"] = { cur = 100, max = 100 }
local seenOkRow, seenOkItem = builtRow("SeenOk-Realm")
check(
	"profile_missing_waiting_and_inspected_states: inspected member who answered ok keeps profs pending",
	seenOkItem.profileState == "inspected"
		and seenOkItem.ilvlState == "ok"
		and seenOkRow.specs.text == "Arms"
		and seenOkRow.profs.text == "?"
		and seenOkRow.specLine == "Spec: Arms (inspected)"
		and seenOkRow.profsLine == "Professions: not reported yet"
)
local noneRow = builtRow("None-Realm")
check(
	"profile_missing_waiting_and_inspected_states: known none is dash, not waiting",
	noneRow.specs.text == "-" and noneRow.profs.text == "-" and noneRow.specLine == "Spec: None (Dual: None)"
)

-- Contract refinement: 'inspected' wording derives ONLY from source == 'inspect'.
-- An entry built inspect-only whose source later flips to a real reporter
-- (secondSpec/professions supplied) must stop reading as inspected.
local mutEntry = { specName = "Fury", source = "inspect" }
ns.profile.entries["Mut-Realm"] = mutEntry
local mutItem = rows.build({ "Mut-Realm" })[1]
check(
	"profile_missing_waiting_and_inspected_states: inspect-only entry starts inspected",
	mutItem.profileState == "inspected"
)
mutEntry.source = "profile"
mutEntry.secondSpec = "Arms"
mutEntry.professions = { Tailoring = 300 }
local _, mutState = rows.profileFor(mutItem)
check("profile_missing_waiting_and_inspected_states: reporting source never reads inspected", mutState == "ok")
local mutRow, _ = bindRow("Mut-Realm", 553, mutItem)
check(
	"profile_missing_waiting_and_inspected_states: reporting entry shows dual and professions, no (inspected)",
	mutRow.specLine == "Spec: Fury (Dual: Arms)"
		and mutRow.specLine:find("(inspected)", 1, true) == nil
		and mutRow.profs.text == "Tailor"
		and mutRow.profsLine == "Professions: Tailoring 300"
)

-- Header tips name the new columns; Specs states Active / Dual.
check(
	"specs_and_profs_compact_formatting: header tips",
	(rows.HEADER_TIPS.specs[2] or ""):find("Active / Dual", 1, true) ~= nil
		and (rows.HEADER_TIPS.profs[1] or "") == "Professions"
)

S.realPrint("test_standings_rows ok")
