use std::collections::HashMap;
use std::env;
use std::ffi::CString;
use std::fs;
use std::io::{self, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::thread;
use std::time::Duration;

const EV_KEY: u16 = 0x01;
const EV_LED: u16 = 0x11;
const KEY_CAPSLOCK: u16 = 58;
const KEY_NUMLOCK: u16 = 69;
const LED_NUML: u16 = 0;
const LED_CAPSL: u16 = 1;

fn hypr_socket_path() -> Option<PathBuf> {
    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    if sig.is_empty() {
        return None;
    }
    let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let p = PathBuf::from(format!("{runtime}/hypr/{sig}/.socket.sock"));
    if p.exists() {
        return Some(p);
    }
    let p2 = PathBuf::from(format!("/tmp/hypr/{sig}/.socket.sock"));
    if p2.exists() {
        return Some(p2);
    }
    None
}

fn query_hypr_locks() -> Option<(u8, u8)> {
    let sock = hypr_socket_path()?;
    let mut stream = UnixStream::connect(sock).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_secs(1)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(1)));
    stream.write_all(b"j/devices").ok()?;
    let mut buf = String::new();
    stream.read_to_string(&mut buf).ok()?;
    let val: serde_json::Value = serde_json::from_str(&buf).ok()?;
    let kbs = val.get("keyboards")?.as_array()?;
    let kb = kbs
        .iter()
        .find(|k| k.get("main").and_then(|v| v.as_bool()).unwrap_or(false))
        .or_else(|| kbs.first())?;
    let caps = u8::from(kb.get("capsLock").and_then(|v| v.as_bool()).unwrap_or(false));
    let num = u8::from(kb.get("numLock").and_then(|v| v.as_bool()).unwrap_or(false));
    Some((caps, num))
}

fn read_sysfs_led(needle: &str) -> u8 {
    let Ok(entries) = fs::read_dir("/sys/class/leds") else {
        return 0;
    };
    for entry in entries.flatten() {
        let name = entry.file_name();
        let name_str = name.to_string_lossy();
        if name_str.contains(needle) {
            let p = entry.path().join("brightness");
            if let Ok(txt) = fs::read_to_string(p) {
                if txt.trim().parse::<u32>().unwrap_or(0) > 0 {
                    return 1;
                }
            }
        }
    }
    0
}

fn current_locks() -> (u8, u8) {
    query_hypr_locks().unwrap_or_else(|| (read_sysfs_led("capslock"), read_sysfs_led("numlock")))
}

fn find_kbd_paths() -> Vec<PathBuf> {
    let mut out = Vec::new();
    for dir in ["/dev/input/by-id", "/dev/input/by-path"] {
        if let Ok(entries) = fs::read_dir(dir) {
            for entry in entries.flatten() {
                let name = entry.file_name();
                if name.to_string_lossy().ends_with("-event-kbd") {
                    out.push(entry.path());
                }
            }
        }
        if !out.is_empty() {
            out.sort();
            return out;
        }
    }
    // Fallback: /dev/input/event*
    if let Ok(entries) = fs::read_dir("/dev/input") {
        for entry in entries.flatten() {
            let name = entry.file_name();
            if name.to_string_lossy().starts_with("event") {
                out.push(entry.path());
            }
        }
    }
    out.sort();
    out
}

fn open_nonblock_ro(path: &Path) -> Option<i32> {
    let cstr = CString::new(path.to_string_lossy().as_bytes()).ok()?;
    let fd = unsafe { libc::open(cstr.as_ptr(), libc::O_RDONLY | libc::O_NONBLOCK | libc::O_CLOEXEC) };
    if fd >= 0 {
        Some(fd)
    } else {
        None
    }
}

fn scan_devices(fds: &mut HashMap<i32, PathBuf>) {
    let paths = find_kbd_paths();
    let mut canonical_existing: HashMap<PathBuf, i32> = HashMap::new();
    for (&fd, p) in fds.iter() {
        let canon = fs::canonicalize(p).unwrap_or_else(|_| p.clone());
        canonical_existing.insert(canon, fd);
    }

    let mut desired_canons = Vec::new();
    for p in paths {
        let canon = fs::canonicalize(&p).unwrap_or_else(|_| p.clone());
        desired_canons.push(canon.clone());
        if !canonical_existing.contains_key(&canon) {
            if let Some(fd) = open_nonblock_ro(&p) {
                fds.insert(fd, p);
                canonical_existing.insert(canon, fd);
            }
        }
    }

    // Close vanished devices
    let mut to_remove = Vec::new();
    for (&fd, p) in fds.iter() {
        let canon = fs::canonicalize(p).unwrap_or_else(|_| p.clone());
        if !desired_canons.contains(&canon) {
            to_remove.push(fd);
        }
    }
    for fd in to_remove {
        fds.remove(&fd);
        unsafe { libc::close(fd) };
    }
}

fn setup_inotify_dev_input() -> Option<i32> {
    let ifd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
    if ifd < 0 {
        return None;
    }
    let dir = CString::new("/dev/input").ok()?;
    let wd = unsafe {
        libc::inotify_add_watch(
            ifd,
            dir.as_ptr(),
            libc::IN_CREATE | libc::IN_DELETE | libc::IN_ATTRIB,
        )
    };
    if wd < 0 {
        unsafe { libc::close(ifd) };
        return None;
    }
    Some(ifd)
}

fn watch() {
    // Exit automatically if parent (quickshell) dies.
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
    }

    let (mut last_caps, mut last_num) = current_locks();
    let mut fds: HashMap<i32, PathBuf> = HashMap::new();
    scan_devices(&mut fds);
    let inotify_fd = setup_inotify_dev_input();

    let ev_size = std::mem::size_of::<libc::input_event>();
    let mut raw_buf = vec![0u8; ev_size * 32];
    let mut ino_buf = [0u8; 4096];
    let stdout = io::stdout();

    loop {
        let mut pfds: Vec<libc::pollfd> = Vec::with_capacity(fds.len() + 1);
        for &fd in fds.keys() {
            pfds.push(libc::pollfd {
                fd,
                events: libc::POLLIN,
                revents: 0,
            });
        }
        if let Some(ifd) = inotify_fd {
            pfds.push(libc::pollfd {
                fd: ifd,
                events: libc::POLLIN,
                revents: 0,
            });
        }

        // If no devices and no inotify, sleep briefly and retry; otherwise block infinitely in kernel poll()!
        let timeout = if pfds.is_empty() {
            2000
        } else if fds.is_empty() {
            5000
        } else {
            -1
        };

        let ret = unsafe { libc::poll(pfds.as_mut_ptr(), pfds.len() as libc::nfds_t, timeout) };
        if ret < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            thread::sleep(Duration::from_millis(200));
            continue;
        }
        if ret == 0 {
            scan_devices(&mut fds);
            continue;
        }

        let mut need_rescan = false;
        let mut saw_lock_key = false;
        let mut saw_led_event = false;
        let mut dead_fds = Vec::new();

        for pfd in &pfds {
            if pfd.revents == 0 {
                continue;
            }
            if Some(pfd.fd) == inotify_fd {
                loop {
                    let n = unsafe {
                        libc::read(pfd.fd, ino_buf.as_mut_ptr() as *mut libc::c_void, ino_buf.len())
                    };
                    if n <= 0 {
                        break;
                    }
                }
                need_rescan = true;
                continue;
            }

            if (pfd.revents & (libc::POLLERR | libc::POLLHUP | libc::POLLNVAL)) != 0 {
                dead_fds.push(pfd.fd);
                need_rescan = true;
                continue;
            }

            if (pfd.revents & libc::POLLIN) != 0 {
                loop {
                    let n = unsafe {
                        libc::read(
                            pfd.fd,
                            raw_buf.as_mut_ptr() as *mut libc::c_void,
                            raw_buf.len(),
                        )
                    };
                    if n < 0 {
                        let e = io::Error::last_os_error();
                        if e.kind() == io::ErrorKind::WouldBlock {
                            break;
                        }
                        dead_fds.push(pfd.fd);
                        need_rescan = true;
                        break;
                    }
                    if n == 0 {
                        dead_fds.push(pfd.fd);
                        need_rescan = true;
                        break;
                    }
                    let count = (n as usize) / ev_size;
                    for i in 0..count {
                        let ev = unsafe {
                            std::ptr::read_unaligned(
                                raw_buf.as_ptr().add(i * ev_size) as *const libc::input_event
                            )
                        };
                        if ev.type_ == EV_KEY
                            && ev.value != 0
                            && (ev.code == KEY_CAPSLOCK || ev.code == KEY_NUMLOCK)
                        {
                            saw_lock_key = true;
                        } else if ev.type_ == EV_LED
                            && (ev.code == LED_CAPSL || ev.code == LED_NUML)
                        {
                            saw_led_event = true;
                        }
                    }
                }
            }
        }

        for fd in dead_fds {
            fds.remove(&fd);
            unsafe { libc::close(fd) };
        }
        if need_rescan {
            thread::sleep(Duration::from_millis(150));
            scan_devices(&mut fds);
        }

        if saw_lock_key || saw_led_event {
            if saw_lock_key && !saw_led_event {
                thread::sleep(Duration::from_millis(15));
            }
            let (caps, num) = current_locks();
            let mut lock = stdout.lock();
            let mut flushed = false;
            if caps != last_caps {
                last_caps = caps;
                let _ = writeln!(lock, "capslock {caps}");
                flushed = true;
            }
            if num != last_num {
                last_num = num;
                let _ = writeln!(lock, "numlock {num}");
                flushed = true;
            }
            if flushed {
                if lock.flush().is_err() {
                    break;
                }
            }
        }
    }
}

fn main() {
    let action = env::args().nth(1).unwrap_or_else(|| "get".to_string());
    match action.as_str() {
        "get" => {
            let (caps, num) = current_locks();
            println!("{caps} {num}");
        }
        "watch" => watch(),
        _ => {
            eprintln!("Usage: evhos-kblocks [get|watch]");
            std::process::exit(1);
        }
    }
}
