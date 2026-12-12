pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.components

// fastfetch, which kitty runs in each new window: ~/.config/fastfetch/
// config.jsonc from templates/fastfetch.jsonc, with what's worked out here:
//   - the logo: the boot splash's snowflake (nix/pkgs/plymouth-theme) as a
//     PNG (kitty draws PNGs itself; fastfetch's own image loading drew
//     nothing), made once into kirin's cache;
//   - the host's icon: a laptop's or a desktop's, by the machine's chassis
//     type (DMI: 8-11, 14, 30-32 are portable).
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string svg: `${Updates.dir}/nix/pkgs/plymouth-theme/nix-snowflake-white.svg`
    readonly property string logo: `${Quickshell.env("XDG_CACHE_HOME") || home + "/.cache"}/kirin/fastfetch-logo.png`
    readonly property string output: `${Quickshell.env("XDG_CONFIG_HOME") || home + "/.config"}/fastfetch/config.jsonc`

    // Started from shell.qml.
    readonly property bool running: true

    property bool laptop: true
    property bool logoReady: false

    FileView {
        path: "/sys/class/dmi/id/chassis_type"
        printErrors: false
        onLoaded: root.laptop = [8, 9, 10, 11, 14, 30, 31, 32].includes(parseInt(text()))
    }

    // The PNG, when it's missing or older than the SVG.
    Process {
        running: true
        command: ["sh", "-c", '[ -s "$2" ] && [ "$2" -nt "$1" ] || { mkdir -p "$(dirname "$2")" && magick -background none "$1" -resize 256x256 "$2"; }', "sh", root.svg, root.logo]
        onExited: root.logoReady = true
    }

    TemplateFile {
        template: "fastfetch.jsonc"
        output: root.output
        values: root.logoReady ? {
            logo: root.logo,
            host_icon: root.laptop ? "󰌢" : "󰟀"
        } : ({})
    }
}
