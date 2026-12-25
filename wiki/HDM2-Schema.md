**[Home](Home)** / **Architecture & Reference** / **HDM2 Schema**

Normative specification of the `HDM2` wire (superseding the previous `HDM1` tag): framing, routing, every message kind and field layout, the voters and history codecs, and replication timing.

## Contents

* [Framing and routing](#framing-and-routing)
* [Message kinds](#message-kinds)
* [Draw messages](#draw-messages)
* [Ledger messages](#ledger-messages)
* [History messages](#history-messages)
* [Replication windows](#replication-windows)

## Framing and routing

Prefix `Hoardmark`, tag `HDM2`. Payloads are pipe-delimited and percent-escaped (`%` then `|`), ASCII, and never exceed 255 bytes per client message. Single kinds fit one message by construction; chunked kinds serialize all fields to one body (at most 6000 bytes) and slice it into at most 32 parts, each on the wire as `HDM2|KIND|<nonce>|<i>/<n>|<slice>`. Chunks reassemble per sender + nonce + kind; a part arriving twice counts once.

Channels: group traffic on `PARTY`, `RAID`, or `INSTANCE_CHAT`. `ACK` travels only on `WHISPER`; `DECLARE` is a whisper too, with one group-channel fallback when the whisper is dropped or unanswered (the host accepts it once, every other client ignores it). Routing (`protocol.lua`): open kinds (below) from any group member; single kinds are host-only except `VER`; chunked kinds are host-only except the solicited recovery replies (`STATE`, `STATEFULL`, `QUEUESTATE`, `LOGSYNC`, `HISTPAGE` with our nonce). Traffic under any other tag is dropped before presence is recorded, so an older client reads as missing the addon and is refused by name at the start gate. Senders are resolved to canonical roster names before routing; a non-member sender never reaches a handler.

## Message kinds

| Kind | Form | Route | Fields after the kind |
| --- | --- | --- | --- |
| `HELLO` | single | open | unchanged presence chatter |
| `VER` | single | member | own addon version |
| `REQVER` | single | host | nonce |
| `START` | chunked | host to all | draw fields below, no rows while open |
| `ROSTER` | chunked | host to all | draw, epoch, one voters-codec row per roster member |
| `VOTE` | single | host to all | draw, epoch, revision, one vote character per roster row |
| `DECLARE` | single whisper; group fallback | voter to host | draw, tier |
| `ACK` | single whisper | host to voter | rejections only: draw, reason |
| `STATE` | chunked | host to requester, or solicited recovery reply | draw fields plus phase; roster members also get `ROSTER` and `VOTE` |
| `CLOSE` | chunked | host to all | draw, winner, tier, record header, rows with votes |
| `VALIDATE` | chunked | host to all | draw, epoch, seq, winner, tier, charged, needAfter, time, actor, link |
| `DISMISS` | chunked | host to all | draw (sealed with no winner) |
| `CANCEL` | chunked | host to all | draw, cause |
| `ADJUST` | chunked | host to all | epoch, seq, actor, target, delta, reason, then `Name~need` rows, then the trailing host log time |
| `OP` | chunked | host to all | ledger operations below |
| `LOGENTRY` | chunked | host to all | one log entry's fields |
| `STATEFULL` | chunked | host, or solicited recovery reply | nonce, epoch, seq, partial, watermarks, sessionStart, present `Name~need` rows, then the history head |
| `QUEUESTATE` | chunked | host, or solicited recovery reply | nonce, epoch, `seq:queueSeq`, then 9 fields per queued item, then one trailing origins csv field |
| `REQSTATE` | single | open | nonce |
| `LOGSYNC` | chunked | host, or solicited recovery reply | nonce, page, pages, then entries of 9 fields |
| `REQLOGS` | single | open | nonce, page |
| `HISTREQ` | single | open | nonce, generation, up to 5 roll numbers |
| `HISTPAGE` | chunked | holder to all (host, or solicited by our nonce) | nonce, generation, one record's fields |
| `HISTVOID` | single | host to all | generation, roll number |
| `COMBAT_ENTER` / `COMBAT_EXIT` | single | open | combat hints |

## Draw messages

`START` and `STATE` share one layout: `replyNonce, drawId, epoch, link, itemId, specs, professions, recipe, collect, note, phase, secondsLeft, suppressedCsv, winner, winnerTier, record, origin`. The origin field (drop origin token, empty when none) follows the record; while `phase == "open"` the record and tally rows are empty; from `locked` on, the record field carries `u~tiedN~need~greed~roll` counts and tally rows follow the origin. There is no cost or price field anywhere.

Immediately after `START`, the host broadcasts `ROSTER` once with the frozen roster rows (no votes). A client applies the roster only when it holds a row in it, so a later joiner shows no voters table. Each accepted declaration is confirmed by the public `VOTE` broadcast — the whole vote list with a rising revision, at most once per second, first one immediate — so every card shows the same votes as they arrive and a lost update heals with the next one. Vote characters: `-` none, `n` Need, `g` Greed, `r` Roll, `p` Pass, `x` leaver. `DECLARE` carries only draw and tier; the host judges it against the facts it holds. Rejections are private `ACK` whispers naming the reason; duplicates are silently ignored (first vote stands). A roster member asking for state before the lock is answered with `STATE` plus the current `ROSTER` and `VOTE`; a later joiner gets `STATE` alone.

At the lock the host seals: a Need win charges exactly one point, the history record is created, and then `CLOSE` goes out — fields `drawId, winner, winnerTier, rollSeq~gen~time~u~tiedN~need~greed~roll, <rows with vote>` — followed by `VALIDATE` (or `DISMISS` when nobody won). Any client can replay the published pick from the close record: the winning tier is the best tier with votes, Need picks the lowest pre-roll counter, and the tie-break (and every Greed/Roll pick) is the replayable draw number `u` over the tier's voters in name order.

A voters row is `name~available~need~active~second~professions`, plus `~vote~flags` in `CLOSE` and history records. `available` is a Need/Greed bit mask. Specs and professions travel as positions in fixed lists (`0` = known none, empty = unknown; an unlisted name travels as text), keeping a 40-row roster near 3.6 KB — inside the 6000-byte body budget alongside link, filter, and note.

`QUEUESTATE` carries, per item: `link, itemId, specs, professions, recipe, collect, note, name, quality`, then one trailing origins csv field with each item's drop origin in the same order (empty when none). `STATEFULL` carries only present members' `Name~need` rows — never absent rows, templates, or history records — and ends with the history head `gen, newestRollSeq, voidedCsv`.

## Ledger messages

`VALIDATE`, `ADJUST`, and `OP` each carry the mutation's `(epoch, seq)`; peers apply each exactly once and request resync on a sequence gap.

`OP` fields: `epoch, seq, op, actor, reason, delta, sessionStart, gen`, then a trailing host log time (field 9 on `SESSION`; after the restored rows on `RESTORE`), where `op` is:

* `SESSION` (manual reset): peers zero every tracked counter (absent rows included), adopt the session start and watermark, and clear history into generation `gen`.
* `RESTORE` (restore last backup): fields continue with `newestRollSeq, voidedCsv`, then one `Name~need` row per restored counter. Peers **replace** their counter rows with the wire rows (absent rows not carried are gone), adopt generation `gen` with head `(gen, newest, voided)`, and then pull the restored rolls from the Master Looter through the normal history pull. Templates and logs never travel in bulk and stay local.

## History messages

A history record's fields (after the `HISTPAGE` nonce/generation header) are: `rollSeq, time, drawId, link, itemId, winner, tier, u, tiedN, counterBefore, voided (0/1), resultLine, note` (the draw's 42-character Master Looter note), then one voters-codec row per voter with vote and flags. Peers take the note from the close's draw (`START`/`STATE`), so it needs no field in `CLOSE` itself; the 40-row worst case stays inside the 6000-byte body budget with the note included.

`HISTREQ` asks for up to 5 roll numbers of one generation, newest first. A holder answers with one `HISTPAGE` per record on the lowest send lane, nothing while a draw is open. The Master Looter answers at once; other holders wait a hash-slot delay, and the first page heard or sent for a roll suppresses duplicates for the allowance window (one honoured request per requester per holder per 10 s, its own allowance, not the shared request budget). The requester re-asks every 10 s until caught up or nobody answers three times at the same head. A page is stored only under our generation — outside Master Looter traffic, a foreign generation never moves ours — and a duplicate roll number is stored once.

`HISTVOID` marks one roll voided in a generation. Voids missed while offline arrive later through the snapshot head's voided list, which also marks held and later-fetched records.

## Replication windows

Joiners receive the newest 50 log entries in pages of 10 (`LOGSYNC`), requested monotonically until the slice is complete; `REQSTATE`/`REQLOGS` cools down 3 s at the host with one trailing coalesced answer. Crash and takeover recovery collects nonce-solicited replies across a 3.5 s window extended by activity (up to 10 s). History fetch runs concurrently but never sends while a draw is open and never delays one.

---

**Previous**: [Internals](Internals) · **Next**: [Protocol Whitepaper](Protocol-Whitepaper)
