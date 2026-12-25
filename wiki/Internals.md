**[Home](Home)** / **Architecture & Reference** / **Internals**

Runtime module layout, `HDM2` addon wire protocol, version presence, ledger epoching, profile binding, draw lifecycle, and tag editor internals.

## Contents

* [Layout](#layout)
* [Wire protocol `HDM2`](#wire-protocol-hdm2)
* [Item level and version presence](#item-level-and-version-presence)
* [Versioning](#versioning)
* [Identity](#identity)
* [Profile binding](#profile-binding)
* [Draw lifecycle](#draw-lifecycle)
* [Eligibility and filters](#eligibility-and-filters)
* [Engine API consumed by the Create/Config UI](#engine-api-consumed-by-the-createconfig-ui)
* [Handoff API consumed by the overlay](#handoff-api-consumed-by-the-overlay)
* [Tag editor](#tag-editor)

## Layout

One shared table, `_G.Hoardmark`, created by `core.lua`; every file reads it back at its top. Files load in `.toc` order and tests load them through `tests/stub.lua` in that same order. Views own widgets, `*_focus` files attach `PadNav` options, and pure helpers carry the logic so tests need no frames. The headless stub is kind-faithful (`tests/stub_frames.lua`): FontString, Texture, MaskTexture and Line objects carry only the methods their kind has on the client (Region anchoring/visibility plus their own text or texture surface) -- FontStrings deliberately have no `SetScript`, `EnableMouse` or child-creation methods, because the real client throws `attempt to call method 'SetScript' (a nil value)` there; Animation and AnimationGroup objects carry the ScriptObject surface (`SetScript`/`GetScript`/`HookScript`/`HasScript`, per the raw WidgetAPI hierarchy) but no mouse or frame methods; there is no permissive `__index` fallback absorbing unknown calls. The other addons' own test stubs (GuildTax, Repute, UIGallery, CompanionSquares, and the remaining workspace addons) remain permissive frame doubles -- making them kind-faithful is a follow-up, not part of this change.

| Layer | Files |
| --- | --- |
| Platform | `core`, `group` (identity and host authority), `protocol` (wire), `sync_tx` (pacer + whisper targeting), `sync` (replicas), `recovery`, `combat`, `facts` (member-fact consumption over `LibCharacterFacts`), `gate` (start gate) |
| Ledger | `profilebind` (sticky per-character profile binding), `session`, `logs`, `mutations`, `mutwire`, `backups` (local 3-entry native pre-mutation ring), `templates`, `itemcatalog` (lazy-decoded sealed Rare+ catalog fed by generated `data/items_*.lua` shards), `data/professions` (primary + secondary profession lists), `data/curated` (hand-maintained filter layer) |
| Draw | `queue`, `lootintake`, `eligibility` (tier rules + local re-read duty), `inspect`, `voters` (frozen roster rows), `history` (per-client roll record ring + paged pull), `filter`, `filterdb`, `filter_defaults`, `election`, `draw`, `drawseal`, `drawhost_hold`, `drawhost`, `audit`, `peerstate`, `announcer` |
| Handoff delivery | `handoff` (persisted delivery state), `trade` (bag-and-trade delivery), `lootassign` (1-click corpse assignment) |
| FlareUI engine (6 adopted modules) | `style`, `layout`, `chrome`, `controls`, `rows`, `padnav` (`media/*.tga` clean-room textures) |
| Tool window & HUD | `toolwindow`, `toolwindow_rail`, `toolwindow_focus`, `standings_rows`, `standings_confirm`, `standings_inspector`, `standings_toolbar`, `standings_view`, `logs_view`, `history_view`, `create_rows`, `create_panes`, `create_view`, `create_gate`, `config_view`, `chipgrid`, `tagpanel`, `tagpanel_rules`, `tagpanel_specs`, `tooltips`, `sound`, `settings`, `minimap` (`HoardmarkMinimapButton` + `AddonCompartment`), `recovery_prompt`, `slash`, `actions` |
| Vote overlay | `votecard`, `votecard_shell`, `votecard_tiers`, `votecard_view`, `votecard_focus`, `voterrows` (shared live-card/History row builders) |

## Wire protocol `HDM2`

Prefix `Hoardmark`, tag `HDM2`; field-level layouts are normative in [HDM2 Schema](HDM2-Schema). Group broadcasts travel on `PARTY`, `RAID`, or `INSTANCE_CHAT`; only `DECLARE` and `ACK` travel on `"WHISPER"`, targeted to the Master Looter or voter. Every message stays at or under 255 bytes, `%`-escaped and `|`-delimited; chunked kinds serialize to one body of at most 6000 bytes in at most 32 parts. Single-message kinds are `HELLO`, `DECLARE`, `ACK`, `VOTE`, `HISTREQ`, `HISTVOID`, `REQSTATE`, `REQLOGS`, `COMBAT_ENTER`, `COMBAT_EXIT`, `VER`, and `REQVER`. Chunked kinds are `START`, `ROSTER`, `HISTPAGE`, `STATE`, `CLOSE`, `VALIDATE`, `DISMISS`, `CANCEL`, `ADJUST`, `OP`, `LOGENTRY`, `STATEFULL`, `QUEUESTATE`, and `LOGSYNC`. There are no facts, item-level, profile, or import kinds: member facts arrive through `LibCharacterFacts`, and traffic under any other tag is dropped before presence is recorded, so an older client reads as missing the addon.

Trust: `ns.onAddonMessage` accepts `WHISPER` strictly for `DECLARE` and `ACK` from a sender `ns.resolveSender` places in the current group, dropping every other whisper. The router accepts host-controlled traffic only from the resolved Master Looter, except solicited recovery replies (`STATEFULL`, `QUEUESTATE`, `LOGSYNC`, and `HISTPAGE` carrying our nonce). `HELLO`, `DECLARE`, `HISTREQ`, `REQSTATE`, `REQLOGS`, and combat hints are open to any group member; `VER` is member-origin; `VOTE`, `HISTVOID`, and `REQVER` require the Master Looter. History pages are additionally generation-guarded: a page from anyone but the Master Looter may only carry our own generation, so a forged future generation never clears the ring.

The paced sender (`sync_tx.lua`) has three lanes (`LANE_VOTE = 1`, `LANE_CONTROL = 2`, `LANE_LOGS = 3`), supports targeted `"WHISPER"` items sharing the same token bucket (burst 6, refill 4/s), exponential backoff strictly on transient throttle/lockdown results (`AddonMessageThrottle`, `ChannelThrottle`, `AddOnMessageLockdown`) while dropping permanent send failures (`TargetOffline`, `GeneralError`, etc.) via optional `onDrop` callbacks without stalling lanes, a restriction pause, multi-chunk `coalesceAll`, and per-sender request limits (`REQ_LIMIT = 8` per `3s`). On `GROUP_ROSTER_UPDATE`, `protocol.pruneAssembly()` clears only partial chunk assemblies from departed senders, keeping in-flight broadcasts from current group members intact.

## Item level and version presence

`ilvl.lua` keeps addon-version presence only: one session-ephemeral entry per present raider (`ns.ilvl.entries`) holding the reported addon version and arrival time, rebuilt every session and never persisted or snapshotted; leaving the group clears every peer entry. Members answer `REQVER` with `VER` (strict `MAJOR.MINOR.PATCH` format-checked; unknown versions never move the group max), the host pulls on login and on loot-method takeover, and Verify opens a five-second window after which silent members render waiting or no-addon marks. Duplicate pull nonces are answered once. The start gate (`gate.lua`, see [Getting Started](Getting-Started)) reads this map together with live `UnitIsConnected` presence: a member with no version entry counts as missing the addon, a lower version as outdated — the Master Looter included, with nothing overriding the gate.

Item level, specs, and professions are no longer Hoardmark traffic at all: they arrive through `LibCharacterFacts` (see `facts.lua`), which owns collection, watches, and their own retries. `facts.lua` consumes that library for the standings rows and the gate (ambient watches while Master Looter, per-item questions for staged items within the library's 24-watch limit, re-asks inside the gate's budget) and dispatches `ILVL_CHANGED` / `PROFILE_CHANGED` when the displayed facts move. The host inspect cross-check (`inspect.lua`) still verifies reported active specs against fresh readings and is invalidated by the library's spec watch.

## Versioning

Every mutation takes the next `seq` under the current `epoch`. A claiming host or verified recovery sets its epoch to `max(local, highest verified) + 1`; every other client adopts the host's epoch exactly; non-host claims never raise it. `seq` stays monotonic across epoch changes so row stamps compare within one chain. Staged roll-queue edits bump a monotonic `queueSeq` carried in `QUEUESTATE` (`seq:queueSeq`), replicated via coalesced host broadcasts on `add`/`remove`/`clear`/`move` and mirrored deterministically on peers via `popMatching` on `START` and `pushFront` on `CANCEL`. Crash recovery replies enqueue `STATE` on `LANE_CONTROL` ahead of `STATEFULL`, `QUEUESTATE`, and `LOGSYNC` across a `3.5s` window with `0.75s` sliding chunk activity extension (capped at `SOLICIT_TTL = 10s`), keeping `ns.solicited[nonce]` alive until `SOLICIT_TTL` so trailing `LOGSYNC` pages still append. Requests hitting the host's 3-second `REQSTATE`/`REQLOGS` cooldown schedule a trailing coalesced answer, and open sequence gaps retry every `5s` (`RESYNC_INTERVAL`) until converged. Snapshot adoption merges present `Name~need` rows, stamps adopted rows with the snapshot's `seq`, adopts `sessionStart`, merges the history head (`gen`, newest roll, voided numbers), and never deletes absent rows. Whole-database operations replicate as single `OP` messages: `SESSION` (manual reset: zero every counter, adopt `sessionStart` and the new history generation) and `RESTORE` (restore last backup: replace counter rows wholesale, adopt the restored generation, then pull the restored rolls). The `SESSION` watermark replays onto older rows only, with snapshot watermarks covering operations that aged out of the log.

Before `mut.reset` or `mut.restoreLastBackup` mutates the profile, `backups.save(kind, reason)` (`backups.lua`) snapshots `{ time, kind, reason, snapshot = { standings, templates, logs, history, sessionStart, partial } }` — counters, templates, the live log window, and the roll history, deep-copied — at the head of `state.backups`, capped at the newest `3` entries. Backups are native saved data on the active profile: they survive `/reload`, are never serialized to an importable string, and never appear in `session.snapshot` or wire replication (a restore replicates its counters as `OP RESTORE` instead).

## Identity

Characters are keyed `Name-Server`, built from the two values `UnitFullName` returns; when a unit has no server value the key takes the local player's own server component, never the internal `GetNormalizedRealmName()` id (the real client's id differs from the component names carry). Senders arrive in several forms: the real client presents addon senders space-joined (`First Second`), while the stored key is hyphen-joined (`First-Second`). `ns.resolveSender` is the one resolution: it compares keys ignoring case and treating each hyphen or whitespace run as the same separator, and a bare first name matches only when exactly one member carries it. `ns.onAddonMessage` resolves once and hands the router the canonical roster name, so no handler sees a raw sender. Unit reads that the client seals fail closed through `ns.readable`.

## Profile binding

Each character remembers the standings profile key it last bound in `HoardmarkChar.lastKey` (`SavedVariablesPerCharacter`). `profilebind.lua` separates the pure reading (`profilebind.reading`) and transition (`profilebind.plan` -> `bind`, `loading`, `keep`, `switch`, `defer`) from the live driver. Before inspecting guild status, `profilebind.settled()` requires non-empty `GetNormalizedRealmName()`, non-empty `UnitFactionGroup("player")` (`~= "Neutral"`), and non-empty player identity (`~= "Unknown"` and `~= "unknown"`); until every identity primitive is present, `profilebind.settled()` returns `{ settled = false }` so early `ADDON_LOADED` never creates synthetic `"Realm"`, `"Neutral"`, or `"unknown"` profiles. Only a settled reading (`IsInGuild() == false` -> local key, or a non-empty `GetGuildInfo("player")` -> guild key) can change the bound key. When identity or guild data is still unavailable at load: a character with a remembered key binds it immediately without touching a local profile; a first load without a remembered key stays on an inert fresh state (`session.loading = true`), displays a loading status in Standings, refuses ledger mutations and draw starts with `"standings are loading"`, and prints one notice after 30 seconds advising a reload if data stays unavailable. The driver re-checks on `PLAYER_LOGIN`, `PLAYER_GUILD_UPDATE` (`player`), a 2-second timer for the first 20 seconds, and every 30 seconds while loading. Leaving a remembered guild key for the local key (`IsInGuild() == false`) additionally needs that reading to hold for `15` seconds (`LEAVE_WINDOW`; the plan result is `hold` until then), so a brief false reading at load never moves a guild character; any other reading resets the clock. A settled key change waits for any open draw (`DRAW_FINISHED` / `DRAW_CANCELLED`), announces once naming both profiles, dispatches `PROFILE_BOUND` to refresh views, and never deletes the old profile. `profilebind.lua` is the single source of the key formats (`profilebind.guildKey`, `profilebind.localKey`).

## Draw lifecycle

Every valid Hoardmark message received from a resolved group member (`HELLO`, `DECLARE`, `VER`, etc.) marks that sender as present via `peerstate.markPresent` inside `ns.onAddonMessage`, and the start gate (`gate.lua`) additionally requires live `UnitIsConnected` reads and fresh answers for every queued item's facts before a chain may start at all (see [Getting Started](Getting-Started)); nothing overrides it.

`drawhost.start` opens one draw and freezes the roster in `draw.open`: one voters row per current member (available tiers, Need counter, specs, professions), sorted by best available tier, then lowest counter, then name. The host broadcasts `START` then `ROSTER` once; a client applies the roster only when it holds a row in it, so a later joiner shows no voters table and cannot vote. Member facts come from `LibCharacterFacts` through `facts.lua` (ambient watches plus per-item questions, re-asked inside the gate budget); the local re-read duty in `eligibility.lua` (`recheckBegin`/`recheckStep`, stepped from the `draw.lua` ticker even while the card is hidden) re-reads the local client's own answers until they resolve, the draw ends, or the player votes. Specs read through the library follow the Classic three-tree `C_Traits` spending rules (zero spent in every group is known no-spec and passes spec keys on class alone; an unreadable spec stays checking, never open).

Voting is by whispered `DECLARE` carrying only draw and tier. The host judges each declaration against the facts it holds (`eligibility.hostAllows`, verifying class and level against the live roster) plus any fresh `inspect.lua` reading: `inspect.lua` is a polite out-of-combat `NotifyInspect` queue (paced, bounded attempts, `180s` cache) that cross-checks reported active specs, is invalidated by the library's spec watch, and holds a contradicted declaration for one front-queued re-inspect (`REINSPECT_HOLD = 4.0s`, cleared at lock) before accepting verified, rejecting on confirmed contradiction, or falling back unverified. An unknown fact needed for the tier holds the declaration until the lock; a presence gap for a roster member holds briefly and then lapses to an accept. Acceptances set the frozen row's vote and re-broadcast the whole vote list in one `VOTE` message (rising revision, coalesced to at most one per second), so every card shows votes as they arrive and rows never move. Rejections answer privately with `ACK` (`drawId`, reason), freeing the voter to redeclare. Duplicates are silent: the first vote stands. A member who disconnects keeps an unavailable row and is waited for until the timer; a member who leaves keeps a void row with no vote and cannot win (`drawhost.checkRoster` refreshes the flags without cancelling while anyone remains). A roster member reconnecting before the lock is answered with `STATE` plus the current `ROSTER` and `VOTE`; a later joiner gets `STATE` alone. The draw locks at the timer, or early once every roster member who can still vote has voted and at least `3s` have passed (`draw.SETTLE`).

At the lock (`drawhost.lock`, `drawseal.lua`) the host elects the winner (best tier with votes; Need picks the lowest pre-roll counter; ties and Greed/Roll use the replayable draw number `u`), charges exactly one point for a Need win via `ns.mut.award`, creates the history record (with the draw note), and only then broadcasts `CLOSE` (with the final voters table and the `rollSeq~gen~time~u~tiedN~...` record header) followed by `VALIDATE` and the chat announce. If `ns.mut.award` refuses, the draw cancels unsealed, re-queues at the front, and sends no `CLOSE`. Winnerless draws broadcast `CLOSE` then `DISMISS`. Peers retain a bounded `recentDraws` context so an out-of-order multi-chunk `CLOSE` still verifies: `audit.check` (`audit.lua`) replays the winner from the published rows and `u`, prints one local notice and dispatches `DRAW_AUDIT_MISMATCH` on any difference, and applies the host's published result either way. Peers build the identical history record from `CLOSE`; missed records are pulled in pages (`HISTREQ`/`HISTPAGE`, see [HDM2 Schema](HDM2-Schema)).

`cancel` aborts unsealed and re-queues at head on leave, loot-method change, or award refusal. Combat starting during an open host draw cancels it into `WAITING_COMBAT` (item back at the front); `combat.poll()` with no live combat, host authority, `WAITING_COMBAT`, no open draw and a non-empty queue calls `drawhost.startQueue()` again at a fresh 60s countdown, and `drawhost.stopAutoResume()` / `/hoardmark stop` drops `WAITING_COMBAT` back to `STOPPED`. `drawhost.advance()` captures the queue count before dispatching `DRAW_FINISHED`, so drops flushed by `lootintake.flushBuffer()` at chain end wait in the queue for verification instead of auto-opening as the next draw.

Residual trust boundary: eligibility facts are answered by each member's own client through the library, and the host judges declarations against the copies it holds plus fresh inspect readings. The `CLOSE` record publishes every vote, counter, and flag (`unverified` where a pass rested on reported specs without a fresh inspect) so officers can spot-check any result after the fact.

## Eligibility and filters

Player-facing rules live in [Playing a Draw](Playing-a-Draw#who-may-vote-what); this section is the engine side.

### The one evaluation: `eligibility.evaluateFacts`

`eligibility.lua` evaluates Need and Greed with one pure function over a member-facts snapshot plus item answers, so the client's own tier buttons and (later) the host's re-check run identical rules:

* **Snapshot** (the shape `LibCharacterFacts:Get` returns): `{ class = "WARRIOR", level = 60, spec = { active = "Arms", second = "Fury" }, professions = { { name = "Mining", rank = 200 } } }`. Any field may be nil (unknown). `spec.active == false` is a known no-spec and passes spec keys on class alone for both tiers; a nil spec/active is unreadable and stays *checking*, never open.
* **Item answers** (the library's question kinds for the queued item, each `true`/`false`/`nil`; nil is unanswered, never false): `canuse` true = usable now; `recipe` true = already learned, false = not learned; `mount`/`toy`/`heirloom` true = already collected; plus `requiredLevel`, the item's required character level or nil. Every answer's true is the named positive in the library contract (`CharFacts.recipe_<itemId>` = recipe already known).
* **Result:** `{ need = { state, reason }, greed = { state, reason } }` with state `open`, `closed` (reason names the failed test), or `checking`.
* **Rules:** any present rule passing opens the tier. Usable-now is required for Need on gear, class tokens, collectibles, and unrestricted items, combined with the class/active-spec rule, and never for Greed. Recipes need the profession held and unlearned, plus skill and level for Need. An empty filter is unrestricted: Need follows usable-now, Greed closed naming Roll. There is no owned-gear or upgrade check.

The library snapshot above is the only fact shape: `tiers`/`evaluate`/`hostAllows` read it directly, with recipe knowledge tested by the queued item's id through the library's answers. A legacy `collect = "wear"` marker in older saved filters is tolerated by `filter.normalize` (stripped on save) and reads as no collectible rule in hand-built tables.

### Filter model (`filter.lua`, `data/professions.lua`)

A filter is up to four rule groups: `specs` (`Class:Spec` keys, `Class:All` for a whole class; ticking all nine classes normalizes to no class rule), `professions`, `recipe = { skill, profession?, spell? }`, and `collect` (`mount`/`toy`/`heirloom`). The stored recipe spell is legacy/generated-data baggage only � knowledge is always tested by the queued item's id through the answers above. `data/professions.lua` keeps the nine primary professions (`ns.PROFESSIONS`) and adds the secondary list (`ns.SECONDARY_PROFESSIONS`: Cooking, First Aid, Fishing, in that order). Secondary professions are accepted in a filter **only together with a recipe rule** and refused, naming the profession, on every other rule; unknown professions and unknown collectible kinds are refused with a reason. Older saved filters and queue entries (class/profession tags, a note, the legacy usable-now marker, a stored spell) load with classes and professions intact and nothing inferred.

### Resolution layers (`filter_defaults.lua`, `data/curated.lua`)

`filterDefaults.resolve(itemId, facts)` returns the staged filter and its source, first matching layer used whole, frozen with the queued vote:

1. `"override"` � the Master Looter's saved template (`templates.lua`).
2. `"curated"` � `data/curated.lua` (`ns.CURATED_FILTERS`), a hand-maintained table sorted by item id, entries in saved-template shape. The file header states the exact emission format; `addons/Hoardmark/scripts/collect-hoardmark-filters.rs` (task 2.3) is the only script that writes it: it parses the `HoardmarkDB` saved-variables file without executing it, copies only saved item filters, reports entries that differ from an existing curated entry instead of overwriting them, and a second run over the same input changes no byte. A curated entry that fails normalization is skipped to the next layer.
3. `"default"` � the generated default (`filterdb.lua` over `data/filters_*.lua`): gear classes from the armor/weapon type, intersected with the item's own class restriction from the `itemclasses` kind (lines `itemId:classMask;` in the same bit order as `gear`, `CLASS_ORDER`), an empty intersection falling back to the item's own list; primary-profession reagents only (secondary reagent bits are ignored); recipes including secondary professions (recipe bits 9, 10, 11 = Cooking, First Aid, Fishing) with profession and learn skill; collectible kinds classified by the host client. Generated defaults never list specs and are never written at runtime; saving overrides never alters the shipped database.

The generated data derives from [ForeverDB](https://foreverdb.net) (per-item class restrictions, Uncommon quality and above; e.g. item 22311 lists Priest, Mage, Warlock), and that attribution applies wherever the data is displayed.

### Local re-read duty

While a draw is open and a local check is unanswered, `eligibility.recheckBegin` (at draw open) and `recheckStep` (draw ticker) keep re-reading locally on `GET_ITEM_INFO_RECEIVED`, `SKILL_LINES_CHANGED`, and talent events, repainting through `onRecheckChange`, even while the vote card is hidden. Re-reading stops on a definite answer, on declaration, or at draw end, with the interval capped (0.25s growing by 1.5x to 1.0s) and the item requested once per draw. It never polls indefinitely and never re-asks other members � that is the start gate's job.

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
| `startQueue(mode?)` | Opens the front queued entry at a fresh `draw.DURATION = 60`; draw, or `nil, reason` (empty queue, gate/clearance refusal). Player starts go through `ns.actions.start()`, which enforces the start gate (offline, missing-add-on, outdated, and unknown-fact members block) for button/slash parity; the combat-resume path passes `"resume"`. |
| `clearUnits()` / `clearToStart()` | `nil` when starting is allowed, else the refusal reason string for the lock line. |
| `cancelForCombat()` | Host-only combat interruption: cancels the open draw, `queue.pushFront`, broadcast `CANCEL`, state `WAITING_COMBAT`, chat `Draw paused for combat; will restart at 60s when combat clears`, dispatch `DRAW_CANCELLED(draw)`; `true`, or `nil, "no open draw to cancel"`. `cancelIfOpen()` is the boolean combat-path alias. |
| `stopAutoResume()` | `true` only when `WAITING_COMBAT` dropped to `STOPPED` (host only); otherwise `false`. Also `ns.actions.stop()` (`true`/`false, reason`) and `/hoardmark stop`. |
| `cancel(cause)` | Generic unsealed cancel (requeue at head, `STOPPED`, `DRAW_CANCELLED`); used for award refusal and the zero-respondent roster case. |
| `checkRoster()` | Refreshes frozen-roster flags (leaver/unavailable/available) without cancelling while anyone remains in the group (see Draw lifecycle); cancels only when every roster row is a leaver, or a roster-less draw has zero online respondents. |
| `declareSelf(tier)` | Host's own declaration through the same acceptance path as whispered votes. |
| `draw.isOpen()` / `draw.phase()` | Open-draw test / `"open"`/`"locked"`/`"locking"`/`"idle"`. |
| `draw.respondentNames()` | Sorted online handshake respondents (group members with a connected token only). |
| `draw.pruneLeavers()` | Refreshes frozen-roster flags in place (a leaver keeps a void row, a disconnected member an unavailable row; tally and facts are kept) and reports whether any flag changed; draws without a roster keep the old prune behaviour for their tally/facts. |
| `draw.connected(name)` | Live `UnitIsConnected` read for a respondent token (`false` only on an explicit disconnected read). |
| `draw.allDeclared()` | Lock test over the frozen roster: every roster member who can still vote has voted (leavers skipped, unavailable members waited for until the timer), plus the `SETTLE` window; `false` with no open draw. |
| `combat.poll()` | UI reads `ns.combat.frozen`/`muted`/`flagged`; on clear it auto-restarts `WAITING_COMBAT` and retries `lootintake.flushBuffer()`. |

Events the UI may subscribe to (local `ns.on`): `DRAW_STARTED(draw)`, `DRAW_LOCKED(draw)`, `DRAW_FINISHED()`, `DRAW_CANCELLED(draw)`, `DRAW_TALLY()`, `DRAW_AUDIT_MISMATCH`, `COMBAT_FREEZE`, `COMBAT_UNFREEZE`, `LEDGER_CHANGED`, `ROLE_CHANGED`, `ROLE_LOST`, `PROFILE_BOUND`, `ILVL_CHANGED`, `PROFILE_CHANGED`, `UI_SHOW`, plus the client events `LOOT_OPENED`, `LOOT_CLOSED`, `GET_ITEM_INFO_RECEIVED(itemId, success)`, `GROUP_ROSTER_UPDATE`, `PLAYER_REGEN_DISABLED`, `PLAYER_REGEN_ENABLED`. `core.lua` also registers `TRADE_SHOW`, `TRADE_PLAYER_ITEM_CHANGED`, `TRADE_ACCEPT_UPDATE`, `TRADE_CLOSED`, `UI_INFO_MESSAGE` (handled by `trade.lua`), plus the optional events `LOOT_SLOT_CLEARED` and `UPDATE_MASTER_LOOT_LIST` (handled by `lootassign.lua`).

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

`handoff.lua` tracks physical delivery after the seal-time Need charge: `drawhost.lock()` calls `ns.handoff.add` right after `ns.mut.award()` succeeds (charge first, delivery tracking second, before the next draw opens). Entries persist as plain tables on `session.state.pendingHandoffs` (lazily created `{}` on the SavedVariables-bound profile, so they survive `/reload` in order) with fields `{ uid, drawId, link, itemId, name, quality, winner, tier, charged, at, origin?, sourceGuid? }`. A manual or bag-origin self-win creates no entry; a corpse-origin Master Looter self-win still on the corpse does (see S1 under `ns.lootassign`), unless the drop was already bagged to the Master Looter before seal. `lootassign.lua` assigns straight from the open corpse and clears on slot-clear confirmation (see `ns.lootassign` below), while `trade.lua` — unchanged — verifies bag-and-trade delivery on completed trades and drives the one-click bag slotting fallback. The overlay surface is `handoff_view.lua`, loaded after `lootassign.lua`.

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

Corpse-origin self-wins (S1) ride host-local drop metadata, never the `HDM2` wire: `lootintake.stage(link, filter, note, meta)` accepts an optional `meta = { origin = "loot", sourceGuid = <opaque `GetLootSourceInfo` value> }`, attached by `onLootOpened` (and preserved across `pending`/`onItemInfo` cache-miss retries), then propagated `queue.add` -> `draw.open` -> `drawhost.start`/`cancelDraw` -> `drawhost.lock` -> `handoff.add`, where the entry persists `origin`/`sourceGuid`. `handoff.add` enqueues a Master Looter self-win only for `origin == "loot"` drops that `consumeSelfBagged` does not already claim; manual/bag-origin self-wins and already-bagged corpse drops still skip with no entry.

Event: `HANDOFF_LOOT_CHANGED(reason)` on the shared `ns.dispatch` bus (subscribe with `ns.on("HANDOFF_LOOT_CHANGED", ...)` like `HANDOFF_CHANGED`/`HANDOFF_TRADE_CHANGED`), with reason `"open"` on corpse open, `"list"` on `UPDATE_MASTER_LOOT_LIST`, `"cleared"` after slot-clear verification, and `"closed"` on `LOOT_CLOSED`.

### View contract and slash/settings wiring (wave 3 surface)

`ns.handoffView` (created by `handoff_view.lua` in wave 3) must expose `toggle()` (returns the new shown state) and should expose `IsShown()`; `frame` or `window` and `DEFAULT_POS` are read when present. Placement persists under `ns.settings.windowSave("handoff")` and `settings.resetPlacements()` already registers the `"handoff"` target (registration is inert until the view exists). `/hoardmark handoff` toggles the view through `ns.commands.handoff`: combat-safe for hiding (the verb is in `core.lua` `COMBAT_SAFE`), refusing to show in combat with `not available in combat`, and printing `handoff overlay is not available` while no view module is loaded.

## Tag editor

The Create and Config tabs share one tag editor (`tagpanel.lua` + `tagpanel_rules.lua` + `tagpanel_specs.lua` + `chipgrid.lua`). Class and profession chips share one three-column grid (`chipgrid.columnWidth`); one control row on that grid holds the specialization dropdown, the Item check and the Recipe check, with no row reserved for an absent control. The dropdown and the Recipe check each take one chip column; Item check takes the room the visible one-column controls leave (`row width` minus one column plus gap per visible companion, never below one column) and sizes to its label through `UIStyle.FitButton`, so the longest label (`Wearable now`) always renders inside its button with room to spare and only the crowded row (dropdown and Recipe check both shown) uses the small font. The class chip grid owns the key list verbatim (`Class:All` or `Class:Spec` keys), so `GetFilter` and `Set` round-trip with no second state to drift.

The dropdown (`UIStyle.CreateCheckDropdown`) lists, under a title per selected class, the specializations from `tagpanel_specs.catalogue`, guarded by `C_SpecializationInfo.IsSpecSelectionEnabled` (missing or false hides the dropdown; a class-named entry counts as no specialization). It reads `Select a class` (disabled) with no class selected, `All Specs` with a class selected and none checked, one spec name for one checked, and `N Specs` for several. Checking a spec narrows that class (`Warrior:Arms` replaces `Warrior:All`); unchecking the last checked spec restores `Warrior:All`; clearing the class chip removes every key of that class. Every toggle checks `UIStyle.Locked()`, so combat refuses it with the locked-in-combat message. The dropdown paints its label with `OverrideText` (`SetDefaultText` keeps showing text an earlier selection update set), never rebuilds an open menu, and auto-wires `PadNav.GuardDropdown` (`padnav.lua`) so Gamepad UI opens a taint-free dark bronze list (`PadNav.OpenList`, closed cleanly by `PAD2`).

Buttons use FlareUI bronze-plate chrome (`UIStyle.CreateButton` / `UIStyle.SkinButton` in `controls.lua`, skinned with `common-dropdown-c-button*` atlases), sizing through `UIStyle.FitButton` / `UIStyle.SetButtonText` (`UIStyle.FitText` text-scale fitting) and updating state font objects (`gold` / `goldSmall`, `body` / `small`, `disable` / `disableSmall`) across `SetText`, `OnSizeChanged`, `OnEnter`/`OnLeave`, and `OnEnable`/`OnDisable`. Primary actions (`opts.primary = true`) attach a subtle `UIStyle.ThinEdge` border tinted `goldHighlight` shown only while enabled and hidden on `OnDisable`, so primary and secondary bronze plates of equal height share identical frame geometry and baseline alignment in every state.

---

**Previous**: [Standings and Logs](Standings-and-Logs) · **Next**: [HDM2 Schema](HDM2-Schema)
