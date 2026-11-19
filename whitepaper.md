# Hoardmark Item Points and Weighted Ticket Draw Protocol Whitepaper

## 0. Scope and Conformance

This document specifies how Hoardmark tracks session Item Points (`IP`), derives Need tickets, prices contested Need wins at seal from contention and owned gear, runs private whisper-based declarations, elects winners, mutates the ledger, replicates over the wire, and imports or exports standings.

Conformance keywords follow RFC 2119. `MUST` means normative. `SHOULD` means recommended. `MUST NOT` means prohibited.

Normative sources are `session.lua`, `tickets.lua`, `cost.lua`, `slotgroups.lua`, `owned_gear.lua`, `facts_wire.lua`, `election.lua`, `draw.lua`, `drawseal.lua`, `drawhost.lua`, `peerstate.lua`, `mutations.lua`, `mutwire.lua`, `importexport.lua`, `filter.lua`, `filter_defaults.lua`, `eligibility.lua`, `eligibility_facts.lua`, `filter_retry.lua`, and `standings_rows.lua`. Where this paper and code disagree, code governs and this paper MUST be amended.

This file is documentation. The 500-line module ceiling does not apply to this file.

## 1. Glossary

| Term | Meaning | Normative rule |
| --- | --- | --- |
| `IP` | Item Points. Non-negative session balance spent when a raider wins contested Need loot. Greed and Roll wins are free. | `IP` MUST start at `0` (`DEFAULT_IP = 0`). `IP` MUST only increase through `charge` on a priced Need award or an explicit host adjustment, and MUST only decrease through an explicit host adjustment or `New session`. |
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
| `ACK` | Private whisper (`host -> voter`) acknowledging an accepted vote or naming the rejection reason. | Voter MUST set `myTier` only from `ACK` (or host local acceptance). |
| `CLOSE` | Group broadcast sealing the draw with winner, tier, audit numbers (`u`, `S`, `eligible`, `claimants`, `price`), and all voter rows `voter~tier~tickets~owned~flags`. | Any client MUST be able to replay the exact winner from `CLOSE`. |
| `epoch` | Monotonic ledger generation. Raised only by host claim or import. | Peers MUST adopt the resolved host epoch exactly, never plus one. |
| `seq` | Monotonic mutation sequence within an epoch. Every mutation MUST bump `seq` by one. | `session.bump` MUST increment `state.seq` and return `(epoch, seq)`. |
| `importEpoch` | Epoch of the last import swap. Entries before it belong to a replaced database. | Replay and adopt logic MUST ignore entries with `epoch < importEpoch`. |
| `sessionStart` | Server timestamp (`GetServerTime`) of when the current IP session began. | Set on first created row and updated on `New session` (`OP = SESSION`). |
| `VALIDATE` | Wire message publishing an award result. | Fields MUST be `drawId, epoch, seq, target, tier, charged, ipAfter, time, actor, link`. |
| `ADJUST` | Wire message publishing a signed `IP` correction. | Fields MUST be `epoch, seq, category("IP"), actor, target, delta, reason` plus `Name~ip` rows. |
| `OP` | Wire message publishing a whole-database operation. | `op` MUST be `SESSION` or `IMPORT`. `OP` carries `sessionStart` and travels on the logs lane. |
| `LVR1:` | Hoardmark export envelope header, version `2`. | Version `1` and any version other than `2` MUST be rejected with `"unsupported version <v>"`, leaving live state untouched. |

## 2. Ledger Model

### 2.1 Rows and persistence

State lives on the saved profile table itself (`HoardmarkDB`). Every in-memory write mutates what the client flushes on logout or reload.

`freshState` is `{ epoch = 0, seq = 0, importEpoch = 0, sessionStart = 0, partial = false, rows = {}, templates = {}, logs = {}, backups = {} }`.

A profile key MUST be `guild:<guild>-<realm>-<faction>` when guilded, else `local:<player>-<faction>`, built only by `profilebind.lua`. Each character MUST remember the key it last bound in `HoardmarkChar.lastKey` and `loadSaved` MUST bind that key at once; the key MAY change only on a settled reading (not in a guild, held 15 seconds before leaving a guild key, or a non-empty guild name), only while no draw is open. With no remembered key and an unsettled reading, standings MUST read as loading and refuse ledger changes and draws. Binding MUST set `session.state` to that profile, fill missing fields from `freshState`, set `session.key`, raise `highestVerified` to at least `profile.epoch`, and park the send queue in `STOPPED`.

Rows are integers: `row = { ip, seq }`. Clients MUST NOT store floats in `ip`. `session.row(name, true)` MUST create missing rows as `{ ip = 0, seq = 0 }` and stamp `sessionStart` if it is `0`.

### 2.2 Tickets

`tickets.weight(ip)` MUST clamp `ip` at `0` (truncating non-integers downward) and compute:

`weight(ip) = max(1, floor(5000 / (ip + 50)))`

Consequences auditors MUST verify:

- `IP = 0` yields `100` tickets; `25` yields `66`; `50` yields `50`; `100` yields `33`; `300` yields `14`.
- Each additional `50 IP` halves relative Need probability (half-life `K = 50`).
- `IP = 5000` (and any higher balance) yields `1` ticket; no player is ever locked out.
- `weight(ip)` is monotonically non-increasing across `0..10000`.
- Greed and Roll claimants always receive `1` ticket regardless of `IP`.

### 2.3 Versioning

`session.bump` MUST be the sole `seq` allocator. `setEpoch` MUST preserve `seq` monotonicity across claims; only `importSwap` MAY restart `seq` at `1`. `session.isNewer(epoch, seq)` MUST return true only when `epoch` is greater, or `epoch` is equal and `seq` is greater. `noteClaim(epoch, fromHost)` MUST count an anomaly when `epoch > local.epoch + 50` (`ANOMALY_SPAN`), raise `highestVerified` only on host claims, and return true only for host claims.

## 3. Seal-Time Pricing and Owned Gear

No item carries a staged cost. Price is computed strictly at seal for a Need win.

### 3.1 Effective item level

`cost.effectiveItemLevel(itemLevel, requiredLevel)` MUST return `itemLevel` when it exceeds `1`. Otherwise it MUST map required level:

- `r <= 60`: `max(1, r + 5)`
- `r <= 70`: `65 + 6.5 * (r - 60)`
- `r <= 80`: `130 + 10 * (r - 70)`
- above `80`: `230 + 18 * (r - 80)`

Missing or non-positive `r` MUST use `DEFAULT_REQ_LEVEL = 60` (level `65`). Both host (for the drop) and clients (for owned pieces) apply `effectiveItemLevel` so Classic items reporting level `1` stay consistent.

### 3.2 Price formula

`cost.price(claimants, eligible, owned, itemLevel)` computes the integer Need charge in `0..100` via one round-half-up integer division:

- When `claimants <= 1`, price MUST be `0`.
- `e = max(claimants, eligible)`.
- For non-equipment items (`owned == nil`), `ownedClamped = itemEff` (`R = 1`).
- For equipment items, `ownedClamped = min(max(0, owned), itemEff)`; `owned == 0` yields `0`.
- `itemEff = max(1, floor(itemLevel))`.
- `num = 100 * (claimants - 1) * ownedClamped`
- `den = max(1, e - 1) * itemEff`
- `price = floor((2 * num + den) / (2 * den))`

Worked price examples:

- Uncontested Need (`claimants = 1`): `0 IP` (`free need`).
- Lightly contested major upgrade (`eligible = 5, claimants = 2, owned = 75, item = 150`): `num = 7500`, `den = 600`, `price = 13 IP`.
- Fully contested sidegrade (`eligible = 4, claimants = 4, owned = 150, item = 150`): `price = 100 IP`.
- Fully contested major upgrade (`eligible = 4, claimants = 4, owned = 75, item = 150`): `price = 50 IP`.
- Non-equipment item (`eligible = 25, claimants = 4, owned = nil`): `num = 300`, `den = 24`, `price = 13 IP`.
- Empty slot or incomplete pair (`owned = 0`): `0 IP` (`free need`).

### 3.3 Owned gear scan

`slotgroups.lua` maps `itemEquipLoc` to `(group, isPair)`:

- Single-slot groups: `HEAD`, `NECK`, `SHOULDER`, `BACK`, `CHEST` (`INVTYPE_CHEST`, `INVTYPE_ROBE`), `WRIST`, `HAND`, `WAIST`, `LEGS`, `FEET`, `OFFHAND` (`INVTYPE_SHIELD`, `INVTYPE_HOLDABLE`, `INVTYPE_WEAPONOFFHAND`), `RANGED` (`INVTYPE_RANGED`, `INVTYPE_RANGEDRIGHT`, `INVTYPE_THROWN`, `INVTYPE_RELIC`).
- Paired groups: `FINGER` (`INVTYPE_FINGER`), `TRINKET` (`INVTYPE_TRINKET`), and `ONEHAND` (`INVTYPE_WEAPON` when `CanDualWield()` is true).
- Main-hand group: `INVTYPE_2HWEAPON`, `INVTYPE_WEAPONMAINHAND`, and `INVTYPE_WEAPON` (when `CanDualWield()` is false; `INVTYPE_WEAPON` also matches `MAINHAND` when comparing a 2H drop against an equipped 1H).
- Excluded (non-equipment): `INVTYPE_BODY` (shirt), `INVTYPE_TABARD`, bags, reagents, recipes, empty string -> returns `(nil, "nonequip")`.

`owned_gear.level(itemId)` scans equipment slots `1..19` (`ItemLocation:CreateFromEquipmentSlot`) and bags `0..4` (`ItemLocation:CreateFromBagAndSlot`, skipping bank). Pieces for which `C_PlayerInfo.CanUseItem` is false are ignored. Effective levels come from `C_Item.GetCurrentItemLevel(loc)` (falling back to `C_Item.GetItemInfo(link)` for bag slots if `GetCurrentItemLevel` returns `nil`), passed through `cost.effectiveItemLevel`. Single-slot groups return the highest level (or `0`); paired groups return the second-highest (or `0` when fewer than two pieces exist). Any unreadable item/cache read returns `(nil, "unknown")`, which keeps Need in the pending "checking" state.

## 4. Eligibility, Facts, and Host Re-Check

`eligibility.tiers(filter, facts, itemId)` governs which tiers are clickable. Roll (`R`) and Pass (`X`) are always enabled. An empty filter opens Need and disables Greed; a non-empty filter opens Need and Greed according to its rules (class/spec, primary professions, recipe skill/level/known, collectible ownership, and `wear` via `C_PlayerInfo.CanUseItem`). An unreadable owned level (`facts.ownedUnknown == true`) marks Need pending ("checking") even on an unrestricted item, and `filter_retry.lua` re-reads and re-sends `FACTS` once resolved.

`facts_wire.lua` encodes 9 fields as tri-state (`1`, `0`, `?`) or numeric values: `classToken`, `specName`, `level`, `professions` (`Name:skill` comma list), `knowsSpell`, `owns`, `canUse`, `ownedLevel` (`-` non-equip, `?` unknown, integer `>= 0`), and `avgIlvl`. Every `FACTS` and `DECLARE` payload MUST stay at or under `255` bytes including `Hoardmark` prefix and `drawId`.

The host stores the latest fact set per voter from `FACTS` (frozen at draw start for pricing) and `DECLARE` (fresh at vote time). `eligibility.hostAllows` rebuilds a pure facts table from the reported set, evaluates `eligibility.evaluate`, rejects only when the result fails with no pending rule, verifies reported class and level against the live roster (`UnitClass`, `UnitLevel`), holds declarations when roster class is unreadable/sealed until lock, and accepts unknown non-roster facts while flagging the row `unverified` (`"U"` in `CLOSE`). `eligible` counts respondents whose latest facts leave Need open; `claimants` counts accepted Need rows.

## 5. Election

`election.run(rows, rng)` takes `{ voter, tier, tickets }` rows and an RNG `rng(1, S)` (defaulting to `ns.draw.random`):

1. Select the highest ranked tier present (`N = 3 > G = 2 > R = 1`); Pass (`X`) rows MUST never win.
2. Sort all claimants in that tier ascending by canonical `voter` byte order.
3. Assign tickets: `tickets.weight(preDrawIP)` for Need, `1` for Greed and Roll. Build cumulative prefix sums up to `S`.
4. Draw one integer `u = rng(1, S)` and elect the first claimant whose prefix sum is `>= u`.
5. Return `{ winner, tier, u, S, pool }` so `election.replay(pool, u)` deterministically reproduces `winner` on every client.

Worked example: Alice (`0 IP`, `100` tickets) and Bob (`100 IP`, `33` tickets) both claim Need. Sorted order `[Alice, Bob]`, prefix sums `[100, 133]`, `S = 133`. Draw `u = 101` elects Bob.

## 6. Mutations

Only the Master Looter MAY mutate standings. Open draws block `adjust`, `newSession`, and `importSwap`, while allowing `award`. Limits: reason `1..80` chars (`REASON_MAX = 80`); amount whole `1..50000` (`AMOUNT_MAX = 50000`); step default `100`, clamped `1..10000`; presets `{ "Correction", "Loot received", "Import baseline" }`.

- **Award**: `mut.award(winner, tier, price, link)` charges `price` for Need only (`0` for Greed/Roll), logs category `award` with delta `"+N IP"`, `"free need"`, `"free greed"`, or `"free roll"`, and broadcasts `VALIDATE`.
- **Adjust**: `mut.adjust(name, delta, reason)` applies signed integer IP delta clamped at `0`, logs category `adjust`, and broadcasts `ADJUST`.
- **New session**: `mut.newSession(reason)` zeroes `ip` across every stored row (absent members included), stamps `sessionStart = serverTime`, records the `SESSION` watermark, logs category `session` with delta `"IP 0"`, and broadcasts `OP = SESSION`.
- **Import swap**: `mut.importSwap(rows, reason, present, sessionStart)` replaces rows onto a new epoch (`seq = 1`), clears logs and watermarks, adopts `sessionStart`, logs category `import`, and broadcasts `OP = IMPORT` plus a present-subset `STATEFULL`.

## 7. Transport, Privacy, and Wire Replication

- Prefix `Hoardmark`, tag `HDM1`. Legacy `LootRoll` / `LRR1` frames MUST be ignored.
- Group traffic travels on `PARTY`, `RAID`, or `INSTANCE_CHAT`. Private draw traffic (`FACTS`, `DECLARE`, `ACK`) travels via `SendAddonMessage(prefix, text, "WHISPER", target)` through `sync_tx.lua` (`LANE_VOTE = 1`, sharing the token bucket).
- `ns.onAddonMessage` MUST accept `WHISPER` strictly for `FACTS`, `DECLARE`, and `ACK` when `ns.resolveSender` maps the sender into the current group, and drop every other whisper.
- `TALLY` is removed. `draw.fields` MUST omit tally rows while `phase == "open"`, so peers and late joiners never see votes before seal.
- Voters set `myTier` only upon `ACK`. If no `ACK` arrives within `DECLARE_WAIT = 5s`, `peerstate` resends `DECLARE` once on the group channel; `drawhost` treats duplicate declarations idempotently.
- `CLOSE` broadcasts `drawId, winner, winnerTier, u, S, eligible, claimants, price` followed by rows `voter~tier~tickets~owned~flags`.
- `STATEFULL` carries `nonce, epoch, seq, importEpoch, partial, sessionStart, watermarks` followed by `Name~ip` rows.
- `VALIDATE` carries `drawId, epoch, seq, target, tier, charged, ipAfter, time, actor, link`.
- `ADJUST` carries `epoch, seq, "IP", actor, target, delta, reason` followed by `Name~ip` rows.
- `OP` carries `epoch, seq, op, actor, reason, importEpoch, sessionStart`.
- `QUEUESTATE` carries 9 fields per item (`link, itemId, specs, professions, recipe, collect, note, name, quality`) with no cost field.

## 8. Import and Export Strings

`importexport.HEADER` MUST be `LVR1:`, `FOREIGN_HEADER` MUST be `FVR1:`, `VERSION` MUST be `2`, `NAME_MAX` MUST be `64`, `VALUE_MAX` MUST be `99999999`.

`ie.build(kind)` writes `{ v = 2, k, epoch, partial, sessionStart, standings }` where each standing row is `{ n = "Name-Realm", i = IP }`. Kind `"A"` adds `templates` and `logs` (without any removed fields). Any version other than `2` (including `v = 1`) MUST be rejected with `"unsupported version <v>"` before live state changes.

## 9. Determinism and Safety Properties

- Weighted replay determinism: `election.replay(pool, u)` reproduces `winner` identically on every client.
- Tier dominance: any `N` beats any `G`, and any `G` beats any `R`.
- Ticket bounds: `weight(ip)` stays integer `>= 1` and monotonically non-increasing; Greed and Roll use `1` ticket.
- Price bounds: `cost.price` stays integer in `0..100`; `claimants <= 1` or `owned == 0` yields `0` (`free need`).
- Privacy: zero votes leak on group channels while open unless a voter triggers the single `5s` unacknowledged fallback; open `STATE` carries zero tally rows.
- Idempotency: duplicate `DECLARE`, `VALIDATE`, `ADJUST`, and `OP` messages never double-apply.
- Secret safety: every `UnitClass`, `UnitFullName`, `UnitAffectingCombat`, and item read fails closed via `ns.readable`.

## 10. Reference Constants

| Constant | Value |
| --- | --- |
| `Interface` | `16001` |
| `DEFAULT_IP` | `0` |
| `TICKETS BASE / K / MIN` | `100 / 50 / 1` (`5000 / (IP + 50)`) |
| `PRICE RANGE` | `0..100` |
| `DECLARE_WAIT` | `5s` |
| `ANOMALY_SPAN` | `50` |
| `DEFAULT_REQ_LEVEL` | `60` |
| `REASON_MAX / AMOUNT_MAX` | `80 / 50000` |
| `STEP_DEFAULT / STEP_MAX` | `100 / 10000` |
| `LVR1 VERSION / NAME_MAX / VALUE_MAX` | `2 / 64 / 99999999` |
| `TIER_RANK` | `N 3, G 2, R 1` |
