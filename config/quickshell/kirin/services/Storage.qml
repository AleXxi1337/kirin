pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings → Storage: how full the disk is and with what, the caches, and
// on NixOS (with kirin's module) the old systems the store keeps.
//
// Measured when the page opens (refresh()): the disk at once (df), the
// home folder's biggest folders in a moment, the store in a few seconds
// (du over /nix/store). Old systems: kirin-cleanup.service (nix/update.nix)
// keeps the last Config.storage.keep, every week on its own
// (kirin-cleanup.timer) or now (cleanupNow()).
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string cacheHome: Quickshell.env("XDG_CACHE_HOME") || `${home}/.cache`
    readonly property string trashDir: `${Quickshell.env("XDG_DATA_HOME") || `${home}/.local/share`}/Trash`

    // Bytes; -1: not measured yet.
    property real total: -1
    property real used: -1
    property real free: -1
    property real store: -1
    property real homeSize: -1
    // The home folder's biggest: [{ path, name, size }].
    property var folders: []
    // ~/.cache without kirin's own, kirin's (wallpaper copies, thumbnails),
    // the trash.
    property real appCache: -1
    property real kirinCache: -1
    property real trash: -1

    // NixOS: the systems kept, newest first: [{ number, time (ms), current }].
    property var systems: []
    // The weekly cleanup: the last and next runs (ms; 0: none).
    property real lastCleanup: 0
    property real nextCleanup: 0

    property bool measuring: false

    function refresh(): void {
        if (measuring)
            return;
        measuring = true;
        disk.running = true;
        homeDu.running = true;
        caches.running = true;
        storeDu.running = true;
        if (Updates.managed) {
            generations.running = true;
            timer.running = true;
        }
    }

    function human(bytes: real): string {
        if (bytes < 0)
            return "…";
        const units = ["B", "KB", "MB", "GB", "TB"];
        let i = 0;
        while (bytes >= 1000 && i < units.length - 1) {
            bytes /= 1024;
            i++;
        }
        return i === 0 ? `${bytes} B` : `${bytes.toFixed(bytes < 10 ? 1 : 0)} ${units[i]}`;
    }

    function done(): void {
        measuring = disk.running || homeDu.running || caches.running || storeDu.running;
    }

    // The disk the home folder is on (on NixOS mostly the store's too).
    Process {
        id: disk

        command: ["df", "-B1", "--output=size,used,avail", root.home]
        stdout: StdioCollector {
            onStreamFinished: {
                const n = text.trim().split("\n").pop().trim().split(/\s+/).map(Number);
                if (n.length === 3 && !n.some(isNaN)) {
                    root.total = n[0];
                    root.used = n[1];
                    root.free = n[2];
                }
            }
        }
        onExited: root.done()
    }

    // Each folder of the home folder (hidden ones too), on its disk only.
    Process {
        id: homeDu

        command: ["sh", "-c", 'cd "$HOME" && du -xsb -- * .[!.]* ..?* 2>/dev/null; du -xsb . 2>/dev/null']
        stdout: StdioCollector {
            onStreamFinished: {
                const list = [];
                for (const line of text.trim().split("\n")) {
                    const m = line.match(/^(\d+)\s+(.+)$/);
                    if (!m)
                        continue;
                    if (m[2] === ".")
                        root.homeSize = Number(m[1]);
                    else
                        list.push({
                            path: `${root.home}/${m[2]}`,
                            name: m[2],
                            size: Number(m[1])
                        });
                }
                root.folders = list.sort((a, b) => b.size - a.size).slice(0, 8);
            }
        }
        onExited: root.done()
    }

    Process {
        id: caches

        command: ["sh", "-c", 'for d in "$1" "$1/kirin" "$2"; do s=$(du -sb -- "$d" 2>/dev/null | cut -f1); echo "${s:-0}"; done', "sh", root.cacheHome, root.trashDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const n = text.trim().split("\n").map(Number);
                if (n.length === 3) {
                    root.kirinCache = n[1];
                    root.appCache = Math.max(0, n[0] - n[1]);
                    root.trash = n[2];
                }
            }
        }
        onExited: root.done()
    }

    // The store as it is on the disk (hard links once).
    Process {
        id: storeDu

        command: ["sh", "-c", "[ -d /nix/store ] && du -sb /nix/store 2>/dev/null | cut -f1 || echo 0"]
        stdout: StdioCollector {
            onStreamFinished: root.store = Number(text.trim()) || 0
        }
        onExited: root.done()
    }

    // --- Old systems (NixOS) ---------------------------------------------------

    Process {
        id: generations

        command: ["sh", "-c", 'cur=$(readlink /nix/var/nix/profiles/system); for l in /nix/var/nix/profiles/system-*-link; do [ -e "$l" ] || continue; n=${l##*/system-}; n=${n%-link}; t=$(stat -c %Y "$l"); [ "${l##*/}" = "$cur" ] && c=1 || c=0; echo "$n $t $c"; done']
        stdout: StdioCollector {
            onStreamFinished: {
                root.systems = text.trim().split("\n").filter(l => l).map(l => {
                    const [n, t, c] = l.split(" ");
                    return {
                        number: Number(n),
                        time: Number(t) * 1000,
                        current: c === "1"
                    };
                }).sort((a, b) => b.number - a.number);
            }
        }
    }

    Process {
        id: timer

        command: ["systemctl", "show", "kirin-cleanup.timer", "--timestamp=unix", "-p", "LastTriggerUSec", "-p", "NextElapseUSecRealtime", "--value"]
        stdout: StdioCollector {
            onStreamFinished: {
                const [last, next] = text.trim().split("\n").map(s => Number((s.match(/@(\d+)/) ?? [])[1] ?? 0) * 1000);
                root.lastCleanup = last ?? 0;
                root.nextCleanup = next ?? 0;
            }
        }
    }

    property bool cleaning: false
    property string cleanupResult: ""

    function cleanupNow(): void {
        if (cleaning)
            return;
        cleaning = true;
        cleanupResult = "";
        cleaner.running = true;
    }

    Process {
        id: cleaner

        command: ["sh", "-c", "systemctl start kirin-cleanup.service && journalctl -u kirin-cleanup.service -n 30 -o cat --no-pager | grep -i 'freed' | tail -1"]
        stdout: StdioCollector {
            id: cleanerOut
        }
        onExited: code => {
            root.cleaning = false;
            root.cleanupResult = code === 0 ? (cleanerOut.text.trim() || "Done") : "Didn't run";
            root.measuring = false;
            root.refresh();
        }
    }

    // --- Caches ------------------------------------------------------------------

    // "app": ~/.cache but kirin's; "kirin": what kirin no longer needs
    // (`kirin cache --clean`: the shell's own cleaning, now); "trash".
    function clear(what: string): void {
        if (clearer.running)
            return;
        clearer.command = what === "trash" ? ["gio", "trash", "--empty"] : what === "kirin" ? ["kirin", "cache", "--clean"] : ["sh", "-c", 'cd "$1" && find . -mindepth 1 -maxdepth 1 ! -name kirin -exec rm -rf -- {} +', "sh", root.cacheHome];
        clearer.running = true;
    }

    Process {
        id: clearer

        onExited: {
            caches.running = true;
            disk.running = true;
        }
    }
}
