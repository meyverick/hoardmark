**[Home](Home)** / **Player Guides** / **Standings and Logs**

How the **Need counter**, the Standings tab and its Inspector, the Logs tab, and local backups work.

## Contents

* [The Need counter](#the-need-counter)
* [The Standings tab](#the-standings-tab)
* [The History tab](#the-history-tab)
* [The Logs tab](#the-logs-tab)
* [Reset and restore](#reset-and-restore)
* [Local backups](#local-backups)

## The Need counter

Every tracked player holds one whole-number **Need counter**: how many Need items they have won since the last reset. A first-seen player starts at `0`. There is no derivation and no cap — no gear is ever read to decide it, it never decays, and it never resets itself.

* **Charge at the seal**: winning a Need draw adds exactly `1`, contested or uncontested, at the moment the draw seals. Greed, Roll and Pass wins add nothing.
* **Lowest wins**: inside Need, the voter with the lowest counter before the roll wins; ties are broken by a random pick from the published draw number that every client can replay. Greed and Roll are decided by that same replayable pick among their tier's voters.
* **Void refunds**: voiding a Need award in Pending Handoffs removes exactly the `1` point that win charged. A second Void does nothing.
* **Manual correction**: the Master Looter can adjust one player's counter by hand in the Inspector, with a reason, and an adjustment never takes a counter below `0`.
* **Reset**: see [Reset and restore](#reset-and-restore) below. In short: zeroes every tracked counter, clears roll history on every client into a new history generation, backup first, and refused during a draw, a pending handoff, or combat.

The log and the close record carry the counters from *before* the roll, so any client can replay the published winner from its own standings.

## The Standings tab

Rows show present members only, with class colours. The headline number per row is the **Need counter**, and the default sort is fewest Need first, then name — the same order the live voters table opens in. The sort choices are exactly **Need**, **iLvl** (one current item level, no session maximum), and **Name**. The Master Looter's toolbar shows a **Verify** plate beside the sort controls, which re-checks member addon versions on demand; there is no Sync button.

The `Specs` and `Profs` cells show what each member's own client reports: active and Dual Spec (`Prot / Fury`, `Arms+Fury / Prot` for tied trees, a bare name for an inspected member, `-` for a confirmed none), and the primary professions with ranks (`BS / Eng`, `Alch / Herb`, sorted by full profession name). A dash otherwise means a known none or a member who has not answered yet; a question mark means the addon answered but that fact has not arrived. Hover or focus a row for the full story — `Spec: Protection (Dual: Fury)`, `Professions: Blacksmithing 300, Engineering 285` — identically by mouse and controller.

For the Master Looter, Standings uses a split layout: the left pane shows the sortable table, while the right pane houses the **Standings Inspector** focused on the selected raider (`Raider Profile` shows the same full spec, profession and item-level lines as the row tooltip):

| Control | Does |
| --- | --- |
| Select raider row | Focuses the Inspector on that player without leaving the table |
| `−Need`, `+Need` | Arms an inline counter adjustment for the focused raider, with a 1–80 character reason (typed or one of the preset pills); adjustments floor at `0` |
| `Step` | Stepped increment/decrement for the adjustment amount |
| `Reset counters` | Arms the reset confirmation: zeroes every counter and clears roll history everywhere, backup first |
| `Restore last backup` | Arms the restore confirmation: puts back the newest local backup's counters and history |

Every change confirms directly inside the Inspector (zero page-switching). Pressing `PAD2` / `Cancel` cancels inline; editing locks while a draw is open or the Master Looter role is lost, and non-hosts see a single-pane read-only table.

## The History tab

Every member (not only the Master Looter) has a **History** tab beside Standings and Logs. The left pane lists rolled items newest first — seal time, item name, and `Winner — Tier` on each row; the right pane shows the selected roll's item, its frozen voters table (each vote, the Need counter **before** the roll, specs and professions), and a line saying why the winner won. A voided award stays in History with its winner, tier and voters unchanged and a `Voided` mark on its row and detail.

Each client keeps only the **newest 100** rolls in its own saved data. A member who missed a roll fetches it in pages from the Master Looter first, then from any member holding it — never during an open draw, and never through a ledger snapshot (snapshots carry only the history head: generation, newest roll number, and the voided numbers). History exists only on each client and in its local backups; no control exports, imports, or copies it. A reset clears History everywhere (see below).

## The Logs tab

Every sealed event (award, adjustment, reset, restore, forced combat resume) is an immutable entry identified by `epoch:seq`. The live feed renders single-line truncated rows newest first inside a dark chamfered bronze pane, with `PAD3` cycling the category filters (`All`, `Awards`, `Adjust`, `Resets` — resets and restores share the Resets filter) beside the **Live** plate at the same `28u` height, and tooltips showing full untruncated details on hover or focus. Log lines carry a category colour mark (`titleYellow` for awards, `text` for adjustments, `bad` for resets, `dim` for combat resumes). A voided award stays in the log with its refund noted.

Sealed rolls also appear in the History tab above with their full voters table.

## Reset and restore

**Reset counters** (Standings inspector, Master Looter only) needs an explicit reason and an inline confirmation. It first saves a native backup, then zeroes **every** tracked player's counter — absent members included — stamps a new session start, and clears roll history on every client. The reset replicates as one operation, and history moves into a fresh generation, so a roll recorded before the reset can never reappear afterwards, whoever offers it.

**Restore last backup** (same inspector) puts the newest backup's counters, templates, logs, and history back with an inline confirmation. It first backs up the current data, so restoring again undoes the restore. The restored counters replicate to the group as new authoritative state, and the restored history goes into a **new** generation (never the backup's old one): peers then pull the restored rolls from the Master Looter through the normal paged history fetch, and the next sealed roll continues in that new generation. When no backup exists, the control is disabled and its tooltip says `No backup yet`.

Both operations are refused — with the reason named — while:

* a draw is open,
* a handoff is pending, or
* combat lockdown holds.

## Local backups

Before **Reset** and before **Restore**, Hoardmark automatically snapshots the current counters, templates, live log window, and roll history onto your active profile, keeping the **3 newest** backups. The backup ring itself lives only on this client and is never turned into a string; **Restore last backup** puts the newest one back (and replicates the restored counters as described above). Because a restore first backs up the state it replaces, restoring again undoes the restore — an undo chain, three deep.

There is no import or export. Standings travel only as the Master Looter's own broadcasts between running clients, and history only as paged fetches between clients; nothing can be copied out as a string or pasted in.

See [HDM2 Schema](HDM2-Schema) for the current wire format.

---

**Previous**: [Playing a Draw](Playing-a-Draw) · **Next**: [Internals](Internals)
