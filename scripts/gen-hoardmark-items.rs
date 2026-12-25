---
[dependencies]
serde_json = "1"
ureq = "2"

[package]
edition = "2021"
---

//! Generates the shipped Hoardmark Rare+ item catalog from ForeverDB.
//!
//! Queries every Rare, Epic, and Legendary item (`quality` 3, 4, and 5) from
//! `https://foreverdb.net/api/v1/items`, dedups by item id, sorts ascending, and writes sharded
//! read-only Lua `addons/Hoardmark/data/items_N.lua` files, each feeding its records to
//! `ns.itemCatalog.feed(...)` as `"<id>:<quality>:<name>;"` strings. The addon never goes online;
//! this script runs on a developer machine and its output is committed. It also owns the
//! `data/items_*.lua` lines of `Hoardmark.toc`.
//!
//! Usage (from the workspace root):
//!   cargo -Zscript scripts/gen-hoardmark-items.rs --write
//!   cargo -Zscript scripts/gen-hoardmark-items.rs --check
//!   cargo -Zscript scripts/gen-hoardmark-items.rs --self-check
//!
//! `--write` needs `FOREVERDB_API_KEY` in the environment (read from env only, never printed).
//! `--check` and `--self-check` are offline. Exit codes: 0 ok, 1 failure, 2 usage.

#[path = "gen-hoardmark-items/encode.rs"]
mod encode;
#[path = "gen-hoardmark-items/model.rs"]
mod model;
#[path = "gen-hoardmark-items/net.rs"]
mod net;
#[path = "gen-hoardmark-items/parse.rs"]
mod parse;
#[path = "gen-hoardmark-items/selfcheck.rs"]
mod selfcheck;
#[path = "gen-hoardmark-items/verify.rs"]
mod verify;

use std::path::PathBuf;
use std::process::ExitCode;

const HELP: &str = "usage: gen-hoardmark-items.rs --write | --check | --self-check | --help";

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
            if name.starts_with("items_") && name.ends_with(".lua") {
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
    let (records, build) = net::fetch_all(&key)?;
    let records = parse::aggregate(records);
    let shards = encode::render(&records, &build);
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
    std::fs::write(&toc_path, encode::rewrite_toc(&toc, &names)?).map_err(|e| e.to_string())?;
    println!(
        "wrote {} files: {} items (build {build})",
        shards.len(),
        records.len()
    );
    Ok(())
}

fn check() -> Result<(), String> {
    let addon = addon_dir()?;
    let toc = std::fs::read_to_string(addon.join("Hoardmark.toc")).map_err(|e| e.to_string())?;
    let errors = verify::verify(&existing_shards(&addon.join("data")), &toc);
    if errors.is_empty() {
        println!("item catalog ok");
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
