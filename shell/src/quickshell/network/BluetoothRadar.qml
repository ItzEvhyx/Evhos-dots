import QtQuick

Canvas {
    id: radar

    required property color ink
    property bool scanning: false
    readonly property real centerX: width / 2
    readonly property real centerY: height / 2
    readonly property real radius: Math.max(0, Math.min(width * 0.49, height * 0.493))
    readonly property real cellX: 8
    readonly property real cellY: 10
    property real clock: 840
    property var marks: []
    property var sweepCells: []

    function buildGrid() {
        let ticks = [];
        let cells = [];
        if (radius < 30)
            return ;

        const step = radius / 4;
        const tau = Math.PI * 2;
        for (let col = -Math.floor(centerX / cellX); col * cellX + centerX < width; col++) {
            for (let row = -Math.floor(centerY / cellY); row * cellY + centerY < height; row++) {
                const dx = col * cellX;
                const dy = row * cellY;
                const distance = Math.hypot(dx, dy);
                const range = Math.round(distance / step);
                const ring = range > 0 && range <= 4 && Math.abs(distance - range * step) < 5.6;
                const axis = col === 0 || row === 0;
                const x = centerX + dx;
                const y = centerY + dy;
                const fade = Math.max(0.27, Math.min(1, y / 75, (height - y) / 70));
                if (axis || ring) {
                    const slope = Math.abs(dx) / Math.max(1, Math.abs(dy));
                    const tangent = slope < 0.47 ? "-" : slope > 2.13 ? "|" : dx * dy < 0 ? "\\" : "/";
                    const glyph = axis ? (ring ? "+" : col === 0 ? "|" : "-") : tangent;
                    ticks.push({
                        "x": x,
                        "y": y,
                        "glyph": glyph,
                        "alpha": (ring ? 0.64 : 0.21) * fade
                    });
                }
                if (distance >= 40 && distance <= radius)
                    cells.push({
                    "x": x,
                    "y": y,
                    "distance": distance,
                    "fade": fade,
                    "angle": (Math.atan2(dy, dx) + tau) % tau,
                    "salt": Math.abs(col * 7 + row * 11) % 13,
                    "trace": ring || axis
                });

            }
        }
        marks = ticks;
        sweepCells = cells;
        background.requestPaint();
        requestPaint();
    }

    function pulse(offset, fade) {
        if (offset < -4.6 || offset > 18)
            return 0;

        return (Math.abs(offset) < 4.6 ? 0.68 : 0.24 * (1 - offset / 18)) * fade;
    }

    renderStrategy: Canvas.Immediate
    onRadiusChanged: rebuild.restart()
    onWidthChanged: rebuild.restart()
    onHeightChanged: rebuild.restart()
    onInkChanged: {
        background.requestPaint();
        requestPaint();
    }
    onScanningChanged: requestPaint()
    onAvailableChanged: {
        if (available)
            buildGrid();

    }
    onPaint: {
        const ctx = getContext("2d");
        ctx.clearRect(0, 0, width, height);
        if (!scanning)
            return ;

        ctx.font = "bold 13px monospace";
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        ctx.fillStyle = ink;
        const tau = Math.PI * 2;
        const head = ((clock / 8400 - 0.25) * tau + tau) % tau;
        const phaseA = (clock % 3650) / 3650;
        const phaseB = (phaseA + 0.5) % 1;
        const a = 40 + phaseA * (radius - 40), b = 40 + phaseB * (radius - 40);
        const fadeA = Math.min(phaseA * 6, (1 - phaseA) * 5, 1);
        const fadeB = Math.min(phaseB * 6, (1 - phaseB) * 5, 1);
        for (const cell of sweepCells) {
            const trail = (head - cell.angle + tau) % tau;
            const sweep = Math.max(0, 1 - trail / 0.98);
            const line = trail < Math.max(0.019, 4.2 / cell.distance);
            const wave = Math.max(pulse(a - cell.distance, fadeA), pulse(b - cell.distance, fadeB));
            const lit = line ? 0.8 : cell.trace || cell.salt / 13 < sweep * 0.81 ? sweep * 0.4 : 0;
            if (Math.max(lit, wave) < 0.09)
                continue;

            ctx.globalAlpha = Math.max(lit, wave) * cell.fade;
            ctx.fillText(line || wave >= 0.5 ? "+" : cell.trace || wave > 0.22 ? ":" : ".", cell.x, cell.y);
        }
    }

    Timer {
        id: rebuild

        interval: 0
        onTriggered: radar.buildGrid()
    }

    Timer {
        interval: 46
        repeat: true
        running: radar.visible && radar.scanning
        onTriggered: {
            radar.clock += interval;
            radar.requestPaint();
        }
    }

    Canvas {
        id: background

        anchors.fill: parent
        z: -1
        onAvailableChanged: {
            if (available)
                requestPaint();

        }
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            ctx.font = "bold 13px monospace";
            ctx.textAlign = "center";
            ctx.textBaseline = "middle";
            ctx.fillStyle = radar.ink;
            for (const mark of radar.marks) {
                ctx.globalAlpha = mark.alpha;
                ctx.fillText(mark.glyph, mark.x, mark.y);
            }
        }
    }

}
