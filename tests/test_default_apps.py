"""Default-app changes in a disposable XDG home, using the real MIME tools."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import shutil
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "config/quickshell/kirin/scripts/default_apps.py"
spec = importlib.util.spec_from_file_location("default_apps", SCRIPT)
defaults = importlib.util.module_from_spec(spec)
spec.loader.exec_module(defaults)


class DefaultAppsTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.config = self.root / "config"
        self.data = self.root / "data"
        self.system = self.root / "system"
        self.config.mkdir()
        self.environment = patch.dict(os.environ, {
            "HOME": str(self.root), "XDG_CONFIG_HOME": str(self.config),
            "XDG_DATA_HOME": str(self.data), "XDG_DATA_DIRS": str(self.system),
            "XDG_CONFIG_DIRS": str(self.root / "etc"),
            "XDG_CACHE_HOME": str(self.root / "cache"),
            "XDG_CURRENT_DESKTOP": "KirinTest", "LANG": "C", "LC_ALL": "C",
        })
        self.environment.start()
        self.addCleanup(self.environment.stop)
        self.entry("kirin-test-viewer.desktop", "image/png;image/jpeg;", "Graphics;")
        self.entry("kirin-test-pdf.desktop", "application/pdf;", "Office;")
        self.entry("kirin-test-editor.desktop", "text/plain;text/markdown;text/csv;text/html;application/json;application/javascript;", "TextEditor;")
        self.entry("kirin-test-terminal.desktop", "", "TerminalEmulator;", "X-TerminalArgExec=-e\n")

    def entry(self, app_id, types="", categories="", extra="", base=None):
        path = (base or self.data) / "applications" / app_id
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("[Desktop Entry]\nType=Application\nName=Test " + app_id
                        + "\nExec=" + shutil.which("true") + "\nMimeType=" + types + "\nCategories=" + categories + "\n" + extra)
        return path

    def mime_file(self):
        return (self.config / "mimeapps.list").read_text()

    def test_installed_apps_honor_hidden_override_and_tryexec(self):
        self.entry("masked.desktop", "image/png;", base=self.system)
        self.entry("masked.desktop", extra="Hidden=true\n")
        self.entry("unavailable.desktop", extra="TryExec=/kirin-test/missing-executable\n")
        self.entry("nested/app.desktop", "image/png;", extra="Name[ru]=Просмотр % файлов\n")
        with patch.dict(os.environ, {"LC_ALL": "ru_RU.UTF-8"}):
            apps = defaults.desktop_apps()
        self.assertNotIn("masked.desktop", apps)
        self.assertNotIn("unavailable.desktop", apps)
        self.assertEqual(apps["nested-app.desktop"]["name"], "Просмотр % файлов")

    def test_image_choice_changes_supported_formats_and_preserves_other_defaults(self):
        (self.config / "mimeapps.list").write_text(
            "[Default Applications]\napplication/pdf=kirin-test-pdf.desktop;\n"
            "image/svg+xml=other-svg.desktop;\nx-scheme-handler/custom=custom.desktop;\n")
        defaults.apply_choice("images", "kirin-test-viewer.desktop")
        text = self.mime_file()
        self.assertIn("image/png=kirin-test-viewer.desktop", text)
        self.assertIn("image/jpeg=kirin-test-viewer.desktop", text)
        self.assertIn("application/pdf=kirin-test-pdf.desktop", text)
        self.assertIn("image/svg+xml=other-svg.desktop", text)
        self.assertIn("x-scheme-handler/custom=custom.desktop", text)
        group = next(g for g in defaults.status()["groups"] if g["id"] == "images")
        self.assertEqual(group["current"], "kirin-test-viewer.desktop")

    def test_text_choice_does_not_take_over_browser_or_spreadsheets(self):
        defaults.apply_choice("text", "kirin-test-editor.desktop")
        text = self.mime_file()
        self.assertIn("text/markdown=kirin-test-editor.desktop", text)
        self.assertIn("application/json=kirin-test-editor.desktop", text)
        self.assertIn("application/javascript=kirin-test-editor.desktop", text)
        self.assertNotIn("text/html=", text)
        self.assertNotIn("text/csv=", text)

    def test_desktop_specific_defaults_keep_priority_and_other_sections(self):
        path = self.config / "kirintest-mimeapps.list"
        original = ("# My preferences\n[Default Applications]\nimage/png=old.desktop;\n"
                    "application/pdf=kirin-test-pdf.desktop;\n\n[Removed Associations]\n"
                    "image/png=unwanted.desktop;\n")
        path.write_text(original)
        defaults.apply_choice("images", "kirin-test-viewer.desktop")
        text = path.read_text()
        self.assertIn("# My preferences", text)
        self.assertIn("image/png=kirin-test-viewer.desktop;", text)
        self.assertIn("[Removed Associations]\nimage/png=unwanted.desktop;", text)
        self.assertIn("application/pdf=kirin-test-pdf.desktop;", text)
        self.assertFalse((self.config / "mimeapps.list").exists())

    def test_incompatible_or_missing_application_cannot_change_defaults(self):
        for app_id in ["missing.desktop", "kirin-test-pdf.desktop"]:
            with self.assertRaises(ValueError):
                defaults.apply_choice("images", app_id)
        self.assertFalse((self.config / "mimeapps.list").exists())

    def test_terminal_preference_overrides_desktop_list_and_preserves_comments(self):
        path = self.config / "kirintest-xdg-terminals.list"
        path.write_text("# Custom fallbacks\nold.desktop\n-other.desktop\n")
        defaults.apply_choice("terminal", "kirin-test-terminal.desktop")
        self.assertEqual(path.read_text().splitlines(), [
            "kirin-test-terminal.desktop", "# Custom fallbacks", "old.desktop", "-other.desktop"])
        self.assertFalse((self.config / "xdg-terminals.list").exists())

    def test_cli_reports_errors_as_json(self):
        result = subprocess.run(["python3", str(SCRIPT), "set", "pdf", "missing.desktop"],
                                capture_output=True, text=True, timeout=20)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("error", json.loads(result.stdout))


if __name__ == "__main__":
    unittest.main()
