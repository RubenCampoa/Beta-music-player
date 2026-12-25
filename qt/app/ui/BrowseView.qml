// 浏览页：与「现在就听」统一的浅色编辑排版——分类筛选、推荐歌单与双列精选曲目。
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: root
    background: null
    padding: 0
    clip: true
    contentWidth: availableWidth
    contentHeight: browseColumn.y + browseColumn.implicitHeight + 112
    bottomPadding: 0
    ScrollBar.vertical: AppScrollBar {}
    SmoothWheel { flickable: root.contentItem }

    readonly property var songs: bridge.songsModel
    readonly property var homePlaylists: bridge.homePlaylistsModel
    readonly property var tc: bridge.themeColors
    property string activeCategory: "all"
    property var cachedBrowseSongs: []
    property string cachedBrowseSignature: ""
    property bool browseLoadedOnce: false
    property int playlistsRevision: 0

    function syncBrowseSnapshot() {
        if (bridge.viewMode !== "browse" || !root.songs) return
        var n = Math.min(root.songs.count, 12)
        if (n <= 0) return
        var sigParts = [bridge.platform, root.activeCategory, String(n)]
        var list = []
        for (var i = 0; i < n; ++i) {
            var s = root.songs.get(i)
            if (!s) continue
            list.push({
                id: s.id || "",
                name: s.name || "",
                artist: s.artist || "",
                album: s.album || "",
                cover: s.cover || "",
                source: s.source || bridge.platform,
                duration: s.duration || 0,
                vip: !!s.vip,
                isLiked: !!s.isLiked
            })
            sigParts.push(String(s.id || ""))
        }
        var sig = sigParts.join("|")
        if (sig === root.cachedBrowseSignature && root.cachedBrowseSongs.length === list.length)
            return
        root.cachedBrowseSignature = sig
        root.cachedBrowseSongs = list
        root.browseLoadedOnce = true
    }

    Connections {
        target: root.songs
        function onModelReset() { root.syncBrowseSnapshot() }
        function onRowsInserted() { root.syncBrowseSnapshot() }
    }

    Connections {
        target: root.homePlaylists
        function onModelReset() { root.playlistsRevision += 1 }
    }

    Timer {
        id: browseResyncTimer
        interval: 260
        repeat: false
        onTriggered: {
            if (bridge.viewMode !== "browse") return
            var firstCached = root.cachedBrowseSongs.length > 0 ? root.cachedBrowseSongs[0].id : ""
            var firstLive = (root.songs && root.songs.count > 0 && root.songs.get(0)) ? root.songs.get(0).id : ""
            if (!root.browseLoadedOnce || (firstCached !== "" && firstLive !== firstCached)) {
                var q = "all"
                for (var i = 0; i < root.categories.length; ++i) {
                    if (root.categories[i].key === root.activeCategory) { q = root.categories[i].query; break }
                }
                bridge.load_browse(q)
            }
        }
    }

    Connections {
        target: bridge
        function onViewModeChanged(mode) {
            if (mode === "browse") {
                browseResyncTimer.restart()
            } else {
                browseResyncTimer.stop()
            }
        }
        function onPlatformChanged() {
            root.browseLoadedOnce = false
            root.cachedBrowseSignature = ""
            root.activeCategory = "all"
            if (bridge.viewMode === "browse")
                browseResyncTimer.restart()
        }
    }

    function songAt(idx) {
        if (idx < 0 || idx >= root.cachedBrowseSongs.length) return ({})
        return root.cachedBrowseSongs[idx] || ({})
    }

    Component.onCompleted: {
        if (bridge.viewMode === "browse") {
            bridge.load_browse("all")
        }
    }

    function playlistAt(idx) {
        var rev = root.playlistsRevision
        if (!root.homePlaylists || idx < 0 || idx >= root.homePlaylists.count) return ({})
        return root.homePlaylists.get(idx) || ({})
    }

    readonly property var categories: [
        { key: "all",        label: "全部",     query: "all" },
        { key: "pop",        label: "华语流行", query: "华语流行" },
        { key: "western",    label: "欧美",     query: "欧美流行" },
        { key: "acg",        label: "ACG",      query: "动漫歌曲" },
        { key: "lofi",       label: "Lo-Fi",    query: "Lo-Fi 轻音乐" },
        { key: "rock",       label: "摇滚",     query: "摇滚" },
        { key: "electronic", label: "电子",     query: "电子音乐" }
    ]

    onVisibleChanged: {
        if (visible && root.contentItem)
            root.contentItem.contentY = 0
    }

    function platformName() {
        return bridge.platform === "qq" ? "QQ 音乐" : "网易云音乐"
    }

    function accentColor() {
        return "#fa2d48"
    }

    function activeCategoryLabel() {
        for (var i = 0; i < categories.length; ++i) {
            if (categories[i].key === activeCategory)
                return categories[i].label
        }
        return "全部"
    }

    function chooseCategory(item) {
        activeCategory = item.key
        bridge.load_browse(item.query)
    }

    function formatDuration(seconds) {
        var s = Math.max(0, Math.floor(seconds || 0))
        var m = Math.floor(s / 60)
        var r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }

    ColumnLayout {
        id: browseColumn
        width: Math.max(0, root.availableWidth - 20)
        x: 10
        y: 74
        spacing: 22

        // ---------- 1. 顶部编辑风标题栏（对齐「现在就听」） ----------
        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    spacing: 12

                    Text {
                        text: "浏览"
                        color: root.tc.textPrimary
                        font.pixelSize: 30
                        font.weight: Font.Bold
                    }

                    Rectangle {
                        Layout.preferredHeight: 22
                        Layout.preferredWidth: platformTagText.implicitWidth + 20
                        Layout.alignment: Qt.AlignVCenter
                        radius: 11
                        color: bridge.darkMode
                            ? (bridge.platform === "qq" ? "#1810b981" : "#18ff2d55")
                            : (bridge.platform === "qq" ? "#ecfdf5" : "#fff1f2")
                        border.color: bridge.darkMode
                            ? (bridge.platform === "qq" ? "#3810b981" : "#38ff2d55")
                            : (bridge.platform === "qq" ? "#a7f3d0" : "#fecdd3")
                        border.width: 1

                        Row {
                            id: platformTagText
                            anchors.centerIn: parent
                            spacing: 5
                            Rectangle {
                                width: 6; height: 6; radius: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: bridge.platform === "qq" ? "#10b981" : "#fa2d48"
                            }
                            Text {
                                text: root.platformName()
                                color: bridge.platform === "qq" ? "#10b981" : "#ff2d55"
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }
                    }
                }
            }

            // 右侧主操作：液态玻璃播放按钮
            Item {
                visible: root.cachedBrowseSongs.length > 0
                Layout.fillWidth: false
                Layout.alignment: Qt.AlignRight | Qt.AlignBottom
                Layout.bottomMargin: 4
                implicitWidth: playAllRow.implicitWidth + 30
                implicitHeight: 36
                scale: playAllHover.pressed ? 0.96 : 1.0
                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                GlassSurface {
                    anchors.fill: parent
                    radius: 18
                    variant: "accent"
                    accentColor: root.accentColor()
                    hovered: playAllHover.containsMouse
                    pressed: playAllHover.pressed
                }

                RowLayout {
                    id: playAllRow
                    anchors.centerIn: parent
                    spacing: 7
                    AppIcon { name: "play"; color: "#ffffff"; fillColor: "#ffffff"; width: 12; height: 12 }
                    Text {
                        text: root.activeCategory === "all" ? "播放热门精选" : ("播放" + root.activeCategoryLabel())
                        color: "#ffffff"
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }
                }

                MouseArea {
                    id: playAllHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.songs.count > 0) bridge.play_search_result(0)
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            Layout.topMargin: -8
            color: root.tc.divider
        }

        // ---------- 2. 分类胶囊筛选栏 ----------
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: root.categories
                delegate: CategoryChip {
                    required property var modelData
                    itemData: modelData
                }
            }
            Item { Layout.fillWidth: true }
        }

        // ---------- 3. 推荐歌单 ----------
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 12
            visible: root.homePlaylists.count > 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: "精选歌单"
                    color: root.tc.textPrimary
                    font.pixelSize: 20
                    font.weight: Font.Bold
                }
                Text {
                    text: root.platformName()
                    color: "#929aa7"
                    font.pixelSize: 12
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 2
                }
                Item { Layout.fillWidth: true }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 14
                Repeater {
                    model: Math.min(6, root.homePlaylists.count)
                    delegate: ChartCard {
                        required property int index
                        readonly property var pl: root.playlistAt(index)
                        Layout.fillWidth: true
                        cover: pl.cover || ""
                        title: pl.name || "推荐歌单"
                        subtitle: pl.description || ((pl.trackCount || 0) + " 首歌曲")
                        onClicked: bridge.open_home_playlist(index)
                    }
                }
            }
        }

        // ---------- 4. 双列精选曲目 ----------
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: root.activeCategory === "all" ? "热门单曲" : (root.activeCategoryLabel() + "精选")
                    color: root.tc.textPrimary
                    font.pixelSize: 20
                    font.weight: Font.Bold
                }
                Text {
                    visible: root.cachedBrowseSongs.length > 0
                    text: root.cachedBrowseSongs.length + " 首"
                    color: "#929aa7"
                    font.pixelSize: 12
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 2
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "点击单曲立即播放"
                    color: "#9aa3b2"
                    font.pixelSize: 11
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 14
                rowSpacing: 8
                Repeater {
                    model: root.cachedBrowseSongs.length
                    delegate: SongCard {
                        required property int index
                        Layout.fillWidth: true
                        song: root.songAt(index)
                        number: index + 1
                        onClicked: bridge.play_search_result(index)
                    }
                }
            }
        }
    }

    component CategoryChip: Item {
        id: chip
        property var itemData: ({ key: "all", label: "全部", query: "all" })
        readonly property bool selected: root.activeCategory === itemData.key
        implicitWidth: textItem.implicitWidth + 28
        implicitHeight: 32
        scale: chipMouse.pressed ? 0.96 : 1.0
        Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

        GlassSurface {
            anchors.fill: parent
            radius: 16
            variant: chip.selected ? "accent" : "button"
            accentColor: root.accentColor()
            hovered: chipMouse.containsMouse
            pressed: chipMouse.pressed
        }

        Text {
            id: textItem
            anchors.centerIn: parent
            text: chip.itemData.label
            color: chip.selected ? "#ffffff" : root.tc.textBody
            font.pixelSize: 12
            font.weight: Font.Medium
        }

        MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.chooseCategory(chip.itemData)
        }
    }

    component ChartCard: Item {
        id: chart
        property string cover: ""
        property string title: ""
        property string subtitle: ""
        signal clicked()

        Layout.preferredHeight: coverWrap.width + 52
        transform: Translate {
            y: hit.containsMouse ? -3 : 0
            Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 8

            Rectangle {
                id: coverWrap
                Layout.fillWidth: true
                Layout.preferredHeight: width
                radius: 12
                color: "#e6e9ef"
                border.color: "#121f2937"
                border.width: 1
                clip: true

                RoundedImage {
                    anchors.fill: parent
                    source: chart.cover
                    radius: 12
                    preferredSourceSize: 360
                    fallbackColor: "#e6e9ef"
                }

                AppIcon {
                    anchors.centerIn: parent
                    visible: !chart.cover
                    name: "music"
                    color: "#9aa3b2"
                    width: 28
                    height: 28
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 12
                    color: hit.containsMouse ? "#38000000" : "#00000000"
                    Behavior on color { ColorAnimation { duration: 180 } }
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 10
                    width: 34
                    height: 34
                    radius: 17
                    color: "#ebffffff"
                    opacity: hit.containsMouse ? 1.0 : 0.0
                    scale: hit.containsMouse ? 1.0 : 0.84
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                    AppIcon {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 1
                        name: "play"
                        color: "#18202d"
                        fillColor: "#18202d"
                        width: 14
                        height: 14
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: chart.title
                    color: root.tc.textTitle
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Text {
                    text: chart.subtitle
                    color: "#8a94a3"
                    font.pixelSize: 10
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }
        }

        MouseArea {
            id: hit
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chart.clicked()
        }
    }

    component SongCard: Item {
        id: card
        property var song: ({})
        property int number: 0
        signal clicked()

        Layout.preferredHeight: 62

        GlassSurface {
            anchors.fill: parent
            radius: 13
            variant: "card"
            hovered: mouse.containsMouse
            pressed: mouse.pressed
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: card.clicked()
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 14
            spacing: 12

            Text {
                text: card.number < 10 ? ("0" + card.number) : String(card.number)
                color: mouse.containsMouse ? root.accentColor() : "#9aa3b2"
                font.pixelSize: 12
                font.family: "Consolas"
                font.bold: true
                Layout.preferredWidth: 22
                horizontalAlignment: Text.AlignHCenter
                Behavior on color { ColorAnimation { duration: 140 } }
            }

            Item {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44

                RoundedImage {
                    anchors.fill: parent
                    radius: 8
                    source: card.song.cover || ""
                    preferredSourceSize: 140
                    fallbackColor: "#e6e9ef"
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: mouse.containsMouse ? "#52000000" : "#00000000"
                    Behavior on color { ColorAnimation { duration: 150 } }
                    AppIcon {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 1
                        name: "play"
                        color: "#ffffff"
                        fillColor: "#ffffff"
                        width: 15
                        height: 15
                        opacity: mouse.containsMouse ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: card.song.name || "未知歌曲"
                    color: root.tc.textTitle
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                Text {
                    text: card.song.artist || ""
                    color: root.tc.textSecondary
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            Rectangle {
                visible: card.song.vip === true
                Layout.preferredWidth: visible ? 28 : 0
                Layout.preferredHeight: 17
                radius: 5
                color: "#22f59e0b"
                border.color: "#38d99a24"
                Text {
                    anchors.centerIn: parent
                    text: "VIP"
                    color: "#a66b19"
                    font.pixelSize: 8
                    font.bold: true
                }
            }

            Text {
                visible: (card.song.duration || 0) > 0
                text: root.formatDuration(card.song.duration)
                color: "#9aa3b2"
                font.pixelSize: 11
                font.family: "Consolas"
                Layout.preferredWidth: 38
                horizontalAlignment: Text.AlignRight
            }

            Item {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                readonly property bool liked: card.song.isLiked === true
                AppIcon {
                    anchors.centerIn: parent
                    name: "heart"
                    width: 15
                    height: 15
                    strokeWidth: 1.9
                    color: parent.liked ? "#fa2d48" : (browseLikeMouse.containsMouse ? "#fa2d48" : "#9aa3b2")
                    fillColor: parent.liked ? "#fa2d48" : "none"
                    opacity: parent.liked || mouse.containsMouse || browseLikeMouse.containsMouse ? 1.0 : 0.0
                    scale: browseLikeMouse.pressed ? 0.85 : (browseLikeMouse.containsMouse ? 1.12 : 1.0)
                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 140 } }
                }
                MouseArea {
                    id: browseLikeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: function(ev) {
                        ev.accepted = true
                        if (card.song.id) bridge.toggle_like(card.song.id)
                    }
                }
            }
        }
    }
}
