---
okf_version: "0.2"
type: WikiPage
title: "Hoardmark: Playing a Draw"
tier: practitioner
generated: { by: "agent:coding-agent", at: "2026-11-15T00:00:00Z" }
status: stable
---

# Playing a Draw

## The tool window (`HoardmarkTool`)

A Blizzard Forever **Track B** `PortraitFrameTemplateNoCloseButton` shell (`780x520u`, resizes upward only, never below `780x520u`; `InsetFrameTemplate`, external `LargeSideTabButtonTemplate` rail, `PanelDragBarTemplate`, bottom-right `PanelResizeButtonTemplate`, `UIPanelCloseButtonNoScripts`, resting `0.92` alpha). Hosts see five side tabs, everyone else sees three (`Standings`, `Logs`, `Settings`), plus an inline `120ms` cross-faded `Envelope` sub-page inside the same frame.

| Tab | For | What it does |
| --- | --- | --- |
| Create (host) | Staging | Scrollable loot-window rows (`WowScrollBoxList`), rarity item socket, the item filter editor (3x3 icon-backed class and profession pills, one control row with the spec dropdown plus Item and Recipe checks, a collectible choice, a recipe switch for recipe items, a `Default` or `Customized` badge; select class chips then narrow a class in the dropdown, which reads `Select a class` with none selected and `All Specs` with none checked, and shows only when the guard `C_SpecializationInfo.IsSpecSelectionEnabled` lists a real spec), 42-char note, queue controls (row click sockets that entry for editing, `x` removes; the socketed loot or queue row keeps the yellow selected wash plus its left-edge mark until another row is picked or the socket is cleared; keyboard arrows wash the focused row blue just like mouse hover, with the marker ring on the focused row)) |
| Config (host) | Templates | Split item list (`WowScrollBoxList`, rows rest brown and hover blue) + saved template editor (`Save`, `Forget`) |
| Standings | Everyone | Resizable split table (`Raider`, `iLvl`, `IP`, `Tickets`, plus session start) + right-hand Master Looter Inspector (1-pane wide table for peers) |
| Logs | Everyone | Responsive `WowScrollBoxList` (`200` sealed entries, `PAD3` filter cycling, Live / Archive toggle) |
| Settings | Everyone | `Realm Palette Pin`, `HUD Scale` (`150%` pad start / `9px` floor), `TV Safe Margin`, `Reduced Motion`, `Audio Cues`, `Reset Positions` (stepper rows rest brown and hover blue) |

## The vote strip (`HoardmarkVoteCard`)

A compact prompt in the native **loot-roll** look (a `DefaultDialogPanelTemplate` frame dressed with Blizzard's `LootToast` art, no title bar and no close control, `TOPRIGHT`, resting `0.92` alpha): a `56px` rarity-bordered item icon socket (with `?` fallback, the icon always inside its border) beside a name inset holding the item name, centred when there is no Master Looter note and above the quoted note when there is, a two-by-two grid of `28`-unit tier icons (**Need** Darkmoon ticket in the beacon ring and **Greed** coin over **Roll** dice and **Pass** red circle), a countdown capsule with seconds and the casting-bar countdown spanning the strip (shifting red inside `10s`), and a Tickets tab docked to the right edge showing your own current Need tickets in large text over a gold `Tickets` label (no item carries a cost before seal). The legend appears below the strip only for controller or focus. Drag the strip body (or `PADBACK` Move mode) to place it.

Declarations travel privately by addon whisper to the Master Looter (falling back once to the group channel after `5s` if no `ACK` arrives), so no other player sees votes while the draw is open. Once the host acknowledges (`ACK`), tiers lock: the chosen icon shows a checkmark and the rest dim, and the name inset's second line reads "You voted <tier>"; Need and Greed sit dimmed when you fail the item filter, with the failed test in their tooltip; Roll and Pass are always open. Clicking or pressing `PAD1` casts the vote. Chat announce lines (opening line with no cost, plus `wins`, `No award for`, `cancelled ... re-queued`) and `CLOSE` records form the audit trail.

While a Need or Greed check (or your owned-gear read for Need) is unanswered, the tier is dimmed with a "checking" tooltip and does not animate; it opens or closes through the normal eased transition when the answer arrives and sends fresh `FACTS` to the host. Declaring on a pending tier is refused with the checking text. The host holds a declaration it cannot place in the roster yet, and holds a Need declaration on an equipment item while the voter's owned gear level is unknown, accepting it once a `FACTS` reply supplies the level or dropping it at lock if none arrives; an unknown winner level at seal is priced as an equal item and is never free. An all-declared draw waits for a `3`-second settle window from start before locking early, so replies in flight join the voting pool and a reloaded host never seals alone.

## After the seal

| State | Everyone sees |
| --- | --- |
| Winner present | Result line (`<winner> wins <tier>`) and the chat announce with the charge; the strip hides as the next draw opens |
| Nobody voted | Result line (`No votes.`) and the `No award` chat line; the strip hides as the next draw opens |
| Draw cancelled | Strip hides at once; the cancel chat line names the cause and the item re-queues at head; the ML restarts via `Start` once all clear |

Each non-host client automatically replays every `CLOSE` audit record (winner from published tickets and winning ticket, Need price from counts and owned level, and Need ticket counts against its own complete standings). When anything differs, it prints one local notice (`audit mismatch on <item>: ...`) naming the discrepancy; the host's published result still applies and play is never blocked.

## Commands & Controller

| Command | Does |
| --- | --- |
| `/hoardmark` / `/hoardmark open` | Open the tool window |
| `/hoardmark start` | Start the next queued draw (locked with a named reason unless the queue is non-empty and everyone is out of combat and connected; `Start` reads in the disabled colour until an item is queued and the all-clear gate passes) |
| `/hoardmark show`, `/hoardmark hide` | Show or tuck away every window |
| `/hoardmark resume <reason>` | Master Looter: resume a stuck combat freeze after `30s` |

Step into `HoardmarkVoteCard` from its live legend (`Step in`), walk the two-by-two tier grid via `Left Stick` (`>= 0.45`) or `D-Pad`, press `PAD1` to vote (on a disabled tier it says why), `PADBACK` to Move, and `PAD2` / `Escape` to release focus while the strip stays on screen for mouse voting. Combat cancels the open draw and hides the strip; the ML restarts via `Start` once all clear.
