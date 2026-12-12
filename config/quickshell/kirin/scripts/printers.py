"""CUPS settings and print queues for Kirin; commands use user permissions."""

import argparse
import getpass
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit


OPTION_NAMES = {
    "PageSize": "Paper size", "InputSlot": "Paper tray", "ColorModel": "Colour mode",
    "MediaType": "Paper type", "OutputMode": "Print quality", "Duplex": "Two-sided printing",
    "Resolution": "Resolution", "media": "Paper size", "sides": "Two-sided printing",
    "print-color-mode": "Colour mode", "print-quality": "Print quality",
    "printer-resolution": "Resolution",
}


def run(command, payload=None, timeout=15):
    return subprocess.run(command, input=payload, capture_output=True, text=True, timeout=timeout,
                          env=dict(os.environ, LC_ALL="C"))


def checked(command, payload=None):
    result = run(command, payload)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or result.stdout.strip() or "The printing service rejected the request.")
    return result.stdout


def parse_printers(text):
    printers = []
    for line in text.splitlines():
        match = re.match(r"printer (\S+) (.+)", line)
        if match:
            name, state = match.groups()
            label = "Paused" if "disabled since" in state else "Printing" if "now printing" in state else "Idle"
            printers.append({"name": name, "description": name, "location": "", "state": label, "detail": ""})
        elif printers:
            key, separator, value = line.strip().partition(":")
            if separator and key == "Description" and value.strip():
                printers[-1]["description"] = value.strip()
            elif separator and key == "Location":
                printers[-1]["location"] = value.strip()
            elif separator and key == "Alerts" and value.strip() != "none":
                printers[-1]["detail"] = value.strip()
    return printers


def read_printers():
    result = run(["lpstat", "-l", "-p"])
    printers = parse_printers(result.stdout)
    if result.returncode and not printers and "No destinations added" not in result.stderr:
        raise RuntimeError(result.stderr.strip() or "Could not read the printers.")
    return printers


def device_uris(text):
    uris = {}
    for line in text.splitlines():
        match = re.match(r"device for (\S+): (.+)", line)
        if match:
            uris[match[1]] = match[2]
    return uris


def check_local_server():
    # The privileged helper operates on the local server. A user's remote
    # CUPS selection must never redirect an edit to a same-named local queue.
    server = checked(["lpstat", "-H"]).strip()
    if server.startswith("/") and os.path.realpath(server) == os.path.realpath("/run/cups/cups.sock"):
        return
    if server in {"localhost", "localhost:631", "127.0.0.1", "127.0.0.1:631", "[::1]", "[::1]:631"}:
        return
    raise ValueError("Printer administration is available for the local printing service only.")


def privileged(method, signature, *arguments):
    check_local_server()
    result = run(["busctl", "--system", "--allow-interactive-authorization=yes", "--timeout=120",
                  "--json=short", "call", "org.opensuse.CupsPkHelper.Mechanism", "/",
                  "org.opensuse.CupsPkHelper.Mechanism", method, signature, *map(str, arguments)], timeout=125)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or "Printer administration was not authorized.")
    response = json.loads(result.stdout).get("data")
    if not isinstance(response, list) or not response or not isinstance(response[0], str):
        raise RuntimeError("Unexpected response from printer administration.")
    if response[0]:
        raise RuntimeError(response[0])
    return response[1:]


def discover():
    devices = privileged("DevicesGet", "iiasas", 8, 100, 0, 0)[0]
    found = {}
    for key, uri in devices.items():
        if not key.startswith("device-uri:"):
            continue
        index = key.split(":", 1)[1]
        if urlsplit(uri).scheme not in {"ipp", "ipps", "http", "https", "socket", "lpd", "usb", "hp", "dnssd"}:
            continue
        found[uri] = {"value": uri, "label": devices.get("device-info:" + index, uri),
                      "model": devices.get("device-make-and-model:" + index, "")}
    return sorted(found.values(), key=lambda d: d["label"].casefold())


def read_drivers(query=""):
    drivers = []
    for line in checked(["lpinfo", "-m"]).splitlines():
        key, separator, label = line.partition(" ")
        if separator:
            drivers.append({"value": key, "label": label.strip()})
    terms = query.casefold().split()
    matches = [d for d in drivers if all(t in (d["label"] + " " + d["value"]).casefold() for t in terms)]
    return sorted(matches, key=lambda d: (d["value"] != "everywhere", d["label"].casefold(), d["value"]))


def validate_uri(uri):
    parsed = urlsplit(uri)
    if (len(uri) > 2048 or any(ord(c) < 32 or ord(c) == 127 for c in uri)
            or parsed.scheme not in {"ipp", "ipps", "http", "https", "socket", "lpd", "usb", "hp", "dnssd"}):
        raise ValueError("Enter an IPP, network or USB printer address.")
    if parsed.scheme in {"ipp", "ipps", "http", "https", "socket", "lpd"} and not parsed.hostname:
        raise ValueError("The printer address needs a hostname or IP address.")
    if parsed.username is not None or parsed.password is not None:
        raise ValueError("Use a printer address without an embedded username or password.")


def save_printer(action, printer, payload):
    existing = {p["name"].casefold() for p in read_printers()}
    if action == "add":
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,126}", printer):
            raise ValueError("Use a printer name of up to 127 letters, digits, dots, underscores or hyphens.")
        if printer.casefold() in existing:
            raise ValueError("A printer with this name already exists.")
    elif printer.casefold() not in existing:
        raise ValueError("This printer is no longer available. Refresh the list.")
    data = json.loads(payload)
    if not isinstance(data, dict):
        raise ValueError("Invalid printer settings.")
    if any(not isinstance(data.get(key, ""), str) for key in ["uri", "driver", "description", "location"]):
        raise ValueError("Invalid printer settings.")
    uri, driver = data.get("uri", "").strip(), data.get("driver", "")
    info, location = data.get("description", "").strip(), data.get("location", "").strip()
    if any(len(s) > 255 or any(ord(c) < 32 for c in s) for s in [info, location]):
        raise ValueError("The description and location must each fit on one line (255 characters).")
    validate_uri(uri)
    if action == "add" and not driver:
        raise ValueError("Choose a printer driver first.")
    if driver and driver not in {d["value"] for d in read_drivers()}:
        raise ValueError("The selected printer driver is no longer installed.")
    if driver == "everywhere":
        if urlsplit(uri).scheme not in {"ipp", "ipps"}:
            raise ValueError("IPP Everywhere requires an ipp:// or ipps:// printer address.")
        if not shutil.which("driverless"):
            raise RuntimeError("The driverless printing tool is missing. Apply the updated NixOS configuration first.")
        ppd = checked(["driverless", uri])
        if not ppd.startswith("*PPD-Adobe:"):
            raise RuntimeError("The printer did not provide an IPP Everywhere driver.")
        with tempfile.NamedTemporaryFile(mode="w", suffix=".ppd") as temporary:
            temporary.write(ppd)
            temporary.flush()
            privileged("PrinterAddWithPpdFile", "sssss", printer, uri, temporary.name, info, location)
    else:
        # An empty PPD name updates an existing queue without replacing its driver.
        privileged("PrinterAdd", "sssss", printer, uri, driver, info, location)
    if action == "add":
        privileged("PrinterSetEnabled", "sb", printer, "true")
        privileged("PrinterSetAcceptJobs", "sbs", printer, "true", "")
        return "Printer added"
    # PrinterAdd omits empty metadata; use explicit setters to clear it.
    if not info:
        privileged("PrinterSetInfo", "ss", printer, "")
    if not location:
        privileged("PrinterSetLocation", "ss", printer, "")
    return "Printer settings saved"


def parse_jobs(text, user):
    jobs = []
    for line in text.splitlines():
        fields = line.split()
        if len(fields) < 3 or not re.fullmatch(r".+-\d+", fields[0]) or not fields[2].isdigit():
            continue
        printer, number = fields[0].rsplit("-", 1)
        jobs.append({"id": fields[0], "number": number, "printer": printer, "owner": fields[1],
                     "bytes": int(fields[2]), "submitted": " ".join(fields[3:]), "canCancel": fields[1] == user})
    return jobs


def read_jobs():
    return parse_jobs(checked(["lpstat", "-W", "not-completed", "-o"]), getpass.getuser())


def parse_options(text):
    options = []
    for line in text.splitlines():
        header, separator, values = line.partition(":")
        key, _, label = header.partition("/")
        if not separator or key not in OPTION_NAMES:
            continue
        choices, current = [], ""
        for value in values.split():
            selected = value.startswith("*")
            value = value.lstrip("*")
            if value.startswith("Custom."):
                continue
            choices.append({"value": value, "label": value})
            if selected:
                current = value
        if choices:
            options.append({"key": key, "title": OPTION_NAMES.get(key, label or key),
                            "current": current, "options": choices})
    return options


def read_options(printer):
    return parse_options(checked(["lpoptions", "-p", printer, "-l"]))


def status(selected=""):
    result = run(["lpstat", "-r"])
    if result.returncode or "scheduler is running" not in result.stdout:
        return {"available": False, "printers": [], "jobs": [],
                "options": [], "selected": "", "default": "", "optionsError": "",
                "error": "The printing service is not available."}
    printers = read_printers()
    uris = device_uris(checked(["lpstat", "-v"])) if printers else {}
    accepting = run(["lpstat", "-a"]).stdout
    for printer in printers:
        printer["uri"] = uris.get(printer["name"], "")
        printer["accepting"] = not any(line.startswith(printer["name"] + " not accepting") for line in accepting.splitlines())
    default = run(["lpstat", "-d"]).stdout.strip().removeprefix("system default destination: ")
    if default == "no system default destination":
        default = ""
    names = {p["name"] for p in printers}
    if selected not in names:
        selected = default if default in names else next((p["name"] for p in printers), "")
    options, error = [], ""
    if selected:
        try:
            options = read_options(selected)
        except RuntimeError as failure:
            error = str(failure)
    return {"available": True, "printers": printers,
            "jobs": read_jobs(), "options": options, "selected": selected,
            "default": default, "optionsError": error}


def apply(action, printer, key="", value=""):
    if action in {"add", "configure"}:
        return save_printer(action, printer, key)
    names = {p["name"] for p in read_printers()}
    if printer not in names:
        raise ValueError("This printer is no longer available. Refresh the list.")
    if action in {"pause", "resume"}:
        privileged("PrinterSetEnabled", "sb", printer, "true" if action == "resume" else "false")
        return "Printer resumed" if action == "resume" else "Printer paused"
    if action in {"accept", "reject"}:
        privileged("PrinterSetAcceptJobs", "sbs", printer, "true" if action == "accept" else "false", "")
        return "New jobs accepted" if action == "accept" else "New jobs paused"
    if action == "remove":
        privileged("PrinterDelete", "s", printer)
        return "Printer removed"
    if action == "system-default":
        privileged("PrinterSetDefault", "s", printer)
        return "System default printer saved"
    if action == "default":
        checked(["lpoptions", "-d", printer])
        return "Default printer saved for your account"
    if action == "option":
        option = next((o for o in read_options(printer) if o["key"] == key), None)
        if not option or value not in {v["value"] for v in option["options"]}:
            raise ValueError("This setting is not supported by the printer.")
        checked(["lpoptions", "-p", printer, "-o", f"{key}={value}"])
        return "Printing preference saved for your account"
    if action == "cancel":
        job = next((j for j in read_jobs() if j["id"] == key and j["printer"] == printer), None)
        if not job:
            raise ValueError("This job has already finished or left the queue.")
        if not job["canCancel"]:
            raise ValueError("Only your own print jobs can be cancelled here.")
        checked(["cancel", job["number"]])
        return "Print job cancelled"
    if action == "test":
        checked(["lp", "-d", printer, "-t", "Kirin test page", "-"],
                "Kirin test page\n\nPrinter: " + printer + "\n\nIf you can read this page, printing is working.\n")
        return "Test page added to the print queue"
    raise ValueError("Unknown printer action.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["status", "default", "option", "cancel", "test", "discover", "drivers",
                                          "add", "configure", "remove", "pause", "resume", "accept", "reject", "system-default"])
    parser.add_argument("printer", nargs="?", default="")
    parser.add_argument("key", nargs="?", default="")
    parser.add_argument("value", nargs="?", default="")
    args = parser.parse_args()
    try:
        if args.action == "discover":
            print(json.dumps({"devices": discover()}))
            return
        if args.action == "drivers":
            drivers = read_drivers(args.key)
            print(json.dumps({"drivers": drivers[:200], "driverCount": len(drivers)}))
            return
        message = apply(args.action, args.printer, args.key, args.value) if args.action != "status" else ""
        print(json.dumps({**status(args.printer), "message": message, "action": args.action}))
    except (OSError, TypeError, AttributeError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(json.dumps({"error": str(error)}))
        sys.exit(1)


if __name__ == "__main__":
    main()
