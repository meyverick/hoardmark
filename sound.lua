-- sound.lua -- the game's own sound family via UIStyle.Play(_G.SOUNDKIT[key]), mapped to four
-- voices plus crisp UI ticks: latch, lacquer, stamp, coin and tick. A Settings toggle mutes all cues.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local sound = {
	MAP = {
		latch = "IG_MAINMENU_OPTION_CHECKBOX_ON",
		lacquer = "IG_CHARACTER_INFO_TAB",
		stamp = "UI_CLASS_TALENT_NODE_SPEND",
		coin = "LOOT_WINDOW_COIN_SOUND",
		tick = "IG_MAINMENU_OPTION_CHECKBOX_ON",
		step = "U_CHAT_SCROLL_BUTTON",
		select = "IG_QUEST_LIST_SELECT",
		complete = "IG_QUEST_LIST_COMPLETE",
		open = "IG_CHARACTER_INFO_OPEN",
		close = "IG_CHARACTER_INFO_CLOSE",
	},
	muted = false,
}
ns.sound = sound

function sound.setMuted(value)
	sound.muted = value == true
	if ns.settings then
		ns.settings.set("mute", sound.muted)
	end
end

-- Play a voice through UIStyle.Play; unknown names and missing sound kits stay silent.
function sound.play(voice)
	if sound.muted then
		return false
	end
	local key = sound.MAP[voice]
	if not key or not (_G.SOUNDKIT and _G.SOUNDKIT[key]) then
		return false
	end
	local play = UIStyle and UIStyle.Play
	if play then
		play(key)
		return true
	end
	if _G.C_Sound and _G.C_Sound.PlaySound then
		C_Sound.PlaySound(_G.SOUNDKIT[key])
		return true
	end
	return false
end
