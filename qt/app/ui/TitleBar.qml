// 56px 顶栏：交通灯、品牌、居中搜索、平台与账户。
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: titleBar
    property var currentAccount: (bridge.accounts && bridge.accounts[bridge.platform]) || bridge.account || ({})
    readonly property var tc: bridge.themeColors
    readonly property bool inPlaylistMode: bridge.viewMode === "playlist_detail"
    property string playlistFilterText: ""
    width: parent ? parent.width : 1240
    height: 54
    z: 100
    color: "transparent"
    border.width: 0

    signal searchTriggered(string query)
    signal playlistFilterChanged(string query)

    onInPlaylistModeChanged: {
        if (inPlaylistMode) {
            searchInput.text = playlistFilterText
        } else {
            searchInput.text = ""
        }
    }
    onPlaylistFilterTextChanged: {
        if (inPlaylistMode && searchInput.text !== playlistFilterText)
            searchInput.text = playlistFilterText
    }

    // 无边框窗口不会由系统自动提供标题栏拖动。把标题栏空白区域交给
    // QWindow.startSystemMove()，并保留后绘制控件的点击优先级。
    MouseArea {
        z: 0
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onPressed: bridge.window_start_drag()
        onDoubleClicked: bridge.window_maximize()
    }

    RowLayout {
        id: trafficGroup
        property bool groupHovered: trafficGroupHover.hovered
        z: 20
        anchors.left: parent.left
        anchors.leftMargin: 20
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        HoverHandler { id: trafficGroupHover }
        TrafficButton { baseColor: "#ff5f57"; glyph: "×"; glyphColor: "#4d0000"; showGlyph: trafficGroup.groupHovered; onClicked: bridge.window_close() }
        TrafficButton { baseColor: "#febc2e"; glyph: "−"; glyphColor: "#5c3b00"; showGlyph: trafficGroup.groupHovered; onClicked: bridge.window_minimize() }
        TrafficButton { baseColor: "#28c840"; glyph: "+"; glyphColor: "#004d00"; showGlyph: trafficGroup.groupHovered; onClicked: bridge.window_maximize() }
    }

    Item {
        id: searchBox
        z: 10
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(500, Math.max(titleBar.width < 1080 ? 260 : 280,
                                     titleBar.width - 740))
        height: 32

        GlassSurface {
            anchors.fill: parent
            radius: 16
            variant: searchInput.activeFocus ? "pill" : "inset"
            active: searchInput.activeFocus
            hovered: searchInput.activeFocus
        }

        AppIcon { anchors.left: parent.left; anchors.leftMargin: 13; anchors.verticalCenter: parent.verticalCenter; name: "search"; color: titleBar.inPlaylistMode ? "#fa2d48" : titleBar.tc.textMuted; width: 15; height: 15 }
        TextInput {
            id: searchInput
            anchors.left: parent.left; anchors.leftMargin: 34
            anchors.right: parent.right; anchors.rightMargin: searchInput.text.length > 0 ? 32 : 14
            anchors.verticalCenter: parent.verticalCenter
            color: titleBar.tc.textPrimary; font.pixelSize: 12; clip: true; selectByMouse: true
            onTextChanged: {
                if (titleBar.inPlaylistMode)
                    titleBar.playlistFilterChanged(text)
            }
            onAccepted: {
                if (titleBar.inPlaylistMode) {
                    titleBar.playlistFilterChanged(text)
                    focus = false
                    return
                }
                if (text.trim().length > 0) {
                    titleBar.searchTriggered(text.trim())
                    focus = false
                }
            }
            Keys.onEscapePressed: {
                if (titleBar.inPlaylistMode && text.length > 0) {
                    text = ""
                    titleBar.playlistFilterChanged("")
                }
                searchInput.focus = false
            }
        }
        Text {
            anchors.left: parent.left; anchors.leftMargin: 34
            anchors.right: parent.right; anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            text: titleBar.inPlaylistMode
                  ? ("在「" + ((bridge.playlistDetail && bridge.playlistDetail.name) || "当前歌单") + "」内搜索歌曲、歌手...")
                  : "搜索歌曲、歌手或专辑 (按回车搜索)..."
            color: "#8e8e98"; font.pixelSize: 12; elide: Text.ElideRight
            visible: searchInput.text.length === 0 && !searchInput.inputMethodComposing && searchInput.displayText.length === 0
        }
        Rectangle {
            visible: searchInput.text.length > 0
            anchors.right: parent.right; anchors.rightMargin: 7
            anchors.verticalCenter: parent.verticalCenter
            width: 18; height: 18; radius: 9
            color: clearSearchHit.containsMouse ? (bridge.darkMode ? "#2cffffff" : "#18000000") : "transparent"
            AppIcon { anchors.centerIn: parent; name: "x"; color: titleBar.tc.textMuted; width: 11; height: 11 }
            MouseArea {
                id: clearSearchHit
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    searchInput.text = ""
                    if (titleBar.inPlaylistMode) titleBar.playlistFilterChanged("")
                }
            }
        }

        // 搜索历史下拉（仅在非歌单筛选模式下展示，带平滑滑落与渐显动画）
        Rectangle {
            id: historyPopover
            readonly property bool shown: !titleBar.inPlaylistMode && searchInput.activeFocus && historyPopover.historyModel.length > 0
            anchors.top: parent.bottom
            anchors.topMargin: 8
            anchors.left: parent.left
            anchors.right: parent.right
            height: Math.min(46 + historyPopover.historyModel.length * 34, 246)
            radius: 14
            color: bridge.darkMode ? "#222225" : "#ffffff"
            border.color: bridge.darkMode ? "#16ffffff" : "#12000000"
            border.width: 1
            clip: true
            opacity: shown ? 1.0 : 0.0
            visible: opacity > 0.01
            enabled: shown
            z: 200
            transform: Translate {
                y: historyPopover.shown ? 0 : -6
                Behavior on y { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
            }
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            property var historyModel: bridge.searchHistory

            RowLayout {
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: parent.top; anchors.topMargin: 10
                anchors.leftMargin: 14; anchors.rightMargin: 14
                height: 20
                AppIcon { name: "history"; color: "#e11d48"; width: 14; height: 14 }
                Text { text: "搜索历史"; color: "#7c8797"; font.pixelSize: 12; font.bold: true }
                Item { Layout.fillWidth: true }
                Text {
                    text: "清空"
                    color: clearHistoryArea.containsMouse ? "#e11d48" : "#a1a8b4"
                    font.pixelSize: 11
                    MouseArea { id: clearHistoryArea; anchors.fill: parent; hoverEnabled: true; onClicked: bridge.clear_search_history() }
                }
            }

            ListView {
                id: historyList
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: parent.top; anchors.topMargin: 36
                anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                anchors.leftMargin: 8; anchors.rightMargin: 8
                spacing: 4
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                model: historyPopover.historyModel
                ScrollBar.vertical: AppScrollBar {}

                delegate: Rectangle {
                    width: historyList.width
                    height: 32
                    radius: 16
                    color: histHover.containsMouse ? titleBar.tc.inset : titleBar.tc.insetSubtle
                    RowLayout {
                        z: 1
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 10
                        spacing: 7
                        AppIcon { name: "clock"; color: titleBar.tc.textMuted; width: 12; height: 12 }
                        Text { Layout.fillWidth: true; text: modelData; color: titleBar.tc.textBody; font.pixelSize: 12; elide: Text.ElideRight }
                        Text {
                            text: "×"
                            color: delArea.containsMouse ? "#e11d48" : "#a1a8b4"
                            font.pixelSize: 14
                            MouseArea { id: delArea; anchors.fill: parent; hoverEnabled: true; scrollGestureEnabled: false; onClicked: bridge.remove_search_history_item(modelData) }
                        }
                    }
                    MouseArea {
                        id: histHover
                        z: 0
                        anchors.fill: parent
                        hoverEnabled: true
                        scrollGestureEnabled: false
                        onClicked: { searchInput.text = modelData; searchInput.focus = true; searchInput.selectAll() }
                    }
                }
            }
        }
    }

    function defaultLoginText(platform) {
        if (platform === "qq") return "登录 QQ 音乐"
        if (platform === "local") return "本地模式"
        return "登录网易云"
    }

    RowLayout {
        z: 10
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        // 深浅主题一键切换液态玻璃圆钮
        Item {
            Layout.preferredWidth: 30
            Layout.preferredHeight: 30
            scale: themeBtnMouse.pressed ? 0.94 : 1.0
            Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

            GlassSurface {
                anchors.fill: parent
                radius: 15
                variant: "button"
                hovered: themeBtnMouse.containsMouse
                pressed: themeBtnMouse.pressed
            }

            AppIcon {
                id: themeIcon
                anchors.centerIn: parent
                name: bridge.darkMode ? "sun" : "moon"
                color: bridge.darkMode ? "#e4e4ec" : "#5a5a64"
                width: 14
                height: 14
                rotation: bridge.darkMode ? 180 : 0
                Behavior on rotation { NumberAnimation { duration: 360; easing.type: Easing.OutBack } }
                Behavior on color { ColorAnimation { duration: 200 } }
            }

            MouseArea {
                id: themeBtnMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: bridge.toggle_theme()
                ToolTip.visible: containsMouse
                ToolTip.text: bridge.darkMode ? "切换至浅色模式" : "切换至深色模式"
                ToolTip.delay: 300
            }
        }

        PlatformPill {
            platformKey: bridge.platform
            title: bridge.platform === "qq" ? "QQ 音乐" : bridge.platform === "local" ? "本地音乐" : "网易云"
            accent: bridge.platform === "qq" ? "#10b981" : bridge.platform === "local" ? "#8b5cf6" : "#fa2d48"
            borderColor: bridge.darkMode ? "#16ffffff" : "#12000000"
            background: bridge.darkMode ? "#242428" : "#ffffff"
            onClicked: {
                var platforms = ["netease", "qq"]
                var next = (platforms.indexOf(bridge.platform) + 1) % platforms.length
                bridge.set_platform(platforms[next])
            }
        }

        Item {
            id: accountButton
            readonly property var currentAcc: (bridge.accounts && bridge.accounts[bridge.platform]) || bridge.account || ({})
            readonly property bool isLoggedIn: !!(currentAcc && currentAcc.nickname)

            Layout.preferredHeight: 30
            Layout.preferredWidth: Math.max(92, accountRow.implicitWidth + 24)
            scale: accountMouse.pressed ? 0.96 : 1
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            GlassSurface {
                anchors.fill: parent
                radius: 15
                variant: "button"
                active: accountButton.isLoggedIn
                hovered: accountMouse.containsMouse
                pressed: accountMouse.pressed
            }

            Row {
                id: accountRow
                anchors.centerIn: parent
                spacing: 6

                Item {
                    visible: accountButton.isLoggedIn
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20
                    height: 20
                    Rectangle {
                        anchors.fill: parent
                        radius: 10
                        visible: !accountAvatar.visible
                        color: bridge.darkMode ? "#2c2c30" : "#e6e6ea"
                        AppIcon {
                            anchors.centerIn: parent
                            name: "user"
                            color: "#94a3b8"
                            width: 11
                            height: 11
                        }
                    }
                    RoundedImage {
                        id: accountAvatar
                        anchors.fill: parent
                        source: accountButton.currentAcc.avatarUrl || ""
                        radius: 10
                        preferredSourceSize: 80
                        visible: source !== ""
                        fallbackColor: "transparent"
                    }
                }

                AppIcon {
                    visible: !accountButton.isLoggedIn
                    anchors.verticalCenter: parent.verticalCenter
                    name: "user"
                    color: bridge.darkMode ? "#c8c8d0" : "#5a5a64"
                    width: 13
                    height: 13
                    strokeWidth: 2
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: accountButton.isLoggedIn
                          ? accountButton.currentAcc.nickname
                          : titleBar.defaultLoginText(bridge.platform)
                    color: bridge.darkMode ? "#e4e4ea" : "#222226"
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    width: Math.min(120, implicitWidth)
                }

                AppIcon {
                    visible: accountButton.isLoggedIn
                    anchors.verticalCenter: parent.verticalCenter
                    name: "log-out"
                    color: bridge.darkMode ? "#9ca3af" : "#64748b"
                    width: 12
                    height: 12
                    strokeWidth: 2
                }
            }

            MouseArea {
                id: accountMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: bridge.toggle_login_modal()
            }
        }
    }

    component TrafficButton: Rectangle {
        id: traffic
        property color baseColor: "#ff5f57"
        property string glyph: ""
        property color glyphColor: "#40000000"
        property bool showGlyph: false
        signal clicked()
        width: 13; height: 13; radius: 6.5
        color: trafficMouse.containsMouse ? Qt.lighter(baseColor, 1.06) : baseColor
        scale: trafficMouse.pressed ? 0.84 : trafficMouse.containsMouse ? 1.08 : 1
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }
        Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -0.5
            text: traffic.glyph
            color: traffic.glyphColor
            font.pixelSize: 9
            font.bold: true
            opacity: traffic.showGlyph ? 0.82 : 0.0
            Behavior on opacity { NumberAnimation { duration: 110 } }
        }
        MouseArea {
            id: trafficMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            onPressed: function(mouse) { mouse.accepted = true }
            onClicked: traffic.clicked()
        }
    }

    component PlatformPill: Item {
        id: pill
        property string platformKey: "netease"
        property string title: "网易云"
        property color accent: "#e11d48"
        property color borderColor: "#fecdd3"
        property color background: "#fff1f2"
        signal clicked()
        Layout.preferredHeight: 30
        Layout.preferredWidth: Math.max(72, pillRow.implicitWidth + 24)
        scale: pillMouse.pressed ? 0.95 : 1.0
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        GlassSurface {
            anchors.fill: parent
            radius: 15
            variant: "button"
            hovered: pillMouse.containsMouse
            pressed: pillMouse.pressed
        }

        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: 6
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 6
                height: 6
                radius: 3
                color: pill.accent
            }
            Text {
                id: pillText
                anchors.verticalCenter: parent.verticalCenter
                text: pill.title
                color: bridge.darkMode ? "#e4e4ea" : "#222226"
                font.pixelSize: 11
                font.weight: Font.Medium
            }
        }
        MouseArea {
            id: pillMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pill.clicked()
        }
    }
}
