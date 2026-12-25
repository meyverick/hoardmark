//! Offline built-in cases for the generator's parsing, aggregation, encoding, and verification.

use crate::model::{Database, Recipe, ATTRIBUTION, MAX_LINES};
use crate::{encode, gear, parse, verify};
use serde_json::json;

fn expect(label: &str, ok: bool, failures: &mut Vec<String>) {
    if !ok {
        failures.push(label.to_string());
    }
}

fn recipe(spell: u64, reagents: &[u64], items: &[u64], profession: u32) -> Recipe {
    Recipe {
        spell,
        skill: 100,
        reagents: reagents.to_vec(),
        recipe_items: items.to_vec(),
        profession,
    }
}

fn page_json() -> serde_json::Value {
    json!({
        "data": { "recipes": [
            { "spellId": 3100, "reagents": [{ "itemId": 2447, "count": 1 }],
              "learnedFrom": { "recipeItems": [{ "itemId": 9999 }], "sources": { "learnAtSkill": 250 } } },
            { "spellId": 3101, "reagents": [], "learnedFrom": { "recipeItems": [] } }
        ] },
        "meta": { "build": "1.60.1.1", "total": 250, "limit": 100, "offset": 0 }
    })
}

pub fn run() -> Result<(), String> {
    let mut f = Vec::new();
    let page = parse::parse_page("alchemy", &page_json()).map_err(|e| e.to_string())?;
    expect("page keeps two recipes", page.recipes.len() == 2, &mut f);
    expect("recipe item and skill parsed", page.recipes[0].recipe_items == [9999] && page.recipes[0].skill == 250, &mut f);
    expect("missing skill defaults to 1", page.recipes[1].skill == 1, &mut f);
    expect("paging continues at offset 100", page.next_offset == Some(100), &mut f);
    let cooking = parse::parse_page("cooking", &page_json())?;
    expect("secondary recipe carries bit 9", cooking.recipes[0].profession == 512, &mut f);
    expect("unknown profession refused", parse::parse_page("fishing-trainer", &page_json()).is_err(), &mut f);
    expect("malformed page refused", parse::parse_page("alchemy", &json!({})).is_err(), &mut f);

    let items = parse::parse_items_page(&json!({
        "data": { "items": [
            { "id": 22311, "qualityId": 3, "classes": ["Priest", "Mage", "Warlock"] },
            { "id": 279031, "qualityId": 4, "classes": ["Hunter", "Mage", "Druid"] },
            { "id": 25, "qualityId": 1 }
        ] },
        "meta": { "build": "1.60.1.1", "total": 250, "limit": 100, "offset": 0 }
    }), 3);
    expect("below-Uncommon item refused", items.is_err(), &mut f);
    let items = parse::parse_items_page(&json!({
        "data": { "items": [
            { "id": 22311, "qualityId": 3, "classes": ["Priest", "Mage", "Warlock"] },
            { "id": 279031, "qualityId": 4, "classes": ["Hunter", "Mage", "Druid"] },
            { "id": 720, "qualityId": 3 },
            { "id": 721, "qualityId": 2, "classes": [] }
        ] },
        "meta": { "build": "1.60.1.1", "total": 250, "limit": 100, "offset": 0 }
    }), 3)?;
    let itemclasses = parse::aggregate_itemclasses(items.restrictions);
    expect("22311 lists Priest, Mage, Warlock", itemclasses[&22311] == 16 | 64 | 128, &mut f);
    expect("279031 lists Hunter, Mage, Druid", itemclasses[&279031] == 4 | 64 | 256, &mut f);
    expect("unrestricted and empty-class items carry no row", !itemclasses.contains_key(&720) && !itemclasses.contains_key(&721), &mut f);
    expect("items paging continues", items.next_offset == Some(100), &mut f);
    expect("unknown class refused", parse::parse_items_page(&json!({ "data": { "items": [{ "id": 1, "qualityId": 3, "classes": ["Bard"] }] }, "meta": {} }), 3).is_err(), &mut f);

    let db = parse::aggregate(
        vec![recipe(2, &[10, 11], &[500], 1), recipe(1, &[10], &[500], 2)],
        "b",
    );
    expect("reagent masks combine professions", db.reagents[&10] == 3 && db.reagents[&11] == 1, &mut f);
    expect("lowest spell wins a shared recipe item", db.recipes[&500].0 == 1, &mut f);
    let secondary = parse::aggregate(vec![recipe(3, &[10], &[601], 512), recipe(4, &[10], &[], 1)], "b");
    expect("secondary bit never enters reagent masks", secondary.reagents[&10] == 1, &mut f);
    expect("secondary recipe keeps its bit", secondary.recipes[&601].2 == 512, &mut f);
    let overlap_db = Database {
        recipes: [(500, (1, 1, 1))].into_iter().collect(),
        itemclasses: [(500, 208), (501, 16)].into_iter().collect(),
        ..Database::default()
    };
    expect("restricted recipe overlap reported", parse::restricted_recipe_overlaps(&overlap_db) == vec![500], &mut f);

    let rows = gear::rows();
    expect("plate is Warrior and Paladin", rows[&(4, 4)] == 3, &mut f);
    expect("cloth has no rule", !rows.contains_key(&(4, 1)), &mut f);
    expect("wand is Priest, Mage, Warlock", rows[&(2, 19)] == 16 | 64 | 128, &mut f);
    expect("totem is Shaman", rows[&(4, 9)] == 32, &mut f);
    expect("1H sword excludes Priest and Druid", rows[&(2, 7)] == 1 | 2 | 4 | 8 | 64 | 128, &mut f);

    let mut big = Database { build: "1.60.1.1".into(), gear: rows, ..Database::default() };
    for i in 0..4000u64 {
        big.reagents.insert(10_000 + i, 1 + (i % 511) as u32);
    }
    big.recipes.insert(9999, (3100, 250, 1));
    big.recipes.insert(9998, (3101, 75, 512));
    big.itemclasses.insert(22311, 208);
    big.itemclasses.insert(279031, 324);
    let shards = encode::render(&big);
    expect("big data shards", shards.len() > 1, &mut f);
    expect("every shard fits the ceiling", shards.iter().all(|s| s.content.lines().count() <= MAX_LINES), &mut f);
    expect("output is deterministic", encode::render(&big).iter().map(|s| &s.content).eq(shards.iter().map(|s| &s.content)), &mut f);
    let files: Vec<(String, String)> = shards.iter().map(|s| (s.name.clone(), s.content.clone())).collect();
    let names: Vec<String> = files.iter().map(|(n, _)| n.clone()).collect();
    let toc = encode::rewrite_toc("a.lua\ndata/professions.lua\nb.lua\n", &names).map_err(|e| e.to_string())?;
    expect("toc rewrite places shards after the anchor", toc.starts_with("a.lua\ndata/professions.lua\ndata/filters_1.lua\n"), &mut f);
    expect("toc rewrite is idempotent", encode::rewrite_toc(&toc, &names).as_deref() == Ok(toc.as_str()), &mut f);
    expect("valid data verifies", verify::verify(&files, &toc).is_empty(), &mut f);

    let bad_attr: Vec<(String, String)> = files.iter().map(|(n, c)| (n.clone(), c.replace(ATTRIBUTION, "x"))).collect();
    expect("missing attribution fails", verify::verify(&bad_attr, &toc).iter().any(|e| e.contains("attribution")), &mut f);
    let bad_mask: Vec<(String, String)> = files.iter().map(|(n, c)| (n.clone(), c.replacen("10000:1;", "10000:512;", 1))).collect();
    expect("a mask beyond the nine professions fails", verify::verify(&bad_mask, &toc).iter().any(|e| e.contains("bad reagents record")), &mut f);
    let bad_recipe_bit: Vec<(String, String)> = files.iter().map(|(n, c)| (n.clone(), c.replace("9998:3101:75:512;", "9998:3101:75:4096;"))).collect();
    expect("a recipe bit beyond the twelve professions fails", verify::verify(&bad_recipe_bit, &toc).iter().any(|e| e.contains("bad recipes record")), &mut f);
    let bad_itemclass: Vec<(String, String)> = files.iter().map(|(n, c)| (n.clone(), c.replace("22311:208;", "22311:512;"))).collect();
    expect("an itemclass mask beyond the nine classes fails", verify::verify(&bad_itemclass, &toc).iter().any(|e| e.contains("bad itemclasses record")), &mut f);
    expect("toc parity fails", verify::verify(&files, "a.lua\n").iter().any(|e| e.contains("missing from Hoardmark.toc")), &mut f);
    expect("no files fails", !verify::verify(&[], "a.lua\n").is_empty(), &mut f);

    if f.is_empty() {
        println!("self-check ok");
        Ok(())
    } else {
        Err(format!("failed cases: {}", f.join("; ")))
    }
}
