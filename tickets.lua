-- tickets.lua -- integer ticket weights from pre-draw session IP (K = 50).
-- T(ip) = max(1, floor(5000 / (ip + 50))).

local ns = _G.Hoardmark

local tickets = {
	T_MAX = 100,
	T_MIN = 1,
	K = 50,
}
ns.tickets = tickets

function tickets.weight(ip)
	local balance = 0
	if type(ip) == "number" and ip > 0 then
		balance = math.floor(ip)
	end
	return math.max(tickets.T_MIN, math.floor((tickets.T_MAX * tickets.K) / (balance + tickets.K)))
end
