// ListenNowView.qml — 立推荐（原版 1:1 精确复刻：高清封面、3张倾斜重叠卡片、每日推荐与精选曲目）
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: root
    background: null
    padding: 0
    clip: true
    contentWidth: availableWidth
    contentHeight: homeColumn.y + homeColumn.implicitHeight + 110
    SmoothWheel { flickable: root.contentItem }

    function timeGreeting() {
        var h = new Date().getHours()
        if (h < 6) return "夜深了"
        if (h < 11) return "早上好"
        if (h < 14) return "中午好"
        if (h < 18) return "下午好"
        return "晚上好"
    }

    function resetScrollPosition() {
        if (root.contentItem)
            root.contentItem.contentY = 0
    }

    onVisibleChanged: {
        hoveredTrackIndex = -1
        if (visible) {
            Qt.callLater(root.resetScrollPosition)
            root.syncHomeSnapshot()
        }
    }
    Component.onCompleted: {
        Qt.callLater(root.resetScrollPosition)
        root.syncHomeSnapshot()
    }

    Connections {
        target: bridge
        function onViewModeChanged(mode) {
            if (mode === "discover") {
                Qt.callLater(root.resetScrollPosition)
                Qt.callLater(root.syncHomeSnapshot)
            }
        }
        function onPlatformChanged() {
            root.cachedHomeSignature = ""
            Qt.callLater(root.syncHomeSnapshot)
        }
        function onFavoritesChanged() {
            root.favRevision += 1
        }
    }

    readonly property var songsList: bridge.songsModel
    readonly property var homePlaylists: bridge.homePlaylistsModel
    readonly property var tc: bridge.themeColors
    property var cachedHomeSongs: []
    property string cachedHomeSignature: ""
    property int favRevision: 0
    property int playlistRevision: 0
    readonly property bool compactWidth: availableWidth < 820
    // One shared hover owner prevents several delegates from retaining their
    // animated hover state when the pointer crosses rows very quickly.
    property int hoveredTrackIndex: -1

    // 仅在主页视图且曲目签名真正变化时刷新主页快照，彻底杜绝切页回主页时的委托销毁、封面重解码卡顿与闪烁
    function syncHomeSnapshot() {
        if (bridge.viewMode !== "discover" || !root.songsList) return
        var n = Math.min(root.songsList.count, 10)
        if (n <= 0) return
        var sigParts = [bridge.platform, String(n)]
        var list = []
        for (var i = 0; i < n; ++i) {
            var s = root.songsList.get(i)
            if (!s) continue
            list.push({
                id: s.id || "",
                name: s.name || "",
                artist: s.artist || "",
                album: s.album || "",
                cover: s.cover || "",
                duration: s.duration || 0,
                vip: !!s.vip,
                isLiked: !!s.isLiked
            })
            sigParts.push(String(s.id || "") + ":" + String(s.cover || ""))
        }
        var sig = sigParts.join("|")
        if (sig === root.cachedHomeSignature && root.cachedHomeSongs.length === list.length)
            return
        root.cachedHomeSignature = sig
        root.cachedHomeSongs = list
    }

    Connections {
        target: root.songsList
        function onModelReset() { root.syncHomeSnapshot() }
        function onRowsInserted() { root.syncHomeSnapshot() }
    }
    Connections {
        target: root.homePlaylists
        function onModelReset() { root.playlistRevision += 1 }
    }

    function getHighResCover(rawUrl, size) {
        if (!rawUrl) return ""
        var s = size || 500
        var processed = rawUrl.replace("http://", "https://")
        if (processed.indexOf("music.126.net") !== -1) {
            return processed.split("?")[0] + "?param=" + s + "y" + s
        }
        if (processed.indexOf("gtimg.cn") !== -1) {
            var sz = s >= 400 ? "500x500" : "300x300"
            return processed.replace(/R\d+x\d+M/, "R" + sz + "M")
        }
        return processed
    }

    function getSongCover(idx, size) {
        var song = (idx >= 0 && idx < root.cachedHomeSongs.length) ? root.cachedHomeSongs[idx] : null
        if (song && song.cover) {
            return root.getHighResCover(song.cover, size || 500)
        }
        return ""
    }

    function getHomePlaylist(idx) {
        var revision = root.playlistRevision
        return root.homePlaylists.get(idx)
    }

    function getPlaylistCover(idx, fallbackSong, size) {
        var playlist = root.getHomePlaylist(idx)
        if (playlist && playlist.cover) return root.getHighResCover(playlist.cover, size || 500)
        return root.getSongCover(fallbackSong, size || 500)
    }

    function getPlaylistName(idx, fallbackName) {
        var playlist = root.getHomePlaylist(idx)
        return playlist && playlist.name ? playlist.name : fallbackName
    }

    function getPlaylistDescription(idx, fallbackText) {
        var playlist = root.getHomePlaylist(idx)
        return playlist && playlist.description ? playlist.description : fallbackText
    }

    ColumnLayout {
        id: homeColumn
        width: Math.max(0, root.availableWidth - 25)
        x: 10
        y: 72
        spacing: 0

        // ---------- 1. 顶部 Header（真实时段问候 + 克制平台标识） ----------
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 74
            Layout.bottomMargin: 16

            ColumnLayout {
                anchors.left: parent.left
                anchors.top: parent.top
                spacing: 4

                Text {
                    text: root.timeGreeting()
                    color: root.tc.textMuted
                    font.pixelSize: 12
                    font.weight: Font.Medium
                }

                RowLayout {
                    spacing: 12

                    Text {
                        text: "现在就听"
                        color: root.tc.textPrimary
                        font.pixelSize: 30
                        font.weight: Font.Bold
                    }

                    Rectangle {
                        Layout.preferredHeight: 22
                        Layout.preferredWidth: pillRow.implicitWidth + 18
                        radius: 11
                        color: bridge.darkMode ? "#14ffffff" : "#90ffffff"
                        border.color: bridge.darkMode ? "#1cffffff" : "#160f172a"

                        Row {
                            id: pillRow
                            anchors.centerIn: parent
                            spacing: 6
                            Rectangle {
                                width: 6; height: 6; radius: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: bridge.platform === "qq" ? "#10b981" : "#ff2d55"
                            }
                            Text {
                                text: bridge.platform === "qq" ? "QQ 音乐" : "网易云音乐"
                                color: root.tc.textSecondary
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }
                        }
                    }
                }
            }

            Text {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 4
                text: Qt.formatDate(new Date(), "M月d日 ddd")
                color: root.tc.textMuted
                font.pixelSize: 11
            }
        }

        // ---------- 2. 每日推荐液态玻璃卡片 ----------
        Item {
            id: dailyHero
            Layout.fillWidth: true
            Layout.preferredHeight: root.compactWidth ? 230 : 244
            Layout.bottomMargin: 24

            GlassSurface {
                anchors.fill: parent
                radius: 18
                variant: "card"
            }

            // 左侧标题与操作按钮
            ColumnLayout {
                anchors.left: parent.left
                anchors.leftMargin: root.compactWidth ? 24 : 32
                anchors.right: artStack.left
                anchors.rightMargin: root.compactWidth ? 16 : 24
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                Text {
                    Layout.fillWidth: true
                    text: "每日推荐"
                    color: root.tc.textPrimary
                    font.pixelSize: root.compactWidth ? 32 : 38
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    text: "基于当前平台整理的今日精选曲目"
                    color: root.tc.textSecondary
                    font.pixelSize: 13
                    Layout.topMargin: 8
                    elide: Text.ElideRight
                }

                RowLayout {
                    spacing: 10
                    Layout.topMargin: 22

                    Item {
                        Layout.preferredWidth: 106
                        Layout.preferredHeight: 36
                        scale: heroPlayHit.pressed ? 0.96 : 1.0
                        Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                        GlassSurface {
                            anchors.fill: parent
                            radius: 18
                            variant: "accent"
                            hovered: heroPlayHit.containsMouse
                            pressed: heroPlayHit.pressed
                        }

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 6
                            AppIcon { name: "play"; color: "#ffffff"; fillColor: "#ffffff"; width: 12; height: 12 }
                            Text { text: "播放全部"; color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold }
                        }

                        MouseArea {
                            id: heroPlayHit
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.songsList.count > 0) bridge.play(0)
                        }
                    }

                    Item {
                        Layout.preferredWidth: 96
                        Layout.preferredHeight: 36
                        scale: heroListHit.pressed ? 0.96 : 1.0
                        Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                        GlassSurface {
                            anchors.fill: parent
                            radius: 18
                            variant: "button"
                            hovered: heroListHit.containsMouse
                            pressed: heroListHit.pressed
                        }

                        Text { anchors.centerIn: parent; text: "查看歌单"; color: root.tc.textTitle; font.pixelSize: 12; font.weight: Font.Medium }

                        MouseArea {
                            id: heroListHit
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: bridge.open_daily_playlist()
                        }
                    }
                }
            }

            // 右侧严格靠右对齐：3 张微叠高清专辑封面
            Item {
                id: artStack
                anchors.right: parent.right
                anchors.rightMargin: root.compactWidth ? 20 : 32
                anchors.verticalCenter: parent.verticalCenter
                width: root.compactWidth ? 190 : 254
                height: root.compactWidth ? 150 : 180

                HeroArtCard { songIndex: 2; baseX: root.compactWidth ? 2 : 4; baseY: 22; restRotation: -6; baseZ: 1; baseOpacity: 0.82 }
                HeroArtCard { songIndex: 1; baseX: root.compactWidth ? 70 : 104; baseY: 26; restRotation: 5; baseZ: 2 }
                HeroArtCard { songIndex: 0; baseX: root.compactWidth ? 36 : 56; baseY: 6; restRotation: -2; baseZ: 3 }
            }
        }

        // ---------- 3. 快捷歌单 Quick Mixes ----------
        RowLayout {
            Layout.fillWidth: true
            spacing: 18
            Layout.bottomMargin: 35

            QuickMixCard {
                title: root.getPlaylistName(0, bridge.platform === "netease" ? "私人漫游" : "QQ 音乐 每日推荐")
                description: root.getPlaylistDescription(0, "全网融合最喜欢门单曲集合")
                coverSource: root.getPlaylistCover(0, 1, 300)
                stackDirection: 1
                onClicked: root.homePlaylists.count > 0 ? bridge.open_home_playlist(0) : bridge.play(0)
            }

            QuickMixCard {
                title: root.getPlaylistName(1, bridge.platform === "netease" ? "私人雷达" : "QQ 音乐 私人电台")
                description: root.getPlaylistDescription(1, "喜爱交织音乐流新流行歌曲")
                coverSource: root.getPlaylistCover(1, 2, 300)
                stackDirection: -1
                onClicked: root.homePlaylists.count > 1 ? bridge.open_home_playlist(1) : bridge.play(1)
            }
        }

        // ---------- 4. 今日为你精选 (8 Track Rows) ----------
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    spacing: 2
                    Text { text: "今日为你精选"; color: root.tc.textPrimary; font.pixelSize: 19; font.weight: Font.Bold }
                }
                Layout.bottomMargin: 12
                Item { Layout.fillWidth: true }
                Text {
                    text: "更多"
                    color: root.tc.textSecondary
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: bridge.set_view_mode("browse") }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 34
                rowSpacing: 0

                Repeater {
                    model: Math.min(root.cachedHomeSongs.length, 8)

                    Rectangle {
                        id: trackRow
                        required property int index
                        readonly property bool hovered: root.hoveredTrackIndex === index
                        readonly property var songData: (index >= 0 && index < root.cachedHomeSongs.length) ? root.cachedHomeSongs[index] : ({})
                        readonly property bool liked: {
                            var _f = root.favRevision
                            return !!(songData && songData.id && (bridge.isFavorite(songData.id) || songData.isLiked))
                        }
                        readonly property bool isCurrentSong: !!(bridge.currentSong && bridge.currentSong.id && songData && songData.id && bridge.currentSong.id === songData.id)
                        Layout.fillWidth: true
                        Layout.preferredHeight: 57
                        radius: 11
                        color: isCurrentSong
                               ? (bridge.darkMode ? "#1afa2d48" : "#12fa2d48")
                               : (hovered ? (bridge.darkMode ? "#12ffffff" : "#0a000000") : (bridge.darkMode ? "#00ffffff" : "#00000000"))
                        Behavior on color { ColorAnimation { duration: 120 } }

                        Rectangle {
                            visible: !trackRow.isCurrentSong && !trackRow.hovered
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            anchors.bottom: parent.bottom
                            height: 1
                            color: root.tc.divider
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            z: 0
                            onEntered: root.hoveredTrackIndex = index
                            onExited: {
                                if (root.hoveredTrackIndex === index)
                                    root.hoveredTrackIndex = -1
                            }
                            onClicked: bridge.play(index)
                        }

                        Item {
                            x: 10
                            width: 20
                            height: 20
                            anchors.verticalCenter: parent.verticalCenter
                            z: 1
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: !trackRow.isCurrentSong
                                text: (index + 1 < 10 ? "0" : "") + (index + 1)
                                color: trackRow.hovered ? "#fa2d48" : "#b2b8c3"
                                font.pixelSize: 10
                                font.bold: true
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }
                            NowPlayingBars {
                                anchors.centerIn: parent
                                visible: trackRow.isCurrentSong
                                playing: bridge.isPlaying
                                color: "#fa2d48"
                            }
                        }

                        RoundedImage {
                            id: trackCover
                            x: 40
                            y: 9
                            width: 38
                            height: 38
                            radius: 9
                            source: root.getHighResCover(trackRow.songData.cover, 180)
                            preferredSourceSize: 180
                            fallbackColor: bridge.darkMode ? "#26262a" : "#e3e7ed"
                            z: 1
                        }
                        Rectangle {
                            x: trackCover.x; y: trackCover.y
                            width: trackCover.width; height: trackCover.height
                            radius: trackCover.radius
                            color: "#66000000"
                            opacity: trackRow.hovered ? 1 : 0
                            visible: opacity > 0.001
                            z: 2
                            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            AppIcon { anchors.centerIn: parent; name: "play"; color: "#ffffff"; fillColor: "#ffffff"; width: 12; height: 12 }
                        }

                        RowLayout {
                            x: 90
                            y: 9
                            width: Math.max(40, parent.width - 196)
                            height: 17
                            spacing: 6
                            z: 1
                            Text {
                                Layout.fillWidth: true
                                text: trackRow.songData.name || "未知曲目"
                                color: trackRow.isCurrentSong ? "#fa2d48" : root.tc.textTitle
                                font.pixelSize: 11
                                font.bold: true
                                elide: Text.ElideRight
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }
                            Rectangle {
                                visible: trackRow.songData.vip || false
                                Layout.preferredHeight: 14
                                Layout.preferredWidth: visible ? 24 : 0
                                radius: 4
                                color: "#2bf5c55a"
                                border.color: "#38c58c2c"
                                Text { anchors.centerIn: parent; text: "VIP"; color: "#a66b19"; font.pixelSize: 7; font.bold: true }
                            }
                        }

                        Text {
                            x: 90
                            y: 30
                            width: Math.max(40, parent.width - 196)
                            text: trackRow.songData.artist || "未知歌手"
                            color: "#929aa8"
                            font.pixelSize: 10
                            elide: Text.ElideRight
                            z: 1
                        }

                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: 38
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5
                            z: 1
                            AppIcon { name: "clock"; color: "#9da5b1"; width: 12; height: 12 }
                            Text {
                                text: {
                                    var d = Math.round(trackRow.songData.duration || 0)
                                    var m = Math.floor(d / 60)
                                    var s = d % 60
                                    return m + ":" + (s < 10 ? "0" : "") + s
                                }
                                color: "#9da5b1"
                                font.pixelSize: 10
                            }
                        }

                        Item {
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24
                            height: 24
                            opacity: trackRow.hovered || trackRow.liked ? 1 : 0
                            z: 3
                            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                            AppIcon {
                                anchors.centerIn: parent
                                name: "heart"
                                width: 15
                                height: 15
                                strokeWidth: 1.9
                                color: trackRow.liked ? "#fa2d48" : (trackLikeHit.containsMouse ? "#fa2d48" : "#9aa3b2")
                                fillColor: trackRow.liked ? "#fa2d48" : "none"
                                scale: trackLikeHit.pressed ? 0.85 : (trackLikeHit.containsMouse ? 1.12 : 1.0)
                                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                            }
                            MouseArea {
                                id: trackLikeHit
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: function(mouse) { mouse.accepted = true; bridge.toggle_like(trackRow.songData.id) }
                            }
                        }
                    }
                }
            }
        }

        // ---------- 5. 专属歌单 ----------
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 28
            Layout.bottomMargin: 48
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.bottomMargin: 14
                Text { text: "专属歌单"; color: root.tc.textPrimary; font.pixelSize: 19; font.weight: Font.Bold }
                Item { Layout.fillWidth: true }
            }

            GridLayout {
                id: playlistGrid
                Layout.fillWidth: true
                columns: 4
                columnSpacing: 16
                rowSpacing: 16
                property real cardSize: Math.max(160, (width - columnSpacing * 3) / 4)

                Repeater {
                    model: Math.min(3, Math.max(root.homePlaylists.count, Math.min(3, root.cachedHomeSongs.length)))
                    PlaylistCard {
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredHeight: playlistGrid.cardSize
                        playlistIndex: index
                        title: root.getPlaylistName(index, index === 0 ? "网易云热歌榜" : index === 1 ? "云音乐新歌榜" : "云音乐飙升榜")
                        subtitle: {
                            var playlist = root.getHomePlaylist(index)
                            return playlist && playlist.trackCount > 0 ? playlist.trackCount + " 首歌曲" : "100 首歌曲"
                        }
                        coverSource: root.getPlaylistCover(index, index, 500)
                    }
                }
            }
        }
    }

    component HeroArtCard: Rectangle {
        id: heroArt
        required property int songIndex
        required property real baseX
        required property real baseY
        required property real restRotation
        required property int baseZ
        property real baseOpacity: 1
        property bool hovered: artMouse.containsMouse
        width: root.compactWidth ? 118 : 148
        height: width
        x: baseX
        y: hovered ? baseY - 10 : baseY
        radius: root.compactWidth ? 14 : 16
        color: bridge.darkMode ? "#2c2c30" : "#e6e6ea"
        border.color: bridge.darkMode ? "#28ffffff" : "#ccffffff"
        border.width: root.compactWidth ? 2 : 3
        rotation: hovered ? 0 : restRotation
        scale: hovered ? 1.09 : 1
        opacity: hovered ? 1 : baseOpacity
        z: hovered ? 10 : baseZ
        // RoundedImage and the rounded overlay already constrain their own pixels.
        // Rectangle.clip is a hard clip and becomes stepped after this card rotates.
        clip: false
        antialiasing: true
        // Composite at 2x before rotating. Only these three small hero cards pay the
        // cost, while their frame, image and overlay share one smooth diagonal edge.
        layer.enabled: Math.abs(rotation) > 0.001 || Math.abs(scale - 1) > 0.001
        layer.smooth: true
        layer.mipmap: true
        layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * 2)),
                                   Math.max(1, Math.ceil(height * 2)))
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Behavior on rotation { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 200 } }

        RoundedImage {
            anchors.fill: parent
            anchors.margins: root.compactWidth ? 2 : 3
            radius: root.compactWidth ? 12 : 13
            source: root.getSongCover(heroArt.songIndex, 500)
            preferredSourceSize: 500
        }
        Rectangle {
            anchors.fill: parent
            radius: heroArt.radius
            antialiasing: true
            color: heroArt.hovered ? "#47ffffff" : "transparent"
            Behavior on color { ColorAnimation { duration: 160 } }
            Text { anchors.centerIn: parent; text: "▶"; color: "#202a3a"; font.pixelSize: 22; visible: heroArt.hovered }
        }
        MouseArea { id: artMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bridge.play(heroArt.songIndex) }
    }

    component PlaylistCard: Rectangle {
        id: playlistCard
        required property int playlistIndex
        property string title: ""
        property string subtitle: ""
        property string coverSource: ""
        property bool hovered: playlistMouse.containsMouse
        radius: 16
        color: bridge.darkMode ? "#2a2a2e" : "#e6e6ea"
        antialiasing: true
        transform: Translate {
            y: playlistCard.hovered ? -3 : 0
            Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }

        RoundedImage {
            anchors.fill: parent
            source: playlistCard.coverSource
            radius: playlistCard.radius
            preferredSourceSize: 560
            imageScale: playlistCard.hovered ? 1.05 : 1
            Behavior on imageScale { NumberAnimation { duration: 350; easing.type: Easing.OutCubic } }
        }
        Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: parent.height * 0.65
            radius: playlistCard.radius
            gradient: Gradient {
                GradientStop { position: 0; color: "#00000000" }
                GradientStop { position: 1; color: "#cc000000" }
            }
        }
        Rectangle {
            anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 12
            width: 27; height: 27; radius: 14; color: "#d6ffffff"; visible: playlistCard.hovered
            Text { anchors.centerIn: parent; text: "▶"; color: "#1c2534"; font.pixelSize: 12 }
        }
        Column {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 13
            spacing: 4
            Text { width: parent.width; text: playlistCard.title; color: "white"; font.pixelSize: 12; font.bold: true; elide: Text.ElideRight }
            Text { width: parent.width; text: playlistCard.subtitle; color: "#adffffff"; font.pixelSize: 10; elide: Text.ElideRight }
        }
        MouseArea {
            id: playlistMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.homePlaylists.count > playlistCard.playlistIndex
                       ? bridge.open_home_playlist(playlistCard.playlistIndex)
                       : bridge.play(playlistCard.playlistIndex)
        }
    }

    component QuickMixCard: Item {
        id: quickMix
        property string title: ""
        property string description: ""
        property string coverSource: ""
        property int stackDirection: 1
        property bool hovered: quickMixMouse.containsMouse
        signal clicked()

        Layout.fillWidth: true
        Layout.preferredHeight: 74
        transform: Translate {
            y: quickMix.hovered ? -2 : 0
            Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }

        GlassSurface {
            anchors.fill: parent
            radius: 15
            variant: "card"
            hovered: quickMix.hovered
            pressed: quickMixMouse.pressed
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 11; anchors.rightMargin: 14
            anchors.topMargin: 11; anchors.bottomMargin: 11
            spacing: 14

            Item {
                Layout.preferredWidth: 50
                Layout.preferredHeight: 50

                Rectangle { width: parent.width; height: parent.height; radius: 13; color: bridge.darkMode ? "#14ffffff" : "#16000000"; x: 10 * quickMix.stackDirection; z: -2 }
                Rectangle { width: parent.width; height: parent.height; radius: 13; color: bridge.darkMode ? "#24ffffff" : "#26000000"; x: 5 * quickMix.stackDirection; z: -1 }
                RoundedImage { anchors.fill: parent; source: quickMix.coverSource; radius: 13; preferredSourceSize: 160; fallbackColor: bridge.darkMode ? "#2c2c30" : "#e6e6ea" }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text { Layout.fillWidth: true; text: title; color: root.tc.textTitle; font.pixelSize: 12; font.weight: Font.ExtraBold; elide: Text.ElideRight; horizontalAlignment: Text.AlignLeft }
                Text { Layout.fillWidth: true; text: description; color: "#8a94a4"; font.pixelSize: 10; elide: Text.ElideRight; horizontalAlignment: Text.AlignLeft }
            }

            Rectangle { width: 24; height: 24; radius: 12; color: "transparent"; border.color: "#24465162"; Text { anchors.centerIn: parent; text: "›"; color: "#657083"; font.pixelSize: 18 } }
        }

        MouseArea {
            id: quickMixMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: quickMix.clicked()
        }
    }
}
