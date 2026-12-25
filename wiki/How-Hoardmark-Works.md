**[Home](Home)** / **Player Guides** / **How Hoardmark Works**

A plain-English guide to Hoardmark's raid loot flow, the **Need counter**, and the four voting tiers — with a step-by-step boss drop example.

> [!TIP]
> Want the full formal specification and wire protocol? Read the [Protocol Whitepaper](Protocol-Whitepaper). Who may vote for which tier on each kind of item is covered in [Playing a Draw](Playing-a-Draw).

## Contents

* [The Core Idea](#the-core-idea)
* [The Raid Loot Flow](#the-raid-loot-flow)
* [The Four Voting Tiers](#the-four-voting-tiers)
* [How the Need Counter Works](#how-the-need-counter-works)
* [Full Boss Drop Example](#full-boss-drop-example)
* [Quick FAQ](#quick-faq)

## The Core Idea

Hoardmark keeps raid loot fair across a raid night without spreadsheets or bidding wars. There is exactly one number per player: the **Need counter**, the count of Need items that player has won this session.

* Everyone starts at **`0`** — a first-seen player holds `0` automatically.
* When you win a **Need** item, your counter goes up by exactly **`1`** the moment the draw seals — contested or not.
* On the next Need draw, the player with the **lowest counter** among the Need voters wins. Ties are broken by a published random pick that every client can replay and verify, so nobody has to take the Master Looter's word for the result.
* **Greed** and **Roll** wins are picked at random among that tier's voters and never change anyone's counter. **Pass** never wins.
* Your counter never decays, never caps, and never resets itself. Only winning Need raises it; the Master Looter can correct it by hand (see [Standings and Logs](Standings-and-Logs)); a `Void` on a Need award refunds the single point that win charged.
* Hoardmark never compares an item with anything you wear or carry. There is no upgrade check of any kind: if the tier rules let you press Need, a weaker-looking drop is still a legal Need.

## The Raid Loot Flow

```mermaid
flowchart LR
    Boss([1. Boss Dies]) --> Open[2. ML Opens Corpse -> Drops Auto-List]
    Open --> Check[3. ML Reviews & Presses Validate & Roll]
    Check --> Vote[4. Raid Votes on the Live Card for 60s]
    Vote --> Draw[5. Lowest Counter Wins Need & Gains 1]
    Draw --> Next{More Items?}
    Next -->|Yes| Vote
    Next -->|No| Done([6. ML Hands Out Loot: 1-Click Assign or Trade])
```

1. **Boss drops line up automatically**: When the Master Looter opens the corpse, eligible loot auto-populates the **Roll List** in Hoardmark's **Create** tab. Nothing starts rolling until the Master Looter checks the list and presses **Validate & Roll**. Before the chain can start, the start gate confirms every raider is present with the addon and that the facts each queued item needs are known; it names anyone blocking the start.
2. **Quick review**: The Master Looter can reorder items, remove unwanted drops, drag in forgotten bag items, or tweak who can roll on an item, then press **Validate & Roll**.
3. **Public 60-second vote**: A live vote card appears for every raider showing the item, the timer, and the voters table — who is present, which tiers they may pick, and each vote as it arrives. Votes are public while the roll runs and a cast vote is final. Buttons you may not pick are greyed out with the reason on hover or controller focus.
4. **Lock and seal**: The draw locks when the 60-second timer finishes, or a few seconds after everyone who can still vote has voted. Someone who disconnects mid-draw keeps their row and is waited for until the timer; someone who leaves the group keeps the row too, marked **Leaver**, and their vote counts for nothing. If combat starts mid-vote, the draw pauses and restarts that item at a fresh 60 seconds once combat clears. No winner is shown before the lock.
5. **Winner and instant counter update**: The moment the draw locks it seals itself: Hoardmark announces the winner in chat, adds the Need point if the winner pressed Need, and opens the next queued item — so each draw in the queue sees the counters the previous seal left behind.
6. **1-click handoff**: Won items sit on the Master Looter's compact **Pending Handoffs** card. While the corpse is open, one click on **Assign** hands the item straight to the winner; if the Master Looter already looted items to bags, trading the winner enables one-click **Slot** and clears the row automatically when the trade completes.

## The Four Voting Tiers

The best tier with at least one vote wins: Need, then Greed, then Roll. Pass abstains.

| Priority | Tier | Who Can Pick It | How Winner Is Picked | Counter Effect |
| :--- | :--- | :--- | :--- | :--- |
| **1st (highest)** | **Need** | Players the item's rules let Need it (class and active spec where the item lists specs, usable now where the rules require it, profession and skill for recipes, not already collected for mounts, toys and heirlooms) | **Lowest Need counter** wins; ties broken by the published random pick | Winner **`+1`** at the seal |
| **2nd** | **Greed** | Players the item's rules let Greed it (class and either spec where listed; many gates Need has do not apply to Greed) | Random pick among Greed voters | **Free** |
| **3rd** | **Roll** | Everyone | Random pick among Roll voters | **Free** |
| **—** | **Pass** | Everyone | Never wins | **Free** |

> [!NOTE]
> If a tier button is greyed out, hover over it (or focus it with your controller) to see the exact requirement you missed — such as class, profession, recipe skill, or already owning the collectible. An item with no restriction at all offers Need (to players who can use it) and Roll; Greed stays closed with a reason naming Roll.

## How the Need Counter Works

Your counter is simply the number of Need items you have won since the last reset. Nothing derives from gear, item level, or how many people wanted the item.

| Your Counter | What It Means |
| :--- | :--- |
| `0` | You have not won a Need item yet this session — best possible position |
| `1` | One Need win banked |
| `2` | Two Need wins banked |
| Any number | No cap, no decay, no automatic reset — it only ever goes up by winning Need, down by a Master Looter adjustment or a `Void` refund, or back to `0` when the Master Looter resets the session |

**How a pick is verified:** when the draw locks, Hoardmark publishes the counters from before the roll, the votes, and a draw number. Every client replays the same rule — best tier, then lowest counter, then the published pick among the tied voters — and gets the same winner. If your addon disagrees with the published result, it warns you locally while still applying the host's result. Greed and Roll picks use the same published draw number over that tier's voters.

**Across a queue:** seals happen in order, so a win on the first item is already counted when the second item rolls. Winning three Need items in a row is possible only if nobody with a lower counter also presses Need on each one.

## Full Boss Drop Example

A boss drops **two epics** for a group of four raiders (`Alice`, `Bob`, `Cara`, and `Dan`), all starting at counter `0`.

### Drop 1: Epic Chest

* **Votes**: `Alice`, `Bob`, and `Cara` press **Need** (all at counter `0`). `Dan` presses **Pass**.
* **Pick**: Need is the best tier with votes, and all three Need voters are tied at `0`. The published draw number picks one of the three tied voters — say it lands on **`Bob`**.
* **Counter**: Bob's win seals immediately, so Bob goes **`0` → `1`** before the next item opens. Alice and Cara stay at `0`.
* **Handoff**: `[Epic Chest] -> Bob` appears on the Master Looter's **Pending Handoffs** card. One click on **Assign** hands it straight from the corpse to Bob.

### Drop 2: Epic Ring (opens right after Drop 1)

* **Counters now**: Alice `0`, Bob `1`, Cara `0`, Dan `0`.
* **Votes**: `Alice` and `Cara` press **Need**; `Bob` presses **Greed** (he already has his chest and will take the ring as a spare); `Dan` passes.
* **Pick**: Need beats Greed, so Bob's Greed vote cannot win this one. Alice and Cara tie at `0`; the published pick chooses **`Alice`**.
* **Counter**: Alice goes **`0` → `1`**. Cara is still at `0` — she is first in line for the next Need item anyone there can take, whatever its item level.

If Drop 2 had been a mount nobody else wanted, Alice pressing Need alone would still have won it and still paid the single point: an uncontested Need win costs the same `1` as a contested one. And if the Master Looter then handed the ring to the wrong person by mistake, **Void** on that handoff would refund Alice's point (`1` → `0`) exactly once.

## Quick FAQ

* **Can I improve my odds by banking gear or staying undergeared?** No — Hoardmark never looks at worn or carried gear. Only your counter matters, and every Need win raises it by the same `1`, whether the item was a huge upgrade, a sidegrade, or your first piece in the slot.
* **What if the Master Looter makes a mistake or the item cannot be traded?** In **Pending Handoffs**, clicking **Void** removes the handoff and refunds the winner's Need point, with an audit log entry. Voiding twice does nothing the second time.
* **A raider disconnected mid-draw. Did we lose their vote?** Their row stays on the card with its last known cells and the draw waits for them until the timer. If they reconnect while voting is still open, they get the current table with the votes cast so far and may still declare. Someone who actually leaves the group is marked **Leaver** and their vote is void.
* **Do counters reset?** They stay across `/reload` and relogs until the Master Looter runs **Reset** in Standings, which zeroes every tracked player's counter, clears the roll history, and saves a local backup first. A brand-new player always starts at `0`.
* **Where do standings live?** In the addon, on every client, kept in step by the Master Looter's broadcasts. There is no import or export: nothing to copy, paste, or lose.

---

**Previous**: [Getting Started](Getting-Started) · **Next**: [Playing a Draw](Playing-a-Draw)
