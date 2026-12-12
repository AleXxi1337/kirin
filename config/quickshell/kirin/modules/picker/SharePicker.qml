pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs.components
import qs.services

// What to share when an app asks to see the screen (a browser's screen
// sharing, OBS…): xdg-desktop-portal-hyprland runs kirin-share-picker
// (screencopy:custom_picker_binary, hypr/xdph.conf), which asks here over
// IPC — `picker open <answer file> <allow token> <window list>` — and
// waits for the answer file. The answer is the portal's own
// ("[SELECTION]r/screen:eDP-1", "…/window:<id>"); empty: cancelled.
// A card over the dimmed screen: the monitors and the windows, live, a
// click shares one.
Scope {
    id: root

    property bool asking: false
    property bool shown: false
    property ShellScreen screen
    // Where the answer goes, for kirin-share-picker.
    property string answerFile: ""
    // "Remember for this app": the portal's restore token (flag r).
    property bool remember: false
    // 0: screens, 1: windows.
    property int tab: 0
    // From the portal: [{ id, appId, title, address }].
    property var windows: []

    // The portal's list: "<id>[HC>]<class>[HT>]<title>[HE>]<address>[HA>]…",
    // the address as a decimal number (Hyprland's, in hex: 0x…).
    function parse(list: string): var {
        const out = [];
        for (const item of list.split("[HA>]")) {
            const m = item.match(/^(\d+)\[HC>\]([\s\S]*)\[HT>\]([\s\S]*)\[HE>\](\d*)$/);
            if (m)
                out.push({
                    id: m[1],
                    appId: m[2],
                    title: m[3],
                    address: m[4] ? Number(m[4]).toString(16) : ""
                });
        }
        return out;
    }

    function toplevelOf(address: string): var {
        if (!address)
            return null;
        return Hyprland.toplevels.values.find(t => String(t.address).replace(/^0x/, "") === address) ?? null;
    }

    function answer(text: string): void {
        if (!asking)
            return;
        writer.command = ["sh", "-c", 'printf "%s" "$1" > "$2.part" && mv "$2.part" "$2"', "sh", text, answerFile];
        writer.running = true;
        asking = false;
    }

    function share(selection: string): void {
        answer(`[SELECTION]${remember ? "r" : ""}/${selection}\n`);
    }

    function cancel(): void {
        answer("");
    }

    Process {
        id: writer
    }

    IpcHandler {
        target: "picker"

        function open(file: string, allowToken: string, list: string): void {
            // Another one still open: that one's cancelled.
            root.cancel();
            root.answerFile = file;
            root.remember = allowToken === "true";
            root.windows = root.parse(list);
            root.tab = 0;
            root.screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
            Panels.barCard?.close();
            root.asking = true;
            root.shown = true;
        }

        // kirin-share-picker gave up waiting.
        function cancel(): void {
            root.cancel();
        }
    }

    LazyLoader {
        active: root.shown

        PanelWindow {
            id: win

            screen: root.screen
            color: "transparent"

            WlrLayershell.namespace: "kirin-share-picker"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.exclusionMode: ExclusionMode.Ignore

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            property bool on: false
            readonly property bool open: on && root.asking
            Component.onCompleted: on = true

            // Tiles: three a row, previews at the screens' shape.
            readonly property int columns: 3
            readonly property real tileWidth: (grid.width - Theme.sp(12) * (columns - 1)) / columns
            readonly property real previewHeight: tileWidth * 9 / 16

            // The screen dimmed (Hyprland doesn't animate this layer:
            // hypr/modules/window_rules.lua); a click on it cancels.
            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: win.open ? 0.45 : 0

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }

                onOpacityChanged: {
                    if (!root.asking && opacity === 0)
                        root.shown = false;
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.cancel()
                }
            }

            WindowShadow {
                target: card
                active: true
            }

            Rectangle {
                id: card

                width: Math.min(Math.round(Theme.sp(760) * Math.max(1, Theme.size.scale)), win.width - 32)
                height: Math.min(column.implicitHeight + Theme.sp(48), win.height - 64)
                anchors.centerIn: parent
                radius: Theme.rounding.extraLarge
                color: Theme.m3surfaceContainer
                border.width: HyprLook.borderSize
                border.color: Qt.alpha(Theme.m3primary, 0.4)

                opacity: win.open ? 1 : 0
                scale: win.open ? 1 : 0.92

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
                Behavior on scale {
                    Anim {
                        type: Anim.DefaultSpatial
                    }
                }

                MouseArea {
                    anchors.fill: parent
                }

                focus: true
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        root.cancel();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                        root.tab = 1 - root.tab;
                        event.accepted = true;
                    }
                }
                Component.onCompleted: forceActiveFocus()

                ColumnLayout {
                    id: column

                    anchors.fill: parent
                    anchors.margins: Theme.sp(24)
                    spacing: Theme.sp(16)

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.sp(16)

                        Rectangle {
                            // With the text size; Settings → Appearance → Icon shape.
                            implicitWidth: Math.round(48 * Theme.fontScale)
                            implicitHeight: implicitWidth
                            radius: Theme.iconRadius(implicitWidth)
                            color: Theme.m3secondaryContainer

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: "screen_share"
                                size: Math.round(24 * Theme.fontScale)
                                color: Theme.m3onSecondaryContainer
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.sp(2)

                            StyledText {
                                text: "Share your screen"
                                font.pixelSize: Theme.size.titleLarge
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: "An app asks to see a screen or a window. Pick what it may see."
                                color: Theme.m3onSurfaceVariant
                                wrapMode: Text.Wrap
                            }
                        }

                        SegmentedButtons {
                            current: root.tab
                            options: [
                                {
                                    value: 0,
                                    label: "Screens"
                                },
                                {
                                    value: 1,
                                    label: `Windows (${root.windows.length})`
                                }
                            ]
                            onSelected: value => root.tab = value
                        }
                    }

                    Flickable {
                        id: scroller

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: grid.implicitHeight
                        Layout.maximumHeight: win.height * 0.6
                        contentHeight: grid.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Flow {
                            id: grid

                            width: scroller.width
                            spacing: Theme.sp(12)

                            // The monitors.
                            Repeater {
                                model: root.tab === 0 ? Quickshell.screens : []

                                Tile {
                                    required property var modelData

                                    title: modelData.name
                                    subtitle: `${modelData.width} × ${modelData.height}`
                                    icon: "monitor"
                                    source: modelData
                                    onPicked: root.share(`screen:${modelData.name}`)
                                }
                            }

                            // The windows, as the portal lists them.
                            Repeater {
                                model: root.tab === 1 ? root.windows : []

                                Tile {
                                    required property var modelData
                                    readonly property var toplevel: root.toplevelOf(modelData.address)

                                    title: modelData.title || modelData.appId
                                    subtitle: modelData.appId
                                    appId: modelData.appId
                                    source: toplevel?.wayland ?? null
                                    onPicked: root.share(`window:${modelData.id}`)
                                }
                            }
                        }
                    }

                    StyledText {
                        visible: root.tab === 1 && root.windows.length === 0
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: "No windows to share"
                        color: Theme.m3onSurfaceVariant
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.sp(12)

                        ToggleSwitch {
                            checked: root.remember
                            onToggled: checked => root.remember = checked
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: "Remember for this app (it may share the same again without asking)"
                            color: Theme.m3onSurfaceVariant
                            wrapMode: Text.Wrap
                        }

                        FilledButton {
                            text: "Cancel"
                            onClicked: root.cancel()
                        }
                    }
                }
            }

            // One monitor or window: its live picture, its name; a click
            // shares it.
            component Tile: Rectangle {
                id: tile

                property string title
                property string subtitle
                property string icon
                property string appId
                property var source: null
                signal picked

                width: win.tileWidth
                height: tileColumn.implicitHeight + Theme.sp(16)
                radius: Theme.rounding.large
                color: tileMouse.containsMouse ? Qt.alpha(Theme.m3primary, 0.12) : Theme.m3surfaceContainerHigh
                border.width: tileMouse.containsMouse ? 2 : 0
                border.color: Theme.m3primary

                Behavior on color {
                    CAnim {}
                }

                ColumnLayout {
                    id: tileColumn

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.sp(8)
                    spacing: Theme.sp(8)

                    ClippingRectangle {
                        Layout.fillWidth: true
                        implicitHeight: win.previewHeight
                        radius: Math.max(4, Theme.rounding.large - Theme.sp(6))
                        color: Theme.m3surfaceContainerHighest

                        ScreencopyView {
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width)
                            height: Math.min(implicitHeight, parent.height)
                            captureSource: win.open ? tile.source : null
                            live: win.open
                            constraintSize: Qt.size(parent.width, parent.height)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.sp(8)

                        MaterialIcon {
                            visible: tile.icon !== ""
                            text: tile.icon
                            size: Math.round(20 * Theme.fontScale)
                            color: Theme.m3onSurfaceVariant
                        }

                        AppIcon {
                            visible: tile.icon === ""
                            appId: tile.appId
                            entry: tile.appId ? DesktopEntries.heuristicLookup(tile.appId) : null
                            themed: false
                            Layout.preferredWidth: Math.round(20 * Theme.fontScale)
                            Layout.preferredHeight: Layout.preferredWidth
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            StyledText {
                                Layout.fillWidth: true
                                text: tile.title
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                visible: tile.subtitle !== ""
                                text: tile.subtitle
                                color: Theme.m3onSurfaceVariant
                                font.pixelSize: Theme.size.labelMedium
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                MouseArea {
                    id: tileMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tile.picked()
                }
            }
        }
    }
}
