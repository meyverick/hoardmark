# Simulator gaps (Hoardmark)

The simulator is the agents' to fix (`.agents/skills/wow-sim-self-improvement/SKILL.md`): a gap is closed
in the simulator, and the shim only carries scenario data and test controls. This file has two tables.
**Approximations** are class C: engine behavior the simulator can only model, so the in-game smoke list
covers them for good. **Open gaps** are stand-ins and missing behavior that predate that rule; each has a
class (A deterministic, B state-dependent, C engine truth, D renderer or storage core) and the next step
that closes it. Remove a row when its API is implemented and its shim definition is deleted. No class A or B
row may defer to an in-game check.

Closed: `SetResizable`, `SetResizeBounds` (and `GetResizeBounds`/`IsResizable`), `StartSizing`/`StopMovingOrSizing`, and `OnSizeChanged` dispatch now come from the simulator; the shim no longer defines the first two. Also closed: `UnitFullName` and `GetNormalizedRealmName` now come from the simulator (the client's realm; addon senders read `Name Realm`). Also closed: `GetAverageItemLevel` and `C_AddOns.GetAddOnMetadata` now come from the simulator (the scenario's
per-client `item_level` and the loaded manifests), and `sim/scenarios/standings-ilvl.toml` renders the
numeric item level cells with them. Also closed: `GetProfessions`, `GetProfessionInfo`, `IsPlayerSpell`, the
spec queries (`C_SpecializationInfo`, `GetSpecializationInfoForClassID`), and the mount, toy, and heirloom
queries come from the simulator, answering from the per-client `spec`, `professions`, `known_spells`, and
`collected` fields, the item `collectible` kind, and the scenario `class_specs` table. Also closed: `IsInGuild`
and `GetGuildInfo` now come from the simulator (answering guildless as a named approximation below; `GetGuildInfo`
stand-in removed from `shim.lua`). The new `ui-layout.toml` and `ui-layout-nospec.toml` scenarios declare `class_specs` (including the class-named entry case), carrying no new shim data. Also closed: the loot window reads (`GetNumLootItems`, `GetLootSlotLink`, `GetLootSlotInfo`, `GetLootSlotType`, `GetLootSourceInfo`, `GetLootThreshold`, `LOOT_OPENED`/`LOOT_CLOSED`) now come from the simulator's per-client loot state; `/simloot` only drives it through the `WowUiSim` controls and the shim stand-ins are deleted. Also closed natively: Forever `C_Traits` (`GetConfigInfo`, `GetGroupDisplayInfoByTreeID`, `GetGroupCurrencyInfo`, `HasValidInspectData`), `Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID` (`-1`), the dual-spec queries (`C_SpecializationInfo.GetActiveSpecGroup`/`GetCombatConfigIDForSpecGroup`/`IsInitialized`, global `GetNumSpecGroups`), `C_SkillInfo.GetNumSkillLines`/`GetSkillLineInfo` (at least one initialized line even with zero primary professions), and the inspect APIs (`UnitGUID`, `UnitIsDeadOrGhost`, `CanInspect`, `NotifyInspect`, `ClearInspectPlayer` with virtual-time `INSPECT_READY(guid)`), answering from the per-client `spec`/`second_spec`/`professions` fields and the scenario `class_specs` table (a class-named-only entry returns empty trait groups). Also closed: the `swap_spec`, `leave_group`, and `join_group` scenario steps now change a client's active spec/group and group membership mid-run natively in the simulator (`ACTIVE_TALENT_GROUP_CHANGED`/`PLAYER_SPECIALIZATION_CHANGED`/`PLAYER_TALENT_UPDATE`/`TRAIT_CONFIG_UPDATED` on the acting client only; `GROUP_ROSTER_UPDATE` around leaves and rejoins), so spec-swap, solo, disband, and rejoin scenarios no longer need to be narrowed. No shim stand-ins were added for any of them. Also closed by removal: the `C_EncodingUtil` stand-in is deleted because import/export (its only consumer) was removed from Hoardmark; no shim codec remains, and the retired staged-cost helper (`cost.lua`) is deleted with its `SimShim.toc` line. Also closed: the `IsInGroup` wrapper stand-in is deleted — it returned false for every category, contradicting the simulator's native category handling (`LE_PARTY_CATEGORY_INSTANCE` reads false, home/nil read membership), which parked every group watch dormant (LibPeerData roster evidence read `IsInGroup(LE_PARTY_CATEGORY_HOME)` as false forever, so raid evidence stayed `empty` and `WatchAsk` interests never enqueued). The inert fills for names the simulator now provides natively are deleted on the same evidence (`rawget` at shim load: `InCombatLockdown`, `UnitAffectingCombat`, `UnitIsConnected`, `issecretvalue`, `canaccessvalue`, `canaccessallvalues`, `UnitFactionGroup`, `IsShiftKeyDown`, `IsRGBAEqualToColor`, `GetCursorPosition`, `GetPhysicalScreenSize`, `IsGamePadCursorControlEnabled`, `nop`); `/simoffline` is deleted with them (it wrote shim state no native read consumes — disconnects now come from the clients' `connected` fixture). `/simcombat` stays as a test control that fires the regen events; combat state itself is the simulator's (scenario `combat` action).

## Approximations (class C)

| Area | Approximation | Why it stays |
| --- | --- | --- |
| Chat throttle | `SendResult` throttle and lockdown codes | server-side limits; unit tests cover the pacer, in-game check |
| Combat lockdown | `InCombatLockdown`, `canaccessvalue`, `canaccessallvalues`, `C_Secrets.*`, `/simcombat` | engine enforcement of secrets and protected actions; in-game check |
| Cross-client combat | `UnitAffectingCombat` of another client's unit stays false, so a fight on one client never freezes the others | no shared combat model; `test_combat_epoch.lua` covers the freeze across clients; in-game check |
| Normalized realm | `GetNormalizedRealmName` returns the client's realm with spaces removed; the real client returns an internal id that differs from the realm `UnitFullName` shows | the simulator has one realm string per client; `test_group.lua` pins a divergent id in the stub; in-game check |
| Group sender form | `CHAT_MSG_ADDON` senders read `Name Realm` on every channel; the real form was observed on whisper, guild, channel and `PARTY` traffic | `RAID` unobserved (it needs six players) and assumed to match `PARTY` |
| Guild queries | `GetGuildInfo` and `IsInGuild` always answer "no guild" (`nil` / `false`) | no guild fixture in scenarios; `test_profilebind.lua` covers guild, unsettled, and switching paths; profile binding is reported as not verified in the simulator |
| SavedVariables reload | `SavedVariables` and `SavedVariablesPerCharacter` (`HoardmarkDB`, `HoardmarkChar`) do not persist across a simulated reload | the simulator has no reload-persistence model; `test_profilebind.lua`, `test_session.lua`, and `test_backups.lua` cover reload paths headlessly; reported as not verified in the simulator |

## Open gaps

| Area | Gap | Class | Next step |
| --- | --- | --- | --- |
| Items | `C_Item.GetItemInfo` dummies, `C_Item.GetItemInfoInstant` stat overrides, `GET_ITEM_INFO_RECEIVED` | B | extend the item fixtures (a new fixture field is a contract change: propose it) |
| Chat | `INSTANCE_CHAT` delivery | A | route `INSTANCE_CHAT` in the simulator when instance groups exist (`IsInGroup(category)` is native: category 2 reads false, 0/1/nil read membership) |
| Professions | `C_TradeSkillUI.GetProfessionSkillLineID` | B | derive from the client's declared professions (`GetProfessions`, `GetProfessionInfo`, and `C_SkillInfo` now come from the simulator; `SKILL_LINES_CHANGED` is closed, fired natively via the per-client `skills_loaded_after` fixture) |
| Combat state | `PLAYER_REGEN_*` delivery from `/simcombat` | B | `/simcombat` fires the regen events to registered frames as a test control; `InCombatLockdown`/`UnitAffectingCombat` state comes from the simulator (scenario `combat` action) |
| Identity | `GetRaidRosterInfo`, `UnitGroupRolesAssigned`, `IsTrialAccount`, `IsVeteranTrialAccount` | B | derive from the roster and client spec (`UnitIsConnected` reads the clients' `connected` fixture and `UnitFactionGroup` answers from the roster, both native) |
| Loot method events | `PARTY_LOOT_METHOD_CHANGED`, `ADDON_RESTRICTION_STATE_CHANGED` | B | dispatch from the scenario |
| Widgets | `SetMaxBytes`, `SetMaxLetters`, `EditBox:SetEnabled`, `EnableKeyboard`, `EnableMouseWheel`, `CopyToClipboard` | A | implement the widget methods, delete the stub |
| Input | `GetCurrentKeyBoardFocus` | B | focus state from the live session (`GetCursorPosition` and `IsShiftKeyDown` are native) |
| Frame tables | `UISpecialFrames` | A | provide the table in the simulator, delete the stand-in |
| Rendering | non-alpha animation pixels, ScrollFrame focus scroll-into-view, pad connect and disconnect | D | in-game motion and controller checks; unbounded renderer work |
| Scenario roster | no scenario action for a mid-run master-looter transfer (`mastership-transfer abort`); mid-run group join/leave are the simulator's `join_group`/`leave_group` steps | D | new scenario action is a contract change: propose; unit tests (`test_election.lua`) cover it meanwhile |

## Measured coverage

`wow-ui-sim coverage --addon Hoardmark` (needs a running simulator): `0` Forever engine `gap` APIs and `3`
`absent` FrameXML globals (`CLASS_SORT_ORDER` in `chipgrid.lua:178`, `PixelUtil` in `style.lua:294,306`,
`UIErrorsFrame` in `style.lua:273-274`), all guarded at runtime. The gap count is `0` only because the shim
defines the names in the Open gaps table; closing those rows moves the work into the simulator.
