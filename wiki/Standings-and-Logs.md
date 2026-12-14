**[Home](Home)** / **Player Guides** / **Standings and Logs**

How session Item Points (`IP`), Need tickets, seal-time pricing, the Standings Inspector, audit logs, and import/export envelopes work.

## Contents

* [Item Points, Need tickets, and seal-time price](#item-points-need-tickets-and-seal-time-price)
* [The Standings tab](#the-standings-tab)
* [The Logs tab](#the-logs-tab)
* [Import and export (inline Envelope sub-page)](#import-and-export-inline-envelope-sub-page)

## Item Points, Need tickets, and seal-time price

Every tracked player holds a whole-number **Item Points** (`IP`) session balance, starting at `0 IP`. Each player's **Need tickets** derive from their balance held before the draw: `max(1, floor(5000 / (IP + 50)))` (`100` tickets at `0 IP`, `66` at `25 IP`, `50` at `50 IP`, `33` at `100 IP`, down to a floor of `1` ticket so no player is ever locked out).

Inside Need, the host builds cumulative prefix sums over the claimants sorted by canonical name and draws one integer `u` in `[1, S]`. Inside Greed and Roll, every claimant holds `1` ticket regardless of `IP`. The `CLOSE` broadcast carries `u`, `S`, and every voter's ticket count so any client can replay the exact winner.

No item carries a staged cost. When a Need win seals, its integer price (`0` to `100 IP`) is set from two factors via one round-half-up division: **contention** (`(claimants - 1) / (eligible - 1)`, zero when only one player claimed Need) and **replacement** (`min(owned, itemLevel) / itemLevel` from the winner's best usable owned piece in equipment or bags for that slot group, or `1` for non-equipment items). On equipment items, the host waits for a voter's owned level before accepting Need (and drops it at lock if never reported); if a winner's owned level is still unknown at seal, it is priced as an equal item (`R = 1`), never free. An uncontested Need win or a known empty slot (`0`, or fewer than two pieces for a paired slot) prices at `0 IP` and logs as `free need`. Greed and Roll wins always charge nothing and log as `free greed` or `free roll`.

## The Standings tab

Rows show present members only, with class colours, inside a `WowScrollBoxList` table headed by the active count, the `Session started HH:MM` line, and one toolbar row sharing a single row height. As Master Looter the row is left-aligned (`Verify`, `Sync`, sort column, sort direction), starting at the table header's left edge and ending inside the left dark bronze pane at every allowed size; peers without host controls see the status line at the left and the two `WowStyle2DropdownTemplate` sort dropdowns anchored top-right above the sortable columns, with full left-aligned labels. Rows render inside the dark chamfered bronze pane (`UIStyle.Box`) with instant rounded gold hover pills (`#FFD680` at `0.26`) shared identically by pointer hover and `PadNav` focus (with the `2px` gold focus ring marking the focused row and `PAD1` selecting it). Pointer events always reach every row directly with zero proxy obstruction. The selected row keeps a persistent horizontal bronze gradient plus a `3`-unit `#FFD680` left-edge bar (`10`-unit leading content inset) until another row is picked; hover/focus and selection stay visually distinct. Sort defaults to `Tickets` descending; available sort columns are `Tickets`, `IP`, `iLvl: current`, `iLvl: max`, and `Name` (item-level keys compare parsed levels numerically with members lacking data pinned last in both directions). Hover or focus a column header for what `Specs` (your **Active / Dual** specialization), `Profs` (primary professions), `IP`, `Tickets`, and `iLvl` mean; headers sit centred over their columns and explain themselves identically by mouse and controller. Non-host peers see a full-width single-pane read-only table (`1-pane`).

Names take one explicit-width line from a single column table (`Tickets` 50 at right offset 10, `IP` 44 at 68, `iLvl` 80 at 120, `Profs` 88 at 208, `Specs` 100 at 304; name reserve 412, every column 8 units clear of the next): at the default `1100x540` host split a nine-character name still shows in full with 109 units of name room, a wider name truncates to leading characters plus `...` on the same line and never wraps into the `Specs` column.

The `iLvl` cell reads session `current/max` in full two-decimal form. A question mark means the member's addon answered but sent no level yet (`iLvl: not reported yet`); a red X means the member never answered at all (`iLvl: no reply yet`, including trial accounts, which cannot send); the corner badge on the role icon means that member's addon is older than the newest version heard in the group, yours included. Hover or focus a row for the headline plus the wrapped cause (`Sync asks again.` only for the Master Looter); no version strings are shown anywhere. The red mark is vertically centered on its row (measured 0.0 units off in the simulator: no change). Average item levels live only for the session and never feed slot pricing directly (slot pricing uses the owned-gear scan).

The `Specs` and `Profs` cells sit centred just left of `iLvl`, for hosts and peers alike. `Specs` reads compactly (`Prot / Fury` for Protection with a Fury Dual Spec, `Arms+Fury / Prot` when two talent trees are tied, `Resto / Feral`, `Destro / Demo`); `Profs` reads compactly too (`BS / Eng`, `Alch / Herb`, `Ench / Tailor`), sorted by full profession name. A confirmed single-spec member — one who reported a Dual Spec of none — reads `<Active> / -` in `Specs` (`Bal / -`, or `Arms+Fury / -` for tied trees) and `Spec: <Active> (Dual: None)` in the tooltip and the Inspector, so a confirmed absence is never confused with an unknown; an unspecialised member with a Dual Spec reads `- / <Dual>` (`Spec: None (Dual: <Dual>)`), and an unspecialised member with confirmed none reads `-` (`Spec: None (Dual: None)`). A dash otherwise means a known none (no primary professions) or a member who never answered; a question mark means the addon is present but the profile has not arrived yet. A member the Master Looter inspected directly shows their active spec bare in `Specs` (`Spec: <spec> (inspected)` in the tooltip and the Inspector), and a legacy report with an unknown Dual Spec likewise stays bare (`Spec: <Active>`); if that member never answered at all, the whole row reads as no-reply — `Profs` is `-` and the tooltip reads `Professions: no reply yet`, matching the `iLvl` red X — while an inspected member who answered something but sent no profile yet keeps `Profs` as `?` / `Professions: not reported yet`. Hover or focus any row — mouse and controller show the identical tooltip — for the full unabbreviated story: `Spec: Protection (Dual: Fury)`, `Professions: Blacksmithing 300, Engineering 285`, and the `iLvl` line.

The Master Looter's header carries bronze-plate `Sync` and `Verify` buttons beside the sort dropdowns (spatially reachable by `PadNav`, refused in combat). `Sync` pulls item levels and profiles (specs and professions), `Verify` pulls addon versions; each completes within five seconds and silent members resolve to the waiting or no-addon mark. Both are refused in combat (`not available in combat`). Gear changes, joins, takeovers and logins also trigger automatically, so the buttons are a fallback, not the only path.

For the Master Looter, Standings uses a dark chamfered bronze split (`66.5% / 33.5%` over tiled stone, at least `590u` on the left): the left pane shows the live sortable `WowScrollBoxList`, while the right pane houses the **Standings Inspector**:

| Control | Does |
| --- | --- |
| Select raider row | Focuses the right-pane Inspector on that player without leaving the table; the row keeps its selected highlight until another row is picked |
| `Raider Profile` | Below `Import`/`Export`: the selected raider's full spec, Dual Spec, professions with skill ranks, and `iLvl` (the same lines as the row tooltip, with the same waiting/no-addon wording when nothing has been reported). It hides while an inline confirmation is open and returns the moment you cancel or commit |
| `-IP`, `+IP` | Arms inline adjustment confirmation in the right pane; values floor at zero |
| `Step` (`UIStyle.CreateSlider`, 1..10000) | Stepped increment/decrement with left/right arrows or slider; seeds Amount |
| `New session` | Arms inline new-session confirmation: zeroes IP across all stored rows (absent members included) and stamps a new session start time |
| `Import`, `Export` | Opens the inline **Envelope** sub-page |

Every change confirms directly inside the Inspector (zero page-switching): it requires a 1 to 80 character reason (type in the `-- keyboard-task` field or pick one of the 3 preset pills: `Correction`, `Loot received`, `Import baseline`) and, for IP adjustments, an amount of 1 to 50000 (`UIStyle.CreateSlider`). Pressing `PAD2` / `Cancel` cancels inline; editing locks cleanly while a draw is open or role is lost.

## The Logs tab

Every sealed event (award, adjustment, new session, import, forced combat resume) is an immutable entry identified by `epoch:seq`. The live feed renders single-line truncated `WowScrollBoxList` rows newest first (200-entry window; joiners receive 50) inside a dark chamfered bronze pane, with `PAD3` cycling category filters (`All`, `Awards`, `Adjust`, `Sessions`) and `frame.onHot` tooltips showing full untruncated details. Log lines carry a `2px` category colour mark (`titleYellow` for awards, `text` for adjustments, `bad` for session resets, `dim` for import/combat) and highlight with the instant rounded gold hover pill on pointer hover or `PadNav` focus. Log rows never select: clicks and `PAD1` leave no selection gradient or bar behind; D-pad still walks rows with tooltips for reading and scrolling. Bronze-plate **Live** / **Archive** controls switch cleanly to imported archive history without mixing into live order.

## Import and export (inline Envelope sub-page)

Export builds a **Session** string (standings only, small) or an **Archive** string (standings, templates, and logs). Both include absent members. The `Copy` button copies straight to the clipboard when the client permits it; where the client forbids the protected clipboard call (for example controller or focus-synthesized activation), it selects the full string instead and tells you to press Ctrl+C.

Import is paste-only and applies only on full success: a bad header, an `FVR1:` string, an invalid row or a bad template names its cause and changes nothing. A session import keeps your local templates; an archive import restores its own. The import starts a fresh chain on a new epoch, and you are asked to export afterwards because absent members live only on your client.

Before either destructive ledger operation (**New session** or **Import**), Hoardmark automatically snapshots the prior standings, templates, and live log window locally on your active profile (keeping the 3 newest backups, never replicated). Press **Last backup** in the Envelope sub-page (reachable by mouse or controller `PAD1`, disabled with the tooltip `No backup yet` until a backup exists) to load the newest backup as an importable `LVR1:` archive string with its timestamp and reason, then press **Import** to restore standings and templates cleanly. A restore is itself an import, so the state it replaced becomes the newest backup: pressing **Last backup** again after a restore returns what you had just before the restore (an undo), and the earlier backups stay behind it until three newer ones push them out.

See [HDM1 Schema](HDM1-Schema) for the full wire and envelope format.

---

**Previous**: [Playing a Draw](Playing-a-Draw) · **Next**: [Internals](Internals)
