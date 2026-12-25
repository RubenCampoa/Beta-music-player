// 最近播放历史与听歌统计视图（浅色/深色主题自适应）
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: root
    background: null
    padding: 0
    clip: true
    contentWidth: availableWidth
    contentHeight: mainCol.y + mainCol.implicitHeight + 116
    bottomPadding: 0
    ScrollBar.vertical: AppScrollBar {}
    SmoothWheel { flickable: root.contentItem }

    readonly property var tc: bridge.themeColors
    readonly property color glassFill: bridge.darkMode ? "#222225" : "#ffffff"
    readonly property color glassHeader: bridge.darkMode ? "#1e1e21" : "#f5f5f7"
    readonly property color glassBorder: bridge.darkMode ? "#12ffffff" : "#12000000"
    readonly property color glassDivider: bridge.darkMode ? "#0dffffff" : "#0b000000"
    readonly property var historyModel: bridge.playHistoryModel
    readonly property var stats: bridge.listeningStats
    property int activeTab: 0 // 0 = 最近播放, 1 = 听歌统计

    function fmtDuration(sec) {
        var s = Math.max(0, Math.floor(sec || 0))
        var m = Math.floor(s / 60)
        var r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }

    function fmtMinutes(mins) {
        var m = Math.max(0, Math.round(mins || 0))
        if (m < 60) return m + " 分钟"
        var h = Math.floor(m / 60)
        var rem = m % 60
        return rem > 0 ? (h + " 小时 " + rem + " 分") : (h + " 小时")
    }

    function fmtRelative(epochMs) {
        if (!epochMs) return ""
        var diffSec = Math.max(0, Math.floor((Date.now() - epochMs) / 1000))
        if (diffSec < 60) return "刚刚"
        if (diffSec < 3600) return Math.floor(diffSec / 60) + " 分钟前"
        if (diffSec < 86400) return Math.floor(diffSec / 3600) + " 小时前"
        var days = Math.floor(diffSec / 86400)
        if (days === 1) return "昨天"
        if (days < 30) return days + " 天前"
        return Qt.formatDate(new Date(epochMs), "yyyy-MM-dd")
    }

    function platformName(src) {
        if (src === "qq") return "QQ音乐"
        if (src === "local") return "本地"
        return "网易云"
    }

    ColumnLayout {
        id: mainCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.availableWidth - 40, 1100)
        y: 72
        spacing: 20

        // 顶部标题与操作栏
        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            ColumnLayout {
                spacing: 4
                RowLayout {
                    spacing: 10
                    AppIcon { name: "clock"; color: "#ff2d55"; width: 26; height: 26 }
                    Text {
                        text: "最近播放与统计"
                        color: root.tc.textTitle
                        font.pixelSize: 28
                        font.weight: Font.ExtraBold
                    }
                }
                Text {
                    text: "回溯近期听歌轨迹，查看最常听的单曲、歌手与近 7 天收听时长"
                    color: root.tc.textMuted
                    font.pixelSize: 12
                }
            }

            Item { Layout.fillWidth: true }

            // 标签切换液态玻璃胶囊
            Item {
                Layout.preferredWidth: tabRow.implicitWidth + 8
                Layout.preferredHeight: 34

                GlassSurface {
                    anchors.fill: parent
                    radius: 17
                    variant: "inset"
                }

                Row {
                    id: tabRow
                    anchors.centerIn: parent
                    spacing: 4

                    TabPill {
                        label: "最近播放 (" + root.historyModel.count + ")"
                        active: root.activeTab === 0
                        onClicked: root.activeTab = 0
                    }
                    TabPill {
                        label: "听歌统计"
                        active: root.activeTab === 1
                        onClicked: root.activeTab = 1
                    }
                }
            }
        }

        // 4 项核心听歌指标（简洁扁平，无过度装饰）
        GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: 12
            rowSpacing: 12

            MetricCard {
                Layout.fillWidth: true
                label: "累计播放"
                value: (root.stats.totalPlays || 0) + " 次"
                sub: "听过 " + (root.stats.uniqueSongs || 0) + " 首不同歌曲"
            }
            MetricCard {
                Layout.fillWidth: true
                label: "累计收听"
                value: root.fmtMinutes(root.stats.totalMinutes || 0)
                sub: "已自动持久化保存"
            }
            MetricCard {
                Layout.fillWidth: true
                label: "今日收听"
                value: root.fmtMinutes(root.stats.todayMinutes || 0)
                sub: "实时统计播放时长"
            }
            MetricCard {
                Layout.fillWidth: true
                label: "最常听歌手"
                value: (root.stats.topArtists && root.stats.topArtists.length > 0)
                       ? root.stats.topArtists[0].name : "暂无记录"
                sub: (root.stats.topArtists && root.stats.topArtists.length > 0)
                     ? ("播放 " + root.stats.topArtists[0].count + " 次") : "播放后自动生成"
            }
        }

        // ============================================================
        // TAB 0: 最近播放列表
        // ============================================================
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: root.historyModel.count > 0 ? (58 + Math.min(root.historyModel.count, 100) * 60 + 12) : 220
            visible: root.activeTab === 0

            GlassSurface {
                anchors.fill: parent
                radius: 16
                variant: "card"
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // 顶部栏
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 18
                        anchors.rightMargin: 18
                        spacing: 10

                        Text {
                            text: "最近播放记录"
                            color: root.tc.textTitle
                            font.pixelSize: 13
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }

                        Item {
                            visible: root.historyModel.count > 0
                            Layout.preferredWidth: 94
                            Layout.preferredHeight: 28
                            scale: histPlayHit.pressed ? 0.96 : 1.0
                            Behavior on scale { NumberAnimation { duration: 100 } }
                            GlassSurface { anchors.fill: parent; radius: 14; variant: "accent"; hovered: histPlayHit.containsMouse; pressed: histPlayHit.pressed }
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5
                                AppIcon { name: "play"; color: "#ffffff"; fillColor: "#ffffff"; width: 10; height: 10 }
                                Text { text: "播放全部"; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                            }
                            MouseArea { id: histPlayHit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bridge.play_history_index(0) }
                        }

                        Item {
                            visible: root.historyModel.count > 0
                            Layout.preferredWidth: 76
                            Layout.preferredHeight: 28
                            scale: histClrHit.pressed ? 0.96 : 1.0
                            Behavior on scale { NumberAnimation { duration: 100 } }
                            GlassSurface { anchors.fill: parent; radius: 14; variant: "button"; hovered: histClrHit.containsMouse; pressed: histClrHit.pressed }
                            Text { anchors.centerIn: parent; text: "清空历史"; color: root.tc.textSecondary; font.pixelSize: 11; font.weight: Font.Medium }
                            MouseArea { id: histClrHit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bridge.clear_play_history() }
                        }
                    }

                    Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 16; anchors.rightMargin: 16; anchors.bottom: parent.bottom; height: 1; color: root.tc.divider }
                }

                // 空状态
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.historyModel.count === 0

                    Column {
                        anchors.centerIn: parent
                        spacing: 8
                        AppIcon { anchors.horizontalCenter: parent.horizontalCenter; name: "clock"; color: root.tc.textMuted; width: 32; height: 32 }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "还没有播放记录"; color: root.tc.textSecondary; font.pixelSize: 13; font.bold: true }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "播放任意歌曲满 2 秒后会自动记录在这里"; color: root.tc.textMuted; font.pixelSize: 11 }
                    }
                }

                // 歌曲行
                Repeater {
                    model: root.historyModel.count > 100 ? 100 : root.historyModel
                    delegate: Rectangle {
                        id: hRow
                        required property int index
                        readonly property var song: root.historyModel.get(index) || ({})
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        Layout.rightMargin: 8
                        Layout.preferredHeight: 60
                        radius: 10
                        color: hHit.containsMouse ? root.tc.rowHover : "transparent"

                        Rectangle {
                            visible: hRow.index < Math.min(root.historyModel.count, 100) - 1
                            anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 10; anchors.rightMargin: 10; anchors.bottom: parent.bottom
                            height: 1; color: root.tc.divider; opacity: 0.7
                        }

                        MouseArea {
                            id: hHit
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: bridge.play_history_index(hRow.index)
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 18
                            spacing: 12

                            Text {
                                text: hRow.index + 1
                                color: hHit.containsMouse ? "#ff2d55" : root.tc.textMuted
                                font.pixelSize: 11
                                Layout.preferredWidth: 28
                                horizontalAlignment: Text.AlignHCenter
                            }

                            RoundedImage {
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                radius: 8
                                source: hRow.song.cover || ""
                                preferredSourceSize: 160
                                fallbackColor: root.tc.inset
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    text: hRow.song.name || "未知歌曲"
                                    color: root.tc.textTitle
                                    font.pixelSize: 13
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: hRow.song.artist || ""
                                    color: root.tc.textSecondary
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                Layout.preferredWidth: 58
                                Layout.preferredHeight: 20
                                radius: 10
                                color: hRow.song.source === "qq" ? "#1810b981" : (hRow.song.source === "local" ? "#187c3aed" : "#18e11d48")
                                Text {
                                    anchors.centerIn: parent
                                    text: root.platformName(hRow.song.source)
                                    color: hRow.song.source === "qq" ? "#10b981" : (hRow.song.source === "local" ? "#8b5cf6" : "#ff2d55")
                                    font.pixelSize: 9
                                    font.bold: true
                                }
                            }

                            Text {
                                text: root.fmtRelative(hRow.song.playedAt)
                                color: root.tc.textMuted
                                font.pixelSize: 11
                                Layout.preferredWidth: 68
                                horizontalAlignment: Text.AlignRight
                            }

                            Text {
                                text: root.fmtDuration(hRow.song.duration)
                                color: root.tc.textMuted
                                font.pixelSize: 11
                                Layout.preferredWidth: 42
                                horizontalAlignment: Text.AlignRight
                            }
                        }
                    }
                }
            }
        }

        // ============================================================
        // TAB 1: 听歌统计（近 7 天柱状图 + Top 10 单曲 + Top 6 歌手）
        // ============================================================
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.activeTab === 1
            spacing: 16

            // 近 7 天收听时长柱状图
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 196

                GlassSurface {
                    anchors.fill: parent
                    radius: 15
                    variant: "card"
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "近 7 天收听时长"; color: root.tc.textTitle; font.pixelSize: 15; font.bold: true }
                        Item { Layout.fillWidth: true }
                        Item {
                            Layout.preferredWidth: 78
                            Layout.preferredHeight: 28
                            GlassSurface { anchors.fill: parent; radius: 14; variant: "button"; hovered: resetStatHit.containsMouse; pressed: resetStatHit.pressed }
                            Text { anchors.centerIn: parent; text: "重置统计"; color: root.tc.textSecondary; font.pixelSize: 11; font.weight: Font.Medium }
                            MouseArea { id: resetStatHit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bridge.clear_listening_stats() }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 14

                        Repeater {
                            model: root.stats.last7Days || []
                            delegate: ColumnLayout {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 6

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: (modelData.minutes || 0) > 0 ? (modelData.minutes + "m") : ""
                                    color: root.tc.textMuted
                                    font.pixelSize: 10
                                }

                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    Rectangle {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        width: Math.min(34, parent.width * 0.56)
                                        readonly property real maxM: Math.max(1, root.stats.maxDayMinutes || 1)
                                        height: Math.max(6, parent.height * Math.min(1, (modelData.minutes || 0) / maxM))
                                        radius: 6
                                        color: index === 6 ? "#ff2d55" : (bridge.darkMode ? "#38ff2d55" : "#40ff2d55")
                                        Behavior on height { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                                    }
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.label || ""
                                    color: index === 6 ? root.tc.textTitle : root.tc.textMuted
                                    font.pixelSize: 11
                                    font.bold: index === 6
                                }
                            }
                        }
                    }
                }
            }

            // 下半双栏：Top 10 最常听单曲 + Top 6 最常听歌手
            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                // Top 10 单曲
                Item {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 640
                    Layout.preferredHeight: Math.max(220, 62 + ((root.stats.topSongs && root.stats.topSongs.length) || 0) * 54)

                    GlassSurface {
                        anchors.fill: parent
                        radius: 15
                        variant: "card"
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "最常听单曲 Top 10"; color: root.tc.textTitle; font.pixelSize: 15; font.bold: true }
                            Item { Layout.fillWidth: true }
                            Text { text: "点击直接播放"; color: root.tc.textMuted; font.pixelSize: 11 }
                        }

                        Text {
                            visible: !(root.stats.topSongs && root.stats.topSongs.length > 0)
                            text: "暂无单曲播放排行"
                            color: root.tc.textMuted
                            font.pixelSize: 12
                            Layout.topMargin: 24
                            Layout.alignment: Qt.AlignHCenter
                        }

                        Repeater {
                            model: root.stats.topSongs || []
                            delegate: Rectangle {
                                id: topRow
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.preferredHeight: 46
                                radius: 10
                                color: topMouse.containsMouse ? root.tc.rowHover : "transparent"

                                MouseArea {
                                    id: topMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: bridge.play_top_song(topRow.index)
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    Text {
                                        text: topRow.index + 1
                                        color: topRow.index < 3 ? "#ff2d55" : root.tc.textMuted
                                        font.pixelSize: 12
                                        font.bold: topRow.index < 3
                                        Layout.preferredWidth: 22
                                        horizontalAlignment: Text.AlignHCenter
                                    }

                                    RoundedImage {
                                        Layout.preferredWidth: 34
                                        Layout.preferredHeight: 34
                                        radius: 7
                                        source: modelData.cover || ""
                                        preferredSourceSize: 120
                                        fallbackColor: root.tc.inset
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text { Layout.fillWidth: true; text: modelData.name || ""; color: root.tc.textTitle; font.pixelSize: 12; font.bold: true; elide: Text.ElideRight }
                                        Text { Layout.fillWidth: true; text: modelData.artist || ""; color: root.tc.textMuted; font.pixelSize: 10; elide: Text.ElideRight }
                                    }

                                    Text {
                                        text: (modelData.count || 0) + " 次"
                                        color: root.tc.textSecondary
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Top 6 歌手
                Item {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 340
                    Layout.alignment: Qt.AlignTop
                    Layout.preferredHeight: Math.max(220, 62 + ((root.stats.topArtists && root.stats.topArtists.length) || 0) * 48)

                    GlassSurface {
                        anchors.fill: parent
                        radius: 15
                        variant: "card"
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 10

                        Text { text: "常听歌手 Top 6"; color: root.tc.textTitle; font.pixelSize: 15; font.bold: true }

                        Text {
                            visible: !(root.stats.topArtists && root.stats.topArtists.length > 0)
                            text: "暂无歌手统计"
                            color: root.tc.textMuted
                            font.pixelSize: 12
                            Layout.topMargin: 24
                            Layout.alignment: Qt.AlignHCenter
                        }

                        Repeater {
                            model: root.stats.topArtists || []
                            delegate: ColumnLayout {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                spacing: 5

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        Layout.fillWidth: true
                                        text: (index + 1) + ". " + (modelData.name || "")
                                        color: root.tc.textTitle
                                        font.pixelSize: 12
                                        font.bold: index === 0
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        text: (modelData.count || 0) + " 次"
                                        color: root.tc.textMuted
                                        font.pixelSize: 11
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 5
                                    radius: 2.5
                                    color: root.tc.trackBg
                                    Rectangle {
                                        readonly property real maxC: (root.stats.topArtists && root.stats.topArtists.length > 0)
                                            ? Math.max(1, root.stats.topArtists[0].count || 1) : 1
                                        width: parent.width * Math.min(1, (modelData.count || 0) / maxC)
                                        height: parent.height
                                        radius: 2.5
                                        color: index === 0 ? "#ff2d55" : "#fb7185"
                                    }
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }
            }
        }
    }

    component MetricCard: Item {
        property string label: ""
        property string value: ""
        property string sub: ""
        Layout.preferredHeight: 94

        GlassSurface {
            anchors.fill: parent
            radius: 14
            variant: "card"
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 4
            Text { text: label; color: root.tc.textMuted; font.pixelSize: 11; font.bold: true }
            Text { Layout.fillWidth: true; text: value; color: root.tc.textTitle; font.pixelSize: 20; font.weight: Font.ExtraBold; elide: Text.ElideRight }
            Text { Layout.fillWidth: true; text: sub; color: root.tc.textSecondary; font.pixelSize: 10; elide: Text.ElideRight }
        }
    }

    component TabPill: Item {
        id: tp
        property string label: ""
        property bool active: false
        signal clicked()
        width: tpText.implicitWidth + 24
        height: 26

        GlassSurface {
            anchors.fill: parent
            radius: 13
            variant: tp.active ? "accent" : "pill"
            hovered: tpHit.containsMouse
            pressed: tpHit.pressed
            visible: tp.active || tpHit.containsMouse
        }

        Text {
            id: tpText
            anchors.centerIn: parent
            text: tp.label
            color: tp.active ? "#ffffff" : root.tc.textSecondary
            font.pixelSize: 11
            font.weight: Font.Medium
        }
        MouseArea { id: tpHit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tp.clicked() }
    }
}
