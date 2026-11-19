-- test_group.lua -- Master Looter resolve, injected override, identity, trial refusal, forged senders.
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
check("party id 0 names the player as host", ns.isHostSender("Me-Realm") == true)
check("canHost in a group", ns.canHost() == true)
S.lootMethod = { 2, 1, nil }
check("party id 1 is another member", ns.resolveMasterLooter().isMasterLooter == false)
check("party id 1 host is Alice", ns.isHostSender("Alice-Realm") and not ns.isHostSender("Me-Realm"))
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
check("raid host sender", ns.isHostSender("Bob-Realm") and not ns.isHostSender("Me-Realm"))

-- Injected override, never the dev.lua file.
ns = S.load("core.lua", "group.lua")
S.setGroup({ "Alice" })
S.lootMethod = { 0, 0, nil }
check("no override, no host", not ns.canHost())
ns.hostOverride = {
	enabled = function()
		return true
	end,
	isOwner = function(name)
		return ns.bareName(name) == "Me"
	end,
}
check("injected override hosts", ns.canHost() and ns.isHostSender("Me-Realm"))
check("injected override rejects others", not ns.isHostSender("Alice-Realm"))

-- Loading dev.lua with its owner emptied (headless default) is inert.
ns = S.load("core.lua", "dev.lua", "group.lua")
S.setGroup({ "Alice" })
S.lootMethod = { 0, 0, nil }
check("dev.lua with an empty owner grants nothing", not ns.canHost())
ns.dev.owner = "Me"
check("dev.lua owner hosts", ns.canHost())

-- Without dev.lua the group layer still works (release deletion breaks nothing).
ns = S.load("core.lua", "group.lua")
check("release build has no override", ns.hostOverride == nil)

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
ns.onAddonMessage("Hoardmark", "x", "PARTY", "Brann Stormvale")
check("space-joined sender matches the roster", routedTo[1] == "Brann-Stormvale")
ns.onAddonMessage("Hoardmark", "x", "PARTY", "brann-stormvale")
check("hyphen sender matches regardless of case", routedTo[2] == "Brann-Stormvale")
ns.onAddonMessage("Hoardmark", "x", "PARTY", "Me Realm")
check("own message matches in the space-joined form", routedTo[3] == "Me-Realm")
ns.onAddonMessage("Hoardmark", "x", "PARTY", "Cora")
check("a bare name resolves when exactly one member has it", routedTo[4] == "Cora-Stormvale")
S.setGroup({ "Brann", "Brann" }, { party1 = "Stormvale", party2 = "Moonvale" })
ns.onAddonMessage("Hoardmark", "x", "PARTY", "Brann")
check("an ambiguous bare name matches nobody", #routedTo == 4)
ns.onAddonMessage("Hoardmark", "x", "PARTY", "Brann Moonvale")
check("same first name with another second component stays separate", routedTo[5] == "Brann-Moonvale")
ns.onAddonMessage("Hoardmark", "x", "PARTY", "Cora Stormvale")
check("a sender matching no member is ignored", #routedTo == 5)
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
check("host authority holds in the space-joined form", ns.isHostSender("Brann Stormvale") == true)
check("another member's space-joined form is not the host", ns.isHostSender("Me Realm") == false)
check("senderToken resolves the space-joined form", ns.senderToken("Brann Stormvale") == "party1")
check("an absent bare name takes the local server component", ns.canonical("Zed") == "Zed-Realm")

-- One entry per member across forms.
local ilvlNs = S.load("core.lua", "group.lua", "protocol.lua", "sync_tx.lua", "ilvl.lua")
S.setGroup({ "Brann" }, { party1 = "Stormvale" })
ilvlNs.ilvl.record("Brann Stormvale", 100, "0.1.0")
ilvlNs.ilvl.record("Brann-Stormvale", 101, "0.1.0")
local entryCount = 0
for _ in pairs(ilvlNs.ilvl.entries) do
	entryCount = entryCount + 1
end
check("reports under both forms share one entry", entryCount == 1)
ns = S.load("core.lua", "group.lua")

-- Trial roles refuse hosting even with the loot method.
S.setGroup({ "Alice" })
S.lootMethod = { 2, 0, nil }
S.trial = true
check("trial account cannot host", not ns.canHost() and not ns.resolveMasterLooter().isMasterLooter)
S.trial, S.veteranTrial = false, true
check("veteran trial cannot host", not ns.canHost())
S.veteranTrial = false

-- Forged senders and whisper channel rules: only Hoardmark prefix; WHISPER only for FACTS/DECLARE/ACK from members.
local routed = {}
ns.route = function(text, who, channel)
	routed[#routed + 1] = { text = text, who = who, channel = channel }
end
S.setGroup({ "Alice" })
ns.onAddonMessage("Hoardmark", "HDM1|HELLO|1", "PARTY", "Alice-Realm")
check("member accepted on PARTY", #routed == 1 and routed[1].who == "Alice-Realm")
ns.onAddonMessage("Hoardmark", "HDM1|HELLO|1", "PARTY", "Mallory-Realm")
check("non-member forged sender rejected", #routed == 1)
ns.onAddonMessage("LootRoll", "LRR1|HELLO|1", "PARTY", "Alice-Realm")
check("legacy LootRoll prefix rejected", #routed == 1)
ns.onAddonMessage("Other", "HDM1|HELLO|1", "PARTY", "Alice-Realm")
check("foreign prefix rejected", #routed == 1)
ns.onAddonMessage("Hoardmark", "HDM1|HELLO|1", "INSTANCE_CHAT", "Alice-Realm")
check("instance chat accepted", #routed == 2)

-- Whispers: FACTS, DECLARE, ACK accepted from group members only; other kinds and non-members dropped.
ns.onAddonMessage("Hoardmark", "HDM1|DECLARE|1:1|N", "WHISPER", "Alice-Realm")
check("whispered DECLARE from group member accepted", #routed == 3 and routed[3].channel == "WHISPER")
ns.onAddonMessage("Hoardmark", "HDM1|FACTS|1:1|?", "WHISPER", "Alice-Realm")
check("whispered FACTS from group member accepted", #routed == 4)
ns.onAddonMessage("Hoardmark", "HDM1|ACK|1:1|1|", "WHISPER", "Alice-Realm")
check("whispered ACK from group member accepted", #routed == 5)
ns.onAddonMessage("Hoardmark", "HDM1|DECLARE|1:1|N", "WHISPER", "Mallory-Realm")
check("whispered DECLARE from non-member dropped", #routed == 5)
ns.onAddonMessage("Hoardmark", "HDM1|HELLO|1", "WHISPER", "Alice-Realm")
check("whispered non-private kind (HELLO) dropped", #routed == 5)
ns.onAddonMessage("Hoardmark", "HDM1|START|n|1/1|x", "WHISPER", "Alice-Realm")
check("whispered START dropped", #routed == 5)
ns.onAddonMessage("Hoardmark", "HDM1|DECLARE|1:1|N", "GUILD", "Alice-Realm")
check("non-group GUILD channel dropped", #routed == 5)

-- Secret-restricted reads fail closed without errors.
local sealed = S.sealed()
local original = UnitFullName
UnitFullName = function()
	return sealed, "Realm"
end
check("sealed name reads nil", ns.fullName("party1") == nil)
UnitFullName = original

-- Debug command prints diagnostics, never errors.
S.chat = {}
ns.commands.debug()
check("debug prints ML ids", S.chat[1] and S.chat[1]:find("partyID", 1, true) ~= nil)

print = S.realPrint
io.write("test_group ok\n")
