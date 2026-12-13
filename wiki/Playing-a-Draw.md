**[Home](Home)** / **Player Guides** / **Playing a Draw**

Walkthrough of the Hoardmark tool window, peripheral vote overlay, post-seal audit trail, slash commands, and controller flow.

## Contents

* [The tool window (`HoardmarkTool`)](#the-tool-window-hoardmarktool)
* [The vote overlay (`HoardmarkVoteCard`)](#the-vote-overlay-hoardmarkvotecard)
* [After the seal](#after-the-seal)
* [Commands & Controller](#commands--controller)

## The tool window (`HoardmarkTool`)

A FlareUI **Heavy Bronze** Left-Nav 3-Column shell (`940x540u` minimum, resizes upward only; left `164px` `RingIcon` nav rail, bare middle workspace over tiled stone with dark bronze split panes, bottom-right `PanelResizeButtonTemplate`, `UIPanelCloseButtonNoScripts`, `PadNav` spatial navigation). Hosts see five nav items (`Loot`: `Create`, `Config`; `Ledger`: `Standings`, `Logs`; `System`: `Settings`), everyone else sees three (`Standings`, `Logs`, `Settings`), plus an inline `Envelope` sub-page inside the same frame.

| Tab | For | What it does |
| --- | --- | --- |
| Create (host) | Staging | Scrollable loot-window rows (`WowScrollBoxList`), rarity item socket, the item filter editor (3x3 icon-backed class and profession bronze plates with `3px` gold active left bars, one control row with the `WowStyle2DropdownTemplate` spec dropdown plus Item and Recipe checks, a collectible choice, a recipe switch for recipe items, a `Default` or `Customized` badge; select class chips then narrow a class in the dropdown, which reads `Select a class` with none selected and `All Specs` with none checked, and shows only when `C_SpecializationInfo.IsSpecSelectionEnabled` lists a real spec), 42-char dark bronze note field, queue controls (row click sockets that entry for editing, `x` removes; the socketed loot or queue row keeps the horizontal bronze selection gradient plus its `3px` gold left bar until another row is picked or the socket is cleared; pointer hover and `PadNav` focus share the instant rounded gold hover pill with the `2px` gold focus ring) |
| Config (host) | Templates | Split item list (`WowScrollBoxList`, instant gold hover pills and persistent horizontal bronze selection chrome) + saved template editor (`Save`, `Forget`) |
| Standings | Everyone | Resizable split table (`Raider`, `iLvl`, `IP`, `Tickets`, plus session start) + right-hand Master Looter Inspector (1-pane wide table for peers) |
| Logs | Everyone | Responsive `WowScrollBoxList` (`200` sealed entries, `PAD3` filter cycling, Live / Archive toggle) |
| Settings | Everyone | `HUD Scale` (`70%..150%`), `TV Safe Margin`, `Reset Positions`, and `ForeverDB` attribution inside dark bronze section cards |

## The vote overlay (`HoardmarkVoteCard`)

A compact FlareUI dark chamfered bronze overlay (`#0D0A08 @ 0.95` + `thick_border.tga`, `416x114u`, no title bar and no close control, `TOPRIGHT`): a `56px` rarity-bordered item icon socket beside a dark bronze name box holding the item name (centred when there is no Master Looter note and above the quoted note when there is), a two-by-two grid of `28`-unit tier icons (**Need** Darkmoon ticket in a gold ring and **Greed** coin over **Roll** dice and **Pass** red circle), a countdown bar with seconds spanning the bottom (shifting red inside `10s`), and an integrated right **Tickets** column showing your own current Need tickets in display text over a gold `Tickets` label (no item carries a cost before seal). Drag the overlay body to place it; `PadNav` provides spatial gamepad navigation.

Declarations travel privately by addon whisper to the Master Looter (falling back once to the group channel after `5s` if no `ACK` arrives), so no other player sees votes while the draw is open. Once the host acknowledges (`ACK`), tiers lock: the chosen icon shows a checkmark and the rest dim, and the name inset's second line reads "You voted <tier>"; Need and Greed sit dimmed when you fail the item filter, with the failed test in their tooltip; Roll and Pass are always open. Clicking or pressing `PAD1` casts the vote. Chat announce lines (opening line with no cost, plus `wins`, `No award for`, `cancelled ... re-queued`) and `CLOSE` records form the audit trail.

While a Need or Greed check (or your owned-gear read for Need) is unanswered, the tier is dimmed with a "checking" tooltip and does not animate; it opens or closes immediately when the answer arrives and sends fresh `FACTS` to the host. Declaring on a pending tier is refused with the checking text. The host holds a declaration it cannot place in the roster yet, and holds a Need declaration on an equipment item while the voter's owned gear level is unknown, accepting it once a `FACTS` reply supplies the level or dropping it at lock if none arrives; an unknown winner level at seal is priced as an equal item and is never free. An all-declared draw waits for a `3`-second settle window from start before locking early, so replies in flight join the voting pool and a reloaded host never seals alone.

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

Step into `HoardmarkVoteCard` to activate `PadNav` (top-left glyph hints show in Gamepad UI), walk the two-by-two tier grid via D-pad, press `PAD1` to vote (on a disabled or pending tier it prints why), and press `PAD2` / `Escape` to release focus while the overlay stays on screen for mouse voting. Combat cancels the open draw and hides the overlay with the close cue; the ML restarts via `Start` once all clear.

---

**Previous**: [Getting Started](Getting-Started) · **Next**: [Standings and Logs](Standings-and-Logs)
