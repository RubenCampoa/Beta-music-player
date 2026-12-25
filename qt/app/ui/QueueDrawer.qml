// Cloudy 风格悬浮磨砂玻璃播放队列抽屉（浅色/深色自适应）
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects

Item {
    id: root
    property Item backdropSource: null
    width: parent ? parent.width : 1240
    readonly property var tc: bridge.themeColors
    readonly property var queue: bridge.queueModel
    property var currentSong: bridge.currentSong
    readonly property color fgPrimary: bridge.darkMode ? "#f2f2f4" : "#161618"
    readonly property color fgMuted: bridge.darkMode ? "#8e8e96" : "#787882"

    function duration(seconds) {
        var value = Math.floor(seconds || 0)
        return Math.floor(value / 60) + ":" + ((value % 60) < 10 ? "0" : "") + (value % 60)
    }

    // 柔和遮罩
    Rectangle {
        anchors.fill: parent
        color: bridge.darkMode ? "#58000000" : "#340f172a"
        MouseArea { anchors.fill: parent; onClicked: bridge.toggle_queue_drawer() }
    }

    // 右侧悬浮光学液态玻璃抽屉
    Item {
        id: panel
        width: 376
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: 14

        LiquidGlass {
            anchors.fill: parent
            backdropSource: root.backdropSource
            targetX: panel.x
            targetY: panel.y
            radius: 20
            dark: bridge.darkMode
            surface: true
            shadowEnabled: true
        }

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // 顶栏
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 62

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 16
                    spacing: 10

                    AppIcon { name: "list-music"; color: "#ff2d55"; width: 18; height: 18 }

                    Text {
                        Layout.fillWidth: true
                        text: "播放队列 (" + root.queue.count + ")"
                        color: root.tc.textTitle
                        font.pixelSize: 15
                        font.weight: Font.Bold
                    }

                    Rectangle {
                        visible: root.queue.count > 0
                        Layout.preferredWidth: clearText.implicitWidth + 18
                        Layout.preferredHeight: 26
                        radius: 13
                        color: clearArea.containsMouse ? root.tc.chipHover : "transparent"
                        Text {
                            id: clearText
                            anchors.centerIn: parent
                            text: "清空"
                            color: clearArea.containsMouse ? "#ff2d55" : root.tc.textMuted
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        MouseArea {
                            id: clearArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: bridge.clear_queue()
                        }
                    }

                    Rectangle {
                        width: 28; height: 28; radius: 14
                        color: closeArea.containsMouse
                               ? (bridge.darkMode ? "#26ffffff" : "#180f172a")
                               : (bridge.darkMode ? "#12ffffff" : "#0a0f172a")
                        AppIcon { anchors.centerIn: parent; name: "x"; color: root.tc.textSecondary; width: 12; height: 12 }
                        MouseArea {
                            id: closeArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: bridge.toggle_queue_drawer()
                        }
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: bridge.darkMode ? "#16ffffff" : "#120f172a"
                }
            }

            ListView {
                id: queueList
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: 12
                spacing: 5
                clip: true
                model: root.queue
                reuseItems: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: AppScrollBar {}
                SmoothWheel { flickable: queueList }

                Connections {
                    target: bridge
                    function onQueueDrawerChanged(open) {
                        if (!open || !root.currentSong || !root.currentSong.id) return
                        Qt.callLater(function() {
                            for (var i = 0; i < root.queue.count; ++i) {
                                var it = root.queue.get(i)
                                if (it && it.id === root.currentSong.id) {
                                    queueList.positionViewAtIndex(i, ListView.Center)
                                    break
                                }
                            }
                        })
                    }
                }

                delegate: Rectangle {
                    id: row
                    required property int index
                    required property var item
                    property bool current: !!(root.currentSong && root.currentSong.id && root.currentSong.id === item.id)
                    width: queueList.width
                    height: 58
                    radius: 12
                    color: current
                           ? "#1efa2d48"
                           : (hover.containsMouse ? (bridge.darkMode ? "#16ffffff" : "#120f172a") : "transparent")
                    border.color: current ? "#44fa2d48" : "transparent"
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 130 } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: 40
                            Layout.preferredHeight: 40
                            radius: 8
                            color: root.tc.inset
                            antialiasing: true
                            RoundedImage { anchors.fill: parent; source: item.cover || ""; radius: 8; preferredSourceSize: 160 }
                            Rectangle { anchors.fill: parent; radius: 8; antialiasing: true; visible: row.current; color: "#66000000" }
                            NowPlayingBars {
                                anchors.centerIn: parent
                                visible: row.current
                                playing: bridge.isPlaying
                                color: "#ffffff"
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                text: item.name || "未知曲目"
                                color: row.current ? "#ff2d55" : root.tc.textTitle
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                text: item.artist || "未知歌手"
                                color: root.tc.textMuted
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }

                        Text {
                            text: root.duration(item.duration)
                            color: root.tc.textMuted
                            font.pixelSize: 10
                            font.family: "Consolas"
                        }

                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            radius: 13
                            color: removeArea.containsMouse ? "#1aff2d55" : "transparent"
                            opacity: hover.containsMouse || removeArea.containsMouse ? 1.0 : 0.45
                            AppIcon {
                                anchors.centerIn: parent
                                name: "x"
                                color: removeArea.containsMouse ? "#ff2d55" : root.tc.textMuted
                                width: 11
                                height: 11
                            }
                            MouseArea {
                                id: removeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: bridge.remove_queue_index(row.index)
                            }
                        }
                    }

                    MouseArea {
                        id: hover
                        anchors.fill: parent
                        anchors.rightMargin: 32
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        z: -1
                        onClicked: bridge.play_queue_index(row.index)
                    }
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    visible: queueList.count === 0
                    spacing: 8
                    AppIcon { Layout.alignment: Qt.AlignHCenter; name: "list-music"; color: root.tc.textMuted; width: 30; height: 30 }
                    Text { text: "队列暂无歌曲"; color: root.tc.textMuted; font.pixelSize: 12; font.weight: Font.Medium; Layout.alignment: Qt.AlignHCenter }
                }
            }
        }
    }
}
