**[Home](Home)** / **Player Guides** / **Getting Started**

Install Hoardmark, configure display scaling, and run your first Master Loot draw on World of Warcraft: Forever.

## Install

Copy the `Hoardmark` folder into the game's `Interface/AddOns` folder. Everyone in the group installs it; players without it still follow the draw through plain chat lines, they just cannot vote with the card.

The addon loads on World of Warcraft: Forever only.

## Your first draw (Master Looter)

1. Make yourself Master Looter (the group's loot method must be Master Loot).
2. Type `/hoardmark` or click the **Hoardmark Beacon**. The tool window opens on **Standings** (host split view with sortable table on the left and the **Inspector** on the right).
3. Open **Settings** if you want to adjust **HUD Scale (%)** (`70%..150%`, `9px` readable text floor) or set a **TV Safe Margin** (`Off`, `Action 3.5%`, `Title 5%`).
4. Open a loot window as Master Looter: drops at or above the group loot threshold join the **Roll List** on the **Create** tab automatically (re-opening the same corpse never duplicates them) and the tab opens for verification. Build the list by hand any time: drag a bag item onto the list, or press **Add** to pick from open loot and bags. Drag rows (or use **Up**/**Down**) to reorder, hover a row and press its **x** to remove it, or **Clear** the whole list.
5. Select a row to edit the item filter that says who can use it in the right pane: class chips (and spec chips when the client lists specs), profession chips, a collectible choice, a recipe switch for recipe items, and a 42-character note. Edits apply to that row live. Every item starts from a shipped default (badge **Default**); an edited row validates as a **Customized** override, and **Forget** on the Config tab restores the default. An item with no rule is open to everyone: Need stays open and Greed is off.
6. Press **Validate & Roll (N)**. Rows you edited save as overrides (untouched defaults stay unsaved), the first roll opens for 60 seconds and the tool window collapses, and the chain advances on its own after each seal. The button reads plain **Validate & Roll** and stays disabled while the list is empty or a named all-clear reason (such as a member in combat) blocks the start.
7. The group votes privately on the compact upper-right vote strip (its docked right tab shows your own current Need tickets). The draw seals automatically when the timer ends or everyone voted: contested Need wins are priced at seal (`0` to `100 IP`) from competition and the winner's current gear for that slot (uncontested Need, empty slots, Greed, and Roll are free), the award is logged, and the next queued item opens. A member leaving or disconnecting cancels the open draw unsealed and re-queues its item at head; combat pauses the chain and restarts it at a fresh 60 seconds once everyone is out of combat (press **Stop** while waiting, or `/hoardmark stop`, to cancel that restart).

## Your first vote (everyone else)

A compact dark chamfered bronze vote overlay appears at the top-right when the Master Looter starts a draw. Click a tier icon: the ticket in the bronze ring is **Need**, the coin is **Greed**, the dice is **Roll**, and the red circle is **Pass**; hover or focus any icon for its name and, when it is dimmed, the test you failed. Your vote is sent privately to the Master Looter and locks once acknowledged. On a controller, step into the overlay, walk the two-by-two icon grid with the D-pad (`PadNav` shows top-left glyph hints in Gamepad UI), and press `PAD1` to vote (or read a disabled tier's reason). `PAD2` or `Escape` only releases focus while the overlay stays up for mouse voting. Seals are automatic and final.

| Tier | Meaning |
| --- | --- |
| Need | You can use it and enter the weighted ticket draw (`100` tickets at `0 IP`, halving every `50 IP`). Costs up to `100 IP` at seal when contested; free when uncontested or for an empty slot. |
| Greed | You can use it and want a free uniform roll. Ranked below any Need. |
| Roll | A free uniform roll open to everyone. Ranked below Greed. |
| Pass | You give the item up. |

Need and Greed open only when the item is usable by you; for a recipe, Need also asks for the skill and character level to learn it now, while Greed only asks that you hold the profession and have not learned it. For gear, Need follows what you can wear or wield right now (your level, armor and weapon skills, asked of the game itself) while Greed follows your class, so a piece for a later level stays open to Greed. Otherwise the test is your class (and spec), a profession you hold (with the skill to learn a recipe you do not know yet), or a mount, toy or heirloom you do not own yet. A dimmed Need or Greed names the test you failed on hover. Roll and Pass are always open.

A Need or Greed option that is dimmed with "Checking whether you can use this..." is still being checked, usually because the game has not loaded the item yet. It clears on its own within a moment; Roll and Pass are open meanwhile. If it never clears, the tooltip changes to "Could not check ..." when the draw ends.

## Where next

**Previous**: [Home](Home) · **Next**: [How Hoardmark Works](How-Hoardmark-Works)
