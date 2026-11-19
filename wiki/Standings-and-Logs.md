---
okf_version: "0.2"
type: WikiPage
title: "Hoardmark: Standings and Logs"
tier: practitioner
generated: { by: "agent:coding-agent", at: "2026-11-14T00:00:00Z" }
status: stable
---

# Standings and Logs

## EP, IP and priority

Every tracked player holds whole-number **Effort Points** (EP) and **Item Points** (IP). A new player starts at 500 EP and 0 IP. **Priority** is `PR = EP / (IP + 100)`, compared exactly (cross-multiplied integers, never rounded).

Inside Need the higher PR wins, then the host roll. Inside Greed and Roll the host roll alone decides and PR plays no part. Exact ties fall to a hash of the draw id and the tied names, so a replay elects the same winner.

Item cost follows the mockup formula, `100 * (itemLevel / 81)^2.2 * slotWeight * qualityMultiplier * vendorFactor` with a 5 IP minimum, resolved once when the item is staged and never recomputed. Need wins charge the full cost; Greed and Roll wins charge nothing, and the log reads `free greed` or `free roll`.

## The Standings tab

Rows show present members only, with class colours, inside a `WowScrollBoxList` table. Rows rest as parchment bands over the marble inset and wash blue on hover or focus: the mouse hover wash and the gamepad focus wash are the same `groupfinder-highlightbar-blue` highlight, and `PAD1` selects the focused row. Click a column header to sort: Raider starts ascending, EP, IP, PR, `iLvl: current` and `iLvl: max` start descending; the two item-level keys compare parsed levels numerically with members lacking data pinned last in both directions. Hover or focus a header for what EP, IP, PR and iLvl mean. Non-host peers see a full-width single-pane read-only table (`1-pane`).

The `iLvl` cell reads session `current/max` in full two-decimal form. A question mark means the member's addon answered but sent no level yet; a red X means the member never answered at all (including trial accounts, which cannot send); the corner badge on the role icon means that member's addon is older than the newest version heard in the group, yours included. Hover or focus a row for the exact numbers and cause; no version strings are shown anywhere. Item levels live only for the session, are reported honestly without authentication, and never feed loot cost math.

The Master Looter's header carries `Sync` and `Verify` beside the sort dropdowns (controller-reachable through the sort focus zone with a live footer legend, refused in combat). `Sync` pulls overall levels, `Verify` pulls addon versions; each completes within five seconds and silent members resolve to the waiting or no-addon mark. Gear changes, joins, takeovers and logins also trigger automatically, so the buttons are a fallback, not the only path.

For the Master Looter, Standings uses a 50/50 Track B split: the left `InsetFrameTemplate` pane shows the live sortable `WowScrollBoxList`, while the right `InsetFrameTemplate` pane houses the **Standings Inspector**:

| Control | Does |
| --- | --- |
| Select raider row | Focuses the right-pane Inspector on that player without leaving the table |
| `-EP`, `+EP`, `-IP`, `+IP` | Arms inline adjustment confirmation in the right pane; values floor at zero |
| `Step` (`UIStyle.CreateValueRow`, 1..10000) | Stepped increment/decrement with left/right arrows, triggers, or wheel; seeds Amount |
| `+EP All`, `+IP All`, `Reset All`, `Session Reset IP` | Arms inline group/ledger bulk confirmation in the right pane |
| `Import`, `Export` | Opens the inline **Envelope** sub-page (`120ms` cross-fade) |

Every change confirms directly inside the Inspector (zero page-switching): it requires a 1 to 80 character reason (type in the `-- keyboard-task` field or pick one of the 5 preset pills: `Correction`, `Attendance`, `Boss kill`, `Loot received`, `Import baseline`) and, for non-reset edits, an amount of 1 to 50000 (`UIStyle.CreateValueRow`). Pressing `PAD2` / `Cancel` cancels inline; editing locks cleanly while a draw is open or role is lost.

## The Logs tab

Every sealed event (award, adjustment, bulk, reset, import, forced combat resume) is an immutable entry identified by `epoch:seq`. The live feed renders single-line truncated `WowScrollBoxList` rows newest first (200-entry window; joiners receive 50), with `PAD3` cycling category filters and `frame.onHot` tooltips showing full untruncated details. Log lines rest as parchment bands over the marble inset with a 2px category band marker, and wash blue on hover or focus: the mouse hover wash and the gamepad focus wash are the same `groupfinder-highlightbar-blue` highlight. **Archive** switches cleanly to imported archive history without mixing into live order.

## Import and export (inline Envelope sub-page)

Export builds a **Session** string (standings only, small) or an **Archive** string (standings, templates, and logs). Both include absent members. The `Copy` button copies straight to the clipboard when the client permits it; where the client forbids the protected clipboard call (for example controller or focus-synthesized activation), it selects the full string instead and tells you to press Ctrl+C.

Import is paste-only and applies only on full success: a bad header, an `FVR1:` string, an invalid row or a bad template names its cause and changes nothing. A session import keeps your local templates; an archive import restores its own. The import starts a fresh chain on a new epoch, and you are asked to export afterwards because absent members live only on your client.

See [HDM1 Schema](HDM1-Schema.md) for the format.
