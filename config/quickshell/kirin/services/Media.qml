pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

// What's playing, for the media card (modules/media), the bar and the lock
// screen: only from the apps listed in `apps` (MPRIS players of anything
// else — browsers, mpv… — are ignored). The player shown: one that's
// playing, in the list's order; else the one that played last. Media keys
// come here too (hypr/modules/keybindings.lua), and so does the card's
// "show yourself".
Singleton {
    id: root

    // The apps whose players kirin shows, matched (case aside) against a
    // player's desktop entry and its name. Add one here to have it too.
    readonly property list<string> apps: ["spotify"]

    // Which of `apps` a player is ("" for none).
    function appOf(p: var): string {
        const id = `${p?.desktopEntry ?? ""} ${p?.identity ?? ""}`.toLowerCase();
        return apps.find(a => id.includes(a)) ?? "";
    }

    // The listed apps' players, in the list's order.
    readonly property var players: Mpris.players.values.filter(p => appOf(p) !== "").sort((a, b) => apps.indexOf(appOf(a)) - apps.indexOf(appOf(b)))
    // The one that played last, for when none is playing.
    property MprisPlayer lastPlaying: null

    readonly property MprisPlayer player: {
        const pick = players.find(p => p.isPlaying);
        if (pick)
            return pick;
        if (lastPlaying && players.includes(lastPlaying))
            return lastPlaying;
        return players[0] ?? null;
    }

    onPlayerChanged: {
        if (player?.isPlaying)
            lastPlaying = player;
    }

    Connections {
        target: root.player

        function onIsPlayingChanged(): void {
            if (root.player.isPlaying)
                root.lastPlaying = root.player;
        }
    }

    // A song to show: none until the player names it (Spotify, starting,
    // has a player but no song yet: no empty card).
    readonly property bool hasTrack: !!player && title !== ""
    readonly property bool playing: player?.isPlaying ?? false
    readonly property string title: (player?.trackTitle ?? "").trim()
    readonly property string artist: player?.trackArtist ?? ""
    // The cover, as a local file. A player's may be on the web (Spotify's):
    // fetched first (curl), as Qt's own loading from the web can crash the
    // shell when the config reloads while a cover is still on its way.
    property string art: ""
    readonly property string artUrl: player?.trackArtUrl ?? ""
    readonly property string artDir: `${Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"}/kirin-covers`

    onArtUrlChanged: fetchArt()
    Component.onCompleted: fetchArt()

    function fetchArt(): void {
        const url = artUrl;
        if (!/^https?:\/\//.test(url)) {
            art = url;
            return;
        }
        art = "";
        artFetch.url = url;
        artFetch.file = `${artDir}/${Qt.md5(url)}`;
        artFetch.running = false;
        artFetch.running = true;
    }

    Process {
        id: artFetch

        property string url
        property string file

        // Kept while fresh (a song comes back), older ones dropped.
        command: ["sh", "-c", 'mkdir -p "$1" && find "$1" -type f -mmin +720 -delete; [ -s "$2" ] || { curl -sfL --max-time 15 -o "$2.part" -- "$3" && mv "$2.part" "$2"; }; [ -s "$2" ]', "sh", root.artDir, file, url]
        onExited: code => {
            if (code === 0 && url === root.artUrl)
                root.art = `file://${file}`;
        }
    }
    // Seconds.
    readonly property real length: player?.lengthSupported ? player.length : 0
    readonly property real position: player?.positionSupported ? player.position : 0

    // Which app it is, for the card's badge ("" for none).
    readonly property string source: appOf(player)
    // The app's id, for its symbol (SymbolIcon).
    readonly property string sourceApp: player?.desktopEntry || (player?.identity ?? "").toLowerCase()

    // MPRIS sends the position only on seeks: asked again while playing.
    Timer {
        running: root.playing && (root.player?.positionSupported ?? false)
        interval: 500
        repeat: true
        onTriggered: root.player.positionChanged()
    }

    // The card shows itself for a while (the song changed, a media key,
    // the song about to end).
    signal flash

    // The song about to end (3 s left): the card comes to see the change.
    property bool endShown: false
    // The position a moment ago.
    property real lastPosition: 0

    // Only as the song really plays into its last 3 s: before, more were
    // left; it moved on a little (not a jump); and it's within the song.
    // Players sometimes report a position past the end (stale, while the
    // window comes into focus, say), which read as the song ending.
    onPositionChanged: {
        const was = lastPosition;
        lastPosition = position;
        if (endShown || !playing || length <= 0)
            return;
        const left = length - position;
        if (left >= 0 && left <= 3 && length - was > 3 && position - was >= 0 && position - was < 2) {
            endShown = true;
            flash();
        }
    }

    // A new song: the card shows it. Not for the songs already there when
    // kirin starts.
    readonly property string trackKey: hasTrack ? `${title}\n${artist}` : ""
    property bool settled: false

    onTrackKeyChanged: {
        endShown = false;
        if (settled && trackKey)
            flash();
    }

    Timer {
        running: true
        interval: 2000
        onTriggered: root.settled = true
    }

    function playPause(): void {
        if (player?.canTogglePlaying)
            player.togglePlaying();
        flash();
    }

    function next(): void {
        if (player?.canGoNext)
            player.next();
        flash();
    }

    function previous(): void {
        if (player?.canGoPrevious)
            player.previous();
        flash();
    }

    function seek(seconds: real): void {
        if (player?.canSeek)
            player.position = Math.max(0, Math.min(seconds, length));
    }

    // Brings up the player's window.
    function raise(): void {
        if (player?.canRaise)
            player.raise();
    }

    function time(seconds: real): string {
        const s = Math.max(0, Math.floor(seconds));
        const m = Math.floor(s / 60);
        return `${m}:${String(s % 60).padStart(2, "0")}`;
    }

    // Media keys (hypr/modules/keybindings.lua).
    IpcHandler {
        target: "media"

        function playPause(): void {
            root.playPause();
        }

        function next(): void {
            root.next();
        }

        function previous(): void {
            root.previous();
        }
    }
}
