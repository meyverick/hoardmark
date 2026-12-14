**[Home](Home)** / **Architecture & Reference** / **Interface Brief**

FlareUI design-system specification for Hoardmark's Heavy Bronze tool shell, dark bronze vote overlay, recovery overlay, and minimap button.

## Contents

* [Job](#job)
* [Player and moment](#player-and-moment)
* [Mode and direction](#mode-and-direction)
* [Content and ranges](#content-and-ranges)
* [Tool window pages](#tool-window-pages)
* [Controller navigation (`PadNav`) & boundaries](#controller-navigation-padnav--boundaries)

Two primary surfaces built on the canonical 6-module **FlareUI engine** (`style.lua`, `layout.lua`, `chrome.lua`, `controls.lua`, `rows.lua`, `padnav.lua` + 10 clean-room SSAA `media/*.tga` textures): the **Heavy Bronze Left-Nav 3-Column Master Looter window** (`HoardmarkTool`, `1100x540` min) over tiled `UI-Background-Rock` with dark chamfered bronze panes (`UIStyle.Box`), and the **dark chamfered bronze vote overlay** (`HoardmarkVoteCard`, `416x114`, `#0D0A08 @ 0.95` + `thick_border.tga`) with a `2x2` native Forever tier icon grid and integrated right `Tickets` column. Every surface uses the fixed high-contrast FlareUI Bronze, Gold, and Charcoal palette, instant active-frame tactile state changes, guarded `_G.SOUNDKIT` cues, `0.25` combat opacity fade (`UIStyle.Watch`), one combat lock (`UIStyle.Locked()`), and spatial `PadNav` gamepad navigation.

## Job

The Master Looter stages, runs, and awards loot with session Item Points and weighted ticket fairness; every raider casts one private vote per item with mouse or controller (`D-pad` + `PAD1`), keyboard reserved exclusively for declared `-- keyboard-task` text fields.

## Player and moment

| Who | Where in play | Hands |
| --- | --- | --- |
| Master Looter | Between pulls, at a boss corpse, or at night's end for standings and export | Mouse or controller complete (`UIStyle.CreateTextField` captures keyboard only for typed note/reason/envelope/attribution text) |
| Every raider | Peripheral top-right (`TOPRIGHT, -102, -172`) while stage remains clear; muted (`0.25`) if pulled into combat | Controller `PadNav` grid walk + `PAD1` (`Need`, `Greed` over `Roll`, `Pass`) or mouse click on an icon |
| Non-addon member | Reads plain chat lines | No windows |

## Mode and direction

| Surface | Mode | Geometry | Material | Signature move |
| --- | --- | --- | --- | --- |
| Tool window (`HoardmarkTool`) | FlareUI Heavy Bronze Left-Nav 3-Column shell (`1100x540u` min, resizes upward only) | Edge-anchored (`LEFT, 32, 0`), circular masked `icon.tga` logo, `164px` dark bronze grouped `RingIcon` nav rail (`Loot`, `Ledger`, `System`), `bareMiddle = true` split dark bronze panes, bottom-right `PanelResizeButtonTemplate`, corner `UIPanelCloseButtonNoScripts` | `UI-Background-Rock` + `heavybronze-frame-basic` + TL/BR brackets + dark chamfered `UIStyle.Box` panes + bronze plate buttons (`common-dropdown-c-button*`) | Instant tactile state switching, `0.25` combat fade, `PadNav` spatial `2px` gold ring + top-left Gamepad UI hints |
| Vote overlay (`HoardmarkVoteCard`) | Peripheral dark chamfered bronze overlay (`416x114u`, integrated `76u` right `Tickets` column), no title bar and no close control | Top-right (`TOPRIGHT, -102, -172`), body drag positioning (`MakeMovable`), `PadNav` top-left hints in Gamepad UI only (`noAutoFocus = true`) | `UIStyle.CreateOverlay` (`#0D0A08 @ 0.95` + `thick_border.tga`), dark bronze name box & countdown capsule (`UIStyle.CreateBar` + `UIStyle.SPARK`), `1px` `bronze3` vertical divider, native `lootroll-toast-icon-*` icons + `UIStyle.RingIcon` Darkmoon ticket (`134481`) | Checkmark on chosen tier, fill-edge spark countdown shifting red inside `10s`, `hudOpen`/`hudClose` cues, `PAD2` focus release without hiding |
| Minimap button (`HoardmarkMinimapButton`) | `Minimap`-child orb (`32x32u`) | Rim orbit around `Minimap` (`DEFAULT_ANGLE = 225`, saved angle + Settings reset) + `## AddonCompartmentFunc*` callbacks | Circular masked `icon.tga` (`22x22u`) inside `UIStyle.RingIcon` (`bronze4` rest -> `goldHighlight` hover) + bounded `UI-HUD-Minimap-Frame-Cycle` collapsed indicator + `UIStyle.Flash` | Non-looping collapsed-draw flash; zero veil backing; collector-safe reparent yield; unified `onHot` tooltip |
| Recovery prompt (`HoardmarkRecovery`) | Dark chamfered bronze overlay (`380x196u`, `DIALOG`) | Top-left peripheral overlay (`TOPLEFT, 32, -140`) registered in `UISpecialFrames`; `HoardmarkTool` hides first so zero Heavy Bronze windows ever nest | `UIStyle.CreateOverlay` (`#0D0A08 @ 0.95` + `thick_border.tga`) + `UIPanelCloseButtonNoScripts` + `UIStyle.ActionRow` (`Not Now` left of primary `Recover`) | One-press `Recover` / `Not Now` after reload or host transfer |

Combat mute: open non-combat windows fade cleanly to `0.25` alpha via `UIStyle.Watch(frame, false)` while `PadNav` pauses capture and mutating controls lock via `UIStyle.Locked()`.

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

## Tool window pages

- **Create (host)**: `UIStyle.SplitPanes` (`39% / 61%`) dark bronze boxes over stone — left pane holds one full-height reorderable `Roll List (N)` `CreateScrollList` (position, 20u rarity icon, hover/focus-revealed 26x22 remove plate, drag or `Up`/`Down` reorder, bag drag-drop) over a compact `Add`/`Up`/`Down`/`Clear` toolbar; right pane holds the selected entry's rarity header card with `Default`/`Customized` badge, the live `tagpanel` (3x3 class (`groupfinder-icon-class-*`) and profession bronze-plate chips with `3px` `#FFD680` active left bar, 3-column rule row (`specDrop` `WowStyle2DropdownTemplate` + `Item check` + `Recipe check`), 42-char dark bronze `Loot Note` `CreateTextField`), lock-reason text, and `UIStyle.ActionRow` (secondary `Stop` while waiting on combat + primary `Validate & Roll (N)` fitted `150..260u`, saving only changed overrides before the chain starts).
- **Config (host)**: `UIStyle.SplitPanes` (`39% / 61%`) — left dark bronze pane holds the saved count, a 24u `UIStyle.CreateSearchBox` (`Search name or Item ID...`), and the saved/active/catalog `CreateScrollList` (with no query typed, the list is bounded to saved overrides, active items, and at most the first 100 catalog records by id — the full catalog is search-only, so opening Config never builds thousands of entries; searching filters by case-insensitive name substring or numeric id, saved overrides first and catalog matches capped at 100; a pure numeric unknown id loads on demand via `C_Item.RequestLoadItemDataByID`, Shift-clicked chat links capture while Config is open, and bag drops select); right dark bronze pane holds rarity header card, `tagpanel`, toast, and `UIStyle.ActionRow` (`Forget` + primary `Save`).
- **ML Handoff overlay (host)**: compact dark chamfered bronze `UIStyle.CreateOverlay` (`376x220`, `#0D0A08` at `0.95`, never a nested Heavy Bronze window) listing pending post-seal deliveries (20u rarity icon, bracket-less quality title, `Winner - Tier (N IP)` subtitle) with a 22u hybrid primary action — `Assign` on a live corpse slot matching an eligible winner, `Slot` while trading that winner when no live slot matches — plus `Done` and `Void` (disabled with a reason tooltip while a draw is open); auto-shows while entries are pending and again when a matching corpse reopens, auto-hides when empty or the host role is lost, fades to `0.25` in combat, persists its 9-point placement under `settings.windowSave("handoff")`, and toggles with `/hoardmark handoff`.
- **Standings (everyone)**: Host-adaptive `UIStyle.SplitPanes` (`66.5% / 33.5%`) collapsing cleanly to full-width 1-pane `UIStyle.Box` for non-host peers — left pane shows `Verify`/`Sync` (host), left-aligned `WowStyle2DropdownTemplate` sort dropdowns (`Tickets` descending default), dark bronze column header strip (`Raider`, `Specs`, `Profs`, `iLvl`, `IP`, `Tickets`) with hover/focus tooltip overlays, and sortable `CreateScrollList` whose rows show compact spec and profession cells with full unabbreviated details on hover/focus; right pane renders the **Standings Inspector** (`-IP`, `+IP`, `Step` `1..10000` `CreateSlider`, `New session`, `Import`/`Export`, and the `Raider Profile` block) swapping inline to confirmation (`Amount` `1..50000` `CreateSlider`, `Reason` 1..80 char `CreateTextField`, 3 preset plates, `Cancel` + primary `Apply`).
- **Logs (everyone)**: Single dark bronze `UIStyle.Box` pane with bronze-plate `Filter`/`Live`/`Archive` controls, `PAD3` filter cycling, and non-selectable `CreateScrollList` (`2px` category colour marks + hover/focus detail tooltips).
- **Settings (everyone)**: Two dark bronze `UIStyle.CreateSectionBox` cards (`collapsible = false`) — **Display & Scaling** (`HUD Scale (%)` `70..150` step `5`, `TV Safe Margin` `0% / 3.5% / 5%`, danger `Reset Placements`) and **Attribution** (sole read-only preselected `https://foreverdb.net` `CreateTextField`). Stale saved `palette` keys are ignored harmlessly.
- **Inline Envelope sub-page (`envelope`, host)**: Single dark bronze `UIStyle.Box` pane with `Session`/`Archive` bronze plates, multiline dark bronze `CreateTextField`, character count, feedback, `Select All`, `Last backup` (`padFocusDisabled = true`), guarded `Copy`, primary `Import`, and `Back`.

## Controller navigation (`PadNav`) & boundaries

- Spatial `PadNav` drives every surface without hand-authored zones: `D-pad` walks visible controls (`padChildren = true` exposes queue remove buttons, `padFocusDisabled = true` allows inspecting disabled vote tiers and `Last backup`), `PAD1` activates/grabs sliders (orange grab ring) or prints disabled tier reason, `PAD2` closes open `PadNav.list` popups -> cancels Standings inline confirm -> closes `envelope` sub-page -> hides `HoardmarkTool` (or releases `HoardmarkVoteCard` focus without hiding), `LT`/`RT` steps visible nav items, `PAD3` cycles Logs filter.
- `PadNav` pauses automatically in combat (`PLAYER_REGEN_DISABLED`), during modal dialogs (`UIStyle.AnyDialogShown()`), and while any declared `-- keyboard-task` `CreateTextField` holds focus.
- Zero literal font paths, zero flat solid-colour `SetColorTexture` outside `style.lua`, zero raw `|cff` escapes in UI modules, English-only copy, and `ForeverDB` attribution exclusively in Settings plus docs footers.

---

**Previous**: [Protocol Whitepaper](Protocol-Whitepaper) · **Next**: [Verification](Verification)
