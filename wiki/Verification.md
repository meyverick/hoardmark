---
okf_version: "0.2"
type: WikiPage
title: "Hoardmark: Verification"
tier: master
generated: { by: "agent:coding-agent", at: "2026-11-14T00:00:00Z" }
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
| `test_engine`, `test_focus`, `test_widgets`, `test_fitbutton` | Adopted ui-craft engine: realm-clock palette blends, `Tween` easing, scale floor, nine-point placement bounds, spatial focus (a focused dropdown opens through its menu API on `PAD1`), legend stability, `FitButton` width and state fonts (a disabled action keeps the disabled font through repeated fits), `UIStyle.RoundIcon` (circular mask anchored to icon, native ring with fallback, accent glow, dimming, press re-anchor), and the gold primary crop (solid-body `SetTexCoord` on `Left`/`Middle`/`Right`, whole-frame highlight, centred labels, in-texture and cap-width invariants) |
| `test_group` | Master Looter resolve (party id 0 is the player), the injected override, `Name-Server` identity, space-joined, hyphen and bare sender forms, the internal realm id never appended, trial refusal, forged senders |
| `test_protocol`, `test_sync_tx`, `test_facts_wire` | Every kind round-trips, byte-level chunking, interleaved senders, roster-pruning assembly without dropping active members, vote-lane whisper delivery, permanent send-failure drop callbacks (`onDrop`), multi-chunk coalescing (`tx.coalesceAll`), tri-state fact encoding under 255 bytes, routing trust, pacing, backoff, `REQ_LIMIT = 8` |
| `test_tickets`, `test_cost`, `test_owned_gear`, `test_session`, `test_profilebind` | Weighted Need tickets (`max(1, floor(5000 / (IP + 50)))`), seal-time pricing (`cost.price`, `cost.ownedArg`), slot groups and equipment/bag gear scans (`owned_gear`), IP-only epochs, `sessionStart`, merge adoption, sticky per-character profile binding, early unsettled identity guards (no synthetic `"Realm"`/`"Neutral"`/`"unknown"` keys), settled guild readings, the 15 second guild-leave hold, loading refusals, deferred switches, and persistence |
| `test_mutations`, `test_envelopes`, `test_backups` | IP-only adjust, `New session`, award charge strings (`free need`/`free greed`/`free roll`), refusals, peers applying once, gap replay and watermarks, envelope v2 codec (rejecting v1), templates, a 100-member round trip, 3-entry pre-mutation backup ring, reload persistence, restore round-trip, Envelope `Last backup` control and controller focus |
| `test_election`, `test_eligibility`, `test_filter_retry` | Tier dominance, weighted Need ticket election and replay, uniform Greed/Roll, host re-check (`hostAllows`), unknown owned-gear pending retry, whispered/group `FACTS` fallback |
| `test_draw`, `test_draw_privacy`, `test_presence`, `test_audit`, `test_combat_epoch`, `test_reliability` | Full draw lifecycle across clients, presence settle window, whispered `FACTS`/`DECLARE`/`ACK` with tier-echo re-`ACK` and permanent hold until `CLOSE`/reject, 5s group-channel fallback, `queueSeq` queue replication across `START`/`CANCEL`/takeover, 40-player late-slot recovery priority and sliding window (`STATE` before `LOGSYNC`, trailing `LOGSYNC` append), 5-page joiner sync, coalesced host cooldown trailing broadcast, gap-resync retry |
| `test_chipgrid`, `test_tagpanel_specs`, `test_checkdropdown`, `test_tagpanel_rules` | Chip column width and chip state callbacks, the spec guard and narrowing keys with shipped-default round-trips, the checkbox dropdown (groups, checks, combat guard), and the one-row editor (dropdown text, slots, focus order, height) |
| `test_standings_rows`, `test_standings_toolbar`, `test_ilvl_rows` | Standings name room and ellipsis, header/cell alignment, the left-chained toolbar (host and peer), and the iLvl cause tooltips (host and peer) |
| `test_views`, `test_toolwindow`, `test_tabs`, `test_slash`, `test_cards`, `test_votecard_shell`, `test_votecard_tiers`, `test_dialogs` | Pure view helpers, Track B 5-tab `PortraitFrameTemplateNoCloseButton` + `LargeSideTabButtonTemplate` shell, inline Standings confirm & Envelope sub-page, Settings calibration, Track B `DefaultPanelTemplate` Recovery Prompt, Minimap-chrome Beacon (`UI-HUD-Minimap-Frame-Cycle` via `UIStyle.RoundIcon` + `frame.onHot` parity), vote strip (shell, bounded `20`/`28` ticket-in-ring Need and dice Roll tier icons, grid focus, legend), `0.25` combat mute, centred action-pair labels with secondary-only anchoring (`alignActions`), and adopted `UIStyle.RoundIcon` tests in `test_widgets` |

Also run all 4 `wow-forever-ui-craft` static scripts (`gen-textures.rs --check` on the skill assets plus a byte compare of the 5 shipped textures `edge`, `flat`, `glow`, `ring` and `spark` against `.agents/skills/wow-forever-ui-craft/assets/media/` (the addon ships only the textures it uses, so `--out modules/Hoardmark/media --check` would report the unshipped ones as drift), `check-contrast.rs --file modules/Hoardmark/palette.lua`, `check-parity.rs --dir modules/Hoardmark`, `verify-atlases.rs --dir modules/Hoardmark`) via `cargo -Zscript` from the repository root.

## Simulator scenarios

Set the four simulator variables once (`WOW_INSTALL_DIR`, `WOW_LISTFILE_DIR`, `WOW_UI_SOURCE`, `WOW_INTERFACE_RESOURCES`; see the Simulator Input Contract in `AGENTS.md`), then run any scenario from `modules/Hoardmark`:

```
wow-ui-sim run sim/scenarios/vote-flow.toml --addon sim/SimShim --out <dir> --fail-on-error
```

| Scenario | Shows |
| --- | --- |
| `tool-smoke` | The Track B five-tab shell (`Create`, `Config`, `Standings`, `Logs`, `Settings`) on Master Looter and peer |
| `vote-flow` | Stage, filter to one class, start, tier-icon voting with a disabled Need and Greed (grid focus + mouse), Beacon tooltip, declared and sealed strip states, and logs |
| `ticket-draw` | Contested Need ticket draw between `Bob` and `Cat` with `equipment` and `bags` fixtures, private whispers, `100 Tickets` dock, priced award in Logs, and updated IP/Tickets in Standings |
| `standings-adjust` | Sorting, inline Standings confirmation with presets, `New session`, Logs Live and Archive, Envelope import/export and `Last backup` restore control |
| `config-editor` | Select, edit the filter (class and profession chips, one-row spec dropdown + Item/Recipe checks, collectible), save, socket tracking, forget; the editor snapshot shows the control row on the chip grid with the toast clear |
| `filter-retry` | A gear vote for an item Bob has not cached: Need and Greed read as checking, then open by themselves when the item loads (virtual 0.5 s), Bob declares Need |
| `attribution-focus` | Settings ForeverDB attribution field mouse-focus preselect, typed-edit revert, gamepad `PAD2` blur, zero protected calls |
| `draw-edge-cases` | Combat `0.25` alpha mute & freeze, absent-winner banner, reroll |
| `recovery-reload` | Track B `DIALOG` Recovery Prompt (`DefaultPanelTemplate` + `InsetFrameTemplate`) shown while the tool window hides (single chrome), Minimap Beacon hover tooltip, peers abort stale draw, queued item restored |
| `ui-layout` | Vote Creation at the default size with specs: empty right pane, socketed item, Warrior chip, the spec dropdown (`All Specs`), then Arms, Fury, and Protection checked through the open menu (each entry reached by `UIParent/Button[text=...]`; the label reads `Arms`, `2 Specs`, `3 Specs`), and the whole window after a pad press (controller legend); the pane snapshots show the control row, note, lock reason, and action row with no overlap |
| `ui-layout-nospec` | The same pane with a class-named spec entry: no dropdown and no empty row |
| `ui-layout-min` | The tool window dragged to its minimum through Blizzard resize grip (ends at `HoardmarkTool.MIN_WIDTH`/`MIN_HEIGHT`), every tab snapshotted annotated: no lint errors |
| `ui-raid40-names` | A 40-member raid with 12-character names on Standings at the minimum size: names fit or truncate cleanly |

Read the annotated snapshots (`snapshot --annotate --art real`) across `1280x720`, `1920x1080`, `2560x1440`, pinned `dawn`/`day`/`dusk`/`night` palettes, `1.5x` controller scale, and `0.25` combat mute before trusting layout changes.

### Layout measurements

Measured in a throwaway `wow-ui-sim serve` session (`eval` of `GetTop`/`GetBottom`, stopped afterwards, `.sim/` deleted), item socketed and the Warrior chip selected:

| State | Note bottom vs tags bottom | Note bottom vs lock top | Lock bottom vs action top |
| --- | --- | --- | --- |
| Default `780x520` | `238.0` = `238.0` (panel covers the note exactly) | `238.0` above `232.0` (gap 6) | `222.0` above `186.0` (gap 36) |
| Grown `900x600` + `onResize` | `278.0` = `278.0` | `278.0` above `272.0` (gap 6) | `262.0` above `146.0` (gap 126) |
| `150%` scale via the Settings stepper | Same UI units as default (scale-independent); snapshot unclipped | Same as default | Same as default |

The lock-reason to action-row gap is 36 units at the default size (floor 30); every clearance stays at or above 4 units.

Resize by drag is verified: the simulator drives the Blizzard resize grip through its own mouse handler (`StartSizing` on mouse down) and `OnSizeChanged` settles before the snapshot, so `ui-layout-min.toml` proves the minimum size headlessly; the `900x600` measurement above covers growth.

Column widths against the real number font (`eval` of `GetStringWidth` on a standings row): a four-digit IP `1234` is `25.5` units in its `44` column, a three-digit Tickets `100` is `19.2` in `50`, and the item level pair `412.36/412.36` (also `100.00/100.00`) is `73.4` in `80` (6.6 spare). A four-digit pair such as `1999.99/1999.99` would be `86.2` and not fit; Forever item levels have three digits, so the column stays `80`.

### Simulator gaps

The simulator wraps a font string by its width (a word wider than its region breaks character by character), cuts unwrapped overflow and `SetMaxLines` with an ellipsis, and reports `IsTruncated`, `GetNumLines`, and `GetStringHeight` from the drawn text (`GetStringWidth` still measures the uncut text); it re-applies a button's state font on every `SetEnabled` (a client that ignores a repeated `SetEnabled` is not modelled). Dropdown menus are checked against Blizzard's own source, which the simulator runs: the label is painted with `OverrideText` (`SetDefaultText` keeps showing a text an earlier selection update set, `MenuTemplates.lua:783-794`), an open menu is never rebuilt by the addon (`GenerateMenu` on an open dropdown reinitializes it in place, `DropdownButton.lua:195-201`, but the checkbox's own Refresh response already re-reads its state), and a dropdown opens on mouse down, not on `Click`, so controller activation toggles it through `SetMenuOpen` (`DropdownButton.xml:14`). Frame paths of a parentless popup read `UIParent/Button[text=...]`; an entry whose text equals the dropdown's own label shares that path while it is shown, so a scenario checks entries in an order that keeps them apart. The controller cannot be stepped into the window from a scenario (any click, hover, or slash flips the input mode back to the mouse) and Blizzard's menu navigation by controller is client smart navigation, which the simulator does not run (`SmartNavigation_MarkFrameIgnored` is a no-op approximation); both stay on the in-game list. `sim/SimShim/GAPS.md` lists every stand-in and class C approximation (including `GetPhysicalScreenSize`, `IsGamePadCursorControlEnabled`, `C_Item.GetItemIconByID`, `IsInGroup(category)`, `C_EncodingUtil`, guildless `IsInGuild`/`GetGuildInfo` approximations, and non-persistent SavedVariables across reloads). Running `wow-ui-sim coverage --addon Hoardmark` reports `0` Forever engine `gap` APIs and `3` `absent` FrameXML globals (`CLASS_SORT_ORDER`, `PixelUtil`, `UIErrorsFrame`, all guarded at runtime). Cross-client combat propagation, mid-run group join, mid-run mastership transfer, and sticky guild/reload profile binding are unit-tested (`test_combat_epoch.lua`, `test_draw.lua`, `test_election.lua`, `test_profilebind.lua`), reported as not verified in the simulator where SavedVariables/guild persistence is absent, and confirmed in the live smoke list below.

## In-game smoke list

Run with at least three characters, one on a controller if possible.

1. **Mouse path.** Master Looter: loot a boss, stage a row, start a draw; two raiders click tier icons on the vote strip. Confirm winner's IP rises by the card's cost on all clients.
2. **Keyboard boundaries.** Step into the vote strip (`Click`), verify there are zero `1`-`4` custom hotkeys, walk the tier grid (right, down, down reaches `Pass`), confirm a disabled tier says why on `PAD1`, press `Escape` to release focus without hiding the strip, and confirm typing into note/reason/envelope `CreateTextField` boxes suspends focus cleanly.
3. **Controller grid & legends.** Walk the tier grid via `Left Stick` (`>= 0.45`) and `D-Pad`, read each tooltip, vote with `PAD1`, enter Move mode with `PADBACK`, and confirm `PAD2` backs out without casting a vote and the legend shows below the strip only while the controller is active.
4. **Beacon & Recovery Prompt.** Hover `HoardmarkBeacon` (`onHot` tooltip + non-looping `300ms` swell), drag/clamp to screen edge, and verify one-press recovery on a transferred Master Looter.
5. **Combat mute & freeze.** Have one member enter combat mid-draw: windows mute smoothly to `0.25` alpha (`UIStyle.Watch`), countdown freezes naming the member, controller unlocks cleanly, `/hoardmark` edits/moves lock (`UIStyle.Locked()`), and on all-clear everything returns to `0.92` (`Rest`). Test `/hoardmark resume test` after 30 seconds.
6. **Longest names & clipping.** Draw `Thunderfury, Blessed Blade of the Windseeker`; inspect single-line truncation in Create socket, voter rows, and logs, and that the vote strip name wraps to two lines inside its inset. Test a surnamed Forever character across `UnitName`, `UnitFullName`, and `CHAT_MSG_ADDON`.
7. **Party loot id.** Run `/hoardmark debug` as party Master Looter and verify `masterLootPartyID` (`0` = player, `1+` = party members).
8. **Throttle & restriction.** Test a 40-person group burst and encounter restriction pause/resume.
9. **Paste & large round-trip.** Export Session and Archive via inline Envelope (`Copy` on controller) and import 100+ members cleanly.
10. **INSTANCE_CHAT & trial accounts.** Confirm LFG draw propagation and read-only trial standings with zero Lua errors.
11. **Second-client identity.** With a second player in a party, then a raid, confirm the sender strings that `CHAT_MSG_ADDON` delivers on `PARTY` and `RAID` (space-joined `First Second` was observed on whisper, guild, and channel traffic), start a draw, have the other player declare, and check that the vote lands once and nothing is dropped as not a handshake respondent.
12. **Palettes, Scale & Motion.** Pin `Auto / Dawn / Day / Dusk / Night` in **Settings** (`1.2s` palette blend, clock blends at 05:00/08:00/17:00/20:00), sweep **HUD Scale** (`70%..150%`, checking >= `9px` text floor + `1.5` pad first-run scale), toggle **TV Safe Margin** (`0% / 3.5% / 5%`), **Reduced Motion**, and **Reset Window Placements**.
13. **Focus never blocks the pointer.** On each list (Standings, Logs, Config, Create loot, Create queue) press an arrow key, hover the focused row, and run `/run C_Timer.After(5,function() for i,f in ipairs(GetMouseFoci()) do print(i,f:GetObjectType(),f:GetDebugName() or f:GetName() or "?",f:GetFrameLevel()) end end)`; the topmost frame must be the row, never `focusProxy`. Press the select control on a focused row and confirm its action still runs.

### Layout change smoke checks (not run)

- [ ] **Live spec probe.** `/run print(C_SpecializationInfo.IsSpecSelectionEnabled(1), GetSpecializationInfoForClassID(1, 1))` on a Forever client: record what it prints and whether the spec dropdown shows with real spec names or hides.
- [ ] **Gold Start with empty queue.** Open and close loot twice with nothing queued: `Start` reads the disabled colour (grey label, no hover glow), like `Queue Roll`.
- [ ] **Standings names in game.** Raiders named with 9 and 12 characters at the default size: full name for 9, clean `...` truncation for 12, no stacked character fragments.
- [ ] **Resize floor.** Drag the resize grip toward smaller: the window stops at `780x520` with the side-tab rail on screen.
- [ ] **Per-character breaking in game.** A 12-character name in a narrow Standings name column at 100 percent UI scale: wrapped per character like the simulator, no missing glyphs.
- [ ] **Ellipsis cuts in game.** A 12-character name that does not fit its column ends with `...` on one line; a note limited by `SetMaxLines` ends with `...` on its last line.
- [ ] **Toolbar inside the pane.** `Verify`, `Sync`, and both sort dropdowns start at the table header's left edge and end inside the left pane.
- [ ] **Controller opens the spec dropdown.** On a controller, step into the Create tab, focus the spec dropdown (after the profession chips), press `PAD1`: the menu opens (a dropdown opens on mouse down, so the focus manager toggles it through its menu API, not `Click`). Check a spec with the client's menu navigation, press `PAD2` to close, and read the footer legend naming `PAD1` and `PAD2`. The Standings sort dropdowns use the same path.
