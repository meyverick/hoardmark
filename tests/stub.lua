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
	LootSlotType = { None = 0, Item = 1, Money = 2, Currency = 3 },
	SendAddonMessageResult = {
		Success = 0,
		InvalidPrefix = 1,
		InvalidMessage = 2,
		AddonMessageThrottle = 3,
		InvalidChatType = 4,
		NotInGroup = 5,
		TargetRequired = 6,
		InvalidChannel = 7,
		ChannelThrottle = 8,
		GeneralError = 9,
		NotInGuild = 10,
		AddOnMessageLockdown = 11,
		TargetOffline = 12,
	},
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

IsInGuild = function()
	if S.inGuild ~= nil then
		return S.inGuild == true
	end
	local g = type(S.guild) == "function" and S.guild("player") or S.guild
	return type(g) == "string" and g ~= ""
end

GetGuildInfo = function(unit)
	if type(S.guild) == "function" then
		return S.guild(unit)
	end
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
	return name, S.professionIcons and S.professionIcons[name], S.professionRanks and S.professionRanks[name]
end

-- Forever trait / dual-spec / skill-line fixtures. `S.traitFixture` (set via S.setTraits)
-- is `{ trees = {"Arms", "Fury", "Protection"}, spent = { {31, 20, 0}, {0, 5, 46} },
-- activeGroup = 1, numGroups = 2, initialized = true, configIDs = {101, 102},
-- treeID = 1482, groupIDs = {1101, 1102, 1103}, inspect = { trees = {...}, spent = {...} } }`.
-- With no fixture installed, `_G.C_Traits` stays absent so legacy-spec tests keep
-- exercising the documented C_Traits-absent fallback exactly as before.
S.traitFixture = nil
S.numSkillLines = nil -- nil reads as 1 (initialized); 0 mimics skill lines not yet loaded.
S.inspectValid = false
S.notifyInspectCalls, S.clearInspectCalls = {}, 0
C_SkillInfo = {
	GetNumSkillLines = function()
		return S.numSkillLines or 1
	end,
	GetSkillLineInfo = function(index)
		if index == 1 and (S.numSkillLines or 1) > 0 then
			return { name = "Skills" }
		end
		return nil
	end,
}
GetNumSpecGroups = function()
	local fixture = S.traitFixture
	if not fixture then
		return 1
	end
	return fixture.numGroups or #(fixture.spent or {})
end
Constants = Constants or {}
Constants.TraitConsts = { INSPECT_TRAIT_CONFIG_ID = -1 }
UnitGUID = function(token)
	if S.guids and S.guids[token] ~= nil then
		return S.guids[token]
	end
	return "guid-" .. tostring(S.members[token] or token)
end
UnitIsDeadOrGhost = function(token)
	if S.dead and S.dead[token] then
		return true
	end
	return S.deadNames ~= nil and S.deadNames[S.members[token]] == true
end
CanInspect = function(token)
	return S.members[token] ~= nil and not (S.noInspect and S.noInspect[token])
end
NotifyInspect = function(token)
	S.notifyInspectCalls[#S.notifyInspectCalls + 1] = { token = token, at = S.clock }
	if S.inspectOnNotify then
		S.inspectOnNotify(token)
	end
	local hooks = S._globalHooks and S._globalHooks["NotifyInspect"]
	if hooks then
		for _, hook in ipairs(hooks) do
			hook(token)
		end
	end
end
ClearInspectPlayer = function()
	S.clearInspectCalls = S.clearInspectCalls + 1
	S.inspectValid = false
end

local function traitConfigIndex(fixture, configID)
	if configID == -1 then
		return 1
	end
	for index, candidate in ipairs(fixture.configIDs or { 101, 102 }) do
		if candidate == configID then
			return index
		end
	end
	return nil
end

local function traitTrees(fixture)
	if S.inspectValid and fixture.inspect and fixture.inspect.trees then
		return fixture.inspect.trees
	end
	return fixture.trees
end

-- Install the Forever C_Traits + dual-spec C_SpecializationInfo surface for a fixture.
-- Existing C_SpecializationInfo fields (legacy test stubs) are preserved and merged.
function S.setTraits(fixture)
	S.traitFixture = fixture
	_G.C_Traits = {
		GetConfigInfo = function(configID)
			local current = S.traitFixture
			if not current then
				return nil
			end
			if configID == -1 then
				if not current.inspect then
					return nil
				end
				return { treeIDs = { current.inspect.treeID or current.treeID or 1482 } }
			end
			if traitConfigIndex(current, configID) then
				return { treeIDs = { current.treeID or 1482 } }
			end
			return nil
		end,
		GetGroupDisplayInfoByTreeID = function()
			local current = S.traitFixture
			if not current then
				return {}
			end
			if current.displaysOverride ~= nil then
				return current.displaysOverride
			end
			local trees = traitTrees(current)
			if type(trees) ~= "table" then
				return {}
			end
			local out = {}
			for index, name in ipairs(trees) do
				out[#out + 1] = {
					groupID = (current.groupIDs or { 1101, 1102, 1103 })[index],
					orderIndex = index,
					displayName = name,
				}
			end
			return out
		end,
		GetGroupCurrencyInfo = function(configID, groupIDs)
			local current = S.traitFixture
			if not current or type(groupIDs) ~= "table" then
				return {}
			end
			if current.currencyOverride ~= nil then
				return current.currencyOverride
			end
			local spentGroups = current.spent or {}
			if configID == -1 then
				spentGroups = (current.inspect and current.inspect.spent) or {}
			end
			local groupIndex = traitConfigIndex(current, configID) or 1
			local spent = spentGroups[groupIndex] or {}
			local out = {}
			for _, groupID in ipairs(groupIDs) do
				local treeIndex = 1
				for index, candidate in ipairs(current.groupIDs or { 1101, 1102, 1103 }) do
					if candidate == groupID then
						treeIndex = index
					end
				end
				if (spent[treeIndex] or 0) > 0 then
					out[#out + 1] =
						{ traitNodeGroupID = groupID, currencyInfos = { { spent = spent[treeIndex] or 0 } } }
				end
			end
			return out
		end,
		HasValidInspectData = function()
			return S.inspectValid == true
		end,
	}
	local info = _G.C_SpecializationInfo
	if type(info) ~= "table" then
		info = {}
		_G.C_SpecializationInfo = info
	end
	info.GetActiveSpecGroup = function()
		local current = S.traitFixture
		return current and current.activeGroup or 1
	end
	info.GetCombatConfigIDForSpecGroup = function(groupIndex)
		local current = S.traitFixture
		return current and (current.configIDs or { 101, 102 })[groupIndex] or nil
	end
	info.IsInitialized = function()
		local current = S.traitFixture
		return current ~= nil and current.initialized ~= false
	end
end

function S.clearTraits()
	S.traitFixture = nil
	_G.C_Traits = nil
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
	SendAddonMessage = function(prefix, text, channel, target)
		local result = S.sendResult
		if type(result) == "function" then
			result = result(text, channel, target)
		end
		if result == 0 then
			S.sent[#S.sent + 1] =
				{ prefix = prefix, text = text, channel = channel, target = target, sender = S.sender }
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
(assert(loadfile("tests/stub_codec.lua"))())(S);
(assert(loadfile("tests/stub_items.lua"))())(S);
(assert(loadfile("tests/stub_facts.lua"))())(S)

CreateFrame = function(kind, name, parent, template)
	local frame = newFrame(kind)
	frame.name, frame.parent, frame.template = name, parent, template
	if parent and parent._children then
		parent._children[#parent._children + 1] = frame
	end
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

date = os.date
GetNumLootItems = function()
	return #S.loot
end
GetLootSlotLink = function(slot)
	return S.loot[slot] or nil
end
-- Loot threshold/source fixtures: S.lootThreshold (default 1), S.lootQualities[slot],
-- S.lootTypes[slot], S.lootSources[slot] (string guid), S.lootSourceAvailable=false for nil.
GetLootThreshold = function()
	return S.lootThreshold or 1
end
GetLootSlotType = function(slot)
	if S.lootTypes and S.lootTypes[slot] ~= nil then
		return S.lootTypes[slot]
	end
	local link = S.loot[slot]
	if link then
		return Enum.LootSlotType.Item
	end
	if link == false then
		return Enum.LootSlotType.Money
	end
	return Enum.LootSlotType.None
end
GetLootSlotInfo = function(slot)
	local link = S.loot[slot]
	if not link then
		return "Interface\\Icons\\INV_Misc_Coin_01", nil, 1, nil, 0, false, false, nil, false, true
	end
	local info = S.items[link]
	if info == false then
		info = nil
	end
	if info == nil then
		local id = tonumber(link:match("item:(%d+)"))
		info = id and S.items[id] or nil
		if info == false then
			info = nil
		end
	end
	local quality = (S.lootQualities and S.lootQualities[slot]) or (info and info.quality) or 4
	local name = (info and info.name) or link:match("%[(.-)%]") or "Test Item"
	return "Interface\\Icons\\INV_Misc_QuestionMark", name, 1, nil, quality, false, false, nil, true, false
end
GetLootSourceInfo = function(slot)
	if S.lootSourceAvailable == false then
		return nil
	end
	local source = S.lootSources and S.lootSources[slot]
	if source ~= nil then
		if type(source) == "table" then
			return source[1], 1
		end
		return source, 1
	end
	return "source-slot-" .. slot, 1
end
-- Master Loot fixtures: S.masterLootCandidates[slot] = { name-or-sealed, ... } in candidate
-- index order; S.giveMasterLootCalls records { slot, candidateId } and GiveMasterLoot runs the
-- registered "GiveMasterLoot" hooks after recording, without clearing the slot (the client clears
-- asynchronously: tests fire LOOT_SLOT_CLEARED themselves, or LOOT_CLOSED for a failed assignment).
-- MAX_RAID_MEMBERS mirrors the client constant.
MAX_RAID_MEMBERS = 40
S.masterLootCandidates, S.giveMasterLootCalls = {}, {}
S._globalHooks = S._globalHooks or {}
GetMasterLootCandidate = function(slot, index)
	if type(slot) ~= "number" or type(index) ~= "number" or index < 1 or index > MAX_RAID_MEMBERS then
		return nil
	end
	local candidates = S.masterLootCandidates[slot]
	local name = candidates and candidates[index]
	if name == nil or name == "" then
		return nil
	end
	return name, "Warrior", "WARRIOR"
end
IsMasterLooter = function()
	return S.isMasterLooter == true
end
GiveMasterLoot = function(slot, candidateId)
	S.giveMasterLootCalls[#S.giveMasterLootCalls + 1] = { slot = slot, candidateId = candidateId }
	local hooks = S._globalHooks["GiveMasterLoot"]
	if hooks then
		for _, hook in ipairs(hooks) do
			hook(slot, candidateId)
		end
	end
end
-- hooksecurefunc(name, fn) queues a post-hook the named stub global runs after itself (only
-- GiveMasterLoot dispatches today); hooksecurefunc(table, method, fn) wraps the method so fn
-- runs after the original with the same arguments and the original's returns pass through.
hooksecurefunc = function(target, method, fn)
	if type(target) == "string" then
		if type(method) ~= "function" then
			return
		end
		local hooks = S._globalHooks[target]
		if not hooks then
			hooks = {}
			S._globalHooks[target] = hooks
		end
		hooks[#hooks + 1] = method
		return
	end
	if type(target) ~= "table" or type(method) ~= "string" or type(fn) ~= "function" then
		return
	end
	local original = target[method]
	if type(original) ~= "function" then
		return
	end
	local spread = table.unpack or unpack
	target[method] = function(self, ...)
		local results = { original(self, ...) }
		fn(self, ...)
		return spread(results)
	end
end
-- Trade completion fixtures: S.tradeCompleteType makes GetGameMessageInfo(that type)
-- return "ERR_TRADE_COMPLETE"; the global message string matches UI_INFO_MESSAGE text.
ERR_TRADE_COMPLETE = "Trade complete."
GetGameMessageInfo = function(errorType)
	if S.tradeCompleteType ~= nil and errorType == S.tradeCompleteType then
		return "ERR_TRADE_COMPLETE"
	end
	return nil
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
	local before = {}
	for _, name in pairs(S.members) do
		before[name] = true
	end
	S.members = { player = "Me" }
	S.realms = realms or {}
	for index, name in ipairs(names or {}) do
		S.members["party" .. index] = name
	end
	if S._onRosterChanged then
		S._onRosterChanged(before)
	end
end

function S.fireWidget(self, event, ...)
	if self and self.scripts and self.scripts[event] then
		self.scripts[event](self, ...)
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
	_G.HoardmarkChar = nil
	_G.Hoardmark = ns
	S.frames, S.sent, S.announced, S.chat = {}, {}, {}, {}
	for _, file in ipairs({ ... }) do
		assert(loadfile(file))()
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
