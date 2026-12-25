-- stub_facts.lua -- LibCharacterFacts doubles for tests/stub.lua (loaded by it).
-- Mirrors modules/LibCharacterFacts/read.lua: see the header comment inside.
return function(S)
	-- LibCharacterFacts doubles: mirror modules/LibCharacterFacts/read.lua faithfully,
	-- including the parts that are kinder nowhere else. Tests drive the store through
	-- S.setFacts / S.setFact / S.clearFact (ambient facts, Get snapshot shape) and
	-- S.setFactAnswer / S.setFactAnswerReason / S.clearFactAnswer (item questions).
	-- Watch and WatchGroup deliver the held fields synchronously at registration and
	-- every later change, replay held values to a joiner, and report "gone"/"left" to
	-- group watches when a member leaves. Group watches (ambient and WatchAsk) never
	-- report the local player's own values: the real library replays cached entries
	-- only for group watches and never evaluates the own player there (LibPeerData
	-- watcher.lua replayWatch); a named Watch on the own player does evaluate locally.
	-- Ask serves a held answer synchronously and otherwise stays pending until
	-- S.pumpFactAnswers (or S.factAskDeferred forces every remote Ask pending); a
	-- Cancel before delivery reports "cancelled". An Ask about the own player is
	-- answered synchronously like the real local evaluation: the held answer, its
	-- held reason, or nil plus "unavailable" when nothing is held (cold item data),
	-- never pending and never deferred.
	-- Settled() starts false, S.settleFactWatches() settles every live
	-- handle, and Settled() reads nil after Cancel. S.lcfInert = true makes every call
	-- refuse with "no-peer-data", exactly like the real inert library. A double that
	-- is kinder than the library is a defect: invalid facts read as not held, answers
	-- are never invented (an unanswered Ask times out), and the 24-handle limit holds.
	S.facts, S.factAnswers = {}, {}
	S.factCallbackErrors = 0
	S.lcfInert = false
	S.factAskDeferred = false
	S.liveFactWatches, S.liveFactQuestionWatches = 0, 0
	local factWatchStates = {}
	local pendingFactAsks = {}

	local LCF = {
		interface = 3,
		VERSION = "0.3.0",
		limits = {
			gearMaxBytes = 2048,
			profMax = 8,
			specNameMax = 40,
			questionWatchesMax = 24,
			itemIdMax = 9999999,
			traceLineMax = 200,
		},
	}
	_G.LibCharacterFacts = LCF

	local function factDeepCopy(value, depth)
		if type(value) ~= "table" then
			return value
		end
		depth = depth or 1
		if depth > 8 then
			return nil
		end
		local out = {}
		for key, entry in pairs(value) do
			local copied = factDeepCopy(entry, depth + 1)
			if type(entry) == "table" and copied == nil then
				return nil
			end
			out[key] = copied
		end
		return out
	end

	local function factIsSecret(value)
		return S.secret[value] == true
	end

	local function factIsInteger(value)
		return type(value) == "number"
			and not factIsSecret(value)
			and value == value
			and value ~= math.huge
			and value ~= -math.huge
			and math.floor(value) == value
	end

	local function factValidSpecName(value)
		return type(value) == "string"
			and not factIsSecret(value)
			and #value >= 1
			and #value <= (LCF.limits.specNameMax or 40)
			and value:match("^[A-Za-z][A-Za-z '%-]*$") ~= nil
	end

	local function factValidSpec(value)
		if type(value) ~= "table" or factIsSecret(value) then
			return false
		end
		if value.active ~= false and not factValidSpecName(value.active) then
			return false
		end
		local second = value.second
		return second == nil or second == false or factValidSpecName(second)
	end

	local function factValidProf(value)
		if type(value) ~= "table" or factIsSecret(value) then
			return false
		end
		local count = 0
		for key, entry in pairs(value) do
			if not factIsInteger(key) or key < 1 or key > 8 then
				return false
			end
			count = count + 1
			if type(entry) ~= "table" or factIsSecret(entry) then
				return false
			end
			if type(entry.name) ~= "string" or factIsSecret(entry.name) or #entry.name < 1 or #entry.name > 32 then
				return false
			end
			if not factIsInteger(entry.rank) or entry.rank < 0 or entry.rank > 1000 then
				return false
			end
		end
		if count > 8 then
			return false
		end
		for i = 1, count do
			if rawget(value, i) == nil then
				return false
			end
		end
		return true
	end

	local function factValidIlvl(value)
		return type(value) == "number" and not factIsSecret(value) and value == value and value > 0 and value < 100000
	end

	local function factValidGear(value)
		if type(value) ~= "table" or factIsSecret(value) then
			return false
		end
		for slot, entry in pairs(value) do
			if not factIsInteger(slot) or slot < 1 or slot > 19 then
				return false
			end
			if type(entry) ~= "string" or factIsSecret(entry) or #entry > 120 then
				return false
			end
		end
		return true
	end

	local FACT_FIELDS = { "id", "spec", "prof", "ilvl", "gear" }

	-- The validated, detached snapshot Get returns (and watch values are cut from).
	local function factSnapshot(player)
		local held = S.facts[player]
		local snap = { age = {} }
		if type(held) ~= "table" then
			return snap
		end
		local classToken, level = held.class, held.level
		if
			type(classToken) == "string"
			and not factIsSecret(classToken)
			and #classToken >= 1
			and #classToken <= 16
			and classToken:match("^[A-Z]+$") ~= nil
			and factIsInteger(level)
			and level >= 1
			and level <= 100
		then
			snap.class, snap.level = classToken, level
			if type(held.age) == "table" and type(held.age.id) == "number" then
				snap.age.id = held.age.id
			end
		end
		if factValidSpec(held.spec) then
			snap.spec = factDeepCopy(held.spec)
			if type(held.age) == "table" and type(held.age.spec) == "number" then
				snap.age.spec = held.age.spec
			end
		end
		if factValidProf(held.professions) then
			snap.professions = factDeepCopy(held.professions)
			if type(held.age) == "table" and type(held.age.prof) == "number" then
				snap.age.prof = held.age.prof
			end
		end
		if factValidIlvl(held.ilvl) then
			snap.ilvl = held.ilvl
			if type(held.age) == "table" and type(held.age.ilvl) == "number" then
				snap.age.ilvl = held.age.ilvl
			end
		end
		if factValidGear(held.gear) then
			snap.gear = factDeepCopy(held.gear)
			if type(held.age) == "table" and type(held.age.gear) == "number" then
				snap.age.gear = held.age.gear
			end
		end
		return snap
	end

	local function factFieldValue(snap, field)
		if field == "id" then
			if snap.class ~= nil then
				return { class = snap.class, level = snap.level }
			end
		elseif field == "spec" then
			return snap.spec
		elseif field == "prof" then
			return snap.professions
		elseif field == "ilvl" then
			return snap.ilvl
		elseif field == "gear" then
			return snap.gear
		end
		return nil
	end

	local function factSafeCallback(callback, ...)
		local ok = pcall(callback, ...)
		if not ok then
			S.factCallbackErrors = S.factCallbackErrors + 1
		end
	end

	local function factMemberNames()
		local names, seen = {}, {}
		for _, name in pairs(S.members) do
			if type(name) == "string" and not seen[name] then
				seen[name] = true
				names[#names + 1] = name
			end
		end
		table.sort(names)
		return names, seen
	end

	-- The local player in both name forms the stub world uses: the bare member
	-- value (S.members.player) and the full UnitFullName form Hoardmark asks with.
	local function factIsOwn(player)
		local own = S.members and S.members.player
		if type(own) ~= "string" or own == "" then
			return false
		end
		if player == own then
			return true
		end
		local realm = (S.realms and S.realms.player) or S.realm
		return type(realm) == "string" and realm ~= "" and player == own .. "-" .. realm
	end

	local function factDeliverAmbient(state, event, player, field, value, info)
		if state.cancelled then
			return
		end
		factSafeCallback(state.callback, event, player, field, value, info)
	end

	local function factNotifyAmbient(player, field, reason, hadValue)
		local snap = factSnapshot(player)
		local value = factFieldValue(snap, field)
		local _, members = factMemberNames()
		for _, state in ipairs(factWatchStates) do
			if not state.question and not state.cancelled then
				-- Group watches never report the own player; a named watch follows its player.
				local deliver = (state.group and members[player] and not factIsOwn(player))
					or (not state.group and state.player == player)
				if deliver then
					if value ~= nil then
						factDeliverAmbient(state, "value", player, field, factDeepCopy(value), { sender = player })
					elseif hadValue then
						factDeliverAmbient(
							state,
							"gone",
							player,
							field,
							nil,
							{ sender = player, reason = reason or "removed" }
						)
					end
				end
			end
		end
	end

	local function factAnswerOf(player, kind, itemId)
		-- Own-player lookups also try the other name form: fixtures seed the bare
		-- member name while Hoardmark asks with the full name (and vice versa).
		local forms = { player }
		if factIsOwn(player) then
			local own = S.members.player
			local realm = (S.realms and S.realms.player) or S.realm
			forms[#forms + 1] = own
			if type(realm) == "string" and realm ~= "" then
				forms[#forms + 1] = own .. "-" .. realm
			end
		end
		for _, name in ipairs(forms) do
			local byPlayer = S.factAnswers[name]
			local entry = byPlayer and byPlayer[kind .. "_" .. tostring(itemId)]
			if entry == true or entry == false then
				return entry, nil
			end
			if type(entry) == "table" and type(entry.reason) == "string" then
				return nil, entry.reason
			end
		end
		return nil, nil
	end

	local function factNotifyAnswer(player, kind, itemId)
		-- Question watches are group watches: the own player's answer is never
		-- reported through them (see the header), however it was set.
		if factIsOwn(player) then
			return
		end
		local answer, reason = factAnswerOf(player, kind, itemId)
		local _, members = factMemberNames()
		for _, state in ipairs(factWatchStates) do
			if
				state.question
				and not state.cancelled
				and state.kind == kind
				and state.itemId == itemId
				and members[player]
			then
				if reason ~= nil then
					factSafeCallback(
						state.callback,
						"gone",
						player,
						kind,
						itemId,
						nil,
						{ sender = player, reason = reason }
					)
				elseif answer ~= nil then
					factSafeCallback(state.callback, "value", player, kind, itemId, answer, { sender = player })
				end
			end
		end
	end

	-- Roster changes (the S.setGroup hook in stub.lua): a group watch whose member
	-- leaves gets "gone" with reason "left" (ambient once per held field, question
	-- watches once per watched question); a member who joins gets the held values
	-- replayed. Named watches are direct-scope and never see "left" for a departure.
	local function factDeliverGroupLeft(name)
		if factIsOwn(name) then
			return
		end
		local snap = factSnapshot(name)
		for _, state in ipairs(factWatchStates) do
			if not state.cancelled and state.group then
				if state.question then
					factSafeCallback(
						state.callback,
						"gone",
						name,
						state.kind,
						state.itemId,
						nil,
						{ sender = name, reason = "left" }
					)
				else
					for _, field in ipairs(FACT_FIELDS) do
						if factFieldValue(snap, field) ~= nil then
							factDeliverAmbient(state, "gone", name, field, nil, { sender = name, reason = "left" })
						end
					end
				end
			end
		end
	end

	local function factReplayJoin(name)
		if factIsOwn(name) then
			return
		end
		local snap = factSnapshot(name)
		for _, state in ipairs(factWatchStates) do
			if not state.cancelled and state.group then
				if state.question then
					local answer, reason = factAnswerOf(name, state.kind, state.itemId)
					if reason ~= nil then
						factSafeCallback(
							state.callback,
							"gone",
							name,
							state.kind,
							state.itemId,
							nil,
							{ sender = name, reason = reason }
						)
					elseif answer ~= nil then
						factSafeCallback(
							state.callback,
							"value",
							name,
							state.kind,
							state.itemId,
							answer,
							{ sender = name }
						)
					end
				else
					for _, field in ipairs(FACT_FIELDS) do
						local value = factFieldValue(snap, field)
						if value ~= nil then
							factDeliverAmbient(state, "value", name, field, factDeepCopy(value), { sender = name })
						end
					end
				end
			end
		end
	end

	S._onRosterChanged = function(before)
		local _, current = factMemberNames()
		for name in pairs(before) do
			if not current[name] then
				factDeliverGroupLeft(name)
			end
		end
		local joined = {}
		for name in pairs(current) do
			if not before[name] then
				joined[#joined + 1] = name
			end
		end
		table.sort(joined)
		for _, name in ipairs(joined) do
			factReplayJoin(name)
		end
	end

	function S.setFacts(player, snapshot)
		local previous = factSnapshot(player)
		S.facts[player] = type(snapshot) == "table" and factDeepCopy(snapshot) or {}
		for _, field in ipairs(FACT_FIELDS) do
			factNotifyAmbient(player, field, "removed", factFieldValue(previous, field) ~= nil)
		end
	end

	local function factSetField(player, field, value, reason)
		local held = S.facts[player]
		if type(held) ~= "table" then
			held = {}
			S.facts[player] = held
		end
		local wireField, apply = field, nil
		if field == "id" then
			apply = function()
				if type(value) == "table" then
					held.class, held.level = value.class, value.level
				else
					held.class, held.level = nil, nil
				end
			end
		elseif field == "class" or field == "level" then
			wireField = "id"
			apply = function()
				held[field] = value
			end
		elseif field == "spec" then
			apply = function()
				held.spec = value == nil and nil or factDeepCopy(value)
			end
		elseif field == "professions" or field == "prof" then
			wireField = "prof"
			apply = function()
				held.professions = value == nil and nil or factDeepCopy(value)
			end
		elseif field == "ilvl" then
			apply = function()
				held.ilvl = value
			end
		elseif field == "gear" then
			apply = function()
				held.gear = value == nil and nil or factDeepCopy(value)
			end
		else
			return
		end
		local hadValue = factFieldValue(factSnapshot(player), wireField) ~= nil
		apply()
		factNotifyAmbient(player, wireField, reason, hadValue)
	end

	function S.setFact(player, field, value)
		factSetField(player, field, value, "removed")
	end

	function S.clearFact(player, field, reason)
		factSetField(player, field, nil, reason or "removed")
	end

	function S.setFactAnswer(player, kind, itemId, answer)
		S.factAnswers[player] = S.factAnswers[player] or {}
		S.factAnswers[player][kind .. "_" .. tostring(itemId)] = answer == true
		factNotifyAnswer(player, kind, itemId)
	end

	function S.setFactAnswerReason(player, kind, itemId, reason)
		S.factAnswers[player] = S.factAnswers[player] or {}
		S.factAnswers[player][kind .. "_" .. tostring(itemId)] = { reason = reason }
		factNotifyAnswer(player, kind, itemId)
	end

	function S.clearFactAnswer(player, kind, itemId, reason)
		if S.factAnswers[player] then
			S.factAnswers[player][kind .. "_" .. tostring(itemId)] = { reason = reason or "removed" }
		end
		factNotifyAnswer(player, kind, itemId)
	end

	function S.settleFactWatches()
		for _, state in ipairs(factWatchStates) do
			if not state.cancelled then
				state.settled = true
			end
		end
	end

	function S.pumpFactAnswers()
		local pending = pendingFactAsks
		pendingFactAsks = {}
		for _, waiter in ipairs(pending) do
			waiter.deliver()
		end
	end

	function S.resetFacts()
		for _, state in ipairs(factWatchStates) do
			state.cancelled = true
		end
		factWatchStates = {}
		pendingFactAsks = {}
		S.facts, S.factAnswers = {}, {}
		S.factAskLog = {}
		S.liveFactWatches, S.liveFactQuestionWatches = 0, 0
	end

	local function factValidPlayer(player)
		if factIsSecret(player) then
			return nil, "secret-value"
		end
		if type(player) ~= "string" or #player < 1 or #player > 96 or player:find("%c") ~= nil then
			return nil, "bad-name"
		end
		return true
	end

	local FACT_LANES = { guild = true, party = true, raid = true, instance = true }
	local FACT_QUESTION_KINDS = { recipe = true, mount = true, toy = true, heirloom = true, canuse = true }

	local function factValidLane(lane)
		if factIsSecret(lane) then
			return nil, "secret-value"
		end
		if type(lane) ~= "string" or not FACT_LANES[lane] then
			return nil, "bad-lane"
		end
		return true
	end

	local function factValidKind(kind)
		if factIsSecret(kind) then
			return nil, "secret-value"
		end
		if type(kind) ~= "string" or not FACT_QUESTION_KINDS[kind] then
			return nil, "bad-argument"
		end
		return true
	end

	local function factValidItemId(itemId)
		if factIsSecret(itemId) then
			return nil, "secret-value"
		end
		if not factIsInteger(itemId) or itemId < 1 or itemId > (LCF.limits.itemIdMax or 9999999) then
			return nil, "bad-argument"
		end
		return true
	end

	local function factValidCallback(callback)
		if factIsSecret(callback) then
			return nil, "secret-value"
		end
		if type(callback) ~= "function" then
			return nil, "bad-argument"
		end
		return true
	end

	local function factValidOpts(opts)
		if opts == nil then
			return true
		end
		if factIsSecret(opts) then
			return nil, "secret-value"
		end
		if type(opts) ~= "table" then
			return nil, "bad-argument"
		end
		return true
	end

	local function factResolve(first, second)
		if first == LCF then
			return second, true
		end
		return first, false
	end

	local function factWatchHandle(state)
		local handle = {}
		function handle:Cancel()
			if state.cancelled then
				return false
			end
			state.cancelled = true
			if state.question then
				S.liveFactQuestionWatches = math.max(0, S.liveFactQuestionWatches - 1)
			else
				S.liveFactWatches = math.max(0, S.liveFactWatches - 1)
			end
			return true
		end
		function handle:Settled()
			if state.cancelled then
				return nil
			end
			return state.settled == true
		end
		return handle
	end

	function LCF.Get(first, second)
		if S.lcfInert then
			return nil, "no-peer-data"
		end
		local player = factResolve(first, second)
		local ok, reason = factValidPlayer(player)
		if not ok then
			return nil, reason
		end
		return factSnapshot(player)
	end

	local function factRegisterAmbient(player, group, callback)
		local state = { callback = callback, player = player, group = group, cancelled = false, settled = false }
		factWatchStates[#factWatchStates + 1] = state
		S.liveFactWatches = S.liveFactWatches + 1
		local targets = {}
		if group then
			for _, name in ipairs(factMemberNames()) do
				if not factIsOwn(name) then
					targets[#targets + 1] = name
				end
			end
		else
			targets = { player }
		end
		for _, name in ipairs(targets) do
			local snap = factSnapshot(name)
			for _, field in ipairs(FACT_FIELDS) do
				local value = factFieldValue(snap, field)
				if value ~= nil then
					factDeliverAmbient(state, "value", name, field, factDeepCopy(value), { sender = name })
				end
			end
		end
		return factWatchHandle(state)
	end

	function LCF.Watch(first, second, third, fourth)
		if S.lcfInert then
			return nil, "no-peer-data"
		end
		local _, colon = factResolve(first, second)
		local player, callback, opts
		if colon then
			player, callback, opts = second, third, fourth
		else
			player, callback, opts = first, second, third
		end
		local ok, reason = factValidPlayer(player)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidCallback(callback)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidOpts(opts)
		if not ok then
			return nil, reason
		end
		return factRegisterAmbient(player, false, callback)
	end

	function LCF.WatchGroup(first, second, third, fourth)
		if S.lcfInert then
			return nil, "no-peer-data"
		end
		local _, colon = factResolve(first, second)
		local lane, callback, opts
		if colon then
			lane, callback, opts = second, third, fourth
		else
			lane, callback, opts = first, second, third
		end
		local ok, reason = factValidLane(lane)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidCallback(callback)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidOpts(opts)
		if not ok then
			return nil, reason
		end
		return factRegisterAmbient(nil, true, callback)
	end

	function LCF.Ask(...)
		if S.lcfInert then
			return nil, "no-peer-data"
		end
		local args = { ... }
		local base = args[1] == LCF and 1 or 0
		local player, kind, itemId = args[1 + base], args[2 + base], args[3 + base]
		local opts, callback = args[4 + base], args[5 + base]
		if type(opts) == "function" and callback == nil then
			callback, opts = opts, nil
		end
		local ok, reason = factValidPlayer(player)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidKind(kind)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidItemId(itemId)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidCallback(callback)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidOpts(opts)
		if not ok then
			return nil, reason
		end
		S.factAskLog = S.factAskLog or {}
		S.factAskLog[#S.factAskLog + 1] = { player = player, kind = kind, itemId = itemId, at = S.clock }
		local waiter = { done = false }
		local function deliver(answer, why)
			if waiter.done then
				return
			end
			waiter.done = true
			factSafeCallback(callback, answer, why, { sender = player })
		end
		waiter.deliver = function()
			local answer, why = factAnswerOf(player, kind, itemId)
			if why ~= nil then
				deliver(nil, why)
			elseif answer ~= nil then
				deliver(answer, nil)
			else
				deliver(nil, "timeout")
			end
		end
		local handle = {}
		function handle:Cancel()
			if waiter.done then
				return false
			end
			waiter.done = true
			factSafeCallback(callback, nil, "cancelled", { sender = player })
			return true
		end
		-- A held answer is served at once; with nothing held a remote question stays
		-- pending until S.pumpFactAnswers (answer if one was set meanwhile, else
		-- timeout) -- never a synchronous timeout. The own player is answered at once
		-- like the real local evaluation: held answer/reason, else unavailable.
		local heldAnswer, heldWhy = factAnswerOf(player, kind, itemId)
		if factIsOwn(player) then
			if heldAnswer ~= nil or heldWhy ~= nil then
				waiter.deliver()
			else
				deliver(nil, "unavailable")
			end
		elseif S.factAskDeferred or (heldAnswer == nil and heldWhy == nil) then
			pendingFactAsks[#pendingFactAsks + 1] = waiter
		else
			waiter.deliver()
		end
		return handle
	end

	function LCF.WatchAsk(first, second, third, fourth, fifth)
		if S.lcfInert then
			return nil, "no-peer-data"
		end
		local _, colon = factResolve(first, second)
		local lane, kind, itemId, callback
		if colon then
			lane, kind, itemId, callback = second, third, fourth, fifth
		else
			lane, kind, itemId, callback = first, second, third, fourth
		end
		local ok, reason = factValidLane(lane)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidKind(kind)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidItemId(itemId)
		if not ok then
			return nil, reason
		end
		ok, reason = factValidCallback(callback)
		if not ok then
			return nil, reason
		end
		if S.liveFactQuestionWatches >= (LCF.limits.questionWatchesMax or 24) then
			return nil, "limit"
		end
		local state = {
			callback = callback,
			group = true,
			question = true,
			kind = kind,
			itemId = itemId,
			cancelled = false,
			settled = false,
		}
		factWatchStates[#factWatchStates + 1] = state
		S.liveFactQuestionWatches = S.liveFactQuestionWatches + 1
		for _, name in ipairs(factMemberNames()) do
			if not factIsOwn(name) then
				local answer, why = factAnswerOf(name, kind, itemId)
				if why ~= nil then
					factSafeCallback(callback, "gone", name, kind, itemId, nil, { sender = name, reason = why })
				elseif answer ~= nil then
					factSafeCallback(callback, "value", name, kind, itemId, answer, { sender = name })
				end
			end
		end
		return factWatchHandle(state)
	end

	function LCF._watchCounts()
		return S.liveFactWatches, S.liveFactQuestionWatches
	end
end
