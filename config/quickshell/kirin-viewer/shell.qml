//@ pragma AppId org.kirin.Viewer

import QtQuick
import QtQuick.Effects
import QtMultimedia
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs

// kirin's viewer: photos and videos, its own process (`kirin view FILE`,
// which passes the file as KIRIN_VIEW). The picture alone; moving the
// pointer over it shows the controls for a moment:
//   - photos: previous / next, the magnifier (fit, 100, 150, 200, 500%, and
//     round again), the file's details;
//   - videos: the same arrows and a bar to play, pause and seek;
//   - music: its cover (from the file), title, artist and album over the
//     cover blurred, and the same bar, always shown; the folder's next
//     track plays after it.
// The wheel zooms photos (about the pointer); zoomed, they're dragged.
// The folder's photos and videos are stepped through in name order (also
// with ← →). Space plays and pauses, I shows the details, Ctrl+F (or F11)
// and the ⛶ button go full screen, Esc leaves it or closes.
// It opens at the shape of what it shows (4:3, 16:9…), as big as fits in
// 65% of the screen: hidden until that's known (1.5 s at most).
FloatingWindow {
    id: win

    readonly property var imageTypes: ["jpg", "jpeg", "jpe", "png", "apng", "gif", "webp", "avif", "heic", "heif", "jxl", "tif", "tiff", "bmp", "svg", "svgz", "ico", "tga", "qoi", "psd", "xcf", "kra", "ora", "exr", "hdr", "dds", "jp2", "pcx", "dng", "cr2", "cr3", "nef", "nrw", "arw", "raf", "orf", "rw2", "pef", "srw"]
    readonly property var videoTypes: ["mp4", "m4v", "mkv", "webm", "mov", "avi", "wmv", "flv", "ogv", "mpg", "mpeg", "ts", "m2ts", "mts", "3gp"]
    readonly property var audioTypes: ["mp3", "flac", "ogg", "oga", "opus", "m4a", "aac", "wav", "wma", "ape", "wv", "mka", "aiff", "aif", "alac"]
    readonly property var animatedTypes: ["gif", "webp", "apng"]

    property string current: Quickshell.env("KIRIN_VIEW") || ""
    readonly property string type: extension(current)
    readonly property bool isVideo: videoTypes.includes(type)
    readonly property bool isAudio: audioTypes.includes(type)
    readonly property bool isMedia: isVideo || isAudio
    readonly property bool isPhoto: !isMedia
    property int index: -1

    function extension(path: string): string {
        const m = /\.([^./]+)$/.exec(path);
        return m ? m[1].toLowerCase() : "";
    }

    function baseName(path: string): string {
        return path.slice(path.lastIndexOf("/") + 1);
    }

    function dirName(path: string): string {
        return path.slice(0, path.lastIndexOf("/")) || "/";
    }

    // A path as a URL, every part escaped ('#', '?', spaces).
    function toUrl(path: string): string {
        return path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : "";
    }

    function step(by: int): void {
        if (folder.count < 1)
            return;
        const i = index < 0 ? 0 : (index + by + folder.count) % folder.count;
        current = folder.get(i, "filePath");
        index = i;
    }

    function syncIndex(): void {
        for (let i = 0; i < folder.count; i++) {
            if (folder.get(i, "filePath") === current) {
                index = i;
                return;
            }
        }
        index = -1;
    }

    function time(ms: real): string {
        const s = Math.max(0, Math.floor(ms / 1000));
        const h = Math.floor(s / 3600);
        const m = Math.floor(s / 60) % 60;
        const sec = String(s % 60).padStart(2, "0");
        return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${sec}` : `${m}:${sec}`;
    }

    function size(bytes: real): string {
        const units = ["B", "KB", "MB", "GB"];
        let i = 0;
        while (bytes >= 1024 && i < units.length - 1) {
            bytes /= 1024;
            i++;
        }
        return `${bytes.toFixed(i > 0 && bytes < 10 ? 1 : 0)} ${units[i]}`;
    }

    // The size it opens at: the content's shape in 65% of the screen.
    property bool sized: false
    readonly property var openScreen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    readonly property var videoSize: isVideo ? video.metaData.value(MediaMetaData.Resolution) : undefined

    // Small ones open grown up to 150% (openGrow); smaller still, the
    // window is as big as they are then, not less than 320 px (at 10.5pt:
    // with the text size, as the controls) across its short side. In the window they grow to 250%
    // (photo.maxFit) if it's made bigger.
    readonly property real openGrow: 1.5

    function sizeTo(w: real, h: real, grow: real): void {
        if (sized || !(w > 0) || !(h > 0))
            return;
        const maxW = (openScreen?.width ?? 1920) * 0.65;
        const maxH = (openScreen?.height ?? 1080) * 0.65;
        let k = Math.min(maxW / w, maxH / h, grow);
        const short = Math.min(w, h) * k;
        const least = Look.px(320);
        if (short < least)
            k = Math.min(maxW / w, maxH / h, least / Math.min(w, h));
        implicitWidth = Math.round(w * k);
        implicitHeight = Math.round(h * k);
        sized = true;
    }

    // Videos fill it whatever their size.
    onVideoSizeChanged: if (videoSize)
        sizeTo(videoSize.width, videoSize.height, Infinity)

    Connections {
        target: photo

        function onReadyChanged(): void {
            if (photo.ready)
                win.sizeTo(photo.natW, photo.natH, win.openGrow);
        }
    }

    // Unknown in time (or can't be opened): 16:10.
    Timer {
        interval: 1500
        running: !win.sized
        onTriggered: win.sizeTo(16, 10, Infinity)
    }

    title: current ? baseName(current) : "Viewer"
    visible: sized
    implicitWidth: 1200
    implicitHeight: 800
    color: Look.backdrop

    onCurrentChanged: {
        photo.level = 0;
        if (!isMedia)
            video.stop();
        if (isAudio)
            cover.extract();
    }

    // Closed: the process ends with it (a window closed doesn't end
    // Quickshell; it would linger, and come back on a reload).
    onVisibleChanged: if (!visible && sized)
        Qt.quit()

    // Music: a small window, the cover's and the bar's.
    Component.onCompleted: {
        // Its own files changing (kirin updated) don't reload open
        // viewers: the next one opened has them.
        Quickshell.watchFiles = false;
        if (isAudio) {
            // Its cover and controls: with the text size.
            implicitWidth = Look.px(460);
            implicitHeight = Look.px(580);
            sized = true;
            cover.extract();
        }
    }

    // The next track in the folder, after this one ends (none: stops).
    function nextTrack(): void {
        for (let k = 1; k < folder.count; k++) {
            const i = (index + k) % folder.count;
            const path = folder.get(i, "filePath");
            if (audioTypes.includes(extension(path))) {
                if (i <= index)
                    return;
                current = path;
                index = i;
                return;
            }
        }
    }

    // The folder's photos, videos and music, by name.
    FolderListModel {
        id: folder

        folder: win.toUrl(win.dirName(Quickshell.env("KIRIN_VIEW") || "/"))
        nameFilters: win.imageTypes.concat(win.videoTypes, win.audioTypes).map(t => `*.${t}`)
        caseSensitive: false
        showDirs: false
        showDotAndDotDot: false
        sortField: FolderListModel.Name
        onStatusChanged: if (status === FolderListModel.Ready)
            win.syncIndex()
        onCountChanged: win.syncIndex()
    }

    Item {
        id: root

        // The controls show while the pointer moves, and over them.
        property bool active: false
        readonly property bool held: photo.dragging || photoFullButton.hovered || prev.hovered || next.hovered || zoomSlider.held || zoomSlider.open || infoButton.hovered || panelHover.hovered || seek.dragging || info.hovered

        function poke(): void {
            active = true;
            idle.restart();
        }

        // Full screen as any app asks for it (the window's own request to
        // the compositor, xdg_toplevel's), not Hyprland's dispatcher.
        readonly property bool fullscreen: Window.window?.visibility === Window.FullScreen

        function toggleFullscreen(): void {
            Window.window.visibility = fullscreen ? Window.Windowed : Window.FullScreen;
        }

        anchors.fill: parent
        focus: true

        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Left:
                win.step(-1);
                break;
            case Qt.Key_Right:
                win.step(1);
                break;
            case Qt.Key_Space:
                if (win.isMedia)
                    video.toggle();
                break;
            case Qt.Key_I:
                if (win.isPhoto)
                    info.open = !info.open;
                break;
            case Qt.Key_F:
                if (!(event.modifiers & Qt.ControlModifier))
                    return;
                root.toggleFullscreen();
                break;
            case Qt.Key_F11:
                root.toggleFullscreen();
                break;
            // Out of full screen first.
            case Qt.Key_Escape:
                if (root.fullscreen)
                    root.toggleFullscreen();
                else
                    Qt.quit();
                break;
            case Qt.Key_Q:
                Qt.quit();
                break;
            default:
                return;
            }
            event.accepted = true;
        }

        Timer {
            id: idle

            interval: 1500
            onTriggered: if (!root.held)
                root.active = false
        }

        onHeldChanged: if (!held)
            idle.restart()

        // Anywhere in the window: shows them, and the pointer only then.
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            cursorShape: root.active || win.isAudio ? Qt.ArrowCursor : Qt.BlankCursor
            onPositionChanged: root.poke()
            onExited: {
                if (!root.held)
                    root.active = false;
            }
        }

        // --- Photo ---------------------------------------------------------

        Flickable {
            id: photo

            // 0: fitted to the window (small ones grown, up to maxFit); then
            // the fixed ones;
            // -1: the slider's own (custom).
            property int level: 0
            property real custom: 1
            readonly property var levels: [1, 1.5, 2, 5]
            readonly property Item image: loader.item
            readonly property bool ready: image !== null && image.status === Image.Ready
            readonly property real natW: ready ? image.implicitWidth : 0
            readonly property real natH: ready ? image.implicitHeight : 0
            readonly property real maxFit: 2.5
            readonly property real fit: ready ? Math.min(maxFit, width / natW, height / natH) : 1
            readonly property real zoom: level === -1 ? custom : level === 0 ? fit : levels[level - 1]
            readonly property real maxZoom: 5
            readonly property real minZoom: 0.01

            // Levels shown: fitted, and the fixed ones above the fitted size.
            readonly property var shown: [0].concat(levels.map((z, i) => i + 1).filter(l => levels[l - 1] > fit + 0.001))

            function zoomOf(l: int): real {
                return l === 0 ? fit : levels[l - 1];
            }

            // A change of zoom, the view centred where it was.
            function keepCentre(change: var): void {
                const cx = (contentX + width / 2) / Math.max(1, contentWidth);
                const cy = (contentY + height / 2) / Math.max(1, contentHeight);
                change();
                contentX = Math.max(0, Math.min(contentWidth - width, cx * contentWidth - width / 2));
                contentY = Math.max(0, Math.min(contentHeight - height, cy * contentHeight - height / 2));
            }

            function setLevel(next: int): void {
                keepCentre(() => level = next);
            }

            // A zoom about a point of the view (px, py): what's under it
            // stays there.
            function zoomAt(z: real, px: real, py: real): void {
                const rx = (contentX + px) / Math.max(1, contentWidth);
                const ry = (contentY + py) / Math.max(1, contentHeight);
                custom = Math.max(minZoom, Math.min(maxZoom, z));
                level = -1;
                contentX = Math.max(0, Math.min(contentWidth - width, rx * contentWidth - px));
                contentY = Math.max(0, Math.min(contentHeight - height, ry * contentHeight - py));
            }

            // The slider: any zoom, 1 to 500%.
            function setZoom(z: real): void {
                keepCentre(() => {
                    custom = Math.max(minZoom, Math.min(maxZoom, z));
                    level = -1;
                });
            }

            // The magnifier: the next level up from where it is, round
            // again (to fitted) after the last.
            function cycle(): void {
                const next = shown.find(l => l !== 0 && zoomOf(l) > zoom + 0.001);
                setLevel(next ?? 0);
            }

            // A pinch: one level in or out, no further round.
            function zoomBy(by: int): void {
                const at = level === -1 ? shown.reduce((a, l) => zoomOf(l) <= zoom + 0.001 ? l : a, 0) : level;
                const i = Math.max(0, Math.min(shown.length - 1, shown.indexOf(at) + by));
                setLevel(shown[i]);
            }

            readonly property bool zoomed: contentWidth > width + 1 || contentHeight > height + 1

            // The pointer: a hand where the picture can be dragged (zoomed),
            // closed while it is; hidden with the controls.
            // It takes the pointer's moves over the picture: shows the
            // controls itself.
            HoverHandler {
                cursorShape: !root.active ? Qt.BlankCursor : !photo.zoomed ? Qt.ArrowCursor : photo.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPointChanged: root.poke()
            }

            onDraggingChanged: if (dragging)
                root.poke()

            // The wheel (or two fingers up and down on the touchpad): the
            // zoom, in or out, about the point under the pointer. Files
            // change with the arrows.
            WheelHandler {
                target: null
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    event.accepted = true;
                    // The touchpad by how far the fingers went (its
                    // angleDelta comes in big steps), the wheel by notches.
                    const d = event.pixelDelta.y !== 0 ? event.pixelDelta.y * 2 : event.angleDelta.y;
                    if (d === 0)
                        return;
                    // A notch (120): 20% in or out.
                    // The handler is in the content: the point in the view.
                    photo.zoomAt(photo.zoom * Math.pow(1.2, d / 120), event.x - photo.contentX, event.y - photo.contentY);
                }
            }

            // Pinching the touchpad: a level in or out.
            PinchHandler {
                target: null
                onActiveChanged: {
                    if (active)
                        return;
                    if (activeScale > 1.15)
                        photo.zoomBy(1);
                    else if (activeScale < 0.87)
                        photo.zoomBy(-1);
                }
            }

            anchors.fill: parent
            visible: win.isPhoto
            clip: true
            interactive: contentWidth > width || contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: Math.max(width, natW * zoom)
            contentHeight: Math.max(height, natH * zoom)

            Loader {
                id: loader

                x: Math.max(0, (photo.contentWidth - width) / 2)
                y: Math.max(0, (photo.contentHeight - height) / 2)
                width: photo.natW * photo.zoom
                height: photo.natH * photo.zoom
                active: win.isPhoto && win.current !== ""
                sourceComponent: win.animatedTypes.includes(win.type) ? animated : still
            }

            Component {
                id: still

                Image {
                    source: win.toUrl(win.current)
                    asynchronous: true
                    autoTransform: true
                    cache: false
                    smooth: true
                    mipmap: true
                }
            }

            Component {
                id: animated

                AnimatedImage {
                    source: win.toUrl(win.current)
                    asynchronous: true
                    cache: false
                    smooth: true
                }
            }
        }

        // --- Video ---------------------------------------------------------

        Video {
            id: video

            function toggle(): void {
                if (playbackState === MediaPlayer.PlayingState)
                    pause();
                else
                    play();
            }

            anchors.fill: parent
            visible: win.isVideo
            // Music plays through it too (nothing to show).
            source: win.isMedia ? win.toUrl(win.current) : ""
            fillMode: VideoOutput.PreserveAspectFit
            // Changing files stops it too: not taken for the end.
            property bool changing: false

            onSourceChanged: {
                changing = true;
                if (win.isMedia)
                    play();
                Qt.callLater(() => changing = false);
            }
            // The end of a track: the next one.
            onStopped: if (!changing && win.isAudio && loops !== MediaPlayer.Infinite && duration > 0)
                win.nextTrack()

            TapHandler {
                onTapped: video.toggle()
            }
        }

        // --- Music ---------------------------------------------------------

        Item {
            id: music

            readonly property string title: video.metaData.stringValue(MediaMetaData.Title) || win.baseName(win.current).replace(/\.[^.]+$/, "")
            readonly property string artist: video.metaData.stringValue(MediaMetaData.ContributingArtist) || video.metaData.stringValue(MediaMetaData.AlbumArtist)
            readonly property string album: video.metaData.stringValue(MediaMetaData.AlbumTitle)
            readonly property bool hasCover: coverImage.status === Image.Ready

            anchors.fill: parent
            visible: win.isAudio

            // The cover, blurred, behind it all.
            Image {
                id: blurSource

                anchors.fill: parent
                source: coverImage.source
                fillMode: Image.PreserveAspectCrop
                visible: false
                asynchronous: true
            }

            MultiEffect {
                anchors.fill: parent
                source: blurSource
                visible: music.hasCover
                blurEnabled: true
                blur: 1
                blurMax: 64
                saturation: 0.2
            }

            Rectangle {
                anchors.fill: parent
                color: Look.backdrop
                opacity: music.hasCover ? 0.6 : 1
            }

            Column {
                // Centred in the room above the bar.
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -(Look.px(52) + Look.sp(12)) / 2
                spacing: Look.sp(6)

                Rectangle {
                    // Clear of the arrows at the sides.
                    readonly property real side: Math.max(Look.px(120), Math.min(music.width - 2 * (Look.sp(12) + Look.px(40) + Look.sp(16)), music.height - Look.px(52) - Look.sp(12) - Look.px(160), Look.px(420)))

                    anchors.horizontalCenter: parent.horizontalCenter
                    width: side
                    height: side
                    radius: Look.round(28)
                    color: Look.container
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: coverMask
                    }

                    Image {
                        id: coverImage

                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        source: cover.file
                    }

                    Icon {
                        anchors.centerIn: parent
                        visible: !music.hasCover
                        text: "music_note"
                        size: Math.round(parent.side / 3)
                        color: Look.onSurfaceVariant
                    }

                    Item {
                        id: coverMask

                        anchors.fill: parent
                        layer.enabled: true
                        visible: false

                        Rectangle {
                            anchors.fill: parent
                            radius: Look.round(28)
                        }
                    }
                }

                Item {
                    width: 1
                    height: Look.sp(14)
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, music.width - Look.sp(48))
                    text: music.title
                    color: Look.onSurface
                    font.family: Look.fontFamily
                    font.pixelSize: Look.px(20)
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, music.width - Look.sp(48))
                    visible: text !== ""
                    text: [music.artist, music.album].filter(t => t).join(" · ")
                    color: Look.onSurfaceVariant
                    font.family: Look.fontFamily
                    font.pixelSize: Look.px(14)
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }

        // The track's cover, taken out of the file by ffmpeg into the
        // runtime directory (QML can't show the one the player reads).
        Process {
            id: cover

            readonly property string dir: `${Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"}/kirin-viewer-${Math.floor(Math.random() * 1e9)}`
            property int n: 0
            property string file: ""

            function extract(): void {
                file = "";
                n++;
                running = false;
                environment = ({ IN: win.current, DIR: dir, OUT: `${dir}/cover-${n}.png` });
                running = true;
            }

            command: ["sh", "-c", 'mkdir -p "$DIR" && rm -f "$DIR"/cover-*.png && ffmpeg -v error -y -i "$IN" -an -frames:v 1 "$OUT" && echo "$OUT"']
            stdout: StdioCollector {
                onStreamFinished: {
                    const out = text.trim();
                    if (out && win.isAudio)
                        cover.file = "file://" + out;
                }
            }
        }

        // Can't open it.
        Text {
            anchors.centerIn: parent
            visible: (win.isPhoto && photo.image !== null && photo.image.status === Image.Error) || (win.isMedia && video.error !== MediaPlayer.NoError) || win.current === ""
            text: win.current === "" ? "No file" : `Can't open ${win.baseName(win.current)}`
            color: Look.onSurfaceVariant
            font.family: Look.fontFamily
            font.pixelSize: Look.px(16)
        }

        // --- Controls ------------------------------------------------------

        Item {
            id: controls

            anchors.fill: parent
            // Music: always (nothing else to look at).
            opacity: root.active || win.isAudio ? 1 : 0
            visible: opacity > 0

            Behavior on opacity {
                NumberAnimation {
                    duration: 200
                    easing.type: Easing.OutCubic
                }
            }

            IconButton {
                id: prev

                anchors.left: parent.left
                anchors.leftMargin: Look.sp(12)
                anchors.verticalCenter: parent.verticalCenter
                icon: "chevron_left"
                visible: folder.count > 1
                onClicked: win.step(-1)
            }

            IconButton {
                id: next

                anchors.right: parent.right
                anchors.rightMargin: Look.sp(12)
                anchors.verticalCenter: parent.verticalCenter
                icon: "chevron_right"
                visible: folder.count > 1
                onClicked: win.step(1)
            }

            // Photos: the magnifier and the details.
            Row {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Look.sp(12)
                spacing: Look.sp(6)
                visible: win.isPhoto

                // Any zoom, 1 to 500%: shows while the pointer is on the
                // magnifier or on it.
                Rectangle {
                    id: zoomSlider

                    property bool open: false
                    readonly property bool held: zoomButton.hovered || zoomSliderHover.hovered || zoomBar.dragging

                    width: Look.px(220)
                    height: Look.px(40)
                    radius: height / 2
                    color: Look.container
                    opacity: open ? 1 : 0
                    visible: opacity > 0
                    onHeldChanged: {
                        if (held) {
                            open = true;
                            zoomClose.stop();
                        } else {
                            zoomClose.restart();
                        }
                    }

                    Behavior on opacity {
                        NumberAnimation {
                            duration: 150
                            easing.type: Easing.OutCubic
                        }
                    }

                    Timer {
                        id: zoomClose

                        interval: 400
                        onTriggered: zoomSlider.open = false
                    }

                    HoverHandler {
                        id: zoomSliderHover
                    }

                    SeekBar {
                        id: zoomBar

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: Look.px(16)
                        anchors.rightMargin: Look.px(16)
                        anchors.verticalCenter: parent.verticalCenter
                        value: photo.zoom / photo.maxZoom
                        onMoved: value => photo.setZoom(value * photo.maxZoom)
                    }
                }

                IconButton {
                    id: zoomButton

                    icon: photo.zoom >= photo.maxZoom - 0.001 ? "zoom_out" : "zoom_in"
                    label: `${Math.round(photo.zoom * 100)}%`
                    onClicked: photo.cycle()
                }

                IconButton {
                    id: photoFullButton

                    icon: root.fullscreen ? "fullscreen_exit" : "fullscreen"
                    onClicked: root.toggleFullscreen()
                }

                IconButton {
                    id: infoButton

                    icon: "info"
                    checked: info.open
                    onClicked: info.open = !info.open
                }
            }

            // Videos: play, pause and seek.
            Rectangle {
                id: panel

                // 65% of the window's width, centred (music's small window:
                // all of it).
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Look.sp(12)
                width: win.isAudio ? parent.width - 2 * Look.sp(12) : parent.width * 0.65
                height: Look.px(52)
                radius: height / 2
                color: Look.container
                visible: win.isMedia

                HoverHandler {
                    id: panelHover
                }

                IconButton {
                    id: playButton

                    anchors.left: parent.left
                    anchors.leftMargin: Look.px(6)
                    anchors.verticalCenter: parent.verticalCenter
                    icon: video.playbackState === MediaPlayer.PlayingState ? "pause" : "play_arrow"
                    checked: true
                    onClicked: video.toggle()
                }

                Text {
                    id: elapsed

                    anchors.left: playButton.right
                    anchors.leftMargin: Look.px(12)
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.time(seek.dragging ? seek.shown * video.duration : video.position)
                    color: Look.onSurface
                    font.family: Look.fontFamily
                    font.pixelSize: Look.px(13)
                    font.features: ({ tnum: 1 })
                }

                SeekBar {
                    id: seek

                    anchors.left: elapsed.right
                    anchors.right: total.left
                    anchors.leftMargin: Look.px(12)
                    anchors.rightMargin: Look.px(12)
                    anchors.verticalCenter: parent.verticalCenter
                    value: video.duration > 0 ? video.position / video.duration : 0
                    onMoved: value => video.seek(value * video.duration)
                }

                Text {
                    id: total

                    anchors.right: repeatButton.left
                    anchors.rightMargin: Look.px(8)
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.time(video.duration)
                    color: Look.onSurfaceVariant
                    font.family: Look.fontFamily
                    font.pixelSize: Look.px(13)
                    font.features: ({ tnum: 1 })
                }

                // Over again from the start when it ends.
                IconButton {
                    id: repeatButton

                    anchors.right: muteButton.left
                    anchors.rightMargin: Look.px(2)
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "repeat"
                    checked: video.loops === MediaPlayer.Infinite
                    onClicked: video.loops = checked ? 1 : MediaPlayer.Infinite
                }

                IconButton {
                    id: muteButton

                    anchors.right: mediaFullButton.left
                    anchors.rightMargin: Look.px(2)
                    anchors.verticalCenter: parent.verticalCenter
                    icon: video.muted ? "volume_off" : "volume_up"
                    onClicked: video.muted = !video.muted
                }

                IconButton {
                    id: mediaFullButton

                    anchors.right: parent.right
                    anchors.rightMargin: Look.px(6)
                    anchors.verticalCenter: parent.verticalCenter
                    icon: root.fullscreen ? "fullscreen_exit" : "fullscreen"
                    onClicked: root.toggleFullscreen()
                }
            }
        }

        // The photo's details, above their button: stay open (I or the
        // button) until closed.
        Rectangle {
            id: info

            property bool open: false
            readonly property bool hovered: infoHover.hovered && visible

            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: Look.sp(12)
            anchors.bottomMargin: Look.sp(12) + Look.px(40) + Look.sp(6)
            width: Look.px(300)
            height: details.implicitHeight + 2 * Look.sp(12)
            radius: Look.round(20)
            color: Look.container
            opacity: open && win.isPhoto ? 1 : 0
            visible: opacity > 0

            Behavior on opacity {
                NumberAnimation {
                    duration: 200
                    easing.type: Easing.OutCubic
                }
            }

            HoverHandler {
                id: infoHover
            }

            Column {
                id: details

                readonly property var rows: [["Name", win.baseName(win.current)], ["Size", photo.ready ? `${photo.natW} × ${photo.natH}` : "—"], ["File", win.index >= 0 ? win.size(folder.get(win.index, "fileSize")) : "—"], ["Type", win.type.toUpperCase()], ["Modified", win.index >= 0 ? Qt.formatDateTime(folder.get(win.index, "fileModified"), "d MMM yyyy, hh:mm") : "—"], ["Folder", win.dirName(win.current).replace(Look.home, "~")], ["Position", win.index >= 0 ? `${win.index + 1} of ${folder.count}` : "—"]]

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Look.sp(12)
                anchors.leftMargin: Look.sp(16)
                anchors.rightMargin: Look.sp(16)
                spacing: Look.sp(6)

                Repeater {
                    model: details.rows

                    Item {
                        id: detail

                        required property var modelData

                        width: details.width
                        implicitHeight: value.implicitHeight

                        Text {
                            id: name

                            width: Look.px(72)
                            text: detail.modelData[0]
                            color: Look.onSurfaceVariant
                            font.family: Look.fontFamily
                            font.pixelSize: Look.px(12)
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            id: value

                            anchors.left: name.right
                            anchors.right: parent.right
                            text: detail.modelData[1]
                            color: Look.onSurface
                            font.family: Look.fontFamily
                            font.pixelSize: Look.px(12)
                            horizontalAlignment: Text.AlignRight
                            // Long names and folders: their ends matter.
                            elide: Text.ElideMiddle
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
        }
    }
}
