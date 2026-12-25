// Cloudy 风格单层毛玻璃使用须知页：去除了多余符号与盒中盒嵌套。
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: root
    readonly property var tc: bridge.themeColors

    background: null
    padding: 0
    clip: true
    contentWidth: availableWidth
    contentHeight: noticeColumn.y + noticeColumn.implicitHeight + 116
    bottomPadding: 0
    onVisibleChanged: if (visible) contentY = 0
    ScrollBar.vertical: AppScrollBar {}
    SmoothWheel { flickable: root.contentItem }

    ColumnLayout {
        id: noticeColumn
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.availableWidth - 48, 860)
        y: 72
        spacing: 22

        // 顶部标题
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3
            Text {
                text: "使用须知"
                color: root.tc.textPrimary
                font.pixelSize: 28
                font.weight: Font.Bold
            }
            Text {
                text: "问题反馈、性能建议与项目说明"
                color: root.tc.textMuted
                font.pixelSize: 12
            }
        }

        // 问题反馈
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            SectionTitle { text: "问题反馈" }

            GlassGroup {
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: feedbackRow.implicitHeight + 36

                    RowLayout {
                        id: feedbackRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 18

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text {
                                text: "通过 GitHub Issue 提交 Bug 或建议"
                                color: root.tc.textTitle
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "如在播放、歌词同步、扫码登录或音质切换中遇到异常，建议附带系统版本与复现步骤前往仓库提交 Issue。"
                                color: root.tc.textSecondary
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                                lineHeight: 1.45
                            }
                        }

                        ActionButton {
                            text: "提交 Issue"
                            iconName: "github"
                            accent: true
                            onClicked: Qt.openUrlExternally("https://github.com/RubenCampoa/Beta-music-player/issues")
                        }
                    }
                }
            }
        }

        // 性能优化建议
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            SectionTitle { text: "性能与动效" }

            GlassGroup {
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: perfRow.implicitHeight + 36

                    RowLayout {
                        id: perfRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 18

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text {
                                text: "中低配设备推荐精简歌词 GPU 特效"
                                color: root.tc.textTitle
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "若全屏歌词滑动出现掉帧，可一键仅保留流体背景并关闭景深模糊、发光与弹性随动，降低显卡占用。"
                                color: root.tc.textSecondary
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                                lineHeight: 1.45
                            }
                        }

                        ActionButton {
                            text: "一键优化"
                            iconName: "sliders"
                            onClicked: bridge.apply_performance_preset()
                        }
                    }
                }
            }
        }

        // 开发与声明
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            SectionTitle { text: "项目声明" }

            GlassGroup {
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: aiCol.implicitHeight + 32

                    ColumnLayout {
                        id: aiCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 4

                        Text {
                            text: "AI 辅助开发说明"
                            color: root.tc.textTitle
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "本项目在开发过程中借助 AI 工具辅助完成了部分界面架构、着色器动效、音频 DSP 与性能优化。"
                            color: root.tc.textSecondary
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                            lineHeight: 1.45
                        }
                    }
                }
            }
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

    component ActionButton: Item {
        id: action
        property string text: ""
        property string iconName: ""
        property bool accent: false
        signal clicked()

        Layout.preferredWidth: Math.max(96, btnRow.implicitWidth + 28)
        Layout.preferredHeight: 34
        scale: mouse.pressed ? 0.96 : 1.0
        Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

        GlassSurface {
            anchors.fill: parent
            radius: 11
            variant: action.accent ? "accent" : "button"
            hovered: mouse.containsMouse
            pressed: mouse.pressed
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
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: action.clicked()
        }
    }
}
