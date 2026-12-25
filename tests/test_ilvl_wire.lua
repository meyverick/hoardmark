-- test_ilvl_wire.lua -- VER/REQVER version-presence kinds (task 3.1): byte
-- budget and member/host routing trust rules. ILVL/REQILVL kinds are removed;
-- item levels travel through the member-facts library only.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 1, nil } -- Alice-Realm is the host

-- Version kinds are registered singles and refuse chunking; item-level kinds are gone.
for _, kind in ipairs({ "VER", "REQVER" }) do
	check(kind .. " is single", ns.WIRE_KINDS.single[kind] == true)
	check(kind .. " refuses chunking", ns.chunk(kind, "n", {}) == nil)
end
for _, kind in ipairs({ "ILVL", "REQILVL" }) do
	check(kind .. " kind removed", ns.WIRE_KINDS.single[kind] == nil and ns.encode(kind, { "1" }) == nil)
	check(kind .. " refuses decode", ns.decode("HDM2|" .. kind .. "|1") == nil)
end

-- Round trips with escapes intact, one message each, far under budget.
local ver = assert(ns.encode("VER", { "10.20.30" }))
check("VER fits", #ver <= 255)
check("VER fields", ns.decode(ver).fields[1] == "10.20.30")
check("oversize single refused", ns.encode("VER", { string.rep("9", 300) }) == nil)

-- HELLO accepts an optional trailing version; epoch-only still decodes.
local bare = assert(ns.decode(assert(ns.encode("HELLO", { "7" }))))
check("epoch-only HELLO", bare.kind == "HELLO" and bare.fields[1] == "7" and bare.fields[2] == nil)
local tagged = assert(ns.decode(assert(ns.encode("HELLO", { "7", "0.2.0" }))))
check("versioned HELLO", tagged.fields[1] == "7" and tagged.fields[2] == "0.2.0")

-- Routing: member version reports accepted from anyone, requests host-only.
local got = {}
ns.msgHandlers.VER = function(sender, f)
	got[#got + 1] = { kind = "VER", sender = sender, version = f[1] }
end
ns.msgHandlers.REQVER = function(sender, f)
	got[#got + 1] = { kind = "REQVER", sender = sender, nonce = f[1] }
end
ns.route(assert(ns.encode("VER", { "0.1.0" })), "Bob-Realm")
check("member VER recorded", #got == 1 and got[1].kind == "VER" and got[1].version == "0.1.0")
ns.route(assert(ns.encode("REQVER", { "n2" })), "Bob-Realm")
check("non-host pulls dropped", #got == 1)
ns.route(assert(ns.encode("REQVER", { "n3" })), "Alice-Realm")
check("host pull delivered", #got == 2 and got[2].kind == "REQVER" and got[2].nonce == "n3")
ns.route(assert(ns.encode("VER", { "0.2.0" })), "Alice-Realm")
check("host report delivered", got[3].level == nil and got[3].version == "0.2.0")

S.realPrint("test_ilvl_wire ok\n")
