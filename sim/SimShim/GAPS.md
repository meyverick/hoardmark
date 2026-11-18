# Expected simulator gaps (Hoardmark)

Recorded before any scenario work (task 0.2). Each line is a stand-in or an in-game check; the
first `wow-ui-sim coverage --addon Hoardmark` run (task 7.1) replaces this expectation with the
measured list.

| Area | Gap | Handling |
| --- | --- | --- |
| Items | `C_Item.GetItemInfo` dummies, `C_Item.GetItemInventoryTypeByID`, `C_Item.GetItemInfoInstant` stat overrides, `GET_ITEM_INFO_RECEIVED` | in-game check; scenarios feed fixed item data |
| Chat | `INSTANCE_CHAT`, `IsInGroup(category)` arguments, `SendResult` throttle and lockdown codes | unit tests cover the pacer; in-game check |
| Codec | `C_EncodingUtil` | pcall-guarded; in-game export and import round trip |
| Professions | `C_SkillInfo`, `GetProfessions`, `GetProfessionInfo`, `C_TradeSkillUI.GetProfessionSkillLineID`, `SKILL_LINES_CHANGED` | in-game check of self-attested professions |
| Loot window | loot APIs, `LOOT_OPENED`, `LOOT_CLOSED` | shim stubs; in-game check |
| Combat | `UnitAffectingCombat`, `InCombatLockdown`, `PLAYER_REGEN_*`, `canaccessvalue`, `C_Secrets.*` | shim stubs and `/simcombat`; in-game check |
| Identity | `UnitFullName`, `GetNormalizedRealmName`, `GetRaidRosterInfo`, `UnitIsConnected`, `IsTrialAccount`, `IsVeteranTrialAccount` | shim stubs; in-game surname check |
| Loot method | `PARTY_LOOT_METHOD_CHANGED`, `ADDON_RESTRICTION_STATE_CHANGED` | scenario dispatchers; in-game check |
| Widgets | `SetMaxBytes`, `SetMaxLetters`, `EditBox:SetEnabled`, `EnableKeyboard`, `EnableMouseWheel`, `CopyToClipboard` | shim stubs; in-game paste hitch check |
| Cross-client combat | `UnitAffectingCombat` of another client's unit stays false, so a fight on one client never freezes the others in a scenario | unit tests (`test_combat_epoch.lua`) cover the freeze across clients; in-game check |
| Input | `GetCurrentKeyBoardFocus` (bracket typing guard), `GetCursorPosition` (minimap drag) | shim stubs; in-game drag and typing check |
| Item level and metadata | `GetAverageItemLevel`, `C_AddOns.GetAddOnMetadata` | shim stand-ins answer "unknown" (`0` level, `nil` metadata); the "ok" state is covered by the headless tests and the in-game smoke list |
| Rendering | non-alpha animation pixels, ScrollFrame focus scroll-into-view, pad connect and disconnect, `UISpecialFrames` | in-game motion and controller checks |
| Scenario roster | No TOML scenario actions exist for mid-run group join (`join-mid-draw`) or mid-run master-looter transfer (`mastership-transfer abort`) | covered by unit tests (`test_draw.lua`, `test_election.lua`) and in-game smoke list |
| API coverage (`coverage --addon Hoardmark`) | `0` Forever engine `gap` APIs; `3` `absent` FrameXML globals (`CLASS_SORT_ORDER` in `chipgrid.lua:174`, `PixelUtil` in `style.lua:145`, `UIErrorsFrame` in `style.lua:128-129`), all guarded at runtime | verified via `wow-ui-sim coverage --addon Hoardmark` |
