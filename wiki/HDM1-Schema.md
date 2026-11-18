---
okf_version: "0.2"
type: WikiPage
title: "Hoardmark: HDM1 Schema"
tier: master
generated: { by: "agent:coding-agent", at: "2026-11-14T00:00:00Z" }
status: stable
---

# HDM1 Schema

The import and export strings bridge to an external storage tool. A string is `HDM1:` followed by `base64(deflate(cbor(envelope)))`, produced by the client's own codec (`C_EncodingUtil.SerializeCBOR`, `CompressString` with deflate, `EncodeBase64`). The `HDM1:` header differs from the mockup's `FVR1:` on purpose: import rejects an `FVR1:` string with a named error.

## Envelope

| Field | Type | Session | Archive | Meaning |
| --- | --- | --- | --- | --- |
| `v` | integer | yes | yes | Format version; `1`. An unknown major version is rejected |
| `k` | string | `"S"` | `"A"` | Kind |
| `epoch` | integer | yes | yes | The epoch at export time |
| `partial` | boolean | yes | yes | True when the exporting database was never fully imported |
| `standings` | list | yes | yes | Every tracked player, absent members included |
| `templates` | map | no | yes | Item id to `{ specs, professions, note }` |
| `logs` | list | no | yes | The live window (up to 200 entries), oldest first |

A standings row is `{ n = "Name-Realm", e = EP, i = IP }`: name 1 to 64 characters and unique, EP and IP whole numbers from 0 to 99999999.

A template is `{ specs = { "Class:All", ... }, professions = { "Mining", ... }, note = "up to 42 characters" }`; spec keys are `Class:Spec`, and the addon writes class toggles as `Class:All`.

A log entry is `{ epoch, seq, time, category, actor, target, delta, reason, epAfter, ipAfter }`; archive entries keep their old ids and render only in the history view.

## Import semantics

Parsing happens in a scratch table and every row, template and log entry is validated before anything changes. Failure names its cause and leaves live state untouched. Success swaps the database onto a fresh chain: the new epoch is past the highest epoch seen, `seq` restarts at 1 with the import itself as the first live entry, the live log is otherwise empty, and peers adopt the swap by clearing their non-present rows. Session strings keep local templates; archive strings replace them.

## Golden vectors

These are the logical envelopes the external tool must read and write. The byte-exact strings depend on the client's codec version, so record them in game (Standings, Export) and commit them beside these tables when the tool is built.

Session, two players:

```
{ v = 1, k = "S", epoch = 3, partial = false,
  standings = { { n = "Alice-Realm", e = 650, i = 40 }, { n = "Bob-Realm", e = 500, i = 0 } } }
```

Archive, one template and one log entry:

```
{ v = 1, k = "A", epoch = 3, partial = true,
  standings = { { n = "Alice-Realm", e = 650, i = 40 } },
  templates = { [19019] = { specs = { "Warrior:All" }, professions = { "Mining" }, note = "tank first" } },
  logs = { { epoch = 3, seq = 9, time = 1700000000, category = "award", actor = "Me-Realm",
             target = "Alice-Realm", delta = "+40 IP", reason = "item link", epAfter = 650, ipAfter = 40 } } }
```

Rejected: any string without the `HDM1:` header; `FVR1:` strings; `v` other than 1; a duplicate name; a negative, fractional or oversized EP or IP; a spec tag without a colon; a note over 42 characters; a log entry without `epoch` and `seq`.

## Replication windows

Joiners receive the newest 50 log entries in pages of 10 entries; answers to `REQSTATE` and `REQLOGS` within a 3 second window coalesce into one broadcast.
