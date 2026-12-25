// macOS 风格极细自动隐藏悬浮滚动条（静止完全隐形，滚动或悬停时柔和浮现）
import QtQuick
import QtQuick.Controls

ScrollBar {
    id: control
    width: 8
    policy: ScrollBar.AsNeeded
    padding: 2

    readonly property bool visibleThumb: control.active || control.hovered || control.pressed

    contentItem: Rectangle {
        implicitWidth: (control.hovered || control.pressed) ? 5 : 3
        implicitHeight: 28
        radius: width * 0.5
        color: {
            if (typeof bridge !== "undefined" && bridge.darkMode)
                return control.pressed ? "#99ffffff" : (control.hovered ? "#66ffffff" : "#48ffffff")
            return control.pressed ? "#66000000" : (control.hovered ? "#44000000" : "#2e000000")
        }
        opacity: control.visibleThumb ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: control.visibleThumb ? 140 : 420; easing.type: Easing.OutCubic } }
        Behavior on implicitWidth { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 120 } }
    }
    background: Item {}
}
