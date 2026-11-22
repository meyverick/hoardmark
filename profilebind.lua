-- profilebind.lua -- sticky, evidence-gated standings profile binding.
-- Remembers the last bound profile key per character in HoardmarkChar.lastKey and only changes
-- key on a settled guild reading (not in a guild, or a non-empty guild name). Leaving a remembered
-- guild key needs the not-in-guild reading to hold for LEAVE_WINDOW seconds. Key switches wait
-- for any open draw to finish, announce once naming both profiles, and never delete either profile.
-- This module is the single source of the profile key formats.

local ns = _G.Hoardmark

local pb = {
	FAST_INTERVAL = 2,
	FAST_WINDOW = 20,
	SLOW_INTERVAL = 30,
	LOADING_NOTICE = 30,
	LEAVE_WINDOW = 15,
}
ns.profilebind = pb

local active = false
local elapsed = 0
local sinceCheck = 0
local loadingElapsed = 0
local warnedUnavailable = false
local leaveSince = nil

function pb.guildKey(guild, realm, faction)
	return "guild:" .. guild .. "-" .. realm .. "-" .. faction
end

function pb.localKey(playerName, faction)
	return "local:" .. tostring(playerName or "unknown") .. "-" .. faction
end

-- Pure guild-settlement reading from explicit environment fields.
-- env = { inGuild = boolean, guildName = string|nil, guildKey = string|nil, localKey = string }
-- A not-in-guild reading is marked `leaving` so leaving a guild key can be held until it is stable.
function pb.reading(env)
	if type(env) ~= "table" then
		return { settled = false }
	end
	if env.inGuild == false then
		return { settled = true, key = env.localKey, leaving = true }
	end
	if type(env.guildName) == "string" and env.guildName ~= "" and type(env.guildKey) == "string" then
		return { settled = true, key = env.guildKey }
	end
	return { settled = false }
end

-- Pure binding transition: returns "bind", "loading", "keep", "hold", "switch", or "defer".
-- "hold" keeps a remembered guild key while a not-in-guild reading has not yet been stable.
function pb.plan(remembered, reading, drawOpen, leaveStable)
	local hasKey = type(remembered) == "string" and remembered ~= ""
	if type(reading) ~= "table" or not reading.settled then
		return hasKey and "keep" or "loading"
	end
	if not hasKey then
		return "bind"
	end
	if reading.key == remembered then
		return "keep"
	end
	if reading.leaving and not leaveStable and remembered:find("^guild:") then
		return "hold"
	end
	if drawOpen then
		return "defer"
	end
	return "switch"
end

-- Live reading from client globals. Require settled realm, faction and character identity so
-- early ADDON_LOADED never binds synthetic "Realm", "Neutral", or "unknown" profile keys.
function pb.settled()
	local realm = _G.GetNormalizedRealmName and GetNormalizedRealmName() or nil
	local faction = _G.UnitFactionGroup and UnitFactionGroup("player") or nil
	local playerName = (ns.playerName and ns.playerName()) or (_G.UnitName and UnitName("player")) or nil
	if
		type(realm) ~= "string"
		or realm == ""
		or type(faction) ~= "string"
		or faction == ""
		or faction == "Neutral"
		or type(playerName) ~= "string"
		or playerName == ""
		or playerName == "Unknown"
		or playerName == "unknown"
	then
		return { settled = false }
	end
	local inGuild = _G.IsInGuild and IsInGuild() == true or false
	local guildName = _G.GetGuildInfo and GetGuildInfo("player") or nil
	local gKey = (type(guildName) == "string" and guildName ~= "") and pb.guildKey(guildName, realm, faction) or nil
	local lKey = pb.localKey(playerName, faction)
	return pb.reading({
		inGuild = inGuild,
		guildName = guildName,
		guildKey = gKey,
		localKey = lKey,
	})
end

local function charStore()
	if type(_G.HoardmarkChar) ~= "table" then
		_G.HoardmarkChar = {}
	end
	return _G.HoardmarkChar
end

function pb.remembered()
	local char = charStore()
	return type(char.lastKey) == "string" and char.lastKey ~= "" and char.lastKey or nil
end

function pb.remember(key)
	if type(key) == "string" and key ~= "" then
		charStore().lastKey = key
	end
end

function pb.arm(isLoading)
	active = true
	elapsed = 0
	sinceCheck = 0
	if isLoading then
		loadingElapsed = 0
		warnedUnavailable = false
	end
end

function pb.stop()
	active = false
	elapsed = 0
	sinceCheck = 0
	loadingElapsed = 0
	warnedUnavailable = false
	leaveSince = nil
end

-- True once a not-in-guild reading has held for LEAVE_WINDOW seconds while a guild key is bound.
-- Any other reading resets the clock.
local function leaveStable(reading, key)
	if not (reading.settled and reading.leaving and type(key) == "string" and key:find("^guild:")) then
		leaveSince = nil
		return false
	end
	local now = ns.now()
	leaveSince = leaveSince or now
	return now - leaveSince >= pb.LEAVE_WINDOW
end

function pb.loadSaved(db)
	local session = ns.session
	db.profiles = db.profiles or {}
	session.db = db
	local remembered = pb.remembered()
	local reading = pb.settled()
	local action = pb.plan(remembered, reading, false, leaveStable(reading, remembered))
	if action == "loading" then
		session.setLoading(db)
		pb.arm(true)
		return session.state
	end
	local key = (action == "keep" or action == "hold") and remembered or reading.key
	local profile = session.bind(db, key)
	pb.remember(key)
	if action == "switch" then
		ns.print("Standings profile changed: " .. tostring(remembered) .. " to " .. tostring(key))
		if ns.dispatch then
			ns.dispatch("PROFILE_BOUND", key, remembered)
		end
	elseif action == "hold" or not reading.settled then
		pb.arm(false)
	else
		pb.stop()
	end
	return profile
end

function pb.reconcile()
	local session = ns.session
	if not (session and session.db) then
		return nil
	end
	local reading = pb.settled()
	local drawOpen = ns.draw ~= nil and ns.draw.isOpen ~= nil and ns.draw.isOpen() == true
	local currentKey = session.key
	local action = pb.plan(currentKey, reading, drawOpen, leaveStable(reading, currentKey))
	if action == "bind" then
		session.bind(session.db, reading.key)
		pb.remember(reading.key)
		pb.stop()
		if ns.dispatch then
			ns.dispatch("PROFILE_BOUND", reading.key)
		end
	elseif action == "switch" then
		local oldKey = currentKey
		session.bind(session.db, reading.key)
		pb.remember(reading.key)
		pb.stop()
		ns.print("Standings profile changed: " .. tostring(oldKey) .. " to " .. tostring(reading.key))
		if ns.dispatch then
			ns.dispatch("PROFILE_BOUND", reading.key, oldKey)
		end
	elseif action == "keep" and reading.settled then
		pb.stop()
	elseif action == "defer" then
		active = false
	elseif action == "hold" and not active then
		pb.arm(false)
	elseif action == "loading" and not active then
		pb.arm(true)
	end
	return action
end

local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(_, dt)
	if not active then
		return
	end
	elapsed = elapsed + dt
	sinceCheck = sinceCheck + dt
	if ns.session and ns.session.loading then
		loadingElapsed = loadingElapsed + dt
		if not warnedUnavailable and loadingElapsed >= pb.LOADING_NOTICE then
			warnedUnavailable = true
			ns.print("guild data is unavailable; standings are loading - reload to retry")
		end
	end
	local interval = elapsed < pb.FAST_WINDOW and pb.FAST_INTERVAL or pb.SLOW_INTERVAL
	if sinceCheck >= interval then
		sinceCheck = 0
		local action = pb.reconcile()
		if action == "keep" and elapsed >= pb.FAST_WINDOW and not (ns.session and ns.session.loading) then
			active = false
		end
	end
end)

ns.on("PLAYER_LOGIN", function()
	pb.reconcile()
end)
ns.on("PLAYER_GUILD_UPDATE", function(unit)
	if unit == nil or unit == "player" then
		pb.reconcile()
	end
end)
ns.on("DRAW_FINISHED", function()
	pb.reconcile()
end)
ns.on("DRAW_CANCELLED", function()
	pb.reconcile()
end)
