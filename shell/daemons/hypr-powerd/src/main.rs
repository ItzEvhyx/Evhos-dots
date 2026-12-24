use std::env;
use std::fs::{self, File, OpenOptions};
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::io::AsRawFd;
use std::os::unix::net::{UnixListener, UnixStream};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

const NETLINK_KOBJECT_UEVENT: i32 = 15;

#[derive(Clone, Copy, PartialEq, Eq)]
enum AlarmKind {
    Full,
    Low,
}

impl AlarmKind {
    fn state_dir(&self, runtime: &str) -> PathBuf {
        match self {
            AlarmKind::Full => PathBuf::from(format!("{runtime}/full-charge-alarm")),
            AlarmKind::Low => PathBuf::from(format!("{runtime}/low-battery-alarm")),
        }
    }
    fn icon(&self) -> &'static str {
        match self {
            AlarmKind::Full => "battery-full-charging",
            AlarmKind::Low => "battery-caution",
        }
    }
    fn default_title(&self) -> &'static str {
        match self {
            AlarmKind::Full => "Full Charge",
            AlarmKind::Low => "Low Battery",
        }
    }
    fn default_body(&self) -> &'static str {
        match self {
            AlarmKind::Full => "Charging capacity has reached Maximum Percent, please unplug the charger.",
            AlarmKind::Low => "Battery Capacity is low, please plug in a charger.",
        }
    }
    fn test_title(&self) -> &'static str {
        match self {
            AlarmKind::Full => "Full Charge (test)",
            AlarmKind::Low => "Low Battery (test)",
        }
    }
    fn test_body(&self) -> &'static str {
        match self {
            AlarmKind::Full => "Test alarm — dismiss this notification or run: alarm stop",
            AlarmKind::Low => "Test alarm — dismiss this notification or run: low-alarm stop",
        }
    }
}

struct AlertSlot {
    active: bool,
    is_test: bool,
    dismissed: bool,
    mpv_pid: Option<u32>,
    notif_pid: Option<u32>,
    notif_id: Option<u32>,
    generation: u64,
}

impl AlertSlot {
    fn new(dismissed: bool) -> Self {
        Self {
            active: false,
            is_test: false,
            dismissed,
            mpv_pid: None,
            notif_pid: None,
            notif_id: None,
            generation: 0,
        }
    }
}

#[derive(Clone, Debug)]
struct PowerState {
    has_bat: bool,
    has_ac: bool,
    ac_online: bool,
    capacity: Option<u32>,
    bat_status: String,
}

impl PowerState {
    fn is_plugged(&self) -> bool {
        if self.has_ac && self.ac_online {
            return true;
        }
        self.bat_status == "Charging" || self.bat_status == "Full"
    }
    fn is_full(&self) -> bool {
        self.capacity.map(|c| c >= 100).unwrap_or(false)
    }
    fn is_low(&self, threshold: u32) -> bool {
        self.capacity.map(|c| c <= threshold).unwrap_or(false)
    }
}

fn read_trimmed(path: &Path) -> Option<String> {
    fs::read_to_string(path).ok().map(|s| s.trim().to_string())
}

fn read_power_state() -> PowerState {
    let power_dir = env::var("POWER_SUPPLY_DIR").unwrap_or_else(|_| "/sys/class/power_supply".to_string());
    let mut has_bat = false;
    let mut has_ac = false;
    let mut ac_online = false;
    let mut cap_sum: u32 = 0;
    let mut cap_cnt: u32 = 0;
    let mut bat_status = String::from("Unknown");

    if let Ok(entries) = fs::read_dir(&power_dir) {
        for entry in entries.flatten() {
            let p = entry.path();
            if !p.is_dir() {
                continue;
            }
            let Some(ptype) = read_trimmed(&p.join("type")) else {
                continue;
            };
            match ptype.as_str() {
                "Battery" => {
                    let present = read_trimmed(&p.join("present")).unwrap_or_else(|| "1".to_string());
                    if present != "0" {
                        has_bat = true;
                        if let Some(st) = read_trimmed(&p.join("status")) {
                            bat_status = st;
                        }
                        if let Some(cap_s) = read_trimmed(&p.join("capacity")) {
                            if let Ok(cap) = cap_s.parse::<u32>() {
                                cap_sum += cap;
                                cap_cnt += 1;
                            }
                        }
                    }
                }
                "Mains" | "USB" | "USB_C" | "USB_PD" => {
                    if let Some(on) = read_trimmed(&p.join("online")) {
                        if on == "0" || on == "1" {
                            has_ac = true;
                            if on == "1" {
                                ac_online = true;
                            }
                        }
                    }
                }
                _ => {}
            }
        }
    }

    let capacity = if cap_cnt > 0 {
        Some((cap_sum + cap_cnt / 2) / cap_cnt)
    } else {
        None
    };

    PowerState {
        has_bat,
        has_ac,
        ac_online,
        capacity,
        bat_status,
    }
}

fn alarm_sound_path() -> PathBuf {
    if let Ok(p) = env::var("ALARM") {
        let pb = PathBuf::from(p);
        if pb.is_file() {
            return pb;
        }
    }
    let home = env::var("HOME").unwrap_or_default();
    let dl = PathBuf::from(format!("{home}/Downloads/alarm_sound.mp3"));
    if dl.is_file() {
        return dl;
    }
    PathBuf::from("/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga")
}

fn kill_pgroup(pid: u32) {
    let ipid = pid as libc::pid_t;
    unsafe {
        libc::kill(-ipid, libc::SIGTERM);
        libc::kill(ipid, libc::SIGTERM);
    }
}

fn close_notification_id(id: u32) {
    let _ = Command::new("gdbus")
        .args([
            "call",
            "--session",
            "--dest",
            "org.freedesktop.Notifications",
            "--object-path",
            "/org/freedesktop/Notifications",
            "--method",
            "org.freedesktop.Notifications.CloseNotification",
            &id.to_string(),
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

fn notify_charger(connected: bool, pct: Option<u32>) {
    let (title, mut body, icon) = if connected {
        (
            "Charger connected",
            "Laptop is connected to power".to_string(),
            "battery-good-charging-symbolic",
        )
    } else {
        (
            "Charger disconnected",
            "Laptop is running on battery".to_string(),
            "battery-good-symbolic",
        )
    };
    if let Some(p) = pct {
        body.push_str(&format!(" · {p}% battery"));
    }
    let _ = Command::new("notify-send")
        .args(["-a", "Power", "-i", icon, title, &body])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

fn spawn_mpv(sound: &Path, log_path: &Path) -> Option<Child> {
    if !sound.is_file() {
        return None;
    }
    let log_file = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .open(log_path)
        .ok();
    let stderr = log_file
        .as_ref()
        .and_then(|f| f.try_clone().ok())
        .map(Stdio::from)
        .unwrap_or_else(Stdio::null);
    let stdout = log_file.map(Stdio::from).unwrap_or_else(Stdio::null);

    let mut cmd = Command::new("mpv");
    cmd.args([
        "--no-video",
        "--loop=inf",
        "--ao=pipewire",
        "--volume=100",
        "--",
    ])
    .arg(sound)
    .stdin(Stdio::null())
    .stdout(stdout)
    .stderr(stderr);

    unsafe {
        cmd.pre_exec(|| {
            libc::setsid();
            Ok(())
        });
    }
    cmd.spawn().ok()
}

fn touch_file(path: &Path) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let _ = OpenOptions::new().create(true).write(true).open(path);
}

fn stop_slot(slot_arc: &Arc<Mutex<AlertSlot>>, kind: AlarmKind, runtime: &str) {
    let (mpv_pid, notif_pid, notif_id) = {
        let mut slot = slot_arc.lock().unwrap();
        slot.generation = slot.generation.wrapping_add(1);
        slot.active = false;
        slot.is_test = false;
        (slot.mpv_pid.take(), slot.notif_pid.take(), slot.notif_id.take())
    };
    if let Some(pid) = mpv_pid {
        kill_pgroup(pid);
    }
    if let Some(id) = notif_id {
        close_notification_id(id);
    }
    if let Some(pid) = notif_pid {
        kill_pgroup(pid);
    }
    let dir = kind.state_dir(runtime);
    let _ = fs::remove_file(dir.join("active"));
    let _ = fs::remove_file(dir.join("test"));
}

fn start_slot(
    slot_arc: &Arc<Mutex<AlertSlot>>,
    kind: AlarmKind,
    runtime: &str,
    is_test: bool,
) {
    stop_slot(slot_arc, kind, runtime);

    let dir = kind.state_dir(runtime);
    let _ = fs::create_dir_all(&dir);
    let sound = alarm_sound_path();
    let mpv_child = spawn_mpv(&sound, &dir.join("alarm.log"));
    let mpv_pid = mpv_child.as_ref().map(|c| c.id());

    // Reap mpv child asynchronously when it exits so no zombies accumulate.
    if let Some(mut child) = mpv_child {
        thread::spawn(move || {
            let _ = child.wait();
        });
    }

    let title = if is_test {
        kind.test_title()
    } else {
        kind.default_title()
    };
    let body = if is_test {
        kind.test_body()
    } else {
        kind.default_body()
    };

    let mut ncmd = Command::new("notify-send");
    ncmd.args([
        "-p",
        "--action=battery-dismiss=Dismiss",
        "-u",
        "critical",
        "-t",
        "0",
        "-a",
        "Battery",
        "-i",
        kind.icon(),
        "-c",
        "device",
        title,
        body,
    ])
    .stdin(Stdio::null())
    .stdout(Stdio::piped())
    .stderr(Stdio::null());
    unsafe {
        ncmd.pre_exec(|| {
            libc::setsid();
            Ok(())
        });
    }

    let gen_id = {
        let mut slot = slot_arc.lock().unwrap();
        slot.generation = slot.generation.wrapping_add(1);
        slot.active = true;
        slot.is_test = is_test;
        slot.mpv_pid = mpv_pid;
        slot.generation
    };

    touch_file(&dir.join("active"));
    if is_test {
        touch_file(&dir.join("test"));
    }

    if let Ok(mut nchild) = ncmd.spawn() {
        let npid = nchild.id();
        {
            let mut slot = slot_arc.lock().unwrap();
            if slot.generation == gen_id {
                slot.notif_pid = Some(npid);
            }
        }
        let slot_bg = Arc::clone(slot_arc);
        let runtime_bg = runtime.to_string();
        thread::spawn(move || {
            let mut parsed_id: Option<u32> = None;
            if let Some(out) = nchild.stdout.take() {
                let mut reader = BufReader::new(out);
                let mut first_line = String::new();
                if reader.read_line(&mut first_line).is_ok() {
                    if let Ok(id) = first_line.trim().parse::<u32>() {
                        parsed_id = Some(id);
                        let mut slot = slot_bg.lock().unwrap();
                        if slot.generation == gen_id {
                            slot.notif_id = Some(id);
                        }
                    }
                }
                // Wait until notify-send exits (user clicked Dismiss or closed notification)
                let mut sink = String::new();
                let _ = reader.read_to_string(&mut sink);
            }
            let _ = nchild.wait();

            let should_cleanup = {
                let mut slot = slot_bg.lock().unwrap();
                if slot.generation == gen_id && slot.active {
                    let was_test = slot.is_test;
                    slot.active = false;
                    slot.is_test = false;
                    let mpid = slot.mpv_pid.take();
                    slot.notif_pid = None;
                    let nid = slot.notif_id.take().or(parsed_id);
                    if !was_test {
                        slot.dismissed = true;
                    }
                    Some((was_test, mpid, nid))
                } else {
                    None
                }
            };

            if let Some((was_test, mpid, nid)) = should_cleanup {
                if let Some(pid) = mpid {
                    kill_pgroup(pid);
                }
                if let Some(id) = nid {
                    close_notification_id(id);
                }
                let d = kind.state_dir(&runtime_bg);
                let _ = fs::remove_file(d.join("active"));
                let _ = fs::remove_file(d.join("test"));
                if !was_test {
                    touch_file(&d.join("dismissed"));
                }
            }
        });
    }
}

fn open_uevent_socket() -> Option<i32> {
    let fd = unsafe {
        libc::socket(
            libc::AF_NETLINK,
            libc::SOCK_DGRAM | libc::SOCK_NONBLOCK | libc::SOCK_CLOEXEC,
            NETLINK_KOBJECT_UEVENT,
        )
    };
    if fd < 0 {
        return None;
    }
    let mut addr: libc::sockaddr_nl = unsafe { std::mem::zeroed() };
    addr.nl_family = libc::AF_NETLINK as libc::sa_family_t;
    addr.nl_pid = unsafe { libc::getpid() as u32 };
    addr.nl_groups = 1; // kernel uevents
    let rc = unsafe {
        libc::bind(
            fd,
            &addr as *const libc::sockaddr_nl as *const libc::sockaddr,
            std::mem::size_of::<libc::sockaddr_nl>() as libc::socklen_t,
        )
    };
    if rc < 0 {
        unsafe { libc::close(fd) };
        return None;
    }
    Some(fd)
}

fn wait_for_notifications_bus() {
    for _ in 0..30 {
        let ok = Command::new("gdbus")
            .args([
                "call",
                "--session",
                "--dest",
                "org.freedesktop.Notifications",
                "--object-path",
                "/org/freedesktop/Notifications",
                "--method",
                "org.freedesktop.Notifications.GetCapabilities",
            ])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        if ok {
            return;
        }
        thread::sleep(Duration::from_secs(1));
    }
}

fn evaluate_alarms(
    st: &PowerState,
    threshold: u32,
    full_slot: &Arc<Mutex<AlertSlot>>,
    low_slot: &Arc<Mutex<AlertSlot>>,
    runtime: &str,
) {
    // Full-charge alarm logic
    {
        let (active, is_test, dismissed) = {
            let s = full_slot.lock().unwrap();
            (s.active, s.is_test, s.dismissed)
        };
        if !is_test {
            if st.is_plugged() && st.is_full() {
                if !active && !dismissed {
                    start_slot(full_slot, AlarmKind::Full, runtime, false);
                }
            } else if !st.is_plugged() {
                if active || dismissed {
                    stop_slot(full_slot, AlarmKind::Full, runtime);
                    full_slot.lock().unwrap().dismissed = false;
                    let _ = fs::remove_file(AlarmKind::Full.state_dir(runtime).join("dismissed"));
                }
            } else if active {
                stop_slot(full_slot, AlarmKind::Full, runtime);
            }
        }
    }

    // Low-battery alarm logic
    {
        let (active, is_test, dismissed) = {
            let s = low_slot.lock().unwrap();
            (s.active, s.is_test, s.dismissed)
        };
        if !is_test {
            if !st.is_plugged() && st.is_low(threshold) {
                if !active && !dismissed {
                    start_slot(low_slot, AlarmKind::Low, runtime, false);
                }
            } else if st.is_plugged() {
                if active || dismissed {
                    stop_slot(low_slot, AlarmKind::Low, runtime);
                    low_slot.lock().unwrap().dismissed = false;
                    let _ = fs::remove_file(AlarmKind::Low.state_dir(runtime).join("dismissed"));
                }
            } else {
                if active {
                    stop_slot(low_slot, AlarmKind::Low, runtime);
                }
                if dismissed {
                    low_slot.lock().unwrap().dismissed = false;
                    let _ = fs::remove_file(AlarmKind::Low.state_dir(runtime).join("dismissed"));
                }
            }
        }
    }
}

fn run_daemon() {
    let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let threshold: u32 = env::var("THRESHOLD")
        .ok()
        .and_then(|s| s.parse().ok())
        .unwrap_or(20);

    // Single-instance flock
    let lock_path = format!("{runtime}/hypr-powerd.lock");
    let lock_file = File::create(&lock_path).expect("failed to create lock file");
    let flock_rc = unsafe { libc::flock(lock_file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) };
    if flock_rc != 0 {
        eprintln!("hypr-powerd: already running");
        std::process::exit(0);
    }

    let sock_path = format!("{runtime}/hypr-powerd.sock");
    let _ = fs::remove_file(&sock_path);
    let listener = UnixListener::bind(&sock_path).expect("failed to bind control socket");
    listener.set_nonblocking(true).ok();

    let uevent_fd = open_uevent_socket();

    // Honor any existing dismissed markers from previous run/handoff!
    let full_dismissed = AlarmKind::Full.state_dir(&runtime).join("dismissed").exists();
    let low_dismissed = AlarmKind::Low.state_dir(&runtime).join("dismissed").exists();
    let full_slot = Arc::new(Mutex::new(AlertSlot::new(full_dismissed)));
    let low_slot = Arc::new(Mutex::new(AlertSlot::new(low_dismissed)));

    wait_for_notifications_bus();

    let mut prev_state = read_power_state();
    evaluate_alarms(&prev_state, threshold, &full_slot, &low_slot, &runtime);

    let mut ubuf = [0u8; 4096];
    let mut pfds = Vec::with_capacity(2);

    loop {
        pfds.clear();
        if let Some(ufd) = uevent_fd {
            pfds.push(libc::pollfd {
                fd: ufd,
                events: libc::POLLIN,
                revents: 0,
            });
        }
        pfds.push(libc::pollfd {
            fd: listener.as_raw_fd(),
            events: libc::POLLIN,
            revents: 0,
        });

        let ret = unsafe { libc::poll(pfds.as_mut_ptr(), pfds.len() as libc::nfds_t, 60_000) };
        if ret < 0 {
            if std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted {
                continue;
            }
            thread::sleep(Duration::from_millis(200));
            continue;
        }

        let mut power_event = ret == 0;

        for pfd in &pfds {
            if (pfd.revents & libc::POLLIN) == 0 {
                continue;
            }
            if Some(pfd.fd) == uevent_fd {
                loop {
                    let n = unsafe {
                        libc::recv(
                            pfd.fd,
                            ubuf.as_mut_ptr() as *mut libc::c_void,
                            ubuf.len(),
                            libc::MSG_DONTWAIT,
                        )
                    };
                    if n <= 0 {
                        break;
                    }
                    let slice = &ubuf[..n as usize];
                    if slice
                        .split(|&b| b == 0)
                        .any(|tok| tok == b"SUBSYSTEM=power_supply")
                    {
                        power_event = true;
                    }
                }
            } else if pfd.fd == listener.as_raw_fd() {
                while let Ok((mut stream, _)) = listener.accept() {
                    let _ = stream.set_read_timeout(Some(Duration::from_secs(1)));
                    let mut req = String::new();
                    let _ = stream.read_to_string(&mut req);
                    let parts: Vec<&str> = req.split_whitespace().collect();
                    let reply = match parts.as_slice() {
                        ["full", "test"] => {
                            full_slot.lock().unwrap().dismissed = false;
                            let _ = fs::remove_file(AlarmKind::Full.state_dir(&runtime).join("dismissed"));
                            start_slot(&full_slot, AlarmKind::Full, &runtime, true);
                            "Full-charge test alarm started.\n".to_string()
                        }
                        ["full", "stop"] => {
                            stop_slot(&full_slot, AlarmKind::Full, &runtime);
                            let st = read_power_state();
                            if st.is_plugged() && st.is_full() {
                                full_slot.lock().unwrap().dismissed = true;
                                touch_file(&AlarmKind::Full.state_dir(&runtime).join("dismissed"));
                            }
                            "Full-charge alarm stopped.\n".to_string()
                        }
                        ["full", "status"] => {
                            let s = full_slot.lock().unwrap();
                            let st = read_power_state();
                            format!(
                                "full-charge-alarm: {} (plugged={}, capacity={}%)\n",
                                if s.active { "active" } else { "idle" },
                                st.is_plugged(),
                                st.capacity.unwrap_or(0)
                            )
                        }
                        ["low", "test"] => {
                            low_slot.lock().unwrap().dismissed = false;
                            let _ = fs::remove_file(AlarmKind::Low.state_dir(&runtime).join("dismissed"));
                            start_slot(&low_slot, AlarmKind::Low, &runtime, true);
                            "Low-battery test alarm started.\n".to_string()
                        }
                        ["low", "stop"] => {
                            stop_slot(&low_slot, AlarmKind::Low, &runtime);
                            let st = read_power_state();
                            if !st.is_plugged() && st.is_low(threshold) {
                                low_slot.lock().unwrap().dismissed = true;
                                touch_file(&AlarmKind::Low.state_dir(&runtime).join("dismissed"));
                            }
                            "Low-battery alarm stopped.\n".to_string()
                        }
                        ["low", "status"] => {
                            let s = low_slot.lock().unwrap();
                            let st = read_power_state();
                            format!(
                                "low-battery-alarm: {} (plugged={}, capacity={}%, threshold={}%)\n",
                                if s.active { "active" } else { "idle" },
                                st.is_plugged(),
                                st.capacity.unwrap_or(0),
                                threshold
                            )
                        }
                        _ => "unknown command\n".to_string(),
                    };
                    let _ = stream.write_all(reply.as_bytes());
                }
            }
        }

        if power_event {
            let cur = read_power_state();
            if prev_state.has_bat && prev_state.has_ac && cur.has_bat && cur.has_ac {
                if cur.ac_online != prev_state.ac_online {
                    notify_charger(cur.ac_online, cur.capacity);
                }
            }
            evaluate_alarms(&cur, threshold, &full_slot, &low_slot, &runtime);
            prev_state = cur;
        }
    }
}

fn send_cli(target: &str, action: &str) {
    let norm = match action {
        "-test" | "--test" | "test" => "test",
        "-stop" | "--stop" | "stop" => "stop",
        "-status" | "--status" | "status" => "status",
        "-h" | "--help" | "help" => {
            println!("Usage: {} [test|stop|status]", if target == "full" { "alarm" } else { "low-alarm" });
            return;
        }
        other => {
            eprintln!("Unknown command: {other}");
            std::process::exit(1);
        }
    };
    let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let sock_path = format!("{runtime}/hypr-powerd.sock");
    match UnixStream::connect(&sock_path) {
        Ok(mut stream) => {
            let _ = stream.write_all(format!("{target} {norm}").as_bytes());
            let _ = stream.shutdown(std::net::Shutdown::Write);
            let mut out = String::new();
            let _ = stream.read_to_string(&mut out);
            print!("{out}");
        }
        Err(e) => {
            eprintln!("hypr-powerd is not running ({sock_path}): {e}");
            std::process::exit(1);
        }
    }
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let sub = args.get(1).map(String::as_str).unwrap_or("daemon");
    match sub {
        "daemon" | "watch" => run_daemon(),
        "alarm" | "full" => {
            let act = args.get(2).map(String::as_str).unwrap_or("status");
            send_cli("full", act);
        }
        "low-alarm" | "low" => {
            let act = args.get(2).map(String::as_str).unwrap_or("status");
            send_cli("low", act);
        }
        _ => {
            eprintln!("Usage: hypr-powerd [daemon|alarm <cmd>|low-alarm <cmd>]");
            std::process::exit(1);
        }
    }
}
