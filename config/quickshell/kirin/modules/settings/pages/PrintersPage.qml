import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

ColumnLayout {
    id: root

    property string editorMode: ""
    property string editingName: ""
    property string draftName: ""
    property string draftDescription: ""
    property string draftLocation: ""
    property string draftUri: ""
    property string draftDriver: ""
    property string driverSearch: ""
    property string pendingRemove: ""
    readonly property var editingPrinter: Printers.printers.find(p => p.name === editingName) ?? null

    function addPrinter(): void {
        editorMode = "add";
        editingName = draftName = draftDescription = draftLocation = draftUri = draftDriver = driverSearch = "";
        Printers.request("drivers", "", "", "");
    }

    function editPrinter(printer: var): void {
        editorMode = "edit";
        editingName = draftName = printer.name;
        draftDescription = printer.description;
        draftLocation = printer.location;
        draftUri = printer.uri;
        draftDriver = "";
        driverSearch = printer.description;
        Printers.select(printer.name);
    }

    function savePrinter(): void {
        Printers.request(editorMode === "add" ? "add" : "configure", editorMode === "add" ? draftName : editingName,
            JSON.stringify({uri: draftUri, driver: draftDriver, description: draftDescription, location: draftLocation}), "");
    }

    Connections {
        target: Printers

        function onApplied(action: string): void {
            if (["add", "configure", "remove"].includes(action)) {
                root.editorMode = "";
                root.pendingRemove = "";
            }
        }
    }

    spacing: Theme.sp(24)
    Component.onCompleted: Printers.refresh()

    Timer {
        interval: 5000
        running: root.visible && !root.editorMode && !root.pendingRemove
        repeat: true
        onTriggered: Printers.refresh()
    }

    SettingsSection {
        title: "Printers"

        SettingsRow {
            icon: "print"
            wrapTitle: true
            title: Printers.error || (Printers.busy && !Printers.printers.length ? "Reading printers…" : Printers.available ? "Printing is available" : "Printing is not available")
            subtitle: Printers.busy && Printers.operation !== "status"
                ? (Printers.operation === "discover" ? "Searching for USB and network printers…"
                    : Printers.operation === "drivers" ? "Reading installed drivers…" : "Applying changes; authorize the request if prompted…")
                : Printers.message || "Add printers, choose drivers and manage printing here. Administrator authorization is requested when needed."

            trailing: RowLayout {
                spacing: Theme.sp(8)

                FilledButton {
                    text: "Refresh"
                    enabled: !Printers.busy
                    onClicked: Printers.refresh()
                }

                FilledButton {
                    text: "Add printer"
                    enabled: Printers.available && !Printers.busy
                    onClicked: root.addPrinter()
                }
            }
        }

        SettingsRow {
            visible: Printers.available && !Printers.busy && !Printers.printers.length
            title: "No printers added"
            subtitle: "Use Add printer to connect a USB or network printer."
        }

        Repeater {
            model: Printers.printers

            SettingsRow {
                id: printer

                required property var modelData
                icon: modelData.name === Printers.defaultPrinter ? "check_circle" : "print"
                wrapTitle: true
                title: modelData.description + (modelData.name === Printers.defaultPrinter ? " · Default" : "")
                subtitle: [modelData.name, modelData.state, modelData.location, modelData.detail].filter(Boolean).join(" · ")

                trailing: RowLayout {
                    spacing: Theme.sp(8)

                    FilledButton {
                        text: "Use by default"
                        visible: printer.modelData.name !== Printers.defaultPrinter
                        enabled: !Printers.busy
                        onClicked: Printers.request("default", printer.modelData.name, "", "")
                    }

                    FilledButton {
                        text: "Configure"
                        enabled: !Printers.busy
                        onClicked: root.editPrinter(printer.modelData)
                    }
                }
            }
        }
    }

    SettingsSection {
        visible: !!root.editorMode
        title: root.editorMode === "add" ? "Add printer" : "Printer setup"

        SettingsRow {
            visible: root.editorMode === "add"
            title: "Find printers"
            subtitle: "Search for connected USB printers and printers on your local network. You can also enter an address manually."
            trailing: FilledButton {
                text: "Search"
                enabled: !Printers.busy
                onClicked: Printers.request("discover", "", "", "")
            }
        }

        SettingsRow {
            visible: root.editorMode === "add" && Printers.devices.length > 0
            title: "Discovered printer"

            Dropdown {
                Layout.fillWidth: true
                options: [{value: "", label: "Choose a printer"}, ...Printers.devices]
                current: root.draftUri
                enabled: !Printers.busy
                onSelected: value => {
                    const device = Printers.devices.find(d => d.value === value);
                    if (!device)
                        return;
                    root.draftUri = value;
                    root.draftDescription = device.label;
                    root.driverSearch = device.model || device.label;
                    if (!root.draftName)
                        root.draftName = device.label.replace(/[^A-Za-z0-9_.-]+/g, "_").replace(/^[^A-Za-z0-9]+/, "").slice(0, 127);
                }
            }
        }

        SettingsRow {
            title: "Queue name"
            subtitle: "Letters, digits, dots, underscores or hyphens. The queue identifier stays fixed after creation."
            SettingsField {
                Layout.fillWidth: true
                text: root.draftName
                enabled: root.editorMode === "add" && !Printers.busy
                placeholderText: "Office_Printer"
                onTextEdited: root.draftName = text
            }
        }

        SettingsRow {
            title: "Display name"
            SettingsField {
                Layout.fillWidth: true
                text: root.draftDescription
                enabled: !Printers.busy
                placeholderText: "Office printer"
                onTextEdited: root.draftDescription = text
            }
        }

        SettingsRow {
            title: "Location"
            SettingsField {
                Layout.fillWidth: true
                text: root.draftLocation
                enabled: !Printers.busy
                placeholderText: "Optional"
                onTextEdited: root.draftLocation = text
            }
        }

        SettingsRow {
            title: "Printer address"
            subtitle: "For example ipp://192.168.1.50/ipp/print or socket://192.168.1.50. USB addresses are filled by Search."
            SettingsField {
                Layout.fillWidth: true
                text: root.draftUri
                enabled: !Printers.busy
                placeholderText: "ipp://printer.local/ipp/print"
                onTextEdited: root.draftUri = text
            }
        }

        SettingsRow {
            title: "Find a driver"
            subtitle: "Search the installed drivers by manufacturer and model. IPP Everywhere is available for compatible IPP printers."
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.sp(8)

                SettingsField {
                    Layout.fillWidth: true
                    text: root.driverSearch
                    enabled: !Printers.busy
                    placeholderText: "HP LaserJet M1212"
                    onTextEdited: root.driverSearch = text
                }

                FilledButton {
                    text: "Find drivers"
                    enabled: !Printers.busy
                    onClicked: {
                        root.draftDriver = "";
                        Printers.request("drivers", "", root.driverSearch, "");
                    }
                }
            }
        }

        SettingsRow {
            title: "Driver"
            subtitle: Printers.driverCount > 200 ? `Showing 200 of ${Printers.driverCount} matches. Narrow the model search.` : `${Printers.driverCount} installed drivers match`
            Dropdown {
                Layout.fillWidth: true
                options: [{value: "", label: root.editorMode === "edit" ? "Keep current driver" : "Choose a driver"}, ...Printers.drivers]
                current: root.draftDriver
                enabled: !Printers.busy
                onSelected: value => root.draftDriver = value
            }
        }

        SettingsRow {
            title: root.editorMode === "add" ? "Create printer" : "Save printer settings"
            trailing: RowLayout {
                spacing: Theme.sp(8)

                FilledButton {
                    text: "Cancel"
                    enabled: !Printers.busy
                    onClicked: root.editorMode = ""
                }

                FilledButton {
                    text: root.editorMode === "add" ? "Add" : "Save"
                    enabled: !Printers.busy && root.draftName.length > 0 && root.draftUri.length > 0
                        && (root.editorMode === "edit" || root.draftDriver.length > 0)
                    onClicked: root.savePrinter()
                }
            }
        }

        SettingsRow {
            visible: root.editorMode === "edit"
            title: "Print queue controls"
            subtitle: "Pausing keeps queued jobs. Stop accepting jobs to prevent new submissions."
            RowLayout {
                spacing: Theme.sp(8)

                FilledButton {
                    text: root.editingPrinter?.state === "Paused" ? "Resume printing" : "Pause printing"
                    enabled: !Printers.busy
                    onClicked: Printers.request(root.editingPrinter?.state === "Paused" ? "resume" : "pause", root.editingName, "", "")
                }

                FilledButton {
                    text: root.editingPrinter?.accepting ? "Stop accepting jobs" : "Accept new jobs"
                    enabled: !Printers.busy
                    onClicked: Printers.request(root.editingPrinter?.accepting ? "reject" : "accept", root.editingName, "", "")
                }
            }
        }

        SettingsRow {
            visible: root.editorMode === "edit"
            title: "Default for everyone"
            subtitle: "Set the system default. Each account can still choose a different printer."
            trailing: FilledButton {
                text: "Set system default"
                enabled: !Printers.busy
                onClicked: Printers.request("system-default", root.editingName, "", "")
            }
        }

        SettingsRow {
            visible: root.editorMode === "edit"
            title: "Remove printer"
            subtitle: "Remove this queue and its pending jobs from the system."
            trailing: FilledButton {
                text: "Remove…"
                danger: true
                enabled: !Printers.busy
                onClicked: root.pendingRemove = root.editingName
            }
        }
    }

    SettingsSection {
        visible: !!root.pendingRemove
        title: "Confirm removal"

        SettingsRow {
            wrapTitle: true
            title: `Remove ${root.pendingRemove}?`
            subtitle: "Pending jobs in this queue will also be removed."
            trailing: RowLayout {
                spacing: Theme.sp(8)

                FilledButton {
                    text: "Keep"
                    enabled: !Printers.busy
                    onClicked: root.pendingRemove = ""
                }

                FilledButton {
                    text: "Remove"
                    danger: true
                    enabled: !Printers.busy
                    onClicked: Printers.request("remove", root.pendingRemove, "", "")
                }
            }
        }
    }

    SettingsSection {
        visible: !!Printers.selected
        title: "Printing preferences"

        SettingsRow {
            title: Printers.selected
            wrapTitle: true
            subtitle: "Defaults for your account. Applications can override these settings when printing."
        }

        Repeater {
            model: Printers.options

            SettingsRow {
                id: option

                required property var modelData
                title: modelData.title

                trailing: Dropdown {
                    width: Theme.sp(220)
                    options: option.modelData.options
                    current: option.modelData.current
                    enabled: !Printers.busy
                    onSelected: value => Printers.request("option", Printers.selected, option.modelData.key, value)
                }
            }
        }

        SettingsRow {
            visible: !Printers.options.length
            title: "No printing preferences available"
            subtitle: Printers.optionsError || "Use Configure to check the address and choose a different driver."
        }

        SettingsRow {
            title: "Test page"
            subtitle: "Print one page on the selected printer to check the connection."

            trailing: FilledButton {
                text: "Print test page"
                enabled: !Printers.busy
                onClicked: Printers.request("test", Printers.selected, "", "")
            }
        }
    }

    SettingsSection {
        visible: Printers.available
        title: "Print queue"

        SettingsRow {
            visible: !Printers.jobs.length
            title: "No active print jobs"
        }

        Repeater {
            model: Printers.jobs

            SettingsRow {
                id: job

                required property var modelData
                icon: "description"
                title: `Job #${modelData.number}`
                subtitle: `${modelData.printer} · ${modelData.owner} · ${Math.ceil(modelData.bytes / 1024)} KB · ${modelData.submitted}`

                trailing: FilledButton {
                    text: "Cancel"
                    danger: true
                    enabled: !Printers.busy && job.modelData.canCancel
                    onClicked: Printers.request("cancel", job.modelData.printer, job.modelData.id, "")
                }
            }
        }
    }
}
