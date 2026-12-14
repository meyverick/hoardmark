-- ilvl.lua -- session-ephemeral item level and addon-version presence.
-- Every member reports its own overall average item level; the Master Looter keeps
-- per-raider current and session-max plus the reported addon version. Nothing here
-- persists in SavedVariables and nothing rides the ledger snapshots: the map is
-- rebuilt every session from live pushes and Sync/Verify pulls. Honest reporters
-- are assumed; reports are format-checked only and never feed cost math.

local ns = _G.Hoardmark

local ilvl = {
	WINDOW = 5, -- Sync/Verify completion window in seconds
	MAX_LEVEL = 100000, -- reports at or above this are dropped as absurd
}
ns.ilvl = ilvl

ilvl.entries = {} -- [canonical Name-Realm] = { cur, max, at, version }
ilvl.lastSent = nil -- last broadcast level text ("%.2f"), change detection
ilvl.dirty = false -- local level differs from lastSent, or last read was incomplete
ilvl.syncUntil = nil -- Sync completion deadline or nil
ilvl.verifyUntil = nil -- Verify completion deadline or nil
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

-- This client's own overall level, or nil while the cache warms up.
function ilvl.ownLevel()
	local get = _G.GetAverageItemLevel
	if type(get) ~= "function" then
		return nil
	end
	local ok, overall = pcall(get)
	if not ok then
		return nil
	end
	if ns.readable then
		overall = ns.readable(overall)
	end
	if type(overall) ~= "number" then
		return nil
	end
	if not (overall > 0) or overall >= ilvl.MAX_LEVEL then
		return nil
	end
	return overall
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

-- Record a report. Level must be a sane positive number; the version rides
-- along raw and is parsed at comparison time. Max never decreases.
function ilvl.record(name, level, version)
	name = ns.canonical(name)
	if type(name) ~= "string" then
		return false
	end
	if type(level) ~= "number" or not (level > 0) or level >= ilvl.MAX_LEVEL then
		return false
	end
	local normVersion = type(version) == "string" and version ~= "" and version or nil
	local entry = ilvl.entries[name]
	if not entry then
		entry = {}
		ilvl.entries[name] = entry
	end
	local changed = entry.cur ~= level or (entry.max or 0) < level or entry.version ~= normVersion
	entry.cur = level
	entry.max = math.max(entry.max or 0, level)
	entry.at = ns.now()
	entry.version = normVersion
	if changed and ns.dispatch then
		ns.dispatch("ILVL_CHANGED", name)
	end
	return true
end

-- Record our own live level locally, solo included. Never transmits. A
-- readable level that differs from the last broadcast (or an unreadable one)
-- marks the entry dirty for the combat-end catch-up.
function ilvl.recordOwn()
	local level = ilvl.ownLevel()
	if not level then
		ilvl.dirty = true
		return false
	end
	if not ilvl.record(ns.playerName(), level, ilvl.ownVersion()) then
		ilvl.dirty = true
		return false
	end
	ilvl.dirty = ilvl.lastSent ~= string.format("%.2f", level)
	return true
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

-- Broadcast our own level (recording it locally first so our row stays live
-- even solo). Skips when unchanged unless forced; never sends without a
-- group channel; wire shape stays byte-identical.
function ilvl.sendIlvl(force)
	ilvl.recordOwn()
	if not ns.channel() then
		return false
	end
	local level = ilvl.ownLevel()
	if not level then
		return false
	end
	local text = string.format("%.2f", level)
	if not force and ilvl.lastSent == text then
		ilvl.dirty = false
		return false
	end
	if not send("ILVL", { text, ilvl.ownVersion() }) then
		ilvl.dirty = true
		return false
	end
	ilvl.lastSent = text
	ilvl.dirty = false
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

-- Host-only pulls. Each opens a five-second completion window the Standings
-- view reads; silent members resolve to waiting/no-addon marks at its end.
local function request(kind)
	if not ns.canHost or not ns.canHost() then
		return false
	end
	if not ns.channel() then
		return false
	end
	if not send(kind, { ns.newNonce() }) then
		return false
	end
	if kind == "REQILVL" then
		ilvl.syncUntil = ns.now() + ilvl.WINDOW
	else
		ilvl.verifyUntil = ns.now() + ilvl.WINDOW
	end
	return true
end

function ilvl.requestSync()
	return request("REQILVL")
end

function ilvl.requestVerify()
	return request("REQVER")
end

function ilvl.reset()
	ilvl.entries, ilvl.lastSent, ilvl.dirty = {}, nil, false
	ilvl.syncUntil, ilvl.verifyUntil, ilvl.seenReq = nil, nil, {}
	if ns.dispatch then
		ns.dispatch("ILVL_CHANGED")
	end
end

function ilvl.onIlvl(sender, fields)
	ilvl.record(sender, tonumber(fields[1]), fields[2])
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

function ilvl.onReqIlvl(_, fields)
	if rememberNonce(fields[1]) then
		ilvl.sendIlvl(true)
	end
end

function ilvl.onReqVer(_, fields)
	if rememberNonce(fields[1]) then
		ilvl.sendVer()
	end
end

ns.msgHandlers.ILVL = ilvl.onIlvl
ns.msgHandlers.VER = ilvl.onVer
ns.msgHandlers.REQILVL = ilvl.onReqIlvl
ns.msgHandlers.REQVER = ilvl.onReqVer

-- Live triggers: gear changes push, roster/world transitions push on join,
-- the host pulls on login and on loot-method takeover, and leaving the group
-- clears the session map.
local function inCombat()
	local call = _G.InCombatLockdown
	if type(call) ~= "function" then
		return false
	end
	local ok, value = pcall(call)
	return ok and ns.readable(value) == true
end

ns.on("PLAYER_AVG_ITEM_LEVEL_UPDATE", function()
	if inCombat() then
		ilvl.recordOwn()
		return
	end
	ilvl.sendIlvl(false)
end)

-- Combat end: catch up exactly once when dirty or previously incomplete;
-- a clean, unchanged client transmits nothing.
ns.on("PLAYER_REGEN_ENABLED", function()
	ilvl.recordOwn()
	if not ns.channel() then
		return
	end
	if ilvl.dirty then
		ilvl.sendIlvl(false)
	end
end)

local function pushOnPresence()
	if not ns.channel() then
		ilvl.reset()
		ilvl.recordOwn()
		return
	end
	ilvl.sendIlvl(false)
end

ns.on("GROUP_ROSTER_UPDATE", pushOnPresence)
ns.on("PLAYER_ENTERING_WORLD", pushOnPresence)

local function pullAsHost()
	ilvl.recordOwn()
	if ns.canHost and ns.canHost() then
		ilvl.requestSync()
		ilvl.requestVerify()
	end
end

ns.on("PLAYER_LOGIN", pullAsHost)
ns.on("PARTY_LOOT_METHOD_CHANGED", pullAsHost)
