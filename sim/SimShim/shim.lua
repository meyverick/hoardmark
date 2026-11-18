-- shim.lua -- simulator-only stand-ins for client APIs wow-ui-sim may not implement. Scenarios
-- load it before Hoardmark (`--addon sim/SimShim`); the gate skips `sim/`, so it never ships.
-- Every stand-in is installed only when the simulator leaves the name nil, so a simulator that
-- gains the API wins automatically. Each one is a simulator gap with an in-game smoke check
-- (GAPS.md lists the full expected set); a stand-in proves Hoardmark's logic, never the client's.
--
-- Chat commands that drive what the simulator cannot:
--   /simcombat on|off   starts or ends a fight (InCombatLockdown plus the regen events)

local shim = { combat = false, trial = false, realm = "Forever", flagged = {}, offline = {} }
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
fill("GetNormalizedRealmName", function()
	return shim.realm
end)
fill("UnitFullName", function(unit)
	local name = UnitName(unit)
	if name == nil then
		return nil
	end
	return name, shim.realm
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
fill("GetGuildInfo", function() end)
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
fill("GetMouseFoci", function()
	return {}
end)
do
	local f = CreateFrame("Frame")
	local fs = f:CreateFontString()
	local fsIdx = getmetatable(fs) and getmetatable(fs).__index
	if type(fsIdx) == "table" and rawget(fsIdx, "SetTextToFit") == nil then
		fsIdx.SetTextToFit = function(self, text)
			self:SetText(text)
		end
	end
	local tex = f:CreateTexture()
	local texIdx = getmetatable(tex) and getmetatable(tex).__index
	if type(texIdx) == "table" and rawget(texIdx, "SetDesaturation") == nil then
		texIdx.SetDesaturation = function() end
	end
	for _, obj in ipairs({ f, CreateFrame("Button"), tex, fs }) do
		local idx = getmetatable(obj) and getmetatable(obj).__index
		if type(idx) == "table" then
			if rawget(idx, "SetToDefaults") == nil then
				idx.SetToDefaults = function() end
			end
			if rawget(idx, "IsMouseMotionFocus") == nil then
				idx.IsMouseMotionFocus = function()
					return false
				end
			end
		end
	end
end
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
fill("GetProfessions", function() end)
fill("GetCurrentKeyBoardFocus", function() end)
fill("GetCursorPosition", function()
	return 0, 0
end)
fill("GetProfessionInfo", function() end)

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

-- Inventory types the scenarios' items use (13 = one-hand); the simulator lacks the lookup.
local INVENTORY = { [19019] = 13, [16922] = 7 }
C_Item.GetItemInventoryTypeByID = function(id)
	return INVENTORY[tonumber(id)] or 0
end
C_Item.GetItemIconByID = function(linkOrId)
	return select(10, C_Item.GetItemInfo(linkOrId))
end

-- Widget methods the simulator may list without implementing.
local ok, frameMeta = pcall(function()
	return getmetatable(CreateFrame("Frame")).__index
end)
if ok and type(frameMeta) == "table" then
	for _, method in ipairs({
		"EnableKeyboard",
		"EnableMouseWheel",
		"SetScale",
		"SetResizable",
		"SetResizeBounds",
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
local LISTENERS = { PLAYER_REGEN_DISABLED = {}, PLAYER_REGEN_ENABLED = {}, LOOT_OPENED = {}, LOOT_CLOSED = {} }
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

-- /simloot <id> <id> ... opens the loot window with those items; /simloot alone closes it.
shim.loot = nil
_G.GetNumLootItems = function()
	return shim.loot and #shim.loot or 0
end
_G.GetLootSlotLink = function(slot)
	return shim.loot and shim.loot[slot] or nil
end
_G.SLASH_SIMLOOT1 = "/simloot"
SlashCmdList["SIMLOOT"] = function(input)
	local links = {}
	for id in string.gmatch(input or "", "%d+") do
		local _, link = C_Item.GetItemInfo(tonumber(id))
		links[#links + 1] = link or ("item:" .. id)
	end
	shim.loot = #links > 0 and links or nil
	fire(shim.loot and "LOOT_OPENED" or "LOOT_CLOSED")
end

-- Item level and addon metadata: the simulator has neither, so the stand-ins answer as a client whose
-- item level cache is still warming up (0) and whose addon metadata is unreadable (nil). Hoardmark treats
-- both as "unknown", exactly as it did while these names were missing; the "ok" level state is covered by
-- the headless tests and the in-game smoke list.
fill("GetAverageItemLevel", function()
	return 0, 0
end)
local addons = _G.C_AddOns
if type(addons) == "table" and rawget(addons, "GetAddOnMetadata") == nil then
	rawset(addons, "GetAddOnMetadata", function()
		return nil
	end)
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
