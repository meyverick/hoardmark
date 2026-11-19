# Hoardmark Priority and Ledger Protocol Whitepaper

## 0. Scope and Conformance

This document specifies how Hoardmark computes loot priority, prices items, elects winners, mutates the ledger, replicates over the wire, and imports or exports standings.

Conformance keywords follow RFC 2119. `MUST` means normative. `SHOULD` means recommended. `MUST NOT` means prohibited.

Normative sources are `session.lua`, `election.lua`, `cost.lua`, `mutations.lua`, `mutwire.lua`, `importexport.lua`, `filter.lua`, `filter_defaults.lua`, `eligibility.lua`, `eligibility_facts.lua`, and `standings_rows.lua`. Where this paper and code disagree, code governs and this paper MUST be amended.

This file is documentation. The 500-line module ceiling does not apply to this file.

## 1. Glossary

| Term | Meaning | Normative rule |
| --- | --- | --- |
| `EP` | Effort Points. Earned by showing up and clearing content. Higher `EP` means higher priority. | Hosts MUST award `EP` only through `adjust`, `bulk`, or import. Clients MUST floor `EP` at `0`. First-seen raider MUST start at `500 EP`. |
| `IP` | Item Points. Spent when a raider wins loot with Need. Greed and Roll wins are free. | `IP` MUST start at `0`. `IP` MUST only increase through `charge` on a Need award. `SESSION` reset MUST zero `IP` and leave `EP` intact. `RESET` MUST restore `500/0`. |
| `PR` | Priority ratio. `PR = EP / (IP + 100)`. Higher ratio wins within Need only, never across tiers. | Election MUST compare `PR` by exact integer cross-multiplication. Display MAY show `PR` rounded to two decimals. Display MUST NOT decide elections. |
| `PR_BASE` | Dampener constant, `100`. Prevents division by zero and bounds newcomer priority. | `PR_BASE` MUST equal `100`. A fresh `500/0` row MUST evaluate to `5.00`. |
| `DEFAULT_EP` | `500`. | `session.row(name, true)` MUST create missing rows as `{ ep = 500, ip = 0, seq = 0 }`. |
| `DEFAULT_IP` | `0`. | Same as above. |
| `Tier N` | Need. Highest rank, value `3`. Open only to players who pass the item filter (an empty filter opens it to everyone). Ordered by `PR`, then roll. Charges the full cost. | `TIER_RANK[N]` MUST equal `3`. |
| `Tier G` | Greed. Rank `2`. Open only to players who pass a non-empty item filter. A pure roll: free, charges `0 IP`. | `TIER_RANK[G]` MUST equal `2`. |
| `Tier R` | Roll. Rank `1`. Open to everyone. A pure roll: free, charges `0 IP`. | `TIER_RANK[R]` MUST equal `1`. Pass rows carry no rank and MUST never win. |
| `Filter` | The item filter: `specs` (`Class:Spec` keys), `professions` (primary names), an optional `recipe` rule `{ spell, skill }`, an optional `collect` rule (`mount`, `toy`, `heirloom`, `wear`). A player passes when any present rule passes on the player's own client. | An empty filter means usable by everyone: Need open, Greed off. |
| `Cost` | `IP` price of an item, frozen when the vote is staged. Minimum `5 IP`. | `cost.resolve` MUST return an integer `>= 5`. Roll MUST ignore cost and charge `0`. |
| `effIlvl` | Effective item level after required-level fallback. | Items reporting level `<= 1` MUST use the required-level fallback table. |
| `slotWeight` | Slot desirability multiplier keyed by inventory type, with class fallback. | Unknown inventory types MUST use `0.75`. Type `0` MUST fall back to class and subclass rules. |
| `qualityMult` | Quality multiplier, Poor through Artifact. | Map MUST be `0:0.40, 1:0.60, 2:0.70, 3:0.80, 4:1.00, 5:1.35, 6:1.45`, default `1.00`. |
| `vendorFactor` | Small correction from vendor sell price, clamped to `0.92..1.12`. | Missing or non-positive sell price MUST yield `1.00`. |
| `epoch` | Monotonic ledger generation. Raised only by host claim or import. | Peers MUST adopt the resolved host epoch exactly, never plus one. Only the resolved host claim MUST raise the verified epoch. |
| `seq` | Monotonic mutation sequence within an epoch. Every mutation MUST bump `seq` by one. | `session.bump` MUST increment `state.seq` and return `(epoch, seq)`. Rows touched by a mutation MUST stamp `row.seq = seq`. |
| `importEpoch` | Epoch of the last import swap. Entries before it belong to a replaced database. | Replay and adopt logic MUST ignore entries with `epoch < importEpoch`. |
| `charge` | Host-side application of cost to `IP`. | `session.charge(name, tier, cost)` MUST add full cost for `N` and `0` for `G` and `R`. |
| `award` | Sealed mutation `charge + log entry + VALIDATE broadcast`. | `mut.award` MUST be allowed while a draw is open. All other standings mutations MUST refuse while a draw is open. |
| `VALIDATE` | Wire message publishing an award result. | Fields MUST be `drawId, epoch, seq, target, tier, cost, epAfter, ipAfter, time, actor, link`. |
| `ADJUST` | Wire message publishing a signed `EP` or `IP` correction. | Fields MUST be `epoch, seq, category, actor, target, delta, reason` plus `Name~ep~ip` rows. |
| `OP` | Wire message publishing a whole-database operation. | `op` MUST be one of `RESET`, `SESSION`, `IMPORT`. `OP` MUST travel on the logs lane; standings changes MUST travel on the control lane. |
| `sealed entry` | Immutable log record `{ epoch, seq, time, category, actor, target, delta, reason, epAfter, ipAfter }`. | Every mutation path MUST append exactly one sealed entry. |
| `stale / gap / applied` | Peer apply outcome. `stale` is duplicate or old. `gap` is a jumped sequence. `applied` is success. | `gap` MUST trigger `requestResync` through `gapHook`. |
| `watermark` | Stored `{ epoch, seq }` per whole-database op for replay after log expiry. | `RESET` and `SESSION` MUST record watermarks. `IMPORT` MUST clear watermarks. |
| `LVR1:` | Hoardmark export envelope header, version `1`. | Parsers MUST reject missing headers, empty bodies, and `FVR1:` foreign strings with a named cause and MUST leave live state untouched. |
| `partial` | Flag marking a present-subset or imported database as incomplete. | Recovery adoption of a partial snapshot MUST set `partial = true`. |

## 2. Ledger Model

### 2.1 Rows and persistence

State lives on the saved profile table itself. Every in-memory write mutates what the client flushes on logout or reload.

`freshState` is `{ epoch = 0, seq = 0, importEpoch = 0, partial = false, rows = {}, templates = {}, logs = {} }`.

`profileKey` MUST be `guild:<guild>-<realm>-<faction>` when guilded, else `local:<player>-<faction>`. `loadSaved` MUST bind `session.state` to that profile, fill missing fields from `freshState`, set `session.key`, raise `highestVerified` to at least `profile.epoch`, and park the send queue in `STOPPED`.

Rows are integers. `row = { ep, ip, seq }`. Clients MUST NOT store floats in `ep` or `ip`.

### 2.2 Priority ratio

`session.priority(row)` returns `row.ep / (row.ip + 100)` for display only.

`session.compare(a, b)` is normative and MUST compute:

- `left = a.ep * (b.ip + 100)`
- `right = b.ep * (a.ip + 100)`
- return `1` when `left > right`, `-1` when `left < right`, else `0`

This cross-multiplied form is exact. Floating division MUST NOT be used for ranking.

Consequences auditors MUST verify:

- Fresh `500/0` yields `5.00`.
- `500 EP / 100 IP` (`500/200 = 2.50`) loses to `400 EP / 0 IP` (`400/100 = 4.00`).
- `IP` exhibits diminishing returns by construction: each additional point of `IP` moves the denominator, not the numerator.
- `EP` is linear: doubling `EP` at fixed `IP` doubles `PR`.

### 2.3 Versioning

`session.bump` MUST be the sole `seq` allocator. `setEpoch` MUST preserve `seq` monotonicity across claims; only `importSwap` MAY restart `seq` at `1`.

`session.isNewer(epoch, seq)` MUST return true only when `epoch` is greater, or `epoch` is equal and `seq` is greater.

`noteClaim(epoch, fromHost)` MUST return false for non-numbers, MUST count an anomaly when `epoch > local.epoch + 50` (`ANOMALY_SPAN`), MUST raise `highestVerified` only on host claims, and MUST return true only for host claims.

`claim(highestVerified)` MUST set epoch to `max(local.epoch, highestVerified, argued) + 1` and record it as verified.

`adoptEpoch(epoch)` MUST reject values below local epoch and otherwise set epoch exactly.

## 3. Cost Model

`cost.resolve(item)` MUST return `max(5, floor(100 * levelFactor * weight * quality * vendor + 0.5))`.

Inputs are `{ itemLevel, requiredLevel, inventoryType, classId, subclassId, quality, sellPrice }`. Non-tables MUST resolve to `5`.

### 3.1 Effective level

`cost.effectiveItemLevel(itemLevel, requiredLevel)` MUST return `itemLevel` when it exceeds `1`. Otherwise it MUST map required level:

- `r <= 60`: `max(1, r + 5)`
- `r <= 70`: `65 + 6.5 * (r - 60)`
- `r <= 80`: `130 + 10 * (r - 70)`
- above `80`: `230 + 18 * (r - 80)`

Missing or non-positive `r` MUST use `DEFAULT_REQ_LEVEL = 60`, hence level `65`.

### 3.2 Slot weight

When `inventoryType > 0`, the table governs:

| Inventory type | Weight |
| --- | --- |
| 17 | 1.25 |
| 12, 15, 26 | 1.15 |
| 1, 5, 7, 20 | 1.00 |
| 13, 21, 22 | 0.80 |
| 3, 6, 8, 10 | 0.75 |
| 14, 23 | 0.60 |
| 2, 9, 11, 16 | 0.56 |
| 28 | 0.50 |
| 18 | 0.35 |
| 4, 19, 25 | 0.20 |

Unknown positive types MUST use `0.75`.

When `inventoryType` is `0` or absent, class governs: class `12` yields `0.90`; class `15` subclass `5` yields `0.75`; class `15` subclass `2` yields `0.30`; other class `15` yields `0.85`; class `1` yields `0.35`; class `9` or `3` yields `0.25`; class `16` yields `0.20`; class `0` yields `0.10`; all else yields `0.15`.

### 3.3 Quality and vendor factor

`qualityMultiplier` MUST use the table in section 1 and default to `1.00`.

`levelFactor` MUST be `(eff / 81)^2.2` clamped to `0.35..2.50`. `REFERENCE_ILVL` MUST be `81`.

Vendor correction MUST be `1.00` when sell price is absent or non-positive. Otherwise it MUST compute `expected = max(100, 18 * eff^1.65 * weight * quality)` and `vendor = clamp((sell / expected)^0.15, 0.92, 1.12)`.

### 3.4 Worked cost examples

- Reference two-hander, level `81`, type `17`, quality `4`, neutral vendor: `levelFactor = 1.00`, `weight = 1.25`, `quality = 1.00`, `vendor = 1.00`, cost `= floor(125 + 0.5) = 125 IP`.
- Small off-piece, level `81`, type `4`, quality `3`: `100 * 1.00 * 0.20 * 0.80 = 16 IP`.
- Minimum floor: any formula below `5` MUST charge `5 IP`.

Cost is frozen when a vote is staged. Later level or price corrections MUST NOT reprice staged votes.

## 4. Eligibility and Tiers

`eligibility.tiers(filter, facts, itemId)` governs which tiers are clickable. Roll (`R`) and Pass (`X`) are always enabled. When the filter is empty, Need (`N`) is enabled and Greed (`G`) is disabled with a reason that points to Roll. Otherwise Need and Greed are enabled together exactly when the player passes the filter.

A player passes when any present rule passes, each checked on that player's own client from local facts (`eligibility_facts.lua`): the class rule matches `UnitClass` (and, for a `Class:Spec` key, the spec from `C_SpecializationInfo`); the profession rule needs a held primary profession from `GetProfessions` and `GetProfessionInfo`, and with a recipe rule also a skill at least the rule's and `IsPlayerSpell(spell)` false; Greed on a recipe needs the profession and an unlearned recipe; Need also needs the skill and the character level (`UnitLevel`) to reach the item required level; the collectible rule needs the item not yet owned (`C_MountJournal`, `PlayerHasToy`, `C_Heirloom`); the `wear` item check (`collect = "wear"`, gear only) needs `C_PlayerInfo.CanUseItem(itemId)` true now. Need and Greed differ on gear: in a filter holding `wear`, Need reads `wear` and ignores the class keys (current level and proficiency), while Greed reads the class keys and ignores `wear` (expected wearer, level ignored; with no class key Greed reads `wear` too). A check the client cannot answer does not pass and its tooltip says so. Tag matching MUST be case-insensitive and ignore spaces and underscores in class names. Sealed or unreadable units MUST fail closed.

A check the client cannot answer is *pending*, not refused. A pending Need or Greed stays closed and its tooltip reads "Checking whether you can use this...", with no animation. An item answer (usable now, required level) counts only when the client holds the item's data, because the game answers a definite "no" for an uncached item. The card asks the game to load the item once (`C_Item.RequestLoadItemDataByID`) and re-reads when `GET_ITEM_INFO_RECEIVED` arrives; any other pending check is re-read on an interval of 0.25 s growing by 1.5 to 1.0 s. One definite answer from a cached item ends the wait. A check still pending when the draw ends stays closed and reads "Could not check ...". Roll and Pass stay open throughout. On the host, a declaration whose voter the roster cannot place yet (class unreadable) is held and re-checked about twice a second until the draw locks, then accepted when the class is readable and matches, or dropped at lock; a readable mismatch is dropped at once.

The host verifies only the voter's class from the live roster, and only for a filter made of class rules alone; it trusts every other rule. The host resolves a filter once at stage time (the Master Looter's saved override whole, else the shipped default built by `gen-hoardmark-filters.rs` from ForeverDB and a gear table), freezes it with the vote, and pushes it in `START` and `STATE`.

Tier ranks MUST be `N = 3, G = 2, R = 1`. `ns.TIER` constants MUST be `{ NEED = "N", GREED = "G", ROLL = "R" }`.

## 5. Election

`election.run(drawId, rows)` takes `{ voter, tier, roll, order }` rows and MUST return `{ winner, tier, ranked, tied }`.

Procedure:

1. Copy the pool. Empty input MUST return `winner = nil, tier = nil, ranked = {}`.
2. Sort best-first by tier rank, then `compareWithin`, then `voter` ascending for determinism.
3. Select the first row with a ranked tier as `best`. Pass rows MUST never win. All-pass input MUST return `winner = nil` with the sorted pool.
4. Collect every row with `row.tier == best.tier` and `compareWithin(row, best) == 0` as tied. Sort tied names ascending.
5. Single tied name wins directly. Multiple tied names MUST resolve by `hash(drawId .. "|" .. joinedNames) % n + 1`.

`compareWithin(a, b)` MUST obey:

- Need: higher `PR` wins first (`return -ratio` on nonzero ratio); on equal `PR`, higher `roll` wins.
- Greed and Roll: higher `roll` wins; `PR` plays no part.
- Return `0` only when the keys of the tier tie.

`election.hash(text)` MUST start at `7` and iterate bytes as `h = (h * 31 + byte) % 2147483647`. No GUID input MUST enter the hash.

Worked election example:

- Alice `600 EP / 20 IP` (`PR 5.00`), Bob `500 EP / 0 IP` (`PR 5.00`), both Need, rolls Alice `40`, Bob `70`.
- Ratios tie exactly (`600 * 100 = 500 * 120 = 60000`).
- Higher roll wins, so Bob wins Need before the hash is consulted.
- When rolls also tie, both names enter the hash tiebreak and `drawId` decides deterministically.

Cross-tier example:

- Carol Roll `100` with `PR 9.00` versus Dave Need `PR 1.00` roll `1`.
- Dave MUST win because `N (3)` outranks `R (1)` regardless of ratio or roll.

## 6. Mutations

All paths MUST bump `seq`, stamp affected rows, append one sealed log entry, and return wire fields. Only the Master Looter MAY mutate. `refusal` text MUST be `only the Master Looter can change standings` or `a draw is open`.

Limits: reason `1..80` chars after trim (`REASON_MAX = 80`); amount whole `1..50000` (`AMOUNT_MAX = 50000`); step default `100`, clamped `1..10000`.

### 6.1 Award

`mut.award(winner, tier, cost, link)` MUST call `session.charge`, seal category `award`, and return `{ epoch, seq, row, charged, entry, tier, cost }`.

Delta strings MUST be `"+" .. charged .. " IP"` for Need, `"free greed"` for Greed and `"free roll"` for Roll.

### 6.2 Single adjust

`mut.adjust(name, category, delta, reason)` MUST require category `EP` or `IP`, validate reason and amount, floor the result at `0`, log the clamped delta as signed amount plus category, and return the resulting row triple.

### 6.3 Bulk

`mut.bulk(category, amount, reason, names)` MUST sort names, add the same validated amount to each present member under one `seq`, stamp each `row.seq`, seal category `bulk` against target `All` with delta `+N EP` or `+N IP` and a zeroed row placeholder, and return all resulting triples.

### 6.4 Whole-database operations

`mut.wholeDb(op, reason)` MUST bump once, apply to every row (`RESET` restores `500/0`, any other op zeroes `IP`), stamp every `row.seq`, record `state.watermarks[op] = { epoch, seq }`, seal `reset` or `session` with delta `500/0` or `IP 0`, and return `{ epoch, seq, entry, op, importEpoch }`.

`resetAll` and `sessionReset` MUST delegate to `wholeDb`.

### 6.5 Import swap

`mut.importSwap(rows, reason, present)` MUST build a fresh table with every row at `seq = 1`, set `epoch = max(state.epoch, highestVerified) + 1`, replace `state.rows`, clear `state.logs` and `state.watermarks`, set `epoch, seq = epoch, 1`, `importEpoch = epoch`, `partial = false`, raise `highestVerified`, seal category `import` with `N rows`, and return `OP = IMPORT` plus a present-subset follow-up snapshot and `exportPrompt = true`.

## 7. Wire Replication

### 7.1 Broadcast

`mutwire.broadcast(kind, fields)` MUST chunk with a fresh nonce and enqueue standings changes on the control lane and `OP` on the logs lane.

### 7.2 VALIDATE apply

`wire.onValidate` MUST parse `epoch` and `seq` as numbers, derive the display delta from tier and cost, construct the award entry with `epAfter` and `ipAfter`, and call `session.applyValidate` exactly once. Duplicates MUST be safe.

`session.applyValidate(epoch, seq, name, ep, ip, entry)` MUST return `stale` when not newer, detect `gap` via `advance`, set the row to `(ep, ip, seq)` creating it when needed, append the entry atomically, and return `gap` or `applied`.

### 7.3 ADJUST apply

`wire.onAdjust` MUST advance first, return on `stale`, parse rows from field `8` as `Name~ep~ip`, set each row to `(ep, ip, seq)`, append `bulk` when target is `All` else `adjust` with `epAfter` and `ipAfter` from the first row, and invoke the gap hook.

Malformed `Name~ep~ip` segments MUST be skipped, not fatal.

### 7.4 OP apply

`wire.onOp` MUST advance first and return on `stale`. It MUST then:

- For `IMPORT`: set `importEpoch`, clear logs and watermarks, drop rows absent from the present group, set `partial = true`, suppress gap replay, and log category `import`.
- For `RESET`: restore every row to `500/0`, stamp `seq`, record the watermark, and log category `reset`.
- For `SESSION`: zero every row `IP`, stamp `seq`, record the watermark, and log category `session`.
- For unknown ops: return without logging.
- Invoke the gap hook for non-import ops.

### 7.5 Snapshots, adoption, and replay

`session.snapshot(present)` MUST return present-subset rows sorted by name with `{ epoch, seq, importEpoch, partial = true, rows, watermarks }`. Only rows present in the `present` set (defaulting to all rows) MUST be included.

`session.adopt(snapshot, opts)` MUST return `stale` when not newer. When `snapshot.importEpoch` is newer, it MUST delete local rows absent from the snapshot, adopt the new `importEpoch`, and mark `partial`. It MUST then set every listed row to `(ep, ip, snapshot.seq)`, honor `opts.recovery` partial marking, move `(epoch, seq)`, apply watermarks, raise `highestVerified`, and return `applied`.

`session.applyHistoricalOp(op, seq)` MUST touch only rows with `row.seq < seq` and MUST return the touched count.

`session.applyWatermarks` MUST apply marks in `seq` order and retain the newest mark per op.

`wire.replayLogs(entries)` MUST consider only `reset` and `session` entries with `epoch >= importEpoch`, sort by `(epoch, seq)`, apply each as a historical op, and return the replayed count.

## 8. Import and Export Strings

### 8.1 Envelope

`importexport.HEADER` MUST be `LVR1:`. `FOREIGN_HEADER` MUST be `FVR1:`. `VERSION` MUST be `1`. `NAME_MAX` MUST be `64`. `VALUE_MAX` MUST be `99999999`.

`ie.build(kind)` MUST sort standings by name as `{ n, e, i }` triples and include `{ v, k, epoch, partial, standings }`. Kind `A` (archive) MUST add templates and the recent log window. Kind `S` (session) MUST carry standings only.

### 8.2 Encode

`ie.encode` MUST perform `SerializeCBOR`, then `CompressString` with Deflate, then `EncodeBase64`, then prefix `LVR1:`. Any codec step returning nil or empty MUST fail with `serialization failed`, `compression failed`, or `base64 encoding failed`. Missing codec MUST fail with `the client codec is unavailable`.

### 8.3 Decode and validate

`ie.decode` MUST reject non-strings as `nothing to import`, `FVR1:` as unsupported with guidance to export from Hoardmark, missing `LVR1:` as `missing the LVR1: header`, empty bodies, base64, decompression, CBOR, version, and kind failures with named causes. It MUST validate standings as a list of unique names with valid integer `EP` and `IP`, templates by numeric id and schema validation for archives, and logs as `{ epoch, seq }` plus optional string fields. It MUST build a scratch envelope and MUST NOT touch live state.

### 8.4 Import swap wiring

`ie.import(text, present)` MUST decode to scratch, call `importSwap` with reason `Import baseline`, adopt `scratch.partial`, replace templates and set archived history for kind `A`, clear history for kind `S`, attach `kind`, and return the broadcastable result. Callers MUST broadcast `OP = IMPORT` plus the follow-up snapshot.

Session strings keep local templates. Archive strings restore theirs and expose archived logs as read-only history.

## 9. Determinism and Safety Properties

Auditors MUST verify these invariants in tests:

- Election determinism: same `drawId` and same ballots MUST elect the same winner on every client.
- Tier dominance: any `N` MUST beat any `G`, and any `G` any `R`, regardless of ratio or roll.
- Ratio exactness: tied ratios MUST compare equal by cross-multiplication even when floats would differ.
- Free Greed and Roll: `G` and `R` awards MUST leave `IP` unchanged and log `free greed` or `free roll`.
- Host-only writes: non-hosts MUST be refused; open draws MUST block adjust, bulk, reset, session, and import but MUST allow award.
- Idempotency: duplicate `VALIDATE`, `ADJUST`, or `OP` deliveries MUST resolve to `stale` without double-applying.
- Gap safety: jumped sequences MUST request resync and MUST replay only `RESET` and `SESSION` ops at or above `importEpoch`.
- Import isolation: pre-import entries MUST never replay after `importEpoch` advances.
- Validation before swap: any malformed import row, log, template, version, or header MUST abort before live state changes.
- Anomaly bound: claims more than `50` epochs past local MUST increment the anomaly counter and MUST NOT move the live epoch unless from the host.
- Error ceiling: the client halts delivery after 100 Lua errors per session, so any error path in this spec is a release blocker.

## 10. Reference Constants

| Constant | Value |
| --- | --- |
| `Interface` | `16001` |
| `DEFAULT_EP / DEFAULT_IP` | `500 / 0` |
| `PR_BASE` | `100` |
| `ANOMALY_SPAN` | `50` |
| `REFERENCE_ILVL / MIN_COST / DEFAULT_REQ_LEVEL` | `81 / 5 / 60` |
| `REASON_MAX / AMOUNT_MAX` | `80 / 50000` |
| `STEP_DEFAULT / STEP_MAX` | `100 / 10000` |
| `LVR1 VERSION / NAME_MAX / VALUE_MAX` | `1 / 64 / 99999999` |
| `TIER_RANK` | `N 3, G 2, R 1` |
