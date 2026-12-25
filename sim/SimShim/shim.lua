-- shim.lua -- simulator-only stand-ins for client APIs wow-ui-sim may not implement. Scenarios
-- load it before Hoardmark (`--addon sim/SimShim`); the gate skips `sim/`, so it never ships.
-- Every stand-in is installed only when the simulator leaves the name nil, so a simulator that
-- gains the API wins automatically. Each one is a simulator gap with an in-game smoke check
-- (GAPS.md lists the full expected set); a stand-in proves Hoardmark's logic, never the client's.
--
-- Chat commands that drive what the simulator cannot:
--   /simcombat on|off   fires the regen events to registered frames (test control;
--                          InCombatLockdown state itself is the scenario combat action's)
--   /simloot <id>...    opens a fresh loot window through the WowUiSim controls
--   /simloot assign <slot> <candidate>  triggers the simulator-native GiveMasterLoot
--                          (the Blizzard MasterLooterFrame path; trigger only, never a stand-in)
--   /simtrade ...       shows/completes/closes a trade through the WowUiSim controls
--   /simlink <id>       simulates a Shift-clicked chat item link (ChatFrameUtil.InsertLink)
--   /simhud <percent>   sets Hoardmark's HUD Scale setting (70..150) through its own
--                          settings.setScale; only for clients running the addon. This
--                          is the player's "150%" — the game UI scale (/simscale) is
--                          cancelled by the addon's own frame scaling and changes no pixel

local shim = { combat = false, trial = false }
_G.HoardmarkSim = shim

local function fill(name, value)
	if rawget(_G, name) == nil then
		_G[name] = value
	end
end

fill("UISpecialFrames", {})
fill("IsTrialAccount", function()
	return shim.trial
end)
fill("IsVeteranTrialAccount", function()
	return false
end)
fill("CopyToClipboard", function() end)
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

fill("GetCurrentKeyBoardFocus", function() end)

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

-- /simseedneed <name> <amount> fixture-seeds one member's Need counter through
-- Hoardmark's own adjust path, so standings scenarios can show wide counter cells
-- without hand-driving the inline confirmation UI for setup. Seeding only;
-- production rules still apply.
_G.SLASH_SIMSEEDNEED1 = "/simseedneed"
SlashCmdList["SIMSEEDNEED"] = function(input)
	local name, amount = string.match(input or "", "^%s*(%S+)%s+(%d+)")
	assert(name and amount, "/simseedneed expects: <name> <amount>")
	local hm = _G.Hoardmark
	assert(hm and hm.actions and hm.actions.adjust, "/simseedneed needs Hoardmark standings actions")
	local canonical = hm.canonical and hm.canonical(name) or name
	local result, why = hm.actions.adjust(canonical, tonumber(amount), "sim seed")
	assert(result, "/simseedneed refused: " .. tostring(why))
end

-- /simhud <percent> sets Hoardmark's HUD Scale via settings.setScale (clamped 70..150
-- there, combat-locked like the real slider). Only meaningful on a client running the
-- addon: the shim asserts Hoardmark.settings exists instead of silently doing nothing.
_G.SLASH_SIMHUD1 = "/simhud"
SlashCmdList["SIMHUD"] = function(input)
	local percent = tonumber(input)
	assert(percent, "/simhud expects a numeric percent")
	local hm = _G.Hoardmark
	assert(
		hm and hm.settings and hm.settings.setScale,
		"/simhud needs a client running Hoardmark (Hoardmark.settings.setScale)"
	)
	assert(hm.settings.setScale(percent), "/simhud refused by Hoardmark.settings.setScale (combat lock)")
end

-- /simscale <scale> sets the simulator UI scale through the WowUiSim control (a simulated
-- reload constructs a fresh client at scale 1.0, so set it after load in scenario order).
-- Hoardmark frames cancel the game UI scale (ScaleFor divides it out), so this changes no
-- Hoardmark pixel; use /simhud for a player's percentage scale. Kept only for a moment that
-- specifically needs the game's UI scale itself, with the reason stated in the scenario.
_G.SLASH_SIMSCALE1 = "/simscale"
SlashCmdList["SIMSCALE"] = function(input)
	local scale = tonumber(input)
	assert(scale, "/simscale expects a numeric scale")
	local sim = _G.WowUiSim
	assert(sim and sim.SetUiScale, "/simscale needs the simulator control WowUiSim.SetUiScale")
	sim.SetUiScale(scale)
end

_G.SLASH_SIMRECOVERY1 = "/simrecovery"
SlashCmdList["SIMRECOVERY"] = function()
	local lr = _G.Hoardmark
	if lr and lr.recovery and lr.dispatch then
		lr.recovery.state = "needed"
		lr.dispatch("RECOVERY_NEEDED")
	end
end

-- Generic frame assertions for scenario steps: walk a dot path from _G and fail
-- loudly (a Lua error) when the named state does not hold, so a snapshot step
-- cannot pass on an empty or wrong surface. Test controls only; no API stand-ins.
local function simWalk(path)
	local node = _G
	for part in string.gmatch(path or "", "[^.]+") do
		if type(node) ~= "table" and type(node) ~= "userdata" then
			return nil
		end
		node = node[part]
		if node == nil then
			return nil
		end
	end
	return node
end

local function simAssertFrame(path, verb)
	local frame = simWalk(path)
	assert(frame ~= nil, verb .. ": no frame at " .. tostring(path))
	return frame
end

_G.SLASH_SIMASSERTTEXT1 = "/simasserttext"
SlashCmdList["SIMASSERTTEXT"] = function(input)
	local path, needle = string.match(input or "", "^%s*(%S+)%s+(.+)$")
	assert(path and needle, "/simasserttext expects: <path> <expected text>")
	local frame = simAssertFrame(path, "/simasserttext")
	local text = frame.GetText and frame:GetText() or ""
	assert(
		string.find(text or "", needle, 1, true) ~= nil,
		"/simasserttext: " .. path .. " reads " .. tostring(text) .. ", want " .. needle
	)
end

_G.SLASH_SIMASSERTTEXTNOT1 = "/simasserttextnot"
SlashCmdList["SIMASSERTTEXTNOT"] = function(input)
	local path, needle = string.match(input or "", "^%s*(%S+)%s+(.+)$")
	assert(path and needle, "/simasserttextnot expects: <path> <forbidden text>")
	local frame = simAssertFrame(path, "/simasserttextnot")
	local text = frame.GetText and frame:GetText() or ""
	assert(
		string.find(text or "", needle, 1, true) == nil,
		"/simasserttextnot: " .. path .. " reads " .. tostring(text) .. ", forbids " .. needle
	)
end

_G.SLASH_SIMASSERTSHOWN1 = "/simassertshown"
SlashCmdList["SIMASSERTSHOWN"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	local frame = simAssertFrame(path, "/simassertshown")
	local shown = frame.IsShown and frame:IsShown() or frame:IsVisible()
	assert(shown == true, "/simassertshown: " .. path .. " is not shown")
end

_G.SLASH_SIMASSERTHIDDEN1 = "/simasserthidden"
SlashCmdList["SIMASSERTHIDDEN"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	local frame = simAssertFrame(path, "/simasserthidden")
	local shown = frame.IsShown and frame:IsShown() or frame:IsVisible()
	assert(shown ~= true, "/simasserthidden: " .. path .. " is shown")
end

_G.SLASH_SIMASSERTABSENT1 = "/simassertabsent"
SlashCmdList["SIMASSERTABSENT"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	assert(path and simWalk(path) == nil, "/simassertabsent: frame exists at " .. tostring(path))
end

_G.SLASH_SIMASSERTENABLED1 = "/simassertenabled"
SlashCmdList["SIMASSERTENABLED"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	local frame = simAssertFrame(path, "/simassertenabled")
	assert(frame.IsEnabled and frame:IsEnabled() == true, "/simassertenabled: " .. path .. " is not enabled")
end

_G.SLASH_SIMASSERTDISABLED1 = "/simassertdisabled"
SlashCmdList["SIMASSERTDISABLED"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	local frame = simAssertFrame(path, "/simassertdisabled")
	assert(frame.IsEnabled and frame:IsEnabled() == false, "/simassertdisabled: " .. path .. " is not disabled")
end

_G.SLASH_SIMASSERTSIZE1 = "/simassertsize"
SlashCmdList["SIMASSERTSIZE"] = function(input)
	local path, w, h = string.match(input or "", "^%s*(%S+)%s+(%d+)%.?(%d*)")
	assert(path and w, "/simassertsize expects: <path> <w> [h]")
	local frame = simAssertFrame(path, "/simassertsize")
	local fw, fh = frame:GetSize()
	assert(
		math.abs((fw or 0) - tonumber(w)) <= 1.5,
		"/simassertsize: " .. path .. " width " .. tostring(fw) .. ", want " .. w
	)
	assert(
		h == "" or math.abs((fh or 0) - tonumber(h)) <= 1.5,
		"/simassertsize: " .. path .. " height " .. tostring(fh) .. ", want " .. h
	)
end

_G.SLASH_SIMASSERTNOTFOCUSED1 = "/simassertnotfocused"
SlashCmdList["SIMASSERTNOTFOCUSED"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	local frame = simAssertFrame(path, "/simassertnotfocused")
	assert(frame.HasFocus and frame:HasFocus() ~= true, "/simassertnotfocused: " .. path .. " still has focus")
end

_G.SLASH_SIMASSERTFOCUSED1 = "/simassertfocused"
SlashCmdList["SIMASSERTFOCUSED"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	local frame = simAssertFrame(path, "/simassertfocused")
	-- PadNav focus is its own spatial focus (padFocused), not native frame focus.
	local focused = (frame.HasFocus and frame:HasFocus() == true) or frame.padFocused == true
	assert(focused, "/simassertfocused: " .. path .. " does not have focus")
end

_G.SLASH_SIMASSERTALPHA1 = "/simassertalpha"
SlashCmdList["SIMASSERTALPHA"] = function(input)
	local path, value = string.match(input or "", "^%s*(%S+)%s+([%d.]+)")
	assert(path and value, "/simassertalpha expects: <path> <alpha>")
	local frame = simAssertFrame(path, "/simassertalpha")
	local alpha = frame.GetAlpha and frame:GetAlpha() or 1
	assert(
		math.abs((alpha or 0) - tonumber(value)) <= 0.01,
		"/simassertalpha: " .. path .. " alpha " .. tostring(alpha) .. ", want " .. value
	)
end

_G.SLASH_SIMASSERTCOLOR1 = "/simassertcolor"
SlashCmdList["SIMASSERTCOLOR"] = function(input)
	local path, hex = string.match(input or "", "^%s*(%S+)%s+(%x%x%x%x%x%x)")
	assert(path and hex, "/simassertcolor expects: <path> <RRGGBB>")
	local frame = simAssertFrame(path, "/simassertcolor")
	local r, g, b = frame:GetVertexColor()
	local want =
		{ tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
	local got = { r or 0, g or 0, b or 0 }
	for i = 1, 3 do
		assert(
			math.abs(got[i] - want[i]) <= 0.02,
			"/simassertcolor: " .. path .. " color " .. table.concat(got, ",") .. ", want " .. hex
		)
	end
end

_G.SLASH_SIMASSERTWIDTHGE1 = "/simassertwidthge"
SlashCmdList["SIMASSERTWIDTHGE"] = function(input)
	local path, minw = string.match(input or "", "^%s*(%S+)%s+([%d.]+)")
	assert(path and minw, "/simassertwidthge expects: <path> <min width>")
	local frame = simAssertFrame(path, "/simassertwidthge")
	local w = frame:GetWidth()
	assert(
		w ~= nil and w >= tonumber(minw),
		"/simassertwidthge: " .. path .. " width " .. tostring(w) .. ", want >= " .. minw
	)
end

local simSizes = {}
_G.SLASH_SIMREMEMBERSIZE1 = "/simremembersize"
SlashCmdList["SIMREMEMBERSIZE"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	local frame = simAssertFrame(path, "/simremembersize")
	local w, h = frame:GetWidth(), frame:GetHeight()
	assert(w ~= nil and h ~= nil, "/simremembersize: " .. path .. " has no size")
	simSizes[path] = { w, h }
end

_G.SLASH_SIMASSERTSAMESIZE1 = "/simassertsamesize"
SlashCmdList["SIMASSERTSAMESIZE"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	local frame = simAssertFrame(path, "/simassertsamesize")
	local remembered = simSizes[path]
	assert(remembered, "/simassertsamesize: no remembered size for " .. path)
	local w, h = frame:GetWidth(), frame:GetHeight()
	assert(
		w == remembered[1] and h == remembered[2],
		"/simassertsamesize: "
			.. path
			.. " size "
			.. tostring(w)
			.. "x"
			.. tostring(h)
			.. ", want "
			.. remembered[1]
			.. "x"
			.. remembered[2]
	)
end

local simCenters = {}
_G.SLASH_SIMREMEMBERCENTER1 = "/simremembercenter"
SlashCmdList["SIMREMEMBERCENTER"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	local frame = simAssertFrame(path, "/simremembercenter")
	local cx, cy = frame:GetCenter()
	assert(cx ~= nil, "/simremembercenter: " .. path .. " has no center")
	simCenters[path] = { cx, cy }
end

_G.SLASH_SIMASSERTSAMECENTER1 = "/simassertsamecenter"
SlashCmdList["SIMASSERTSAMECENTER"] = function(input)
	local path = string.match(input or "", "^%s*(%S+)")
	local frame = simAssertFrame(path, "/simassertsamecenter")
	local seen = simCenters[path]
	assert(seen ~= nil, "/simassertsamecenter: no remembered center for " .. tostring(path))
	local cx, cy = frame:GetCenter()
	assert(
		cx ~= nil and math.abs(cx - seen[1]) <= 1.5 and math.abs(cy - seen[2]) <= 1.5,
		"/simassertsamecenter: "
			.. path
			.. " center "
			.. tostring(cx)
			.. ","
			.. tostring(cy)
			.. ", want "
			.. tostring(seen[1])
			.. ","
			.. tostring(seen[2])
	)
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
