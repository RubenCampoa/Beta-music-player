import QtQuick
import QtQuick.Effects

Item {
    id: root
    property var lyricLines: []
    property int activeIndex: -1
    property bool pureMode: false
    property real modeProgress: pureMode ? 1 : 0
    property bool lyricGlow: true
    property bool lyricBlur: true
    property bool lyricZoom: true
    property bool lyricFade: true
    property bool lyricStagger: true
    property bool lyricAnimation: true
    property bool enableKaraoke: true
    property string karaokeAnimation: "slide"   // "slide" = refined-now-playing-netease 海浪逐字 | "float"
    property int lyricOffsetMs: 0
    property string fontSize: "normal"
    // Keep the Windows system UI face explicit so Qt does not pick a different
    // application font on machines with customized UI fonts.
    property string fontFamily: "Microsoft YaHei UI"

    // refined-now-playing-netease uses one transform per absolutely-positioned
    // line. Scale is a cubic falloff, while opacity and blur depend on the
    // distance from the focused line.
    function zoomScale(dist) {
        if (!root.lyricZoom || !root.lyricAnimation) return 1.0
        var d = Math.abs(dist)
        var remaining = Math.max(1.0 - d * 0.2, 0.0)
        return remaining * remaining * remaining * 0.3 + 0.7
    }

    function blurPx(dist) {
        if (!root.lyricBlur || dist === 0) return 0
        var d = Math.abs(dist)
        // 更柔和的磨砂玻璃景深：临近行约 3.3px，远处逐级加深至 7.2px，与背景柔和融合
        return Math.min(1.4 + d * 1.9, 7.2)
    }

    function lineOpacity(dist, isPrelude) {
        if (!root.lyricFade || !root.lyricAnimation) return 1.0
        var d = Math.abs(dist)
        if (d === 0) return 1.0
        if (d === 1) return 0.86
        return Math.max(0.86 - 0.24 * (d - 1), 0.0)
    }

    function staggerDelay(signedOffset) {
        if (!root.lyricStagger || !root.lyricAnimation || root.previousActiveIndex < 0)
            return 0
        var direction = root.scrollDirection >= 0 ? 1 : -1
        var clamped = Math.max(-4, Math.min(4, signedOffset))
        // 46ms 逐行波浪错峰：驱动弹簧依次启动，形成行间柔和拉伸与果冻回弹涟漪
        return (clamped * direction + 4) * 46
    }
    property int scrollDirection: 1
    property int previousActiveIndex: -1
    property int focusIndex: -1
    property bool springRunning: false

    // --- 布局状态（refined-now-playing-netease 动态舒适行距）---
    readonly property real dualFontSize: root.fontSize === "large" ? 40 : (viewport.width < 550 ? 30 : 34)
    readonly property real baseFontSize: root.dualFontSize + (50 - root.dualFontSize) * root.modeProgress
    // The reference uses 1.2em with a much smaller lyric face. Our Qt layout
    // uses larger 30–40px text, so keep the same rhythm with a tighter gap.
    readonly property real lineSpace: root.baseFontSize * 0.82
    // true 时行为「逐行动画过渡」，false 时「瞬时重排」（换歌/尺寸变化）。
    property bool animateLayout: false
    property bool layoutReady: false
    property int relayoutAttempts: 0
    readonly property bool modeTransitioning: root.modeProgress > 0.001 && root.modeProgress < 0.999
    // activeView=false 时（全屏歌词层未显示）暂停 60fps 逐字时钟与级联动画，
    // 避免隐藏状态下白白消耗 CPU；打开时由 refreshLayout() 瞬时补一次布局。
    property bool activeView: true
    property var lastHeights: []
    property int stabilizePasses: 0
    property int lyricRevision: 0
    property real firstLineTopY: viewport.height * 0.5

    function lineCount() {
        if (!root.lyricLines) return 0
        return root.lyricLines.count !== undefined ? root.lyricLines.count : root.lyricLines.length
    }

    // The reference starts the column movement 200ms before the line becomes
    // active, then lets the per-line delays land the wave on the beat. Keep
    // the visual focus separate from activeIndex so highlighting stays exact.
    function updateFocusIndex(milliseconds) {
        var n = root.lineCount()
        if (n <= 0) return
        var adjustedMilliseconds = Number(milliseconds) + root.effectiveLyricOffsetMs
                + (root.lyricStagger && root.lyricAnimation ? 200 : 0)
        var nextFocus = bridge.lyric_index_at(adjustedMilliseconds)
        if (nextFocus === root.focusIndex) return
        root.previousActiveIndex = root.focusIndex
        root.scrollDirection = root.focusIndex < 0 || nextFocus >= root.focusIndex ? 1 : -1
        root.focusIndex = nextFocus
        if (root.activeView) {
            if (root.layoutReady && !root.modeTransitioning) {
                // 正常切行直接同步触发重排，消除 16ms Timer 抖动与延迟
                relayoutTimer.stop()
                root.animateLayout = true
                root.relayout()
            } else {
                root.scheduleRelayout(true, true)
            }
        }
    }

    function scheduleRelayout(animate, preserveVisibility) {
        root.animateLayout = animate
        if (!animate && !preserveVisibility) root.layoutReady = false
        root.relayoutAttempts = 0
        root.stabilizePasses = 0
        // modeProgress and width change together. Restarting on both signals
        // can postpone layout until the tween ends, which looks like a final
        // one-frame spacing jump. Coalesce them into one pass per frame.
        if (!relayoutTimer.running)
            relayoutTimer.start()
    }

    // 供外部（全屏歌词打开时）显式触发瞬时重排，避免隐藏期间漏排导致的错位。
    function refreshLayout() {
        root.updateFocusIndex(bridge.positionMs)
        root.scheduleRelayout(false)
    }

    function retryRelayout() {
        if (root.relayoutAttempts < 200) {
            root.relayoutAttempts += 1
            relayoutTimer.restart()
        }
    }

    function relayout() {
        var n = root.lineCount()
        if (n <= 0) { root.layoutReady = false; return }
        var isPrelude = root.activeIndex < 0
        var visualFocus = root.focusIndex >= 0 ? root.focusIndex : root.activeIndex
        var current = visualFocus < 0 ? 0 : Math.max(0, Math.min(n - 1, visualFocus))
        var space = root.lineSpace
        var viewH = viewport.height
        if (viewH <= 0) { root.retryRelayout(); return }

        var heights = []
        var scales = []
        for (var i = 0; i < n; ++i) {
            var it = lineRepeater.itemAt(i)
            if (!it) { root.retryRelayout(); return }
            var h = it.height
            if (!isFinite(h) || h <= 0) { root.retryRelayout(); return }
            heights.push(h)
            var d = Math.abs(i - current)
            scales.push(isPrelude && i === 0 ? 1.0 : root.zoomScale(d))
        }
        root.relayoutAttempts = 0

        var tops = []
        // 参考 YAQMC / Apple Music：当前行锚定在视口约 42% 位置，下方留出更多即将演唱的歌词预览
        var anchorRatio = root.pureMode ? 0.44 : 0.42
        tops[current] = viewH * anchorRatio - heights[current] / 2
        for (i = current - 1; i >= 0; --i)
            tops[i] = tops[i + 1] - heights[i] * scales[i] - space
        for (i = current + 1; i < n; ++i)
            tops[i] = tops[i - 1] + heights[i - 1] * scales[i - 1] + space

        var shouldSpring = root.layoutReady && root.animateLayout && root.lyricAnimation
        var anyAnimated = false
        for (i = 0; i < n; ++i) {
            var item = lineRepeater.itemAt(i)
            var dist = Math.abs(i - current)
            item.lineIndex = i
            item.distance = dist
            var delay = shouldSpring ? root.staggerDelay(i - current) : 0
            item.staggerMs = delay
            item.targetY = tops[i]
            item.targetScale = scales[i]
            item.targetBlur = isPrelude && i === 0 ? 0 : root.blurPx(dist)
            item.targetOpacity = root.lineOpacity(dist, isPrelude)

            var visibleOrIncoming = item.nearViewport || (tops[i] + heights[i] > -heights[i] && tops[i] < viewH + heights[i])
            if (shouldSpring && visibleOrIncoming) {
                item.springDelayMs = delay
                item.pendingTargetY = tops[i]
                item.pendingTargetScale = scales[i]
                if (delay <= 0) {
                    item.activeTargetY = tops[i]
                    item.activeTargetScale = scales[i]
                }
                anyAnimated = true
            } else {
                item.springDelayMs = 0
                item.pendingTargetY = tops[i]
                item.pendingTargetScale = scales[i]
                item.activeTargetY = tops[i]
                item.activeTargetScale = scales[i]
                item.vy = 0
                item.vScale = 0
                item.y = tops[i]
                item.scale = scales[i]
            }
        }
        if (anyAnimated) root.springRunning = true
        root.firstLineTopY = tops[0]
        root.layoutReady = true
        root.lastHeights = heights
        // 仅在非动画重排（初始化/切歌/窗口缩放）后做高度收敛复检，避免正常切行帧额外遍历。
        if (!root.animateLayout && !root.modeTransitioning && root.stabilizePasses < 2)
            Qt.callLater(root.verifyLayout)
    }

    function verifyLayout() {
        root.stabilizePasses += 1
        var n = root.lineCount()
        if (n <= 0) return
        for (var i = 0; i < n; ++i) {
            var it = lineRepeater.itemAt(i)
            if (!it || !isFinite(it.height) || it.height <= 0) { root.retryRelayout(); return }
            var previous = Number(root.lastHeights && root.lastHeights[i] !== undefined ? root.lastHeights[i] : 0)
            if (Math.abs(it.height - previous) > 1.5) {
                // 行高在换行后收敛：直接重跑 relayout，不重置 layoutReady，
                // 避免产生一次多余的淡出/淡入闪烁。
                root.relayoutAttempts = 0
                relayoutTimer.restart()
                return
            }
        }
    }

    // Provider adapters normally expose absolute song timestamps.  Some
    // Some QRC variants, however, use offsets relative to the containing line.
    function normalizedWordStartMs(lineData, wordData) {
        var lineStart = Number(lineData && lineData.time !== undefined ? lineData.time : 0)
        var wordStart = Number(wordData && wordData.time !== undefined ? wordData.time : lineStart)
        if (!isFinite(lineStart))
            lineStart = 0
        if (!isFinite(wordStart))
            wordStart = lineStart
        if (lineStart > 1 && wordStart >= 0 && wordStart < lineStart - 0.25)
            wordStart += lineStart
        return wordStart * 1000
    }

    // --- 平台固有延迟补偿与有效偏移（默认 +250ms 提前补偿，消除默认歌词延后感）---
    readonly property int platformOffsetMs: 250
    readonly property int effectiveLyricOffsetMs: root.lyricOffsetMs + platformOffsetMs

    // --- 前奏倒计时 3 点动效 ---
    function getFirstLyricTime(revision) {
        void revision
        if (!root.lyricLines) return 0
        var count = root.lineCount()
        if (!count || count <= 0) return 0
        // 仅检查首行时间戳：若首行本身在 0s 附近开唱，说明没有前奏，
        // 绝不能跳过首行去取第二行的时间，否则前奏三点会在首行激活时叠在文字上。
        var first = root.lyricLines.get ? root.lyricLines.get(0) : root.lyricLines[0]
        var t = Number(first && first.time !== undefined ? first.time : (first && first.item && first.item.time !== undefined ? first.item.time : 0))
        return (isFinite(t) && t > 0.1) ? t : 0
    }

    readonly property real firstLyricTime: root.getFirstLyricTime(root.lyricRevision)
    readonly property real currentPlaybackSec: (bridge.positionMs + root.effectiveLyricOffsetMs) / 1000.0
    // 前奏三点仅在布局就绪、尚无激活歌词行且存在明显前奏时显示，防止与首行歌词重叠。
    readonly property bool showPreChorusDots: root.layoutReady
                                          && root.activeIndex < 0
                                          && root.firstLyricTime > 0.8
                                          && root.currentPlaybackSec < (root.firstLyricTime - 0.05)

    readonly property real leadTime: Math.min(0.9, root.firstLyricTime * 0.4)
    readonly property real endTime: Math.max(0, root.firstLyricTime - leadTime)
    readonly property real dot1Threshold: endTime / 3.0
    readonly property real dot2Threshold: (endTime * 2.0) / 3.0
    readonly property real dot3Threshold: endTime

    readonly property bool dot1Lit: root.currentPlaybackSec >= root.dot1Threshold
    readonly property bool dot2Lit: root.currentPlaybackSec >= root.dot2Threshold
    readonly property bool dot3Lit: root.currentPlaybackSec >= root.dot3Threshold

    // 平滑媒体时钟，供逐字歌词连续上色。
    property real karaokeClockMs: bridge.positionMs + effectiveLyricOffsetMs

    onActiveIndexChanged: root.updateFocusIndex(bridge.positionMs)
    onLyricLinesChanged: {
        root.lyricRevision += 1
        root.focusIndex = -1
        root.previousActiveIndex = -1
        root.layoutReady = false
        if (root.activeView) {
            root.updateFocusIndex(bridge.positionMs)
            root.scheduleRelayout(false)
        }
    }
    // Mode/layout changes keep the previous positions alive until the next
    // layout pass, avoiding a blank frame during an otherwise instant switch.
    onPureModeChanged: if (root.activeView) root.scheduleRelayout(false, true)
    onModeProgressChanged: if (root.activeView) root.scheduleRelayout(false, true)
    onWidthChanged: if (root.activeView) root.scheduleRelayout(false, true)
    onHeightChanged: if (root.activeView) root.scheduleRelayout(false)
    onFontSizeChanged: if (root.activeView) root.scheduleRelayout(false)
    onVisibleChanged: if (visible && root.activeView) root.scheduleRelayout(false)
    onEffectiveLyricOffsetMsChanged: karaokeClockMs = bridge.positionMs + effectiveLyricOffsetMs
    Component.onCompleted: root.scheduleRelayout(false)

    Connections {
        target: bridge
        function onPositionChanged(milliseconds) {
            root.updateFocusIndex(milliseconds)
            if (!bridge.isPlaying)
                root.karaokeClockMs = milliseconds + root.effectiveLyricOffsetMs
        }
    }

    Connections {
        target: root.lyricLines
        function onModelReset() {
            root.lyricRevision += 1
            root.focusIndex = -1
            root.previousActiveIndex = -1
            root.layoutReady = false
            if (!root.activeView) return
            root.updateFocusIndex(bridge.positionMs)
            root.scheduleRelayout(false)
        }
    }

    Timer {
        id: relayoutTimer
        interval: 16
        repeat: false
        onTriggered: root.relayout()
    }

    // 统一 VSync 阻尼弹簧物理引擎（参考 YAQMC / AMLL）：
    // 保留实时速度惯性，连切多行不中断不卡顿，自带柔和果冻过冲回弹；全部静止后自动休眠零占用。
    FrameAnimation {
        id: springEngine
        running: root.visible && root.activeView && root.springRunning
        onTriggered: {
            var dt = Math.min(frameTime, 0.034)
            var dtMs = dt * 1000.0
            // 欠阻尼果冻参数：stiffness=126, damping=14.6 (ζ≈0.65，约 6.5% 柔和弹性回弹，舒缓不傻快)
            var kY = 126.0
            var cY = 14.6
            var kS = 150.0
            var cS = 15.2
            var steps = Math.max(1, Math.ceil(dt / 0.008))
            var subDt = dt / steps
            var n = lineRepeater.count
            var stillMoving = false

            for (var i = 0; i < n; ++i) {
                var item = lineRepeater.itemAt(i)
                if (!item) continue
                if (item.springDelayMs > 0) {
                    item.springDelayMs = Math.max(0, item.springDelayMs - dtMs)
                    if (item.springDelayMs <= 0) {
                        item.activeTargetY = item.pendingTargetY
                        item.activeTargetScale = item.pendingTargetScale
                    }
                    stillMoving = true
                }
                var dy = item.activeTargetY - item.y
                var ds = item.activeTargetScale - item.scale
                if (Math.abs(dy) < 0.06 && Math.abs(item.vy) < 0.4
                        && Math.abs(ds) < 0.0004 && Math.abs(item.vScale) < 0.002) {
                    if (item.springDelayMs <= 0) {
                        item.y = item.activeTargetY
                        item.scale = item.activeTargetScale
                        item.vy = 0
                        item.vScale = 0
                    }
                    continue
                }
                var curY = item.y
                var curVy = item.vy
                var curS = item.scale
                var curVs = item.vScale
                var ty = item.activeTargetY
                var ts = item.activeTargetScale
                for (var s = 0; s < steps; ++s) {
                    var ay = (ty - curY) * kY - curVy * cY
                    curVy += ay * subDt
                    curY += curVy * subDt

                    var asVal = (ts - curS) * kS - curVs * cS
                    curVs += asVal * subDt
                    curS += curVs * subDt
                }
                item.y = curY
                item.vy = curVy
                item.scale = curS
                item.vScale = curVs
                stillMoving = true
            }
            if (!stillMoving) root.springRunning = false
        }
    }

    // VSync 锁帧逐字时钟（60/120/144Hz 原生同步），消除 33ms Timer 抖动，同时平滑锁相到音频位置。
    FrameAnimation {
        id: karaokeClock
        running: root.visible && root.activeView && root.enableKaraoke && bridge.isPlaying
        onTriggered: {
            var dtMs = Math.min(frameTime * 1000.0, 50.0)
            var target = bridge.positionMs + root.effectiveLyricOffsetMs
            var predicted = root.karaokeClockMs + dtMs
            var err = target - predicted
            if (Math.abs(err) > 260) {
                root.karaokeClockMs = target
            } else {
                root.karaokeClockMs = predicted + err * 0.14
            }
        }
    }

    Item {
        id: viewport
        anchors.fill: parent

        Item {
            id: lyricContent
            anchors.fill: parent

            Repeater {
                id: lineRepeater
                model: root.lyricLines
                delegate: Item {
                    id: lineItem
                    property var lineData: model ? model.item : ({})
                    // 以下由 relayout() 统一下发
                    property int lineIndex: index
                    property int distance: index + 1
                    property real targetY: 0
                    property real targetScale: 1
                    property real targetBlur: 0
                    property real targetOpacity: 1
                    property int staggerMs: 0
                    // 阻尼弹簧内部状态（由 springEngine 统一驱动）
                    property real pendingTargetY: 0
                    property real pendingTargetScale: 1
                    property real activeTargetY: 0
                    property real activeTargetScale: 1
                    property real springDelayMs: 0
                    property real vy: 0
                    property real vScale: 0

                    readonly property bool active: root.activeIndex >= 0 && lineIndex === root.activeIndex
                    readonly property bool past: root.activeIndex >= 0 && lineIndex < root.activeIndex
                    readonly property bool hasWordData: root.enableKaraoke && lineData.words && lineData.words.length > 0
                    readonly property bool hasWords: active && hasWordData
                      // 逐字模式下，极少数 YRC/QRC 会把一长串中文作为一个 word 下发；
                      // 这种 word 无法被 Flow 拆行，会在窗口较窄时横向溢出。
                      // 这里仅在显示层把纯中文长词按 4 个字一组拆开，时间戳与时长保持一致。
                      property var displayWords: {
                          // Keep the current line and its neighbours warm. This
                          // avoids constructing dozens of word Text nodes on
                          // the exact frame the active lyric changes.
                          if (lineItem.distance > 2) return []
                          var source = lineItem.lineData.words || []
                          if (!source || source.length === 0) return []
                          var result = []
                          for (var wi = 0; wi < source.length; ++wi) {
                              var w = source[wi]
                              var t = w.text !== undefined ? w.text : (w.word !== undefined ? w.word : "")
                              t = String(t || "")
                              if (/^[\u4e00-\u9fff\u3000-\u303f\uff00-\uffef·•・]+$/.test(t) && t.length > 4) {
                                  for (var cj = 0; cj < t.length; cj += 4)
                                      result.push({ text: t.substring(cj, cj + 4), time: w.time, duration: w.duration })
                              } else {
                                  result.push(w)
                              }
                          }
                          return result
                      }

                    // 动画中间值：绑定目标，Behavior 负责带错峰的过渡。
                    property real blurValue: targetBlur
                    property real opacityValue: targetOpacity
                    readonly property real hoverBoost: (lineMouse.containsMouse && !active) ? 2.0 : 1.0

                    // 顶部与底部超平滑淡入淡出（连续余弦 Ease-in-out 衰减，在到达边界前已彻底平滑归零）
                    readonly property real lineCenterY: y + height * 0.5
                    readonly property real topDist: lineCenterY
                    readonly property real bottomDist: viewport.height - lineCenterY
                    readonly property real fadeRange: Math.max(80, viewport.height * 0.28)
                    readonly property real topFactor: topDist <= 0 ? 0.0 : (topDist >= fadeRange ? 1.0 : (0.5 - 0.5 * Math.cos((topDist / fadeRange) * Math.PI)))
                    readonly property real bottomFactor: bottomDist <= 0 ? 0.0 : (bottomDist >= fadeRange ? 1.0 : (0.5 - 0.5 * Math.cos((bottomDist / fadeRange) * Math.PI)))
                    readonly property real edgeFade: topFactor * bottomFactor
                    readonly property bool nearViewport: lineCenterY > -height
                                                         && lineCenterY < viewport.height + height

                    width: viewport.width
                    height: Math.ceil(Math.max(plainLine.implicitHeight, lineItem.hasWords ? karaokeFlow.height : 0)
                        + (translationText.visible ? translationText.implicitHeight + lyricColumn.spacing : 0)
                        + 8)
                    onHeightChanged: {
                        if (!root.layoutReady || !root.activeView || root.modeTransitioning || !lineItem.nearViewport)
                            return
                        var prev = Number(root.lastHeights && root.lastHeights[lineIndex] !== undefined
                                          ? root.lastHeights[lineIndex] : height)
                        if (Math.abs(height - prev) > 1.5)
                            root.scheduleRelayout(root.animateLayout, true)
                    }
                    // y 与 scale 由统一阻尼弹簧引擎 springEngine 连续积分驱动，此处不再挂固定时长 Behavior。
                    opacity: root.layoutReady ? (opacityValue * hoverBoost * edgeFade) : 0
                    visible: nearViewport
                    // Dual-column lyrics share a fixed left edge. Scaling from
                    // the centre made smaller, distant lines drift right and
                    // visually form a diagonal staircase.
                    transformOrigin: root.pureMode ? Item.Center : Item.Left

                    Behavior on blurValue {
                        enabled: root.layoutReady && root.animateLayout && root.lyricAnimation
                                 && lineItem.nearViewport
                        SequentialAnimation {
                            PauseAnimation { duration: lineItem.staggerMs }
                            NumberAnimation { duration: 640; easing.type: Easing.OutCubic }
                        }
                    }
                    Behavior on opacityValue {
                        enabled: root.layoutReady && root.animateLayout && root.lyricAnimation
                                 && lineItem.nearViewport
                        SequentialAnimation {
                            PauseAnimation { duration: lineItem.staggerMs }
                            NumberAnimation { duration: 620; easing.type: Easing.OutCubic }
                        }
                    }

                    Column {
                        id: lyricColumn
                        y: 4
                        x: 16 + 8 * root.modeProgress
                        width: parent.width - 32 - 16 * root.modeProgress
                        spacing: 5
                        // 磨砂玻璃景深模糊：跟随 blurValue 平滑淡入/淡出，blurMax: 24 呈现奶油般柔焦玻璃质感
                        layer.enabled: root.lyricBlur && lineItem.nearViewport
                                       && lineItem.blurValue > 0.08
                                       && lineItem.opacity > 0.01
                        layer.smooth: true
                        layer.effect: MultiEffect {
                            blurEnabled: root.lyricBlur
                            blurMax: 24
                            blur: Math.min(1.0, lineItem.blurValue / 24.0)
                        }

                Item {
                    width: parent.width
                    visible: !lineItem.hasWords
                    height: visible ? Math.ceil(plainLine.implicitHeight) : 0

                    // 克制的玻璃通透柔光（不发死白刺眼）
                    Loader {
                        x: plainLine.x
                        width: plainLine.width
                        height: parent.height
                        active: !lineItem.hasWordData && root.lyricGlow
                                && lineItem.nearViewport && lineItem.distance <= 2
                        sourceComponent: Component {
                            Text {
                                anchors.fill: parent
                                text: plainLine.text
                                font: plainLine.font
                                horizontalAlignment: plainLine.horizontalAlignment
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                color: "#ffffff"
                                opacity: lineItem.active ? 0.34 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                                layer.enabled: opacity > 0.02
                                layer.smooth: true
                                layer.effect: MultiEffect {
                                    blurEnabled: true
                                    blurMax: 18
                                    blur: 0.48
                                }
                            }
                        }
                    }

                    // 玻璃质感主体文字：非激活行通透半透明（0.34），激活行清透微亮（0.95）
                    Text {
                        id: plainLine
                        readonly property real centeredWidth: Math.min(parent.width, Math.ceil(implicitWidth) + 8)
                        width: parent.width + (centeredWidth - parent.width) * root.modeProgress
                        x: Math.max(0, (parent.width - width) / 2)
                        text: lineItem.lineData.text || ""
                        color: "#ffffff"
                        opacity: lineItem.active ? 0.95 : 0.34
                        Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                        font.family: root.fontFamily
                        font.pixelSize: root.baseFontSize
                        font.weight: Font.ExtraBold
                        font.letterSpacing: -0.02 * font.pixelSize
                        horizontalAlignment: Text.AlignLeft
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    }
                }

                Flow {
                    id: karaokeFlow
                    readonly property real centeredWidth: Math.min(parent.width, Math.ceil(plainLine.implicitWidth) + 8)
                    width: parent.width + (centeredWidth - parent.width) * root.modeProgress
                    x: Math.max(0, (parent.width - width) / 2)
                    visible: lineItem.hasWords
                    height: visible ? Math.max(plainLine.implicitHeight, childrenRect.height) : 0
                    spacing: 0
                    clip: false

                    property real smoothWavePos: -0.25
                    property real computedRowCount: 1.0
                    // 约 88px（约 2 个字宽）的柔边海浪过渡带，还原图中的丝滑玻璃渐变前沿
                    readonly property real waveFeather: Math.min(0.26, Math.max(0.10, 88.0 / Math.max(160, karaokeFlow.width)))

                    function computeTargetWavePos(nowMs) {
                        var count = wordRepeater.count
                        var flowW = Math.max(1, karaokeFlow.width)
                        if (count <= 0) return -waveFeather
                        var firstItem = wordRepeater.itemAt(0)
                        var rowH = Math.max(12, firstItem ? firstItem.height : root.baseFontSize * 1.25)
                        var rows = Math.max(1, Math.round(karaokeFlow.height / rowH))
                        computedRowCount = rows

                        var firstStart = firstItem ? firstItem.startMs : 0
                        if (nowMs <= firstStart) {
                            return -waveFeather * 0.65
                        }

                        var lastCompletedPos = -waveFeather * 0.65
                        var lastEndMs = firstStart
                        for (var i = 0; i < count; ++i) {
                            var w = wordRepeater.itemAt(i)
                            if (!w) continue
                            var s = w.startMs
                            var d = Math.max(40, w.durationMs)
                            var e = s + d
                            var r = Math.min(rows - 1, Math.max(0, Math.floor((w.y + w.height * 0.5) / rowH)))
                            var x0 = Math.max(0.0, Math.min(1.0, w.x / flowW))
                            var x1 = Math.max(x0, Math.min(1.0, (w.x + w.width) / flowW))
                            var posStart = r + x0
                            var posEnd = r + x1

                            if (nowMs < s) {
                                var gap = Math.max(1, s - lastEndMs)
                                var gapRatio = Math.max(0, Math.min(1, (nowMs - lastEndMs) / gap))
                                return lastCompletedPos + (posStart - lastCompletedPos) * gapRatio
                            }
                            if (nowMs <= e) {
                                var p = (nowMs - s) / d
                                return posStart + (posEnd - posStart) * p
                            }
                            lastCompletedPos = posEnd
                            lastEndMs = e
                        }
                        var tailProgress = Math.min(1.0, (nowMs - lastEndMs) / 180.0)
                        return lastCompletedPos + waveFeather * 0.75 * tailProgress
                    }

                    onVisibleChanged: {
                        if (visible) {
                            smoothWavePos = computeTargetWavePos(root.karaokeClockMs)
                        }
                    }

                    Connections {
                        target: root
                        function onKaraokeClockMsChanged() {
                            if (lineItem.hasWords && !bridge.isPlaying)
                                karaokeFlow.smoothWavePos = karaokeFlow.computeTargetWavePos(root.karaokeClockMs)
                        }
                    }

                    FrameAnimation {
                        running: root.visible && root.activeView && lineItem.hasWords && bridge.isPlaying
                        onTriggered: {
                            var dt = Math.min(frameTime, 0.05)
                            var target = karaokeFlow.computeTargetWavePos(root.karaokeClockMs)
                            var diff = target - karaokeFlow.smoothWavePos
                            if (Math.abs(diff) > 0.45) {
                                karaokeFlow.smoothWavePos = target
                            } else {
                                karaokeFlow.smoothWavePos += diff * Math.min(1.0, dt * 18.0)
                            }
                        }
                    }

                    // 单 Pass 液态玻璃海浪着色器：必须声明 property variant source 接收离屏图层纹理
                    layer.enabled: lineItem.hasWords
                    layer.smooth: true
                    layer.effect: ShaderEffect {
                        property variant source
                        property real rowCount: karaokeFlow.computedRowCount
                        property real wavePos: karaokeFlow.smoothWavePos
                        property real feather: karaokeFlow.waveFeather
                        property real unlitAlpha: 0.30
                        property real litAlpha: 0.98
                        property real glowStrength: root.lyricGlow ? 0.36 : 0.0
                        fragmentShader: Qt.resolvedUrl("KaraokeWave.frag.qsb")
                    }

                    Repeater {
                        id: wordRepeater
                        model: lineItem.displayWords
                        delegate: Item {
                            id: wordItem
                            property var wordData: modelData
                            property real startMs: root.normalizedWordStartMs(lineItem.lineData, wordData)
                            property real durationMs: Math.max(50, Number(wordData.duration || 0.25) * 1000)
                            width: Math.ceil(baseWord.implicitWidth)
                            height: Math.ceil(baseWord.implicitHeight)

                            // 纯白基准文字，由整行 KaraokeWave 着色器统一赋予磨砂玻璃半透明与海浪扫光
                            Text {
                                id: baseWord
                                text: wordItem.wordData.text || ""
                                color: "#ffffff"
                                font.family: root.fontFamily
                                font.pixelSize: root.baseFontSize
                                font.weight: Font.ExtraBold
                                font.letterSpacing: -0.02 * font.pixelSize
                            }
                        }
                    }
                }

                Text {
                    id: translationText
                    readonly property real centeredWidth: Math.min(parent.width, Math.ceil(implicitWidth) + 8)
                    width: parent.width + (centeredWidth - parent.width) * root.modeProgress
                    x: Math.max(0, (parent.width - width) / 2)
                    visible: (lineItem.lineData.translation || "") !== ""
                    text: lineItem.lineData.translation || ""
                    color: "#ffffff"
                    opacity: lineItem.active ? 0.62 : 0.30
                    Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                    font.family: root.fontFamily
                    readonly property real dualTranslationSize: root.fontSize === "large" ? 24 : 20
                    font.pixelSize: dualTranslationSize + (28 - dualTranslationSize) * root.modeProgress
                    font.weight: lineItem.active ? Font.Medium : Font.Normal
                    font.letterSpacing: 0.025 * font.pixelSize
                    horizontalAlignment: Text.AlignLeft
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                }
                }

                MouseArea {
                    id: lineMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: function(mouse) {
                        if (mouse.button === Qt.RightButton) {
                            bridge.sync_lyric_line_to_now(lineItem.lineIndex)
                        } else {
                            bridge.seek(Math.round((lineItem.lineData.time || 0) * 1000))
                        }
                    }
                }
            }
        }

        Row {
            id: countdownRow
            x: 16 + ((viewport.width - implicitWidth) / 2 - 16) * root.modeProgress
            // 直接跟随 relayout() 计算好的首行精确 top Y，避免 Repeater.itemAt(0) 非响应式绑定回退到视口中线导致重叠。
            y: Math.max(12, root.firstLineTopY - 30)
            spacing: 11
            visible: root.showPreChorusDots || opacity > 0.001
            opacity: root.showPreChorusDots ? 1 : 0
            scale: root.showPreChorusDots ? 1 : 0.65
            transformOrigin: root.pureMode ? Item.Center : Item.Left

            Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutBack } }

            CountdownDot { lit: root.dot1Lit }
            CountdownDot { lit: root.dot2Lit }
            CountdownDot { lit: root.dot3Lit }
        }

        Text {
            anchors.centerIn: parent
            visible: root.lineCount() === 0
            text: "暂无歌词"
            color: "#70ffffff"
            font.pixelSize: 18
            font.italic: true
        }
    }
}

    component CountdownDot: Rectangle {
        id: dot
        property bool lit: false
        width: 10
        height: 10
        radius: 5
        color: "#ffffff"
        opacity: lit ? 0.95 : 0.22
        layer.enabled: lit
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "#e6ffffff"
            shadowBlur: 0.55
            blurMax: 14
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 0
        }

        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        SequentialAnimation on scale {
            id: popAnim
            running: false
            NumberAnimation { from: 0.55; to: 1.35; duration: 175; easing.type: Easing.OutCubic }
            NumberAnimation { to: 0.92; duration: 125; easing.type: Easing.InOutQuad }
            NumberAnimation { to: 1.12; duration: 100; easing.type: Easing.OutQuad }
            NumberAnimation { to: 1.0; duration: 100; easing.type: Easing.OutCubic }
        }

        onLitChanged: {
            if (lit)
                popAnim.restart()
        }
    }
}
