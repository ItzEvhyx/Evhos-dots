import QtQuick
import QtQuick.Window
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../"
import "../reusables"

PanelWindow {
    id: window

    signal finished()

    function start() {
        if (!introChoreography.running && !closing) {
            introChoreography.restart();
        }
    }

    function play() {
        start();
    }

    WlrLayershell.namespace: "welcome-guide"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    exclusionMode: ExclusionMode.Ignore
    focusable: true
    screen: Quickshell.primaryScreen || null

    implicitWidth: screen ? screen.width : 1920
    implicitHeight: screen ? screen.height : 1080
    color: "transparent"

    function s(val) {
        let res = typeof Scaler !== "undefined" ? Scaler.s(val) : val;
        return res > 0 ? res : val;
    }

    readonly property color baseColor:    ThemeBackend.base     || "#000000"
    readonly property color mantleColor:  ThemeBackend.mantle   || "#050505"
    readonly property color crustColor:   ThemeBackend.crust    || "#000000"
    readonly property color surface0:     ThemeBackend.surface0 || "#1a1a1a"
    readonly property color surface1:     ThemeBackend.surface1 || "#2a2a2a"
    readonly property color textColor:    ThemeBackend.text     || "#ffffff"
    readonly property color subtextColor: ThemeBackend.subtext0 || "#a0a0a0"
    readonly property color accentColor:  ThemeBackend.blue     || ThemeBackend.mauve || "#ffffff"
    readonly property color accentAlt:    ThemeBackend.mauve    || ThemeBackend.blue  || "#d0d0d0"

    FontLoader {
        id: evhosDisplayFont
        source: "file://" + Quickshell.env("HOME") + "/.config/evhos/assets/Orbitron.ttf"
    }

    FontLoader {
        id: evhosMonoFont
        source: "file://" + Caching.evhosDir + "/assets/fonts/SFMono-Regular.otf"
    }

    readonly property string displayFontName: evhosDisplayFont.status === FontLoader.Ready
        ? evhosDisplayFont.name
        : "Sans Serif"

    readonly property string monoFontName: evhosMonoFont.status === FontLoader.Ready
        ? evhosMonoFont.name
        : "monospace"

    // Animation state properties
    property real veilOpacity: 0.0
    property real veilSplit: 0.0
    property real gateDraw: 0.0
    property real glowReveal: 0.0
    property real wordOpacity: 0.0
    property real wordOffsetY: window.s(16)
    property real wordTracking: window.s(11)
    property real subOpacity: 0.0
    property real metaOpacity: 0.0
    property real btnOpacity: 0.0
    property real btnOffsetY: window.s(14)
    property real centerFade: 1.0
    property real centerScale: 1.0
    property real exitRipple: 0.0
    property bool exitRippleActive: false
    property bool closing: false

    // Continuous time for water ripples & floating mist motes
    property real animTime: 0.0
    property var motes: []

    property int bgSoundHandle: -1
    property int exitSoundHandle: -1

    function initMotes() {
        let list = [];
        for (let i = 0; i < 38; i++) {
            list.push({
                nx: Math.random(),
                ny: Math.random(),
                r: 0.9 + Math.random() * 1.9,
                vx: (Math.random() - 0.5) * 0.00022,
                vy: -0.00018 - Math.random() * 0.00032,
                alpha: 0.14 + Math.random() * 0.36,
                phase: Math.random() * Math.PI * 2
            });
        }
        window.motes = list;
    }

    function stopAllSounds() {
        if (typeof Sounds === "undefined") return;
        if (window.exitSoundHandle !== -1) {
            Sounds.stopSfx(window.exitSoundHandle);
            window.exitSoundHandle = -1;
        }
        if (window.bgSoundHandle !== -1) {
            Sounds.stopSfx(window.bgSoundHandle);
            window.bgSoundHandle = -1;
        }
    }

    function triggerExit() {
        if (window.closing) return;
        window.closing = true;
        closeSequence.start();
    }

    Component.onCompleted: {
        initMotes();
        initStartTimer.start();
    }

    Component.onDestruction: {
        stopAllSounds();
    }

    Timer {
        id: initStartTimer
        interval: 60
        repeat: false
        onTriggered: introChoreography.start()
    }

    FrameAnimation {
        id: ambientLoop
        running: window.visible
        onTriggered: {
            window.animTime += frameTime;
            for (let i = 0; i < window.motes.length; i++) {
                let m = window.motes[i];
                m.nx += m.vx * (frameTime * 60);
                m.ny += m.vy * (frameTime * 60);
                if (m.ny < -0.02) {
                    m.ny = 1.02;
                    m.nx = Math.random();
                }
                if (m.nx < -0.02) m.nx = 1.02;
                if (m.nx > 1.02) m.nx = -0.02;
            }
            toriiCanvas.requestPaint();
        }
    }

    SequentialAnimation {
        id: introChoreography

        ScriptAction {
            script: {
                if (typeof Sounds !== "undefined") {
                    window.bgSoundHandle = Sounds.playUntilStopped("start/background.wav", 0.32, true);
                    Sounds.playSfx("start/start.wav", 0.55);
                }
            }
        }

        // Smooth fade-in of the dark horizon veil
        NumberAnimation {
            target: window
            property: "veilOpacity"
            from: 0.0; to: 1.0
            duration: 460
            easing.type: Easing.OutCubic
        }

        // Draw the Torii gate strokes, bloom ambient mist, and bring in typography
        ParallelAnimation {
            NumberAnimation {
                target: window
                property: "gateDraw"
                from: 0.0; to: 1.0
                duration: 1650
                easing.type: Easing.InOutCubic
            }

            NumberAnimation {
                target: window
                property: "glowReveal"
                from: 0.0; to: 1.0
                duration: 1800
                easing.type: Easing.OutSine
            }

            SequentialAnimation {
                PauseAnimation { duration: 760 }
                ParallelAnimation {
                    NumberAnimation { target: window; property: "wordOpacity"; from: 0.0; to: 1.0; duration: 920; easing.type: Easing.OutCubic }
                    NumberAnimation { target: window; property: "wordOffsetY"; from: window.s(16); to: 0; duration: 980; easing.type: Easing.OutExpo }
                    NumberAnimation { target: window; property: "wordTracking"; from: window.s(10); to: window.s(18); duration: 1100; easing.type: Easing.OutExpo }
                }
            }

            SequentialAnimation {
                PauseAnimation { duration: 1220 }
                NumberAnimation { target: window; property: "subOpacity"; from: 0.0; to: 0.85; duration: 760; easing.type: Easing.OutCubic }
            }

            SequentialAnimation {
                PauseAnimation { duration: 1480 }
                NumberAnimation { target: window; property: "metaOpacity"; from: 0.0; to: 0.65; duration: 680; easing.type: Easing.OutCubic }
            }

            SequentialAnimation {
                PauseAnimation { duration: 1580 }
                ParallelAnimation {
                    NumberAnimation { target: window; property: "btnOpacity"; from: 0.0; to: 1.0; duration: 650; easing.type: Easing.OutQuint }
                    NumberAnimation { target: window; property: "btnOffsetY"; from: window.s(14); to: 0; duration: 650; easing.type: Easing.OutQuint }
                }
            }
        }
    }

    SequentialAnimation {
        id: closeSequence

        ScriptAction {
            script: {
                window.exitRippleActive = true;
                if (typeof Sounds !== "undefined") {
                    Sounds.playSfx("start/transition_evhos.wav", 0.55);
                    window.exitSoundHandle = Sounds.playUntilStopped("start/exit.wav", 0.65, false);
                }
            }
        }

        // Send tranquil water ripple while gently fading center chrome
        ParallelAnimation {
            NumberAnimation {
                target: window
                property: "exitRipple"
                from: 0.0; to: 1.0
                duration: 850
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: window
                property: "centerFade"
                to: 0.0
                duration: 420
                easing.type: Easing.OutQuart
            }
            NumberAnimation {
                target: window
                property: "centerScale"
                to: 0.96
                duration: 460
                easing.type: Easing.OutQuart
            }
            SequentialAnimation {
                PauseAnimation { duration: 180 }
                ParallelAnimation {
                    NumberAnimation {
                        target: window
                        property: "veilSplit"
                        from: 0.0; to: 1.0
                        duration: 940
                        easing.type: Easing.InOutQuart
                    }
                    NumberAnimation {
                        target: window
                        property: "veilOpacity"
                        to: 0.0
                        duration: 900
                        easing.type: Easing.InOutCubic
                    }
                }
            }
        }

        ScriptAction {
            script: {
                window.stopAllSounds();
                window.finished();
                window.visible = false;
            }
        }
    }

    Item {
        id: rootItem
        anchors.fill: parent
        focus: true

        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                || event.key === Qt.Key_Space || event.key === Qt.Key_Escape) {
                event.accepted = true;
                window.triggerExit();
            }
        }

        // Upper parting horizon veil
        Rectangle {
            id: topVeil
            width: parent.width
            height: parent.height * 0.502
            x: 0
            y: -height * window.veilSplit
            color: window.baseColor
            opacity: window.veilOpacity

            // Subtle horizon seam sheen
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: Qt.rgba(window.accentColor.r, window.accentColor.g, window.accentColor.b, 0.22 * window.gateDraw * (1.0 - window.veilSplit))
            }
        }

        // Lower parting horizon veil
        Rectangle {
            id: bottomVeil
            width: parent.width
            height: parent.height * 0.502
            x: 0
            y: parent.height * 0.498 + height * window.veilSplit
            color: window.baseColor
            opacity: window.veilOpacity
        }

        // Canvas layer: ambient mist glow, floating motes, calligraphic Torii gate,
        // mirrored lake ripples, and concentric exit ripple.
        Canvas {
            id: toriiCanvas
            anchors.fill: parent
            z: 2
            antialiasing: true
            renderTarget: Canvas.FramebufferObject
            renderStrategy: Canvas.Cooperative

            function rgbaStr(c, a) {
                let alpha = a < 0 ? 0 : (a > 1 ? 1 : a);
                return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + alpha.toFixed(3) + ")";
            }

            function clamp01(v) {
                return v < 0 ? 0 : (v > 1 ? 1 : v);
            }

            function easeOutCubic(t) {
                let x = 1 - clamp01(t);
                return 1 - x * x * x;
            }

            function strokePartialLine(ctx, x1, y1, x2, y2, prog) {
                let p = easeOutCubic(prog);
                if (p <= 0.001) return;
                ctx.beginPath();
                ctx.moveTo(x1, y1);
                ctx.lineTo(x1 + (x2 - x1) * p, y1 + (y2 - y1) * p);
                ctx.stroke();
            }

            function strokePartialQuad(ctx, x0, y0, cx, cy, x1, y1, prog) {
                let p = easeOutCubic(prog);
                if (p <= 0.001) return;
                let steps = 40;
                let maxStep = Math.max(1, Math.floor(steps * p));
                ctx.beginPath();
                for (let i = 0; i <= maxStep; i++) {
                    let t = (i / steps);
                    if (t > p) t = p;
                    let inv = 1 - t;
                    let px = inv * inv * x0 + 2 * inv * t * cx + t * t * x1;
                    let py = inv * inv * y0 + 2 * inv * t * cy + t * t * y1;
                    if (i === 0) ctx.moveTo(px, py);
                    else ctx.lineTo(px, py);
                }
                ctx.stroke();
            }

            onPaint: {
                let ctx = getContext("2d");
                let w = width;
                let h = height;
                ctx.clearRect(0, 0, w, h);

                let vis = window.veilOpacity * window.centerFade;
                let accent = window.accentColor;
                let accentAlt = window.accentAlt;
                let textC = window.textColor;
                let subC = window.subtextColor;

                let cx = w * 0.5;
                let gateCenterY = h * 0.40;
                let gateScale = Math.min(w / 1280, h / 720);
                if (gateScale < 0.7) gateScale = 0.7;

                // 1. Soft breathing atmospheric mist halo behind Torii
                if (vis > 0.01 && window.glowReveal > 0.01) {
                    let breath = 0.92 + 0.08 * Math.sin(window.animTime * 1.1);
                    let haloR = Math.min(w, h) * 0.36 * breath;
                    let grad = ctx.createRadialGradient(cx, gateCenterY, window.s(8), cx, gateCenterY, haloR);
                    grad.addColorStop(0.0, rgbaStr(accent, 0.14 * window.glowReveal * vis));
                    grad.addColorStop(0.45, rgbaStr(accentAlt, 0.05 * window.glowReveal * vis));
                    grad.addColorStop(1.0, "rgba(0,0,0,0)");
                    ctx.fillStyle = grad;
                    ctx.fillRect(0, 0, w, h);
                }

                // 2. Drifting Zen mist motes
                if (vis > 0.01) {
                    for (let i = 0; i < window.motes.length; i++) {
                        let m = window.motes[i];
                        let pulse = 0.65 + 0.35 * Math.sin(window.animTime * 1.4 + m.phase);
                        let a = m.alpha * pulse * window.glowReveal * vis;
                        if (a <= 0.005) continue;
                        ctx.fillStyle = rgbaStr(subC, a);
                        ctx.beginPath();
                        ctx.arc(m.nx * w, m.ny * h, window.s(m.r), 0, Math.PI * 2);
                        ctx.fill();
                    }
                }

                // 3. Calligraphic Stroke-Drawn Torii Gate
                if (vis > 0.01 && window.gateDraw > 0.001) {
                    let gw = 260 * gateScale;
                    let gh = 176 * gateScale;
                    let left = cx - gw * 0.5;
                    let top = gateCenterY - gh * 0.56;
                    let horizonY = top + gh;

                    ctx.save();
                    ctx.lineCap = "round";
                    ctx.lineJoin = "round";

                    // Helper to draw a beam with subtle outer glow + crisp core
                    function drawToriiElements(alphaScale, lineBoost, mirror) {
                        ctx.save();
                        if (mirror) {
                            ctx.translate(0, horizonY * 2 + 4 * gateScale);
                            ctx.scale(1, -0.36);
                        }

                        // Kasagi (curved top lintel)
                        let pKasagi = (window.gateDraw - 0.00) / 0.42;
                        ctx.strokeStyle = rgbaStr(accent, 0.96 * alphaScale * vis);
                        ctx.lineWidth = (4.2 * gateScale) + lineBoost;
                        strokePartialQuad(
                            ctx,
                            left + gw * 0.05, top + gh * 0.16,
                            cx, top + gh * 0.27,
                            left + gw * 0.95, top + gh * 0.16,
                            pKasagi
                        );

                        // Shimaki (secondary curved lintel)
                        let pShimaki = (window.gateDraw - 0.12) / 0.40;
                        ctx.strokeStyle = rgbaStr(textC, 0.92 * alphaScale * vis);
                        ctx.lineWidth = (2.3 * gateScale) + lineBoost * 0.6;
                        strokePartialQuad(
                            ctx,
                            left + gw * 0.12, top + gh * 0.25,
                            cx, top + gh * 0.33,
                            left + gw * 0.88, top + gh * 0.25,
                            pShimaki
                        );

                        // Nuki (lower horizontal crossbeam)
                        let pNuki = (window.gateDraw - 0.24) / 0.38;
                        ctx.strokeStyle = rgbaStr(textC, 0.90 * alphaScale * vis);
                        ctx.lineWidth = (2.6 * gateScale) + lineBoost * 0.6;
                        strokePartialLine(
                            ctx,
                            left + gw * 0.16, top + gh * 0.44,
                            left + gw * 0.84, top + gh * 0.44,
                            pNuki
                        );

                        // Gakuzuka (center vertical tablet strut)
                        let pStrut = (window.gateDraw - 0.34) / 0.26;
                        ctx.strokeStyle = rgbaStr(accent, 0.92 * alphaScale * vis);
                        ctx.lineWidth = (3.4 * gateScale) + lineBoost * 0.5;
                        strokePartialLine(
                            ctx,
                            cx, top + gh * 0.285,
                            cx, top + gh * 0.44,
                            pStrut
                        );

                        // Hashira (left & right subtly angled pillars)
                        let pPillars = (window.gateDraw - 0.38) / 0.46;
                        ctx.strokeStyle = rgbaStr(textC, 0.95 * alphaScale * vis);
                        ctx.lineWidth = (3.5 * gateScale) + lineBoost * 0.6;
                        strokePartialLine(
                            ctx,
                            left + gw * 0.29, top + gh * 0.285,
                            left + gw * 0.265, horizonY - 2 * gateScale,
                            pPillars
                        );
                        strokePartialLine(
                            ctx,
                            left + gw * 0.71, top + gh * 0.285,
                            left + gw * 0.735, horizonY - 2 * gateScale,
                            pPillars
                        );

                        ctx.restore();
                    }

                    // Soft luminous glow pass
                    drawToriiElements(0.16, 7.0 * gateScale, false);
                    // Crisp calligraphic foreground pass
                    drawToriiElements(1.0, 0.0, false);
                    // Faint mirrored lake reflection
                    if (window.gateDraw > 0.45) {
                        drawToriiElements(0.14 * clamp01((window.gateDraw - 0.45) / 0.4), 1.5 * gateScale, true);
                    }

                    // Calm horizon water line expanding outward from center
                    let pHorizon = easeOutCubic((window.gateDraw - 0.50) / 0.50);
                    if (pHorizon > 0.001) {
                        let halfSpan = (gw * 0.78) * pHorizon;
                        let hGrad = ctx.createLinearGradient(cx - halfSpan, horizonY, cx + halfSpan, horizonY);
                        hGrad.addColorStop(0.0, "rgba(255,255,255,0)");
                        hGrad.addColorStop(0.25, rgbaStr(subC, 0.45 * vis));
                        hGrad.addColorStop(0.5, rgbaStr(accent, 0.70 * vis));
                        hGrad.addColorStop(0.75, rgbaStr(subC, 0.45 * vis));
                        hGrad.addColorStop(1.0, "rgba(255,255,255,0)");
                        ctx.strokeStyle = hGrad;
                        ctx.lineWidth = 1.4 * gateScale;
                        ctx.beginPath();
                        ctx.moveTo(cx - halfSpan, horizonY);
                        ctx.lineTo(cx + halfSpan, horizonY);
                        ctx.stroke();

                        // Tranquil elliptical water ripples under the horizon
                        for (let r = 0; r < 3; r++) {
                            let rx = (62 + r * 44 + Math.sin(window.animTime * 1.25 + r * 1.2) * 7) * gateScale;
                            let ry = (7 + r * 5.5) * gateScale;
                            let rAlpha = (0.17 - r * 0.042) * pHorizon * vis;
                            ctx.strokeStyle = rgbaStr(accent, rAlpha);
                            ctx.lineWidth = 1.1 * gateScale;
                            ctx.save();
                            ctx.translate(cx, horizonY + (16 + r * 11) * gateScale);
                            ctx.scale(1, ry / rx);
                            ctx.beginPath();
                            ctx.arc(0, 0, rx, 0, Math.PI * 2);
                            ctx.stroke();
                            ctx.restore();
                        }
                    }

                    ctx.restore();
                }

                // 4. Concentric Exit Ripple when stepping inside
                if (window.exitRippleActive && window.exitRipple > 0.001 && window.exitRipple < 0.999) {
                    let p = window.exitRipple;
                    let maxR = Math.hypot(w, h) * 0.58;
                    ctx.save();
                    ctx.strokeStyle = rgbaStr(accent, (1.0 - p) * 0.65);
                    ctx.lineWidth = window.s(2.4 * (1.0 - p * 0.6));
                    ctx.beginPath();
                    ctx.arc(w * 0.5, h * 0.5, p * maxR, 0, Math.PI * 2);
                    ctx.stroke();

                    if (p > 0.08) {
                        let p2 = (p - 0.08) / 0.92;
                        ctx.strokeStyle = rgbaStr(textC, (1.0 - p2) * 0.35);
                        ctx.lineWidth = window.s(1.4);
                        ctx.beginPath();
                        ctx.arc(w * 0.5, h * 0.5, p2 * maxR * 0.78, 0, Math.PI * 2);
                        ctx.stroke();
                    }
                    ctx.restore();
                }
            }
        }

        // Foreground typography & interactive "Step Inside" trigger
        Item {
            id: centerChrome
            anchors.fill: parent
            z: 5
            opacity: window.centerFade
            scale: window.centerScale
            transformOrigin: Item.Center

            Column {
                id: textBlock
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height * 0.575
                spacing: window.s(10)

                Text {
                    id: brandWordmark
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "EVHOS"
                    font.family: window.displayFontName
                    font.weight: Font.DemiBold
                    font.pixelSize: window.s(46)
                    font.letterSpacing: window.wordTracking
                    color: window.textColor
                    opacity: window.wordOpacity
                    transform: Translate { y: window.wordOffsetY }
                }

                Text {
                    id: taglineText
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "STILLNESS BEFORE MOTION  ·  WAYLAND SHELL"
                    font.family: window.monoFontName
                    font.pixelSize: window.s(12)
                    font.letterSpacing: window.s(3.2)
                    color: window.subtextColor
                    opacity: window.subOpacity
                }

                Text {
                    id: versionMeta
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "v" + (typeof Updater !== "undefined" && Updater.localVersion ? Updater.localVersion : "2.3.1") + "  ·  BY EVHYX"
                    font.family: window.monoFontName
                    font.pixelSize: window.s(11)
                    font.letterSpacing: window.s(2.4)
                    color: Qt.rgba(window.subtextColor.r, window.subtextColor.g, window.subtextColor.b, 0.72)
                    opacity: window.metaOpacity
                }

                Item {
                    width: 1
                    height: window.s(14)
                }

                // "Step Inside" translucent pill button
                Rectangle {
                    id: stepInsideBtn
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: btnRow.implicitWidth + window.s(54)
                    height: window.s(46)
                    radius: height / 2
                    opacity: window.btnOpacity
                    transform: Translate { y: window.btnOffsetY }

                    property bool hovered: stepMouse.containsMouse
                    property bool pressed: stepMouse.pressed

                    color: pressed
                        ? Qt.rgba(window.accentColor.r, window.accentColor.g, window.accentColor.b, 0.22)
                        : (hovered
                            ? Qt.rgba(window.surface1.r, window.surface1.g, window.surface1.b, 0.85)
                            : Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, 0.65))
                    border.width: 1
                    border.color: hovered
                        ? Qt.rgba(window.accentColor.r, window.accentColor.g, window.accentColor.b, 0.80)
                        : Qt.rgba(window.textColor.r, window.textColor.g, window.textColor.b, 0.18)

                    scale: pressed ? 0.97 : (hovered ? 1.03 : 1.0)
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    Behavior on border.color { ColorAnimation { duration: 200; easing.type: Easing.OutCubic } }

                    Row {
                        id: btnRow
                        anchors.centerIn: parent
                        spacing: window.s(10)

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "STEP INSIDE"
                            font.family: window.displayFontName
                            font.weight: Font.Medium
                            font.pixelSize: window.s(13)
                            font.letterSpacing: window.s(3.2)
                            color: window.textColor
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "→"
                            font.pixelSize: window.s(14)
                            color: window.accentColor
                            transform: Translate {
                                x: stepInsideBtn.hovered ? window.s(4) : 0
                                Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                            }
                        }
                    }

                    MouseArea {
                        id: stepMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: window.triggerExit()
                    }
                }
            }

            // Subtle bottom keyboard hint
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: window.s(26)
                text: "PRESS ENTER OR ESC TO CONTINUE"
                font.family: window.monoFontName
                font.pixelSize: window.s(10)
                font.letterSpacing: window.s(2.4)
                color: Qt.rgba(window.subtextColor.r, window.subtextColor.g, window.subtextColor.b, 0.45)
                opacity: window.btnOpacity
            }
        }
    }
}
