pragma ComponentBehavior: Bound

import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents
import "i18n.js" as I18n

Item {
    id: thumb

    required property var window
    required property DesktopRow strip
    required property OverviewScreen overviewRoot

    // where it's shown: Karousel's layout, also on desktops that aren't current, with the columns after a fullscreen or
    // maximized window moved aside, see OverviewScreen's geometryOf; Karousel's own is karouselGeometryOf
    readonly property rect geometry: overviewRoot.geometryOf(window)
    // fullscreen or maximized, shown as wide as the screen in the strip, see OverviewScreen's fillsOn
    readonly property bool filling: overviewRoot.shownFilling(window)
    readonly property bool selected: overviewRoot.selectedWindow === window
    // it or one of its dialogs asks for attention
    readonly property bool attention: overviewRoot.needsAttention(window)
    readonly property bool dropTarget: overviewRoot.dropTargetWindow === window
    readonly property bool closing: overviewRoot.closing
    readonly property bool showControls: hover.hovered && overviewRoot.draggedWindow === null && overviewRoot.zoom === 1 && !closing

    // on each side, what makes the gaps between the shrunk windows as big as Karousel's are on screen,
    // grows with the zoom so that the zoom animation starts with windows at their real positions
    readonly property real restingInsetX: Math.min(overviewRoot.horizontalGap * (1 - strip.thumbScale) / 2, shownGeometry.width * strip.thumbScale / 4)
    readonly property real restingInsetY: Math.min(overviewRoot.verticalGap * (1 - strip.thumbScale) / 2, shownGeometry.height * strip.thumbScale / 4)
    readonly property real insetX: overviewRoot.zoom * restingInsetX
    readonly property real insetY: overviewRoot.zoom * restingInsetY

    // where it's shown, geometry unless its stacked column is spread out, see DesktopRow's fanWindows
    readonly property rect shownGeometry: strip.shownGeometry(window, geometry)
    readonly property bool fanned: strip.fanColumn !== null && strip.fanColumn.windows.includes(window)

    // where the thumbnail goes, x and width follow it with an animation
    readonly property real layoutX: strip.toStripX(shownGeometry.x) + insetX
    readonly property real layoutWidth: shownGeometry.width * strip.thumbScale - 2 * insetX
    // where the thumbnail stays, without its inset, while Karousel's view is synced to the preview, NaN when it follows the window
    property real heldX: NaN

    // the inset keeps following the zoom, e.g. while it zooms into a clicked window; then it also glides to where the
    // window really is, for windows that Karousel doesn't move with the others, like ones it doesn't tile
    x: strip.syncingScroll && !isNaN(heldX) ? heldX + insetX + (layoutX - insetX - heldX) * strip.settleBlend : layoutX
    y: (shownGeometry.y - strip.screenGeometry.y) * strip.thumbScale + insetY
    width: layoutWidth
    height: shownGeometry.height * strip.thumbScale - 2 * insetY
    z: window.stackingOrder
    // minimized windows are shown after the strip instead, see DesktopRow; a window out of the switcher (a drop-down
    // terminal, kept hidden above the screen) isn't one to pick here, as in KWin's own overview
    visible: window.normalWindow && !window.minimized && !window.skipSwitcher && (!overviewRoot.multipleScreens || window.output === overviewRoot.targetScreen)
    // a window that shows up while the view is synced has no place among the held thumbnails yet
    opacity: strip.syncingScroll && isNaN(heldX) ? 0 : overviewRoot.draggedWindows.includes(window) ? 0.3 : 1

    Accessible.role: Accessible.Button
    Accessible.name: window.caption
    Accessible.description: attention ? I18n.tr("Demands attention") : ""
    Accessible.focused: selected

    // follow Karousel's rearranging smoothly, but not while zooming or dragging, when the position has to be exact
    readonly property bool animateMovement: overviewRoot.zoom === 1 && overviewRoot.draggedWindow === null && !strip.holdThumbs
    Behavior on x {
        enabled: thumb.animateMovement
        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
    }
    Behavior on y {
        enabled: thumb.animateMovement
        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
    }
    Behavior on width {
        enabled: thumb.animateMovement
        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
    }
    Behavior on height {
        enabled: thumb.animateMovement
        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
    }

    onGeometryChanged: strip.scheduleUpdateBounds()
    onVisibleChanged: strip.scheduleUpdateBounds()
    // the drag would never end without the DragHandler that tracks it
    Component.onDestruction: {
        if (overviewRoot.draggedWindow === window) {
            overviewRoot.cancelDrag();
        }
    }

    // how far the window seems to float above its desktop, higher when hovered or selected, like the desktops
    property real elevation: selected ? 2 : hover.hovered && overviewRoot.draggedWindow === null ? 1.5 : 1
    Behavior on elevation {
        NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
    }

    // only the shadow, cast downwards, the windows float higher than their desktop, even the selected one;
    // real windows have their own, so it fades in with the zoom
    Kirigami.ShadowedRectangle {
        anchors.fill: parent
        color: "transparent"
        radius: thumb.overviewRoot.windowRadius
        shadow.size: Kirigami.Units.gridUnit * (1.5 + 0.75 * thumb.elevation)
        shadow.yOffset: Kirigami.Units.gridUnit * (0.3 + 0.25 * thumb.elevation)
        shadow.color: Qt.rgba(0, 0, 0, 0.25 + 0.1 * thumb.elevation)
        opacity: thumb.overviewRoot.zoom
    }

    // asks for attention: an orange glow around it, under the window, so it shows from afar, see AttentionRing; only
    // the glow, translucent windows aren't tinted
    Kirigami.ShadowedRectangle {
        anchors.fill: parent
        visible: thumb.attention
        color: "transparent"
        radius: thumb.overviewRoot.windowRadius
        shadow.size: Kirigami.Units.gridUnit * 0.6
        shadow.color: Qt.alpha(thumb.overviewRoot.attentionColor, 0.3)
        opacity: thumb.overviewRoot.zoom
    }

    // the window and the blur behind it, with rounded corners; rendered twice as large as shown, so that shrinking it
    // averages pixels and small text stays whole instead of losing pixels, mipmaps would blur it;
    // without rounding, at the ends of the zoom, the window is drawn at its full resolution
    Item {
        anchors.fill: parent
        layer.enabled: thumb.overviewRoot.windowRadius > 0
        layer.textureSize: thumb.overviewRoot.thumbTextureSize(thumb.geometry.width * thumb.strip.thumbScale - 2 * thumb.restingInsetX,
                                                               thumb.geometry.height * thumb.strip.thumbScale - 2 * thumb.restingInsetY)
        layer.smooth: true
        layer.effect: RoundedCorners {
            radius: thumb.overviewRoot.windowRadius
        }

        // thumbnails don't get KWin's blur behind translucent windows, so show the part of the desktop's blurred
        // wallpaper behind them, see DesktopRow's blurredWallpaper; outside the wallpaper its edge is stretched
        ShaderEffect {
            // the row can go away before its thumbnails, when its desktop is removed
            property var source: thumb.strip?.blurredWallpaper ?? null
            // where the window is on the wallpaper card, the card's width and height being 1, see DesktopRow's
            // wallpaperItem; moves with the panning and the zoom like the window
            readonly property vector4d sourceRect: {
                const strip = thumb.strip;
                if (strip === null) {
                    return Qt.vector4d(0, 0, 1, 1);
                }
                const cardHeight = Math.max(1, strip.screenGeometry.height * strip.thumbScale);
                const cardWidth = Math.max(1, strip.cardWidth);
                return Qt.vector4d((thumb.x - strip.contentX - strip.cardLeft) / cardWidth, thumb.y / cardHeight,
                                   thumb.width / cardWidth, thumb.height / cardHeight);
            }

            anchors.fill: parent
            visible: source !== null
                // a fullscreen or maximized window is as big as the screen, it hides it anyway
                && !thumb.filling
            fragmentShader: "blurbehind.frag.qsb"
        }

        // a fullscreen or maximized window in a column it shares is shown as big as it was there: dark around it like a
        // screen, not the wallpaper, the window keeps its proportions in the middle; as wide as the screen it covers this
        Rectangle {
            anchors.fill: parent
            visible: thumb.filling
            color: Qt.rgba(0, 0, 0, 0.6)
        }

        KWinComponents.WindowThumbnail {
            anchors.fill: parent
            wId: thumb.window.internalId
        }
    }

    // the half of the window a dragged one drops onto, on the side where it goes, or its middle when they get stacked
    Rectangle {
        readonly property string zone: thumb.overviewRoot.dropZoneWindow === thumb.window ? thumb.overviewRoot.dropZone : ""
        readonly property real inset: zone === "center" ? Math.min(parent.width, parent.height) * 0.15 : 0

        x: zone === "right" ? parent.width / 2 : inset
        y: zone === "bottom" ? parent.height / 2 : inset
        width: zone === "left" || zone === "right" ? parent.width / 2 : parent.width - 2 * inset
        height: zone === "top" || zone === "bottom" ? parent.height / 2 : parent.height - 2 * inset
        radius: thumb.overviewRoot.windowRadius
        color: thumb.overviewRoot.style.highlightAlpha(0.4)
        border.width: 2
        border.color: Kirigami.Theme.highlightColor
        visible: zone !== ""
    }

    // asks for attention, in the orange the task manager uses for it; under the selection's ring, which covers it
    AttentionRing {
        windowRadius: thumb.overviewRoot.windowRadius
        baseColor: thumb.overviewRoot.attentionColor
        visible: thumb.attention
        opacity: thumb.overviewRoot.zoom
    }

    // Kiri's focus ring, its colour and width, or the theme's text colour, see-through, when Kiri has none; the window
    // a dragged one would join in the highlight colour, thicker, it has to stand out
    Rectangle {
        readonly property var kiri: thumb.overviewRoot.sceneEffect.kiri

        anchors.fill: parent
        anchors.margins: -border.width
        color: "transparent"
        radius: thumb.overviewRoot.windowRadius + border.width
        border.width: thumb.dropTarget ? 6 : kiri.focusRingEnabled ? kiri.focusRingWidth : 3
        border.color: thumb.dropTarget ? Kirigami.Theme.highlightColor
            : kiri.focusRingEnabled ? kiri.focusRingColor : Qt.alpha(Kirigami.Theme.textColor, 0.45)
        // while dragging, only the window the dragged one would join is highlighted, not every one passed over
        visible: thumb.selected || thumb.dropTarget || (hover.hovered && thumb.overviewRoot.draggedWindow === null)
        // fainter when only hovered, so that the selected one, which Enter opens, stands out
        opacity: (thumb.selected || thumb.dropTarget ? 1 : 0.5) * thumb.overviewRoot.zoom
    }

    // app icon and window title, each can be turned off in the settings, the title also shows on hover
    Rectangle {
        id: label

        readonly property bool showIcon: thumb.overviewRoot.config.ShowIcons
        // also on each window of a spread out stacked column, to tell them apart
        readonly property bool showTitle: thumb.overviewRoot.config.ShowTitles || thumb.showControls || thumb.fanned
            || thumb.attention
        readonly property real maxWidth: thumb.width - 2 * Kirigami.Units.smallSpacing

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Kirigami.Units.smallSpacing
        width: Math.min(info.implicitWidth, maxWidth) + 2 * Kirigami.Units.smallSpacing
        height: info.implicitHeight + Kirigami.Units.smallSpacing
        radius: Kirigami.Units.cornerRadius
        // a muted orange when it asks for attention, with a bell for the app's icon
        color: thumb.attention ? Qt.alpha(Qt.darker(thumb.overviewRoot.attentionColor, 1.8), 0.85) : Qt.rgba(0, 0, 0, 0.7)
        visible: (showIcon || showTitle) && !thumb.closing
        opacity: thumb.overviewRoot.zoom

        Row {
            id: info
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing

            // a bell in place of the app's icon when it asks for attention
            Kirigami.Icon {
                anchors.verticalCenter: parent.verticalCenter
                width: Kirigami.Units.iconSizes.small
                height: width
                source: thumb.attention ? "notifications" : thumb.window.icon
                // the app's icon in its own colours
                color: thumb.attention ? "white" : "transparent"
                isMask: thumb.attention
                visible: label.showIcon || thumb.attention
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, label.maxWidth - (label.showIcon || thumb.attention ? Kirigami.Units.iconSizes.small + parent.spacing : 0))
                text: thumb.window.caption
                elide: Text.ElideRight
                color: "white"
                visible: label.showTitle
            }
        }
    }

    // fullscreen or maximized, shown as wide as the screen in its column's place, see OverviewScreen's fillsOn; at the
    // top in the middle, between the column's Stack button and the close button, the title is at the bottom; only the
    // icon when narrow
    Rectangle {
        id: fillsBadge
        // the text's own width, the row's changes with it
        readonly property real fullWidth: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing + badgeText.implicitWidth
        readonly property bool showText: thumb.width > fullWidth + 2 * Kirigami.Units.iconSizes.smallMedium + 6 * Kirigami.Units.smallSpacing
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Kirigami.Units.smallSpacing
        width: (showText ? fullWidth : Kirigami.Units.iconSizes.small) + 2 * Kirigami.Units.largeSpacing
        height: Kirigami.Units.iconSizes.smallMedium
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.7)
        visible: thumb.filling && !thumb.closing
        opacity: thumb.overviewRoot.zoom

        Accessible.role: Accessible.StaticText
        Accessible.name: badgeText.text

        Row {
            id: badgeRow
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                anchors.verticalCenter: parent.verticalCenter
                width: Kirigami.Units.iconSizes.small
                height: width
                source: "view-fullscreen"
                color: "white"
                isMask: true
            }

            Text {
                id: badgeText
                anchors.verticalCenter: parent.verticalCenter
                text: thumb.window.fullScreen ? I18n.tr("Fullscreen") : I18n.tr("Maximized")
                color: "white"
                visible: fillsBadge.showText
            }
        }
    }

    Rectangle {
        id: closeButton
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Kirigami.Units.smallSpacing
        width: Kirigami.Units.iconSizes.smallMedium
        height: width
        radius: width / 2
        color: closeHover.hovered ? "#da4453" : Qt.rgba(0, 0, 0, 0.7)
        visible: thumb.showControls && thumb.window.closeable

        Accessible.role: Accessible.Button
        Accessible.name: I18n.trc("@action:button a window", "Close")

        Text {
            anchors.centerIn: parent
            text: "✕"
            color: "white"
        }

        HoverHandler {
            id: closeHover
        }

        TapHandler {
            // takes the click for itself, so that the thumbnail's own handler doesn't activate the window too
            gesturePolicy: TapHandler.WithinBounds
            onTapped: thumb.window.closeWindow()
        }
    }

    // left of the close button: Karousel stops tiling the window, or tiles it again
    Rectangle {
        anchors.top: parent.top
        anchors.right: closeButton.visible ? closeButton.left : parent.right
        anchors.margins: Kirigami.Units.smallSpacing
        width: Kirigami.Units.iconSizes.smallMedium
        height: width
        radius: width / 2
        color: floatHover.hovered ? Kirigami.Theme.highlightColor : Qt.rgba(0, 0, 0, 0.7)
        visible: thumb.showControls && thumb.overviewRoot.karousel.available

        Accessible.role: Accessible.Button
        Accessible.name: I18n.tr("Toggle floating")

        Kirigami.Icon {
            anchors.centerIn: parent
            width: Kirigami.Units.iconSizes.small
            height: width
            source: "window-restore"
            color: "white"
            isMask: true
        }

        HoverHandler {
            id: floatHover
        }

        TapHandler {
            gesturePolicy: TapHandler.WithinBounds
            onTapped: thumb.overviewRoot.karousel.toggleFloating(thumb.window)
        }
    }

    HoverHandler {
        id: hover
    }

    // both take the click for themselves, so that the row behind doesn't switch desktops too
    TapHandler {
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: thumb.overviewRoot.activateWindow(thumb.window)
    }

    // a touch has no buttons, Qt doesn't look at acceptedButtons for it, so a tap would close the window too
    TapHandler {
        acceptedButtons: Qt.MiddleButton
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: thumb.window.closeWindow()
    }

    DragHandler {
        target: null
        // don't let the Flickables steal the drag, but don't take it from a column's grip strip, which a floating window
        // can lie over, that would drop the column and move the window instead
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
            | PointerHandler.ApprovesTakeOverByHandlersOfSameType
        onActiveChanged: {
            if (active) {
                thumb.overviewRoot.startDrag(thumb.window, thumb, centroid.scenePressPosition);
            } else {
                thumb.overviewRoot.endDrag();
            }
        }
        onCentroidChanged: {
            if (active) {
                thumb.overviewRoot.moveDrag(centroid.scenePosition);
            }
        }
    }
}
