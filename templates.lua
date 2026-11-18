-- templates.lua -- per-item config templates (class:spec tags, profession tags, note). Master
-- Looter local: they live in saved storage and travel only inside the archive export.

local ns = _G.Hoardmark

local templates = { NOTE_MAX = 42 }
ns.templates = templates

local function store()
	local state = ns.session.state
	state.templates = state.templates or {}
	return state.templates
end

local function cleanList(list)
	local out, seen = {}, {}
	for _, value in ipairs(list or {}) do
		if type(value) == "string" and value ~= "" and not seen[value] then
			seen[value] = true
			out[#out + 1] = value
		end
	end
	table.sort(out)
	return out
end

-- Specs are `Class:Spec` keys, so a tag without a colon is refused.
function templates.validate(template)
	if type(template) ~= "table" then
		return nil, "template is not a table"
	end
	local specs = cleanList(template.specs)
	for _, key in ipairs(specs) do
		if not key:find("^[^:]+:[^:]+$") then
			return nil, "spec tag must look like Class:Spec"
		end
	end
	local note = type(template.note) == "string" and template.note or ""
	if #note > templates.NOTE_MAX then
		return nil, "note is longer than 42 characters"
	end
	return { specs = specs, professions = cleanList(template.professions), note = note }
end

-- Saving overwrites the item's template.
function templates.save(itemId, template)
	if type(itemId) ~= "number" or itemId <= 0 then
		return nil, "item id is required"
	end
	local clean, reason = templates.validate(template)
	if not clean then
		return nil, reason
	end
	store()[itemId] = clean
	return clean
end

function templates.get(itemId)
	return store()[itemId]
end

-- Forgetting returns the item to untagged defaults.
function templates.forget(itemId)
	local had = store()[itemId] ~= nil
	store()[itemId] = nil
	return had
end

function templates.count()
	local total = 0
	for _ in pairs(store()) do
		total = total + 1
	end
	return total
end

-- Untagged defaults: no spec or profession tags enable every class.
function templates.defaults()
	return { specs = {}, professions = {}, note = "" }
end

-- Tags and note a socketed item starts with: its template, else the defaults.
function templates.forItem(itemId)
	return templates.get(itemId) or templates.defaults()
end

function templates.all()
	return store()
end

-- Archive restore swaps the whole set; each template is validated, a bad one fails the lot.
function templates.replaceAll(incoming)
	local fresh = {}
	for itemId, template in pairs(incoming or {}) do
		local clean, reason = templates.validate(template)
		if type(itemId) ~= "number" or not clean then
			return nil, reason or "template item id must be a number"
		end
		fresh[itemId] = clean
	end
	ns.session.state.templates = fresh
	return true
end
