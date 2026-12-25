---
[package]
edition = "2021"
---

//! Hoardmark-owned verification hook: the offline validators for the shipped
//! filter and item databases. The unified workspace gate runs this script
//! whenever Hoardmark is in scope; it can also be run standalone:
//!
//!   cargo -Zscript scripts/check.rs [--quick]
//!
//! from `addons/Hoardmark/` (or by path from the workshop root). Every step
//! is offline; `--quick` accepts the flag and runs the same steps. Exit
//! codes: 0 ok, 1 a step failed, 2 usage.

use std::path::PathBuf;
use std::process::ExitCode;

const HELP: &str = "usage: check.rs [--quick]  (Hoardmark offline data validators)";

/// Steps as `(script, flag)` pairs, run from the addon folder in order.
const STEPS: [(&str, &str); 5] = [
    ("scripts/gen-hoardmark-filters.rs", "--self-check"),
    ("scripts/gen-hoardmark-filters.rs", "--check"),
    ("scripts/collect-hoardmark-filters.rs", "--self-check"),
    ("scripts/gen-hoardmark-items.rs", "--self-check"),
    ("scripts/gen-hoardmark-items.rs", "--check"),
];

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
        .ok_or_else(|| {
            "run from the workspace root or the Hoardmark folder (addons/Hoardmark/Hoardmark.toc not found)".into()
        })
}

fn run_step(addon: &PathBuf, script: &str, flag: &str) -> bool {
    println!("== cargo -Zscript {script} {flag}");
    match std::process::Command::new("cargo")
        .args(["-Zscript", script, flag])
        .current_dir(addon)
        .status()
    {
        Ok(status) if status.success() => true,
        Ok(status) => {
            eprintln!("FAIL: {script} {flag} exited with {status}");
            false
        }
        Err(e) => {
            eprintln!("FAIL: cannot run {script} {flag}: {e}");
            false
        }
    }
}

fn main() -> ExitCode {
    let mut quick = false;
    for arg in std::env::args().skip(1) {
        match arg.as_str() {
            "--" => {}
            "--quick" => quick = true,
            "-h" | "--help" => {
                println!("{HELP}");
                return ExitCode::SUCCESS;
            }
            other => {
                eprintln!("check.rs: unknown argument: {other}\n{HELP}");
                return ExitCode::from(2);
            }
        }
    }
    let _ = quick; // All steps are offline and cheap; --quick changes nothing.
    let addon = match addon_dir() {
        Ok(dir) => dir,
        Err(e) => {
            eprintln!("FAIL: {e}");
            return ExitCode::FAILURE;
        }
    };
    let mut failures = 0;
    for (script, flag) in STEPS {
        if !run_step(&addon, script, flag) {
            failures += 1;
        }
    }
    if failures > 0 {
        eprintln!("hoardmark check: {failures} step(s) failed");
        return ExitCode::FAILURE;
    }
    println!("hoardmark check: ok");
    ExitCode::SUCCESS
}
