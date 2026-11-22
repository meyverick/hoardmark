-- ui-motion-template.lua -- engine part 2 of 11: motion.lua, copy as motion.lua after style.lua
local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle
local M = { press = 0.06, hoverIn = 0.1, hoverOut = 0.15, focus = 0.09, open = 0.18, close = 0.12 }
M.tab, M.bar, M.number, M.drift, M.palette = 0.12, 0.3, 0.25, 0.1, 1.2
UIStyle.MOTION = M

local EASE = {
	out = function(p)
		return 1 - (1 - p) * (1 - p)
	end,
	inOut = function(p)
		return p * p * (3 - 2 * p)
	end,
	linear = function(p)
		return p
	end,
}
UIStyle.EASE = EASE

local active, incoming, count = {}, {}, 0
local driver = CreateFrame("Frame")

-- Queued starts join the active set in the order they were made, so the newest tween of an owner and name wins.
local function merge()
	for i = 1, #incoming do
		local item = incoming[i]
		active[item.owner] = active[item.owner] or {}
		if not active[item.owner][item.name] then
			count = count + 1
		end
		active[item.owner][item.name] = item.anim
	end
	for i = #incoming, 1, -1 do
		incoming[i] = nil
	end
end

local finished = {} -- reused every frame: the driver allocates nothing while it runs

local function tick(_, dt)
	merge()
	for owner, anims in pairs(active) do
		for name, anim in pairs(anims) do
			anim.t = anim.t + dt
			local p = anim.t / anim.dur
			if p >= 1 then
				anims[name] = nil
				count = count - 1
				anim.step(1)
				if anim.done then
					finished[#finished + 1] = anim.done
				end
			else
				anim.step(anim.ease(p))
			end
		end
		if next(anims) == nil then
			active[owner] = nil
		end
	end
	for i = 1, #finished do
		local done = finished[i]
		finished[i] = nil
		done()
	end
	if count == 0 and #incoming == 0 then
		driver:SetScript("OnUpdate", nil)
	end
end

-- Start or replace the tween `name` of `owner`. step(t) receives the eased progress from 0 to 1 and is called
-- with exactly 1 at the end. Under reduced motion the end state is applied at once.
---@param owner any
---@param name string
---@param dur number
---@param step fun(progress: number)
---@param done? fun()
---@param ease? fun(p: number): number
function UIStyle.Tween(owner, name, dur, step, done, ease)
	if UIStyle.reduceMotion or dur <= 0 then
		UIStyle.StopTween(owner, name)
		step(1)
		if done then
			done()
		end
		return
	end
	incoming[#incoming + 1] =
		{ owner = owner, name = name, anim = { t = 0, dur = dur, step = step, done = done, ease = ease or EASE.out } }
	driver:SetScript("OnUpdate", tick)
end

---@param owner any
---@param name string
function UIStyle.StopTween(owner, name)
	for i = #incoming, 1, -1 do
		if incoming[i].owner == owner and incoming[i].name == name then
			table.remove(incoming, i)
		end
	end
	if active[owner] and active[owner][name] then
		active[owner][name] = nil
		count = count - 1
	end
end

-- Ease a number from `from` to `to`; set(value) applies it.
---@param owner any
---@param name string
---@param from number
---@param to number
---@param dur number
---@param set fun(value: number)
---@param done? fun()
---@param ease? fun(p: number): number
function UIStyle.TweenValue(owner, name, from, to, dur, set, done, ease)
	UIStyle.Tween(owner, name, dur, function(t)
		set(from + (to - from) * t)
	end, done, ease)
end

-- Presence ladder: tools the fight does not need dim in combat; hover, focus and events wake them.
UIStyle.PRESENCE = { active = 1, resting = 0.92, ambient = 0.55, muted = 0.25 }
local watched = setmetatable({}, { __mode = "k" })

---@param frame table
---@param level "active"|"resting"|"ambient"|"muted"
function UIStyle.SetPresence(frame, level)
	local to, from = UIStyle.PRESENCE[level] or 1, frame:GetAlpha()
	if frame.dismissing then
		frame.presence = level
		return
	end
	if frame.IsShown and frame:IsShown() == false then
		frame.presence = level
		UIStyle.StopTween(frame, "presence")
		frame:SetAlpha(to)
		return
	end
	if frame.presence == level then
		return
	end
	frame.presence = level
	UIStyle.StopTween(frame, "present")
	UIStyle.TweenValue(frame, "presence", from, to, UIStyle.MOTION.hoverIn, function(a)
		frame:SetAlpha(a)
	end)
end

function UIStyle.Rest(frame)
	local muted = watched[frame] == false and UIStyle.InCombat()
	UIStyle.SetPresence(frame, muted and "muted" or "resting")
end

function UIStyle.Wake(frame)
	UIStyle.SetPresence(frame, "active")
end

-- isFightTool true keeps the tool visible in combat; false mutes it there.
---@param frame table
---@param isFightTool? boolean
function UIStyle.Watch(frame, isFightTool)
	watched[frame] = isFightTool and true or false
	UIStyle.Rest(frame)
end

local function syncPresence(muted)
	for frame, isFightTool in pairs(watched) do
		if not isFightTool then
			UIStyle.SetPresence(frame, muted and "muted" or "resting")
		end
	end
end

local presence = CreateFrame("Frame")
presence:RegisterEvent("PLAYER_REGEN_DISABLED")
presence:RegisterEvent("PLAYER_REGEN_ENABLED")
presence:SetScript("OnEvent", function(_, event)
	syncPresence(event == "PLAYER_REGEN_DISABLED" or UIStyle.InCombat())
end)
if ns.on then
	ns.on("COMBAT_FREEZE", function()
		syncPresence(true)
	end)
	ns.on("COMBAT_UNFREEZE", function()
		syncPresence(UIStyle.InCombat())
	end)
end

-- Hover/focus shared hot state (0..1); frame.onHot shows hover/focus tooltips uniformly.
---@generic T : table
---@param frame T
---@param paint fun(frame: T, hot: number)
---@return T
function UIStyle.Interactive(frame, paint)
	frame.hot, frame.isHot = 0, false
	function frame:SetHot(isHot)
		if isHot == self.isHot then
			return
		end
		self.isHot = isHot
		UIStyle.TweenValue(
			self,
			"hot",
			self.hot,
			isHot and 1 or 0,
			isHot and UIStyle.MOTION.hoverIn or UIStyle.MOTION.hoverOut,
			function(h)
				self.hot = h
				paint(self, h)
			end
		)
		if self.onHot then
			self.onHot(self, isHot)
		end
	end
	frame:SetScript("OnEnter", function(self)
		self.mouseMoved = UIStyle.MouseMoved()
		if self.mouseMoved then
			UIStyle.SetInputMode("mouse")
		end
		if self.mouseMoved or UIStyle.inputMode == "mouse" then
			self:SetHot(true)
		end
	end)
	frame:SetScript("OnLeave", function(self)
		if not self.padFocused then
			self:SetHot(false)
		end
	end)
	UIStyle.Register(frame, function(self)
		paint(self, self.hot)
	end)
	return frame
end

function UIStyle.Pressable(frame, shift)
	local function press(self, to, done)
		local from = self.pressY or 0
		UIStyle.TweenValue(self, "press", from, to, UIStyle.MOTION.press, function(y)
			self.pressY = y
			shift:ClearAllPoints()
			shift:SetPoint("CENTER", self, "CENTER", 0, y)
		end, done)
	end
	frame:HookScript("OnMouseDown", function(self)
		UIStyle.SetInputMode("mouse")
		if self:IsEnabled() then
			press(self, -1)
		end
	end)
	frame:HookScript("OnMouseUp", function(self)
		press(self, 0)
	end)
	function frame:PressFeedback()
		press(self, -1, function()
			press(self, 0)
		end)
	end
end

function UIStyle.CountTo(fs, value, decimals)
	local places = decimals or 0
	local from = tonumber(fs:GetText()) or value
	UIStyle.TweenValue(fs, "count", from, value, UIStyle.MOTION.number, function(v)
		fs:SetText(string.format("%." .. places .. "f", v))
	end)
end

function UIStyle.Crossfade(from, to)
	if from and from ~= to then
		UIStyle.TweenValue(from, "fade", from:GetAlpha(), 0, UIStyle.MOTION.tab, function(a)
			from:SetAlpha(a)
		end, function()
			from:Hide()
			-- snap-ok: reset alpha after frame is hidden
			from:SetAlpha(1)
		end)
	end
	if to then
		local start = to:IsShown() and to:GetAlpha() or 0
		-- snap-ok: starting alpha immediately followed by TweenValue crossfade
		to:SetAlpha(start)
		to:Show()
		UIStyle.TweenValue(to, "fade", start, 1, UIStyle.MOTION.tab, function(a)
			to:SetAlpha(a)
		end)
	end
end

---@param frame table
function UIStyle.Dismiss(frame)
	frame.dismissing = true
	UIStyle.StopTween(frame, "present")
	UIStyle.StopTween(frame, "presence")
	UIStyle.TweenValue(frame, "dismiss", frame:GetAlpha(), 0, UIStyle.MOTION.close, function(a)
		frame:SetAlpha(a)
	end, function()
		frame.dismissing = false
		frame:Hide()
		-- snap-ok: reset alpha after frame is hidden
		frame:SetAlpha(1)
	end)
end

---@param frame table
function UIStyle.Open(frame)
	frame.dismissing = false
	UIStyle.StopTween(frame, "dismiss")
	UIStyle.StopTween(frame, "presence")
	frame.presence = "active"
	if frame:IsShown() then
		UIStyle.TweenValue(frame, "present", frame:GetAlpha(), 1, UIStyle.MOTION.open, function(alpha)
			frame:SetAlpha(alpha)
		end)
	else
		frame:Show()
	end
end
