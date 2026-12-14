**[Home](Home)** / **Architecture & Reference** / **HDM1 Schema**

Normative specification for `LVR1:` import/export envelopes, golden test vectors, `HDM1` wire frame fields, and replication timing windows.

## Contents

* [Envelope](#envelope)
* [Import semantics](#import-semantics)
* [Golden vectors](#golden-vectors)
* [The draw and facts on the wire](#the-draw-and-facts-on-the-wire)
* [Replication windows](#replication-windows)

The import and export strings bridge to an external backup and storage tool. A string is `LVR1:` followed by `base64(deflate(cbor(envelope)))`, produced by the client's own codec (`C_EncodingUtil.SerializeCBOR`, `CompressString` with deflate, `EncodeBase64`). Import rejects an `FVR1:` string with a named error.

## Envelope

| Field | Type | Session | Archive | Meaning |
| --- | --- | --- | --- | --- |
| `v` | integer | yes | yes | Format version; `2`. Any other version (including `1`) is rejected with `"unsupported version <v>"` |
| `k` | string | `"S"` | `"A"` | Kind |
| `epoch` | integer | yes | yes | The epoch at export time |
| `partial` | boolean | yes | yes | True when the exporting database was never fully imported |
| `sessionStart` | integer | yes | yes | Server timestamp of the current IP session start (`0` if unset) |
| `standings` | list | yes | yes | Every tracked player, absent members included |
| `templates` | map | no | yes | Item id to the override `{ specs, professions, recipe, collect, note }` |
| `logs` | list | no | yes | The live window (up to 200 entries), oldest first |

A standings row is `{ n = "Name-Realm", i = IP }`: name 1 to 64 characters and unique, IP a whole number from 0 to 99999999.

A template is the item filter plus a note: `{ specs = { "Class:All", ... }, professions = { "Mining", ... }, recipe = { spell = 3100, skill = 250 }, collect = "mount", note = "up to 42 characters" }`. Spec keys are `Class:Spec` and the addon writes class toggles as `Class:All`; `professions` name only the nine primary professions; `recipe` and `collect` (`mount`, `toy`, `heirloom`, or `wear`) are optional.

A log entry is `{ epoch, seq, time, category, actor, target, delta, reason, ipAfter }`; archive entries keep their old ids and render only in the history view.

## Import semantics

Parsing happens in a scratch table and every row, template and log entry is validated before anything changes. Failure names its cause and leaves live state untouched. Success swaps the database onto a fresh chain: the new epoch is past the highest epoch seen, `seq` restarts at 1 with the import itself as the first live entry, `sessionStart` adopts the envelope's start time, the live log is otherwise empty, and peers adopt the swap by clearing their non-present rows. Session strings keep local templates; archive strings replace them.

## Golden vectors

These are the logical envelopes the external tool must read and write. The byte-exact strings depend on the client's codec version, so record them in game (Standings, Export) and commit them beside these tables when the tool is built.

Session, two players:

```
{ v = 2, k = "S", epoch = 3, partial = false, sessionStart = 1700000000,
  standings = { { n = "Alice-Realm", i = 40 }, { n = "Bob-Realm", i = 0 } } }
```

Archive, one template and one log entry:

```
{ v = 2, k = "A", epoch = 3, partial = true, sessionStart = 1700000000,
  standings = { { n = "Alice-Realm", i = 40 } },
  templates = { [19019] = { specs = { "Warrior:All" }, professions = { "Mining" }, collect = "mount", note = "tank first" } },
  logs = { { epoch = 3, seq = 9, time = 1700000000, category = "award", actor = "Me-Realm",
             target = "Alice-Realm", delta = "+40 IP", reason = "item link", ipAfter = 40 } } }
```

Rejected: any string without the `LVR1:` header; `FVR1:` strings; `v` other than `2` (including `1`); a duplicate name; a negative, fractional or oversized IP; a spec tag without a colon; a note over 42 characters; a log entry without `epoch` and `seq`.

## The draw and facts on the wire

Version `0.3.0` replaced staged costs and live tallies with private whispers (`FACTS`, `DECLARE`, `ACK`), weighted Need tickets, and seal-time pricing; `0.2.x` clients cannot play a draw with `0.3.0`. Tier letters are `N` Need, `G` Greed, `R` Roll, and `X` Pass.

- `START` and `STATE` carry 16 fixed header fields (`nonce, id, epoch, link, itemId, specs, professions, recipe, collect, note, phase, remaining, suppressed, winner, winnerTier, record`) with NO cost field. Tally rows are omitted while `phase == "open"`, and appear from field 17 as `voter~tier~tickets~owned~flags` once locked.
- `FACTS` (whisper `voter -> host`, with a single group-channel fallback on whisper failure or after `5s` unvoted) carries `drawId` plus the 10 `facts_wire` fields (`classToken, specName, level, professions, knowsSpell, owns, canUse, ownedLevel, avgIlvl, secondSpec`). `DECLARE` (whisper `voter -> host`, with one group-channel fallback on whisper failure or after `5s`) carries `drawId, tier` plus the same 10 fields. Spec fields are tri-state text: `?` unknown, `-` known none (unspecialized, locked Dual Spec, or no second spec), or a spec name with tied trees joined by `/` (for example `Arms/Fury`). Both messages stay within the `255`-byte ceiling (worst realistic `DECLARE` about `180` bytes).
- Legacy decoders accept 9-field `FACTS`/`DECLARE` payloads from older clients: every field decodes as before and `secondSpec` is treated as unknown (`nil`).
- `REQFACTS` (group broadcast `host -> all`, host-only routing) carries `drawId`. The host sends at most one per open draw, only after `5s`, when an online respondent has delivered no facts or still reports an unknown the filter needs; a peer matching that open draw answers once with fresh `FACTS`. A `REQFACTS` from a non-host is ignored, and older clients simply ignore the unknown kind.
- `PROFILE` (group broadcast `member -> all`, member-origin routing) carries `specName`, `secondSpec`, and `professions`, reusing the `FACTS` tri-state codecs: spec fields are `?` unknown, `-` known none, or a `/`-joined tied name; professions are `?` unknown, empty for known none, or `Name:skill` pairs (at most two). One message at or under 255 bytes (worst realistic about 95 bytes). Older clients ignore the unknown kind, and `ILVL`/`VER` keep their existing wire shapes byte-for-byte. Malformed or oversized payloads drop with no error.
- `REQPROFILE` (group broadcast `host -> all`, host-only routing) carries a nonce; duplicate nonces (last eight remembered) are answered once with a forced `PROFILE`. The host pulls it alongside `REQILVL` on login, loot-method takeover, and Standings Sync. A `REQPROFILE` from a non-host is ignored.
- `ACK` (whisper `host -> voter`) carries `drawId, ok("1"/"0"), tierOrReason` (carrying the recorded tier on acceptance, including duplicate `DECLARE` re-`ACK`s, or the rejection reason when `ok == "0"`).
- `CLOSE` carries `drawId, winner, winnerTier, u, S, eligible, claimants, price, itemEffLevel` followed by `voter~tier~tickets~owned~flags` rows.
- `QUEUESTATE` carries `nonce, epoch, seq:queueSeq` followed by 9 fields per item (`link, itemId, specs, professions, recipe, collect, note, name, quality`).
- `STATEFULL` carries `nonce, epoch, seq, importEpoch, partial, sessionStart, watermarks` followed by `Name~ip` rows.
- `VALIDATE` carries `drawId, epoch, seq, winner, tier, charged, ipAfter, time, actor, link`.
- `ADJUST` carries `epoch, seq, actor, target, delta, reason` followed by `Name~ip` rows.
- `OP` carries `epoch, seq, op("SESSION"/"IMPORT"), importEpoch, actor, reason, delta, sessionStart`.

## Replication windows

Joiners receive the newest 50 log entries in pages of 10 entries (`REQ_LIMIT = 8` requests per 3 second window); requests to `REQSTATE` and `REQLOGS` (page 1) arriving within a 3 second host cooldown schedule one trailing coalesced broadcast at window end. Crash and takeover recovery collects replies across a `3.5s` window extended by `0.75s` (up to `SOLICIT_TTL = 10s`) while `STATE`/`STATEFULL`/`QUEUESTATE` chunks arrive, while trailing `LOGSYNC` pages continue appending until `SOLICIT_TTL`.

---

**Previous**: [Internals](Internals) · **Next**: [Protocol Whitepaper](Protocol-Whitepaper)
