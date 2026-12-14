**[Home](Home)** / **Player Guides** / **Playing a Draw**

Walkthrough of the Hoardmark tool window, peripheral vote overlay, post-seal audit trail, slash commands, and controller flow.

## Contents

* [The tool window (`HoardmarkTool`)](#the-tool-window-hoardmarktool)
* [The vote overlay (`HoardmarkVoteCard`)](#the-vote-overlay-hoardmarkvotecard)
* [After the seal](#after-the-seal)
* [Commands & Controller](#commands--controller)

## The tool window (`HoardmarkTool`)

A FlareUI **Heavy Bronze** Left-Nav 3-Column shell (`1100x540u` minimum, resizes upward only; left `164px` `RingIcon` nav rail, bare middle workspace over tiled stone with dark bronze split panes, bottom-right `PanelResizeButtonTemplate`, `UIPanelCloseButtonNoScripts`, `PadNav` spatial navigation). Hosts see five nav items (`Loot`: `Create`, `Config`; `Ledger`: `Standings`, `Logs`; `System`: `Settings`), everyone else sees three (`Standings`, `Logs`, `Settings`), plus an inline `Envelope` sub-page inside the same frame.

Opening loot as Master Looter now does the staging for you: item drops at or above the group loot threshold are deduplicated per corpse (re-opening the same corpse never adds or re-prompts duplicates), their filters resolve from your saved override else the shipped default, they join the roll queue, and the tool window opens straight to `Create` out of combat for verification. A drop whose item data has not loaded yet waits and joins as soon as it arrives — nothing is ever queued blind. Loot opened while a draw is running is buffered untouched and, once the running chain finishes, moves into the roll queue and re-opens `Create` the same way. Offline raiders never block a start and never cancel a draw: they simply drop out of the voting count, and quorum recounts over the raiders still online. If combat interrupts an open draw, the draw pauses (`Draw paused for combat; will restart at 60s when combat clears`), the item returns to the front of the queue, and the roll restarts automatically at a fresh 60 seconds once everyone is out of combat — `/hoardmark stop` is the escape hatch that cancels that auto-restart.

| Tab | For | What it does |
| --- | --- | --- |
| Create (host) | Staging | One reorderable **Roll List** (`WowScrollBoxList`, position number, rarity icon, quality-coloured name) with a hover/focus-revealed bronze `x` remove per row, mouse drag or **Up**/**Down** reorder, bag drag-drop onto the list, an **Add** picker (open loot including below-threshold items, plus bags), and **Clear**; the right pane edits the selected row live (header card with `Default`/`Customized` badge, the item filter editor with 3x3 icon-backed class and profession bronze plates with `3px` gold active left bars, one control row with the `WowStyle2DropdownTemplate` spec dropdown plus Item and Recipe checks, a collectible choice, a recipe switch for recipe items, and a 42-char dark bronze note field) above the primary **Validate & Roll (N)** button (plus **Stop** while waiting on combat); the selected row keeps the horizontal bronze selection gradient plus its `3px` gold left bar, and pointer hover and `PadNav` focus share the instant rounded gold hover pill with the `2px` gold focus ring |
| Config (host) | Templates | Searchable split item list (24-unit search box filtering saved, active, and catalog items by name or Item ID — saved first; unknown numeric IDs load on demand, Shift-clicked chat links and bag drops select too; `WowScrollBoxList` with instant gold hover pills and persistent horizontal bronze selection chrome) + saved template editor (`Save`, `Forget`) |
| Standings | Everyone | Resizable split table (`Raider`, `Specs`, `Profs`, `iLvl`, `IP`, `Tickets`, plus session start) + right-hand Master Looter Inspector with its `Raider Profile` detail block (1-pane wide table for peers) |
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
| Draw cancelled | Strip hides at once; the cancel chat line names the cause and the item re-queues at head; the ML restarts via `Validate & Roll` once all clear |
| Interrupted by combat | Strip hides; the chat line reads `Draw paused for combat; will restart at 60s when combat clears`, the item waits at the head of the queue, and the roll auto-restarts at a fresh 60 seconds when combat clears (unless `Stop` cancelled the auto-restart) |

Every award to another raider also lands on the Master Looter's **ML Handoff** overlay (compact dark chamfered bronze card, `/hoardmark handoff` to toggle): one row per delivery still owed — item, winner, tier, and IP charged. The row's main button adapts to how the item can be delivered right now. While the corpse loot window is still open it reads **Assign**: one press hands the item straight from the corpse to its winner, with no second confirmation, and the row clears only once the game confirms the item actually left the corpse — a failed give, such as full bags, simply stays owed. When the corpse is closed and you are trading with the winner, the button reads **Slot** and places the item from your bags into the open trade instead. If neither path is available the button sits dimmed and its tooltip says why — for example that the winner cannot receive this item from the open corpse, or that you should open corpse loot or trade with the winner first. **Done** (you handed it over by hand) and **Void** (removes the entry and refunds the charge; unavailable while a draw is open) sit beside it. Completed trades confirm matching deliveries automatically; cancelled trades change nothing. The overlay appears whenever deliveries are pending — and re-appears by itself when you reopen a corpse that holds owed items — hides itself when the list empties, and fades in combat, where its buttons lock until the fight ends.

Each non-host client automatically replays every `CLOSE` audit record (winner from published tickets and winning ticket, Need price from counts and owned level, and Need ticket counts against its own complete standings). When anything differs, it prints one local notice (`audit mismatch on <item>: ...`) naming the discrepancy; the host's published result still applies and play is never blocked.

## Delivering the item (Master Looter)

Winning the roll is only half the job: seal-time IP charges immediately, so standings are always current for the next draw, and Hoardmark then tracks the physical hand-off. Every award won by someone else adds one pending delivery (`[Item] -> Winner`, cheapest charged IP included) to a persisted list that survives `/reload`. The fastest delivery needs no trading at all: while the corpse loot window is open and the winner is eligible to receive from it, the row's **Assign** button hands the item straight from the corpse to the winner in one press, with no confirmation prompt. The row does not clear on the press itself — it clears only when the game confirms the item left the corpse, so a failed give, such as the winner's bags being full, just stays pending and you can try again. Occasionally the Master Looter assigns a raider's corpse drop to themselves instead; that never cancels the winner's row, which stays owed so the item can still be traded to them afterwards. With the corpse closed, delivery falls back to trading as before: trade with the winner and place the item in a tradable trade slot — when the client confirms the trade completed, the matching pending delivery clears itself automatically (identical items clear in award order, and cancelled trades clear nothing). While trading with a winner who has a pending delivery, `Slot` places the matching item from your bags into the trade for you. Winning an item yourself is quieter: an item you won straight off a corpse you have not looted yet still gets a row until you take it — **Assign** it to yourself, or simply loot it through the normal loot window — while a win on an item already in your bags, or on a manually staged item, needs nothing and adds no row. Two manual escape hatches cover anything unusual, both out of combat: `Done` clears the tracking entry when you have handed the item over outside a verified trade (standings untouched), and `Void` removes the entry and refunds the winner's charged IP as a reasoned adjustment (refused while a draw is open). `/hoardmark handoff` toggles the handoff overlay; in combat it can still hide, never show, and the row buttons stay locked until the fight ends.

## Commands & Controller

| Command | Does |
| --- | --- |
| `/hoardmark` / `/hoardmark open` | Open the tool window |
| `/hoardmark start` | Start the next queued draw, the slash twin of **Validate & Roll** (locked with a named reason unless the roll list is non-empty and every online member is out of combat — offline members are excluded, never blockers; the button reads in the disabled colour until an item is queued and the all-clear gate passes) |
| `/hoardmark stop` | Cancel combat auto-resume: the waiting queue drops to stopped and nothing restarts automatically when combat clears |
| `/hoardmark handoff` | Toggle the ML Handoff overlay listing deliveries still owed (hides freely in combat; will not open during combat) |
| `/hoardmark handoff` | Toggle the handoff overlay (pending deliveries); in combat it hides but never shows |
| `/hoardmark show`, `/hoardmark hide` | Show or tuck away every window |
| `/hoardmark resume <reason>` | Master Looter: resume a stuck combat freeze after `30s` |

Step into `HoardmarkVoteCard` to activate `PadNav` (top-left glyph hints show in Gamepad UI), walk the two-by-two tier grid via D-pad, press `PAD1` to vote (on a disabled or pending tier it prints why), and press `PAD2` / `Escape` to release focus while the overlay stays on screen for mouse voting. Combat cancels the open draw and hides the overlay with the close cue; the item re-queues at the head in the waiting-for-combat state and auto-restarts at a fresh 60 seconds once all clear, unless the ML stopped the auto-resume (`/hoardmark stop`).

---

**Previous**: [How Hoardmark Works](How-Hoardmark-Works) · **Next**: [Standings and Logs](Standings-and-Logs)
