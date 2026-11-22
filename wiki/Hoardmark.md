---
okf_version: "0.2"
type: InterfaceBrief
title: Hoardmark Interface Brief
description: ui-craft Phase 1-5 specification for Hoardmark's Track B Blizzard-shell windows.
tags: [hoardmark, ui-craft, brief, track-b]
status: stable
---

# Hoardmark Interface Brief

Two primary surfaces, built on the hybrid **Forever Design System** (`style.lua`, `motion.lua`, `palette.lua`, `layout.lua`, `widgets.lua`, `widgets_more.lua`, `focus.lua`, `legend.lua`, `scrolllist.lua` + `media/*.tga` textures): the **Track B Blizzard-shell Master Looter window** (`PortraitFrameTemplateNoCloseButton` + external `LargeSideTabButtonTemplate` rail + `InsetFrameTemplate` wells) and the **native loot-roll vote strip** (`DefaultDialogPanelTemplate` with Blizzard's `LootToast` art and a `2x2` tier icon grid). Every surface rests at `0.92` alpha (`UIStyle.Rest`), eases on `UIStyle.Tween`, dims cleanly to `0.25` in combat (`UIStyle.Watch`), locks mutations via `UIStyle.Locked()`, and tracks 4 realm-clock circadian palettes (`dawn`, `day`, `dusk`, `night`) — tinting light/borders on Track B without mutating marble/rock textures.

## Job

The Master Looter stages, runs, and awards loot with session Item Points and weighted ticket fairness; every raider casts one private vote per item with mouse or controller (`thumbstick` / `D-pad` + `PAD1`), keyboard reserved exclusively for typed text fields.

## Player and moment

| Who | Where in play | Hands |
| --- | --- | --- |
| Master Looter | Between pulls, at a boss corpse, or at night's end for standings and export | Mouse or controller complete (`UIStyle.CreateTextField` captures keyboard only for typed note/reason/envelope text) |
| Every raider | Peripheral top-right (`TOPRIGHT, -102, -172`) while stage remains clear; dimly muted (`0.25`) if pulled into combat | Controller grid walk + `PAD1` (`Need`, `Greed` over `Roll`, `Pass`) or mouse click on an icon |
| Non-addon member | Reads plain chat lines | No windows |

## Mode and direction

| Surface | Mode | Geometry | Material | Signature move |
| --- | --- | --- | --- | --- |
| Tool window | Track B Blizzard Shell (`780x520u`, resizes upward only, never below `780x520u`) | Edge-anchored (`LEFT, 32, 0`), `PortraitFrameTemplateNoCloseButton`, external `LargeSideTabButtonTemplate` rail, `120ms` `ShowPage` cross-fades | Rock/Marble `InsetFrameTemplate` wells (`SetPortraitAtlasRaw`, `PanelDragBarTemplate`, `PanelResizeButtonTemplate`, palette light/focus tinting only) | Resting `0.92` alpha, `0.25` combat mute, split `WowScrollBoxList` + right-pane sockets/inspectors, live `UIStyle.CreateLegend` |
| Vote strip | Prompt: native loot-roll strip (`340x108u` plus a docked `72u` Tickets tab sharing the strip's own right border), no title bar and no close control, `0.92` resting presence and `0.25` muted in combat | Top-right (`TOPRIGHT, -102, -172`), `UISpecialFrames` for Escape, moved by dragging its body or `PADBACK` Move mode, one legend plate below the strip for controller or focus only | Blizzard `LootToast` clean-patch background and nine-slice border on a `DefaultDialogPanelTemplate` frame, opaque plates for the name inset, countdown capsule, and legend, seamless unsnapped borders with the background reaching under every border line, three native `lootroll-*` icons plus the ticket-in-ring at one footprint | Checkmark on the chosen tier, `300ms` casting-bar countdown with spark tip, open and close cues |
| Beacon | Minimap-chrome orb | Movable screen beacon (`HoardmarkBeacon`) | `UI-HUD-Minimap-Frame-Cycle` (with `ring.tga` fallback) + circular masked `icon.tga` + single `300ms` `glow.tga` swell | Non-looping alert pulse when collapsed draw opens; live `onHot` tooltip parity |
| Recovery prompt | Track B Blizzard shell (`380x204u`, `DIALOG`) | Top-left peripheral prompt (`TOPLEFT, 32, -140`) on `DefaultPanelTemplate` + `InsetFrameTemplate`; the tool window hides first so exactly one title, legend, and close control are ever visible | Native bronze frame + marble inset (`Rest 0.92`, `Combat 0.25`) + translucent footer `legend` | One-press `Recover` / `Not Now` after reload or host transfer |

Combat mute: open windows stay weakly readable at `0.25` alpha via `UIStyle.Watch(frame, false)` while releasing controller capture and locking edits/moves/slashes via `UIStyle.Locked()`.

## Content and ranges

| Content | Minimum | Typical | Maximum |
| --- | --- | --- | --- |
| Item name | `Ring` | `Ashkandi, Greatsword of the Brotherhood` | `Thunderfury, Blessed Blade of the Windseeker` |
| Player name with realm | `Al-Realm` | `Meyverick-Stormrage` | `Thrall Stormrage-AeriePeak` |
| Standings rows | 1 | 25 | 40 (more than 99 tracked, present subset shown) |
| Queue items | 0 | 4 | 12 |
| Log entries | 0 | 60 | 200 (live window) |
| IP / Tickets | 0 / 100 | 50 / 50 | 99999 / 1 |
| Seal Price | 0 | 25 | 100 |
| Note | 0 | 20 | 42 characters |
| Reason | 1 | 20 | 80 characters |
| Timer | 0s | 60s | 60s |

## Vote creation (tab 1)

Dual `InsetFrameTemplate` split panes inside the `PortraitFrameTemplateNoCloseButton` shell: left pane stacks virtualized `WowScrollBoxList` + `MinimalScrollBar` loot-window rows, `Roll queue (N queued)` rows, and `Clear Queue`; right pane renders the rarity-bordered item socket (`loottab-set-itemborder-*` + item icon + badge, no pre-draw cost), 3x3 `Class:Spec` chips ordered by `CLASS_SORT_ORDER` with `groupfinder-icon-class-*` icons and Profession toggle pills (`CreateButton` + `Mark` selection band + `[x]` indicator), `-- keyboard-task` 42-character note field, and `Queue Roll` / `Start` / `Start Queue (N)` controls; the Start button widens with the label so the count always fits (never narrower than its resting width, capped at 220 units). Loot rows, queue rows, and the socket card show each item's name without chat-link brackets in its quality colour (the same quality as the socket border, kept through realm-light and input-mode repaints), and a name too long for its row ends in `...`.

## Item config editor (tab 2)

Dual `InsetFrameTemplate` split panes: left pane holds the `WowScrollBoxList` item template catalog (`* ` saved indicator, rarity socket icon, `N Saved` count, no cost cell); right pane shows the selected item's rarity header card, spec and profession chips, 42-character Loot Note, and `Save` and `Forget` actions. Catalog rows and the header card show item names without chat-link brackets in their quality colour.

## IP standings (tab 3)

Host-adaptive Track B split layout: left `InsetFrameTemplate` pane shows the sortable `WowScrollBoxList` (`Raider`, `iLvl`, `IP`, `Tickets` with truncation, `N Active`, and `Session started HH:MM` in the header); right `InsetFrameTemplate` pane renders the **Standings Inspector** (`Focus` readout, `-IP`, `+IP`, `Step` `1..10000`, `New session`, and `Import`/`Export` entry). Arming any change swaps the right workspace inline to confirmation (`Amount` `1..50000` for adjustments, 3 preset pills `Correction`, `Loot received`, `Import baseline`, `-- keyboard-task` 1..80 char `CreateTextField`, `Apply`, `Cancel`) without leaving Standings. Non-host peers collapse cleanly to a full-width 1-pane read-only table.

## Logs (tab 4)

Full-width `InsetFrameTemplate` read-only newest-first `WowScrollBoxList` feed (200-entry window), `N Entries`, `PAD3` filter cycling (`All / Awards / Adjust / Sessions`), category accent marks, single-line truncation with `onHot` detail tooltips, and Live / Archive toggle.

## Settings (tab 5)

Full-width `InsetFrameTemplate` calibration via `UIStyle.CreateValueRow`: **Realm Palette Pin** (`Auto / Dawn / Day / Dusk / Night` via `UIStyle.SetPalettePin` transitioning cleanly over `1.2s`), **HUD Scale** (`70%..150%` via `UIStyle.SetUserScale`, `150%` controller default / `9px` physical floor), **TV Safe Margin** (`0% / 3.5% / 5%`), **Reduced Motion**, **Audio Cues**, and **Reset Window Placements** (`UIStyle.ResetPlacement`). Option stepper rows rest as brown parchment bands and hover as blue washes, identical to list rows; stepper arrows, values, wheel, and D-pad behavior stay unchanged.

## Inline Envelope sub-page (`envelope`)

Opened inline inside the full-width `InsetFrameTemplate` Tool Window over `120ms` `ShowPage` cross-fade (`PushBack` returns to Standings): `Session` / `Archive` envelope switcher, responsive multiline export/paste `UIStyle.CreateTextField`, character count, controller `CopyToClipboard` button, and strict all-or-nothing import validation/feedback.

## Vote strip

The vote strip (`HoardmarkVoteCard`) is a prompt in the native loot-roll look, from the mockup `references/mockups/loot_roll`: a `56u` rarity-socket item icon with the item tooltip, its art inside the quality border's frame on every side (the border's transparent padding hangs outside the socket, as in every socket of the tool window), a recessed name inset holding the item name without chat-link brackets (quality coloured, centred in the inset while the line beneath it is empty and moved to the top once it has text) and a second line that shows the quoted Master Looter note while the vote is open, then "Sending <tier>..." until acknowledged, then "You voted <tier>", then the sealed result (`<winner> wins <tier>` with the price or `No votes.`), a `2x2` grid of `28u` tier icons (`Need`, `Greed` over `Roll`, `Pass`), a countdown capsule (`314x24` inset with the remaining seconds at its left and the `UIStyle.CreateBar` casting-bar countdown filling the rest), and a Tickets tab docked onto the strip's own right border (top, right, and bottom sides only, its edges meeting the strip's border as a clean T, and no inner plate) with the viewer's own current Need tickets in large header text over a smaller gold `Tickets`, one block centred on the part of the tab beyond the strip's border, stepping down in size only when a number would not fit with a margin on both sides. Every border and background piece of the strip, tab, and legend plate renders without pixel snapping and each background reaches under its border line, so no seam or band of world shows inside the frame. Tier icons carry no text: `Need` (the Darkmoon ticket masked to a disc inside the beacon ring), `Greed` (coin), `Roll` (dice) and `Pass` (red circle) share one `28u` footprint; `Greed`, `Roll` and `Pass` use the native `lootroll-toast-icon-*` art with no mask or ring; the tooltip names the tier and its rule and, when a tier is dimmed, each failed test (class, profession, recipe, collectible, or "could not check"). The chosen tier shows the native checkmark and the others dim. The frame art is untinted; the countdown capsule and the small legend plate below the strip are native-art plates so text holds `7:1` over any world, and the legend shows only while the controller is the active input or the strip holds focus.

The layout prototype `ui/votecard.ui` declares the same structure with plain frames and insets; the compiler cannot draw the `LootToast` art, so the prototype shows layout only.

## Beacon and recovery prompt

Floating Minimap-chrome Beacon (`HoardmarkBeacon`) using `UI-HUD-Minimap-Frame-Cycle` (falling back to `ring.tga`), hover/60ms tactile press feedback, single `300ms` non-looping glow swell, `0.25` combat mute, drag positioning, and live `frame.onHot` tooltip showing next press (`/hoardmark`). Recovery Prompt (`HoardmarkRecovery`) opens top-left in `DIALOG` strata via Track B `UIStyle.CreateWindow` (`DefaultPanelTemplate` + `InsetFrameTemplate`) with one-press `Recover` and `Not Now`.

## States

| State | What the player sees | What the player can do |
| --- | --- | --- |
| First use or empty | Empty hints on queue, templates, logs; standings at 0 IP (100 Tickets) | Stage an item, open Config, calibrate HUD in Settings |
| Tier icons | Additive highlight on hover or focus, checkmark on the chosen tier, dimming on the rest | `PAD1` or click to declare; focus any icon, enabled or not, to read its tooltip |
| Locked | Result line naming winner and price (or free) while the draw auto-seals and logs | Read chat announce and Logs |
| Error | Named cause on import, refusal text on adjust | Fix input, retry |
| Combat | Windows mute cleanly to `0.25` alpha; countdown freezes; flagged member named | Continue fighting freely; `/hoardmark resume <reason>` after 30s (Master Looter) |
| Trial account | Read-only standings and chat lines | Read |
| Controller focus | Marked control, dynamic footer legend (`Click / Step in`, `D-pad / Stick`, `PAD3`, `PAD4`, `PADBACK`) | Controller completes every non-text task |

## Focus map

| Surface | Zones in order | Default focus | Back does |
| --- | --- | --- | --- |
| Tool window | Tab rail, active tab/sub-page content, footer actions | Active tab first control | Closes inline sub-page (`PushBack`), or releases focus / dismisses window |
| Vote strip | One `tiers` grid, two columns and two rows (`Need`, `Greed` / `Roll`, `Pass`) walked by the D-pad or stick (`>= 0.45`) | First enabled tier, else `Pass` | Releases controller focus only (`Escape` or `PAD2`); never casts a vote |

The window takes the controller only while the player steps in (`OnShow` does not steal control away from movement) and releases it on close, combat start (`PLAYER_REGEN_DISABLED`), and text field focus. Keyboard arrows drive focus from the first open with no gamepad required; closing remembers whether focus was open and reopening restores it on the saved zone and landing, so keyboard navigation never needs a reload to come back.

## Legend

| Zone | Live actions |
| --- | --- |
| Tab rail | Shoulder buttons (`LB`/`RB`) switch tab, bottom face enters content |
| Standings & Inspector | Left table + right Inspector (`-IP`/`+IP`, `Step`, inline `Amount` + 3 preset pills + `Apply`, `New session`, I/O); `PAD2` cancels pending or closes |
| Vote strip | `Left Stick` / `D-Pad` walks the tier grid, `PAD1` casts the vote (on a disabled tier it says why), `PADBACK` enters Move mode, `PAD2`/`Escape` steps out; the legend sits below the strip and shows only for controller or focus |
| Inline Envelope sub-page | `Session`/`Archive`, `Select All`, `Copy`, `Import`, right face (`PushBack`) returns to Standings |

## Boundaries

- Never covers screen centre during combat (`TOPRIGHT` + `LEFT` peripheral layout + `0.25` combat mute); never keeps controller lock in combat.
- Zero `1`-`4` custom keyboard hotkeys, hover-only tooltips, drag-only moves, or wheel-only adjustments (`check-parity.rs` clean).
- Zero literal font paths, zero flat solid-colour paint calls outside `style.lua`, zero inline hex colour escapes in UI modules.
- English text only; all copy fits real Longest Item / Realm names with zero clipping.
- ForeverDB attribution link (`https://foreverdb.net`) lives only in Settings (`settings.lua`) as a read-only preselected field, plus docs footers.
