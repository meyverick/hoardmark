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
| Platform | `core`, `group` (identity and host authority), `protocol` (wire), `sync_tx` (pacer), `sync` (replicas), `recovery`, `combat` |
| Ledger | `session`, `logs`, `cost`, `mutations`, `mutwire`, `importexport`, `templates`, `data/items`, `data/professions` |
| Draw | `queue`, `lootintake`, `eligibility`, `election`, `draw`, `drawhost`, `peerstate`, `announcer` |
| Design system (8 templates) | `style`, `motion`, `palette`, `layout`, `widgets`, `widgets_more`, `focus`, `legend` (`media/*.tga`) |
| Tool window & HUD | `toolwindow`, `toolwindow_rail`, `toolwindow_focus`, `standings_rows`, `standings_confirm`, `standings_inspector`, `standings_view`, `logs_view`, `create_rows`, `create_view`, `config_view`, `chipgrid`, `tagpanel`, `importexport_view`, `tooltips`, `sound`, `settings`, `minimap` (`HoardmarkBeacon`), `recovery_prompt`, `slash`, `actions` |
| Vote strip | `votecard`, `votecard_shell`, `votecard_tiers`, `votecard_view`, `votecard_focus` |
| Development only | `dev` (host override; delete with its `.toc` line before release) |

## Wire protocol `LRR1`

Prefix `Hoardmark`, group channels only (`PARTY`, `RAID`, `INSTANCE_CHAT`), every message at or under 255 bytes, fields `%`-escaped and `|`-delimited. Single-message kinds are `HELLO`, `DECLARE`, `TALLY`, `REQSTATE`, `REQLOGS`, `COMBAT_ENTER` and `COMBAT_EXIT`. Every other kind (`START`, `STATE`, `CLOSE`, `VALIDATE`, `DISMISS`, `REROLL`, `ADJUST`, `OP`, `LOGENTRY`, `STATEFULL`, `QUEUESTATE`, `LOGSYNC`, `COMBAT_RESUME`) always travels chunked: the fields are joined into one byte string, sliced to fit, and reassembled by sender and nonce.

Trust: the router accepts control traffic only from the resolved Master Looter, except `STATE`, `STATEFULL`, `QUEUESTATE` and `LOGSYNC` replies that carry a nonce this client solicited. `HELLO`, `DECLARE`, `REQSTATE`, `REQLOGS` and the combat hints are open requests. The host validates every declaration itself.

The paced sender has three lanes (tally, control, logs), a burst of 6 and a refill of 4 a second, exponential backoff on throttle or lockdown results, a pause while the client restricts addon traffic, and a per-sender request limit.

## Versioning

Every mutation takes the next `seq` under the current `epoch`. A claiming host or verified recovery sets its epoch to `max(local, highest verified) + 1`; every other client adopts the host's epoch exactly; non-host claims never raise it. `seq` stays monotonic across epoch changes so row stamps compare within one chain; only an import restarts it, after clearing every older row. Adoption merges rows, stamps adopted rows with the snapshot's `seq` and never deletes absent rows unless the snapshot carries a newer `importEpoch`. Whole-database operations replicate as single `OP` messages and are replayed onto older rows only, with snapshot watermarks covering operations that aged out of the log.

## Identity

Characters are keyed `Name-Realm`, built from `UnitFullName` with `GetNormalizedRealmName()` as the fallback, so surnamed characters never merge with a realm and cross-realm duplicates never merge with each other. Unit reads that the client seals fail closed through `ns.readable`.

## Draw lifecycle

`drawhost.start` opens one draw, `accept` checks a declaration, `lock` elects, seals, charges at seal and advances or stops, `cancel` aborts unsealed and re-queues at head on leave, offline, combat, or method change. `peerstate` mirrors the draw on every other client and never elects. A declaration that arrives before its sender's `HELLO` is held up to 2.5 seconds until presence lands instead of dropping; a peer whose row is still missing after 5 seconds, or at lock, clears its vote, prints why, and may declare again. A peer stuck in Locking for five seconds asks for the state, rate-limited.

## The development override

`dev.lua` injects `ns.hostOverride`; `group.lua` reads only that injected table and never imports the file, so deleting `dev.lua` and its `.toc` line is the whole release step and breaks nothing.
