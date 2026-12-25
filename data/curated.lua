-- data/curated.lua -- the hand-maintained curated item-filter database (design D9). This is
-- the middle layer when a staged filter resolves: the Master Looter's saved override first,
-- then this file, then the generated default, then the empty filter (filter_defaults.lua).
-- It holds what game data cannot give, above all which specs an item suits; specs are never
-- generated. The filters generator never writes this file. The maintainer collector
-- (modules/scripts/collect-hoardmark-filters.rs, task 2.3) is the only script that writes it,
-- by rewriting the whole table below from saved item filters, sorted by item id.
--
-- Exact format the collector emits (one entry per line, item ids ascending, no trailing
-- spaces, file ends with a newline):
--
--   ns.CURATED_FILTERS = {
--   	[330] = { specs = {}, professions = { "Cooking" }, recipe = { skill = 75, profession = "Cooking" }, collect = "mount", note = "for the tank" },
--   	[22311] = { specs = { "Priest:All" }, professions = { "Tailoring" }, note = "" },
--   }
--
-- Entry fields follow the saved-template shape (templates.lua), in this order:
-- `specs` and `professions` are always present (possibly empty string lists, double-quoted,
-- in the filter's sorted order); `recipe` appears only when the filter has one, shaped
-- `{ skill = N }` plus `, profession = "Name"` when the recipe names a profession and
-- `, spell = N` only when a legacy spell is stored; `collect` appears only when set
-- ("mount", "toy", or "heirloom"); `note` is always present (possibly ""). String values
-- escape backslash, double-quote, and control characters the way a Lua literal requires.
-- An empty database is the single assignment `ns.CURATED_FILTERS = {}` with no entry lines.
--
-- filter_defaults.resolve reads this table at resolve time; a missing or malformed entry
-- is refused by filter.normalize and that item falls through to the generated default.

local ns = _G.Hoardmark

ns.CURATED_FILTERS = {}
