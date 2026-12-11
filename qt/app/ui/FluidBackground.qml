// GPU metaball fluid background. Four palette fields merge into one
// continuously deforming surface; the song artwork only supplies colours.
import QtQuick

Item {
    id: fluid
    anchors.fill: parent
    z: 0

    property var colors: bridge.fluidColors
    property url artworkSource: ""
    property bool animationEnabled: true

    property color colorA: colors.length > 0 ? colors[0] : "#4c80d6"
    property color colorB: colors.length > 1 ? colors[1] : "#d2699e"
    property color colorC: colors.length > 2 ? colors[2] : "#eea353"
    property color colorD: colors.length > 3 ? colors[3] : "#4cb2a3"

    Behavior on colorA { ColorAnimation { duration: 1400; easing.type: Easing.InOutCubic } }
    Behavior on colorB { ColorAnimation { duration: 1400; easing.type: Easing.InOutCubic } }
    Behavior on colorC { ColorAnimation { duration: 1400; easing.type: Easing.InOutCubic } }
    Behavior on colorD { ColorAnimation { duration: 1400; easing.type: Easing.InOutCubic } }

    Rectangle { anchors.fill: parent; color: "#05070f" }

    ShaderEffect {
        id: liquidField
        anchors.fill: parent
        opacity: 0.96

        property color cA: fluid.colorA
        property color cB: fluid.colorB
        property color cC: fluid.colorC
        property color cD: fluid.colorD
        property real time: 0
        property real aspect: width / Math.max(1, height)

        // 连续单调累加 time，避免原先 NumberAnimation (0 -> 100, 111s)
        // 循环结束瞬跳回 0 导致着色器内多频率 sin/cos 相位突变、画面一顿。
        FrameAnimation {
            running: fluid.animationEnabled && fluid.visible
            onTriggered: liquidField.time += Math.min(frameTime, 0.05) * 0.9
        }

        // 仅在全屏歌词隐藏期间且数值较大时安全回绕，避免可见期间出现任何跳变。
        Connections {
            target: fluid
            function onVisibleChanged() {
                if (!fluid.visible && liquidField.time > 36000)
                    liquidField.time = 0
            }
        }

        fragmentShader: Qt.resolvedUrl("FluidBackground.frag.qsb")
    }

    Rectangle {
        anchors.fill: parent
        color: "#3203070f"
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#5203070f" }
            GradientStop { position: 0.46; color: "#10050812" }
            GradientStop { position: 1; color: "#5c03070f" }
        }
    }
}
