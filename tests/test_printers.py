"""CUPS response fixtures and command validation; no real jobs are submitted."""
import importlib.util
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import call, patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("printers", ROOT / "config/quickshell/kirin/scripts/printers.py")
printers = importlib.util.module_from_spec(spec)
spec.loader.exec_module(printers)

PRINTERS = """printer HP_LaserJet is idle.  enabled since Thu Dec 10 04:56:07 2026
\tDescription: Hewlett-Packard HP LaserJet
\tLocation: Local Printer
\tAlerts: none
printer Office-Printer disabled since Fri Dec 11 12:00:00 2026 -
\tDescription: Office
\tAlerts: media-empty-error
printer Active now printing Active-9. enabled since Thu Dec 10 04:56:07 2026
"""
OPTIONS = """PageSize/Media Size: A5 *Letter A4 Custom.WIDTHxHEIGHT
ColorModel/Output Mode: *Gray RGB
OutputMode/Print Quality: *Normal Draft
Unsupported/Some driver option: *Off On
"""
JOBS = """HP_LaserJet-17 user 1024 Sun Dec 13 02:10:00 2026
Office-Printer-18 someone 2048 Sun Dec 13 02:11:00 2026
"""


class PrinterTests(unittest.TestCase):
    def fake_run(self, command, payload=None):
        self.commands.append((command, payload))
        stdout = {
            ("lpstat", "-r"): "scheduler is running\n",
            ("lpstat", "-l", "-p"): PRINTERS,
            ("lpstat", "-d"): "system default destination: HP_LaserJet\n",
            ("lpstat", "-W", "not-completed", "-o"): JOBS,
            ("lpoptions", "-p", "HP_LaserJet", "-l"): OPTIONS,
        }.get(tuple(command), "")
        return subprocess.CompletedProcess(command, 0, stdout, "")

    def setUp(self):
        self.commands = []
        self.patches = [patch.object(printers, "run", side_effect=self.fake_run),
                        patch.object(printers.getpass, "getuser", return_value="user")]
        for item in self.patches:
            item.start()
            self.addCleanup(item.stop)

    def test_printer_details_and_states(self):
        rows = printers.parse_printers(PRINTERS)
        self.assertEqual([p["state"] for p in rows], ["Idle", "Paused", "Printing"])
        self.assertEqual(rows[0]["description"], "Hewlett-Packard HP LaserJet")
        self.assertEqual(rows[1]["detail"], "media-empty-error")

    def test_option_parser_marks_current_and_omits_custom_size(self):
        options = printers.parse_options(OPTIONS)
        self.assertEqual(options[0]["current"], "Letter")
        self.assertEqual([c["value"] for c in options[0]["options"]], ["A5", "Letter", "A4"])
        self.assertNotIn("Unsupported", [o["key"] for o in options])

    def test_status_uses_default_and_refresh_recovers_from_removed_selection(self):
        state = printers.status("Gone")
        self.assertEqual(state["selected"], "HP_LaserJet")
        self.assertTrue(state["jobs"][0]["canCancel"])
        self.assertFalse(state["jobs"][1]["canCancel"])
        self.assertEqual(state["jobs"][1]["printer"], "Office-Printer")

    def test_only_supported_options_are_saved(self):
        printers.apply("option", "HP_LaserJet", "PageSize", "A4")
        self.assertIn((["lpoptions", "-p", "HP_LaserJet", "-o", "PageSize=A4"], None), self.commands)
        for key, value in [("PageSize", "injected"), ("Unsupported", "On")]:
            with self.assertRaises(ValueError):
                printers.apply("option", "HP_LaserJet", key, value)

    def test_default_is_per_user_and_unknown_printers_are_rejected(self):
        printers.apply("default", "HP_LaserJet")
        self.assertIn((["lpoptions", "-d", "HP_LaserJet"], None), self.commands)
        with self.assertRaises(ValueError):
            printers.apply("default", "not-a-printer")

    def test_cancel_checks_owner_and_job_is_still_queued(self):
        printers.apply("cancel", "HP_LaserJet", "HP_LaserJet-17")
        self.assertIn((["cancel", "17"], None), self.commands)
        for printer, job in [("Office-Printer", "Office-Printer-18"), ("HP_LaserJet", "HP_LaserJet-999")]:
            with self.assertRaises(ValueError):
                printers.apply("cancel", printer, job)
        self.assertEqual(len([c for c, _ in self.commands if c[0] == "cancel"]), 1)

    def test_test_page_uses_stdin_and_a_specific_printer(self):
        printers.apply("test", "HP_LaserJet")
        command, page = self.commands[-1]
        self.assertEqual(command, ["lp", "-d", "HP_LaserJet", "-t", "Kirin test page", "-"])
        self.assertIn("Printer: HP_LaserJet", page)

    def test_unavailable_service_and_print_failures_are_reported(self):
        with patch.object(printers, "run", return_value=subprocess.CompletedProcess([], 1, "", "offline")):
            self.assertFalse(printers.status()["available"])
            with self.assertRaisesRegex(RuntimeError, "offline"):
                printers.checked(["lpstat", "-r"])

    def test_add_printer_validates_driver_and_enables_queue(self):
        payload = json.dumps({"uri": "ipp://printer.local/ipp/print", "driver": "test.ppd",
                              "description": "My printer", "location": "Office"})
        with patch.object(printers, "read_drivers", return_value=[{"value": "test.ppd"}]), \
             patch.object(printers, "privileged") as admin:
            printers.apply("add", "New_Printer", payload)
            self.assertEqual(admin.call_args_list, [
                call("PrinterAdd", "sssss", "New_Printer", "ipp://printer.local/ipp/print", "test.ppd", "My printer", "Office"),
                call("PrinterSetEnabled", "sb", "New_Printer", "true"),
                call("PrinterSetAcceptJobs", "sbs", "New_Printer", "true", "")])

    def test_configure_preserves_driver_and_can_clear_metadata(self):
        payload = json.dumps({"uri": "socket://192.168.1.50", "driver": "", "description": "", "location": ""})
        with patch.object(printers, "privileged") as admin:
            printers.apply("configure", "HP_LaserJet", payload)
            self.assertEqual(admin.call_args_list, [
                call("PrinterAdd", "sssss", "HP_LaserJet", "socket://192.168.1.50", "", "", ""),
                call("PrinterSetInfo", "ss", "HP_LaserJet", ""),
                call("PrinterSetLocation", "ss", "HP_LaserJet", "")])

    def test_invalid_add_requests_never_reach_administration(self):
        valid = {"uri": "ipp://printer.local/ipp/print", "driver": "test.ppd"}
        with patch.object(printers, "privileged") as admin, \
             patch.object(printers, "read_drivers", return_value=[]):
            for name, changes in [("HP_LaserJet", {}), ("../../test", {}), ("New", {"uri": "file:///etc/test"}),
                                  ("New", {"uri": "ipp://user:password@printer.local/ipp/print"}),
                                  ("New", {"driver": ""}), ("New", {"driver": "missing.ppd"}),
                                  ("New", {"uri": 42})]:
                with self.assertRaises(ValueError):
                    printers.apply("add", name, json.dumps({**valid, **changes}))
            admin.assert_not_called()

    def test_admin_controls_target_the_validated_printer(self):
        with patch.object(printers, "privileged") as admin:
            for action in ["pause", "resume", "accept", "reject", "system-default", "remove"]:
                printers.apply(action, "HP_LaserJet")
            self.assertEqual(admin.call_args_list, [
                call("PrinterSetEnabled", "sb", "HP_LaserJet", "false"),
                call("PrinterSetEnabled", "sb", "HP_LaserJet", "true"),
                call("PrinterSetAcceptJobs", "sbs", "HP_LaserJet", "true", ""),
                call("PrinterSetAcceptJobs", "sbs", "HP_LaserJet", "false", ""),
                call("PrinterSetDefault", "s", "HP_LaserJet"), call("PrinterDelete", "s", "HP_LaserJet")])

    def test_admin_transport_preserves_arguments_and_surfaces_authorization_errors(self):
        result = subprocess.CompletedProcess([], 0, json.dumps({"data": [""]}), "")
        with patch.object(printers, "run", return_value=result) as transport, \
             patch.object(printers, "check_local_server"):
            printers.privileged("PrinterSetInfo", "ss", "HP_LaserJet", "Office 'printer'; literal $HOME")
            command = transport.call_args.args[0]
            self.assertEqual(command[-2:], ["HP_LaserJet", "Office 'printer'; literal $HOME"])
            self.assertIn("--allow-interactive-authorization=yes", command)
            result.stdout = json.dumps({"data": ["Not authorized"]})
            with self.assertRaisesRegex(RuntimeError, "Not authorized"):
                printers.privileged("PrinterDelete", "s", "HP_LaserJet")

    def test_remote_server_cannot_accidentally_edit_a_local_queue(self):
        with patch.object(printers, "checked", return_value="remote.example:631\n"), \
             patch.object(printers, "run") as transport:
            with self.assertRaisesRegex(ValueError, "local printing service"):
                printers.privileged("PrinterDelete", "s", "HP_LaserJet")
            transport.assert_not_called()
        with patch.object(printers, "checked", return_value="/var/run/cups/cups.sock\n"):
            printers.check_local_server()

    def test_device_discovery_filters_file_and_generic_backend_entries(self):
        data = {"device-uri:0": "usb://HP/Printer", "device-info:0": "USB HP", "device-make-and-model:0": "HP",
                "device-uri:1": "file:///tmp/printer", "device-uri:2": "socket"}
        with patch.object(printers, "privileged", return_value=[data]):
            self.assertEqual(printers.discover(), [{"value": "usb://HP/Printer", "label": "USB HP", "model": "HP"}])

    def test_driverless_driver_uses_a_temporary_ppd(self):
        payload = json.dumps({"uri": "ipp://printer.local/ipp/print", "driver": "everywhere"})
        with patch.object(printers, "read_drivers", return_value=[{"value": "everywhere"}]), \
             patch.object(printers.shutil, "which", return_value="/test/driverless"), \
             patch.object(printers, "checked", return_value='*PPD-Adobe: "4.3"\n'), \
             patch.object(printers, "privileged") as admin:
            printers.apply("add", "New", payload)
            first = admin.call_args_list[0].args
            self.assertEqual(first[:4], ("PrinterAddWithPpdFile", "sssss", "New", "ipp://printer.local/ipp/print"))
            self.assertFalse(Path(first[4]).exists())


if __name__ == "__main__":
    unittest.main()
