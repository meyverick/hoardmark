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
check("bare server names fall back to the normalized realm", ns.fullName("party1") == "Jaina-Realm")
S.bareNames = false
check("canonical adds the local realm", ns.canonical("Jaina") == "Jaina-Realm")
check("same name different realm never merges", not ns.sameCharacter("Jaina-Realm", "Jaina-Other"))
check("case-insensitive match", ns.sameCharacter("jaina-realm", "Jaina"))
check(
	"sender with surname matches roster",
	(function()
		S.setGroup({ "Thrall Stormrage" }, { party1 = "Area52" })
		return ns.isGroupMember("Thrall Stormrage-Area52") and not ns.isGroupMember("Thrall-Area52")
	end)()
)

-- Trial roles refuse hosting even with the loot method.
S.setGroup({ "Alice" })
S.lootMethod = { 2, 0, nil }
S.trial = true
check("trial account cannot host", not ns.canHost() and not ns.resolveMasterLooter().isMasterLooter)
S.trial, S.veteranTrial = false, true
check("veteran trial cannot host", not ns.canHost())
S.veteranTrial = false

-- Forged senders: traffic from outside the group never reaches the router.
local routed = 0
ns.route = function()
	routed = routed + 1
end
S.setGroup({ "Alice" })
ns.onAddonMessage("LootRoll", "x", "PARTY", "Alice-Realm")
check("member accepted", routed == 1)
ns.onAddonMessage("LootRoll", "x", "PARTY", "Mallory-Realm")
check("non-member forged sender rejected", routed == 1)
ns.onAddonMessage("LootRoll", "x", "WHISPER", "Alice-Realm")
check("non-group channel rejected", routed == 1)
ns.onAddonMessage("Other", "x", "PARTY", "Alice-Realm")
check("foreign prefix rejected", routed == 1)
ns.onAddonMessage("LootRoll", "x", "INSTANCE_CHAT", "Alice-Realm")
check("instance chat accepted", routed == 2)
ns.onAddonMessage("Hoardmark", "x", "PARTY", "Alice-Realm")
check("new prefix accepted", routed == 3)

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
