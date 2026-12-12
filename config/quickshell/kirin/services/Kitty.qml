pragma Singleton

import QtQuick
import "cache.js" as Cache
import Quickshell
import Quickshell.Io
import qs.components

// kitty in kirin's look: ~/.config/kitty/kirin.conf (which kitty.conf,
// config/kitty in the checkout, includes), made from templates/kitty.conf
// with the values worked out here from the colour scheme and Settings →
// Appearance: the colours, the text size, the paddings. Written when any of
// them changes; open kittys reload it (SIGUSR1).
//
// The terminal's six colours (color1-6, and brighter 9-14) as pywal makes
// them: the wallpaper's own, not a red, a green…: ImageMagick brings it
// down to 16 colours and the upper middle of them by lightness are taken
// (pywal's "wal" backend), toned to read on the background. Black, white
// and grey are the scheme's. From a picked colour, not a wallpaper: the
// scheme's roles, as matugen's kitty template maps them
// (InioX/matugen-themes, kitty-colors.conf).
Singleton {
    id: root

    readonly property bool dark: Config.appearance.mode !== "light"
    readonly property var colors: Scheme.colors
    readonly property string path: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/kitty/kirin.conf`

    // Started from shell.qml.
    readonly property bool running: true

    // kitty's size at kirin's 10.5pt is its own default, 11pt.
    readonly property real fontSize: Math.round(11 * Theme.fontScale * 2) / 2
    // Points (kitty's unit) from px.
    readonly property real padding: Math.round(Theme.sp(12) * 0.75 * 10) / 10

    // The picture the scheme is made from (a video's first frame), when
    // it's made from the wallpaper.
    readonly property string image: Config.appearance.source === "wallpaper" ? Wallpaper.imageFor(Wallpaper.displayed) : ""
    // Its colours, as ImageMagick reduced it (darkest first); per image.
    property var imageColors: []
    property var known: ({})

    onImageChanged: {
        imageColors = known[image] ?? [];
        if (image && !known[image]) {
            extract.image = image;
            extract.running = false;
            extract.running = true;
        }
    }
    Component.onCompleted: imageChanged()

    Process {
        id: extract

        property string image
        // pywal's: a quarter of the size, 16 colours.
        command: ["magick", image, "-resize", "25%", "-colors", "16", "-unique-colors", "txt:-"]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = (text.match(/#[0-9A-Fa-f]{6}/g) ?? []).map(h => h.toLowerCase());
                root.known = Cache.put(root.known, extract.image, found, 128, [root.image]);
                if (extract.image === root.image)
                    root.imageColors = found;
            }
        }
    }

    readonly property string inputs: JSON.stringify([colors, dark, fontSize, padding, imageColors])
    onInputsChanged: settle.restart()

    Timer {
        id: settle

        interval: 200
        onTriggered: root.write()
    }

    function c(role: string, fallback: string): string {
        return colors[role] ?? fallback;
    }

    // `a` drawn `t` of the way to `b` (hex colours).
    function mix(a: string, b: string, t: real): string {
        const ca = Qt.color(a), cb = Qt.color(b);
        const h = v => Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16).padStart(2, "0");
        return `#${h(ca.r + (cb.r - ca.r) * t)}${h(ca.g + (cb.g - ca.g) * t)}${h(ca.b + (cb.b - ca.b) * t)}`;
    }

    // A wallpaper colour toned to read on the background: its hue, its
    // saturation kept in a band (a grey given a little of primary's hue),
    // its lightness brought into a band.
    function tone(hex: string, bright: bool): string {
        let col = Qt.color(hex);
        if (col.hslSaturation < 0.05)
            col = Qt.color(mix(hex, c("primary", "#d0bcff"), 0.45));
        let l = col.hslLightness;
        l = dark ? Math.max(bright ? 0.74 : 0.64, Math.min(bright ? 0.86 : 0.78, l + (bright ? 0.1 : 0))) : Math.min(bright ? 0.36 : 0.44, Math.max(bright ? 0.22 : 0.3, l - (bright ? 0.08 : 0)));
        const sat = Math.max(0.3, Math.min(0.62, col.hslSaturation));
        const out = Qt.hsla(Math.max(0, col.hslHue), sat, l, 1);
        const h = v => Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16).padStart(2, "0");
        return `#${h(out.r)}${h(out.g)}${h(out.b)}`;
    }

    // WCAG's relative luminance and contrast ratio (1 to 21).
    function luminance(hex: string): real {
        const col = Qt.color(hex);
        const lin = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        return 0.2126 * lin(col.r) + 0.7152 * lin(col.g) + 0.0722 * lin(col.b);
    }

    function contrast(a: string, b: string): real {
        const la = luminance(a), lb = luminance(b);
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
    }

    // A text colour that reads on `bg`: at least `ratio` (WCAG: 4.5 for
    // text), its lightness moved away from the background's until it does;
    // the hue kept.
    function readable(hex: string, bg: string, ratio: real): string {
        const col = Qt.color(hex);
        const up = luminance(bg) < 0.18;
        let l = col.hslLightness;
        let out = hex;
        for (let i = 0; i < 50 && contrast(out, bg) < ratio; i++) {
            l = Math.max(0, Math.min(1, l + (up ? 0.02 : -0.02)));
            const next = Qt.hsla(Math.max(0, col.hslHue), col.hslSaturation, l, 1);
            const h = v => Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16).padStart(2, "0");
            out = `#${h(next.r)}${h(next.g)}${h(next.b)}`;
            if (l <= 0 || l >= 1)
                break;
        }
        return out;
    }

    function hueGap(a: real, b: real): real {
        const d = Math.abs(a - b) % 1;
        return Math.min(d, 1 - d);
    }

    // color1-6 from the wallpaper's colours, or null (none yet): the most
    // colourful and most different of them (neither near black nor near
    // white), each put in the slot whose hue it's nearest (red, green,
    // yellow, blue, magenta, cyan) as far as the wallpaper allows.
    function fromImage(): var {
        const list = imageColors.map(h => ({
                    hex: h,
                    col: Qt.color(h)
                })).filter(x => x.col.hslLightness > 0.12 && x.col.hslLightness < 0.93);
        if (list.length < 6)
            return null;
        list.sort((a, b) => b.col.hslSaturation - a.col.hslSaturation);
        const picked = [];
        // Different hues first (colourful ones), then whatever's left.
        for (const x of list) {
            if (picked.length < 6 && x.col.hslSaturation > 0.05 && picked.every(p => hueGap(p.col.hslHue, x.col.hslHue) > 0.07))
                picked.push(x);
        }
        for (const x of list) {
            if (picked.length < 6 && !picked.includes(x))
                picked.push(x);
        }
        // Slots by the hue they stand for: each takes the nearest left.
        const slots = [0, 120, 55, 215, 300, 180].map(d => d / 360);
        const out = new Array(6);
        const left = picked.slice();
        for (let i = 0; i < 6; i++) {
            let best = 0;
            for (let j = 1; j < left.length; j++) {
                if (hueGap(left[j].col.hslHue, slots[i]) < hueGap(left[best].col.hslHue, slots[i]))
                    best = j;
            }
            out[i] = left.splice(best, 1)[0].hex;
        }
        return out;
    }

    function write(): void {
        if (!Object.keys(colors).length)
            return;
        const bg = c("surface", "#141218");
        const picked = fromImage();
        // From the scheme (matugen's template), the reds softened.
        const roles = [mix(c("error", "#f2b8b5"), c("tertiary", "#efb8c8"), 0.5), c("tertiary", "#efb8c8"), c("secondary", "#ccc2dc"), c("primary", "#d0bcff"), c("tertiary_fixed_dim", "#efb8c8"), c("secondary_fixed_dim", "#ccc2dc")];
        const rolesBright = [mix(c("error_container", "#8c1d18"), bg, 0.5), c("tertiary_container", "#633b48"), c("secondary_container", "#4a4458"), c("primary_container", "#4f378b"), c("on_secondary_fixed_variant", "#4a4458"), c("on_tertiary_fixed_variant", "#633b48")];
        // Every text colour reads on the background (WCAG 4.5:1); the
        // dim grey (color8: comments, suggestions) 3:1.
        const six = (picked ? picked.map(h => tone(h, false)) : roles).map(h => readable(h, bg, 4.5));
        const bright = (picked ? picked.map(h => tone(h, true)) : rolesBright).map(h => readable(h, bg, 4.5));
        const v = {
            font_size: fontSize,
            padding: padding,
            background: bg
        };
        // Every role of the scheme, as scheme.<role>.
        for (const [role, hex] of Object.entries(colors))
            v[`scheme.${role}`] = hex;
        // Black, white, grey: the scheme's (matugen's kitty template).
        const sixteen = [c("surface", "#141218"), ...six, readable(c("on_surface", "#e6e0e9"), bg, 4.5), readable(c("surface_variant", "#49454f"), bg, 3), ...bright, readable(c("on_surface_variant", "#cac4d0"), bg, 4.5)];
        sixteen.forEach((hex, i) => v[`color${i}`] = hex);
        values = v;
    }

    // What templates/kitty.conf is filled with.
    property var values: ({})

    TemplateFile {
        template: "kitty.conf"
        output: root.path
        values: root.values
        onWritten: {
            reload.running = false;
            reload.running = true;
        }
    }

    // Open kittys read their config again.
    Process {
        id: reload

        command: ["sh", "-c", 'mkdir -p "$(dirname "$1")"; pkill -USR1 -x ".kitty-wrapped|kitty" || true', "sh", root.path]
    }
}
