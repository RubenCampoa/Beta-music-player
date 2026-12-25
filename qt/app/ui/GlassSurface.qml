// 克制薄玻璃表面组件（去塑料高光，保留极细折光边与纯净半透明层次）
import QtQuick

Item {
    id: surface
    property real radius: 12
    property bool dark: bridge.darkMode
    // variant: "card" | "button" | "accent" | "pill" | "inset" | "rail"
    property string variant: "card"
    property bool hovered: false
    property bool pressed: false
    property bool active: false
    property color accentColor: "#fa2d48"

    readonly property real effectiveRadius: Math.min(radius, Math.min(width, height) * 0.5)
    readonly property bool isAccent: variant === "accent"
    readonly property bool isControl: variant === "button" || variant === "pill" || variant === "accent"

    readonly property color computedBase: {
        if (isAccent)
            return Qt.rgba(accentColor.r, accentColor.g, accentColor.b, dark ? 0.92 : 0.94)
        if (variant === "rail")
            return dark ? "#d81b1b1e" : "#ecfafafc"
        if (variant === "inset")
            return dark ? "#9c1e1e22" : "#b8eaeaef"
        if (variant === "pill") {
            if (active)
                return dark ? "#24ffffff" : "#121e293b"
            return dark ? "#14ffffff" : "#0b1e293b"
        }
        if (variant === "button") {
            if (active)
                return dark ? "#28ffffff" : "#f6ffffff"
            return dark ? "#18ffffff" : "#d8ffffff"
        }
        // card
        return dark ? "#b21e1e22" : "#d6ffffff"
    }

    property real animHover: hovered ? 1.0 : 0.0
    property real animPress: pressed ? 1.0 : 0.0
    Behavior on animHover { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
    Behavior on animPress { NumberAnimation { duration: 85; easing.type: Easing.OutCubic } }

    ShaderEffect {
        anchors.fill: parent
        visible: surface.width > 1 && surface.height > 1
        blending: true

        property vector2d itemSize: Qt.vector2d(surface.width, surface.height)
        property real cornerRadius: surface.effectiveRadius
        property real darkMode: surface.dark ? 1.0 : 0.0
        property real bevelStrength: surface.variant === "pill" ? 0.15 : (surface.isControl ? 0.30 : 0.20)
        property real lightStrength: surface.isAccent
            ? (surface.dark ? 0.24 : 0.30)
            : (surface.variant === "pill"
                ? (surface.dark ? 0.12 : 0.14)
                : (surface.isControl
                    ? (surface.dark ? 0.18 : 0.32)
                    : (surface.dark ? 0.16 : 0.28)))
        property real sheenStrength: surface.variant === "pill" ? 0.01 : 0.025
        property real rimWidth: 0.82
        property real hoverAmount: surface.animHover
        property real pressAmount: surface.animPress
        property real accentMode: surface.isAccent ? 1.0 : 0.0
        property vector4d baseColor: Qt.vector4d(
            surface.computedBase.r,
            surface.computedBase.g,
            surface.computedBase.b,
            surface.computedBase.a
        )

        fragmentShader: Qt.resolvedUrl("GlassSurface.frag.qsb")
    }
}
