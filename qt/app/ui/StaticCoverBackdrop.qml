// 静态封面模糊取色背景：播放歌曲时取当前专辑封面做柔和大半径静态模糊并平滑切歌过渡，零持续动画开销。
import QtQuick
import QtQuick.Effects

Item {
    id: bg
    property string coverUrl: (bridge.currentSong && bridge.currentSong.cover) ? String(bridge.currentSong.cover) : ""
    property bool dark: bridge.darkMode
    readonly property bool hasCover: coverUrl.length > 0

    // 双缓冲无缝切歌淡入淡出
    property bool useSlotA: true
    property string urlA: ""
    property string urlB: ""

    onCoverUrlChanged: {
        if (coverUrl.length === 0) return
        if (useSlotA) {
            if (urlA === coverUrl) return
            urlB = coverUrl
            useSlotA = false
        } else {
            if (urlB === coverUrl) return
            urlA = coverUrl
            useSlotA = true
        }
    }
    Component.onCompleted: {
        if (coverUrl.length > 0) {
            urlA = coverUrl
            useSlotA = true
        }
    }

    // 中性底色画布
    Rectangle {
        anchors.fill: parent
        color: bg.dark ? "#161618" : "#f5f5f7"
        Behavior on color { ColorAnimation { duration: 240 } }
    }

    // 静态模糊封面层（96px 小图 + 64px 高斯模糊，清晰柔和透出专辑封面主色调）
    Item {
        id: blurredStage
        anchors.fill: parent
        opacity: bg.hasCover ? (bg.dark ? 0.56 : 0.34) : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 750; easing.type: Easing.OutCubic } }

        layer.enabled: visible
        layer.smooth: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 64
            blur: 1.0
            saturation: bg.dark ? 0.28 : 0.22
            brightness: bg.dark ? -0.06 : 0.06
        }

        Image {
            anchors.fill: parent
            source: bg.urlA
            sourceSize: Qt.size(96, 96)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            opacity: bg.useSlotA ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 850; easing.type: Easing.InOutCubic } }
        }

        Image {
            anchors.fill: parent
            source: bg.urlB
            sourceSize: Qt.size(96, 96)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            opacity: bg.useSlotA ? 0.0 : 1.0
            Behavior on opacity { NumberAnimation { duration: 850; easing.type: Easing.InOutCubic } }
        }
    }

    // 轻柔暗/亮压层，保留清晰封面色调的同时确保文字高对比易读
    Rectangle {
        anchors.fill: parent
        visible: blurredStage.visible
        gradient: Gradient {
            GradientStop { position: 0.0; color: bg.dark ? "#22161618" : "#26f5f5f7" }
            GradientStop { position: 1.0; color: bg.dark ? "#58161618" : "#5cf5f5f7" }
        }
    }
}
