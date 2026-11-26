---
okf_version: "0.2"
type: WikiPage
title: "Hoardmark: Verification"
tier: master
generated: { by: "agent:coding-agent", at: "2026-11-26T00:00:00Z" }
status: stable
---

# Verification

## Unit tests

Headless LuaJIT suites under `tests/`, loaded through `tests/stub.lua` (which follows the `.toc`) and, for group behaviour, `tests/world.lua` (several clients in one Lua state, messages delivered as `CHAT_MSG_ADDON` would). Run the whole gate from `modules/`:

```
cargo -Zscript scripts/check.rs --quick
```

| Suite | Covers |
| --- | --- |
| `test_style`, `test_layout`, `test_controls`, `test_padnav` | Adopted 6-module FlareUI engine (`style`, `layout`, `chrome`, `controls`, `rows`, `padnav`): fixed Bronze/Gold palette & `SoftColor`, `ScaleFor` + `9px` text floor, 9-point placement bounds, `SplitPanes`/`Grid`/`Stack`/`ActionRow`/`FitButtonGroup`/`DeriveMinSize`, Heavy Bronze `CreateWindow` (3-col, 2-col `bareMiddle`, `minWidth`/`minHeight` clamp), `CreateOverlay`, `RegisterDialog`/`ShowDialog`, `CreateButton` enabled-only primary gold edge, `CreateSlider` (`opts.big`, `padCycle`), `CreateTextField` (`maxBytes`/`onChange`), `CreateDropdown`/`CreateCheckDropdown` (`PadNav.GuardDropdown`), `CreateNavList` (`SetItemVisible`/`Relayout`/`Step`), `CreateScrollList` (`row.onHot`, `PadScroll`), and `PadNav` (`noAutoFocus`, `padFocusDisabled`/`padActivate`, `PAD2` closing `PadNav.list` before window, combat pause) |
| `test_group` | Master Looter resolve (party id 0 is the player), injected override, `Name-Server` identity, space-joined, hyphen and bare sender forms, internal realm id never appended, trial refusal, forged senders |
| `test_protocol`, `test_sync_tx`, `test_facts_wire` | Every kind round-trips, byte-level chunking, interleaved senders, roster-pruning assembly without dropping active members, vote-lane whisper delivery, permanent send-failure drop callbacks (`onDrop`), multi-chunk coalescing (`tx.coalesceAll`), tri-state fact encoding under 255 bytes, routing trust, pacing, backoff, `REQ_LIMIT = 8` |
| `test_tickets`, `test_cost`, `test_owned_gear`, `test_session`, `test_profilebind` | Weighted Need tickets (`max(1, floor(5000 / (IP + 50)))`), seal-time pricing (`cost.price`, `cost.ownedArg`), slot groups and equipment/bag gear scans (`owned_gear`), IP-only epochs, `sessionStart`, merge adoption, sticky per-character profile binding, early unsettled identity guards, settled guild readings, 15-second guild-leave hold, loading refusals, deferred switches, and persistence |
| `test_mutations`, `test_envelopes`, `test_backups` | IP-only adjust, `New session`, award charge strings (`free need`/`free greed`/`free roll`), refusals, peers applying once, gap replay and watermarks, envelope v2 codec (rejecting v1), templates, 100-member round trip, 3-entry pre-mutation backup ring, reload persistence, restore round-trip, Envelope `Last backup` control and `PadNav` reachability |
| `test_election`, `test_eligibility`, `test_filter_retry` | Tier dominance, weighted Need ticket election and replay, uniform Greed/Roll, host re-check (`hostAllows`), unknown owned-gear pending retry, whispered/group `FACTS` fallback |
| `test_draw`, `test_draw_privacy`, `test_presence`, `test_audit`, `test_combat_epoch`, `test_reliability` | Full draw lifecycle across clients, presence settle window, whispered `FACTS`/`DECLARE`/`ACK` with tier-echo re-`ACK` and permanent hold until `CLOSE`/reject, 5s group-channel fallback, `queueSeq` queue replication, 40-player late-slot recovery priority and sliding window, 5-page joiner sync, coalesced host cooldown trailing broadcast, gap-resync retry |
| `test_chipgrid`, `test_tagpanel_specs`, `test_checkdropdown`, `test_tagpanel_rules` | Chip column width and chip state callbacks, spec guard and narrowing keys with shipped-default round-trips, checkbox dropdown (groups, checks, combat guard), and one-row editor (dropdown text, slots, height) |
| `test_standings_rows`, `test_standings_toolbar`, `test_ilvl_rows` | Standings name room and ellipsis, `titleYellow` Tickets colour, header/cell alignment, left-chained toolbar (host and peer), and iLvl cause tooltips |
| `test_views`, `test_toolwindow`, `test_tabs`, `test_slash`, `test_cards`, `test_votecard_shell`, `test_votecard_tiers`, `test_dialogs`, `test_ledger_views` | FlareUI Heavy Bronze 5-tab Left-Nav `940x540` shell (saved `780x520` clamping, stale `palette` ignored, zero combat-refresh `UIErrorsFrame` spam, `PAD2` backstack), `380x196` dark bronze `HoardmarkRecovery` overlay (`ActionRow` order, `UISpecialFrames`), `HoardmarkMinimapButton` (`Minimap` rim orbit, Addon Compartment callbacks, `ftRing` `bronze4`/`goldHighlight`), `416x114` `HoardmarkVoteCard` overlay (`UIStyle.SPARK`, `hudClose` cue, `Need` `ftRing` dimming/highlight, `noAutoFocus`, disabled-tier `PadNav` focus + `PAD1` reason + `PAD2` release + `PAD3` safe), and `0.25` combat mute |

Also run all 6 `wow-forever-ui-craft` static scripts (`gen-textures.rs --check`, `check-media.rs --dir modules/Hoardmark`, `sync-gallery.rs -- --check-addon modules/Hoardmark`, `check-contrast.rs --file modules/Hoardmark/style.lua`, `check-parity.rs --dir modules/Hoardmark`, `verify-atlases.rs --dir modules/Hoardmark`) via `cargo -Zscript` from the repository root (enforced unconditionally in Stage 5 of `scripts/check.rs`). `media/` holds only the generated clean-room textures plus `icon.tga`, whose origin and SHA-256 are recorded in `media/PROVENANCE.toml`; `check-media.rs` fails on any unrecorded, stale, or FlareUI-identical file.

## Simulator scenarios

Set the four simulator variables once (`WOW_INSTALL_DIR`, `WOW_LISTFILE_DIR`, `WOW_UI_SOURCE`, `WOW_INTERFACE_RESOURCES`; see the Simulator Input Contract in `AGENTS.md`), then run any scenario from `modules/Hoardmark`:

```
wow-ui-sim run sim/scenarios/vote-flow.toml --addon sim/SimShim --out <dir> --fail-on-error
```

| Scenario | Shows |
| --- | --- |
| `tool-smoke` | FlareUI Heavy Bronze Left-Nav shell (`Create`, `Config`, `Standings`, `Logs`, `Settings`) on Master Looter and peer, plus MKB `/simmkbassert` dormancy (`IsGamepadUI() == false`, zero focus ring or hints bar with `GamePadEnable` default `true`) |
| `vote-flow` | Stage, filter to one class, start, tier-icon voting with disabled Need/Greed, `HoardmarkMinimapButton` tooltip & zoomed `Minimap` orbit, declared and sealed dark bronze overlay states, and logs |
| `ticket-draw` | Contested Need ticket draw between `Bob` and `Cat` with `equipment` and `bags` fixtures, private whispers, integrated `Tickets` column, priced award in Logs, and updated IP/Tickets in Standings |
| `standings-adjust` | Sorting, inline Standings confirmation with `CreateSlider` + presets, `New session`, Settings `Reset Placements`, Logs Live and Archive, Envelope import/export and `Last backup` |
| `config-editor` | Select, edit filter (class/profession chips, spec dropdown, Item/Recipe checks), save, socket tracking, forget |
| `filter-retry` | Uncached gear vote: Need/Greed read as checking, open when item loads (`0.5s`), Bob declares Need |
| `attribution-focus` | Settings ForeverDB attribution field mouse-focus preselect, typed-edit revert, gamepad `PAD2` blur, zero protected calls |
| `draw-edge-cases` | Combat `0.25` alpha mute & freeze, absent-winner handling, reroll |
| `recovery-reload` | Compact `380x196` dark bronze Recovery overlay shown while `HoardmarkTool` hides (single chrome), `HoardmarkMinimapButton` hover tooltip & zoomed `Minimap` orbit, peers abort stale draw, queued item restored |
| `ui-layout` | Vote Creation at default `940x540` with specs: empty right pane, socketed item, Warrior chip, spec dropdown (`All Specs` -> `Arms` -> `2 Specs` -> `3 Specs`), and whole window after pad press |
| `ui-layout-nospec` | Same pane with a class-named spec entry: no dropdown and no empty row |
| `ui-layout-min` | Tool window dragged to its `940x540` minimum through Blizzard resize grip, every tab snapshotted annotated: `0` lint errors |
| `ui-raid40-names` | 40-member raid with 12-character names on Standings at `940x540`: names fit or truncate cleanly |
| `ui-padnav` | Spatial `PadNav` across `HoardmarkTool` (Standings inline confirm cancelled via `PAD2`, `RT` -> Logs + `PAD3` filter cycle) and `HoardmarkVoteCard` (step-in, disabled `Need` focus + `PAD1` reason + `PAD3` safe + `PAD2` release without hiding) |
| `ui-viewport-720p` | `1280x720` viewport check across `HoardmarkTool` (`Standings`, `Create`) and `HoardmarkVoteCard` over `black`/`grey`/`white` backdrops |
| `ui-viewport-1440p` | `2560x1440` viewport check across `HoardmarkTool` (`Standings`, `Settings`) and `HoardmarkRecovery` over `black`/`grey`/`white` backdrops |

Inspect annotated snapshots (`snapshot --annotate --art real`) across `1280x720`, `1920x1080`, `2560x1440`, `black`/`grey`/`white` backdrops, minimum resize (`940x540`), and `0.25` combat mute before trusting layout changes.

### Layout measurements & lint waivers

- `HoardmarkTool` minimum & default size: `940 x 540` (`164px` left dark bronze nav box, `740px` `bareMiddle` workspace, `8px` split gutter, `0` external side-tab overhang).
- `HoardmarkVoteCard`: `416 x 114` unified dark chamfered bronze overlay (`76px` integrated right `Tickets` column -> zero `outside-window` waivers).
- `HoardmarkRecovery`: `380 x 196` dark chamfered bronze overlay (`DIALOG`, `UISpecialFrames`, `0` nested Heavy Bronze chrome).
- `sim/lint-allow.toml`: retains only the `2` verified Blizzard `MinimalScrollBar` stepper waivers (`Create.lootList.scrollBar.{Back,Forward}`).
- Column widths against real `NumberFontNormal`: four-digit IP `1234` (`25.5u` in `44u`), three-digit Tickets `100` (`19.2u` in `50u`), `iLvl` pair `412.36/412.36` (`73.4u` in `80u`).

### Simulator gaps

`sim/SimShim/GAPS.md` lists every stand-in and class C approximation (including combat lockdown, cross-client combat, guildless `IsInGuild`/`GetGuildInfo`, and non-persistent SavedVariables across reloads). `wow-ui-sim` natively runs `FontString:SetVertexColor`, `SetTextScale`, `SetGradient`, 9-slice `SetTextureSliceMargins`/`SetTextureSliceMode`, `MinimalSliderWithSteppersTemplate`, `MinimalScrollBar`, `WowStyle2DropdownTemplate`, and `PanelResizeButtonTemplate`.

## In-game smoke list

Run with at least three characters, one on a controller if possible.

1. **Mouse path.** Master Looter: loot a boss, stage a row, start a draw; two raiders click tier icons on the dark bronze vote overlay. Confirm winner's IP rises by the sealed cost on all clients.
2. **Keyboard boundaries.** Verify zero `1`-`4` custom hotkeys, confirm typing into note/reason/envelope/attribution `CreateTextField` boxes pauses `PadNav` cleanly and blurs on `Escape`/`PAD2`/combat.
3. **Controller `PadNav` & hints.** Navigate `HoardmarkTool` with D-pad, `LT`/`RT` pages, `PAD3` Logs filter, `PAD1` slider grab/step (orange ring) and `PadNav.GuardDropdown` plain lists, `PAD2` closing lists/confirms/sub-pages before closing the tool window. On `HoardmarkVoteCard`, verify top-left hints appear only in Gamepad UI, disabled/pending tiers are focusable with tooltips and print reasons on `PAD1`, and `PAD2` releases focus without hiding the overlay.
4. **Minimap button & Recovery overlay.** Hover `HoardmarkMinimapButton` (`bronze4` -> `goldHighlight` ring, `onHot` tooltip, bounded `UI-HUD-Minimap-Frame-Cycle` + non-looping `UIStyle.Flash` on collapsed draw), drag around the `Minimap` rim and reset via Settings `Reset Placements`, check Addon Compartment menu entry, and verify the compact `380x196` dark bronze Recovery overlay hides `HoardmarkTool` first and executes one-press `Recover` / `Not Now`.
5. **Combat mute & lock.** Enter combat mid-draw: open windows fade to `0.25` alpha (`UIStyle.Watch`), countdown freezes naming the member, `PadNav` pauses, drags/edits/slashes lock via `UIStyle.Locked()` with zero passive `UIErrorsFrame` spam, plain `Hide()` keeps working, and leaving combat restores full opacity.
6. **Longest names & clipping.** Draw `Thunderfury, Blessed Blade of the Windseeker`; verify single-line truncation in Create/Config/Logs and 2-line wrapping inside the vote overlay name box.
7. **Party loot id & throttle.** Run `/hoardmark debug` as party Master Looter (`masterLootPartyID`), test a 40-person burst, encounter restriction pause/resume, `INSTANCE_CHAT`, and trial accounts.
8. **Paste & large round-trip.** Export Session and Archive via inline Envelope (`Copy` with select-all fallback) and import 100+ members cleanly.
9. **Scale & safe margin.** In **Settings**, sweep **HUD Scale (%)** (`70%..150%`, checking `>= 9px` floor), toggle **TV Safe Margin** (`0% / 3.5% / 5%`), and click **Reset Placements**; confirm fixed FlareUI Bronze/Gold palette stays crisp over dark caves, grey dungeons, and bright snow.
10. **Resize floor & growth.** Drag `HoardmarkTool` resize grip smaller: stops at `940x540` with top-left pinned and Heavy Bronze frame inside the viewport; grow larger and verify panes reflow without clipping.
