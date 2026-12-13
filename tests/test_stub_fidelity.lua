-- test_stub_fidelity.lua -- the headless double is kind-faithful: region kinds carry no script
-- or mouse methods (the client throws "attempt to call method 'X' (a nil value)"), while
-- Animation, AnimationGroup and Frame do carry the ScriptObject surface.
assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local frame = CreateFrame("Frame", nil, UIParent)
local fontString = frame:CreateFontString()
local texture = frame:CreateTexture()
local maskTexture = frame:CreateMaskTexture()
local line = frame:CreateLine()
local group = frame:CreateAnimationGroup()
local animation = group:CreateAnimation()

local scriptMethods = { "SetScript", "GetScript", "HookScript", "HasScript" }
for _, obj in ipairs({ fontString, texture, maskTexture, line }) do
	for _, method in ipairs(scriptMethods) do
		check(obj.kind .. " has no " .. method, obj[method] == nil)
	end
	check(obj.kind .. " has no EnableMouse", obj.EnableMouse == nil)
	check(obj.kind .. " has no CreateTexture", obj.CreateTexture == nil)
end

local ok, err = pcall(function()
	fontString:SetScript("OnShow", function() end)
end)
check(
	"FontString:SetScript raises the client nil-method error",
	not ok and tostring(err):find("attempt to call method 'SetScript' (a nil value)", 1, true) ~= nil
)
ok, err = pcall(function()
	texture:SetScript("OnShow", function() end)
end)
check(
	"Texture:SetScript raises the client nil-method error",
	not ok and tostring(err):find("attempt to call method 'SetScript' (a nil value)", 1, true) ~= nil
)

-- Kinds created through CreateFrame are faithful too, not only factory products.
check("CreateFrame FontString has no SetScript", CreateFrame("FontString", nil, frame).SetScript == nil)
check("CreateFrame Texture has no SetScript", CreateFrame("Texture", nil, frame).SetScript == nil)

-- Region surface the client does give these kinds stays available.
fontString:SetText("label")
check("FontString SetText/GetText round-trip", fontString:GetText() == "label")
texture:SetTexture("path")
check("Texture SetTexture recorded", texture.texture == "path")
maskTexture:SetTexture("mask")
check("MaskTexture SetTexture recorded", maskTexture.texture == "mask")
fontString:SetPoint("CENTER", frame, "CENTER", 0, 0)
check("FontString anchoring records a point", fontString:GetNumPoints() == 1)

-- Animations carry the ScriptObject surface (raw WidgetAPI: Animation inherits ScriptObject).
for _, obj in ipairs({ animation, group }) do
	for _, method in ipairs(scriptMethods) do
		check(obj.kind .. " has " .. method, obj[method] ~= nil)
	end
	check(obj.kind .. " has no EnableMouse", obj.EnableMouse == nil)
	check(obj.kind .. " has no SetPoint", obj.SetPoint == nil)
	check(obj.kind .. " has no CreateTexture", obj.CreateTexture == nil)
end

local played = 0
local handler = function()
	played = played + 1
end
animation:SetScript("OnPlay", handler)
check("Animation GetScript returns the bound handler", animation:GetScript("OnPlay") == handler)
check("Animation HasScript sees the bound handler", animation:HasScript("OnPlay") == true)
check("Animation HasScript is false for unbound scripts", animation:HasScript("OnStop") == false)
animation:HookScript("OnPlay", handler)
animation.scripts.OnPlay(animation)
check("Animation HookScript wraps the original handler", played == 2)

group:SetScript("OnFinished", handler)
check("AnimationGroup script round-trip", group:GetScript("OnFinished") == handler and group:HasScript("OnFinished"))

-- Frames keep the full ScriptRegion script surface.
frame:SetScript("OnShow", handler)
check("Frame script round-trip", frame:GetScript("OnShow") == handler and frame:HasScript("OnShow") == true)
check("Frame EnableMouse retained", frame.EnableMouse ~= nil)

print("test_stub_fidelity ok")
