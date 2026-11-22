-- test_standings_rows.lua -- name column room, ellipsis rule, and header/cell alignment.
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

check("nameRoom(341) == 101", rows.nameRoom(341) == 101)
check("nameRoom(40) == 0", rows.nameRoom(40) == 0)

local function bindRow(name, rowWidth)
	local row = CreateFrame("Frame")
	rows.buildRow(row)
	row.name.glyphWidth = 9
	rows.bindRow(row, {
		name = name,
		ip = 100,
		tickets = 100,
		ilvlCur = nil,
		ilvlMax = nil,
		ilvlState = "noaddon",
		outdated = false,
	}, nil, rowWidth)
	return row
end

local nine = bindRow("Meyverick", 341)
check("nine characters show in full", nine.name.text == "Meyverick")
check("word wrap off on bound rows", nine.name.wordWrap == false)

local twelve = bindRow("Thalassianxx", 341)
check("twelve characters truncate", twelve.name.text:sub(-3) == "...")
check("truncated width fits the room", twelve.name:GetStringWidth() <= rows.nameRoom(341))
check("word wrap off when truncated", twelve.name.wordWrap == false)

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
	check(col.key .. " header and cell share the right distance", hx == cx and hx == -col.offset)
	check(col.key .. " cell width matches the table", row[col.key]:GetWidth() == col.width)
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
	blizzardRow = true,
	isSelected = function(item)
		return item.name == "Meyverick"
	end,
	buildRow = rows.buildRow,
	bindRow = function(row, item)
		row.name.glyphWidth = 9
		rows.bindRow(row, item, nil, 341)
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
check("picked row shows yellow wash", selRow.sel:IsShown())
check("yellow wash uses Forever selected atlas", selRow.sel.atlas == "groupfinder-highlightbar-yellow")
check("yellow wash uses ADD blend", selRow.sel:GetBlendMode() == "ADD")
check("unpicked row hides mark", not otherRow.mark:IsShown())
check("unpicked row hides yellow wash", not otherRow.sel:IsShown())

S.realPrint("test_standings_rows ok")
