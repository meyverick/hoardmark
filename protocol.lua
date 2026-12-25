-- protocol.lua -- HDM2 wire (design D7; FACTS/ILVL/PROFILE traffic removed in task 3.1): pipe-delimited escaped ASCII under the 255-byte cap.
-- Single kinds fit one message by construction; every large kind is serialized to one byte
-- string and then sliced, so no single field can exceed the ceiling.

local ns = _G.Hoardmark

-- Fit one message: HDM2|KIND|f1|f2...
local SINGLE = {
	HELLO = true,
	DECLARE = true,
	ACK = true,
	VOTE = true,
	HISTREQ = true,
	HISTVOID = true,
	REQSTATE = true,
	REQLOGS = true,
	COMBAT_ENTER = true,
	COMBAT_EXIT = true,
	VER = true,
	REQVER = true,
}
-- Always chunked: HDM2|KIND|<nonce>|<i>/<n>|<slice of the joined fields>
local CHUNKED = {
	START = true,
	ROSTER = true,
	HISTPAGE = true,
	STATE = true,
	CLOSE = true,
	VALIDATE = true,
	DISMISS = true,
	CANCEL = true,
	ADJUST = true,
	OP = true,
	LOGENTRY = true,
	STATEFULL = true,
	QUEUESTATE = true,
	LOGSYNC = true,
}
ns.WIRE_KINDS = { single = SINGLE, chunked = CHUNKED }

local MAX_PARTS = 32
local MAX_BODY = 6000
local MAX_PENDING_PER_SENDER = 8
ns.ASSEMBLY_TTL = 30
ns.MAX_PENDING_TOTAL = 24
ns.SOLICIT_TTL = 10

local function escapeField(value)
	local text = tostring(value == nil and "" or value)
	text = text:gsub("%%", "%%25")
	return (text:gsub("|", "%%7C"))
end

local function unescapeField(text)
	text = text:gsub("%%7C", "|")
	return (text:gsub("%%25", "%%"))
end
ns.escapeField, ns.unescapeField = escapeField, unescapeField

local function joinFields(fields)
	local escaped = {}
	for index, field in ipairs(fields or {}) do
		escaped[index] = escapeField(field)
	end
	return table.concat(escaped, "|")
end

local function splitFields(body)
	local fields = {}
	if body == "" then
		return fields
	end
	for part in (body .. "|"):gmatch("(.-)|") do
		fields[#fields + 1] = unescapeField(part)
	end
	return fields
end

local counter = 0
function ns.newNonce()
	counter = counter + 1
	return string.format("%x%x", math.floor((ns.now() or 0) * 10) % 0xfffff, counter % 0xfffff)
end

-- One-message encode. Returns nil, reason when the kind is wrong or the payload too long.
function ns.encode(kind, fields)
	if not SINGLE[kind] then
		return nil, "kind is not a single-message kind"
	end
	local head = ns.PROTOCOL .. "|" .. kind
	local body = joinFields(fields)
	local text = body == "" and head or (head .. "|" .. body)
	if #text > ns.MAX_MESSAGE_BYTES then
		return nil, "payload over 255 bytes"
	end
	return text
end

-- Chunked encode: a list of messages, each at or under 255 bytes.
function ns.chunk(kind, nonce, fields)
	if not CHUNKED[kind] then
		return nil, "kind is not a chunked kind"
	end
	nonce = nonce or ns.newNonce()
	local body = joinFields(fields)
	-- Header: PROTOCOL|KIND|nonce|iii/nnn| leaves the rest for the slice.
	local overhead = #ns.PROTOCOL + #kind + #nonce + 12
	local budget = ns.MAX_MESSAGE_BYTES - overhead
	local parts = math.max(1, math.ceil(#body / budget))
	if parts > MAX_PARTS or #body > MAX_BODY then
		return nil, "payload over budget"
	end
	local messages = {}
	for index = 1, parts do
		local slice = body:sub((index - 1) * budget + 1, index * budget)
		messages[index] = table.concat({ ns.PROTOCOL, kind, nonce, index .. "/" .. parts, slice }, "|")
	end
	return messages
end

-- Parse one wire message. Single: { kind, fields }. Chunk: { kind, nonce, part, parts, body }.
function ns.decode(payload)
	if type(payload) ~= "string" or #payload > ns.MAX_MESSAGE_BYTES then
		return nil
	end
	local protocol, kind, rest = payload:match("^([^|]*)|([^|]*)|?(.*)$")
	if protocol ~= ns.PROTOCOL then
		return nil
	end
	if SINGLE[kind] then
		return { kind = kind, fields = splitFields(rest) }
	end
	if CHUNKED[kind] then
		local nonce, part, parts, body = rest:match("^([^|]*)|(%d+)/(%d+)|(.*)$")
		part, parts = tonumber(part), tonumber(parts)
		if not nonce or not part or not parts or part < 1 or part > parts or parts > MAX_PARTS then
			return nil
		end
		return { kind = kind, nonce = nonce, part = part, parts = parts, body = body }
	end
	return nil
end

local pending = {}
local pendingCount = {}
local pendingTotal = 0

-- Drop entries older than ASSEMBLY_TTL; returns nothing.
local function sweepAssembly(now)
	for key, entry in pairs(pending) do
		if now - entry.at >= ns.ASSEMBLY_TTL then
			pending[key] = nil
			local sender = key:match("^(.-)%z")
			pendingCount[sender] = math.max(0, (pendingCount[sender] or 1) - 1)
			pendingTotal = math.max(0, pendingTotal - 1)
		end
	end
end

-- Evict the oldest entry, optionally restricted to one sender; returns nothing.
local function evictOldest(sender)
	local oldest, oldestKey = nil, nil
	for key, entry in pairs(pending) do
		if sender == nil or key:match("^(.-)%z") == sender then
			if oldest == nil or entry.at < oldest then
				oldest, oldestKey = entry.at, key
			end
		end
	end
	if oldestKey then
		pending[oldestKey] = nil
		local owner = oldestKey:match("^(.-)%z")
		pendingCount[owner] = math.max(0, (pendingCount[owner] or 1) - 1)
		pendingTotal = math.max(0, pendingTotal - 1)
	end
end

-- Solicited nonces expire; boolean true stays unexpiring for test compat.
function ns.sweepSolicited()
	local now = ns.now()
	for nonce, expiry in pairs(ns.solicited or {}) do
		if type(expiry) == "number" and now >= expiry then
			ns.solicited[nonce] = nil
		end
	end
end

function ns.solicitedValid(nonce)
	if nonce == nil or nonce == "" then
		return false
	end
	ns.sweepSolicited()
	return ns.solicited[nonce] ~= nil
end

local RECOVERY_SYNC_KINDS = { STATE = true, STATEFULL = true, QUEUESTATE = true }

-- Collect chunks keyed by sender+nonce. Returns the field list once every part arrived.
function ns.assemble(sender, message)
	ns.sweepSolicited()
	sweepAssembly(ns.now())
	local key = sender .. "\0" .. message.nonce .. "\0" .. message.kind
	local entry = pending[key]
	if not entry then
		if (pendingCount[sender] or 0) >= MAX_PENDING_PER_SENDER then
			evictOldest(sender)
		end
		if pendingTotal >= ns.MAX_PENDING_TOTAL then
			evictOldest(nil)
		end
		entry = { parts = message.parts, got = 0, slices = {}, size = 0, at = ns.now() }
		pending[key] = entry
		pendingCount[sender] = (pendingCount[sender] or 0) + 1
		pendingTotal = pendingTotal + 1
	end
	if entry.parts ~= message.parts then
		return nil
	end
	if entry.slices[message.part] == nil then
		entry.slices[message.part] = message.body
		entry.got = entry.got + 1
		entry.size = entry.size + #message.body
		if RECOVERY_SYNC_KINDS[message.kind] and ns.recovery and ns.recovery.noteActivity then
			if message.part == 1 and ns.recovery.isWaitingNonce then
				local first = unescapeField(message.body:match("^([^|]*)") or "")
				entry.forRecovery = ns.recovery.isWaitingNonce(first) == true
			end
			if entry.forRecovery ~= false then
				ns.recovery.noteActivity()
			end
		end
	end
	for _, observe in ipairs(ns.chunkObservers or {}) do
		observe(message.kind, sender, message)
	end
	if entry.size > MAX_BODY then
		pending[key] = nil
		pendingCount[sender] = math.max(0, (pendingCount[sender] or 1) - 1)
		pendingTotal = math.max(0, pendingTotal - 1)
		return nil
	end
	if entry.got < entry.parts then
		return nil
	end
	pending[key] = nil
	pendingCount[sender] = math.max(0, (pendingCount[sender] or 1) - 1)
	pendingTotal = math.max(0, pendingTotal - 1)
	return splitFields(table.concat(entry.slices))
end

function ns.resetAssembly()
	pending, pendingCount, pendingTotal = {}, {}, 0
end

-- Remove only partial assemblies whose sender is no longer in the group so roster bursts never
-- discard in-flight snapshots or close records from current members.
function ns.pruneAssembly()
	if not (ns.inGroup and ns.inGroup()) then
		ns.resetAssembly()
		return
	end
	for key in pairs(pending) do
		local sender = key:match("^(.-)%z")
		if not (ns.isGroupMember and ns.isGroupMember(sender)) then
			pending[key] = nil
			pendingCount[sender] = math.max(0, (pendingCount[sender] or 1) - 1)
			if pendingCount[sender] == 0 then
				pendingCount[sender] = nil
			end
			pendingTotal = math.max(0, pendingTotal - 1)
		end
	end
end

ns.on("GROUP_ROSTER_UPDATE", ns.pruneAssembly)
ns.on("PLAYER_ENTERING_WORLD", ns.resetAssembly)

-- Kinds a recovering client accepts from any member when the reply carries its nonce.
local RECOVERY = { STATE = true, STATEFULL = true, QUEUESTATE = true, LOGSYNC = true, HISTPAGE = true }
-- Requests and hints any group member may send.
local OPEN = {
	HELLO = true,
	DECLARE = true,
	HISTREQ = true,
	REQSTATE = true,
	REQLOGS = true,
	COMBAT_ENTER = true,
	COMBAT_EXIT = true,
}
-- Member-origin presence traffic: accepted from any group member (membership is
-- authenticated upstream in onAddonMessage). Pull requests and ACK stay host-only.
local MEMBER = { VER = true }

ns.solicited = {}
ns.msgHandlers = {}
-- Observers called with (kind, sender, chunk message) for every assembled chunk,
-- part 1 included, before the message completes. History pages use this to cancel
-- a pending duplicate send the moment another holder's first chunk leaves.
ns.chunkObservers = {}

-- History wire helpers (design D6/D7; the record codec itself is history.lua, task 5.1):
-- HISTREQ fields are { nonce, gen, roll1..roll5 }; HISTVOID fields are { gen, roll };
-- HISTPAGE fields are { nonce, gen, <one record's fields> }. The readers never raise.
function ns.histReqFields(nonce, gen, rolls)
	local fields = { nonce or "", gen or 0 }
	for _, roll in ipairs(rolls or {}) do
		fields[#fields + 1] = roll
	end
	return fields
end

function ns.readHistReq(fields)
	if type(fields) ~= "table" or type(fields[1]) ~= "string" or fields[1] == "" then
		return nil
	end
	local gen = tonumber(fields[2])
	if not gen or gen < 0 or gen ~= math.floor(gen) or #fields < 3 or #fields > 7 then
		return nil
	end
	local rolls = {}
	for index = 3, #fields do
		local roll = tonumber(fields[index])
		if not roll or roll < 1 or roll ~= math.floor(roll) then
			return nil
		end
		rolls[#rolls + 1] = roll
	end
	return { nonce = fields[1], gen = gen, rolls = rolls }
end

function ns.histVoidFields(gen, roll)
	return { gen or 0, roll or 0 }
end

function ns.readHistVoid(fields)
	if type(fields) ~= "table" then
		return nil
	end
	local gen, roll = tonumber(fields[1]), tonumber(fields[2])
	if not gen or not roll or gen < 0 or roll < 1 or gen ~= math.floor(gen) or roll ~= math.floor(roll) then
		return nil
	end
	return { gen = gen, roll = roll }
end

-- HISTPAGE header fields (nonce, gen); the remaining fields are the record's.
function ns.readHistPageHeader(fields)
	if type(fields) ~= "table" or type(fields[1]) ~= "string" or fields[1] == "" then
		return nil
	end
	local gen = tonumber(fields[2])
	if not gen or gen < 0 or gen ~= math.floor(gen) then
		return nil
	end
	return { nonce = fields[1], gen = gen }
end

local function deliver(kind, sender, fields)
	local handler = ns.msgHandlers[kind]
	if handler then
		handler(sender, fields)
	end
end

-- Inbound router: authenticate, assemble, then hand the field list to the kind's handler.
function ns.route(text, sender, channel)
	local message = ns.decode(text)
	if not message then
		return
	end
	local kind = message.kind
	if channel == "WHISPER" and not ns.WHISPER_KINDS[kind] then
		return
	end
	if OPEN[kind] then
		deliver(kind, sender, message.fields)
		return
	end
	-- Single-message kinds never enter the chunk assembler (it indexes part
	-- numbers that singles do not carry), so every single branches here.
	if SINGLE[kind] then
		if MEMBER[kind] then
			deliver(kind, sender, message.fields)
			return
		end
		if ns.isHostSender(sender) then
			deliver(kind, sender, message.fields)
		end
		return
	end
	local isHost = ns.isHostSender(sender)
	if not isHost and not RECOVERY[kind] then
		return
	end
	local fields = ns.assemble(sender, message)
	if not fields then
		return
	end
	if not isHost then
		local reply = fields[1]
		if not ns.solicitedValid(reply) then
			return
		end
	end
	deliver(kind, sender, fields)
end
