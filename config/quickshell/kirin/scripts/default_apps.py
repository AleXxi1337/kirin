"""Installed default-app choices and user XDG preferences; no applications are launched."""

import argparse
import configparser
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


GROUPS = [
    ("browser", "Web browser", "Links and HTML pages", "language", "x-scheme-handler/http"),
    ("files", "File manager", "Folders and the Files shortcut", "folder", "inode/directory"),
    ("terminal", "Terminal", "Terminal shortcut and console applications", "terminal", ""),
    ("text", "Text editor", "Text, source code and configuration files", "edit_note", "text/plain"),
    ("pdf", "PDF documents", "PDF files", "picture_as_pdf", "application/pdf"),
    ("images", "Images", "Image formats supported by the selected application", "image", "image/png"),
    ("video", "Video", "Video formats supported by the selected application", "movie", "video/mp4"),
    ("audio", "Music and audio", "Audio formats supported by the selected application", "music_note", "audio/mpeg"),
    ("mail", "Email", "Email links", "mail", "x-scheme-handler/mailto"),
]


def config_home():
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")


def data_dirs():
    home = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    return list(dict.fromkeys([home, *map(Path, os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":"))]))


def desktop_apps():
    apps, seen = {}, set()
    lang = os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG", "")
    lang = lang.split(".")[0]
    for base in data_dirs():
        directory = base / "applications"
        for path in sorted(directory.rglob("*.desktop")):
            app_id = str(path.relative_to(directory)).replace("/", "-")
            if app_id in seen:
                continue
            seen.add(app_id)
            parser = configparser.ConfigParser(interpolation=None, strict=False)
            parser.optionxform = str
            try:
                parser.read_string(path.read_text())
                entry = parser["Desktop Entry"]
            except (OSError, UnicodeError, KeyError, configparser.Error):
                continue
            if entry.get("Type") != "Application" or entry.get("Hidden", "false").lower() == "true":
                continue
            if not entry.get("Exec") and entry.get("DBusActivatable", "false").lower() != "true":
                continue
            executable = entry.get("TryExec")
            if executable and not shutil.which(executable):
                continue
            name = entry.get(f"Name[{lang}]", entry.get(f"Name[{lang.split('_')[0]}]", entry.get("Name", app_id)))
            apps[app_id] = {
                "id": app_id, "name": name,
                "types": set(filter(None, entry.get("MimeType", "").split(";"))),
                "categories": set(entry.get("Categories", "").split(";")),
                "visible": entry.get("NoDisplay", "false").lower() != "true",
            }
    return apps


def run(command):
    return subprocess.run(command, capture_output=True, text=True, timeout=15,
                          env=dict(os.environ, LC_ALL="C"))


def current_app(group):
    key, _, _, _, mime = group
    result = run(["xdg-terminal-exec", "--print-id"] if key == "terminal" else ["gio", "mime", mime])
    if result.returncode:
        return ""
    if key == "terminal":
        return result.stdout.strip()
    match = re.search(r"^Default application for .+: (.+)$", result.stdout, re.MULTILINE)
    return match.group(1).strip() if match else ""


def suitable(group, app):
    return "TerminalEmulator" in app["categories"] if group[0] == "terminal" else group[4] in app["types"]


def status(apps=None):
    apps = desktop_apps() if apps is None else apps
    groups = []
    for group in GROUPS:
        key, title, description, icon, _ = group
        current = current_app(group)
        choices = [{"value": app_id, "label": app["name"]}
                   for app_id, app in apps.items() if app["visible"] and suitable(group, app)]
        choices.sort(key=lambda c: (c["label"].casefold(), c["value"]))
        # A current hidden app or desktop action must remain identifiable.
        if current and not any(c["value"] == current for c in choices):
            choices.insert(0, {"value": current, "label": apps.get(current, {}).get("name", current)})
        groups.append({"id": key, "title": title, "description": description,
                       "icon": icon, "current": current, "options": choices})
    return {"groups": groups}


def association_types(group, app):
    key = group[0]
    if key == "browser":
        return app["types"] & {"x-scheme-handler/http", "x-scheme-handler/https", "text/html", "application/xhtml+xml"}
    if key == "text":
        return {t for t in app["types"] if (
            t.startswith("text/") and t not in {"text/html", "text/csv", "text/tab-separated-values"}
            or t in {"application/json", "application/ld+json", "application/xml", "application/yaml",
                     "application/x-yaml", "application/toml", "application/x-shellscript", "application/x-desktop",
                     "application/javascript", "application/ecmascript", "application/sql", "application/x-zerosize",
                     "application/x-php", "application/x-httpd-php", "application/x-perl", "application/x-ruby"})}
    if key in {"images", "video", "audio"}:
        prefix = {"images": "image/", "video": "video/", "audio": "audio/"}[key]
        return {t for t in app["types"] if t.startswith(prefix)}
    return {group[4]}


def set_terminal(app_id):
    directory = config_home()
    # Existing desktop-specific preferences precede the generic list.
    desktops = os.environ.get("XDG_CURRENT_DESKTOP", "").lower().split(":")
    paths = [directory / f"{d}-xdg-terminals.list" for d in desktops
             if d and "/" not in d and "\\" not in d]
    path = next((p for p in paths if p.exists()), directory / "xdg-terminals.list")
    old = path.read_text() if path.exists() else ""
    lines = [line for line in old.splitlines() if line.strip() != app_id]
    write_atomic(path, app_id + "\n" + "\n".join(lines) + ("\n" if lines else ""))


def write_atomic(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as output:
            temporary = Path(output.name)
            output.write(text)
        temporary.replace(path)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def set_mime_defaults(app_id, types):
    directory = config_home()
    desktops = os.environ.get("XDG_CURRENT_DESKTOP", "").lower().split(":")
    paths = [directory / f"{d}-mimeapps.list" for d in desktops
             if d and "/" not in d and "\\" not in d]
    path = next((p for p in paths if p.exists()), directory / "mimeapps.list")
    text = path.read_text() if path.exists() else ""
    header = re.search(r"(?m)^\[Default Applications\][ \t]*\r?$", text)
    if header:
        start = header.end()
        end = re.search(r"(?m)^\[", text[start:])
        end = start + end.start() if end else len(text)
        prefix, body, suffix = text[:start].rstrip("\r\n") + "\n", text[start:end], text[end:]
    else:
        prefix, body, suffix = "[Default Applications]\n", "", text
    lines, remaining = [], set(types)
    for line in body.splitlines():
        key = line.split("=", 1)[0].strip()
        if "=" in line and key in types:
            line = f"{key}={app_id};"
            remaining.discard(key)
        lines.append(line)
    lines.extend(f"{mime}={app_id};" for mime in sorted(remaining))
    write_atomic(path, prefix + "\n".join(lines).strip("\n") + "\n\n" + suffix)


def apply_choice(key, app_id, apps=None):
    apps = desktop_apps() if apps is None else apps
    group = next((g for g in GROUPS if g[0] == key), None)
    app = apps.get(app_id)
    if not group or not app or not suitable(group, app):
        raise ValueError("This application is not installed or does not support this category.")
    if key == "terminal":
        set_terminal(app_id)
    else:
        set_mime_defaults(app_id, association_types(group, app))
    if current_app(group) != app_id:
        raise RuntimeError("The system did not accept this default application. Another configuration may be overriding it.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["status", "set"])
    parser.add_argument("category", nargs="?")
    parser.add_argument("desktop_id", nargs="?")
    args = parser.parse_args()
    try:
        apps = desktop_apps()
        if args.action == "set":
            apply_choice(args.category, args.desktop_id, apps)
        print(json.dumps(status(apps), ensure_ascii=False))
    except (OSError, UnicodeError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(json.dumps({"error": str(error)}))
        sys.exit(1)


if __name__ == "__main__":
    main()
