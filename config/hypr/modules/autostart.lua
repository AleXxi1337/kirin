-- The cursor: Bibata Modern Ice (installed by kirin: install/manifest.toml).
-- An XCursor theme: Hyprland falls back to it from hyprcursor; apps take it
-- from XCURSOR_* (Qt, XWayland) or from GNOME's settings (GTK).
local cursor_theme, cursor_size = "Bibata-Modern-Ice", 24
hl.env("XCURSOR_THEME", cursor_theme)
hl.env("XCURSOR_SIZE", tostring(cursor_size))
hl.env("HYPRCURSOR_THEME", cursor_theme)
hl.env("HYPRCURSOR_SIZE", tostring(cursor_size))

-- Qt apps ask the desktop portal for the system's light/dark mode (kirin's,
-- services/Gtk.qml writes it), and open its file dialogs; without it Qt's
-- generic theme on Hyprland has no mode to tell them.
hl.env("QT_QPA_PLATFORMTHEME", "xdgdesktopportal")

hl.on("hyprland.start", function()
	hl.exec_cmd(string.format("hyprctl setcursor %s %d", cursor_theme, cursor_size))
	hl.exec_cmd(string.format(
		[[command -v dconf >/dev/null && dconf write /org/gnome/desktop/interface/cursor-theme "'%s'" && dconf write /org/gnome/desktop/interface/cursor-size %d]],
		cursor_theme, cursor_size))
	-- No polkit agent here: kirin is it (quickshell modules/polkit).
	hl.exec_cmd("udiskie")
	-- The session starts locked: kirin, told it's the login by a file it
	-- reads and removes at once, starts black, behind its lock screen
	-- (modules/lock/Lock.qml). Restarted later, it doesn't lock.
	hl.exec_cmd([[sh -c 'echo 1 > "$XDG_RUNTIME_DIR/kirin-login"; exec qs -c kirin']])
end)
