hl.window_rule({
	name = "suppress-maximize-events",
	match = { class = ".*" },
	suppress_event = "maximize",
})

hl.window_rule({
	name = "fix-xwayland-drags",
	match = {
		class = "^$",
		title = "^$",
		xwayland = true,
		float = true,
		fullscreen = false,
		pin = false,
	},
	no_focus = true,
})

hl.window_rule({
	name = "move-hyprland-run",
	match = { class = "hyprland-run" },
	move = "20 monitor_h-120",
	float = true,
})


hl.window_rule({
	name = "nautilus",
	match = { class = "org.gnome.Nautilus" },
	size = "900 600",
	center = true,
})

hl.layer_rule({
	name = "slurp-no-anim",
	match = { namespace = "^selection$" },
	no_anim = true,
})

hl.layer_rule({
	name = "grimblast-freeze-no-anim",
	match = { namespace = "^hyprpicker$" },
	no_anim = true,
})

-- kirin's settings window is an ordinary window: tiled, no rule.

-- The launcher animates itself.
hl.layer_rule({
	name = "kirin-launcher-no-anim",
	match = { namespace = "^kirin-launcher$" },
	no_anim = true,
})

-- So does kirin's password prompt (its dimming fades in by itself).
hl.layer_rule({
	name = "kirin-polkit-no-anim",
	match = { namespace = "^kirin-polkit$" },
	no_anim = true,
})

-- And the screen sharing picker.
hl.layer_rule({
	name = "kirin-share-picker-no-anim",
	match = { namespace = "^kirin-share-picker$" },
	no_anim = true,
})

-- So do the bar's cards.
hl.layer_rule({
	name = "kirin-bar-card-no-anim",
	match = { namespace = "^kirin-bar-card$" },
	no_anim = true,
})

-- Screenshot selection draws its own rounded outline over the frozen frame.
hl.layer_rule({
    name = "kirin-screenshot-no-anim",
    match = { namespace = "^kirin-screenshot$" },
    no_anim = true,
})
