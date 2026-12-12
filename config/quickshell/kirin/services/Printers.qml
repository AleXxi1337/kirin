pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool available: false
    property var printers: []
    property var jobs: []
    property var options: []
    property string selected: ""
    property string defaultPrinter: ""
    property string error: ""
    property string optionsError: ""
    property string message: ""
    property var devices: []
    property var drivers: []
    property int driverCount: 0
    property string operation: "status"
    signal applied(string action)
    readonly property bool busy: task.running

    function request(action: string, printer: string, key: string, value: string): void {
        if (busy)
            return;
        error = "";
        if (action !== "status")
            message = "";
        operation = action;
        task.command = ["python3", `${Quickshell.shellDir}/scripts/printers.py`, action,
            printer || selected, key || "", value || ""];
        task.running = true;
    }

    function refresh(): void {
        request("status", selected, "", "");
    }

    function select(printer: string): void {
        request("status", printer, "", "");
    }

    Process {
        id: task

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    if (result.printers !== undefined) {
                        root.available = result.available;
                        // Keep delegates and open dropdowns alive on unchanged polls.
                        if (JSON.stringify(root.printers) !== JSON.stringify(result.printers))
                            root.printers = result.printers;
                        if (JSON.stringify(root.jobs) !== JSON.stringify(result.jobs))
                            root.jobs = result.jobs;
                        if (JSON.stringify(root.options) !== JSON.stringify(result.options))
                            root.options = result.options;
                        root.selected = result.selected;
                        root.defaultPrinter = result.default;
                        root.optionsError = result.optionsError;
                    }
                    root.error = result.error || "";
                    if (result.devices !== undefined) {
                        root.devices = result.devices;
                        root.message = result.devices.length ? `Found ${result.devices.length} printer(s)` : "No printers found. You can enter a network address manually.";
                    }
                    if (result.drivers !== undefined) {
                        root.drivers = result.drivers;
                        root.driverCount = result.driverCount;
                    }
                    if (result.message)
                        root.message = result.message;
                    if (result.action && result.action !== "status" && !result.error)
                        root.applied(result.action);
                } catch (e) {
                    root.error = "Could not read the printing service";
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim())
                    root.error = text.trim();
            }
        }
    }
}
