-- stub_ui.lua -- UI frame templates, ScrollBox/Bar mocks, and client UI globals for tests/stub.lua.

return function(S, newFrame)
	SOUNDKIT = {
		IG_MAINMENU_OPEN = 1,
		IG_MAINMENU_CLOSE = 2,
		IG_MAINMENU_OPTION_CHECKBOX_ON = 3,
		IG_MAINMENU_OPTION_CHECKBOX_OFF = 7,
		IG_MAINMENU_OPTION = 8,
		IG_CHARACTER_INFO_OPEN = 9,
		IG_CHARACTER_INFO_CLOSE = 10,
		IG_CHARACTER_INFO_TAB = 4,
		IG_QUEST_LIST_SELECT = 11,
		IG_QUEST_LIST_COMPLETE = 12,
		U_CHAT_SCROLL_BUTTON = 13,
		UI_CLASS_TALENT_NODE_SPEND = 5,
		LOOT_WINDOW_COIN_SOUND = 6,
	}
	S.sounds = {}
	C_Sound = {
		PlaySound = function(id)
			S.sounds[#S.sounds + 1] = id
		end,
	}
	UISpecialFrames = {}
	S.combat = false
	InCombatLockdown = function()
		return S.combat
	end
	C_GamePad = {
		GetActiveDeviceID = function()
			return S.padDevice or -1
		end,
		IsEnabled = function()
			return (S.padDevice or -1) >= 0 or S.padEnabled == true
		end,
	}
	C_InputInterfaceStyle = {
		GetCurrentStyle = function()
			if S.inputStyle ~= nil then
				return S.inputStyle
			end
			return (S.padDevice or -1) >= 0 and 1 or 0
		end,
	}
	SmartNavigation_MarkFrameIgnored = function(f)
		S.ignoredPadNav = S.ignoredPadNav or {}
		S.ignoredPadNav[f] = true
	end
	Enum.StatusBarInterpolation = { Immediate = 0, ExponentialEaseOut = 1 }
	Enum.UITextureSliceMode = { Stretched = 0, Tiled = 1 }
	Enum.InputDeviceInterfaceType = { Gamepad = 1 }
	CreateColor = function(r, g, b, a)
		return {
			r = r,
			g = g,
			b = b,
			a = a or 1,
			GetRGBA = function(s)
				return s.r, s.g, s.b, s.a
			end,
		}
	end
	strtrim = function(s)
		return (s or ""):match("^%s*(.-)%s*$")
	end
	GetBindingText = function(k)
		return k
	end
	ExecuteFrameScript = function(f, script)
		local fn = f.GetScript and f:GetScript(script)
		if type(fn) == "function" then
			fn(f)
		end
	end
	IsGamePadCursorControlEnabled = function()
		return S.padCursor == true
	end
	GetGameTime = function()
		return S.gameHour or 12, S.gameMinute or 0
	end
	GetPhysicalScreenSize = function()
		return S.screenW or 1920, S.screenH or 1080
	end
	UIErrorsFrame = {
		AddMessage = function(_, message)
			S.errors = S.errors or {}
			S.errors[#S.errors + 1] = message
		end,
	}
	GameFontNormalSmall = {
		GetFont = function()
			return "Fonts\\FRIZQT__.TTF", 10, ""
		end,
	}
	C_Texture = {
		GetAtlasInfo = function(name)
			if S.atlases then
				return S.atlases[name]
			end
			return type(name) == "string" and not name:find("[/\\]") and { width = 64, height = 64 } or nil
		end,
	}

	local function colour(r, g, b)
		return {
			r = r,
			g = g,
			b = b,
			GetRGB = function(self)
				return self.r, self.g, self.b
			end,
		}
	end
	NORMAL_FONT_COLOR = colour(1, 0.82, 0)
	HIGHLIGHT_FONT_COLOR = colour(1, 1, 1)
	GRAY_FONT_COLOR = colour(0.5, 0.5, 0.5)
	GREEN_FONT_COLOR = colour(0.1, 1, 0.1)
	RED_FONT_COLOR = colour(1, 0.1, 0.1)
	CLASS_SORT_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
	RAID_CLASS_COLORS = setmetatable({}, {
		__index = function()
			return colour(1, 1, 1)
		end,
	})

	UIParent = newFrame("Frame")
	UIParent:SetSize(1920, 1080)
	Minimap = newFrame("Frame")
	Minimap.kind, Minimap.name = "Minimap", "Minimap"
	Minimap:SetSize(140, 140)
	Minimap:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -30)
	GameTooltipStatusBar = newFrame("StatusBar")
	GameTooltip = { lines = {} }
	GameTooltip.IsOwned = function(self, owner)
		return self.owner == owner
	end
	GameTooltip.GetOwner = function(self)
		return self.owner
	end
	GameTooltip.SetOwner = function(_, owner, anchor)
		GameTooltip.owner, GameTooltip.anchor, GameTooltip.points = owner, anchor, {}
	end
	GameTooltip.ClearAllPoints = function()
		GameTooltip.points = {}
	end
	GameTooltip.SetPoint = function(_, ...)
		GameTooltip.points[#GameTooltip.points + 1] = { ... }
	end
	GameTooltip.SetText = function(_, text)
		GameTooltip.lines = { text }
	end
	GameTooltip.AddLine = function(_, text)
		GameTooltip.lines[#GameTooltip.lines + 1] = text
	end
	GameTooltip.SetHyperlink = function(_, link)
		GameTooltip.link, GameTooltip.lines = link, { link }
	end
	GameTooltip.Show = function()
		GameTooltip.visible = true
	end
	GameTooltip.Hide = function()
		GameTooltip.visible = false
	end

	ScrollBoxConstants = { AlignNearest = 1, AlignCenter = 2, RetainScrollPosition = true }
	local function materialize(box)
		local view, dp = box._view, box._provider
		if not view or not dp or not view.initializer then
			return
		end
		box._frames, box._byElem = box._frames or {}, {}
		for i, elem in ipairs(dp.items) do
			local row = box._frames[i]
			if not row then
				row = CreateFrame(view.kind or "Button", nil, box)
				row.GetLeft = function()
					return 20
				end
				row.GetBottom = function(s)
					return 400 - (s._scrollIdx or 1) * (view.extent + view.spacing)
				end
				box._frames[i] = row
			end
			row._scrollIdx = i
			row:SetSize(math.max(100, box:GetWidth()), view.extent)
			box._byElem[elem] = row
			row:Show()
			view.initializer(row, elem)
		end
		for i = #dp.items + 1, #box._frames do
			box._frames[i]:Hide()
		end
	end

	CreateDataProvider = function(initial)
		local dp = { items = {}, _boxes = {} }
		function dp:InsertTable(tbl)
			for _, v in ipairs(tbl or {}) do
				self.items[#self.items + 1] = v
			end
			for _, box in ipairs(self._boxes) do
				materialize(box)
			end
		end
		function dp:Flush()
			self.items = {}
			for _, box in ipairs(self._boxes) do
				materialize(box)
			end
		end
		function dp:Enumerate()
			return ipairs(self.items)
		end
		function dp:GetSize()
			return #self.items
		end
		function dp:Find(index)
			return self.items[index]
		end
		dp:InsertTable(initial)
		return dp
	end

	CreateScrollBoxListLinearView = function(_, _, _, _, spacing)
		local view = { extent = 28, spacing = spacing or 0 }
		function view:SetElementExtent(extent)
			self.extent = extent
		end
		function view:SetElementInitializer(kind, init)
			self.kind, self.initializer = kind, init
		end
		return view
	end

	ScrollUtil = {
		InitScrollBoxListWithScrollBar = function(box, bar, view)
			box._view, box._bar = view, bar
		end,
	}

	local function setupScrollBox(frame)
		function frame:Init(view)
			self._view = view
		end
		function frame:SetDataProvider(dp)
			self._provider = dp
			if dp and dp._boxes then
				dp._boxes[#dp._boxes + 1] = self
			end
			materialize(self)
		end
		function frame:FindFrame(elem)
			return self._byElem and self._byElem[elem] or nil
		end
		function frame:ScrollToElementDataIndex(index, align, offset, noInterp)
			self.lastScrollTo = { index = index, align = align, offset = offset, noInterp = noInterp }
			materialize(self)
		end
	end

	return function(frame, template)
		if template == "ScrollingEditBoxTemplate" then
			local box = newFrame("EditBox")
			box.template, box.Click = "InputBoxTemplate", nil
			frame.innerBox = box
		elseif template == "PortraitFrameTemplateNoCloseButton" or template == "DefaultPanelTemplate" then
			frame.TitleContainer = { TitleText = newFrame("FontString") }
			frame.PortraitContainer = { portrait = newFrame("Texture") }
			frame.SetTitle = function(s, title)
				s.TitleContainer.TitleText:SetText(title)
			end
			frame.SetPortraitAtlasRaw = function(s, atlas)
				s.portraitAtlas = atlas
				s.PortraitContainer.portrait:SetAtlas(atlas)
			end
			frame.SetPortraitToAsset = function(s, asset)
				s.portraitAsset = asset
				s.PortraitContainer.portrait:SetTexture(asset)
			end
			frame.SetPortraitToUnit = function(s, unit)
				s.portraitUnit = unit
			end
		elseif template == "PanelDragBarTemplate" then
			frame.Init = function(s, target)
				s._target = target
			end
		elseif template == "PanelResizeButtonTemplate" then
			frame.Init = function(s, target, minW, minH, maxW, maxH)
				s._target, s._bounds = target, { minW, minH, maxW, maxH }
			end
			frame.SetOnResizeStoppedCallback = function(s, cb)
				s._resizeStopped = cb
			end
		elseif template == "LargeSideTabButtonTemplate" then
			frame.kind, frame.Click = "Frame", nil
			frame.Icon = newFrame("Texture")
			frame.SetFillToInterior = function(s, fill)
				s._fillToInterior = fill
			end
			frame.SetCustomOnMouseUpHandler = function(s, fn)
				s._mouseUpHandler = fn
			end
			frame.SetChecked = function(s, checked)
				s.checked = checked == true
			end
		elseif template == "UIPanelGoldButtonTemplate" then
			-- The client seats three chrome textures (Left, Middle, Right) plus a highlight texture on
			-- the button; the double exposes them so widget code can crop them like the shipped art.
			for _, key in ipairs({ "Left", "Middle", "Right" }) do
				frame[key] = newFrame("Texture")
			end
			local highlight = newFrame("Texture")
			frame.GetHighlightTexture = function()
				return highlight
			end
		elseif template == "WowScrollBoxList" then
			setupScrollBox(frame)
		elseif template == "UIPanelButtonTemplate" then
			frame.Text = CreateFrame("FontString", nil, frame)
		elseif template == "MinimalSliderWithSteppersTemplate" then
			frame.Slider = CreateFrame("Slider", nil, frame)
			frame.Back = CreateFrame("Button", nil, frame)
			frame.Forward = CreateFrame("Button", nil, frame)
			frame.UpdateStepperStates = function() end
			frame.Back:SetScript("OnClick", function()
				local lo, hi = frame.Slider:GetMinMaxValues()
				local step = frame.Slider:GetValueStep()
				local cur = frame.Slider:GetValue()
				frame.Slider:SetValue(math.max(lo, math.min(hi, cur - step)))
			end)
			frame.Forward:SetScript("OnClick", function()
				local lo, hi = frame.Slider:GetMinMaxValues()
				local step = frame.Slider:GetValueStep()
				local cur = frame.Slider:GetValue()
				frame.Slider:SetValue(math.max(lo, math.min(hi, cur + step)))
			end)
		elseif template == "SearchBoxTemplate" then
			frame.Instructions = CreateFrame("FontString", nil, frame)
		elseif template == "NewFeatureLabelNoAnimateTemplate" then
			frame.Label = CreateFrame("FontString", nil, frame)
			frame.BGLabel = CreateFrame("FontString", nil, frame)
			frame.Glow = CreateFrame("Texture", nil, frame)
		elseif template == "MinimalScrollBar" then
			frame.RegisterCallback = function(s, _, cb)
				s._onScroll = cb
			end
			frame.SetVisibleExtentPercentage = function(s, v)
				s._vis = v
			end
			frame.SetPanExtentPercentage = function(s, v)
				s._pan = v
			end
			frame.SetScrollPercentage = function(s, v)
				s._pct = v
			end
		elseif template == "WowStyle1DropdownTemplate" or template == "WowStyle2DropdownTemplate" then
			frame.Arrow = CreateFrame("Texture", nil, frame)
			frame.Text = CreateFrame("FontString", nil, frame)
			-- The menu API a DropdownButton adds to a plain button (focus opens it through these).
			frame.SetMenuOpen = function(s, open)
				s._menuOpen = open == true
			end
			frame.IsMenuOpen = function(s)
				return s._menuOpen == true
			end
			-- DropdownSelectionTextMixin:OverrideText paints the label at once and keeps selections
			-- from replacing it; the stub records it as the dropdown's text.
			frame.OverrideText = function(s, text)
				s.defaultText, s.overridden = text, true
			end
			frame.SetupMenu = function(s, generator)
				s._menuGenerator = generator
				s.GenerateMenu = function(self)
					local rec = { titles = {}, boxes = {} }
					function rec:SetTag(tag)
						self.tag = tag
					end
					function rec:CreateTitle(title)
						self.titles[#self.titles + 1] = title
						return { title = title }
					end
					function rec:CreateCheckbox(label, isChecked, onToggle, key)
						local box = { label = label, key = key, isChecked = isChecked, onToggle = onToggle }
						function box:SetSelectionIgnored()
							self.ignored = true
						end
						self.boxes[#self.boxes + 1] = box
						return box
					end
					function rec:CreateRadio(label, isChecked, onSelect, key)
						self.boxes[#self.boxes + 1] =
							{ label = label, key = key, isChecked = isChecked, onToggle = onSelect }
						return self.boxes[#self.boxes]
					end
					self._menu = rec
					generator(self, rec)
				end
				s.GenerateMenu(s)
			end
		end
	end
end
