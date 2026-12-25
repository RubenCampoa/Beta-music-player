// Cloudy 光学液态玻璃悬浮胶囊播放栏（真 Snell 透镜边缘折射 + 轻微色散 + 左上镜面高光）
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: bar
    property Item backdropSource: null
    readonly property var tc: bridge.themeColors
    property real uiScale: 1.0
    implicitHeight: 68
    height: implicitHeight

    signal requestFullLyrics()
    signal requestDesktopLyric()
    property var song: bridge.currentSong
    property int position: bridge.positionMs
    property int duration: bridge.durationMs

    readonly property color fgPrimary: bridge.darkMode ? "#f2f2f4" : "#161618"
    readonly property color fgSecondary: bridge.darkMode ? "#a4a4ac" : "#5a5a64"
    readonly property color fgMuted: bridge.darkMode ? "#82828a" : "#787882"
    readonly property color trackBase: bridge.darkMode ? "#30ffffff" : "#22000000"

    function fmt(ms) {
        var total = Math.max(0, Math.floor((ms || 0) / 1000))
        var minute = Math.floor(total / 60)
        var second = total % 60
        return (minute < 10 ? "0" + minute : minute) + ":" + (second < 10 ? "0" + second : second)
    }

    // 丝滑毛玻璃悬浮播放胶囊
    LiquidGlass {
        anchors.fill: parent
        backdropSource: bar.backdropSource
        targetX: bar.x
        targetY: bar.y
        radius: bar.height * 0.5
        dark: bridge.darkMode
        surface: false
        shadowEnabled: true
    }

    // 拦截点击防止穿透到玻璃下方滚动的列表行
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: function(wheel) { wheel.accepted = true }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 18
        anchors.rightMargin: 26
        spacing: 12

        // 左侧：封面 + 歌名歌手
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: bar.width * 0.25
            Layout.minimumWidth: 150
            spacing: 11

            Rectangle {
                id: coverThumb
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                radius: 22
                color: bar.song.cover ? "transparent" : (bridge.darkMode ? "#12ffffff" : "#10000000")
                border.color: bar.song.cover ? "transparent" : (bridge.darkMode ? "#12ffffff" : "#10000000")
                border.width: 1
                clip: true
                scale: coverHit.pressed ? 0.92 : (coverHit.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                RoundedImage {
                    anchors.fill: parent
                    source: bar.song.cover || ""
                    radius: 22
                    preferredSourceSize: 160
                    fallbackColor: "transparent"
                }
                AppIcon {
                    anchors.centerIn: parent
                    visible: !bar.song.cover
                    name: "music"
                    color: bar.fgMuted
                    width: 17
                    height: 17
                }
                // 悬停轻暗罩 + 展开全屏歌词提示图标
                Rectangle {
                    anchors.fill: parent
                    radius: 22
                    color: "#6a000000"
                    opacity: coverHit.containsMouse && bar.song.cover ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    AppIcon {
                        anchors.centerIn: parent
                        name: "maximize-2"
                        color: "#ffffff"
                        width: 15
                        height: 15
                        scale: coverHit.containsMouse ? 1.0 : 0.72
                        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                    }
                }
                MouseArea {
                    id: coverHit
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.requestFullLyrics()
                    ToolTip.visible: containsMouse && !!(bar.song.name)
                    ToolTip.text: "展开全屏歌词"
                    ToolTip.delay: 350
                }
            }

            ColumnLayout {
                id: songMetaCol
                Layout.fillWidth: true
                spacing: 2
                property string observedSongId: bar.song && bar.song.id ? String(bar.song.id) : ""
                onObservedSongIdChanged: {
                    if (observedSongId !== "")
                        songSwapAnim.restart()
                }
                transform: Translate { id: songMetaShift }
                ParallelAnimation {
                    id: songSwapAnim
                    NumberAnimation { target: songMetaCol; property: "opacity"; from: 0.30; to: 1.0; duration: 240; easing.type: Easing.OutCubic }
                    NumberAnimation { target: songMetaShift; property: "y"; from: 5; to: 0; duration: 240; easing.type: Easing.OutCubic }
                    SequentialAnimation {
                        NumberAnimation { target: coverThumb; property: "scale"; to: 0.88; duration: 90; easing.type: Easing.InCubic }
                        NumberAnimation { target: coverThumb; property: "scale"; to: 1.0; duration: 230; easing.type: Easing.OutBack }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: bar.song.name || "未在播放"
                    color: bar.fgPrimary
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    visible: !!(bar.song.artist)
                    text: bar.song.artist || ""
                    color: bar.fgSecondary
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
        }

        // 中央：播控 + 进度条
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: bar.width * 0.45
            Layout.minimumWidth: 260
            spacing: 4

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 22

                GlassIconBtn {
                    id: barLikeBtn
                    iconName: "heart"
                    size: 15
                    active: !!(bar.song.isLiked || (bar.song.id && bridge.isFavorite(bar.song.id)))
                    activeColor: "#fa2d48"
                    filledActive: true
                    tip: active ? "取消喜欢" : "喜欢"
                    onClicked: {
                        if (bar.song.id) {
                            bridge.toggle_like(bar.song.id)
                            barLikeBtn.pulse()
                        }
                    }
                }
                TransportBtn {
                    iconName: "apple-prev"
                    size: 18
                    tip: "上一首"
                    onClicked: bridge.prev()
                }
                TransportBtn {
                    iconName: bridge.isPlaying ? "apple-pause" : "apple-play"
                    size: 22
                    tip: bridge.isPlaying ? "暂停" : "播放"
                    onClicked: bridge.toggle_play()
                }
                TransportBtn {
                    iconName: "apple-next"
                    size: 18
                    tip: "下一首"
                    onClicked: bridge.next()
                }
                GlassIconBtn {
                    iconName: bridge.isShuffle ? "shuffle" : (bridge.repeatMode === "one" ? "repeat-1" : "repeat")
                    size: 14
                    active: bridge.isShuffle || bridge.repeatMode !== "off"
                    activeColor: "#fa2d48"
                    tip: bridge.isShuffle ? "随机播放（点击切换模式）"
                       : (bridge.repeatMode === "one" ? "单曲循环（点击切换模式）"
                       : (bridge.repeatMode === "all" ? "列表循环（点击切换模式）" : "顺序播放（点击切换模式）"))
                    onClicked: bridge.cycle_play_mode()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: bar.fmt(progressSlider.pressed ? progressSlider.value : bar.position)
                    color: bar.fgMuted
                    font.pixelSize: 10
                    font.family: "Consolas"
                }

                Slider {
                    id: progressSlider
                    Layout.fillWidth: true
                    Layout.preferredHeight: 16
                    from: 0
                    to: Math.max(1, bar.duration)
                    value: pressed ? value : bar.position
                    onMoved: bridge.seek(Math.round(value))

                    HoverHandler { id: progHover }

                    // 悬停预览时间浮标
                    Rectangle {
                        readonly property bool showPreview: bar.duration > 0 && (progHover.hovered || progressSlider.pressed)
                        readonly property real frac: progressSlider.pressed
                            ? progressSlider.visualPosition
                            : Math.max(0, Math.min(1, (progHover.point.position.x - progressSlider.leftPadding) / Math.max(1, progressSlider.availableWidth)))
                        x: Math.max(0, Math.min(progressSlider.width - width, progressSlider.leftPadding + frac * progressSlider.availableWidth - width / 2))
                        y: -26
                        width: 44
                        height: 20
                        radius: 10
                        color: bridge.darkMode ? "#ee242428" : "#eeffffff"
                        border.color: bridge.darkMode ? "#24ffffff" : "#18000000"
                        border.width: 1
                        opacity: showPreview ? 1.0 : 0.0
                        scale: showPreview ? 1.0 : 0.88
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: 130 } }
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Text {
                            anchors.centerIn: parent
                            text: bar.fmt(Math.round(parent.frac * bar.duration))
                            color: bar.fgPrimary
                            font.pixelSize: 10
                            font.family: "Consolas"
                            font.weight: Font.Medium
                        }
                    }

                    background: Rectangle {
                        x: progressSlider.leftPadding
                        y: progressSlider.topPadding + progressSlider.availableHeight / 2 - height / 2
                        width: progressSlider.availableWidth
                        height: progressSlider.hovered || progressSlider.pressed ? 4 : 3
                        radius: 2
                        color: bar.trackBase
                        Behavior on height { NumberAnimation { duration: 120 } }

                        Rectangle {
                            width: progressSlider.visualPosition * parent.width
                            height: parent.height
                            radius: 2
                            color: bar.fgPrimary
                        }
                    }
                    handle: Rectangle {
                        x: progressSlider.leftPadding + progressSlider.visualPosition * (progressSlider.availableWidth - width)
                        y: progressSlider.topPadding + progressSlider.availableHeight / 2 - height / 2
                        width: progressSlider.hovered || progressSlider.pressed ? 11 : 0
                        height: width
                        radius: width / 2
                        color: "#ffffff"
                        border.color: bridge.darkMode ? "#40000000" : "#30000000"
                        border.width: 1
                        Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                }

                Text {
                    text: bar.fmt(bar.duration)
                    color: bar.fgMuted
                    font.pixelSize: 10
                    font.family: "Consolas"
                }
            }
        }

        // 右侧：音效 + 桌面歌词 + 队列 + 音量
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: bar.width * 0.28
            Layout.minimumWidth: 214
            spacing: 6

            Item { Layout.fillWidth: true }

            GlassIconBtn {
                iconName: "headphones"
                active: bridge.audioEffectMode !== "stereo" || bridge.eqEnabled
                activeColor: "#fa2d48"
                tip: "音效与均衡器"
                onClicked: bridge.set_view_mode("settings")
            }
            GlassIconBtn {
                iconName: "monitor"
                active: bridge.desktopLyricActive
                activeColor: "#fa2d48"
                tip: "桌面歌词"
                onClicked: bar.requestDesktopLyric()
            }
            GlassIconBtn {
                iconName: "list-music"
                active: bridge.isQueueDrawerOpen
                activeColor: "#fa2d48"
                tip: "播放队列"
                onClicked: bridge.toggle_queue_drawer()
            }

            RowLayout {
                spacing: 4
                GlassIconBtn {
                    iconName: bridge.volume <= 0 ? "volume-x" : "volume-2"
                    size: 15
                    tip: "静音 / 取消静音"
                    onClicked: bridge.toggle_mute()
                }
                Slider {
                    id: volSlider
                    Layout.preferredWidth: 68
                    Layout.preferredHeight: 16
                    padding: 0
                    leftPadding: 4
                    rightPadding: 4
                    from: 0
                    to: 100
                    value: pressed ? value : bridge.volume
                    onMoved: bridge.set_volume(Math.round(value))

                    background: Rectangle {
                        x: volSlider.leftPadding
                        y: volSlider.topPadding + volSlider.availableHeight / 2 - height / 2
                        width: volSlider.availableWidth
                        height: 3
                        radius: 1.5
                        color: bar.trackBase
                        Rectangle {
                            width: volSlider.visualPosition * parent.width
                            height: parent.height
                            radius: 1.5
                            color: bar.fgPrimary
                        }
                    }
                    handle: Rectangle {
                        x: volSlider.leftPadding + volSlider.visualPosition * (volSlider.availableWidth - width)
                        y: volSlider.topPadding + volSlider.availableHeight / 2 - height / 2
                        width: volSlider.hovered || volSlider.pressed ? 10 : 0
                        height: width
                        radius: width / 2
                        color: "#ffffff"
                        border.color: "#30000000"
                        Behavior on width { NumberAnimation { duration: 120 } }
                    }
                }
            }
        }
    }

    component GlassIconBtn: Rectangle {
        id: btn
        property string iconName: ""
        property int size: 15
        property bool active: false
        property bool filledActive: false
        property color activeColor: "#ff2d55"
        property string tip: ""
        signal clicked()

        Layout.preferredWidth: 28
        Layout.preferredHeight: 28
        radius: 14
        color: btnMouse.containsMouse
               ? (bridge.darkMode ? "#1fffffff" : "#14000000")
               : "transparent"
        scale: btnMouse.pressed ? 0.86 : (btnMouse.containsMouse ? 1.06 : 1.0)
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

        function pulse() { iconPulseAnim.restart() }

        AppIcon {
            id: btnIcon
            anchors.centerIn: parent
            name: btn.iconName
            width: btn.size
            height: btn.size
            color: btn.active ? btn.activeColor : (btnMouse.containsMouse ? bar.fgPrimary : bar.fgSecondary)
            fillColor: (btn.active && btn.filledActive) ? btn.activeColor : "transparent"
            Behavior on color { ColorAnimation { duration: 140 } }
            SequentialAnimation {
                id: iconPulseAnim
                NumberAnimation { target: btnIcon; property: "scale"; to: 1.34; duration: 130; easing.type: Easing.OutCubic }
                NumberAnimation { target: btnIcon; property: "scale"; to: 1.0; duration: 220; easing.type: Easing.OutBack }
            }
        }

        MouseArea {
            id: btnMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
            ToolTip.visible: containsMouse && btn.tip !== ""
            ToolTip.text: btn.tip
            ToolTip.delay: 400
        }
    }

    // Apple Music 同款无边框实心播控按钮（双箭头上/下一曲、无白圈实心播放/暂停）
    component TransportBtn: Item {
        id: tBtn
        property string iconName: ""
        property int size: 20
        property string tip: ""
        signal clicked()

        Layout.preferredWidth: 32
        Layout.preferredHeight: 32
        scale: tMouse.pressed ? 0.86 : (tMouse.containsMouse ? 1.07 : 1.0)
        opacity: tMouse.pressed ? 0.72 : (tMouse.containsMouse ? 1.0 : 0.92)
        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 110 } }

        AppIcon {
            anchors.centerIn: parent
            name: tBtn.iconName
            width: tBtn.size
            height: tBtn.size
            color: bar.fgPrimary
            fillColor: bar.fgPrimary
        }

        MouseArea {
            id: tMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tBtn.clicked()
            ToolTip.visible: containsMouse && tBtn.tip !== ""
            ToolTip.text: tBtn.tip
            ToolTip.delay: 400
        }
    }
}
