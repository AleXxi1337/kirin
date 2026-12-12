import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

ColumnLayout {
    id: root

    spacing: Theme.sp(24)
    Component.onCompleted: DefaultApps.refresh()

    SettingsSection {
        title: "Default applications"

        SettingsRow {
            title: "Open files and links with your preferred apps"
            subtitle: "Changes apply immediately to your account and are kept across system updates. Only compatible installed applications are listed."
        }

        Repeater {
            model: DefaultApps.groups

            SettingsRow {
                id: row

                required property var modelData
                title: modelData.title
                icon: modelData.icon
                subtitle: modelData.options.length ? modelData.description : "No compatible application installed"

                trailing: Dropdown {
                    width: Theme.sp(250)
                    enabled: !DefaultApps.busy && row.modelData.options.length > 0
                    opacity: enabled ? 1 : 0.5
                    options: row.modelData.current ? row.modelData.options : [{ value: "", label: "Not set" }, ...row.modelData.options]
                    current: row.modelData.current
                    onSelected: value => {
                        if (value)
                            DefaultApps.choose(row.modelData.id, value);
                    }
                }
            }
        }

        SettingsRow {
            title: DefaultApps.busy ? "Reading applications…" : DefaultApps.error || DefaultApps.message || "Refresh application list"
            subtitle: "Image, video, audio and text choices cover the formats the selected app supports. Other file associations are kept."
            trailing: FilledButton {
                text: "Refresh"
                enabled: !DefaultApps.busy
                onClicked: DefaultApps.refresh()
            }
        }
    }
}
