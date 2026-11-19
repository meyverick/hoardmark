---
okf_version: "0.2"
type: WikiPage
title: "Hoardmark: Internals"
tier: advanced
generated: { by: "agent:coding-agent", at: "2026-11-14T00:00:00Z" }
status: stable
---

# Internals

## Layout

One shared table, `_G.Hoardmark`, created by `core.lua`; every file reads it back at its top. Files load in `.toc` order and tests load them through `tests/stub.lua` in that same order. Views own widgets, `*_focus` files own zones and legends, and pure helpers carry the logic so tests need no frames.

| Layer | Files |
| --- | --- |
| Platform | `core`, `group` (identity and host authority), `protocol` (wire), `facts_wire` (tri-state fact codec), `sync_tx` (pacer + whisper targeting), `sync` (replicas), `recovery`, `combat` |
| Ledger | `session`, `tickets`, `logs`, `cost` (effective level + seal pricing), `mutations`, `mutwire`, `importexport`, `templates`, `data/items`, `data/professions` |
| Draw | `queue`, `lootintake`, `eligibility_facts`, `slotgroups`, `owned_gear`, `eligibility`, `filter_retry`, `election`, `draw`, `drawseal`, `drawhost`, `peerstate`, `announcer` |
| Design system (8 templates) | `style`, `motion`, `palette`, `layout`, `widgets`, `widgets_more`, `focus`, `legend` (`media/*.tga`) |
| Tool window & HUD | `toolwindow`, `toolwindow_rail`, `toolwindow_focus`, `standings_rows`, `standings_confirm`, `standings_inspector`, `standings_view`, `logs_view`, `create_rows`, `create_panes`, `create_view`, `config_view`, `chipgrid`, `tagpanel`, `importexport_view`, `tooltips`, `sound`, `settings`, `minimap` (`HoardmarkBeacon`), `recovery_prompt`, `slash`, `actions` |
| Vote strip | `votecard`, `votecard_shell`, `votecard_tiers`, `votecard_view`, `votecard_focus` |
| Development only | `dev` (host override; delete with its `.toc` line before release) |

## Wire protocol `HDM1`

Prefix `Hoardmark`, tag `HDM1` (legacy `LootRoll` / `LRR1` frames are ignored). Group broadcasts travel on `PARTY`, `RAID`, or `INSTANCE_CHAT`; private draw traffic (`FACTS`, `DECLARE`, `ACK`) travels on `"WHISPER"` targeted to the Master Looter or voter. Every message stays at or under 255 bytes, `%`-escaped and `|`-delimited. Single-message kinds are `HELLO`, `FACTS`, `DECLARE`, `ACK`, `REQSTATE`, `REQLOGS`, `COMBAT_ENTER`, `COMBAT_EXIT`, `ILVL`, `VER`, `REQILVL`, and `REQVER` (`TALLY` is removed). Chunked kinds are `START`, `STATE`, `CLOSE`, `CANCEL`, `VALIDATE`, `ADJUST`, `OP`, `LOGENTRY`, `STATEFULL`, `QUEUESTATE`, `LOGSYNC`, and `COMBAT_RESUME`.

Trust: `ns.onAddonMessage` accepts `WHISPER` strictly for `FACTS`, `DECLARE`, and `ACK` from a sender `ns.resolveSender` places in the current group, dropping every other whisper. The router accepts control traffic only from the resolved Master Looter, except `STATE`, `STATEFULL`, `QUEUESTATE`, and `LOGSYNC` replies carrying a solicited nonce. `HELLO`, `FACTS`, `DECLARE`, `REQSTATE`, `REQLOGS`, combat hints, `ILVL`, and `VER` are accepted from any group member; `ACK`, `REQILVL`, and `REQVER` require the Master Looter.

The paced sender (`sync_tx.lua`) has three lanes (`LANE_VOTE = 1`, `LANE_CONTROL = 2`, `LANE_LOGS = 3`), supports targeted `"WHISPER"` items sharing the same token bucket (burst 6, refill 4/s), exponential backoff on throttle or lockdown, a restriction pause, and per-sender request limits.

## Item level and version presence

The Master Looter keeps one entry per present raider (`ns.ilvl`): latest reported overall level as current and the highest seen this session as max, plus the reported addon version and arrival time. The map is rebuilt every session and never persisted or snapshotted: leaving the group clears it, and late evidence is covered by pulls, never by stored rows.

Members broadcast `ILVL` when `PLAYER_AVG_ITEM_LEVEL_UPDATE` fires with a changed `%.2f` value above zero (warmup zeros stay silent), once on joining the group, and on every `REQILVL`; they answer `REQVER` with `VER`. The host pulls both on login and on loot-method takeover, and Sync/Verify open a five-second window after which silent members render waiting or no-addon marks. Duplicate pull nonces are answered once (last eight remembered). Reports are format-checked only (positive level under 100000, strict `MAJOR.MINOR.PATCH` for versions, unknown versions never move the group max) on the honest-reporter assumption, and never feed slot pricing directly (owned gear is scanned per slot group by `owned_gear.lua`).

## Versioning

Every mutation takes the next `seq` under the current `epoch`. A claiming host or verified recovery sets its epoch to `max(local, highest verified) + 1`; every other client adopts the host's epoch exactly; non-host claims never raise it. `seq` stays monotonic across epoch changes so row stamps compare within one chain; only an import restarts it, after clearing every older row. Adoption merges `Name~ip` rows, stamps adopted rows with the snapshot's `seq`, adopts `sessionStart`, and never deletes absent rows unless the snapshot carries a newer `importEpoch`. Whole-database operations (`SESSION`, `IMPORT`) replicate as single `OP` messages carrying `sessionStart` and replay onto older rows only, with snapshot watermarks covering operations that aged out of the log.

## Identity

Characters are keyed `Name-Server`, built from the two values `UnitFullName` returns; when a unit has no server value the key takes the local player's own server component, never the internal `GetNormalizedRealmName()` id (the real client's id differs from the component names carry). Senders arrive in several forms: the real client presents addon senders space-joined (`First Second`), while the stored key is hyphen-joined (`First-Second`). `ns.resolveSender` is the one resolution: it compares keys ignoring case and treating each hyphen or whitespace run as the same separator, and a bare first name matches only when exactly one member carries it. `ns.onAddonMessage` resolves once and hands the router the canonical roster name, so no handler sees a raw sender. Unit reads that the client seals fail closed through `ns.readable`.

## Draw lifecycle

`drawhost.start` opens one draw and omits tally rows from open `START`/`STATE` frames. Each client reads its local facts and owned gear (`owned_gear.lua`), whispers `FACTS` once known (retrying via `filter_retry.lua`), and whispers `DECLARE` with fresh facts when voting. `drawhost.accept` re-evaluates the item filter through `eligibility.hostAllows` (verifying class and level against the live roster, holding unreadable classes until lock, flagging unknown non-roster facts `unverified`) and whispers `ACK` (accepted or reason). If no `ACK` arrives within `5s`, `peerstate` resends `DECLARE` once on the group channel. At lock (`drawseal.lua`), the host runs `election.run` (weighted Need tickets `max(1, floor(5000 / (IP + 50)))`, uniform `1` ticket for Greed and Roll), computes `cost.price(claimants, eligible, owned, itemLevel)`, charges Need winners, broadcasts `CLOSE` with the full audit record (`u`, `S`, `eligible`, `claimants`, `price`, and `voter~tier~tickets~owned~flags` rows), and seals via `VALIDATE`. `cancel` aborts unsealed and re-queues at head on leave, offline, combat, or loot-method change.

## The development override

`dev.lua` injects `ns.hostOverride`; `group.lua` reads only that injected table and never imports the file, so deleting `dev.lua` and its `.toc` line is the whole release step and breaks nothing.
