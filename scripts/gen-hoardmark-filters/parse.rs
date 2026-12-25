//! ForeverDB profession pages to recipes, and recipes to the reagent and recipe-item tables.

use crate::model::{class_bit, recipe_bit, Database, Recipe, PROFESSION_ALL};
use std::collections::BTreeMap;
use serde_json::Value;

/// One page of `/api/v1/professions/<slug>`: its recipes and whether more follow.
pub struct Page {
    pub recipes: Vec<Recipe>,
    pub next_offset: Option<u64>,
    pub build: String,
}

fn ids(list: Option<&Value>, key: &str) -> Vec<u64> {
    list.and_then(Value::as_array)
        .map(|a| a.iter().filter_map(|e| e.get(key)?.as_u64()).collect())
        .unwrap_or_default()
}

/// Parses one page for the profession `slug`; a slug that is not one of the twelve
/// recipe professions (primary or secondary) is refused.
pub fn parse_page(slug: &str, json: &Value) -> Result<Page, String> {
    let profession =
        recipe_bit(slug).ok_or_else(|| format!("`{slug}` is not a recipe profession"))?;
    let data = json.get("data").ok_or("response has no `data`")?;
    let meta = json.get("meta").ok_or("response has no `meta`")?;
    let list = data
        .get("recipes")
        .and_then(Value::as_array)
        .ok_or("response has no `data.recipes` list")?;
    let mut recipes = Vec::new();
    for entry in list {
        let Some(spell) = entry.get("spellId").and_then(Value::as_u64) else {
            return Err("a recipe has no `spellId`".into());
        };
        let learned = entry.get("learnedFrom");
        let skill = learned
            .and_then(|l| l.get("sources")?.get("learnAtSkill")?.as_u64())
            .map_or(1, |s| s.max(1) as u32);
        recipes.push(Recipe {
            spell,
            skill,
            reagents: ids(entry.get("reagents"), "itemId"),
            recipe_items: ids(learned.and_then(|l| l.get("recipeItems")), "itemId"),
            profession,
        });
    }
    let total = meta.get("total").and_then(Value::as_u64).unwrap_or(0);
    let offset = meta.get("offset").and_then(Value::as_u64).unwrap_or(0);
    let limit = meta.get("limit").and_then(Value::as_u64).unwrap_or(0);
    let next = offset + limit;
    Ok(Page {
        recipes,
        next_offset: (limit > 0 && next < total).then_some(next),
        build: meta
            .get("build")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string(),
    })
}

/// Builds the reagent and recipe tables from every recipe. Recipes are visited in spell order so
/// the first spell wins when two teach through the same item.
pub fn aggregate(mut recipes: Vec<Recipe>, build: &str) -> Database {
    recipes.sort_by_key(|r| (r.spell, r.profession));
    let mut db = Database {
        build: build.to_string(),
        ..Database::default()
    };
    for r in &recipes {
        // Reagent masks stay primary-only: a secondary profession's bit (9..=11) never
        // enters them, however its recipes use the item.
        if r.profession <= PROFESSION_ALL {
            for item in &r.reagents {
                *db.reagents.entry(*item).or_insert(0) |= r.profession;
            }
        }
        for item in &r.recipe_items {
            db.recipes
                .entry(*item)
                .or_insert((r.spell, r.skill, r.profession));
        }
    }
    db
}

/// One page of `/api/v1/items`: its class restrictions `(item id, class mask)`, whether
/// more follow, and the build. Unrestricted items (no `classes` field) are absent.
pub struct ItemsPage {
    pub restrictions: Vec<(u64, u32)>,
    pub next_offset: Option<u64>,
    pub build: String,
}

fn entry_quality(entry: &Value, requested: u32) -> u32 {
    entry
        .get("qualityId")
        .and_then(Value::as_u64)
        .map_or(requested, |q| q as u32)
}

/// Parses one item page queried for `requested_quality` (Uncommon and above). An item whose
/// stated quality is outside that range, lacks an id, or names an unknown class is refused.
pub fn parse_items_page(json: &Value, requested_quality: u32) -> Result<ItemsPage, String> {
    let data = json.get("data").ok_or("response has no `data`")?;
    let list = data
        .get("items")
        .or_else(|| data.get("results"))
        .and_then(Value::as_array)
        .or_else(|| data.as_array())
        .ok_or("response has no item list (`data.items`)")?;
    let mut restrictions = Vec::new();
    for entry in list {
        let Some(id) = entry
            .get("id")
            .and_then(Value::as_u64)
            .or_else(|| entry.get("itemId").and_then(Value::as_u64))
        else {
            return Err("an item has no `id`".into());
        };
        let quality = entry_quality(entry, requested_quality);
        if !(2..=5).contains(&quality) {
            return Err(format!(
                "item {id} has quality {quality}, outside the Uncommon-and-above range 2..=5"
            ));
        }
        if let Some(classes) = entry.get("classes") {
            let names = classes
                .as_array()
                .ok_or_else(|| format!("item {id} `classes` is not a list"))?;
            let mut mask = 0u32;
            for name in names {
                let name = name
                    .as_str()
                    .ok_or_else(|| format!("item {id} names a class that is not text"))?;
                mask |= class_bit(name)
                    .ok_or_else(|| format!("item {id} names unknown class `{name}`"))?;
            }
            if mask != 0 {
                restrictions.push((id, mask));
            }
        }
    }
    let meta = json.get("meta");
    let total = meta.and_then(|m| m.get("total")).and_then(Value::as_u64).unwrap_or(0);
    let offset = meta.and_then(|m| m.get("offset")).and_then(Value::as_u64).unwrap_or(0);
    let mut limit = meta.and_then(|m| m.get("limit")).and_then(Value::as_u64).unwrap_or(0);
    if limit == 0 {
        limit = list.len() as u64;
    }
    let next = offset + limit;
    let more = limit > 0 && if total > 0 { next < total } else { list.len() as u64 >= 100 };
    Ok(ItemsPage {
        restrictions,
        next_offset: more.then_some(next),
        build: meta
            .and_then(|m| m.get("build"))
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string(),
    })
}

/// Item id to class mask, deduped (the first record wins) and sorted by ascending id.
pub fn aggregate_itemclasses(records: Vec<(u64, u32)>) -> BTreeMap<u64, u32> {
    let mut by_id: BTreeMap<u64, u32> = BTreeMap::new();
    for (id, mask) in records {
        by_id.entry(id).or_insert(mask);
    }
    by_id
}

/// Restricted items that also carry a recipe rule, ascending: candidates for curation,
/// because a recipe rule can let an unlisted class through Greed. Collectible kinds are
/// classified by the Master Looter's client (`filter_defaults`), so the generator,
/// which never sees them, cannot enumerate that half of the overlap.
pub fn restricted_recipe_overlaps(db: &Database) -> Vec<u64> {
    db.itemclasses
        .keys()
        .filter(|id| db.recipes.contains_key(id))
        .copied()
        .collect()
}
