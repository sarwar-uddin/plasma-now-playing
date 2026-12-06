import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.mpris as Mpris

PlasmoidItem {
    id: root

    Mpris.Mpris2Model { id: mpris }

    readonly property var player: mpris.currentPlayer
    readonly property bool hasPlayer: player !== null && player !== undefined
    readonly property bool playing: hasPlayer && player.playbackStatus === Mpris.PlaybackStatus.Playing
    readonly property string track: hasPlayer ? (player.track || "") : ""
    readonly property string artist: hasPlayer ? (player.artist || "") : ""
    readonly property string album: hasPlayer ? (player.album || "") : ""
    readonly property string art: hasPlayer ? (player.artUrl || "") : ""
    // row 0 of the model is the "choose automatically" multiplexer, so real players = rows - 1
    property int modelRows: 0
    readonly property int playerCount: Math.max(0, modelRows - 1)
    function refreshRows() { modelRows = mpris.rowCount() }
    Connections {
        target: mpris
        function onRowsInserted() { root.refreshRows() }
        function onRowsRemoved() { root.refreshRows() }
        function onModelReset() { root.refreshRows() }
    }
    Component.onCompleted: refreshRows()

    Scrobbler {
        id: scrobbler
        player: root.player
        listenBrainz: Plasmoid.configuration.listenBrainz
        token: Plasmoid.configuration.listenBrainzToken.trim()
        apiBase: Plasmoid.configuration.listenBrainzApi
        localOnlyPlayers: Plasmoid.configuration.localOnlyPlayers
        ignoredPlayers: Plasmoid.configuration.ignoredPlayers
        musicChannels: Plasmoid.configuration.musicChannels
    }
    readonly property var engine: scrobbler    // the pages have their own "scrobbler" property
    property int page: 0    // 0 = now, 1 = history, 2 = stats

    function scrobbleText() {
        if (!scrobbler.eligible) return ""
        if (scrobbler.scrobbled)
            return scrobbler.uploads ? i18n("Scrobbled") : i18n("Saved to history")
        return i18n("Counts as a listen in %1", fmtTime((scrobbler.need - scrobbler.played) * 1e6))
    }
    function serviceText() {
        if (!Plasmoid.configuration.listenBrainz || scrobbler.token === "") return i18n("Local history")
        if (scrobbler.lastError === "invalid token") return i18n("ListenBrainz: token not valid")
        if (scrobbler.pending > 0) return i18np("ListenBrainz · %1 queued", "ListenBrainz · %1 queued", scrobbler.pending)
        return i18n("ListenBrainz")
    }

    readonly property color crimson: "#E0203F"
    readonly property color dim: "#9A9AA2"

    function fmtTime(us) {
        let s = Math.max(0, Math.floor((us || 0) / 1e6))
        const h = Math.floor(s / 3600); s -= h * 3600
        const m = Math.floor(s / 60); s -= m * 60
        const ss = (s < 10 ? "0" : "") + s
        return h > 0 ? h + ":" + (m < 10 ? "0" : "") + m + ":" + ss : m + ":" + ss
    }

    function nextPlayer() {
        const rows = mpris.rowCount()
        if (rows > 1) mpris.currentIndex = (mpris.currentIndex + 1) % rows
    }

    // MPRIS only pushes position on seek; poll while playing.
    Timer {
        interval: 1000; repeat: true
        running: root.playing
        onTriggered: if (root.hasPlayer) root.player.updatePosition()
    }

    preferredRepresentation: Plasmoid.formFactor === PlasmaCore.Types.Planar ? fullRepresentation : compactRepresentation
    switchWidth: Kirigami.Units.gridUnit * 18
    switchHeight: Kirigami.Units.gridUnit * 7

    toolTipMainText: hasPlayer && track ? track : i18n("Nothing playing")
    toolTipSubText: hasPlayer ? [[artist, player.identity].filter(Boolean).join(" — "), scrobbleText()].filter(Boolean).join("\n") : ""

    // Panel view: mini album art + "track · artist". Left click opens the card,
    // middle click toggles play/pause, wheel changes volume.
    compactRepresentation: MouseArea {
        id: compact
        readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
        readonly property bool showText: !vertical && root.hasPlayer && root.track.length > 0
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onClicked: mouse => {
            if (mouse.button === Qt.MiddleButton && root.hasPlayer) root.player.PlayPause()
            else root.expanded = !root.expanded
        }
        onWheel: wheel => {
            if (!root.hasPlayer) return
            const step = Plasmoid.configuration.volumeStep / 100
            const delta = wheel.angleDelta.y > 0 ? step : wheel.angleDelta.y < 0 ? -step : 0
            if (delta !== 0) root.player.changeVolume(delta, true)
        }

        readonly property int maxText: Kirigami.Units.gridUnit * 14
        Layout.minimumWidth: vertical ? -1 : miniRow.implicitWidth
        Layout.preferredWidth: vertical ? -1 : miniRow.implicitWidth
        Layout.maximumWidth: vertical ? Infinity : miniRow.implicitWidth

        RowLayout {
            id: miniRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.horizontalCenter: compact.vertical ? parent.horizontalCenter : undefined
            spacing: Kirigami.Units.smallSpacing

            Rectangle {
                id: thumb
                readonly property int side: Math.max(16, (compact.vertical ? compact.width : compact.height) - 4)
                Layout.preferredWidth: side
                Layout.preferredHeight: side
                radius: 2
                color: "#0D0D0F"
                border.color: root.playing ? Qt.rgba(224 / 255, 32 / 255, 63 / 255, 0.7) : "#2A2A2E"
                border.width: 1
                Image {
                    id: miniCover
                    anchors.fill: parent
                    anchors.margins: 1
                    source: root.art
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize: Qt.size(64, 64)
                    visible: status === Image.Ready
                }
                Kirigami.Icon {
                    anchors.fill: parent
                    anchors.margins: 2
                    visible: miniCover.status !== Image.Ready
                    source: root.playing ? "media-playback-start" : (root.hasPlayer ? "media-playback-pause" : "media-playback-stop")
                    active: compact.containsMouse
                    opacity: root.hasPlayer ? 1 : 0.6
                }
                // progress towards counting as a listen; solid once it has
                Rectangle {
                    anchors.left: parent.left; anchors.bottom: parent.bottom
                    anchors.margins: 1
                    height: 2
                    visible: scrobbler.eligible
                    width: (parent.width - 2) * scrobbler.progress
                    color: root.crimson
                    opacity: scrobbler.scrobbled ? 1 : 0.75
                    z: 2
                }
                // paused overlay on top of real art
                Rectangle {
                    anchors.fill: parent
                    visible: miniCover.visible && root.hasPlayer && !root.playing
                    color: Qt.rgba(0, 0, 0, 0.5)
                    radius: parent.radius
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: parent.width * 0.6; height: width
                        source: "media-playback-pause"
                    }
                }
            }

            ColumnLayout {
                visible: compact.showText
                spacing: -2
                Layout.maximumWidth: compact.maxText
                PC3.Label {
                    Layout.fillWidth: true
                    Layout.maximumWidth: compact.maxText
                    text: root.track
                    font.pixelSize: Math.max(9, Math.round(compact.height * 0.42))
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                PC3.Label {
                    Layout.fillWidth: true
                    Layout.maximumWidth: compact.maxText
                    visible: root.artist.length > 0
                    text: root.artist
                    color: root.dim
                    font.pixelSize: Math.max(8, Math.round(compact.height * 0.34))
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }
        }
    }

    fullRepresentation: Item {
        id: card
        Layout.minimumWidth: Kirigami.Units.gridUnit * 22
        Layout.minimumHeight: 214    // the Stats page needs this much
        Layout.preferredWidth: 620
        Layout.preferredHeight: 214
        clip: true

        // ---- blurred album art backdrop ----------------------------------
        Image {
            id: backdropSrc
            anchors.fill: parent
            source: Plasmoid.configuration.blurredBackground ? root.art : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize: Qt.size(128, 128)
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            source: backdropSrc
            visible: backdropSrc.status === Image.Ready
            blurEnabled: true
            blur: 1.0
            blurMax: 64
            saturation: -0.1
            brightness: -0.35
            opacity: 0.8
        }

        // scroll anywhere on the card for volume
        WheelHandler {
            enabled: root.hasPlayer
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const step = Plasmoid.configuration.volumeStep / 100
                const delta = event.angleDelta.y > 0 ? step : event.angleDelta.y < 0 ? -step : 0
                if (delta !== 0) root.player.changeVolume(delta, true)
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing

        // ---- tabs + service status + player chip -----------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            Repeater {
                model: [i18n("Now Playing"), i18n("History"), i18n("Stats")]
                delegate: PC3.ToolButton {
                    required property int index
                    required property string modelData
                    text: modelData
                    font: Kirigami.Theme.smallFont
                    flat: true
                    checkable: true
                    checked: root.page === index
                    opacity: checked ? 1 : 0.6
                    onClicked: root.page = index
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - Kirigami.Units.largeSpacing
                        height: 2
                        color: root.crimson
                        visible: parent.checked
                    }
                }
            }
            Item { Layout.fillWidth: true }
            PC3.Label {
                text: root.serviceText()
                color: scrobbler.lastError === "invalid token" ? root.crimson : root.dim
                font: Kirigami.Theme.smallFont
                Layout.rightMargin: Kirigami.Units.smallSpacing
                HoverHandler { id: svcHover }
                PC3.ToolTip.visible: svcHover.hovered && scrobbler.lastError !== ""
                PC3.ToolTip.text: i18n("Last upload failed: %1. Listens stay queued and are retried.", scrobbler.lastError)
            }
            // player chip: click to cycle through players
            PC3.ToolButton {
                visible: root.hasPlayer
                flat: true
                icon.name: root.hasPlayer ? (root.player.iconName || "multimedia-player") : ""
                text: root.hasPlayer ? root.player.identity : ""
                font: Kirigami.Theme.smallFont
                enabled: root.playerCount > 1
                onClicked: root.nextPlayer()
                PC3.ToolTip.text: i18n("Switch player")
                PC3.ToolTip.visible: hovered && enabled
            }
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: root.page

        RowLayout {
            spacing: Kirigami.Units.largeSpacing

            // ---- album art ------------------------------------------------
            Rectangle {
                Layout.fillHeight: true
                Layout.maximumHeight: 170
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: height
                Layout.maximumWidth: 170
                radius: 4
                color: "#0D0D0F"
                border.color: root.playing ? Qt.rgba(224 / 255, 32 / 255, 63 / 255, 0.6) : "#2A2A2E"
                border.width: 1

                Image {
                    id: cover
                    anchors.fill: parent
                    anchors.margins: 1
                    source: root.art
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize: Qt.size(256, 256)
                    visible: status === Image.Ready
                }
                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: parent.width * 0.5; height: width
                    visible: cover.status !== Image.Ready
                    source: root.hasPlayer && root.player.iconName ? root.player.iconName : "media-optical-audio"
                    opacity: 0.6
                }
            }

            // ---- text + controls -----------------------------------------
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 2

                PC3.Label {
                    Layout.fillWidth: true
                    text: root.hasPlayer ? (root.track || i18n("Unknown track")) : i18n("Nothing playing")
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.25
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                PC3.Label {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: [root.artist, root.album].filter(Boolean).join("  ·  ")
                    color: root.dim
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: statusLabel.text.length > 0 || musicButton.visible
                    spacing: Kirigami.Units.smallSpacing
                    PC3.Label {
                        id: statusLabel
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: scrobbler.ignored ? i18n("Not recorded (ignored player)")
                            : scrobbler.video ? i18n("Not recorded (doesn't look like music)")
                            : root.scrobbleText()
                        color: scrobbler.scrobbled ? root.crimson : root.dim
                        font: Kirigami.Theme.smallFont
                        opacity: 0.85
                    }
                    PC3.ToolButton {
                        id: musicButton
                        visible: scrobbler.video && root.artist !== ""
                        text: i18n("It's music")
                        font: Kirigami.Theme.smallFont
                        PC3.ToolTip.text: i18n("Always count %1 as music", root.artist)
                        PC3.ToolTip.visible: hovered
                        onClicked: Plasmoid.configuration.musicChannels =
                            [Plasmoid.configuration.musicChannels, root.artist].filter(s => s.trim()).join(", ")
                    }
                }

                Item { Layout.fillHeight: true }

                SeekBar {
                    Layout.fillWidth: true
                    visible: root.hasPlayer
                    position: root.hasPlayer ? root.player.position : 0
                    length: root.hasPlayer ? root.player.length : 0
                    seekable: root.hasPlayer && root.player.canSeek
                    onSeekRequested: target => root.player.position = target
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: root.hasPlayer
                    spacing: 0

                    PC3.Label {
                        text: root.hasPlayer ? root.fmtTime(root.player.position) : ""
                        color: root.dim
                        font: Kirigami.Theme.smallFont
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 3
                    }
                    Item { Layout.fillWidth: true }

                    PC3.ToolButton {
                        icon.name: "media-playlist-shuffle"
                        checkable: true
                        checked: root.hasPlayer && root.player.shuffle === Mpris.ShuffleStatus.On
                        enabled: root.hasPlayer && root.player.canControl && root.player.shuffle !== Mpris.ShuffleStatus.Unknown
                        onClicked: root.player.shuffle = checked ? Mpris.ShuffleStatus.On : Mpris.ShuffleStatus.Off
                    }
                    PC3.ToolButton {
                        icon.name: "media-skip-backward"
                        enabled: root.hasPlayer && root.player.canGoPrevious
                        onClicked: root.player.Previous()
                    }
                    PC3.ToolButton {
                        icon.name: root.playing ? "media-playback-pause" : "media-playback-start"
                        icon.width: Kirigami.Units.iconSizes.medium
                        icon.height: Kirigami.Units.iconSizes.medium
                        enabled: root.hasPlayer && (root.playing ? root.player.canPause : root.player.canPlay)
                        onClicked: root.player.PlayPause()
                    }
                    PC3.ToolButton {
                        icon.name: "media-skip-forward"
                        enabled: root.hasPlayer && root.player.canGoNext
                        onClicked: root.player.Next()
                    }
                    PC3.ToolButton {
                        id: loopButton
                        readonly property int loop: root.hasPlayer ? root.player.loopStatus : Mpris.LoopStatus.Unknown
                        icon.name: "media-playlist-repeat"
                        checkable: true
                        checked: loop === Mpris.LoopStatus.Playlist || loop === Mpris.LoopStatus.Track
                        enabled: root.hasPlayer && root.player.canControl && loop !== Mpris.LoopStatus.Unknown
                        PC3.ToolTip.text: loop === Mpris.LoopStatus.Track ? i18n("Repeat track")
                                        : loop === Mpris.LoopStatus.Playlist ? i18n("Repeat playlist") : i18n("Repeat off")
                        PC3.ToolTip.visible: hovered
                        // "1" badge for repeat-one (the icon theme has no repeat-song icon)
                        PC3.Label {
                            visible: loopButton.loop === Mpris.LoopStatus.Track
                            anchors.right: parent.right; anchors.bottom: parent.bottom
                            anchors.rightMargin: 3; anchors.bottomMargin: 1
                            text: "1"
                            font.pixelSize: 9; font.weight: Font.Bold
                            color: root.crimson
                        }
                        // None -> Playlist -> Track -> None
                        onClicked: {
                            const s = root.player.loopStatus
                            root.player.loopStatus = s === Mpris.LoopStatus.None ? Mpris.LoopStatus.Playlist
                                                   : s === Mpris.LoopStatus.Playlist ? Mpris.LoopStatus.Track
                                                   : Mpris.LoopStatus.None
                        }
                    }

                    Item { Layout.fillWidth: true }
                    PC3.Label {
                        horizontalAlignment: Text.AlignRight
                        text: root.hasPlayer && root.player.length > 0 ? root.fmtTime(root.player.length) : ""
                        color: root.dim
                        font: Kirigami.Theme.smallFont
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 3
                    }
                }
            }
        }

        HistoryPage {
            scrobbler: root.engine
            active: root.expanded && root.page === 1 || Plasmoid.formFactor === PlasmaCore.Types.Planar && root.page === 1
            crimson: root.crimson
            dim: root.dim
        }
        StatsPage {
            scrobbler: root.engine
            active: root.expanded && root.page === 2 || Plasmoid.formFactor === PlasmaCore.Types.Planar && root.page === 2
            crimson: root.crimson
            dim: root.dim
        }
        }
        }
    }
}
