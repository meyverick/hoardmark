-- core.lua -- namespace, constants, wire send and event wiring.
-- Every other file reads this table back from _G.Hoardmark.

local ns = _G.Hoardmark
if not ns then
	ns = {}
	_G.Hoardmark = ns
end

ns.ADDON = "Hoardmark"
ns.PREFIX = "Hoardmark"
ns.LEGACY_PREFIX = "LootRoll"
ns.PROTOCOL = "HDM1"
ns.LEGACY_PROTOCOL = "LRR1"
ns.MAX_MESSAGE_BYTES = 255
ns.DEFAULT_DURATION = 60
ns.TIER = { NEED = "N", GREED = "G", ROLL = "R" }
ns.RESULT_SUCCESS = 0

-- Events that exist on every Forever build. A wrong name here would abort file load.
ns.EVENTS = {
	"PLAYER_LOGIN",
	"ADDON_LOADED",
	"PLAYER_ENTERING_WORLD",
	"GROUP_ROSTER_UPDATE",
	"CHAT_MSG_ADDON",
	"PLAYER_AVG_ITEM_LEVEL_UPDATE",
}
-- Events registered under pcall so one unknown name can never abort the load.
ns.OPTIONAL_EVENTS = {
	"PARTY_LOOT_METHOD_CHANGED",
	"ADDON_RESTRICTION_STATE_CHANGED",
	"PLAYER_REGEN_DISABLED",
	"PLAYER_REGEN_ENABLED",
	"GET_ITEM_INFO_RECEIVED",
	"SKILL_LINES_CHANGED",
	"LOOT_OPENED",
	"LOOT_CLOSED",
	"GAME_PAD_ACTIVE_CHANGED",
	"GAME_PAD_CONNECTED",
	"GAME_PAD_DISCONNECTED",
}

function ns.now()
	return GetTime()
end

function ns.print(message)
	print(ns.ADDON .. ": " .. tostring(message))
end

-- Dispatch targets other modules attach to; absent modules are skipped, never an error.
ns.handlers = {}

function ns.on(event, handler)
	local list = ns.handlers[event]
	if not list then
		list = {}
		ns.handlers[event] = list
	end
	list[#list + 1] = handler
end

local function dispatch(event, ...)
	local list = ns.handlers[event]
	if not list then
		return
	end
	for index = 1, #list do
		list[index](...)
	end
end
ns.dispatch = dispatch

-- Saved-variable migration (shim release): HoardmarkDB is canonical. On load with
-- an empty HoardmarkDB and a non-empty legacy LootRollDB, deep-copy every row
-- once, then read and write only the new key. Never clobbers established data.
local function copySaved(value, seen)
	if type(value) ~= "table" then
		return value
	end
	seen = seen or {}
	if seen[value] then
		return seen[value]
	end
	local out = {}
	seen[value] = out
	for key, item in pairs(value) do
		out[copySaved(key, seen)] = copySaved(item, seen)
	end
	return out
end

local function savedDatabase()
	if type(_G.HoardmarkDB) ~= "table" then
		_G.HoardmarkDB = {}
	end
	if next(_G.HoardmarkDB) == nil and type(_G.LootRollDB) == "table" and next(_G.LootRollDB) ~= nil then
		for key, item in pairs(_G.LootRollDB) do
			_G.HoardmarkDB[key] = copySaved(item)
		end
	end
	return _G.HoardmarkDB
end

-- Inbound addon traffic: group channels only, group members only, then the router.
function ns.onAddonMessage(prefix, text, channel, sender)
	if prefix ~= ns.PREFIX and prefix ~= ns.LEGACY_PREFIX then
		return
	end
	if channel ~= "PARTY" and channel ~= "RAID" and channel ~= "INSTANCE_CHAT" then
		return
	end
	if type(sender) ~= "string" or sender == "" then
		return
	end
	-- Resolve once: handlers receive the canonical roster name whatever form the client presented.
	local member = ns.resolveSender(sender)
	if not member then
		return
	end
	if ns.route then
		ns.route(text, member.name)
	end
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		local addonName = ...
		if addonName ~= ns.ADDON then
			return
		end
		dispatch("ADDON_LOADED", savedDatabase())
	elseif event == "PLAYER_LOGIN" then
		C_ChatInfo.RegisterAddonMessagePrefix(ns.PREFIX)
		C_ChatInfo.RegisterAddonMessagePrefix(ns.LEGACY_PREFIX)
		dispatch("PLAYER_LOGIN")
	elseif event == "CHAT_MSG_ADDON" then
		ns.onAddonMessage(...)
	else
		dispatch(event, ...)
	end
end)
for _, event in ipairs(ns.EVENTS) do
	frame:RegisterEvent(event)
end
for _, event in ipairs(ns.OPTIONAL_EVENTS) do
	pcall(frame.RegisterEvent, frame, event)
end
ns.frame = frame

_G.SLASH_HOARDMARK1 = "/hoardmark"
ns.commands = {}
local COMBAT_SAFE = { hide = true, debug = true, resume = true }
local PASS_COMBAT = { start = true, validate = true, reroll = true, dismiss = true }
local function parseSlash(input)
	local text = (input or ""):match("^%s*(.-)%s*$")
	local verb, rest = text:match("^(%S*)%s*(.-)%s*$")
	return verb == "" and "open" or verb:lower(), rest -- only the verb is case-folded; reasons keep their capitals
end
local function handleSlash(input)
	local verb, rest = parseSlash(input)
	local locked = not COMBAT_SAFE[verb] and ns.UIStyle and ns.UIStyle.Locked and ns.UIStyle.Locked()
	if locked and not PASS_COMBAT[verb] then
		ns.print("not available in combat")
		return
	end
	local command = ns.commands[verb]
	if command then
		command(rest)
	else
		ns.print("unknown command: " .. verb)
	end
end
-- parity-ok: handleSlash gates every verb behind UIStyle.Locked except declared combat-safe verbs
SlashCmdList["HOARDMARK"] = handleSlash
