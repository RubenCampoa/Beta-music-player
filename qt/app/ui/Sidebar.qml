// 极简通透侧边栏：顶部大号主导航 + 「快速直达」分组 + 歌单列表 + 底部偏好设置（零塑料厚边）。
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: sidebar
    readonly property var syncedPlaylists: bridge.playlistsModel
    readonly property var tc: bridge.themeColors
    property real uiScale: 1.0
    Layout.preferredWidth: 196
    Layout.minimumWidth: 196
    Layout.maximumWidth: 196
    Layout.fillHeight: true
    color: bridge.darkMode ? "#9a161619" : "#b4fafafc"
    border.width: 0
    Behavior on color { ColorAnimation { duration: 200 } }

    // 右侧极细分隔线
    Rectangle {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: 1
        color: bridge.darkMode ? "#10ffffff" : "#0e000000"
    }

    // 判断当前打开的歌单是否为「每日推荐」
    readonly property bool isDailyActive: bridge.viewMode === "playlist_detail"
        && bridge.playlistDetail
        && (bridge.playlistDetail.id === "daily"
            || bridge.playlistDetail.name === "每日推荐"
            || bridge.playlistDetail.name === "平台每日推荐")

    // 侧边栏全局丝滑滑动选中胶囊 + 左侧品牌红竖标（切页时沿纵轴弹性滑行）
    property Item activeStaticNav: {
        if (bridge.viewMode === "discover") return navHome
        if (bridge.viewMode === "browse") return navBrowse
        if (bridge.viewMode === "search") return navSearch
        if (isDailyActive) return navDaily
        if (bridge.viewMode === "history") return navHistory
        if (bridge.viewMode === "local") return navLocal
        if (bridge.viewMode === "settings") return navSettings
        return null
    }
    property real navPillY: 56
    property real navPillH: 38
    property bool navPillReady: false

    function syncNavPill(immediate) {
        if (!activeStaticNav || !navColumn) return
        var pos = activeStaticNav.mapToItem(sidebar, 0, 0)
        if (immediate || !navPillReady) {
            pillYAnim.enabled = false
            pillHAnim.enabled = false
            navPillY = pos.y
            navPillH = activeStaticNav.height
            navPillReady = true
            pillYAnim.enabled = true
            pillHAnim.enabled = true
        } else {
            navPillY = pos.y
            navPillH = activeStaticNav.height
        }
    }

    onActiveStaticNavChanged: Qt.callLater(function() { syncNavPill(false) })
    onHeightChanged: Qt.callLater(function() { syncNavPill(true) })
    Component.onCompleted: Qt.callLater(function() { syncNavPill(true) })

    Rectangle {
        id: slidingNavPill
        z: 1
        x: 10
        y: sidebar.navPillY
        width: sidebar.width - 20
        height: sidebar.navPillH
        radius: height >= 36 ? 11 : 10
        color: bridge.darkMode ? "#17ffffff" : "#0f1e293b"
        opacity: sidebar.activeStaticNav ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on y { id: pillYAnim; NumberAnimation { duration: 290; easing.type: Easing.OutQuint } }
        Behavior on height { id: pillHAnim; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        Behavior on radius { NumberAnimation { duration: 200 } }
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Behavior on color { ColorAnimation { duration: 180 } }

        Rectangle {
            anchors.left: parent.left
            anchors.leftMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: parent.height * 0.48
            radius: 1.5
            color: "#fa2d48"
        }
    }

    ColumnLayout {
        id: navColumn
        z: 2
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        anchors.topMargin: 56
        anchors.bottomMargin: 10
        spacing: 0

        // 1. 顶部主导航（大字号、宽行高、共享丝滑滑行胶囊）
        PrimaryNavItem {
            id: navHome
            text: "主页"
            icon: "home"
            active: bridge.viewMode === "discover"
            onClicked: bridge.set_view_mode("discover")
        }
        PrimaryNavItem {
            id: navBrowse
            text: "浏览"
            icon: "library"
            active: bridge.viewMode === "browse"
            onClicked: bridge.set_view_mode("browse")
        }
        PrimaryNavItem {
            id: navSearch
            text: "搜索"
            icon: "search"
            active: bridge.viewMode === "search"
            onClicked: bridge.set_view_mode("search")
        }

        // 2. 快速直达
        Item { Layout.preferredHeight: 16 }
        SectionLabel { text: "快速直达" }

        QuickNavItem {
            id: navDaily
            text: "每日推荐"
            icon: "sparkles"
            active: sidebar.isDailyActive
            onClicked: bridge.open_daily_playlist()
        }
        QuickNavItem {
            id: navHistory
            text: "最近播放"
            icon: "clock"
            active: bridge.viewMode === "history"
            onClicked: bridge.set_view_mode("history")
        }
        QuickNavItem {
            id: navLocal
            text: "本地音乐"
            icon: "folder"
            active: bridge.viewMode === "local"
            onClicked: bridge.set_view_mode("local")
        }

        // 3. 我的歌单
        Item { Layout.preferredHeight: 16 }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 8
            Layout.bottomMargin: 4
            Text {
                Layout.fillWidth: true
                text: (bridge.platform === "qq" ? "QQ 音乐" : "网易云") + "歌单"
                color: sidebar.tc.textMuted
                font.pixelSize: 11
                font.weight: Font.Medium
            }
            AppIcon {
                id: refreshIcon
                name: "refresh-cw"
                color: refreshMouse.containsMouse ? sidebar.tc.textTitle : sidebar.tc.textMuted
                Layout.preferredWidth: 12
                Layout.preferredHeight: 12
                NumberAnimation on rotation {
                    id: refreshSpin
                    from: 0; to: 360; duration: 520; easing.type: Easing.OutCubic; running: false
                }
                MouseArea {
                    id: refreshMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        refreshSpin.restart()
                        bridge.account.nickname ? bridge.refresh_user_playlists() : bridge.toggle_login_modal()
                    }
                    ToolTip.visible: containsMouse
                    ToolTip.text: "刷新歌单"
                    ToolTip.delay: 350
                }
            }
        }

        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 40
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ScrollBar.vertical: AppScrollBar { width: 3 }

            ColumnLayout {
                width: parent.width
                spacing: 2

                PlaylistItem {
                    visible: sidebar.syncedPlaylists.count === 0
                    text: bridge.account.nickname ? "暂无同步歌单" : "登录以同步歌单"
                    muted: true
                    onClicked: bridge.account.nickname ? bridge.refresh_user_playlists() : bridge.toggle_login_modal()
                }
                Repeater {
                    model: sidebar.syncedPlaylists
                    delegate: PlaylistItem {
                        required property int index
                        readonly property var plObj: sidebar.syncedPlaylists.get(index) || ({})
                        text: plObj.name || ""
                        active: bridge.viewMode === "playlist_detail"
                                && !sidebar.isDailyActive
                                && bridge.playlistDetail
                                && ((plObj.id && bridge.playlistDetail.id && String(bridge.playlistDetail.id) === String(plObj.id))
                                    || (plObj.name && bridge.playlistDetail.name && String(bridge.playlistDetail.name) === String(plObj.name)))
                        onClicked: bridge.open_user_playlist(index)
                    }
                }
            }
        }

        // 4. 底部极简分割 + 偏好设置与静默小字链接
        Item { Layout.preferredHeight: 6 }
        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            Layout.preferredHeight: 1
            color: bridge.darkMode ? "#0effffff" : "#0c000000"
            Layout.bottomMargin: 6
        }

        QuickNavItem {
            id: navSettings
            text: "偏好设置"
            icon: "settings"
            active: bridge.viewMode === "settings"
            onClicked: bridge.set_view_mode("settings")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 8
            Layout.topMargin: 6
            spacing: 7

            QuietLink { text: "日志"; active: bridge.viewMode === "changelog"; onClicked: bridge.set_view_mode("changelog") }
            Text { text: "·"; color: sidebar.tc.textMuted; font.pixelSize: 10; opacity: 0.55 }
            QuietLink { text: "须知"; active: bridge.viewMode === "notice"; onClicked: bridge.set_view_mode("notice") }
            Text { text: "·"; color: sidebar.tc.textMuted; font.pixelSize: 10; opacity: 0.55 }
            QuietLink { text: "关于"; active: bridge.viewMode === "about"; onClicked: bridge.set_view_mode("about") }
            Item { Layout.fillWidth: true }
            Text { text: "v" + appVersion; color: sidebar.tc.textMuted; font.pixelSize: 10; opacity: 0.72 }
        }
    }

    component SectionLabel: Text {
        Layout.fillWidth: true
        Layout.leftMargin: 12
        Layout.bottomMargin: 6
        color: sidebar.tc.textMuted
        font.pixelSize: 11
        font.weight: Font.Medium
    }

    // 顶部一级大导航：选中底色与红条由共享 slidingNavPill 丝滑滑行承接
    component PrimaryNavItem: Rectangle {
        id: pNav
        property string text: ""
        property string icon: ""
        property bool active: false
        property bool hovered: pHover.hovered
        signal clicked()

        Layout.fillWidth: true
        Layout.preferredHeight: 38
        Layout.bottomMargin: 2
        radius: 11
        color: (!active && hovered) ? (bridge.darkMode ? "#0bffffff" : "#071e293b") : "transparent"
        scale: pTap.pressed ? 0.975 : 1.0
        Behavior on color { ColorAnimation { duration: 130 } }
        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

        AppIcon {
            id: pIcon
            anchors.left: parent.left
            anchors.leftMargin: 13
            anchors.verticalCenter: parent.verticalCenter
            name: pNav.icon
            width: 17
            height: 17
            strokeWidth: pNav.active ? 2.1 : 1.85
            color: pNav.active ? "#fa2d48" : (bridge.darkMode ? "#d8d8e0" : "#1f2328")
            Behavior on color { ColorAnimation { duration: 160 } }
        }
        Text {
            anchors.left: pIcon.right
            anchors.leftMargin: 11
            anchors.verticalCenter: parent.verticalCenter
            text: pNav.text
            color: pNav.active ? "#fa2d48" : (bridge.darkMode ? "#ededf2" : "#161618")
            font.pixelSize: 14
            font.weight: Font.DemiBold
            Behavior on color { ColorAnimation { duration: 160 } }
        }
        HoverHandler { id: pHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: pTap; onTapped: pNav.clicked() }
    }

    // 二级「快速直达」与底部项：选中底色与红条由共享 slidingNavPill 丝滑滑行承接
    component QuickNavItem: Rectangle {
        id: qNav
        property string text: ""
        property string icon: ""
        property bool active: false
        property bool hovered: qHover.hovered
        signal clicked()

        Layout.fillWidth: true
        Layout.preferredHeight: 34
        Layout.bottomMargin: 1
        radius: 10
        color: (!active && hovered) ? (bridge.darkMode ? "#0affffff" : "#061e293b") : "transparent"
        scale: qTap.pressed ? 0.975 : 1.0
        Behavior on color { ColorAnimation { duration: 130 } }
        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

        AppIcon {
            id: qIcon
            anchors.left: parent.left
            anchors.leftMargin: 13
            anchors.verticalCenter: parent.verticalCenter
            name: qNav.icon
            width: 15
            height: 15
            strokeWidth: 1.75
            color: qNav.active ? "#fa2d48" : (qNav.hovered ? sidebar.tc.textTitle : sidebar.tc.textSecondary)
            Behavior on color { ColorAnimation { duration: 160 } }
        }
        Text {
            anchors.left: qIcon.right
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: qNav.text
            color: qNav.active ? "#fa2d48" : (qNav.hovered ? sidebar.tc.textTitle : sidebar.tc.textSecondary)
            font.pixelSize: 13
            font.weight: qNav.active ? Font.DemiBold : Font.Normal
            Behavior on color { ColorAnimation { duration: 120 } }
        }
        HoverHandler { id: qHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: qTap; onTapped: qNav.clicked() }
    }

    component PlaylistItem: Rectangle {
        id: playlist
        property string text: ""
        property bool muted: false
        property bool active: false
        property bool hovered: playlistHover.hovered
        signal clicked()

        Layout.fillWidth: true
        Layout.preferredHeight: 34
        radius: 10
        color: active
               ? (bridge.darkMode ? "#17ffffff" : "#0f1e293b")
               : (hovered ? (bridge.darkMode ? "#0affffff" : "#061e293b") : "transparent")
        scale: playlistTap.pressed ? 0.975 : 1.0
        Behavior on color { ColorAnimation { duration: 140 } }
        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.left: parent.left
            anchors.leftMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: playlist.active ? 16 : 0
            radius: 1.5
            color: "#fa2d48"
            opacity: playlist.active ? 1.0 : 0.0
            Behavior on height { NumberAnimation { duration: 210; easing.type: Easing.OutBack } }
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 13
            anchors.rightMargin: 6
            spacing: 10
            AppIcon {
                name: "list-music"
                color: playlist.active ? "#fa2d48" : sidebar.tc.textMuted
                Layout.preferredWidth: 13; Layout.preferredHeight: 13; strokeWidth: 1.75
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            Text {
                Layout.fillWidth: true
                text: playlist.text
                color: playlist.active ? "#fa2d48" : (playlist.muted ? sidebar.tc.textMuted : sidebar.tc.textSecondary)
                font.pixelSize: 12
                font.weight: playlist.active ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                Behavior on color { ColorAnimation { duration: 120 } }
            }
        }
        HoverHandler { id: playlistHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: playlistTap; onTapped: playlist.clicked() }
    }

    component QuietLink: Text {
        id: ql
        property bool active: false
        signal clicked()
        color: active ? "#fa2d48" : (qlHover.containsMouse ? sidebar.tc.textTitle : sidebar.tc.textMuted)
        font.pixelSize: 10
        font.weight: active ? Font.DemiBold : Font.Normal
        Behavior on color { ColorAnimation { duration: 110 } }
        MouseArea { id: qlHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ql.clicked() }
    }
}
