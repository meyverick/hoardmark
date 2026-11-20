-- create_focus.lua -- Vote Creation controller focus: the zones in tab order, the default focus
-- target, and the (empty) page legend. Extends the view table that create_view.lua registers.

local ns = _G.Hoardmark

local view = ns.createView

function view.zones()
	local page, fm = view.page, ns.toolfocus and ns.toolfocus.fm
	local zones = {}
	if #page.lootList.items > 0 then
		zones[#zones + 1] = page.lootList:ZoneSpec(fm, "loot")
	end
	zones[#zones + 1] = { name = "socket", controls = { page.socket, page.clear }, columns = 2 }
	zones[#zones + 1] = { name = "tags", controls = ns.tagpanel.controls(page.tags), columns = 3 }
	if #page.queueList.items > 0 then
		zones[#zones + 1] = page.queueList:ZoneSpec(fm, "queue")
	end
	zones[#zones + 1] = {
		name = "actions",
		controls = { page.clearQueue, page.enqueue, page.start },
		columns = 4,
	}
	return zones
end

function view.default()
	local page = view.page
	return (#page.lootList.items > 0 and page.lootList.focusProxy) or page.socket
end

function view.legend()
	return {}
end
