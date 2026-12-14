**[Home](Home)** / **Player Guides** / **How Hoardmark Works**

A plain-English guide to Hoardmark's raid loot flow, private voting, **Item Points (`IP`)**, **Need tickets**, and **seal-time cost** — with a step-by-step boss drop example.

> [!TIP]
> Want the full formal specification, exact rounding equations, and wire protocol? Read the [Protocol Whitepaper](Protocol-Whitepaper).

## Contents

* [The Core Idea](#the-core-idea)
* [The Raid Loot Flow](#the-raid-loot-flow)
* [The Four Voting Tiers](#the-four-voting-tiers)
* [How Tickets Work](#how-tickets-work)
* [How Cost Works](#how-cost-works)
* [Full Boss Drop Example](#full-boss-drop-example)
* [Quick FAQ](#quick-faq)

## The Core Idea

Hoardmark keeps raid loot fair across a raid night without spreadsheets or bidding wars:

* Everyone starts the session at **`0 IP`** (Item Points) with **`100` Need tickets**.
* When you win a **contested Need** item, you gain **`IP`** (from `0` up to `100`).
* More `IP` means **fewer Need tickets** in the next draw — so players who have not won yet automatically get better odds.
* You **never** drop below `1` ticket, so nobody is ever locked out.
* **Uncontested Need**, **empty gear slots**, **Greed**, and **Roll** are always **free (`0 IP`)**.

## The Raid Loot Flow

```mermaid
flowchart LR
    Boss([1. Boss Dies]) --> Open[2. ML Opens Corpse -> Drops Auto-List]
    Open --> Check[3. ML Reviews & Presses Validate & Roll]
    Check --> Vote[4. Raid Votes Privately for 60s]
    Vote --> Draw[5. Ticket Draw Picks Winner & Charges IP]
    Draw --> Next{More Items?}
    Next -->|Yes| Vote
    Next -->|No| Done([6. ML Hands Out Loot: 1-Click Assign or Trade])
```

1. **Boss drops line up automatically**: When the Master Looter opens the corpse, eligible loot auto-populates the **Roll List** in Hoardmark's **Create** tab. Nothing starts rolling until the Master Looter verifies the list.
2. **Quick review**: The Master Looter can reorder items, remove unwanted drops, drag in forgotten bag items, or tweak who can roll on an item, then press **Validate & Roll**.
3. **Private 60-second vote**: A compact vote card appears for every raider. Votes go privately to the Master Looter — nobody can see what anyone else picked until the draw locks.
4. **Automatic lock & draw**: The draw ends when the 60-second timer finishes or once everyone online has voted (after a short 3-second settle window). Offline raiders do not stall the roll, and if combat starts mid-vote, Hoardmark pauses and restarts that item at a fresh 60 seconds once combat clears.
5. **Winner & instant IP update**: Hoardmark announces the winner in chat, updates their `IP` immediately (so their tickets update *before* the next item in the queue opens), and starts the next queued item.
6. **1-click handoff**: Won items sit on the Master Looter's compact **Pending Handoffs** card. While the corpse is open, one click on **Assign** hands the item straight to the winner; if the Master Looter already looted items to bags, trading the winner enables one-click **Slot** and clears the row automatically when the trade completes.

## The Four Voting Tiers

Higher tiers always beat lower tiers, no matter how many tickets anyone holds:

| Priority | Tier | Who Can Pick It | How Winner Is Picked | IP Cost |
| :--- | :--- | :--- | :--- | :--- |
| **1st (highest)** | **Need** | Players who can actually use the item right now (or everyone if no filter is set) | Weighted draw using each voter's **Need tickets** | `0` to `100 IP` (priced at seal) |
| **2nd** | **Greed** | Players who pass the item's class/profession filter (hidden if item is unrestricted) | Flat equal roll (`1` ticket each) | **Free (`0 IP`)** |
| **3rd** | **Roll** | Everyone | Flat equal roll (`1` ticket each) | **Free (`0 IP`)** |
| **—** | **Pass** | Everyone | Never wins | **Free (`0 IP`)** |

> [!NOTE]
> If a tier button is greyed out, hover over it (or focus it with your controller) to see the exact requirement you missed — such as class, profession, recipe skill, or already owning the collectible.

## How Tickets Work

Only **Need** uses tickets. Your ticket count comes from your current `IP` balance before the draw starts:

$$\text{Tickets} = \max\left(1,\ \left\lfloor \frac{5000}{\text{IP} + 50} \right\rfloor\right)$$

The easy rule of thumb: **every `50 IP` you earn roughly halves your Need tickets.**

| Your Current `IP` | Your Need Tickets | Relative Share vs a `0 IP` Raider |
| :--- | :--- | :--- |
| `0 IP` | **100** | `1.00x` (fresh start) |
| `25 IP` | **66** | `0.66x` |
| `50 IP` | **50** | `0.50x` (half) |
| `100 IP` | **33** | `0.33x` (one third) |
| `150 IP` | **25** | `0.25x` (one quarter) |
| `300 IP` | **14** | `0.14x` |
| `5000+ IP` | **1** | Floor of `1` ticket (never zero) |

**How the ticket draw picks a winner:** Imagine putting every Need voter's tickets into one raffle hat and drawing a single ticket number at random. Someone with `100` tickets has twice as many slips in the hat as someone with `50` tickets. After the draw, Hoardmark publishes the winning ticket number and everyone's ticket counts so every player's addon automatically verifies the result.

## How Cost Works

No item has a fixed price beforehand. When someone wins a **Need** draw, Hoardmark calculates the cost (`0` to `100 IP`) from two common-sense questions:

1. **How contested was it?** (Competition)
   * If **only you** pressed Need, nobody else wanted it -> **`0 IP` (free)**.
   * If **everyone** who could use it pressed Need -> **100% competition**.
   * In between -> scales linearly by how many eligible players pressed Need.
2. **How big an upgrade is it for the winner?** (Replacement)
   * Hoardmark checks the best usable piece you already own (equipped or in your bags, not bank) for that gear slot.
   * **Empty slot** (or fewer than 2 items for paired slots like Rings, Trinkets, or Dual-Wield 1H weapons) -> **`0 IP` (free)**.
   * **Big upgrade** (e.g., replacing an ilvl `40` piece with an ilvl `80` drop) -> you only pay **half** (`40 / 80 = 50%`) of the competition price.
   * **Sidegrade** (replacing an ilvl `80` piece with another ilvl `80` piece) -> you pay **100%** of the competition price.
   * **Non-gear items** (mounts, tokens, recipes) -> no gear slot to replace, so replacement is `100%` (price depends purely on competition).

In one line:

$$\text{Cost} \approx 100 \times \underbrace{\frac{\text{Need voters} - 1}{\text{Eligible raiders} - 1}}_{\text{Competition}} \times \underbrace{\frac{\text{Your current slot ilvl}}{\text{Drop ilvl}}}_{\text{Replacement}}$$

| Situation | Example Numbers | Cost Charged |
| :--- | :--- | :--- |
| Uncontested Need | Only `1` player pressed Need | **`0 IP`** (`free need`) |
| Empty slot / 1st ring or trinket | `4` of `4` pressed Need, winner owns `0` in slot | **`0 IP`** (`free need`) |
| Contested big upgrade | `4` of `4` pressed Need, winner upgrades ilvl `40` -> `80` | **`50 IP`** |
| Contested sidegrade | `4` of `4` pressed Need, winner swaps ilvl `80` -> `80` | **`100 IP`** |
| Non-gear drop (mount / token) | `3` of `20` eligible pressed Need | **`11 IP`** |
| Any Greed or Roll win | Any competition or gear | **`0 IP`** (`free greed` / `free roll`) |

## Full Boss Drop Example

A boss drops **two ilvl `80` epics** for a group of four fresh raiders (`Alice`, `Bob`, `Cara`, and `Dan`, all starting at `0 IP` = `100` tickets).

### Drop 1: Epic Chest (`ilvl 80`)

* **Eligible**: all `4` raiders.
* **Votes**: `Alice` (wears ilvl `60` chest), `Bob` (wears ilvl `76` chest), and `Cara` (wears ilvl `40` chest) press **Need**. `Dan` presses **Pass**.
* **Ticket hat (`300` total tickets)**:
  * `Alice`: tickets `1..100` (`33.3%` chance)
  * `Bob`: tickets `101..200` (`33.3%` chance)
  * `Cara`: tickets `201..300` (`33.3%` chance)
* **Draw**: Hoardmark rolls ticket `#142` -> **`Bob` wins!**
* **Cost for Bob**:
  * Competition: `(3 - 1) / (4 - 1) = 2 / 3` (`66.7%`).
  * Replacement: Bob already wears an ilvl `76` chest (`76 / 80 = 95%` — small upgrade).
  * `100 × (2 / 3) × (76 / 80)` -> **`63 IP`** charged to Bob immediately.
  * *(Notice: if `Cara` had won instead with her ilvl `40` chest, she would only have paid **`33 IP`** because it was a much bigger upgrade!)*
* **Handoff**: `[Epic Chest] -> Bob` appears on the Master Looter's **Pending Handoffs** card. One click on **Assign** hands it straight from the corpse to Bob.

### Drop 2: Epic Ring (`ilvl 80`, opens right after Drop 1)

Because Bob's `+63 IP` charged the moment Drop 1 sealed, his ticket weight is **already updated**:

* **Updated tickets**:
  * `Alice` (`0 IP`): **`100` tickets**
  * `Bob` (`63 IP`): `floor(5000 / (63 + 50))` = **`44` tickets**
  * `Cara` (`0 IP`): **`100` tickets**
* **Votes**: `Alice`, `Bob`, and `Cara` all press **Need** (`3` of `3` eligible).
* **Ticket hat (`244` total tickets)**:
  * `Alice`: tickets `1..100` (**`41.0%`** chance)
  * `Bob`: tickets `101..144` (**`18.0%`** chance)
  * `Cara`: tickets `145..244` (**`41.0%`** chance)
* **Draw**: Hoardmark rolls ticket `#58` -> **`Alice` wins!**
* **Cost for Alice**: Rings are a paired slot, and Alice only owns one ring so far (empty second ring slot -> owned level `0`).
  * Cost = **`0 IP`** (`free need`)! Alice gets her ring, keeps `100` tickets, and the Master Looter clicks **Assign** to deliver it.

## Quick FAQ

* **Can I game the price by banking my gear before a boss?** No — Hoardmark scans your equipped slots *and* your bags (and skips the bank), and freezes your owned level at draw start. If your gear cannot be read, Hoardmark prices it as a full sidegrade (never free).
* **What if the Master Looter makes a mistake or the item cannot be traded?** In **Pending Handoffs**, clicking **Void** removes the handoff and refunds the winner's `IP` with an audit log entry.
* **Do `IP` balances reset?** Balances stay across `/reload` and relogs until the Master Looter starts a **New session** in **Standings** (which resets everyone to `0 IP` and saves a local backup first).

---

**Previous**: [Getting Started](Getting-Started) · **Next**: [Playing a Draw](Playing-a-Draw)
