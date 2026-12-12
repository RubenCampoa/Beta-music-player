import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects

ApplicationWindow {
    id: win
    width: 840
    height: 580
    minimumWidth: 840
    maximumWidth: 840
    minimumHeight: 580
    maximumHeight: 580
    visible: false
    title: "Beta Music Player 安装向导"
    color: "#f8fafc"
    flags: Qt.Window | Qt.FramelessWindowHint

    // 0 = 欢迎页, 1 = 自定义选项, 2 = 正在安装, 3 = 安装完成
    property int currentPage: 0
    property bool entranceReady: false
    property real smoothProgress: 0.0

    Behavior on smoothProgress {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    Component.onCompleted: {
        entranceTimer.start()
    }

    Timer {
        id: entranceTimer
        interval: 40
        repeat: false
        onTriggered: win.entranceReady = true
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
        interval: 420
        repeat: false
        onTriggered: {
            win.currentPage = 3
            confettiTrigger.restart()
        }
    }

    // 1. 持续平滑流动的浅色氛围背景（与主程序 FluidBackground 同源的轻盈质感）
    Item {
        id: ambientCanvas
        anchors.fill: parent
        clip: true

        property real t: 0
        FrameAnimation {
            running: win.visible
            onTriggered: ambientCanvas.t += Math.min(frameTime, 0.05) * 0.45
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#fdfdff" }
                GradientStop { position: 0.55; color: "#f6f8fc" }
                GradientStop { position: 1.0; color: "#eef2f8" }
            }
        }

        // 漂浮柔光色斑 1：主色玫瑰红
        Rectangle {
            width: 440; height: 440; radius: 220
            x: -110 + Math.sin(ambientCanvas.t * 0.85) * 44
            y: -140 + Math.cos(ambientCanvas.t * 0.62) * 32
            color: "#1dff2d55"
            layer.enabled: true
            layer.effect: MultiEffect { blurEnabled: true; blurMax: 64; blur: 1.0 }
        }

        // 漂浮柔光色斑 2：柔珊瑚粉
        Rectangle {
            width: 420; height: 420; radius: 210
            x: parent.width - 280 + Math.cos(ambientCanvas.t * 0.72) * 48
            y: parent.height - 250 + Math.sin(ambientCanvas.t * 0.54) * 34
            color: "#1cff6b8b"
            layer.enabled: true
            layer.effect: MultiEffect { blurEnabled: true; blurMax: 64; blur: 1.0 }
        }

        // 漂浮柔光色斑 3：晴空淡蓝
        Rectangle {
            width: 360; height: 360; radius: 180
            x: parent.width * 0.42 + Math.sin(ambientCanvas.t * 0.65 + 1.8) * 52
            y: -120 + Math.cos(ambientCanvas.t * 0.48 + 1.1) * 28
            color: "#1838bdf8"
            layer.enabled: true
            layer.effect: MultiEffect { blurEnabled: true; blurMax: 64; blur: 1.0 }
        }
    }

    // 外层微边框
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.color: "#181f2937"
        border.width: 1
        z: 99
    }

    // 2. 顶部极简标题栏 + 动态步骤指示器
    Item {
        id: titleBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 54
        z: 20

        MouseArea {
            anchors.fill: parent
            onPressed: installer.startWindowDrag()
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 22
            anchors.rightMargin: 16
            spacing: 12

            // 左侧小图标与标题
            RowLayout {
                spacing: 9
                Image {
                    Layout.preferredWidth: 22
                    Layout.preferredHeight: 22
                    source: Qt.resolvedUrl("app-icon.png")
                    sourceSize.width: 44
                    sourceSize.height: 44
                    smooth: true
                    mipmap: true
                }
                Text {
                    text: "Beta Music Player"
                    color: "#18202d"
                    font.family: "Microsoft YaHei UI"
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    Layout.preferredWidth: verBadgeText.implicitWidth + 14
                    Layout.preferredHeight: 20
                    radius: 10
                    color: "#14ff2d55"
                    Text {
                        id: verBadgeText
                        anchors.centerIn: parent
                        text: "v" + appVersion
                        color: "#ff2d55"
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // 右上角窗口控制按钮
            RowLayout {
                spacing: 6
                WindowButton {
                    iconText: "─"
                    onClicked: installer.minimizeWindow()
                }
                WindowButton {
                    iconText: "✕"
                    danger: true
                    enabled: !installer.installing
                    opacity: installer.installing ? 0.35 : 1.0
                    onClicked: installer.closeWindow()
                }
            }
        }

        // 真正几何居中的步骤胶囊条（不受左右控件宽度差影响）
        Rectangle {
            anchors.centerIn: parent
            width: stepRow.implicitWidth + 14
            height: 28
            radius: 14
            color: "#a8ffffff"
            border.color: "#141f2937"

            RowLayout {
                id: stepRow
                anchors.centerIn: parent
                spacing: 4

                Repeater {
                    model: ["欢迎", "选项", "安装", "完成"]
                    delegate: Rectangle {
                        readonly property bool active: win.currentPage === index
                        readonly property bool passed: win.currentPage > index
                        Layout.preferredWidth: stepLabel.implicitWidth + 18
                        Layout.preferredHeight: 22
                        radius: 11
                        color: active ? "#ff2d55" : (passed ? "#14ff2d55" : "transparent")
                        Behavior on color { ColorAnimation { duration: 240 } }

                        Text {
                            id: stepLabel
                            anchors.centerIn: parent
                            text: passed ? ("✓ " + modelData) : modelData
                            color: active ? "#ffffff" : (passed ? "#ff2d55" : "#8c96a6")
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 11
                            font.weight: active ? Font.Bold : Font.Medium
                            Behavior on color { ColorAnimation { duration: 220 } }
                        }
                    }
                }
            }
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: "#101f2937"
        }
    }

    // 3. 主页面切换视口（横向滑动 + 轻微缩放 + 淡入淡出）
    Item {
        id: pageViewport
        anchors.top: titleBar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true

        // ============================================================
        // PAGE 0: 欢迎页 (Welcome)
        // ============================================================
        WizardPage {
            pageIndex: 0
            currentPage: win.currentPage

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 48
                anchors.rightMargin: 48
                anchors.topMargin: 28
                anchors.bottomMargin: 30
                spacing: 0

                Item { Layout.fillHeight: true; Layout.maximumHeight: 16 }

                // 顶部呼吸光环 + 浮动应用图标
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 136
                    Layout.preferredHeight: 112

                    // 声波扩散环 1
                    Rectangle {
                        id: ripple1
                        anchors.centerIn: parent
                        width: 96; height: 96; radius: 48
                        color: "transparent"
                        border.color: "#ff2d55"
                        border.width: 1.5
                        property real phase: 0
                        scale: 0.92 + phase * 0.65
                        opacity: (1.0 - phase) * 0.32
                        NumberAnimation on phase {
                            from: 0; to: 1; duration: 2800
                            loops: Animation.Infinite
                            running: win.visible && win.currentPage === 0
                            easing.type: Easing.OutCubic
                        }
                    }

                    // 声波扩散环 2（错峰 1400ms）
                    Rectangle {
                        id: ripple2
                        anchors.centerIn: parent
                        width: 96; height: 96; radius: 48
                        color: "transparent"
                        border.color: "#ff6b8b"
                        border.width: 1.5
                        property real phase: 0.5
                        scale: 0.92 + phase * 0.65
                        opacity: (1.0 - phase) * 0.26
                        SequentialAnimation on phase {
                            loops: Animation.Infinite
                            running: win.visible && win.currentPage === 0
                            NumberAnimation { from: 0.5; to: 1.0; duration: 1400; easing.type: Easing.OutCubic }
                            NumberAnimation { from: 0.0; to: 0.5; duration: 1400; easing.type: Easing.Linear }
                        }
                    }

                    // 柔和底影
                    Rectangle {
                        anchors.centerIn: iconCard
                        width: 82; height: 82; radius: 22
                        color: "#40ff2d55"
                        layer.enabled: true
                        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: 0.85 }
                    }

                    // 悬浮图标本体
                    Item {
                        id: iconCard
                        anchors.centerIn: parent
                        width: 86; height: 86
                        opacity: win.entranceReady ? 1 : 0
                        scale: win.entranceReady ? 1.0 : 0.72
                        transform: Translate {
                            y: Math.sin(ambientCanvas.t * 2.4) * 3.5
                        }
                        Behavior on opacity { NumberAnimation { duration: 480; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 580; easing.type: Easing.OutBack } }

                        Rectangle {
                            anchors.fill: parent
                            radius: 22
                            color: "#ffffff"
                            border.color: "#221f2937"
                        }
                        Image {
                            anchors.fill: parent
                            anchors.margins: 5
                            source: Qt.resolvedUrl("app-icon.png")
                            sourceSize.width: 160
                            sourceSize.height: 160
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                        }
                    }
                }

                // 标题与副标题（错峰入场，整宽居中）
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 14
                    spacing: 8
                    opacity: win.entranceReady ? 1 : 0
                    transform: Translate {
                        y: win.entranceReady ? 0 : 18
                        Behavior on y { NumberAnimation { duration: 520; easing.type: Easing.OutQuint } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 520; easing.type: Easing.OutCubic } }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: "欢迎使用 Beta Music Player"
                        color: "#18202d"
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 28
                        font.weight: Font.ExtraBold
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: "轻盈纯粹的 Windows 双平台桌面音乐播放器 · 原生 Qt 60FPS 动效体验"
                        color: "#6b7280"
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 13
                    }
                }

                // 3 项核心特性磨砂胶囊
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 26
                    spacing: 14
                    opacity: win.entranceReady ? 1 : 0
                    transform: Translate {
                        y: win.entranceReady ? 0 : 24
                        Behavior on y { NumberAnimation { duration: 640; easing.type: Easing.OutQuint } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 640; easing.type: Easing.OutCubic } }

                    FeatureCard {
                        Layout.fillWidth: true
                        iconName: "music"
                        title: "网易云 & QQ 双平台"
                        desc: "歌单收藏同步，支持无损音质自动择优"
                    }
                    FeatureCard {
                        Layout.fillWidth: true
                        iconName: "sparkles"
                        title: "流体背景 & 逐字歌词"
                        desc: "封面动态取色渐变，全屏与悬浮桌面歌词"
                    }
                    FeatureCard {
                        Layout.fillWidth: true
                        iconName: "headphones"
                        title: "3D 环绕与双声道 DSP"
                        desc: "独立实时音频线程，丝滑无卡顿空间音效"
                    }
                }

                Item { Layout.fillHeight: true }

                // 底部提示 + 主操作按钮（严格水平居中）
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    opacity: win.entranceReady ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 720; easing.type: Easing.OutCubic } }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 44
                        Row {
                            anchors.centerIn: parent
                            spacing: 12

                            PrimaryButton {
                                text: installer.isUpgrade ? "一键覆盖升级  →" : "快速安装  →"
                                width: 210
                                height: 44
                                shimmer: true
                                onClicked: {
                                    win.currentPage = 2
                                    installer.startInstall()
                                }
                            }

                            SecondaryButton {
                                text: "自定义路径与选项"
                                width: 162
                                height: 44
                                onClicked: win.currentPage = 1
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: installer.isUpgrade
                              ? ("检测到已安装旧版本，将升级至 " + installer.installDir + "（自动保留配置与歌单）")
                              : ("默认安装到 " + installer.installDir + " · 无需管理员权限")
                        color: "#929aa7"
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 11
                        elide: Text.ElideMiddle
                    }
                }
            }
        }

        // ============================================================
        // PAGE 1: 安装位置与自定义选项 (Configure)
        // ============================================================
        WizardPage {
            pageIndex: 1
            currentPage: win.currentPage

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 48
                anchors.rightMargin: 48
                anchors.topMargin: 24
                anchors.bottomMargin: 26
                spacing: 14

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: "自定义安装选项"
                        color: "#18202d"
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 22
                        font.weight: Font.ExtraBold
                    }
                    Text {
                        text: "选择安装路径与系统快捷方式，随时可一键回退到默认设置"
                        color: "#7d8796"
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 12
                    }
                }

                // 卡片 1：安装位置
                GlassCard {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 108

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "目标安装目录"
                                color: "#253044"
                                font.family: "Microsoft YaHei UI"
                                font.pixelSize: 13
                                font.weight: Font.Bold
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: installer.availableSpaceText
                                color: installer.hasEnoughSpace ? "#6b7280" : "#e11d48"
                                font.family: "Microsoft YaHei UI"
                                font.pixelSize: 11
                                font.weight: installer.hasEnoughSpace ? Font.Normal : Font.DemiBold
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 38
                                radius: 11
                                color: "#f8fafc"
                                border.color: pathField.activeFocus ? "#ff2d55" : "#1c1f2937"
                                Behavior on border.color { ColorAnimation { duration: 180 } }

                                TextInput {
                                    id: pathField
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    verticalAlignment: TextInput.AlignVCenter
                                    text: installer.installDir
                                    color: "#18202d"
                                    font.family: "Microsoft YaHei UI"
                                    font.pixelSize: 12
                                    selectByMouse: true
                                    clip: true
                                    onEditingFinished: installer.installDir = text
                                }
                            }

                            SecondaryButton {
                                text: "浏览文件夹…"
                                Layout.preferredWidth: 116
                                Layout.preferredHeight: 38
                                onClicked: installer.browseInstallDir()
                            }
                        }
                    }
                }

                // 卡片 2：快捷方式与启动开关
                GlassCard {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 184

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 8

                        OptionToggleRow {
                            Layout.fillWidth: true
                            title: "创建桌面快捷方式"
                            subtitle: "在桌面生成 Beta Music Player 启动图标"
                            checked: installer.createDesktopShortcut
                            onToggled: installer.createDesktopShortcut = !installer.createDesktopShortcut
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: "#101f2937" }

                        OptionToggleRow {
                            Layout.fillWidth: true
                            title: "添加到开始菜单"
                            subtitle: "支持在 Windows 开始菜单与搜索栏中直接打开或卸载"
                            checked: installer.createStartMenuShortcut
                            onToggled: installer.createStartMenuShortcut = !installer.createStartMenuShortcut
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: "#101f2937" }

                        OptionToggleRow {
                            Layout.fillWidth: true
                            title: "安装完成后自动启动"
                            subtitle: "完成部署后一键开启音乐之旅"
                            checked: installer.launchAfterInstall
                            onToggled: installer.launchAfterInstall = !installer.launchAfterInstall
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    SecondaryButton {
                        text: "←  返回欢迎页"
                        Layout.preferredWidth: 132
                        Layout.preferredHeight: 42
                        onClicked: win.currentPage = 0
                    }
                    Item { Layout.fillWidth: true }
                    PrimaryButton {
                        text: installer.isUpgrade ? "开始覆盖升级  →" : "立即安装  →"
                        Layout.preferredWidth: 176
                        Layout.preferredHeight: 42
                        enabled: installer.hasEnoughSpace
                        shimmer: true
                        onClicked: {
                            win.currentPage = 2
                            installer.startInstall()
                        }
                    }
                }
            }
        }

        // ============================================================
        // PAGE 2: 正在安装 (Installing)
        // ============================================================
        WizardPage {
            pageIndex: 2
            currentPage: win.currentPage

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 56
                anchors.rightMargin: 56
                anchors.topMargin: 32
                anchors.bottomMargin: 30
                spacing: 0

                Item { Layout.fillHeight: true; Layout.maximumHeight: 10 }

                // 顶部旋转唱片动效
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 118
                    Layout.preferredHeight: 118

                    // 柔光脉冲圈
                    Rectangle {
                        anchors.centerIn: parent
                        width: 114; height: 114; radius: 57
                        color: "#18ff2d55"
                        scale: 0.94 + Math.sin(ambientCanvas.t * 4.0) * 0.08
                        visible: !installer.hasError
                    }

                    // 旋转黑胶唱片
                    Rectangle {
                        id: vinylDisc
                        anchors.centerIn: parent
                        width: 96; height: 96; radius: 48
                        color: "#18202d"
                        border.color: "#33ffffff"
                        border.width: 2

                        RotationAnimation on rotation {
                            from: 0; to: 360; duration: 4200
                            loops: Animation.Infinite
                            running: win.visible && win.currentPage === 2 && !installer.hasError
                        }

                        // 唱片纹理环
                        Rectangle {
                            anchors.centerIn: parent; width: 76; height: 76; radius: 38
                            color: "transparent"; border.color: "#1effffff"; border.width: 1
                        }
                        Rectangle {
                            anchors.centerIn: parent; width: 58; height: 58; radius: 29
                            color: "transparent"; border.color: "#18ffffff"; border.width: 1
                        }
                        // 高光弧段
                        Rectangle {
                            width: 16; height: 6; radius: 3
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top; anchors.topMargin: 10
                            color: "#44ffffff"
                        }

                        // 中心封面贴标
                        Rectangle {
                            anchors.centerIn: parent
                            width: 42; height: 42; radius: 21
                            color: "#ffffff"
                            Image {
                                anchors.fill: parent
                                anchors.margins: 4
                                source: Qt.resolvedUrl("app-icon.png")
                                sourceSize.width: 80
                                sourceSize.height: 80
                                smooth: true
                                mipmap: true
                            }
                        }
                    }
                }

                // 状态标题 + 实时百分比
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 20
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: installer.statusText || "正在准备安装…"
                            color: installer.hasError ? "#e11d48" : "#18202d"
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 18
                            font.weight: Font.Bold
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: Math.round(win.smoothProgress * 100) + "%"
                            color: "#ff2d55"
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 20
                            font.weight: Font.ExtraBold
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: installer.currentDetail || "请稍候，很快完成"
                        color: "#7d8796"
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 12
                        elide: Text.ElideMiddle
                    }
                }

                // 带流光扫过效果的进度条
                Rectangle {
                    id: progressTrack
                    Layout.fillWidth: true
                    Layout.topMargin: 16
                    Layout.preferredHeight: 11
                    radius: 6
                    color: "#161f2937"
                    clip: true

                    Rectangle {
                        id: progressFill
                        height: parent.height
                        width: Math.max(parent.height, parent.width * win.smoothProgress)
                        radius: 6
                        clip: true
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#ff2d55" }
                            GradientStop { position: 1.0; color: "#ff6b8b" }
                        }

                        // 流光高光条
                        Rectangle {
                            id: shimmerBar
                            width: 90
                            height: parent.height * 2
                            y: -parent.height * 0.5
                            rotation: 20
                            visible: !installer.hasError && win.smoothProgress < 0.99
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: "#00ffffff" }
                                GradientStop { position: 0.5; color: "#55ffffff" }
                                GradientStop { position: 1.0; color: "#00ffffff" }
                            }
                            NumberAnimation on x {
                                from: -110
                                to: progressTrack.width + 80
                                duration: 1350
                                loops: Animation.Infinite
                                running: win.visible && win.currentPage === 2 && !installer.hasError
                                easing.type: Easing.InOutSine
                            }
                        }
                    }
                }

                // 3 阶段状态胶囊清单
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 24
                    spacing: 12

                    StagePill {
                        Layout.fillWidth: true
                        label: "界面与渲染运行库"
                        done: installer.currentStage > 1
                        active: installer.currentStage === 1
                    }
                    StagePill {
                        Layout.fillWidth: true
                        label: "主程序与音乐引擎"
                        done: installer.currentStage > 2
                        active: installer.currentStage === 2
                    }
                    StagePill {
                        Layout.fillWidth: true
                        label: "快捷方式与系统注册"
                        done: installer.currentStage > 3
                        active: installer.currentStage === 3
                    }
                }

                // 错误恢复区（仅失败时显示）
                GlassCard {
                    Layout.fillWidth: true
                    Layout.topMargin: 18
                    Layout.preferredHeight: 68
                    visible: installer.hasError
                    border.color: "#44e11d48"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 18
                        anchors.rightMargin: 18
                        spacing: 12
                        Text {
                            Layout.fillWidth: true
                            text: installer.errorMessage
                            color: "#be123c"
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }
                        SecondaryButton {
                            text: "修改路径"
                            Layout.preferredWidth: 94
                            Layout.preferredHeight: 34
                            onClicked: win.currentPage = 1
                        }
                        PrimaryButton {
                            text: "重试"
                            Layout.preferredWidth: 78
                            Layout.preferredHeight: 34
                            onClicked: installer.startInstall()
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }
        }

        // ============================================================
        // PAGE 3: 安装完成 (Complete)
        // ============================================================
        WizardPage {
            id: page3Container
            pageIndex: 3
            currentPage: win.currentPage

            // 轻量彩带粒子爆发
            property real burstProgress: 0.0
            Timer {
                id: confettiTrigger
                interval: 80
                repeat: false
                onTriggered: burstAnim.restart()
            }
            NumberAnimation {
                id: burstAnim
                target: page3Container
                property: "burstProgress"
                from: 0.0; to: 1.0
                duration: 1100
                easing.type: Easing.OutCubic
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 48
                anchors.rightMargin: 48
                anchors.topMargin: 28
                anchors.bottomMargin: 30
                spacing: 0

                Item { Layout.fillHeight: true; Layout.maximumHeight: 16 }

                // 成功徽章 + 放射粒子
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 160
                    Layout.preferredHeight: 120

                    Repeater {
                        model: 16
                        delegate: Rectangle {
                            readonly property real angle: (index / 16.0) * Math.PI * 2.0
                            readonly property real dist: 46 + (index % 3) * 20
                            readonly property var palette: ["#ff2d55", "#ff6b8b", "#38bdf8", "#a78bfa", "#34d399", "#fbbf24"]
                            width: (index % 2 === 0) ? 7 : 5
                            height: width
                            radius: width * 0.5
                            color: palette[index % palette.length]
                            x: 80 - width * 0.5 + Math.cos(angle) * dist * page3Container.burstProgress
                            y: 60 - height * 0.5 + Math.sin(angle) * dist * page3Container.burstProgress
                            opacity: page3Container.burstProgress > 0.01
                                     ? Math.max(0, 1.0 - Math.pow(page3Container.burstProgress, 1.8)) : 0
                            scale: 0.6 + (1.0 - page3Container.burstProgress) * 0.6
                        }
                    }

                    // 柔光底影
                    Rectangle {
                        anchors.centerIn: checkCircle
                        width: 82; height: 82; radius: 41
                        color: "#38ff2d55"
                        layer.enabled: true
                        layer.effect: MultiEffect { blurEnabled: true; blurMax: 30; blur: 0.85 }
                    }

                    Rectangle {
                        id: checkCircle
                        anchors.centerIn: parent
                        width: 80; height: 80; radius: 40
                        scale: win.currentPage === 3 ? 1.0 : 0.45
                        Behavior on scale { NumberAnimation { duration: 540; easing.type: Easing.OutBack } }
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#ff2d55" }
                            GradientStop { position: 1.0; color: "#ff6b8b" }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: "✓"
                            color: "#ffffff"
                            font.family: "Microsoft YaHei UI"
                            font.pixelSize: 36
                            font.weight: Font.Bold
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 10
                    spacing: 8

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: "安装完成，随时开听"
                        color: "#18202d"
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 26
                        font.weight: Font.ExtraBold
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: "Beta Music Player v" + appVersion + " 已准备就绪"
                        color: "#6b7280"
                        font.family: "Microsoft YaHei UI"
                        font.pixelSize: 13
                    }
                }

                // 安装路径摘要胶囊（严格水平居中）
                Item {
                    Layout.fillWidth: true
                    Layout.topMargin: 22
                    Layout.preferredHeight: 46

                    GlassCard {
                        anchors.centerIn: parent
                        width: Math.min(640, summaryRow.implicitWidth + 36)
                        height: 46

                        RowLayout {
                            id: summaryRow
                            anchors.centerIn: parent
                            spacing: 10
                            Rectangle {
                                width: 8; height: 8; radius: 4; color: "#10b981"
                            }
                            Text {
                                text: "已安装到：" + installer.installDir
                                color: "#4b5563"
                                font.family: "Microsoft YaHei UI"
                                font.pixelSize: 12
                                elide: Text.ElideMiddle
                                Layout.maximumWidth: 560
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    Row {
                        anchors.centerIn: parent
                        spacing: 14

                        SecondaryButton {
                            text: "完成并关闭"
                            width: 136
                            height: 44
                            onClicked: installer.closeWindow()
                        }

                        PrimaryButton {
                            text: "立即体验 Beta Music Player  →"
                            width: 248
                            height: 44
                            shimmer: true
                            onClicked: installer.launchInstalledAppAndQuit()
                        }
                    }
                }
            }
        }
    }

    // ============================================================
    // 复用组件（保持与主程序 SettingsView / AboutView 一致的设计规范）
    // ============================================================

    component WizardPage: Item {
        id: page
        property int pageIndex: 0
        property int currentPage: 0
        readonly property bool isActive: currentPage === pageIndex
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: parent.width
        x: (pageIndex - currentPage) * 56
        opacity: isActive ? 1.0 : 0.0
        scale: isActive ? 1.0 : 0.965
        visible: opacity > 0.005
        enabled: isActive

        Behavior on x { NumberAnimation { duration: 420; easing.type: Easing.OutQuint } }
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
    }

    component GlassCard: Rectangle {
        radius: 16
        color: "#d4ffffff"
        border.color: "#161f2937"
    }

    component FeatureCard: Rectangle {
        id: fCard
        property string iconName: "music"
        property string title: ""
        property string desc: ""
        Layout.preferredHeight: 120
        radius: 15
        color: fMouse.containsMouse ? "#ebffffff" : "#ccffffff"
        border.color: fMouse.containsMouse ? "#30ff2d55" : "#141f2937"
        transform: Translate {
            y: fMouse.containsMouse ? -3 : 0
            Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        }
        Behavior on color { ColorAnimation { duration: 180 } }
        Behavior on border.color { ColorAnimation { duration: 180 } }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 7

            Rectangle {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                radius: 10
                color: "#14ff2d55"
                AppIcon {
                    anchors.centerIn: parent
                    name: fCard.iconName
                    color: "#ff2d55"
                    width: 17
                    height: 17
                }
            }
            Text {
                Layout.fillWidth: true
                text: fCard.title
                color: "#1f2937"
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 13
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                text: fCard.desc
                color: "#7d8796"
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 11
                wrapMode: Text.WordWrap
                lineHeight: 1.28
            }
        }
        MouseArea {
            id: fMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
        }
    }

    component OptionToggleRow: Item {
        id: optRow
        property string title: ""
        property string subtitle: ""
        property bool checked: true
        signal toggled()
        Layout.preferredHeight: 42

        RowLayout {
            anchors.fill: parent
            spacing: 12
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: optRow.title
                    color: "#1f2937"
                    font.family: "Microsoft YaHei UI"
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.fillWidth: true
                    text: optRow.subtitle
                    color: "#8c96a6"
                    font.family: "Microsoft YaHei UI"
                    font.pixelSize: 11
                }
            }
            Rectangle {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 24
                radius: 12
                color: optRow.checked ? "#ff2d55" : "#241f2937"
                Behavior on color { ColorAnimation { duration: 200 } }
                Rectangle {
                    width: 18; height: 18; radius: 9
                    y: 3
                    x: optRow.checked ? 23 : 3
                    color: "#ffffff"
                    Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: optRow.toggled()
        }
    }

    component StagePill: Rectangle {
        id: sPill
        property string label: ""
        property bool done: false
        property bool active: false
        Layout.preferredHeight: 42
        radius: 12
        color: done ? "#1410b981" : (active ? "#14ff2d55" : "#a8ffffff")
        border.color: done ? "#3810b981" : (active ? "#44ff2d55" : "#141f2937")
        Behavior on color { ColorAnimation { duration: 240 } }
        Behavior on border.color { ColorAnimation { duration: 240 } }

        RowLayout {
            anchors.centerIn: parent
            spacing: 8
            Rectangle {
                width: 18; height: 18; radius: 9
                color: sPill.done ? "#10b981" : (sPill.active ? "#ff2d55" : "#1c1f2937")
                Behavior on color { ColorAnimation { duration: 220 } }
                Text {
                    anchors.centerIn: parent
                    text: sPill.done ? "✓" : (sPill.active ? "•" : "")
                    color: "#ffffff"
                    font.pixelSize: 10
                    font.bold: true
                }
            }
            Text {
                text: sPill.label
                color: sPill.done ? "#047857" : (sPill.active ? "#ff2d55" : "#7d8796")
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 12
                font.weight: (sPill.active || sPill.done) ? Font.DemiBold : Font.Normal
            }
        }
    }

    component PrimaryButton: Rectangle {
        id: pBtn
        property string text: ""
        property bool shimmer: false
        signal clicked()
        radius: 13
        clip: true
        opacity: enabled ? 1.0 : 0.45
        scale: pMouse.pressed ? 0.96 : (pMouse.containsMouse ? 1.015 : 1.0)
        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }

        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: pMouse.containsMouse ? "#f41e47" : "#ff2d55" }
            GradientStop { position: 1.0; color: pMouse.containsMouse ? "#ff4c6e" : "#ff5c7c" }
        }

        // 轻量扫光特效
        Rectangle {
            width: 56
            height: parent.height * 2
            y: -parent.height * 0.5
            rotation: 22
            visible: pBtn.shimmer && pBtn.enabled && win.visible
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "#00ffffff" }
                GradientStop { position: 0.5; color: "#36ffffff" }
                GradientStop { position: 1.0; color: "#00ffffff" }
            }
            SequentialAnimation on x {
                loops: Animation.Infinite
                running: pBtn.shimmer && pBtn.enabled && win.visible
                NumberAnimation { from: -80; to: pBtn.width + 60; duration: 1100; easing.type: Easing.InOutQuad }
                PauseAnimation { duration: 2400 }
            }
        }

        Text {
            anchors.centerIn: parent
            text: pBtn.text
            color: "#ffffff"
            font.family: "Microsoft YaHei UI"
            font.pixelSize: 13
            font.weight: Font.Bold
        }

        MouseArea {
            id: pMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pBtn.clicked()
        }
    }

    component SecondaryButton: Rectangle {
        id: sBtn
        property string text: ""
        signal clicked()
        radius: 13
        color: sMouse.containsMouse ? "#e8ffffff" : "#b8ffffff"
        border.color: sMouse.containsMouse ? "#281f2937" : "#181f2937"
        scale: sMouse.pressed ? 0.96 : 1.0
        Behavior on color { ColorAnimation { duration: 150 } }
        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

        Text {
            anchors.centerIn: parent
            text: sBtn.text
            color: "#374151"
            font.family: "Microsoft YaHei UI"
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }

        MouseArea {
            id: sMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sBtn.clicked()
        }
    }

    component WindowButton: Rectangle {
        id: wBtn
        property string iconText: ""
        property bool danger: false
        signal clicked()
        Layout.preferredWidth: 30
        Layout.preferredHeight: 30
        radius: 8
        color: wMouse.containsMouse ? (danger ? "#18e11d48" : "#121f2937") : "transparent"
        Behavior on color { ColorAnimation { duration: 140 } }

        Text {
            anchors.centerIn: parent
            text: wBtn.iconText
            color: wMouse.containsMouse && danger ? "#e11d48" : "#6b7280"
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }

        MouseArea {
            id: wMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: wBtn.clicked()
        }
    }
}
