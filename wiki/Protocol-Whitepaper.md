**[Home](Home)** / **Architecture & Reference** / **Protocol Whitepaper**

Formal normative specification of Hoardmark's session Item Points (`IP`), weighted Need ticket draws, seal-time pricing, private whisper declarations, peer audit replay, post-seal Master Loot delivery, wire replication (`HDM1`), and import/export envelopes (`LVR1:`).

## Contents

* [0. Scope and Conformance](#0-scope-and-conformance)
* [1. Glossary](#1-glossary)
* [2. Ledger Model](#2-ledger-model)
* [3. Seal-Time Pricing and Owned Gear](#3-seal-time-pricing-and-owned-gear)
* [4. Eligibility, Facts, and Draw Lifecycle](#4-eligibility-facts-and-draw-lifecycle)
* [5. Election and Peer Audit](#5-election-and-peer-audit)
* [6. Mutations](#6-mutations)
* [7. Post-Seal Physical Delivery](#7-post-seal-physical-delivery)
* [8. Transport, Privacy, and Wire Replication](#8-transport-privacy-and-wire-replication)
* [9. Import and Export Strings](#9-import-and-export-strings)
* [10. Determinism and Safety Properties](#10-determinism-and-safety-properties)
* [11. Reference Constants](#11-reference-constants)

## 0. Scope and Conformance

This document specifies how Hoardmark tracks session Item Points (`IP`), derives Need tickets, prices contested Need wins at seal from contention and owned gear, runs private whisper-based declarations, elects and peer-audits winners, mutates the ledger, verifies physical loot handoff, replicates over the wire, and imports or exports standings.

Conformance keywords follow RFC 2119. `MUST` means normative. `SHOULD` means recommended. `MUST NOT` means prohibited.

Normative sources are `session.lua`, `profilebind.lua`, `backups.lua`, `tickets.lua`, `cost.lua`, `slotgroups.lua`, `owned_gear.lua`, `facts_wire.lua`, `election.lua`, `draw.lua`, `drawseal.lua`, `drawhost.lua`, `audit.lua`, `peerstate.lua`, `queue.lua`, `lootintake.lua`, `mutations.lua`, `mutwire.lua`, `importexport.lua`, `filter.lua`, `filter_defaults.lua`, `eligibility.lua`, `eligibility_facts.lua`, `filter_retry.lua`, `handoff.lua`, `trade.lua`, `lootassign.lua`, and `standings_rows.lua`. Where this paper and code disagree, code governs and this paper MUST be amended.

> [!NOTE]
> Looking for a plain-English overview with a worked boss drop example? Start with [How Hoardmark Works](How-Hoardmark-Works). For runtime module architecture and UI surfaces, see [Internals](Internals), [HDM1 Schema](HDM1-Schema), and [Interface Brief](Hoardmark).

## 1. Glossary

| Term | Meaning | Normative rule |
| :--- | :--- | :--- |
| `IP` | Item Points. Non-negative session balance spent when a raider wins contested Need loot. Greed and Roll wins are free. | `IP` MUST start at `0` (`DEFAULT_IP = 0`). `IP` MUST only increase through `charge` on a priced Need award or an explicit host adjustment, and MUST only decrease through an explicit host adjustment (including `Void` handoff refunds) or `New session`. |
| `Tickets` | Need draw weight derived from a player's pre-draw `IP`. | `tickets.weight(ip)` MUST compute `max(1, floor(5000 / (max(0, ip) + 50)))` (`K = 50`, `BASE = 100`). Every claimant MUST keep at least `1` ticket. |
| `Tier N` | Need. Highest rank, value `3`. Open only to players who pass the item filter (an empty filter opens it to everyone). Weighted ticket draw; charges the seal-time price (`0..100 IP`). | `TIER_RANK[N]` MUST equal `3`. |
| `Tier G` | Greed. Rank `2`. Open only to players who pass a non-empty item filter. Uniform draw (`1` ticket per claimant): free, charges `0 IP`. | `TIER_RANK[G]` MUST equal `2`. |
| `Tier R` | Roll. Rank `1`. Open to everyone. Uniform draw (`1` ticket per claimant): free, charges `0 IP`. | `TIER_RANK[R]` MUST equal `1`. Pass (`X`) rows carry no rank and MUST never win. |
| `Filter` | The item filter: `specs` (`Class:Spec` keys), `professions` (primary names), an optional `recipe` rule `{ spell, skill }`, an optional `collect` rule (`mount`, `toy`, `heirloom`, `wear`). | An empty filter means usable by everyone: Need open, Greed off. |
| `Price` | Seal-time `IP` charge (`0..100`) computed from Need contention `C` and the winner's replacement factor `R`. | No item carries a cost before seal. `cost.price` MUST return `0` when `claimants <= 1`. |
| `effIlvl` | Effective item level after required-level fallback. | Items reporting level `<= 1` MUST use the required-level fallback table (`cost.effectiveItemLevel`). |
| `Owned level` | Winner's best usable owned effective item level for the item's slot group (second-highest for paired slots, `0` when fewer than two, `nil` for non-equipment). | Computed once at draw start from equipment slots `1..19` and bags `0..4` through `ItemLocation`, keeping pieces `C_PlayerInfo.CanUseItem` allows; bank is ignored. |
| `FACTS` | Private whisper (`voter -> host`) reporting the voter's client facts (`facts_wire.lua`) at draw start and when a pending check resolves. | Every wire message MUST stay at or under `255` bytes including prefix and draw id. |
| `DECLARE` | Private whisper (`voter -> host`) carrying `drawId`, tier, and fresh fact set; falls back once to the group channel after `5s` without `ACK`. | Votes MUST stay hidden from other peers until `CLOSE`. |
| `REQFACTS` | Host-only group broadcast carrying `drawId`, at most one per open draw after `5s` when a respondent still lacks needed facts. | Peers MUST ignore `REQFACTS` from non-hosts and MUST answer a matching open draw at most once with fresh `FACTS`. |
| `ACK` | Private whisper (`host -> voter`) acknowledging an accepted vote or naming the rejection reason. | Voter MUST set `myTier` only from `ACK` (or host local acceptance). |
| `CLOSE` | Group broadcast sealing the draw with winner, tier, audit numbers (`u`, `S`, `eligible`, `claimants`, `price`, `itemEffLevel`), and all voter rows `voter~tier~tickets~owned~flags`. | Any client MUST be able to replay the exact winner and verify Need pricing from `CLOSE`. |
| `Pending Handoff` | Persisted Master Looter delivery record created at seal after IP is charged. | Tracks physical item delivery via 1-click corpse `Assign` (`GiveMasterLoot` + `LOOT_SLOT_CLEARED`) or bag-and-trade fallback (`Slot` + `ERR_TRADE_COMPLETE`) without delaying IP accounting. |
| `epoch` | Monotonic ledger generation. Raised only by host claim or import. | Peers MUST adopt the resolved host epoch exactly, never plus one. |
| `seq` | Monotonic mutation sequence within an epoch. Every mutation MUST bump `seq` by one. | `session.bump` MUST increment `state.seq` and return `(epoch, seq)`. |
| `importEpoch` | Epoch of the last import swap. Entries before it belong to a replaced database. | Replay and adopt logic MUST ignore entries with `epoch < importEpoch`. |
| `sessionStart` | Server timestamp (`GetServerTime`) of when the current IP session began. | Set on first created row and updated on `New session` (`OP = SESSION`). |
| `VALIDATE` | Wire message publishing an award result. | Fields MUST be `drawId, epoch, seq, target, tier, charged, ipAfter, time, actor, link`. |
| `ADJUST` | Wire message publishing a signed `IP` correction. | Fields MUST be `epoch, seq, actor, target, delta, reason` plus `Name~ip` rows. |
| `OP` | Wire message publishing a whole-database operation. | Fields MUST be `epoch, seq, op, importEpoch, actor, reason, delta, sessionStart` (`op` is `SESSION` or `IMPORT`, sent on `LANE_LOGS`). |
| `LVR1:` | Hoardmark export envelope header, version `2`. | Version `1` and any version other than `2` MUST be rejected with `"unsupported version <v>"`, leaving live state untouched. |

## 2. Ledger Model

### 2.1 Rows and Persistence

State lives on the saved profile table itself (`HoardmarkDB`). Every in-memory write mutates what the client flushes on logout or reload.

`freshState` is `{ epoch = 0, seq = 0, queueSeq = 0, importEpoch = 0, partial = false, sessionStart = 0, rows = {}, templates = {}, logs = {}, backups = {} }`. Roll queue state (`queue`, `queueSchema`) and Master Looter delivery state (`pendingHandoffs`) are lazily initialized on `session.state` and persist across `/reload` without altering wire snapshots.

A profile key MUST be `guild:<guild>-<realm>-<faction>` when guilded, else `local:<player>-<faction>`, built only by `profilebind.lua`. Each character MUST remember the key it last bound in `HoardmarkChar.lastKey` and `loadSaved` MUST bind that key at once; the key MAY change only on a settled reading (non-empty realm, non-Neutral faction, non-`"Unknown"` name, plus a `15s` hold before leaving a guild key for a local key), only while no draw is open. With no remembered key and an unsettled reading, standings MUST read as loading and refuse ledger changes and draws. Binding MUST set `session.state` to that profile, fill missing fields from `freshState`, set `session.key`, raise `highestVerified` to at least `profile.epoch`, and park the queue run state in `STOPPED`.

Rows are integers: `row = { ip, seq }`. Clients MUST NOT store floats in `ip`. `session.row(name, true)` MUST create missing rows as `{ ip = 0, seq = 0 }` and stamp `sessionStart` if it is `0`. Before `newSession` or `importSwap` mutates a profile, `backups.lua` records an archive snapshot into a local 3-entry ring (`state.backups`, never replicated on the wire).

### 2.2 Tickets

`tickets.weight(ip)` MUST clamp `ip` at `0` (truncating non-integers downward) and compute:

$$\text{weight}(\text{ip}) = \max\left(1,\ \left\lfloor \frac{5000}{\max(0, \lfloor \text{ip} \rfloor) + 50} \right\rfloor\right)$$

Consequences auditors MUST verify:

* `IP = 0` yields `100` tickets; `25` yields `66`; `50` yields `50`; `100` yields `33`; `300` yields `14`.
* Each additional `50 IP` halves relative Need probability (half-life `K = 50`).
* `IP = 5000` (and any higher balance) yields `1` ticket; no player is ever locked out.
* `weight(ip)` is monotonically non-increasing across `0..10000`.
* Greed and Roll claimants always receive `1` ticket regardless of `IP`.

### 2.3 Versioning

`session.bump` MUST be the sole `seq` allocator. `setEpoch` MUST preserve `seq` monotonicity across claims; only `importSwap` MAY restart `seq` at `1`. `session.isNewer(epoch, seq)` MUST return true only when `epoch` is greater, or `epoch` is equal and `seq` is greater. `noteClaim(epoch, fromHost)` MUST count an anomaly when `epoch > local.epoch + 50` (`ANOMALY_SPAN`), raise `highestVerified` only on host claims, and return true only for host claims.

## 3. Seal-Time Pricing and Owned Gear

No item carries a staged cost. Price is computed strictly at seal for a Need win, and charged immediately at seal so subsequent draws in the same queue reflect updated ticket weights.

### 3.1 Effective Item Level

`cost.effectiveItemLevel(itemLevel, requiredLevel)` MUST return `itemLevel` when it exceeds `1`. Otherwise it MUST map required level `r`:

* `r <= 60`: `max(1, r + 5)`
* `r <= 70`: `65 + 6.5 * (r - 60)`
* `r <= 80`: `130 + 10 * (r - 70)`
* above `80`: `230 + 18 * (r - 80)`

Missing or non-positive `r` MUST use `DEFAULT_REQ_LEVEL = 60` (level `65`). Both host (for the drop) and clients (for owned pieces) apply `effectiveItemLevel` so Classic items reporting level `1` stay consistent.

### 3.2 Price Formula

`cost.price(claimants, eligible, owned, itemLevel)` computes the integer Need charge in `0..100` via one round-half-up integer division:

* When `claimants <= 1`, price MUST be `0`.
* `e = max(claimants, eligible)`.
* For non-equipment items or an unknown winner owned level (`cost.ownedArg(owned, itemHasSlot)` returning `nil`), `ownedClamped = itemEff` (`R = 1`, never free by omission).
* For equipment items with known owned level, `ownedClamped = min(max(0, owned), itemEff)`; `owned == 0` yields `0`.
* `itemEff = max(1, floor(itemLevel))`.
* `num = 100 * (claimants - 1) * ownedClamped`
* `den = max(1, e - 1) * itemEff`
* `price = floor((2 * num + den) / (2 * den))`

Worked price examples:

* Uncontested Need (`claimants = 1`): `0 IP` (`free need`).
* Lightly contested major upgrade (`eligible = 5, claimants = 2, owned = 75, item = 150`): `num = 7500`, `den = 600`, `price = 13 IP`.
* Fully contested sidegrade (`eligible = 4, claimants = 4, owned = 150, item = 150`): `price = 100 IP`.
* Fully contested major upgrade (`eligible = 4, claimants = 4, owned = 75, item = 150`): `price = 50 IP`.
* Non-equipment item (`eligible = 25, claimants = 4, owned = nil`): `num = 300`, `den = 24`, `price = 13 IP`.
* Empty slot or incomplete pair (`owned = 0`): `0 IP` (`free need`).

### 3.3 Owned Gear Scan

`slotgroups.lua` maps `itemEquipLoc` to `(group, isPair)`:

* Single-slot groups: `HEAD`, `NECK`, `SHOULDER`, `BACK`, `CHEST` (`INVTYPE_CHEST`, `INVTYPE_ROBE`), `WRIST`, `HAND`, `WAIST`, `LEGS`, `FEET`, `OFFHAND` (`INVTYPE_SHIELD`, `INVTYPE_HOLDABLE`, `INVTYPE_WEAPONOFFHAND`), `RANGED` (`INVTYPE_RANGED`, `INVTYPE_RANGEDRIGHT`, `INVTYPE_THROWN`, `INVTYPE_RELIC`).
* Paired groups: `FINGER` (`INVTYPE_FINGER`), `TRINKET` (`INVTYPE_TRINKET`), and `ONEHAND` (`INVTYPE_WEAPON` when `CanDualWield()` is true).
* Main-hand group: `INVTYPE_2HWEAPON`, `INVTYPE_WEAPONMAINHAND`, and `INVTYPE_WEAPON` (when `CanDualWield()` is false; `INVTYPE_WEAPON` also matches `MAINHAND` when comparing a 2H drop against an equipped 1H).
* Excluded (non-equipment): `INVTYPE_BODY` (shirt), `INVTYPE_TABARD`, bags, reagents, recipes, empty string -> returns `(nil, "nonequip")`.

`owned_gear.level(itemId)` scans equipment slots `1..19` (`ItemLocation:CreateFromEquipmentSlot`) and bags `0..4` (`ItemLocation:CreateFromBagAndSlot`, skipping bank). Pieces for which `C_PlayerInfo.CanUseItem` is false are ignored. Effective levels come from `C_Item.GetCurrentItemLevel(loc)` (falling back to `C_Item.GetItemInfo(link)` for bag slots if `GetCurrentItemLevel` returns `nil`), passed through `cost.effectiveItemLevel`. Single-slot groups return the highest level (or `0`); paired groups return the second-highest (or `0` when fewer than two pieces exist). Any unreadable item/cache read returns `(nil, "unknown")`, which keeps Need in the pending "checking" state.

## 4. Eligibility, Facts, and Draw Lifecycle

### 4.1 Eligibility and Host Re-Check

`eligibility.tiers(filter, facts, itemId)` governs which tiers are clickable. Roll (`R`) and Pass (`X`) are always enabled. An empty filter opens Need and disables Greed; a non-empty filter opens Need and Greed according to its rules (class/spec, primary professions, recipe skill/level/known, collectible ownership, and `wear` via `C_PlayerInfo.CanUseItem`). The active spec opens Need and Greed; a Dual Spec second spec opens Greed only. When a filter combines `wear` with class/spec keys, Need requires both `wear` and the class/active-spec rule, while Greed ignores `wear` and follows the class/spec rule (active or second spec); a `wear` filter with no class keys reads `wear` on both tiers. Spec values compare case-insensitively, split `/`-joined tied trees, and normalize `Feral` with `Feral Combat`. On Forever, specs are the Classic three-tree `C_Traits` leaders (zero spent is known-unspecialized, distinct from unknown-pending), and unloaded professions stay pending until skill lines load. An unreadable owned level (`facts.ownedUnknown == true`) marks Need pending ("checking") even on an unrestricted item, and `filter_retry.lua` re-reads (from the draw ticker, even with the card hidden, plus item/skill/talent events) and re-sends `FACTS` once resolved, bounded by draw end.

`facts_wire.lua` encodes 10 fields as tri-state (`1`, `0`, `?`) or numeric values: `classToken`, `specName`, `level`, `professions` (`Name:skill` comma list), `knowsSpell`, `owns`, `canUse`, `ownedLevel` (`-` non-equip, `?` unknown, integer `>= 0`), `avgIlvl`, and `secondSpec`. Spec fields encode unknown as `?`, known none as `-`, or a possibly `/`-joined tied name. Legacy 9-field payloads MUST decode with `secondSpec` unknown. Every `FACTS` and `DECLARE` payload MUST stay at or under `255` bytes including `Hoardmark` prefix and `drawId` (worst realistic `DECLARE` about `180` bytes).

The host stores the latest fact set per voter from `FACTS` (freezing the first known `ownedLevel` for pricing) and `DECLARE` (fresh at vote time). `eligibility.hostAllows` rebuilds a pure facts table from the reported set, evaluates `eligibility.evaluate`, rejects only when the result fails with no pending rule, verifies reported class and level against the live roster (`UnitClass`, `UnitLevel`), cross-checks a reported active spec against fresh host inspect data when held (every claimed token of a `/`-joined tied spec must appear among the inspected tokens, in any order: an honest `Arms/Fury` claim matches an inspected `Arms/Fury` tie, `Arms/Protection` against that tie rejects, and a tied claim against a single-token inspect rejects because the extra claimed token was not inspected, all with `reported spec contradicts inspect`; an unknown reported spec is supplied from inspect; inspected zero-spent contradicts only a claimed real spec), holds declarations when roster class is unreadable/sealed or equipment owned level is missing until resolved or lock, and accepts unknown non-roster facts while flagging the row `unverified` (`"U"` in `CLOSE`). A declaration contradicting a fresh inspect reading is held once for a single front-queued re-inspect (at most `4.0s`, cleared at lock) and resolves on the fresh reading: verified on match, rejected immediately on confirmed contradiction, or unverified on deadline/unreachable fallback; a repeat declaration during the hold never extends its deadline and is never evaluated against missing inspect data. A pass that depended on a named spec with no fresh inspect is likewise flagged `unverified` and accepted on the reported spec; missing inspect data never rejects. `eligible` counts online respondents whose latest facts leave Need open; `claimants` counts accepted Need rows.

### 4.2 Staging, Quorum, Offline Pruning, and Combat Auto-Resume

```mermaid
flowchart LR
    Loot([LOOT_OPENED]) --> Intake[Threshold + Corpse Dedup]
    Intake -->|Idle| Preview[Create Preview: ML Verify & Edit]
    Intake -->|Draw Open / WAITING_COMBAT| Buffer[Buffer Until Chain Ends]
    Buffer --> Preview
    Preview -->|Validate & Roll| Draw[60s Private Draw]
    Draw -->|Combat| Pause[WAITING_COMBAT -> Auto-Restart 60s]
    Pause -->|Combat Clears| Draw
    Draw -->|Quorum + 3s Settle or 0s| Seal[Elect, Charge IP, CLOSE + VALIDATE]
    Seal --> Handoff[Pending Handoff: 1-Click Assign / Trade Slot]
```

* **Mandatory preview gate (`lootintake.lua`)**: On `LOOT_OPENED` as Master Looter, slots with `Enum.LootSlotType.Item` and `quality >= GetLootThreshold()` are deduplicated per opaque `GetLootSourceInfo(slot)` fingerprint, resolved with saved override else shipped default filter (uncached items wait on `GET_ITEM_INFO_RECEIVED`), tagged host-locally with `{ origin = "loot", sourceGuid }`, and queued into `Create` (which auto-opens out of combat). Drops seen while a draw is open or waiting on combat buffer untouched and flush into `Create` when the chain finishes; no roll starts without explicit `Validate & Roll`.
* **Fixed duration & settle window (`draw.lua`)**: Every draw runs for `DURATION = 60` seconds. Early unanimity lock requires at least `SETTLE = 3` seconds from `d.openedAt` so in-flight presence replies join the respondent set.
* **Offline resilience (`drawhost.lua`, `draw.lua`)**: Offline members never block starting a draw. `draw.respondentNames()` counts only connected group members (`UnitIsConnected` guarded by `ns.readable`). Disconnecting or leaving mid-draw prunes that voter's respondent, tally, and facts entries without cancelling the draw while any online respondent remains; losing all online respondents cancels unsealed and re-queues at head.
* **Combat interruption (`drawhost.lua`, `combat.lua`)**: Combat entering during an open draw cancels it unsealed, returns the item to the queue head, broadcasts `CANCEL`, and sets run state `WAITING_COMBAT`. Once all online group members clear combat, `combat.poll()` automatically restarts the front item at a fresh `60s` countdown unless the Master Looter cancelled auto-resume via `Stop` (`/hoardmark stop`).

## 5. Election and Peer Audit

### 5.1 Weighted Ticket Election

`election.run(rows, rng)` takes `{ voter, tier, ... }` rows and an RNG `rng(1, S)` (defaulting to `ns.draw.random`):

1. Select the highest ranked tier present (`N = 3 > G = 2 > R = 1`); Pass (`X`) rows MUST never win.
2. Sort all claimants in that tier ascending by canonical `voter` byte order.
3. Assign tickets: `tickets.weight(preDrawIP)` for Need, `1` for Greed and Roll. Build cumulative prefix sums up to `S`.
4. Draw one integer `u = rng(1, S)` and elect the first claimant whose cumulative interval satisfies `low <= u <= high`.
5. Return `{ winner, tier, u, S, tickets, claimants, ranked }` so `election.replay(claimants, u)` deterministically reproduces `winner` on every client.

Worked example: Alice (`0 IP`, `100` tickets) and Bob (`100 IP`, `33` tickets) both claim Need. Sorted order `[Alice, Bob]`, prefix sums `[100, 133]`, `S = 133`. Draw `u = 101` elects Bob.

### 5.2 Peer-Side Audit Replay (`audit.lua`)

Peers retain a bounded `4`-entry `recentDraws` context (`peerstate.lua`) so multi-chunk `CLOSE` records arriving out of order with `VALIDATE`/`DISMISS`/`START` are always verified. `audit.check(d, ledgerComplete)` checks three invariants and emits a local `audit mismatch on <link>: ...` notice (plus `DRAW_AUDIT_MISMATCH`) on any discrepancy without blocking play:

1. **Winner replay**: rebuilds the winning tier's `claimants` list from published rows and verifies `election.replay(claimants, record.u) == d.winner`.
2. **Need price recomputation**: when `d.winnerTier == "N"` and item slot metadata is readable locally, verifies `cost.price(claimants, eligible, cost.ownedArg(winnerRow.owned, hasSlot), record.itemLevel) == record.price`.
3. **Need ticket consistency**: when `ledgerComplete` is true and local `session.seq() == d.startSeq`, verifies every Need row's published `tickets` equals `tickets.weight(localRow.ip)`.

## 6. Mutations

Only the Master Looter MAY mutate standings. Open draws block `adjust`, `newSession`, and `importSwap`, while allowing `award`. Limits: reason `1..80` chars (`REASON_MAX = 80`); amount whole `1..50000` (`AMOUNT_MAX = 50000`); step default `100`, clamped `1..10000`; presets `{ "Correction", "Loot received", "Import baseline" }`.

* **Award**: `mut.award(winner, tier, price, link)` charges `price` for Need only (`0` for Greed/Roll), logs category `award` with delta `"+N IP"`, `"free need"`, `"free greed"`, or `"free roll"`, and broadcasts `VALIDATE`. If `mut.award` refuses at lock, `drawhost.lock` cancels unsealed and re-queues without sending `CLOSE`.
* **Adjust**: `mut.adjust(name, delta, reason)` applies signed integer IP delta clamped at `0`, logs category `adjust`, and broadcasts `ADJUST`. Voiding a priced pending handoff uses this path with `-charged` and reason `"Void handoff: <item>"`.
* **New session**: `mut.newSession(reason)` saves a local backup, zeroes `ip` across every stored row (absent members included), stamps `sessionStart = serverTime`, records the `SESSION` watermark, logs category `session` with delta `"IP 0"`, and broadcasts `OP = SESSION`.
* **Import swap**: `mut.importSwap(rows, reason, present, sessionStart)` saves a local backup, replaces rows onto a new epoch (`seq = 1`), clears logs and watermarks, adopts `sessionStart`, logs category `import`, and broadcasts `OP = IMPORT` plus a present-subset `STATEFULL`.

## 7. Post-Seal Physical Delivery

Seal-time IP accounting MUST stay decoupled from physical item transfer so winning chances update immediately before the next queued draw opens.

* **Persisted pending queue (`handoff.lua`)**: On every sealed award in `drawhost.lock()`, `handoff.add` appends `{ uid, drawId, link, itemId, name, quality, winner, tier, charged, at, origin?, sourceGuid? }` to `session.state.pendingHandoffs` (survives `/reload`). Non-self wins always enqueue. Master Looter self-wins enqueue strictly when `origin == "loot"` and the drop was not already looted to self before seal (`lootassign.consumeSelfBagged`); manual/bag-origin and already-bagged self-wins auto-complete with no entry.
* **Hybrid 1-click corpse assignment (`lootassign.lua`)**: While a corpse loot window is open (`LOOT_OPENED` through `LOOT_CLOSED`, refreshed on `UPDATE_MASTER_LOOT_LIST`), `lootassign.findTarget(entry)` prefers a live slot matching `entry.sourceGuid` where `entry.winner` appears in `GetMasterLootCandidate(slot, 1..MAX_RAID_MEMBERS)`, then falls back to any live slot with `entry.itemId` and an eligible winner. Clicking `Assign` out of combat calls `GiveMasterLoot(slot, candidateId)` directly with no secondary confirmation dialog and never clears optimistically.
* **Non-optimistic corpse verification**: A taint-free `hooksecurefunc("GiveMasterLoot", ...)` snapshots `{ slot, itemId, link, recipient, sourceGuid, at }` for both Hoardmark `Assign` and Blizzard's native `MasterLooterFrame`. Pending entries clear FIFO via `handoff.verifyAssign` (exact `(recipient, itemId, sourceGuid)` first, else first `(recipient, itemId)`) strictly when `LOOT_SLOT_CLEARED(slot)` fires within `ASSIGN_TTL = 5s`. Failed assignments (no slot clear) stay pending; Master Looter self-assigning another winner's drop records `selfBagged` and leaves that winner's entry pending for bag trade; assigning to an unexpected third player leaves the entry pending and prints a mismatch warning. Plain Blizzard loot-window self-loot (`LootSlot` with no snapshot) clears only a matching Master Looter self-win or records `selfBagged`.
* **Bag-and-trade fallback (`trade.lua`)**: When no live corpse slot matches and a trade window is open with a non-self winner, `Slot` places a matching unlocked, unplaced bag item (`0..4`) into the first free tradable trade slot (`1..6`, never enchant slot `7`). Offered tradable slots clear matching handoffs FIFO via `handoff.verifyTrade` strictly on `UI_INFO_MESSAGE` `ERR_TRADE_COMPLETE` (within `TRADE.GRACE = 1.5s` of `TRADE_CLOSED`); cancelled trades clear nothing.
* **Manual escape hatches**: Combat-locked `Done` clears local tracking without touching standings; `Void` removes the entry and refunds `charged` IP via reason-gated `adjust` (refused in combat and while any draw is open).

## 8. Transport, Privacy, and Wire Replication

* Prefix `Hoardmark`, tag `HDM1`. Legacy `LootRoll` / `LRR1` frames MUST be ignored.
* Group traffic travels on `PARTY`, `RAID`, or `INSTANCE_CHAT`. Private draw traffic (`FACTS`, `DECLARE`, `ACK`) travels via `SendAddonMessage(prefix, text, "WHISPER", target)` through `sync_tx.lua` (`LANE_VOTE = 1`, sharing the token bucket).
* `ns.onAddonMessage` MUST accept `WHISPER` strictly for `FACTS`, `DECLARE`, and `ACK` when `ns.resolveSender` maps the sender into the current group, and drop every other whisper.
* `TALLY` is removed. `draw.fields` MUST omit tally rows while `phase == "open"`, so peers and late joiners never see votes before seal.
* Voters set `myTier` only upon `ACK`. If no `ACK` arrives within `DECLARE_WAIT = 5s`, `peerstate` resends `DECLARE` once on the group channel; `drawhost` treats duplicate declarations idempotently.
* `REQFACTS` is a single-message, host-only kind (omitted from the open/member routing sets, so non-host senders are dropped by the router). After `DECLARE_WAIT = 5s` the host broadcasts at most one `REQFACTS` per open draw when an online respondent lacks facts or carries an unknown the filter needs; a matching peer answers once with forced fresh `FACTS`.
* Host inspect verification (`inspect.lua`) is polite and bounded: out of combat only, paced `1.5s` apart with a `3.0s` timeout and at most `3` attempts per member per draw cycle, pausing for the user's inspect windows and yielding `2.0s` to any external `NotifyInspect` caller (detected taint-free), never clearing the inspect target under an open Blizzard inspect frame, and failing closed (skip, no error) on sealed unit GUIDs. Readings are cached `180s`; stale or missing readings fall back to the reported spec flagged `unverified`, never a rejection on stale data alone. Cached readings invalidate immediately when `PROFILE`, draw `FACTS`, or `PLAYER_SPECIALIZATION_CHANGED` reports a different active spec (`eligibility.specContradicts`, the inverse of the tied-claim containment check), and `INSPECT_READY` or inspect drop/timeout flushes held declarations promptly.
* `CLOSE` broadcasts `drawId, winner, winnerTier, u, S, eligible, claimants, price, itemEffLevel` followed by rows `voter~tier~tickets~owned~flags`.
* `STATEFULL` carries `nonce, epoch, seq, importEpoch, partial, sessionStart, watermarks` followed by `Name~ip` rows.
* `VALIDATE` carries `drawId, epoch, seq, target, tier, charged, ipAfter, time, actor, link`.
* `ADJUST` carries `epoch, seq, actor, target, delta, reason` followed by `Name~ip` rows.
* `OP` carries `epoch, seq, op, importEpoch, actor, reason, delta, sessionStart`.
* `QUEUESTATE` carries `nonce, epoch, seq:queueSeq` followed by 9 fields per item (`link, itemId, specs, professions, recipe, collect, note, name, quality`) with no cost field (`origin` and `sourceGuid` stay host-local and never cross the wire).

## 9. Import and Export Strings

`importexport.HEADER` MUST be `LVR1:`, `FOREIGN_HEADER` MUST be `FVR1:`, `VERSION` MUST be `2`, `NAME_MAX` MUST be `64`, `VALUE_MAX` MUST be `99999999`.

`ie.build(kind)` writes `{ v = 2, k, epoch, partial, sessionStart, standings }` where each standing row is `{ n = "Name-Realm", i = IP }`. Kind `"A"` adds `templates` and `logs` (without any removed fields). Any version other than `2` (including `v = 1`) MUST be rejected with `"unsupported version <v>"` before live state changes.

## 10. Determinism and Safety Properties

* Weighted replay determinism: `election.replay(claimants, u)` reproduces `winner` identically on every client.
* Tier dominance: any `N` beats any `G`, and any `G` beats any `R`.
* Ticket bounds: `weight(ip)` stays integer `>= 1` and monotonically non-increasing; Greed and Roll use `1` ticket.
* Price bounds: `cost.price` stays integer in `0..100`; `claimants <= 1` or known `owned == 0` yields `0` (`free need`); unknown equipment owned level prices at `R = 1`.
* Privacy: zero votes leak on group channels while open unless a voter triggers the single `5s` unacknowledged fallback; open `STATE` carries zero tally rows.
* Idempotency: duplicate `DECLARE`, `VALIDATE`, `ADJUST`, `OP`, trade completions, and slot clears never double-apply.
* Delivery integrity: `GiveMasterLoot` is invoked only by explicit Master Looter action out of combat; zero optimistic clears; `hooksecurefunc("GiveMasterLoot")` adds zero taint to Blizzard frames.
* Secret safety (`C_Secrets`): every `UnitClass`, `UnitFullName`, `UnitAffectingCombat`, `UnitIsConnected`, trade partner/slot read, `GetLootSlotLink`, `GetLootSourceInfo`, `GetMasterLootCandidate`, and item read fails closed via `ns.readable`.

## 11. Reference Constants

| Constant | Value |
| :--- | :--- |
| `Interface` | `16001` (World of Warcraft: Forever `1.60.1`) |
| `DEFAULT_IP` | `0` |
| `TICKETS BASE / K / MIN` | `100 / 50 / 1` (`5000 / (IP + 50)`) |
| `PRICE RANGE` | `0..100` |
| `DRAW DURATION / SETTLE` | `60s / 3s` |
| `DECLARE_WAIT / LOCKING_WAIT` | `5s / 5s` |
| `FACTS FIELD_COUNT / MIN_FIELD_COUNT` | `10 / 9` (legacy) |
| `ASSIGN_TTL / TRADE.GRACE` | `5s / 1.5s` |
| `ANOMALY_SPAN` | `50` |
| `DEFAULT_REQ_LEVEL` | `60` |
| `REASON_MAX / AMOUNT_MAX` | `80 / 50000` |
| `STEP_DEFAULT / STEP_MAX` | `100 / 10000` |
| `LVR1 VERSION / NAME_MAX / VALUE_MAX` | `2 / 64 / 99999999` |
| `TIER_RANK` | `N 3, G 2, R 1` |

---

**Previous**: [HDM1 Schema](HDM1-Schema) · **Next**: [Interface Brief](Hoardmark)
