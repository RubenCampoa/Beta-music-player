// Cloudy 风格单层毛玻璃关于页：简洁克制，无多余装饰符号与盒中盒嵌套。
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: root
    readonly property var tc: bridge.themeColors
    readonly property color glassDivider: bridge.darkMode ? "#0dffffff" : "#0b000000"

    background: null
    padding: 0
    clip: true
    contentWidth: availableWidth
    contentHeight: aboutColumn.y + aboutColumn.implicitHeight + 116
    bottomPadding: 0
    onVisibleChanged: if (visible) contentY = 0
    ScrollBar.vertical: AppScrollBar {}
    SmoothWheel { flickable: root.contentItem }

    ColumnLayout {
        id: aboutColumn
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.availableWidth - 48, 860)
        y: 72
        spacing: 22

        // 顶部标题行
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                spacing: 3
                Text {
                    text: "关于"
                    color: root.tc.textPrimary
                    font.pixelSize: 28
                    font.weight: Font.Bold
                }
                Text {
                    text: "Beta Music Player · 轻量原生双平台桌面音乐播放器"
                    color: root.tc.textMuted
                    font.pixelSize: 12
                }
            }

            Item { Layout.fillWidth: true }

            Item {
                Layout.preferredWidth: verLabel.implicitWidth + 24
                Layout.preferredHeight: 28
                GlassSurface { anchors.fill: parent; radius: 14; variant: "pill"; active: true }
                Text {
                    id: verLabel
                    anchors.centerIn: parent
                    text: "v" + appVersion
                    color: root.tc.textSecondary
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }
        }

        // 开发者与开源仓库（单层磨砂玻璃分组面板）
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            SectionTitle { text: "开发者与项目" }

            GlassGroup {
                // 开发者行
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 82

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 14

                        RoundedImage {
                            Layout.preferredWidth: 48
                            Layout.preferredHeight: 48
                            Layout.alignment: Qt.AlignVCenter
                            radius: 24
                            preferredSourceSize: 160
                            source: Qt.resolvedUrl("developer-avatar.jpg")
                            fallbackColor: root.tc.inset
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            RowLayout {
                                spacing: 8
                                Text {
                                    text: "RubenCampoa"
                                    color: root.tc.textTitle
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                }
                                Rectangle {
                                    Layout.preferredWidth: 56
                                    Layout.preferredHeight: 20
                                    radius: 10
                                    color: "#16ff2d55"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "作者"
                                        color: "#ff2d55"
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: "喜欢 vibe coding，有创意的高中生 AI 开发者。"
                                color: root.tc.textSecondary
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }

                        ActionButton {
                            text: "GitHub 主页"
                            iconName: "github"
                            onClicked: Qt.openUrlExternally("https://github.com/RubenCampoa")
                        }
                    }
                }

                Hairline {}

                // 开源仓库行
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 74

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 14

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3
                            Text {
                                Layout.fillWidth: true
                                text: "RubenCampoa / Beta-music-player"
                                color: root.tc.textTitle
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "项目代码开源，欢迎反馈问题、提交 Issue 或参与改进。"
                                color: root.tc.textSecondary
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }

                        ActionButton {
                            text: "开源仓库"
                            iconName: "globe"
                            accent: true
                            onClicked: Qt.openUrlExternally("https://github.com/RubenCampoa/Beta-music-player")
                        }
                    }
                }
            }
        }

        // 核心特性（单层磨砂列表）
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            SectionTitle { text: "特性概览" }

            GlassGroup {
                FeatureRow {
                    iconName: "palette"
                    title: "液态磨砂玻璃界面"
                    detail: "随专辑封面自适应微光底色，搭配通透悬浮播放栏与浅色 / 深色双主题。"
                }
                Hairline {}
                FeatureRow {
                    iconName: "sparkles"
                    title: "60FPS 逐字海浪歌词与独立桌面歌词"
                    detail: "二阶弹簧切行、单 Pass 着色器柔边覆盖，支持 ±60 秒校准与歌词卡片分享。"
                }
                Hairline {}
                FeatureRow {
                    iconName: "sliders"
                    title: "原生实时音频 DSP 引擎"
                    detail: "支持 10 段均衡器、平滑淡入淡出、空间环绕声与跨平台灰歌自动补全。"
                }
            }
        }

        Text {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 6
            text: "Beta Music Player · Built with Qt 6 & C++17"
            color: root.tc.textMuted
            font.pixelSize: 11
        }
    }

    component SectionTitle: Text {
        color: root.tc.textMuted
        font.pixelSize: 12
        font.weight: Font.DemiBold
        Layout.leftMargin: 6
    }

    component GlassGroup: Item {
        default property alias content: innerCol.data
        Layout.fillWidth: true
        Layout.preferredHeight: innerCol.implicitHeight

        GlassSurface {
            anchors.fill: parent
            radius: 14
            variant: "card"
        }

        ColumnLayout {
            id: innerCol
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 0
        }
    }

    component Hairline: Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: 20
        Layout.rightMargin: 20
        Layout.preferredHeight: 1
        color: root.glassDivider
    }

    component FeatureRow: Item {
        id: fRow
        property string iconName: "music"
        property string title: ""
        property string detail: ""
        Layout.fillWidth: true
        Layout.preferredHeight: 64

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            spacing: 14

            Rectangle {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                radius: 9
                color: bridge.darkMode ? "#18ffffff" : "#100f172a"
                AppIcon {
                    anchors.centerIn: parent
                    name: fRow.iconName
                    color: "#ff2d55"
                    width: 15
                    height: 15
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: fRow.title
                    color: root.tc.textTitle
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: fRow.detail
                    color: root.tc.textSecondary
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
        }
    }

    component ActionButton: Item {
        id: action
        property string text: ""
        property string iconName: ""
        property bool accent: false
        signal clicked()

        Layout.preferredWidth: Math.max(108, btnRow.implicitWidth + 28)
        Layout.preferredHeight: 34
        scale: actionMouse.pressed ? 0.96 : 1.0
        Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

        GlassSurface {
            anchors.fill: parent
            radius: 11
            variant: action.accent ? "accent" : "button"
            hovered: actionMouse.containsMouse
            pressed: actionMouse.pressed
        }

        RowLayout {
            id: btnRow
            anchors.centerIn: parent
            spacing: 6
            AppIcon {
                visible: action.iconName !== ""
                name: action.iconName
                color: action.accent ? "#ffffff" : root.tc.textBody
                width: 13
                height: 13
            }
            Text {
                text: action.text
                color: action.accent ? "#ffffff" : root.tc.textBody
                font.pixelSize: 12
                font.weight: Font.Medium
            }
        }

        MouseArea {
            id: actionMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: action.clicked()
        }
    }
}
