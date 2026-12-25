**[Home](Home)** / **Player Guides** / **Playing a Draw**

Who may vote what on each draw, how the Master Looter's item filters are resolved, and what happens from staging to seal. For the rule engine and file layout behind this page, see [Internals](Internals).

## Contents

* [Who may vote what](#who-may-vote-what)
* [Item filters: three layers](#item-filters-three-layers)
* [The curated database and its collector](#the-curated-database-and-its-collector)
* [During a draw](#during-a-draw)
* [After the seal](#after-the-seal)

## Who may vote what

Every draw offers four choices: **Need**, **Greed**, **Roll**, and **Pass**. Roll and Pass are always open to every roster member. Need and Greed are gated by the item's filter, judged on your own client's facts (your class, level, specs, professions, and the game's answers about the item). A disabled Need or Greed button names the test you failed. A cast vote is final.

Usable-now is the game's own answer to "can this character use this item right now" — class, proficiency, race, and level included. It is required for **Need** on gear, class tokens, collectibles, and unrestricted items, and it is **never** required for Greed. There is no upgrade check of any kind: a weaker item you can use can always be Needed, whatever you are wearing.

### Gear and class tokens

* **Need:** your class is listed by the filter (including any class restriction the item itself carries), you can use the item now, and — where the filter lists specs — your **active** spec is listed.
* **Greed:** your class is listed and — where the filter lists specs — your active **or** second spec is listed. Being able to use it now does not matter: a level 43 Druid can Greed a level 60 leather item she cannot Need yet.

Example: `[Ironweave Boots]` carries a Priest/Mage/Warlock restriction, so a Druid or a Warrior can vote only Roll or Pass on it, a Mage can vote Need when she can wear them now, and Greed regardless of level. `[Corrupted Helm of the Warden]` behaves the same against a Warrior, for a Hunter.

### Recipes

Recipes are judged by the queued item itself, never by a stored spell.

* **Need:** you hold the recipe's profession, your skill in it reaches the learn skill, your character level reaches the item's required level, and you have not learned the recipe yet.
* **Greed:** you hold the profession and have not learned it yet. Skill and level do not matter, so a Blacksmith with skill 100 can Greed a recipe that needs skill 250 but cannot Need it.

Cooking, First Aid, and Fishing are accepted for recipes under exactly these conditions, like any primary profession. A cook with enough Cooking skill can Need a Cooking recipe; nobody can Need or Greed a recipe they already know.

### Mounts, toys, and heirlooms

* **Need:** you do not already own the collectible, and you can use the item now. A level 30 player cannot Need a mount that requires level 40, but can Greed it.
* **Greed:** you do not already own it. Usable-now never matters.

### Crafting materials

* **Need and Greed:** you hold a profession that uses the material. Secondary professions never open materials — meat and cloth stay open to the primary professions that need them, not to every cook.

### Specs: no spec yet versus unreadable

A player below the level where a spec can be chosen has **no spec yet**, and qualifies for spec-narrowed items on class alone, for both Need and Greed. A spec that simply **cannot be read yet** is not the same thing: Need and Greed stay in the "checking" state until it can be read, they never open on class alone by accident. While any check is unanswered the button shows the checking text; your client keeps re-reading locally (on item, skill-line, and talent events, and on a short capped interval) until the answer arrives, the draw ends, or you vote — even if the vote card is hidden.

### Unrestricted items

An item with no restriction at all — no class, profession, recipe, or collectible rule — may be Needed by players who can use it now, and anyone may Roll or Pass. Greed is closed with a reason pointing to Roll. Ticking every class in the editor is the same as clearing the class rule.

## Item filters: three layers

When the Master Looter stages an item, its filter resolves **once** from the first matching layer, used whole — layers are never merged — and then stays frozen with the queued vote for the whole draw, including for a player who joins mid-draw:

1. **Saved override** — the filter the Master Looter saved for that item in the editor (on that Looter's client).
2. **Curated database** — our hand-maintained `data/curated.lua` shipped with the addon (see below).
3. **Generated default** — shipped data generated from game facts: the classes that can use the armor or weapon type, narrowed by the item's own class restriction when it lists one, the professions that use a material, each recipe's profession and learn skill (secondary professions included for recipes), and collectible kinds.

If no layer matches, the filter is empty and the item is unrestricted as above. Generated defaults **never list specs** — specs come only from a saved override or the curated database — so an item with only a generated default is open to any spec of a listed class. Saving or forgetting an override never alters the shipped generated data.

The generated defaults include per-item class restrictions (Uncommon quality and above) taken from [ForeverDB](https://foreverdb.net): for example `[Ironweave Boots]` 22311 lists Priest, Mage, Warlock. Where an item's own class list and its armor-type list share no class, the item's own list is used. Displaying ForeverDB-derived data carries the attribution link above.

## The curated database and its collector

`addons/Hoardmark/data/curated.lua` is a hand-maintained table of item filters, one entry per item id in ascending order, shaped exactly like a saved template (`specs`, `professions`, an optional `recipe`, an optional `collect`, and a `note`). It sits between saved overrides and generated defaults, so it can carry what game data cannot give — above all, which specs an item suits. The filters generator never writes it.

Because a saved override lives only on the Master Looter's client, a maintainer script collects them: `addons/Hoardmark/scripts/collect-hoardmark-filters.rs` reads the `HoardmarkDB` saved-variables file without executing it, copies only the saved item filters into `data/curated.lua`, and reports any entry that differs from the curated entry already there instead of overwriting it. Running it twice over the same saved file changes nothing on the second run. A Master Looter who wants a filter curated can contribute by sending their saved-variables file to the maintainer.

## During a draw

The roster is frozen when the draw starts: the Master Looter broadcasts the item, then the voters table once, and every roster client sees the same rows in the same order for the whole draw. Your declaration itself is a private whisper to the Master Looter carrying only the draw and your tier; the host judges it against the facts it holds. If it is refused, the refusal comes back privately with its reason and your vote is still free to cast again; an accepted vote is final and is confirmed by the public update instead. Votes are public while the draw runs: the host re-broadcasts the whole vote list (at most once a second) as votes arrive, every roster card shows each vote within that window, and rows never move when votes land. Your own Need and Greed availability is judged by the rules above on your client's facts; while a check is unanswered the tier stays disabled with the checking text, and Roll and Pass remain open.

A member who disconnects keeps their row (marked unavailable) and is waited for until the timer; a member who leaves keeps a void row and cannot win; a player who joins after the start has no row and no vote. A roster member who reconnects while voting is still open receives the card with the votes cast so far; after the lock, no live card appears. The draw locks at the timer, or early once everyone who can still vote has voted (with a short settle window) — unavailable members are always waited out to the timer.

**The screens a draw uses.** On the Master Looter's Create screen, **Refresh** sits beside **Validate & Roll** and re-runs the start-gate checks without starting a roll; the gate reason above the buttons wraps to two lines, with every blocking member and cause in its tooltip. Raiders see the live vote card: a `56x56` rarity-bordered item socket, the bracket-less quality-coloured item name with the Master Looter's quoted note beneath it (replaced by `You voted <Tier>` once you declare), one row of four tier buttons (Need ticket-in-ring, Greed coin, Roll dice, Pass cross), a countdown capsule with seconds and bar, and the frozen voters table — Name, Vote, Available, Need counter, Specs, and Profs, one row per member present at the start, in an order that never moves. Unknown spec or profession cells read `?`; a leaver's vote cell reads `Leaver`. While the roster is still arriving, the header, tiers, and timer stay usable over a `Loading voters...` line instead of a partial table. The footer holds a **Voters** collapse plate (header, tiers, and timer stay usable with the table hidden), a **Rows** slider (choices `3, 5, 8, 12, 20, 40`, clamped to 60% of screen height and remembered between draws), and a mouse grip for the same resize; drag the card body to move it, and it reopens where you left it. Hover or focus any voters row for the full spec line, professions with ranks, and `Need counter: N`.

**Controller steps.** Step into the card and walk the tier row with D-pad — Need, Greed, Roll, Pass — then `PAD1` to vote; a dimmed tier stays focusable so its tooltip (or `PAD1`) names the test you failed. Keep stepping to reach the **Voters** plate, then the table rows (D-pad scrolls the table), then **Rows**: grab it with `PAD1`, step the visible-row count, and release with `PAD2`. `PAD2` or `Escape` releases controller focus without hiding the card, and glyph hints appear only in Gamepad UI. With a mouse: click a tier icon, drag the grip or use the slider, and drag the body to reposition. In combat the card dims and locks tiers, grip, slider, and drag; plain lifecycle closing still works.

## After the seal

Sealing happens at the lock — there is no separate validate, re-roll, or dismiss step. The winning tier is the best tier with votes: Need first, then Greed, then Roll. Among Need voters the lowest Need counter wins, ties broken by the published replayable random pick; Greed and Roll use that same pick among their tier's voters. A Need win adds exactly one point to the winner's counter at the seal — including an uncontested win — and Greed, Roll, and Pass add nothing. The close record carries the final voters table and the draw numbers, so every client can replay the published result, and the sealed roll is recorded in History on every client with each voter's pre-roll counter and the line saying why the winner won. On the card itself, the name box's second line switches to `<winner> wins <Tier>` (or `No votes.`) before the card hides; the same roll then sits in the History tab, where D-pad walks the roll list on the left and the right pane shows the frozen voters table and result line.

---

**Previous**: [How Hoardmark Works](How-Hoardmark-Works) · **Next**: [Standings and Logs](Standings-and-Logs)
