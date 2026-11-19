-- votecard.lua -- the compact vote strip's logic: pure status, tier state, declaration and
-- result lines plus the show/hide lifecycle driven by draw events. Widgets live in
-- votecard_view, controller/keyboard focus in votecard_focus.

local ns = _G.Hoardmark

local card = { URGENT_AT = 10, STATUS_INTERVAL = 0.5 }
ns.votecard = card

card.TIERS = {
	{ key = "N", label = "Need" },
	{ key = "G", label = "Greed" },
	{ key = "R", label = "Roll" },
	{ key = "X", label = "Pass" },
}

local function display(name)
	return ns.standingsRows.displayName(name)
end

function card.isUrgent(remaining)
	return remaining ~= nil and remaining <= card.URGENT_AT
end

function card.timeText(remaining)
	return math.ceil(math.max(0, remaining)) .. "s"
end

-- The item name without chat-link brackets; one helper shared with the tool window's rows.
card.itemTitle = ns.createRows.itemTitle

-- The status line for a draw in any phase: collecting, declared, or sealed.
function card.statusText(d)
	if not d then
		return ""
	end
	if d.phase == "locked" then
		if d.winner then
			local base = display(d.winner) .. " wins " .. ns.drawhost.TIER_NAME[d.winnerTier]
			if d.winnerTier == ns.TIER.NEED and d.record then
				local charge = (d.record.price and d.record.price > 0) and (d.record.price .. " IP") or "free"
				return base .. " (" .. charge .. ")"
			end
			return base
		end
		return "No votes."
	elseif d.phase == "locking" then
		return "Locking..."
	end
	local mine = d.myTier or (d.tally and d.tally[ns.playerName()] and d.tally[ns.playerName()].tier)
	if mine then
		return "You voted " .. ns.drawhost.TIER_NAME[mine]
	end
	if d.pendingTier then
		return "Sending " .. ns.drawhost.TIER_NAME[d.pendingTier] .. "..."
	end
	if ns.draw.frozen then
		return ns.combat.status() or "Frozen by combat"
	end
	return "Choose now: " .. card.timeText(d.remaining)
end

-- The second line of the strip's name inset: the Master Looter's quoted note while the vote is
-- open and undeclared, then the player's declaration, the sealed result, or the freeze text.
function card.detailLine(d)
	if not d then
		return ""
	end
	local mine = d.myTier or d.pendingTier or (d.tally and d.tally[ns.playerName()] and d.tally[ns.playerName()].tier)
	if d.phase ~= "open" or mine or ns.draw.frozen then
		return card.statusText(d)
	end
	if d.note ~= nil and d.note ~= "" then
		return '"' .. d.note .. '"'
	end
	return ""
end

-- Tally, drawer, filter-chip and PR-preview helpers were deleted with the tall card:
-- the strip shows only the player's own declaration and the sealed result line.

-- Seals are automatic and final: the strip never offers validate, re-roll, close or refuse.
-- The chat announce line is the durable record; the result line below names the outcome.

function card.vote(tier)
	if
		(ns.UIStyle and ns.UIStyle.InCombat and ns.UIStyle.InCombat()) or (_G.InCombatLockdown and InCombatLockdown())
	then
		return false, "not available in combat"
	end
	local ok, why = ns.peerstate.declare(tier)
	if ok then
		ns.sound.play("stamp")
		ns.dispatch("VOTE_CAST", tier)
	end
	return ok, why
end

-- Which tiers the player may press and why not. Roll and Pass are always available while live.
function card.tierState(d)
	if not d then
		return {
			N = { enabled = false },
			G = { enabled = false },
			R = { enabled = false },
			X = { enabled = false },
		}
	end
	local tiers, reasons, _, pending =
		ns.eligibility.tiers(d.filter, ns.eligibilityFacts.read(d.itemId), d.itemId, d.phase ~= "open")
	local chosenTier = d.myTier or d.pendingTier
	local live = d.phase == "open" and not ns.draw.frozen and chosenTier == nil
	local state = {}
	for _, tier in ipairs(card.TIERS) do
		local key = tier.key
		state[key] = {
			enabled = live and tiers[key],
			pending = live and pending[key] == true,
			chosen = chosenTier == key,
			unchosen = chosenTier ~= nil and chosenTier ~= key,
			reason = reasons[key],
		}
	end
	return state
end

local function onShow()
	if ns.cardView then
		ns.cardView.show()
	end
end

local function onHide()
	if ns.cardView then
		ns.cardView.hide()
	end
end

local function onUpdate()
	if ns.cardView then
		ns.cardView.refresh()
	end
end

ns.on("DRAW_STARTED", onShow)
ns.on("DRAW_SYNCED", onShow)
ns.on("DRAW_LOCKED", onUpdate)
ns.on("VOTE_CAST", onUpdate)
ns.on("DRAW_ACK", onUpdate)
ns.on("DRAW_DECLINE", onUpdate)
ns.on("DRAW_TALLY", onUpdate)
-- A member leaving can cancel the draw; eligibility and lock state repaint.
ns.on("GROUP_ROSTER_UPDATE", onUpdate)
ns.on("COMBAT_FREEZE", onUpdate)
ns.on("COMBAT_UNFREEZE", onUpdate)
ns.on("DRAW_FINISHED", onHide)
ns.on("DRAW_CANCELLED", onHide)
ns.on("DRAW_ABORTED", onHide)
ns.on("UI_SHOW", function()
	if ns.draw.current then
		onShow()
	end
end)
