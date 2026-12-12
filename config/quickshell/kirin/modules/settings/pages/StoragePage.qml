pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.components
import qs.services

// Settings → Storage (services/Storage.qml): how full the disk is and with
// what, the home folder's biggest folders, the caches; on NixOS with
// kirin's module also the old systems (kept, cleaned up weekly), hidden
// elsewhere. The details: Disk Usage Analyzer (Baobab).
ColumnLayout {
    id: root

    readonly property var s: Storage
    // The parts of the disk's bar: { label, size, color }.
    readonly property var parts: {
        if (s.used < 0)
            return [];
        const list = [];
        if (s.store > 0)
            list.push({
                label: "System",
                size: s.store,
                color: Theme.m3primary
            });
        if (s.homeSize >= 0)
            list.push({
                label: "Home",
                size: s.homeSize,
                color: Theme.m3tertiary
            });
        const known = list.reduce((sum, p) => sum + p.size, 0);
        list.push({
            label: "Other",
            size: Math.max(0, s.used - known),
            color: Theme.m3secondary
        });
        return list;
    }

    function date(ms: real): string {
        return ms ? new Date(ms).toLocaleDateString(Qt.locale(), "d MMM yyyy") : "never";
    }

    spacing: Theme.sp(24)

    Component.onCompleted: s.refresh()

    SettingsSection {
        title: "Disk"

        SettingsRow {
            icon: "hard_drive"
            title: root.s.used < 0 ? "Measuring…" : `${Storage.human(root.s.used)} of ${Storage.human(root.s.total)} used`
            subtitle: root.s.free < 0 ? "" : `${Storage.human(root.s.free)} free` + (root.s.measuring ? " · measuring…" : "")
            trailing: FilledButton {
                icon: "donut_large"
                text: "Analyze"
                onClicked: Quickshell.execDetached(["baobab"])
            }

            // The used part, by what it holds; the rest is free.
            Item {
                Layout.fillWidth: true
                implicitHeight: Theme.sp(12)

                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: Theme.m3surfaceContainerHighest
                }

                Row {
                    id: bar

                    anchors.fill: parent
                    spacing: 2

                    Repeater {
                        model: root.parts

                        Rectangle {
                            required property var modelData
                            required property int index

                            width: root.s.total > 0 ? Math.max(2, (bar.width - 2 * (root.parts.length - 1)) * modelData.size / root.s.total) : 0
                            height: bar.height
                            radius: height / 2
                            color: modelData.color
                        }
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: Theme.sp(16)

                Repeater {
                    model: root.parts.concat(root.s.free >= 0 ? [
                            {
                                label: "Free",
                                size: root.s.free,
                                color: Theme.m3surfaceContainerHighest
                            }
                        ] : [])

                    Row {
                        id: legend

                        required property var modelData

                        spacing: Theme.sp(6)

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 10
                            height: 10
                            radius: 5
                            color: legend.modelData.color
                        }

                        StyledText {
                            text: `${legend.modelData.label} ${Storage.human(legend.modelData.size)}`
                            color: Theme.m3onSurfaceVariant
                        }
                    }
                }
            }
        }
    }

    SettingsSection {
        title: "Home folder"

        Repeater {
            model: root.s.folders

            Item {
                id: folder

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: Theme.sp(48)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.sp(16)
                    anchors.rightMargin: Theme.sp(16)
                    spacing: Theme.sp(16)

                    MaterialIcon {
                        text: "folder"
                        color: Theme.m3onSurfaceVariant
                    }

                    StyledText {
                        Layout.preferredWidth: Theme.sp(160)
                        text: folder.modelData.name
                        elide: Text.ElideMiddle
                        font.pixelSize: Theme.size.bodyLarge
                    }

                    // Its share of the biggest.
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: Theme.sp(6)

                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: Theme.m3surfaceContainerHighest
                        }

                        Rectangle {
                            width: parent.width * folder.modelData.size / Math.max(1, root.s.folders[0]?.size ?? 1)
                            height: parent.height
                            radius: height / 2
                            color: Theme.m3tertiary
                        }
                    }

                    StyledText {
                        Layout.preferredWidth: Theme.sp(64)
                        horizontalAlignment: Text.AlignRight
                        text: Storage.human(folder.modelData.size)
                        color: Theme.m3onSurfaceVariant
                    }
                }

                // Opened in Files.
                StateLayer {
                    color: Theme.m3onSurface
                    onClicked: Apps.open(folder.modelData.path)
                }
            }
        }

        SettingsRow {
            visible: root.s.folders.length === 0
            icon: "hourglass_empty"
            title: "Measuring…"
        }
    }

    SettingsSection {
        title: "Caches"

        SettingsRow {
            icon: "cached"
            title: "App caches"
            subtitle: `${Storage.human(root.s.appCache)} in ~/.cache: apps make them again as needed (slower at first)`
            trailing: FilledButton {
                icon: "delete_sweep"
                text: "Clear"
                onClicked: root.s.clear("app")
            }
        }

        SettingsRow {
            icon: "wallpaper"
            title: "Kirin's wallpaper cache"
            subtitle: `${Storage.human(root.s.kirinCache)}: copies and thumbnails of the wallpapers; Clean removes those no longer used`
            trailing: FilledButton {
                icon: "cleaning_services"
                text: "Clean"
                onClicked: root.s.clear("kirin")
            }
        }

        SettingsRow {
            icon: "delete"
            title: "Trash"
            subtitle: Storage.human(root.s.trash)
            trailing: FilledButton {
                icon: "delete_forever"
                text: "Empty"
                onClicked: root.s.clear("trash")
            }
        }
    }

    // NixOS with kirin's module only.
    SettingsSection {
        visible: Updates.managed
        title: "Old systems"

        SettingsRow {
            icon: "history"
            title: root.s.systems.length ? `${root.s.systems.length} systems kept` : "Systems kept"
            subtitle: {
                const list = root.s.systems;
                const store = root.s.store >= 0 ? `The store: ${Storage.human(root.s.store)}. ` : "";
                if (!list.length)
                    return store;
                return `${store}From ${root.date(list[list.length - 1].time)} to ${root.date(list[0].time)}; each one is in the boot menu, to go back to.`;
            }
        }

        SettingsRow {
            icon: "event_repeat"
            title: "Clean up every week"
            subtitle: `Keep the last ${Config.storage.keep} systems and free the space the rest take. Last: ${root.date(root.s.lastCleanup)}` + (root.s.nextCleanup ? `, next: ${root.date(root.s.nextCleanup)}` : "")

            SegmentedButtons {
                current: Config.storage.keep
                options: [5, 10, 15].map(n => ({
                            value: n,
                            label: `Keep ${n}`
                        }))
                onSelected: value => Config.storage.keep = value
            }
        }

        SettingsRow {
            icon: "delete_sweep"
            title: "Clean up now"
            subtitle: root.s.cleaning ? "Cleaning up…" : root.s.cleanupResult || `Keep the last ${Config.storage.keep} systems, free the rest.`
            trailing: FilledButton {
                enabled: !root.s.cleaning
                opacity: enabled ? 1 : 0.4
                icon: "delete_sweep"
                text: "Clean up"
                onClicked: root.s.cleanupNow()
            }
        }
    }
}
