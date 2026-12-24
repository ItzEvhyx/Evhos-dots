use futures_lite::StreamExt;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{collections::HashMap, error::Error, time::Duration};
use tokio::{
    io::{self, AsyncBufReadExt, AsyncWriteExt, BufReader},
    sync::{Mutex, mpsc, oneshot},
    time::{Instant, timeout},
};
use zbus::{
    Connection, MatchRule, MessageStream, Proxy,
    fdo::{ManagedObjects, ObjectManagerProxy},
    message::Type,
    zvariant::{ObjectPath, OwnedValue},
};

const ADAPTER: &str = "org.bluez.Adapter1";
const DEVICE: &str = "org.bluez.Device1";
const BEARER_BREDR: &str = "org.bluez.Bearer.BREDR1";
const BEARER_LE: &str = "org.bluez.Bearer.LE1";
const AUDIO_SINK_UUID: &str = "0000110b-0000-1000-8000-00805f9b34fb";
const AGENT: &str = "/org/evhos/BluetoothAgent";
type Properties = HashMap<String, OwnedValue>;
type Result<T> = std::result::Result<T, Box<dyn Error + Send + Sync>>;

#[derive(Clone, Serialize)]
struct Device {
    path: String,
    name: String,
    address: String,
    kind: &'static str,
    connected: bool,
    paired: bool,
    bonded: bool,
    rssi: Option<i16>,
    battery: Option<u8>,
}

#[derive(Default, Serialize)]
struct Snapshot {
    adapter: Option<String>,
    powered: bool,
    scanning: bool,
    devices: Vec<Device>,
}

fn property<'a, T>(props: &'a Properties, key: &str) -> Option<T>
where
    T: TryFrom<&'a OwnedValue>,
{
    props.get(key).and_then(|value| T::try_from(value).ok())
}

fn device_kind(name: &str, icon: &str, class: u32) -> &'static str {
    let name = name.to_ascii_lowercase();
    if [
        "airpod",
        "earbud",
        "galaxy buds",
        "pixel buds",
        "freebuds",
        "wf-",
    ]
    .iter()
    .any(|part| name.contains(part))
    {
        return "earbuds";
    }
    match icon {
        "audio-headphones" | "audio-headset" => "headphones",
        "audio-speakers" | "audio-speaker" => "speaker",
        "input-keyboard" => "keyboard",
        "input-mouse" => "mouse",
        "phone" => "phone",
        _ => match ((class >> 8) & 0x1f, (class >> 2) & 0x3f) {
            (4, 1 | 2 | 6) => "headphones",
            (4, 5 | 7 | 8 | 9 | 10) => "speaker",
            (2, _) => "phone",
            (5, minor) if minor & 0x10 != 0 => "keyboard",
            (5, minor) if minor & 0x20 != 0 => "mouse",
            _ if name.contains("headphone")
                || name.contains("headset")
                || name.starts_with("wh-") =>
            {
                "headphones"
            }
            _ if name.contains("speaker") || name.contains("jbl flip") => "speaker",
            _ => "bluetooth",
        },
    }
}

fn read_snapshot(objects: &ManagedObjects, active_scan: Option<&str>) -> Snapshot {
    let adapter = objects
        .iter()
        .filter_map(|(path, interfaces)| {
            interfaces.get(ADAPTER).map(|props| {
                (
                    path.as_str(),
                    property::<bool>(props, "Powered").unwrap_or(false),
                    property::<bool>(props, "Discovering").unwrap_or(false),
                )
            })
        })
        .min_by_key(|(path, powered, _)| (Some(*path) != active_scan, !powered, *path));
    let Some((adapter, powered, discovering)) = adapter else {
        return Snapshot::default();
    };

    let mut devices = Vec::new();
    for (path, interfaces) in objects {
        let Some(props) = interfaces.get(DEVICE) else {
            continue;
        };
        if property::<&ObjectPath<'_>>(props, "Adapter").map(|id| id.as_str()) != Some(adapter) {
            continue;
        }
        let address = property::<&str>(props, "Address").unwrap_or("");
        let name = property::<&str>(props, "Alias")
            .filter(|name| !name.is_empty())
            .unwrap_or(address);
        devices.push(Device {
            path: path.to_string(),
            name: name.to_owned(),
            address: address.to_owned(),
            kind: device_kind(
                name,
                property(props, "Icon").unwrap_or(""),
                property(props, "Class").unwrap_or(0),
            ),
            connected: property(props, "Connected").unwrap_or(false),
            paired: property(props, "Paired").unwrap_or(false),
            bonded: property(props, "Bonded").unwrap_or(false),
            rssi: property(props, "RSSI"),
            battery: interfaces.get("org.bluez.Battery1").and_then(|battery| {
                property::<u8>(battery, "Percentage").filter(|level| *level <= 100)
            }),
        });
    }
    devices.sort_by(|a, b| {
        (b.connected, b.paired, b.rssi)
            .cmp(&(a.connected, a.paired, a.rssi))
            .then_with(|| a.name.cmp(&b.name))
            .then_with(|| a.path.cmp(&b.path))
    });
    Snapshot {
        adapter: Some(adapter.to_owned()),
        powered,
        scanning: active_scan == Some(adapter) && discovering,
        devices,
    }
}

#[derive(Clone)]
struct Agent {
    event: mpsc::UnboundedSender<Value>,
    pending: std::sync::Arc<Mutex<Option<oneshot::Sender<Option<String>>>>>,
}

#[derive(Debug, zbus::DBusError)]
#[zbus(prefix = "org.bluez.Error")]
enum AgentError {
    Rejected(String),
    Canceled(String),
}

impl Agent {
    async fn ask(
        &self,
        device: ObjectPath<'_>,
        question: &str,
        code: Option<String>,
    ) -> std::result::Result<String, AgentError> {
        let (answer, waiting) = oneshot::channel();
        {
            let mut pending = self.pending.lock().await;
            if pending.is_some() {
                return Err(AgentError::Rejected("Another prompt is open".into()));
            }
            *pending = Some(answer);
        }
        let _ = self
            .event
            .send(json!({"event":"prompt","path":device.as_str(),"question":question,"code":code}));
        let reply = timeout(Duration::from_secs(55), waiting).await;
        self.pending.lock().await.take();
        let _ = self.event.send(json!({"event":"prompt_closed"}));
        match reply {
            Ok(Ok(Some(value))) => Ok(value),
            Ok(Ok(None)) => Err(AgentError::Rejected("Pairing was declined".into())),
            _ => Err(AgentError::Canceled(
                "The prompt was canceled or expired".into(),
            )),
        }
    }
}

#[zbus::interface(name = "org.bluez.Agent1")]
impl Agent {
    async fn release(&self) {
        self.cancel().await;
    }
    async fn cancel(&self) {
        if let Some(answer) = self.pending.lock().await.take() {
            let _ = answer.send(None);
        }
        let _ = self.event.send(json!({"event":"prompt_closed"}));
    }
    async fn request_pin_code(
        &self,
        device: ObjectPath<'_>,
    ) -> std::result::Result<String, AgentError> {
        let pin = self.ask(device, "pin", None).await?;
        if pin.is_empty() || pin.len() > 16 {
            return Err(AgentError::Rejected(
                "Enter a PIN of up to 16 characters".into(),
            ));
        }
        Ok(pin)
    }
    async fn request_passkey(
        &self,
        device: ObjectPath<'_>,
    ) -> std::result::Result<u32, AgentError> {
        self.ask(device, "passkey", None)
            .await?
            .parse::<u32>()
            .ok()
            .filter(|value| *value <= 999_999)
            .ok_or_else(|| AgentError::Rejected("Enter a numeric passkey".into()))
    }
    async fn request_confirmation(
        &self,
        device: ObjectPath<'_>,
        passkey: u32,
    ) -> std::result::Result<(), AgentError> {
        self.ask(device, "confirm", Some(format!("{passkey:06}")))
            .await
            .map(|_| ())
    }
    async fn request_authorization(
        &self,
        device: ObjectPath<'_>,
    ) -> std::result::Result<(), AgentError> {
        self.ask(device, "authorize", None).await.map(|_| ())
    }
    async fn authorize_service(
        &self,
        device: ObjectPath<'_>,
        _uuid: &str,
    ) -> std::result::Result<(), AgentError> {
        self.ask(device, "authorize", None).await.map(|_| ())
    }
    async fn display_pin_code(&self, device: ObjectPath<'_>, pin: &str) {
        let _ = self
            .event
            .send(json!({"event":"prompt","path":device.as_str(),"question":"display","code":pin}));
    }
    async fn display_passkey(&self, device: ObjectPath<'_>, passkey: u32, _entered: u16) {
        self.display_pin_code(device, &format!("{passkey:06}"))
            .await;
    }
}

#[derive(Deserialize)]
struct Command {
    action: String,
    path: Option<String>,
    accept: Option<bool>,
    value: Option<String>,
}

async fn scan(
    connection: &Connection,
    state: &Snapshot,
    scan_path: &mut Option<String>,
) -> Result<()> {
    if state.scanning {
        return Ok(());
    }
    let path = state
        .adapter
        .as_deref()
        .ok_or("No Bluetooth adapter is available")?;
    let adapter = Proxy::new(connection, "org.bluez", path, ADAPTER).await?;
    let was_powered = state.powered;
    if !was_powered {
        adapter.set_property("Powered", true).await?;
    }
    let _ = adapter.set_property("Pairable", true).await;
    match adapter.call::<_, _, ()>("StartDiscovery", &()).await {
        Ok(()) => {}
        Err(zbus::Error::MethodError(name, _, _))
            if name.as_str() == "org.bluez.Error.InProgress" => {}
        Err(zbus::Error::MethodError(name, _, _))
            if !was_powered && name.as_str() == "org.bluez.Error.NotReady" =>
        {
            tokio::time::sleep(Duration::from_millis(350)).await;
            adapter.call::<_, _, ()>("StartDiscovery", &()).await?;
        }
        Err(error) => return Err(error.into()),
    }
    *scan_path = Some(path.to_owned());
    Ok(())
}

async fn toggle_power(
    connection: &Connection,
    state: &Snapshot,
    scan_path: &mut Option<String>,
) -> Result<()> {
    let path = state
        .adapter
        .as_deref()
        .ok_or("No Bluetooth adapter is available")?;
    let target = !state.powered;
    if !target {
        let _ = stop(connection, scan_path).await;
    }
    let adapter = Proxy::new(connection, "org.bluez", path, ADAPTER).await?;
    adapter.set_property("Powered", target).await?;
    Ok(())
}

async fn forget_device(
    connection: &Connection,
    adapter_path: &str,
    device_path: &str,
) -> Result<()> {
    let adapter = Proxy::new(connection, "org.bluez", adapter_path, ADAPTER).await?;
    adapter
        .call::<_, _, ()>("RemoveDevice", &(ObjectPath::try_from(device_path)?,))
        .await?;
    Ok(())
}

fn is_key_error(msg: &str) -> bool {
    msg.contains("br-connection-key-missing")
        || msg.contains("AuthenticationFailed")
        || msg.contains("Authentication Failed")
        || msg.contains("AuthenticationRejected")
        || msg.contains("Permission denied")
}

fn format_connect_error(err: &dyn Error, was_paired: bool) -> String {
    let msg = err.to_string();
    if is_key_error(&msg) {
        if was_paired {
            "Key mismatch — click Forget device, put it in pairing mode, and re-pair".into()
        } else {
            "Key missing — put device in pairing mode and try again".into()
        }
    } else {
        msg
    }
}

async fn has_audio_sink_uuid(remote: &Proxy<'_>) -> bool {
    remote
        .get_property::<Vec<String>>("UUIDs")
        .await
        .map(|uuids| {
            uuids
                .iter()
                .any(|uuid| uuid.eq_ignore_ascii_case(AUDIO_SINK_UUID))
        })
        .unwrap_or(false)
}

async fn bearer_flag(connection: &Connection, path: &str, iface: &str, prop: &str) -> bool {
    let Ok(proxy) = Proxy::new(connection, "org.bluez", path, iface).await else {
        return false;
    };
    proxy.get_property::<bool>(prop).await.unwrap_or(false)
}

async fn stop(connection: &Connection, scan_path: &mut Option<String>) -> Result<()> {
    if let Some(path) = scan_path.as_deref() {
        let adapter = Proxy::new(connection, "org.bluez", path, ADAPTER).await?;
        match adapter.call::<_, _, ()>("StopDiscovery", &()).await {
            Ok(()) => (),
            Err(zbus::Error::MethodError(name, _, _))
                if matches!(
                    name.as_str(),
                    "org.bluez.Error.NotReady"
                        | "org.bluez.Error.Failed"
                        | "org.freedesktop.DBus.Error.UnknownObject"
                ) =>
            {
                ()
            }
            Err(error) => return Err(error.into()),
        }
        *scan_path = None;
    }
    Ok(())
}

async fn connection_action(
    connection: &Connection,
    adapter_path: String,
    device: Device,
    disconnect: bool,
) -> Result<()> {
    let remote = Proxy::new(connection, "org.bluez", device.path.as_str(), DEVICE).await?;
    if disconnect {
        remote.call::<_, _, ()>("Disconnect", &()).await?;
        return Ok(());
    }

    let adapter = Proxy::new(connection, "org.bluez", adapter_path.as_str(), ADAPTER).await?;
    if !adapter.get_property::<bool>("Powered").await.unwrap_or(false) {
        adapter.set_property("Powered", true).await?;
    }

    // Trust device first so reconnects and profile requests are permitted.
    let _ = remote.set_property("Trusted", true).await;

    let was_paired = remote
        .get_property::<bool>("Paired")
        .await
        .unwrap_or(device.paired);
    let was_bonded = remote
        .get_property::<bool>("Bonded")
        .await
        .unwrap_or(device.bonded);

    if !was_paired || !was_bonded {
        // Enable Pairable so BlueZ creates a persistent bond (Bonded=true)
        // instead of dropping link keys or failing with br-connection-key-missing.
        let _ = adapter.set_property("Pairable", true).await;
        match remote.call::<_, _, ()>("Pair", &()).await {
            Ok(()) => {}
            Err(zbus::Error::MethodError(name, _, _))
                if name.as_str() == "org.bluez.Error.AlreadyExists" => {}
            Err(error) => {
                return Err(format_connect_error(&error, was_paired).into());
            }
        }
        let _ = remote.set_property("Trusted", true).await;
    }

    let bredr_paired = bearer_flag(connection, &device.path, BEARER_BREDR, "Paired").await;
    let bredr_conn = bearer_flag(connection, &device.path, BEARER_BREDR, "Connected").await;
    let le_conn = bearer_flag(connection, &device.path, BEARER_LE, "Connected").await;

    // If a dual-mode Classic device is stuck in LE-only mode, disconnect LE first so
    // BlueZ does not treat the device as already connected and skip BR/EDR audio.
    if bredr_paired && !bredr_conn && le_conn {
        if let Ok(le) = Proxy::new(connection, "org.bluez", device.path.as_str(), BEARER_LE).await
        {
            if le.call::<_, _, ()>("Disconnect", &()).await.is_err() {
                let _ = remote.call::<_, _, ()>("Disconnect", &()).await;
            }
        } else {
            let _ = remote.call::<_, _, ()>("Disconnect", &()).await;
        }
        tokio::time::sleep(Duration::from_millis(500)).await;
    }

    let is_audio = has_audio_sink_uuid(&remote).await;

    if !remote.get_property::<bool>("Connected").await.unwrap_or(false) {
        if let Err(error) = remote.call::<_, _, ()>("Connect", &()).await {
            if is_key_error(&error.to_string()) {
                return Err(format_connect_error(&error, was_paired).into());
            }
            if bredr_paired && is_audio {
                if let Err(prof_err) = remote
                    .call::<_, _, ()>("ConnectProfile", &(AUDIO_SINK_UUID,))
                    .await
                {
                    return Err(format_connect_error(&prof_err, was_paired).into());
                }
            } else {
                return Err(error.into());
            }
        }
    }

    // Guard against dual-mode devices where Connect only brought up LE instead of BR/EDR audio.
    if bredr_paired && is_audio {
        tokio::time::sleep(Duration::from_millis(600)).await;
        let bredr_conn = bearer_flag(connection, &device.path, BEARER_BREDR, "Connected").await;
        let le_conn = bearer_flag(connection, &device.path, BEARER_LE, "Connected").await;
        if !bredr_conn && le_conn {
            if let Err(prof_err) = remote
                .call::<_, _, ()>("ConnectProfile", &(AUDIO_SINK_UUID,))
                .await
            {
                if let Ok(le) =
                    Proxy::new(connection, "org.bluez", device.path.as_str(), BEARER_LE).await
                {
                    let _ = le.call::<_, _, ()>("Disconnect", &()).await;
                }
                return Err(format_connect_error(&prof_err, was_paired).into());
            }
        }
    }

    Ok(())
}

async fn send(out: &mut io::Stdout, data: &Value) -> Result<()> {
    out.write_all(format!("{data}\n").as_bytes()).await?;
    out.flush().await?;
    Ok(())
}

#[tokio::main(flavor = "current_thread")]
async fn main() -> Result<()> {
    let connection = Connection::system().await?;
    let manager = ObjectManagerProxy::builder(&connection)
        .destination("org.bluez")?
        .path("/")?
        .build()
        .await?;
    let filter = MatchRule::builder()
        .msg_type(Type::Signal)
        .sender("org.bluez")?
        .build();
    let mut signals = MessageStream::for_match_rule(filter, &connection, Some(128)).await?;
    let mut out = io::stdout();
    let mut input = BufReader::new(io::stdin()).lines();
    let (events, mut receiver) = mpsc::unbounded_channel();
    let agent = Agent {
        event: events.clone(),
        pending: Default::default(),
    };
    let mut agent_registered = false;
    let mut busy = false;
    let mut scan_path = None;
    let mut last_frame = Value::Null;
    let mut refresh = Instant::now();
    let mut state = Snapshot::default();
    let mut readings = HashMap::new();

    loop {
        tokio::select! {
            line = input.next_line() => {
                let Some(line) = line? else { break };
                let command: Command = match serde_json::from_str(&line) {
                    Ok(command) => command,
                    Err(error) => {
                        send(&mut out, &json!({"event":"error","message":error.to_string()})).await?;
                        continue;
                    }
                };
                let result = match command.action.as_str() {
                    "scan" => scan(&connection, &state, &mut scan_path).await,
                    "stop" => stop(&connection, &mut scan_path).await,
                    "power" if !busy => toggle_power(&connection, &state, &mut scan_path).await,
                    "power" => Err("A Bluetooth operation is already in progress".into()),
                    "forget" if !busy => {
                        if let (Some(adapter_path), Some(device_path)) =
                            (state.adapter.clone(), command.path.clone().filter(|p| !p.is_empty()))
                        {
                            busy = true;
                            let connection = connection.clone();
                            let events = events.clone();
                            tokio::spawn(async move {
                                let result = forget_device(&connection, &adapter_path, &device_path).await;
                                let _ = events.send(json!({"event":"done","message":result.err().map(|e| e.to_string())}));
                            });
                            Ok(())
                        } else {
                            Err("That device is no longer available".into())
                        }
                    }
                    "connect" | "disconnect" if !busy => {
                        if let (Some(adapter_path), Some(device)) = (
                            state.adapter.clone(),
                            state
                                .devices
                                .iter()
                                .find(|device| command.path.as_deref() == Some(device.path.as_str()))
                                .cloned(),
                        ) {
                            let disconnect = command.action == "disconnect";
                            if !disconnect {
                                let _ = stop(&connection, &mut scan_path).await;
                            }
                            if !disconnect && !agent_registered {
                                let registered: Result<()> = async {
                                    let agents = Proxy::new(&connection, "org.bluez", "/org/bluez", "org.bluez.AgentManager1").await?;
                                    let _ = connection.object_server().at(AGENT, agent.clone()).await;
                                    let agent_path = ObjectPath::try_from(AGENT)?;
                                    match agents.call::<_, _, ()>("RegisterAgent", &(agent_path.clone(), "KeyboardDisplay")).await {
                                        Ok(()) => (),
                                        Err(zbus::Error::MethodError(name, _, _))
                                            if name.as_str() == "org.bluez.Error.AlreadyExists" => {}
                                        Err(error) => return Err(error.into()),
                                    }
                                    let _ = agents.call::<_, _, ()>("RequestDefaultAgent", &(agent_path,)).await;
                                    Ok(())
                                }.await;
                                if let Err(error) = registered {
                                    send(&mut out, &json!({"event":"done","message": error.to_string()})).await?;
                                    continue;
                                }
                                agent_registered = true;
                            }
                            busy = true;
                            let connection = connection.clone();
                            let events = events.clone();
                            tokio::spawn(async move {
                                let result = connection_action(&connection, adapter_path, device, disconnect).await;
                                let _ = events.send(json!({"event":"done","message":result.err().map(|e| e.to_string())}));
                            });
                            Ok(())
                        } else {
                            Err("That device is no longer available".into())
                        }
                    }
                    "reply" => {
                        if let Some(sender) = agent.pending.lock().await.take() {
                            let _ = sender.send(command.accept.unwrap_or(false)
                                .then(|| command.value.unwrap_or_default()));
                        }
                        Ok(())
                    }
                    "connect" | "disconnect" | "forget" => Err("A Bluetooth operation is already in progress".into()),
                    _ => Err("Unknown Bluetooth action".into()),
                };
                if let Err(error) = result {
                    send(&mut out, &json!({"event":"error","message":error.to_string()})).await?;
                }
                refresh = Instant::now();
            }
            signal = signals.next() => {
                if signal.is_none() { break }
                refresh = refresh.min(Instant::now() + Duration::from_millis(130));
            }
            Some(event) = receiver.recv() => {
                if event["event"] == "done" {
                    busy = false;
                    refresh = Instant::now();
                }
                send(&mut out, &event).await?;
            }
            _ = tokio::time::sleep_until(refresh) => {
                match manager.get_managed_objects().await {
                    Ok(objects) => {
                        state = read_snapshot(&objects, scan_path.as_deref());
                        for device in &mut state.devices {
                            if let Some(rssi) = device.rssi {
                                readings.insert(device.path.clone(), rssi);
                            } else if let Some(rssi) = readings.get(&device.path) {
                                device.rssi = Some(*rssi);
                            }
                        }
                        readings.retain(|path, _| state.devices.iter().any(|device| device.path == *path));
                        if scan_path.is_some() && !state.scanning { scan_path = None; }
                    }
                    Err(_) => {
                        state = Snapshot::default();
                        scan_path = None;
                        agent_registered = false;
                        readings.clear();
                    }
                }
                let frame = json!({"event":"state","state":&state});
                if frame != last_frame {
                    send(&mut out, &frame).await?;
                    last_frame = frame;
                }
                refresh = Instant::now() + Duration::from_secs(15);
            }
        }
    }

    let _ = stop(&connection, &mut scan_path).await;
    Ok(())
}
