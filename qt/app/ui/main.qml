// Beta Music Player — 主界面（原版精确复刻）
// 结构：圆角外壳 shell > [全屏歌词层 | 主界面(TitleBar + Sidebar+视图区 + PlayerBar)]
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects

ApplicationWindow {
    id: root
    width: 1240
    height: 820
    minimumWidth: 960
    minimumHeight: 640
    visible: true
    color: "transparent"
    title: "Beta Music Player"
    flags: Qt.FramelessWindowHint | Qt.Window
           | Qt.WindowMinimizeButtonHint | Qt.WindowMaximizeButtonHint
           | Qt.WindowCloseButtonHint

    property bool showFullLyrics: bridge.fullLyrics
    property bool nativeTitleBarEnabled: !showFullLyrics
    property var settingsData: bridge.settings
    readonly property var tc: bridge.themeColors
    property string playlistFilterQuery: ""

    Connections {
        target: bridge
        function onViewModeChanged(mode) {
            if (mode !== "playlist_detail")
                root.playlistFilterQuery = ""
        }
        function onPlaylistDetailChanged() {
            root.playlistFilterQuery = ""
        }
    }

    // Keep page state after the first visit, but avoid constructing every
    // view, list and image provider during application startup.
    component LazyPage: Loader {
        id: lazyPage
        property bool selected: false
        property bool retained: false
        property bool neverRelease: false
        active: selected || retained
        asynchronous: false
        onLoaded: retained = true
        onSelectedChanged: {
            if (selected) {
                retained = true
            }
        }
        Timer {
            id: releaseTimer
            interval: 45000
            repeat: false
            running: lazyPage.retained && !lazyPage.selected && !lazyPage.neverRelease
            onTriggered: if (!lazyPage.selected && !lazyPage.neverRelease) lazyPage.retained = false
        }
    }

    Shortcut {
        sequence: "Ctrl+L"
        onActivated: bridge.toggle_full_lyrics()
    }
    Shortcut {
        sequence: "Escape"
        enabled: root.showFullLyrics
        onActivated: bridge.toggle_full_lyrics()
    }

    // ============ 圆角外壳（原版 app-shell）============
    Rectangle {
        id: shell
        anchors.fill: parent
        // The real HWND is rounded by Windows 11 DWM. Keeping the QML shell
        // square prevents two different radii from clipping each other.
        radius: 0
        color: root.showFullLyrics ? "#070912" : (bridge.darkMode ? "#161618" : "#f5f5f7")
        border.color: root.showFullLyrics ? "transparent" : (bridge.darkMode ? "#14ffffff" : "#12000000")
        border.width: 1
        Behavior on color { ColorAnimation { duration: 200 } }
        clip: true

        // ---------- 全屏歌词层 ----------
        Rectangle {
            id: fullLyricsLayer
            anchors.fill: parent
            // Keep the lyric surface flush with the native window. An inset
            // transparent host leaves a visible moat around the entire view
            // on Windows, especially over bright desktop content.
            anchors.margins: 0
            radius: bridge.windowFullscreen ? 0 : 20
            color: "#070912"
            visible: root.showFullLyrics || opacity > 0.001
            enabled: root.showFullLyrics
            opacity: 0
            scale: 0.975
            transform: Translate { id: lyricsTranslate; y: 8 }
            z: 100
            clip: true
            Behavior on radius { NumberAnimation { duration: 480; easing.type: Easing.OutCubic } }
            state: root.showFullLyrics ? "shown" : "hidden"
            states: [
                State {
                    name: "shown"
                    PropertyChanges { fullLyricsLayer.opacity: 1; fullLyricsLayer.scale: 1 }
                    PropertyChanges { lyricsTranslate.y: 0 }
                },
                State {
                    name: "hidden"
                    PropertyChanges { fullLyricsLayer.opacity: 0; fullLyricsLayer.scale: 0.975 }
                    PropertyChanges { lyricsTranslate.y: 8 }
                }
            ]
            transitions: Transition {
                from: "shown"
                to: "hidden"
                ParallelAnimation {
                    NumberAnimation { target: fullLyricsLayer; properties: "opacity,scale"; duration: 480; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] }
                    NumberAnimation { target: lyricsTranslate; property: "y"; duration: 480; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] }
                }
            }

            // Full lyrics owns the most expensive scene in the application
            // (shader compilation, artwork effects and a delegate per lyric
            // line). Defer it until the feature is opened for the first time;
            // afterwards keep it alive so playback state and animations are
            // preserved across subsequent opens.
            Loader {
                id: fullLyricsLoader
                anchors.fill: parent
                property bool retained: false
                active: root.showFullLyrics || retained
                asynchronous: true
                onLoaded: retained = true
                Timer {
                    interval: 20000
                    repeat: false
                    running: fullLyricsLoader.retained && !root.showFullLyrics
                    onTriggered: if (!root.showFullLyrics) fullLyricsLoader.retained = false
                }
                sourceComponent: Component {
                    Item {
                        FluidBackground {
                            id: fullLyricsFluidBg
                            anchors.fill: parent
                            visible: root.settingsData.fluidBackground !== false
                            animationEnabled: root.showFullLyrics
                                              && root.visibility !== Window.Minimized
                                              && root.visibility !== Window.Hidden
                            property var activeSong: bridge.currentSong
                            artworkSource: root.showFullLyrics ? (activeSong.cover || "") : ""
                        }

                        FullLyricsView {
                            anchors.fill: parent
                            backdropSource: fullLyricsFluidBg
                        }
                    }
                }
            }
        }

        // ---------- 主界面（Cloudy 风格液态玻璃：封面氛围底 + 通透内容层 + 底部悬浮毛玻璃播放栏） ----------
        Item {
            id: mainSurface
            anchors.fill: parent
            visible: !root.showFullLyrics || opacity > 0.001
            enabled: !root.showFullLyrics
            opacity: root.showFullLyrics ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: root.showFullLyrics ? 180 : 360; easing.type: Easing.OutCubic } }

            layer.enabled: bridge.isLoginModalOpen
            layer.effect: Component {
                MultiEffect {
                    blurEnabled: true
                    blurMax: 48
                    blur: 0.90
                    brightness: -0.06
                }
            }

            // 被底部悬浮玻璃播放栏实时采样模糊的完整底画布
            Item {
                id: mainBackdropHost
                anchors.fill: parent

                // 1. 静态封面模糊取色画布（未播放时纯中性碳灰/云白，播放时平滑融入当前封面柔和模糊色调）
                StaticCoverBackdrop {
                    anchors.fill: parent
                }

                RowLayout {
                    anchors.fill: parent
                    spacing: 0

                    Sidebar {}

                    Item {
                        id: contentArea
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true

                        // 带不透明静态封面模糊底的滚动内容层（确保顶部毛玻璃采样 alpha=1，完全遮盖下方锐利文字）
                        Item {
                            id: contentScrollLayer
                            anchors.fill: parent

                            StaticCoverBackdrop {
                                x: -contentArea.x
                                y: 0
                                width: mainBackdropHost.width
                                height: mainBackdropHost.height
                            }

                            Item {
                                id: pageHost
                                anchors.fill: parent
                                anchors.leftMargin: root.width <= 1040 ? 20 : 28
                                anchors.rightMargin: root.width <= 1040 ? 20 : 28
                                anchors.bottomMargin: 0
                                property int requestedIndex: {
                                    var mode = bridge.viewMode
                                    if (mode === "discover") return 0
                                    if (mode === "browse") return 1
                                    if (mode === "search" || mode === "favorites") return 2
                                    if (mode === "history") return 3
                                    if (mode === "local") return 4
                                    if (mode === "playlist_detail") return 5
                                    if (mode === "settings") return 6
                                    if (mode === "changelog") return 7
                                    if (mode === "notice") return 8
                                    if (mode === "about") return 9
                                    return 0
                                }
                                property int currentPageIndex: requestedIndex
                                property int transitionDirection: 1
                                readonly property bool animationsEnabled: root.settingsData.smoothAnimations !== false

                                onRequestedIndexChanged: {
                                    if (requestedIndex === currentPageIndex)
                                        return
                                    transitionDirection = requestedIndex > currentPageIndex ? 1 : -1
                                    currentPageIndex = requestedIndex
                                    pageEnterAnim.stop()
                                    if (!animationsEnabled) {
                                        pageShift.y = 0
                                        return
                                    }
                                    pageShift.y = transitionDirection * 10
                                    pageEnterAnim.restart()
                                }

                                // 纯 GPU 位移瞬切入场（无整树透明合成重绘开销、60fps 极速跟手）
                                NumberAnimation {
                                    id: pageEnterAnim
                                    target: pageShift
                                    property: "y"
                                    to: 0
                                    duration: 185
                                    easing.type: Easing.OutQuint
                                }

                                StackLayout {
                                    id: pageStack
                                    anchors.fill: parent
                                    currentIndex: pageHost.currentPageIndex
                                    transform: Translate { id: pageShift }

                                    LazyPage {
                                        selected: pageHost.currentPageIndex === 0
                                        neverRelease: true
                                        sourceComponent: Component {
                                            Item { ListenNowView { anchors.fill: parent } }
                                        }
                                    }
                                    LazyPage { selected: pageHost.currentPageIndex === 1; neverRelease: true; sourceComponent: Component { BrowseView {} } }
                                    LazyPage { selected: pageHost.currentPageIndex === 2; neverRelease: true; sourceComponent: Component { SearchView {} } }
                                    LazyPage { selected: pageHost.currentPageIndex === 3; sourceComponent: Component { HistoryView {} } }
                                    LazyPage { selected: pageHost.currentPageIndex === 4; sourceComponent: Component { LocalMusicView {} } }
                                    LazyPage {
                                        selected: pageHost.currentPageIndex === 5
                                        sourceComponent: Component {
                                            PlaylistView { filterQuery: root.playlistFilterQuery }
                                        }
                                    }
                                    LazyPage { selected: pageHost.currentPageIndex === 6; sourceComponent: Component { SettingsView {} } }
                                    LazyPage { selected: pageHost.currentPageIndex === 7; sourceComponent: Component { ChangelogView {} } }
                                    LazyPage { selected: pageHost.currentPageIndex === 8; sourceComponent: Component { NoticeView {} } }
                                    LazyPage { selected: pageHost.currentPageIndex === 9; sourceComponent: Component { AboutView {} } }
                                }
                            }
                        }

                        // 顶部柔和毛玻璃过渡层（仅 68px，绝不遮挡静止标题，滚动内容通过真实平滑 S 曲线柔化消融）
                        Item {
                            id: topBlurFeather
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            height: 68
                            z: 50

                            ShaderEffectSource {
                                id: topBlurCapture
                                width: topBlurFeather.width
                                height: topBlurFeather.height
                                textureSize: Qt.size(Math.max(2, Math.round(topBlurFeather.width * 0.5)), Math.max(2, Math.round(topBlurFeather.height * 0.5)))
                                visible: false
                                sourceItem: contentScrollLayer
                                sourceRect: Qt.rect(0, 0, topBlurFeather.width, topBlurFeather.height)
                                live: topBlurFeather.visible && !root.showFullLyrics
                                smooth: true
                            }

                            MultiEffect {
                                id: topBlurPass
                                width: topBlurFeather.width
                                height: topBlurFeather.height
                                visible: false
                                source: topBlurCapture
                                autoPaddingEnabled: false
                                blurEnabled: true
                                blurMax: 48
                                blur: 1.0
                                saturation: bridge.darkMode ? 0.22 : 0.14
                            }

                            ShaderEffectSource {
                                id: topBlurBaked
                                width: topBlurFeather.width
                                height: topBlurFeather.height
                                textureSize: Qt.size(Math.max(2, Math.round(topBlurFeather.width * 0.5)), Math.max(2, Math.round(topBlurFeather.height * 0.5)))
                                visible: false
                                sourceItem: topBlurPass
                                hideSource: true
                                live: topBlurFeather.visible && !root.showFullLyrics
                                smooth: true
                            }

                            ShaderEffect {
                                anchors.fill: parent
                                blending: true
                                property variant source: topBlurBaked
                                property real fadeStart: 0.34
                                property real tintAlpha: bridge.darkMode ? 0.42 : 0.48
                                property vector4d tintColor: bridge.darkMode
                                    ? Qt.vector4d(0.086, 0.086, 0.094, 1.0)
                                    : Qt.vector4d(0.961, 0.961, 0.969, 1.0)
                                fragmentShader: Qt.resolvedUrl("TopFadeBlur.frag.qsb")
                            }
                        }
                    }
                }

                // 顶栏悬浮叠放于渐进模糊层之上
                TitleBar {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    z: 90
                    playlistFilterText: root.playlistFilterQuery
                    onPlaylistFilterChanged: function (query) {
                        root.playlistFilterQuery = query
                    }
                    onSearchTriggered: function (query) {
                        bridge.search(query)
                    }
                }
            }

            // 2. Cloudy 光学液态玻璃悬浮播放胶囊（Snell 边缘弯折折射 + 色散 + 通透中心）
            PlayerBar {
                id: floatingPlayerBar
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 218
                anchors.rightMargin: 24
                anchors.bottomMargin: 16
                z: 60
                backdropSource: mainBackdropHost
                onRequestFullLyrics: bridge.toggle_full_lyrics()
                onRequestDesktopLyric: bridge.toggle_desktop_lyric()
            }
        }

        // ---------- 播放队列抽屉 (Drawer Overlay) ----------
        QueueDrawer {
            id: queueOverlay
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            backdropSource: mainBackdropHost
            visible: bridge.isQueueDrawerOpen || opacity > 0.001
            enabled: bridge.isQueueDrawerOpen
            opacity: bridge.isQueueDrawerOpen ? 1 : 0
            transform: Translate { x: bridge.isQueueDrawerOpen ? 0 : 40; Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } } }
            Behavior on opacity { NumberAnimation { duration: bridge.isQueueDrawerOpen ? 220 : 170; easing.type: Easing.OutCubic } }
            z: 200
        }

        // ---------- 扫码登录 Modal Overlay ----------
        LoginModal {
            id: loginOverlay
            anchors.fill: parent
            backdropSource: mainBackdropHost
            visible: bridge.isLoginModalOpen || opacity > 0.001
            enabled: bridge.isLoginModalOpen
            opacity: bridge.isLoginModalOpen ? 1 : 0
            scale: bridge.isLoginModalOpen ? 1 : 0.97
            Behavior on opacity { NumberAnimation { duration: bridge.isLoginModalOpen ? 260 : 180; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }
            z: 300
        }

        // ---------- 加载提示（液态玻璃胶囊 + 平滑浮入浮出）----------
        Item {
            id: busyPill
            readonly property bool shown: bridge.busy && bridge.viewMode !== "search"
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: 56
            width: busyRow.implicitWidth + 26
            height: 32
            opacity: shown ? 1.0 : 0.0
            scale: shown ? 1.0 : 0.92
            visible: opacity > 0.01
            z: 390
            transform: Translate {
                y: busyPill.shown ? 0 : -8
                Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }

            GlassSurface {
                anchors.fill: parent
                radius: 16
                variant: "pill"
                active: true
            }
            RowLayout {
                id: busyRow
                anchors.centerIn: parent
                spacing: 8
                BusyIndicator {
                    running: busyPill.visible
                    width: 15
                    height: 15
                    padding: 0
                    palette.text: bridge.darkMode ? "white" : "#161618"
                }
                Text { text: "加载中…"; color: bridge.darkMode ? "#ffffff" : "#161618"; font.pixelSize: 12; font.weight: Font.DemiBold }
            }
        }

        // ---------- 弹性浮出提示胶囊 Toast ----------
        Item {
            id: toastBox
            readonly property bool shown: toastTimer.running && bridge.toastMessage.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 100
            height: 36
            width: toastRow.implicitWidth + 32
            opacity: shown ? 1.0 : 0.0
            scale: shown ? 1.0 : 0.90
            visible: opacity > 0.01
            z: 400
            transform: Translate {
                y: toastBox.shown ? 0 : 12
                Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            }
            Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutBack } }

            GlassSurface {
                anchors.fill: parent
                radius: 18
                variant: "pill"
                active: true
            }

            Row {
                id: toastRow
                anchors.centerIn: parent
                spacing: 8
                Rectangle {
                    width: 6; height: 6; radius: 3
                    anchors.verticalCenter: parent.verticalCenter
                    color: "#fa2d48"
                }
                Text {
                    id: toastText
                    anchors.verticalCenter: parent.verticalCenter
                    text: bridge.toastMessage
                    color: bridge.darkMode ? "#ffffff" : "#161618"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
            }

            Timer {
                id: toastTimer
                interval: 2500
                running: false
                repeat: false
            }

            Connections {
                target: bridge
                function onToastChanged(msg) {
                    if (msg) {
                        toastTimer.restart()
                    }
                }
            }
        }
    }
}
