**[Home](Home)** / **Architecture & Reference** / **Protocol Whitepaper**

Formal normative specification of Hoardmark's Need counter, public vote draws sealed at the lock, replayable results, per-client roll history, manual reset and restore, and wire replication (`HDM2`). Field-level layouts live in [HDM2 Schema](HDM2-Schema); player-facing rules live in [Playing a Draw](Playing-a-Draw).

## Contents

* [0. Scope and Conformance](#0-scope-and-conformance)
* [1. Glossary](#1-glossary)
* [2. Ledger Model](#2-ledger-model)
* [3. Eligibility and the Start Gate](#3-eligibility-and-the-start-gate)
* [4. Draw Lifecycle and Public Votes](#4-draw-lifecycle-and-public-votes)
* [5. Election and Peer Replay](#5-election-and-peer-replay)
* [6. Roll History](#6-roll-history)
* [7. Mutations, Reset, and Backups](#7-mutations-reset-and-backups)
* [8. Post-Seal Physical Delivery](#8-post-seal-physical-delivery)
* [9. Transport and Replication](#9-transport-and-replication)
* [10. Determinism and Safety Properties](#10-determinism-and-safety-properties)
* [11. Reference Constants](#11-reference-constants)

## 0. Scope and Conformance

This document specifies how Hoardmark tracks one Need counter per player, decides Need winners by lowest counter, runs public votes on a frozen roster, seals at the lock, keeps a bounded roll history on every client, and replicates the ledger after manual reset and restore.

Conformance keywords follow RFC 2119. `MUST` means normative. `SHOULD` means recommended. `MUST NOT` means prohibited.

Normative sources are `session.lua`, `profilebind.lua`, `backups.lua`, `voters.lua`, `history.lua`, `gate.lua`, `facts.lua`, `eligibility.lua`, `election.lua`, `draw.lua`, `drawseal.lua`, `drawhost.lua`, `drawhost_hold.lua`, `audit.lua`, `peerstate.lua`, `queue.lua`, `lootintake.lua`, `mutations.lua`, `mutwire.lua`, `filter.lua`, `filter_defaults.lua`, `filterdb.lua`, `handoff.lua`, `trade.lua`, `lootassign.lua`, and `standings_rows.lua`. Where this paper and code disagree, code governs and this paper MUST be amended.

> [!NOTE]
> Looking for a plain-English overview with a worked boss drop example? Start with [How Hoardmark Works](How-Hoardmark-Works). For the wire field layouts, see [HDM2 Schema](HDM2-Schema).

## 1. Glossary

| Term | Meaning | Normative rule |
| :--- | :--- | :--- |
| `Need counter` | Non-negative integer per player: how many Need items they have won since the last reset. | MUST start at `0` (`DEFAULT_NEED = 0`) for a first-seen player. MUST rise by exactly `1` at the seal of a Need win (contested or not) and MUST decrease only through a Master Looter correction, a manual reset, or a `Void` refund. |
| `Tier N` | Need. Highest rank, value `3`. Gated by the item filter (class/spec plus usable-now, per the filter's kind). Lowest counter wins; ties by replayable draw number. Charges `1` at the seal. | `TIER_RANK[N]` MUST equal `3`. |
| `Tier G` | Greed. Rank `2`. Gated by class/spec or the kind rule, never by usable-now. Uniform (replayable) pick; free. | `TIER_RANK[G]` MUST equal `2`. |
| `Tier R` | Roll. Rank `1`. Open to everyone. Uniform pick; free. | `TIER_RANK[R]` MUST equal `1`. Pass (`p` on the wire, `X` in code) carries no rank and MUST never win. |
| `Filter` | The item filter: `specs` (`Class:Spec` keys), `professions`, an optional `recipe` rule, an optional `collect` rule. Resolved once from saved override, else curated database, else generated default — never merged, never generated specs. | An empty filter means unrestricted: Need open to players who can use the item, Greed closed. |
| `Roster` | The voters table frozen at draw start: one row per member present then, in best-tier, lowest-counter, name order. | Rows MUST NOT move as votes arrive. A later joiner has no row and MUST NOT vote; a leaver keeps a void row and MUST NOT win. |
| `DECLARE` | Private whisper (`voter -> host`) carrying only `drawId` and tier; a dropped or unanswered whisper is resent once on the group channel. | The host MUST judge it against the facts it holds and accept it once; every other client MUST ignore the group resend. Acceptance is confirmed by the public `VOTE` broadcast, rejection by a private `ACK`. A cast vote is final. |
| `ACK` | Private whisper (`host -> voter`) for rejections only: `drawId`, reason. | Acceptance MUST NOT be acked; the `VOTE` list is the confirmation. |
| `VOTE` | Group broadcast (`host -> all`): draw, epoch, rising revision, one character per roster row (`- n g r p x`). | MUST carry the whole list, at most once per second, first update immediate. Peers MUST apply by rising revision only. |
| `CLOSE` | Group broadcast sealing the draw: winner, tier, record header (`rollSeq~gen~time~u~tiedN~need~greed~roll`), and all voter rows with votes. | Any client MUST be able to replay the exact winner from `CLOSE`. |
| `Pending Handoff` | Persisted Master Looter delivery record created at seal for physical delivery. | Created after the counter charge; MUST NOT delay it. `Void` refunds exactly the charged point. |
| `epoch` / `seq` | Ledger version: monotonic mutation sequence within an epoch. | `session.bump` MUST be the sole `seq` allocator. Peers MUST adopt the resolved host epoch exactly, never plus one. |
| `gen` / `rollSeq` | History generation and per-generation roll number, `rollSeq` starting at `1`. | `gen` MUST rise on reset and on restore; records of any other generation MUST be refused by `storeRecord`. A new Master Looter continues from the highest `rollSeq` it hears. |
| `Head` | `(gen, newest rollSeq, voided numbers among the newest 100)`. Carried by full snapshots and by `STATEFULL`. | Applying a head MUST mark held rolls and MUST mark later-fetched rolls with those numbers. |
| `VALIDATE` | Wire message publishing an award result. | Fields MUST be `drawId, epoch, seq, winner, tier, charged, needAfter, time, actor, link`. |
| `ADJUST` | Wire message publishing a signed Need correction. | Fields MUST be `epoch, seq, actor, target, delta, reason` plus `Name~need` rows and a trailing host log time, so peer log entries converge identically. |
| `OP` | Wire message publishing a whole-database operation (`SESSION` reset or `RESTORE`). | Fields MUST be `epoch, seq, op, actor, reason, delta, sessionStart, gen` plus a trailing host log time (`RESTORE` adds `newest, voidedCsv`, then `Name~need` rows, then the time), sent on `LANE_LOGS`. |

## 2. Ledger Model

### 2.1 Rows and Persistence

State lives on the saved profile table itself (`HoardmarkDB`); every in-memory write mutates what the client flushes on logout or reload.

`freshState` is `{ epoch = 0, seq = 0, queueSeq = 0, partial = false, sessionStart = 0, rows = {}, templates = {}, logs = {}, backups = {}, historyRecords = {}, historyGen = 1, historySeq = 0, historyVoided = {} }`. Roll queue state and `pendingHandoffs` are lazily initialized on `session.state` and persist across `/reload` without altering wire snapshots.

A profile key MUST be `guild:<guild>-<realm>-<faction>` when guilded, else `local:<player>-<faction>`, built only by `profilebind.lua` from settled readings; with no remembered key and an unsettled reading, standings MUST read as loading and refuse ledger changes and draws.

Rows are integers: `row = { need, seq }`, keyed by normalized `Name-Realm`. Clients MUST NOT store floats or negative values in `need`: loading normalizes any invalid `need` to `0` and drops pre-counter `ip` fields without error. `session.row(name, true)` MUST create missing rows as `{ need = 0, seq = 0 }` and stamp `sessionStart` if it is `0`.

There is no derivation, cap, decay, credit, or automatic reset of the counter. There is also no upgrade check of any kind: Hoardmark never compares an item with worn or carried gear, by level, stats, or score.

### 2.2 Versioning

`session.bump` MUST be the sole `seq` allocator. `setEpoch` MUST preserve `seq` monotonicity across claims. `session.isNewer(epoch, seq)` MUST return true only when `epoch` is greater, or `epoch` is equal and `seq` is greater. `noteClaim(epoch, fromHost)` MUST count an anomaly when `epoch > local.epoch + 50` (`ANOMALY_SPAN`), raise `highestVerified` only on host claims, and return true only for host claims.

## 3. Eligibility and the Start Gate

Member facts (class, level, specs, professions, item level, and the per-item answers `canuse`, `recipe`, `mount`, `toy`, `heirloom`) come only from `LibCharacterFacts` on each member's own client; Hoardmark sends no facts of its own. `eligibility.lua` evaluates Need and Greed from a facts snapshot plus the item's filter layer, so the client's own buttons and the host's check share one function. The rules per item kind (gear/tokens, recipes, collectibles, materials, unrestricted items, no-spec-yet versus unreadable spec) are normative in [Playing a Draw](Playing-a-Draw); in brief: Need follows the active spec and requires usable-now where its kind demands it, Greed accepts either spec and never requires usable-now, and `unavailable` is a first-class answer that is never read as `false`.

A roll chain MUST NOT start until the start gate passes for every current member (Master Looter included) and every queued item: online, present, running the addon at the highest group version, and every fact the queued items' rules need known. Nothing overrides the gate; Start is disabled with a reason naming each blocking member and cause, and slash commands obey the same verdict. The full verdict, question-window, and re-ask budget rules are in [Getting Started](Getting-Started) (`gate.lua`).

## 4. Draw Lifecycle and Public Votes

```mermaid
flowchart LR
    Loot([LOOT_OPENED]) --> Intake[Threshold + Corpse Dedup]
    Intake -->|Idle| Preview[Create Preview: ML Verify & Edit]
    Intake -->|Draw Open / WAITING_COMBAT| Buffer[Buffer Until Chain Ends]
    Buffer --> Preview
    Preview -->|Validate & Roll| Draw[60s Public Draw]
    Draw -->|Combat| Pause[WAITING_COMBAT -> Auto-Restart 60s]
    Pause -->|Combat Clears| Draw
    Draw -->|Timer, or all voted + settle| Seal[Elect, Charge 1, History, CLOSE + VALIDATE]
    Seal --> Handoff[Pending Handoff: 1-Click Assign / Trade Slot]
```

* **Mandatory preview gate (`lootintake.lua`)**: as before — threshold, corpse dedup, staged defaults, buffered while busy; no roll starts without explicit `Validate & Roll` and a passing start gate.
* **Frozen roster (`draw.lua`, `drawhost.lua`)**: at draw open the host freezes one voters row per current member (available tiers, counter, specs, professions), sorted best available tier, then lowest counter, then name. It broadcasts `START` then `ROSTER` once. A client with no row shows no table and cannot vote.
* **Public voting**: `DECLARE` (whisper, draw + tier only) is judged by the host against held facts and any fresh inspect reading. Acceptances re-broadcast the whole vote list in `VOTE` (rising revision, coalesced to at most one per second); rejections answer privately with `ACK` naming the reason, freeing the voter to redeclare. Duplicates are silent — the first vote stands. Votes are visible on every card as they arrive; rows never move. A member who disconnects keeps an `Unavailable` row and is waited for until the timer; a leaver's row is void, keeps no vote, and cannot win. A roster member reconnecting before the lock is answered with `STATE` + `ROSTER` + `VOTE`; after the lock no live card appears.
* **Lock rule**: the draw locks at the timer, or early once every roster member who can still vote has voted and at least `SETTLE = 3` seconds have passed. Leavers are skipped; unavailable members are waited for until the timer.
* **Sealing at the lock (`drawhost.lock`)**: elect, charge the Need point, create the history record, then broadcast `CLOSE` and `VALIDATE` (or `DISMISS` with no winner), announce, and advance the chain. There is no validate, re-roll, or dismiss step after the lock. Combat entering cancels the open draw unsealed into `WAITING_COMBAT` and restarts it fresh once combat clears, unless the Master Looter stopped auto-resume.

## 5. Election and Peer Replay

### 5.1 Rotation Election

`election.run` takes the frozen roster rows with their votes:

1. Select the highest tier with at least one vote (`N = 3 > G = 2 > R = 1`); Pass rows MUST never win, and leaver rows carry no vote.
2. Need: elect the lowest pre-roll counter among Need voters. Greed and Roll: elect uniformly among the tier's voters.
3. Ties (and Greed/Roll) break by one replayable draw number `u = rng(1, tiedN)` over the tied voters in name order.

The result `{ winner, tier, u, tiedN, counts }` travels in `CLOSE`, and `election.replay` deterministically reproduces the winner on every client from the published rows. A Need win charges exactly `1` at the seal — including an uncontested win — so the next draw in a queue already sees the raised counter. Greed, Roll, and Pass charge nothing.

### 5.2 Peer-Side Audit (`audit.lua`)

Peers retain a bounded `recentDraws` context so out-of-order `CLOSE`/`VALIDATE`/`START` arrivals verify correctly. `audit.check` replays the pick from the close record and emits a local mismatch notice on any discrepancy without blocking play. Peers never elect: the host's published result is authoritative, and the audit proves it was the published one.

## 6. Roll History

At each seal the Master Looter creates one record — item, seal time, the draw's 42-character Master Looter note, winner and tier (or no winner), every roster voter's vote, pre-roll Need counter, available votes, specs and professions as frozen at the vote, and a result line stating why the winner won — **before** `CLOSE` goes out, and stamps `rollSeq~gen~time` into the close record so peers build the identical record. Later facts MUST NOT rewrite a record. A voided award stays in History marked `Voided`.

Storage is bounded: each client keeps the newest `100` records of its current generation in its bound profile, newest first, persisted across reload, each roll stored once however often it arrives. Snapshots carry no records, only the head.

Missed rolls are fetched in pages: the requester asks for up to 5 numbers among the newest 100 it lacks, newest first, re-asking every 10 s until caught up or nobody answers three times at one head. Holders honour one request per requester per 10 s (their own allowance), send one record per `HISTPAGE` on the lowest lane, and send nothing while a draw is open. The Master Looter answers first; other holders wait a hash-slot delay, and the first page seen for a roll suppresses duplicate sends of that roll within the window. Generation moves only on Master Looter traffic (`CLOSE`, snapshot heads, its own pages): a record whose generation differs from ours is refused, which is what makes reset resurrection-proof (see Section 7). Voids reach online members by `HISTVOID` and offline members by the head's voided list, marking held records and records fetched later alike.

History exists only as each client's stored records plus fetched copies and in that client's own local backups. No control exports, imports, or copies it.

## 7. Mutations, Reset, and Backups

Only the Master Looter MAY mutate standings. `award` is allowed while the deciding draw is still open (it runs at the lock); `adjust`, reset, and restore refuse while a draw is open, a handoff is pending, or combat lockdown holds, and while standings are loading. Limits: reason `1..80` chars (`REASON_MAX = 80`); adjustment amount whole `1..100` (`AMOUNT_MAX = 100`), clamped at `0`; step default `1`, clamped `1..10`; presets `{ "Correction", "Loot received" }`.

* **Award**: `mut.award(winner, tier, link)` charges `1` for Need only, logs category `award` with delta `"+1 Need"`, `"free greed"`, or `"free roll"`, and broadcasts `VALIDATE`. If it refuses at the lock, the draw cancels unsealed and re-queues without sending `CLOSE`.
* **Adjust**: `mut.adjust(name, delta, reason)` applies the signed delta clamped at `0`, logs category `adjust` with the clamped result, and broadcasts `ADJUST`. Voiding a charged pending handoff uses this path with `-charged` and reason `"Void handoff: <item>"`.
* **Reset**: `mut.reset(reason)` (kept alias `newSession`) saves a native backup, zeroes `need` across every stored row (absent members included), stamps `sessionStart`, records the `SESSION` watermark, clears history into a new generation (`gen + 1`), logs category `session` with delta `"Need 0"`, and broadcasts `OP = SESSION` carrying the new generation. Peers zero their rows and adopt that generation, so pre-reset records offered later by any holder are refused.
* **Restore**: `mut.restoreLastBackup()` saves a native backup of the current data first, then restores counters, templates, live logs, and history from the newest backup — the history rewritten into a **new** generation (`current + 1`, roll numbers and voided marks preserved, never the backup's own generation, or peers on a newer generation would refuse every later roll). It bumps `seq` and logs category `restore`. `actions.restoreLastBackup` replicates the restored counters as authoritative state with `OP = RESTORE` (peers replace their rows, adopt the generation and head, then pull the restored rolls from the Master Looter through the normal history pull); if the row list exceeds the wire budget, a `STATEFULL` broadcast carries the present rows instead. With no backup, restore is refused and its availability query names `No backup yet`.

Backups are native snapshots on the active profile — counters, templates, live logs, and roll history — keeping the newest `3`, never serialized to an importable string. Before a reset, the backup kind is `session`; before a restore, `restore`, so restoring again undoes the restore.

## 8. Post-Seal Physical Delivery

Seal-time counter accounting MUST stay decoupled from physical item transfer so the next draw in the queue judges by the updated counter immediately.

* **Persisted pending queue (`handoff.lua`)**: on every sealed award the host appends `{ uid, drawId, link, itemId, name, quality, winner, tier, charged, at, origin?, sourceGuid? }` to `session.state.pendingHandoffs` (survives `/reload`). Non-self wins always enqueue; Master Looter self-wins enqueue strictly for corpse-origin drops not already bagged to self.
* **Hybrid 1-click corpse assignment (`lootassign.lua`)** and **bag-and-trade fallback (`trade.lua`)**: unchanged Assign/Slot flows, verified only on `LOOT_SLOT_CLEARED` / trade completion, never optimistically.
* **Manual escape hatches**: combat-locked `Done` clears local tracking without touching standings; `Void` removes the entry, refunds the charged Need point via the reason-gated `adjust` (refused in combat and while a draw is open), and marks the sealed roll voided in history everywhere.

## 9. Transport and Replication

* Prefix `Hoardmark`, tag `HDM2`. Every message stays at or under 255 bytes; `%`-escaped, `|`-delimited. Group traffic on `PARTY`/`RAID`/`INSTANCE_CHAT`; `ACK` only on `WHISPER`, and `DECLARE` likewise except its one group-channel fallback resend (see Glossary).
* Single kinds fit one message; chunked kinds serialize to one body (≤ 6000 bytes, ≤ 32 parts) sliced at byte boundaries. Routing, per-kind fields, and the voters/history codecs are normative in [HDM2 Schema](HDM2-Schema).
* Votes are public while a draw runs: `ROSTER` once after `START`, then coalesced whole-list `VOTE` broadcasts. Open `START` carries no tally rows; the final table travels in `CLOSE`. The draw's drop origin rides on `START`/`STATE` and as a trailing origins csv on `QUEUESTATE`, so a takeover host keeps corpse-origin handoff semantics for requeued items (the session-specific loot `sourceGuid` itself never travels).
* `STATEFULL` carries present-subset counters, watermarks, `sessionStart`, and the history head — never templates, absent rows, or history records. Joiners page in the newest 50 log entries; recovery solicitations collect nonce-scoped replies. History fetch is paced, deferred during draws, and never delays one.

## 10. Determinism and Safety Properties

* Replay determinism: `election.replay` reproduces the winner identically on every client from the published close record.
* Tier dominance: any `N` beats any `G`, and any `G` beats any `R`; Pass never wins; a leaver never wins.
* Counter conservation: a counter changes only by a sealed Need win (`+1`), a reason-gated correction, a reset, a restore, or a `Void` refund (`-1`); never below `0`.
* Public votes: every accepted vote reaches every roster card within the coalescing window (≤ 1 s plus lane pacing); rows keep their frozen positions.
* History integrity: one record per seal, identical on host and peers; duplicates stored once; a stale generation never resurrects a record after reset or restore.
* Idempotency: duplicate `DECLARE`, `VOTE` (by revision), `VALIDATE`, `ADJUST`, `OP`, `HISTPAGE`, and slot clears never double-apply.
* Delivery integrity: `GiveMasterLoot` is invoked only by explicit Master Looter action out of combat; zero optimistic clears.
* Secret safety (`C_Secrets`): combat reads fail closed via `ns.readable`; no arithmetic or comparison ever runs on a secret value.

## 11. Reference Constants

| Constant | Value |
| :--- | :--- |
| `Interface` | `16001` (World of Warcraft: Forever `1.60.1`) |
| `DEFAULT_NEED` | `0` |
| `DRAW DURATION / SETTLE` | `60s / 3s` |
| `VOTE_INTERVAL` | `1s` (coalesced whole-list broadcasts) |
| `HISTORY MAX_RECORDS / PAGE_ROLLS` | `100 / 5` |
| `HISTORY REASK / ALLOWANCE` | `10s / 10s per requester per holder` |
| `REASON_MAX / AMOUNT_MAX` | `80 / 100` |
| `STEP_DEFAULT / STEP_MAX` | `1 / 10` |
| `BACKUPS MAX` | `3` |
| `LOGS WINDOW / JOINER_SLICE` | `200 / 50` |
| `ANOMALY_SPAN` | `50` |
| `TIER_RANK` | `N 3, G 2, R 1` |

---

**Previous**: [HDM2 Schema](HDM2-Schema) · **Next**: [Interface Brief](Hoardmark)
