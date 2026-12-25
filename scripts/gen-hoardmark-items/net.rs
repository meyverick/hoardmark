//! The only network code: ForeverDB item pages, fetched on the developer machine.

use crate::model::{ItemRecord, QUALITIES};
use crate::parse::parse_page;
use std::time::Duration;

const BASE: &str = "https://foreverdb.net/api/v1/items";
const PAGE: u64 = 100;

/// Attempts per page fetch before giving up (`429` rate-limit windows are per-minute,
/// so the backoff below must span minutes, not seconds).
pub(crate) const MAX_GET_ATTEMPTS: u32 = 12;

/// How long to wait before retrying a throttled/failed page fetch, or `None` when the
/// attempt budget is spent. A server `Retry-After` (seconds) wins, clamped to `1..=120`;
/// otherwise exponential backoff `5s, 10s, 20s, 40s, 60s, 60s, ...`.
pub(crate) fn retry_delay(attempt: u32, retry_after_secs: Option<u64>) -> Option<Duration> {
    if attempt + 1 >= MAX_GET_ATTEMPTS {
        return None;
    }
    let secs = match retry_after_secs {
        Some(s) => s.clamp(1, 120),
        None => (5u64 << attempt.min(4)).min(60),
    };
    Some(Duration::from_secs(secs))
}

fn get(key: &str, url: &str) -> Result<serde_json::Value, String> {
    for attempt in 0..MAX_GET_ATTEMPTS {
        match ureq::get(url).set("X-API-Key", key).call() {
            Ok(resp) => {
                let text = resp
                    .into_string()
                    .map_err(|e| format!("reading {url}: {e}"))?;
                return serde_json::from_str(&text)
                    .map_err(|e| format!("parsing {url}: {e}"));
            }
            Err(ureq::Error::Status(code, resp)) if code == 429 || code >= 500 => {
                let retry_after = resp
                    .header("Retry-After")
                    .and_then(|h| h.trim().parse::<u64>().ok());
                match retry_delay(attempt, retry_after) {
                    Some(delay) => {
                        eprintln!(
                            "GET {url}: status {code}, retrying in {}s (attempt {}/{MAX_GET_ATTEMPTS})",
                            delay.as_secs(),
                            attempt + 1
                        );
                        std::thread::sleep(delay);
                    }
                    None => {
                        return Err(format!(
                            "GET {url}: status {code} after {MAX_GET_ATTEMPTS} attempts"
                        ));
                    }
                }
            }
            Err(e) => return Err(format!("GET {url}: {e}")),
        }
    }
    Err(format!("GET {url}: exhausted {MAX_GET_ATTEMPTS} attempts"))
}

/// Every Rare+ item record and the ForeverDB build they came from.
pub fn fetch_all(key: &str) -> Result<(Vec<ItemRecord>, String), String> {
    let mut records = Vec::new();
    let mut build = String::new();
    for quality in QUALITIES {
        let mut offset = 0;
        loop {
            let url = format!("{BASE}?quality={quality}&limit={PAGE}&offset={offset}&lang=en");
            let page = parse_page(&get(key, &url)?, quality)?;
            records.extend(page.items);
            if !page.build.is_empty() {
                build = page.build;
            }
            match page.next_offset {
                Some(next) => offset = next,
                None => break,
            }
        }
    }
    Ok((records, build))
}
