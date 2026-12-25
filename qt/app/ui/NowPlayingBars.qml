// 极简三柱动态音频指示条（轻量纯属性驱动，无 Behavior/Animation 冲突）
import QtQuick

Item {
    id: root
    property bool playing: false
    property color color: "#fa2d48"
    implicitWidth: 14
    implicitHeight: 14
    width: implicitWidth
    height: implicitHeight

    Row {
        anchors.centerIn: parent
        spacing: 2
        height: root.height

        EqBar { minH: 0.28; maxH: 0.90; upDur: 280; downDur: 320; phaseDelay: 0 }
        EqBar { minH: 0.36; maxH: 1.00; upDur: 240; downDur: 290; phaseDelay: 110 }
        EqBar { minH: 0.24; maxH: 0.78; upDur: 310; downDur: 260; phaseDelay: 210 }
    }

    component EqBar: Item {
        id: barWrap
        property real minH: 0.25
        property real maxH: 0.95
        property int upDur: 260
        property int downDur: 280
        property int phaseDelay: 0
        width: 2.5
        height: parent.height

        Rectangle {
            id: barRect
            anchors.bottom: parent.bottom
            width: parent.width
            radius: width * 0.5
            color: root.color
            height: barWrap.height * 0.34

            SequentialAnimation {
                id: eqLoop
                running: root.playing && root.visible
                loops: Animation.Infinite
                onRunningChanged: {
                    if (!running)
                        barRect.height = barWrap.height * 0.34
                }
                PauseAnimation { duration: barWrap.phaseDelay }
                NumberAnimation {
                    target: barRect
                    property: "height"
                    to: barWrap.height * barWrap.maxH
                    duration: barWrap.upDur
                    easing.type: Easing.InOutSine
                }
                NumberAnimation {
                    target: barRect
                    property: "height"
                    to: barWrap.height * barWrap.minH
                    duration: barWrap.downDur
                    easing.type: Easing.InOutSine
                }
            }
        }
    }
}
