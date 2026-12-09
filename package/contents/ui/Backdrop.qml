pragma ComponentBehavior: Bound

import QtQuick
import Qt5Compat.GraphicalEffects
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents

// the desktop's wallpaper, blurred and dimmed with the theme's background color while zooming out
Item {
    id: backdrop

    required property var screen
    required property var desktop
    required property real zoom

    KWinComponents.DesktopBackground {
        id: background
        anchors.fill: parent
        activity: KWinComponents.Workspace.currentActivity
        desktop: backdrop.desktop
        outputName: backdrop.screen.name
    }

    FastBlur {
        anchors.fill: parent
        source: background
        radius: 64
        // kept as one texture, so the blur isn't drawn again on every frame of the zoom's fade
        cached: true
        opacity: backdrop.zoom
    }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
        opacity: 0.7 * backdrop.zoom
    }
}
