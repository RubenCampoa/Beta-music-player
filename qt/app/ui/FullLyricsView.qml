import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects

Item {
    id: root
    property Item backdropSource: null
    property var song: bridge.currentSong
    readonly property var lyricLines: bridge.lyricsModel
    property var preferences: bridge.settings
    property bool pureMode: false
    readonly property real modeProgress: pureMode ? 1 : 0
    property bool fullscreenToolbarVisible: false
    readonly property bool showToolbar: !bridge.windowFullscreen || fullscreenToolbarVisible || topZoneHover.hovered
    property bool shareModalOpen: false
    property string shareCardStyle: "frosted"
    property var selectedShareIndices: ({})
    property int selectedShareCount: 0

    function openShareModal() {
        var sel = {}
        var total = root.lyricLines ? root.lyricLines.count : 0
        if (total > 0) {
            var cur = Math.max(0, Math.min(total - 1, bridge.activeIndex >= 0 ? bridge.activeIndex : 0))
            var start = Math.max(0, cur - 1)
            var end = Math.min(total - 1, start + 3)
            for (var i = start; i <= end; ++i) sel[i] = true
        }
        selectedShareIndices = sel
        selectedShareCount = Object.keys(sel).length
        shareModalOpen = true
        Qt.callLater(function() {
            if (shareLyricList && total > 0) {
                var focusIdx = Math.max(0, Math.min(total - 1, bridge.activeIndex >= 0 ? bridge.activeIndex : 0))
                shareLyricList.positionViewAtIndex(focusIdx, ListView.Center)
            }
        })
    }

    function clearShareSelection() {
        selectedShareIndices = ({})
        selectedShareCount = 0
    }

    function toggleShareLine(idx) {
        var next = Object.assign({}, selectedShareIndices)
        if (next[idx]) {
            delete next[idx]
        } else {
            if (Object.keys(next).length >= 8) {
                bridge.show_toast("单张歌词卡片最多选择 8 句歌词")
                return
            }
            next[idx] = true
        }
        selectedShareIndices = next
        selectedShareCount = Object.keys(next).length
    }

    function collectSelectedShareLines() {
        var out = []
        var total = root.lyricLines ? root.lyricLines.count : 0
        for (var i = 0; i < total; ++i) {
            if (!selectedShareIndices[i]) continue
            var item = root.lyricLines.get(i)
            if (item && item.text) {
                out.push({ text: item.text, translation: item.translation || "" })
            }
        }
        return out
    }

    Connections {
        target: bridge
        function onWindowFullscreenChanged(isFullscreen) {
            if (isFullscreen) {
                // 进入全屏覆盖后短暂展示 900ms，若光标已移开顶部区域则自动柔和收起
                root.fullscreenToolbarVisible = true
                toolbarAutoHideTimer.interval = 900
                toolbarAutoHideTimer.restart()
            } else {
                toolbarAutoHideTimer.stop()
                root.fullscreenToolbarVisible = false
            }
        }
    }

    Timer {
        id: toolbarAutoHideTimer
        interval: 380
        repeat: false
        onTriggered: {
            if (bridge.windowFullscreen && !topZoneHover.hovered)
                root.fullscreenToolbarVisible = false
        }
    }

    function fmt(ms) {
        var total = Math.max(0, Math.floor((ms || 0) / 1000))
        return Math.floor(total / 60) + ":" + ((total % 60) < 10 ? "0" : "") + (total % 60)
    }

    function lyricOffset() { return bridge.lyricOffset }

    function closeLyrics() { bridge.toggle_full_lyrics() }

    // 顶部感应区：使用 HoverHandler 不拦截任何子按钮点击，光标移入顶部 96px 即平滑显现工具栏
    Item {
        id: topHotZone
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 96
        z: 10

        HoverHandler {
            id: topZoneHover
            onHoveredChanged: {
                if (!bridge.windowFullscreen) return
                if (hovered) {
                    toolbarAutoHideTimer.stop()
                    root.fullscreenToolbarVisible = true
                } else {
                    toolbarAutoHideTimer.interval = 380
                    toolbarAutoHideTimer.restart()
                }
            }
        }
    }

    MouseArea {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 72
        acceptedButtons: Qt.LeftButton
        onPressed: bridge.window_start_drag()
        onDoubleClicked: bridge.window_toggle_fullscreen()
    }

    Item {
        id: toolbar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        // 原版 full-lyrics shell 为 p-6，toolbar 额外 px-2：合计 32px。
        anchors.leftMargin: 32
        anchors.rightMargin: 32
        anchors.topMargin: 20
        height: 58
        z: 5
        opacity: root.showToolbar ? 1.0 : 0.0
        enabled: opacity > 0.05
        transform: Translate {
            y: root.showToolbar ? 0 : -14
            Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        }
        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

        GlassButton {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            iconName: "chevron-down"
            tip: "收起全屏歌词"
            onClicked: root.closeLyrics()
        }

        Rectangle {
            id: pullHandle
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 15
            width: 80
            height: 28
            radius: 14
            color: handleMouse.containsMouse ? "#14ffffff" : "transparent"

            Rectangle {
                anchors.centerIn: parent
                width: 80
                height: 8
                radius: 4
                color: handleMouse.containsMouse ? "#99ffffff" : "#4dffffff"
                Behavior on color { ColorAnimation { duration: 160 } }
            }
            MouseArea {
                id: handleMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.closeLyrics()
                ToolTip.visible: containsMouse
                ToolTip.text: "收起歌词"
            }
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            ToolbarPill {
                pillWidth: 96
                iconName: "share"
                label: "歌词卡片"
                iconColor: "#fb7185"
                active: root.shareModalOpen
                tip: "选取歌词生成分享卡片"
                onClicked: root.openShareModal()
            }
            ModeSwitchPill {
                progress: root.modeProgress
                pureMode: root.pureMode
                onClicked: root.pureMode = !root.pureMode
            }
            ToolbarPill {
                pillWidth: bridge.windowFullscreen ? 116 : 101
                iconName: bridge.windowFullscreen ? "minimize-2" : "maximize"
                label: bridge.windowFullscreen ? "取消全屏覆盖" : "全屏覆盖"
                iconColor: "#34d399"
                active: bridge.windowFullscreen
                tip: bridge.windowFullscreen ? "退出全屏" : "全屏"
                onClicked: bridge.window_toggle_fullscreen()
            }
            ToolbarPill {
                pillWidth: 76
                iconName: "x"
                label: "关闭"
                tip: "关闭歌词"
                onClicked: root.closeLyrics()
            }
        }
    }

    Item {
        id: contentFrame
        anchors.top: toolbar.bottom
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: 0
        anchors.bottomMargin: 8
        readonly property real dualFrameWidth: Math.min(parent.width - 64, 1440)
        readonly property real pureFrameWidth: Math.min(parent.width - 48, 960)
        readonly property real dualGap: Math.max(32, Math.min(80, (dualFrameWidth - 600) * 0.08))
        readonly property real dualPaneWidth: Math.max(0, (dualFrameWidth - dualGap) / 2)
        width: dualFrameWidth + (pureFrameWidth - dualFrameWidth) * root.modeProgress

        Item {
            anchors.fill: parent

            Item {
                id: leftPane
                x: -28 * root.modeProgress
                y: 0
                width: contentFrame.dualPaneWidth
                height: parent.height
                opacity: 1 - root.modeProgress
                scale: 1 - 0.045 * root.modeProgress
                transformOrigin: Item.Right
                visible: opacity > 0.001
                enabled: root.modeProgress < 0.5

                ColumnLayout {
                    id: leftColumn
                    anchors.centerIn: parent
                    width: Math.min(leftPane.width - 32, 400)
                    spacing: 0

                    readonly property real availableH: leftPane.height
                    readonly property real dynamicCoverSize: Math.max(140, Math.min(width, availableH - 270, 360))

                    // 1. 唱片封面（大圆角、细腻微光边框与柔和弥散阴影）
                    Item {
                        id: coverStage
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: Math.round(leftColumn.dynamicCoverSize)
                        Layout.preferredHeight: Math.round(leftColumn.dynamicCoverSize)
                        Layout.minimumWidth: Math.round(leftColumn.dynamicCoverSize)
                        Layout.maximumWidth: Math.round(leftColumn.dynamicCoverSize)
                        Layout.minimumHeight: Math.round(leftColumn.dynamicCoverSize)
                        Layout.maximumHeight: Math.round(leftColumn.dynamicCoverSize)
                        Layout.fillWidth: false
                        Layout.fillHeight: false
                        width: Math.round(leftColumn.dynamicCoverSize)
                        height: Math.round(leftColumn.dynamicCoverSize)

                        RoundedImage {
                            id: artwork
                            anchors.fill: parent
                            source: root.song.cover || ""
                            radius: 18
                            preferredSourceSize: 640
                            cacheEnabled: true
                            fallbackColor: "#1affffff"
                            shadowEnabled: true
                            shadowColor: "#80000000"
                            shadowBlur: 0.78
                            shadowVerticalOffset: 12
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 18
                            color: "transparent"
                            border.width: 1
                            border.color: "#28ffffff"
                        }
                        AppIcon {
                            anchors.centerIn: parent
                            visible: !root.song.cover
                            name: "music"
                            color: "#66ffffff"
                            width: 48
                            height: 48
                        }
                    }

                    // 2. 歌曲标题、歌手与右侧圆形毛玻璃收藏按钮
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Math.max(6, Math.min(14, (leftColumn.availableH - 480) * 0.1))
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                text: root.song.name || "未在播放"
                                color: "#ffffff"
                                font.pixelSize: leftColumn.availableH < 560 ? 18 : 22
                                font.weight: Font.ExtraBold
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                text: root.song.artist || "未知歌手"
                                color: "#b8c2cc"
                                font.pixelSize: leftColumn.availableH < 560 ? 12 : 14
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            id: likeButton
                            width: 38
                            height: 38
                            radius: 19
                            color: heartMouse.containsMouse ? "#40ffffff" : "#24ffffff"
                            border.width: 1
                            border.color: "#30ffffff"
                            scale: heartMouse.pressed ? 0.92 : 1
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                            AppIcon {
                                anchors.centerIn: parent
                                name: "heart"
                                color: (root.song.isLiked || (root.song.id && bridge.isFavorite(root.song.id))) ? "#fb4b72" : "white"
                                fillColor: (root.song.isLiked || (root.song.id && bridge.isFavorite(root.song.id))) ? "#fb4b72" : "none"
                                width: 18
                                height: 18
                                strokeWidth: 2
                            }
                            MouseArea {
                                id: heartMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (root.song.id) bridge.toggle_like(root.song.id)
                            }
                        }
                    }

                    // 3. 进度条（带发光圆点滑块）
                    Item {
                        id: progressTrackContainer
                        Layout.fillWidth: true
                        Layout.preferredHeight: 16
                        Layout.topMargin: Math.max(6, Math.min(12, (leftColumn.availableH - 480) * 0.1))

                        Rectangle {
                            id: progressTrack
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 4
                            radius: 2
                            color: "#33ffffff"
                            property real scrubFraction: -1
                            readonly property real displayFraction: bridge.durationMs > 0 ? (scrubFraction >= 0 ? scrubFraction : Math.min(1, bridge.positionMs / bridge.durationMs)) : 0

                            Rectangle {
                                height: parent.height
                                radius: 2
                                color: "#ffffff"
                                width: parent.width * progressTrack.displayFraction
                            }

                            Rectangle {
                                id: progressThumb
                                width: 10
                                height: 10
                                radius: 5
                                color: "#ffffff"
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width, parent.width * progressTrack.displayFraction - width / 2))
                                layer.enabled: true
                                layer.effect: MultiEffect {
                                    shadowEnabled: true
                                    shadowColor: "#60000000"
                                    shadowBlur: 0.40
                                    blurMax: 8
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onPressed: progressTrack.scrubFraction = Math.max(0, Math.min(1, mouseX / width))
                            onPositionChanged: if (pressed) progressTrack.scrubFraction = Math.max(0, Math.min(1, mouseX / width))
                            onReleased: {
                                if (bridge.durationMs > 0 && progressTrack.scrubFraction >= 0)
                                    bridge.seek(Math.round(progressTrack.scrubFraction * bridge.durationMs))
                                progressTrack.scrubFraction = -1
                            }
                            onCanceled: progressTrack.scrubFraction = -1
                        }
                    }

                    // 4. 时间指示
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        Text {
                            text: root.fmt(bridge.positionMs)
                            color: "#8a96a3"
                            font.pixelSize: 10
                            font.family: "Consolas"
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: root.fmt(bridge.durationMs)
                            color: "#8a96a3"
                            font.pixelSize: 10
                            font.family: "Consolas"
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: Math.max(8, Math.min(20, (leftColumn.availableH - 480) * 0.15))
                        spacing: 20
                        ControlIcon {
                            iconName: bridge.isShuffle ? "shuffle" : (bridge.repeatMode === "one" ? "repeat-1" : "repeat")
                            active: bridge.isShuffle || bridge.repeatMode !== "off"
                            onClicked: bridge.cycle_play_mode()
                        }
                        ControlIcon { iconName: "skip-back"; iconSize: 20; fill: "#f3f4f6"; onClicked: bridge.prev() }
                        Rectangle {
                            width: 44; height: 44; radius: 22
                            color: playMouse.containsMouse ? "#e8e9ec" : "white"
                            scale: playMouse.pressed ? 0.92 : playMouse.containsMouse ? 1.05 : 1
                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                            AppIcon { anchors.centerIn: parent; name: bridge.isPlaying ? "pause" : "play"; color: "#111827"; fillColor: "#111827"; width: 18; height: 18 }
                            MouseArea { id: playMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bridge.toggle_play() }
                        }
                        ControlIcon { iconName: "skip-forward"; iconSize: 20; fill: "#f3f4f6"; onClicked: bridge.next() }
                        ControlIcon { iconName: "list-music"; active: bridge.isQueueDrawerOpen; onClicked: bridge.toggle_queue_drawer() }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Math.max(4, Math.min(10, (leftColumn.availableH - 480) * 0.08))
                        spacing: 10
                        AppIcon {
                            Layout.preferredWidth: 14
                            Layout.preferredHeight: 14
                            name: bridge.muted || bridge.volume === 0 ? "volume-x" : "volume-2"
                            color: "#ffffff"
                            opacity: 0.60
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: bridge.toggle_mute() }
                        }
                        Rectangle {
                            id: lyricVolumeTrack
                            Layout.fillWidth: true
                            Layout.preferredHeight: 5
                            radius: 3; color: "#38ffffff"
                            Rectangle { width: parent.width * (bridge.muted ? 0 : bridge.volume) / 100; height: parent.height; radius: 3; color: "white" }
                            Rectangle {
                                width: 12; height: 12; radius: 6
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width, parent.width * (bridge.muted ? 0 : bridge.volume) / 100 - width / 2))
                                color: "white"
                            }
                            MouseArea {
                                anchors.fill: parent
                                onPressed: update(mouseX)
                                onPositionChanged: if (pressed) update(mouseX)
                                function update(value) { bridge.set_volume(Math.round(Math.max(0, Math.min(1, value / width)) * 100)) }
                            }
                        }
                        AppIcon {
                            Layout.preferredWidth: 14
                            Layout.preferredHeight: 14
                            name: "volume-2"
                            color: "#ffffff"
                            opacity: 0.40
                        }
                    }

                    // 歌词快慢偏移校准（支持 ±60s 大延迟，按钮步进 + ±10s 滑块 + 右键任意歌词句一键对齐）
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Math.max(4, Math.min(8, (leftColumn.availableH - 480) * 0.08))
                        spacing: 5

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            AppIcon {
                                Layout.preferredWidth: 13
                                Layout.preferredHeight: 13
                                name: "clock"
                                color: "#ffffff"
                                opacity: 0.65
                            }
                            Text {
                                text: "歌词校准"
                                color: "#d7dbe2"
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }

                            Repeater {
                                model: [
                                    { label: "-5s", delta: -5000 },
                                    { label: "-0.5s", delta: -500 },
                                    { label: "+0.5s", delta: 500 },
                                    { label: "+5s", delta: 5000 }
                                ]
                                delegate: Rectangle {
                                    Layout.preferredWidth: nudgeText.implicitWidth + 10
                                    Layout.preferredHeight: 20
                                    radius: 6
                                    color: nudgeMa.containsMouse ? "#32ffffff" : "#18ffffff"
                                    border.width: 1
                                    border.color: "#22ffffff"
                                    Text {
                                        id: nudgeText
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: "#e5e7eb"
                                        font.pixelSize: 10
                                        font.family: "Consolas"
                                    }
                                    MouseArea {
                                        id: nudgeMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: bridge.nudge_lyric_offset(modelData.delta)
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                Layout.preferredWidth: Math.max(52, offsetBadgeText.implicitWidth + 12)
                                Layout.preferredHeight: 20
                                radius: 10
                                color: bridge.lyricOffset !== 0 ? "#33fb7185" : "#18ffffff"
                                border.width: 1
                                border.color: bridge.lyricOffset !== 0 ? "#55fb7185" : "#20ffffff"

                                Text {
                                    id: offsetBadgeText
                                    anchors.centerIn: parent
                                    text: {
                                        var v = bridge.lyricOffset
                                        var sign = v > 0 ? "+" : ""
                                        if (Math.abs(v) >= 1000) return sign + (v / 1000).toFixed(1) + "s"
                                        return sign + v + "ms"
                                    }
                                    color: bridge.lyricOffset !== 0 ? "#fb7185" : "#d1d5db"
                                    font.pixelSize: 10
                                    font.family: "Consolas"
                                    font.bold: bridge.lyricOffset !== 0
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: bridge.set_lyric_offset(0)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                id: offsetTrack
                                Layout.fillWidth: true
                                Layout.preferredHeight: 5
                                radius: 3
                                color: "#38ffffff"

                                // 中间 0ms 基准线
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 1.5; height: 7
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: "#60ffffff"
                                }

                                Rectangle {
                                    id: offsetThumb
                                    width: 11; height: 11; radius: 5.5
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: bridge.lyricOffset !== 0 ? "#fb7185" : "#ffffff"
                                    x: Math.max(0, Math.min(parent.width - width, (bridge.lyricOffset + 10000) / 20000 * (parent.width - width)))
                                    layer.enabled: true
                                    layer.effect: MultiEffect {
                                        shadowEnabled: true
                                        shadowColor: "#60000000"
                                        shadowBlur: 0.35
                                        blurMax: 6
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onDoubleClicked: bridge.set_lyric_offset(0)
                                    onPressed: update(mouseX)
                                    onPositionChanged: if (pressed) update(mouseX)
                                    function update(xValue) {
                                        var ratio = Math.max(0, Math.min(1, xValue / width))
                                        bridge.set_lyric_offset(Math.round(((ratio - 0.5) * 20000) / 50) * 50)
                                    }
                                }
                            }
                            Text {
                                text: "右键歌词一键对齐"
                                color: "#68aeb4c0"
                                font.pixelSize: 10
                            }
                        }
                    }

                    // 逐字歌词开关
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Math.max(4, Math.min(8, (leftColumn.availableH - 480) * 0.08))
                        spacing: 8
                        AppIcon { Layout.preferredWidth: 13; Layout.preferredHeight: 13; name: "sparkles"; color: "#ffffff"; opacity: 0.60 }
                        Text { text: "逐字歌词"; color: "#d7dbe2"; font.pixelSize: 11 }
                        Text { Layout.fillWidth: true; text: "仅支持逐字数据的歌曲生效"; color: "#5faeb4c0"; font.pixelSize: 9; elide: Text.ElideRight }
                        Rectangle {
                            id: karaokeToggle
                            Layout.preferredWidth: 32; Layout.preferredHeight: 18; radius: 9
                            color: (root.preferences.enableKaraoke !== false) ? "#e8ffffff" : "#33ffffff"
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 14; height: 14; radius: 7
                                x: (root.preferences.enableKaraoke !== false) ? parent.width - width - 2 : 2
                                color: (root.preferences.enableKaraoke !== false) ? "#111827" : "#e8ffffff"
                                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: bridge.set_setting("enableKaraoke", !(root.preferences.enableKaraoke !== false))
                            }
                        }
                    }
                }
            }

            LyricsView {
                id: lyricView
                readonly property real dualX: contentFrame.dualPaneWidth + contentFrame.dualGap
                readonly property real pureX: 48
                readonly property real dualWidth: contentFrame.dualPaneWidth
                readonly property real pureWidth: Math.max(0, contentFrame.pureFrameWidth - 96)
                x: dualX + (pureX - dualX) * root.modeProgress
                y: 0
                width: dualWidth + (pureWidth - dualWidth) * root.modeProgress
                height: parent.height
                activeView: bridge.fullLyrics
                lyricLines: root.lyricLines
                activeIndex: bridge.activeIndex
                pureMode: root.pureMode
                modeProgress: root.modeProgress
                lyricGlow: root.preferences.lyricGlow !== false
                lyricBlur: root.preferences.lyricBlur !== false
                lyricZoom: root.preferences.lyricZoom !== false
                lyricFade: root.preferences.lyricFade !== false
                lyricStagger: root.preferences.lyricStagger !== false
                lyricAnimation: root.preferences.lyricAnimation !== false
                enableKaraoke: root.preferences.enableKaraoke !== false
                karaokeAnimation: root.preferences.karaokeAnimation === "float" ? "float" : "slide"
                lyricOffsetMs: bridge.lyricOffset
                fontSize: root.preferences.lyricFontSize === "large" ? "large" : "normal"
            }
        }
    }

    ParallelAnimation {
        id: coverEntrance
        NumberAnimation { target: artwork; property: "scale"; from: 0.92; to: 1; duration: 800; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1] }
        NumberAnimation { target: artwork; property: "opacity"; from: 0; to: 1; duration: 650; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1] }
    }

    Connections {
        target: bridge
        function onFullLyricsChanged(open) {
            // 打开全屏歌词时瞬时重排一次：隐藏期间跳过的逐字/换行高度变化
            // 会在这一帧全部校正，避免出现歌词挤在一起的陈旧布局。
            if (open) {
                lyricView.refreshLayout()
                if (root.preferences.artworkAnimation !== false)
                    coverEntrance.restart()
            }
        }
    }

    component GlassButton: Rectangle {
        id: glass
        property string iconName: "x"
        property string tip: ""
        property color foreground: "#f4f5f7"
        property string fill: "none"
        property int buttonSize: 44
        signal clicked()
        width: buttonSize
        height: buttonSize
        radius: buttonSize / 2
        color: glassMouse.containsMouse ? "#40ffffff" : "#1affffff"
        border.color: "#1fffffff"
        scale: glassMouse.pressed ? 0.92 : 1
        Behavior on color { ColorAnimation { duration: 160 } }
        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        AppIcon { anchors.centerIn: parent; name: glass.iconName; color: glass.foreground; fillColor: glass.fill; width: 24; height: 24; strokeWidth: 2 }
        MouseArea {
            id: glassMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: glass.clicked()
            ToolTip.visible: containsMouse
            ToolTip.text: glass.tip
            ToolTip.delay: 350
        }
    }

    component ToolbarPill: Rectangle {
        id: pill
        property string iconName: "x"
        property string label: ""
        property string tip: ""
        property color iconColor: "#aeb5c2"
        property int pillWidth: 90
        property bool active: false
        signal clicked()
        width: pillWidth; height: 34; radius: 17
        color: active ? "#e11d48" : pillMouse.containsMouse ? "#34ffffff" : "#1affffff"
        border.color: active ? "#e11d48" : "#24ffffff"
        scale: pillMouse.pressed ? 0.95 : pillMouse.containsMouse ? 1.035 : 1
        Behavior on color { ColorAnimation { duration: 160 } }
        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }
        RowLayout {
            anchors.centerIn: parent; spacing: 6
            AppIcon { name: pill.iconName; color: pill.active ? "white" : pill.iconColor; width: 16; height: 16; strokeWidth: 2 }
            Text { text: pill.label; color: "#e9ebf0"; font.pixelSize: 12; font.bold: true }
        }
        MouseArea {
            id: pillMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: pill.clicked(); ToolTip.visible: containsMouse; ToolTip.text: pill.tip; ToolTip.delay: 350
        }
    }

    component ModeSwitchPill: Rectangle {
        id: modePill
        property real progress: 0
        property bool pureMode: false
        signal clicked()
        width: 112
        height: 34
        radius: 17
        color: modeMouse.containsMouse ? "#36ffffff" : "#1cffffff"
        border.width: 1
        border.color: modePill.pureMode ? "#48f472b6" : "#3a22d3ee"
        scale: modeMouse.pressed ? 0.95 : modeMouse.containsMouse ? 1.025 : 1

        Behavior on color { ColorAnimation { duration: 170 } }
        Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutBack } }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: 16
            color: "transparent"
            border.width: 1
            border.color: modePill.pureMode ? "#16f472b6" : "#1422d3ee"
            opacity: 0.45 + 0.35 * Math.sin(modePill.progress * Math.PI)
        }

        Row {
            spacing: 6
            x: (parent.width - implicitWidth) / 2 + 7 * modePill.progress
            anchors.verticalCenter: parent.verticalCenter
            opacity: 1 - modePill.progress
            scale: 1 - 0.06 * modePill.progress
            AppIcon {
                name: "align-left"
                color: "#22d3ee"
                width: 16; height: 16; strokeWidth: 2
                rotation: -12 * modePill.progress
            }
            Text { text: "纯歌词全屏"; color: "#eef1f5"; font.pixelSize: 12; font.bold: true }
        }

        Row {
            spacing: 6
            x: (parent.width - implicitWidth) / 2 - 7 * (1 - modePill.progress)
            anchors.verticalCenter: parent.verticalCenter
            opacity: modePill.progress
            scale: 0.94 + 0.06 * modePill.progress
            AppIcon {
                name: "columns"
                color: "#f472b6"
                width: 16; height: 16; strokeWidth: 2
                rotation: 12 * (1 - modePill.progress)
            }
            Text { text: "双栏模式"; color: "#eef1f5"; font.pixelSize: 12; font.bold: true }
        }

        MouseArea {
            id: modeMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: modePill.clicked()
            ToolTip.visible: containsMouse
            ToolTip.text: modePill.pureMode ? "切换到双栏模式" : "切换到纯歌词模式"
            ToolTip.delay: 350
        }
    }

    component ControlIcon: Item {
        id: control
        property string iconName
        property string fill: "none"
        property bool active: false
        property int iconSize: 18
        signal clicked()
        width: 34; height: 34
        scale: controlMouse.pressed ? 0.88 : controlMouse.containsMouse ? 1.08 : 1
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
        AppIcon { anchors.centerIn: parent; name: control.iconName; color: control.active ? "#fb7185" : "#e3e6ec"; fillColor: control.fill; width: control.iconSize; height: control.iconSize }
        MouseArea { id: controlMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: control.clicked() }
    }

    // ============ 歌词分享卡片浮层（通透毛玻璃视觉体系，零矩形硬裁边） ============
    Rectangle {
        id: shareBackdrop
        anchors.fill: parent
        z: 80
        visible: root.shareModalOpen || opacity > 0.01
        enabled: root.shareModalOpen
        opacity: root.shareModalOpen ? 1.0 : 0.0
        color: "#4406080f"
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        MouseArea {
            anchors.fill: parent
            onClicked: root.shareModalOpen = false
        }

        Item {
            id: shareDialog
            readonly property color fgTitle: "#f8fafc"
            readonly property color fgBody: "#d8dce6"
            readonly property color fgMuted: "#a4acb9"
            readonly property color hairline: "#20ffffff"

            anchors.centerIn: parent
            width: Math.min(parent.width - 72, 760)
            height: Math.min(parent.height - 64, 548)
            scale: root.shareModalOpen ? 1.0 : 0.95
            transform: Translate {
                y: root.shareModalOpen ? 0 : 12
                Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutQuint } }
            }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutQuint } }

            // 真通透毛玻璃主面板（直接实时模糊后方全屏流体背景 + 解析 SDF 抗锯齿圆角，绝无隐形矩形边）
            LiquidGlass {
                anchors.fill: parent
                backdropSource: root.backdropSource
                targetX: shareDialog.x
                targetY: shareDialog.y
                radius: 22
                dark: true
                surface: true
                customTintAlpha: 0.34
                shadowEnabled: false
            }

            // 极薄白色玻璃通透柔光叠加（让毛玻璃更显晶莹通透）
            Rectangle {
                anchors.fill: parent
                radius: 22
                color: "#16ffffff"
                border.color: "#2cffffff"
                border.width: 1
            }

            MouseArea { anchors.fill: parent }

            // 顶部标题栏（56px）
            Item {
                id: shareHeader
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 56

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 22
                    anchors.rightMargin: 18
                    spacing: 10

                    AppIcon { name: "share"; color: "#fa2d48"; width: 16; height: 16 }
                    Text {
                        text: "分享歌词卡片"
                        color: shareDialog.fgTitle
                        font.pixelSize: 15
                        font.weight: Font.Bold
                    }

                    Rectangle {
                        Layout.preferredHeight: 22
                        Layout.preferredWidth: countBadgeText.implicitWidth + 16
                        radius: 11
                        color: root.selectedShareCount > 0 ? "#28fa2d48" : "#1affffff"
                        Text {
                            id: countBadgeText
                            anchors.centerIn: parent
                            text: "已选 " + root.selectedShareCount + " / 8 句"
                            color: root.selectedShareCount > 0 ? "#ff6b81" : shareDialog.fgMuted
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: "重选当前"
                        color: resetSelHit.containsMouse ? "#ffffff" : shareDialog.fgMuted
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        Behavior on color { ColorAnimation { duration: 120 } }
                        MouseArea {
                            id: resetSelHit
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openShareModal()
                        }
                    }

                    Text {
                        visible: root.selectedShareCount > 0
                        text: "·"
                        color: shareDialog.fgMuted
                        opacity: 0.45
                        font.pixelSize: 11
                    }

                    Text {
                        visible: root.selectedShareCount > 0
                        text: "清空"
                        color: clearSelHit.containsMouse ? "#ff6b81" : shareDialog.fgMuted
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        Behavior on color { ColorAnimation { duration: 120 } }
                        MouseArea {
                            id: clearSelHit
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.clearShareSelection()
                        }
                    }

                    Item { Layout.preferredWidth: 6 }

                    Rectangle {
                        width: 28; height: 28; radius: 14
                        color: closeShareHit.containsMouse ? "#30ffffff" : "#18ffffff"
                        scale: closeShareHit.pressed ? 0.90 : 1.0
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 100 } }
                        AppIcon { anchors.centerIn: parent; name: "x"; color: "#f2f4f8"; width: 13; height: 13 }
                        MouseArea { id: closeShareHit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.shareModalOpen = false }
                    }
                }

                Rectangle {
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: 1; color: shareDialog.hairline
                }
            }

            // 主体双栏区（严格显式宽度，杜绝左列折叠、右卡拉伸）
            Item {
                id: shareBody
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: shareHeader.bottom
                anchors.bottom: parent.bottom

                readonly property real rightPaneWidth: 328

                // === 左栏：通透无框歌词勾选列表 ===
                Item {
                    id: leftPickerPane
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.max(240, shareBody.width - shareBody.rightPaneWidth - 1)

                    Text {
                        id: pickerHint
                        anchors.left: parent.left
                        anchors.leftMargin: 22
                        anchors.top: parent.top
                        anchors.topMargin: 12
                        text: "点击歌词行勾选或取消（最多 8 句）"
                        color: shareDialog.fgMuted
                        font.pixelSize: 11
                    }

                    ListView {
                        id: shareLyricList
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: pickerHint.bottom
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 14
                        anchors.rightMargin: 10
                        anchors.topMargin: 8
                        anchors.bottomMargin: 14
                        spacing: 3
                        clip: true
                        model: root.lyricLines
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: AppScrollBar {}
                        SmoothWheel { flickable: shareLyricList }

                        delegate: Rectangle {
                            id: lyricPickRow
                            required property int index
                            required property var item
                            readonly property bool checked: !!root.selectedShareIndices[index]
                            width: shareLyricList.width - 6
                            height: shareLineCol.implicitHeight + 16
                            radius: 10
                            color: checked
                                   ? "#28fa2d48"
                                   : (slMouse.containsMouse ? "#16ffffff" : "transparent")
                            Behavior on color { ColorAnimation { duration: 120 } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10

                                Rectangle {
                                    Layout.preferredWidth: 16
                                    Layout.preferredHeight: 16
                                    radius: 8
                                    color: lyricPickRow.checked ? "#fa2d48" : "transparent"
                                    border.color: lyricPickRow.checked ? "#fa2d48" : "#58ffffff"
                                    border.width: 1.5
                                    scale: lyricPickRow.checked ? 1.0 : 0.94
                                    Behavior on color { ColorAnimation { duration: 130 } }
                                    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                                    AppIcon {
                                        anchors.centerIn: parent
                                        visible: lyricPickRow.checked
                                        name: "check"
                                        color: "#ffffff"
                                        width: 10
                                        height: 10
                                        strokeWidth: 2.6
                                    }
                                }

                                ColumnLayout {
                                    id: shareLineCol
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text {
                                        Layout.fillWidth: true
                                        text: item.text || ""
                                        color: lyricPickRow.checked ? "#ffffff" : shareDialog.fgBody
                                        font.pixelSize: 12
                                        font.weight: lyricPickRow.checked ? Font.DemiBold : Font.Normal
                                        wrapMode: Text.WordWrap
                                    }
                                    Text {
                                        visible: !!(item.translation && item.translation.length > 0)
                                        Layout.fillWidth: true
                                        text: item.translation || ""
                                        color: shareDialog.fgMuted
                                        font.pixelSize: 10
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            }

                            MouseArea {
                                id: slMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleShareLine(lyricPickRow.index)
                            }
                        }
                    }
                }

                // 中央 1px 极细竖分割线
                Rectangle {
                    anchors.left: leftPickerPane.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 1
                    color: shareDialog.hairline
                }

                // === 右栏：横向滑线风格切换 + 纯解析 SDF 圆角毛玻璃画报预览 + 操作钮 ===
                Item {
                    id: rightPreviewPane
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: shareBody.rightPaneWidth

                    // 1. 横向极简下划线标签栏（默认「通透毛玻璃」）
                    Item {
                        id: styleTabsBar
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 22
                        anchors.rightMargin: 22
                        anchors.topMargin: 10
                        height: 36

                        readonly property var styleList: [
                            { key: "frosted", label: "通透毛玻璃" },
                            { key: "poster",  label: "封面画报" },
                            { key: "minimal", label: "极简暗调" }
                        ]
                        readonly property int activeStyleIdx: root.shareCardStyle === "poster" ? 1 : (root.shareCardStyle === "minimal" ? 2 : 0)

                        Row {
                            id: styleTabRow
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 24

                            Repeater {
                                id: styleTabRep
                                model: styleTabsBar.styleList
                                delegate: Item {
                                    id: stTab
                                    required property int index
                                    required property var modelData
                                    readonly property bool selected: root.shareCardStyle === modelData.key
                                    width: stLabel.implicitWidth
                                    height: 34

                                    Text {
                                        id: stLabel
                                        anchors.centerIn: parent
                                        text: stTab.modelData.label
                                        color: stTab.selected ? "#ffffff" : (stTabHit.containsMouse ? shareDialog.fgBody : shareDialog.fgMuted)
                                        font.pixelSize: 12
                                        font.weight: stTab.selected ? Font.DemiBold : Font.Medium
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }

                                    MouseArea {
                                        id: stTabHit
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.shareCardStyle = stTab.modelData.key
                                    }
                                }
                            }
                        }

                        Rectangle {
                            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                            height: 1; color: shareDialog.hairline
                        }

                        Rectangle {
                            readonly property Item activeItem: styleTabRep.itemAt(styleTabsBar.activeStyleIdx)
                            x: activeItem ? (styleTabRow.x + activeItem.x) : 0
                            width: activeItem ? activeItem.width : 60
                            height: 2
                            radius: 1
                            anchors.bottom: parent.bottom
                            color: "#fa2d48"
                            Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        }
                    }

                    // 2. 真实竖版画报预览舞台（使用解析 SDF 圆角着色器裁剪底图，彻底消除四角矩形阴影/硬框）
                    Item {
                        id: previewStage
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: styleTabsBar.bottom
                        anchors.bottom: shareActionRow.top
                        anchors.margins: 12

                        // 离屏模糊封面源（不直接渲染到舞台，避免 Rectangle.clip 导致矩形四角露出）
                        Image {
                            id: cardBlurRaw
                            width: 128
                            height: 128
                            visible: false
                            source: root.song.cover || ""
                            fillMode: Image.PreserveAspectCrop
                            sourceSize.width: 128
                            sourceSize.height: 128
                            smooth: true
                        }
                        MultiEffect {
                            id: cardBlurEffect
                            width: 128
                            height: 128
                            visible: false
                            source: cardBlurRaw
                            autoPaddingEnabled: false
                            blurEnabled: true
                            blurMax: 44
                            blur: 1.0
                            saturation: 0.42
                            brightness: 0.06
                        }
                        ShaderEffectSource {
                            id: cardBlurredCoverTex
                            width: 128
                            height: 128
                            visible: false
                            sourceItem: cardBlurEffect
                            hideSource: true
                            live: shareBackdrop.visible && cardBlurRaw.status === Image.Ready
                            smooth: true
                        }

                        Item {
                            id: previewCard
                            anchors.centerIn: parent
                            width: Math.min(254, previewStage.width - 12)
                            height: Math.min(346, previewStage.height - 8)
                            readonly property bool isPoster: root.shareCardStyle === "poster"
                            readonly property bool isMinimal: root.shareCardStyle === "minimal"
                            readonly property bool isFrosted: !isPoster && !isMinimal
                            readonly property color c0: (bridge.fluidColors && bridge.fluidColors.length > 0) ? bridge.fluidColors[0] : "#4a6fa5"

                            // 基底层：纯圆角无 clip 残留
                            Rectangle {
                                anchors.fill: parent
                                radius: 16
                                color: previewCard.isPoster ? "#fbfaf7"
                                     : (previewCard.isMinimal ? "#e016161c" : Qt.darker(previewCard.c0, 2.2))
                                Behavior on color { ColorAnimation { duration: 220 } }
                            }

                            // 封面模糊层：通过解析 SDF RoundedImage.frag 精确按 16px 圆角抗锯齿裁剪，绝无矩形边角
                            ShaderEffect {
                                anchors.fill: parent
                                visible: !previewCard.isPoster && cardBlurRaw.status === Image.Ready
                                opacity: previewCard.isFrosted ? 0.72 : 0.24
                                blending: true
                                property variant source: cardBlurredCoverTex
                                property vector2d itemSize: Qt.vector2d(width, height)
                                property real cornerRadius: 16.0
                                fragmentShader: Qt.resolvedUrl("RoundedImage.frag.qsb")
                            }

                            // 通透毛玻璃柔光蒙层 + 晶莹蚀刻玻璃高光边（无 Rectangle clip，圆角 100% 干净）
                            Rectangle {
                                anchors.fill: parent
                                radius: 16
                                color: previewCard.isFrosted ? "#22ffffff" : "transparent"
                                border.color: previewCard.isPoster ? "#18000000"
                                            : (previewCard.isFrosted ? "#48ffffff" : "#22ffffff")
                                border.width: 1
                            }

                            // 极简暗调 / 毛玻璃底部轻柔和暗影衬底（保文字清晰，同样纯圆角无裁剪溢出）
                            Rectangle {
                                anchors.fill: parent
                                visible: previewCard.isFrosted
                                radius: 16
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: "#14ffffff" }
                                    GradientStop { position: 0.55; color: "#1810141c" }
                                    GradientStop { position: 1.0; color: "#520c0e14" }
                                }
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: previewCard.isPoster ? 16 : 20
                                spacing: previewCard.isPoster ? 12 : 10

                                // 封面画报模式：正方形置顶画框
                                RoundedImage {
                                    visible: previewCard.isPoster
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 148
                                    radius: 9
                                    source: root.song.cover || ""
                                    preferredSourceSize: 320
                                }

                                // 歌词正文区
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.topMargin: previewCard.isPoster ? 2 : 10
                                    spacing: 7

                                    Repeater {
                                        model: root.selectedShareCount >= 0 ? root.collectSelectedShareLines().slice(0, previewCard.isPoster ? 4 : 6) : []
                                        delegate: ColumnLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.text || ""
                                                color: previewCard.isPoster ? "#14181f" : "#ffffff"
                                                font.pixelSize: previewCard.isPoster ? 12 : 13
                                                font.bold: true
                                                lineHeight: 1.34
                                                wrapMode: Text.WordWrap
                                            }
                                            Text {
                                                visible: !!(modelData.translation && modelData.translation.length > 0)
                                                Layout.fillWidth: true
                                                text: modelData.translation || ""
                                                color: previewCard.isPoster ? "#647082" : "#ccffffff"
                                                font.pixelSize: 10
                                                wrapMode: Text.WordWrap
                                            }
                                        }
                                    }

                                    Text {
                                        visible: root.selectedShareCount === 0
                                        text: "请在左侧勾选要分享的歌词"
                                        color: previewCard.isPoster ? "#94a3b8" : "#80ffffff"
                                        font.pixelSize: 11
                                    }
                                    Item { Layout.fillHeight: true }
                                }

                                // 封面画报底栏
                                RowLayout {
                                    visible: previewCard.isPoster
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Text {
                                        Layout.fillWidth: true
                                        text: (root.song.name || "未知歌曲") + (root.song.artist ? (" — " + root.song.artist) : "")
                                        color: "#647082"
                                        font.pixelSize: 10
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                    Text { text: "Beta Music"; color: "#a1a8b4"; font.pixelSize: 9 }
                                }

                                // 毛玻璃 / 极简暗调底栏：小封面 + 曲目信息
                                RowLayout {
                                    visible: !previewCard.isPoster
                                    Layout.fillWidth: true
                                    spacing: 9
                                    Rectangle {
                                        visible: previewCard.isMinimal
                                        Layout.preferredWidth: 3
                                        Layout.preferredHeight: 24
                                        radius: 1.5
                                        color: "#fa2d48"
                                    }
                                    RoundedImage {
                                        Layout.preferredWidth: 30
                                        Layout.preferredHeight: 30
                                        radius: 6
                                        source: root.song.cover || ""
                                        preferredSourceSize: 120
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text { Layout.fillWidth: true; text: root.song.name || "未知歌曲"; color: "#ffffff"; font.pixelSize: 11; font.bold: true; elide: Text.ElideRight }
                                        Text { Layout.fillWidth: true; text: root.song.artist || ""; color: "#ccffffff"; font.pixelSize: 9; elide: Text.ElideRight }
                                    }
                                    Text { text: "Beta Music"; color: "#78ffffff"; font.pixelSize: 9 }
                                }
                            }
                        }
                    }

                    // 3. 底部精致双操作按钮（通透毛玻璃次钮 + 品牌红主钮）
                    RowLayout {
                        id: shareActionRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 22
                        anchors.rightMargin: 22
                        anchors.bottomMargin: 18
                        spacing: 10

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            opacity: root.selectedShareCount > 0 ? 1.0 : 0.42
                            scale: savePngHit.pressed ? 0.96 : 1.0
                            Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                            GlassSurface {
                                anchors.fill: parent
                                radius: 18
                                dark: true
                                variant: "button"
                                hovered: savePngHit.containsMouse
                                pressed: savePngHit.pressed
                            }
                            Row {
                                anchors.centerIn: parent
                                spacing: 6
                                AppIcon { anchors.verticalCenter: parent.verticalCenter; name: "download"; color: "#ffffff"; width: 13; height: 13 }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "保存 PNG"; color: "#ffffff"; font.pixelSize: 12; font.weight: Font.Medium }
                            }
                            MouseArea {
                                id: savePngHit
                                anchors.fill: parent
                                enabled: root.selectedShareCount > 0
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (bridge.export_lyric_card(root.collectSelectedShareLines(), root.shareCardStyle, true))
                                        root.shareModalOpen = false
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            opacity: root.selectedShareCount > 0 ? 1.0 : 0.42
                            scale: copyClipHit.pressed ? 0.96 : 1.0
                            Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                            GlassSurface {
                                anchors.fill: parent
                                radius: 18
                                dark: true
                                variant: "accent"
                                hovered: copyClipHit.containsMouse
                                pressed: copyClipHit.pressed
                            }
                            Row {
                                anchors.centerIn: parent
                                spacing: 6
                                AppIcon { anchors.verticalCenter: parent.verticalCenter; name: "copy"; color: "#ffffff"; width: 13; height: 13 }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "复制卡片"; color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold }
                            }
                            MouseArea {
                                id: copyClipHit
                                anchors.fill: parent
                                enabled: root.selectedShareCount > 0
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (bridge.export_lyric_card(root.collectSelectedShareLines(), root.shareCardStyle, false))
                                        root.shareModalOpen = false
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
