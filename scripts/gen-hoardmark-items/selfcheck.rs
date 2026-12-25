//! Offline built-in cases for the generator's parsing, aggregation, encoding, and verification.

use crate::encode;
use crate::model::{ItemRecord, ATTRIBUTION, BANNER, LEGACY_BANNER, MAX_RECORDS_PER_SHARD};
use crate::{net, parse, verify};
use std::time::Duration;
use serde_json::json;

fn expect(label: &str, ok: bool, failures: &mut Vec<String>) {
    if !ok {
        failures.push(label.to_string());
    }
}

fn rec(id: u64, quality: u32, name: &str) -> ItemRecord {
    ItemRecord {
        id,
        quality,
        name: name.to_string(),
    }
}

fn page_json() -> serde_json::Value {
    json!({
        "data": { "items": [
            { "id": 19019, "name": "Thunderfury, Blessed Blade of the Windseeker", "quality": 5 },
            { "itemId": 16922, "title": "Ashkandi, Greatsword of the Brotherhood" }
        ] },
        "meta": { "build": "1.60.1.70959", "total": 250, "limit": 100, "offset": 0 }
    })
}

fn files_of(records: &[ItemRecord]) -> Vec<(String, String)> {
    encode::render(records, "1.60.1.70959")
        .into_iter()
        .map(|s| (s.name, s.content))
        .collect()
}

fn toc_of(files: &[(String, String)]) -> String {
    let mut toc = String::from("core.lua\n");
    for (name, _) in files {
        toc.push_str(name);
        toc.push('\n');
    }
    toc
}

pub fn run() -> Result<(), String> {
    let mut f = Vec::new();
    let page = parse::parse_page(&page_json(), 4)?;
    expect("page keeps two items", page.items.len() == 2, &mut f);
    expect(
        "id/name/quality parsed",
        page.items[0].id == 19019
            && page.items[0].quality == 5
            && page.items[0].name.starts_with("Thunderfury"),
        &mut f,
    );
    expect(
        "itemId/title aliases and requested quality fallback",
        page.items[1].id == 16922
            && page.items[1].quality == 4
            && page.items[1].name.starts_with("Ashkandi"),
        &mut f,
    );
    expect(
        "paging continues at offset 100",
        page.next_offset == Some(100),
        &mut f,
    );
    expect("build parsed", page.build == "1.60.1.70959", &mut f);
    expect(
        "out-of-range quality refused",
        parse::parse_page(
            &json!({"data": {"items": [{"id": 1, "name": "x", "quality": 2}]}, "meta": {}}),
            3,
        )
        .is_err(),
        &mut f,
    );
    expect(
        "missing name refused",
        parse::parse_page(&json!({"data": {"items": [{"id": 1}]}, "meta": {}}), 3).is_err(),
        &mut f,
    );
    expect(
        "malformed page refused",
        parse::parse_page(&json!({}), 3).is_err(),
        &mut f,
    );

    // Live ForeverDB shape (verified 2026-12-13, build 1.60.1.71346): `data` is a bare
    // list, `quality` is a string, and the numeric quality rides in `qualityId`.
    let live = parse::parse_page(
        &json!({
            "data": [
                { "id": 19019, "name": "Thunderfury, Blessed Blade of the Windseeker", "quality": "Legendary", "qualityId": 5 },
                { "id": 647, "name": "Destiny", "quality": "Epic", "qualityId": 4 },
                { "id": 720, "name": "Brawler Gloves", "quality": "Rare" }
            ],
            "meta": { "build": "1.60.1.71346", "total": 5173, "limit": 100, "offset": 0 }
        }),
        3,
    )?;
    expect(
        "live bare-list/string-quality shape parsed via qualityId and string map",
        live.items.len() == 3
            && live.items[0].quality == 5
            && live.items[1].quality == 4
            && live.items[2].quality == 3,
        &mut f,
    );
    expect(
        "live shape paging continues at offset 100",
        live.next_offset == Some(100) && live.build == "1.60.1.71346",
        &mut f,
    );
    expect(
        "live string quality below Rare refused",
        parse::parse_page(
            &json!({"data": [{"id": 25, "name": "Worn Shortsword", "quality": "Common", "qualityId": 1}], "meta": {}}),
            3,
        )
        .is_err(),
        &mut f,
    );

    // Throttling (live 429 at offset 2900, 2026-12-13): bounded retry with backoff.
    expect(
        "retry honours Retry-After",
        net::retry_delay(0, Some(7)) == Some(Duration::from_secs(7)),
        &mut f,
    );
    expect(
        "retry backoff grows and caps at 60s",
        net::retry_delay(0, None) == Some(Duration::from_secs(5))
            && net::retry_delay(1, None) == Some(Duration::from_secs(10))
            && net::retry_delay(2, None) == Some(Duration::from_secs(20))
            && net::retry_delay(3, None) == Some(Duration::from_secs(40))
            && net::retry_delay(4, None) == Some(Duration::from_secs(60))
            && net::retry_delay(9, None) == Some(Duration::from_secs(60)),
        &mut f,
    );
    expect(
        "retry Retry-After clamped to 120s",
        net::retry_delay(0, Some(600)) == Some(Duration::from_secs(120)),
        &mut f,
    );
    expect(
        "retry budget exhausts",
        net::retry_delay(net::MAX_GET_ATTEMPTS - 1, None).is_none()
            && net::retry_delay(net::MAX_GET_ATTEMPTS - 2, None).is_some(),
        &mut f,
    );

    let agg = parse::aggregate(vec![
        rec(30, 3, "C"),
        rec(10, 4, "A"),
        rec(30, 5, "C-dup"),
        rec(20, 5, "B"),
    ]);
    expect(
        "aggregate sorts ascending and dedups first-wins",
        agg.iter().map(|r| r.id).collect::<Vec<_>>() == [10, 20, 30]
            && agg[2].name == "C"
            && agg[2].quality == 3,
        &mut f,
    );

    // Escaping: colon literal, `;` -> `\;`, `\` -> `\\`, quote literal in the record,
    // control characters fold to single spaces.
    let tricky = rec(42, 4, "A:B;C\\D\"E\nF\tGé");
    expect(
        "record escaping",
        encode::record_string(&tricky) == "42:4:A:B\\;C\\\\D\"E F Gé;",
        &mut f,
    );
    // One double quote and no single quote: stylua AutoPreferDouble picks single quotes.
    expect(
        "lua literal escaping (single-quoted, fewer single quotes)",
        encode::lua_literal(&encode::record_string(&tricky))
            == "'42:4:A:B\\\\;C\\\\\\\\D\"E F Gé;'",
        &mut f,
    );
    // Live stylua case (items_18, Emogg's \"Crusher\"): 1 single vs 2 double quotes.
    let emogg = rec(282639, 3, "Emogg's \"Crusher\"");
    expect(
        "lua literal single-quote choice escapes apostrophe",
        encode::lua_literal(&encode::record_string(&emogg))
            == "'282639:3:Emogg\\'s \"Crusher\";'",
        &mut f,
    );
    // Tie (2 single vs 2 double) stays double-quoted under AutoPreferDouble.
    let tie = rec(2, 3, "'a' \"b\"");
    expect(
        "lua literal tie stays double-quoted",
        encode::lua_literal(&encode::record_string(&tie)) == "\"2:3:'a' \\\"b\\\";\"",
        &mut f,
    );

    let small = vec![
        tricky.clone(),
        rec(19019, 5, "Thunderfury, Blessed Blade of the Windseeker"),
        emogg.clone(),
    ];
    let files = files_of(&small);
    expect(
        "tricky names round-trip through encode+verify",
        verify::verify(&files, &toc_of(&files)).is_empty(),
        &mut f,
    );

    let big: Vec<ItemRecord> = (0..1000u64).map(|i| rec(10_000 + i, 3, "Item")).collect();
    let shards = encode::render(&big, "b");
    expect("big catalog shards", shards.len() == 3, &mut f);
    let big_files: Vec<(String, String)> = shards
        .iter()
        .map(|s| (s.name.clone(), s.content.clone()))
        .collect();
    expect(
        "big catalog verifies",
        verify::verify(&big_files, &toc_of(&big_files)).is_empty(),
        &mut f,
    );
    expect(
        "output is deterministic",
        encode::render(&big, "b")
            .iter()
            .map(|s| &s.content)
            .eq(shards.iter().map(|s| &s.content)),
        &mut f,
    );
    expect(
        "shard cap honoured",
        shards.iter().all(|s| {
            s.content
                .lines()
                .filter(|l| {
                    let l = l.trim_start();
                    l.starts_with('"') || l.starts_with('\'')
                })
                .count()
                <= MAX_RECORDS_PER_SHARD
        }),
        &mut f,
    );

    let names: Vec<String> = files.iter().map(|(n, _)| n.clone()).collect();
    let toc = encode::rewrite_toc("core.lua\ndata/items.lua\nother.lua\n", &names)?;
    expect(
        "toc rewrite replaces the legacy line in place",
        toc == "core.lua\ndata/items_1.lua\nother.lua\n",
        &mut f,
    );
    expect(
        "toc rewrite is idempotent",
        encode::rewrite_toc(&toc, &names).as_deref() == Ok(toc.as_str()),
        &mut f,
    );
    let toc2 = encode::rewrite_toc("itemcatalog.lua\nb.lua\n", &names)?;
    expect(
        "toc rewrite anchors after itemcatalog.lua",
        toc2 == "itemcatalog.lua\ndata/items_1.lua\nb.lua\n",
        &mut f,
    );
    let toc3 = encode::rewrite_toc("data/professions.lua\nb.lua\n", &names)?;
    expect(
        "toc rewrite anchors after professions",
        toc3 == "data/professions.lua\ndata/items_1.lua\nb.lua\n",
        &mut f,
    );
    expect(
        "toc rewrite without anchor refused",
        encode::rewrite_toc("a.lua\n", &names).is_err(),
        &mut f,
    );

    let good_toc = toc_of(&files);
    let bad_banner: Vec<(String, String)> = files
        .iter()
        .map(|(n, c)| (n.clone(), c.replace(BANNER, "x")))
        .collect();
    expect(
        "missing banner fails",
        verify::verify(&bad_banner, &good_toc)
            .iter()
            .any(|e| e.contains("banner")),
        &mut f,
    );
    let legacy_banner: Vec<(String, String)> = files
        .iter()
        .map(|(n, c)| (n.clone(), c.replace(BANNER, LEGACY_BANNER)))
        .collect();
    expect(
        "legacy modules banner accepted",
        verify::verify(&legacy_banner, &good_toc).is_empty(),
        &mut f,
    );
    let bad_attr: Vec<(String, String)> = files
        .iter()
        .map(|(n, c)| (n.clone(), c.replace(ATTRIBUTION, "x")))
        .collect();
    expect(
        "missing attribution fails",
        verify::verify(&bad_attr, &good_toc)
            .iter()
            .any(|e| e.contains("attribution")),
        &mut f,
    );
    let bad_quality: Vec<(String, String)> = files
        .iter()
        .map(|(n, c)| (n.clone(), c.replacen(":4:", ":9:", 1)))
        .collect();
    expect(
        "out-of-range quality fails",
        verify::verify(&bad_quality, &good_toc)
            .iter()
            .any(|e| e.contains("bad record")),
        &mut f,
    );
    let descending = files_of(&[rec(2, 3, "B"), rec(1, 3, "A")]);
    expect(
        "descending ids fail",
        verify::verify(&descending, &toc_of(&descending))
            .iter()
            .any(|e| e.contains("ascending")),
        &mut f,
    );
    let duplicate = files_of(&[rec(7, 3, "A"), rec(7, 3, "A2")]);
    expect(
        "duplicate ids fail",
        verify::verify(&duplicate, &toc_of(&duplicate))
            .iter()
            .any(|e| e.contains("ascending")),
        &mut f,
    );
    expect(
        "toc parity fails",
        verify::verify(&files, "core.lua\n")
            .iter()
            .any(|e| e.contains("missing from Hoardmark.toc")),
        &mut f,
    );
    expect(
        "stray toc entry fails",
        verify::verify(&files, &(good_toc.clone() + "data/items_9.lua\n"))
            .iter()
            .any(|e| e.contains("does not exist")),
        &mut f,
    );
    expect(
        "no files fails",
        !verify::verify(&[], "core.lua\n").is_empty(),
        &mut f,
    );

    if f.is_empty() {
        println!("self-check ok");
        Ok(())
    } else {
        Err(format!("failed cases: {}", f.join("; ")))
    }
}
