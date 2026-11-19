-- stub.lua -- the smallest client fake Hoardmark's modules need to load.
-- Every test loads this first and then the modules it exercises, in .toc order:
--   local S = assert(loadfile('tests/stub.lua'))()
--   local ns = S.load('core.lua', 'group.lua', ...)

local S = {
	chat = {},
	sent = {},
	announced = {},
	clock = 0,
	members = { player = "Me" },
	realms = {},
	realm = "Realm",
	-- The real client's internal realm id differs from the server component UnitFullName returns.
	normalizedRealm = "Cluster9Realm",
	bareNames = false,
	lootMethod = { 2, 0, nil },
	sendResult = 0,
	trial = false,
	secret = {},
	prefixes = {},
	frames = {},
	instanceGroup = false,
}

_G.__LR_PRINT = _G.__LR_PRINT or _G.print
S.realPrint = _G.__LR_PRINT

print = function(text)
	S.chat[#S.chat + 1] = tostring(text)
end

GetTime = function()
	return S.clock
end

Enum = {
	LootMethod = { Masterlooter = 2 },
	SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3, AddOnMessageLockdown = 11 },
}

C_PartyInfo = {
	GetLootMethod = function()
		return S.lootMethod[1], S.lootMethod[2], S.lootMethod[3]
	end,
}

-- A secret value is a table the stub's predicates recognise; real values pass through.
function S.sealed()
	local value = {}
	S.secret[value] = true
	return value
end
issecretvalue = function(value)
	return S.secret[value] == true
end
canaccessvalue = function(value)
	return S.secret[value] ~= true
end
canaccessallvalues = function(...)
	for i = 1, select("#", ...) do
		if S.secret[select(i, ...)] == true then
			return false
		end
	end
	return true
end

UnitExists = function(token)
	return token == "player" or S.members[token] ~= nil
end

-- Forever UnitName returns the first and surname joined by a space for surnamed characters.
UnitName = function(token)
	return S.members[token]
end

UnitFullName = function(token)
	local name = S.members[token]
	if name == nil then
		return nil
	end
	if S.bareNames and token ~= "player" then
		return name, nil
	end
	return name, S.realms[token] or S.realm
end

GetGuildInfo = function()
	return S.guild
end
-- S.classes[token] = "WARRIOR"; S.professions = { "Mining", "Skinning" } (names, in slot order).
S.classes, S.professions = {}, {}
UnitClass = function(token)
	local class = S.classes[token]
	if class == nil then
		return nil
	end
	return class:sub(1, 1) .. class:sub(2):lower(), class
end
GetProfessions = function()
	local first, second = S.professions[1], S.professions[2]
	return first and 1 or nil, second and 2 or nil
end
GetProfessionInfo = function(index)
	local name = S.professions[index]
	return name, S.professionIcons and S.professionIcons[name]
end
S.combatNames, S.sealedCombat, S.offlineNames = {}, false, {}
UnitAffectingCombat = function(token)
	if S.sealedCombat then
		return S.sealed()
	end
	return S.combatNames[S.members[token]] == true
end
UnitIsConnected = function(token)
	return S.offlineNames[S.members[token]] ~= true
end
UnitFactionGroup = function()
	return S.faction or "Alliance"
end

-- This client's overall item level; tests drive it through S.avgIlvl (0 mimics
-- an uncached item record, which the engine must not broadcast).
GetAverageItemLevel = function()
	return S.avgIlvl or 0, S.avgEquipped or 0
end

-- Addon metadata; tests drive the version through S.addonVersion.
C_AddOns = {
	GetAddOnMetadata = function(_, variable)
		if variable == "Version" then
			if S.addonVersion ~= nil then
				return S.addonVersion
			end
			return "0.1.0"
		end
		return nil
	end,
}

GetNormalizedRealmName = function()
	return S.normalizedRealm
end

UnitIsUnit = function(a, b)
	return S.members[a] ~= nil and S.members[a] == S.members[b]
end

IsInGroup = function(category)
	if category ~= nil then
		return S.instanceGroup
	end
	return S.members.party1 ~= nil or S.members.raid1 ~= nil
end

IsTrialAccount = function()
	return S.trial == true
end
IsVeteranTrialAccount = function()
	return S.veteranTrial == true
end

C_ChatInfo = {
	SendAddonMessage = function(prefix, text, channel)
		local result = S.sendResult
		if type(result) == "function" then
			result = result(text)
		end
		if result == 0 then
			S.sent[#S.sent + 1] = { prefix = prefix, text = text, channel = channel, sender = S.sender }
		end
		return result
	end,
	SendChatMessage = function(text, channel)
		S.announced[#S.announced + 1] = { text = text, channel = channel }
	end,
	RegisterAddonMessagePrefix = function(prefix)
		S.prefixes[prefix] = true
		return 0
	end,
}

local newFrame = assert(loadfile("tests/stub_frames.lua"))()
local applyTemplate = (assert(loadfile("tests/stub_ui.lua"))())(S, newFrame);
(assert(loadfile("tests/stub_codec.lua"))())(S)

CreateFrame = function(kind, name, parent, template)
	local frame = newFrame()
	frame.kind, frame.name, frame.parent, frame.template = kind, name, parent, template
	if kind == "EditBox" then
		frame.Click = nil
	end
	if template then
		applyTemplate(frame, template)
	end
	if name then
		_G[name] = frame
	end
	S.frames[#S.frames + 1] = frame
	return frame
end

S.items, S.loot, S.cursor = {}, {}, {}
-- The player can use every item unless a test sets S.canUse to false or nil-valued "unknown".
S.canUse = true
C_PlayerInfo = {
	CanUseItem = function()
		return S.canUse
	end,
}
C_Item = {
	GetItemInfo = function(link)
		local info = S.items[link]
		if info == false then
			return nil
		end
		info = info or {}
		return info.name or "Test Item",
			link,
			info.quality or 4,
			info.ilvl or 81,
			info.req or 60,
			"Armor",
			"Cloth",
			1,
			"INVTYPE_CHEST",
			"Interface\\Icons\\INV_Misc_QuestionMark",
			info.price or 0,
			info.class or 4,
			info.subclass or 0
	end,
	GetItemInventoryTypeByID = function()
		return 17
	end,
	GetItemQualityColor = function()
		return 0.64, 0.21, 0.93
	end,
}
date = os.date
GetNumLootItems = function()
	return #S.loot
end
GetLootSlotLink = function(slot)
	return S.loot[slot] or nil
end
GetCursorInfo = function()
	return S.cursor.kind, S.cursor.id, S.cursor.link
end
ClearCursor = function()
	S.cursor = {}
end
GetCursorPosition = function()
	return S.cursorX or 500, S.cursorY or 500
end
SlashCmdList = {}

function S.setGroup(names, realms)
	S.members = { player = "Me" }
	S.realms = realms or {}
	for index, name in ipairs(names or {}) do
		S.members["party" .. index] = name
	end
end

function S.fire(event, ...)
	for _, frame in ipairs(S.frames) do
		if frame.events[event] and frame.scripts.OnEvent then
			frame.scripts.OnEvent(frame, event, ...)
		end
	end
end

function S.advance(seconds)
	S.clock = S.clock + (seconds or 0)
	for _, frame in ipairs(S.frames) do
		if frame.scripts.OnUpdate then
			frame.scripts.OnUpdate(frame, seconds or 0)
		end
	end
end

-- The client loads saved variables (ADDON_LOADED) before the world loads (PLAYER_LOGIN).
function S.login()
	S.fire("ADDON_LOADED", "Hoardmark")
	S.fire("PLAYER_LOGIN")
end

function S.load(...)
	local ns = {}
	_G.LootRollDB = nil
	_G.HoardmarkDB = nil
	_G.Hoardmark = ns
	S.frames, S.sent, S.announced, S.chat = {}, {}, {}, {}
	for _, file in ipairs({ ... }) do
		assert(loadfile(file))()
	end
	-- Headless default: the dev override stays off unless a test sets ns.dev.owner.
	if ns.dev then
		ns.dev.owner = ""
	end
	if ns.tx then
		ns.tx.reset()
	end
	return ns
end

-- Load every file the .toc lists, in order, so tests track the shipped manifest.
function S.tocFiles()
	local files = {}
	for line in io.lines("Hoardmark.toc") do
		if line:match("%.lua%s*$") then
			files[#files + 1] = (line:gsub("%s+$", ""))
		end
	end
	return files
end

function S.fullLoad()
	local spread = table.unpack or unpack
	return S.load(spread(S.tocFiles()))
end

return S
