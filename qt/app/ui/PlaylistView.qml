// 歌单详情：单一滚动链、虚拟化完整曲目列表（Cloudy 玻璃面板）。
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    property var detail: bridge.playlistDetail
    readonly property var songs: bridge.songsModel
    readonly property var tc: bridge.themeColors
    readonly property color glassDivider: bridge.darkMode ? "#0dffffff" : "#0b000000"
    property string filterQuery: ""
    readonly property string normalizedFilter: filterQuery.trim().toLowerCase()
    readonly property bool isFiltering: normalizedFilter.length > 0
    property var filteredEntries: []
    property int filterRevision: 0
    property string playlistIdentity: ""
    property real scrollYBeforeReset: 0
    property bool scrollToBeginningPending: false

    function rebuildFilter() {
        var q = root.normalizedFilter
        if (!q || !root.songs) {
            root.filteredEntries = []
            return
        }
        var out = []
        var total = root.songs.count
        for (var i = 0; i < total; ++i) {
            var s = root.songs.get(i)
            if (!s) continue
            var name = String(s.name || "").toLowerCase()
            var artist = String(s.artist || "").toLowerCase()
            var album = String(s.album || "").toLowerCase()
            if (name.indexOf(q) >= 0 || artist.indexOf(q) >= 0 || album.indexOf(q) >= 0) {
                out.push({ songIndex: i, song: s })
            }
        }
        root.filteredEntries = out
    }

    onNormalizedFilterChanged: rebuildFilter()

    function scrollToTopSmooth() {
        list.cancelFlick()
        smoothWheel.stop()
        scrollTopAnim.stop()
        scrollTopAnim.from = list.contentY
        scrollTopAnim.to = list.originY
        scrollTopAnim.start()
    }

    NumberAnimation {
        id: scrollTopAnim
        target: list
        property: "contentY"
        duration: 380
        easing.type: Easing.OutCubic
    }

    function duration(value) {
        var seconds = Math.floor(value || 0)
        return Math.floor(seconds / 60) + ":" + ((seconds % 60) < 10 ? "0" : "") + (seconds % 60)
    }
    function accent() {
        return "#fa2d48"
    }
    function currentPlaylistIdentity() {
        var source = detail && detail.source ? String(detail.source) : ""
        var identity = detail && (detail.id || detail.platformId || detail.name)
                ? String(detail.id || detail.platformId || detail.name) : ""
        return source + ":" + identity
    }
    function syncPlaylistIdentity() {
        var nextIdentity = currentPlaylistIdentity()
        if (nextIdentity === ":" || nextIdentity === playlistIdentity)
            return

        scrollToBeginningPending = playlistIdentity !== ""
        playlistIdentity = nextIdentity
        if (scrollToBeginningPending)
            Qt.callLater(function() { list.positionViewAtBeginning() })
    }
    function restoreScrollPosition(value) {
        var minimum = list.originY
        var maximum = Math.max(minimum, minimum + list.contentHeight - list.height)
        list.contentY = Math.max(minimum, Math.min(maximum, value))
    }

    onDetailChanged: syncPlaylistIdentity()
    Component.onCompleted: syncPlaylistIdentity()

    Connections {
        target: root.songs
        function onModelAboutToBeReset() {
            root.scrollYBeforeReset = root.scrollToBeginningPending ? list.originY : list.contentY
        }
        function onModelReset() {
            var restoreY = root.scrollYBeforeReset
            root.scrollToBeginningPending = false
            root.filterRevision += 1
            root.rebuildFilter()
            Qt.callLater(function() { root.restoreScrollPosition(restoreY) })
        }
        function onDataChanged() {
            root.filterRevision += 1
            if (root.isFiltering) root.rebuildFilter()
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        anchors.topMargin: 0
        clip: true
        model: root.isFiltering ? root.filteredEntries : root.songs
        spacing: 0
        reuseItems: !root.isFiltering
        cacheBuffer: 610
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        maximumFlickVelocity: 4200
        flickDeceleration: 5200
        headerPositioning: ListView.InlineHeader
        ScrollBar.vertical: AppScrollBar {}
        SmoothWheel { id: smoothWheel; flickable: list }

        header: Item {
            width: list.width
            height: 340

            Item {
                id: heroCard
                anchors.left: parent.left
                anchors.right: parent.right
                y: 72
                height: 206

                GlassSurface {
                    anchors.fill: parent
                    radius: 16
                    variant: "card"
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 22
                    spacing: 22

                    RoundedImage {
                        Layout.preferredWidth: 158
                        Layout.preferredHeight: 158
                        radius: root.detail.kind === "artist" ? 79 : 14
                        source: root.detail.cover || ""
                        preferredSourceSize: 420
                        fallbackColor: "#e2e6ec"
                        AppIcon {
                            anchors.centerIn: parent
                            visible: !root.detail.cover
                            name: root.detail.kind === "artist" ? "user" : (root.detail.kind === "album" ? "disc" : "music")
                            color: "#a1a8b4"
                            width: 42
                            height: 42
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 9

                        RowLayout {
                            spacing: 7
                            AppIcon {
                                name: root.detail.kind === "artist" ? "user" : (root.detail.kind === "album" ? "disc" : "list-music")
                                color: root.accent()
                                Layout.preferredWidth: 16
                                Layout.preferredHeight: 16
                            }
                            Text {
                                text: (root.detail.source || "NETEASE").toUpperCase()
                                      + (root.detail.kind === "artist" ? " 歌手"
                                         : (root.detail.kind === "album" ? " 专辑" : " 歌单"))
                                color: root.accent()
                                font.pixelSize: 10
                                font.bold: true
                                font.letterSpacing: 1.1
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: root.detail.name || "歌单详情"
                            color: root.tc.textTitle
                            font.pixelSize: 30
                            font.bold: true
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.maximumWidth: 576
                            text: root.detail.description || "精选热门音乐"
                            color: "#7d8796"
                            font.pixelSize: 11
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            clip: true
                        }
                        Item {
                            Layout.preferredWidth: 128
                            Layout.preferredHeight: 36
                            scale: plPlayHit.pressed ? 0.96 : 1.0
                            Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                            GlassSurface {
                                anchors.fill: parent
                                radius: 18
                                variant: "accent"
                                accentColor: root.accent()
                                hovered: plPlayHit.containsMouse
                                pressed: plPlayHit.pressed
                            }
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 6
                                AppIcon {
                                    name: "play"
                                    color: "white"
                                    fillColor: "white"
                                    Layout.preferredWidth: 12
                                    Layout.preferredHeight: 12
                                }
                                Text {
                                    text: root.isFiltering
                                          ? ("匹配 " + root.filteredEntries.length + " / " + root.songs.count)
                                          : ("播放全部 (" + root.songs.count + ")")
                                    color: "white"; font.pixelSize: 11; font.weight: Font.DemiBold
                                }
                            }
                            MouseArea {
                                id: plPlayHit
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.isFiltering && root.filteredEntries.length > 0)
                                        bridge.play(root.filteredEntries[0].songIndex)
                                    else if (root.songs.count)
                                        bridge.play(0)
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: tableHeader
                anchors.left: parent.left
                anchors.right: parent.right
                y: 298
                height: 38
                radius: 10
                color: bridge.darkMode ? "#12ffffff" : "#08000000"
                border.width: 0

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 0
                    Head { text: "#"; Layout.preferredWidth: 44; horizontalAlignment: Text.AlignHCenter }
                    Head { text: "标题"; Layout.fillWidth: true }
                    Head { text: "歌手"; Layout.preferredWidth: 150 }
                    Head { text: "专辑"; Layout.preferredWidth: 170 }
                    Head { text: "喜欢"; Layout.preferredWidth: 42; horizontalAlignment: Text.AlignHCenter }
                    Head { text: "时长"; Layout.preferredWidth: 54; horizontalAlignment: Text.AlignRight }
                }
            }
        }

        delegate: Rectangle {
            id: songRow
            required property int index
            readonly property var songItem: {
                var _rev = root.filterRevision
                if (root.isFiltering) {
                    var entry = root.filteredEntries[index]
                    return (entry && entry.song) ? entry.song : ({})
                }
                return root.songs.get(index) || ({})
            }
            readonly property int realIndex: {
                if (root.isFiltering) {
                    var entry = root.filteredEntries[index]
                    return entry ? Number(entry.songIndex) : index
                }
                return index
            }
            readonly property bool isCurrentSong: !!(bridge.currentSong && bridge.currentSong.id && songRow.songItem.id && bridge.currentSong.id === songRow.songItem.id)
            readonly property bool isLast: index === list.count - 1
            width: list.width
            height: 60
            radius: 12
            color: songRow.isCurrentSong
                   ? (bridge.darkMode ? "#1afa2d48" : "#12fa2d48")
                   : (hit.containsMouse ? (bridge.darkMode ? "#12ffffff" : "#09000000") : (bridge.darkMode ? "#00ffffff" : "#00000000"))
            Behavior on color { ColorAnimation { duration: 130 } }

            Rectangle {
                visible: !songRow.isLast && !hit.containsMouse && !songRow.isCurrentSong
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                anchors.bottom: parent.bottom
                height: 1
                color: root.glassDivider
            }

            MouseArea {
                id: hit
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                preventStealing: false
                onClicked: bridge.play(songRow.realIndex)
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                spacing: 0

                Item {
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 24
                    Text {
                        anchors.centerIn: parent
                        visible: !songRow.isCurrentSong
                        text: songRow.realIndex + 1
                        color: hit.containsMouse ? root.accent() : "#a1a8b4"
                        font.pixelSize: 11
                    }
                    NowPlayingBars {
                        anchors.centerIn: parent
                        visible: songRow.isCurrentSong
                        playing: bridge.isPlaying
                        color: "#fa2d48"
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 11
                    RoundedImage {
                        Layout.preferredWidth: 38
                        Layout.preferredHeight: 38
                        radius: 9
                        source: songRow.songItem.cover || ""
                        preferredSourceSize: 180
                        fallbackColor: "#e3e7ed"
                        scale: hit.containsMouse ? 1.04 : 1.0
                        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: songRow.songItem.name || "未知歌曲"
                        color: songRow.isCurrentSong ? "#fa2d48" : root.tc.textTitle
                        font.pixelSize: 12
                        font.bold: true
                        elide: Text.ElideRight
                        Behavior on color { ColorAnimation { duration: 130 } }
                    }
                    Rectangle {
                        visible: songRow.songItem.vip === true
                        Layout.preferredWidth: visible ? 28 : 0
                        Layout.preferredHeight: 17
                        radius: 5
                        color: "#2af59e0b"
                        border.color: "#38d99a24"
                        Text { anchors.centerIn: parent; text: "VIP"; color: "#a66b19"; font.pixelSize: 8; font.bold: true }
                    }
                }
                Text { text: songRow.songItem.artist || ""; color: root.tc.textSecondary; font.pixelSize: 11; Layout.preferredWidth: 150; elide: Text.ElideRight }
                Text { text: songRow.songItem.album || ""; color: root.tc.textMuted; font.pixelSize: 11; Layout.preferredWidth: 170; elide: Text.ElideRight }
                Item {
                    Layout.preferredWidth: 42
                    Layout.preferredHeight: 32
                    readonly property bool liked: songRow.songItem.isLiked === true
                    AppIcon {
                        anchors.centerIn: parent
                        name: "heart"
                        width: 15
                        height: 15
                        strokeWidth: 1.9
                        color: parent.liked ? "#fa2d48" : (likeHit.containsMouse ? "#fa2d48" : "#8e94a0")
                        fillColor: parent.liked ? "#fa2d48" : "none"
                        opacity: parent.liked || hit.containsMouse || likeHit.containsMouse ? 1.0 : 0.42
                        scale: likeHit.pressed ? 0.85 : (likeHit.containsMouse ? 1.12 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                    }
                    MouseArea {
                        id: likeHit
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function(mouse) {
                            mouse.accepted = true
                            if (songRow.songItem.id) bridge.toggle_like(songRow.songItem.id)
                        }
                    }
                }
                Text { text: root.duration(songRow.songItem.duration); color: "#929aa7"; font.pixelSize: 11; Layout.preferredWidth: 54; horizontalAlignment: Text.AlignRight }
            }
        }

        footer: Item {
            width: list.width
            height: root.isFiltering && root.filteredEntries.length === 0 ? 180 : 106
            Text {
                anchors.centerIn: parent
                visible: root.isFiltering && root.filteredEntries.length === 0
                text: "当前歌单内未找到匹配“" + root.filterQuery.trim() + "”的歌曲"
                color: root.tc.textMuted
                font.pixelSize: 12
            }
        }
    }

    // 右下角悬浮一键置顶球（位于悬浮播放控件正上方）
    Item {
        id: scrollTopFab
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 98
        width: 40
        height: 40
        z: 30
        readonly property bool shown: list.contentY > 240
        opacity: shown ? 1.0 : 0.0
        scale: topFabHit.pressed ? 0.90 : (shown ? (topFabHit.containsMouse ? 1.06 : 1.0) : 0.78)
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        GlassSurface {
            anchors.fill: parent
            radius: 20
            variant: "button"
            active: true
            hovered: topFabHit.containsMouse
            pressed: topFabHit.pressed
        }

        AppIcon {
            anchors.centerIn: parent
            name: "arrow-up"
            width: 16
            height: 16
            strokeWidth: 2.1
            color: topFabHit.containsMouse ? "#fa2d48" : root.tc.textTitle
            Behavior on color { ColorAnimation { duration: 120 } }
        }

        MouseArea {
            id: topFabHit
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.scrollToTopSmooth()
            ToolTip.visible: containsMouse
            ToolTip.text: "回到顶部"
            ToolTip.delay: 300
        }
    }

    component Head: Text {
        color: "#929aa7"
        font.pixelSize: 10
        font.bold: true
        font.letterSpacing: 1.0
        elide: Text.ElideRight
    }
}
