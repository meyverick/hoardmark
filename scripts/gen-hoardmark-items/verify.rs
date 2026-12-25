//! Offline validation of the committed catalog files: banner, shape, record contract,
//! strictly ascending unique ids, and `.toc` parity.

use crate::model::{ATTRIBUTION, BANNER, LEGACY_BANNER, MAX_RECORDS_PER_SHARD};

fn shard_number(name: &str) -> Option<usize> {
    name.strip_prefix("data/items_")?
        .strip_suffix(".lua")?
        .parse()
        .ok()
}

/// Decodes one array-element line (`"<record>",` or `'<record>',`) as a Lua string literal.
/// Both delimiters are accepted (the encoder picks per stylua's `AutoPreferDouble`);
/// only the escapes the encoder emits (`\\`, `\"`, `\\'`) are accepted.
fn lua_unquote(line: &str) -> Result<String, String> {
    let line = line.trim().strip_suffix(',').unwrap_or(line.trim());
    let quote = line
        .chars()
        .next()
        .filter(|c| *c == '"' || *c == '\'')
        .ok_or_else(|| format!("not a string literal: `{line}`"))?;
    let inner = line
        .strip_prefix(quote)
        .and_then(|l| l.strip_suffix(quote))
        .ok_or_else(|| format!("not a string literal: `{line}`"))?;
    let mut out = String::with_capacity(inner.len());
    let mut chars = inner.chars();
    while let Some(ch) = chars.next() {
        if ch == '\\' {
            match chars.next() {
                Some('\\') => out.push('\\'),
                Some('"') => out.push('"'),
                Some('\'') => out.push('\''),
                other => {
                    return Err(format!(
                        "bad Lua escape `\\{}` in `{line}`",
                        other.map_or("".to_string(), |c| c.to_string())
                    ))
                }
            }
        } else {
            out.push(ch);
        }
    }
    Ok(out)
}

/// Parses and unescapes one record: `<id>:<quality>:<name>;` with `\;` and `\\` escapes in the
/// name. Returns the item id.
fn parse_record(record: &str) -> Result<u64, String> {
    let body = record
        .strip_suffix(';')
        .ok_or_else(|| "record does not end with `;`".to_string())?;
    let first = body.find(':').ok_or("record has no id separator")?;
    let rest = &body[first + 1..];
    let second = rest.find(':').ok_or("record has no quality separator")?;
    let id_text = &body[..first];
    let quality_text = &rest[..second];
    let name_text = &rest[second + 1..];
    if id_text.is_empty() || !id_text.chars().all(|c| c.is_ascii_digit()) {
        return Err(format!("bad item id `{id_text}`"));
    }
    let id: u64 = id_text
        .parse()
        .map_err(|_| format!("bad item id `{id_text}`"))?;
    if quality_text.len() != 1
        || !(3..=5).contains(
            &quality_text
                .parse::<u32>()
                .map_err(|_| format!("bad quality `{quality_text}`"))?,
        )
    {
        return Err(format!(
            "bad quality `{quality_text}` (want one digit, 3..=5)"
        ));
    }
    let mut name = String::with_capacity(name_text.len());
    let mut chars = name_text.chars();
    while let Some(ch) = chars.next() {
        match ch {
            '\\' => match chars.next() {
                Some('\\') => name.push('\\'),
                Some(';') => name.push(';'),
                other => {
                    return Err(format!(
                        "bad name escape `\\{}`",
                        other.map_or("".to_string(), |c| c.to_string())
                    ))
                }
            },
            ';' => return Err("unescaped `;` in name".into()),
            c if c.is_control() => return Err("control character in name".into()),
            c => name.push(c),
        }
    }
    if name.is_empty() {
        return Err("empty name".into());
    }
    Ok(id)
}

/// Every problem in the files `(name, content)` against the manifest text; empty when valid.
pub fn verify(files: &[(String, String)], toc: &str) -> Vec<String> {
    let mut errors = Vec::new();
    if files.is_empty() {
        errors.push("no data/items_N.lua file exists".to_string());
    }
    let listed: Vec<&str> = toc
        .lines()
        .filter(|l| {
            let l = l.trim();
            l.starts_with("data/items_") && l.ends_with(".lua")
        })
        .collect();
    for (name, _) in files {
        if !listed.iter().any(|l| l.trim() == name.as_str()) {
            errors.push(format!("{name} is missing from Hoardmark.toc"));
        }
    }
    for name in &listed {
        if !files.iter().any(|(n, _)| n == name.trim()) {
            errors.push(format!(
                "Hoardmark.toc lists {}, which does not exist",
                name.trim()
            ));
        }
    }
    let mut ordered: Vec<&(String, String)> = files.iter().collect();
    ordered.sort_by_key(|(name, _)| shard_number(name).unwrap_or(usize::MAX));
    let mut previous: Option<u64> = None;
    for (name, content) in ordered {
        if !content.contains(BANNER) && !content.contains(LEGACY_BANNER) {
            errors.push(format!("{name} lacks the generated banner"));
        }
        if !content.contains(ATTRIBUTION) {
            errors.push(format!("{name} lacks the ForeverDB attribution line"));
        }
        if !content.contains("local ns = _G.Hoardmark") {
            errors.push(format!("{name} lacks the `local ns = _G.Hoardmark` header"));
        }
        if !content.contains("ns.itemCatalog.feed({") {
            errors.push(format!("{name} lacks the ns.itemCatalog.feed call"));
        }
        let mut records = 0usize;
        for line in content.lines() {
            let line = line.trim();
            if !line.starts_with('"') && !line.starts_with('\'') {
                continue;
            }
            records += 1;
            match lua_unquote(line).and_then(|r| parse_record(&r)) {
                Ok(id) => {
                    if let Some(prev) = previous {
                        if id <= prev {
                            errors.push(format!(
                                "{name}: record id {id} is not strictly ascending (previous {prev})"
                            ));
                        }
                    }
                    previous = Some(id);
                }
                Err(e) => errors.push(format!("{name}: bad record `{line}` ({e})")),
            }
        }
        if records > MAX_RECORDS_PER_SHARD {
            errors.push(format!(
                "{name}: {records} records exceeds the {MAX_RECORDS_PER_SHARD}-record shard cap"
            ));
        }
        if records == 0 {
            errors.push(format!("{name}: no records feed"));
        }
    }
    errors
}
