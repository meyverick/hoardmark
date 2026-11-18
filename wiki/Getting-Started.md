---
okf_version: "0.2"
type: WikiPage
title: "Hoardmark: Getting Started"
tier: beginner
generated: { by: "agent:coding-agent", at: "2026-11-14T00:00:00Z" }
status: stable
---

# Getting Started

## Install

Copy the `Hoardmark` folder into the game's `Interface/AddOns` folder. Everyone in the group installs it; players without it still follow the draw through plain chat lines, they just cannot vote with the card.

The addon loads on World of Warcraft: Forever only.

## Your first draw (Master Looter)

1. Make yourself Master Looter (the group's loot method must be Master Loot).
2. Type `/hoardmark` or click the **Hoardmark Beacon**. The tool window opens on **Standings** (host split view with sortable table on the left and the **Inspector** on the right).
3. Open **Settings** if you want to pin a circadian palette (`Auto`, `Dawn`, `Day`, `Dusk`, or `Night`), adjust **HUD Scale** (`70%..150%`, `150%` controller default / `9px` floor), or set a **TV Safe Margin**.
4. Open a loot window, switch to the **Create** tab, and click a row in the loot list to socket an item.
5. Optionally tag the item: class chips limit the **Specs** tier, profession chips enable the **Profession** tier, and a 42-character note tells the group why.
6. Press **Start**, or **Queue Roll** several items and press **Start Queue**. `Start` stays locked with a named reason unless the queue is non-empty and every member is out of combat and connected.
7. The group votes on the compact upper-right vote strip. The draw seals automatically when the timer ends or everyone voted: the winner pays the item's cost in Item Points and the next queued item opens. A member leaving, disconnecting, or entering combat cancels the open draw unsealed, re-queues its item at head, and stops the queue; press **Start** again once all clear.

## Your first vote (everyone else)

A compact vote strip appears at the top-right when the Master Looter starts a draw. Click a tier icon: the dice is **Need**, your class crest is **Specs**, your profession icon is **Profession**, the coin is **Roll**, and the red circle is **Pass**; hover any icon for its name. On a controller, step in from the legend below the strip, walk the icon grid with the stick or D-pad, and press the bottom face button (`PAD1`) to vote. `PAD2` or `Escape` only releases focus while the strip stays up for mouse voting. Seals are automatic and final.

| Tier | Meaning |
| --- | --- |
| Need | You will use it. Highest priority. |
| Specs | It suits your class as tagged by the Master Looter. |
| Profession | It suits a tagged profession you hold. |
| Roll | A plain 1 to 100 roll. Free: winning costs no Item Points. |

## Where next

[Playing a Draw](Playing-a-Draw.md) covers every window and command.
