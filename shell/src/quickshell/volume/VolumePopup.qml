import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import "../"
import "../reusables"

Item {
    id: window
    visible: false
    focus: true

    property var audioService: Audio
    property string activeTab: "apps"
    property var exitCallback: null
    property real intro: 0

    readonly property color ink: ThemeBackend.text
    readonly property color base: ThemeBackend.base
    readonly property color dim: Qt.alpha(ink, 0.66)
    readonly property color edge: Qt.alpha(ink, 0.18)
    readonly property var outputs: audioService.outputs || []
    readonly property var inputs: audioService.inputs || []
    readonly property var streams: audioService.apps || []
    readonly property var outputNode: audioService.defaultSink || outputs[0] || null
    readonly property var inputNode: audioService.defaultSource || inputs[0] || null
    readonly property bool inputMode: activeTab === "inputs"
    readonly property bool appMode: activeTab === "apps"
    readonly property var activeNode: inputMode ? inputNode : outputNode
    readonly property var availableRoutes: routeOptions(inputMode ? inputs : outputs)
    readonly property int activeRouteIndex: availableRoutes.findIndex(route => route.node === activeNode)

    function s(value) {
        return Scaler.s(value);
    }

    function gotoTab(tabName) {
        const name = String(tabName || "").toLowerCase();
        if (["output", "outputs", "sink", "sinks"].includes(name)) activeTab = "outputs";
        else if (["input", "inputs", "source", "sources"].includes(name)) activeTab = "inputs";
        else if (["app", "apps", "stream", "streams"].includes(name)) activeTab = "apps";
    }

    function cycleTab(direction) {
        const names = ["outputs", "inputs", "apps"];
        const index = names.indexOf(activeTab);
        activeTab = names[(index + direction + names.length) % names.length];
    }

    function nodeTitle(node) {
        if (!node) return inputMode ? "No input available" : "No output available";
        const title = audioService.getNodeName(node) || "";
        return title && !/^(?:(?:alsa|bluez)_(?:input|output)(?:[._]|$)|jack_|pipewire_)/i.test(title)
            ? title : (inputMode ? "Audio input" : "Audio output");
    }

    function routeOptions(nodes) {
        const items = nodes.map(node => ({ node: node, label: nodeTitle(node) }));
        const totals = new Map();
        for (const item of items) totals.set(item.label, (totals.get(item.label) || 0) + 1);

        for (const item of items) {
            if (totals.get(item.label) < 2) continue;
            const profile = item.node.properties?.["device.profile.description"] || "";
            const description = item.node.description || "";
            const suffix = profile || (description !== item.label && description !== item.node.name ? description : "");
            if (suffix && suffix !== item.label && !item.label.endsWith(suffix)) item.label += " · " + suffix;
        }

        const labels = items.map(item => item.label);
        return items.map((item, index) => {
            const duplicates = labels.filter(label => label === item.label);
            if (duplicates.length < 2) return item;
            const number = labels.slice(0, index + 1).filter(label => label === item.label).length;
            return { node: item.node, label: item.label + " (" + number + ")" };
        });
    }

    function streamDetail(node) {
        if (!node) return "";
        const tracking = node.properties?.["media.class"] === "Stream/Input/Audio";
        const description = audioService.getNodeSubDesc(node);
        return tracking ? "Capture stream" : description === "Audio Stream" ? "" : description;
    }

    function changeVolume(node, value) {
        if (!node || !node.audio) return;
        const percentage = Math.max(0, Math.min(100, Math.round(value)));
        if (percentage > 0 && node.audio.muted) audioService.toggleMute(node);
        audioService.setVolume(node, percentage);
    }

    function startExit(onFinished) {
        openAnimation.stop();
        routePicker.popup.close();
        exitCallback = onFinished;
        closeAnimation.restart();
    }

    onVisibleChanged: {
        if (visible) {
            closeAnimation.stop();
            exitCallback = null;
            intro = 0;
            forceActiveFocus();
            openAnimation.restart();
        } else {
            routePicker.popup.close();
            openAnimation.stop();
            closeAnimation.stop();
            intro = 0;
        }
    }

    Shortcut { sequence: "Ctrl+Tab"; enabled: window.visible; onActivated: window.cycleTab(1) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; enabled: window.visible; onActivated: window.cycleTab(-1) }

    NumberAnimation {
        id: openAnimation
        target: window
        property: "intro"
        to: 1.0
        duration: 210
        easing.type: Easing.OutCubic
    }

    NumberAnimation {
        id: closeAnimation
        target: window
        property: "intro"
        to: 0.0
        duration: 150
        easing.type: Easing.InCubic
        onFinished: {
            const callback = window.exitCallback;
            window.exitCallback = null;
            if (callback) callback();
        }
    }

    Rectangle {
        id: panel
        anchors.fill: parent
        radius: window.s(12)
        color: Qt.alpha(window.base, 0.78)
        border.color: window.edge
        clip: true
        opacity: window.intro
        scale: 0.98 + 0.02 * window.intro

        WallpaperBlur {
            z: -1
            anchors.fill: parent
            radius: panel.radius
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: window.s(15)
            spacing: window.s(11)

            RowLayout {
                Layout.fillWidth: true
                spacing: window.s(8)

                Text {
                    Layout.fillWidth: true
                    text: "Sound"
                    color: window.ink
                    font.pixelSize: window.s(18)
                    font.weight: Font.DemiBold
                }

                Repeater {
                    model: [
                        { key: "outputs", title: I18n.t("volumepopup.tabs.outputs") || "Outputs" },
                        { key: "inputs", title: I18n.t("volumepopup.tabs.inputs") || "Inputs" },
                        { key: "apps", title: "Apps" }
                    ]

                    delegate: Controls.Button {
                        id: tab
                        required property var modelData
                        readonly property bool selected: window.activeTab === modelData.key
                        text: modelData.title
                        font.family: ThemeBackend.fontFamily
                        font.pixelSize: window.s(11.5)
                        font.weight: selected ? Font.DemiBold : Font.Normal
                        hoverEnabled: true
                        leftPadding: window.s(4)
                        rightPadding: window.s(4)
                        topPadding: 0
                        bottomPadding: 0
                        Accessible.role: Accessible.PageTab
                        Accessible.selected: selected
                        onClicked: window.activeTab = modelData.key

                        background: Rectangle {
                            visible: tab.visualFocus
                            radius: window.s(4)
                            color: "transparent"
                            border.color: window.dim
                        }

                        contentItem: Item {
                            implicitWidth: tabLabel.implicitWidth
                            implicitHeight: window.s(30)

                            Text {
                                id: tabLabel
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: -window.s(2)
                                text: tab.text
                                font: tab.font
                                color: tab.selected || tab.hovered ? window.ink : ThemeBackend.subtext0
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }

                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: tabLabel.implicitWidth
                                height: window.s(2)
                                radius: height / 2
                                color: ThemeBackend.mauve
                                opacity: tab.selected ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 150 } }
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: window.edge
            }

            Item {
                id: desk
                Layout.fillWidth: true
                Layout.fillHeight: true
                readonly property real channelGap: window.s(7)

                readonly property int slots: width >= window.s(294) ? 3 : 2
                readonly property int columns: window.appMode ? Math.min(slots, Math.max(2, window.streams.length + 1)) : 1
                readonly property real stripWidth: Math.max(58, Math.floor((width - (columns - 1) * channelGap) / columns))
                readonly property bool overflowing: window.appMode && window.streams.length >= slots
                readonly property real stripHeight: height - (overflowing ? window.s(9) : 0)

                SoundFader {
                    id: primaryStrip
                    anchors.top: parent.top
                    anchors.left: parent.left
                    width: window.appMode ? desk.stripWidth : desk.width
                    height: desk.stripHeight
                    label: window.appMode ? "Output" : window.inputMode ? "Input" : "Output"
                    accessibleLabel: (window.inputMode ? "Input gain" : "Output volume") + " · " + window.nodeTitle(node)
                    node: window.activeNode
                    detail: node ? window.nodeTitle(node) : ""
                    master: true
                    ink: window.ink
                    base: window.base
                    onLevelAdjusted: volume => window.changeVolume(node, volume)
                    onMuteToggled: window.audioService.toggleMute(node)
                }

                ListView {
                    id: mixer
                    visible: window.appMode && window.streams.length > 0
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.left: primaryStrip.right
                    anchors.leftMargin: desk.channelGap
                    anchors.right: parent.right
                    orientation: ListView.Horizontal
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: desk.channelGap
                    clip: true
                    reuseItems: true
                    model: visible ? window.streams : []

                    Controls.ScrollBar.horizontal: Controls.ScrollBar {
                        policy: Controls.ScrollBar.AsNeeded
                    }

                    delegate: SoundFader {
                        required property var modelData
                        width: desk.stripWidth
                        height: desk.stripHeight
                        node: modelData
                        label: node ? window.audioService.getNodeAppName(node) : ""
                        accessibleLabel: label + " volume"
                        detail: window.streamDetail(node)
                        ink: window.ink
                        base: window.base
                        onLevelAdjusted: volume => window.changeVolume(node, volume)
                        onMuteToggled: window.audioService.toggleMute(node)
                    }
                }

                Text {
                    visible: window.appMode && window.streams.length === 0
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: primaryStrip.right
                    anchors.leftMargin: desk.channelGap
                    anchors.right: parent.right
                    text: I18n.t("volumepopup.no_active_streams") || "No active app streams"
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignHCenter
                    font.family: "monospace"
                    font.pixelSize: window.s(11)
                    color: window.dim
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: window.s(5)

                Text {
                    text: window.inputMode ? "INPUT DEVICE" : "OUTPUT DEVICE"
                    font.family: "monospace"
                    font.pixelSize: window.s(10)
                    color: window.dim
                }

                Controls.ComboBox {
                    id: routePicker
                    Layout.fillWidth: true
                    implicitHeight: window.s(36)
                    enabled: window.availableRoutes.length > 0
                    hoverEnabled: enabled
                    model: window.availableRoutes
                    textRole: "label"
                    currentIndex: window.activeRouteIndex
                    font.family: ThemeBackend.fontFamily
                    font.pixelSize: window.s(12)
                    leftPadding: window.s(11)
                    rightPadding: window.s(31)
                    Accessible.name: window.inputMode ? "Input device" : "Output device"
                    onActivated: index => {
                        const route = window.availableRoutes[index];
                        if (!route || route.node === window.activeNode) return;
                        if (window.inputMode) window.audioService.setDefaultInput(route.node);
                        else window.audioService.setDefaultOutput(route.node);
                    }

                    background: Rectangle {
                        radius: window.s(8)
                        color: Qt.alpha(ThemeBackend.surface0, routePicker.hovered || routePicker.popup.visible ? 0.76 : 0.48)
                        border.color: routePicker.visualFocus ? window.ink
                            : routePicker.popup.visible || routePicker.hovered ? window.dim : window.edge
                        Behavior on color { ColorAnimation { duration: 130 } }
                        Behavior on border.color { ColorAnimation { duration: 130 } }
                    }

                    indicator: Text {
                        anchors.right: parent.right
                        anchors.rightMargin: window.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰅀"
                        color: window.dim
                        font.family: ThemeBackend.iconFont
                        font.pixelSize: window.s(18)
                        rotation: routePicker.popup.visible ? 180 : 0
                        Behavior on rotation { NumberAnimation { duration: 165; easing.type: Easing.OutCubic } }
                    }

                    contentItem: Text {
                        text: routePicker.currentIndex >= 0 ? routePicker.displayText : window.nodeTitle(window.activeNode)
                        color: routePicker.enabled ? window.ink : window.dim
                        font: routePicker.font
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                    }

                    delegate: Controls.ItemDelegate {
                        id: route
                        required property var modelData
                        required property int index
                        readonly property bool selected: index === routePicker.currentIndex
                        width: routeMenuList.width - (routeMenuList.contentHeight > routeMenuList.height ? window.s(8) : 0)
                        implicitHeight: window.s(37)
                        leftPadding: window.s(9)
                        rightPadding: window.s(9)
                        text: modelData?.label ?? ""
                        font: routePicker.font
                        highlighted: routePicker.highlightedIndex === index
                        hoverEnabled: true
                        Accessible.selected: selected
                        background: Rectangle {
                            radius: window.s(6)
                            color: Qt.alpha(window.ink, route.highlighted || route.hovered ? 0.13 : route.selected ? 0.07 : 0.0)
                            Behavior on color { ColorAnimation { duration: 110 } }
                        }
                        contentItem: RowLayout {
                            spacing: window.s(8)
                            Text {
                                Layout.fillWidth: true
                                text: route.text
                                color: window.ink
                                font: route.font
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.preferredWidth: window.s(16)
                                text: route.selected ? "✓" : ""
                                color: ThemeBackend.mauve
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: window.s(13)
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                    }

                    popup: Controls.Popup {
                        y: -height - window.s(7)
                        width: routePicker.width
                        padding: window.s(5)
                        implicitHeight: Math.min(window.s(220), implicitContentHeight + topPadding + bottomPadding)
                        transformOrigin: Item.Bottom
                        closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutsideParent

                        background: Rectangle {
                            radius: window.s(10)
                            color: Qt.alpha(ThemeBackend.surface0, 0.96)
                            border.color: Qt.alpha(window.ink, 0.25)
                        }

                        enter: Transition {
                            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 150; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 175; easing.type: Easing.OutCubic }
                        }

                        exit: Transition {
                            NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 100; easing.type: Easing.InCubic }
                            NumberAnimation { property: "scale"; from: 1; to: 0.97; duration: 110; easing.type: Easing.InCubic }
                        }

                        contentItem: ListView {
                            id: routeMenuList
                            clip: true
                            spacing: window.s(3)
                            boundsBehavior: Flickable.StopAtBounds
                            implicitHeight: contentHeight
                            model: routePicker.popup.visible ? routePicker.delegateModel : null
                            currentIndex: routePicker.highlightedIndex
                            Controls.ScrollBar.vertical: Controls.ScrollBar {
                                width: window.s(7)
                                padding: window.s(2)
                                policy: Controls.ScrollBar.AsNeeded
                                contentItem: Rectangle {
                                    implicitWidth: window.s(3)
                                    radius: width / 2
                                    color: Qt.alpha(window.ink, 0.38)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
