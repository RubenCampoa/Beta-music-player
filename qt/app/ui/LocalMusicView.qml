import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    readonly property var tc: bridge.themeColors
    readonly property color glassDivider: bridge.darkMode ? "#0dffffff" : "#0b000000"
    function duration(value) {
        var seconds = Math.floor(value || 0)
        return Math.floor(seconds / 60) + ":" + ((seconds % 60) < 10 ? "0" : "") + (seconds % 60)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 72
        spacing: 20

        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            ColumnLayout {
                Layout.preferredWidth: 310
                Layout.maximumWidth: 420
                spacing: 4
                Text { Layout.fillWidth: true; text: "本地音乐资料库"; color: root.tc.textTitle; font.pixelSize: 25; font.bold: true; elide: Text.ElideRight }
                Text { Layout.fillWidth: true; text: "共 " + bridge.localSongsModel.count + " 首歌曲 · 支持 ID3 标签、专辑封面和同名 LRC"; color: root.tc.textMuted; font.pixelSize: 11; elide: Text.ElideRight }
            }
            Item { Layout.fillWidth: true }
            RowLayout {
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                spacing: 10
                HeaderButton { text: "选择文件夹"; iconName: "folder-plus"; Layout.preferredWidth: 112; onClicked: bridge.import_local_folder() }
                HeaderButton { text: "导入本地音频"; iconName: "upload"; Layout.preferredWidth: 128; accent: true; onClicked: bridge.import_local_files() }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 132
            property bool hovered: dropMouse.containsMouse || fileDrop.containsDrag
            scale: dropMouse.pressed ? 0.996 : 1
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            GlassSurface {
                anchors.fill: parent
                radius: 16
                variant: "card"
                hovered: parent.hovered
                pressed: dropMouse.pressed
            }

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 6
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 42; height: 42; radius: 21; color: "#18ff2d55"
                    AppIcon { anchors.centerIn: parent; name: "upload"; color: "#ff2d55"; width: 20; height: 20 }
                }
                Text { text: "拖放音频文件或文件夹到此处直接导入"; color: root.tc.textTitle; font.pixelSize: 13; font.weight: Font.DemiBold; Layout.alignment: Qt.AlignHCenter }
                Text { text: "支持 MP3、FLAC、WAV、M4A、AAC、OGG、OPUS"; color: root.tc.textMuted; font.pixelSize: 11; Layout.alignment: Qt.AlignHCenter }
            }
            DropArea { id: fileDrop; anchors.fill: parent; onDropped: bridge.import_local_paths(drop.urls) }
            MouseArea { id: dropMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bridge.import_local_files() }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            GlassSurface { anchors.fill: parent; radius: 15; variant: "card" }
            ColumnLayout {
                anchors.fill: parent
                spacing: 0
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 42; color: "transparent"
                    Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 1; color: root.glassDivider }
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 18; anchors.rightMargin: 18; spacing: 0
                        Head { text: "#"; Layout.preferredWidth: 48; horizontalAlignment: Text.AlignHCenter }
                        Head { text: "标题"; Layout.fillWidth: true }
                        Head { text: "歌手"; Layout.preferredWidth: 150 }
                        Head { text: "专辑"; Layout.preferredWidth: 170 }
                        Head { text: "时长"; Layout.preferredWidth: 54; horizontalAlignment: Text.AlignRight }
                        Head { text: "操作"; Layout.preferredWidth: 60; horizontalAlignment: Text.AlignHCenter }
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    ListView {
                        id: list
                        anchors.fill: parent
                    clip: true
                    model: bridge.localSongsModel
                    reuseItems: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: AppScrollBar {}
                    SmoothWheel { flickable: list }
                    footer: Item { width: list.width; height: 106 }
                    delegate: Rectangle {
                        required property int index
                        required property string itemId
                        required property string name
                        required property string artist
                        required property string album
                        required property string cover
                        required property int duration
                        width: list.width
                        height: 62
                        color: rowMouse.containsMouse ? root.tc.rowHover : "transparent"
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: root.tc.divider }
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 18; anchors.rightMargin: 18; spacing: 0
                            Text { text: index + 1; color: root.tc.textMuted; font.pixelSize: 11; Layout.preferredWidth: 48; horizontalAlignment: Text.AlignHCenter }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 11
                                RoundedImage { width: 38; height: 38; source: cover; radius: 7; preferredSourceSize: 160 }
                                Text { Layout.fillWidth: true; text: name; color: root.tc.textTitle; font.pixelSize: 12; font.bold: true; elide: Text.ElideRight }
                            }
                            Text { text: artist; color: root.tc.textSecondary; font.pixelSize: 11; Layout.preferredWidth: 150; elide: Text.ElideRight }
                            Text { text: album; color: root.tc.textMuted; font.pixelSize: 11; Layout.preferredWidth: 170; elide: Text.ElideRight }
                            Text { text: root.duration(duration); color: root.tc.textMuted; font.pixelSize: 11; Layout.preferredWidth: 54; horizontalAlignment: Text.AlignRight }
                            Rectangle {
                                Layout.preferredWidth: 60; height: 30; color: "transparent"
                                AppIcon { anchors.centerIn: parent; name: "trash-2"; color: deleteMouse.containsMouse ? "#e11d48" : "#a1a8b4"; width: 15; height: 15 }
                                MouseArea { id: deleteMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bridge.remove_local_song(itemId) }
                            }
                        }
                        MouseArea { id: rowMouse; anchors.fill: parent; anchors.rightMargin: 60; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onDoubleClicked: bridge.play_local(index) }
                    }
                    Column {
                        anchors.centerIn: parent
                        visible: list.count === 0
                        spacing: 8
                        AppIcon { anchors.horizontalCenter: parent.horizontalCenter; name: "music"; color: "#c2c8d1"; width: 36; height: 36 }
                        Text { text: "暂无本地音乐，请选择、拖放文件或文件夹导入"; color: "#929aa7"; font.pixelSize: 12 }
                    }
                }

                Rectangle {
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    height: 18; z: 5; visible: list.contentY > 2
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: bridge.darkMode ? "#cc202024" : "#ddf0f0f4" }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }
            }
        }
    }
    }

    component Head: Text { color: "#929aa7"; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.0; elide: Text.ElideRight }
    component HeaderButton: Item {
        id: button
        property string text: ""
        property string iconName: ""
        property bool accent: false
        signal clicked()
        Layout.preferredHeight: 34
        scale: mouse.pressed ? 0.96 : 1.0
        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

        GlassSurface {
            anchors.fill: parent
            radius: 17
            variant: button.accent ? "accent" : "button"
            hovered: mouse.containsMouse
            pressed: mouse.pressed
        }
        RowLayout {
            anchors.centerIn: parent; spacing: 7
            AppIcon { name: button.iconName; color: button.accent ? "white" : root.tc.textTitle; Layout.preferredWidth: 14; Layout.preferredHeight: 14 }
            Text { text: button.text; color: button.accent ? "white" : root.tc.textTitle; font.pixelSize: 11; font.weight: Font.DemiBold }
        }
        MouseArea { id: mouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: button.clicked() }
    }
}
