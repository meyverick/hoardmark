> *Architected and directed by Human Intelligence, **implemented by AI**.*

# Hoardmark

Hoardmark keeps raid loot fair across every raid night. The Master Looter lines up the drops, the group votes, and the addon picks the winner by how much each player has earned and spent over time, not by who got lucky tonight.

## What it does

- The Master Looter queues the night's drops and starts a vote for each one.
- Everyone in the group picks how much they want the item: Need, Greed, Roll or Pass. Need and Greed are for players who can use the item.
- The addon names the winner and the Master Looter confirms the award.
- Standings carry over from night to night, so lasting fairness replaces the single-night luck of a plain roll.

## Status

Hoardmark runs on World of Warcraft: Forever with a diegetic Projected HUD interface tailored for both mouse-and-keyboard and gamepad play. It adapts its colors automatically across dawn, day, dusk, and night, mutes cleanly into the background during combat, and keeps vote controls simple with a four-direction arcane compass. Catalog item data attributes [ForeverDB.net](https://foreverdb.net).

## Development note

All commands live under the single `/hoardmark` name, and every window opens from it. A small development-only file lets the author host votes without holding the loot role. It is removed before any release, and the addon then follows the game's own Master Looter assignment.
