---
okf_version: "0.2"
type: WikiPage
title: "Hoardmark: Standings and Logs"
tier: practitioner
generated: { by: "agent:coding-agent", at: "2026-11-14T00:00:00Z" }
status: stable
---

# Standings and Logs

## Item Points, Need tickets, and seal-time price

Every tracked player holds a whole-number **Item Points** (`IP`) session balance, starting at `0 IP`. Each player's **Need tickets** derive from their balance held before the draw: `max(1, floor(5000 / (IP + 50)))` (`100` tickets at `0 IP`, `66` at `25 IP`, `50` at `50 IP`, `33` at `100 IP`, down to a floor of `1` ticket so no player is ever locked out).

Inside Need, the host builds cumulative prefix sums over the claimants sorted by canonical name and draws one integer `u` in `[1, S]`. Inside Greed and Roll, every claimant holds `1` ticket regardless of `IP`. The `CLOSE` broadcast carries `u`, `S`, and every voter's ticket count so any client can replay the exact winner.

No item carries a staged cost. When a Need win seals, its integer price (`0` to `100 IP`) is set from two factors via one round-half-up division: **contention** (`(claimants - 1) / (eligible - 1)`, zero when only one player claimed Need) and **replacement** (`min(owned, itemLevel) / itemLevel` from the winner's best usable owned piece in equipment or bags for that slot group, or `1` for non-equipment items). On equipment items, the host waits for a voter's owned level before accepting Need (and drops it at lock if never reported); if a winner's owned level is still unknown at seal, it is priced as an equal item (`R = 1`), never free. An uncontested Need win or a known empty slot (`0`, or fewer than two pieces for a paired slot) prices at `0 IP` and logs as `free need`. Greed and Roll wins always charge nothing and log as `free greed` or `free roll`.

## The Standings tab

Rows show present members only, with class colours, inside a `WowScrollBoxList` table headed by the active count, the `Session started HH:MM` line, and one toolbar row sharing a single row height. As Master Looter the row is left-aligned (`Verify`, `Sync`, sort column, sort direction), starting at the table header's left edge and ending inside the left pane at every allowed size; peers without host controls see the status line at the left and the two sort dropdowns anchored top-right above the sortable columns, with full left-aligned labels. Rows rest as parchment bands over the marble inset and wash blue on hover or focus: mouse hover, gamepad focus, and keyboard-arrow focus all wash the same `groupfinder-highlightbar-blue` highlight with the same tooltip; the marker ring additionally marks the focused row, and `PAD1` selects it. The focus anchor never captures the pointer, so every row answers mouseover even while keyboard or gamepad focus rests on it. The selected row keeps a persistent yellow `groupfinder-highlightbar-yellow` wash plus a 3-unit accent mark on its left edge until another row is picked; focus (blue) and selection (yellow) are independent, so a focused-selected row shows both washes stacked. Sort defaults to `Tickets` descending; available sort columns are `Tickets`, `IP`, `iLvl: current`, `iLvl: max`, and `Name` (item-level keys compare parsed levels numerically with members lacking data pinned last in both directions). Hover or focus a column header for what `IP`, `Tickets`, and `iLvl` mean. Non-host peers see a full-width single-pane read-only table (`1-pane`).

Names take one explicit-width line from a single column table (`Tickets` 50 at right offset 10, `IP` 44 at 68, `iLvl` 80 at 120; name reserve 208): a nine-character name shows in full at the default size, a wider name truncates to leading characters plus `...` on the same line and never wraps into the numeric columns.

The `iLvl` cell reads session `current/max` in full two-decimal form. A question mark means the member's addon answered but sent no level yet (`iLvl: not reported yet`); a red X means the member never answered at all (`iLvl: no reply yet`, including trial accounts, which cannot send); the corner badge on the role icon means that member's addon is older than the newest version heard in the group, yours included. Hover or focus a row for the headline plus the wrapped cause (`Sync asks again.` only for the Master Looter); no version strings are shown anywhere. The red mark is vertically centered on its row (measured 0.0 units off in the simulator: no change). Average item levels live only for the session and never feed slot pricing directly (slot pricing uses the owned-gear scan).

The Master Looter's header carries `Sync` and `Verify` beside the sort dropdowns (controller-reachable through the sort focus zone with a live footer legend, refused in combat). `Sync` pulls overall levels, `Verify` pulls addon versions; each completes within five seconds and silent members resolve to the waiting or no-addon mark. Gear changes, joins, takeovers and logins also trigger automatically, so the buttons are a fallback, not the only path.

For the Master Looter, Standings uses a 50/50 Track B split: the left `InsetFrameTemplate` pane shows the live sortable `WowScrollBoxList`, while the right `InsetFrameTemplate` pane houses the **Standings Inspector**:

| Control | Does |
| --- | --- |
| Select raider row | Focuses the right-pane Inspector on that player without leaving the table; the row keeps the yellow selected wash until another row is picked |
| `-IP`, `+IP` | Arms inline adjustment confirmation in the right pane; values floor at zero |
| `Step` (`UIStyle.CreateValueRow`, 1..10000) | Stepped increment/decrement with left/right arrows, triggers, or wheel; seeds Amount |
| `New session` | Arms inline new-session confirmation: zeroes IP across all stored rows (absent members included) and stamps a new session start time |
| `Import`, `Export` | Opens the inline **Envelope** sub-page (`120ms` cross-fade) |

Every change confirms directly inside the Inspector (zero page-switching): it requires a 1 to 80 character reason (type in the `-- keyboard-task` field or pick one of the 3 preset pills: `Correction`, `Loot received`, `Import baseline`) and, for IP adjustments, an amount of 1 to 50000 (`UIStyle.CreateValueRow`). Pressing `PAD2` / `Cancel` cancels inline; editing locks cleanly while a draw is open or role is lost.

## The Logs tab

Every sealed event (award, adjustment, new session, import, forced combat resume) is an immutable entry identified by `epoch:seq`. The live feed renders single-line truncated `WowScrollBoxList` rows newest first (200-entry window; joiners receive 50), with `PAD3` cycling category filters (`All`, `Awards`, `Adjust`, `Sessions`) and `frame.onHot` tooltips showing full untruncated details. Log lines rest as parchment bands over the marble inset with a 2px category band marker, and wash blue on hover or focus: mouse hover, gamepad focus, and keyboard-arrow focus all wash the same `groupfinder-highlightbar-blue` highlight with the same tooltip; the marker ring additionally marks the focused line. Log rows never select: clicks and `PAD1` leave no highlight behind; the D-pad still walks the blue focus with tooltips for reading and scrolling. **Archive** switches cleanly to imported archive history without mixing into live order.

## Import and export (inline Envelope sub-page)

Export builds a **Session** string (standings only, small) or an **Archive** string (standings, templates, and logs). Both include absent members. The `Copy` button copies straight to the clipboard when the client permits it; where the client forbids the protected clipboard call (for example controller or focus-synthesized activation), it selects the full string instead and tells you to press Ctrl+C.

Import is paste-only and applies only on full success: a bad header, an `FVR1:` string, an invalid row or a bad template names its cause and changes nothing. A session import keeps your local templates; an archive import restores its own. The import starts a fresh chain on a new epoch, and you are asked to export afterwards because absent members live only on your client.

Before either destructive ledger operation (**New session** or **Import**), Hoardmark automatically snapshots the prior standings, templates, and live log window locally on your active profile (keeping the 3 newest backups, never replicated). Press **Last backup** in the Envelope sub-page (reachable by mouse or controller `PAD1`, disabled with the tooltip `No backup yet` until a backup exists) to load the newest backup as an importable `LVR1:` archive string with its timestamp and reason, then press **Import** to restore standings and templates cleanly. A restore is itself an import, so the state it replaced becomes the newest backup: pressing **Last backup** again after a restore returns what you had just before the restore (an undo), and the earlier backups stay behind it until three newer ones push them out.

See [HDM1 Schema](HDM1-Schema.md) for the format.
