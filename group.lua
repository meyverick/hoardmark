-- group.lua -- roster, canonical Name-Realm identity, Master Looter resolve and host authority.
-- Every client read of a unit value goes through `readable`, so a secret-restricted value
-- fails closed (nil) instead of throwing.

local ns = _G.Hoardmark

local PARTY_SLOTS = 4
local RAID_SLOTS = 40
local PARTY_CATEGORY_INSTANCE = _G.LE_PARTY_CATEGORY_INSTANCE or 2

-- The value, or nil when the client seals it from addons.
local function readable(value)
	if value == nil then
		return nil
	end
	local secret = _G.issecretvalue
	if secret and secret(value) then
		return nil
	end
	local access = _G.canaccessvalue
	if access and not access(value) then
		return nil
	end
	return value
end
ns.readable = readable

local function realmOrDefault(realm)
	realm = readable(realm)
	if type(realm) == "string" and realm ~= "" then
		return realm
	end
	local normalized = _G.GetNormalizedRealmName and readable(GetNormalizedRealmName())
	if type(normalized) == "string" and normalized ~= "" then
		return normalized
	end
	return nil
end

-- Canonical "Name-Realm" for a unit token, nil when unknown or sealed. UnitFullName keeps
-- surnames apart from the realm; the normalized realm covers servers that return bare names.
function ns.fullName(token)
	if not UnitExists(token) then
		return nil
	end
	local name, realm = UnitFullName(token)
	name = readable(name)
	if type(name) ~= "string" or name == "" or name == "Unknown" then
		return nil
	end
	realm = realmOrDefault(realm)
	if realm then
		return name .. "-" .. realm
	end
	return name
end

-- Canonical key of an arbitrary sender string: add the local realm to a bare name.
function ns.canonical(name)
	if type(name) ~= "string" or name == "" then
		return nil
	end
	if name:find("-", 1, true) then
		return name
	end
	local realm = realmOrDefault(nil)
	return realm and (name .. "-" .. realm) or name
end

function ns.sameCharacter(a, b)
	a, b = ns.canonical(a), ns.canonical(b)
	return a ~= nil and b ~= nil and a:lower() == b:lower()
end

function ns.bareName(name)
	if type(name) ~= "string" then
		return name
	end
	return name:match("^([^-]+)") or name
end

function ns.channel()
	if _G.IsInGroup and IsInGroup(PARTY_CATEGORY_INSTANCE) then
		return "INSTANCE_CHAT"
	end
	if UnitExists("raid1") then
		return "RAID"
	end
	if UnitExists("party1") then
		return "PARTY"
	end
	return nil
end

function ns.inGroup()
	return ns.channel() ~= nil
end

function ns.playerName()
	return ns.fullName("player")
end

function ns.roster()
	local members = {}
	for index = 1, RAID_SLOTS do
		local token = "raid" .. index
		local name = ns.fullName(token)
		if name then
			members[#members + 1] = { token = token, name = name }
		end
	end
	if #members == 0 then
		for index = 1, PARTY_SLOTS do
			local token = "party" .. index
			local name = ns.fullName(token)
			if name then
				members[#members + 1] = { token = token, name = name }
			end
		end
	end
	return members
end

function ns.isGroupMember(name)
	if ns.sameCharacter(name, ns.playerName()) then
		return true
	end
	for _, member in ipairs(ns.roster()) do
		if ns.sameCharacter(name, member.name) then
			return true
		end
	end
	return false
end

function ns.senderToken(name)
	if ns.sameCharacter(name, ns.playerName()) then
		return "player"
	end
	for _, member in ipairs(ns.roster()) do
		if ns.sameCharacter(name, member.name) then
			return member.token
		end
	end
	return nil
end

-- Trial accounts cannot send addon messages or override Blizzard's loot assignment.
function ns.isTrial()
	local trial = _G.IsTrialAccount and IsTrialAccount()
	local veteran = _G.IsVeteranTrialAccount and IsVeteranTrialAccount()
	return trial == true or veteran == true
end

local function masterLooterValue()
	local enums = _G.Enum
	local value = enums and enums.LootMethod and enums.LootMethod.Masterlooter
	return value == nil and 2 or value
end

-- Party id 0 names the player (client convention); raid ids are 1-based tokens.
local function idIsPlayer(prefix, id)
	if prefix == "party" and id == 0 then
		return true
	end
	if type(id) ~= "number" or id < 1 then
		return false
	end
	return UnitIsUnit("player", prefix .. id) == true
end

local function overrideActive()
	local override = ns.hostOverride
	return override ~= nil and override.enabled() == true
end

-- { method, partyID, raidID, isMasterLooter } from the live loot method.
function ns.resolveMasterLooter()
	local method, partyID, raidID = C_PartyInfo.GetLootMethod()
	local info = { method = method, partyID = partyID, raidID = raidID, isMasterLooter = false }
	if ns.isTrial() then
		return info
	end
	if overrideActive() then
		info.isMasterLooter = ns.hostOverride.isOwner(ns.playerName()) == true
		return info
	end
	if method ~= masterLooterValue() then
		return info
	end
	info.isMasterLooter = idIsPlayer("raid", raidID) or idIsPlayer("party", partyID)
	return info
end

-- Canonical name of the resolved Master Looter, nil outside Master Loot.
function ns.masterLooterName()
	local method, partyID, raidID = C_PartyInfo.GetLootMethod()
	if method ~= masterLooterValue() then
		return nil
	end
	if type(raidID) == "number" and raidID > 0 then
		return ns.fullName("raid" .. raidID)
	end
	if partyID == 0 then
		return ns.playerName()
	end
	if type(partyID) == "number" and partyID > 0 then
		return ns.fullName("party" .. partyID)
	end
	return nil
end

-- True only for the authorized host: the injected override owner or the resolved Master Looter.
function ns.isHostSender(sender)
	if type(sender) ~= "string" or sender == "" then
		return false
	end
	if overrideActive() then
		return ns.hostOverride.isOwner(sender) == true
	end
	local host = ns.masterLooterName()
	return host ~= nil and ns.sameCharacter(sender, host)
end

function ns.canHost()
	if not ns.inGroup() or ns.isTrial() then
		return false
	end
	return ns.resolveMasterLooter().isMasterLooter
end

function ns.groupRole(name)
	if type(name) ~= "string" or name == "" or not _G.UnitGroupRolesAssigned then
		return nil
	end
	local function roleIf(unit)
		if UnitExists(unit) and ns.sameCharacter(ns.fullName(unit), name) then
			local role = UnitGroupRolesAssigned(unit)
			return (role == "TANK" or role == "HEALER" or role == "DAMAGER") and role or nil
		end
	end
	local r = roleIf("player")
	if r then
		return r
	end
	if UnitExists("raid1") then
		for i = 1, 40 do
			r = roleIf("raid" .. i)
			if r then
				return r
			end
		end
	elseif UnitExists("party1") then
		for i = 1, 4 do
			r = roleIf("party" .. i)
			if r then
				return r
			end
		end
	end
	return nil
end

-- Dev-only diagnostic: ML id base and name reads. Not one of the eight user commands.
ns.commands.debug = function()
	local info = ns.resolveMasterLooter()
	ns.print(
		"lootMethod="
			.. tostring(info.method)
			.. " partyID="
			.. tostring(info.partyID)
			.. " raidID="
			.. tostring(info.raidID)
			.. " isML="
			.. tostring(info.isMasterLooter)
	)
	ns.print("UnitName=" .. tostring(UnitName("player")) .. " fullName=" .. tostring(ns.playerName()))
end
