**[Home](Home)** / **Architecture & Reference** / **Critique**

Design review and hardening of Hoardmark's migration onto the canonical 6-module **FlareUI** design system (`Heavy Bronze` Left-Nav 3-Column `HoardmarkTool`, dark chamfered bronze `HoardmarkVoteCard` and `HoardmarkRecovery` overlays, `RingIcon` `HoardmarkMinimapButton` on `Minimap`, fixed high-contrast Bronze/Gold/Charcoal palette, and spatial `PadNav` navigation), verified via LuaJIT suites, `wow-ui-compiler --uistyle`, `wow-forever-ui-craft` static scripts, and real-art `wow-ui-sim` scenarios across `1280x720`, `1920x1080`, `2560x1440`, and `black`/`grey`/`white` backdrops (see [Verification](Verification)).

## Contents

* [Compiler Layout Prototyping & Multi-Viewport Brief (`wow-ui-compiler`)](#compiler-layout-prototyping--multi-viewport-brief-wow-ui-compiler)
* [Scores (0 to 4)](#scores-0-to-4)
* [Findings and disposition (FlareUI migration verification pass)](#findings-and-disposition-flareui-migration-verification-pass)
* [Harden pass](#harden-pass)

## Compiler Layout Prototyping & Multi-Viewport Brief (`wow-ui-compiler`)

| Prototype (`ui/`) | Frame Size (u) | FlareUI Shell Anatomy | Bounds Check |
| --- | --- | --- | --- |
| `toolwindow.ui` (`HoardmarkTool`) | `1100 x 540` min | Heavy Bronze + tiled rock, circular logo header (`46u`), `164u` left `RingIcon` nav rail, `bareMiddle` split dark bronze panes (`340u` + `552u`), `0` external side tabs, `0` footer legend | `0` overlaps/overflows |
| `votecard.ui` (`HoardmarkVoteCard`) | `416 x 114` | Unified dark chamfered bronze overlay (`#0D0A08 @ 0.95` + `thick_border.tga`): `56u` rarity socket, `178x56` dark bronze name box, `2x2` `28u` tier icons, `314x24` countdown capsule with `UIStyle.SPARK`, `1px` bronze divider + integrated `76u` right `Tickets` column | `0` overlaps/overflows |
| `recovery.ui` (`HoardmarkRecovery`) | `380 x 196` | Compact dark chamfered bronze overlay (`DIALOG`, `UISpecialFrames`): title strip + corner close, body message, `UIStyle.ActionRow` (`Not Now` left of primary `Recover`) | `0` overlaps/overflows |

| Viewport | Desktop Scale (`1/1080`) | Smallest Text Floor (`>= 9 px`) | Result |
| --- | --- | --- | --- |
| `1280 x 720` | Fitted inside viewport clamped `>= TextFloor` | `>= 9.0 px` | `ui-viewport-720p.toml` passes, `0` lint errors |
| `1920 x 1080` | `1.00x` | `11.0 px` | All 19 `1080p` scenarios pass, `0` lint errors |
| `2560 x 1440` | `1.00x` | `14.7 px` | `ui-viewport-1440p.toml` passes, `0` lint errors |

## Scores (0 to 4)

| Heuristic | Score | Note |
| --- | --- | --- |
| Visibility of status | 4 | Draining `CreateBar` with `UIStyle.SPARK` tip and urgent red (`<= 10s`), frozen member name, "You voted `<tier>`", sealed result line |
| Match with the game | 4 | Native Forever Heavy Bronze + tiled rock + bronze-plate buttons, fixed high-contrast FlareUI Bronze/Gold palette (`check-contrast.rs`), shipped font objects, 19 meaning colours, `_G.SOUNDKIT` cues |
| User control | 4 | `PAD2` cancels Standings confirm / closes `envelope` / closes `PadNav.list` before closing tool window; on vote card `PAD2` releases focus without hiding; disabled tiers print reason on `PAD1`; single combat lock (`UIStyle.Locked`) |
| Consistency | 4 | Single 6-module FlareUI engine parity-locked to `UIGallery`, instant active-frame tactile states, unified `PadNav` navigation, shared `UIStyle.ActionRow` alignment |
| Error prevention | 4 | Bounded reasons/amounts, staging blocked during draws, all-or-nothing `HDM1` validation, zero parity violations (`check-parity.rs`) |
| Recognition over recall | 4 | Top-left `PadNav` glyph hints bar in Gamepad UI only; unified hover/focus `onHot` tooltips across every control; slash verbs match button labels |
| Efficiency | 4 | One-press tier voting, split Standings table + inline right Inspector, preset reason buttons, one-press Recovery overlay |
| Minimalism | 4 | Single-shell Heavy Bronze window with `bareMiddle` split dark bronze panes eliminates nested frames and retired side-tab overhangs |
| Error recovery | 4 | Draw `Reroll` fencing, top-left dark bronze Recovery overlay, 3-entry local pre-mutation backup ring (`Last backup`), partial recovery warning |
| Help | 4 | Unified hover/focus tooltips, inline hints, and progressive FlareUI wiki manuals |

## Findings and disposition (FlareUI migration verification pass)

| # | Priority | Finding | Disposition |
| --- | --- | --- | --- |
| 1 | P0 | Undefined `"gold"` key in `UIStyle.Color("gold")` fell back to `#FFFFFF` white on `VoteCard`, `Standings`, `Logs`, and `Beacon` | Fixed: replaced with `"titleYellow"` / `"goldHighlight"` / `"bronze4"` + added headless RGB assertions |
| 2 | P0 | `UIStyle.RingIcon` returns `tex` (icon), not `tex.ftRing`, causing `Beacon` and `Need` hover/leave to tint icon textures and leave `Need` ring undimmed | Fixed: stored `icon.ftRing` / `tex.ftRing`, dimmed ring on disabled `Need`, verified `ring ~= art` in unit tests |
| 3 | P0 | `votecard_focus.lua` passed `padX = 2` (crash on `PAD3`), called nonexistent `:Clear()` on `PAD2`, omitted `hints`, and `votecard_tiers.lua` omitted `padFocusDisabled`/`padActivate`; `noAutoFocus` defeated by `PadNav` `OnUpdate` | Fixed in `UIGallery/padnav.lua` + `votecard_focus.lua` + `votecard_tiers.lua`, synced via `sync-gallery.rs`, covered in unit tests + `ui-padnav.toml` |
| 4 | P0 | `HoardmarkRecovery` used Heavy Bronze `CreateWindow` (`380x204`) with inverted primary/secondary order instead of `380x196` `CreateOverlay` + `ActionRow` | Fixed in `recovery_prompt.lua`, `ui/recovery.ui`, and `test_dialogs.lua` |
| 5 | P0 | Vote strip lacked `UIStyle.SPARK` fill-edge spark, `hudClose` cue on hide, and `goldHighlight` icon hover rim | Fixed in `votecard_view.lua` + verified in `test_cards.lua` |
| 6 | P0 | Passive `settings.view.refresh()` and `standingsConfirm.syncButton()` called `UIStyle.Locked()` (spamming `"Locked in combat"` in combat) | Fixed to `UIStyle.InCombat()` + covered by `UIErrorsFrame` zero-spam unit tests |
| 7 | P0 | `PAD2` hid `HoardmarkTool` instead of closing `PadNav.list`, cancelling Standings confirm, or closing `envelope`; `arm` focused `amountRow` wrapper instead of `holder` | Fixed in `UIGallery/padnav.lua`, `toolwindow_focus.lua`, `standings_confirm.lua` + synced & tested |
| 8 | P1 | Zero `720p`/`1440p` scenarios, `standings-adjust.toml` clicked `resetRow` instead of `resetPos`, slider `min = 0` displayed `"0"` for stored `1`, dead `UIFocus` methods & stale wiki | Fixed: added `ui-viewport-720p.toml`, `ui-viewport-1440p.toml`, expanded `ui-padnav.toml`, fixed `resetPos`, formatted slider floor `"1"`, removed dead `zones()`/`blizzardRow`, updated all 8 wiki pages & `construction.md` |

## Harden pass

- **Distill**: one outer Heavy Bronze shell (`HoardmarkTool`), dark chamfered bronze overlays for peripheral prompts (`HoardmarkVoteCard`, `HoardmarkRecovery`), zero nested Heavy Bronze frames.
- **Clarify**: refusals name exact causes; disabled and pending vote tiers remain `PadNav`-focusable to explain missing requirements via unified tooltips and `PAD1` notices.
- **Combat & edge states**: entering combat fades non-combat surfaces cleanly to `0.25` alpha (`UIStyle.Watch`), pauses `PadNav`, blurs focused text fields, cancels active drags, and gates mutations through `UIStyle.Locked()` while plain `Hide()` stays safe.

---

**Previous**: [Verification](Verification) · **Back to**: [Home](Home)
