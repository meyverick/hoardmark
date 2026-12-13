-- config_view.lua -- FlareUI split Item Config Editor tab: left dark bronze pane holding
-- WowScrollBoxList of saved/active/catalog items; right dark bronze pane holding rarity
-- item header card, Class:Spec and Profession tagpanel, Save/Forget.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local view = { selected = nil, split = true, ROWS = 8, toast = 0, query = "", _pendingIds = {} }
ns.configView = view

local function itemId(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- Pure: merge the sources into one list keyed by item id (catalog, saved, then active), saved
-- items first so the Master Looter's own work leads. `facts(id)` supplies a name and quality.
function view.buildEntries(catalog, saved, active, facts)
	local byId, list = {}, {}
	local function add(id, link)
		if not id or byId[id] then
			if id and link then
				byId[id].link = link
			end
			return
		end
		local info = facts(id, link)
		local entry = {
			itemId = id,
			link = link or ("item:" .. id),
			name = info.name,
			quality = info.quality,
			saved = saved[id] ~= nil,
		}
		byId[id] = entry
		list[#list + 1] = entry
	end
	for id in pairs(saved) do
		add(id, nil)
	end
	for _, entry in ipairs(active) do
		add(entry.itemId or itemId(entry.link), entry.link)
	end
	for _, entry in ipairs(catalog) do
		add(entry.id, nil)
	end
	table.sort(list, function(a, b)
		if a.saved ~= b.saved then
			return a.saved
		end
		return (a.name or "") < (b.name or "")
	end)
	return list
end

function view.savedCountText(count)
	return count .. " Saved"
end

function view.rowText(entry)
	return (entry.saved and "* " or "  ") .. (entry.name or ("Item " .. entry.itemId))
end

local function facts(id, link)
	local catalog = ns.itemEntry(id)
	local info = ns.lootintake.itemFacts(link or ("item:" .. id))
	local source = info or catalog
	if not source then
		return { name = "Item " .. id, quality = 1 }
	end
	return { name = source.name, quality = source.quality }
end

local function activeEntries()
	local active = {}
	for _, entry in ipairs(ns.lootintake.list or {}) do
		active[#active + 1] = entry
	end
	if ns.createView and ns.createView.socketed then
		active[#active + 1] = ns.createView.socketed
	end
	if ns.queue then
		for _, entry in ipairs(ns.queue.list()) do
			active[#active + 1] = entry
		end
	end
	return active
end

view.activeEntries = activeEntries

-- Filter saved overrides (first), active loot/queue items, and up to 100 catalog matches by
-- case-insensitive name substring or numeric-id prefix. An empty query is the plain list,
-- bounded the same way: saved + active + at most the first 100 catalog records (by id), so a
-- refresh never builds the whole decoded catalog or fires per-item lookups beyond that set.
-- The full catalog is reachable only through a search query (also capped at 100).
local CATALOG_CAP = 100

function view.filterEntries(query)
	local savedAll = ns.templates.all()
	if not query or query == "" then
		-- first() forces the one-time lazy decode through the catalog API, so this slice is
		-- identical before and after any search (ns.items stays empty until decode).
		return view.buildEntries(ns.itemCatalog.first(CATALOG_CAP), savedAll, activeEntries(), facts)
	end
	local needle = query:lower()
	local numeric = query:match("^%d+$") ~= nil
	local function matches(id, name)
		if name and name:lower():find(needle, 1, true) then
			return true
		end
		return numeric and tostring(id):sub(1, #query) == query
	end
	local saved = {}
	for id in pairs(savedAll) do
		if matches(id, facts(id).name) then
			saved[id] = savedAll[id]
		end
	end
	local active = {}
	for _, entry in ipairs(activeEntries()) do
		local id = entry.itemId or itemId(entry.link)
		if id and matches(id, facts(id, entry.link).name or entry.name) then
			active[#active + 1] = entry
		end
	end
	local catalog = {}
	for _, entry in ipairs(ns.itemCatalog.search(query, CATALOG_CAP)) do
		catalog[#catalog + 1] = { id = entry.id }
	end
	return view.buildEntries(catalog, saved, active, facts)
end

function view.entries()
	return view.filterEntries(view.query)
end

-- A pure numeric query with no known item requests its data from the client once; the arrival
-- handler below then selects it. Already-known ids (catalog, saved, active) never request.
function view.maybeRequestId(query)
	if type(query) ~= "string" or not query:match("^%d+$") then
		return nil
	end
	local id = tonumber(query)
	if not id or view._pendingIds[id] then
		return id
	end
	if ns.itemCatalog.get(id) or ns.templates.get(id) then
		return id
	end
	for _, entry in ipairs(activeEntries()) do
		if (entry.itemId or itemId(entry.link)) == id then
			return id
		end
	end
	local citem = _G.C_Item
	if citem and type(citem.RequestLoadItemDataByID) == "function" then
		if type(citem.DoesItemExistByID) ~= "function" or citem.DoesItemExistByID(id) ~= false then
			view._pendingIds[id] = true
			citem.RequestLoadItemDataByID(id)
		end
	end
	return id
end

function view.onItemInfo(id, success)
	if success == false then
		return
	end
	id = tonumber(id)
	if not id or not view._pendingIds[id] then
		return
	end
	view._pendingIds[id] = nil
	view.selectById(id)
end

function view.setQuery(text)
	view.query = text or ""
	view.maybeRequestId(view.query)
	view.refresh()
end

local function say(text)
	view.page.toast:SetText(text)
	view.toast = 3
end

local function syncHeaderAndButtons(page)
	local sel, locked = view.selected, ns.mut.drawOpen()
	local isSaved = sel and ns.templates.get(sel.itemId) ~= nil
	page.header:SetEntry(
		sel and (sel.link or sel.itemId) or nil,
		sel and (sel.name or sel.link or ("Item " .. sel.itemId)) or "",
		sel and (isSaved and "Customized" or "Default") or "",
		"Select an item or drop one here to configure.",
		sel and sel.quality
	)
	page.tags:SetEditable(sel ~= nil and not locked)
	page.save:SetEnabled(sel ~= nil and not locked)
	page.forget:SetEnabled(sel ~= nil and isSaved and not locked)
end

function view.selectById(id, link)
	id = tonumber(id)
	if not id then
		return nil
	end
	local info = facts(id, link)
	local entry = { itemId = id, link = link or ("item:" .. id), name = info.name, quality = info.quality }
	view.select(entry)
	view.refresh()
	return entry
end

function view.select(entry)
	view.selected = entry
	local filter = ns.filterDefaults.resolve(entry.itemId, ns.filterDefaults.factsFor(entry))
	local template = ns.templates.get(entry.itemId)
	view.page.tags:Set(filter, template and template.note or "", entry.itemId)
	if view.page.itemList then
		view.page.itemList:RepaintRows()
	end
	syncHeaderAndButtons(view.page)
end

-- Saving overwrites the override and syncs a matching socket.
function view.save()
	local entry = view.selected
	if not entry then
		return nil, "select an item first"
	end
	local page = view.page
	local override = page.tags:GetFilter()
	override.note = page.tags:GetNote()
	local saved, why = ns.templates.save(entry.itemId, override)
	if not saved then
		say(why)
		return nil, why
	end
	local socket = ns.createView.socketed
	if socket and socket.itemId == entry.itemId then
		socket.filter, socket.note = ns.filter.copy(saved), saved.note
		ns.createView.page.tags:Set(socket.filter, socket.note, socket.itemId)
	end
	say("Saved")
	ns.sound.play("latch")
	view.refresh()
	return saved
end

-- Forgetting clears the override and resets a matching socket to the shipped default.
function view.forget()
	local entry = view.selected
	if not entry then
		return nil, "select an item first"
	end
	local had = ns.templates.forget(entry.itemId)
	if not had then
		say("nothing to forget")
		return nil, "nothing to forget"
	end
	local default = ns.filterDefaults.resolve(entry.itemId, ns.filterDefaults.factsFor(entry))
	local socket = ns.createView.socketed
	if socket and socket.itemId == entry.itemId then
		socket.filter, socket.note = ns.filter.copy(default), ""
		ns.createView.page.tags:Set(socket.filter, "", socket.itemId)
	end
	view.page.tags:Set(default, "", entry.itemId)
	say("Forgotten")
	view.refresh()
	return true
end

local function layoutConfig(page)
	ns.tool.layoutSplit(page.leftPane, page.rightPane, page, 0.39)
	local rightW = math.max(260, (page.rightPane:GetWidth() or 465) - 20)
	page.tags:Resize(rightW)
end

function view.build(page)
	if view.installLinkHook then
		view.installLinkHook()
	end
	view.page = page
	local left, right = ns.tool.createSplitPanes(page, ns.tool.window)
	page.leftPane, page.rightPane = left, right

	page.count = UIStyle.Text(left, "small", "LEFT")
	page.count:SetTextColor(UIStyle.Color("dim"))
	page.count:SetPoint("TOPLEFT", left, "TOPLEFT", 10, -10)
	-- keyboard-task: item name, item ID, or Shift-clicked item link
	page.search = UIStyle.CreateSearchBox(left, 266, {
		placeholder = "Search name or Item ID...",
		onSearch = function(text)
			view.setQuery(text)
		end,
	})
	local clearBtn = page.search.clearButton
	if type(clearBtn) == "table" and clearBtn.SetSize then
		clearBtn:SetSize(20, 20)
	end
	-- The template's XML TextInsets (left 16, right 20) clear the search icon and clear button;
	-- set them explicitly so typed text never slides under the icon.
	if page.search.SetTextInsets then
		page.search:SetTextInsets(16, 24, 0, 0)
	end
	page.search:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -30)
	page.search:SetPoint("TOPRIGHT", left, "TOPRIGHT", -8, -30)
	page.search:HookScript("OnGamePadButtonDown", function(self, key)
		if key == "PAD2" then
			self:ClearFocus()
		end
	end)
	page.itemList = UIStyle.CreateScrollList(left, {
		rowHeight = 30,
		spacing = 4,
		padding = 4,
		barGap = 16,
		isSelected = function(entry)
			return view.selected ~= nil and entry ~= nil and view.selected.itemId == entry.itemId
		end,
		buildRow = ns.createRows.buildConfig,
		bindRow = function(row, entry)
			ns.createRows.bindConfig(row, entry, view.selected and view.selected.itemId, view.rowText(entry))
		end,
		onSelect = function(entry)
			if entry then
				view.select(entry)
			end
		end,
	})
	page.itemList:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -58)
	page.itemList:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, 8)
	page.empty = UIStyle.Text(page.itemList, "small", "CENTER")
	page.empty:SetTextColor(UIStyle.Color("dim"))
	page.empty:SetPoint("CENTER", 0, 0)
	page.empty:SetText("No saved items yet. Pick one from the loot window.")

	local headerCard, headerPanel = ns.createRows.buildHeader(right)
	headerPanel:ClearAllPoints()
	headerPanel:SetPoint("TOPLEFT", right, "TOPLEFT", 10, -10)
	headerPanel:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, -10)
	page.header = headerCard

	page.tags = ns.tagpanel.create(right, 445, { rows = 3 })
	page.tags:SetPoint("TOPLEFT", headerPanel, "BOTTOMLEFT", 0, -6)

	page.toast = UIStyle.Text(right, "small", "RIGHT")
	page.toast:SetTextColor(UIStyle.Color("good"))
	page.toast:SetPoint("TOPLEFT", page.tags, "BOTTOMLEFT", 0, -6)
	page.toast:SetPoint("TOPRIGHT", page.tags, "BOTTOMRIGHT", 0, -6)
	page.toast:SetHeight(16)
	page.toast:SetWordWrap(false)

	page.save = UIStyle.CreateButton(right, "Save", 90, view.save, { primary = true })
	page.forget = UIStyle.CreateButton(right, "Forget", 80, view.forget)
	UIStyle.ActionRow(right, page.save, page.forget, {
		gap = UIStyle.Size("gap"),
		right = -10,
		bottom = 8,
		height = UIStyle.Size("target"),
	})
	layoutConfig(page)

	local function receive()
		if UIStyle.Locked() then
			return
		end
		local link = ns.lootintake.cursorItem()
		local id = itemId(link)
		if id then
			local info = facts(id, link)
			view.select({ itemId = id, link = link, name = info.name, quality = info.quality })
			ClearCursor()
		end
	end
	page.header:SetScript("OnReceiveDrag", receive)
	page.header:SetScript("OnClick", receive)
	page:SetScript("OnReceiveDrag", receive)
	page:SetScript("OnUpdate", function(_, elapsed)
		if view.toast > 0 then
			view.toast = view.toast - elapsed
			if view.toast <= 0 then
				page.toast:SetText("")
			end
		end
	end)
end

function view.onResize()
	if view.page then
		layoutConfig(view.page)
	end
end

function view.refresh()
	local page = view.page
	if not page then
		return
	end
	local entries = view.entries()
	page.itemList:SetItems(entries, true)
	page.empty:SetShown(#entries == 0)
	page.empty:SetText(
		view.query and view.query ~= "" and "No matching items." or "No saved items yet. Pick one from the loot window."
	)
	page.count:SetText(view.savedCountText(ns.templates.count()))
	syncHeaderAndButtons(page)
	if ns.toolfocus then
		ns.toolfocus.rebuild("config", true)
	end
end

-- Shift-click capture: while Config is shown out of combat, a Shift-clicked chat item link
-- selects that item instead of inserting it. Guarded hooksecurefunc on ChatFrameUtil.InsertLink
-- primary; the legacy global ChatEdit_InsertLink is hooked the same way when it is the only
-- path present, never replaced. Installing is idempotent and retried on build.
local function installLinkHook()
	if view._linkHooked then
		return
	end
	local function handler(link)
		local page = view.page
		if not page or not page:IsShown() then
			return
		end
		if not (ns.tool and ns.tool.window and ns.tool.window:IsShown() and ns.tool.active == "config") then
			return
		end
		if UIStyle.Locked() then
			return
		end
		local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
		if id then
			view.selectById(id, link)
		end
	end
	local chatUtil = _G.ChatFrameUtil
	if _G.hooksecurefunc and chatUtil and chatUtil.InsertLink then
		hooksecurefunc(chatUtil, "InsertLink", handler)
		view._linkHooked = true
	elseif _G.hooksecurefunc and type(_G.ChatEdit_InsertLink) == "function" then
		hooksecurefunc("ChatEdit_InsertLink", handler)
		view._linkHooked = true
	end
end

view.installLinkHook = installLinkHook
installLinkHook()

ns.tool.register("config", view)
ns.on("GET_ITEM_INFO_RECEIVED", function(id, success)
	view.onItemInfo(id, success)
end)
