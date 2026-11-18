-- test_ilvl_wire.lua -- ILVL/VER/REQILVL/REQVER single-message kinds: byte budget,
-- HELLO trailing version field, and member/host routing trust rules.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 1, nil } -- Alice-Realm is the host

-- New kinds are registered singles and refuse chunking.
for _, kind in ipairs({ "ILVL", "VER", "REQILVL", "REQVER" }) do
	check(kind .. " is single", ns.WIRE_KINDS.single[kind] == true)
	check(kind .. " refuses chunking", ns.chunk(kind, "n", {}) == nil)
end

-- Round trips with escapes intact, one message each, far under budget.
local ilvl = assert(ns.encode("ILVL", { "412.35", "0.1.0" }))
check("ILVL fits", #ilvl <= 255)
local back = assert(ns.decode(ilvl))
check("ILVL fields", back.kind == "ILVL" and back.fields[1] == "412.35" and back.fields[2] == "0.1.0")
local ver = assert(ns.encode("VER", { "10.20.30" }))
check("VER fits", #ver <= 255)
check("VER fields", ns.decode(ver).fields[1] == "10.20.30")

-- Worst-plausible payload still fits: long name, maxed level and version.
local big = assert(ns.encode("ILVL", { "999.99", "999.999.999" }))
check("max payload fits", #big <= 255)
check("oversize single refused", ns.encode("ILVL", { string.rep("9", 300) }) == nil)

-- HELLO accepts an optional trailing version; epoch-only still decodes.
local bare = assert(ns.decode(assert(ns.encode("HELLO", { "7" }))))
check("epoch-only HELLO", bare.kind == "HELLO" and bare.fields[1] == "7" and bare.fields[2] == nil)
local tagged = assert(ns.decode(assert(ns.encode("HELLO", { "7", "0.2.0" }))))
check("versioned HELLO", tagged.fields[1] == "7" and tagged.fields[2] == "0.2.0")

-- Routing: member reports accepted from anyone, requests host-only.
local got = {}
ns.msgHandlers.ILVL = function(sender, f)
	got[#got + 1] = { kind = "ILVL", sender = sender, level = f[1], version = f[2] }
end
ns.msgHandlers.VER = function(sender, f)
	got[#got + 1] = { kind = "VER", sender = sender, version = f[1] }
end
ns.msgHandlers.REQILVL = function(sender, f)
	got[#got + 1] = { kind = "REQILVL", sender = sender, nonce = f[1] }
end
ns.msgHandlers.REQVER = function(sender, f)
	got[#got + 1] = { kind = "REQVER", sender = sender, nonce = f[1] }
end
ns.route(assert(ns.encode("ILVL", { "409.00", "0.1.0" })), "Bob-Realm")
ns.route(assert(ns.encode("VER", { "0.1.0" })), "Bob-Realm")
check("member ILVL recorded", #got == 2 and got[1].kind == "ILVL" and got[1].level == "409.00")
check("member VER recorded", got[2].kind == "VER" and got[2].version == "0.1.0")
ns.route(assert(ns.encode("REQILVL", { "n1" })), "Bob-Realm")
ns.route(assert(ns.encode("REQVER", { "n2" })), "Bob-Realm")
check("non-host pulls dropped", #got == 2)
ns.route(assert(ns.encode("REQILVL", { "n3" })), "Alice-Realm")
ns.route(assert(ns.encode("ILVL", { "500.00", "0.2.0" })), "Alice-Realm")
check("host pull delivered", #got == 4 and got[3].kind == "REQILVL" and got[3].nonce == "n3")
check("host report delivered", got[4].level == "500.00" and got[4].version == "0.2.0")

S.realPrint("test_ilvl_wire ok\n")
