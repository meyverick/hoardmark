//! Offline validation of the committed data files: shape, attribution, size, and `.toc` parity.

use crate::model::{ATTRIBUTION, CLASS_ALL, MAX_LINES, PROFESSION_ALL, RECIPE_BIT_MAX};

fn field(parts: &[&str], i: usize) -> Option<u64> {
    parts.get(i)?.parse().ok()
}

fn check_record(kind: &str, record: &str) -> Result<(), String> {
    let parts: Vec<&str> = record.split(':').collect();
    let ok = match (kind, parts.len()) {
        ("reagents", 2) => field(&parts, 0).is_some() && matches!(field(&parts, 1), Some(m) if (1..=u64::from(PROFESSION_ALL)).contains(&m)),
        ("recipes", 4) => {
            // One recipe bit over all twelve professions (primary 0..=8, secondary 9..=11).
            field(&parts, 0).is_some()
                && field(&parts, 1).is_some()
                && field(&parts, 2).is_some()
                && matches!(field(&parts, 3), Some(b) if b.is_power_of_two() && b <= u64::from(RECIPE_BIT_MAX))
        }
        ("itemclasses", 2) => field(&parts, 0).is_some()
            && matches!(field(&parts, 1), Some(m) if (1..=u64::from(CLASS_ALL)).contains(&m)),
        ("gear", 3) => {
            field(&parts, 0).is_some()
                && field(&parts, 1).is_some()
                && matches!(field(&parts, 2), Some(m) if (1..u64::from(CLASS_ALL)).contains(&m))
        }
        _ => false,
    };
    if ok {
        Ok(())
    } else {
        Err(format!("bad {kind} record `{record}` (a profession or class outside the known lists, or a malformed entry)"))
    }
}

/// Every problem in the files `(name, content)` against the manifest text; empty when valid.
pub fn verify(files: &[(String, String)], toc: &str) -> Vec<String> {
    let mut errors = Vec::new();
    if files.is_empty() {
        errors.push("no data/filters_N.lua file exists".to_string());
    }
    let listed: Vec<&str> = toc
        .lines()
        .filter(|l| l.starts_with("data/filters_") && l.ends_with(".lua"))
        .collect();
    for (name, _) in files {
        if !listed.contains(&name.as_str()) {
            errors.push(format!("{name} is missing from Hoardmark.toc"));
        }
    }
    for name in &listed {
        if !files.iter().any(|(n, _)| n == name) {
            errors.push(format!("Hoardmark.toc lists {name}, which does not exist"));
        }
    }
    for (name, content) in files {
        if !content.contains(ATTRIBUTION) {
            errors.push(format!("{name} lacks the ForeverDB attribution line"));
        }
        if content.lines().count() > MAX_LINES {
            errors.push(format!("{name} is longer than {MAX_LINES} lines"));
        }
        let mut kind = "";
        for line in content.lines() {
            if let Some(rest) = line.strip_prefix("ns.filterdb.feed(\"") {
                kind = rest.split('"').next().unwrap_or("");
            } else if let Some(text) = line.trim().strip_prefix('"') {
                let text = text.trim_end_matches(',').trim_end_matches('"');
                for record in text.split(';').filter(|r| !r.is_empty()) {
                    if let Err(e) = check_record(kind, record) {
                        errors.push(format!("{name}: {e}"));
                    }
                }
            }
        }
    }
    errors
}
