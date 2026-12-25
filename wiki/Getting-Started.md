**[Home](Home)** / **Player Guides** / **Getting Started**

Install Hoardmark, configure display scaling, and run your first Master Loot draw on World of Warcraft: Forever.

## Install

Copy the `Hoardmark` folder into the game's `Interface/AddOns` folder. Everyone in the group runs the same four addons: **Hoardmark**, **LibCharacterFacts**, **LibPeerData** and **LibAddonComm**. Hoardmark declares the three libraries as dependencies, so a client missing one does not load Hoardmark at all — and that member then blocks every roll chain as missing the addon (see the start gate below). There is no way to join a draw without the bundle.

The addon loads on World of Warcraft: Forever only.

## Your first draw (Master Looter)

1. Make yourself Master Looter (the group's loot method must be Master Loot).
2. Type `/hoardmark` or click the **Hoardmark Beacon**. The tool window opens on **Standings** (host split view with sortable table on the left and the **Inspector** on the right).
3. Open **Settings** if you want to adjust **HUD Scale (%)** (`70%..150%`, `9px` readable text floor) or set a **TV Safe Margin** (`Off`, `Action 3.5%`, `Title 5%`).
4. Open a loot window as Master Looter: drops at or above the group loot threshold join the **Roll List** on the **Create** tab automatically (re-opening the same corpse never duplicates them) and the tab opens for verification. Build the list by hand any time: drag a bag item onto the list, or press **Add** to pick from open loot and bags. Drag rows (or use **Up**/**Down**) to reorder, hover a row and press its **x** to remove it, or **Clear** the whole list.
5. Select a row to edit the item filter that says who can use it in the right pane: class chips (and spec chips when the client lists specs), profession chips, a collectible choice, a recipe switch for recipe items, and a 42-character note. Edits apply to that row live. Every item starts from a shipped default (badge **Default**); an edited row validates as a **Customized** override, and **Forget** on the Config tab restores the default. An item with no rule is open to everyone: Need stays open and Greed is off.
6. Press **Validate & Roll (N)**. Rows you edited save as overrides (untouched defaults stay unsaved), the first roll opens for 60 seconds and the tool window collapses, and the chain advances on its own after each seal. The button reads plain **Validate & Roll** and stays disabled while the list is empty or a blocker holds the start; the **start gate** (next section) names every blocker beside the button, and `/hoardmark start` prints the same reason instead of starting.
7. The group votes publicly on the live vote card at the top-right: the item, the timer, the four tier icons, and a frozen voters table showing every roster member's available tiers, Need counter, specs, and professions. Each accepted vote appears on every card as it arrives and is final, and the rows never move. The draw locks and seals itself when the timer ends or everyone who can still vote has voted: the best tier with votes wins, inside Need the lowest counter wins (ties by the published replayable pick), a Need win adds exactly `1` to the winner's counter at the seal — uncontested wins included — and Greed and Roll change no counter. The sealed roll is recorded in the History tab on every client, the award is logged, and the next queued item opens. A member who disconnects keeps their row and is waited for until the timer; a member who leaves keeps a void row marked **Leaver** and cannot win; combat pauses the chain and restarts the interrupted item at a fresh 60 seconds once everyone is out of combat (press **Stop** while waiting, or `/hoardmark stop`, to cancel that restart).

## When a chain can start: the start gate

A roll chain starts only when two checks pass for the whole group, and nothing overrides the gate — the button, the slash command and every other control read the same verdict. Location and range never matter.

- **People:** every current member, the Master Looter included, is online, has answered within the last 120 seconds, runs the four addons, and runs the newest version heard in the group. A member who never answers reads as missing the addon, not outdated.
- **Data:** for every member and every queued item, each fact the item's rules need is known from that member's own client: their **class**, **level**, **spec** and **professions**, plus the item answers the rules use — **usable** now, **recipe** learned, and **mount**, **toy** or **heirloom** already held. An unreadable spec blocks; a known no-spec member passes on class alone. Gear and item level never block. Questions are asked while items are staged (at most 24 watched at once; the rest are asked one-shot when their item reaches the head), re-asked within strict limits only while an answer is missing, and nothing is sent when nothing is missing.

While blocked, the reason line beside **Validate & Roll** names each blocker and cause, for example:

`Offline: A. Missing addon: B. Outdated (0.2.0 < 0.4.0): C. Unreadable version: D. No answer yet: Bob (recipe, Flask of Power), Cat.`

The groups always appear in that order — **Offline**, **Missing addon**, **Outdated** (with both versions), **Unreadable version**, then **No answer yet**. In the last group a bare name means that member's presence answer has gone stale; a named fact reads like `Bob (recipe, Flask of Power)` for item questions and `Bob (spec)` for the ambient facts (class, level, spec, professions). A blocker clears on its own when the cause resolves, when the member leaves the group, or when the item leaves the queue.

**Refresh**, beside **Validate & Roll**, re-runs the checks on demand: it re-asks versions and missing facts within the same limits. Presses within 5 seconds are ignored, so tapping it changes nothing extra. You normally never need it — staging items already re-checks presence and starts gathering answers — but after a member comes back online it is the manual way to re-run the checks without restarting anything.

The people check runs once, when the chain starts. Each later draw waits only for its own item's facts from members who are still connected; a member lost mid-chain falls under the draw's lock rule instead of blocking the chain again. Combat auto-resume likewise restarts the interrupted item on its data check alone, without a fresh people check. A new Master Looter asks versions and waits for facts the same way before authorizing any draw.

## Your first vote (everyone else)

A dark chamfered bronze live vote card appears at the top-right when the Master Looter starts a draw: the item socket and name, one row of four tier icons (Need ticket-in-ring, Greed coin, Roll dice, Pass cross), a countdown capsule, and below them a voters table with one frozen row per member who was present at the start — name, current vote, available tiers, Need counter, specs, and professions. Click a tier icon to vote. Your declaration goes to the Master Looter, who checks it against the facts your client reported; an accepted vote is broadcast publicly, appears on every card, and is final, while a refusal comes back privately with its reason and leaves you free to vote again. Hover or focus any icon for its name and, when it is dimmed, the test you failed. On a controller, step into the card and walk the tier row with the D-pad (`PadNav` shows top-left glyph hints in Gamepad UI), then the **Voters** plate, the table rows, and the **Rows** slider; press `PAD1` to vote (or read a disabled tier's reason). `PAD2` or `Escape` only releases focus while the card stays up. Seals are automatic and final, and no winner shows before the lock.

| Tier | Meaning |
| --- | --- |
| Need | The gated tier for players the item's rules let Need it and who can use it now where its kind requires it. The lowest Need counter among Need voters wins (ties by the published replayable pick); the winner's counter rises by `1` at the seal, contested or not. |
| Greed | A gated tier for players the item's rules let Greed it — class and either spec where listed, never usable-now. Random pick among Greed voters; free. Ranked below any Need. |
| Roll | A free random pick open to every roster member. Ranked below Greed. |
| Pass | You give the item up. |

Who may pick Need or Greed depends on the kind of item, judged on your own client's facts. For gear and class tokens, Need asks for your class (and the item's own class restriction), usable-now, and your active spec where the item lists specs, while Greed asks for your class and either spec and never usable-now — so a piece above your level stays open to Greed. For a recipe, Need also asks for the profession's skill and your character level to learn it now, while Greed only asks that you hold the profession and have not learned it. For a mount, toy, or heirloom, both tiers ask that you do not own it yet, and Need also asks usable-now. Gear and material tests are otherwise your class (and spec) or a profession you hold. Hoardmark never compares the item with anything you wear or carry. A player with no spec yet qualifies on class alone; a spec that cannot be read yet stays in the checking state instead. A dimmed Need or Greed names the test you failed on hover or focus. Roll and Pass are always open to roster members. The full per-kind rules live in [Playing a Draw](Playing-a-Draw#who-may-vote-what).

A Need or Greed option that is dimmed with "Checking whether you can use this..." is still being checked, usually because the game has not loaded the item yet. It clears on its own within a moment; Roll and Pass are open meanwhile. If it never clears, the tooltip changes to "Could not check ..." when the draw ends.

## Where next

**Previous**: [Home](Home) · **Next**: [How Hoardmark Works](How-Hoardmark-Works)
