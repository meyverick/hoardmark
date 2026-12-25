---
[dependencies]
serde_json = "1"
ureq = "2"

[package]
edition = "2021"
---

//! Generates the shipped Hoardmark item filter database from ForeverDB.
//!
//! Reads every recipe of the twelve recipe professions (nine primary plus Cooking, First Aid
//! and Fishing) from `https://foreverdb.net/api/v1/professions` and the class restrictions of
//! every Uncommon-and-above item from `https://foreverdb.net/api/v1/items`, and writes
//! `addons/Hoardmark/data/filters_N.lua`: reagent to primary-profession masks, recipe item to
//! recipe spell, learn skill and recipe profession bit, the gear class rules authored in
//! `gear.rs`, and each restricted item's own class mask. Data from ForeverDB.net
//! (https://foreverdb.net). The addon never goes online; this script runs on a developer
//! machine and its output is committed.
//!
//! Usage (from the workspace root):
//!   cargo -Zscript scripts/gen-hoardmark-filters.rs --write
//!   cargo -Zscript scripts/gen-hoardmark-filters.rs --check
//!   cargo -Zscript scripts/gen-hoardmark-filters.rs --self-check
//!
//! `--write` needs `FOREVERDB_API_KEY` in the environment. `--check` and `--self-check` are offline.
//! Exit codes: 0 ok, 1 failure, 2 usage.

#[path = "gen-hoardmark-filters/encode.rs"]
mod encode;
#[path = "gen-hoardmark-filters/gear.rs"]
mod gear;
#[path = "gen-hoardmark-filters/model.rs"]
mod model;
#[path = "gen-hoardmark-filters/net.rs"]
mod net;
#[path = "gen-hoardmark-filters/parse.rs"]
mod parse;
#[path = "gen-hoardmark-filters/selfcheck.rs"]
mod selfcheck;
#[path = "gen-hoardmark-filters/verify.rs"]
mod verify;

use std::path::PathBuf;
use std::process::ExitCode;

const HELP: &str = "usage: gen-hoardmark-filters.rs --write | --check | --self-check | --help";

/// The addon folder, found from the workspace root, the addon folder
/// itself, or the parent of `scripts/` when run from inside `scripts/`.
fn addon_dir() -> Result<PathBuf, String> {
    let cwd = std::env::current_dir().map_err(|e| e.to_string())?;
    let mut candidates = vec![
        cwd.join("addons/Hoardmark"),
        cwd.clone(),
        cwd.join("Hoardmark"),
    ];
    if let Some(parent) = cwd.parent() {
        candidates.push(parent.to_path_buf());
    }
    candidates
        .into_iter()
        .find(|p| p.join("Hoardmark.toc").is_file())
        .ok_or_else(|| "run from the workspace root or the Hoardmark folder (addons/Hoardmark/Hoardmark.toc not found)".into())
}

fn existing_shards(data: &std::path::Path) -> Vec<(String, String)> {
    let mut found = Vec::new();
    if let Ok(entries) = std::fs::read_dir(data) {
        for e in entries.flatten() {
            let name = e.file_name().to_string_lossy().to_string();
            if name.starts_with("filters_") && name.ends_with(".lua") {
                let text = std::fs::read_to_string(e.path()).unwrap_or_default();
                found.push((format!("data/{name}"), text));
            }
        }
    }
    found.sort();
    found
}

fn write() -> Result<(), String> {
    let key = std::env::var("FOREVERDB_API_KEY")
        .map_err(|_| "FOREVERDB_API_KEY is not set; set it and run again".to_string())?;
    let addon = addon_dir()?;
    let (recipes, itemclasses, build) = net::fetch_all(&key)?;
    let mut db = parse::aggregate(recipes, &build);
    db.gear = gear::rows();
    db.itemclasses = itemclasses;
    let overlaps = parse::restricted_recipe_overlaps(&db);
    println!(
        "restricted items also carrying a recipe rule (curate candidates): {} {}",
        overlaps.len(),
        overlaps.iter().map(u64::to_string).collect::<Vec<_>>().join(",")
    );
    let shards = encode::render(&db);
    let data = addon.join("data");
    for (name, _) in existing_shards(&data) {
        let _ = std::fs::remove_file(addon.join(&name));
    }
    for s in &shards {
        std::fs::write(addon.join(&s.name), &s.content).map_err(|e| format!("{}: {e}", s.name))?;
    }
    let toc_path = addon.join("Hoardmark.toc");
    let toc = std::fs::read_to_string(&toc_path).map_err(|e| e.to_string())?;
    let names: Vec<String> = shards.iter().map(|s| s.name.clone()).collect();
    let updated = encode::rewrite_toc(&toc, &names)?;
    if updated != toc {
        std::fs::write(&toc_path, updated).map_err(|e| e.to_string())?;
    }
    println!(
        "wrote {} files: {} reagents, {} recipes, {} gear rows, {} item-class restrictions (build {build})",
        shards.len(),
        db.reagents.len(),
        db.recipes.len(),
        db.gear.len(),
        db.itemclasses.len()
    );
    Ok(())
}

fn check() -> Result<(), String> {
    let addon = addon_dir()?;
    let toc = std::fs::read_to_string(addon.join("Hoardmark.toc")).map_err(|e| e.to_string())?;
    let errors = verify::verify(&existing_shards(&addon.join("data")), &toc);
    if errors.is_empty() {
        println!("filter database ok");
        Ok(())
    } else {
        Err(errors.join("\n"))
    }
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.as_slice() {
        [a] if a == "--help" => {
            println!("{HELP}");
            return ExitCode::SUCCESS;
        }
        [a] if a == "--write" => write(),
        [a] if a == "--check" => check(),
        [a] if a == "--self-check" => selfcheck::run(),
        _ => {
            eprintln!("{HELP}");
            return ExitCode::from(2);
        }
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("FAIL: {e}");
            ExitCode::FAILURE
        }
    }
}
