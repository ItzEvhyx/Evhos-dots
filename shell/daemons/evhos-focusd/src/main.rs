use chrono::{Datelike, Duration as ChronoDuration, Local, NaiveDate, Timelike};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::env;
use std::ffi::{CStr, CString};
use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::os::raw::{c_char, c_int, c_void};
use std::os::unix::io::AsRawFd;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

// ---------------------------------------------------------------------------
// Minimal direct libsqlite3 FFI (zero bundled C build overhead)
// ---------------------------------------------------------------------------
#[repr(C)]
struct Sqlite3 {
    _priv: [u8; 0],
}
#[repr(C)]
struct Sqlite3Stmt {
    _priv: [u8; 0],
}

const SQLITE_OK: c_int = 0;
const SQLITE_ROW: c_int = 100;

extern "C" {
    fn sqlite3_open(filename: *const c_char, pp_db: *mut *mut Sqlite3) -> c_int;
    fn sqlite3_close(db: *mut Sqlite3) -> c_int;
    fn sqlite3_exec(
        db: *mut Sqlite3,
        sql: *const c_char,
        cb: *const c_void,
        arg: *mut c_void,
        errmsg: *mut *mut c_char,
    ) -> c_int;
    fn sqlite3_free(ptr: *mut c_void);
    fn sqlite3_prepare_v2(
        db: *mut Sqlite3,
        z_sql: *const c_char,
        n_byte: c_int,
        pp_stmt: *mut *mut Sqlite3Stmt,
        pz_tail: *mut *const c_char,
    ) -> c_int;
    fn sqlite3_bind_text(
        stmt: *mut Sqlite3Stmt,
        idx: c_int,
        val: *const c_char,
        n: c_int,
        dtor: isize,
    ) -> c_int;
    fn sqlite3_bind_int64(stmt: *mut Sqlite3Stmt, idx: c_int, val: i64) -> c_int;
    fn sqlite3_step(stmt: *mut Sqlite3Stmt) -> c_int;
    fn sqlite3_column_text(stmt: *mut Sqlite3Stmt, col: c_int) -> *const u8;
    fn sqlite3_column_int64(stmt: *mut Sqlite3Stmt, col: c_int) -> i64;
    fn sqlite3_finalize(stmt: *mut Sqlite3Stmt) -> c_int;
}

const SQLITE_TRANSIENT: isize = -1;

struct Db {
    raw: *mut Sqlite3,
}

impl Drop for Db {
    fn drop(&mut self) {
        if !self.raw.is_null() {
            unsafe {
                sqlite3_close(self.raw);
            }
        }
    }
}

struct Stmt {
    raw: *mut Sqlite3Stmt,
}

impl Drop for Stmt {
    fn drop(&mut self) {
        if !self.raw.is_null() {
            unsafe {
                sqlite3_finalize(self.raw);
            }
        }
    }
}

impl Db {
    fn open(path: &Path) -> Result<Self, String> {
        let cpath = CString::new(path.to_string_lossy().as_bytes()).map_err(|e| e.to_string())?;
        let mut raw: *mut Sqlite3 = std::ptr::null_mut();
        let rc = unsafe { sqlite3_open(cpath.as_ptr(), &mut raw) };
        if rc != SQLITE_OK || raw.is_null() {
            if !raw.is_null() {
                unsafe { sqlite3_close(raw) };
            }
            return Err(format!("sqlite3_open failed: {rc}"));
        }
        Ok(Self { raw })
    }

    fn exec(&self, sql: &str) -> Result<(), String> {
        let csql = CString::new(sql).map_err(|e| e.to_string())?;
        let mut errmsg: *mut c_char = std::ptr::null_mut();
        let rc = unsafe {
            sqlite3_exec(
                self.raw,
                csql.as_ptr(),
                std::ptr::null(),
                std::ptr::null_mut(),
                &mut errmsg,
            )
        };
        if rc != SQLITE_OK {
            let msg = if !errmsg.is_null() {
                let s = unsafe { CStr::from_ptr(errmsg).to_string_lossy().into_owned() };
                unsafe { sqlite3_free(errmsg as *mut c_void) };
                s
            } else {
                format!("sqlite error {rc}")
            };
            return Err(msg);
        }
        Ok(())
    }

    fn prepare(&self, sql: &str) -> Result<Stmt, String> {
        let csql = CString::new(sql).map_err(|e| e.to_string())?;
        let mut raw: *mut Sqlite3Stmt = std::ptr::null_mut();
        let rc = unsafe {
            sqlite3_prepare_v2(
                self.raw,
                csql.as_ptr(),
                -1,
                &mut raw,
                std::ptr::null_mut(),
            )
        };
        if rc != SQLITE_OK || raw.is_null() {
            return Err(format!("sqlite3_prepare_v2 failed: {rc} for {sql}"));
        }
        Ok(Stmt { raw })
    }
}

impl Stmt {
    fn bind_str(&self, idx: c_int, val: &str) {
        unsafe {
            sqlite3_bind_text(
                self.raw,
                idx,
                val.as_ptr() as *const c_char,
                val.len() as c_int,
                SQLITE_TRANSIENT,
            );
        }
    }

    fn bind_i64(&self, idx: c_int, val: i64) {
        unsafe {
            sqlite3_bind_int64(self.raw, idx, val);
        }
    }

    fn step(&self) -> c_int {
        unsafe { sqlite3_step(self.raw) }
    }

    fn col_str(&self, col: c_int) -> String {
        unsafe {
            let ptr = sqlite3_column_text(self.raw, col);
            if ptr.is_null() {
                String::new()
            } else {
                CStr::from_ptr(ptr as *const c_char)
                    .to_string_lossy()
                    .into_owned()
            }
        }
    }

    fn col_i64(&self, col: c_int) -> i64 {
        unsafe { sqlite3_column_int64(self.raw, col) }
    }
}

// ---------------------------------------------------------------------------
// Data models matching focus_daemon.py / WellbeingState.qml 100%
// ---------------------------------------------------------------------------
#[derive(Serialize, Clone)]
struct AppEntry {
    #[serde(rename = "class")]
    class_name: String,
    name: String,
    seconds: i64,
    percent: f64,
}

#[derive(Serialize, Clone)]
struct WeekDayEntry {
    date: String,
    day: String,
    total: i64,
    is_target: bool,
}

#[derive(Serialize, Clone)]
struct MonthDayEntry {
    date: String,
    total: i64,
    is_target: bool,
}

#[derive(Serialize, Clone)]
struct KnownApp {
    #[serde(rename = "class")]
    class_name: String,
    name: String,
}

#[derive(Serialize, Clone)]
struct FocusStateJson {
    selected_date: String,
    total: i64,
    average: i64,
    week_range: String,
    yesterday: i64,
    current: String,
    apps: Vec<AppEntry>,
    week_apps: Vec<AppEntry>,
    week: Vec<WeekDayEntry>,
    month: Vec<MonthDayEntry>,
    hourly: Vec<i64>,
    week_heatmap: Vec<Vec<i64>>,
    peak_usage_str: String,
    all_known_apps: Vec<KnownApp>,
}

#[derive(Serialize, Deserialize, Default)]
struct LimitNotified {
    date: String,
    overall: bool,
    apps: Vec<String>,
}

#[derive(Serialize)]
struct LimitEvent<'a> {
    stamp: u128,
    #[serde(rename = "class")]
    class_name: &'a str,
    name: &'a str,
    seconds: i64,
    limit: i64,
}

struct PendingSample {
    date_str: String,
    app_class: String,
    app_title: String,
    hour: i64,
    minute_of_day: i64,
    secs: i64,
}

static STOP_FLAG: AtomicBool = AtomicBool::new(false);

extern "C" fn handle_signal(_: c_int) {
    STOP_FLAG.store(true, Ordering::SeqCst);
}

fn is_system_state(cls: &str) -> bool {
    matches!(cls, "" | "Desktop" | "Locked" | "Quickshell" | "Unknown")
}

fn strip_leading_count(s: &str) -> &str {
    let b = s.as_bytes();
    if b.len() >= 3 && (b[0] == b'(' || b[0] == b'[') {
        let close = if b[0] == b'(' { b')' } else { b']' };
        if let Some(pos) = b[1..].iter().position(|&c| c == close) {
            if pos > 0 && b[1..1 + pos].iter().all(|c| c.is_ascii_digit()) {
                return s[2 + pos..].trim_start();
            }
        }
    }
    s
}

fn strip_trailing_count(s: &str) -> &str {
    let t = s.trim_end();
    if t.ends_with(')') {
        if let Some(open) = t.rfind('(') {
            let inside = &t[open + 1..t.len() - 1];
            if !inside.is_empty() && inside.bytes().all(|c| c.is_ascii_digit()) {
                return t[..open].trim_end();
            }
        }
    }
    t
}

fn resolve_app_name(app_class: &str, raw_title: &str) -> String {
    if is_system_state(app_class) {
        return if app_class.is_empty() {
            "Unknown".to_string()
        } else {
            app_class.to_string()
        };
    }
    let clean = strip_trailing_count(strip_leading_count(raw_title));
    let mut best = clean;
    for sep in [" - ", " — ", " | "] {
        if let Some((_, right)) = best.rsplit_once(sep) {
            best = right.trim();
        }
    }
    let name = best.trim();
    if name.chars().count() > 25 || name.is_empty() {
        let mut chars = app_class.chars();
        match chars.next() {
            Some(first) => format!("{}{}", first.to_uppercase(), chars.as_str().to_lowercase()),
            None => "Unknown".to_string(),
        }
    } else {
        name.to_string()
    }
}

fn hypr_socket_path(name: &str) -> Option<PathBuf> {
    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    if sig.is_empty() {
        return None;
    }
    let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let p = PathBuf::from(format!("{runtime}/hypr/{sig}/{name}"));
    if p.exists() {
        return Some(p);
    }
    let p2 = PathBuf::from(format!("/tmp/hypr/{sig}/{name}"));
    if p2.exists() {
        return Some(p2);
    }
    None
}

fn query_hypr_active_window() -> (String, String) {
    let Some(sock) = hypr_socket_path(".socket.sock") else {
        return ("Desktop".to_string(), "Desktop".to_string());
    };
    let Ok(mut stream) = UnixStream::connect(sock) else {
        return ("Unknown".to_string(), "Unknown".to_string());
    };
    let _ = stream.set_read_timeout(Some(Duration::from_secs(1)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(1)));
    if stream.write_all(b"j/activewindow").is_err() {
        return ("Unknown".to_string(), "Unknown".to_string());
    }
    let mut out = String::new();
    if stream.read_to_string(&mut out).is_err() {
        return ("Unknown".to_string(), "Unknown".to_string());
    }
    let trimmed = out.trim();
    if trimmed.is_empty() || trimmed == "{}" {
        return ("Desktop".to_string(), "Desktop".to_string());
    }
    let Ok(val) = serde_json::from_str::<serde_json::Value>(trimmed) else {
        return ("Unknown".to_string(), "Unknown".to_string());
    };
    let app_cls = val
        .get("initialClass")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .or_else(|| val.get("class").and_then(|v| v.as_str()))
        .unwrap_or("")
        .trim()
        .to_string();
    let raw_title = val
        .get("initialTitle")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .or_else(|| val.get("title").and_then(|v| v.as_str()))
        .unwrap_or("")
        .trim()
        .to_string();

    let cls_low = app_cls.to_lowercase();
    let ttl_low = raw_title.to_lowercase();
    if cls_low.contains("quickshell")
        || ttl_low.contains("qs-master")
        || cls_low.contains("qs-master")
    {
        return ("Quickshell".to_string(), "Quickshell".to_string());
    }
    let final_cls = if app_cls.is_empty() {
        "Unknown".to_string()
    } else {
        app_cls
    };
    let final_raw = if raw_title.is_empty() {
        final_cls.clone()
    } else {
        raw_title
    };
    let clean = resolve_app_name(&final_cls, &final_raw);
    (final_cls, clean)
}

fn init_db(db_path: &Path) -> Db {
    let db = Db::open(db_path).expect("failed to open focustime.db");
    let _ = db.exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;");
    let _ = db.exec(
        "CREATE TABLE IF NOT EXISTS focus_log (log_date TEXT, app_class TEXT, seconds INTEGER, app_title TEXT, PRIMARY KEY (log_date, app_class));
         CREATE INDEX IF NOT EXISTS idx_log_date ON focus_log(log_date);
         CREATE TABLE IF NOT EXISTS focus_hourly (log_date TEXT, hour INTEGER, app_class TEXT, seconds INTEGER, PRIMARY KEY (log_date, hour, app_class));
         CREATE TABLE IF NOT EXISTS focus_intervals (log_date TEXT, interval_idx INTEGER, app_class TEXT, seconds INTEGER, PRIMARY KEY (log_date, interval_idx, app_class));
         CREATE TABLE IF NOT EXISTS focus_minutes (log_date TEXT, minute_idx INTEGER, app_class TEXT, seconds INTEGER, PRIMARY KEY (log_date, minute_idx, app_class));",
    );
    db
}

fn days_in_month(year: i32, month: u32) -> u32 {
    let (ny, nm) = if month == 12 {
        (year + 1, 1)
    } else {
        (year, month + 1)
    };
    let next = NaiveDate::from_ymd_opt(ny, nm, 1).unwrap();
    let cur = NaiveDate::from_ymd_opt(year, month, 1).unwrap();
    (next - cur).num_days() as u32
}

fn round1(v: f64) -> f64 {
    (v * 10.0).round() / 10.0
}

fn full_sync(db: &Db, target: NaiveDate, current_title: &str) -> FocusStateJson {
    let target_str = target.format("%Y-%m-%d").to_string();
    let yesterday_str = (target - ChronoDuration::days(1))
        .format("%Y-%m-%d")
        .to_string();

    let monday = target - ChronoDuration::days(target.weekday().num_days_from_monday() as i64);
    let sunday = monday + ChronoDuration::days(6);
    let monday_str = monday.format("%Y-%m-%d").to_string();
    let sunday_str = sunday.format("%Y-%m-%d").to_string();
    let week_range = format!(
        "{} {} - {} {}",
        monday.format("%b"),
        monday.day(),
        sunday.format("%b"),
        sunday.day()
    );

    let yesterday = db
        .prepare("SELECT COALESCE(SUM(seconds), 0) FROM focus_log WHERE log_date = ?")
        .ok()
        .map(|s| {
            s.bind_str(1, &yesterday_str);
            if s.step() == SQLITE_ROW {
                s.col_i64(0)
            } else {
                0
            }
        })
        .unwrap_or(0);

    let (days_count, total_week) = db
        .prepare("SELECT COUNT(DISTINCT log_date), COALESCE(SUM(seconds), 0) FROM focus_log WHERE log_date >= ? AND log_date <= ? AND seconds > 0")
        .ok()
        .map(|s| {
            s.bind_str(1, &monday_str);
            s.bind_str(2, &sunday_str);
            if s.step() == SQLITE_ROW {
                (s.col_i64(0), s.col_i64(1))
            } else {
                (0, 0)
            }
        })
        .unwrap_or((0, 0));
    let average = if days_count > 0 {
        total_week / days_count
    } else {
        0
    };

    let total_seconds = db
        .prepare("SELECT COALESCE(SUM(seconds), 0) FROM focus_log WHERE log_date = ?")
        .ok()
        .map(|s| {
            s.bind_str(1, &target_str);
            if s.step() == SQLITE_ROW {
                s.col_i64(0)
            } else {
                0
            }
        })
        .unwrap_or(0);

    let mut apps = Vec::new();
    if let Ok(s) = db.prepare(
        "SELECT app_class, COALESCE(app_title, app_class), SUM(seconds) as secs FROM focus_log WHERE log_date = ? GROUP BY app_class ORDER BY secs DESC",
    ) {
        s.bind_str(1, &target_str);
        while s.step() == SQLITE_ROW {
            let cls = s.col_str(0);
            let name = s.col_str(1);
            let secs = s.col_i64(2);
            let pct = if total_seconds > 0 {
                round1((secs as f64 / total_seconds as f64) * 100.0)
            } else {
                0.0
            };
            apps.push(AppEntry {
                class_name: cls,
                name,
                seconds: secs,
                percent: pct,
            });
        }
    }

    let mut week_apps_raw = Vec::new();
    let mut week_apps_total: i64 = 0;
    if let Ok(s) = db.prepare(
        "SELECT app_class, COALESCE(app_title, app_class), SUM(seconds) as secs FROM focus_log WHERE log_date >= ? AND log_date <= ? GROUP BY app_class ORDER BY secs DESC LIMIT 50",
    ) {
        s.bind_str(1, &monday_str);
        s.bind_str(2, &sunday_str);
        while s.step() == SQLITE_ROW {
            let secs = s.col_i64(2);
            week_apps_total += secs;
            week_apps_raw.push((s.col_str(0), s.col_str(1), secs));
        }
    }
    let week_apps: Vec<AppEntry> = week_apps_raw
        .into_iter()
        .map(|(cls, name, secs)| AppEntry {
            class_name: cls,
            name,
            seconds: secs,
            percent: if week_apps_total > 0 {
                round1((secs as f64 / week_apps_total as f64) * 100.0)
            } else {
                0.0
            },
        })
        .collect();

    let mut week_map: HashMap<String, i64> = HashMap::new();
    if let Ok(s) = db.prepare(
        "SELECT log_date, SUM(seconds) FROM focus_log WHERE log_date >= ? AND log_date <= ? GROUP BY log_date",
    ) {
        s.bind_str(1, &monday_str);
        s.bind_str(2, &sunday_str);
        while s.step() == SQLITE_ROW {
            week_map.insert(s.col_str(0), s.col_i64(1));
        }
    }
    let day_names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
    let mut week = Vec::with_capacity(7);
    for i in 0..7 {
        let d_str = (monday + ChronoDuration::days(i as i64))
            .format("%Y-%m-%d")
            .to_string();
        let tot = *week_map.get(&d_str).unwrap_or(&0);
        week.push(WeekDayEntry {
            is_target: d_str == target_str,
            date: d_str,
            day: day_names[i].to_string(),
            total: tot,
        });
    }

    let first_day = NaiveDate::from_ymd_opt(target.year(), target.month(), 1).unwrap();
    let num_days = days_in_month(target.year(), target.month());
    let last_day = NaiveDate::from_ymd_opt(target.year(), target.month(), num_days).unwrap();
    let first_str = first_day.format("%Y-%m-%d").to_string();
    let last_str = last_day.format("%Y-%m-%d").to_string();
    let mut month_map: HashMap<String, i64> = HashMap::new();
    if let Ok(s) = db.prepare(
        "SELECT log_date, SUM(seconds) FROM focus_log WHERE log_date >= ? AND log_date <= ? GROUP BY log_date",
    ) {
        s.bind_str(1, &first_str);
        s.bind_str(2, &last_str);
        while s.step() == SQLITE_ROW {
            month_map.insert(s.col_str(0), s.col_i64(1));
        }
    }
    let mut month = Vec::new();
    for _ in 0..first_day.weekday().num_days_from_monday() {
        month.push(MonthDayEntry {
            date: String::new(),
            total: -1,
            is_target: false,
        });
    }
    for day_num in 1..=num_days {
        let d_str = NaiveDate::from_ymd_opt(target.year(), target.month(), day_num)
            .unwrap()
            .format("%Y-%m-%d")
            .to_string();
        let tot = *month_map.get(&d_str).unwrap_or(&0);
        month.push(MonthDayEntry {
            is_target: d_str == target_str,
            date: d_str,
            total: tot,
        });
    }

    let mut hourly = vec![0i64; 48];
    if let Ok(s) = db.prepare(
        "SELECT hour, SUM(seconds) FROM focus_hourly WHERE log_date = ? GROUP BY hour",
    ) {
        s.bind_str(1, &target_str);
        while s.step() == SQLITE_ROW {
            let hr = s.col_i64(0);
            if (0..=23).contains(&hr) {
                hourly[(hr * 2) as usize] += s.col_i64(1);
            }
        }
    }
    if let Ok(s) = db.prepare(
        "SELECT interval_idx, SUM(seconds) FROM focus_intervals WHERE log_date = ? GROUP BY interval_idx",
    ) {
        s.bind_str(1, &target_str);
        while s.step() == SQLITE_ROW {
            let idx = s.col_i64(0);
            if (0..96).contains(&idx) {
                hourly[(idx / 2) as usize] += s.col_i64(1);
            }
        }
    }

    let mut week_heatmap = vec![vec![0i64; 24]; 7];
    if let Ok(s) = db.prepare(
        "SELECT log_date, hour, SUM(seconds) FROM focus_hourly WHERE log_date >= ? AND log_date <= ? GROUP BY log_date, hour",
    ) {
        s.bind_str(1, &monday_str);
        s.bind_str(2, &sunday_str);
        while s.step() == SQLITE_ROW {
            let ld = s.col_str(0);
            let hr = s.col_i64(1);
            let secs = s.col_i64(2);
            if let Ok(nd) = NaiveDate::parse_from_str(&ld, "%Y-%m-%d") {
                if (0..24).contains(&hr) {
                    week_heatmap[nd.weekday().num_days_from_monday() as usize][hr as usize] += secs;
                }
            }
        }
    }

    let mut minute_data = [0i64; 1440];
    if let Ok(s) = db.prepare(
        "SELECT minute_idx, SUM(seconds) FROM focus_minutes WHERE log_date >= ? AND log_date <= ? GROUP BY minute_idx",
    ) {
        s.bind_str(1, &monday_str);
        s.bind_str(2, &sunday_str);
        while s.step() == SQLITE_ROW {
            let idx = s.col_i64(0);
            if (0..1440).contains(&idx) {
                minute_data[idx as usize] += s.col_i64(1);
            }
        }
    }
    let mut peak_usage_str = "N/A".to_string();
    let mut cur_sum: i64 = minute_data[..60].iter().sum();
    let mut max_sum = cur_sum;
    let mut best_start: Option<usize> = if cur_sum > 0 { Some(0) } else { None };
    for i in 1..(1440 - 60) {
        cur_sum = cur_sum - minute_data[i - 1] + minute_data[i + 59];
        if cur_sum > max_sum {
            max_sum = cur_sum;
            best_start = Some(i);
        }
    }
    if let Some(mut s_idx) = best_start {
        let mut e_idx = s_idx + 59;
        while s_idx < e_idx && minute_data[s_idx] == 0 {
            s_idx += 1;
        }
        while e_idx > s_idx && minute_data[e_idx] == 0 {
            e_idx -= 1;
        }
        peak_usage_str = format!(
            "{:02}:{:02} - {:02}:{:02}",
            s_idx / 60,
            s_idx % 60,
            e_idx / 60,
            e_idx % 60
        );
    }

    let mut all_known_apps = Vec::new();
    if let Ok(s) = db.prepare(
        "SELECT app_class, MAX(COALESCE(app_title, app_class)), SUM(seconds) FROM focus_log GROUP BY app_class ORDER BY SUM(seconds) DESC",
    ) {
        while s.step() == SQLITE_ROW {
            all_known_apps.push(KnownApp {
                class_name: s.col_str(0),
                name: s.col_str(1),
            });
        }
    }

    FocusStateJson {
        selected_date: target_str,
        total: total_seconds,
        average,
        week_range,
        yesterday,
        current: current_title.to_string(),
        apps,
        week_apps,
        week,
        month,
        hourly,
        week_heatmap,
        peak_usage_str,
        all_known_apps,
    }
}

fn flush_samples(db: &Db, samples: &mut Vec<PendingSample>) {
    if samples.is_empty() {
        return;
    }
    let mut logs: HashMap<(String, String), i64> = HashMap::new();
    let mut titles: HashMap<String, String> = HashMap::new();
    let mut hours: HashMap<(String, i64, String), i64> = HashMap::new();
    let mut intervals: HashMap<(String, i64, String), i64> = HashMap::new();
    let mut minutes: HashMap<(String, i64, String), i64> = HashMap::new();

    for p in samples.drain(..) {
        *logs.entry((p.date_str.clone(), p.app_class.clone())).or_insert(0) += p.secs;
        titles.insert(p.app_class.clone(), p.app_title);
        *hours
            .entry((p.date_str.clone(), p.hour, p.app_class.clone()))
            .or_insert(0) += p.secs;
        *intervals
            .entry((p.date_str.clone(), p.minute_of_day / 15, p.app_class.clone()))
            .or_insert(0) += p.secs;
        *minutes
            .entry((p.date_str, p.minute_of_day, p.app_class))
            .or_insert(0) += p.secs;
    }

    let _ = db.exec("BEGIN IMMEDIATE");
    if let Ok(stmt) = db.prepare(
        "INSERT INTO focus_log (log_date, app_class, seconds, app_title) VALUES (?, ?, ?, ?)
         ON CONFLICT(log_date, app_class) DO UPDATE SET seconds = seconds + ?, app_title = ?",
    ) {
        drop(stmt);
    }
    for ((d, cls), secs) in logs {
        let ttl = titles.get(&cls).map(String::as_str).unwrap_or(&cls);
        if let Ok(s) = db.prepare(
            "INSERT INTO focus_log (log_date, app_class, seconds, app_title) VALUES (?, ?, ?, ?)
             ON CONFLICT(log_date, app_class) DO UPDATE SET seconds = seconds + ?, app_title = ?",
        ) {
            s.bind_str(1, &d);
            s.bind_str(2, &cls);
            s.bind_i64(3, secs);
            s.bind_str(4, ttl);
            s.bind_i64(5, secs);
            s.bind_str(6, ttl);
            s.step();
        }
    }
    for ((d, hr, cls), secs) in hours {
        if let Ok(s) = db.prepare(
            "INSERT INTO focus_hourly (log_date, hour, app_class, seconds) VALUES (?, ?, ?, ?)
             ON CONFLICT(log_date, hour, app_class) DO UPDATE SET seconds = seconds + ?",
        ) {
            s.bind_str(1, &d);
            s.bind_i64(2, hr);
            s.bind_str(3, &cls);
            s.bind_i64(4, secs);
            s.bind_i64(5, secs);
            s.step();
        }
    }
    for ((d, itv, cls), secs) in intervals {
        if let Ok(s) = db.prepare(
            "INSERT INTO focus_intervals (log_date, interval_idx, app_class, seconds) VALUES (?, ?, ?, ?)
             ON CONFLICT(log_date, interval_idx, app_class) DO UPDATE SET seconds = seconds + ?",
        ) {
            s.bind_str(1, &d);
            s.bind_i64(2, itv);
            s.bind_str(3, &cls);
            s.bind_i64(4, secs);
            s.bind_i64(5, secs);
            s.step();
        }
    }
    for ((d, min_idx, cls), secs) in minutes {
        if let Ok(s) = db.prepare(
            "INSERT INTO focus_minutes (log_date, minute_idx, app_class, seconds) VALUES (?, ?, ?, ?)
             ON CONFLICT(log_date, minute_idx, app_class) DO UPDATE SET seconds = seconds + ?",
        ) {
            s.bind_str(1, &d);
            s.bind_i64(2, min_idx);
            s.bind_str(3, &cls);
            s.bind_i64(4, secs);
            s.bind_i64(5, secs);
            s.step();
        }
    }
    let _ = db.exec("COMMIT");
}

fn write_json_atomic<T: Serialize>(path: &Path, value: &T) {
    let tmp = path.with_extension("json.tmp");
    if let Ok(bytes) = serde_json::to_vec(value) {
        if fs::write(&tmp, bytes).is_ok() {
            let _ = fs::rename(&tmp, path);
        }
    }
}

fn load_notified(path: &Path, today_str: &str) -> (bool, HashSet<String>) {
    if let Ok(txt) = fs::read_to_string(path) {
        if let Ok(n) = serde_json::from_str::<LimitNotified>(&txt) {
            if n.date == today_str {
                return (n.overall, n.apps.into_iter().collect());
            }
        }
    }
    (false, HashSet::new())
}

fn save_notified(path: &Path, today_str: &str, overall: bool, apps: &HashSet<String>) {
    let mut v: Vec<String> = apps.iter().cloned().collect();
    v.sort();
    write_json_atomic(
        path,
        &LimitNotified {
            date: today_str.to_string(),
            overall,
            apps: v,
        },
    );
}

struct WellbeingConfig {
    excluded: HashSet<String>,
    overall_limit: i64,
    app_limits: HashMap<String, i64>,
}

fn parse_wellbeing_config(path: &Path) -> WellbeingConfig {
    let mut cfg = WellbeingConfig {
        excluded: HashSet::new(),
        overall_limit: 0,
        app_limits: HashMap::new(),
    };
    let Ok(txt) = fs::read_to_string(path) else {
        return cfg;
    };
    let Ok(val) = serde_json::from_str::<serde_json::Value>(&txt) else {
        return cfg;
    };
    if let Some(wb) = val.get("wellbeing") {
        if let Some(arr) = wb.get("excludedApps").and_then(|v| v.as_array()) {
            for item in arr {
                if let Some(s) = item.as_str() {
                    cfg.excluded.insert(s.to_lowercase());
                }
            }
        }
        cfg.overall_limit = wb
            .get("overallDailyLimit")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        if let Some(obj) = wb.get("appLimits").and_then(|v| v.as_object()) {
            for (k, v) in obj {
                if let Some(n) = v.as_i64() {
                    cfg.app_limits.insert(k.to_lowercase(), n);
                }
            }
        }
    }
    cfg
}

fn main() {
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
        libc::signal(libc::SIGINT, handle_signal as *const () as libc::sighandler_t);
        libc::signal(libc::SIGTERM, handle_signal as *const () as libc::sighandler_t);
    }

    let home = env::var("HOME").unwrap_or_else(|_| "/tmp".to_string());
    let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());

    let run_dir = PathBuf::from(
        env::var("QS_RUN_FOCUSTIME").unwrap_or_else(|_| "/tmp/quickshell/focustime".to_string()),
    );
    let _ = fs::create_dir_all(&run_dir);

    let lock_path = run_dir.join("focus_daemon.lock");
    let lock_file = File::create(&lock_path).expect("failed to create lock file");
    if unsafe { libc::flock(lock_file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } != 0 {
        std::process::exit(0);
    }

    let db_dir = PathBuf::from(
        env::var("QS_STATE_FOCUSTIME")
            .unwrap_or_else(|_| format!("{home}/.local/state/quickshell/focustime")),
    );
    let _ = fs::create_dir_all(&db_dir);
    let db_path = db_dir.join("focustime.db");

    let state_file = run_dir.join("focustime_state.json");
    let limit_event_path = run_dir.join("limit_event.json");
    let limit_notified_path = db_dir.join("limit_notified.json");
    let config_path = PathBuf::from(
        env::var("QS_SETTINGS")
            .unwrap_or_else(|_| format!("{home}/.config/evhos/settings.json")),
    );
    let lock_run_dir = env::var("QS_RUN_LOCK").unwrap_or_else(|_| {
        let qs_run = env::var("QS_RUN_DIR").unwrap_or_else(|_| format!("{runtime}/evhos"));
        format!("{qs_run}/lock")
    });
    let lock_marker = PathBuf::from(lock_run_dir).join("locked");

    let db = init_db(&db_path);

    let initial_win = if lock_marker.exists() {
        ("Locked".to_string(), "Locked".to_string())
    } else {
        query_hypr_active_window()
    };

    // Shared active window state + condvar to wake main thread immediately on window switch
    let shared = Arc::new((Mutex::new(initial_win.clone()), Condvar::new()));
    let ipc_shared = Arc::clone(&shared);
    let ipc_lock_marker = lock_marker.clone();

    thread::spawn(move || loop {
        if STOP_FLAG.load(Ordering::Relaxed) {
            return;
        }
        let Some(sock) = hypr_socket_path(".socket2.sock") else {
            thread::sleep(Duration::from_secs(2));
            continue;
        };
        let Ok(stream) = UnixStream::connect(sock) else {
            thread::sleep(Duration::from_secs(2));
            continue;
        };
        let mut reader = BufReader::new(stream);
        let mut line = String::new();
        loop {
            line.clear();
            match reader.read_line(&mut line) {
                Ok(0) | Err(_) => break,
                Ok(_) => {
                    if line.starts_with("activewindow>>") || line.starts_with("activewindowv2>>") {
                        let (cls, title) = if ipc_lock_marker.exists() {
                            ("Locked".to_string(), "Locked".to_string())
                        } else {
                            let (c, t) = query_hypr_active_window();
                            if c == "hyprlock" {
                                ("Locked".to_string(), "Locked".to_string())
                            } else {
                                (c, t)
                            }
                        };
                        let (mtx, cv) = &*ipc_shared;
                        let mut guard = mtx.lock().unwrap();
                        if guard.0 != cls || guard.1 != title {
                            *guard = (cls, title);
                            cv.notify_one();
                        }
                    }
                }
            }
        }
        thread::sleep(Duration::from_secs(2));
    });

    let mut today = Local::now().date_naive();
    let mut today_str = today.format("%Y-%m-%d").to_string();
    let (mut notified_overall, mut notified_apps) = load_notified(&limit_notified_path, &today_str);

    let mut state = full_sync(&db, today, &initial_win.1);
    write_json_atomic(&state_file, &state);
    let mut last_full_sync = Instant::now();

    let mut cfg_mtime = fs::metadata(&config_path).and_then(|m| m.modified()).ok();
    let mut wb_cfg = parse_wellbeing_config(&config_path);

    let mut prev_win = initial_win;
    let mut last_tick = Instant::now();
    let mut frac_secs = 0.0f64;
    let mut pending: Vec<PendingSample> = Vec::new();
    let mut pending_secs: i64 = 0;

    while !STOP_FLAG.load(Ordering::Relaxed) {
        // Sleep up to 15 seconds, or wake immediately on active window change!
        let new_win = {
            let (mtx, cv) = &*shared;
            let guard = mtx.lock().unwrap();
            let (guard, _) = cv
                .wait_timeout_while(guard, Duration::from_secs(15), |cur| {
                    *cur == prev_win && !STOP_FLAG.load(Ordering::Relaxed)
                })
                .unwrap();
            guard.clone()
        };

        let now_inst = Instant::now();
        let elapsed = now_inst.duration_since(last_tick).as_secs_f64();
        last_tick = now_inst;

        // Ignore sleep/suspend jumps (> 30s)
        let delta = if elapsed > 30.0 { 0.0 } else { elapsed };
        frac_secs += delta;
        let secs = frac_secs.floor() as i64;
        frac_secs -= secs as f64;

        let now_local = Local::now();
        let cur_date = now_local.date_naive();
        if cur_date != today {
            flush_samples(&db, &mut pending);
            pending_secs = 0;
            today = cur_date;
            today_str = today.format("%Y-%m-%d").to_string();
            notified_overall = false;
            notified_apps.clear();
            save_notified(&limit_notified_path, &today_str, false, &notified_apps);
            state = full_sync(&db, today, &new_win.1);
            last_full_sync = now_inst;
        }

        // Reload settings.json only if mtime changed
        if let Ok(m) = fs::metadata(&config_path).and_then(|md| md.modified()) {
            if cfg_mtime != Some(m) {
                cfg_mtime = Some(m);
                wb_cfg = parse_wellbeing_config(&config_path);
            }
        }

        let locked = lock_marker.exists();
        let attributed_cls = if locked { "Locked" } else { prev_win.0.as_str() };
        let attributed_title = if locked { "Locked" } else { prev_win.1.as_str() };

        let mut state_dirty = false;

        if secs > 0
            && !is_system_state(attributed_cls)
            && !wb_cfg.excluded.contains(&attributed_cls.to_lowercase())
        {
            let hr = now_local.hour() as i64;
            let min_of_day = hr * 60 + now_local.minute() as i64;
            pending.push(PendingSample {
                date_str: today_str.clone(),
                app_class: attributed_cls.to_string(),
                app_title: attributed_title.to_string(),
                hour: hr,
                minute_of_day: min_of_day,
                secs,
            });
            pending_secs += secs;

            // Update in-memory JSON snapshot directly
            state.total += secs;
            if let Some(app) = state.apps.iter_mut().find(|a| a.class_name == attributed_cls) {
                app.seconds += secs;
                app.name = attributed_title.to_string();
            } else {
                state.apps.push(AppEntry {
                    class_name: attributed_cls.to_string(),
                    name: attributed_title.to_string(),
                    seconds: secs,
                    percent: 0.0,
                });
            }
            for a in &mut state.apps {
                a.percent = if state.total > 0 {
                    round1((a.seconds as f64 / state.total as f64) * 100.0)
                } else {
                    0.0
                };
            }
            state.apps.sort_by(|a, b| b.seconds.cmp(&a.seconds));

            for w in &mut state.week {
                if w.is_target {
                    w.total += secs;
                }
            }
            for m in &mut state.month {
                if m.is_target {
                    m.total += secs;
                }
            }
            let h_idx = (hr * 2 + if now_local.minute() >= 30 { 1 } else { 0 }) as usize;
            if h_idx < state.hourly.len() {
                state.hourly[h_idx] += secs;
            }
            let d_idx = now_local.weekday().num_days_from_monday() as usize;
            if d_idx < state.week_heatmap.len() && (hr as usize) < 24 {
                state.week_heatmap[d_idx][hr as usize] += secs;
            }
            state_dirty = true;

            // Check daily limits
            if wb_cfg.overall_limit > 0 && state.total >= wb_cfg.overall_limit && !notified_overall
            {
                let _ = Command::new("notify-send")
                    .args([
                        "-u",
                        "critical",
                        "-a",
                        "EvhOS",
                        "Digital wellbeing",
                        "Your overall daily limit is reached",
                    ])
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .spawn();
                notified_overall = true;
                save_notified(&limit_notified_path, &today_str, notified_overall, &notified_apps);
            }
            let low_cls = attributed_cls.to_lowercase();
            if let Some(&app_lim) = wb_cfg.app_limits.get(&low_cls) {
                if app_lim > 0 && !notified_apps.contains(&low_cls) {
                    let app_secs = state
                        .apps
                        .iter()
                        .find(|a| a.class_name == attributed_cls)
                        .map(|a| a.seconds)
                        .unwrap_or(0);
                    if app_secs >= app_lim {
                        let body = format!("Your daily limit for {attributed_title} is reached");
                        let _ = Command::new("notify-send")
                            .args(["-u", "critical", "-a", "EvhOS", "Digital wellbeing", &body])
                            .stdin(Stdio::null())
                            .stdout(Stdio::null())
                            .stderr(Stdio::null())
                            .spawn();
                        let stamp = SystemTime::now()
                            .duration_since(UNIX_EPOCH)
                            .map(|d| d.as_nanos())
                            .unwrap_or(0);
                        write_json_atomic(
                            &limit_event_path,
                            &LimitEvent {
                                stamp,
                                class_name: attributed_cls,
                                name: attributed_title,
                                seconds: app_secs,
                                limit: app_lim,
                            },
                        );
                        notified_apps.insert(low_cls);
                        save_notified(
                            &limit_notified_path,
                            &today_str,
                            notified_overall,
                            &notified_apps,
                        );
                    }
                }
            }
        }

        let effective_current = if locked {
            "Locked".to_string()
        } else {
            new_win.1.clone()
        };
        if state.current != effective_current {
            state.current = effective_current;
            state_dirty = true;
        }

        if pending_secs >= 15 {
            flush_samples(&db, &mut pending);
            pending_secs = 0;
        }

        // Periodic full sync every 5 minutes to refresh peak_usage_str / averages
        if now_inst.duration_since(last_full_sync) >= Duration::from_secs(300) {
            flush_samples(&db, &mut pending);
            pending_secs = 0;
            state = full_sync(&db, today, &state.current);
            last_full_sync = now_inst;
            state_dirty = true;
        }

        if state_dirty {
            write_json_atomic(&state_file, &state);
        }

        prev_win = new_win;
    }

    flush_samples(&db, &mut pending);
    write_json_atomic(&state_file, &state);
}
