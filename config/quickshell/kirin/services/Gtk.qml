pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.components

// GTK apps in kirin's colours, shapes and mode. The look is libadwaita's
// (GTK 4) and adw-gtk3's, its copy for GTK 3 (install/manifest.toml); written
// over it to ~/.config/gtk-{3,4}.0/kirin.css (and kirin-shapes.css, which
// it imports), which gtk.css there imports (config/gtk-*.0, linked by
// `kirin init`; yours to add to). The CSS is in templates/ (gtk3.css,
// gtk4.css, gtk-shapes.css); the values it's filled with are worked out here:
//   - the scheme's colours (Scheme) as libadwaita's named colours;
//   - kirin's shapes: pill buttons and sidebar rows, cards and lists as its
//     settings' sections, menus and dialogs as its cards, windows as
//     Hyprland rounds them; all following the rounding setting.
// The theme, the mode, icons, kirin's font and the window buttons go to GNOME's
// settings (dconf), which GTK and the settings portal read: no window
// buttons ever (windows close with kirin's titlebars or keys).
//
// GTK apps read their CSS once: setting the theme (GTK 3) and the colour
// scheme (GTK 4) to another and back makes them read it anew, so new
// colours (another wallpaper) show in open apps too.
Singleton {
    id: root

    readonly property bool dark: Config.appearance.mode !== "light"
    readonly property var colors: Scheme.colors
    // Shapes: kirin's (Theme.rounding, with the rounding setting) and the
    // windows' (Hyprland's decoration:rounding).
    readonly property var radii: ({
            small: Theme.rounding.small,
            medium: Theme.rounding.medium,
            large: Theme.rounding.large,
            card: Theme.rounding.card,
            dialog: Theme.rounding.extraLarge,
            window: HyprLook.rounding
        })
    // Windows mode: kirin's titlebars over the windows.
    readonly property bool titled: WindowMode.windows
    // kirin's font and size (Settings → Appearance; 8.5pt by default), as
    // Pango names it: "Family Size".
    readonly property string font: `${Config.appearance.fontFamily || "Sans"} ${Math.max(6, Config.appearance.fontSize || 8.5)}`
    readonly property string configDir: Quickshell.env("XDG_CONFIG_HOME") || `${Quickshell.env("HOME")}/.config`

    // Started from shell.qml.
    readonly property bool running: true

    onDarkChanged: settle.restart()
    onColorsChanged: settle.restart()
    onRadiiChanged: settle.restart()
    onTitledChanged: settle.restart()
    onFontChanged: settle.restart()
    // The sizes in the CSS: the text size's and the spacing's.
    readonly property string sizes: `${Theme.fontScale} ${Theme.spacingScale}`
    onSizesChanged: settle.restart()
    Component.onCompleted: settle.restart()

    // Colours and mode often change together (switching mode makes a new
    // scheme): written once both have.
    Timer {
        id: settle

        interval: 150
        onTriggered: root.apply()
    }

    function c(role: string, fallback: string): string {
        return colors[role] ?? fallback;
    }

    // libadwaita's named colours (GTK 4, and adw-gtk3 for GTK 3) from the
    // Material roles.
    function named(): var {
        // Windows and kirin's titlebars share the terminal's background.
        const base = c("surface", "#141218");
        const view = root.titled ? base : c("surface_container_low", "#1d1b20");
        const bar = root.titled ? base : c("surface_container", "#211f26");
        return {
            accent_color: c("primary", "#d0bcff"),
            accent_bg_color: c("primary", "#d0bcff"),
            accent_fg_color: c("on_primary", "#381e72"),
            destructive_color: c("error", "#f2b8b5"),
            destructive_bg_color: c("error", "#f2b8b5"),
            destructive_fg_color: c("on_error", "#601410"),
            window_bg_color: base,
            window_fg_color: c("on_surface", "#e6e0e9"),
            view_bg_color: view,
            view_fg_color: c("on_surface", "#e6e0e9"),
            headerbar_bg_color: bar,
            headerbar_fg_color: c("on_surface", "#e6e0e9"),
            headerbar_backdrop_color: base,
            sidebar_bg_color: c("surface_container_low", "#1d1b20"),
            sidebar_fg_color: c("on_surface", "#e6e0e9"),
            sidebar_backdrop_color: c("surface", "#141218"),
            secondary_sidebar_bg_color: c("surface_container_low", "#1d1b20"),
            secondary_sidebar_fg_color: c("on_surface", "#e6e0e9"),
            card_bg_color: c("surface_container", "#211f26"),
            card_fg_color: c("on_surface", "#e6e0e9"),
            dialog_bg_color: c("surface_container_high", "#2b2930"),
            dialog_fg_color: c("on_surface", "#e6e0e9"),
            popover_bg_color: c("surface_container_high", "#2b2930"),
            popover_fg_color: c("on_surface", "#e6e0e9"),
            thumbnail_bg_color: c("surface_container_high", "#2b2930"),
            thumbnail_fg_color: c("on_surface", "#e6e0e9")
        };
    }

    // What templates/gtk3.css, gtk4.css and gtk-shapes.css are filled with:
    // adw.<name> (the named colours), scheme.<role>, radius.<size>, and
    // the sizes of sliders and Files' sidebar.
    property var values: ({})

    function apply(): void {
        if (!Object.keys(colors).length)
            return;
        const v = {};
        for (const [name, hex] of Object.entries(named()))
            v[`adw.${name}`] = hex;
        for (const [role, hex] of Object.entries(colors))
            v[`scheme.${role}`] = hex;
        const r = radii;
        for (const [size, px] of Object.entries(r))
            v[`radius.${size}`] = px;
        // Under kirin's titlebar (windows mode) the top corners are its.
        v["radius.corners"] = root.titled ? `0 0 ${r.window}px ${r.window}px` : `${r.window}px`;
        // Sliders as kirin's (ValueSlider), with the text size.
        const track = Theme.px(16), handle = Theme.px(40);
        v["slider.track"] = track;
        v["slider.round"] = track / 2;
        v["slider.handle"] = handle;
        v["slider.over"] = Math.round((handle - track) / 2);
        // Files' sidebar and rows: the spacing setting's, half as much
        // again as the shell's (GTK's own paddings are tight beside kirin's).
        const inset = Math.max(2, Theme.sp(8 * 1.5));
        const gap = Math.max(1, Theme.sp(3 * 1.5));
        v["finder.inset"] = inset;
        v["finder.panel"] = Math.max(r.window - inset, r.small);
        v["finder.row"] = Theme.px(32);
        v["finder.row_gap"] = Math.max(1, Math.round(gap / 2));
        v["finder.gap"] = gap;
        v["finder.list_gap"] = Math.max(1, gap - 1);
        values = v;
        // The font and mode go to dconf even when the CSS stays the same.
        refresh.restart();
    }

    // Written: open apps told to read it again (once, after all four;
    // they're written a moment after the values change).
    function written(): void {
        refresh.restart();
    }

    Timer {
        id: refresh

        interval: 300
        onTriggered: {
            settings.running = false;
            settings.running = true;
        }
    }

    TemplateFile {
        template: "gtk-shapes.css"
        output: `${root.configDir}/gtk-3.0/kirin-shapes.css`
        values: root.values
        onWritten: root.written()
    }

    TemplateFile {
        template: "gtk-shapes.css"
        output: `${root.configDir}/gtk-4.0/kirin-shapes.css`
        values: root.values
        onWritten: root.written()
    }

    TemplateFile {
        template: "gtk3.css"
        output: `${root.configDir}/gtk-3.0/kirin.css`
        values: root.values
        onWritten: root.written()
    }

    TemplateFile {
        template: "gtk4.css"
        output: `${root.configDir}/gtk-4.0/kirin.css`
        values: root.values
        onWritten: root.written()
    }

    // GNOME's settings: theme, mode, icons, font; the theme set twice so
    // open GTK 3 apps read the new colours. Without dconf (not GNOME's
    // stack), nothing.
    Process {
        id: settings

        environment: ({
                THEME: root.dark ? "adw-gtk3-dark" : "adw-gtk3",
                SCHEME: root.dark ? "prefer-dark" : "prefer-light",
                ICONS: root.dark ? "Colloid-Dark" : "Colloid-Light",
                FONT: root.font
            })
        command: ["sh", "-c", `
            command -v dconf >/dev/null || exit 0
            k=/org/gnome/desktop/interface
            # The other scheme for a moment, then this one: GTK 4 apps
            # (libadwaita keeps its own theme, so the theme flip below
            # doesn't reach them) read the CSS anew only when it changes.
            # Both land in one go: no flash of the other mode.
            [ "$SCHEME" = prefer-dark ] && other=prefer-light || other=prefer-dark
            dconf write $k/color-scheme "'$other'"
            dconf write $k/color-scheme "'$SCHEME'"
            dconf write $k/icon-theme "'$ICONS'"
            dconf write $k/font-name "'$FONT'"
            dconf write /org/gnome/desktop/wm/preferences/button-layout "':'"
            dconf write $k/gtk-theme "'Adwaita'"
            sleep 0.2
            dconf write $k/gtk-theme "'$THEME'"
        `]
    }
}
