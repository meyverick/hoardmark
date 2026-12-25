//! Records to sharded Lua files: one `"<id>:<quality>:<name>;"` string per array element, plus
//! the `.toc` rewrite. Output is stable under `stylua` and byte-identical for equal input.

use crate::model::{ItemRecord, ATTRIBUTION, BANNER, MAX_RECORDS_PER_SHARD};

/// One Lua file to write: its `.toc`-relative name and content.
pub struct Shard {
    pub name: String,
    pub content: String,
}

/// Escapes a name for the record body: control characters (including newlines and tabs) fold to
/// a single space each, `\` becomes `\\`, and `;` becomes `\;`. Colons stay literal.
pub fn escape_name(name: &str) -> String {
    let mut out = String::with_capacity(name.len());
    for ch in name.chars() {
        match ch {
            '\\' => out.push_str("\\\\"),
            ';' => out.push_str("\\;"),
            c if c.is_control() => out.push(' '),
            c => out.push(c),
        }
    }
    out
}

/// The record string one item feeds: `"<id>:<quality>:<escaped name>;"`.
pub fn record_string(record: &ItemRecord) -> String {
    format!(
        "{}:{}:{};",
        record.id,
        record.quality,
        escape_name(&record.name)
    )
}

/// A record as a Lua string literal (backslashes and the delimiting quote escaped so the
/// Lua-decoded string equals the record). The delimiter follows stylua's
/// `AutoPreferDouble` choice so generated shards are format-stable: single quotes only
/// when the record holds fewer `'` than `"` (e.g. one apostrophe and a quoted nickname),
/// double quotes otherwise (ties included).
pub fn lua_literal(record: &str) -> String {
    let singles = record.matches('\'').count();
    let doubles = record.matches('"').count();
    if singles < doubles {
        format!("'{}'", record.replace('\\', "\\\\").replace('\'', "\\'"))
    } else {
        format!("\"{}\"", record.replace('\\', "\\\\").replace('"', "\\\""))
    }
}

fn header(n: usize, build: &str) -> String {
    let build_part = if build.is_empty() {
        String::new()
    } else {
        format!(", build {build}")
    };
    format!(
        "-- data/items_{n}.lua -- {BANNER}\n\
         -- {ATTRIBUTION}{build_part}.\n\nlocal ns = _G.Hoardmark\n"
    )
}

/// Splits records (already deduped and sorted ascending by id) into shard files.
pub fn render(records: &[ItemRecord], build: &str) -> Vec<Shard> {
    let mut shards = Vec::new();
    for chunk in records.chunks(MAX_RECORDS_PER_SHARD) {
        let n = shards.len() + 1;
        let mut content = header(n, build);
        content.push_str("\nns.itemCatalog.feed({\n");
        for record in chunk {
            content.push_str(&format!("\t{},\n", lua_literal(&record_string(record))));
        }
        content.push_str("})\n");
        shards.push(Shard {
            name: format!("data/items_{n}.lua"),
            content,
        });
    }
    shards
}

fn is_removed(line: &str) -> bool {
    let line = line.trim();
    line == "data/items.lua"
        || line
            .strip_prefix("data/items_")
            .and_then(|r| r.strip_suffix(".lua"))
            .is_some_and(|s| !s.is_empty() && s.chars().all(|c| c.is_ascii_digit()))
}

/// The `.toc` with its `data/items.lua` (legacy) and `data/items_*.lua` lines replaced by
/// `names` at the first removed line's place, else after `itemcatalog.lua`, else after
/// `data/professions.lua`. Other lines are never touched.
pub fn rewrite_toc(toc: &str, names: &[String]) -> Result<String, String> {
    let mut kept: Vec<&str> = Vec::new();
    let mut insert_at: Option<usize> = None;
    for line in toc.lines() {
        if is_removed(line) {
            if insert_at.is_none() {
                insert_at = Some(kept.len());
            }
        } else {
            kept.push(line);
        }
    }
    let at = match insert_at {
        Some(at) => at,
        None => ["itemcatalog.lua", "data/professions.lua"]
            .iter()
            .find_map(|a| kept.iter().position(|l| l.trim() == *a).map(|p| p + 1))
            .ok_or("the manifest lists neither data/items.lua, data/items_*.lua, itemcatalog.lua, nor data/professions.lua")?,
    };
    let mut out: Vec<&str> = kept[..at].to_vec();
    out.extend(names.iter().map(String::as_str));
    out.extend(&kept[at..]);
    Ok(out.join("\n") + "\n")
}
