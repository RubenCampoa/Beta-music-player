// 偏好设置页：顶部简洁横向分页栏 + 单层薄玻璃设置分组（无嵌套双侧栏、自然文案与真实拨动开关）。
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: root
    property var prefs: bridge.settings
    property var accountsData: bridge.accounts
    readonly property var tc: bridge.themeColors
    property int activeTab: 0 // 0=播放, 1=音效, 2=外观, 3=歌词, 4=账号, 5=通用
    property int displayedTab: 0
    property int tabDir: 1
    property real tabIndicatorX: 0
    property real tabIndicatorW: 30

    function switchTab(nextIdx) {
        if (nextIdx === activeTab) return
        tabDir = nextIdx > activeTab ? 1 : -1
        activeTab = nextIdx
        if (root.prefs && root.prefs.smoothAnimations === false) {
            tabSwitchAnim.stop()
            displayedTab = nextIdx
            tabStage.opacity = 1.0
            tabShift.x = 0
            return
        }
        tabSwitchAnim.restart()
    }

    SequentialAnimation {
        id: tabSwitchAnim
        ParallelAnimation {
            NumberAnimation { target: tabStage; property: "opacity"; to: 0.0; duration: 110; easing.type: Easing.OutCubic }
            NumberAnimation { target: tabShift; property: "x"; to: -root.tabDir * 14; duration: 110; easing.type: Easing.OutCubic }
        }
        ScriptAction {
            script: {
                root.displayedTab = root.activeTab
                tabShift.x = root.tabDir * 16
            }
        }
        ParallelAnimation {
            NumberAnimation { target: tabStage; property: "opacity"; to: 1.0; duration: 190; easing.type: Easing.OutCubic }
            NumberAnimation { target: tabShift; property: "x"; to: 0; duration: 220; easing.type: Easing.OutCubic }
        }
    }

    readonly property color glassDivider: bridge.darkMode ? "#0dffffff" : "#0b000000"

    readonly property var tabs: [
        { key: 0, label: "播放" },
        { key: 1, label: "音效" },
        { key: 2, label: "外观" },
        { key: 3, label: "歌词" },
        { key: 4, label: "账号" },
        { key: 5, label: "通用" }
    ]

    background: null
    padding: 0
    clip: true
    contentWidth: availableWidth
    contentHeight: mainCol.y + mainCol.implicitHeight + 116
    bottomPadding: 0
    onVisibleChanged: if (visible) contentY = 0
    ScrollBar.vertical: AppScrollBar {}
    SmoothWheel { flickable: root.contentItem }

    ColumnLayout {
        id: mainCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.availableWidth - 40, 820)
        y: 72
        spacing: 20

        // ============================================================
        // 顶部标题与简洁横向分页条（消除嵌套双侧栏）
        // ============================================================
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "偏好设置"
                    color: root.tc.textPrimary
                    font.pixelSize: 24
                    font.weight: Font.Bold
                }
                Item { Layout.fillWidth: true }
                Text {
                    visible: root.activeTab === 0 && !!bridge.currentAudioQuality
                    text: "当前输出：" + bridge.currentAudioQuality
                    color: root.tc.textMuted
                    font.pixelSize: 11
                }
            }

            // 横向极简标签栏（带平滑滑动 2px 底部指示条）
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 34

                Row {
                    id: tabStrip
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    spacing: 24

                    Repeater {
                        id: tabRep
                        model: root.tabs
                        delegate: Item {
                            id: tItem
                            required property var modelData
                            readonly property bool active: root.activeTab === modelData.key
                            width: tLbl.implicitWidth + 4
                            height: tabStrip.height

                            function syncIndicator() {
                                if (active && width > 0) {
                                    root.tabIndicatorX = x
                                    root.tabIndicatorW = width
                                }
                            }
                            onActiveChanged: syncIndicator()
                            onXChanged: syncIndicator()
                            onWidthChanged: syncIndicator()
                            Component.onCompleted: Qt.callLater(syncIndicator)

                            Text {
                                id: tLbl
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.top: parent.top
                                anchors.topMargin: 4
                                text: tItem.modelData.label
                                color: tItem.active ? root.tc.textPrimary : (tHit.containsMouse ? root.tc.textBody : root.tc.textMuted)
                                font.pixelSize: 13
                                font.weight: tItem.active ? Font.DemiBold : Font.Normal
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }

                            MouseArea {
                                id: tHit
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.switchTab(tItem.modelData.key)
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: root.glassDivider
                }

                // 平滑跟手滑动指示条
                Rectangle {
                    anchors.bottom: parent.bottom
                    x: root.tabIndicatorX
                    width: root.tabIndicatorW
                    height: 2
                    radius: 1
                    color: "#fa2d48"
                    Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                }
            }
        }

        // 分页内容区（带方向性平滑淡入淡出 + 轻滑过渡动画）
        ColumnLayout {
            id: tabStage
            Layout.fillWidth: true
            spacing: 0
            transform: Translate { id: tabShift; x: 0 }

        // --------------------------------------------------------
        // TAB 0: 播放
        // --------------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.displayedTab === 0
            spacing: 18

            GroupBlock {
                title: "音质与音源"

                SettingRow {
                    label: "优先播放音质"
                    desc: "平台不支持时自动向下兼容，切换后保留进度重载"
                    SegmentedControl {
                        currentKey: root.prefs.audioQuality || "high"
                        options: [
                            { key: "standard", label: "标准" },
                            { key: "high",     label: "极高" },
                            { key: "lossless", label: "无损" }
                        ]
                        onPicked: function(k) { bridge.set_audio_quality(k) }
                    }
                }

                RowDivider {}

                SettingRow {
                    label: "灰歌跨平台匹配"
                    desc: "遇到无版权或试听受限时，自动从另一平台寻找完整音源"
                    ToggleSwitch {
                        checked: root.prefs.crossPlatformFallback !== false
                        onToggled: bridge.set_setting("crossPlatformFallback", !(root.prefs.crossPlatformFallback !== false))
                    }
                }
            }

            GroupBlock {
                title: "播放行为"

                SettingRow {
                    label: "切歌淡入淡出"
                    desc: "曲目首尾柔和衔接，减少切歌突兀感"
                    SegmentedControl {
                        currentKey: String(bridge.crossfadeMs)
                        options: [
                            { key: "0",    label: "关闭" },
                            { key: "1500", label: "1.5s" },
                            { key: "3000", label: "3s" },
                            { key: "5000", label: "5s" }
                        ]
                        onPicked: function(k) { bridge.set_crossfade_ms(Number(k)) }
                    }
                }

                RowDivider {}

                SettingRow {
                    label: "播放时显示桌面歌词"
                    desc: "开始播放音乐后自动打开悬浮桌面歌词窗口"
                    ToggleSwitch {
                        checked: root.prefs.autoDesktopLyric === true
                        onToggled: bridge.set_setting("autoDesktopLyric", !(root.prefs.autoDesktopLyric === true))
                    }
                }
            }
        }

        // --------------------------------------------------------
        // TAB 1: 音效（声场 + 10 段均衡器）
        // --------------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.displayedTab === 1
            spacing: 18

            GroupBlock {
                title: "声场与声道"

                SettingRow {
                    label: "空间音效"
                    desc: "播放中实时生效，不中断当前曲目"
                    SegmentedControl {
                        currentKey: bridge.audioEffectMode
                        options: [
                            { key: "stereo",     label: "原声" },
                            { key: "wide",       label: "宽广" },
                            { key: "surround",   label: "3D 环绕" },
                            { key: "surround8d", label: "8D 动态" }
                        ]
                        onPicked: function(k) { bridge.set_audio_effect_mode(k) }
                    }
                }

                RowDivider {}

                SettingRow {
                    label: "左右声道平衡"
                    desc: "双击滑轨可快速居中"
                    RowLayout {
                        spacing: 10
                        Layout.preferredWidth: 250
                        Text { text: "L"; color: root.tc.textMuted; font.pixelSize: 10; font.bold: true }
                        Item {
                            Layout.fillWidth: true; Layout.preferredHeight: 22
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width; height: 4; radius: 2; color: root.tc.trackBg
                                Rectangle {
                                    readonly property real cx: parent.width * 0.5
                                    readonly property real hx: parent.width * ((bridge.channelBalance + 100) / 200.0)
                                    x: Math.min(cx, hx); width: Math.abs(hx - cx); height: parent.height; radius: 2; color: "#fa2d48"
                                }
                            }
                            Rectangle {
                                width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width, parent.width * ((bridge.channelBalance + 100) / 200.0) - width / 2))
                                color: "#ffffff"; border.width: 1; border.color: "#30000000"
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                preventStealing: true
                                function apply(mx) {
                                    var raw = Math.round(((Math.max(0, Math.min(1, mx / Math.max(1, width))) * 2) - 1) * 100)
                                    bridge.set_channel_balance(Math.abs(raw) <= 5 ? 0 : raw)
                                }
                                onPressed: apply(mouseX)
                                onPositionChanged: if (pressed) apply(mouseX)
                                onDoubleClicked: bridge.set_channel_balance(0)
                            }
                        }
                        Text { text: "R"; color: root.tc.textMuted; font.pixelSize: 10; font.bold: true }
                        Text {
                            text: bridge.channelBalance === 0 ? "0%" : ((bridge.channelBalance > 0 ? "+" : "") + bridge.channelBalance + "%")
                            color: root.tc.textMuted; font.pixelSize: 11; font.family: "Consolas"; Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight
                        }
                    }
                }
            }

            GroupBlock {
                title: "10 段均衡器"

                SettingRow {
                    label: "启用均衡器"
                    desc: "双击任意频段推子可单点归零"
                    RowLayout {
                        spacing: 10
                        SmallActionBtn {
                            text: "全部归零"
                            onClicked: bridge.reset_eq()
                        }
                        ToggleSwitch {
                            checked: bridge.eqEnabled
                            onToggled: bridge.set_eq_enabled(!bridge.eqEnabled)
                        }
                    }
                }

                RowDivider {}

                // 预设行（固定等宽，切换不跳动）
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 18; anchors.rightMargin: 18
                        spacing: 6
                        Repeater {
                            model: [
                                { id: "flat", label: "平坦" },
                                { id: "pop", label: "流行" },
                                { id: "vocal", label: "人声" },
                                { id: "bass", label: "低音" },
                                { id: "rock", label: "摇滚" },
                                { id: "jazz", label: "爵士" },
                                { id: "classical", label: "古典" },
                                { id: "acg", label: "二次元" }
                            ]
                            delegate: Item {
                                id: presetBtn
                                required property var modelData
                                readonly property bool active: bridge.eqPreset === modelData.id
                                Layout.preferredWidth: modelData.label.length >= 3 ? 58 : 46
                                Layout.preferredHeight: 28
                                GlassSurface {
                                    anchors.fill: parent
                                    radius: 8
                                    variant: presetBtn.active ? "accent" : "button"
                                    hovered: presetHit.containsMouse
                                    pressed: presetHit.pressed
                                }
                                Text {
                                    anchors.centerIn: parent; text: modelData.label
                                    color: presetBtn.active ? "#ffffff" : root.tc.textSecondary
                                    font.pixelSize: 11; font.weight: Font.Medium
                                }
                                MouseArea { id: presetHit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bridge.apply_eq_preset(modelData.id) }
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                }

                RowDivider {}

                // 10 段推子（绝对等宽定位 + preventStealing，零抽动）
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 196
                    opacity: bridge.eqEnabled ? 1.0 : 0.45

                    Item {
                        id: eqCanvas
                        anchors.fill: parent
                        anchors.leftMargin: 18; anchors.rightMargin: 18
                        anchors.topMargin: 14; anchors.bottomMargin: 12
                        readonly property real slotWidth: width / 10.0

                        Repeater {
                            model: ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
                            delegate: Item {
                                id: eqCol
                                required property int index
                                required property string modelData
                                readonly property real gainVal: (bridge.eqBands && index < bridge.eqBands.length) ? Number(bridge.eqBands[index]) : 0.0
                                x: index * eqCanvas.slotWidth
                                y: 0
                                width: eqCanvas.slotWidth
                                height: eqCanvas.height

                                Text {
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 16
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: (eqCol.gainVal > 0 ? "+" : "") + eqCol.gainVal.toFixed(1)
                                    color: Math.abs(eqCol.gainVal) > 0.1 ? "#fa2d48" : root.tc.textMuted
                                    font.pixelSize: 10
                                    font.family: "Consolas"
                                }

                                Item {
                                    anchors.top: parent.top
                                    anchors.topMargin: 24
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 24
                                    anchors.left: parent.left
                                    anchors.right: parent.right

                                    Rectangle {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: 4
                                        radius: 2
                                        color: root.tc.trackBg

                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 10
                                            height: 1
                                            color: root.tc.borderStrong
                                        }
                                        Rectangle {
                                            readonly property real midY: parent.height * 0.5
                                            readonly property real knobY: parent.height * ((12.0 - eqCol.gainVal) / 24.0)
                                            x: 0
                                            width: parent.width
                                            y: Math.min(midY, knobY)
                                            height: Math.abs(knobY - midY)
                                            radius: 2
                                            color: "#fa2d48"
                                        }
                                    }

                                    Rectangle {
                                        width: 13
                                        height: 13
                                        radius: 6.5
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: Math.max(0, Math.min(parent.height - height, parent.height * ((12.0 - eqCol.gainVal) / 24.0) - height * 0.5))
                                        color: "#ffffff"
                                        border.width: 1
                                        border.color: "#30000000"
                                    }

                                    MouseArea {
                                        id: faderMouse
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        preventStealing: true
                                        function setBand(my) {
                                            var db = 12.0 - Math.max(0, Math.min(1, my / Math.max(1, height))) * 24.0
                                            var snapped = Math.round(db * 2.0) / 2.0
                                            if (Math.abs(snapped) <= 0.45) snapped = 0.0
                                            if (Math.abs(snapped - eqCol.gainVal) >= 0.25)
                                                bridge.set_eq_band(eqCol.index, snapped)
                                        }
                                        onPressed: function(ev) { ev.accepted = true; setBand(ev.y) }
                                        onPositionChanged: function(ev) { if (pressed) setBand(ev.y) }
                                        onDoubleClicked: function(ev) { ev.accepted = true; bridge.set_eq_band(eqCol.index, 0.0) }
                                    }
                                }

                                Text {
                                    anchors.bottom: parent.bottom
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 16
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: eqCol.modelData
                                    color: root.tc.textSecondary
                                    font.pixelSize: 10
                                }
                            }
                        }
                    }
                }
            }
        }

        // --------------------------------------------------------
        // TAB 2: 外观
        // --------------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.displayedTab === 2
            spacing: 18

            GroupBlock {
                title: "界面外观"

                SettingRow {
                    label: "主题配色"
                    desc: "选择浅色、深色或随 Windows 系统自动切换"
                    SegmentedControl {
                        currentKey: bridge.themeMode
                        options: [
                            { key: "light",  label: "浅色" },
                            { key: "dark",   label: "深色" },
                            { key: "system", label: "跟随系统" }
                        ]
                        onPicked: function(k) { bridge.set_theme_mode(k) }
                    }
                }

                RowDivider {}

                SettingRow {
                    label: "全屏流体背景"
                    desc: "播放页按当前专辑封面主色调渲染动态背景"
                    ToggleSwitch {
                        checked: root.prefs.fluidBackground !== false
                        onToggled: bridge.set_setting("fluidBackground", !(root.prefs.fluidBackground !== false))
                    }
                }

                RowDivider {}

                SettingRow {
                    label: "界面过渡动效"
                    desc: "切换页面与打开面板时启用平滑动画"
                    ToggleSwitch {
                        checked: root.prefs.smoothAnimations !== false
                        onToggled: bridge.set_setting("smoothAnimations", !(root.prefs.smoothAnimations !== false))
                    }
                }
            }
        }

        // --------------------------------------------------------
        // TAB 3: 歌词
        // --------------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.displayedTab === 3
            spacing: 18

            GroupBlock {
                title: "全屏歌词显示"

                SettingRow {
                    label: "歌词弹性滚动"
                    desc: "切行时柔和缓冲滑动"
                    ToggleSwitch { checked: root.prefs.lyricAnimation !== false; onToggled: bridge.set_setting("lyricAnimation", !(root.prefs.lyricAnimation !== false)) }
                }
                RowDivider {}
                SettingRow {
                    label: "非当前行虚化"
                    desc: "柔化上下文歌词，突出正在演唱的一句"
                    ToggleSwitch { checked: root.prefs.lyricBlur !== false; onToggled: bridge.set_setting("lyricBlur", !(root.prefs.lyricBlur !== false)) }
                }
                RowDivider {}
                SettingRow {
                    label: "当前行微光"
                    desc: "为正在演唱的歌词添加柔和亮光"
                    ToggleSwitch { checked: root.prefs.lyricGlow !== false; onToggled: bridge.set_setting("lyricGlow", !(root.prefs.lyricGlow !== false)) }
                }
                RowDivider {}
                SettingRow {
                    label: "远离行渐隐"
                    desc: "距中心较远的歌词平滑缩小并降低透明度"
                    ToggleSwitch {
                        checked: root.prefs.lyricZoom !== false && root.prefs.lyricFade !== false
                        onToggled: {
                            var next = !(root.prefs.lyricZoom !== false && root.prefs.lyricFade !== false)
                            bridge.set_setting("lyricZoom", next)
                            bridge.set_setting("lyricFade", next)
                        }
                    }
                }
                RowDivider {}
                SettingRow {
                    label: "封面随动效果"
                    desc: "全屏播放时封面伴随轻微光影缩放"
                    ToggleSwitch { checked: root.prefs.artworkAnimation !== false; onToggled: bridge.set_setting("artworkAnimation", !(root.prefs.artworkAnimation !== false)) }
                }
                RowDivider {}
                SettingRow {
                    label: "流畅模式"
                    desc: "中低配设备推荐：保留背景效果，关闭其余歌词特效"
                    SmallActionBtn { text: "一键应用"; onClicked: bridge.apply_performance_preset() }
                }
            }
        }

        // --------------------------------------------------------
        // TAB 4: 账号
        // --------------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.displayedTab === 4
            spacing: 18

            GroupBlock {
                title: "音乐平台账号"
                AccountRow { platformKey: "netease"; platformLabel: "网易云音乐"; accent: "#fa2d48" }
                RowDivider {}
                AccountRow { platformKey: "qq"; platformLabel: "QQ 音乐"; accent: "#10b981" }
            }
        }

        // --------------------------------------------------------
        // TAB 5: 通用
        // --------------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.displayedTab === 5
            spacing: 18

            GroupBlock {
                title: "更新与存储"

                SettingRow {
                    label: "启动时检查更新"
                    desc: "自动检查 GitHub Release 新版本，不会静默下载"
                    ToggleSwitch { checked: root.prefs.autoCheckUpdate !== false; onToggled: bridge.set_setting("autoCheckUpdate", !(root.prefs.autoCheckUpdate !== false)) }
                }
                RowDivider {}
                SettingRow {
                    label: "检查新版本"
                    desc: "当前版本 v" + appVersion
                    SmallActionBtn { text: "立即检查"; primary: true; onClicked: bridge.check_for_updates() }
                }
                RowDivider {}
                SettingRow {
                    label: "清理本地缓存"
                    desc: "清除封面与歌单临时缓存，保留账号、喜欢列表与本地音乐"
                    SmallActionBtn { text: "清除缓存"; onClicked: bridge.clear_cache() }
                }
            }
        }
        }
    }

    // ============================================================
    // 简洁薄玻璃基础控件
    // ============================================================

    component GroupBlock: ColumnLayout {
        id: gb
        property string title: ""
        default property alias rows: innerCol.children
        Layout.fillWidth: true
        spacing: 8

        Text {
            Layout.leftMargin: 4
            text: gb.title
            color: root.tc.textMuted
            font.pixelSize: 12
            font.weight: Font.Medium
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: innerCol.implicitHeight

            GlassSurface {
                anchors.fill: parent
                radius: 13
                variant: "card"
            }

            ColumnLayout {
                id: innerCol
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 0
            }
        }
    }

    component RowDivider: Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: 18
        Layout.rightMargin: 18
        height: 1
        color: root.glassDivider
    }

    component SettingRow: Item {
        id: sRow
        property string label: ""
        property string desc: ""
        default property alias control: ctrlHost.children
        Layout.fillWidth: true
        Layout.preferredHeight: desc.length > 0 ? 60 : 50

        ColumnLayout {
            anchors.left: parent.left
            anchors.leftMargin: 18
            anchors.right: ctrlHost.left
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
                Layout.fillWidth: true
                text: sRow.label
                color: root.tc.textTitle
                font.pixelSize: 13
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: sRow.desc.length > 0
                text: sRow.desc
                color: root.tc.textMuted
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }

        RowLayout {
            id: ctrlHost
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
        }
    }

    // 真实原生拨动开关：清晰纯白圆钮 + 柔和轨道过渡
    component ToggleSwitch: Item {
        id: sw
        property bool checked: false
        signal toggled()
        Layout.preferredWidth: 40
        Layout.preferredHeight: 22
        implicitWidth: 40
        implicitHeight: 22

        Rectangle {
            anchors.fill: parent
            radius: 11
            color: sw.checked
                   ? (swHit.containsMouse ? "#e6324d" : "#fa2d48")
                   : (bridge.darkMode ? (swHit.containsMouse ? "#424248" : "#34343a")
                                      : (swHit.containsMouse ? "#c8c8d0" : "#d8d8df"))
            Behavior on color { ColorAnimation { duration: 150 } }
        }

        Rectangle {
            width: 18
            height: 18
            radius: 9
            y: 2
            x: sw.checked ? 20 : 2
            color: "#ffffff"
            border.color: "#18000000"
            border.width: 0.5
            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            id: swHit
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.toggled()
        }
    }

    component SegmentedControl: Item {
        id: seg
        property string currentKey: ""
        property var options: []
        signal picked(string key)
        implicitWidth: segRow.implicitWidth + 6
        implicitHeight: 30

        GlassSurface {
            anchors.fill: parent
            radius: 9
            variant: "inset"
        }

        Row {
            id: segRow
            anchors.centerIn: parent
            spacing: 2
            Repeater {
                model: seg.options
                delegate: Item {
                    id: segItem
                    required property var modelData
                    readonly property bool active: seg.currentKey === modelData.key
                    width: optTxt.implicitWidth + 20
                    height: 24

                    GlassSurface {
                        anchors.fill: parent
                        radius: 7
                        variant: "pill"
                        active: segItem.active
                        hovered: segHit.containsMouse
                        pressed: segHit.pressed
                        visible: segItem.active || segHit.containsMouse
                    }

                    Text {
                        id: optTxt
                        anchors.centerIn: parent
                        text: modelData.label
                        color: segItem.active ? root.tc.textTitle : root.tc.textSecondary
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                    MouseArea { id: segHit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: seg.picked(modelData.key) }
                }
            }
        }
    }

    component SmallActionBtn: Item {
        id: sab
        property string text: ""
        property bool primary: false
        signal clicked()
        implicitWidth: Math.max(64, sabTxt.implicitWidth + 24)
        implicitHeight: 30
        scale: sabMouse.pressed ? 0.96 : 1.0
        Behavior on scale { NumberAnimation { duration: 95; easing.type: Easing.OutCubic } }

        GlassSurface {
            anchors.fill: parent
            radius: 9
            variant: sab.primary ? "accent" : "button"
            hovered: sabMouse.containsMouse
            pressed: sabMouse.pressed
        }

        Text {
            id: sabTxt
            anchors.centerIn: parent
            text: sab.text
            color: sab.primary ? "#ffffff" : root.tc.textTitle
            font.pixelSize: 11
            font.weight: Font.Medium
        }
        MouseArea { id: sabMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sab.clicked() }
    }

    component AccountRow: Item {
        id: accRow
        property string platformKey: "netease"
        property string platformLabel: ""
        property color accent: "#fa2d48"
        readonly property bool isMain: bridge.platform === platformKey
        readonly property var acc: root.accountsData[platformKey] || ({})
        readonly property bool loggedIn: !!(acc && acc.nickname)
        Layout.fillWidth: true
        Layout.preferredHeight: 68

        Item {
            id: avatarWrap
            anchors.left: parent.left
            anchors.leftMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            width: 38
            height: 38

            Rectangle {
                anchors.fill: parent
                radius: 19
                visible: !accAvatar.visible
                color: Qt.rgba(accRow.accent.r, accRow.accent.g, accRow.accent.b, 0.14)
                AppIcon { anchors.centerIn: parent; name: "user"; color: accRow.accent; width: 16; height: 16 }
            }

            RoundedImage {
                id: accAvatar
                anchors.fill: parent
                radius: 19
                preferredSourceSize: 160
                source: accRow.loggedIn ? (accRow.acc.avatarUrl || "") : ""
                visible: source !== ""
                fallbackColor: "transparent"
            }
        }

        ColumnLayout {
            anchors.left: avatarWrap.right
            anchors.leftMargin: 12
            anchors.right: accBtnRow.left
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: accRow.platformLabel
                    color: root.tc.textTitle
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.fillWidth: true
                    visible: accRow.loggedIn
                    text: accRow.acc.nickname + (accRow.acc.vipActive ? (" · " + (accRow.acc.vipLabel || "VIP")) : "")
                    color: root.tc.textSecondary
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    visible: !accRow.loggedIn
                    text: "未登录"
                    color: root.tc.textMuted
                    font.pixelSize: 11
                }
            }

            Text {
                Layout.fillWidth: true
                visible: accRow.loggedIn && accRow.acc.vipActive && !!accRow.acc.vipExpireDate
                text: "会员有效期至 " + (accRow.acc.vipExpireDate || "")
                color: root.tc.textMuted
                font.pixelSize: 10
                elide: Text.ElideRight
            }
        }

        Row {
            id: accBtnRow
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            SmallActionBtn {
                width: 88
                height: 30
                text: accRow.isMain ? "当前主平台" : "设为主平台"
                primary: accRow.isMain
                onClicked: {
                    if (!accRow.isMain) {
                        bridge.set_platform(accRow.platformKey)
                        bridge.show_toast("已切换主平台为 " + accRow.platformLabel)
                    }
                }
            }

            SmallActionBtn {
                width: 58
                height: 30
                text: accRow.loggedIn ? "退出" : "登录"
                onClicked: {
                    if (accRow.loggedIn) bridge.logout(accRow.platformKey)
                    else { bridge.set_platform(accRow.platformKey); bridge.toggle_login_modal() }
                }
            }
        }
    }
}
