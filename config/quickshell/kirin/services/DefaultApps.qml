pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var groups: []
    property string error: ""
    property string message: ""
    readonly property bool busy: task.running

    function refresh(): void {
        if (busy)
            return;
        error = "";
        message = "";
        task.command = ["python3", `${Quickshell.shellDir}/scripts/default_apps.py`, "status"];
        task.running = true;
    }

    function choose(category: string, appId: string): void {
        if (busy)
            return;
        error = "";
        message = "";
        task.command = ["python3", `${Quickshell.shellDir}/scripts/default_apps.py`, "set", category, appId];
        task.running = true;
    }

    Process {
        id: task

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    if (result.error) {
                        root.error = result.error;
                        return;
                    }
                    root.groups = result.groups;
                    if (task.command[2] === "set")
                        root.message = "Default application saved";
                } catch (e) {
                    root.error = "Could not read the default applications";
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
