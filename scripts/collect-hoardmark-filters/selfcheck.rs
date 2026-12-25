//! Offline cases on temporary files: the collector adds saved filters only, reports
//! (never overwrites) a differing entry, and changes no byte on a second run.

use crate::curated::{collect, render_assignment, render_file, FilterEntry};
use crate::lua::parse_assignments;
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

fn expect(label: &str, ok: bool, failures: &mut Vec<String>) {
    if !ok {
        failures.push(label.to_string());
    }
}

/// A saved-variables literal in the client's own shape, with non-filter saved data
/// (rows, a second global) that must never reach the curated file.
const SAVED: &str = r#"HoardmarkDB = {
	["profiles"] = {
		["guild:Example-Realm-Alliance"] = {
			["templates"] = {
				[330] = { ["specs"] = {}, ["professions"] = { "Cooking" }, ["recipe"] = { ["skill"] = 75, ["profession"] = "Cooking" }, ["collect"] = "mount", ["note"] = "for the tank" },
				[22311] = { ["specs"] = { "Priest:All" }, ["professions"] = { "Tailoring" }, ["note"] = "" },
				[999] = { ["specs"] = {}, ["professions"] = { "Cooking" }, ["note"] = "refused: secondary without a recipe" },
				[4242] = { ["specs"] = {}, ["professions"] = { "Cooking" }, ["recipe"] = { ["skill"] = 75, ["profession"] = "Cooking" }, ["collect"] = "mount", ["note"] = "note longer than the forty two character cap!!" },
			},
			["rows"] = { ["Alice"] = { ["need"] = 3, ["note"] = "ROWSECRET" } },
		},
	},
}
HoardmarkChar = { ["lastKey"] = "CHARSECRET" }
"#;

fn temp_dir(label: &str) -> Result<PathBuf, String> {
    let nanos = match std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH) {
        Ok(d) => d.subsec_nanos(),
        Err(_) => 0,
    };
    let dir = std::env::temp_dir().join(format!(
        "hm-collect-{label}-{}-{nanos}",
        std::process::id()
    ));
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    Ok(dir)
}

fn write(path: &Path, text: &str) -> Result<(), String> {
    std::fs::write(path, text).map_err(|e| format!("{}: {e}", path.display()))
}

fn read(path: &Path) -> Result<String, String> {
    std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))
}

fn cleanup(dir: &Path) {
    let _ = std::fs::remove_dir_all(dir);
}

// -- check: collector_adds_saved_filters_only
fn collector_adds_saved_filters_only(dir: &Path, f: &mut Vec<String>) -> Result<(), String> {
    let sv = dir.join("HoardmarkDB.lua");
    let out = dir.join("curated.lua");
    write(&sv, SAVED)?;
    write(
        &out,
        &render_file(None, &BTreeMap::new())?,
    )?;
    let outcome = collect(&sv, &out, false)?;
    expect("adds exactly the valid saved filters", outcome.added == vec![330, 22311], f);
    expect(
        "refused saved entry is skipped with a warning",
        outcome.warnings.iter().any(|w| w.contains("999")),
        f,
    );
    expect(
        "saved entry with a note over 42 characters is skipped with a warning",
        outcome.warnings.iter().any(|w| w.contains("4242")),
        f,
    );
    let text = read(&out)?;
    // Line-anchored: the header's own example lines carry the same text after `--`.
    let entry_line = |id: &str| match text
        .lines()
        .find(|l| l.starts_with('\t') && l.contains(&format!("[{id}] =")))
    {
        Some(line) => line.to_string(),
        None => String::new(),
    };
    expect(
        "330 renders in the shipped format",
        entry_line("330") == "\t[330] = { specs = {}, professions = { \"Cooking\" }, recipe = { skill = 75, profession = \"Cooking\" }, collect = \"mount\", note = \"for the tank\" },",
        f,
    );
    expect(
        "22311 renders in the shipped format",
        entry_line("22311") == "\t[22311] = { specs = { \"Priest:All\" }, professions = { \"Tailoring\" }, note = \"\" },",
        f,
    );
    expect("no saved rows leak into the curated file", !text.contains("ROWSECRET"), f);
    expect("no other saved global leaks in", !text.contains("CHARSECRET"), f);
    expect("file ends with a newline", text.ends_with('\n'), f);
    // A non-literal saved file is refused outright, never executed.
    let hostile = dir.join("hostile.lua");
    write(&hostile, "HoardmarkDB = { [\"x\"] = os.execute(\"echo hi\") }\n")?;
    expect(
        "non-literal saved data is refused",
        collect(&hostile, &out, true).is_err(),
        f,
    );
    expect(
        "parser refuses a name as a value",
        parse_assignments("x = foo\n").is_err(),
        f,
    );
    // Dry run reports the same additions and writes nothing.
    let dry_out = dir.join("dry.lua");
    let dry = collect(&sv, &dry_out, true)?;
    expect("dry run adds nothing on disk", !dry_out.exists() && dry.added == vec![330, 22311], f);
    Ok(())
}

// -- check: collector_reports_differing_entries
fn collector_reports_differing_entries(dir: &Path, f: &mut Vec<String>) -> Result<(), String> {
    let sv = dir.join("HoardmarkDB.lua");
    let out = dir.join("curated.lua");
    write(&sv, SAVED)?;
    let mut curated: BTreeMap<u64, FilterEntry> = BTreeMap::new();
    curated.insert(
        330,
        FilterEntry {
            specs: vec![],
            professions: vec!["Cooking".to_string()],
            recipe: Some(crate::curated::Recipe {
                skill: 75,
                profession: Some("Cooking".to_string()),
                spell: None,
            }),
            collect: Some("mount".to_string()),
            note: "the curated note".to_string(),
        },
    );
    write(&out, &render_file(None, &curated)?)?;
    let before = read(&out)?;
    let outcome = collect(&sv, &out, false)?;
    expect(
        "the differing item is reported with both versions",
        outcome.differing.len() == 1
            && outcome.differing[0].0 == 330
            && outcome.differing[0].1.contains("the curated note")
            && outcome.differing[0].2.contains("for the tank"),
        f,
    );
    expect("the other saved filter is still added", outcome.added == vec![22311], f);
    let text = read(&out)?;
    expect("the curated entry stays unchanged", text.contains("the curated note"), f);
    expect(
        "the saved version is not written over it",
        !text.lines().any(|l| l.starts_with('\t') && l.contains("for the tank")),
        f,
    );
    // Render sanity for the empty assignment form the seeded file started from.
    expect(
        "empty assignment renders as one line",
        render_assignment(&BTreeMap::new()) == "ns.CURATED_FILTERS = {}\n",
        f,
    );
    expect("seeded file kept for comparison", !before.is_empty(), f);
    Ok(())
}

// -- check: collector_second_run_changes_nothing
fn collector_second_run_changes_nothing(dir: &Path, f: &mut Vec<String>) -> Result<(), String> {
    let sv = dir.join("HoardmarkDB.lua");
    let out = dir.join("curated.lua");
    write(&sv, SAVED)?;
    let first = collect(&sv, &out, false)?;
    expect("first run adds the saved filters", first.added == vec![330, 22311] && first.wrote, f);
    let after_first = std::fs::read(&out).map_err(|e| e.to_string())?;
    let second = collect(&sv, &out, false)?;
    let after_second = std::fs::read(&out).map_err(|e| e.to_string())?;
    expect("second run adds nothing", second.added.is_empty() && !second.wrote, f);
    expect("second run changes no byte", after_first == after_second, f);
    Ok(())
}

pub fn run() -> Result<(), String> {
    let mut f = Vec::new();
    for (label, case) in [
        ("adds-only", collector_adds_saved_filters_only as fn(&Path, &mut Vec<String>) -> Result<(), String>),
        ("differing", collector_reports_differing_entries),
        ("second-run", collector_second_run_changes_nothing),
    ] {
        let dir = temp_dir(label)?;
        let result = case(&dir, &mut f);
        cleanup(&dir);
        result?;
    }
    if f.is_empty() {
        println!("self-check ok");
        Ok(())
    } else {
        Err(format!("failed cases: {}", f.join("; ")))
    }
}
