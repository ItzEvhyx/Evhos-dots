import "../"
import "../reusables"
import "BluetoothFrames.js" as Art
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell

Item {
    id: root

    property bool wifi: false
    property bool ethernetAvailable: false
    property bool portalAvailable: false
    readonly property string radioName: wifi ? "Wi-Fi" : "Bluetooth"
    signal command(string action, string path, bool accepted, string value)
    readonly property color ink: ThemeBackend.text
    readonly property color surface: ThemeBackend.base
    readonly property color muted: Qt.alpha(ink, 0.72)
    property var summary: ({
        "adapter": null,
        "powered": false,
        "devices": [],
        "scanning": false
    })
    property bool ready: false
    property bool locating: false
    property bool radarClosing: false
    property real radarOpacity: 0
    property real radarScale: 0.92
    property real scanControlsOpacity: 0
    property int visibleRadarCount: 0
    property int departureIndex: -1
    property bool replacingDevice: false
    property bool listOpen: false
    property string focusedDevice: ""
    property string pendingAction: ""
    property string pendingPath: ""
    property string forgettablePath: ""
    property string errorText: ""
    property var prompt: null
    property bool rotating: true
    property int frame: 0
    readonly property var connectedDevices: summary.devices.filter((device) => {
        return device.connected;
    })
    readonly property var current: connectedDevices.find((device) => {
        return device.path === focusedDevice;
    }) || connectedDevices[0] || null
    readonly property var candidateDevices: summary.devices
        .filter(device => !device.connected && (rawSignal(device) !== null || device.paired))
        .sort((a, b) => (rawSignal(b) ?? -Infinity) - (rawSignal(a) ?? -Infinity)
            || a.path.localeCompare(b.path))
        .slice(0, 7)
    property var lastConnectedDevice: null
    readonly property var displayedDevice: current || lastConnectedDevice
    readonly property var art: Art.models[wifi ? "wifi" : displayedDevice ? displayedDevice.kind : "bluetooth"] || Art.models.bluetooth
    onCurrentChanged: if (current) lastConnectedDevice = current;
    readonly property bool showConnected: !locating && current !== null

    function send(action, path, accept, value) {
        if (!ready)
            return ;

        command(action, path ?? "", accept === true, value ?? "");
    }

    function startScan() {
        if (locating) return;
        errorText = "";
        forgettablePath = "";
        listOpen = false;
        locating = true;
        radar.clock = 360;
        scanEntrance.start();
        arrivals.start();
        send("scan");
    }

    function stopScan() {
        if (!locating || radarClosing) return;
        errorText = "";
        forgettablePath = "";
        listOpen = false;
        radarClosing = true;
        arrivals.stop();
        scanEntrance.stop();
        send("stop");

        departureIndex = radarDevices.count - 1;
        departures.interval = Math.max(12, Math.min(32, Math.floor(168 / Math.max(1, visibleRadarCount))));
        despawnNext();
    }

    function resetRadar() {
        arrivals.stop();
        departures.stop();
        scanEntrance.stop();
        radarCollapse.stop();
        radarDevices.clear();
        visibleRadarCount = 0;
        replacingDevice = false;
        radarOpacity = 0;
        scanControlsOpacity = 0;
        radarScale = 0.92;
        radarClosing = false;
        locating = false;
    }

    function rowAt(path) {
        for (let row = 0; row < radarDevices.count; row++) {
            if (radarDevices.get(row).devicePath === path) return row;
        }
        return -1;
    }

    function plotRow(position) {
        const device = position.device;
        const box = position.box;
        return {
            devicePath: device.path, deviceName: device.name, deviceKind: device.kind,
            signalLabel: rawSignal(device) === null ? "Paired" : signalText(device),
            pointX: position.x, pointY: position.y, hasCard: box !== null,
            cardX: box ? box.x - position.x : 0, cardY: box ? box.y - position.y : 0,
            cardWidth: box ? box.w : 0, cardHeight: box ? box.h : 0,
            cardSide: box ? box.side : 0, plotted: true
        };
    }

    function setPlotted(row, plotted) {
        if (radarDevices.get(row).plotted === plotted) return;
        radarDevices.setProperty(row, "plotted", plotted);
        visibleRadarCount += plotted ? 1 : -1;
    }

    function syncRadar() {
        if (!locating || radarClosing) return;
        const positions = locatingView.positions;
        const byPath = new Map(positions.map(position => [position.device.path, position]));
        for (let row = 0; row < radarDevices.count; row++) {
            const device = radarDevices.get(row);
            const position = byPath.get(device.devicePath);
            if (position) {
                const plotted = device.plotted;
                radarDevices.set(row, Object.assign(plotRow(position), { plotted: plotted }));
            } else if (device.plotted) {
                setPlotted(row, false);
                replacingDevice = true;
                arrivals.restart();
            }
        }
        if (!arrivals.running && positions.some(position => {
            const row = rowAt(position.device.path);
            return row === -1 || !radarDevices.get(row).plotted;
        })) arrivals.start();
    }

    function spawnNext() {
        if (!locating || radarClosing) return;
        replacingDevice = false;
        for (const position of locatingView.positions) {
            const row = rowAt(position.device.path);
            if (row === -1) {
                radarDevices.append(plotRow(position));
                visibleRadarCount++;
            } else if (!radarDevices.get(row).plotted) {
                setPlotted(row, true);
            } else {
                continue;
            }
            arrivals.start();
            return;
        }
    }

    function despawnNext() {
        while (departureIndex >= 0) {
            const row = departureIndex--;
            if (!radarDevices.get(row).plotted) continue;
            setPlotted(row, false);
            departures.start();
            return;
        }
        radarCollapse.start();
    }

    function perform(action, path) {
        if (!ready || pendingAction !== "" || radarClosing) return;
        pendingAction = action;
        pendingPath = path;
        if (action !== "forget")
            forgettablePath = "";
        errorText = "";
        send(action, path);
    }

    function receive(message) {
        if (message.event === "state") {
            const wasPowered = !!summary.powered;
            summary = message.state;
            ready = true;
            if (!summary.adapter)
                errorText = "No " + radioName + " adapter found";

            if (summary.adapter && errorText === "No " + radioName + " adapter found")
                errorText = "";

            if (forgettablePath !== "" && !summary.devices.some(device => device.path === forgettablePath && device.paired))
                forgettablePath = "";

            if (!wifi && wasPowered && !summary.powered && locating && !radarClosing)
                stopScan();

        } else if (message.event === "prompt") {
            prompt = message;
            pinEntry.text = "";
            if (promptNeedsInput)
                pinEntry.forceActiveFocus();

        } else if (message.event === "prompt_closed") {
            prompt = null;
            pinEntry.clear();
        } else if (message.event === "error" || message.event === "done") {
            if (message.message)
                errorText = message.message;

            if (message.event === "done") {
                prompt = null;
                pinEntry.clear();
                if (!message.message && !message.canceled && pendingAction === "connect") {
                    forgettablePath = "";
                    focusedDevice = pendingPath;
                    rotating = true;
                    frame = 0;
                    stopScan();
                } else if (!message.message && !message.canceled && pendingAction === "forget") {
                    forgettablePath = "";
                    errorText = "";
                    if (locating && !summary.scanning)
                        send("scan");
                } else if (message.message && !wifi && pendingAction === "connect") {
                    const target = summary.devices.find(device => device.path === pendingPath);
                    forgettablePath = target && target.paired ? pendingPath : "";
                }
                pendingAction = "";
                pendingPath = "";
            } else if (pendingAction !== "") {
                pendingAction = "";
                pendingPath = "";
            }
        }
    }

    function glyph(kind) {
        switch (kind) {
        case "wifi":
            return "󰤨";
        case "headphones":
            return "󰋋";
        case "earbuds":
            return "󱡏";
        case "speaker":
            return "󰓃";
        case "phone":
            return "󰏲";
        case "keyboard":
            return "󰌌";
        case "mouse":
            return "󰍽";
        default:
            return "󰂯";
        }
    }

    function typeName(kind) {
        switch (kind) {
        case "headphones":
            return "Headphones";
        case "earbuds":
            return "Earbuds";
        case "speaker":
            return "Speaker";
        case "phone":
            return "Phone";
        case "keyboard":
            return "Keyboard";
        case "mouse":
            return "Mouse";
        default:
            return "Bluetooth device";
        }
    }

    readonly property bool promptNeedsInput: !!prompt && ["pin", "passkey", "wifi_password"].includes(prompt.question)

    function rawSignal(device) {
        const reading = wifi ? device.signal : device.rssi;
        return typeof reading === "number" && Number.isFinite(reading) ? reading : null;
    }

    function signalText(device) {
        const reading = rawSignal(device);
        return reading === null ? "Unavailable" : reading + (wifi ? "%" : " dBm");
    }

    function connectTarget(path) {
        if (!candidateDevices.some(device => device.path === path)) return;
        listOpen = false;
        perform("connect", path);
    }

    function deviceStats(device) {
        if (!device) return [];
        return wifi ? [
            ["Signal strength", signalText(device)],
            ["Security", device.security || "Unavailable"],
            ["Frequency", device.frequency ? device.frequency + " MHz" : "Unavailable"],
            ["IP address", device.address || "Unavailable"]
        ] : [
            ["Device type", typeName(device.kind)],
            ["Signal strength", signalText(device)],
            ["Battery", device.battery === null ? "Unavailable" : device.battery + "%"],
            ["Address", device.address]
        ];
    }

    function positionDevices(w, h, radius, items) {
        if (w < 1 || h < 1)
            return [];

        const result = [], occupied = [];
        const cardW = w >= 660 ? 147 : 125;
        const cardH = 46;
        const cx = w / 2, cy = h / 2;
        const maxDistance = Math.min(radius * 0.92, w * 0.41);
        for (const device of [...items].sort((a, b) => a.path.localeCompare(b.path))) {
            let hash = 0;
            for (let i = 0; i < device.path.length; i++) hash = (Math.imul(31, hash) + device.path.charCodeAt(i)) >>> 0
            // Mix adjacent addresses before picking an illustrative bearing.
            hash = Math.imul(hash ^ (hash >>> 16), 0x7feb352d);
            hash = Math.imul(hash ^ (hash >>> 15), 0x846ca68b);
            const bearing = (hash ^ (hash >>> 16)) >>> 0;
            const base = (bearing / 0x100000000) * Math.PI * 2;
            const signal = rawSignal(device);
            const distance = signal === null ? 1 : wifi ? 1 - signal / 100 : (-signal - 35) / 55;
            const strength = Math.max(0, Math.min(1, distance));
            const dist = 58 + strength * (maxDistance - 58);
            let chosen = null;
            for (let attempt = 0; attempt < 12 && !chosen; attempt++) {
                const offset = Math.ceil(attempt / 2) * (attempt % 2 ? 1 : -1) * 0.39;
                const x = cx + Math.cos(base + offset) * dist;
                const y = cy + Math.sin(base + offset) * dist;
                if (!chosen)
                    chosen = {
                    "device": device,
                    "x": x,
                    "y": y,
                    "box": null
                };

                const sides = x < cx ? [-1, 1] : [1, -1];
                for (const side of sides) {
                    const left = side === -1 ? x - cardW - 14 : x + 14;
                    const top = y - cardH / 2;
                    const box = {
                        "x": left,
                        "y": top,
                        "w": cardW,
                        "h": cardH,
                        "side": side
                    };
                    if (left < 15 || left + cardW > w - 15 || top < 92 || top + cardH > h - 118)
                        continue;

                    if (left < cx + 60 && left + cardW > cx - 60 && top < cy + 57 && top + cardH > cy - 41)
                        continue;

                    if (occupied.some((card) => {
                        return left < card.x + card.w + 6 && left + cardW + 6 > card.x && top < card.y + card.h + 6 && top + cardH + 6 > card.y;
                    }))
                        continue;

                    chosen = {
                        "device": device,
                        "x": x,
                        "y": y,
                        "box": box
                    };
                    occupied.push(box);
                    break;
                }
                if (!chosen.box && attempt < 11)
                    chosen = null;

            }
            result.push(chosen);
        }
        return result;
    }

    visible: false
    focus: true
    onVisibleChanged: {
        if (visible) {
            forceActiveFocus();
        } else {
            resetRadar();
                listOpen = false;
            prompt = null;
            pendingAction = "";
            pendingPath = "";
            forgettablePath = "";
            errorText = "";
        }
    }
    Keys.onEscapePressed: event => {
        if (prompt && prompt.question !== "display") {
            send("reply", undefined, false);
            event.accepted = true;
        } else if (listOpen) {
            listOpen = false;
            event.accepted = true;
        } else {
            event.accepted = false;
        }
    }

    ListModel { id: radarDevices }

    Timer {
        id: arrivals
        interval: root.replacingDevice ? 125 : root.visibleRadarCount === 0 ? 110 : 62
        onTriggered: root.spawnNext()
    }

    Timer {
        id: departures
        onTriggered: root.despawnNext()
    }

    ParallelAnimation {
        id: scanEntrance
        NumberAnimation { target: root; property: "radarOpacity"; to: 1; duration: 115; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "radarScale"; to: 1; duration: 135; easing.type: Easing.OutQuint }
        SequentialAnimation {
            PauseAnimation { duration: 15 }
            NumberAnimation { target: root; property: "scanControlsOpacity"; to: 1; duration: 100; easing.type: Easing.OutCubic }
        }
    }

    ParallelAnimation {
        id: radarCollapse
        NumberAnimation { target: root; property: "radarOpacity"; to: 0; duration: 120; easing.type: Easing.InQuad }
        NumberAnimation { target: root; property: "radarScale"; to: 0.10; duration: 140; easing.type: Easing.InOutCubic }
        NumberAnimation { target: root; property: "scanControlsOpacity"; to: 0; duration: 85; easing.type: Easing.InQuad }
        onFinished: root.resetRadar()
    }

    Rectangle {
        id: panel

        anchors.fill: parent
        radius: ThemeBackend.borderRadius
        color: Qt.alpha(root.surface, 0.78)
        border.color: Qt.alpha(root.ink, 0.23)
        clip: true

        WallpaperBlur {
            z: -1
            anchors.fill: parent
            topLeftRadius: panel.topLeftRadius
            topRightRadius: panel.topRightRadius
            bottomLeftRadius: panel.bottomLeftRadius
            bottomRightRadius: panel.bottomRightRadius
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 7
            color: "transparent"
            border.color: Qt.alpha(root.ink, 0.09)
            radius: Math.max(2, panel.radius - 4)
        }

        Item {
            id: locatingView

            readonly property var positions: root.locating
                ? root.positionDevices(width, height, radar.radius, root.candidateDevices) : []
            onPositionsChanged: root.syncRadar()

            anchors.fill: parent
            visible: root.locating
            enabled: !root.radarClosing

            BluetoothRadar {
                id: radar

                anchors.fill: parent
                ink: root.ink
                scanning: !!root.summary.scanning && !root.radarClosing
                opacity: root.radarOpacity
                scale: root.radarScale
            }

            Column {
                opacity: root.scanControlsOpacity
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 27
                spacing: 5

                Text {
                    text: root.wifi ? "Find a network" : "Pair a device"
                    color: root.ink
                    font.pixelSize: 34
                    font.weight: Font.DemiBold
                }

                Text {
                    text: root.wifi ? "Hold a network card to connect." : "Hold a device card to connect."
                    font.pixelSize: 13
                    color: root.muted
                }

            }

            Row {
                opacity: root.scanControlsOpacity
                spacing: 7
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 27

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.radarClosing ? "○ STOPPING" : root.summary.scanning ? "● SCANNING" : "○ PAUSED"
                    font.family: "monospace"
                    font.pixelSize: 11
                    color: root.muted
                }

                BluetoothAction {
                    ink: root.ink
                    surface: root.surface
                    text: root.summary.scanning ? "Pause" : "Resume"
                    enabled: root.ready && root.pendingAction === ""
                    onClicked: {
                        root.errorText = "";
                        root.send(root.summary.scanning ? "stop" : "scan");
                    }
                }

                BluetoothAction {
                    ink: root.ink
                    surface: root.surface
                    text: "Stop"
                    enabled: root.pendingAction === ""
                    onClicked: root.stopScan()
                }

            }

            Item {
                anchors.fill: parent
                opacity: root.radarOpacity
                scale: root.radarScale

                Rectangle {
                    anchors.centerIn: parent
                    width: 78
                    height: width
                    radius: width / 2
                    color: Qt.alpha(root.ink, 0.16)

                    Rectangle {
                        anchors.centerIn: parent
                        width: 62
                        height: width
                        radius: width / 2
                        color: root.ink

                        Text {
                            anchors.centerIn: parent
                            text: root.glyph(root.wifi ? "wifi" : "bluetooth")
                            color: root.surface
                            font.pixelSize: 25
                        }
                    }

                    Text {
                        anchors.top: parent.bottom
                        anchors.topMargin: 5
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "THIS DEVICE"
                        font.family: "monospace"
                        font.pixelSize: 10
                        color: root.muted
                    }
                }
            }

            Repeater {
                model: radarDevices

                delegate: Item {
                    id: point

                    required property string devicePath
                    required property string deviceName
                    required property string deviceKind
                    required property string signalLabel
                    required property real pointX
                    required property real pointY
                    required property bool hasCard
                    required property real cardX
                    required property real cardY
                    required property real cardWidth
                    required property real cardHeight
                    required property int cardSide
                    required property bool plotted
                    property real reveal: 0

                    x: pointX
                    y: pointY
                    visible: reveal > 0
                    enabled: plotted
                    opacity: reveal
                    scale: 0.86 + 0.14 * reveal
                    Component.onCompleted: reveal = plotted ? 1 : 0
                    onPlottedChanged: reveal = plotted ? 1 : 0

                    Behavior on reveal {
                        NumberAnimation { duration: point.plotted ? 160 : 105; easing.type: point.plotted ? Easing.OutCubic : Easing.InQuad }
                    }
                    Behavior on x { NumberAnimation { duration: 145; easing.type: Easing.OutCubic } }
                    Behavior on y { NumberAnimation { duration: 145; easing.type: Easing.OutCubic } }

                    Rectangle {
                        x: -5
                        y: -5
                        width: 10
                        height: 10
                        radius: 5
                        color: root.surface
                        border.color: root.ink

                        Rectangle {
                            anchors.centerIn: parent
                            width: 4
                            height: 4
                            radius: 2
                            color: root.ink
                        }
                    }

                    Rectangle {
                        visible: point.hasCard
                        x: point.cardSide < 0 ? -14 : 5
                        width: 9
                        height: 1
                        color: root.muted
                    }

                    RadioConnectCard {
                        visible: point.hasCard
                        x: point.cardX
                        y: point.cardY
                        width: point.cardWidth
                        height: point.cardHeight
                        enabled: !root.listOpen && root.pendingAction === "" && !root.prompt
                        label: point.deviceName
                        glyph: root.glyph(point.deviceKind)
                        info: point.signalLabel
                        ink: root.ink
                        surface: root.surface
                        onTriggered: root.connectTarget(point.devicePath)
                    }
                }
            }

            Rectangle {
                id: resultList

                visible: root.listOpen
                width: Math.min(390, parent.width - 40)
                height: Math.min(315, parent.height - 190)
                anchors.centerIn: parent
                radius: 7
                color: root.surface
                border.color: Qt.alpha(root.ink, 0.4)

                ListView {
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    model: root.candidateDevices
                    spacing: 4

                    Controls.ScrollBar.vertical: Controls.ScrollBar {
                    }

                    delegate: RadioConnectCard {
                        required property var modelData
                        width: ListView.view.width - 12
                        height: 42
                        label: modelData?.name ?? ""
                        glyph: root.glyph(modelData?.kind)
                        info: modelData ? root.signalText(modelData) : ""
                        ink: root.ink
                        surface: root.surface
                        enabled: root.pendingAction === "" && !root.prompt
                        onTriggered: if (modelData?.path) root.connectTarget(modelData.path)
                    }
                }
            }

            Rectangle {
                opacity: root.scanControlsOpacity
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 27
                anchors.rightMargin: 27
                anchors.bottomMargin: 58
                height: 1
                color: Qt.alpha(root.ink, 0.19)
            }

            RowLayout {
                opacity: root.scanControlsOpacity
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 27
                anchors.rightMargin: 27
                anchors.bottomMargin: 16

                Text {
                    Layout.fillWidth: true
                    text: root.errorText || (root.pendingAction === "connect" ? "Connecting…" : root.pendingAction === "forget" ? "Forgetting…" : "Signal strength sets distance")
                    elide: Text.ElideRight
                    color: root.muted
                    font.family: "monospace"
                    font.pixelSize: 11
                }

                BluetoothAction {
                    visible: !root.wifi && root.forgettablePath !== ""
                    ink: root.ink
                    surface: root.surface
                    text: root.pendingAction === "forget" ? "Forgetting…" : "Forget device"
                    enabled: root.ready && root.pendingAction === ""
                    onClicked: root.perform("forget", root.forgettablePath)
                }

                BluetoothAction {
                    ink: root.ink
                    surface: root.surface
                    text: root.listOpen ? "Close list" : root.visibleRadarCount + " shown"
                    enabled: root.visibleRadarCount > 0 && root.pendingAction === ""
                    onClicked: {
                        root.listOpen = !root.listOpen;
                    }
                }

            }

        }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 16
            visible: opacity > 0
            enabled: !root.locating && !root.showConnected
            opacity: enabled ? 1 : 0
            scale: 0.97 + 0.03 * opacity
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: root.wifi ? "       +++++++\n    ++#########++\n  +##++       ++##+\n    ++#######++\n      +## ##+\n        +++\n         #" : "      ##\n      ##++\n ++   ##  ++\n   ++ ## ++\n     ####\n   ++ ## ++\n ++   ##  ++\n      ##++\n      ##"
                font.family: "monospace"
                font.pixelSize: 12
                lineHeight: 0.83
                color: root.muted
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: root.errorText || (root.ready
                    ? (!root.summary.powered && !!root.summary.adapter
                        ? root.radioName + " is off"
                        : (root.wifi ? "Start scanning for networks" : "Start scanning for devices"))
                    : "Loading " + root.radioName + "…")
                color: root.ink
                font.family: "monospace"
                font.pixelSize: 20
            }

            BluetoothAction {
                Layout.alignment: Qt.AlignHCenter
                ink: root.ink
                surface: root.surface
                emphasis: true
                text: !root.summary.powered && !!root.summary.adapter
                    ? root.glyph(root.wifi ? "wifi" : "bluetooth") + "  Turn " + root.radioName + " on"
                    : root.glyph(root.wifi ? "wifi" : "bluetooth") + "  Start scanning"
                enabled: root.ready && !!root.summary.adapter
                onClicked: {
                    if (!root.summary.powered) {
                        root.errorText = "";
                        root.send("power");
                    } else {
                        root.startScan();
                    }
                }
            }

        }

        Item {
            id: connectedView

            anchors.fill: parent
            visible: opacity > 0
            enabled: root.showConnected
            opacity: root.showConnected ? 1 : 0
            scale: 0.985 + 0.015 * opacity
            Behavior on opacity { NumberAnimation { duration: 165; easing.type: Easing.OutCubic } }

            Text {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 27
                text: root.radioName + " connected"
                color: root.ink
                font.pixelSize: 34
                font.weight: Font.DemiBold
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 26
                anchors.rightMargin: 28
                anchors.topMargin: 87
                anchors.bottomMargin: 82
                spacing: 26

                Item {
                    id: artArea

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 465

                    Text {
                        anchors.centerIn: parent
                        text: Art.decode(root.art.frames[root.frame % root.art.frames.length])
                        textFormat: Text.PlainText
                        color: root.ink
                        font.family: "DejaVu Sans Mono"
                        font.pixelSize: Math.max(4, Math.floor(Math.min((artArea.width - 20) / (root.art.columns * 0.61), (artArea.height - 16) / (root.art.rows * 1.02), 14)))
                        lineHeight: 0.87
                        Accessible.role: Accessible.Graphic
                        Accessible.name: root.wifi ? "Rotating ASCII Wi-Fi symbol" : root.displayedDevice ? "ASCII model of " + root.displayedDevice.name : "ASCII Bluetooth model"
                    }

                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 312
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0

                    Text {
                        Layout.fillWidth: true
                        Layout.bottomMargin: 18
                        text: root.displayedDevice ? root.displayedDevice.name : ""
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        color: root.ink
                        font.pixelSize: 30
                        font.weight: Font.DemiBold
                    }

                    Repeater {
                        model: root.deviceStats(root.displayedDevice)
                        delegate: Item {
                            required property var modelData
                            required property int index

                            Layout.fillWidth: true
                            implicitHeight: 41

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 1
                                color: Qt.alpha(root.ink, 0.2)
                            }

                            RowLayout {
                                anchors.fill: parent

                                Text {
                                    Layout.fillWidth: true
                                    text: modelData[0]
                                    color: root.muted
                                    font.family: "monospace"
                                    font.pixelSize: 12
                                }

                                Text {
                                    text: modelData[1]
                                    color: root.ink
                                    font.family: "monospace"
                                    font.pixelSize: 12
                                }

                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: root.wifi && index === 3 && !!root.current && root.current.address !== ""
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: root.send("copy-address")
                            }
                        }

                    }

                    Controls.ComboBox {
                        visible: root.connectedDevices.length > 1
                        Layout.topMargin: 10
                        Layout.fillWidth: true
                        model: root.connectedDevices
                        textRole: "name"
                        currentIndex: root.connectedDevices.indexOf(root.current)
                        Accessible.name: "Connected device"
                        onActivated: (index) => {
                            root.focusedDevice = root.connectedDevices[index].path;
                            root.frame = 0;
                        }
                    }

                }

            }

            RowLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 27
                anchors.rightMargin: 27
                anchors.bottomMargin: 17

                BluetoothAction {
                    ink: root.ink
                    surface: root.surface
                    text: root.rotating ? "Pause rotation" : "Resume rotation"
                    onClicked: root.rotating = !root.rotating
                }

                Text {
                    Layout.fillWidth: true
                    text: root.errorText
                    elide: Text.ElideRight
                    color: root.muted
                    font.pixelSize: 12
                }

                BluetoothAction {
                    ink: root.ink
                    surface: root.surface
                    text: "Scan"
                    enabled: root.ready && root.pendingAction === ""
                    onClicked: root.startScan()
                }

                BluetoothAction {
                    visible: root.wifi && root.portalAvailable
                    ink: root.ink
                    surface: root.surface
                    text: "Sign in"
                    onClicked: root.send("portal")
                }
                BluetoothAction {
                    visible: !root.wifi && root.current !== null
                    ink: root.ink
                    surface: root.surface
                    text: root.pendingAction === "forget" ? "Forgetting…" : "Forget"
                    enabled: root.ready && root.pendingAction === "" && root.current !== null
                    onClicked: root.perform("forget", root.current.path)
                }
                BluetoothAction {
                    ink: root.ink
                    surface: root.surface
                    text: root.pendingAction === "disconnect" ? "Disconnecting…" : "Disconnect"
                    enabled: root.ready && root.pendingAction === "" && root.current !== null
                    onClicked: root.perform("disconnect", root.current.path)
                }

            }

            Timer {
                interval: 112
                running: root.visible && root.showConnected && root.rotating
                repeat: true
                onTriggered: root.frame = (root.frame + 1) % root.art.frames.length
            }

        }

        Row {
            visible: !root.locating && (root.wifi || (root.ready && !!root.summary.adapter))
            enabled: !root.prompt && root.pendingAction === "" && !root.radarClosing
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 27
            spacing: 7
            BluetoothAction {
                visible: root.wifi && root.ethernetAvailable
                ink: root.ink
                surface: root.surface
                text: "Ethernet"
                onClicked: root.send("ethernet")
            }
            BluetoothAction {
                ink: root.ink
                surface: root.surface
                text: root.summary.powered ? "Turn " + root.radioName + " off" : "Turn " + root.radioName + " on"
                onClicked: {
                    root.errorText = "";
                    root.send("power");
                }
            }
        }

        Rectangle {
            id: pairingPrompt

            visible: root.prompt !== null
            anchors.centerIn: parent
            width: Math.min(390, parent.width - 35)
            height: promptLayout.implicitHeight + 30
            radius: 11
            color: root.surface
            border.color: Qt.alpha(root.ink, 0.6)

            ColumnLayout {
                id: promptLayout

                anchors.fill: parent
                anchors.margins: 15
                spacing: 10

                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: {
                        if (!root.prompt)
                            return "";

                        switch (root.prompt.question) {
                        case "confirm":
                            return "Does this passkey match on both devices?";
                        case "passkey":
                            return "Enter the six-digit passkey";
                        case "pin":
                            return "Enter the device PIN";
                        case "wifi_password":
                            return "Password for " + root.prompt.network;
                        case "display":
                            return "Enter this code on the Bluetooth device";
                        default:
                            return "Allow the Bluetooth connection?";
                        }
                    }
                    color: root.ink
                    font.pixelSize: 15
                }

                Text {
                    visible: !!root.prompt && !!root.prompt.code
                    text: root.prompt && root.prompt.code ? root.prompt.code : ""
                    color: root.ink
                    font.family: "monospace"
                    font.pixelSize: 23
                }

                Controls.TextField {
                    id: pinEntry

                    Layout.fillWidth: true
                    visible: root.promptNeedsInput
                    echoMode: root.wifi ? TextInput.Password : TextInput.Normal
                    placeholderText: root.wifi ? "Wi-Fi password" : ""

                    inputMethodHints: root.prompt && root.prompt.question === "passkey" ? Qt.ImhDigitsOnly : Qt.ImhNone
                    maximumLength: root.wifi ? 64 : root.prompt && root.prompt.question === "passkey" ? 6 : 16
                    Accessible.name: root.wifi ? "Wi-Fi password" : "Pairing code"
                    onAccepted: {
                        if (text.length > 0) {
                            root.send("reply", undefined, true, text);
                        }
                    }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignRight

                    BluetoothAction {
                        ink: root.ink
                        surface: root.surface
                        text: root.wifi ? "Cancel" : "Decline"
                        visible: !!root.prompt && root.prompt.question !== "display"
                        onClicked: root.send("reply", undefined, false)
                    }

                    BluetoothAction {
                        ink: root.ink
                        surface: root.surface
                        emphasis: true
                        text: root.wifi ? "Connect" : root.prompt && root.prompt.question === "display" ? "Hide code" : "Confirm"
                        enabled: !pinEntry.visible || pinEntry.text.length > 0
                        onClicked: {
                            if (root.prompt.question === "display")
                                root.prompt = null;
                            else
                                root.send("reply", undefined, true, pinEntry.text);
                        }
                    }

                }

            }

        }

    }

}
