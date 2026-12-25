// 解析 SDF 亚像素抗锯齿圆角/圆形图片组件（零 FBO 锯齿，适配 20px 头像至 500px 封面）
import QtQuick
import QtQuick.Effects

Item {
    id: root
    property url source: ""
    property real radius: 12
    property int fillMode: Image.PreserveAspectCrop
    property color fallbackColor: "#26262a"
    property bool shadowEnabled: false
    property color shadowColor: "#66000000"
    property real shadowBlur: 0.6
    property real shadowVerticalOffset: 8
    property int preferredSourceSize: 0
    property bool cacheEnabled: true
    property real imageScale: 1.0
    property real imageOpacity: 1.0
    signal statusChanged(int status)

    readonly property real effectiveRadius: Math.min(root.radius, Math.min(width, height) * 0.5)

    // 1. 可选底部柔和投影
    Rectangle {
        visible: root.shadowEnabled && root.width > 2 && root.height > 2
                 && (sourceImage.status === Image.Ready || root.fallbackColor !== "transparent")
        anchors.fill: parent
        anchors.topMargin: root.shadowVerticalOffset * 0.5
        anchors.bottomMargin: -root.shadowVerticalOffset * 0.5
        radius: root.effectiveRadius
        color: root.shadowColor
        z: -1
        layer.enabled: visible
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 32
            blur: root.shadowBlur
        }
    }

    // 2. 加载中/占位底色圆角矩形
    Rectangle {
        anchors.fill: parent
        radius: root.effectiveRadius
        color: root.fallbackColor
        visible: sourceImage.status !== Image.Ready
        antialiasing: true
    }

    // 3. 原始图片纹理（使用 layer.enabled 提供干净的采样器，并确保 DPR 高清解码）
    Image {
        id: sourceImage
        anchors.fill: parent
        source: root.source
        readonly property int decodedSize: root.preferredSourceSize > 0
            ? root.preferredSourceSize
            : Math.max(128, Math.ceil(Math.max(root.width, root.height) * 2))
        sourceSize.width: decodedSize
        sourceSize.height: decodedSize
        fillMode: root.fillMode
        smooth: true
        mipmap: true
        asynchronous: true
        cache: root.cacheEnabled
        visible: false
        layer.enabled: true
        layer.smooth: true
        layer.mipmap: true
        layer.textureSize: Qt.size(Math.max(2, Math.ceil(root.width * 2)), Math.max(2, Math.ceil(root.height * 2)))
        onStatusChanged: root.statusChanged(status)
    }

    // 4. 单 Pass 解析 SDF 抗锯齿圆角/圆形着色器（零锯齿、零额外离屏遮罩）
    ShaderEffect {
        anchors.fill: parent
        visible: sourceImage.status === Image.Ready && root.width > 1 && root.height > 1
        blending: true

        property variant source: sourceImage
        property vector2d itemSize: Qt.vector2d(root.width, root.height)
        property real cornerRadius: root.effectiveRadius
        property real imageScale: root.imageScale
        property real imageOpacity: root.imageOpacity

        fragmentShader: Qt.resolvedUrl("RoundedImage.frag.qsb")
    }
}
