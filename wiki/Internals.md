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
| Ledger | `profilebind` (sticky per-character profile binding), `session`, `tickets`, `logs`, `cost` (effective level + seal pricing), `mutations`, `mutwire`, `importexport`, `backups` (local 3-entry pre-mutation ring), `templates`, `data/items`, `data/professions` |
| Draw | `queue`, `lootintake`, `eligibility_facts`, `slotgroups`, `owned_gear`, `eligibility`, `filter_retry`, `election`, `draw`, `drawseal`, `drawhost`, `audit`, `peerstate`, `announcer` |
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

Before `mut.wholeDb` (New session) or `mut.importSwap` (Import) mutates the profile, `backups.save(kind, reason)` (`backups.lua`) snapshots `{ time, kind, reason, envelope = importexport.build("A") }` at the head of `state.backups`, capped at `3` entries. Backups are local to the active profile, survive `/reload`, and are never included in `session.snapshot` or wire replication. Measured size for 3 full backups (60 tracked players and a full 200-entry log window each): `225,438` bytes (`~220 KB`) as SavedVariables Lua tables on disk and `~13,108` bytes (`~13 KB`) Deflate+Base64 encoded, well below `1 MB`.

## Identity

Characters are keyed `Name-Server`, built from the two values `UnitFullName` returns; when a unit has no server value the key takes the local player's own server component, never the internal `GetNormalizedRealmName()` id (the real client's id differs from the component names carry). Senders arrive in several forms: the real client presents addon senders space-joined (`First Second`), while the stored key is hyphen-joined (`First-Second`). `ns.resolveSender` is the one resolution: it compares keys ignoring case and treating each hyphen or whitespace run as the same separator, and a bare first name matches only when exactly one member carries it. `ns.onAddonMessage` resolves once and hands the router the canonical roster name, so no handler sees a raw sender. Unit reads that the client seals fail closed through `ns.readable`.

## Profile binding

Each character remembers the standings profile key it last bound in `HoardmarkChar.lastKey` (`SavedVariablesPerCharacter`). `profilebind.lua` separates the pure reading (`profilebind.reading`) and transition (`profilebind.plan` -> `bind`, `loading`, `keep`, `switch`, `defer`) from the live driver. Only a settled reading (`IsInGuild() == false` -> local key, or a non-empty `GetGuildInfo("player")` -> guild key) can change the bound key. When `IsInGuild()` is true but `GetGuildInfo("player")` is still empty at load: a character with a remembered key binds it immediately without touching a local profile; a first load without a remembered key stays on an inert fresh state (`session.loading = true`), displays a loading status in Standings, refuses ledger mutations and draw starts with `"standings are loading"`, and prints one notice after 30 seconds advising a reload if guild data stays unavailable. The driver re-checks on `PLAYER_LOGIN`, `PLAYER_GUILD_UPDATE` (`player`), a 2-second timer for the first 20 seconds, and every 30 seconds while loading. Leaving a remembered guild key for the local key (`IsInGuild() == false`) additionally needs that reading to hold for `15` seconds (`LEAVE_WINDOW`; the plan result is `hold` until then), so a brief false reading at load never moves a guild character; any other reading resets the clock. A settled key change waits for any open draw (`DRAW_FINISHED` / `DRAW_CANCELLED`), announces once naming both profiles, dispatches `PROFILE_BOUND` to refresh views, and never deletes the old profile. `profilebind.lua` is the single source of the key formats (`profilebind.guildKey`, `profilebind.localKey`).

## Draw lifecycle

Every valid Hoardmark message received from a resolved group member (`HELLO`, `FACTS`, `DECLARE`, `ILVL`, `VER`, etc.) marks that sender as a handshake respondent via `peerstate.markPresent` inside `ns.onAddonMessage`, so a reloaded or newly assigned Master Looter rebuilds its voting set without waiting for another roster change. `drawhost.start` opens one draw, records `d.openedAt`, and omits tally rows from open `START`/`STATE` frames. Early lock on `draw.allDeclared()` waits for a `3`-second settle window (`draw.SETTLE = 3`) from `d.openedAt` so replies in flight join the respondent pool before unanimity can lock the draw (the zero-countdown expiry lock is unchanged). Each client reads its local facts and owned gear (`owned_gear.lua`), whispers `FACTS` once known (retrying via `filter_retry.lua`), and whispers `DECLARE` with fresh facts when voting. `drawhost.accept` re-evaluates the item filter through `eligibility.hostAllows` (verifying class and level against the live roster, holding unreadable classes until lock, flagging unknown non-roster facts `unverified`), records incoming facts first, holds Need declarations on equipment items when the voter's owned level is still unknown until a `FACTS` reply arrives or lock drops them, and whispers `ACK` (accepted or reason). If no `ACK` arrives within `5s`, `peerstate` resends `DECLARE` once on the group channel. At lock (`drawseal.lua`), the host runs `election.run` (weighted Need tickets `max(1, floor(5000 / (IP + 50)))`, uniform `1` ticket for Greed and Roll) and computes `cost.price(claimants, eligible, cost.ownedArg(owned, itemHasSlot), itemLevel)` (so an unknown winner level prices at full replacement `R = 1`, never `0`). For a present winner, `drawhost.lock` records the award via `ns.mut.award` first and broadcasts `CLOSE` followed by `VALIDATE` and the chat announce only after the ledger accepts it; if `ns.mut.award` refuses, `drawhost.lock` cancels the draw unsealed (`host.cancel("award refused: ...")`), re-queues the item at the front, and stops the queue without sending `CLOSE`. Winnerless draws broadcast `CLOSE` then `DISMISS`. On every `CLOSE`, non-host clients run `audit.check(d, complete)` (`audit.lua`): replaying the winner from published tickets and `u`, recomputing Need price when item slot metadata is readable, and comparing Need row tickets against local standings when the client's ledger is complete and its sequence number matches `d.startSeq` (recorded on draw open and carried across `STATE` refreshes). Any difference prints one local notice (`audit mismatch on <link>: ...`) and dispatches `DRAW_AUDIT_MISMATCH` while still applying the host's published result. `cancel` aborts unsealed and re-queues at head on leave, offline, combat, loot-method change, or award refusal.

Residual self-report trust boundary: clients self-report non-roster facts (professions, recipes, collectibles, and owned gear level). A modified client could still report an empty slot (`0`) for an equipment item; the `CLOSE` audit record publishes every voter's reported `owned` level and `unverified` flag so officers can spot-check.

## The development override

`dev.lua` injects `ns.hostOverride`; `group.lua` reads only that injected table and never imports the file, so deleting `dev.lua` and its `.toc` line is the whole release step and breaks nothing.
