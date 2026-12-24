use dbus::arg::OwnedFd;
use dbus::channel::{BusType, Channel};
use dbus::message::{Message, MessageType};
use std::collections::HashMap;
use std::env;
use std::io::{self, Write};
use std::path::Path;
use std::time::{Duration, Instant};

const NAME: &str = "org.freedesktop.ScreenSaver";
const INTERFACE: &str = "org.freedesktop.ScreenSaver";
const PATHS: [&str; 2] = ["/org/freedesktop/ScreenSaver", "/ScreenSaver"];
const ACTIVITY_HOLD: Duration = Duration::from_secs(60);
const LOCK_WAIT: Duration = Duration::from_secs(4);
const RETRY_DELAY: Duration = Duration::from_secs(10);

const ALLOW_REPLACEMENT: u32 = 1;
const REPLACE_EXISTING: u32 = 2;
const PRIMARY_OWNER: u32 = 1;
const IN_QUEUE: u32 = 2;

const INTROSPECTION: &str = r#"<!DOCTYPE node PUBLIC "-//freedesktop//DTD D-BUS Object Introspection 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd">
<node>
  <interface name="org.freedesktop.ScreenSaver">
    <method name="Inhibit">
      <arg name="application_name" type="s" direction="in"/>
      <arg name="reason_for_inhibit" type="s" direction="in"/>
      <arg name="cookie" type="u" direction="out"/>
    </method>
    <method name="UnInhibit">
      <arg name="cookie" type="u" direction="in"/>
    </method>
    <method name="SimulateUserActivity"/>
    <method name="GetActive">
      <arg type="b" direction="out"/>
    </method>
  </interface>
  <interface name="org.freedesktop.DBus.Introspectable">
    <method name="Introspect">
      <arg type="s" direction="out"/>
    </method>
  </interface>
  <interface name="org.freedesktop.DBus.Peer">
    <method name="Ping"/>
  </interface>
</node>
"#;

struct ScreenSaver {
    chan: Channel,
    cookies: HashMap<u32, String>,
    next_cookie: u32,
    activity_until: Option<Instant>,
    published: Option<bool>,
    owner: bool,
}

impl ScreenSaver {
    fn new(chan: Channel, owner: bool) -> Self {
        Self {
            chan,
            cookies: HashMap::new(),
            next_cookie: 1,
            activity_until: None,
            published: None,
            owner,
        }
    }

    fn inhibited(&self) -> bool {
        if !self.owner {
            return false;
        }
        if !self.cookies.is_empty() {
            return true;
        }
        if let Some(until) = self.activity_until {
            if Instant::now() < until {
                return true;
            }
        }
        false
    }

    fn publish(&mut self) {
        let state = self.inhibited();
        if self.published != Some(state) {
            self.published = Some(state);
            let mut out = io::stdout().lock();
            let _ = writeln!(out, "{}", if state { "inhibit 1" } else { "inhibit 0" });
            let _ = out.flush();
        }
    }

    fn timeout_ms(&mut self) -> Option<i32> {
        let until = self.activity_until?;
        let now = Instant::now();
        if now >= until {
            self.activity_until = None;
            return Some(0);
        }
        let ms = (until - now).as_millis().min(i32::MAX as u128) as i32;
        Some(ms.max(1))
    }

    fn new_cookie(&mut self) -> u32 {
        while self.next_cookie == 0 || self.cookies.contains_key(&self.next_cookie) {
            self.next_cookie = self.next_cookie.wrapping_add(1);
        }
        let c = self.next_cookie;
        self.next_cookie = self.next_cookie.wrapping_add(1);
        c
    }

    fn send_reply(&self, reply: Message) {
        let _ = self.chan.send(reply);
    }

    fn handle_call(&mut self, msg: &Message) {
        let path = msg.path().map(|p| p.to_string()).unwrap_or_default();
        let iface = msg.interface().map(|i| i.to_string());
        let member = msg.member().map(|m| m.to_string()).unwrap_or_default();
        let no_reply = msg.get_no_reply();

        if iface.as_deref() == Some("org.freedesktop.DBus.Peer") && member == "Ping" {
            if !no_reply {
                self.send_reply(msg.method_return());
            }
            return;
        }
        if !PATHS.contains(&path.as_str()) {
            if !no_reply {
                let err = msg.error(
                    &"org.freedesktop.DBus.Error.UnknownObject".into(),
                    &std::ffi::CString::new(format!("No object at {path}")).unwrap(),
                );
                self.send_reply(err);
            }
            return;
        }
        if iface.as_deref() == Some("org.freedesktop.DBus.Introspectable") && member == "Introspect"
        {
            if !no_reply {
                self.send_reply(msg.method_return().append1(INTROSPECTION));
            }
            return;
        }
        if iface.is_some() && iface.as_deref() != Some(INTERFACE) {
            if !no_reply {
                let err = msg.error(
                    &"org.freedesktop.DBus.Error.UnknownInterface".into(),
                    &std::ffi::CString::new(format!(
                        "Unknown interface {}",
                        iface.as_deref().unwrap_or("")
                    ))
                    .unwrap(),
                );
                self.send_reply(err);
            }
            return;
        }

        match member.as_str() {
            "Inhibit" => {
                let args: (Option<String>, Option<String>) = msg.get2();
                if args.0.is_none() || args.1.is_none() {
                    if !no_reply {
                        let err = msg.error(
                            &"org.freedesktop.DBus.Error.InvalidArgs".into(),
                            &std::ffi::CString::new("Wrong arguments for Inhibit").unwrap(),
                        );
                        self.send_reply(err);
                    }
                    return;
                }
                let cookie = self.new_cookie();
                let sender = msg.sender().map(|s| s.to_string()).unwrap_or_default();
                self.cookies.insert(cookie, sender);
                if !no_reply {
                    self.send_reply(msg.method_return().append1(cookie));
                }
            }
            "UnInhibit" => {
                if let Some(cookie) = msg.get1::<u32>() {
                    self.cookies.remove(&cookie);
                    if !no_reply {
                        self.send_reply(msg.method_return());
                    }
                } else if !no_reply {
                    let err = msg.error(
                        &"org.freedesktop.DBus.Error.InvalidArgs".into(),
                        &std::ffi::CString::new("Wrong arguments for UnInhibit").unwrap(),
                    );
                    self.send_reply(err);
                }
            }
            "SimulateUserActivity" => {
                self.activity_until = Some(Instant::now() + ACTIVITY_HOLD);
                if !no_reply {
                    self.send_reply(msg.method_return());
                }
            }
            "GetActive" => {
                if !no_reply {
                    self.send_reply(msg.method_return().append1(false));
                }
            }
            _ => {
                if !no_reply {
                    let err = msg.error(
                        &"org.freedesktop.DBus.Error.UnknownMethod".into(),
                        &std::ffi::CString::new(format!("Unknown method {member}")).unwrap(),
                    );
                    self.send_reply(err);
                }
            }
        }
    }

    fn handle_signal(&mut self, msg: &Message) {
        if msg.sender().as_deref() != Some("org.freedesktop.DBus") {
            return;
        }
        let member = msg.member().map(|m| m.to_string()).unwrap_or_default();
        match member.as_str() {
            "NameOwnerChanged" => {
                let (name, _old, new): (Option<String>, Option<String>, Option<String>) =
                    msg.get3();
                if let (Some(n), Some(new_owner)) = (name, new) {
                    if n.starts_with(':') && new_owner.is_empty() {
                        self.cookies.retain(|_, owner| owner != &n);
                    }
                }
            }
            "NameAcquired" => {
                if msg.get1::<String>().as_deref() == Some(NAME) {
                    self.owner = true;
                }
            }
            "NameLost" => {
                if msg.get1::<String>().as_deref() == Some(NAME) {
                    self.owner = false;
                    self.cookies.clear();
                    self.activity_until = None;
                }
            }
            _ => {}
        }
    }

    fn pump(&mut self) {
        let _ = self.chan.read_write(Some(Duration::from_millis(0)));
        while let Some(msg) = self.chan.pop_message() {
            match msg.msg_type() {
                MessageType::MethodCall => self.handle_call(&msg),
                MessageType::Signal => self.handle_signal(&msg),
                _ => {}
            }
            self.publish();
        }
        self.chan.flush();
        self.publish();
    }
}

struct SleepLock {
    marker: String,
    enabled: bool,
    chan: Option<Channel>,
    inhibitor: Option<OwnedFd>,
    release_at: Option<Instant>,
    retry_at: Option<Instant>,
}

impl SleepLock {
    fn new(marker: String) -> Self {
        Self {
            marker,
            enabled: false,
            chan: None,
            inhibitor: None,
            release_at: None,
            retry_at: None,
        }
    }

    fn set_enabled(&mut self, enabled: bool) {
        if enabled == self.enabled {
            return;
        }
        self.enabled = enabled;
        if enabled {
            self.connect();
        } else {
            self.disconnect();
        }
    }

    fn take_inhibitor(chan: &Channel) -> Option<OwnedFd> {
        let msg = Message::new_method_call(
            "org.freedesktop.login1",
            "/org/freedesktop/login1",
            "org.freedesktop.login1.Manager",
            "Inhibit",
        )
        .ok()?
        .append3("sleep", "EvhOS", "Lock the screen before sleep")
        .append1("delay");
        let reply = chan
            .send_with_reply_and_block(msg, Duration::from_secs(3))
            .ok()?;
        reply.get1::<OwnedFd>()
    }

    fn connect(&mut self) {
        self.retry_at = None;
        let Ok(mut chan) = Channel::get_private(BusType::System) else {
            self.retry_at = Some(Instant::now() + RETRY_DELAY);
            return;
        };
        chan.set_watch_enabled(true);
        let add_match = Message::new_method_call(
            "org.freedesktop.DBus",
            "/org/freedesktop/DBus",
            "org.freedesktop.DBus",
            "AddMatch",
        )
        .unwrap()
        .append1(
            "type='signal',interface='org.freedesktop.login1.Manager',member='PrepareForSleep',path='/org/freedesktop/login1'",
        );
        if chan
            .send_with_reply_and_block(add_match, Duration::from_secs(3))
            .is_err()
        {
            self.retry_at = Some(Instant::now() + RETRY_DELAY);
            return;
        }
        self.inhibitor = Self::take_inhibitor(&chan);
        self.chan = Some(chan);
    }

    fn disconnect(&mut self) {
        self.release_at = None;
        self.retry_at = None;
        self.inhibitor = None;
        self.chan = None;
    }

    fn fd(&self) -> Option<i32> {
        self.chan.as_ref().map(|c| c.watch().fd)
    }

    fn pump(&mut self) {
        let mut failed = false;
        let mut saw_sleep = false;
        let mut saw_wake = false;

        if let Some(chan) = self.chan.as_ref() {
            if chan.read_write(Some(Duration::from_millis(0))).is_err() {
                failed = true;
            } else {
                while let Some(msg) = chan.pop_message() {
                    if msg.msg_type() == MessageType::Signal
                        && msg.member().as_deref() == Some("PrepareForSleep")
                    {
                        if let Some(going_to_sleep) = msg.get1::<bool>() {
                            if going_to_sleep {
                                saw_sleep = true;
                            } else {
                                saw_wake = true;
                            }
                        }
                    }
                }
            }
        }

        if failed {
            self.disconnect();
            if self.enabled {
                self.retry_at = Some(Instant::now() + RETRY_DELAY);
            }
            return;
        }

        if saw_sleep {
            let mut out = io::stdout().lock();
            let _ = writeln!(out, "sleep");
            let _ = out.flush();
            self.release_at = Some(Instant::now() + LOCK_WAIT);
        }
        if saw_wake {
            let mut out = io::stdout().lock();
            let _ = writeln!(out, "wake");
            let _ = out.flush();
            if self.inhibitor.is_none() {
                self.release_at = None;
                if let Some(chan) = self.chan.as_ref() {
                    self.inhibitor = Self::take_inhibitor(chan);
                }
            }
        }
    }

    fn timeout_ms(&self) -> Option<i32> {
        if self.release_at.is_some() {
            return Some(50);
        }
        if let Some(retry) = self.retry_at {
            let now = Instant::now();
            if now >= retry {
                return Some(0);
            }
            return Some((retry - now).as_millis().min(i32::MAX as u128) as i32);
        }
        None
    }

    fn tick(&mut self) {
        let now = Instant::now();
        if let Some(rel) = self.release_at {
            if now >= rel || Path::new(&self.marker).exists() {
                self.release_at = None;
                self.inhibitor = None;
            }
        }
        if let Some(retry) = self.retry_at {
            if now >= retry && self.enabled {
                self.connect();
            }
        }
    }
}

fn main() {
    let Some(marker) = env::args().nth(1) else {
        eprintln!("usage: evhos-idled <lock-marker-file>");
        std::process::exit(2);
    };

    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
    }

    let mut session = match Channel::get_private(BusType::Session) {
        Ok(c) => c,
        Err(e) => {
            eprintln!("evhos-idled: failed to connect session bus: {e}");
            std::process::exit(1);
        }
    };
    session.set_watch_enabled(true);

    let add_match = Message::new_method_call(
        "org.freedesktop.DBus",
        "/org/freedesktop/DBus",
        "org.freedesktop.DBus",
        "AddMatch",
    )
    .unwrap()
    .append1(
        "type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',path='/org/freedesktop/DBus'",
    );
    let _ = session.send_with_reply_and_block(add_match, Duration::from_secs(3));

    let req = Message::new_method_call(
        "org.freedesktop.DBus",
        "/org/freedesktop/DBus",
        "org.freedesktop.DBus",
        "RequestName",
    )
    .unwrap()
    .append2(NAME, ALLOW_REPLACEMENT | REPLACE_EXISTING);
    let reply = match session.send_with_reply_and_block(req, Duration::from_secs(3)) {
        Ok(r) => r,
        Err(e) => {
            eprintln!("evhos-idled: RequestName failed: {e}");
            std::process::exit(1);
        }
    };
    let code = reply.get1::<u32>().unwrap_or(0);
    if code != PRIMARY_OWNER && code != IN_QUEUE {
        eprintln!("evhos-idled: RequestName returned {code}");
        std::process::exit(1);
    }

    let mut service = ScreenSaver::new(session, code == PRIMARY_OWNER);
    let mut sleeper = SleepLock::new(marker);
    let mut stdin_buf: Vec<u8> = Vec::with_capacity(256);
    let mut read_tmp = [0u8; 1024];

    service.publish();
    service.pump();

    loop {
        let mut pfds = Vec::with_capacity(3);
        let sess_fd = service.chan.watch().fd;
        pfds.push(libc::pollfd {
            fd: 0,
            events: libc::POLLIN,
            revents: 0,
        });
        pfds.push(libc::pollfd {
            fd: sess_fd,
            events: libc::POLLIN,
            revents: 0,
        });
        let sys_fd = sleeper.fd();
        if let Some(sfd) = sys_fd {
            pfds.push(libc::pollfd {
                fd: sfd,
                events: libc::POLLIN,
                revents: 0,
            });
        }

        let t1 = service.timeout_ms();
        let t2 = sleeper.timeout_ms();
        let timeout = match (t1, t2) {
            (Some(a), Some(b)) => a.min(b),
            (Some(a), None) => a,
            (None, Some(b)) => b,
            (None, None) => -1,
        };

        let rc = unsafe { libc::poll(pfds.as_mut_ptr(), pfds.len() as libc::nfds_t, timeout) };
        if rc < 0 {
            if io::Error::last_os_error().kind() == io::ErrorKind::Interrupted {
                continue;
            }
            break;
        }

        for pfd in &pfds {
            if pfd.revents == 0 {
                continue;
            }
            if pfd.fd == 0 {
                let n = unsafe {
                    libc::read(
                        0,
                        read_tmp.as_mut_ptr() as *mut libc::c_void,
                        read_tmp.len(),
                    )
                };
                if n <= 0 {
                    std::process::exit(0);
                }
                stdin_buf.extend_from_slice(&read_tmp[..n as usize]);
                while let Some(pos) = stdin_buf.iter().position(|&b| b == b'\n') {
                    let line: Vec<u8> = stdin_buf.drain(..=pos).collect();
                    let cmd = String::from_utf8_lossy(&line).trim().to_string();
                    match cmd.as_str() {
                        "sleep-lock on" => sleeper.set_enabled(true),
                        "sleep-lock off" => sleeper.set_enabled(false),
                        _ => {}
                    }
                }
            } else if pfd.fd == sess_fd {
                service.pump();
            } else if Some(pfd.fd) == sys_fd {
                sleeper.pump();
            }
        }

        service.publish();
        sleeper.tick();
    }
}
