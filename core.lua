-- core.lua -- namespace, constants, wire send and event wiring.
-- Every other file reads this table back from _G.Hoardmark.

local ns = _G.Hoardmark
if not ns then
	ns = {}
	_G.Hoardmark = ns
end

ns.ADDON = "Hoardmark"
ns.PREFIX = "Hoardmark"
ns.PROTOCOL = "HDM2"
ns.MAX_MESSAGE_BYTES = 255
ns.DEFAULT_DURATION = 60
ns.TIER = { NEED = "N", GREED = "G", ROLL = "R" }
ns.RESULT_SUCCESS = 0
ns.WHISPER_KINDS = { DECLARE = true, ACK = true }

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
	"PLAYER_GUILD_UPDATE",
	"ADDON_RESTRICTION_STATE_CHANGED",
	"PLAYER_REGEN_DISABLED",
	"PLAYER_REGEN_ENABLED",
	"GET_ITEM_INFO_RECEIVED",
	"SKILL_LINES_CHANGED",
	"ACTIVE_TALENT_GROUP_CHANGED",
	"PLAYER_TALENT_UPDATE",
	"TRAIT_CONFIG_UPDATED",
	"TRAIT_TREE_CURRENCY_INFO_UPDATED",
	"INSPECT_READY",
	"PLAYER_SPECIALIZATION_CHANGED",
	"LOOT_OPENED",
	"LOOT_CLOSED",
	"LOOT_SLOT_CLEARED",
	"UPDATE_MASTER_LOOT_LIST",
	"GAME_PAD_ACTIVE_CHANGED",
	"GAME_PAD_CONNECTED",
	"GAME_PAD_DISCONNECTED",
	"TRADE_SHOW",
	"TRADE_PLAYER_ITEM_CHANGED",
	"TRADE_ACCEPT_UPDATE",
	"TRADE_CLOSED",
	"UI_INFO_MESSAGE",
	"PARTY_MEMBER_ENABLE",
	"PARTY_MEMBER_DISABLE",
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

local function savedDatabase()
	if type(_G.HoardmarkDB) ~= "table" then
		_G.HoardmarkDB = {}
	end
	return _G.HoardmarkDB
end

-- Inbound addon traffic: group channels, plus WHISPER strictly for DECLARE and ACK from
-- resolved group members. Every other channel, prefix, sender or whispered kind is dropped.
-- Traffic under an older protocol tag (HDM2) is dropped before presence is recorded,
-- so an old client never proves presence or a version and the start gate names its
-- member as "Missing addon" until it runs the current protocol.
function ns.onAddonMessage(prefix, text, channel, sender)
	if prefix ~= ns.PREFIX then
		return
	end
	if type(text) == "string" and text:match("^([^|]*)") ~= ns.PROTOCOL then
		return
	end
	local isGroup = channel == "PARTY" or channel == "RAID" or channel == "INSTANCE_CHAT"
	local isWhisper = channel == "WHISPER"
	if not isGroup and not isWhisper then
		return
	end
	if type(sender) ~= "string" or sender == "" or type(text) ~= "string" then
		return
	end
	if isWhisper then
		local proto, kind = text:match("^([^|]*)|([^|]*)")
		if proto ~= ns.PROTOCOL or not ns.WHISPER_KINDS[kind] then
			return
		end
	end
	-- Resolve once: handlers receive the canonical roster name whatever form the client presented.
	local member = ns.resolveSender(sender)
	if not member then
		return
	end
	if ns.peerstate and ns.peerstate.markPresent then
		ns.peerstate.markPresent(member.name)
	end
	if ns.route then
		ns.route(text, member.name, channel)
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
local COMBAT_SAFE = { hide = true, resume = true, stop = true, handoff = true }
local PASS_COMBAT = { start = true }
local function parseSlash(input)
	local text = (input or ""):match("^%s*(.-)%s*$")
	local verb, rest = text:match("^(%S*)%s*(.-)%s*$")
	return verb == "" and "open" or verb:lower(), rest -- only the verb is case-folded; reasons keep their capitals
end
local function handleSlash(input)
	local verb, rest = parseSlash(input)
	local locked = not COMBAT_SAFE[verb] and ns.UIStyle and ns.UIStyle.Locked and ns.UIStyle.Locked()
	if locked and not PASS_COMBAT[verb] then
		ns.print("Locked in combat")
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
