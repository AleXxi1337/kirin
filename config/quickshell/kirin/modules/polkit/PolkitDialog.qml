pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.Polkit
import qs.components
import qs.services

// kirin is the session's polkit agent: the password for a system action
// (pkexec, mounting, kirin's cleanup and update…) is asked here, in a card
// over the dimmed screen, on the focused monitor. Enter confirms, Esc
// cancels; a wrong password shakes the field and asks again.
// (No other agent is started: hypr/modules/autostart.lua.)
Scope {
    id: root

    readonly property PolkitAgent agent: agentLoader.item
    readonly property AuthFlow flow: agent?.flow ?? null
    readonly property bool asking: (agent?.isActive ?? false) && flow !== null
    property ShellScreen screen

    // Polkit takes one agent per session: while another one holds it (one
    // still running as kirin starts, or a shell on its way out) this one
    // isn't registered. Made again every few seconds until it is.
    Loader {
        id: agentLoader

        sourceComponent: PolkitAgent {
            onAuthenticationRequestStarted: {
                root.screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
                // Asked while the bar's cards are open: they go.
                Panels.barCard?.close();
            }
        }
    }

    Timer {
        running: !(root.agent?.isRegistered ?? false)
        interval: 5000
        repeat: true
        onTriggered: {
            agentLoader.active = false;
            agentLoader.active = true;
        }
    }

    // The window stays while the card and the dimming fade out.
    property bool shown: false
    onAskingChanged: {
        if (asking)
            shown = true;
    }

    LazyLoader {
        active: root.shown

        PanelWindow {
            id: win

            screen: root.screen
            color: "transparent"

            WlrLayershell.namespace: "kirin-polkit"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.exclusionMode: ExclusionMode.Ignore

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            // Waiting for polkit's answer after a password.
            property bool checking: false
            // On from the first frame: the card and the dimming fade in.
            property bool on: false
            readonly property bool open: on && root.asking
            Component.onCompleted: on = true

            function submit(): void {
                if (!root.flow?.isResponseRequired || checking)
                    return;
                checking = true;
                root.flow.submit(field.text);
            }

            function cancel(): void {
                root.flow?.cancelAuthenticationRequest();
            }

            Connections {
                target: root.flow

                function onAuthenticationFailed(): void {
                    win.checking = false;
                    field.text = "";
                    shake.restart();
                }

                function onIsResponseRequiredChanged(): void {
                    if (root.flow.isResponseRequired) {
                        win.checking = false;
                        field.forceActiveFocus();
                    }
                }
            }

            // The screen dimmed, fading in and out on its own (Hyprland
            // doesn't animate this layer: hypr/modules/window_rules.lua);
            // a click on it cancels.
            Rectangle {
                id: scrim

                anchors.fill: parent
                color: "black"
                opacity: win.open ? 0.45 : 0

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }

                // Faded out: the window goes.
                onOpacityChanged: {
                    if (!root.asking && opacity === 0)
                        root.shown = false;
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: win.cancel()
                }
            }

            WindowShadow {
                target: card
                active: true
            }

            Rectangle {
                id: card

                // Wider with bigger text, so the message wraps the same.
                width: Math.min(Math.round(Theme.sp(420) * Math.max(1, Theme.size.scale)), win.width - 32)
                height: column.implicitHeight + Theme.sp(48)
                anchors.centerIn: parent
                radius: Theme.rounding.extraLarge
                color: Theme.m3surfaceContainer
                border.width: HyprLook.borderSize
                border.color: Qt.alpha(Theme.m3primary, 0.4)

                // In: from a little smaller, fading; out the same way.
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

                // Clicks on the card stay on it.
                MouseArea {
                    anchors.fill: parent
                }

                ColumnLayout {
                    id: column

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.sp(24)
                    spacing: Theme.sp(16)

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        // With the text size; Settings → Appearance → Icon shape.
                        implicitWidth: Math.round(56 * Theme.fontScale)
                        implicitHeight: implicitWidth
                        radius: Theme.iconRadius(implicitWidth)
                        color: Theme.m3secondaryContainer

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: "shield_lock"
                            size: Math.round(28 * Theme.fontScale)
                            color: Theme.m3onSecondaryContainer
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: "Authentication required"
                        font.pixelSize: Theme.size.titleLarge
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: root.flow?.message ?? ""
                        color: Theme.m3onSurfaceVariant
                        wrapMode: Text.Wrap
                    }

                    // The password (or whatever polkit asks: inputPrompt).
                    Rectangle {
                        id: fieldBox

                        Layout.fillWidth: true
                        // Follows the text size and the spacing.
                        implicitHeight: Theme.size.bodyLarge + Theme.sp(36)
                        radius: Theme.rounding.large
                        color: Theme.m3surfaceContainerHighest
                        border.width: field.activeFocus ? 2 : 0
                        border.color: root.flow?.supplementaryIsError ? Theme.m3error : Theme.m3primary

                        transform: Translate {
                            id: nudge
                        }

                        SequentialAnimation {
                            id: shake

                            NumberAnimation {
                                target: nudge
                                property: "x"
                                to: -10
                                duration: 50
                            }
                            NumberAnimation {
                                target: nudge
                                property: "x"
                                to: 10
                                duration: 80
                            }
                            NumberAnimation {
                                target: nudge
                                property: "x"
                                to: -6
                                duration: 70
                            }
                            NumberAnimation {
                                target: nudge
                                property: "x"
                                to: 0
                                duration: 60
                            }
                        }

                        MaterialIcon {
                            id: keyIcon

                            anchors.left: parent.left
                            anchors.leftMargin: Theme.sp(16)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "key"
                            color: Theme.m3onSurfaceVariant
                        }

                        TextInput {
                            id: field

                            anchors.left: keyIcon.right
                            anchors.leftMargin: Theme.sp(12)
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.sp(16)
                            anchors.verticalCenter: parent.verticalCenter
                            focus: true
                            enabled: !win.checking
                            echoMode: root.flow?.responseVisible ? TextInput.Normal : TextInput.Password
                            passwordCharacter: "●"
                            color: Theme.m3onSurface
                            selectionColor: Theme.m3primary
                            selectedTextColor: Theme.m3onPrimary
                            font.family: Theme.font.family
                            font.pixelSize: Theme.size.bodyLarge
                            clip: true

                            Component.onCompleted: forceActiveFocus()

                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Escape) {
                                    win.cancel();
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    win.submit();
                                    event.accepted = true;
                                }
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !field.text
                                text: (root.flow?.inputPrompt ?? "").replace(/:\s*$/, "") || "Password"
                                color: Theme.m3onSurfaceVariant
                                font.pixelSize: Theme.size.bodyLarge
                            }
                        }
                    }

                    // Polkit's own word: a wrong password, a hint.
                    StyledText {
                        Layout.fillWidth: true
                        visible: text !== ""
                        horizontalAlignment: Text.AlignHCenter
                        text: win.checking ? "Checking…" : (root.flow?.supplementaryMessage ?? "")
                        color: root.flow?.supplementaryIsError && !win.checking ? Theme.m3error : Theme.m3onSurfaceVariant
                        wrapMode: Text.Wrap
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.sp(4)
                        spacing: Theme.sp(8)

                        Item {
                            Layout.fillWidth: true
                        }

                        FilledButton {
                            text: "Cancel"
                            onClicked: win.cancel()
                        }

                        FilledButton {
                            icon: "lock_open"
                            text: "Authenticate"
                            opacity: field.text && !win.checking ? 1 : 0.5
                            onClicked: win.submit()
                        }
                    }
                }
            }
        }
    }
}
