pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.services

// A frozen-desktop selector. A click chooses a rounded window; a drag
// chooses a rectangular area. All geometry is in global logical pixels.
Scope {
    id: root
    property bool active: false
    property string answerFile: ""
    property var windows: []
    property string background: ""
    property point origin: Qt.point(0, 0)
    property real captureScale: 1
    property point pointer: Qt.point(0, 0)
    property point anchor: Qt.point(0, 0)
    property bool pressed: false
    property bool dragged: false
    readonly property var hovered: windows.find(w => pointer.x >= w.x && pointer.y >= w.y && pointer.x < w.x + w.width && pointer.y < w.y + w.height) ?? null
    readonly property var highlight: dragged ? ({x: Math.floor(Math.min(anchor.x, pointer.x)), y: Math.floor(Math.min(anchor.y, pointer.y)), width: Math.ceil(Math.abs(pointer.x-anchor.x)), height: Math.ceil(Math.abs(pointer.y-anchor.y)), radius: 0, power: 2, address: ""}) : hovered

    function finish(value: string): void {
        if (!active)
            return;
        writer.command = ["sh", "-c", 'printf "%s" "$1" > "$2.part" && mv "$2.part" "$2"', "sh", value, answerFile];
        writer.running = true;
        active = false;
        pressed = false;
    }
    Process { id: writer }
    IpcHandler {
        target: "screenshot"
        function open(file: string, data: string): void {
            if (root.active || writer.running)
                return;
            const payload = JSON.parse(data);
            root.windows = payload.windows;
            root.background = payload.background;
            root.origin = Qt.point(payload.origin.x, payload.origin.y);
            root.captureScale = payload.scale;
            root.answerFile = file;
            root.pressed = false;
            root.dragged = false;
            root.active = true;
        }
        function cancel(): void { root.finish(""); }
    }
    LazyLoader {
        active: root.active
        Variants {
            model: Quickshell.screens
            PanelWindow {
                id: win
                required property ShellScreen modelData
                screen: modelData
                color: "transparent"
                anchors { top: true; bottom: true; left: true; right: true }
                WlrLayershell.namespace: "kirin-screenshot"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.exclusionMode: ExclusionMode.Ignore
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
                Item {
                    anchors.fill: parent
                    focus: true
                    clip: true
                    // The frozen frame and selection share one surface: no
                    // competing layer can cover the dimming after mapping.
                    Image {
                        x: root.origin.x - (win.modelData?.x ?? 0)
                        y: root.origin.y - (win.modelData?.y ?? 0)
                        width: implicitWidth / root.captureScale
                        height: implicitHeight / root.captureScale
                        source: root.background
                        cache: false
                    }
                    Keys.onEscapePressed: root.finish("")
                    Canvas {
                        id: preview
                        anchors.fill: parent
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        Component.onCompleted: requestPaint()
                        onAvailableChanged: if (available) requestPaint()
                        Connections {
                            target: root
                            function onHighlightChanged(): void { preview.requestPaint(); }
                        }
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.reset();
                            ctx.clearRect(0, 0, width, height);
                            ctx.fillStyle = Qt.rgba(0, 0, 0, 0.4);
                            ctx.fillRect(0, 0, width, height);
                            const h = root.highlight;
                            if (!h || h.width < 1 || h.height < 1)
                                return;
                            const x = h.x - win.modelData.x, y = h.y - win.modelData.y;
                            const r = Math.min(h.radius, h.width/2, h.height/2);
                            ctx.beginPath();
                            if (r <= 0) {
                                ctx.rect(x, y, h.width, h.height);
                            } else {
                                const corners = [[x+r,y+r,180],[x+h.width-r,y+r,270],[x+h.width-r,y+h.height-r,0],[x+r,y+h.height-r,90]];
                                let first = true;
                                for (const [cx, cy, start] of corners) {
                                    for (let i=0; i<=32; i++) {
                                        const angle = (start+i*90/32)*Math.PI/180;
                                        const c = Math.cos(angle), s = Math.sin(angle), p = 2/Math.max(1,h.power);
                                        const px = cx+r*Math.sign(c)*Math.pow(Math.abs(c),p);
                                        const py = cy+r*Math.sign(s)*Math.pow(Math.abs(s),p);
                                        if (first) { ctx.moveTo(px,py); first=false; }
                                        else ctx.lineTo(px,py);
                                    }
                                }
                                ctx.closePath();
                            }
                            ctx.globalCompositeOperation = "destination-out";
                            ctx.fillStyle = "white";
                            ctx.fill();
                            ctx.globalCompositeOperation = "source-over";
                            ctx.strokeStyle = Theme.m3primary;
                            ctx.lineWidth = 2;
                            ctx.stroke();
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.CrossCursor
                        function update(mouse: var): void {
                            root.pointer = Qt.point(mouse.x + win.modelData.x, mouse.y + win.modelData.y);
                            if (root.pressed && Math.hypot(root.pointer.x-root.anchor.x, root.pointer.y-root.anchor.y) > 5)
                                root.dragged = true;
                        }
                        onPositionChanged: mouse => update(mouse)
                        onPressed: mouse => {
                            if (mouse.button === Qt.RightButton) { root.finish(""); return; }
                            update(mouse);
                            root.anchor = root.pointer;
                            root.pressed = true;
                            root.dragged = false;
                        }
                        onReleased: mouse => {
                            if (mouse.button !== Qt.LeftButton || !root.pressed)
                                return;
                            update(mouse);
                            const h = root.highlight;
                            if (h && h.width > 0 && h.height > 0)
                                root.finish(`${h.x},${h.y} ${h.width}x${h.height}|${h.address}`);
                            else root.finish("");
                        }
                    }
                }
            }
        }
    }
}
