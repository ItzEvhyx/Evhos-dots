import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "."

Item {
    id: dashboard
    property bool active: false
    property int selectedProvider: 0

    property var snapshot: ({})
    property string updated: ""
    property string error: ""

    property var agSnapshot: ({})
    property string agUpdated: ""
    property string agError: ""

    readonly property string homeDir: Quickshell.env("HOME") || ""
    readonly property string providersDir: "file://" + homeDir + "/.local/share/evhos/src/assets/providers/"
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"

    readonly property var providers: [
        { name: "Codex", icon: "codex.png", accent: ThemeBackend.mauve },
        { name: "Claude", icon: "claude.png", accent: ThemeBackend.peach },
        { name: "Antigravity", icon: "antigravity.png", accent: ThemeBackend.blue }
    ]

    readonly property bool isCodex: selectedProvider === 0
    readonly property bool isClaude: selectedProvider === 1
    readonly property bool isAntigravity: selectedProvider === 2
    readonly property bool usesAntigravity: isClaude || isAntigravity

    readonly property var agGroups: (agSnapshot && Array.isArray(agSnapshot.groups) && agSnapshot.groups.length > 0)
        ? agSnapshot.groups
        : []

    readonly property var agGeminiGroup: {
        for (let i = 0; i < agGroups.length; i++) {
            if (agGroups[i] && /gemini/i.test(String(agGroups[i].name || ""))) return agGroups[i];
        }
        return agGroups.length > 0 ? agGroups[0] : null;
    }

    readonly property var agClaudeGroup: {
        for (let i = 0; i < agGroups.length; i++) {
            if (agGroups[i] && /claude/i.test(String(agGroups[i].name || ""))) return agGroups[i];
        }
        return agGroups.length > 1 ? agGroups[1] : null;
    }

    readonly property bool currentRefreshing: isCodex ? refreshProcess.running : agRefreshProcess.running
    readonly property string currentUpdated: isCodex ? updated : agUpdated
    readonly property string currentError: isCodex ? error : agError
    readonly property var currentSnapshot: isCodex ? snapshot : agSnapshot
    readonly property var currentCards: {
        if (isCodex) {
            return [
                { w: snapshot.primary || null, title: "Session", accent: ThemeBackend.mauve },
                { w: snapshot.secondary || null, title: "Weekly", accent: ThemeBackend.teal }
            ];
        }
        if (isClaude) {
            let src = agClaudeGroup;
            return [
                { w: (src && src.primary) || null, title: "Session", accent: ThemeBackend.peach },
                { w: (src && src.secondary) || null, title: "Weekly", accent: ThemeBackend.yellow }
            ];
        }
        let src = agGeminiGroup || agSnapshot;
        return [
            { w: (src && src.primary) || null, title: "Session", accent: ThemeBackend.blue },
            { w: (src && src.secondary) || null, title: "Weekly", accent: ThemeBackend.sapphire }
        ];
    }

    function refreshCodex() {
        if (!refreshProcess.running) refreshProcess.running = true;
    }

    function refreshAntigravity() {
        if (!agRefreshProcess.running) agRefreshProcess.running = true;
    }

    function refresh() {
        if (isCodex) refreshCodex();
        else refreshAntigravity();
    }

    function refreshAll() {
        refreshCodex();
        refreshAntigravity();
    }

    Component.onCompleted: {
        agCacheProcess.running = true;
    }

    onActiveChanged: {
        if (active) {
            if (!agUpdated && !agCacheProcess.running) agCacheProcess.running = true;
            refreshAll();
        }
    }

    onSelectedProviderChanged: {
        if (usesAntigravity && !agSnapshot.primary && !agRefreshProcess.running) {
            refreshAntigravity();
        } else if (isCodex && !snapshot.primary && !refreshProcess.running) {
            refreshCodex();
        }
    }

    Timer {
        interval: 60000
        running: dashboard.active
        repeat: true
        onTriggered: dashboard.refresh()
    }

    Process {
        id: refreshProcess
        command: ["python3", dashboard.homeDir + "/.config/evhos/codex-usage/usage.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let result = JSON.parse(text);
                    if (result.snapshot) dashboard.snapshot = result.snapshot;
                    if (result.updated) dashboard.updated = result.updated;
                    dashboard.error = result.error || "";
                } catch (e) {
                    dashboard.error = "Could not read Codex usage";
                }
            }
        }
    }

    Process {
        id: agCacheProcess
        command: ["cat", dashboard.runtimeDir + "/evhos/antigravity-usage.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                let raw = (text || "").trim();
                if (!raw || dashboard.agUpdated) return;
                try {
                    let result = JSON.parse(raw);
                    if (result.snapshot) dashboard.agSnapshot = result.snapshot;
                    if (result.updated) dashboard.agUpdated = result.updated;
                } catch (e) {}
            }
        }
    }

    Process {
        id: agRefreshProcess
        command: ["python3", dashboard.homeDir + "/.local/share/evhos/src/scripts/antigravity_usage.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let result = JSON.parse(text);
                    if (result.snapshot) dashboard.agSnapshot = result.snapshot;
                    if (result.updated) dashboard.agUpdated = result.updated;
                    dashboard.agError = result.error || "";
                } catch (e) {
                    dashboard.agError = "Could not read Antigravity usage";
                }
            }
        }
    }

    function remaining(w) {
        return w && Number.isFinite(w.usedPercent) ? Math.max(0, Math.min(100, 100 - w.usedPercent)) : -1;
    }

    function reset(w) {
        return w && w.resetsAt
            ? "Resets " + Qt.formatDateTime(new Date(w.resetsAt * 1000), "ddd, d MMM · h:mm AP")
            : "Reset time unavailable";
    }

    function formatError(raw) {
        let s = String(raw || "").trim();
        if (!s) return "";
        if (/token_expired|401|Unauthorized/i.test(s)) {
            return dashboard.isCodex
                ? "Codex session expired — run 'codex login' to reconnect"
                : "Session expired — sign in again to refresh usage";
        }
        let m = s.match(/"message"\s*:\s*"([^"]+)"/);
        if (m && m[1]) s = m[1];
        s = s.replace(/\s+/g, " ").trim();
        return s.length > 110 ? s.slice(0, 107) + "…" : s;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12

        Row {
            Layout.fillWidth: true
            Layout.preferredHeight: 30
            spacing: 28
            Repeater {
                model: dashboard.providers
                delegate: Item {
                    id: providerTab
                    required property int index
                    required property var modelData
                    width: tabContent.implicitWidth
                    height: 30

                    Row {
                        id: tabContent
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -2
                        spacing: 6

                        Image {
                            width: 14
                            height: 14
                            sourceSize.width: 28
                            sourceSize.height: 28
                            anchors.verticalCenter: parent.verticalCenter
                            source: dashboard.providersDir + providerTab.modelData.icon
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                            opacity: dashboard.selectedProvider === providerTab.index || providerMouse.containsMouse ? 1.0 : 0.72
                            Behavior on opacity { NumberAnimation { duration: 150 } }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: providerTab.modelData.name
                            font.family: ThemeBackend.fontFamily
                            font.pixelSize: 11
                            font.weight: dashboard.selectedProvider === providerTab.index ? Font.DemiBold : Font.Normal
                            color: dashboard.selectedProvider === providerTab.index || providerMouse.containsMouse ? ThemeBackend.text : ThemeBackend.subtext0
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 2
                        radius: 1
                        color: providerTab.modelData.accent
                        opacity: dashboard.selectedProvider === providerTab.index ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                    }

                    MouseArea {
                        id: providerMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: dashboard.selectedProvider = providerTab.index
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "Your usage"
                color: ThemeBackend.text
                font.pixelSize: 23
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }
            CodexActionButton {
                enabled: !dashboard.currentRefreshing
                text: "↻"
                implicitWidth: 30
                onClicked: dashboard.refresh()
            }
        }

        Repeater {
            model: dashboard.currentCards
            delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: cardCol.implicitHeight + 24
                clip: true
                radius: 15
                color: Qt.alpha(modelData.accent, 0.065)
                border.width: 1
                border.color: Qt.alpha(modelData.accent, 0.15)
                ColumnLayout {
                    id: cardCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: modelData.title
                            color: ThemeBackend.text
                            font.pixelSize: 12
                            font.bold: true
                            Layout.fillWidth: true
                        }
                        Text {
                            text: modelData.w && modelData.w.windowDurationMins
                                ? (modelData.w.windowDurationMins === 10080 ? "7 DAYS" : (modelData.w.windowDurationMins / 60) + " HOURS")
                                : ""
                            color: ThemeBackend.subtext0
                            font.pixelSize: 9
                            font.letterSpacing: 1
                        }
                    }
                    RowLayout {
                        spacing: 7
                        Text {
                            text: dashboard.remaining(modelData.w) < 0 ? "—" : Math.round(dashboard.remaining(modelData.w)) + "%"
                            font.pixelSize: 30
                            font.weight: Font.DemiBold
                            color: ThemeBackend.text
                        }
                        Text {
                            text: "remaining"
                            color: ThemeBackend.subtext0
                            font.pixelSize: 11
                            Layout.alignment: Qt.AlignBottom
                            Layout.bottomMargin: 5
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        height: 5
                        radius: 3
                        color: Qt.alpha(modelData.accent, 0.15)
                        Rectangle {
                            width: parent.width * Math.max(0, dashboard.remaining(modelData.w)) / 100
                            height: parent.height
                            radius: 3
                            color: modelData.accent
                        }
                    }
                    Text {
                        text: dashboard.reset(modelData.w)
                        color: ThemeBackend.subtext0
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        Layout.fillWidth: true
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Rectangle {
                implicitWidth: plan.implicitWidth + 16
                implicitHeight: 24
                radius: 12
                color: Qt.alpha(ThemeBackend.text, 0.07)
                Text {
                    id: plan
                    anchors.centerIn: parent
                    text: String(dashboard.currentSnapshot.planType || (dashboard.usesAntigravity ? "Antigravity" : "Codex")).toUpperCase()
                    color: ThemeBackend.text
                    font.pixelSize: 9
                    font.letterSpacing: 1
                }
            }
            Item { Layout.fillWidth: true }
            Text {
                text: dashboard.isCodex
                    ? (dashboard.snapshot.credits && dashboard.snapshot.credits.hasCredits
                        ? "Credits · " + dashboard.snapshot.credits.balance
                        : "Plan allowance")
                    : (dashboard.isClaude ? "Via Antigravity" : "Gemini models")
                font.pixelSize: 10
                color: ThemeBackend.subtext0
            }
        }

        Text {
            text: dashboard.formatError(dashboard.currentError) || (dashboard.currentUpdated
                ? ("Updated " + dashboard.currentUpdated + " · local time")
                : "Fetching account limits…")
            color: dashboard.currentError ? ThemeBackend.peach : ThemeBackend.subtext0
            font.pixelSize: 10
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        CodexActionButton {
            id: desktopButton
            text: dashboard.usesAntigravity ? "Open Antigravity →" : "Open desktop app →"
            textColor: hovered
                ? ThemeBackend.text
                : (dashboard.isClaude ? ThemeBackend.peach : (dashboard.isAntigravity ? ThemeBackend.blue : ThemeBackend.mauve))
            implicitWidth: contentItem.implicitWidth
            implicitHeight: 24
            background: Item {}
            contentItem: Text {
                text: desktopButton.text
                color: desktopButton.textColor
                font.pixelSize: 11
                font.underline: desktopButton.hovered || desktopButton.activeFocus
                verticalAlignment: Text.AlignVCenter
            }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            onClicked: Quickshell.execDetached(dashboard.usesAntigravity ? ["antigravity"] : ["chatgpt"])
        }
    }
}
