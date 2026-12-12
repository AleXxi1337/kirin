"""Screenshot geometry and image pipeline tests; no desktop interaction."""
import importlib.util
import os
import signal
import sys
import time
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('screenshot', ROOT / 'config/quickshell/kirin/scripts/screenshot.py')
shot = importlib.util.module_from_spec(spec)
spec.loader.exec_module(shot)


class ProcessTests(unittest.TestCase):
    def test_daemon_inheriting_stderr_does_not_block_capture(self):
        # Exercise the real subprocess wrapper, not a wl-copy mock.
        with tempfile.TemporaryDirectory() as directory:
            pidfile = Path(directory) / 'child.pid'
            code = (
                'import os,time,pathlib; pid=os.fork(); '
                'pathlib.Path(' + repr(str(pidfile)) + ').write_text(str(pid)) if pid else None; '
                'time.sleep(5) if pid == 0 else None; os._exit(0)'
            )
            child = None
            try:
                start = time.monotonic()
                shot.run(sys.executable, '-c', code, timeout=2)
                self.assertLess(time.monotonic() - start, 1.5)
            finally:
                if pidfile.exists():
                    child = int(pidfile.read_text())
                    try:
                        os.kill(child, signal.SIGTERM)
                    except ProcessLookupError:
                        pass

    def test_command_error_keeps_stderr(self):
        with self.assertRaises(subprocess.CalledProcessError) as caught:
            shot.run(sys.executable, '-c', 'import sys; sys.stderr.write("test failure"); sys.exit(3)')
        self.assertIn(b'test failure', caught.exception.stderr)


class GeometryTests(unittest.TestCase):
    def test_clients_with_missing_workspace_id(self):
        monitors = [{'activeWorkspace': {'id': 1, 'name': '1'}}]
        clients = [
            {'address': 'empty', 'workspace': {}},
            {'address': 'missing'},
            {'address': 'null', 'workspace': None},
            {'address': 'by-name', 'workspace': {'name': '1'}},
            {'address': 'by-id', 'workspace': {'id': 1}},
            {'address': 'other', 'workspace': {'name': '2'}},
        ]
        self.assertEqual([c['address'] for c in shot.visible_clients(clients, monitors)], ['by-name', 'by-id'])

    def test_window_crop_trims_only_the_outer_pixel(self):
        self.assertEqual(shot.window_bounds((20, 10, 100, 100, 16, 2)), (21, 11, 98, 98))
        self.assertEqual(shot.window_bounds((0, 0, 1, 1, 0, 2)), (0, 0, 1, 1))

    def test_fractional_bounds_and_negative_monitor_origin(self):
        self.assertEqual(shot.bounds((-100.5, -20.5, 90.2, 70.2)), (-101, -21, 91, 71))
        self.assertEqual(shot.pixel_crop((-100, -20, 100, 80), (-1920, -1080), 1.5), (2730, 1590, 150, 120))

    def test_hidden_and_inactive_windows_are_not_candidates(self):
        monitors = [{'activeWorkspace': {'id': 1}, 'specialWorkspace': {'id': 0}}]
        clients = [{'address': str(i), 'workspace': {'id': i}} for i in [1, 2]]
        clients.append({'address': 'hidden', 'workspace': {'id': 1}, 'hidden': True})
        self.assertEqual([c['address'] for c in shot.visible_clients(clients, monitors)], ['1'])


@unittest.skipUnless(shutil.which('magick'), 'ImageMagick is required for PNG checks')
class PipelineTests(unittest.TestCase):
    def capture(self, selection, mode="area"):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        home = Path(directory.name)
        calls = []
        freezer = type('Freezer', (), {'poll': lambda self: None, 'terminate': lambda self: calls.append('terminate'), 'wait': lambda self, **kw: 0})()
        def run(*args, **kwargs):
            if args[0] == 'grim':
                return subprocess.run(['magick', '-size', '200x160', 'xc:green', '-fill', 'red', '-draw', 'rectangle 20,30 119,109', '-fill', 'blue', '-draw', 'rectangle 20,10 119,29', args[-1]], check=True)
            if args[0] == 'wl-copy':
                calls.append(kwargs['stdin'].read())
                return subprocess.CompletedProcess(args, 0)
            return subprocess.run(args, check=True, **kwargs)
        def selector(directory, rectangles, metrics, clients, monitors, scale):
            self.assertEqual(rectangles['0x1'], (21, 11, 98, 98))
            return selection or ''
        def metrics(directory):
            return {'0x1': (20, 10, 100, 100, 16, 2)}
        def hypr(command):
            if command == 'monitors':
                return [{'name': 'main', 'x': 0, 'y': 0, 'scale': 1, 'focused': True, 'activeWorkspace': {'id': 1}}]
            return [{'address': '0x1', 'workspace': {'id': 1}}]
        # Popen is shared with subprocess.run; intercept only the freezer.
        original_popen = subprocess.Popen
        def spawn(args, *a, **kw):
            return freezer if args[0] == 'hyprpicker' else original_popen(args, *a, **kw)
        original_run = subprocess.run
        def notify(args, *a, **kw):
            return subprocess.CompletedProcess(args, 0) if args[0] == 'notify-send' else original_run(args, *a, **kw)
        with patch.object(shot, 'run', run), patch.object(shot, 'hypr', hypr), patch.object(shot, 'decorated_windows', metrics), patch.object(shot, 'select_region', selector), patch.object(shot.subprocess, 'Popen', side_effect=spawn), patch.object(shot.subprocess, 'run', side_effect=notify), patch.object(shot.Path, 'home', return_value=home), patch.object(shot.time, 'sleep'):
            shot.screenshot(mode)
        self.assertNotIn('terminate', calls)
        return list((home / 'Pictures/Screenshots').glob('*.png')), calls

    def pixel(self, path, x, y):
        return subprocess.check_output(['magick', str(path), '-format', f'%[pixel:p{{{x},{y}}}]', 'info:'], text=True)

    def test_window_keeps_titlebar_and_has_transparent_corners(self):
        files, calls = self.capture('21,11 98x98|0x1')
        self.assertEqual(len(files), 1)
        self.assertEqual(subprocess.check_output(['magick', 'identify', '-format', '%wx%h', str(files[0])], text=True), '98x98')
        self.assertIn('0)', self.pixel(files[0], 0, 0))
        self.assertIn('0,0,255', self.pixel(files[0], 50, 5))
        self.assertIn('255,0,0', self.pixel(files[0], 50, 50))
        self.assertTrue(any(isinstance(c, bytes) and c.startswith(b'\x89PNG') for c in calls))

    def test_area_stays_rectangular(self):
        files, _ = self.capture('20,10 100x100|')
        self.assertNotIn(',0)', self.pixel(files[0], 0, 0))

    def test_screen_capture_remains_unmasked(self):
        files, calls = self.capture('', mode='output')
        self.assertEqual(subprocess.check_output(['magick', 'identify', '-format', '%wx%h', str(files[0])], text=True), '200x160')
        self.assertNotIn('terminate', calls)

    def test_cancel_leaves_no_file_or_clipboard(self):
        files, calls = self.capture(None)
        self.assertEqual(files, [])
        self.assertFalse(any(isinstance(c, bytes) for c in calls))


if __name__ == '__main__':
    unittest.main()
