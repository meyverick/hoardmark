-- test_group.lua -- Master Looter resolve, no override hook, identity, trial refusal, forged senders.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

-- Party ML resolve: masterLootPartyID == 0 means the player.
local ns = S.load("core.lua", "group.lua")
S.setGroup({ "Alice" })
S.lootMethod = { 2, 0, nil }
check("party id 0 is the player", ns.resolveMasterLooter().isMasterLooter == true)
check("party_and_raid_host_sender: party id 0 names the player as host", ns.isHostSender("Me-Realm") == true)
check("canHost in a group", ns.canHost() == true)
S.lootMethod = { 2, 1, nil }
check("party id 1 is another member", ns.resolveMasterLooter().isMasterLooter == false)
check(
	"party_and_raid_host_sender: party id 1 host is Alice",
	ns.isHostSender("Alice-Realm") and not ns.isHostSender("Me-Realm")
)
check(
	"non master loot method is nobody",
	(function()
		S.lootMethod = { 0, 0, nil }
		return ns.masterLooterName() == nil and not ns.resolveMasterLooter().isMasterLooter
	end)()
)

-- Raid ids are 1-based tokens.
S.lootMethod = { 2, nil, 2 }
S.members = { player = "Me", raid1 = "Me", raid2 = "Bob" }
check("raid id 2 is Bob", ns.masterLooterName() == "Bob-Realm")
check("party_and_raid_host_sender: raid host sender", ns.isHostSender("Bob-Realm") and not ns.isHostSender("Me-Realm"))

-- Forged draw-control from a non-host member is dropped by the router in party and raid;
-- the delivered (session) handler list is unchanged, while the host's own control lands.
ns = S.load("core.lua", "group.lua", "protocol.lua")
local delivered = {}
ns.msgHandlers.START = function(sender)
	delivered[#delivered + 1] = sender
end
local function sendStart(sender, nonce)
	for _, message in ipairs(ns.chunk("START", nonce, { "draw1" })) do
		ns.onAddonMessage("Hoardmark", message, "PARTY", sender)
	end
end
S.setGroup({ "Alice" })
S.lootMethod = { 2, 1, nil } -- party Master Looter is Alice; Me is a non-host member
sendStart("Me-Realm", "forgedparty")
-- check: forged_control_dropped
check(
	"party_and_raid_host_sender: forged party START from non-host dropped, session unchanged",
	#delivered == 0 and not ns.isHostSender("Me-Realm") and ns.isHostSender("Alice-Realm")
)
sendStart("Alice-Realm", "hostparty")
check("party_and_raid_host_sender: host party START delivered", #delivered == 1 and delivered[1] == "Alice-Realm")
S.members = { player = "Me", raid1 = "Me", raid2 = "Bob" }
S.lootMethod = { 2, nil, 2 } -- raid Master Looter is Bob; Me is a non-host member
delivered = {}
sendStart("Me-Realm", "forgedraid")
check(
	"party_and_raid_host_sender: forged raid START from non-host dropped, session unchanged",
	#delivered == 0 and not ns.isHostSender("Me-Realm") and ns.isHostSender("Bob-Realm")
)
sendStart("Bob-Realm", "hostraid")
check("party_and_raid_host_sender: host raid START delivered", #delivered == 1 and delivered[1] == "Bob-Realm")

-- No override hook: host authority comes only from the Master Loot method.
ns = S.load("core.lua", "group.lua")
S.setGroup({ "Alice" })
S.lootMethod = { 0, 0, nil }
-- check: no_override_hook_and_strict_master_loot
check(
	"no_override_hook_and_strict_master_loot",
	ns.dev == nil and ns.hostOverride == nil and ns.hostTarget == nil and ns.canHost() == false
)
ns.hostOverride = {
	enabled = function()
		return true
	end,
	isOwner = function()
		return true
	end,
}
check(
	"no_override_hook_and_strict_master_loot: injected override gives no host",
	ns.canHost() == false and ns.isHostSender("Me-Realm") == false
)
ns = S.load("core.lua", "group.lua")

-- Identity: realm suffix and surname-vs-realm.
S.setGroup({ "Thrall Stormrage" }, { party1 = "Area52" })
check("surname kept apart from realm", ns.fullName("party1") == "Thrall Stormrage-Area52")
S.bareNames = true
S.setGroup({ "Jaina" })
check("bare server names take the player's own server component", ns.fullName("party1") == "Jaina-Realm")
check("the internal realm id is never appended", not ns.fullName("party1"):find("Cluster9Realm", 1, true))
S.bareNames = false
S.members = { player = "Me" }
check("canonical adds the local server component", ns.canonical("Jaina") == "Jaina-Realm")
check("same name different realm never merges", not ns.sameCharacter("Jaina-Realm", "Jaina-Other"))
check("case-insensitive match", ns.sameCharacter("jaina-realm", "Jaina"))
check(
	"sender with surname matches roster",
	(function()
		S.setGroup({ "Thrall Stormrage" }, { party1 = "Area52" })
		return ns.isGroupMember("Thrall Stormrage-Area52") and not ns.isGroupMember("Thrall-Area52")
	end)()
)

-- Sender forms: the real client presents "First Second" while the roster identity is "First-Second",
-- and its internal normalized realm id (Cluster9Realm) is not the second component.
S.setGroup({ "Brann", "Cora" }, { party1 = "Stormvale", party2 = "Stormvale" })
local routedTo = {}
ns.route = function(_, who)
	routedTo[#routedTo + 1] = who
end
ns.onAddonMessage("Hoardmark", "HDM2|x", "PARTY", "Brann Stormvale")
-- check: space_joined_sender_matches_roster
check("space_joined_sender_matches_roster", routedTo[1] == "Brann-Stormvale")
ns.onAddonMessage("Hoardmark", "HDM2|x", "PARTY", "brann-stormvale")
-- check: hyphen_joined_sender_matches_ignoring_case
check("hyphen_joined_sender_matches_ignoring_case", routedTo[2] == "Brann-Stormvale")
ns.onAddonMessage("Hoardmark", "HDM2|x", "PARTY", "Me Realm")
-- check: own_message_matches_in_either_form
check(
	"own_message_matches_in_either_form: space-joined and hyphen forms both resolve to the player",
	routedTo[3] == "Me-Realm"
		and ns.resolveSender("Me Realm").name == "Me-Realm"
		and ns.resolveSender("Me-Realm").name == "Me-Realm"
)
ns.onAddonMessage("Hoardmark", "HDM2|x", "PARTY", "Cora")
-- check: bare_name_resolves_only_when_unique
check("bare_name_resolves_only_when_unique", routedTo[4] == "Cora-Stormvale")
S.setGroup({ "Brann", "Brann" }, { party1 = "Stormvale", party2 = "Moonvale" })
ns.onAddonMessage("Hoardmark", "HDM2|x", "PARTY", "Brann")
-- check: ambiguous_bare_name_matches_nobody
check("ambiguous_bare_name_matches_nobody", #routedTo == 4)
ns.onAddonMessage("Hoardmark", "HDM2|x", "PARTY", "Brann Moonvale")
-- check: same_first_name_never_merges
check(
	"same_first_name_never_merges: both second components resolve to their own rows",
	routedTo[5] == "Brann-Moonvale"
		and ns.resolveSender("Brann Stormvale").name == "Brann-Stormvale"
		and ns.resolveSender("Brann Moonvale").name == "Brann-Moonvale"
		and not ns.sameCharacter("Brann Stormvale", "Brann Moonvale")
)
ns.onAddonMessage("Hoardmark", "HDM2|x", "PARTY", "Cora Stormvale")
-- check: non_member_sender_ignored
check("non_member_sender_ignored", #routedTo == 5)
check(
	"sameCharacter keeps different second components apart",
	not ns.sameCharacter("Brann Stormvale", "Brann Moonvale")
)
check(
	"canonical never appends the internal realm id",
	not ns.canonical("Brann Stormvale"):find("Cluster9Realm", 1, true)
)
S.setGroup({ "Brann" }, { party1 = "Stormvale" })
S.lootMethod = { 2, 1, nil }
-- check: host_authority_in_space_joined_form
check("host_authority_in_space_joined_form", ns.isHostSender("Brann Stormvale") == true)
check("another member's space-joined form is not the host", ns.isHostSender("Me Realm") == false)
check("senderToken resolves the space-joined form", ns.senderToken("Brann Stormvale") == "party1")
-- check: bare_name_takes_local_server_component
check("bare_name_takes_local_server_component", ns.canonical("Zed") == "Zed-Realm")

-- One entry per member across forms.
local ilvlNs = S.load("core.lua", "group.lua", "protocol.lua", "sync_tx.lua", "ilvl.lua")
S.setGroup({ "Brann" }, { party1 = "Stormvale" })
ilvlNs.ilvl.onVer("Brann Stormvale", { "0.1.0" })
ilvlNs.ilvl.onVer("Brann-Stormvale", { "0.1.0" })
local entryCount = 0
for _ in pairs(ilvlNs.ilvl.entries) do
	entryCount = entryCount + 1
end
-- check: one_entry_per_member_across_forms
check("one_entry_per_member_across_forms", entryCount == 1)
ns = S.load("core.lua", "group.lua")

-- Trial roles refuse hosting even with the loot method.
S.setGroup({ "Alice" })
S.lootMethod = { 2, 0, nil }
S.trial = true
check("trial account cannot host", not ns.canHost() and not ns.resolveMasterLooter().isMasterLooter)
S.trial, S.veteranTrial = false, true
check("veteran trial cannot host", not ns.canHost())
S.veteranTrial = false

-- Forged senders and whisper channel rules: only Hoardmark prefix; WHISPER only for DECLARE/ACK from members.
local routed = {}
ns.route = function(text, who, channel)
	routed[#routed + 1] = { text = text, who = who, channel = channel }
end
S.setGroup({ "Alice" })
ns.onAddonMessage("Hoardmark", "HDM2|HELLO|1", "PARTY", "Alice-Realm")
check("member accepted on PARTY", #routed == 1 and routed[1].who == "Alice-Realm")
ns.onAddonMessage("Hoardmark", "HDM2|HELLO|1", "PARTY", "Mallory-Realm")
check("non-member forged sender rejected", #routed == 1)
ns.onAddonMessage("LootRoll", "LRR1|HELLO|1", "PARTY", "Alice-Realm")
check("legacy LootRoll prefix rejected", #routed == 1)
ns.onAddonMessage("Other", "HDM2|HELLO|1", "PARTY", "Alice-Realm")
check("foreign prefix rejected", #routed == 1)
ns.onAddonMessage("Hoardmark", "HDM2|HELLO|1", "INSTANCE_CHAT", "Alice-Realm")
check("instance chat accepted", #routed == 2)

-- Whispers: DECLARE, ACK accepted from group members only; other kinds and non-members dropped.
ns.onAddonMessage("Hoardmark", "HDM2|DECLARE|1:1|N", "WHISPER", "Alice-Realm")
check("whispered DECLARE from group member accepted", #routed == 3 and routed[3].channel == "WHISPER")
ns.onAddonMessage("Hoardmark", "HDM2|FACTS|1:1|?", "WHISPER", "Alice-Realm")
check("whispered FACTS (removed kind) dropped", #routed == 3)
ns.onAddonMessage("Hoardmark", "HDM2|ACK|1:1|1|", "WHISPER", "Alice-Realm")
check("whispered ACK from group member accepted", #routed == 4)
ns.onAddonMessage("Hoardmark", "HDM2|DECLARE|1:1|N", "WHISPER", "Mallory-Realm")
check("whispered DECLARE from non-member dropped", #routed == 4)
ns.onAddonMessage("Hoardmark", "HDM2|HELLO|1", "WHISPER", "Alice-Realm")
check("whispered non-private kind (HELLO) dropped", #routed == 4)
ns.onAddonMessage("Hoardmark", "HDM2|START|n|1/1|x", "WHISPER", "Alice-Realm")
check("whispered START dropped", #routed == 4)
ns.onAddonMessage("Hoardmark", "HDM2|DECLARE|1:1|N", "GUILD", "Alice-Realm")
check("non-group GUILD channel dropped", #routed == 4)

-- Secret-restricted reads fail closed without errors.
local sealed = S.sealed()
local original = UnitFullName
UnitFullName = function()
	return sealed, "Realm"
end
check("sealed name reads nil", ns.fullName("party1") == nil)
UnitFullName = original

-- No dev-only debug command exists.
check("debug command absent: ns.commands.debug == nil", ns.commands.debug == nil)

-- check: trial_account_reads_without_writing
do
	local W = assert(loadfile("tests/world.lua"))()(S)
	local TRIAL_LINK = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
	S.items[19019] = { name = "Thunderfury", quality = 4, ilvl = 80, req = 60, equipLoc = "" }
	S.items[TRIAL_LINK] = S.items[19019]
	local world = W.new({ "Me", "Bob" }, "Me")
	world.classes = { Me = "WARRIOR", Bob = "WARRIOR" }
	world.byName.Bob.trial = true
	for _, name in ipairs({ "Me", "Bob" }) do
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(2)
	local host = world.as("Me")
	assert(host.queue.add(assert(host.lootintake.stage(TRIAL_LINK, { specs = {}, professions = {} }, ""))))
	assert(host.drawhost.startQueue())
	world.flush()
	local bob = world.as("Bob")
	local declareWire = 0
	world.drop = function(entry)
		if entry.sender == "Bob-Realm" and entry.text:find("HDM2|DECLARE|", 1, true) then
			declareWire = declareWire + 1
		end
		return false
	end
	local refused = bob.peerstate.declare("N")
	world.flush()
	world.drop = nil
	check(
		"trial_account_reads_without_writing: trial client holds the open draw, declares by no wire",
		bob.draw.current ~= nil
			and bob.draw.current.phase == "open"
			and refused == false
			and bob.draw.current.myTier == nil
			and bob.draw.current.pendingTier == nil
			and declareWire == 0
	)
	world.as("Me") -- restore the non-trial client globals
end

print = S.realPrint
io.write("test_group ok\n")
