-- shim.lua -- simulator-only stand-ins for client APIs wow-ui-sim may not implement. Scenarios
-- load it before Hoardmark (`--addon sim/SimShim`); the gate skips `sim/`, so it never ships.
-- Every stand-in is installed only when the simulator leaves the name nil, so a simulator that
-- gains the API wins automatically. Each one is a simulator gap with an in-game smoke check
-- (GAPS.md lists the full expected set); a stand-in proves Hoardmark's logic, never the client's.
--
-- Chat commands that drive what the simulator cannot:
--   /simcombat on|off   starts or ends a fight (InCombatLockdown plus the regen events)
--   /simloot <id>...    opens a fresh loot window through the WowUiSim controls
--   /simloot assign <slot> <candidate>  triggers the simulator-native GiveMasterLoot
--                          (the Blizzard MasterLooterFrame path; trigger only, never a stand-in)
--   /simtrade ...       shows/completes/closes a trade through the WowUiSim controls
--   /simoffline <name> on|off  marks a group member disconnected for UnitIsConnected
--   /simlink <id>       simulates a Shift-clicked chat item link (ChatFrameUtil.InsertLink)

local shim = { combat = false, trial = false, flagged = {}, offline = {} }
_G.HoardmarkSim = shim

local function fill(name, value)
	if rawget(_G, name) == nil then
		_G[name] = value
	end
end

fill("UISpecialFrames", {})
fill("InCombatLockdown", function()
	return shim.combat
end)
fill("UnitAffectingCombat", function(unit)
	return shim.flagged[unit] == true or (shim.combat and unit == "player")
end)
fill("UnitIsConnected", function(unit)
	return shim.offline[unit] ~= true
end)
fill("IsTrialAccount", function()
	return shim.trial
end)
fill("IsVeteranTrialAccount", function()
	return false
end)
fill("issecretvalue", function()
	return false
end)
fill("canaccessvalue", function()
	return true
end)
fill("canaccessallvalues", function()
	return true
end)
fill("CopyToClipboard", function() end)
fill("UnitFactionGroup", function()
	return "Alliance", "Alliance"
end)
fill("IsShiftKeyDown", function()
	return false
end)
fill("nop", function() end)
fill("IsRGBAEqualToColor", function()
	return false
end)
fill("UnitGroupRolesAssigned", function(unit)
	if unit == "player" or unit == "raid1" then
		return "TANK"
	elseif unit == "party1" or unit == "raid2" then
		return "HEALER"
	elseif unit == "party2" or unit == "raid3" then
		return "DAMAGER"
	end
	return "NONE"
end)

-- IsInGroup(category) ignores its argument in the simulator, so an ordinary raid would look like
-- an instance group and Hoardmark would send on INSTANCE_CHAT, which the simulator never delivers.
-- Gap: the in-game smoke list checks INSTANCE_CHAT groups.
local realIsInGroup = _G.IsInGroup
_G.IsInGroup = function(category)
	if category ~= nil then
		return false
	end
	return realIsInGroup()
end
fill("GetCurrentKeyBoardFocus", function() end)
fill("GetCursorPosition", function()
	return 0, 0
end)

-- The client's codec, stood in for: serialization is an in-memory handle, compression reverses the
-- bytes and base64 is hex. It proves Hoardmark's export and import flow, never the real codec.
local handles = {}
local function copy(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for key, item in pairs(value) do
		out[key] = copy(item)
	end
	return out
end
_G.C_EncodingUtil = {
	SerializeCBOR = function(value)
		handles[#handles + 1] = copy(value)
		return "CBOR" .. #handles
	end,
	DeserializeCBOR = function(text)
		local id = type(text) == "string" and tonumber(text:match("^CBOR(%d+)$"))
		return id and handles[id] and copy(handles[id]) or nil
	end,
	CompressString = function(text)
		return text:reverse()
	end,
	DecompressString = function(text)
		return type(text) == "string" and text:reverse() or nil
	end,
	EncodeBase64 = function(text)
		return (text:gsub(".", function(c)
			return string.format("%02x", c:byte())
		end))
	end,
	DecodeBase64 = function(text)
		if type(text) ~= "string" or #text % 2 ~= 0 or text:find("[^0-9a-f]") then
			return nil
		end
		return (text:gsub("..", function(h)
			return string.char(tonumber(h, 16))
		end))
	end,
}

-- Widget methods the simulator may list without implementing.
local ok, frameMeta = pcall(function()
	return getmetatable(CreateFrame("Frame")).__index
end)
if ok and type(frameMeta) == "table" then
	-- `SetResizable` and `SetResizeBounds` now come from the simulator itself.
	for _, method in ipairs({
		"EnableKeyboard",
		"EnableMouseWheel",
		"SetScale",
		"SetClampRectInsets",
	}) do
		if rawget(frameMeta, method) == nil then
			frameMeta[method] = function() end
		end
	end
end

local okButton, buttonMeta = pcall(function()
	return getmetatable(CreateFrame("Button")).__index
end)
if okButton and type(buttonMeta) == "table" then
	for _, method in ipairs({ "SetNormalAtlas", "EnableMouseWheel", "SetScale" }) do
		if rawget(buttonMeta, method) == nil then
			buttonMeta[method] = function() end
		end
	end
end

local okEdit, editMeta = pcall(function()
	return getmetatable(CreateFrame("EditBox")).__index
end)
if okEdit and type(editMeta) == "table" then
	if rawget(editMeta, "SetEnabled") == nil then
		editMeta.SetEnabled = function(self, enabled)
			self.simEnabled = enabled and true or false
		end
		editMeta.IsEnabled = function(self)
			return self.simEnabled ~= false
		end
	end
	for _, method in ipairs({ "SetMaxBytes", "SetMaxLetters" }) do
		if rawget(editMeta, method) == nil then
			editMeta[method] = function() end
		end
	end
end

-- The simulator never fires the combat and loot-window events, so the shim remembers who
-- registered them and delivers them itself.
local LISTENERS = { PLAYER_REGEN_DISABLED = {}, PLAYER_REGEN_ENABLED = {} }
if ok and type(frameMeta) == "table" then
	local register = frameMeta.RegisterEvent
	frameMeta.RegisterEvent = function(self, event, ...)
		if LISTENERS[event] then
			table.insert(LISTENERS[event], self)
		end
		return register(self, event, ...)
	end
end

local function fire(event)
	for _, frame in ipairs(LISTENERS[event]) do
		local handler = frame:GetScript("OnEvent")
		if handler then
			handler(frame, event)
		end
	end
end

_G.SLASH_SIMCOMBAT1 = "/simcombat"
SlashCmdList["SIMCOMBAT"] = function(input)
	local on = string.lower(input or ""):match("on") ~= nil
	if on ~= shim.combat then
		shim.combat = on
		fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
	end
end

-- /simloot <id> <id> ... opens the loot window with those items; /simloot alone closes it. This
-- slash helper only drives the simulator's native per-client loot state through the WowUiSim
-- controls (never a Forever API stand-in); every call is a fresh corpse with its own source
-- fingerprint, so re-looting the same item stages it again.
local simLootSeq = 0
_G.SLASH_SIMLOOT1 = "/simloot"
SlashCmdList["SIMLOOT"] = function(input)
	local assignSlot, assignCandidate = string.match(input or "", "^%s*assign%s+(%d+)%s+(%d+)%s*$")
	if assignSlot then
		assert(
			type(_G.GiveMasterLoot) == "function",
			"/simloot assign needs the simulator-native GiveMasterLoot (no stand-in is defined here)"
		)
		GiveMasterLoot(tonumber(assignSlot), tonumber(assignCandidate))
		return
	end
	local ids = {}
	for id in string.gmatch(input or "", "%d+") do
		ids[#ids + 1] = tonumber(id)
	end
	local sim = _G.WowUiSim
	assert(
		sim and sim.SetLootSlot and sim.ClearLoot and sim.OpenLoot and sim.CloseLoot,
		"/simloot needs the simulator loot controls (WowUiSim.SetLootSlot)"
	)
	if #ids == 0 then
		sim.CloseLoot()
		return
	end
	sim.ClearLoot()
	simLootSeq = simLootSeq + 1
	for slot, id in ipairs(ids) do
		sim.SetLootSlot(slot, { item = id, source = "simloot-" .. simLootSeq .. "-" .. slot })
	end
	sim.OpenLoot()
end

-- /simtrade show <name> [id ...] opens a trade with <name> offering the given items;
-- /simtrade complete fires trade completion then closes; /simtrade close just closes.
-- Trigger only: state lives in the simulator's native trade controls.
_G.SLASH_SIMTRADE1 = "/simtrade"
SlashCmdList["SIMTRADE"] = function(input)
	local sim = _G.WowUiSim
	assert(
		sim
			and sim.SetTradePartner
			and sim.SetTradePlayerItem
			and sim.ShowTrade
			and sim.CompleteTrade
			and sim.CloseTrade,
		"/simtrade needs the simulator trade controls (WowUiSim.SetTradePartner)"
	)
	local verb, rest = string.match(input or "", "^(%S+)%s*(.-)%s*$")
	verb = string.lower(verb or "")
	if verb == "complete" then
		sim.CompleteTrade()
	elseif verb == "close" then
		sim.CloseTrade()
	elseif verb == "show" then
		local name, ids = string.match(rest or "", "^(%S+)%s*(.-)%s*$")
		assert(name and name ~= "", "/simtrade show needs a partner name")
		sim.SetTradePartner(name)
		for slot = 1, 6 do
			sim.SetTradePlayerItem(slot, nil)
		end
		local slot = 0
		for id in string.gmatch(ids or "", "%d+") do
			slot = slot + 1
			if slot <= 6 then
				sim.SetTradePlayerItem(slot, tonumber(id))
			end
		end
		sim.ShowTrade()
	else
		assert(false, "/simtrade expects: show <name> [id ...] | complete | close")
	end
end

-- /simoffline <name> on|off flips that group member's UnitIsConnected stand-in state.
_G.SLASH_SIMOFFLINE1 = "/simoffline"
SlashCmdList["SIMOFFLINE"] = function(input)
	local name, state = string.match(string.lower(input or ""), "^%s*(%S+)%s+(%a+)")
	assert(name and state, "/simoffline expects: <name> on|off")
	local tokens = { "player" }
	for i = 1, 40 do
		tokens[#tokens + 1] = "party" .. i
		tokens[#tokens + 1] = "raid" .. i
	end
	for _, token in ipairs(tokens) do
		if _G.UnitName then
			local unitName = UnitName(token)
			if type(unitName) == "string" and string.lower(unitName:match("^[^%-]+") or "") == name then
				shim.offline[token] = state == "on" or nil
				return
			end
		end
	end
	assert(false, "/simoffline: no group member named " .. name)
end

-- /simlink <id> simulates Shift-clicking that item's chat link (the client calls
-- ChatFrameUtil.InsertLink); Hoardmark's own hook decides what to capture.
_G.SLASH_SIMLINK1 = "/simlink"
SlashCmdList["SIMLINK"] = function(input)
	local id = tonumber(string.match(input or "", "%d+"))
	assert(id, "/simlink expects an item id")
	local _, link = C_Item.GetItemInfo(id)
	local chatUtil = _G.ChatFrameUtil
	assert(chatUtil and chatUtil.InsertLink, "/simlink needs ChatFrameUtil.InsertLink")
	chatUtil.InsertLink(link or ("item:" .. id))
end

-- /simseedip <name> <amount> fixture-seeds one session IP through Hoardmark's own
-- adjust path, so standings scenarios can show wide IP cells without hand-driving
-- the inline confirmation UI for setup. Seeding only; production rules still apply.
_G.SLASH_SIMSEEDIP1 = "/simseedip"
SlashCmdList["SIMSEEDIP"] = function(input)
	local name, amount = string.match(input or "", "^%s*(%S+)%s+(%d+)")
	assert(name and amount, "/simseedip expects: <name> <amount>")
	local hm = _G.Hoardmark
	assert(hm and hm.actions and hm.actions.adjust, "/simseedip needs Hoardmark standings actions")
	local canonical = hm.canonical and hm.canonical(name) or name
	local result, why = hm.actions.adjust(canonical, tonumber(amount), "sim seed")
	assert(result, "/simseedip refused: " .. tostring(why))
end

-- /simscale <scale> sets the simulator UI scale through the WowUiSim control (a simulated
-- reload constructs a fresh client at scale 1.0, so set it after load in scenario order).
_G.SLASH_SIMSCALE1 = "/simscale"
SlashCmdList["SIMSCALE"] = function(input)
	local scale = tonumber(input)
	assert(scale, "/simscale expects a numeric scale")
	local sim = _G.WowUiSim
	assert(sim and sim.SetUiScale, "/simscale needs the simulator control WowUiSim.SetUiScale")
	sim.SetUiScale(scale)
end

fill("IsGamePadCursorControlEnabled", function()
	return false
end)

fill("GetPhysicalScreenSize", function()
	local scale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
	local w = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1920
	local h = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
	return math.floor(w * scale + 0.5), math.floor(h * scale + 0.5)
end)

_G.SLASH_SIMRECOVERY1 = "/simrecovery"
SlashCmdList["SIMRECOVERY"] = function()
	local lr = _G.Hoardmark
	if lr and lr.recovery and lr.dispatch then
		lr.recovery.state = "needed"
		lr.dispatch("RECOVERY_NEEDED")
	end
end

_G.SLASH_SIMMKBASSERT1 = "/simmkbassert"
SlashCmdList["SIMMKBASSERT"] = function()
	local hm = _G.Hoardmark
	assert(hm and hm.UIStyle, "Hoardmark.UIStyle must load before /simmkbassert")
	assert(
		_G.C_GamePad and _G.C_GamePad.IsEnabled and _G.C_GamePad.IsEnabled() == true,
		"expected desktop GamePadEnable default true during MKB check"
	)
	assert(not hm.UIStyle.IsGamepadUI(), "UIStyle.IsGamepadUI() must return false in MKB mode")
	local win = hm.tool and hm.tool.window
	assert(win and win.padNav, "HoardmarkTool.padNav must remain attached for lint addressability")
	assert(not win.padNav:IsListening(), "PadNav listener must stay dormant in MKB mode")
	assert(not (win.padNav.ring and win.padNav.ring:IsShown()), "PadNav focus ring must stay hidden in MKB mode")
	assert(not (win.padNav.hints and win.padNav.hints:IsShown()), "PadNav glyph hints must stay hidden in MKB mode")
end
