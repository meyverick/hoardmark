**[Home](Home)** / **Architecture & Reference** / **Internals**

Runtime module layout, `HDM1` addon wire protocol, version presence, ledger epoching, profile binding, draw lifecycle, and tag editor internals.

## Contents

* [Layout](#layout)
* [Wire protocol `HDM1`](#wire-protocol-hdm1)
* [Item level and version presence](#item-level-and-version-presence)
* [Versioning](#versioning)
* [Identity](#identity)
* [Profile binding](#profile-binding)
* [Draw lifecycle](#draw-lifecycle)
* [Engine API consumed by the Create/Config UI](#engine-api-consumed-by-the-createconfig-ui)
* [Handoff API consumed by the overlay](#handoff-api-consumed-by-the-overlay)
* [Tag editor](#tag-editor)
* [The development override](#the-development-override)

## Layout

One shared table, `_G.Hoardmark`, created by `core.lua`; every file reads it back at its top. Files load in `.toc` order and tests load them through `tests/stub.lua` in that same order. Views own widgets, `*_focus` files attach `PadNav` options, and pure helpers carry the logic so tests need no frames. The headless stub is kind-faithful (`tests/stub_frames.lua`): FontString, Texture, MaskTexture and Line objects carry only the methods their kind has on the client (Region anchoring/visibility plus their own text or texture surface) -- FontStrings deliberately have no `SetScript`, `EnableMouse` or child-creation methods, because the real client throws `attempt to call method 'SetScript' (a nil value)` there; Animation and AnimationGroup objects carry the ScriptObject surface (`SetScript`/`GetScript`/`HookScript`/`HasScript`, per the raw WidgetAPI hierarchy) but no mouse or frame methods; there is no permissive `__index` fallback absorbing unknown calls. The other addons' own test stubs (GuildTax, Repute, UIGallery, CompanionSquares, and the remaining workspace addons) remain permissive frame doubles -- making them kind-faithful is a follow-up, not part of this change.

| Layer | Files |
| --- | --- |
| Platform | `core`, `group` (identity and host authority), `protocol` (wire), `facts_wire` (tri-state fact codec), `sync_tx` (pacer + whisper targeting), `sync` (replicas), `recovery`, `combat` |
| Ledger | `profilebind` (sticky per-character profile binding), `session`, `tickets`, `logs`, `cost` (effective level + seal pricing), `mutations`, `mutwire`, `importexport`, `backups` (local 3-entry pre-mutation ring), `templates`, `itemcatalog` (lazy-decoded sealed Rare+ catalog fed by generated `data/items_*.lua` shards), `data/professions` |
| Draw | `queue`, `lootintake`, `eligibility_facts`, `slotgroups`, `owned_gear`, `eligibility`, `filter_retry`, `election`, `draw`, `drawseal`, `drawhost`, `audit`, `peerstate`, `announcer` |
| Handoff delivery | `handoff` (persisted delivery state), `trade` (bag-and-trade delivery), `lootassign` (1-click corpse assignment) |
| FlareUI engine (6 adopted modules) | `style`, `layout`, `chrome`, `controls`, `rows`, `padnav` (`media/*.tga` clean-room textures) |
| Tool window & HUD | `toolwindow`, `toolwindow_rail`, `toolwindow_focus`, `standings_rows`, `standings_confirm`, `standings_inspector`, `standings_toolbar`, `standings_view`, `logs_view`, `create_rows`, `create_panes`, `create_view`, `config_view`, `chipgrid`, `tagpanel`, `tagpanel_rules`, `tagpanel_specs`, `importexport_view`, `tooltips`, `sound`, `settings`, `minimap` (`HoardmarkMinimapButton` + `AddonCompartment`), `recovery_prompt`, `slash`, `actions` |
| Vote overlay | `votecard`, `votecard_shell`, `votecard_tiers`, `votecard_view`, `votecard_focus` |
| Development only | `dev` (host override; excluded from CurseForge packages via `#@do-not-package@` in `Hoardmark.toc` and `.pkgmeta`) |

## Wire protocol `HDM1`

Prefix `Hoardmark`, tag `HDM1` (legacy `LootRoll` / `LRR1` frames are ignored). Group broadcasts travel on `PARTY`, `RAID`, or `INSTANCE_CHAT`; private draw traffic (`FACTS`, `DECLARE`, `ACK`) travels on `"WHISPER"` targeted to the Master Looter or voter. Every message stays at or under 255 bytes, `%`-escaped and `|`-delimited. Single-message kinds are `HELLO`, `FACTS`, `DECLARE`, `ACK`, `REQSTATE`, `REQLOGS`, `COMBAT_ENTER`, `COMBAT_EXIT`, `ILVL`, `VER`, `REQILVL`, and `REQVER` (`TALLY` is removed). Chunked kinds are `START`, `STATE`, `CLOSE`, `CANCEL`, `VALIDATE`, `ADJUST`, `OP`, `LOGENTRY`, `STATEFULL`, `QUEUESTATE`, `LOGSYNC`, and `COMBAT_RESUME`.

Trust: `ns.onAddonMessage` accepts `WHISPER` strictly for `FACTS`, `DECLARE`, and `ACK` from a sender `ns.resolveSender` places in the current group, dropping every other whisper. The router accepts control traffic only from the resolved Master Looter, except `STATE`, `STATEFULL`, `QUEUESTATE`, and `LOGSYNC` replies carrying a solicited nonce. `HELLO`, `FACTS`, `DECLARE`, `REQSTATE`, `REQLOGS`, combat hints, `ILVL`, and `VER` are accepted from any group member; `ACK`, `REQILVL`, and `REQVER` require the Master Looter.

The paced sender (`sync_tx.lua`) has three lanes (`LANE_VOTE = 1`, `LANE_CONTROL = 2`, `LANE_LOGS = 3`), supports targeted `"WHISPER"` items sharing the same token bucket (burst 6, refill 4/s), exponential backoff strictly on transient throttle/lockdown results (`AddonMessageThrottle`, `ChannelThrottle`, `AddOnMessageLockdown`) while dropping permanent send failures (`TargetOffline`, `GeneralError`, etc.) via optional `onDrop` callbacks without stalling lanes, a restriction pause, multi-chunk `coalesceAll`, and per-sender request limits (`REQ_LIMIT = 8` per `3s`). On `GROUP_ROSTER_UPDATE`, `protocol.pruneAssembly()` clears only partial chunk assemblies from departed senders, keeping in-flight broadcasts from current group members intact.

## Item level and version presence

The Master Looter keeps one entry per present raider (`ns.ilvl`): latest reported overall level as current and the highest seen this session as max, plus the reported addon version and arrival time. The map is rebuilt every session and never persisted or snapshotted: leaving the group clears it, and late evidence is covered by pulls, never by stored rows.

Members broadcast `ILVL` when `PLAYER_AVG_ITEM_LEVEL_UPDATE` fires with a changed `%.2f` value above zero (warmup zeros stay silent), once on joining the group, and on every `REQILVL`; they answer `REQVER` with `VER`. The host pulls both on login and on loot-method takeover, and Sync/Verify open a five-second window after which silent members render waiting or no-addon marks. Duplicate pull nonces are answered once (last eight remembered). Reports are format-checked only (positive level under 100000, strict `MAJOR.MINOR.PATCH` for versions, unknown versions never move the group max) on the honest-reporter assumption, and never feed slot pricing directly (owned gear is scanned per slot group by `owned_gear.lua`).

## Versioning

Every mutation takes the next `seq` under the current `epoch`. A claiming host or verified recovery sets its epoch to `max(local, highest verified) + 1`; every other client adopts the host's epoch exactly; non-host claims never raise it. `seq` stays monotonic across epoch changes so row stamps compare within one chain; only an import restarts it, after clearing every older row. Staged roll-queue edits bump a monotonic `queueSeq` carried in `QUEUESTATE` (`seq:queueSeq`), replicated via coalesced host broadcasts on `add`/`remove`/`clear`/`move` and mirrored deterministically on peers via `popMatching` on `START` and `pushFront` on `CANCEL`. Crash recovery replies enqueue `STATE` on `LANE_CONTROL` ahead of `STATEFULL`, `QUEUESTATE`, and `LOGSYNC` across a `3.5s` window with `0.75s` sliding chunk activity extension (capped at `SOLICIT_TTL = 10s`), keeping `ns.solicited[nonce]` alive until `SOLICIT_TTL` so trailing `LOGSYNC` pages still append. Requests hitting the host's 3-second `REQSTATE`/`REQLOGS` cooldown schedule a trailing coalesced answer, and open sequence gaps retry every `5s` (`RESYNC_INTERVAL`) until converged. Adoption merges `Name~ip` rows, stamps adopted rows with the snapshot's `seq`, adopts `sessionStart`, and never deletes absent rows unless the snapshot carries a newer `importEpoch`. Whole-database operations (`SESSION`, `IMPORT`) replicate as single `OP` messages carrying `sessionStart` and replay onto older rows only, with snapshot watermarks covering operations that aged out of the log.

Before `mut.wholeDb` (New session) or `mut.importSwap` (Import) mutates the profile, `backups.save(kind, reason)` (`backups.lua`) snapshots `{ time, kind, reason, envelope = importexport.build("A") }` at the head of `state.backups`, capped at `3` entries. Backups are local to the active profile, survive `/reload`, and are never included in `session.snapshot` or wire replication. Measured size for 3 full backups (60 tracked players and a full 200-entry log window each): `225,438` bytes (`~220 KB`) as SavedVariables Lua tables on disk and `~13,108` bytes (`~13 KB`) Deflate+Base64 encoded, well below `1 MB`.

## Identity

Characters are keyed `Name-Server`, built from the two values `UnitFullName` returns; when a unit has no server value the key takes the local player's own server component, never the internal `GetNormalizedRealmName()` id (the real client's id differs from the component names carry). Senders arrive in several forms: the real client presents addon senders space-joined (`First Second`), while the stored key is hyphen-joined (`First-Second`). `ns.resolveSender` is the one resolution: it compares keys ignoring case and treating each hyphen or whitespace run as the same separator, and a bare first name matches only when exactly one member carries it. `ns.onAddonMessage` resolves once and hands the router the canonical roster name, so no handler sees a raw sender. Unit reads that the client seals fail closed through `ns.readable`.

## Profile binding

Each character remembers the standings profile key it last bound in `HoardmarkChar.lastKey` (`SavedVariablesPerCharacter`). `profilebind.lua` separates the pure reading (`profilebind.reading`) and transition (`profilebind.plan` -> `bind`, `loading`, `keep`, `switch`, `defer`) from the live driver. Before inspecting guild status, `profilebind.settled()` requires non-empty `GetNormalizedRealmName()`, non-empty `UnitFactionGroup("player")` (`~= "Neutral"`), and non-empty player identity (`~= "Unknown"` and `~= "unknown"`); until every identity primitive is present, `profilebind.settled()` returns `{ settled = false }` so early `ADDON_LOADED` never creates synthetic `"Realm"`, `"Neutral"`, or `"unknown"` profiles. Only a settled reading (`IsInGuild() == false` -> local key, or a non-empty `GetGuildInfo("player")` -> guild key) can change the bound key. When identity or guild data is still unavailable at load: a character with a remembered key binds it immediately without touching a local profile; a first load without a remembered key stays on an inert fresh state (`session.loading = true`), displays a loading status in Standings, refuses ledger mutations and draw starts with `"standings are loading"`, and prints one notice after 30 seconds advising a reload if data stays unavailable. The driver re-checks on `PLAYER_LOGIN`, `PLAYER_GUILD_UPDATE` (`player`), a 2-second timer for the first 20 seconds, and every 30 seconds while loading. Leaving a remembered guild key for the local key (`IsInGuild() == false`) additionally needs that reading to hold for `15` seconds (`LEAVE_WINDOW`; the plan result is `hold` until then), so a brief false reading at load never moves a guild character; any other reading resets the clock. A settled key change waits for any open draw (`DRAW_FINISHED` / `DRAW_CANCELLED`), announces once naming both profiles, dispatches `PROFILE_BOUND` to refresh views, and never deletes the old profile. `profilebind.lua` is the single source of the key formats (`profilebind.guildKey`, `profilebind.localKey`).

## Draw lifecycle

Every valid Hoardmark message received from a resolved group member (`HELLO`, `FACTS`, `DECLARE`, `ILVL`, `VER`, etc.) marks that sender as a handshake respondent via `peerstate.markPresent` inside `ns.onAddonMessage`, so a reloaded or newly assigned Master Looter rebuilds its voting set without waiting for another roster change. `drawhost.start` opens one draw, records `d.openedAt`, and omits tally rows from open `START`/`STATE` frames. Early lock on `draw.allDeclared()` waits for a `3`-second settle window (`draw.SETTLE = 3`) from `d.openedAt` so replies in flight join the respondent pool before unanimity can lock the draw (the zero-countdown expiry lock is unchanged). Each client reads its local facts and owned gear (`owned_gear.lua`), whispers `FACTS` once known (retrying via `filter_retry.lua`, with a single group-channel fallback on whisper drop or after `5s` unvoted), and whispers `DECLARE` with fresh facts when voting. `drawhost.accept` re-evaluates the item filter through `eligibility.hostAllows` (verifying class and level against the live roster, holding unreadable classes until lock, flagging unknown non-roster facts `unverified`), records incoming facts first, holds Need declarations on equipment items when the voter's owned level is still unknown until a `FACTS` reply arrives or lock drops them, and whispers `ACK` carrying the recorded tier on accept (`"1"`) or the rejection reason (`"0"`). Duplicate `DECLARE`s re-`ACK` the host's recorded tier regardless of requested tier. If a whisper drops or no `ACK` arrives within `5s`, `peerstate` resends `DECLARE` once on the group channel and holds the pending declaration until `CLOSE` or an explicit rejection `ACK`. At lock (`drawseal.lua`), the host runs `election.run` (weighted Need tickets `max(1, floor(5000 / (IP + 50)))`, uniform `1` ticket for Greed and Roll) and computes `cost.price(claimants, eligible, cost.ownedArg(owned, itemHasSlot), itemLevel)` (so an unknown winner level prices at full replacement `R = 1`, never `0`). For a present winner, `drawhost.lock` records the award via `ns.mut.award` first and broadcasts `CLOSE` followed by `VALIDATE` and the chat announce only after the ledger accepts it; if `ns.mut.award` refuses, `drawhost.lock` cancels the draw unsealed (`host.cancel("award refused: ...")`), re-queues the item at the front, and stops the queue without sending `CLOSE`. Winnerless draws broadcast `CLOSE` then `DISMISS`. Peers retain a bounded 4-entry `recentDraws` context across `VALIDATE`/`DISMISS`/`START` so a multi-chunk `CLOSE` completing out of order still executes `audit.check(d, complete)` (`audit.lua`): replaying the winner from published tickets and `u`, recomputing Need price when item slot metadata is readable, and comparing Need row tickets against local standings when the client's ledger is complete and its sequence number matches `d.startSeq` (recorded on draw open and carried across `STATE` refreshes). Any difference prints one local notice (`audit mismatch on <link>: ...`) and dispatches `DRAW_AUDIT_MISMATCH` while still applying the host's published result. `cancel` aborts unsealed and re-queues at head on leave, offline, combat, loot-method change, or award refusal.

Residual self-report trust boundary: clients self-report non-roster facts (professions, recipes, collectibles, and owned gear level). A modified client could still report an empty slot (`0`) for an equipment item; the `CLOSE` audit record publishes every voter's reported `owned` level and `unverified` flag so officers can spot-check.

Offline and combat changes to that lifecycle: `drawhost.clearUnits()` no longer blocks a start on offline members, `draw.respondentNames()` counts only respondents whose live token reads connected (guarded by `ns.readable`, so a sealed read still counts), and `drawhost.checkRoster()` prunes leavers and disconnects (respondent, tally and facts) without cancelling while any online respondent remains, so quorum recounts over whoever is left. Losing every online respondent keeps the historical cancel (requeue at head, `DRAW_CANCELLED`, queue `STOPPED`). Combat starting during an open host draw cancels it into `WAITING_COMBAT` (item back at the front, chat line `Draw paused for combat; will restart at 60s when combat clears`); `combat.poll()` with no live combat, host authority, `WAITING_COMBAT`, no open draw and a non-empty queue calls `drawhost.startQueue()` again at a fresh `draw.DURATION` (60s), and `drawhost.stopAutoResume()` / `/hoardmark stop` drops `WAITING_COMBAT` back to `STOPPED`. `drawhost.advance()` captures the queue count before dispatching `DRAW_FINISHED`, so drops flushed by `lootintake.flushBuffer()` at chain end wait in the queue for verification instead of auto-opening as the next draw.

## Engine API consumed by the Create/Config UI

Wave-2 UI (`create_*`, `config_view`, handoff surfaces) consumes exactly the names below; signatures and return shapes are the contract, and anything not listed is private. Registration is `ns.on(event, handler)`; `ns.dispatch(event, ...)` runs handlers in registration order and is a safe no-op for events with none registered (including the trade events registered in wave 1, whose handlers arrive with the handoff wave).

### `ns.lootintake` (loot staging and automatic intake)

| Name | Signature and returns |
| --- | --- |
| `list` | Array of `{ slot, link, itemId }` for every linked loot slot from the last `LOOT_OPENED` snapshot (all item slots, regardless of host or threshold; coins/non-item slots excluded). Cleared on `LOOT_CLOSED`. |
| `pending` | Map `itemId -> list of { link, filter, note, origin?, sourceGuid? }` cache-miss retries, one waiting occurrence per drop slot (duplicate copies of one itemId in a single corpse each wait and drain independently); automatic occurrences also carry `auto = true`, `fingerprint`, and the `origin = "loot"`/`sourceGuid` drop metadata (see `ns.lootassign`). |
| `unreadable` | Map `link -> true` while item data is uncached. |
| `buffered` | Array of staged items (shape below) looted while a draw was open or the queue was `WAITING_COMBAT`; flushed by `flushBuffer()`. |
| `seen` | Map `fingerprint -> true` of every automatically staged drop this session (corpse-reopen dedup). |
| `itemFacts(link)` | `{ name, quality, itemLevel, requiredLevel, icon, sellPrice, classId, subclassId, inventoryType }`, or `nil` while the client has not cached the item. |
| `stage(link, filter, note, meta?)` | Staged item `{ link, itemId, name, quality, icon, itemLevel, requiredLevel, filter, note, origin?, sourceGuid? }`, or `nil, "item data is not cached yet"` on a cache miss (recorded in `pending`; never stages blind). A `nil` filter resolves the saved override else the shipped default and takes the override note. The optional fourth argument is backward-compatible drop metadata `{ origin = "loot", sourceGuid }` carried onto the staged item and preserved across cache-miss retries; one-to-three-argument calls behave exactly as before. |
| `onLootOpened()` | Re-snapshots `list`; when `ns.canHost()`, stages slots with `GetLootSlotType(slot) == Enum.LootSlotType.Item` and `GetLootSlotInfo` quality `>= GetLootThreshold()`, deduped by opaque `GetLootSourceInfo` fingerprint (per-open `session:<seq>:slot:<slot>:<itemId>:<n>` fallback when the API returns nil), queues them when idle and opens `ns.tool.open("create")` out of combat, or buffers them while busy. No return value. |
| `onLootClosed()` | Clears `list` only (dedup `seen` and `buffered` persist). |
| `drop(link)` | Removes the first matching `list` entry; `true`/`false`. |
| `cursorItem()` | Cursor item link, or `nil` (bag drag-drop source). |
| `onItemInfo(itemId, success)` | `GET_ITEM_INFO_RECEIVED` retry: drains every waiting occurrence for the id in drop order (a failed re-stage keeps its `auto`/`fingerprint` routing and its `origin`/`sourceGuid` on the fresh occurrence); automatic retries route to queue/buffer like a cached drop, then `onReady` fires per staged item. |
| `onReady` | Assignable callback `fn(stagedItem)` (currently the Create inspector), called after any successful pending retry. |
| `flushBuffer()` | `true` when buffered items moved into the queue (queue becomes `STOPPED`, Create opens out of combat); `false` with `buffered` kept while a draw is open, `WAITING_COMBAT`, the queue is non-empty, or combat locks. Auto-called on local `DRAW_FINISHED` with `queue.count() == 0`, and retried by `combat.poll()` once combat clears. |

Subscribes to `LOOT_OPENED`, `LOOT_CLOSED`, `GET_ITEM_INFO_RECEIVED`, `DRAW_FINISHED`. Queue appends broadcast `QUEUESTATE` through `ns.queue` (below) — there is no separate local queue-edit event.

### `ns.queue` (roll queue)

Run states are `STOPPED`, `RUNNING`, `WAITING_COMBAT`, `ENDED` (`ns.queue.WAITING_COMBAT == "WAITING_COMBAT"`). Entries are `{ uid, link, itemId, name, quality, itemLevel, requiredLevel, filter, note }` plus optional host-local `origin`/`sourceGuid` drop metadata (see `ns.lootassign`), with unique `uid`s (duplicate items queue separately). The queue is frozen while a draw is open: `add`/`remove`/`clear`/`move` then return `nil, "a draw is open"`.

| Name | Signature and returns |
| --- | --- |
| `runState()` / `setRunState(state)` | Current state string; setter ignores unknown states and returns the current state. |
| `list()` / `count()` / `seq()` | The live saved entry array (mutate only via the operations), entry count, monotonic `queueSeq`. |
| `add(item)` | Appends a staged item (filter copied/normalized); entry, or `nil, reason`. Host edits broadcast `QUEUESTATE`. |
| `remove(index)` / `clear()` | Removed entry / `true`, or `nil, reason` (`"no such queue position"` for a bad index; `move` preserves the multiset). |
| `move(from, to)` | `true` after reinserting the entry at `to`, or `nil, reason`. |
| `popFront()` / `popMatching(link, itemId)` | Internal draw-open helpers: first entry / first match by link or id, or `nil`. Not frozen. |
| `pushFront(entry)` | Returns an aborted draw's item to the head (bumps `queueSeq`, no return). Callers broadcast `QUEUESTATE`. |
| `replace(list, newSeq)` | Peer replica swap used by sync/recovery. |

### `ns.drawhost` and `ns.draw` (draw lifecycle the UI starts/stops)

| Name | Signature and returns |
| --- | --- |
| `startQueue()` | Opens the front queued entry at a fresh `draw.DURATION = 60`; draw, or `nil, reason` (empty queue, draw open, refusal, combat named by `clearUnits()` — offline members never block). Goes through `ns.actions.start()` for button/slash parity. |
| `clearUnits()` / `clearToStart()` | `nil` when starting is allowed, else the refusal reason string for the lock line. |
| `cancelForCombat()` | Host-only combat interruption: cancels the open draw, `queue.pushFront`, broadcast `CANCEL`, state `WAITING_COMBAT`, chat `Draw paused for combat; will restart at 60s when combat clears`, dispatch `DRAW_CANCELLED(draw)`; `true`, or `nil, "no open draw to cancel"`. `cancelIfOpen()` is the boolean combat-path alias. |
| `stopAutoResume()` | `true` only when `WAITING_COMBAT` dropped to `STOPPED` (host only); otherwise `false`. Also `ns.actions.stop()` (`true`/`false, reason`) and `/hoardmark stop`. |
| `cancel(cause)` | Generic unsealed cancel (requeue at head, `STOPPED`, `DRAW_CANCELLED`); used for award refusal and the zero-respondent roster case. |
| `checkRoster()` | Prunes leavers/offline respondents (see Draw lifecycle); cancels only when zero online respondents remain. |
| `declareSelf(tier, factSet?)` | Host's own declaration through the same acceptance path as whispered votes. |
| `draw.isOpen()` / `draw.phase()` | Open-draw test / `"open"`/`"locked"`/`"locking"`/`"idle"`. |
| `draw.respondentNames()` | Sorted online handshake respondents (group members with a connected token only). |
| `draw.pruneLeavers()` | Drops tally, facts and respondent rows for leavers and disconnected voters. |
| `draw.connected(name)` | Live `UnitIsConnected` read for a respondent token (`false` only on an explicit disconnected read). |
| `draw.allDeclared()` | Unanimity test over `respondentNames()`; `false` when none remain. |
| `combat.poll()` | UI reads `ns.combat.frozen`/`muted`/`flagged`; on clear it auto-restarts `WAITING_COMBAT` and retries `lootintake.flushBuffer()`. |

Events the UI may subscribe to (local `ns.on`): `DRAW_STARTED(draw)`, `DRAW_LOCKED(draw)`, `DRAW_FINISHED()`, `DRAW_CANCELLED(draw)`, `DRAW_TALLY()`, `DRAW_AUDIT_MISMATCH`, `COMBAT_FREEZE`, `COMBAT_UNFREEZE`, `LEDGER_CHANGED`, `ROLE_CHANGED`, `ROLE_LOST`, `PROFILE_BOUND`, `ILVL_CHANGED`, `UI_SHOW`, plus the client events `LOOT_OPENED`, `LOOT_CLOSED`, `GET_ITEM_INFO_RECEIVED(itemId, success)`, `GROUP_ROSTER_UPDATE`, `PLAYER_REGEN_DISABLED`, `PLAYER_REGEN_ENABLED`. `core.lua` also registers `TRADE_SHOW`, `TRADE_PLAYER_ITEM_CHANGED`, `TRADE_ACCEPT_UPDATE`, `TRADE_CLOSED`, `UI_INFO_MESSAGE` (handled by `trade.lua`), plus the optional events `LOOT_SLOT_CLEARED` and `UPDATE_MASTER_LOOT_LIST` (handled by `lootassign.lua`).

### `ns.itemCatalog` (read-only Rare+ catalog)

Shard files are `local _, ns = ...` then `ns.itemCatalog.feed({ "<id>:<quality>:<name>;", ... })` (records sorted ascending by id; `<name>` escapes `\` as `\\` and `;` as `\;`).

| Name | Signature and returns |
| --- | --- |
| `feed(records)` | Buffers one shard's raw record strings; `true`, or `false` as a no-op once decoded/sealed. Never errors on a late feed. |
| `get(id)` | Copy of `{ id, name, quality }` or `nil`; numeric strings accepted. First `get`/`search` decodes lazily and seals. |
| `search(query, limit?)` | Copies sorted ascending by id matching case-insensitive name substring or numeric-id prefix; `limit` defaults to 100; empty query returns `{}`. Idempotent; results are copies. |
| `first(limit?)` | Copies of the first `limit` entries by ascending id; `limit` clamps like `search` (non-number or <1 falls back to 100, capped by store size). Forces the lazy decode on first call and never iterates beyond the returned prefix, so prefix consumers (e.g. the Config empty-query list) are deterministic before and after any search. |
| `encodeRecord(id, quality, name)` / `decodeRecord(record)` | The shard record codec (`decode(encode(x)) == x`); `nil` on malformed input. |
| `decoded()` | `true` once lazy decode has sealed the store. |
| `ns.items` / `ns.itemEntry(id)` / `ns.ATTRIBUTION_URL` | Backwards-compatible decoded entry copies sorted by id (empty until decode), `catalog.get` alias, and `"https://foreverdb.net"`. Template saves/forgets never mutate the catalog. |

## Handoff API consumed by the overlay

`handoff.lua` tracks physical delivery after the seal-time IP charge: `drawhost.lock()` calls `ns.handoff.add` right after `ns.mut.award()` succeeds (charge first, delivery tracking second, before the next draw opens). Entries persist as plain tables on `session.state.pendingHandoffs` (lazily created `{}` on the SavedVariables-bound profile, so they survive `/reload` in order) with fields `{ uid, drawId, link, itemId, name, quality, winner, tier, charged, at, origin?, sourceGuid? }`. A manual or bag-origin self-win creates no entry; a corpse-origin Master Looter self-win still on the corpse does (see S1 under `ns.lootassign`), unless the drop was already bagged to the Master Looter before seal. `lootassign.lua` assigns straight from the open corpse and clears on slot-clear confirmation (see `ns.lootassign` below), while `trade.lua` — unchanged — verifies bag-and-trade delivery on completed trades and drives the one-click bag slotting fallback. The overlay surface is `handoff_view.lua`, loaded after `lootassign.lua`.

### `ns.handoff`

| Name | Signature and returns |
| --- | --- |
| `pending()` / `count()` | The live pending entry array on the saved profile / its length. |
| `find(target)` | Pending entry and index for a uid string or entry table, or `nil`. |
| `add(fields)` | Appends `{ drawId, link, itemId, name, quality, winner, tier, charged, origin?, sourceGuid? }` (`at` defaults to `ns.now()`); entry, or `nil, reason`. Refuses malformed fields. Self-awards refuse (`"self award needs no handoff"`) except a corpse-origin Master Looter self-win (`origin == "loot"`) whose drop was not already bagged to the Master Looter — that one enqueues (S1). The seal path is the only shipped caller. |
| `verifyTrade(partner, offered)` | FIFO-clears entries matching `(ns.sameCharacter(winner, partner), itemId)`, honoring each offered stack `count` (offered items are `{ itemId, count? }`); returns the cleared entries in order, `{}` when nothing matched. Idempotent: a repeat finds only the next FIFO match, if any. Called by `trade.lua` on completion only. |
| `verifyAssign(recipient, itemId, sourceGuid?)` | Corpse-assignment confirmation: FIFO-clears the first entry matching `(recipient, itemId)`, preferring an exact `(recipient, itemId, sourceGuid)` match when both source values are present (duplicate drops from distinct corpses clear in origin order); cleared entry, or `nil`. Called by `lootassign.lua` on `LOOT_SLOT_CLEARED` only. |
| `done(target)` | Manual delivery confirmation: removes the entry, standings and logs untouched. Entry, or `nil, reason`. Host-only and combat-locked (`"Locked in combat"`). |
| `void(target)` | Refund escape hatch: for `charged > 0` calls `ns.actions.adjust(winner, -charged, "Void handoff: " .. name)` (reason truncated to 80 chars; the adjustment broadcasts `ADJUST` and logs as usual), then removes the entry. Entry, or `nil, reason`. Host-only, combat-locked, and refused while a draw is open (`"a draw is open"`); a refused refund keeps the entry pending. |

Event: `HANDOFF_CHANGED(entry, action)` with action `"add"`, `"done"`, `"void"` or `"assign"`, and `HANDOFF_CHANGED(clearedArray, "trade")` after a verified completion clears at least one entry.

### `ns.trade`

| Name | Signature and returns |
| --- | --- |
| `active` | Live trade `{ partner, items }` or `nil`; `items` are `{ slot, itemId, link, count }` for tradable slots 1..6 only (enchant slot 7 is never read). Read-only for the view. |
| `partnerName()` / `partner()` | Canonical partner from secret-guarded `ns.fullName("NPC")` with `TradeFrameRecipientNameText` fallback (canonicalized through `ns.readable`/`ns.canonical`), or `nil` when sealed/unreadable — fail closed, never errors. `partner()` is the active trade's partner. |
| `snapshot()` | Currently offered items (the same array as `active.items`), `{}` outside a trade. |
| `onTradeShow()` | Opens tracking for the resolved partner (or `nil` when fail-closed); returns `active`. |
| `onTradePlayerItemChanged()` / `onTradeAcceptUpdate()` | Re-snapshot slots 1..6; return `active` (or `nil` outside a trade). |
| `onTradeClosed()` | Retains the last snapshot for the `trade.GRACE` (1.5s) window so a completion landing just after close still verifies, clears `active`, returns `nil`. A cancelled trade emits no completion, so its snapshot expires unused. |
| `onUiInfoMessage(errorType, message)` | `true` when the message is `ERR_TRADE_COMPLETE` (via `GetGameMessageInfo(errorType)` or `message == _G.ERR_TRADE_COMPLETE`, both secret-guarded) and a live or in-grace trade was processed: FIFO-clears via `ns.handoff.verifyTrade`, prints one `Handoff delivered: <link> -> <winner>` notice per cleared entry, plays `ns.sound.play("complete")` when anything cleared, then clears the trade. `false` otherwise (including repeats after a completion). |
| `slotItem(entryOrUid)` | One-click slotting: `true` after `C_Container.PickupContainerItem(bag, slot)` (first matching item across bags 0..4 that is neither client-locked per `C_Container.GetContainerItemInfo(bag, slot).isLocked` nor already placed by this addon during the active trade — placed `(bag, slot)` pairs are tracked and cleared on trade close, completion, and new `TRADE_SHOW`, so a second identical won item takes a different bag copy) then `ClickTradeButton(firstFreeSlot)` and a guarded `latch` cue. Refuses with `nil, reason` and a printed `Handoff slot refused: <reason>` line — reasons: `"no such pending handoff"`, `"Locked in combat"`, `"not trading with the winner"`, `"trade controls unavailable"`, `"no free trade slot"`, `"item not in bags"`. Combat-locked. |

Event: `HANDOFF_TRADE_CHANGED(activeOrNil)` on show, every snapshot refresh, close, and completion processing.

### `ns.lootassign` (1-click corpse assignment)

`lootassign.lua` loads immediately after `trade.lua` (before `handoff_view.lua`) and owns hybrid Master Loot delivery from the open corpse: it mirrors `trade.lua`'s role for the corpse window, leaving `handoff.lua` as pure persisted delivery state and `trade.lua` — unchanged — as the bag-and-trade fallback whenever the corpse is closed or the Master Looter already looted the drop to bags. `core.lua` registers `LOOT_SLOT_CLEARED` and `UPDATE_MASTER_LOOT_LIST` in `ns.OPTIONAL_EVENTS` (pcall-guarded like the other loot events) for this module. It subscribes to `LOOT_OPENED`, `UPDATE_MASTER_LOOT_LIST`, `LOOT_SLOT_CLEARED`, and `LOOT_CLOSED`, and maintains a `liveSlots[slot]` cache of `{ slot, itemId, link, sourceGuid, candidates }` (candidates keyed by Master Loot index, canonicalized through `ns.canonical`): rebuilt on corpse open and on candidate-list updates, dropped per slot on `LOOT_SLOT_CLEARED`, and wiped together with the pending-assignment snapshots on `LOOT_CLOSED`. Every client read (`GetLootSlotLink`, `GetLootSourceInfo`, `GetMasterLootCandidate`) goes through `ns.readable` and every name comparison through `ns.sameCharacter`, so sealed values skip slots and candidates and fail closed instead of erroring.

| Name | Signature and returns |
| --- | --- |
| `ASSIGN_TTL` | `5` (seconds): a `GiveMasterLoot` snapshot older than this is ignored at confirmation (see below). |
| `assign(entry)` | Dispatches `GiveMasterLoot(slot, candidateId)` for `findTarget(entry)` directly — no confirmation dialog, combat-locked, `ns.sound.play("latch")` on dispatch, and never clears the entry itself. `true`, or `nil, reason` with a printed `Handoff assign refused: <reason>` line (reasons: `"only the Master Looter can do that"`, `"no such pending handoff"`, `"Locked in combat"`, the `findTarget` reasons, `"Master Loot assignment unavailable"`). |
| `findTarget(entry)` | `{ slot, candidateId, itemId, link, sourceGuid, recipient }` for the slot `assign` would dispatch, or `nil, reason` usable verbatim as a tooltip: prefers the live slot whose `sourceGuid` equals `entry.sourceGuid` with `entry.winner` among its candidates, then any live slot holding `entry.itemId` with the winner eligible; reasons are `"no such pending handoff"`, `"<winner> is not eligible on this corpse"`, and `"Item not in open loot window"`. |
| `hasMatchingOpenSlot()` | `true` when any pending handoff currently resolves a `findTarget` hit. |
| `consumeSelfBagged(itemId, sourceGuid)` | One-shot check-and-consume over the in-session self-bagged records (see S1): exact `(itemId, sourceGuid)` match first, then a nil-source record, then a bare `itemId` match only when no open corpse slot still holds that item. `true` (record removed) or `false`. |

Confirmation is deliberately non-optimistic. A taint-free `hooksecurefunc("GiveMasterLoot", ...)` snapshots every assignment — Hoardmark's own `assign` and Blizzard's `MasterLooterFrame` alike — into `pendingAssign[slot] = { slot, itemId, link, recipient, sourceGuid, at }` from live client reads with the cached slot as fallback, and `assign` records the same snapshot just before dispatching. Nothing clears on click: only `LOOT_SLOT_CLEARED(slot)` verifies, calling `ns.handoff.verifyAssign(recipient, itemId, sourceGuid)` (exact `(recipient, itemId, sourceGuid)` FIFO match first, else the first `(recipient, itemId)` match) with three outcomes. A verified clear prints `Handoff delivered: <link> -> <winner>` and plays `complete`. An assignment to the Master Looter personally records `selfBagged{itemId, sourceGuid}` and leaves any non-self winner's handoff pending for bag trade. An assignment to an unexpected third player leaves the matching handoff pending and prints a `Handoff assign mismatch: ... assigned to <recipient>, expected winner <winner> (still pending)` warning naming both. Snapshots clear on `LOOT_CLOSED` and are ignored once older than `ASSIGN_TTL`; an expired snapshot still proves a `GiveMasterLoot` was issued for that slot, so its late clear never falls through to the self-loot inference below.

A plain Blizzard loot-window self-loot (`LootSlot` click) issues no `GiveMasterLoot` and leaves no snapshot. Its `LOOT_SLOT_CLEARED` therefore speaks only for the Master Looter: when the captured slot's item has a pending self-win handoff it clears that entry through `verifyAssign` (with the same delivered notice and `complete` cue), and when it has none it records `selfBagged{itemId, sourceGuid}` for a draw that seals later. It never touches another winner's entry, because a snapshot-less clear says nothing about who received the item.

Corpse-origin self-wins (S1) ride host-local drop metadata, never the `HDM1` wire: `lootintake.stage(link, filter, note, meta)` accepts an optional `meta = { origin = "loot", sourceGuid = <opaque `GetLootSourceInfo` value> }`, attached by `onLootOpened` (and preserved across `pending`/`onItemInfo` cache-miss retries), then propagated `queue.add` -> `draw.open` -> `drawhost.start`/`cancelDraw` -> `drawhost.lock` -> `handoff.add`, where the entry persists `origin`/`sourceGuid`. `handoff.add` enqueues a Master Looter self-win only for `origin == "loot"` drops that `consumeSelfBagged` does not already claim; manual/bag-origin self-wins and already-bagged corpse drops still skip with no entry.

Event: `HANDOFF_LOOT_CHANGED(reason)` on the shared `ns.dispatch` bus (subscribe with `ns.on("HANDOFF_LOOT_CHANGED", ...)` like `HANDOFF_CHANGED`/`HANDOFF_TRADE_CHANGED`), with reason `"open"` on corpse open, `"list"` on `UPDATE_MASTER_LOOT_LIST`, `"cleared"` after slot-clear verification, and `"closed"` on `LOOT_CLOSED`.

### View contract and slash/settings wiring (wave 3 surface)

`ns.handoffView` (created by `handoff_view.lua` in wave 3) must expose `toggle()` (returns the new shown state) and should expose `IsShown()`; `frame` or `window` and `DEFAULT_POS` are read when present. Placement persists under `ns.settings.windowSave("handoff")` and `settings.resetPlacements()` already registers the `"handoff"` target (registration is inert until the view exists). `/hoardmark handoff` toggles the view through `ns.commands.handoff`: combat-safe for hiding (the verb is in `core.lua` `COMBAT_SAFE`), refusing to show in combat with `not available in combat`, and printing `handoff overlay is not available` while no view module is loaded.

## Tag editor

The Create and Config tabs share one tag editor (`tagpanel.lua` + `tagpanel_rules.lua` + `tagpanel_specs.lua` + `chipgrid.lua`). Class and profession chips share one three-column grid (`chipgrid.columnWidth`); one control row on that grid holds the specialization dropdown, the Item check and the Recipe check, with no row reserved for an absent control. The dropdown and the Recipe check each take one chip column; Item check takes the room the visible one-column controls leave (`row width` minus one column plus gap per visible companion, never below one column) and sizes to its label through `UIStyle.FitButton`, so the longest label (`Wearable now`) always renders inside its button with room to spare and only the crowded row (dropdown and Recipe check both shown) uses the small font. The class chip grid owns the key list verbatim (`Class:All` or `Class:Spec` keys), so `GetFilter` and `Set` round-trip with no second state to drift.

The dropdown (`UIStyle.CreateCheckDropdown`) lists, under a title per selected class, the specializations from `tagpanel_specs.catalogue`, guarded by `C_SpecializationInfo.IsSpecSelectionEnabled` (missing or false hides the dropdown; a class-named entry counts as no specialization). It reads `Select a class` (disabled) with no class selected, `All Specs` with a class selected and none checked, one spec name for one checked, and `N Specs` for several. Checking a spec narrows that class (`Warrior:Arms` replaces `Warrior:All`); unchecking the last checked spec restores `Warrior:All`; clearing the class chip removes every key of that class. Every toggle checks `UIStyle.Locked()`, so combat refuses it with the locked-in-combat message. The dropdown paints its label with `OverrideText` (`SetDefaultText` keeps showing text an earlier selection update set), never rebuilds an open menu, and auto-wires `PadNav.GuardDropdown` (`padnav.lua`) so Gamepad UI opens a taint-free dark bronze list (`PadNav.OpenList`, closed cleanly by `PAD2`).

Buttons use FlareUI bronze-plate chrome (`UIStyle.CreateButton` / `UIStyle.SkinButton` in `controls.lua`, skinned with `common-dropdown-c-button*` atlases), sizing through `UIStyle.FitButton` / `UIStyle.SetButtonText` (`UIStyle.FitText` text-scale fitting) and updating state font objects (`gold` / `goldSmall`, `body` / `small`, `disable` / `disableSmall`) across `SetText`, `OnSizeChanged`, `OnEnter`/`OnLeave`, and `OnEnable`/`OnDisable`. Primary actions (`opts.primary = true`) attach a subtle `UIStyle.ThinEdge` border tinted `goldHighlight` shown only while enabled and hidden on `OnDisable`, so primary and secondary bronze plates of equal height share identical frame geometry and baseline alignment in every state.

## The development override

`dev.lua` injects `ns.hostOverride`; `group.lua` reads only that injected table and never imports the file, so excluding `dev.lua` and its `.toc` line (handled automatically during CurseForge packaging via `#@do-not-package@` and `.pkgmeta`) returns host authority cleanly to the game's Master Loot method and breaks nothing.

---

**Previous**: [Standings and Logs](Standings-and-Logs) · **Next**: [HDM1 Schema](HDM1-Schema)
