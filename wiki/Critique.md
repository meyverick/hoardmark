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
| `toolwindow.ui` (`HoardmarkTool`) | `1100 x 540` min | Heavy Bronze + tiled rock, circular logo header (`46u`), `164u` left `RingIcon` nav rail (`Loot`: Create/Config; `Ledger`: Standings, History, Logs; `System`: Settings), `bareMiddle` split dark bronze panes (`340u` + `552u`), two-line gate reason above a `Stop`/`Refresh`/`Validate & Roll` action row, `0` external side tabs, `0` footer legend | `0` overlaps/overflows |
| `votecard.ui` (`HoardmarkVoteCard`) | `560 x 312` (5 visible rows) | Unified dark chamfered bronze overlay (`#0D0A08 @ 0.95` + `thick_border.tga`): `56u` rarity socket, `326x56` dark bronze name box, one row of four `28u` tier icons (Need, Greed, Roll, Pass), `536x24` countdown capsule with `UIStyle.SPARK`, voters table header + rows (`Name 140`, `Vote 48`, `Available 56`, `Need 40`, `Specs 100`, `Profs 88`), footer (`Voters` collapse plate, `Rows` slider, grip), no ticket dock | `0` overlaps/overflows |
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
| User control | 4 | `PAD2` cancels Standings confirm / closes `PadNav.list` before closing tool window; on vote card `PAD2` releases focus without hiding; disabled tiers print reason on `PAD1`; single combat lock (`UIStyle.Locked`) |
| Consistency | 4 | Single 6-module FlareUI engine parity-locked to `UIGallery`, instant active-frame tactile states, unified `PadNav` navigation, shared `UIStyle.ActionRow` alignment |
| Error prevention | 4 | Bounded reasons/amounts, staging blocked during draws, the start gate refuses while any required member fact is unanswered, sealed draws lock with a replayable close record, zero parity violations (`check-parity.rs`) |
| Recognition over recall | 4 | Top-left `PadNav` glyph hints bar in Gamepad UI only; unified hover/focus `onHot` tooltips across every control; slash verbs match button labels |
| Efficiency | 4 | One-press tier voting, split Standings table + inline right Inspector, preset reason buttons, one-press Recovery overlay |
| Minimalism | 4 | Single-shell Heavy Bronze window with `bareMiddle` split dark bronze panes eliminates nested frames and retired side-tab overhangs |
| Error recovery | 4 | Seals are final at the lock (no re-roll step), top-left dark bronze Recovery overlay, 3-entry local pre-mutation backup ring with Inspector `Reset counters` / `Restore last backup`, partial recovery warning |
| Help | 4 | Unified hover/focus tooltips, inline hints, and progressive FlareUI wiki manuals |

## Findings and disposition (FlareUI migration verification pass)

| # | Priority | Finding | Disposition |
| --- | --- | --- | --- |
| 1 | P0 | Undefined `"gold"` key in `UIStyle.Color("gold")` fell back to `#FFFFFF` white on `VoteCard`, `Standings`, `Logs`, and `Beacon` | Fixed: replaced with `"titleYellow"` / `"goldHighlight"` / `"bronze4"` + added headless RGB assertions |
| 2 | P0 | `UIStyle.RingIcon` returns `tex` (icon), not `tex.ftRing`, causing `Beacon` and `Need` hover/leave to tint icon textures and leave `Need` ring undimmed | Fixed: stored `icon.ftRing` / `tex.ftRing`, dimmed ring on disabled `Need`, verified `ring ~= art` in unit tests |
| 3 | P0 | `votecard_focus.lua` passed `padX = 2` (crash on `PAD3`), called nonexistent `:Clear()` on `PAD2`, omitted `hints`, and `votecard_tiers.lua` omitted `padFocusDisabled`/`padActivate`; `noAutoFocus` defeated by `PadNav` `OnUpdate` | Fixed in `tools/UIGallery/padnav.lua` + `votecard_focus.lua` + `votecard_tiers.lua`, synced via `sync-gallery.rs`, covered in unit tests + `ui-padnav.toml` |
| 4 | P0 | `HoardmarkRecovery` used Heavy Bronze `CreateWindow` (`380x204`) with inverted primary/secondary order instead of `380x196` `CreateOverlay` + `ActionRow` | Fixed in `recovery_prompt.lua`, `ui/recovery.ui`, and `test_dialogs.lua` |
| 5 | P0 | Vote strip lacked `UIStyle.SPARK` fill-edge spark, `hudClose` cue on hide, and `goldHighlight` icon hover rim | Fixed in `votecard_view.lua` + verified in `test_cards.lua` |
| 6 | P0 | Passive `settings.view.refresh()` and `standingsConfirm.syncButton()` called `UIStyle.Locked()` (spamming `"Locked in combat"` in combat) | Fixed to `UIStyle.InCombat()` + covered by `UIErrorsFrame` zero-spam unit tests |
| 7 | P0 | `PAD2` hid `HoardmarkTool` instead of closing `PadNav.list`, cancelling Standings confirm, or closing `envelope`; `arm` focused `amountRow` wrapper instead of `holder` | Fixed in `tools/UIGallery/padnav.lua`, `toolwindow_focus.lua`, `standings_confirm.lua` + synced & tested |
| 8 | P1 | Zero `720p`/`1440p` scenarios, `standings-adjust.toml` clicked `resetRow` instead of `resetPos`, slider `min = 0` displayed `"0"` for stored `1`, dead `UIFocus` methods & stale wiki | Fixed: added `ui-viewport-720p.toml`, `ui-viewport-1440p.toml`, expanded `ui-padnav.toml`, fixed `resetPos`, formatted slider floor `"1"`, removed dead `zones()`/`blizzardRow`, updated all 8 wiki pages & `construction.md` |

## Live vote card and History tab brief (rotation-counter change, tasks 6.1/6.2)

The brief below governs the surfaces built for this change; the `votecard.ui` prototype row above has been redrawn to match it (task 6.6). Sources: the change design D10/D11, `hoardmark-ui-shell`, `hoardmark-roll-history` and the tier-tooltip requirement of `hoardmark-draw`. Engine data reaches the card as frozen roster rows plus vote updates; History reads stored records only. Neither surface reaches into engine tables.

**Live vote card** (`HoardmarkVoteCard`, `votecard*.lua` + `voterrows.lua`): one FlareUI dark chamfered bronze overlay (`#0D0A08` at `0.95`), `560` wide, movable by body drag, anchored top-right by default and growing downward, persisted placement. Header: `56x56` rarity-bordered socket (gold rim on hover/focus, item tooltip), name box (bracket-less quality-coloured name up to two lines; second line is the Master Looter's quoted note, then `You voted <Tier>`, then `<winner> wins <Tier>` or `No votes.`), and one row of four `28x28` tier buttons (Need ticket-in-ring, Greed coin, Roll dice, Pass cross; checkmark when chosen; disabled and pending tiers dimmed but focusable, tooltip and `PAD1` naming the failed requirement, tooltips opening clear of the card). Below: one `24`-high countdown capsule (seconds + bar + spark, urgent red at `<= 10s`). Voters table: header row plus a non-selectable scroll list (row `22`, spacing `4`) with columns Name (flex, one line, ellipsis), Vote (`48`, tier name, `—`, or `Leaver`), Available (`56`, open gated tiers), Need (`40`, frozen counter), Specs (`100`) and Profs (`88`); unknown spec/profession cells read `?`; row tooltip shows full spec line, professions with ranks, and `Need counter: N`, identically on hover and controller focus. Rows arrive frozen (best tier, lowest counter, name) and never move; votes rebind cells in place and no winner shows before the lock; while the roster is still arriving the header, tiers and timer stay usable over a `Loading voters...` line instead of a partial table. Footer: `Voters` collapse plate with chevron (table and Rows hide; header, tiers and timer stay usable), `Rows` slider over the choices `3, 5, 8, 12, 20, 40`, and a mouse grip; visible rows default to the roster size clamped `3..10`, snap to the choices, clamp to `60%` of screen height, and persist with placement and collapse state across reload. Combat: the card dims to `0.25`, tiers, grip, slider, drag, resize and collapse lock, plain lifecycle hide still works. Gamepad order: Need, Greed, Roll, Pass, `Voters`, table rows (D-pad scrolls), `Rows`; focus chrome and hints appear only in Gamepad UI, and `PAD2`/`Escape` releases focus without hiding the card. Frame paths for later simulator scenarios: `HoardmarkVoteCard.content.{need,greed,roll,pass,status,timerText,bar,voters,votersToggle,rowsSlider,grip,loading,tableHeader}` plus `HoardmarkVoteCard.{votersToggle,rowsSlider,grip,loading}`.

**History tab** (`history_view.lua`, rail entry in `toolwindow.lua` under Ledger after Standings, header `Roll History`, visible to every member): two dark bronze panes split at `0.45` with the left pane at least `300` wide at the `1100x540` minimum. Left: selectable newest-first list (row `22`) with seal time, bracket-less quality item name, and `Winner — Tier` (voided rolls gain a `Voided` mark in the bad colour), bronze hover pill and persistent selection like Standings; empty state reads `No rolls yet.` with no detail shown. Right: selected roll's `56` socket and bracket-less quality name header, `Voided` mark when applicable, the result line stating why the winner won, and a non-selectable frozen voters table (Vote `48`, Need `40` pre-roll counter, Specs `90`, Profs `80`, Name takes the rest; `?` for facts frozen unknown; row tooltip shows the full spec and professions lines). The tab opens the paged fetch for missing rolls (engine-paced, deferred during a draw); combat dims with the tool window and allows inspection only. Gamepad: `LT`/`RT` reach the tab, D-pad walks the left list and updates the detail, the right pane is tooltip-only.

## Harden pass

- **Distill**: one outer Heavy Bronze shell (`HoardmarkTool`), dark chamfered bronze overlays for peripheral prompts (`HoardmarkVoteCard`, `HoardmarkRecovery`), zero nested Heavy Bronze frames.
- **Clarify**: refusals name exact causes; disabled and pending vote tiers remain `PadNav`-focusable to explain missing requirements via unified tooltips and `PAD1` notices.
- **Combat & edge states**: entering combat fades non-combat surfaces cleanly to `0.25` alpha (`UIStyle.Watch`), pauses `PadNav`, blurs focused text fields, cancels active drags, and gates mutations through `UIStyle.Locked()` while plain `Hide()` stays safe.

---

**Previous**: [Verification](Verification) · **Back to**: [Home](Home)
