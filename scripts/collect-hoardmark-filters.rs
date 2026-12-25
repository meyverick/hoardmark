---
[package]
edition = "2021"
---

//! Collects saved Hoardmark item filters into the shipped curated database.
//!
//! Reads a HoardmarkDB saved-variables file as a literal (it is parsed, never executed),
//! takes only the saved item filters (`profiles[*].templates`), and merges them into
//! `addons/Hoardmark/data/curated.lua` in the exact format that file's header specifies.
//! A saved entry that differs from the curated entry for the same item is reported with
//! both versions and never overwrites it. The file is written only when an entry was
//! added, so a second run over the same saved file changes no byte. Standard library only.
//!
//! Usage (from the workspace root):
//!   cargo -Zscript scripts/collect-hoardmark-filters.rs --sv <HoardmarkDB.lua> [--out <curated.lua>] [--dry-run]
//!   cargo -Zscript scripts/collect-hoardmark-filters.rs --self-check
//!
//! `--out` defaults to the addon copy under the workspace root (`addons/Hoardmark`) or the addon folder itself.
//! Exit codes: 0 ok, 1 failure, 2 usage.

#[path = "collect-hoardmark-filters/lua.rs"]
mod lua;
#[path = "collect-hoardmark-filters/curated.rs"]
mod curated;
#[path = "collect-hoardmark-filters/selfcheck.rs"]
mod selfcheck;

use std::path::PathBuf;
use std::process::ExitCode;

const HELP: &str = "usage: collect-hoardmark-filters.rs --sv <HoardmarkDB.lua> [--out <curated.lua>] [--dry-run] | --self-check | --help";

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

struct Options {
    sv: PathBuf,
    out: Option<PathBuf>,
    dry_run: bool,
}

fn parse_args(args: &[String]) -> Result<Options, String> {
    let mut sv: Option<PathBuf> = None;
    let mut out: Option<PathBuf> = None;
    let mut dry_run = false;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--sv" | "--out" => {
                let flag = args[i].clone();
                i += 1;
                let value = args
                    .get(i)
                    .ok_or_else(|| format!("missing value for {flag}"))?;
                if flag == "--sv" {
                    sv = Some(PathBuf::from(value));
                } else {
                    out = Some(PathBuf::from(value));
                }
            }
            "--dry-run" => dry_run = true,
            other => return Err(format!("unknown argument: {other}")),
        }
        i += 1;
    }
    let sv = sv.ok_or("missing --sv <HoardmarkDB.lua>")?;
    Ok(Options { sv, out, dry_run })
}

fn collect_main(args: &[String]) -> Result<(), String> {
    let opts = parse_args(args)?;
    let out = match opts.out {
        Some(path) => path,
        None => addon_dir()?.join("data/curated.lua"),
    };
    let outcome = curated::collect(&opts.sv, &out, opts.dry_run)?;
    for warning in &outcome.warnings {
        eprintln!("warning: {warning}");
    }
    for (id, curated_line, saved_line) in &outcome.differing {
        println!(
            "differs: item {id} curated {} saved {}",
            curated_line.trim(),
            saved_line.trim()
        );
    }
    if outcome.added.is_empty() {
        println!("no new saved item filters");
    } else {
        println!(
            "added {} item filters: {}",
            outcome.added.len(),
            outcome.added.iter().map(u64::to_string).collect::<Vec<_>>().join(",")
        );
    }
    if opts.dry_run {
        println!("dry-run: {} not written", out.display());
    } else if outcome.wrote {
        println!("wrote {}", out.display());
    } else {
        println!("curated file unchanged: {}", out.display());
    }
    Ok(())
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.as_slice() {
        [a] if a == "--help" => {
            println!("{HELP}");
            return ExitCode::SUCCESS;
        }
        [a] if a == "--self-check" => selfcheck::run(),
        _ => collect_main(&args),
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            let code = if e.starts_with("missing --")
                || e.starts_with("unknown argument")
                || e.contains("missing value for")
            {
                eprintln!("{HELP}");
                ExitCode::from(2)
            } else {
                ExitCode::FAILURE
            };
            eprintln!("FAIL: {e}");
            code
        }
    }
}
