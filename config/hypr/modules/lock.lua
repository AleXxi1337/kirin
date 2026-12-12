-- kirin's lock screen is see-through (misc.session_lock_xray): the desktop
-- under it shows, and before locking every monitor moves to an empty
-- workspace (name:kirin-lock-<monitor>), so it's only the wallpaper. A
-- window an app opens meanwhile would land there, in sight: it's sent at
-- once to the workspace its monitor showed before locking.
--
-- kirin calls kirin_lock_guard({ [monitor] = workspace, ... }) on locking
-- and kirin_lock_guard(nil) on unlocking, and when it starts unlocked:
-- then anything left on the lock workspaces comes back.

local homes = nil
local restoring = false
local state_file = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/kirin-lock-homes.lua"

-- Config reloads replace this module while the session lock stays alive.
-- Preserve its destinations so app activation cannot abandon the lock guard.
do
	local ok, saved = pcall(dofile, state_file)
	if ok and type(saved) == "table" then homes = saved end
end

local function save_homes()
	if not homes then os.remove(state_file); return end
	local file = io.open(state_file, "w")
	if not file then return end
	file:write("return {\n")
	for monitor, workspace in pairs(homes) do
		file:write(string.format("[%q] = %q,\n", monitor, tostring(workspace)))
	end
	file:write("}\n")
	file:close()
end

-- Window-mode workspace enforcement must wait through both transitions.
function kirin_lock_active()
	return homes ~= nil or restoring
end

local function is_lock(ws)
	return ws ~= nil and ws.name ~= nil and ws.name:find("^kirin%-lock") ~= nil
end

-- Not locked: no monitor stays on a lock workspace, no window on one.
-- (kirin forgets where the monitors were if the shell restarts while
-- locked; Hyprland forgets the map if its config reloads meanwhile.)
local function sweep()
	for _, m in ipairs(hl.get_monitors()) do
		if is_lock(hl.get_active_workspace(m.name)) then
			-- The monitor's own lowest workspace, else 1.
			local back = nil
			for _, ws in ipairs(hl.get_workspaces()) do
				if not is_lock(ws) and ws.id and ws.id > 0 and ws.monitor and ws.monitor.name == m.name then
					if not back or ws.id < back then back = ws.id end
				end
			end
			hl.dispatch(hl.dsp.focus({ monitor = m.name }))
			hl.dispatch(hl.dsp.focus({ workspace = back or 1 }))
		end
	end
	for _, w in ipairs(hl.get_windows()) do
		if is_lock(w.workspace) then
			local mon = w.monitor and w.monitor.name
			local ws = mon and hl.get_active_workspace(mon)
			local to = (ws and not is_lock(ws) and ws.id) or 1
			hl.dispatch(hl.dsp.window.move({ workspace = to, window = w, follow = false }))
		end
	end
end

function kirin_lock_restore(map, focus)
	local saved = map or homes or {}
	homes = nil
	restoring = true
	save_homes()
	local ok, err = xpcall(function()
		local connected = {}
		for _, m in ipairs(hl.get_monitors()) do
			connected[m.name] = true
			local ws = saved[m.name]
			if ws and not tostring(ws):find("kirin%-lock") then
				hl.dispatch(hl.dsp.focus({ monitor = m.name }))
				hl.dispatch(hl.dsp.focus({ workspace = ws }))
			end
		end
		-- Only monitors without a saved destination need a fallback. Also
		-- rescue windows accidentally left on a lock workspace.
		sweep()
		if focus and connected[focus] then
			hl.dispatch(hl.dsp.focus({ monitor = focus }))
		end
	end, debug.traceback)
	restoring = false
	if kirin_window_desktops_restored then kirin_window_desktops_restored() end
	if not ok then error(err) end
end

function kirin_lock_guard(map)
	if map then
		homes = map
		save_homes()
	else
		kirin_lock_restore()
	end
end

local function guard(w)
	if not homes or not w then return end
	local ws = w.workspace
	if not ws or not ws.name or not ws.name:find("^kirin%-lock") then return end
	local mon = w.monitor and w.monitor.name
	local home = (mon and homes[mon]) or select(2, next(homes))
	if not home then return end
	hl.dispatch(hl.dsp.window.move({ workspace = home, window = w, follow = false }))
end

-- Focus follows a new window (or an app asking for it) to its workspace:
-- while locked, every monitor goes straight back to its empty one.
local function stay()
	if restoring then return end
	if not homes then
		-- App activation can expose an orphaned lock workspace from an
		-- earlier failed unlock. Recover only those windows, never minimized.
		for _, w in ipairs(hl.get_windows()) do
			if is_lock(w.workspace) then kirin_lock_restore(); return end
		end
		for _, m in ipairs(hl.get_monitors()) do
			if is_lock(hl.get_active_workspace(m.name)) then kirin_lock_restore(); return end
		end
		return
	end
	for _, m in ipairs(hl.get_monitors()) do
		local ws = hl.get_active_workspace(m.name)
		if ws and not (ws.name or ""):find("^kirin%-lock") then
			hl.dispatch(hl.dsp.focus({ monitor = m.name }))
			hl.dispatch(hl.dsp.focus({ workspace = "name:kirin-lock-" .. m.name }))
		end
	end
end

hl.on("workspace.active", stay)

-- Early, before it's drawn; again once open, in case it had no workspace yet.
hl.on("window.open_early", guard)
hl.on("window.open", guard)
