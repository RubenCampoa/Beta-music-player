// 丝滑毛玻璃组件（外扩 56px 实时高斯模糊 + 解析 SDF 圆角 + 极细蚀刻玻璃边，无折射畸变、无塑料反光）
import QtQuick
import QtQuick.Effects

Item {
    id: glass

    property Item backdropSource: null
    property real targetX: 0
    property real targetY: 0
    property real radius: 24
    property bool dark: bridge.darkMode
    property bool surface: false
    property bool shadowEnabled: true
    property real customTintAlpha: -1.0

    readonly property real effectiveRadius: Math.min(radius, Math.min(width, height) * 0.5)
    readonly property real overscanPad: 28

    readonly property real capX: Math.max(0, Math.floor(targetX - overscanPad))
    readonly property real capY: Math.max(0, Math.floor(targetY - overscanPad))
    readonly property real capRight: backdropSource
        ? Math.min(backdropSource.width, Math.ceil(targetX + width + overscanPad))
        : (targetX + width)
    readonly property real capBottom: backdropSource
        ? Math.min(backdropSource.height, Math.ceil(targetY + height + overscanPad))
        : (targetY + height)
    readonly property real capW: Math.max(2, capRight - capX)
    readonly property real capH: Math.max(2, capBottom - capY)

    // 柔和悬浮投影
    Rectangle {
        visible: glass.shadowEnabled && glass.width > 4 && glass.height > 4
        anchors.fill: parent
        anchors.topMargin: glass.surface ? 10 : 6
        anchors.bottomMargin: glass.surface ? -10 : -6
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        radius: glass.effectiveRadius
        color: glass.dark ? "#66000000" : "#1c000000"
        layer.enabled: visible
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 32
            blur: 0.92
        }
    }

    // 1. 外扩实时采样下方内容（半分辨率离屏 FBO，高半径模糊视觉更顺滑且 GPU 像素开销降低 75%）
    ShaderEffectSource {
        id: backdropCapture
        width: glass.capW
        height: glass.capH
        textureSize: Qt.size(Math.max(2, Math.round(glass.capW * 0.5)), Math.max(2, Math.round(glass.capH * 0.5)))
        visible: false
        sourceItem: glass.backdropSource
        sourceRect: Qt.rect(glass.capX, glass.capY, glass.capW, glass.capH)
        live: glass.visible && glass.backdropSource !== null && glass.width > 2 && glass.height > 2
        smooth: true
    }

    // 2. 宽半径丝滑高斯模糊（保留封面色彩氛围，完全无拉伸变形）
    MultiEffect {
        id: blurPass
        width: glass.capW
        height: glass.capH
        visible: false
        source: backdropCapture
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 56
        blur: 1.0
        saturation: glass.dark ? 0.24 : 0.16
        brightness: glass.dark ? -0.02 : 0.02
    }

    ShaderEffectSource {
        id: blurredSource
        width: glass.capW
        height: glass.capH
        textureSize: Qt.size(Math.max(2, Math.round(glass.capW * 0.5)), Math.max(2, Math.round(glass.capH * 0.5)))
        visible: false
        sourceItem: blurPass
        hideSource: true
        live: glass.visible && glass.backdropSource !== null && glass.width > 2 && glass.height > 2
        smooth: true
    }

    // 降级底色
    Rectangle {
        anchors.fill: parent
        visible: glass.backdropSource === null
        radius: glass.effectiveRadius
        color: glass.dark ? "#cc1c1c1f" : "#d8ffffff"
        border.color: glass.dark ? "#1affffff" : "#16000000"
        border.width: 1
    }

    // 3. 解析 SDF 圆角裁剪 + 通透毛玻璃叠色 + 极细折光边
    ShaderEffect {
        anchors.fill: parent
        visible: glass.backdropSource !== null && glass.width > 2 && glass.height > 2
        blending: true

        property variant source: blurredSource
        property vector2d itemSize: Qt.vector2d(glass.width, glass.height)
        property vector2d sourceOffset: Qt.vector2d(glass.targetX - glass.capX, glass.targetY - glass.capY)
        property vector2d sourceSize: Qt.vector2d(glass.capW, glass.capH)
        property real cornerRadius: glass.effectiveRadius
        property real darkMode: glass.dark ? 1.0 : 0.0
        property vector4d tintColor: glass.dark
            ? Qt.vector4d(0.10, 0.10, 0.115, glass.customTintAlpha >= 0 ? glass.customTintAlpha : (glass.surface ? 0.72 : 0.56))
            : Qt.vector4d(0.98, 0.98, 0.99,  glass.customTintAlpha >= 0 ? glass.customTintAlpha : (glass.surface ? 0.76 : 0.62))

        fragmentShader: Qt.resolvedUrl("FrostedGlass.frag.qsb")
    }
}
