#!/usr/bin/env python3
"""Kirin screenshots: frozen area/window selection and decorated RGBA windows."""
import argparse
import fcntl
import json
import math
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
from datetime import datetime


def run(*args, **kwargs):
    if kwargs.get('capture_output') or 'stderr' in kwargs:
        return subprocess.run(args, check=True, **kwargs)
    # wl-copy forks a clipboard owner which can inherit stderr. A pipe
    # makes communicate() wait for that daemon indefinitely, even after
    # the original command exits. A regular file still captures failures.
    with tempfile.TemporaryFile() as errors:
        try:
            return subprocess.run(args, check=True, stderr=errors, **kwargs)
        except subprocess.CalledProcessError as error:
            errors.seek(0)
            error.stderr = errors.read()
            raise


def hypr(command):
    return json.loads(run('hyprctl', command, '-j', capture_output=True, text=True).stdout)


def decorated_windows(directory):
    """Ask our plugin for actual extents, not a guessed titlebar height."""
    target = directory / 'windows.tsv'
    script = (
        'local windows = hl.plugin.hyprbars.screenshot_windows(); local f = assert(io.open(' + json.dumps(str(target)) + ', "w")); '
        'for _, w in ipairs(windows) do '
        'f:write(string.format("%s\\t%.8f\\t%.8f\\t%.8f\\t%.8f\\t%.8f\\t%.8f\\n", '
        'w.address, w.x, w.y, w.width, w.height, w.radius, w.power)) end; f:close()'
    )
    run('hyprctl', 'eval', script, capture_output=True, text=True)
    if not target.exists():
        raise RuntimeError('Rebuild kirin-bars: the screenshot geometry API is unavailable')
    result = {}
    for line in target.read_text().splitlines():
        address, *values = line.split('\t')
        result[address] = tuple(map(float, values))
    return result


def bounds(geometry):
    x, y, width, height, *_ = geometry
    left, top = math.floor(x), math.floor(y)
    return left, top, math.ceil(x + width) - left, math.ceil(y + height) - top


def geometry_text(rect):
    x, y, width, height = rect
    return f'{x},{y} {width}x{height}'


def visible_clients(clients, monitors):
    def keys(workspace):
        # Unmapped/changing clients can have an empty workspace object.
        # Some Hyprland versions expose only its name in client records.
        if not isinstance(workspace, dict):
            return set()
        result = set()
        if workspace.get('id') not in (None, 0):
            result.add(('id', workspace['id']))
        if workspace.get('name'):
            result.add(('name', workspace['name']))
        return result

    visible = set()
    for monitor in monitors:
        visible.update(keys(monitor.get('activeWorkspace')))
        visible.update(keys(monitor.get('specialWorkspace')))
    fullscreen = set()
    for client in clients:
        if client.get('fullscreen', 0) >= 2:
            fullscreen.update(keys(client.get('workspace')))
    return [c for c in clients if c.get('mapped', True) and not c.get('hidden', False)
            and (c.get('pinned') or keys(c.get('workspace')) & visible)
            and (not keys(c.get('workspace')) & fullscreen or c.get('fullscreen', 0) >= 2)]


def pixel_crop(rect, origin, scale):
    x, y, width, height = rect
    left = round((x - origin[0]) * scale)
    top = round((y - origin[1]) * scale)
    return left, top, round((x + width - origin[0]) * scale) - left, round((y + height - origin[1]) * scale) - top


def mask_polygon(width, height, radius, power):
    """Hyprland's superellipse corners, rasterized with antialiasing by magick."""
    radius = min(max(0, radius), width / 2, height / 2)
    power = max(1, power)
    if radius == 0:
        return ''
    points = []
    for cx, cy, start in [(radius, radius, 180), (width-radius, radius, 270),
                          (width-radius, height-radius, 0), (radius, height-radius, 90)]:
        for step in range(33):
            angle = math.radians(start + step * 90 / 32)
            cosine, sine = math.cos(angle), math.sin(angle)
            x = cx + radius * math.copysign(abs(cosine) ** (2 / power), cosine)
            y = cy + radius * math.copysign(abs(sine) ** (2 / power), sine)
            points.append(f'{x-.5:.5f},{y-.5:.5f}')
    return 'polygon ' + ' '.join(points)


def window_bounds(geometry):
    # Trim the outer antialiased pixel which can contain desktop colour.
    x, y, width, height = bounds(geometry)
    inset = min(1, (width - 1) // 2, (height - 1) // 2)
    return x + inset, y + inset, width - inset * 2, height - inset * 2


def select_region(directory, rectangles, metrics, clients, monitors, scale):
    answer = directory / 'selection'
    data = []
    for client in sorted(clients, key=lambda c: c.get('focusHistoryID', 1000000)):
        address = client['address']
        if address not in rectangles:
            continue
        x, y, width, height = rectangles[address]
        data.append(dict(address=address, x=x, y=y, width=width, height=height,
                         radius=max(0, metrics[address][4] - 1), power=metrics[address][5]))
    payload = dict(windows=data, background=(directory / 'desktop.png').as_uri(),
                   origin=dict(x=min(m['x'] for m in monitors), y=min(m['y'] for m in monitors)),
                   scale=scale)
    environment = dict(os.environ)
    environment.pop('LD_LIBRARY_PATH', None)
    run('qs', '-c', 'kirin', 'ipc', 'call', 'screenshot', 'open', str(answer), json.dumps(payload),
        env=environment, capture_output=True, text=True, timeout=5)
    try:
        deadline = time.monotonic() + 120
        while time.monotonic() < deadline:
            if answer.exists():
                return answer.read_text().strip()
            time.sleep(.05)
        raise RuntimeError('Screenshot selection timed out')
    finally:
        subprocess.run(['qs', '-c', 'kirin', 'ipc', 'call', 'screenshot', 'cancel'],
                       env=environment, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)


def screenshot(mode):
    monitors = hypr('monitors')
    if not monitors:
        raise RuntimeError('No active outputs')
    with tempfile.TemporaryDirectory(prefix='kirin-shot-') as name:
        directory = Path(name)
        output = directory / 'result.png'
        if mode == 'output':
            monitor = next((m for m in monitors if m.get('focused')), monitors[0])
            run('grim', '-o', monitor['name'], str(output))
        else:
            clients = visible_clients(hypr('clients'), monitors)
            metrics = decorated_windows(directory)
            rectangles = {c['address']: window_bounds(metrics[c['address']]) for c in clients if c['address'] in metrics}
            # grim uses global logical geometry and one explicit pixel scale.
            scale = max(m.get('scale', 1) for m in monitors)
            origin = (min(m['x'] for m in monitors), min(m['y'] for m in monitors))
            raw = directory / 'desktop.png'
            run('grim', '-s', str(scale), str(raw))
            selection = select_region(directory, rectangles, metrics, clients, monitors, scale)
            if not selection:
                return
            geometry, _, label = selection.partition('|')
            position, size = geometry.split()
            x, y = map(int, position.split(','))
            width, height = map(int, size.split('x'))
            rect = (x, y, width, height)
            # A drag remains a rectangular area, even if it happens to
            # match a window. Only a labelled click gets an alpha mask.
            is_window = label in rectangles and rect == rectangles[label]
            if width <= 0 or height <= 0:
                return
            px, py, pw, ph = pixel_crop(rect, origin, scale)
            desktop_width, desktop_height = map(int, run('magick', 'identify', '-format', '%w %h', str(raw), capture_output=True, text=True).stdout.split())
            left, top = max(0, px), max(0, py)
            right, bottom = min(desktop_width, px + pw), min(desktop_height, py + ph)
            if right <= left or bottom <= top:
                raise RuntimeError('The selected window is outside the desktop')
            # Preserve exact window dimensions even when partly offscreen.
            run('magick', '-size', f'{pw}x{ph}', 'xc:none', '(', str(raw),
                '-crop', f'{right-left}x{bottom-top}+{left}+{top}', '+repage', ')',
                '-geometry', f'+{left-px}+{top-py}', '-compose', 'Over', '-composite', str(output))
            if is_window:
                radius, power = metrics[label][4:]
                polygon = mask_polygon(pw, ph, max(0, radius - 1) * scale, power)
                if polygon:
                    mask = directory / 'mask.png'
                    run('magick', '-size', f'{pw}x{ph}', 'xc:black', '-fill', 'white', '-draw', polygon, str(mask))
                    run('magick', str(output), '(', str(mask), '-alpha', 'Copy', ')', '-compose', 'DstIn', '-composite', str(output))
        folder = Path.home() / 'Pictures/Screenshots'
        folder.mkdir(parents=True, exist_ok=True)
        target = folder / (datetime.now().strftime('%Y-%m-%d_%H-%M-%S_%f') + '.png')
        target.write_bytes(output.read_bytes())
        with target.open('rb') as image:
            run('wl-copy', '--type', 'image/png', stdin=image, timeout=10)
        subprocess.run(['notify-send', '-a', 'Kirin screenshot', '-i', str(target), 'Screenshot saved and copied', str(target)], check=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['area', 'output'], nargs='?', default='area')
    args = parser.parse_args()
    runtime = Path(os.environ.get('XDG_RUNTIME_DIR', tempfile.gettempdir()))
    # Concurrent shortcuts must not leave multiple selectors/freezers behind.
    with (runtime / f'kirin-screenshot-{os.getuid()}.lock').open('a+') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            message = 'Another screenshot is still running. Finish or cancel its selection first.'
            print(message, file=sys.stderr, flush=True)
            subprocess.run(['notify-send', '-a', 'Kirin screenshot', 'Screenshot busy', message], check=False, timeout=5)
            return
        lock.seek(0)
        lock.truncate()
        lock.write(str(os.getpid()))
        lock.flush()
        def interrupted(signum, frame):
            raise KeyboardInterrupt
        signal.signal(signal.SIGTERM, interrupted)
        try:
            screenshot(args.mode)
        except KeyboardInterrupt:
            return
        except (OSError, ValueError, KeyError, TypeError, RuntimeError, subprocess.SubprocessError) as error:
            details = []
            # hyprctl reports Lua evaluation errors on stdout, not stderr.
            for stream in ('stdout', 'stderr'):
                detail = getattr(error, stream, '') or ''
                if isinstance(detail, bytes):
                    detail = detail.decode(errors='replace')
                if detail.strip():
                    details.append(detail.strip())
            message = str(error) + ('\n' + '\n'.join(details) if details else '')
            print(message, file=sys.stderr, flush=True)
            subprocess.run(['notify-send', '-a', 'Kirin screenshot', '-u', 'critical', 'Screenshot failed', message], check=False)
            raise SystemExit(1)


if __name__ == '__main__':
    main()
