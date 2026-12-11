// 平滑惯性滚轮处理器：替代生硬的瞬时跳变与强制逐行吸附，支持连滚叠加。
// 以 WheelHandler 为根节点，可直接放入 ListView 或 ScrollView 中而不影响布局。
import QtQuick

WheelHandler {
    id: handler
    target: null
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    property Flickable flickable: null
    property real wheelMultiplier: 0.9
    property int duration: 240
    property real targetY: 0

    function stop() {
        scrollAnim.stop()
        if (flickable) targetY = flickable.contentY
    }

    function scrollBy(delta) {
        if (!flickable || delta === 0) return
        var minY = flickable.originY
        var maxY = Math.max(minY, flickable.originY + flickable.contentHeight - flickable.height)
        if (maxY <= minY) return
        var base = scrollAnim.running ? handler.targetY : flickable.contentY
        var nextY = Math.max(minY, Math.min(maxY, base - delta))
        if (Math.abs(nextY - flickable.contentY) < 0.5 && !scrollAnim.running) return
        handler.targetY = nextY
        scrollAnim.from = flickable.contentY
        scrollAnim.to = nextY
        scrollAnim.restart()
    }

    onWheel: function(event) {
        if (!handler.flickable) return
        var delta = event.pixelDelta.y
        if (delta === 0)
            delta = event.angleDelta.y * handler.wheelMultiplier
        handler.scrollBy(delta)
        event.accepted = true
    }

    property NumberAnimation scrollAnim: NumberAnimation {
        target: handler.flickable
        property: "contentY"
        duration: handler.duration
        easing.type: Easing.OutCubic
    }

    property Connections dragWatcher: Connections {
        target: handler.flickable
        function onDraggingChanged() {
            if (handler.flickable && handler.flickable.dragging)
                scrollAnim.stop()
        }
    }
}
