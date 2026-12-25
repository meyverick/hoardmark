//! ForeverDB item pages to catalog records, deduped and sorted by ascending item id.

use crate::model::ItemRecord;
use serde_json::Value;
use std::collections::BTreeMap;

/// One page of `/api/v1/items`: its records, whether more follow, and the build.
pub struct Page {
    pub items: Vec<ItemRecord>,
    pub next_offset: Option<u64>,
    pub build: String,
}

fn entry_id(entry: &Value) -> Option<u64> {
    entry
        .get("id")
        .and_then(Value::as_u64)
        .or_else(|| entry.get("itemId").and_then(Value::as_u64))
}

fn entry_name(entry: &Value) -> Option<&str> {
    entry
        .get("name")
        .and_then(Value::as_str)
        .or_else(|| entry.get("title").and_then(Value::as_str))
}

/// The item's stated quality: the live ForeverDB shape carries numeric `qualityId` plus a
/// string `quality` (`"Rare"`/`"Epic"`/`"Legendary"`); older fixtures carry a numeric
/// `quality`. Falls back to the requested quality only when nothing is stated.
fn entry_quality(entry: &Value, requested_quality: u32) -> u32 {
    if let Some(q) = entry.get("qualityId").and_then(Value::as_u64) {
        return q as u32;
    }
    if let Some(q) = entry.get("quality").and_then(Value::as_u64) {
        return q as u32;
    }
    match entry.get("quality").and_then(Value::as_str) {
        Some("Poor") => 0,
        Some("Common") => 1,
        Some("Uncommon") => 2,
        Some("Rare") => 3,
        Some("Epic") => 4,
        Some("Legendary") => 5,
        _ => requested_quality,
    }
}

/// Parses one page queried for `requested_quality`; a record whose stated quality is outside
/// `3..=5`, or that lacks an id or a name, is refused. A record with no stated quality takes the
/// requested one.
pub fn parse_page(json: &Value, requested_quality: u32) -> Result<Page, String> {
    let data = json.get("data").ok_or("response has no `data`")?;
    let list = data
        .get("items")
        .or_else(|| data.get("results"))
        .or_else(|| data.get("list"))
        .and_then(Value::as_array)
        .or_else(|| data.as_array())
        .ok_or("response has no item list (`data.items`)")?;
    let mut items = Vec::new();
    for entry in list {
        let Some(id) = entry_id(entry) else {
            return Err("an item has no `id`".into());
        };
        let Some(name) = entry_name(entry) else {
            return Err(format!("item {id} has no `name`"));
        };
        let quality = entry_quality(entry, requested_quality);
        if !(3..=5).contains(&quality) {
            return Err(format!(
                "item {id} has quality {quality}, outside the catalog range 3..=5"
            ));
        }
        items.push(ItemRecord {
            id,
            quality,
            name: name.to_string(),
        });
    }
    let meta = json.get("meta");
    let total = meta
        .and_then(|m| m.get("total"))
        .and_then(Value::as_u64)
        .unwrap_or(0);
    let offset = meta
        .and_then(|m| m.get("offset"))
        .and_then(Value::as_u64)
        .unwrap_or(0);
    let mut limit = meta
        .and_then(|m| m.get("limit"))
        .and_then(Value::as_u64)
        .unwrap_or(0);
    if limit == 0 {
        limit = list.len() as u64;
    }
    let next_offset = offset + limit;
    let more = limit > 0
        && if total > 0 {
            next_offset < total
        } else {
            list.len() as u64 >= 100
        };
    Ok(Page {
        items,
        next_offset: more.then_some(next_offset),
        build: meta
            .and_then(|m| m.get("build"))
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string(),
    })
}

/// Dedups by item id (the first record wins) and returns records sorted ascending by id.
pub fn aggregate(records: Vec<ItemRecord>) -> Vec<ItemRecord> {
    let mut by_id: BTreeMap<u64, ItemRecord> = BTreeMap::new();
    for record in records {
        by_id.entry(record.id).or_insert(record);
    }
    by_id.into_values().collect()
}
