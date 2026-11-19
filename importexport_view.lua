-- importexport_view.lua -- inline "envelope" sub-page inside the Tool Window (120ms ShowPage
-- cross-fade, Master Looter only): exports Session or Archive LVR1 strings with a guarded
-- clipboard call plus select-all fallback, and validates pasted LVR1 strings via UIStyle.CreateTextField.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local io = { kind = "S", mode = "export" }
ns.iowindow = io

-- Text shown under the field: its length, and the cause when the client truncated it.
function io.countText(expected, actual)
	if actual < expected then
		return actual .. " of " .. expected .. " characters - TRUNCATED by the client, do not use this string"
	end
	return actual .. " characters"
end

-- One-line report for a pasted string: rows ready, or the named failure.
function io.report(text)
	if text == nil or text:match("^%s*$") then
		return "Paste an LVR1: string above.", false
	end
	local scratch, why = ns.importexport.decode(text)
	if not scratch then
		return "Cannot import: " .. why, false
	end
	local rows = 0
	for _ in pairs(scratch.rows) do
		rows = rows + 1
	end
	local extra = scratch.k == "A" and (" plus templates and " .. #scratch.logs .. " archived log entries") or ""
	return rows .. " rows ready" .. extra .. ".", true
end

function io.fieldText()
	return io.window.field:GetText() or ""
end

function io.setFieldText(text)
	local box = io.window.field
	if box.SetMaxBytes then
		box:SetMaxBytes(0) -- unlimited; length is verified below
	end
	box:SetText(text)
	return #(box:GetText() or "")
end

local function formatBackupMeta(entry)
	local stamp = entry.time and entry.time > 0 and date("%H:%M", entry.time) or "saved"
	local kindLabel = entry.kind == "session" and "New session" or "Import"
	local reason = (type(entry.reason) == "string" and entry.reason ~= "") and (": " .. entry.reason) or ""
	return string.format("Backup from %s (%s%s)", stamp, kindLabel, reason)
end

local function syncBackupButton(page)
	local hasBackup = ns.backups ~= nil and ns.backups.count() > 0
	page.backup:SetEnabled(hasBackup)
end

function io.loadBackup()
	local page = io.window
	local entry = ns.backups and ns.backups.newest and ns.backups.newest()
	local text, why
	if ns.backups and ns.backups.string then
		text, why = ns.backups.string()
	end
	if not entry or not text then
		page.feedback:SetText(why or "No backup yet")
		return false
	end
	local length = io.setFieldText(text)
	page.count:SetText(io.countText(#text, length))
	local meta = formatBackupMeta(entry)
	if io.mode == "import" then
		local _, ok = io.report(text)
		page.apply:SetEnabled(ok)
		page.feedback:SetText(meta .. (ok and " - ready to import." or " - cannot import."))
	else
		page.feedback:SetText(meta .. ".")
	end
	return true
end

function io.refreshExport()
	local page = io.window
	local text, why = ns.importexport.export(io.kind)
	if not text then
		page.feedback:SetText("Export failed: " .. tostring(why))
		io.setFieldText("")
		return
	end
	local length = io.setFieldText(text)
	page.count:SetText(io.countText(#text, length))
	page.feedback:SetText("Select the string and copy it, or use Copy.")
	page.session:SetEnabled(io.kind ~= "S")
	page.archive:SetEnabled(io.kind ~= "A")
	syncBackupButton(page)
end

function io.selectAll()
	local box = io.window.field
	if box.SetFocus then
		box:SetFocus()
	end
	if box.HighlightText then
		box:HighlightText()
	end
end

-- The platform clipboard call is protected: tainted or hardware-less paths (controller,
-- focus-synthesized clicks) raise ADDON_ACTION_FORBIDDEN. Attempt it guarded and fall
-- back to select-all with a manual-copy instruction so Export never throws.
function io.copy()
	local page = io.window
	if _G.CopyToClipboard and pcall(CopyToClipboard, io.fieldText()) then
		page.feedback:SetText("Copied to the clipboard.")
		ns.sound.play("latch")
	else
		io.selectAll()
		page.feedback:SetText("Selected. Press Ctrl+C to copy.")
	end
end

function io.onPaste()
	if io.mode ~= "import" then
		return
	end
	local text = io.fieldText()
	local line, ok = io.report(text)
	io.window.count:SetText(#text .. " characters")
	io.window.feedback:SetText(line)
	io.window.apply:SetEnabled(ok)
end

function io.apply()
	local result, why = ns.actions.import(io.fieldText())
	if not result then
		io.window.feedback:SetText("Cannot import: " .. tostring(why))
		return false
	end
	io.mode, io.kind = "export", "S"
	io.layout()
	io.refreshExport()
	io.window.feedback:SetText("Imported. Export a backup now so the full database is safe.")
	return true
end

function io.layout()
	local page, importing = io.window, io.mode == "import"
	page.modeBadge:SetText(importing and "Import (Paste LVR1: string)" or "Export Backup")
	page.session:SetShown(not importing)
	page.archive:SetShown(not importing)
	page.selectAll:SetShown(not importing)
	page.copy:SetShown(not importing)
	page.apply:SetShown(importing)
	page.apply:SetEnabled(false)
	page.backup:ClearAllPoints()
	page.backup:SetPoint("RIGHT", importing and page.apply or page.copy, "LEFT", -6, 0)
	page.selectAll:ClearAllPoints()
	page.selectAll:SetPoint("RIGHT", page.backup, "LEFT", -6, 0)
	syncBackupButton(page)
	if ns.toolfocus then
		ns.toolfocus.rebuild("envelope")
	end
end

function io.buildPage(page)
	io.window = page
	page.session = UIStyle.CreateButton(page, "Session", 96, function()
		io.kind = "S"
		io.refreshExport()
	end)
	page.archive = UIStyle.CreateButton(page, "Archive", 96, function()
		io.kind = "A"
		io.refreshExport()
	end)
	page.session:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	page.archive:SetPoint("LEFT", page.session, "RIGHT", 6, 0)
	page.modeBadge = UIStyle.Text(page, "small", "dim")
	page.modeBadge:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -6)
	local fieldWrap = CreateFrame("Frame", nil, page)
	fieldWrap:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -36)
	fieldWrap:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 96)
	-- keyboard-task: LVR1 compressed session or archive string paste
	page.field = UIStyle.CreateTextField(fieldWrap, 680, {
		placeholder = "LVR1:...",
		maxBytes = 0,
		onChange = io.onPaste,
	})
	if page.field.SetMultiLine then
		page.field:SetMultiLine(true)
	end
	if page.field.SetJustifyV then
		page.field:SetJustifyV("TOP")
	end
	if page.field.SetWordWrap then
		page.field:SetWordWrap(true)
	end
	if page.field.SetClipsChildren then
		page.field:SetClipsChildren(true)
	end
	page.field:ClearAllPoints()
	page.field:SetPoint("TOPLEFT", fieldWrap, "TOPLEFT", 10, -10)
	page.field:SetPoint("BOTTOMRIGHT", fieldWrap, "BOTTOMRIGHT", -10, 10)
	page.count = UIStyle.Text(page, "small", "dim")
	page.count:SetPoint("TOPLEFT", fieldWrap, "BOTTOMLEFT", 0, -10)
	page.feedback = UIStyle.Text(page, "small", "text")
	page.feedback:SetPoint("TOPLEFT", page.count, "BOTTOMLEFT", 0, -6)
	page.feedback:SetJustifyH("LEFT")
	page.close = UIStyle.CreateButton(page, "Back", 90, function()
		ns.tool.closeSubpage(true)
	end)
	page.selectAll = UIStyle.CreateButton(page, "Select All", 104, io.selectAll)
	page.backup = UIStyle.CreateButton(page, "Last backup", 116, io.loadBackup)
	if page.backup.SetMotionScriptsWhileDisabled then
		page.backup:SetMotionScriptsWhileDisabled(true)
	end
	ns.tooltips.bind(page.backup, function(self)
		local entry = ns.backups and ns.backups.newest and ns.backups.newest()
		local body = entry and formatBackupMeta(entry) or "No backup yet"
		ns.tooltips.text(self, "Last backup", body)
	end)
	page.copy = UIStyle.CreateButton(page, "Copy", 90, io.copy)
	page.apply = UIStyle.CreateButton(page, "Import", 104, io.apply, { primary = true })
	page.close:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	page.copy:SetPoint("RIGHT", page.close, "LEFT", -6, 0)
	page.apply:SetPoint("RIGHT", page.close, "LEFT", -6, 0)
	page.backup:SetPoint("RIGHT", page.copy, "LEFT", -6, 0)
	page.selectAll:SetPoint("RIGHT", page.backup, "LEFT", -6, 0)
	return page
end

function io.build()
	if io.window then
		return io.window
	end
	ns.tool.build()
	return io.window
end

-- mode: "export" or "import"; Master Looter only.
function io.open(mode)
	if not ns.canHost() then
		ns.print("only the Master Looter can import or export")
		return false
	end
	io.mode = mode
	local page = io.build()
	local header = mode == "import" and "Import IP Data" or "Export IP Data & Logs"
	ns.tool.openSubpage("envelope", { header = header })
	io.layout()
	if mode == "export" then
		io.refreshExport()
	else
		io.setFieldText("")
		page.count:SetText("0 characters")
		page.feedback:SetText("Paste an LVR1: string above.")
	end
	return true
end

function io.zones()
	local page = io.window
	local zones = {}
	if io.mode == "export" then
		zones[#zones + 1] = { name = "kind", controls = { page.session, page.archive }, columns = 2 }
	end
	zones[#zones + 1] = { name = "field", controls = { page.field }, columns = 1 }
	local actions = io.mode == "import" and { page.backup, page.apply, page.close }
		or { page.selectAll, page.backup, page.copy, page.close }
	zones[#zones + 1] = { name = "actions", controls = actions, columns = #actions }
	return zones
end

function io.default()
	local page = io.window
	if not page then
		return nil
	end
	return io.mode == "import" and page.apply or page.copy
end

ns.tool.register("envelope", {
	build = io.buildPage,
	zones = io.zones,
	default = io.default,
	legend = function()
		return { { button = "PAD1", key = "Enter", verb = "Select / Last backup" } }
	end,
})
