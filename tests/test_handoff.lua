-- test_handoff.lua -- engine handoff/trade: seal-time enqueue, FIFO trade verification,
-- grace-window completion, sealed-partner fail-closed, bag slotting, Done/Void escape
-- hatches, and Layer-2 conservation/idempotence/round-trip invariants.
-- Wave 3 appends its overlay verifiers (overlay_placement_persists_and_resets,
-- combat_locks_overlay) above the footer at the bottom of this file.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ITEM = "|cffa335ee|Hitem:20001::::::::60:::::|h[Epic A]|h|r"
S.items[ITEM] = { name = "Epic A", quality = 4, equipLoc = "", ilvl = 80, req = 60, class = 15, subclass = 0 }
S.items[20001] = S.items[ITEM]

local function resetTrade()
	S.combat, S.sealedCombat = false, false
	S.combatNames, S.offlineNames = {}, {}
	S.tradeItems, S.tradeClicks, S.pickups = {}, {}, {}
	S.tradeCompleteType = nil
	S.bags, S.bagSlots, S.equipment = {}, {}, {}
	S.lootThreshold = 1
	_G.TradeFrameRecipientNameText = nil
end

local function group(names)
	local world = W.new(names, names[1])
	for _, name in ipairs(names) do
		world.classes[name] = "WARRIOR"
		world.byName[name].equipment = {}
	end
	for _, name in ipairs(names) do
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(2)
	return world
end

local function queueItem(ns)
	assert(ns.queue.add(assert(ns.lootintake.stage(ITEM, { specs = {}, professions = {} }, ""))))
end

-- Declare Need with everyone on the open draw and let the settle window seal it.
local function sealOpenDraw(world)
	for _, name in ipairs(world.names) do
		world.as(name).peerstate.declare("N")
	end
	world.flush()
	world.advance(3)
	return world.as(world.host)
end

local function startAndSeal(world, randomFn)
	local ns = world.as(world.host)
	ns.draw.random = randomFn
	queueItem(ns)
	assert(ns.drawhost.startQueue())
	world.flush()
	world.advance(1)
	return sealOpenDraw(world)
end

local firstClaimant = function()
	return 1
end
local lastClaimant = function(_, high)
	return high
end

-- Seal-time charge enqueues exactly one pending handoff for a non-self winner.
do
	resetTrade()
	local world = group({ "Me", "Bob", "Cat" })
	local actions = {}
	world.as("Me").on("HANDOFF_CHANGED", function(_, action)
		actions[#actions + 1] = action
	end)
	local host = startAndSeal(world, firstClaimant)
	local entry = host.handoff.pending()[1]
	-- check: seal_charges_one_point_and_enqueues
	check(
		"seal_charges_one_point_and_enqueues: award charges one Need point and appends one pending entry",
		host.handoff.count() == 1
			and entry.winner == "Bob-Realm"
			and entry.tier == "N"
			and entry.itemId == 20001
			and entry.link == ITEM
			and entry.charged == 1
			and host.session.row("Bob-Realm").need == 1
			and entry.drawId ~= nil
			and actions[1] == "add"
	)
end

-- A Master Looter self-win charges the ledger but creates no pending handoff.
do
	resetTrade()
	local world = group({ "Me", "Bob", "Cat" })
	local host = startAndSeal(world, lastClaimant)
	-- check: self_win_skips_handoff
	check(
		"self_win_skips_handoff: self award commits with no pending entry",
		host.handoff.count() == 0 and host.session.row("Me-Realm").need == 1
	)
end

-- Pending entries are plain data on the SavedVariables-bound profile: they survive a
-- serialize round-trip and a re-bind of the same saved profile (reload).
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local host = startAndSeal(world, firstClaimant)
	local original = host.handoff.pending()[1]
	local profile = host.session.db.profiles[host.session.key]
	local function deepcopy(value)
		if type(value) ~= "table" then
			return value
		end
		local out = {}
		for key, item in pairs(value) do
			out[deepcopy(key)] = deepcopy(item)
		end
		return out
	end
	local roundTripped = deepcopy(host.handoff.pending())
	host.session.state.pendingHandoffs = roundTripped
	host.session.bind(host.session.db, host.session.key)
	local reloaded = host.handoff.pending()[1]
	-- check: persists_across_reload
	check(
		"persists_across_reload: pending handoffs keep order and fields through serialize/reload",
		profile.pendingHandoffs == roundTripped
			and host.handoff.count() == 1
			and reloaded.uid == original.uid
			and reloaded.drawId == original.drawId
			and reloaded.winner == original.winner
			and reloaded.charged == original.charged
			and reloaded.name == original.name
	)
end

-- Two identical awards queue FIFO; a completed trade with the first winner clears only
-- the first entry, and repeating the completion clears nothing more.
do
	resetTrade()
	local world = group({ "Me", "Bob", "Cat" })
	local host = world.as("Me")
	host.draw.random = firstClaimant
	queueItem(host)
	queueItem(host)
	assert(host.drawhost.startQueue())
	world.flush()
	world.advance(1)
	sealOpenDraw(world)
	host = world.as("Me")
	check("second draw opened for the duplicate", host.draw.current ~= nil)
	host.draw.random = firstClaimant -- Cat-Realm: Bob's counter rose to 1, Cat/Me tie at 0 and Cat sorts first
	sealOpenDraw(world)
	host = world.as("Me")
	check(
		"two identical awards pending in FIFO order",
		host.handoff.count() == 2
			and host.handoff.pending()[1].winner == "Bob-Realm"
			and host.handoff.pending()[2].winner == "Cat-Realm"
			and host.handoff.pending()[1].itemId == host.handoff.pending()[2].itemId
	)
	world.byName.Me.tradePartner = "Bob"
	S.tradeItems = { [1] = { id = 20001, link = ITEM, name = "Epic A", quality = 4, count = 1 } }
	S.tradeCompleteType = 7
	world.fire("Me", "TRADE_SHOW")
	world.fire("Me", "TRADE_PLAYER_ITEM_CHANGED", 1)
	host = world.as("Me")
	check(
		"trade snapshot tracks partner and offered item",
		host.trade.active ~= nil and host.trade.active.partner == "Bob-Realm" and #host.trade.active.items == 1
	)
	world.fire("Me", "UI_INFO_MESSAGE", 7, "Trade complete.")
	host = world.as("Me")
	check(
		"trade_complete_clears_fifo: only the first winner matching entry clears",
		host.handoff.count() == 1 and host.handoff.pending()[1].winner == "Cat-Realm" and host.trade.active == nil
	)
	check("fifo_conservation_delivered_plus_pending_eq_awarded", 1 + host.handoff.count() == 2)
	world.fire("Me", "UI_INFO_MESSAGE", 7, "Trade complete.")
	host = world.as("Me")
	check(
		"completion idempotent on repeat: no further entry clears",
		host.handoff.count() == 1 and host.handoff.pending()[1].winner == "Cat-Realm"
	)
end

-- TRADE_CLOSED then completion inside the grace window still verifies; a trade closed
-- past the grace window (cancelled) never clears, even if completion arrives late.
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local host = startAndSeal(world, firstClaimant)
	world.byName.Me.tradePartner = "Bob"
	S.tradeItems = { [1] = { id = 20001, link = ITEM, name = "Epic A", quality = 4, count = 1 } }
	S.tradeCompleteType = 7
	world.fire("Me", "TRADE_SHOW")
	world.fire("Me", "TRADE_PLAYER_ITEM_CHANGED", 1)
	world.fire("Me", "TRADE_CLOSED")
	world.fire("Me", "UI_INFO_MESSAGE", 7, "Trade complete.")
	host = world.as("Me")
	check("grace window: completion just after TRADE_CLOSED still verifies", host.handoff.count() == 0)
	-- Second award, cancelled trade: close, wait out the grace, late completion is ignored.
	-- Bob holds the lowest counter again (seeded), so he wins the second seal too.
	world.as("Me").session.row("Me-Realm", true).need = 5
	world.as("Me").session.row("Bob-Realm", true).need = 0
	host = startAndSeal(world, firstClaimant)
	world.byName.Me.tradePartner = "Bob"
	world.fire("Me", "TRADE_SHOW")
	world.fire("Me", "TRADE_PLAYER_ITEM_CHANGED", 1)
	world.fire("Me", "TRADE_CLOSED")
	world.advance(2)
	world.fire("Me", "UI_INFO_MESSAGE", 7, "Trade complete.")
	host = world.as("Me")
	check(
		"cancelled_trade_keeps_pending: cancelled trade clears nothing, grace expiry included",
		host.handoff.count() == 1 and host.handoff.pending()[1].winner == "Bob-Realm" and host.trade.active == nil
	)
end

-- The enchant slot (7) is never a delivered item, even when it holds the pending itemId.
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local host = startAndSeal(world, firstClaimant)
	world.byName.Me.tradePartner = "Bob"
	S.tradeItems = { [7] = { id = 20001, link = ITEM, name = "Epic A", quality = 4, count = 1 } }
	S.tradeCompleteType = 7
	world.fire("Me", "TRADE_SHOW")
	world.fire("Me", "TRADE_PLAYER_ITEM_CHANGED", 7)
	world.fire("Me", "UI_INFO_MESSAGE", 7, "Trade complete.")
	host = world.as("Me")
	check(
		"enchant_slot_ignored: enchant-only completion clears no pending handoff",
		host.handoff.count() == 1 and #host.trade.snapshot() == 0
	)
end

-- A sealed/unreadable trade partner fails closed: no error, no snapshot, no clearing.
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local host = startAndSeal(world, firstClaimant)
	world.byName.Me.tradePartner = S.sealed()
	_G.TradeFrameRecipientNameText = {
		GetText = function()
			return S.sealed()
		end,
	}
	S.tradeItems = { [1] = { id = 20001, link = ITEM, name = "Epic A", quality = 4, count = 1 } }
	S.tradeCompleteType = 7
	world.fire("Me", "TRADE_SHOW")
	world.fire("Me", "TRADE_PLAYER_ITEM_CHANGED", 1)
	world.fire("Me", "UI_INFO_MESSAGE", 7, "Trade complete.")
	host = world.as("Me")
	check(
		"sealed_partner_fails_closed: sealed partner raises no error and clears nothing",
		host.trade.active == nil and host.handoff.count() == 1
	)
end

-- One-click slotting places the bag item into the first free trade slot; combat, a
-- missing bag item, and a full trade window all refuse without any bag/trade call.
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local host = startAndSeal(world, firstClaimant)
	local entry = host.handoff.pending()[1]
	world.byName.Me.tradePartner = "Bob"
	world.byName.Me.bags =
		{ [0] = { [1] = { id = 20001, link = ITEM, name = "Epic A" } }, [1] = { [2] = { id = 9999 } } }
	S.tradeItems = {}
	world.fire("Me", "TRADE_SHOW")
	S.pickups, S.tradeClicks = {}, {}
	host = world.as("Me")
	check(
		"slot_moves_bag_item_to_trade: matching bag item picks up into the first free slot",
		host.trade.slotItem(entry) == true
			and #S.pickups == 1
			and S.pickups[1].bag == 0
			and S.pickups[1].slot == 1
			and #S.tradeClicks == 1
			and S.tradeClicks[1].slot == 1
	)
	S.combat = true
	S.pickups, S.tradeClicks = {}, {}
	local refused, why = host.trade.slotItem(entry)
	check(
		"slot_refuses_combat_or_missing: combat refuses with no bag or trade call",
		refused == nil and why:find("combat", 1, true) ~= nil and #S.pickups == 0 and #S.tradeClicks == 0
	)
	S.combat = false
	world.byName.Me.bags = {}
	host = world.as("Me")
	S.pickups, S.tradeClicks = {}, {}
	refused, why = host.trade.slotItem(entry)
	check(
		"slot_refuses_combat_or_missing: missing bag item refuses with no bag or trade call",
		refused == nil and why:find("bags", 1, true) ~= nil and #S.pickups == 0 and #S.tradeClicks == 0
	)
	world.byName.Me.bags = { [0] = { [1] = { id = 20001, link = ITEM, name = "Epic A" } } }
	for slot = 1, 6 do
		S.tradeItems[slot] = { id = 9000 + slot, name = "Filler" }
	end
	host = world.as("Me")
	refused, why = host.trade.slotItem(entry)
	check(
		"slot refuses when every tradable slot is full",
		refused == nil and why:find("no free trade slot", 1, true) ~= nil and #S.pickups == 0
	)
end

-- Done clears local tracking only; Void refunds the one charged Need point, refuses
-- during an open draw, and both obey the combat lock. Sequential seals drive the checks:
-- Bob wins the first (all-zero tie, name order), Cat the second (Bob now holds 1).
do
	resetTrade()
	local world = group({ "Me", "Bob", "Cat" })
	local host = startAndSeal(world, firstClaimant)
	local first = host.handoff.pending()[1]
	local needBefore, logsBefore = host.session.row(first.winner).need, host.logs.count()
	-- check: manual_done_clears_only
	check(
		"manual_done_clears_only: Done clears the entry without touching the counter or logs",
		host.handoff.done(first) == first
			and host.handoff.count() == 0
			and host.session.row(first.winner).need == needBefore
			and host.logs.count() == logsBefore
	)
	host = startAndSeal(world, firstClaimant)
	local second = host.handoff.pending()[1]
	S.combat = true
	local refused, why = host.handoff.done(second)
	check("Done refuses in combat", refused == nil and why:find("combat", 1, true) ~= nil and host.handoff.count() == 1)
	S.combat = false
	-- Open a third draw; Void must refuse while it runs.
	host = world.as("Me")
	queueItem(host)
	assert(host.drawhost.startQueue())
	world.flush()
	world.advance(1)
	host = world.as("Me")
	needBefore = host.session.row(second.winner).need
	refused, why = host.handoff.void(second)
	-- check: void_refused_during_draw
	check(
		"void_refused_during_draw: standings and entry unchanged while a draw is open",
		refused == nil
			and why == "a draw is open"
			and host.handoff.count() == 1
			and host.session.row(second.winner).need == needBefore
	)
	sealOpenDraw(world)
	host = world.as("Me")
	local charged = second.charged
	needBefore = host.session.row(second.winner).need
	check("charged amount is exactly one Need point", charged == 1)
	local voided = host.handoff.void(second)
	local log = host.logs.newestFirst()[1]
	-- check: void_refunds_one_need_point
	check(
		"void_refunds_one_need_point: entry clears and the one point returns with a named reason",
		voided == second
			and host.handoff.count() == 0
			and host.session.row(second.winner).need == needBefore - 1
			and log.reason == "Void handoff: Epic A"
	)
	world.flush()
	world.advance(1)
	-- check: void_marks_roll_voided
	check(
		"void_marks_roll_voided: the sealed roll reads voided on the host and on peers",
		host.history.byDraw(second.drawId) ~= nil
			and host.history.byDraw(second.drawId).voided == true
			and world.as("Bob").history.byDraw(second.drawId).voided == true
	)
	-- check: second_void_does_nothing
	local again, againWhy = host.handoff.void(second)
	check(
		"second_void_does_nothing: a repeat Void refunds nothing and records nothing",
		again == nil and againWhy ~= nil and host.session.row(second.winner).need == needBefore - 1
	)
end

-- Slash verb and settings placement key are engine slices of the wave-3 overlay: the verb
-- toggles ns.handoffView when present, hides in combat but never shows in combat, and
-- resetPlacements clears the registered "handoff" window save.
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local client = world.byName.Me
	S.chat = {}
	client.slash("handoff")
	check(
		"handoff slash without a view reports unavailable",
		S.chat[#S.chat]:find("handoff overlay is not available", 1, true) ~= nil
	)
	local shown = false
	world.as("Me").handoffView = {
		toggle = function()
			shown = not shown
			return shown
		end,
		IsShown = function()
			return shown
		end,
	}
	client.slash("handoff")
	check("handoff slash toggles the view shown", shown == true)
	S.combat = true
	client.slash("handoff")
	check("handoff slash hides in combat", shown == false)
	S.chat = {}
	client.slash("handoff")
	check(
		"handoff slash refuses to show in combat",
		shown == false and S.chat[#S.chat]:find("Locked in combat", 1, true) ~= nil
	)
	S.combat = false
	local host = world.as("Me")
	local save = host.settings.windowSave("handoff")
	save.point, save.x, save.y = "TOPLEFT", 10, 20
	check(
		"settings resetPlacements clears the handoff placement",
		host.settings.resetPlacements() == true and save.point == nil and save.x == nil
	)
end

-- One-click slotting skips bag slots already placed in the active trade (tracked pairs plus
-- the client isLocked signal): two identical won items for one winner take two different bag
-- slots into trade slots 1 and 2, a lone copy refuses the second Slot, and closing the trade
-- clears the placed set so a fresh trade may pick the first copy again.
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local host = world.as("Me")
	local function bobEntry(drawId)
		return assert(host.handoff.add({
			drawId = drawId,
			link = ITEM,
			itemId = 20001,
			name = "Epic A",
			quality = 4,
			winner = "Bob-Realm",
			tier = "Need",
			charged = 1,
		}))
	end
	local first, second = bobEntry("w1a"), bobEntry("w1b")
	world.byName.Me.tradePartner = "Bob"
	world.byName.Me.bags = {
		[0] = {
			[1] = { id = 20001, link = ITEM, name = "Epic A" },
			[2] = { id = 20001, link = ITEM, name = "Epic A" },
		},
	}
	S.tradeItems = {}
	world.fire("Me", "TRADE_SHOW")
	S.pickups, S.tradeClicks = {}, {}
	host = world.as("Me")
	check("first Slot places the first bag copy", host.trade.slotItem(first) == true)
	-- The real client keeps the traded copy in its bag slot, locked, until completion.
	S.tradeItems = { [1] = { id = 20001, link = ITEM, name = "Epic A", quality = 4, count = 1 } }
	check("second Slot places the other copy", host.trade.slotItem(second) == true)
	local placedKeys, unique = {}, true
	for _, pickup in ipairs(S.pickups) do
		local key = pickup.bag .. ":" .. pickup.slot
		unique = unique and placedKeys[key] == nil
		placedKeys[key] = true
	end
	check(
		"slot_skips_placed_bag_slots: two Slots take two different bag slots into trade slots 1 and 2",
		unique
			and #S.pickups == 2
			and S.pickups[1].bag == 0
			and S.pickups[1].slot == 1
			and S.pickups[2].bag == 0
			and S.pickups[2].slot == 2
			and S.tradeClicks[1].slot == 1
			and S.tradeClicks[2].slot == 2
	)
	world.fire("Me", "TRADE_CLOSED")
	world.fire("Me", "TRADE_SHOW")
	S.tradeItems, S.pickups, S.tradeClicks = {}, {}, {}
	host = world.as("Me")
	check(
		"placed set clears on trade close and new TRADE_SHOW: a fresh trade may pick the first copy again",
		host.trade.slotItem(first) == true and S.pickups[1].slot == 1 and S.tradeClicks[1].slot == 1
	)
end

-- A locked first copy (already placed in a trade window by hand, say) is skipped via the
-- C_Container.GetContainerItemInfo isLocked signal even though this addon never placed it.
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local host = world.as("Me")
	local entry = assert(host.handoff.add({
		drawId = "w1locked",
		link = ITEM,
		itemId = 20001,
		name = "Epic A",
		quality = 4,
		winner = "Bob-Realm",
		tier = "Need",
		charged = 1,
	}))
	world.byName.Me.tradePartner = "Bob"
	world.byName.Me.bags = {
		[0] = {
			[1] = { id = 20001, link = ITEM, name = "Epic A", isLocked = true },
			[2] = { id = 20001, link = ITEM, name = "Epic A" },
		},
	}
	S.tradeItems = {}
	world.fire("Me", "TRADE_SHOW")
	S.pickups, S.tradeClicks = {}, {}
	host = world.as("Me")
	check(
		"slot_skips_locked_bag_copy: isLocked first copy is skipped for the unlocked second copy",
		host.trade.slotItem(entry) == true and S.pickups[1].slot == 2 and S.tradeClicks[1].slot == 1
	)
end

-- With only one copy in bags, the second Slot for a second identical entry refuses cleanly.
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local host = world.as("Me")
	local function bobEntry(drawId)
		return assert(host.handoff.add({
			drawId = drawId,
			link = ITEM,
			itemId = 20001,
			name = "Epic A",
			quality = 4,
			winner = "Bob-Realm",
			tier = "Need",
			charged = 1,
		}))
	end
	local first, second = bobEntry("w1onea"), bobEntry("w1oneb")
	world.byName.Me.tradePartner = "Bob"
	world.byName.Me.bags = { [0] = { [1] = { id = 20001, link = ITEM, name = "Epic A" } } }
	S.tradeItems = {}
	world.fire("Me", "TRADE_SHOW")
	S.pickups, S.tradeClicks = {}, {}
	host = world.as("Me")
	check("lone copy slots once", host.trade.slotItem(first) == true)
	S.tradeItems = { [1] = { id = 20001, link = ITEM, name = "Epic A", quality = 4, count = 1 } }
	local refused, why = host.trade.slotItem(second)
	check(
		"slot_refuses_when_only_copy_already_placed: second Slot refuses 'item not in bags' with no further call",
		refused == nil and why == "item not in bags" and #S.pickups == 1 and #S.tradeClicks == 1
	)
end

-- Wave 3 UI verifiers: overlay placement persistence/reset and the combat lock, exercised on
-- the host client through the real handoff_view build (headless stub frames).
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local host = world.as("Me")
	local save = host.settings.windowSave("handoff")
	save.point, save.x, save.y = "TOPLEFT", 111, -222
	world.fire("Me", "PLAYER_LOGIN")
	host = world.as("Me")
	local view = host.handoffView
	check(
		"overlay builds at login and publishes ns.handoffView",
		view ~= nil and view.frame ~= nil and view.window == view.frame
	)
	local frame = view.frame
	local pt, _, _, ox, oy = frame:GetPoint(1)
	check("saved handoff placement is applied on build", pt == "TOPLEFT" and ox == 111 and oy == -222)
	frame.grip.scripts.OnDragStart(frame.grip)
	frame.grip.scripts.OnDragStop(frame.grip)
	check("dragging the grip persists a placement", save.point ~= nil and type(save.x) == "number")
	check("resetPlacements runs", host.settings.resetPlacements() == true and save.point == nil)
	pt, _, _, ox, oy = frame:GetPoint(1)
	check(
		"overlay_placement_persists_and_resets: reset restores the default anchor",
		pt == view.DEFAULT_POS.point and ox == view.DEFAULT_POS.x and oy == view.DEFAULT_POS.y
	)

	local entry = assert(host.handoff.add({
		drawId = "d1",
		link = ITEM,
		itemId = 20001,
		name = "Epic A",
		quality = 4,
		winner = "Bob-Realm",
		tier = "Need",
		charged = 1,
	}))
	check("overlay auto-shows with a pending handoff", frame:IsShown() and frame.title.text == "Pending Handoffs (1)")
	local row = frame.list:RowForIndex(1)
	check(
		"row shows rarity icon, bracket-less title, and winner subtitle",
		row ~= nil
			and row.icon.icon.shown ~= false
			and row.title.text == "Epic A"
			and row.sub.text == "Bob - Need (1 Need)"
			and row.slotBtn.enabled == false
	)
	check("rowSubtitle formats winner, tier, and charge", view.rowSubtitle(entry) == "Bob - Need (1 Need)")

	host.draw.current = { phase = "open" }
	view.refresh()
	check("Void is disabled while a draw is open", row.voidBtn.enabled == false)
	host.draw.current = nil
	view.refresh()
	check("Void re-enables when no draw is open", row.voidBtn.enabled == true)

	S.combat = true
	world.fire("Me", "PLAYER_REGEN_DISABLED")
	check(
		"combat_locks_overlay: mutating row actions disable in combat",
		row.doneBtn.enabled == false and row.voidBtn.enabled == false and row.slotBtn.enabled == false
	)
	GameTooltip.visible = false
	GameTooltip.lines = {}
	row.slotBtn:onHot(true)
	local combatTip = table.concat(GameTooltip.lines, "\n")
	row.slotBtn:onHot(false)
	check(
		"combat_locks_overlay: primary tooltip takes combat precedence over every mode",
		combatTip:find("Unavailable in combat.", 1, true) ~= nil
	)
	row.doneBtn:Click()
	check("Done is refused in combat", host.handoff.count() == 1)
	frame.close:Click()
	check("plain Hide still works in combat", frame:IsShown() == false)
	S.combat = false
	world.fire("Me", "PLAYER_REGEN_ENABLED")
	check("combat end restores the row actions", row.doneBtn.enabled == true)

	view.show()
	row.doneBtn:Click()
	check(
		"Done clears the entry and the empty overlay auto-hides",
		host.handoff.count() == 0 and frame:IsShown() == false
	)
end

-- Audit fix round (W3/W4/S1): the overlay registers with ns.ui.track so /hoardmark hide
-- reaches it, PadNav attaches unconditionally at an MKB build and stays dormant until
-- the input mode switches while shown, and Slot/Done carry focus tooltips like Void.
do
	resetTrade()
	local world = group({ "Me", "Bob" })
	local host = world.as("Me")
	S.inputStyle = 0 -- MKB build: PadNav must attach dormant, never skip attachment
	world.fire("Me", "PLAYER_LOGIN")
	host = world.as("Me")
	local view = host.handoffView
	local frame = view.frame
	check("audit: handoff overlay builds in MKB", view ~= nil and frame ~= nil)
	check(
		"audit W4: PadNav attaches unconditionally at MKB build and stays dormant",
		frame.padNav ~= nil and frame.padNav:IsListening() == false and frame.padNav.hints:IsShown() == false
	)
	local tracked = false
	for _, f in ipairs(host.ui.windows) do
		if f == frame then
			tracked = true
		end
	end
	check("audit W3: handoff overlay is tracked for hideAll", tracked)
	assert(host.handoff.add({
		drawId = "audit1",
		link = ITEM,
		itemId = 20001,
		name = "Epic A",
		quality = 4,
		winner = "Bob-Realm",
		tier = "Need",
		charged = 1,
	}))
	check("audit W3: pending entry auto-shows the overlay", frame:IsShown())
	local row = frame.list:RowForIndex(1)
	check(
		"audit S1: Slot and Done bind tooltips like Void",
		row ~= nil and row.slotBtn.onHot ~= nil and row.doneBtn.onHot ~= nil and row.voidBtn.onHot ~= nil
	)
	GameTooltip.visible = false
	GameTooltip.lines = {}
	row.slotBtn:onHot(true)
	check(
		"audit S1: Slot tooltip shows on focus",
		GameTooltip.visible == true and (GameTooltip.lines[1] or ""):find("Slot", 1, true) ~= nil
	)
	row.slotBtn:onHot(false)
	GameTooltip.visible = false
	GameTooltip.lines = {}
	row.doneBtn:onHot(true)
	check(
		"audit S1: Done tooltip shows on focus",
		GameTooltip.visible == true and (GameTooltip.lines[1] or ""):find("Done", 1, true) ~= nil
	)
	row.doneBtn:onHot(false)
	GameTooltip.visible = false
	GameTooltip.lines = {}
	host.ui.hideAll()
	check("audit W3: /hoardmark hide (hideAll) hides the handoff overlay", frame:IsShown() == false)
	view.show()
	check("audit W3: show behaviour unchanged after hideAll", frame:IsShown() == true)
	S.combat = true
	host.ui.hideAll()
	check("audit W3: plain hide still allowed in combat", frame:IsShown() == false)
	S.combat = false
	view.show()
	check("audit W4: overlay shown before the live input switch", frame:IsShown())
	S.inputStyle = 1 -- live MKB -> Gamepad switch while the overlay stays shown
	world.fire("Me", "GAME_PAD_ACTIVE_CHANGED", true)
	frame.padNav:SetListening(true)
	world.advance(0.5)
	check(
		"audit W4: live switch while shown activates PadNav with a single hints bar",
		frame.padNav:IsListening() == true
			and frame.padNav:Current() ~= nil
			and frame.padNav.hints:IsShown() == true
			and view.build() == frame
			and view.build().padNav == frame.padNav
	)
	frame.padNav:SetListening(false)
	S.inputStyle = nil
end

-- Wave 1 Master Loot corpse assignment verifiers: 1-click Assign dispatch, origin-source
-- preference, ineligible/combat and sealed fail-closed refusals, LOOT_SLOT_CLEARED FIFO
-- verification (own and Blizzard assignments), ML self-bagging preservation, failed and
-- wrong-recipient assignments, and corpse-origin self-win tracking.
do
	local function resetLoot()
		resetTrade()
		S.masterLootCandidates, S.giveMasterLootCalls = {}, {}
		S.isMasterLooter = true
		S.loot, S.lootSources = {}, {}
	end

	local function recordSounds(host)
		local played = {}
		local play = host.sound and host.sound.play
		if play then
			host.sound.play = function(voice)
				played[#played + 1] = voice
				return play(voice)
			end
		end
		return played
	end

	local function chatText()
		return table.concat(S.chat, "\n")
	end

	-- Stage a live corpse on the host client and fire LOOT_OPENED. The high loot threshold
	-- keeps lootintake automatic staging out of these blocks.
	local function openLoot(world, slots)
		local loot, sources, candidates = {}, {}, {}
		for index, slot in ipairs(slots) do
			loot[index] = slot.link or ITEM
			sources[index] = slot.source
			candidates[index] = slot.candidates
		end
		world.byName.Me.loot = loot
		world.byName.Me.lootSources = sources
		world.byName.Me.lootThreshold = 99
		world.as("Me")
		S.masterLootCandidates = candidates
		world.fire("Me", "LOOT_OPENED")
		return world.as("Me")
	end

	local function bobHandoff(host, extra)
		local fields = {
			drawId = "assign1",
			link = ITEM,
			itemId = 20001,
			name = "Epic A",
			quality = 4,
			winner = "Bob-Realm",
			tier = "N",
			charged = 1,
		}
		for key, value in pairs(extra or {}) do
			fields[key] = value
		end
		return assert(host.handoff.add(fields))
	end

	local function sealCorpseSelfWin(world, sourceGuid)
		local host = world.as("Me")
		host.draw.random = lastClaimant
		local item = assert(host.lootintake.stage(ITEM, { specs = {}, professions = {} }, "", {
			origin = "loot",
			sourceGuid = sourceGuid,
		}))
		assert(host.queue.add(item))
		assert(host.drawhost.startQueue())
		world.flush()
		world.advance(1)
		sealOpenDraw(world)
		return world.as("Me")
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		local entry = bobHandoff(host)
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob", "Cat" } } })
		local played = recordSounds(host)
		local target, why = host.lootassign.findTarget(entry)
		check(
			"assign_dispatches_master_loot: findTarget resolves the live slot and Bob's candidate index",
			target ~= nil and target.slot == 1 and target.candidateId == 2 and why == nil
		)
		check(
			"assign_dispatches_master_loot: Assign dispatches GiveMasterLoot with latch audio and keeps the entry pending",
			host.lootassign.assign(entry) == true
				and #S.giveMasterLootCalls == 1
				and S.giveMasterLootCalls[1].slot == 1
				and S.giveMasterLootCalls[1].candidateId == 2
				and played[1] == "latch"
				and host.handoff.count() == 1
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		local entry = bobHandoff(host, { drawId = "assign-not-host" })
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob", "Cat" } } })
		local played = recordSounds(host)
		world.host = "Bob"
		host = world.as("Me")
		check("assign_refuses_when_not_host: fixture drops the host role", host.canHost() == false)
		S.chat = {}
		local refused, why = host.lootassign.assign(entry)
		check(
			"assign_refuses_when_not_host: non-host Assign refuses with the Master Looter reason, no dispatch, no latch, entry unchanged",
			refused == nil
				and why == "only the Master Looter can do that"
				and chatText():find("Handoff assign refused: only the Master Looter can do that", 1, true) ~= nil
				and #S.giveMasterLootCalls == 0
				and #played == 0
				and host.handoff.count() == 1
				and host.handoff.pending()[1] == entry
		)
		S.chat = {}
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check(
			"assign_refuses_when_not_host: slot clear after the refusal records no snapshot and clears or mis-credits nothing",
			host.handoff.count() == 1
				and host.handoff.pending()[1] == entry
				and chatText():find("Handoff delivered", 1, true) == nil
				and #played == 0
		)
		world.host = "Me"
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob", "Cat" } } })
		check(
			"assign_refuses_when_not_host: restoring the host role lets Assign dispatch on the ordinary path",
			host.lootassign.assign(entry) == true
				and #S.giveMasterLootCalls == 1
				and S.giveMasterLootCalls[1].slot == 1
				and S.giveMasterLootCalls[1].candidateId == 2
				and played[1] == "latch"
				and host.handoff.count() == 1
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		local entry = bobHandoff(host, { drawId = "assign2", origin = "loot", sourceGuid = "srcB" })
		host = openLoot(world, {
			{ source = "srcA", candidates = { "Me", "Bob" } },
			{ source = "srcB", candidates = { "Me", "Bob" } },
		})
		local target = host.lootassign.findTarget(entry)
		check(
			"assign_prefers_origin_source: the originating corpse slot wins over an identical duplicate",
			target ~= nil
				and target.slot == 2
				and host.lootassign.assign(entry) == true
				and S.giveMasterLootCalls[1].slot == 2
		)
		host = openLoot(world, { { source = "srcA", candidates = { "Me", "Bob" } } })
		local fallback = host.lootassign.findTarget(entry)
		check(
			"assign_prefers_origin_source: with the origin gone, Assign falls back to the eligible duplicate slot",
			fallback ~= nil
				and fallback.slot == 1
				and host.lootassign.assign(entry) == true
				and S.giveMasterLootCalls[2].slot == 1
				and host.handoff.count() == 1
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		local entry = bobHandoff(host, { drawId = "assign3" })
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Cat" } } })
		local target, why = host.lootassign.findTarget(entry)
		local refused, refuseWhy = host.lootassign.assign(entry)
		check(
			"assign_refuses_ineligible_or_combat: winner absent from candidates refuses with a tooltip reason and no dispatch",
			target == nil
				and why ~= nil
				and why:find("is not eligible on this corpse", 1, true) ~= nil
				and refused == nil
				and refuseWhy == why
				and #S.giveMasterLootCalls == 0
				and host.handoff.count() == 1
		)
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob" } } })
		S.combat = true
		local combatRefused, combatWhy = host.lootassign.assign(entry)
		check(
			"assign_refuses_ineligible_or_combat: combat lock refuses Assign without dispatch",
			combatRefused == nil and combatWhy:find("combat", 1, true) ~= nil and #S.giveMasterLootCalls == 0
		)
		S.combat = false
		world.fire("Me", "LOOT_CLOSED")
		host = world.as("Me")
		local closedTarget, closedWhy = host.lootassign.findTarget(entry)
		check(
			"assign refuses with the window closed: no live slot names the open-loot reason",
			closedTarget == nil and closedWhy == "Item not in open loot window"
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob" })
		local host = world.as("Me")
		local entry = bobHandoff(host, { drawId = "assign4" })
		host = openLoot(world, { { source = "src1", candidates = { "Me", S.sealed() } } })
		local ok, target, why = pcall(function()
			return host.lootassign.findTarget(entry)
		end)
		local refused = host.lootassign.assign(entry)
		check(
			"assign_sealed_fails_closed: a sealed candidate name raises no error and dispatches nothing",
			ok
				and target == nil
				and why ~= nil
				and refused == nil
				and #S.giveMasterLootCalls == 0
				and host.handoff.count() == 1
		)
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob" } } })
		world.byName.Me.loot[1] = S.sealed()
		world.fire("Me", "UPDATE_MASTER_LOOT_LIST")
		host = world.as("Me")
		local okLink, linkTarget = pcall(function()
			return host.lootassign.findTarget(entry)
		end)
		check(
			"assign_sealed_fails_closed: a sealed slot link fails closed with no dispatch",
			okLink and linkTarget == nil and host.lootassign.assign(entry) == nil and #S.giveMasterLootCalls == 0
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		local first = bobHandoff(host, { drawId = "assign5a" })
		local second = assert(host.handoff.add({
			drawId = "assign5b",
			link = ITEM,
			itemId = 20001,
			name = "Epic A",
			quality = 4,
			winner = "Cat-Realm",
			tier = "N",
			charged = 1,
		}))
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob", "Cat" } } })
		local played = recordSounds(host)
		S.chat = {}
		check("assign the first winner", host.lootassign.assign(first) == true)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check(
			"assign_slot_cleared_verifies_fifo: only the assigned winner clears, with notice and completion audio",
			host.handoff.count() == 1
				and host.handoff.pending()[1] == second
				and chatText():find("Handoff delivered", 1, true) ~= nil
				and chatText():find("Bob", 1, true) ~= nil
				and played[#played] == "complete"
		)
		check("fifo_conservation_after_assign: delivered plus pending equals awarded", 1 + host.handoff.count() == 2)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		bobHandoff(host, { drawId = "assign6" })
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob", "Cat" } } })
		S.chat = {}
		GiveMasterLoot(1, 2)
		check(
			"blizzard_assign_auto_clears: the hooked Blizzard assignment alone clears nothing yet",
			#S.giveMasterLootCalls == 1 and host.handoff.count() == 1
		)
		local played = recordSounds(host)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check(
			"blizzard_assign_auto_clears: slot clear after the Blizzard assignment clears the winner FIFO",
			host.handoff.count() == 0
				and chatText():find("Handoff delivered", 1, true) ~= nil
				and played[#played] == "complete"
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob" })
		local host = world.as("Me")
		local entry = bobHandoff(host, { drawId = "assign7" })
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob" } } })
		S.chat = {}
		GiveMasterLoot(1, 1)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check(
			"ml_self_bag_preserves_winner_handoff: Master Looter self-assign keeps the winner pending for trade",
			host.handoff.count() == 1
				and host.handoff.pending()[1] == entry
				and chatText():find("Handoff delivered", 1, true) == nil
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob" })
		local host = world.as("Me")
		local entry = bobHandoff(host, { drawId = "assign8" })
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob" } } })
		check("assign dispatches before the failure", host.lootassign.assign(entry) == true)
		world.fire("Me", "LOOT_CLOSED")
		host = world.as("Me")
		check(
			"failed_assign_keeps_pending: closing loot without a slot clear keeps the entry pending",
			host.handoff.count() == 1 and host.handoff.pending()[1] == entry
		)
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob" } } })
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check(
			"failed_assign_keeps_pending: the closed-window snapshot cannot clear a later slot",
			host.handoff.count() == 1
		)
		-- Stale snapshot: dispatched, then the confirmation lands past the 5s TTL.
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob" } } })
		GiveMasterLoot(1, 2)
		S.clock = S.clock + 6
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check(
			"failed_assign_keeps_pending: a confirmation older than the assign TTL is ignored",
			host.handoff.count() == 1 and host.handoff.pending()[1] == entry
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		local entry = bobHandoff(host, { drawId = "assign9" })
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob", "Cat" } } })
		S.chat = {}
		GiveMasterLoot(1, 3)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		local text = chatText()
		check(
			"wrong_recipient_warns_and_keeps_pending: the third-party assignment warns with both names and keeps the entry",
			host.handoff.count() == 1
				and host.handoff.pending()[1] == entry
				and text:find("Cat-Realm", 1, true) ~= nil
				and text:find("Bob-Realm", 1, true) ~= nil
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = sealCorpseSelfWin(world, "srcSelf")
		local entry = host.handoff.pending()[1]
		-- check: corpse_self_win_enqueues_and_clears
		check(
			"corpse_self_win_enqueues_and_clears: the corpse-origin self-win enqueues one handoff charged one point",
			host.handoff.count() == 1
				and entry ~= nil
				and entry.winner == "Me-Realm"
				and entry.origin == "loot"
				and entry.sourceGuid == "srcSelf"
				and entry.charged == 1
				and host.session.row("Me-Realm").need == 1
		)
		host = openLoot(world, { { source = "srcSelf", candidates = { "Me", "Bob" } } })
		check(
			"corpse_self_win_enqueues_and_clears: Assign to self dispatches the originating slot",
			host.lootassign.assign(entry) == true
				and S.giveMasterLootCalls[1].slot == 1
				and S.giveMasterLootCalls[1].candidateId == 1
		)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check(
			"corpse_self_win_enqueues_and_clears: the confirmed self-assign clears the self handoff",
			host.handoff.count() == 0
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = sealCorpseSelfWin(world, "srcSelf")
		host = openLoot(world, { { source = "srcSelf", candidates = { "Me", "Bob" } } })
		GiveMasterLoot(1, 1)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check(
			"corpse_self_win_enqueues_and_clears: Blizzard self-loot assignment clears it on slot clear",
			host.handoff.count() == 0
		)
	end

	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = openLoot(world, { { source = "srcSelf", candidates = { "Me", "Bob" } } })
		GiveMasterLoot(1, 1)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = sealCorpseSelfWin(world, "srcSelf")
		-- check: already_bagged_self_win_skips_handoff
		check(
			"already_bagged_self_win_skips_handoff: the pre-seal self-bag suppresses the duplicate self handoff",
			host.handoff.count() == 0 and host.session.row("Me-Realm").need == 1
		)
		host = sealCorpseSelfWin(world, "srcSelf")
		check(
			"already_bagged_self_win_skips_handoff: the bagged record is consumed once, so a later corpse self-win enqueues",
			host.handoff.count() == 1 and host.handoff.pending()[1].sourceGuid == "srcSelf"
		)
	end

	-- check: requeued_and_replicated_items_keep_origin
	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		host.draw.random = lastClaimant
		local item = assert(host.lootintake.stage(ITEM, { specs = {}, professions = {} }, "", {
			origin = "loot",
			sourceGuid = "srcTakeover",
		}))
		assert(host.queue.add(item))
		assert(host.drawhost.startQueue())
		world.flush()
		world.advance(1)
		host = world.as("Me")
		local parsed = host.draw.fromFields(host.draw.fields())
		local startedOrigin = parsed and parsed.origin
		assert(host.recovery.abortDraw())
		host = world.as("Me")
		local front = host.queue.list()[1]
		local replicated = host.sync.readQueue(host.sync.queueFields("nz1"))
		local replOrigin = replicated and replicated.items[1] and replicated.items[1].origin
		assert(host.drawhost.startQueue())
		world.flush()
		world.advance(1)
		host = sealOpenDraw(world)
		local pending = host.handoff.pending()[1]
		check(
			"requeued_and_replicated_items_keep_origin: START, requeue and QUEUESTATE keep origin; the takeover self-win enqueues",
			startedOrigin == "loot"
				and front ~= nil
				and front.origin == "loot"
				and front.sourceGuid == "srcTakeover"
				and replOrigin == "loot"
				and host.handoff.count() == 1
				and pending ~= nil
				and pending.origin == "loot"
				and pending.sourceGuid == "srcTakeover"
		)
	end

	-- Peer half of the same check: a peer whose START carried origin="loot"
	-- requeues with that origin when the host cancels the draw.
	do
		resetLoot()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		host.draw.random = lastClaimant
		local item = assert(host.lootintake.stage(ITEM, { specs = {}, professions = {} }, "", {
			origin = "loot",
			sourceGuid = "srcPeerCancel",
		}))
		assert(host.queue.add(item))
		assert(host.drawhost.startQueue())
		world.flush()
		world.advance(1)
		local bob = world.as("Bob")
		local peerOrigin = bob.draw.current and bob.draw.current.origin
		host = world.as("Me")
		assert(host.drawhost.cancel("test cancel"))
		world.flush()
		world.advance(1)
		bob = world.as("Bob")
		local requeued = bob.queue.list()[1]
		check(
			"requeued_and_replicated_items_keep_origin: peer START origin survives the CANCEL requeue",
			peerOrigin == "loot" and requeued ~= nil and requeued.origin == "loot",
			"peerOrigin=" .. tostring(peerOrigin) .. " requeued=" .. tostring(requeued and requeued.origin)
		)
	end

	-- Layer-2 invariants: dispatch alone never shrinks pending, repeat Assign on one slot is
	-- idempotent in effect, and the confirmed clear applies exactly once.
	do
		resetLoot()
		local world = group({ "Me", "Bob" })
		local host = world.as("Me")
		local entry = bobHandoff(host, { drawId = "assignL2" })
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob" } } })
		local first = host.lootassign.assign(entry)
		local second = host.lootassign.assign(entry)
		check(
			"assign_idempotent_per_slot: repeat Assign before confirmation keeps one pending entry and one slot",
			first == true
				and second == true
				and host.handoff.count() == 1
				and #S.giveMasterLootCalls == 2
				and S.giveMasterLootCalls[1].slot == S.giveMasterLootCalls[2].slot
		)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check(
			"assign_idempotent_per_slot: the confirmed clear fires once and a repeat clear is a no-op",
			host.handoff.count() == 0
		)
	end
end

-- Wave 2 hybrid Assign/Slot overlay verifiers: closed-loot Slot fallback, eligible-corpse
-- Assign dispatch, corpse-reopen auto-unhide, ineligible and trade-fallback tooltips, and
-- the corpse-origin self-win Assign row. Engine behaviour itself is covered above.
do
	local function resetLootView()
		resetTrade()
		S.masterLootCandidates, S.giveMasterLootCalls = {}, {}
		S.isMasterLooter = true
		S.loot, S.lootSources = {}, {}
	end

	local function openLoot(world, slots)
		local loot, sources, candidates = {}, {}, {}
		for index, slot in ipairs(slots) do
			loot[index] = slot.link or ITEM
			sources[index] = slot.source
			candidates[index] = slot.candidates
		end
		world.byName.Me.loot = loot
		world.byName.Me.lootSources = sources
		world.byName.Me.lootThreshold = 99
		world.as("Me")
		S.masterLootCandidates = candidates
		world.fire("Me", "LOOT_OPENED")
		return world.as("Me")
	end

	local function tipText(btn)
		GameTooltip.visible = false
		GameTooltip.lines = {}
		btn:onHot(true)
		local text = table.concat(GameTooltip.lines, "\n")
		btn:onHot(false)
		return text
	end

	local function bobEntry(host, extra)
		local fields = {
			drawId = "view1",
			link = ITEM,
			itemId = 20001,
			name = "Epic A",
			quality = 4,
			winner = "Bob-Realm",
			tier = "N",
			charged = 1,
		}
		for key, value in pairs(extra or {}) do
			fields[key] = value
		end
		return assert(host.handoff.add(fields))
	end

	-- The verifier named by the spec: hiding the overlay, closing and reopening a matching
	-- corpse out of combat surfaces it again with Assign enabled, and the confirmed slot
	-- clear then removes the entry FIFO.
	do
		resetLootView()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		local entry = bobEntry(host, { drawId = "view-reopen" })
		world.fire("Me", "PLAYER_LOGIN")
		host = world.as("Me")
		local view, frame = host.handoffView, host.handoffView.frame
		local row = frame.list:RowForIndex(1)
		check(
			"corpse_reopen_unhides_overlay: closed loot shows disabled Slot with the trade-or-corpse tooltip",
			row ~= nil
				and row.slotBtn == row.primaryBtn
				and row.slotBtn:GetText() == "Slot"
				and row.slotBtn.enabled == false
				and tipText(row.slotBtn):find("Open corpse loot or trade with Bob", 1, true) ~= nil
		)
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob", "Cat" } } })
		row = frame.list:RowForIndex(1)
		check(
			"corpse_reopen_unhides_overlay: matching open corpse enables Assign on the primary button",
			row.slotBtn:GetText() == "Assign" and row.slotBtn.enabled == true
		)
		row.slotBtn:Click()
		check(
			"corpse_reopen_unhides_overlay: Assign click dispatches GiveMasterLoot and keeps the entry pending",
			#S.giveMasterLootCalls == 1
				and S.giveMasterLootCalls[1].slot == 1
				and S.giveMasterLootCalls[1].candidateId == 2
				and host.handoff.count() == 1
				and host.handoff.pending()[1] == entry
		)
		view.hide()
		check(
			"corpse_reopen_unhides_overlay: user hide tucks the overlay away",
			frame:IsShown() == false and view._hiddenByUser == true
		)
		world.fire("Me", "LOOT_CLOSED")
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob", "Cat" } } })
		check(
			"corpse_reopen_unhides_overlay: reopening a matching corpse auto-unhides the overlay",
			frame:IsShown() == true and view._hiddenByUser == false
		)
		row = frame.list:RowForIndex(1)
		check(
			"corpse_reopen_unhides_overlay: reopened row re-enables Assign",
			row.slotBtn:GetText() == "Assign" and row.slotBtn.enabled == true
		)
		row.slotBtn:Click()
		check(
			"corpse_reopen_unhides_overlay: Assign after reopen dispatches again and stays pending",
			#S.giveMasterLootCalls == 2 and host.handoff.count() == 1
		)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check(
			"corpse_reopen_unhides_overlay: slot-clear confirmation clears the entry FIFO and auto-hides the empty overlay",
			host.handoff.count() == 0 and frame:IsShown() == false
		)
	end

	-- Priority fallbacks: an ineligible winner on an open corpse keeps a disabled Assign
	-- carrying the findTarget reason, and trading with the winner flips to enabled Slot.
	do
		resetLootView()
		local world = group({ "Me", "Bob", "Cat" })
		local host = world.as("Me")
		bobEntry(host, { drawId = "view-priority" })
		world.fire("Me", "PLAYER_LOGIN")
		host = world.as("Me")
		local frame = host.handoffView.frame
		host = openLoot(world, { { source = "src1", candidates = { "Me", "Cat" } } })
		local row = frame.list:RowForIndex(1)
		check(
			"handoff priority: ineligible winner shows disabled Assign with the findTarget reason tooltip",
			row.slotBtn:GetText() == "Assign"
				and row.slotBtn.enabled == false
				and tipText(row.slotBtn):find("Bob is not eligible on this corpse", 1, true) ~= nil
		)
		world.fire("Me", "LOOT_CLOSED")
		world.byName.Me.tradePartner = "Bob"
		world.byName.Me.bags = { [0] = { [1] = { id = 20001, link = ITEM, name = "Epic A" } } }
		S.tradeItems = {}
		world.fire("Me", "TRADE_SHOW")
		host = world.as("Me")
		row = frame.list:RowForIndex(1)
		check(
			"handoff priority: trading with the winner flips the primary to enabled Slot",
			row.slotBtn:GetText() == "Slot"
				and row.slotBtn.enabled == true
				and tipText(row.slotBtn):find("Slot in trade", 1, true) ~= nil
		)
		S.pickups, S.tradeClicks = {}, {}
		row.slotBtn:Click()
		check(
			"handoff priority: Slot click places the bag item into trade slot 1",
			#S.pickups == 1 and S.pickups[1].bag == 0 and S.pickups[1].slot == 1 and S.tradeClicks[1].slot == 1
		)
	end

	-- Corpse-origin self-win: Assign to self from the originating corpse, with the
	-- closed-loot row explaining itself instead of offering a trade Slot.
	do
		resetLootView()
		local world = group({ "Me", "Bob" })
		local host = world.as("Me")
		local entry = assert(host.handoff.add({
			drawId = "view-self",
			link = ITEM,
			itemId = 20001,
			name = "Epic A",
			quality = 4,
			winner = "Me-Realm",
			tier = "N",
			charged = 1,
			origin = "loot",
			sourceGuid = "srcSelf",
		}))
		world.fire("Me", "PLAYER_LOGIN")
		host = world.as("Me")
		local frame = host.handoffView.frame
		local row = frame.list:RowForIndex(1)
		check(
			"handoff self-win: closed loot shows disabled Assign with the self-assign tooltip",
			row.slotBtn:GetText() == "Assign"
				and row.slotBtn.enabled == false
				and tipText(row.slotBtn):find("Open corpse loot to assign to yourself", 1, true) ~= nil
		)
		host = openLoot(world, { { source = "srcSelf", candidates = { "Me", "Bob" } } })
		row = frame.list:RowForIndex(1)
		check(
			"handoff self-win: originating corpse enables Assign to self",
			row.slotBtn:GetText() == "Assign" and row.slotBtn.enabled == true
		)
		row.slotBtn:Click()
		check(
			"handoff self-win: Assign click dispatches the self candidate and stays pending",
			#S.giveMasterLootCalls == 1
				and S.giveMasterLootCalls[1].slot == 1
				and S.giveMasterLootCalls[1].candidateId == 1
				and host.handoff.count() == 1
				and host.handoff.pending()[1] == entry
		)
		world.fire("Me", "LOOT_SLOT_CLEARED", 1)
		host = world.as("Me")
		check("handoff self-win: confirmed self-assign clears the entry", host.handoff.count() == 0)
	end
end

-- ===== Wave 3 UI verifiers append above this footer =====
print = S.realPrint
io.write("test_handoff ok\n")
