pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// kirin's colours and font, read from what the shell writes: the scheme
// (~/.local/state/kirin/scheme.json, followed as it changes) and the
// settings (~/.config/kirin/config.json). Only read: the viewer is its own
// process and leaves making them to the shell.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string stateDir: `${Quickshell.env("XDG_STATE_HOME") || home + "/.local/state"}/kirin`
    readonly property string configDir: `${Quickshell.env("XDG_CONFIG_HOME") || home + "/.config"}/kirin`

    property var colors: ({})
    property string fontFamily: "sans-serif"
    // Settings → Appearance, as the shell's Theme: text size (pt), spacing
    // and rounding (1 = the sizes written here).
    property real fontSize: 8.5
    property real spacing: 0.8
    property real rounding: 0.75

    // The sizes here are written for 10.5pt text, as the shell's.
    readonly property real fontScale: Math.max(6, fontSize) / 10.5

    // A control or text size: with the text size.
    function px(n: real): int {
        return Math.round(n * fontScale);
    }

    // A padding or gap: with the spacing.
    function sp(n: real): int {
        return Math.round(n * Math.max(0, spacing));
    }

    // A corner: with the rounding.
    function round(n: real): int {
        return Math.round(n * Math.max(0, rounding));
    }

    function c(name: string, fallback: string): color {
        return colors[name] ?? fallback;
    }

    readonly property color backdrop: c("surface_container_lowest", "#0f0d13")
    readonly property color container: c("surface_container_high", "#2b2930")
    readonly property color onSurface: c("on_surface", "#e6e0e9")
    readonly property color onSurfaceVariant: c("on_surface_variant", "#cac4d0")
    readonly property color primary: c("primary", "#d0bcff")
    readonly property color onPrimary: c("on_primary", "#381e72")
    readonly property color secondaryContainer: c("secondary_container", "#4a4458")

    FileView {
        path: `${root.stateDir}/scheme.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.colors = JSON.parse(text()).colors ?? {};
            } catch (e) {}
        }
    }

    FileView {
        path: `${root.configDir}/config.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const a = JSON.parse(text()).appearance ?? {};
                root.fontFamily = a.fontFamily || "sans-serif";
                root.fontSize = a.fontSize || 8.5;
                root.spacing = a.spacing ?? 0.8;
                root.rounding = a.rounding ?? 0.75;
            } catch (e) {}
        }
    }
}
