---
okf_version: "0.2"
type: WikiPage
title: "Hoardmark: Critique"
tier: master
generated: { by: "agent:coding-agent", at: "2026-11-14T00:00:00Z" }
status: stable
---

# Critique

Phase 4 (critique) and Phase 5 (harden) of the ui-craft workflow, evaluated against Hoardmark's Blizzard Forever shell overhaul (`Track B` `PortraitFrameTemplateNoCloseButton` + external `LargeSideTabButtonTemplate` + marble `InsetFrameTemplate` wells on `HoardmarkTool` and `DefaultPanelTemplate` on `HoardmarkRecovery`; `Track B` compact modal on `HoardmarkVoteCard`; `1.60.1`-aligned `HoardmarkBeacon`) using LuaJIT suites, `wow-ui-compiler`, the `wow-forever-ui-craft` verification scripts, and real-art `wow-ui-sim` snapshots (see [Verification](Verification.md)).

## Compiler Layout Prototyping & Multi-Viewport Brief (`wow-ui-compiler`)

| Prototype (`modules/Hoardmark/ui/`) | Frame Size (u) | Shell Track & Anatomy | Bounds Check |
| --- | --- | --- | --- |
| `toolwindow.ui` (`HoardmarkTool`) | `780 x 520` (`+56u` external right side-tabs = `836u` footprint) | Track B `PortraitFrameTemplateNoCloseButton`, portrait strip (`48u`), dual `InsetFrameTemplate` split panes (`292 x 408` scroll master + `460 x 408` inspector/composer, `8u` gutter), footer `legend` (`24u`) | `0` overlaps/overflows |
| `recovery.ui` (`HoardmarkRecovery`) | `380 x 204` | Track B `DefaultPanelTemplate`, `InsetFrameTemplate` message well (`356 x 78`), action strip (`Recover` `112x28`, `Not Now` `96x28`), `legend` (`22u`) | `0` overlaps/overflows |
| `votecard.ui` (`HoardmarkVoteCard`) | `340 x 108` plus a `72u` docked IP tab | Native loot-roll strip: rarity socket (`56u`), name inset (`182 x 56`), `2x2` tier icons (`28u`), seconds plate, casting bar (`10u`), `Pass` icon; legend below the strip | `0` overlaps/overflows |

| Viewport | Desktop Min Scale | Controller Fit Scale (`FitToScreen`) | Smallest Text Floor (`11u` @ `1080p` ref, `>= 9 px`) |
| --- | --- | --- | --- |
| `1280 x 720` | `1.23x` (`TextFloor`) | `1.32x` (`<= (720-32)/520`) | `9.0 px` desktop / `9.7 px` controller |
| `1920 x 1080` | `1.00x` | `1.50x` | `11.0 px` desktop / `16.5 px` controller |
| `2560 x 1440` | `1.00x` | `1.50x` | `14.7 px` desktop / `22.0 px` controller |

## Scores (0 to 4)

| Heuristic | Score | Note |
| --- | --- | --- |
| Visibility of status | 4 | Draining casting-bar `CreateBar` with spark tip and red seconds (`<= 10s`), frozen member name in the detail line, "You voted <tier>" and the sealed result line |
| Match with the game | 4 | Native Blizzard button/dialog chrome, 4 circadian palettes (`Auto/Dawn/Day/Dusk/Night`, `>= 7:1` text / `>= 4.5:1` accent contrast), shipped font objects, rarity/class meaning colours, `_G.SOUNDKIT` cues |
| User control | 4 | `PAD2` / `Escape` never votes or hides the vote strip, a disabled tier explains itself on `PAD1`, one Combat Lock (`UIStyle.Locked`) across mouse, controller, and slash commands |
| Consistency | 4 | Single `UIStyle.Tween` driver, one `UIFocus` engine, `UIStyle.Mark` + `[x]` chip bands everywhere, inline `120ms` cross-faded sub-pages matching tab shell |
| Error prevention | 4 | Bounded reasons/amounts, staging blocked while a draw is open, full all-or-nothing `HDM1` validation, zero unguarded keyboard/mouse-only actions (`check-parity.rs` clean) |
| Recognition over recall | 4 | Context legends (`UIStyle.CreateLegend`) on Tool Window, vote strip, and Recovery Prompt; `frame.onHot` tooltips on every interactive element; slash commands match button verbs |
| Efficiency | 4 | One icon press (or walk the grid + `PAD1`) to vote, docked Focused-Raider Action Strip directly under Standings rows, preset reason pills, one-click Recovery Prompt |
| Minimalism | 3 | Native `blizzardRow` bands eliminate nested modal chrome; Create tab remains information-rich by necessity (loot, socket, 18 chips, queue) |
| Error recovery | 4 | Draw `Reroll` fencing, top-left projected Recovery Prompt, post-import Export nudge, partial import warning |
| Help | 4 | Unified `frame.onHot` tooltips (`UIStyle.MouseMoved()` gated), inline hints, and progressive wiki manuals |

## Personas and inputs

| Persona | Verdict |
| --- | --- |
| Master Looter, mouse and keyboard | Draw launches cleanly from Create tab; adjustments use focused-raider strip -> inline Reason sub-page with 5 one-click preset pills; `CreateTextField` captures keyboard strictly during note/reason/envelope typing |
| Raider, controller | Walks the `2x2` tier grid (`Left Stick >= 0.45` or `D-Pad`, `Pass` below) with the tier name in its tooltip and confirms with `PAD1`; `PADBACK` enters Move mode |
| Raider without the addon | Reads plain chat lines for start, lock, and award |
| Trial account | Read-only standings and chat lines, zero Lua errors |

## Findings and disposition

| # | Priority | Finding | Disposition |
| --- | --- | --- | --- |
| 1 | P0 | Legacy private namespace `select(2, ...)` diverged from `_G.Hoardmark` under Blizzard/simulator `LoadAddOn` | Fixed: all 8 template modules prioritize `_G.Hoardmark` for addon `"Hoardmark"` while keeping isolated `ns` for `"Test"` suites |
| 2 | P0 | `C_Item.GetItemIconByID` threw `sim-gap` mid-`votecard_view.refresh()`, hiding item icon, title, locked sigil, and tally rows in `wow-ui-sim` | Fixed: resolve cached `C_Item.GetItemInfo` / `GetItemInfoInstant` icons first + shimmed in `SimShim` |
| 3 | P1 | `frame.title:SetPoint("RIGHT", ...)` in `votecard_view.lua` stretched the title rect vertically over the compass ring | Fixed: anchored `TOPLEFT` -> `TOPRIGHT` with explicit `20u` height; verified in `card-open.png` |
| 4 | P1 | Unclipped `frame.drawer` rows overlapped `frame.banner` during the opening `180ms` height tween | Fixed: enabled `drawer:SetClipsChildren(true)` and settled scenario drawer advance; verified in `card-drawer.png` |
| 5 | P1 | Long item names (`Thunderfury...`) wrapped to 2 lines in the `Create` item socket | Fixed: `SetWordWrap(false)` + vertical centering on `page.socket.name`; verified in `socketed.png` |
| 6 | P1 | Legacy mouse-only wheel (`vlist.lua`), `1`-`4` card hotkeys, bouncy `SetLooping("BOUNCE")` minimap glow, and opacity-only chips violated Parity / Eased Motion | Fixed: retired `vlist.lua` & `votecard_motion.lua`; added `CreatePool` paging, radial compass, `Mark` + `[x]` bands, single `300ms` non-looping swells; `check-parity.rs` clean (`57` files) |
| 7 | P2 | `GetPhysicalScreenSize`, `IsGamePadCursorControlEnabled`, and `GetGameTime` were absent in headless `wow-ui-sim` | Fixed: guarded `GetGameTime` in `palette.lua` and shimmed the other two in `SimShim`; `wow-ui-sim` now supplies `GetGameTime` from the virtual clock, so the shim stand-in and `/simtime` were removed and every scenario pins `start_epoch` (day palette) |
| 8 | P2 | `votecard_view.lua` exceeded 300 LOC cohesive target prior to extraction | Fixed: extracted VR compass into `votecard_compass.lua` |
| 9 | P2 | Circadian palette readability & hardware controller stick feel outside simulator | Validated mathematically across `1440` samples via `check-contrast.rs`; final live check listed in Verification smoke checklist |

## Harden pass

- **Distill**: the vote strip presents one peripheral decision (`TOPRIGHT`) with no title bar, tally, or banner.
- **Clarify**: refusals surface exact causes; disabled tier icons explain missing eligibility/spec/profession rules via unified `frame.onHot` tooltips.
- **Combat & edge states**: entering combat mutes open frames cleanly to `0.25` alpha via `UIStyle.Watch(frame, false)` (keeping the vote strip faintly legible at screen edge), cancels active window drags/Moves, releases controller capture, and blocks mutations through `UIStyle.Locked()`.
