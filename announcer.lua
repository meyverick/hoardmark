-- announcer.lua -- plain group chat lines for members without the addon. Lines stay within the
-- 255-byte ceiling, never split an item link or colour escape, double every raw pipe from notes
-- and reasons, and leave through a paced queue so a burst never meets the chat throttle.

local ns = _G.Hoardmark

local announcer = { MAX_LINE = 255, BURST = 6, REFILL = 3, PREFIX = "[Hoardmark] " }
ns.announcer = announcer

local queue, head, tokens, lastPump = {}, 1, announcer.BURST, nil

-- Raw pipes from user text become `||` so the client prints them literally.
function announcer.escape(text)
	return (tostring(text or ""):gsub("|", "||"))
end

-- Split into atoms: `||`, a colour escape through its `|r`, a link through its closing `|h`, or
-- one plain character. Atoms are never cut.
local function atoms(text)
	local list, index = {}, 1
	while index <= #text do
		local two = text:sub(index, index + 1)
		local last = index
		if two == "||" then
			last = index + 1
		elseif two == "|c" then
			local _, close = text:find("|r", index, true)
			last = close or #text
		elseif two == "|H" then
			local close = text:find("|h", index + 2, true)
			local second = close and text:find("|h", close + 2, true)
			last = second and second + 1 or #text
		end
		list[#list + 1] = text:sub(index, last)
		index = last + 1
	end
	return list
end

-- Lines no longer than the ceiling (including the addon prefix), breaking at spaces when possible.
function announcer.lines(text)
	local budget = announcer.MAX_LINE - #announcer.PREFIX
	local out, current, size, lastSpace = {}, {}, 0, nil
	local function flush(upTo)
		upTo = upTo or #current
		local body = table.concat(current, "", 1, upTo):gsub("%s+$", "")
		out[#out + 1] = announcer.PREFIX .. body
		local rest = {}
		for i = upTo + 1, #current do
			rest[#rest + 1] = current[i]
		end
		current, size, lastSpace = rest, 0, nil
		for i, atom in ipairs(current) do
			size = size + #atom
			if atom == " " then
				lastSpace = i
			end
		end
	end
	for _, atom in ipairs(atoms(text)) do
		if size + #atom > budget and #current > 0 then
			flush(lastSpace)
		end
		current[#current + 1] = atom
		size = size + #atom
		if atom == " " then
			lastSpace = #current
		end
	end
	if #current > 0 then
		flush()
	end
	return out
end

function announcer.pending()
	return #queue - head + 1
end

function announcer.pump()
	local now = ns.now()
	if lastPump then
		tokens = math.min(announcer.BURST, tokens + (now - lastPump) * announcer.REFILL)
	end
	lastPump = now
	local channel = ns.channel()
	if not channel then
		return
	end
	while tokens >= 1 and head <= #queue do
		C_ChatInfo.SendChatMessage(queue[head], channel)
		queue[head] = false
		head = head + 1
		tokens = tokens - 1
	end
	if head > #queue then
		queue, head = {}, 1
	end
end

-- Open-draw chat line: names item, choices and countdown, never a cost.
function announcer.openLine(link, duration)
	return "Roll open for " .. tostring(link or "") .. ": Need, Greed or Roll in " .. tostring(duration or 60) .. "s"
end

-- Award chat line: names winner, item, winning tier and its one Need point (or free).
function announcer.awardLine(winner, link, tierName, charged)
	local points = type(charged) == "number" and math.floor(charged) or 0
	local charge = points == 1 and "1 Need point" or (points > 1 and (points .. " Need points") or "free")
	return tostring(winner or "")
		.. " wins "
		.. tostring(link or "")
		.. " with "
		.. tostring(tierName or "")
		.. " ("
		.. charge
		.. ")"
end

function announcer.say(text)
	for _, line in ipairs(announcer.lines(text)) do
		queue[#queue + 1] = line
	end
	announcer.pump()
end

function announcer.reset()
	queue, head, tokens, lastPump = {}, 1, announcer.BURST, nil
end

local ticker = CreateFrame("Frame")
ticker.accum = 0
ticker:SetScript("OnUpdate", function(self, elapsed)
	self.accum = self.accum + elapsed
	if self.accum >= 0.25 then
		self.accum = 0
		announcer.pump()
	end
end)
