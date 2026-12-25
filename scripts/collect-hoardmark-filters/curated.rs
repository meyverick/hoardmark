//! Saved item filters to curated entries: extraction from the parsed saved-variables table,
//! the exact `data/curated.lua` rendering, and the merge that adds saved entries without ever
//! overwriting a differing curated one.

use crate::lua::{parse_assignments, Value};
use std::collections::BTreeMap;
use std::path::Path;

/// The nine primary professions plus the three secondaries (data/professions.lua order),
/// for the same refusal rules filter.normalize applies.
const PRIMARY: [&str; 9] = [
    "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking",
    "Mining", "Skinning", "Tailoring",
];
const SECONDARY: [&str; 3] = ["Cooking", "First Aid", "Fishing"];

/// One recipe rule as shipped.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Recipe {
    pub skill: u64,
    pub profession: Option<String>,
    pub spell: Option<u64>,
}

/// One saved item filter (a templates.lua override) in curated shape.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FilterEntry {
    pub specs: Vec<String>,
    pub professions: Vec<String>,
    pub recipe: Option<Recipe>,
    pub collect: Option<String>,
    pub note: String,
}

fn string_field(value: &Value, field: &str) -> Result<Vec<String>, String> {
    match value.get(field) {
        None => Ok(Vec::new()),
        Some(list) => list
            .string_list()
            .ok_or_else(|| format!("`{field}` is not a string list")),
    }
}

fn sorted_unique(mut list: Vec<String>) -> Vec<String> {
    list.sort();
    list.dedup();
    list
}

/// One entry from its saved-template table, normalized the way filter.normalize would
/// (sorted lists, legacy `wear` stripped) or refused with the reason.
pub fn entry_from_value(value: &Value) -> Result<FilterEntry, String> {
    if value.as_table().is_none() {
        return Err("the filter is not a table".into());
    }
    let specs = sorted_unique(string_field(value, "specs")?);
    for key in &specs {
        let valid = match key.split_once(':') {
            Some((class, spec)) => {
                !class.is_empty() && !spec.is_empty() && !spec.contains(':')
            }
            None => false,
        };
        if !valid {
            return Err(format!("spec tag `{key}` must look like Class:Spec"));
        }
    }
    let professions = sorted_unique(string_field(value, "professions")?);
    let recipe = match value.get("recipe") {
        None => None,
        Some(raw) => {
            if raw.as_table().is_none() {
                return Err("recipe rule needs a skill".into());
            }
            let skill = raw
                .get("skill")
                .and_then(Value::as_u64)
                .ok_or("recipe rule needs a skill")?;
            let profession = match raw.get("profession") {
                None => None,
                Some(p) => Some(
                    p.as_str()
                        .filter(|s| !s.is_empty())
                        .ok_or("recipe profession is not text")?
                        .to_string(),
                ),
            };
            let spell = match raw.get("spell") {
                None => None,
                Some(s) => Some(
                    s.as_u64()
                        .filter(|n| *n >= 1)
                        .ok_or("recipe rule needs a spell and a skill")?,
                ),
            };
            Some(Recipe {
                skill,
                profession,
                spell,
            })
        }
    };
    for name in &professions {
        let primary = PRIMARY.contains(&name.as_str());
        let secondary = SECONDARY.contains(&name.as_str());
        if !primary && !secondary {
            return Err(format!("{name} is not a profession"));
        }
        if secondary && recipe.is_none() {
            return Err(format!("{name} is a secondary profession and needs a recipe rule"));
        }
    }
    if let Some(rule) = &recipe {
        if professions.is_empty() {
            return Err("recipe rule needs a profession".into());
        }
        if let Some(profession) = &rule.profession {
            if !professions.contains(profession) {
                return Err(format!("recipe rule profession {profession} is not listed"));
            }
        }
    }
    let collect = match value.get("collect") {
        None => None,
        Some(c) => match c.as_str() {
            Some(kind @ ("mount" | "toy" | "heirloom")) => Some(kind.to_string()),
            // The legacy usable-now marker is stripped by filter.normalize; emit no rule.
            Some("wear") => None,
            Some(other) => return Err(format!("unknown collectible kind `{other}`")),
            None => return Err("collectible kind is not text".into()),
        },
    };
    let note = match value.get("note") {
        None => String::new(),
        Some(n) => n
            .as_str()
            .ok_or("note is not text")?
            .to_string(),
    };
    // templates.validate caps notes at 42 characters; a longer saved note is
    // refused here too (skipped with a warning on the saved path).
    if note.len() > 42 {
        return Err("note is longer than 42 characters".into());
    }
    Ok(FilterEntry {
        specs,
        professions,
        recipe,
        collect,
        note,
    })
}

/// Every saved item filter in a parsed saved-variables root table: only
/// `profiles[*].templates[itemId]`, across all profiles. Malformed entries are skipped
/// with a warning naming the item; a same-item difference between profiles keeps the
/// first profile in sorted key order and warns.
pub fn extract_saved(root: &Value) -> Result<(BTreeMap<u64, FilterEntry>, Vec<String>), String> {
    let db = root
        .get("HoardmarkDB")
        .filter(|v| v.as_table().is_some())
        .unwrap_or(root);
    let profiles = db
        .get("profiles")
        .and_then(Value::as_table)
        .ok_or("saved file has no `HoardmarkDB.profiles` table")?;
    let mut profile_list: Vec<&(Value, Value)> = profiles.iter().collect();
    profile_list.sort_by_key(|(key, _)| key.key_text());
    let mut saved: BTreeMap<u64, FilterEntry> = BTreeMap::new();
    let mut warnings = Vec::new();
    for (profile_key, profile) in profile_list {
        let Some(templates) = profile.get("templates") else {
            continue;
        };
        let Some(entries) = templates.as_table() else {
            return Err(format!(
                "profile {} `templates` is not a table",
                profile_key.key_text()
            ));
        };
        let mut by_id: Vec<(u64, &Value)> = Vec::new();
        for (key, value) in entries {
            match key.as_u64() {
                Some(id) => by_id.push((id, value)),
                None => {
                    warnings.push(format!(
                        "skipped template key {}: not an item id",
                        key.key_text()
                    ));
                }
            }
        }
        by_id.sort_by_key(|(id, _)| *id);
        for (id, value) in by_id {
            match entry_from_value(value) {
                Err(reason) => warnings.push(format!("skipped item {id}: {reason}")),
                Ok(entry) => match saved.get(&id) {
                    None => {
                        saved.insert(id, entry);
                    }
                    Some(kept) if *kept != entry => {
                        warnings.push(format!(
                            "item {id} differs between profiles; kept the first profile's filter"
                        ));
                    }
                    _ => {}
                },
            }
        }
    }
    Ok((saved, warnings))
}

/// The entries of an existing curated file. A malformed entry is a hard error: the
/// collector refuses to rewrite a file it cannot fully read.
pub fn extract_curated(text: &str) -> Result<BTreeMap<u64, FilterEntry>, String> {
    let assignments = parse_assignments(text)?;
    let table = assignments
        .iter()
        .find(|(name, _)| name == "CURATED_FILTERS")
        .map(|(_, v)| v)
        .ok_or("curated file has no CURATED_FILTERS assignment")?;
    let fields = table
        .as_table()
        .ok_or("CURATED_FILTERS is not a table")?;
    let mut out = BTreeMap::new();
    for (key, value) in fields {
        let id = key
            .as_u64()
            .ok_or_else(|| format!("curated key {} is not an item id", key.key_text()))?;
        let entry = entry_from_value(value)
            .map_err(|e| format!("curated item {id}: {e}"))?;
        out.insert(id, entry);
    }
    Ok(out)
}

/// A Lua double-quoted string literal: backslash, quote and control characters escaped
/// the way a Lua literal requires.
pub fn escape_string(text: &str) -> String {
    let mut out = String::with_capacity(text.len() + 2);
    out.push('"');
    for c in text.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 || (c as u32) == 0x7f => {
                out.push_str(&format!("\\{:03}", c as u32));
            }
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn string_list_render(list: &[String]) -> String {
    if list.is_empty() {
        "{}".to_string()
    } else {
        format!(
            "{{ {} }}",
            list.iter().map(|s| escape_string(s)).collect::<Vec<_>>().join(", ")
        )
    }
}

/// One curated entry line (tab-indented, trailing comma), the exact shipped format.
pub fn render_entry(id: u64, entry: &FilterEntry) -> String {
    let mut line = format!(
        "\t[{id}] = {{ specs = {}, professions = {}",
        string_list_render(&entry.specs),
        string_list_render(&entry.professions)
    );
    if let Some(recipe) = &entry.recipe {
        line.push_str(&format!(", recipe = {{ skill = {}", recipe.skill));
        if let Some(profession) = &recipe.profession {
            line.push_str(&format!(", profession = {}", escape_string(profession)));
        }
        if let Some(spell) = recipe.spell {
            line.push_str(&format!(", spell = {spell}"));
        }
        line.push_str(" }");
    }
    if let Some(collect) = &entry.collect {
        line.push_str(&format!(", collect = {}", escape_string(collect)));
    }
    line.push_str(&format!(", note = {} }},\n", escape_string(&entry.note)));
    line
}

/// The assignment block alone: the empty single assignment, or one entry per line.
pub fn render_assignment(entries: &BTreeMap<u64, FilterEntry>) -> String {
    if entries.is_empty() {
        return "ns.CURATED_FILTERS = {}\n".to_string();
    }
    let mut out = String::from("ns.CURATED_FILTERS = {\n");
    for (id, entry) in entries {
        out.push_str(&render_entry(*id, entry));
    }
    out.push_str("}\n");
    out
}

/// The canonical header for a fresh curated file: the shipped file's own header, so a
/// first write over no file reads exactly like the hand-maintained one.
pub const HEADER: &str = concat!(
    "-- data/curated.lua -- the hand-maintained curated item-filter database (design D9). This is\n",
    "-- the middle layer when a staged filter resolves: the Master Looter's saved override first,\n",
    "-- then this file, then the generated default, then the empty filter (filter_defaults.lua).\n",
    "-- It holds what game data cannot give, above all which specs an item suits; specs are never\n",
    "-- generated. The filters generator never writes this file. The maintainer collector\n",
    "-- (scripts/collect-hoardmark-filters.rs, task 2.3) is the only script that writes it,\n",
    "-- by rewriting the whole table below from saved item filters, sorted by item id.\n",
    "--\n",
    "-- Exact format the collector emits (one entry per line, item ids ascending, no trailing\n",
    "-- spaces, file ends with a newline):\n",
    "--\n",
    "--   ns.CURATED_FILTERS = {\n",
    "--   \t[330] = { specs = {}, professions = { \"Cooking\" }, recipe = { skill = 75, profession = \"Cooking\" }, collect = \"mount\", note = \"for the tank\" },\n",
    "--   \t[22311] = { specs = { \"Priest:All\" }, professions = { \"Tailoring\" }, note = \"\" },\n",
    "--   }\n",
    "--\n",
    "-- Entry fields follow the saved-template shape (templates.lua), in this order:\n",
    "-- `specs` and `professions` are always present (possibly empty string lists, double-quoted,\n",
    "-- in the filter's sorted order); `recipe` appears only when the filter has one, shaped\n",
    "-- `{ skill = N }` plus `, profession = \"Name\"` when the recipe names a profession and\n",
    "-- `, spell = N` only when a legacy spell is stored; `collect` appears only when set\n",
    "-- (\"mount\", \"toy\", or \"heirloom\"); `note` is always present (possibly \"\"). String values\n",
    "-- escape backslash, double-quote, and control characters the way a Lua literal requires.\n",
    "-- An empty database is the single assignment `ns.CURATED_FILTERS = {}` with no entry lines.\n",
    "--\n",
    "-- filter_defaults.resolve reads this table at resolve time; a missing or malformed entry\n",
    "-- is refused by filter.normalize and that item falls through to the generated default.\n",
    "\nlocal ns = _G.Hoardmark\n"
);

/// The whole curated file: the existing file's header (everything through its
/// `local ns = _G.Hoardmark` line) when there is one, else the canonical header,
/// then a blank line and the assignment block.
pub fn render_file(existing: Option<&str>, entries: &BTreeMap<u64, FilterEntry>) -> Result<String, String> {
    let header = match existing {
        Some(text) => {
            let marker = "local ns = _G.Hoardmark";
            let at = text
                .find(marker)
                .ok_or("existing curated file has no `local ns = _G.Hoardmark` header")?;
            let end = text[at..]
                .find('\n')
                .map(|i| at + i + 1)
                .unwrap_or(text.len());
            text[..end].to_string()
        }
        None => HEADER.to_string(),
    };
    Ok(format!("{header}\n{}", render_assignment(entries)))
}

/// What one collection run did and found.
pub struct Outcome {
    pub added: Vec<u64>,
    /// `(item id, curated line, saved line)` for entries kept rather than overwritten.
    pub differing: Vec<(u64, String, String)>,
    pub warnings: Vec<String>,
    pub wrote: bool,
}

/// Merges saved entries into the existing curated map: new ids are added, a differing
/// saved entry is reported and the curated entry kept, an identical one is a no-op.
pub fn merge(
    existing: &BTreeMap<u64, FilterEntry>,
    saved: &BTreeMap<u64, FilterEntry>,
) -> (BTreeMap<u64, FilterEntry>, Vec<u64>, Vec<(u64, String, String)>) {
    let mut merged = existing.clone();
    let mut added = Vec::new();
    let mut differing = Vec::new();
    for (id, entry) in saved {
        match merged.get(id) {
            None => {
                merged.insert(*id, entry.clone());
                added.push(*id);
            }
            Some(kept) if kept != entry => {
                differing.push((*id, render_entry(*id, kept), render_entry(*id, entry)));
            }
            _ => {}
        }
    }
    (merged, added, differing)
}

/// One collection run: parse the saved file (never execute it), take only its saved
/// item filters, merge them into the curated file at `out`, and write only when an
/// entry was added (or the file does not exist yet). `dry_run` writes nothing.
pub fn collect(sv_path: &Path, out_path: &Path, dry_run: bool) -> Result<Outcome, String> {
    let sv_text = std::fs::read_to_string(sv_path)
        .map_err(|e| format!("{}: {e}", sv_path.display()))?;
    let root = Value::Table(
        parse_assignments(&sv_text)?
            .into_iter()
            .map(|(name, value)| (Value::Str(name), value))
            .collect(),
    );
    let (saved, warnings) = extract_saved(&root)?;
    let existing_text = match std::fs::read_to_string(out_path) {
        Ok(text) => Some(text),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
        Err(e) => return Err(format!("{}: {e}", out_path.display())),
    };
    let existing = match &existing_text {
        Some(text) => extract_curated(text)
            .map_err(|e| format!("{}: {e}", out_path.display()))?,
        None => BTreeMap::new(),
    };
    let (merged, added, differing) = merge(&existing, &saved);
    let mut wrote = false;
    if !dry_run && (!added.is_empty() || existing_text.is_none()) {
        let content = render_file(existing_text.as_deref(), &merged)?;
        std::fs::write(out_path, content)
            .map_err(|e| format!("{}: {e}", out_path.display()))?;
        wrote = true;
    }
    Ok(Outcome {
        added,
        differing,
        warnings,
        wrote,
    })
}
