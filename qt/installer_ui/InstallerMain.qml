// Beta Music Player 安装向导 — 与主程序 1:1 统一的极简中性玻璃风格（深/浅双色可切、交通灯顶栏、顺滑切页动画、原生开关）
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 780
    height: 500
    minimumWidth: 780
    maximumWidth: 780
    minimumHeight: 500
    maximumHeight: 500
    visible: false
    title: "Beta Music Player 安装程序"
    color: darkMode ? "#161618" : "#f5f5f7"
    flags: Qt.Window | Qt.FramelessWindowHint

    // 0 = 准备安装, 1 = 安装选项, 2 = 正在安装, 3 = 安装完成
    property int currentPage: 0
    property int displayedPage: 0
    property int pageDir: 1
    property real smoothProgress: 0.0
    property bool darkMode: true

    readonly property color accent: "#fa2d48"
    readonly property color accentHover: "#ff3b56"
    readonly property color accentPressed: "#d9223b"

    readonly property color bgCanvas: darkMode ? "#161618" : "#f5f5f7"
    readonly property color bgSidebar: darkMode ? "#18181b" : "#fafafc"
    readonly property color cardFill: darkMode ? "#212125" : "#ffffff"
    readonly property color cardBorder: darkMode ? "#14ffffff" : "#12000000"
    readonly property color dividerColor: darkMode ? "#0effffff" : "#0b000000"
    readonly property color btnSecondary: darkMode ? "#26262b" : "#eeeef2"
    readonly property color btnSecondaryHover: darkMode ? "#303036" : "#e4e4ea"
    readonly property color insetFill: darkMode ? "#1b1b1f" : "#f2f2f5"

    readonly property color textPrimary: darkMode ? "#f2f2f4" : "#161618"
    readonly property color textSecondary: darkMode ? "#9a9aa4" : "#5e5e68"
    readonly property color textMuted: darkMode ? "#6c6c75" : "#8c8c96"

    function goPage(nextPage) {
        if (nextPage === currentPage) return
        pageDir = nextPage > currentPage ? 1 : -1
        currentPage = nextPage
        pageTransition.restart()
    }

    Behavior on smoothProgress {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    SequentialAnimation {
        id: pageTransition
        ParallelAnimation {
            NumberAnimation { target: pageStage; property: "opacity"; to: 0.0; duration: 120; easing.type: Easing.OutCubic }
            NumberAnimation { target: pageShift; property: "x"; to: -win.pageDir * 18; duration: 120; easing.type: Easing.OutCubic }
        }
        ScriptAction {
            script: {
                win.displayedPage = win.currentPage
                pageShift.x = win.pageDir * 20
            }
        }
        ParallelAnimation {
            NumberAnimation { target: pageStage; property: "opacity"; to: 1.0; duration: 210; easing.type: Easing.OutCubic }
            NumberAnimation { target: pageShift; property: "x"; to: 0; duration: 240; easing.type: Easing.OutCubic }
        }
    }

    Connections {
        target: installer
        function onProgressChanged() {
            win.smoothProgress = installer.progress
        }
        function onStateChanged() {
            if (installer.finished && win.currentPage !== 3) {
                win.smoothProgress = 1.0
                completeDelayTimer.restart()
            }
        }
    }

    Timer {
        id: completeDelayTimer
        interval: 300
        repeat: false
        onTriggered: win.goPage(3)
    }

    // 顶部拖动区
    MouseArea {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 48
        z: 10
        onPressed: installer.startWindowDrag()
    }

    // 外壳极细边框
    Rectangle {
        anchors.fill: parent
        color: win.bgCanvas
        border.color: win.cardBorder
        border.width: 1
        Behavior on color { ColorAnimation { duration: 200 } }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // ============================================================
            // 左侧栏（208px）：与主程序 Sidebar.qml 视觉一致
            // ============================================================
            Rectangle {
                Layout.preferredWidth: 208
                Layout.fillHeight: true
                color: win.bgSidebar
                Behavior on color { ColorAnimation { duration: 200 } }

                MouseArea {
                    anchors.fill: parent
                    onPressed: installer.startWindowDrag()
                }

                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: 1
                    color: win.dividerColor
                }

                // 顶部 macOS 风格交通灯（与主程序一致）
                Row {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.leftMargin: 18
                    anchors.topMargin: 18
                    spacing: 8
                    z: 20

                    TrafficDot {
                        dotColor: "#ff736a"
                        enabled: !installer.installing
                        onClicked: installer.closeWindow()
                    }
                    TrafficDot {
                        dotColor: "#f5c45b"
                        onClicked: installer.minimizeWindow()
                    }
                    TrafficDot {
                        dotColor: win.darkMode ? "#323238" : "#d8d8df"
                        enabled: false
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    anchors.topMargin: 56
                    anchors.bottomMargin: 18
                    spacing: 0

                    // 应用图标 + 名称
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 6
                        Layout.bottomMargin: 20
                        spacing: 10

                        Image {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            source: Qt.resolvedUrl("app-icon.png")
                            sourceSize.width: 96
                            sourceSize.height: 96
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: "Beta Music"
                                color: win.textPrimary
                                font.family: "Microsoft YaHei UI"
                                font.pixelSize: 14
                                font.weight: Font.Bold
                            }
                            Text {
                                text: "v" + appVersion
                                color: win.textMuted
                                font.family: "Microsoft YaHei UI"
                                font.pixelSize: 11
                            }
                        }
                    }

                    Text {
                        Layout.leftMargin: 10
                        Layout.bottomMargin: 6
                        text: "安装步骤"
                        color: win.textMuted
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }

                    // 左侧步骤胶囊（与主程序侧栏选中态完全统一）
                    Repeater {
                        model: [
                            { idx: 0, icon: "home",     label: "准备安装" },
                            { idx: 1, icon: "settings", label: "安装选项" },
                            { idx: 2, icon: "disc",     label: "写入文件" },
                            { idx: 3, icon: "check",    label: "安装完成" }
                        ]
                        delegate: Rectangle {
                            id: stepPill
                            required property var modelData
                            readonly property bool active: win.currentPage === modelData.idx
                            readonly property bool passed: win.currentPage > modelData.idx
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            Layout.bottomMargin: 2
                            radius: 10
                            color: active
                                   ? (win.darkMode ? "#16ffffff" : "#0e1e293b")
                                   : "transparent"
                            Behavior on color { ColorAnimation { duration: 150 } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 11
                                anchors.rightMargin: 11
                                spacing: 10

                                AppIcon {
                                    name: stepPill.passed ? "check" : stepPill.modelData.icon
                                    width: 15
                                    height: 15
                                    strokeWidth: stepPill.active || stepPill.passed ? 2.1 : 1.75
                                    color: stepPill.active ? win.accent
                                         : (stepPill.passed ? "#10b981" : win.textMuted)
                                    Behavior on color { ColorAnimation { duration: 150 } }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: stepPill.modelData.label
                                    color: stepPill.active ? win.accent
                                         : (stepPill.passed ? win.textSecondary : win.textMuted)
                                    font.family: "Microsoft YaHei UI"
                                    font.pixelSize: 13
                                    font.weight: stepPill.active ? Font.DemiBold : Font.Normal
                                    Behavior on color { ColorAnimation { duration: 150 } }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        Layout.bottomMargin: 10
                        height: 1
                        color: win.dividerColor
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        spacing: 3
                        Text {
                            text: installer.isUpgrade ? "覆盖升级 · 保留本地数据" : "单用户安装 · 免管理员"
                            color: win.textSecondary
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 11
                        }
                        Text {
                            text: "Windows 10 / 11 (x64)"
                            color: win.textMuted
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 10
                        }
                    }
                }
            }

            // ============================================================
            // 右侧主舞台：顺滑切页容器 + 顶部主题切换圆钮
            // ============================================================
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                // 右上角明暗主题切换圆钮（与主程序 TitleBar 保持一致）
                Rectangle {
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 14
                    anchors.rightMargin: 18
                    width: 30
                    height: 30
                    radius: 15
                    z: 20
                    color: themeToggleMouse.containsMouse ? win.btnSecondaryHover : win.btnSecondary
                    border.color: win.cardBorder
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 130 } }

                    AppIcon {
                        anchors.centerIn: parent
                        name: win.darkMode ? "sun" : "moon"
                        color: win.darkMode ? "#d4d4dc" : "#5a5a64"
                        width: 14
                        height: 14
                    }
                    MouseArea {
                        id: themeToggleMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.darkMode = !win.darkMode
                    }
                }

                Item {
                    id: pageStage
                    anchors.fill: parent
                    anchors.leftMargin: 36
                    anchors.rightMargin: 36
                    anchors.topMargin: 52
                    anchors.bottomMargin: 28
                    transform: Translate { id: pageShift; x: 0 }

                    // ----------------------------------------------------
                    // PAGE 0: 准备安装
                    // ----------------------------------------------------
                    ColumnLayout {
                        anchors.fill: parent
                        visible: win.displayedPage === 0
                        spacing: 0

                        Text {
                            text: installer.isUpgrade ? "升级 Beta Music Player" : "安装 Beta Music Player"
                            color: win.textPrimary
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 24
                            font.weight: Font.Bold
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.topMargin: 8
                            text: installer.isUpgrade
                                  ? "检测到本机已有旧版本，将原地升级至 v" + appVersion + " 并自动保留你的歌单、收藏与设置。"
                                  : "双平台原生桌面音乐播放器，支持逐字歌词、10 段均衡器与实时空间音效。"
                            color: win.textSecondary
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                            lineHeight: 1.5
                        }

                        // 单层薄玻璃摘要卡（与主程序设置卡片风格统一）
                        GlassCard {
                            Layout.fillWidth: true
                            Layout.topMargin: 24

                            InfoRow {
                                label: "安装位置"
                                value: installer.installDir
                                mono: true
                            }
                            CardDivider {}
                            InfoRow {
                                label: "安装方式"
                                value: installer.isUpgrade ? "覆盖升级（保留配置）" : "全新安装"
                            }
                            CardDivider {}
                            InfoRow {
                                label: "可用空间"
                                value: installer.availableSpaceText
                                valueColor: installer.hasEnoughSpace ? win.textSecondary : win.accent
                            }
                        }

                        Item { Layout.fillHeight: true }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            SecondaryPillButton {
                                text: "自定义安装选项"
                                onClicked: win.goPage(1)
                            }

                            Item { Layout.fillWidth: true }

                            PrimaryPillButton {
                                text: installer.isUpgrade ? "立即升级" : "立即安装"
                                enabled: installer.hasEnoughSpace
                                onClicked: {
                                    win.goPage(2)
                                    installer.startInstall()
                                }
                            }
                        }
                    }

                    // ----------------------------------------------------
                    // PAGE 1: 安装选项
                    // ----------------------------------------------------
                    ColumnLayout {
                        anchors.fill: parent
                        visible: win.displayedPage === 1
                        spacing: 0

                        Text {
                            text: "安装选项"
                            color: win.textPrimary
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 22
                            font.weight: Font.Bold
                        }

                        Text {
                            Layout.topMargin: 6
                            text: "选择安装目录与快捷方式偏好"
                            color: win.textSecondary
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 12
                        }

                        // 目标路径卡片
                        GlassCard {
                            Layout.fillWidth: true
                            Layout.topMargin: 20

                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 74

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 16
                                    anchors.topMargin: 12
                                    anchors.bottomMargin: 12
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: "目标文件夹"
                                            color: win.textPrimary
                                            font.family: "Microsoft YaHei UI"
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: installer.availableSpaceText
                                            color: installer.hasEnoughSpace ? win.textMuted : win.accent
                                            font.family: "Microsoft YaHei UI"
                                            font.pixelSize: 11
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 32
                                            radius: 8
                                            color: win.insetFill
                                            border.color: win.cardBorder
                                            border.width: 1

                                            Text {
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                text: installer.installDir
                                                color: win.textPrimary
                                                font.family: "Consolas"
                                                font.pixelSize: 11
                                                elide: Text.ElideMiddle
                                            }
                                        }

                                        SecondaryPillButton {
                                            text: "浏览…"
                                            compact: true
                                            onClicked: installer.browseInstallDir()
                                        }
                                    }
                                }
                            }
                        }

                        // 开关选项卡片（与主程序 SettingsView 风格 1:1 一致）
                        GlassCard {
                            Layout.fillWidth: true
                            Layout.topMargin: 14

                            SwitchOptionRow {
                                label: "创建桌面快捷方式"
                                desc: "在桌面生成启动图标"
                                checked: installer.createDesktopShortcut
                                onToggled: installer.createDesktopShortcut = !installer.createDesktopShortcut
                            }
                            CardDivider {}
                            SwitchOptionRow {
                                label: "添加到开始菜单"
                                desc: "便于通过 Windows 搜索快速打开"
                                checked: installer.createStartMenuShortcut
                                onToggled: installer.createStartMenuShortcut = !installer.createStartMenuShortcut
                            }
                        }

                        Item { Layout.fillHeight: true }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            SecondaryPillButton {
                                text: "返回"
                                onClicked: win.goPage(0)
                            }

                            Item { Layout.fillWidth: true }

                            PrimaryPillButton {
                                text: installer.isUpgrade ? "开始升级" : "开始安装"
                                enabled: installer.hasEnoughSpace
                                onClicked: {
                                    win.goPage(2)
                                    installer.startInstall()
                                }
                            }
                        }
                    }

                    // ----------------------------------------------------
                    // PAGE 2: 写入文件（安装中）
                    // ----------------------------------------------------
                    ColumnLayout {
                        anchors.fill: parent
                        visible: win.displayedPage === 2
                        spacing: 0

                        Text {
                            text: installer.hasError ? "安装未能完成" : (installer.isUpgrade ? "正在升级…" : "正在安装…")
                            color: win.textPrimary
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 22
                            font.weight: Font.Bold
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.topMargin: 6
                            text: installer.hasError ? installer.errorMessage : (installer.statusText || "正在准备文件…")
                            color: installer.hasError ? win.accent : win.textSecondary
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }

                        // 进度卡片
                        GlassCard {
                            Layout.fillWidth: true
                            Layout.topMargin: 22

                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 82

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            Layout.fillWidth: true
                                            text: installer.currentDetail || installer.installDir
                                            color: win.textMuted
                                            font.family: "Consolas"
                                            font.pixelSize: 11
                                            elide: Text.ElideMiddle
                                        }
                                        Text {
                                            text: Math.round(win.smoothProgress * 100) + "%"
                                            color: win.textPrimary
                                            font.family: "Consolas"
                                            font.pixelSize: 12
                                            font.bold: true
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 6
                                        radius: 3
                                        color: win.darkMode ? "#26ffffff" : "#16000000"

                                        Rectangle {
                                            width: parent.width * Math.max(0.02, Math.min(1.0, win.smoothProgress))
                                            height: parent.height
                                            radius: 3
                                            color: installer.hasError ? "#ef4444" : win.accent
                                        }
                                    }
                                }
                            }
                        }

                        // 阶段明细卡
                        GlassCard {
                            Layout.fillWidth: true
                            Layout.topMargin: 14

                            StageRow { label: "校验安装目录与权限"; done: installer.currentStage > 0; active: installer.currentStage === 0 && !installer.hasError }
                            CardDivider {}
                            StageRow { label: "解压主程序与音频运行库"; done: installer.currentStage > 1; active: installer.currentStage === 1 && !installer.hasError }
                            CardDivider {}
                            StageRow { label: "写入快捷方式与系统注册项"; done: installer.currentStage > 2 || installer.finished; active: installer.currentStage === 2 && !installer.hasError }
                        }

                        Item { Layout.fillHeight: true }

                        RowLayout {
                            Layout.fillWidth: true
                            visible: installer.hasError
                            Item { Layout.fillWidth: true }
                            SecondaryPillButton {
                                text: "返回重试"
                                onClicked: win.goPage(1)
                            }
                        }
                    }

                    // ----------------------------------------------------
                    // PAGE 3: 安装完成
                    // ----------------------------------------------------
                    ColumnLayout {
                        anchors.fill: parent
                        visible: win.displayedPage === 3
                        spacing: 0

                        RowLayout {
                            spacing: 12
                            Rectangle {
                                Layout.preferredWidth: 36
                                Layout.preferredHeight: 36
                                radius: 18
                                color: "#1c10b981"
                                AppIcon { anchors.centerIn: parent; name: "check"; color: "#10b981"; width: 18; height: 18; strokeWidth: 2.4 }
                            }
                            ColumnLayout {
                                spacing: 2
                                Text {
                                    text: installer.isUpgrade ? "升级已完成" : "安装已完成"
                                    color: win.textPrimary
                                    font.family: "Microsoft YaHei UI"
                                    font.pixelSize: 22
                                    font.weight: Font.Bold
                                }
                                Text {
                                    text: "Beta Music Player v" + appVersion + " 已准备就绪"
                                    color: win.textSecondary
                                    font.family: "Microsoft YaHei UI"
                                    font.pixelSize: 12
                                }
                            }
                        }

                        GlassCard {
                            Layout.fillWidth: true
                            Layout.topMargin: 24

                            InfoRow {
                                label: "安装路径"
                                value: installer.installDir
                                mono: true
                            }
                            CardDivider {}
                            SwitchOptionRow {
                                label: "完成后立即启动"
                                desc: "关闭向导并打开 Beta Music Player"
                                checked: installer.launchAfterInstall
                                onToggled: installer.launchAfterInstall = !installer.launchAfterInstall
                            }
                        }

                        Item { Layout.fillHeight: true }

                        RowLayout {
                            Layout.fillWidth: true
                            Item { Layout.fillWidth: true }
                            PrimaryPillButton {
                                text: installer.launchAfterInstall ? "完成并启动" : "完成"
                                onClicked: {
                                    if (installer.launchAfterInstall)
                                        installer.launchInstalledAppAndQuit()
                                    else
                                        installer.finishAndQuit()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ============================================================
    // 统一薄玻璃基础组件（对齐主程序视觉体系）
    // ============================================================

    component TrafficDot: Rectangle {
        id: td
        property color dotColor: "#ff736a"
        signal clicked()
        width: 12
        height: 12
        radius: 6
        color: dotColor
        opacity: enabled ? (tdMouse.containsMouse ? 1.0 : 0.88) : 0.45
        scale: tdMouse.pressed ? 0.90 : 1.0
        Behavior on scale { NumberAnimation { duration: 90 } }
        MouseArea {
            id: tdMouse
            anchors.fill: parent
            enabled: td.enabled
            hoverEnabled: true
            cursorShape: td.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: td.clicked()
        }
    }

    component GlassCard: Rectangle {
        default property alias content: cardCol.data
        Layout.preferredHeight: cardCol.implicitHeight
        radius: 13
        color: win.cardFill
        border.color: win.cardBorder
        border.width: 1
        clip: true
        Behavior on color { ColorAnimation { duration: 180 } }

        ColumnLayout {
            id: cardCol
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 0
        }
    }

    component CardDivider: Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: 16
        Layout.rightMargin: 16
        height: 1
        color: win.dividerColor
    }

    component InfoRow: Item {
        id: iRow
        property string label: ""
        property string value: ""
        property bool mono: false
        property color valueColor: win.textSecondary
        Layout.fillWidth: true
        Layout.preferredHeight: 44

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 16

            Text {
                text: iRow.label
                color: win.textPrimary
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 12
                font.weight: Font.Medium
                Layout.preferredWidth: 74
            }
            Text {
                Layout.fillWidth: true
                text: iRow.value
                color: iRow.valueColor
                font.family: iRow.mono ? "Consolas" : "Microsoft YaHei UI"
                font.pixelSize: 11
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideMiddle
            }
        }
    }

    component SwitchOptionRow: Item {
        id: sOpt
        property string label: ""
        property string desc: ""
        property bool checked: true
        signal toggled()
        Layout.fillWidth: true
        Layout.preferredHeight: 56

        ColumnLayout {
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.right: swWrap.left
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
                text: sOpt.label
                color: win.textPrimary
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 12
                font.weight: Font.Medium
            }
            Text {
                text: sOpt.desc
                color: win.textMuted
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 11
            }
        }

        Item {
            id: swWrap
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            width: 40
            height: 22

            Rectangle {
                anchors.fill: parent
                radius: 11
                color: sOpt.checked ? win.accent : (win.darkMode ? "#34343a" : "#d8d8df")
                Behavior on color { ColorAnimation { duration: 150 } }
            }
            Rectangle {
                width: 18; height: 18; radius: 9; y: 2
                x: sOpt.checked ? 20 : 2
                color: "#ffffff"
                border.color: "#18000000"
                border.width: 0.5
                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: sOpt.toggled()
        }
    }

    component StageRow: Item {
        id: stRow
        property string label: ""
        property bool done: false
        property bool active: false
        Layout.fillWidth: true
        Layout.preferredHeight: 42

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 10

            Rectangle {
                Layout.preferredWidth: 16
                Layout.preferredHeight: 16
                radius: 8
                color: stRow.done ? "#1c10b981" : (stRow.active ? "#22fa2d48" : "transparent")
                border.color: stRow.done ? "#10b981" : (stRow.active ? win.accent : win.textMuted)
                border.width: stRow.done ? 0 : 1.2
                AppIcon {
                    anchors.centerIn: parent
                    visible: stRow.done
                    name: "check"
                    color: "#10b981"
                    width: 11
                    height: 11
                }
                Rectangle {
                    anchors.centerIn: parent
                    visible: stRow.active && !stRow.done
                    width: 6; height: 6; radius: 3
                    color: win.accent
                }
            }

            Text {
                Layout.fillWidth: true
                text: stRow.label
                color: stRow.active ? win.textPrimary : (stRow.done ? win.textSecondary : win.textMuted)
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 12
                font.weight: stRow.active ? Font.Medium : Font.Normal
            }

            Text {
                text: stRow.done ? "完成" : (stRow.active ? "进行中" : "")
                color: stRow.done ? "#10b981" : win.accent
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 11
            }
        }
    }

    component PrimaryPillButton: Rectangle {
        id: pBtn
        property string text: ""
        signal clicked()
        implicitWidth: Math.max(114, pBtnLbl.implicitWidth + 36)
        implicitHeight: 36
        radius: 18
        opacity: enabled ? 1.0 : 0.45
        color: pBtnMouse.pressed ? win.accentPressed : (pBtnMouse.containsMouse ? win.accentHover : win.accent)
        scale: pBtnMouse.pressed ? 0.96 : 1.0
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 95; easing.type: Easing.OutCubic } }

        Text {
            id: pBtnLbl
            anchors.centerIn: parent
            text: pBtn.text
            color: "#ffffff"
            font.family: "Microsoft YaHei UI"
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }

        MouseArea {
            id: pBtnMouse
            anchors.fill: parent
            enabled: pBtn.enabled
            hoverEnabled: true
            cursorShape: pBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: pBtn.clicked()
        }
    }

    component SecondaryPillButton: Rectangle {
        id: sBtn
        property string text: ""
        property bool compact: false
        signal clicked()
        implicitWidth: compact ? Math.max(66, sBtnLbl.implicitWidth + 24) : Math.max(96, sBtnLbl.implicitWidth + 30)
        implicitHeight: compact ? 32 : 36
        radius: compact ? 8 : 18
        color: sBtnMouse.containsMouse ? win.btnSecondaryHover : win.btnSecondary
        border.color: win.cardBorder
        border.width: 1
        scale: sBtnMouse.pressed ? 0.96 : 1.0
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 95; easing.type: Easing.OutCubic } }

        Text {
            id: sBtnLbl
            anchors.centerIn: parent
            text: sBtn.text
            color: win.textPrimary
            font.family: "Microsoft YaHei UI"
            font.pixelSize: 12
            font.weight: Font.Medium
        }

        MouseArea {
            id: sBtnMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sBtn.clicked()
        }
    }
}
