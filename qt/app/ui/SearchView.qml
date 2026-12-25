// 整页平滑滚动搜索页：支持 单曲 / 歌手 / 专辑 / 歌单 分类页签与无缝顶部毛玻璃过渡
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    readonly property var songs: bridge.songsModel
    property var cachedSearchSongs: []
    property string cachedSearchSignature: ""
    property int favRevision: 0
    readonly property var artists: bridge.searchArtists || []
    readonly property var albums: bridge.searchAlbums || []
    readonly property var playlists: bridge.searchPlaylists || []
    readonly property var tc: bridge.themeColors
    readonly property color glassDivider: bridge.darkMode ? "#0dffffff" : "#0b000000"
    property string observedQuery: bridge.searchQuery
    property string observedPlatform: bridge.platform
    property int activeTab: 0   // 0=单曲, 1=歌手, 2=专辑, 3=歌单
    property int tabDir: 1
    property real tabSlideOffset: 0

    // 仅在处于搜索页时同步搜索单曲快照，彻底杜绝切换主页/歌单/浏览时隐藏搜索页在后台同步重建几十个委托导致卡顿
    function syncSearchSnapshot() {
        if (bridge.viewMode !== "search" || !root.songs) return
        var n = Math.min(root.songs.count, 30)
        var sigParts = [bridge.platform, bridge.searchQuery || "", String(n)]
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
        if (sig === root.cachedSearchSignature && root.cachedSearchSongs.length === list.length)
            return
        root.cachedSearchSignature = sig
        root.cachedSearchSongs = list
    }

    Connections {
        target: root.songs
        function onModelReset() { root.syncSearchSnapshot() }
        function onRowsInserted() { root.syncSearchSnapshot() }
    }
    Connections {
        target: bridge
        function onViewModeChanged(mode) {
            if (mode === "search") Qt.callLater(root.syncSearchSnapshot)
        }
        function onFavoritesChanged() { root.favRevision += 1 }
    }

    readonly property var tabsModel: [
        { key: "songs",     label: "单曲", count: root.cachedSearchSongs.length },
        { key: "artists",   label: "歌手", count: root.artists.length },
        { key: "albums",    label: "专辑", count: root.albums.length },
        { key: "playlists", label: "歌单", count: root.playlists.length }
    ]

    function switchTab(idx) {
        if (idx === activeTab) return
        tabDir = idx > activeTab ? 1 : -1
        activeTab = idx
        tabSlideOffset = tabDir * 16
        tabAnim.restart()
    }

    function resetSearchScroll() {
        Qt.callLater(function() {
            if (!pageFlick) return
            pageFlick.cancelFlick()
            smoothWheel.stop()
            pageFlick.contentY = 0
        })
    }

    function scrollToTopSmooth() {
        pageFlick.cancelFlick()
        smoothWheel.stop()
        scrollTopAnim.stop()
        scrollTopAnim.from = pageFlick.contentY
        scrollTopAnim.to = 0
        scrollTopAnim.start()
    }

    NumberAnimation {
        id: scrollTopAnim
        target: pageFlick
        property: "contentY"
        duration: 380
        easing.type: Easing.OutCubic
    }

    ParallelAnimation {
        id: tabAnim
        NumberAnimation { target: root; property: "tabSlideOffset"; to: 0; duration: 220; easing.type: Easing.OutCubic }
        NumberAnimation { target: tabBody; property: "opacity"; from: 0.28; to: 1.0; duration: 200; easing.type: Easing.OutCubic }
    }

    onObservedQueryChanged: {
        activeTab = 0
        resetSearchScroll()
        Qt.callLater(syncSearchSnapshot)
    }
    onObservedPlatformChanged: {
        resetSearchScroll()
        Qt.callLater(syncSearchSnapshot)
    }
    Component.onCompleted: {
        resetSearchScroll()
        syncSearchSnapshot()
    }

    function platformName(source) {
        return source === "qq" ? "QQ 音乐" : source === "local" ? "本地音乐" : "网易云"
    }
    function platformColor(key) { return "#fa2d48" }
    function platformDotColor(key, active) {
        if (active) return "#ffffff"
        return key === "qq" ? "#10b981" : "#fa2d48"
    }
    function accent() { return "#fa2d48" }
    function duration(value) {
        var seconds = Math.floor(value || 0)
        return Math.floor(seconds / 60) + ":" + ((seconds % 60) < 10 ? "0" : "") + (seconds % 60)
    }

    // 整页统一滚动容器：头部信息卡、分类标签栏、单曲/歌手/专辑/歌单全部顺滑滚入顶部渐进模糊
    Flickable {
        id: pageFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: mainColumn.y + mainColumn.implicitHeight + 124
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        ScrollBar.vertical: AppScrollBar {}
        SmoothWheel { id: smoothWheel; flickable: pageFlick }

        ColumnLayout {
            id: mainColumn
            x: 0
            y: 72
            width: pageFlick.width
            spacing: 18

            // 1. 搜索信息头卡
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 112
                GlassSurface { anchors.fill: parent; radius: 16; variant: "card" }
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 22
                    spacing: 16
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        RowLayout {
                            spacing: 7
                            AppIcon { name: "search"; color: root.accent(); width: 17; height: 17 }
                            Text {
                                text: root.platformName(bridge.platform) + "全网搜索"
                                color: root.accent()
                                font.pixelSize: 11
                                font.bold: true
                                font.letterSpacing: 1.1
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 7
                            Text { text: "搜索结果："; color: root.tc.textTitle; font.pixelSize: 23; font.bold: true }
                            Text {
                                text: "“" + (bridge.searchQuery || "未输入关键词") + "”"
                                color: root.accent()
                                font.pixelSize: 23
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                        Text {
                            text: "单曲 " + root.cachedSearchSongs.length
                                  + " · 歌手 " + root.artists.length
                                  + " · 专辑 " + root.albums.length
                                  + (root.playlists.length > 0 ? (" · 歌单 " + root.playlists.length) : "")
                            color: root.tc.textMuted
                            font.pixelSize: 11
                        }
                    }

                    RowLayout {
                        spacing: 12
                        Layout.fillWidth: false
                        Layout.alignment: Qt.AlignVCenter | Qt.AlignRight

                        // 平台切换胶囊
                        Item {
                            implicitHeight: 36
                            implicitWidth: capsuleRow.implicitWidth + 8
                            GlassSurface { anchors.fill: parent; radius: 18; variant: "inset" }
                            Row {
                                id: capsuleRow
                                anchors.centerIn: parent
                                spacing: 3
                                PlatformTab { key: "netease"; label: "网易云音乐" }
                                PlatformTab { key: "qq"; label: "QQ 音乐" }
                            }
                        }

                        // 播放全部按钮
                        Item {
                            visible: root.cachedSearchSongs.length > 0
                            implicitHeight: 36
                            implicitWidth: playAllRow.implicitWidth + 32
                            scale: playAllMouse.pressed ? 0.96 : 1.0
                            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                            GlassSurface {
                                anchors.fill: parent
                                radius: 18
                                variant: "accent"
                                accentColor: root.accent()
                                hovered: playAllMouse.containsMouse
                                pressed: playAllMouse.pressed
                            }
                            RowLayout {
                                id: playAllRow
                                anchors.centerIn: parent
                                spacing: 8
                                AppIcon { name: "play"; color: "#ffffff"; fillColor: "#ffffff"; width: 13; height: 13 }
                                Text { text: "播放全部搜索结果"; color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold }
                            }
                            MouseArea {
                                id: playAllMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: bridge.play_search_result(0)
                            }
                        }
                    }
                }
            }

            // 2. 横向分类标签栏（单曲 / 歌手 / 专辑 / 歌单，带平滑红线指示）
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 40

                Row {
                    id: tabStrip
                    anchors.left: parent.left
                    anchors.leftMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 28

                    Repeater {
                        id: tabRep
                        model: root.tabsModel
                        delegate: Item {
                            id: tabItem
                            required property int index
                            required property var modelData
                            readonly property bool selected: root.activeTab === index
                            width: tabLabelRow.implicitWidth
                            height: 36

                            Row {
                                id: tabLabelRow
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 5
                                Text {
                                    text: tabItem.modelData.label
                                    color: tabItem.selected ? root.tc.textTitle : (tabHit.containsMouse ? root.tc.textBody : root.tc.textMuted)
                                    font.pixelSize: 14
                                    font.weight: tabItem.selected ? Font.DemiBold : Font.Medium
                                    Behavior on color { ColorAnimation { duration: 150 } }
                                }
                                Text {
                                    visible: tabItem.modelData.count > 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: tabItem.modelData.count
                                    color: tabItem.selected ? "#fa2d48" : root.tc.textMuted
                                    font.pixelSize: 11
                                    font.family: "Consolas"
                                }
                            }

                            MouseArea {
                                id: tabHit
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.switchTab(tabItem.index)
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: root.glassDivider
                }

                Rectangle {
                    readonly property Item activeItem: tabRep.itemAt(root.activeTab)
                    x: activeItem ? (tabStrip.x + activeItem.x) : 4
                    width: activeItem ? activeItem.width : 32
                    height: 2
                    radius: 1
                    anchors.bottom: parent.bottom
                    color: "#fa2d48"
                    Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                }
            }

            // 3. 动态内容区（随整体页面平滑滚动）
            Item {
                id: tabBody
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(240, activeTabContainer.implicitHeight)
                transform: Translate { x: root.tabSlideOffset }

                ColumnLayout {
                    id: activeTabContainer
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 12

                    // ===== Tab 0: 单曲列表（无硬框限制，整页自然流动） =====
                    ColumnLayout {
                        visible: root.activeTab === 0
                        Layout.fillWidth: true
                        spacing: 0

                        // 表头
                        Item {
                            visible: root.cachedSearchSongs.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            Rectangle {
                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                height: 1; color: root.glassDivider
                            }
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 0
                                Header { text: "#"; Layout.preferredWidth: 44; horizontalAlignment: Text.AlignHCenter }
                                Header { text: "标题"; Layout.fillWidth: true }
                                Header { text: "歌手"; Layout.preferredWidth: 148 }
                                Header { text: "专辑"; Layout.preferredWidth: 160 }
                                Header { text: "平台"; Layout.preferredWidth: 74; horizontalAlignment: Text.AlignHCenter }
                                Header { text: "喜欢"; Layout.preferredWidth: 44; horizontalAlignment: Text.AlignHCenter }
                                Header { text: "时长"; Layout.preferredWidth: 52; horizontalAlignment: Text.AlignRight }
                            }
                        }

                        Repeater {
                            model: root.activeTab === 0 ? root.cachedSearchSongs : []
                            delegate: Rectangle {
                                id: songRow
                                required property int index
                                required property var modelData
                                readonly property var item: modelData || ({})
                                readonly property bool vip: !!item.vip
                                readonly property bool isCurrentSong: !!(bridge.currentSong && bridge.currentSong.id && item && item.id && bridge.currentSong.id === item.id)
                                Layout.fillWidth: true
                                Layout.preferredHeight: 60
                                radius: 10
                                color: songRow.isCurrentSong
                                       ? (bridge.darkMode ? "#1afa2d48" : "#12fa2d48")
                                       : (hit.containsMouse ? root.tc.rowHover : "#00ffffff")
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Rectangle {
                                    visible: !songRow.isCurrentSong && !hit.containsMouse
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                    anchors.leftMargin: 16; anchors.rightMargin: 16
                                    height: 1; color: root.tc.divider; opacity: 0.65
                                }
                                MouseArea {
                                    id: hit
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: bridge.play_search_result(songRow.index)
                                }
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 0
                                    Item {
                                        Layout.preferredWidth: 44
                                        Layout.preferredHeight: 24
                                        Text {
                                            anchors.centerIn: parent
                                            visible: !songRow.isCurrentSong
                                            text: index + 1
                                            color: hit.containsMouse ? "#fa2d48" : "#a1a8b4"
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
                                        Layout.fillWidth: true; spacing: 11
                                        Item {
                                            width: 40; height: 40
                                            scale: hit.containsMouse ? 1.04 : 1.0
                                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                            RoundedImage {
                                                anchors.fill: parent
                                                source: item.cover || ""
                                                radius: 8
                                                preferredSourceSize: 160
                                                fallbackColor: bridge.darkMode ? "#26262a" : "#e3e7ed"
                                            }
                                            AppIcon { anchors.centerIn: parent; name: "music"; color: "#a1a8b4"; width: 16; height: 16; visible: !item.cover }
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: item.name
                                            color: songRow.isCurrentSong ? "#fa2d48" : root.tc.textTitle
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                            Behavior on color { ColorAnimation { duration: 130 } }
                                        }
                                        Rectangle {
                                            visible: songRow.vip
                                            Layout.preferredWidth: visible ? 28 : 0; Layout.preferredHeight: 17
                                            radius: 5; color: "#2af59e0b"; border.color: "#38d99a24"
                                            Text { anchors.centerIn: parent; text: "VIP"; color: "#a66b19"; font.pixelSize: 8; font.bold: true }
                                        }
                                    }
                                    Text { text: item.artist; color: root.tc.textSecondary; font.pixelSize: 12; Layout.preferredWidth: 148; elide: Text.ElideRight }
                                    Text { text: item.album; color: root.tc.textMuted; font.pixelSize: 12; Layout.preferredWidth: 160; elide: Text.ElideRight }
                                    Item {
                                        Layout.preferredWidth: 74; Layout.preferredHeight: 22
                                        Rectangle {
                                            anchors.centerIn: parent; width: 60; height: 20; radius: 10
                                            color: item.source === "qq" ? "#1810b981" : "#18fa2d48"
                                            Text {
                                                anchors.centerIn: parent
                                                text: root.platformName(item.source)
                                                color: item.source === "qq" ? "#10b981" : "#fa2d48"
                                                font.pixelSize: 9; font.bold: true
                                            }
                                        }
                                    }
                                    Item {
                                        Layout.preferredWidth: 44; Layout.preferredHeight: 32
                                        readonly property bool liked: {
                                            var _f = root.favRevision
                                            return !!(item && item.id && (bridge.isFavorite(item.id) || item.isLiked))
                                        }
                                        AppIcon {
                                            anchors.centerIn: parent
                                            name: "heart"
                                            width: 15; height: 15; strokeWidth: 1.9
                                            color: parent.liked ? "#fa2d48" : (searchLikeHit.containsMouse ? "#fa2d48" : "#8e94a0")
                                            fillColor: parent.liked ? "#fa2d48" : "none"
                                            opacity: parent.liked || hit.containsMouse || searchLikeHit.containsMouse ? 1.0 : 0.42
                                            scale: searchLikeHit.pressed ? 0.85 : (searchLikeHit.containsMouse ? 1.12 : 1.0)
                                            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                                            Behavior on opacity { NumberAnimation { duration: 140 } }
                                        }
                                        MouseArea {
                                            id: searchLikeHit
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: function(mouse) {
                                                mouse.accepted = true
                                                if (item.id) bridge.toggle_like(item.id)
                                            }
                                        }
                                    }
                                    Text { text: root.duration(item.duration); color: "#929aa7"; font.pixelSize: 11; font.family: "Consolas"; Layout.preferredWidth: 52; horizontalAlignment: Text.AlignRight }
                                }
                            }
                        }

                        EmptyState {
                            visible: root.cachedSearchSongs.length === 0 && !bridge.busy
                            iconName: "music"
                            message: "未找到相关单曲，请尝试其他关键词"
                        }
                        LoadingState { visible: root.cachedSearchSongs.length === 0 && bridge.busy }
                    }

                    // ===== Tab 1: 歌手网格 =====
                    ColumnLayout {
                        visible: root.activeTab === 1
                        Layout.fillWidth: true
                        spacing: 12

                        GridLayout {
                            visible: root.artists.length > 0
                            Layout.fillWidth: true
                            readonly property int cols: Math.max(3, Math.min(6, Math.floor((pageFlick.width + 16) / 168)))
                            columns: cols
                            columnSpacing: 16
                            rowSpacing: 16

                            Repeater {
                                model: root.activeTab === 1 ? root.artists : []
                                delegate: Item {
                                    id: artistCard
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 196
                                    scale: artistHit.pressed ? 0.97 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                                    GlassSurface {
                                        anchors.fill: parent
                                        radius: 16
                                        variant: "card"
                                        hovered: artistHit.containsMouse
                                    }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 10

                                        Item {
                                            Layout.alignment: Qt.AlignHCenter
                                            Layout.preferredWidth: 108
                                            Layout.preferredHeight: 108
                                            scale: artistHit.containsMouse ? 1.05 : 1.0
                                            Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                            RoundedImage {
                                                anchors.fill: parent
                                                source: artistCard.modelData.cover || ""
                                                radius: 54
                                                preferredSourceSize: 280
                                                fallbackColor: bridge.darkMode ? "#26262a" : "#e5e7eb"
                                            }
                                            AppIcon {
                                                anchors.centerIn: parent
                                                visible: !artistCard.modelData.cover
                                                name: "user"
                                                color: "#9ca3af"
                                                width: 34; height: 34
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: artistCard.modelData.name || "未知歌手"
                                            color: root.tc.textTitle
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: artistCard.modelData.albumCount > 0
                                                  ? ("专辑 " + artistCard.modelData.albumCount + " · 单曲 " + artistCard.modelData.songCount)
                                                  : "点击查看热门单曲"
                                            color: root.tc.textMuted
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: artistHit
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: bridge.open_artist_detail(
                                            artistCard.modelData.id || "",
                                            artistCard.modelData.name || "",
                                            artistCard.modelData.cover || "",
                                            artistCard.modelData.source || bridge.platform
                                        )
                                    }
                                }
                            }
                        }

                        EmptyState {
                            visible: root.artists.length === 0 && !bridge.busy
                            iconName: "user"
                            message: "未找到相关歌手"
                        }
                        LoadingState { visible: root.artists.length === 0 && bridge.busy }
                    }

                    // ===== Tab 2: 专辑网格 =====
                    ColumnLayout {
                        visible: root.activeTab === 2
                        Layout.fillWidth: true
                        spacing: 12

                        GridLayout {
                            visible: root.albums.length > 0
                            Layout.fillWidth: true
                            readonly property int cols: Math.max(3, Math.min(5, Math.floor((pageFlick.width + 16) / 188)))
                            columns: cols
                            columnSpacing: 16
                            rowSpacing: 18

                            Repeater {
                                model: root.activeTab === 2 ? root.albums : []
                                delegate: Item {
                                    id: albumCard
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 232
                                    scale: albumHit.pressed ? 0.97 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                                    GlassSurface {
                                        anchors.fill: parent
                                        radius: 15
                                        variant: "card"
                                        hovered: albumHit.containsMouse
                                    }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 8

                                        Item {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 152
                                            RoundedImage {
                                                anchors.fill: parent
                                                source: albumCard.modelData.cover || ""
                                                radius: 10
                                                preferredSourceSize: 360
                                                fallbackColor: bridge.darkMode ? "#26262a" : "#e5e7eb"
                                                scale: albumHit.containsMouse ? 1.04 : 1.0
                                                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                            }
                                            AppIcon {
                                                anchors.centerIn: parent
                                                visible: !albumCard.modelData.cover
                                                name: "disc"
                                                color: "#9ca3af"
                                                width: 34; height: 34
                                            }
                                            Rectangle {
                                                anchors.right: parent.right; anchors.bottom: parent.bottom
                                                anchors.margins: 8
                                                width: 34; height: 34; radius: 17
                                                color: "#fa2d48"
                                                opacity: albumHit.containsMouse ? 1.0 : 0.0
                                                scale: albumHit.containsMouse ? 1.0 : 0.80
                                                transform: Translate {
                                                    y: albumHit.containsMouse ? 0 : 8
                                                    Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                                }
                                                Behavior on opacity { NumberAnimation { duration: 160 } }
                                                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                                                AppIcon { anchors.centerIn: parent; name: "play"; color: "#ffffff"; fillColor: "#ffffff"; width: 13; height: 13 }
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: albumCard.modelData.name || "未知专辑"
                                            color: root.tc.textTitle
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: (albumCard.modelData.artist || "")
                                                  + (albumCard.modelData.publishDate ? (" · " + albumCard.modelData.publishDate) : "")
                                            color: root.tc.textMuted
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: albumHit
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: bridge.open_album_detail(
                                            albumCard.modelData.id || "",
                                            albumCard.modelData.name || "",
                                            albumCard.modelData.artist || "",
                                            albumCard.modelData.cover || "",
                                            albumCard.modelData.source || bridge.platform
                                        )
                                    }
                                }
                            }
                        }

                        EmptyState {
                            visible: root.albums.length === 0 && !bridge.busy
                            iconName: "disc"
                            message: "未找到相关专辑"
                        }
                        LoadingState { visible: root.albums.length === 0 && bridge.busy }
                    }

                    // ===== Tab 3: 歌单网格 =====
                    ColumnLayout {
                        visible: root.activeTab === 3
                        Layout.fillWidth: true
                        spacing: 12

                        GridLayout {
                            visible: root.playlists.length > 0
                            Layout.fillWidth: true
                            readonly property int cols: Math.max(3, Math.min(5, Math.floor((pageFlick.width + 16) / 188)))
                            columns: cols
                            columnSpacing: 16
                            rowSpacing: 18

                            Repeater {
                                model: root.activeTab === 3 ? root.playlists : []
                                delegate: Item {
                                    id: plCard
                                    required property int index
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 232
                                    scale: plHit.pressed ? 0.97 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                                    GlassSurface {
                                        anchors.fill: parent
                                        radius: 15
                                        variant: "card"
                                        hovered: plHit.containsMouse
                                    }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 8

                                        Item {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 152
                                            RoundedImage {
                                                anchors.fill: parent
                                                source: plCard.modelData.cover || ""
                                                radius: 10
                                                preferredSourceSize: 360
                                                fallbackColor: bridge.darkMode ? "#26262a" : "#e5e7eb"
                                            }
                                            AppIcon {
                                                anchors.centerIn: parent
                                                visible: !plCard.modelData.cover
                                                name: "list-music"
                                                color: "#9ca3af"
                                                width: 34; height: 34
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: plCard.modelData.name || "歌单"
                                            color: root.tc.textTitle
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: (plCard.modelData.creator ? ("by " + plCard.modelData.creator + " · ") : "")
                                                  + (plCard.modelData.trackCount || 0) + " 首"
                                            color: root.tc.textMuted
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: plHit
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: bridge.open_search_playlist(plCard.index)
                                    }
                                }
                            }
                        }

                        EmptyState {
                            visible: root.playlists.length === 0 && !bridge.busy
                            iconName: "list-music"
                            message: bridge.platform === "qq" ? "QQ 音乐请切换至「网易云音乐」或通过单曲/歌手/专辑探索" : "未找到相关歌单"
                        }
                        LoadingState { visible: root.playlists.length === 0 && bridge.busy }
                    }
                }
            }
        }
    }

    // 右下角一键置顶小悬浮球（位于播放栏正上方）
    Item {
        id: scrollTopFab
        anchors.right: parent.right
        anchors.rightMargin: 18
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 102
        width: 38
        height: 38
        z: 30
        readonly property bool shown: pageFlick.contentY > 220
        opacity: shown ? 1.0 : 0.0
        visible: opacity > 0.01
        scale: topFabMouse.pressed ? 0.90 : (shown ? 1.0 : 0.80)
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        GlassSurface {
            anchors.fill: parent
            radius: 19
            variant: "button"
            hovered: topFabMouse.containsMouse
            pressed: topFabMouse.pressed
        }
        AppIcon {
            anchors.centerIn: parent
            name: "chevron-up"
            color: topFabMouse.containsMouse ? "#fa2d48" : root.tc.textTitle
            width: 17
            height: 17
            strokeWidth: 2.2
        }
        MouseArea {
            id: topFabMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.scrollToTopSmooth()
            ToolTip.visible: containsMouse
            ToolTip.text: "回到顶部"
            ToolTip.delay: 250
        }
    }

    component Header: Text { color: "#929aa7"; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.0; elide: Text.ElideRight }
    component EmptyState: Item {
        property string iconName: "music"
        property string message: ""
        Layout.fillWidth: true
        Layout.preferredHeight: 220
        Column {
            anchors.centerIn: parent
            spacing: 10
            AppIcon { anchors.horizontalCenter: parent.horizontalCenter; name: parent.parent.iconName; color: "#c2c8d1"; width: 34; height: 34 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: parent.parent.message; color: "#929aa7"; font.pixelSize: 12 }
        }
    }
    component LoadingState: Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 220
        Column {
            anchors.centerIn: parent
            spacing: 9
            BusyIndicator { anchors.horizontalCenter: parent.horizontalCenter; running: visible; width: 24; height: 24 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "正在搜索…"; color: "#7c8797"; font.pixelSize: 12; font.weight: Font.Medium }
        }
    }
    component PlatformTab: Item {
        id: tab
        property string key: "netease"
        property string label: "网易云音乐"
        property bool active: bridge.platform === key
        implicitHeight: 30
        implicitWidth: tabRow.implicitWidth + 24

        GlassSurface {
            anchors.fill: parent
            radius: 15
            variant: tab.active ? "accent" : "pill"
            accentColor: root.platformColor(tab.key)
            hovered: tabMouse.containsMouse
            pressed: tabMouse.pressed
            visible: tab.active || tabMouse.containsMouse
        }

        Row {
            id: tabRow
            anchors.centerIn: parent
            spacing: 6
            Rectangle {
                width: 7; height: 7; radius: 3.5
                anchors.verticalCenter: parent.verticalCenter
                color: root.platformDotColor(tab.key, tab.active)
                Behavior on color { ColorAnimation { duration: 180 } }
            }
            Text {
                text: tab.label
                color: tab.active ? "#ffffff" : root.tc.textBody
                font.pixelSize: 12
                font.weight: Font.Medium
                anchors.verticalCenter: parent.verticalCenter
                Behavior on color { ColorAnimation { duration: 180 } }
            }
        }

        MouseArea {
            id: tabMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                bridge.set_platform(tab.key)
                if (bridge.searchQuery) bridge.search(bridge.searchQuery)
            }
        }
    }
}
