-- test_tickets.lua -- integer ticket weights, calibration curve, floor and monotonicity.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.load("core.lua", "tickets.lua")
local tickets = ns.tickets

check("IP 0 gives 100", tickets.weight(0) == 100)
check("IP 25 gives 66", tickets.weight(25) == 66)
check("IP 50 gives 50", tickets.weight(50) == 50)
check("IP 100 gives 33", tickets.weight(100) == 33)
check("IP 300 gives 14", tickets.weight(300) == 14)
check("IP 5000 gives floor 1", tickets.weight(5000) == 1)
check("negative IP clamps to 0", tickets.weight(-50) == 100)
check("nil IP clamps to 0", tickets.weight(nil) == 100)

local prev = tickets.weight(0)
for ip = 0, 10000 do
	local w = tickets.weight(ip)
	check("integer weight at " .. ip, w == math.floor(w))
	check("weight floor at " .. ip, w >= 1 and w <= 100)
	check("monotonic non-increase at " .. ip, w <= prev)
	prev = w
end

print = S.realPrint
io.write("test_tickets ok\n")
