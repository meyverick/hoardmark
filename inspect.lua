-- inspect.lua -- polite out-of-combat host NotifyInspect cache of group members'
-- active Forever talent specs, used to cross-check reported active specs at seal
-- time. Paced, bounded (3 attempts per member per draw cycle), yields to combat,
-- a dead player, the user's own inspect windows and any external NotifyInspect
-- caller, and fails closed on sealed GUIDs. Missing data always falls back to the
-- peer's reported spec in eligibility.hostAllows; nothing here ever rejects alone.

local ns = _G.Hoardmark

local inspect = {
	PACE = 1.5,
	TIMEOUT = 3.0,
	MAX_ATTEMPTS = 3,
	CACHE_TTL = 180,
	EXTERNAL_YIELD = 2.0,
	INVALIDATE_COOLDOWN = 10, -- min seconds between claim-driven invalidations per name
}
ns.inspect = inspect

local cache = {}
local queue = {}
local attempts = {}
local invalidated = {} -- names whose cached reading was dropped as stale on this cycle
local claimInvalidatedAt = {} -- name -> time of last claim-driven invalidation
local pending = nil
local lastNotifyAt = nil
local externalBusyUntil = 0
local ownNotify = false

local function safe(call, ...)
	if type(call) ~= "function" then
		return false
	end
	return pcall(call, ...)
end

local function inCombat()
	local ok, value = safe(_G.InCombatLockdown)
	return ok and ns.readable(value) == true
end

local function inspectFrameShown()
	local frame = _G.InspectFrame
	if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then
		return false
	end
	local ok, value = safe(frame.IsShown, frame)
	return ok and ns.readable(value) == true
end

local function spellsInspecting()
	local frame = _G.PlayerSpellsFrame
	if type(frame) ~= "table" or type(frame.IsInspecting) ~= "function" then
		return false
	end
	local ok, value = safe(frame.IsInspecting, frame)
	return ok and ns.readable(value) == true
end

function inspect.isBlocked()
	if not ns.canHost or not ns.canHost() then
		return true
	end
	if inCombat() then
		return true
	end
	local okDead, dead = safe(_G.UnitIsDeadOrGhost, "player")
	if okDead and ns.readable(dead) == true then
		return true
	end
	if inspectFrameShown() or spellsInspecting() then
		return true
	end
	return ns.now() < externalBusyUntil
end

-- Clearing the inspect target is safe only when no Blizzard inspect window owns it.
local function safeClear()
	if inspectFrameShown() or spellsInspecting() then
		return
	end
	safe(_G.ClearInspectPlayer)
end

local function guidFor(token)
	local ok, value = safe(_G.UnitGUID, token)
	if not ok then
		return nil
	end
	return ns.readable(value)
end

local function canInspectToken(token)
	local ok, value = safe(_G.CanInspect, token)
	return ok and ns.readable(value) == true
end

local function isQueued(name)
	for _, queued in ipairs(queue) do
		if queued == name then
			return true
		end
	end
	return false
end

local function requeue(name)
	if type(name) == "string" and not isQueued(name) and (attempts[name] or 0) < inspect.MAX_ATTEMPTS then
		queue[#queue + 1] = name
	end
end

function inspect.freshActiveSpec(name)
	local entry = cache[name]
	if type(entry) ~= "table" then
		return nil, false
	end
	if ns.now() - entry.at >= inspect.CACHE_TTL then
		return nil, false
	end
	return entry.activeSpec, true
end

local function enqueueBlocked(name)
	if type(name) ~= "string" or name == "" then
		return true
	end
	local me = ns.playerName and ns.playerName() or nil
	if me and ns.sameCharacter and ns.sameCharacter(name, me) then
		return true
	end
	local _, fresh = inspect.freshActiveSpec(name)
	if fresh then
		return true
	end
	if (attempts[name] or 0) >= inspect.MAX_ATTEMPTS then
		return true
	end
	return isQueued(name) or (pending ~= nil and pending.name == name)
end

function inspect.enqueue(name)
	if enqueueBlocked(name) then
		return false
	end
	queue[#queue + 1] = name
	return true
end

-- Priority enqueue for an active voter whose declaration is held on a
-- re-inspect: ahead of any background sweep already queued.
function inspect.enqueueFront(name)
	if enqueueBlocked(name) then
		return false
	end
	table.insert(queue, 1, name)
	return true
end

function inspect.cachedEntry(name)
	return cache[name]
end

function inspect.hasPending(name)
	return isQueued(name) or (pending ~= nil and pending.name == name)
end

function inspect.wasInvalidated(name)
	return invalidated[name] == true
end

-- Drop a cached reading as stale (peer reported a different active spec),
-- reset its retry budget, and cancel any matching in-flight inspect. The
-- name stays marked invalidated until a fresh reading caches, so the draw
-- host can tell a re-inspect apart from a background sweep.
function inspect.invalidate(name)
	if type(name) ~= "string" or name == "" then
		return false
	end
	local dropped = cache[name] ~= nil or isQueued(name) or (pending ~= nil and pending.name == name)
	cache[name] = nil
	attempts[name] = nil
	invalidated[name] = true
	for index = #queue, 1, -1 do
		if queue[index] == name then
			table.remove(queue, index)
		end
	end
	if pending ~= nil and pending.name == name then
		pending = nil
		safeClear()
	end
	return dropped
end

-- Claim-driven invalidation (untrusted peer reports and specialization
-- events): at most once per name per INVALIDATE_COOLDOWN seconds, so a member
-- spamming contradicting PROFILE/FACTS cannot force endless re-inspects or
-- keep resetting their MAX_ATTEMPTS budget. The trusted reactive DECLARE path
-- in drawhost calls inspect.invalidate directly and is NOT rate-limited.
function inspect.claimInvalidate(name)
	if type(name) ~= "string" or name == "" then
		return false
	end
	local now = ns.now()
	local last = claimInvalidatedAt[name]
	if last ~= nil and now - last < inspect.INVALIDATE_COOLDOWN then
		return false
	end
	claimInvalidatedAt[name] = now
	inspect.invalidate(name)
	return true
end

function inspect.enqueueAll()
	if not ns.canHost or not ns.canHost() then
		return
	end
	for _, member in ipairs(ns.roster()) do
		inspect.enqueue(member.name)
	end
end

function inspect.pendingName()
	return pending ~= nil and pending.name or nil
end

function inspect.queueLength()
	return #queue
end

function inspect.attemptsFor(name)
	return attempts[name] or 0
end

function inspect.reset()
	cache, queue, attempts, invalidated, claimInvalidatedAt = {}, {}, {}, {}, {}
	pending, lastNotifyAt, externalBusyUntil, ownNotify = nil, nil, 0, false
end

local function onInspectReady(guid)
	if inCombat() then
		pending = nil
		return
	end
	if pending == nil then
		return
	end
	local read = ns.readable(guid)
	if read == nil or read ~= pending.guid then
		return
	end
	local name = pending.name
	local traits = _G.C_Traits
	local valid = false
	if type(traits) == "table" and type(traits.HasValidInspectData) == "function" then
		local ok, value = safe(traits.HasValidInspectData)
		valid = ok and ns.readable(value) == true
	end
	if not valid then
		pending = nil
		safeClear()
		requeue(name)
		return
	end
	local configID = -1
	local constants = _G.Constants
	local traitConsts = type(constants) == "table" and ns.readable(constants.TraitConsts) or nil
	if type(traitConsts) == "table" then
		local value = ns.readable(traitConsts.INSPECT_TRAIT_CONFIG_ID)
		if type(value) == "number" then
			configID = value
		end
	end
	local spec = nil
	if ns.eligibilityFacts and ns.eligibilityFacts.readTraitSpec then
		spec = ns.eligibilityFacts.readTraitSpec(configID)
	end
	pending = nil
	if spec == nil then
		safeClear()
		requeue(name)
		return
	end
	cache[name] = { activeSpec = spec, at = ns.now(), guid = read }
	attempts[name] = nil
	invalidated[name] = nil
	safeClear()
	if ns.profile and ns.profile.recordFromInspect then
		ns.profile.recordFromInspect(name, spec)
	end
	if ns.drawhost and ns.drawhost.flushHeld then
		ns.drawhost.flushHeld()
	end
end

-- Any NotifyInspect we did not just make ourselves (user opening the inspect
-- frame, another addon) cancels our pending read and yields the global slot.
local function onExternalNotify()
	if ownNotify then
		return
	end
	if pending ~= nil then
		local name = pending.name
		pending = nil
		requeue(name)
	end
	externalBusyUntil = ns.now() + inspect.EXTERNAL_YIELD
end

if type(_G.hooksecurefunc) == "function" then
	pcall(_G.hooksecurefunc, "NotifyInspect", onExternalNotify)
end

function inspect.tick()
	local now = ns.now()
	if pending ~= nil and (inCombat() or now >= pending.deadline) then
		local name = pending.name
		pending = nil
		if not inCombat() then
			safeClear()
		end
		requeue(name)
		-- Promptly release any declaration held on this re-inspect when the
		-- queue gave the name up (attempts exhausted) instead of making it
		-- wait out the full hold deadline.
		if ns.drawhost and ns.drawhost.flushHeld then
			ns.drawhost.flushHeld()
		end
	end
	if inspect.isBlocked() then
		return
	end
	if pending ~= nil then
		return
	end
	if lastNotifyAt ~= nil and now - lastNotifyAt < inspect.PACE then
		return
	end
	while #queue > 0 do
		local name = queue[1]
		local token = ns.senderToken and ns.senderToken(name) or nil
		local guid = token ~= nil and canInspectToken(token) and guidFor(token) or nil
		if (attempts[name] or 0) >= inspect.MAX_ATTEMPTS or guid == nil then
			-- Exhausted, out of range, or a sealed GUID: skip (no attempt consumed
			-- unless a notify actually goes out below).
			table.remove(queue, 1)
			if ns.drawhost and ns.drawhost.flushHeld then
				ns.drawhost.flushHeld()
			end
		else
			table.remove(queue, 1)
			attempts[name] = (attempts[name] or 0) + 1
			pending = { name = name, guid = guid, token = token, at = now, deadline = now + inspect.TIMEOUT }
			lastNotifyAt = now
			ownNotify = true
			safe(_G.NotifyInspect, token)
			ownNotify = false
			return
		end
	end
end

ns.on("INSPECT_READY", onInspectReady)
ns.on("GROUP_ROSTER_UPDATE", function()
	inspect.enqueueAll()
end)
ns.on("DRAW_STARTED", function()
	attempts = {}
	invalidated = {}
	inspect.enqueueAll()
end)

-- Opportunistic extra signal: a group member's specialization changed, so
-- any cached reading for them is stale. Self and non-group units are ignored;
-- sealed unit tokens fail closed.
ns.on("PLAYER_SPECIALIZATION_CHANGED", function(unitTarget)
	if not ns.canHost or not ns.canHost() then
		return
	end
	local token = ns.readable(unitTarget)
	if type(token) ~= "string" or token == "" or token == "player" then
		return
	end
	local name = ns.fullName and ns.fullName(token) or nil
	if type(name) ~= "string" or name == "" then
		return
	end
	local me = ns.playerName and ns.playerName() or nil
	if me and ns.sameCharacter and ns.sameCharacter(name, me) then
		return
	end
	if ns.isGroupMember and not ns.isGroupMember(name) then
		return
	end
	if inspect.claimInvalidate(name) then
		inspect.enqueue(name)
	end
end)
