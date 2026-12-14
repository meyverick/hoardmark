-- world.lua -- a headless multi-client group for tests. Every client is its own loaded Hoardmark
-- namespace (modules capture their own table), and `use` swaps the globals the client reads, so
-- one Lua state plays Master Looter and raiders. Messages travel exactly as CHAT_MSG_ADDON would:
-- to every group member, the sender included.
--   local W = assert(loadfile("tests/world.lua"))()(S)
--   local world = W.new({ "Me", "Bob", "Cat" }, "Me")

return function(S)
	local W = {}

	function W.new(names, hostName)
		local world = { names = names, host = hostName, clients = {}, byName = {}, classes = {}, cursor = 1 }

		function world.use(client)
			world.current = client
			S.frames = client.frames
			S.members = { player = client.name }
			local slot = 0
			for _, name in ipairs(world.names) do
				if name ~= client.name then
					slot = slot + 1
					S.members["party" .. slot] = name
				end
			end
			local hostSlot = 0
			if world.host ~= client.name then
				local index = 0
				for _, name in ipairs(world.names) do
					if name ~= client.name then
						index = index + 1
						if name == world.host then
							hostSlot = index
						end
					end
				end
			end
			S.lootMethod = { 2, hostSlot, nil }
			S.classes = {}
			local view = 0
			for _, name in ipairs(world.names) do
				if name == client.name then
					S.classes.player = world.classes[name]
				else
					view = view + 1
					S.classes["party" .. view] = world.classes[name]
				end
			end
			S.professions = client.professions or {}
			S.professionRanks = client.professionRanks
			S.numSkillLines = client.numSkillLines
			S.inspectValid = client.inspectValid == true
			S.guids, S.deadNames, S.noInspect = client.guids, client.deadNames, client.noInspect
			if client.traits then
				S.setTraits(client.traits)
			else
				S.clearTraits()
			end
			S.equipment = client.equipment or {}
			S.bags = client.bags or {}
			S.dualWield = client.dualWield == true
			S.unusable = client.unusable or {}
			if client.canUse ~= nil then
				S.canUse = client.canUse
			else
				S.canUse = true
			end
			S.trial = client.trial == true
			S.sender = client.name .. "-Realm"
			S.secretClass = client.secretClass
			-- Per-client hooksecurefunc(name, fn) registrations (each real client owns its hooks).
			S._globalHooks = client.globalHooks or {}
			-- Per-client loot fixtures (only clients a test sets them on are specialised;
			-- untouched clients keep the shared S.loot* globals historical tests rely on).
			if client.loot ~= nil then
				S.loot = client.loot
			end
			if client.lootQualities ~= nil then
				S.lootQualities = client.lootQualities
			end
			if client.lootSources ~= nil then
				S.lootSources = client.lootSources
			end
			if client.lootThreshold ~= nil then
				S.lootThreshold = client.lootThreshold
			end
			if client.lootSourceAvailable ~= nil then
				S.lootSourceAvailable = client.lootSourceAvailable
			end
			if client.offlineNames ~= nil then
				S.offlineNames = client.offlineNames
			end
			-- Trade partner fixture: name (or sealed value) read as the NPC unit.
			if client.tradePartner ~= nil then
				S.members.NPC = client.tradePartner
			end
		end

		for _, name in ipairs(names) do
			S.members = { player = name }
			S._globalHooks = {}
			local ns = S.fullLoad()
			local client = {
				name = name,
				ns = ns,
				frames = S.frames,
				db = {},
				slash = SlashCmdList.HOARDMARK,
				globalHooks = S._globalHooks,
			}
			world.clients[#world.clients + 1] = client
			world.byName[name] = client
			world.use(client)
			ns.session.loadSaved(client.db)
		end

		function world.as(name)
			local client = world.byName[name]
			world.use(client)
			return client.ns, client
		end

		-- Deliver everything sent since the last call to every client; repeat until quiet.
		function world.flush()
			local previous = world.current
			for _ = 1, 20 do
				local batch = S.sent
				S.sent = {}
				if #batch == 0 then
					world.use(previous)
					return
				end
				for _, entry in ipairs(batch) do
					for _, client in ipairs(world.clients) do
						local deliver = entry.channel ~= "WHISPER"
							or (
								entry.target ~= nil
								and (entry.target == client.name .. "-Realm" or entry.target == client.name)
							)
						if deliver and not (world.drop and world.drop(entry, client.name)) then
							world.use(client)
							client.ns.onAddonMessage(entry.prefix, entry.text, entry.channel, entry.sender)
						end
					end
				end
			end
		end

		-- Advance the shared clock, tick every client, then deliver what they sent.
		function world.advance(seconds, step)
			local previous = world.current
			step = step or 0.25
			local left = seconds
			while left > 0 do
				local dt = math.min(step, left)
				S.clock = S.clock + dt
				for _, client in ipairs(world.clients) do
					world.use(client)
					for _, frame in ipairs(client.frames) do
						if frame.scripts.OnUpdate then
							frame.scripts.OnUpdate(frame, dt)
						end
					end
				end
				world.flush()
				left = left - dt
			end
			world.use(previous)
		end

		function world.fire(name, event, ...)
			local client = world.byName[name]
			world.use(client)
			for _, frame in ipairs(client.frames) do
				if frame.events[event] and frame.scripts.OnEvent then
					frame.scripts.OnEvent(frame, event, ...)
				end
			end
		end

		return world
	end

	return W
end
