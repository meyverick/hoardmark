-- ilvl.lua -- addon-version presence only (task 3.1).
-- Item levels, specs and professions arrive through the member-facts library
-- (facts.lua); this module keeps the version map the standings mismatch badge
-- and the start gate read: one session-ephemeral entry per member holding the
-- reported addon version. Nothing persists in SavedVariables; leaving the
-- group clears every peer entry. VER/REQVER traffic is Hoardmark's own.

local ns = _G.Hoardmark

local ilvl = {}
ns.ilvl = ilvl

ilvl.entries = {} -- [canonical Name-Realm] = { version, at }
ilvl.seenReq = {} -- recent pull nonces, duplicate suppression

-- Strict MAJOR.MINOR.PATCH, full-string match. Returns a tuple or nil.
function ilvl.parseVersion(text)
	if type(text) ~= "string" then
		return nil
	end
	local major, minor, patch = text:match("^(%d+)%.(%d+)%.(%d+)$")
	if not major then
		return nil
	end
	return { tonumber(major), tonumber(minor), tonumber(patch) }
end

-- Tuple compare: -1 below, 0 equal, 1 above.
function ilvl.compareVersions(left, right)
	for index = 1, 3 do
		if left[index] ~= right[index] then
			return left[index] < right[index] and -1 or 1
		end
	end
	return 0
end

-- This client's own addon version string, "" when unreadable.
function ilvl.ownVersion()
	local addons = _G.C_AddOns
	if type(addons) ~= "table" or type(addons.GetAddOnMetadata) ~= "function" then
		return ""
	end
	local ok, value = pcall(addons.GetAddOnMetadata, ns.ADDON, "Version")
	if not ok or type(value) ~= "string" then
		return ""
	end
	return value
end

-- Highest parsed version heard in the group, own copy included. Unknown
-- reporters (unparseable or absent versions) never move it.
function ilvl.groupMax()
	local best = ilvl.parseVersion(ilvl.ownVersion())
	for _, entry in pairs(ilvl.entries) do
		local version = ilvl.parseVersion(entry.version)
		if version and (not best or ilvl.compareVersions(best, version) < 0) then
			best = version
		end
	end
	return best
end

-- True when the member's parsed version ranks below the group max.
function ilvl.isOutdated(name)
	local entry = ilvl.entries[ns.canonical(name) or ""]
	if not entry then
		return false
	end
	local version = ilvl.parseVersion(entry.version)
	if not version then
		return false
	end
	local best = ilvl.groupMax()
	if not best then
		return false
	end
	return ilvl.compareVersions(version, best) < 0
end

local function send(kind, fields)
	if not ns.channel() or not ns.tx then
		return false
	end
	local text = ns.encode(kind, fields)
	if not text then
		return false
	end
	ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
	return true
end

function ilvl.sendVer()
	if not ns.channel() then
		return false
	end
	return send("VER", { ilvl.ownVersion() })
end

local function rememberNonce(nonce)
	if type(nonce) ~= "string" or nonce == "" then
		return true
	end
	for _, seen in ipairs(ilvl.seenReq) do
		if seen == nonce then
			return false
		end
	end
	ilvl.seenReq[#ilvl.seenReq + 1] = nonce
	while #ilvl.seenReq > 8 do
		table.remove(ilvl.seenReq, 1)
	end
	return true
end

-- Host-only version pull; replies land in the entries map via VER and refresh
-- the Standings badges through ILVL_CHANGED.
function ilvl.requestVerify()
	if not ns.canHost or not ns.canHost() then
		return false
	end
	if not ns.channel() then
		return false
	end
	if not send("REQVER", { ns.newNonce() }) then
		return false
	end
	return true
end

function ilvl.reset()
	ilvl.entries, ilvl.seenReq = {}, {}
	if ns.dispatch then
		ns.dispatch("ILVL_CHANGED")
	end
end

function ilvl.onVer(sender, fields)
	local name = ns.canonical(sender)
	if type(name) ~= "string" then
		return
	end
	local normVersion = type(fields[1]) == "string" and fields[1] ~= "" and fields[1] or nil
	local entry = ilvl.entries[name]
	local changed = entry == nil or entry.version ~= normVersion
	if not entry then
		entry = {}
		ilvl.entries[name] = entry
	end
	if normVersion then
		entry.version = normVersion
	end
	entry.at = ns.now()
	if changed and ns.dispatch then
		ns.dispatch("ILVL_CHANGED", name)
	end
end

function ilvl.onReqVer(_, fields)
	if rememberNonce(fields[1]) then
		ilvl.sendVer()
	end
end

ns.msgHandlers.VER = ilvl.onVer
ns.msgHandlers.REQVER = ilvl.onReqVer

-- Presence triggers: joining a group announces our version; leaving clears
-- the session map; the host pulls versions on login and loot-method takeover.
local function onPresence()
	if not ns.channel() then
		ilvl.reset()
		return
	end
	ilvl.sendVer()
end

ns.on("GROUP_ROSTER_UPDATE", onPresence)
ns.on("PLAYER_ENTERING_WORLD", onPresence)

local function pullAsHost()
	if ns.canHost and ns.canHost() then
		ilvl.requestVerify()
	end
end

ns.on("PLAYER_LOGIN", pullAsHost)
ns.on("PARTY_LOOT_METHOD_CHANGED", pullAsHost)
