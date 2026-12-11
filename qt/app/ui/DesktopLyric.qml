// 现代桌面悬浮歌词：纯悬浮无框 / 悬停毛玻璃胶囊、60fps 逐字卡拉 OK 扫光、
// 双缓冲弹性切行过渡、前奏三点倒计时与封面随色主题。
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Effects

Window {
    id: root
    width: 880
    height: 184
    minimumWidth: 560
    minimumHeight: 140
    maximumWidth: 1200
    maximumHeight: 260
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool
    color: "transparent"
    visible: false
    x: Math.round((Screen.width - width) / 2)
    y: Screen.height - height - 86

    readonly property var lyricLines: bridge.lyricsModel
    readonly property int activeIndex: bridge.activeIndex
    readonly property var song: bridge.currentSong
    readonly property var preferences: bridge.settings
    readonly property bool isPlaying: bridge.isPlaying
    readonly property bool locked: preferences.desktopLyricLocked === true
    readonly property bool glassAlwaysOn: preferences.desktopLyricGlass === true
    readonly property int paletteIndex: Math.max(0, Math.min(4, Number(preferences.desktopLyricColor || 0)))
    readonly property int primaryFontSize: preferences.desktopLyricFontSize === "large" ? 34
                                         : preferences.desktopLyricFontSize === "small" ? 23 : 28
    readonly property int secondaryFontSize: Math.max(14, Math.round(primaryFontSize * 0.54))
    readonly property int effectiveOffsetMs: 250 + bridge.lyricOffset

    // 封面随色（主色调提亮，保证在任意桌面上清晰发光）
    readonly property color coverRaw: bridge.fluidColors && bridge.fluidColors.length > 0
                                      ? bridge.fluidColors[0] : "#60a5fa"
    readonly property color coverLight: Qt.lighter(coverRaw, 1.55)
    readonly property color coverDarkTint: Qt.rgba(coverRaw.r * 0.16, coverRaw.g * 0.16, coverRaw.b * 0.20, 0.78)

    // 5 套主题色：[0 封面随色, 1 纯净雪白, 2 琥珀流金, 3 薄荷霓虹, 4 晴空冰蓝]
    readonly property var themeNames: ["封面随色", "纯净雪白", "琥珀流金", "薄荷霓虹", "晴空冰蓝"]
    readonly property color activeWordColor: paletteIndex === 0 ? coverLight
                                           : paletteIndex === 1 ? "#ffffff"
                                           : paletteIndex === 2 ? "#fef08a"
                                           : paletteIndex === 3 ? "#6ee7b7" : "#93c5fd"
    readonly property color dimWordColor: paletteIndex === 0 ? "#8cffffff"
                                        : paletteIndex === 1 ? "#78ffffff"
                                        : paletteIndex === 2 ? "#78fef9c3"
                                        : paletteIndex === 3 ? "#78d1fae5" : "#78dbeafe"
    readonly property color secondaryColor: paletteIndex === 0 ? "#d8f1f5f9"
                                          : paletteIndex === 1 ? "#d6f8fafc"
                                          : paletteIndex === 2 ? "#dcfef3c7"
                                          : paletteIndex === 3 ? "#dcd1fae5" : "#dcdbeafe"
    readonly property color shellTint: paletteIndex === 0 ? coverDarkTint
                                     : paletteIndex === 1 ? "#c4111622"
                                     : paletteIndex === 2 ? "#c4241a0d"
                                     : paletteIndex === 3 ? "#c40a211d" : "#c40d1b2e"
    readonly property color accentDotColor: paletteIndex === 0 ? coverLight : activeWordColor

    readonly property bool isHovered: !root.locked && (windowHover.hovered || toolbarHover.hovered)
    readonly property bool showGlassShell: root.isHovered || root.glassAlwaysOn

    // 平滑 60fps 逐字时钟（仅在窗口可见且播放时运行，隐藏或暂停 0 开销）
    property real karaokeClockMs: bridge.positionMs + effectiveOffsetMs
    property real lastSyncPosMs: bridge.positionMs
    property int currentSlot: 0 // 0 -> slotA, 1 -> slotB

    function getLineAt(idx) {
        if (!lyricLines || idx < 0 || idx >= lyricLines.count) return null
        return lyricLines.get(idx)
    }

    function computeLineEndMs(idx) {
        var cur = getLineAt(idx)
        if (!cur) return 0
        var next = getLineAt(idx + 1)
        if (next && Number(next.time) > Number(cur.time))
            return Number(next.time) * 1000
        var words = cur.words
        if (words && words.length > 0) {
            var lastW = words[words.length - 1]
            var wStart = Number(lastW.time || 0)
            var wDur = Math.max(0.15, Number(lastW.duration || 0.3))
            if (wStart < Number(cur.time) - 0.25) wStart += Number(cur.time)
            return (wStart + wDur) * 1000
        }
        return Number(cur.time) * 1000 + 4000
    }

    function getFirstLyricTimeSec() {
        if (!lyricLines || lyricLines.count <= 0) return 0
        for (var i = 0; i < lyricLines.count; ++i) {
            var item = lyricLines.get(i)
            var t = Number(item && item.time !== undefined ? item.time : 0)
            if (t > 0) return t
        }
        return 0
    }

    readonly property real firstLyricSec: getFirstLyricTimeSec()
    readonly property bool showPreludeDots: activeIndex < 0 && firstLyricSec > 1.0
                                         && (karaokeClockMs / 1000.0) < (firstLyricSec + 0.15)
                                         && isPlaying
    readonly property real preludeLead: Math.min(0.85, firstLyricSec * 0.35)
    readonly property real preludeEnd: Math.max(0.3, firstLyricSec - preludeLead)
    readonly property real currentSec: karaokeClockMs / 1000.0

    property string currentSecondaryText: ""
    property bool currentSecondaryIsTranslation: false
    property string prevSongId: ""

    function pushLyricState(animate) {
        var line = getLineAt(activeIndex)
        var mainText = line && line.text ? String(line.text) : (song && song.name ? String(song.name) : "Beta Music Player")
        var words = (line && line.words && line.words.length > 0) ? line.words : []
        var lineStartMs = line ? Number(line.time || 0) * 1000 : 0
        var lineEndMs = line ? computeLineEndMs(activeIndex) : 0

        var secText = ""
        var isTrans = false
        if (line && line.translation && String(line.translation).trim().length > 0) {
            secText = String(line.translation).trim()
            isTrans = true
        } else if (activeIndex >= 0 && activeIndex + 1 < lyricLines.count) {
            var nextLine = getLineAt(activeIndex + 1)
            secText = nextLine && nextLine.text ? String(nextLine.text) : ""
        } else if (song && song.artist) {
            secText = String(song.artist)
        } else {
            secText = "桌面歌词"
        }

        var nextSlotIdx = animate ? (1 - currentSlot) : currentSlot
        var incoming = nextSlotIdx === 0 ? slotA : slotB
        var outgoing = nextSlotIdx === 0 ? slotB : slotA

        incoming.lineText = mainText
        incoming.words = words
        incoming.lineStartMs = lineStartMs
        incoming.lineEndMs = lineEndMs
        incoming.hasTiming = !!line

        if (animate) {
            outgoing.animateOut()
            incoming.animateIn()
            currentSlot = nextSlotIdx
        } else {
            outgoing.hideImmediate()
            incoming.showImmediate()
            currentSlot = nextSlotIdx
        }

        if (secText !== currentSecondaryText) {
            currentSecondaryText = secText
            currentSecondaryIsTranslation = isTrans
            if (animate) secondaryRevealAnim.restart()
        }
    }

    onActiveIndexChanged: pushLyricState(root.visible)
    onSongChanged: {
        var newId = song && song.id ? String(song.id) : ""
        if (newId !== prevSongId) {
            prevSongId = newId
            karaokeClockMs = bridge.positionMs + effectiveOffsetMs
            pushLyricState(false)
        }
    }
    onVisibleChanged: {
        if (visible) {
            karaokeClockMs = bridge.positionMs + effectiveOffsetMs
            pushLyricState(false)
        }
    }
    onEffectiveOffsetMsChanged: karaokeClockMs = bridge.positionMs + effectiveOffsetMs

    Connections {
        target: bridge
        function onPositionChanged(ms) {
            var target = ms + root.effectiveOffsetMs
            var diff = target - root.karaokeClockMs
            // 大幅跳转（拖动进度条/切歌）立即对齐，播放中小偏差由 FrameAnimation 柔顺追赶
            if (!root.isPlaying || Math.abs(diff) > 260) {
                root.karaokeClockMs = target
            }
            root.lastSyncPosMs = ms
        }
        function onLyricsChanged() {
            Qt.callLater(function() { root.pushLyricState(false) })
        }
    }

    FrameAnimation {
        running: root.visible && root.isPlaying
        onTriggered: {
            var stepped = root.karaokeClockMs + frameTime * 1000.0
            var target = bridge.positionMs + root.effectiveOffsetMs
            var drift = target - stepped
            if (Math.abs(drift) > 280) {
                root.karaokeClockMs = target
            } else {
                root.karaokeClockMs = stepped + drift * 0.14
            }
        }
    }

    // 窗口根容器
    Item {
        id: frame
        anchors.fill: parent
        anchors.margins: 8

        HoverHandler {
            id: windowHover
            enabled: !root.locked
        }

        // 1. 悬浮毛玻璃胶囊底板（平时隐藏，悬停或开启常驻背景时平滑淡入）
        Rectangle {
            id: glassShell
            anchors.fill: parent
            radius: 26
            color: root.shellTint
            opacity: root.isHovered ? 0.96 : (root.glassAlwaysOn ? 0.78 : 0.0)
            scale: root.showGlassShell ? 1.0 : 0.975
            border.width: 1
            border.color: root.isHovered ? "#36ffffff" : "#1cffffff"

            Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 900; easing.type: Easing.InOutCubic } }

            // 顶部柔光高光带
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 1
                height: parent.height * 0.48
                radius: 25
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#1cffffff" }
                    GradientStop { position: 1.0; color: "#00ffffff" }
                }
            }
        }

        // 拖动区域（空白处拖动窗口位置）
        MouseArea {
            id: dragArea
            anchors.fill: parent
            enabled: !root.locked
            cursorShape: root.isHovered ? Qt.SizeAllCursor : Qt.ArrowCursor
            onPressed: root.startSystemMove()
        }

        // 2. 顶部悬停控制栏（仅悬停时滑出，保持平时极致纯净）
        Item {
            id: toolbarWrap
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            anchors.topMargin: 10
            height: 32
            z: 20
            opacity: root.isHovered ? 1.0 : 0.0
            enabled: root.isHovered
            transform: Translate {
                y: root.isHovered ? 0 : -6
                Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            }
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            HoverHandler {
                id: toolbarHover
                enabled: !root.locked
            }

            RowLayout {
                anchors.fill: parent
                spacing: 8

                // 左侧：迷你封面 + 跳动音律条 + 歌名
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RoundedImage {
                        Layout.preferredWidth: 22
                        Layout.preferredHeight: 22
                        radius: 6
                        source: root.song && root.song.cover ? root.song.cover : ""
                        preferredSourceSize: 64
                        fallbackColor: "#26ffffff"
                    }

                    // 迷你 3 柱动态律动指示器
                    Row {
                        spacing: 2
                        Layout.alignment: Qt.AlignVCenter
                        height: 12
                        Repeater {
                            model: 3
                            delegate: Rectangle {
                                required property int index
                                width: 2.5
                                radius: 1.2
                                anchors.bottom: parent.bottom
                                color: root.accentDotColor
                                height: root.isPlaying ? barHeight : 4
                                property real barHeight: 4
                                SequentialAnimation on barHeight {
                                    running: root.visible && root.isPlaying && root.isHovered
                                    loops: Animation.Infinite
                                    NumberAnimation {
                                        from: 3
                                        to: index === 1 ? 12 : (index === 0 ? 9 : 10)
                                        duration: 280 + index * 95
                                        easing.type: Easing.InOutSine
                                    }
                                    NumberAnimation {
                                        from: index === 1 ? 12 : (index === 0 ? 9 : 10)
                                        to: 3
                                        duration: 260 + index * 85
                                        easing.type: Easing.InOutSine
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: (root.song && root.song.name ? root.song.name : "Beta Music Player")
                              + (root.song && root.song.artist ? " · " + root.song.artist : "")
                        color: "#d8e2ee"
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                }

                // 右侧：播放控制 + 外观切换 + 锁定 + 关闭
                Row {
                    spacing: 4
                    Layout.alignment: Qt.AlignVCenter

                    ToolBtn { iconName: "skip-back"; iconFill: "#ffffff"; tip: "上一首"; onClicked: bridge.prev() }
                    ToolBtn {
                        iconName: root.isPlaying ? "pause" : "play"
                        iconFill: "#ffffff"
                        accent: true
                        tip: root.isPlaying ? "暂停" : "播放"
                        onClicked: bridge.toggle_play()
                    }
                    ToolBtn { iconName: "skip-forward"; iconFill: "#ffffff"; tip: "下一首"; onClicked: bridge.next() }

                    Rectangle { width: 1; height: 14; anchors.verticalCenter: parent.verticalCenter; color: "#26ffffff" }

                    ToolBtn {
                        iconName: "palette"
                        tip: "主题色：" + root.themeNames[root.paletteIndex] + "（点击切换）"
                        onClicked: bridge.set_setting_value("desktopLyricColor", (root.paletteIndex + 1) % 5)
                    }
                    ToolBtn {
                        iconName: "type"
                        tip: "字号：" + (root.preferences.desktopLyricFontSize === "large" ? "大" : root.preferences.desktopLyricFontSize === "small" ? "小" : "中")
                        onClicked: bridge.set_setting_value("desktopLyricFontSize",
                            root.preferences.desktopLyricFontSize === "small" ? "normal"
                            : root.preferences.desktopLyricFontSize === "large" ? "small" : "large")
                    }
                    ToolBtn {
                        iconName: "layers"
                        active: root.glassAlwaysOn
                        tip: root.glassAlwaysOn ? "背景：常驻玻璃胶囊（点击切为纯悬浮）" : "背景：纯悬浮无框（点击常驻胶囊）"
                        onClicked: bridge.set_setting("desktopLyricGlass", !root.glassAlwaysOn)
                    }
                    ToolBtn {
                        iconName: root.locked ? "lock" : "unlock"
                        tip: "锁定鼠标穿透（可在系统托盘菜单解锁）"
                        onClicked: {
                            var nextLocked = !root.locked
                            bridge.set_desktop_lyric_locked(nextLocked)
                            if (nextLocked) bridge.show_toast("桌面歌词已锁定穿透，可在右下角托盘菜单解锁")
                        }
                    }
                    ToolBtn {
                        iconName: "x"
                        tip: "关闭桌面歌词"
                        onClicked: bridge.toggle_desktop_lyric()
                    }
                }
            }
        }

        // 3. 歌词舞台（主歌词双缓冲弹性切行 + 逐字扫光 + 副行翻译/下一句）
        Item {
            id: lyricStage
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: 28
            anchors.rightMargin: 28
            anchors.topMargin: root.isHovered ? 44 : 20
            anchors.bottomMargin: 16

            Behavior on anchors.topMargin { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

            // 前奏 3 点呼吸倒计时
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 2
                spacing: 8
                visible: opacity > 0.01
                opacity: root.showPreludeDots ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 260 } }

                Repeater {
                    model: 3
                    delegate: Rectangle {
                        required property int index
                        readonly property real threshold: root.preludeEnd * (index + 1) / 3.0
                        readonly property bool lit: root.currentSec >= threshold
                        width: 7
                        height: 7
                        radius: 3.5
                        color: lit ? root.activeWordColor : "#55ffffff"
                        scale: lit ? 1.28 : 0.85
                        Behavior on color { ColorAnimation { duration: 220 } }
                        Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }
                    }
                }
            }

            // 主行双缓冲舞台（带柔光深阴影，白底/黑底壁纸都清晰锐利）
            Item {
                id: mainLineHost
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -14
                height: Math.round(root.primaryFontSize * 1.75)

                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: "#e6050810"
                    shadowBlur: 0.55
                    shadowVerticalOffset: 2
                    shadowHorizontalOffset: 0
                }

                KaraokeLineStage { id: slotA; anchors.fill: parent }
                KaraokeLineStage { id: slotB; anchors.fill: parent }
            }

            // 副行（翻译或下一句预览，平滑滑入淡显）
            Item {
                id: secondaryHost
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: mainLineHost.bottom
                anchors.topMargin: 2
                height: Math.round(root.secondaryFontSize * 1.65)
                clip: true

                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: "#d9050810"
                    shadowBlur: 0.45
                    shadowVerticalOffset: 1
                }

                Text {
                    id: secondaryLabel
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.currentSecondaryText
                    color: root.secondaryColor
                    font.family: "Microsoft YaHei UI"
                    font.pixelSize: root.secondaryFontSize
                    font.weight: root.currentSecondaryIsTranslation ? Font.Medium : Font.Normal
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    opacity: 0.88
                    transform: Translate { id: secondaryShift; y: 0 }

                    ParallelAnimation {
                        id: secondaryRevealAnim
                        NumberAnimation { target: secondaryLabel; property: "opacity"; from: 0.0; to: 0.88; duration: 320; easing.type: Easing.OutCubic }
                        NumberAnimation { target: secondaryShift; property: "y"; from: 11; to: 0; duration: 340; easing.type: Easing.OutCubic }
                    }
                }
            }
        }
    }

    // ---------- 双缓冲卡拉 OK 主行组件 ----------
    component KaraokeLineStage: Item {
        id: stage
        property string lineText: ""
        property var words: []
        property real lineStartMs: 0
        property real lineEndMs: 0
        property bool hasTiming: false
        property bool isActiveSlot: false

        opacity: 0
        scale: 0.94
        transform: Translate { id: stageShift; y: 20 }

        function showImmediate() {
            inAnim.stop(); outAnim.stop()
            isActiveSlot = true
            opacity = 1; scale = 1; stageShift.y = 0
        }

        function hideImmediate() {
            inAnim.stop(); outAnim.stop()
            isActiveSlot = false
            opacity = 0; scale = 0.94; stageShift.y = 20
        }

        function animateIn() {
            outAnim.stop()
            isActiveSlot = true
            inAnim.restart()
        }

        function animateOut() {
            inAnim.stop()
            isActiveSlot = false
            if (opacity > 0.02) outAnim.restart()
            else hideImmediate()
        }

        ParallelAnimation {
            id: inAnim
            NumberAnimation { target: stage; property: "opacity"; from: 0.0; to: 1.0; duration: 340; easing.type: Easing.OutCubic }
            NumberAnimation { target: stage; property: "scale"; from: 0.94; to: 1.0; duration: 380; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] }
            NumberAnimation { target: stageShift; property: "y"; from: 22; to: 0; duration: 380; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] }
        }

        ParallelAnimation {
            id: outAnim
            NumberAnimation { target: stage; property: "opacity"; from: stage.opacity; to: 0.0; duration: 280; easing.type: Easing.OutCubic }
            NumberAnimation { target: stage; property: "scale"; from: stage.scale; to: 0.93; duration: 280; easing.type: Easing.OutCubic }
            NumberAnimation { target: stageShift; property: "y"; from: stageShift.y; to: -18; duration: 280; easing.type: Easing.OutCubic }
        }

        // A. YRC / QRC 逐字扫光 + 波浪微抬
        Item {
            anchors.centerIn: parent
            width: Math.min(parent.width, wordsRow.implicitWidth)
            height: parent.height
            visible: stage.words && stage.words.length > 0

            readonly property real fitScale: wordsRow.implicitWidth > parent.width && wordsRow.implicitWidth > 0
                                             ? Math.max(0.68, parent.width / wordsRow.implicitWidth) : 1.0

            Row {
                id: wordsRow
                anchors.centerIn: parent
                scale: parent.fitScale
                transformOrigin: Item.Center

                Repeater {
                    model: stage.words
                    delegate: Item {
                        id: wordBox
                        required property var modelData
                        readonly property real rawWordStart: Number(modelData.time || 0)
                        readonly property real lineStartSec: stage.lineStartMs / 1000.0
                        readonly property real wordStartMs: (lineStartSec > 1 && rawWordStart >= 0 && rawWordStart < lineStartSec - 0.25
                                                             ? rawWordStart + lineStartSec : rawWordStart) * 1000.0
                        readonly property real wordDurMs: Math.max(60, Number(modelData.duration || 0.2) * 1000.0)
                        readonly property real rawProgress: stage.isActiveSlot
                            ? Math.max(0.0, Math.min(1.0, (root.karaokeClockMs - wordStartMs) / wordDurMs))
                            : (stage.opacity > 0 ? 1.0 : 0.0)
                        // 正在唱的字柔和上浮 2.6px，唱完平滑回落
                        readonly property real liftFactor: rawProgress > 0 && rawProgress < 1
                            ? Math.sin(rawProgress * Math.PI) : 0.0

                        width: baseWord.implicitWidth
                        height: baseWord.implicitHeight
                        transform: Translate { y: -2.6 * wordBox.liftFactor }

                        // 未点亮底层文字
                        Text {
                            id: baseWord
                            text: modelData.text || ""
                            color: root.dimWordColor
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: root.primaryFontSize
                            font.weight: Font.Bold
                        }

                        // 从左向右平滑扫光的高亮层
                        Item {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: Math.ceil(baseWord.implicitWidth * wordBox.rawProgress)
                            clip: true

                            Text {
                                text: baseWord.text
                                color: root.activeWordColor
                                font.family: baseWord.font.family
                                font.pixelSize: baseWord.font.pixelSize
                                font.weight: baseWord.font.weight
                            }
                        }
                    }
                }
            }
        }

        // B. 普通 LRC 整行平滑进度扫光（无逐字时间戳时的优雅降级）
        Item {
            anchors.centerIn: parent
            width: Math.min(parent.width, plainBase.implicitWidth)
            height: plainBase.implicitHeight
            visible: !stage.words || stage.words.length === 0

            readonly property real lineProgress: {
                if (!stage.hasTiming) return 1.0
                if (!stage.isActiveSlot) return 1.0
                var span = Math.max(400, stage.lineEndMs - stage.lineStartMs)
                return Math.max(0.0, Math.min(1.0, (root.karaokeClockMs - stage.lineStartMs) / span))
            }

            Text {
                id: plainBase
                anchors.centerIn: parent
                width: Math.min(implicitWidth, stage.width)
                text: stage.lineText
                color: root.dimWordColor
                font.family: "Microsoft YaHei UI"
                font.pixelSize: root.primaryFontSize
                font.weight: Font.Bold
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }

            Item {
                anchors.left: plainBase.left
                anchors.top: plainBase.top
                anchors.bottom: plainBase.bottom
                width: Math.ceil(plainBase.width * parent.lineProgress)
                clip: true

                Text {
                    width: plainBase.width
                    text: plainBase.text
                    color: root.activeWordColor
                    font.family: plainBase.font.family
                    font.pixelSize: plainBase.font.pixelSize
                    font.weight: plainBase.font.weight
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }
            }
        }
    }

    // ---------- 悬浮控制条按钮 ----------
    component ToolBtn: Rectangle {
        id: btn
        property string iconName: "music"
        property string iconFill: "none"
        property string tip: ""
        property bool accent: false
        property bool active: false
        signal clicked()

        width: accent ? 28 : 26
        height: accent ? 28 : 26
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        radius: width / 2
        color: accent
               ? (mouse.pressed ? Qt.darker(root.accentDotColor, 1.15) : mouse.containsMouse ? root.accentDotColor : "#30ffffff")
               : active
                 ? "#38ffffff"
                 : (mouse.pressed ? "#30ffffff" : mouse.containsMouse ? "#24ffffff" : "transparent")
        scale: mouse.pressed ? 0.90 : mouse.containsMouse ? 1.08 : 1.0

        Behavior on color { ColorAnimation { duration: 140 } }
        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

        AppIcon {
            anchors.centerIn: parent
            name: btn.iconName
            color: btn.accent && mouse.containsMouse ? "#0b0f19" : "#f1f5f9"
            fillColor: btn.iconFill === "none" ? "none" : (btn.accent && mouse.containsMouse ? "#0b0f19" : btn.iconFill)
            width: btn.accent ? 13 : 13
            height: btn.accent ? 13 : 13
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
            ToolTip.visible: containsMouse && btn.tip.length > 0
            ToolTip.text: btn.tip
            ToolTip.delay: 350
        }
    }

    Component.onCompleted: {
        if (root.locked) bridge.set_desktop_lyric_locked(true)
        pushLyricState(false)
    }
}
