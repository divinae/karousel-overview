pragma ComponentBehavior: Bound

import QtQuick
import Qt5Compat.GraphicalEffects
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents
import "layout.js" as Layout
import "i18n.js" as I18n

Item {
    id: row

    // null for the row that creates a new desktop
    required property var desktop
    required property OverviewScreen overviewRoot
    property bool selected: false
    // while searching, the current desktop's matching windows are what counts, the other desktops fade, all of them
    // when the search is only for apps
    opacity: overviewRoot.searching && (!selected || !overviewRoot.searchesWindows) ? 0.25 : 1
    Behavior on opacity {
        NumberAnimation { duration: Kirigami.Units.longDuration }
    }
    // the desktop's number, counted from 1
    property int number: 0

    readonly property rect screenGeometry: overviewRoot.screenGeometry
    readonly property real thumbScale: overviewRoot.thumbScale
    readonly property real padding: Kirigami.Units.gridUnit
    // the desktop's wallpaper stays in the middle of the row, the windows move past it when panning, like in Niri
    readonly property real viewportWidth: screenGeometry.width * thumbScale
    readonly property real viewportLeft: Math.max(0, (width - viewportWidth) / 2)
    // the wallpaper card, the desktop's view or the new desktop card
    // in the middle once zoomed out, for the current desktop where the zoom goes to or comes from when zoomed in,
    // so that the wallpaper is where the real one is even when the strip isn't centered; that point stays put during
    // the zoom, unlike the part of the strip on screen, which jumps when Karousel's view is synced while zooming
    readonly property real cardLeft: viewportLeft + (selected ? overviewRoot.zoomOrigin.x - viewportLeft : 0) * (1 - overviewRoot.zoom)
    readonly property real cardWidth: viewportWidth
    // rounded once zoomed out, square when it fills the screen at the start of the zoom
    readonly property real wallpaperRadius: Kirigami.Units.largeSpacing * 1.5 * overviewRoot.zoom
    readonly property var style: overviewRoot.style

    // horizontal extent of the strip in workspace coordinates,
    // Karousel keeps off-screen columns at their real positions
    property real stripMinX: screenGeometry.x
    property real stripMaxX: screenGeometry.x + screenGeometry.width
    // windows grouped by column, sorted from left to right
    property var columns: []
    // those with more than one window, which get a grip
    readonly property var sharedColumns: columns.filter(column => column.windows.length > 1)
    // a stacked column spread out one under another in the overview, only there, so that each of its windows can be
    // picked: while the pointer is over it or its grip strip, or a window in it was selected with the keys; by its
    // windows, any of them still there finds it, see shownGeometry
    property var fanWindows: []
    readonly property var fanColumn: fanWindows.length === 0 ? null
        : columns.find(column => column.windows.length > 1 && column.windows.some(window => fanWindows.includes(window))) ?? null
    // the pointer over the strip, in its coordinates, null when it isn't; whichever of the two moved last asks for it
    property var pointerPosition: null
    property var keyboardWindow: null
    // where each column's bar was last made, by its first window, see ColumnBar's fade; changed in place
    property var columnBarLayouts: ({})
    readonly property int windowCount: thumbs.count
    // where a dragged column would land, in the strip's coordinates, NaN when not dragging one
    property real insertHintX: NaN
    // the column a dragged window would join, {x, y, width, height} in the strip's coordinates, or null
    property var stackHint: null
    // a dragged window would move to this desktop
    property bool moveHint: false
    // panning the current desktop's row scrolls Karousel's real view by whole columns, other rows pan their preview
    readonly property bool scrollsKarousel: overviewRoot.karousel.available && desktop !== null && desktop === overviewRoot.activeDesktop
    // Karousel's view is being moved to match the preview, the thumbnails stay where they are until it's done
    property bool syncingScroll: false
    // the thumbnails don't animate their movement, stays on a bit after the sync so that they don't animate its end
    property bool holdThumbs: false
    // the thumbnails go first: their row is destroyed before them, their bindings would then read a null strip
    property bool destroying: false
    Component.onDestruction: destroying = true
    // the wallpaper blurred once at the size of the card, each window shows its part of it, see WindowThumb; null when
    // the blur behind windows is off
    readonly property Item blurredWallpaper: blurLoader.item?.texture ?? null
    readonly property real contentX: flick.contentX
    // the window whose shift shows how far Karousel moved the windows, null when not syncing
    property var syncAnchor: null
    // where the anchor window was in the strip when last taken in, see rebaseHeld
    property real syncAnchorX: NaN
    // the panning didn't stop while syncing, so the view has to be synced again once it's done
    property bool resyncAfterSync: false
    // how long the sync waits for Karousel to move the next window
    property int syncSettleInterval: 0
    // after clicking a window, the sync lasts until the strip has glided to it, taking in Karousel's moves as they come,
    // see rebaseHeld
    property bool syncWhileClosing: false
    // when Karousel last moved the windows during that sync, see readyToZoom
    property real lastKarouselMove: 0
    // how far the held thumbnails have glided to where their windows are while the strip glides to a clicked window,
    // from 0 to 1, see WindowThumb's x; it's what moves the windows that Karousel doesn't move with the others,
    // like ones it doesn't tile
    property real glideFrom: NaN
    property real glideTarget: NaN
    readonly property real settleBlend: isNaN(glideFrom) || Math.abs(glideTarget - glideFrom) < 0.5 ? 0
        : Layout.clamp((flick.contentX - glideFrom) / (glideTarget - glideFrom), 0, 1)
    readonly property bool showMinimized: overviewRoot.config.ShowMinimized && desktop !== null
    // where the minimized windows after the strip end, in the strip's coordinates, 0 when there are none
    property real minimizedEnd: 0

    Accessible.role: Accessible.List
    Accessible.name: desktop !== null ? desktop.name : I18n.tr("New desktop")

    // the screen shows the active window when it's fullscreen or maximized, which the strip shows in its column's place,
    // moved aside from where it really is, see OverviewScreen's fillsOn: the screen's place in the strip is moved by as
    // much, so that the zoom goes into that window, not into the columns behind it; not when it's shown in a column it
    // shares, as big as it was there
    readonly property real viewportShift: {
        const window = KWinComponents.Workspace.activeWindow;
        if (!scrollsKarousel || window === null || window.output !== overviewRoot.targetScreen || !overviewRoot.shownFilling(window)
                || window.desktops[0] !== desktop) {
            return 0;
        }
        const shown = overviewRoot.geometryOf(window);
        return Math.abs(shown.width - window.frameGeometry.width) <= 1 ? shown.x - window.frameGeometry.x : 0;
    }

    function toStripX(x) {
        return (x - stripMinX) * thumbScale + padding;
    }

    // windows move one by one when Karousel rearranges, so update once for all of them
    function scheduleUpdateBounds() {
        if (syncingScroll && syncWhileClosing) {
            rebaseHeld();
        } else if (syncingScroll) {
            // Karousel is still moving the windows
            syncTimer.interval = syncSettleInterval;
            syncTimer.restart();
        } else {
            boundsTimer.restart();
        }
    }

    function refreshBounds() {
        const entries = thumbItems().map(thumb => ({ window: thumb.window, geometry: thumb.geometry }));
        const bounds = Layout.stripBounds(screenGeometry, entries.map(entry => entry.geometry));
        stripMinX = bounds.minX;
        stripMaxX = bounds.maxX;
        const newColumns = Layout.computeColumns(entries);
        // reassigning rebuilds the column frames, only do it when they changed
        // also which windows, in which order, the grips drag them
        const signature = column => [column.x, column.y, column.width, column.bottom, column.windows.map(window => window.internalId).join(",")].join(":");
        if (newColumns.map(signature).join("|") !== columns.map(signature).join("|")) {
            columns = newColumns;
        }
        updateMinimized();
        // from the current desktop, laid out by Karousel right now, also the windows hidden by the search,
        // which leave bigger gaps; right away, not only once Karousel's key bindings have been found
        if (desktop === null || desktop !== overviewRoot.activeDesktop) {
            return;
        }
        // not with a fullscreen or maximized window, which covers the screen while Karousel keeps its column's place
        // empty, see OverviewScreen.placeOf, the gap would be that place
        const windows = karouselWindows();
        if (windows.some(window => overviewRoot.sceneEffect.fillsScreen(window))) {
            return;
        }
        const gaps = Layout.innerGaps(windows.map(window => overviewRoot.sceneEffect.kiriGeometry(window)));
        if (gaps.horizontal !== null) {
            overviewRoot.sceneEffect.horizontalGap = gaps.horizontal;
        }
        if (gaps.vertical !== null) {
            overviewRoot.sceneEffect.verticalGap = gaps.vertical;
        }
    }

    function updateBounds() {
        refreshBounds();
        // Karousel scrolling moves the windows, not the view, keep the view where it is
        if (scrollsKarousel && overviewRoot.draggedWindow === null && !panning()) {
            centerOnViewport();
        } else if (overviewRoot.selectedWindow !== null) {
            ensureWindowVisible(overviewRoot.selectedWindow);
        }
    }

    // Karousel's columns on this desktop, from all of its windows, also those hidden by the search, without the
    // floating ones, so that the indexes match Karousel's when driving it through its key bindings
    // while a dragged window works out what's under it, the columns and windows are worked out once, see
    // DragController.refresh
    function cacheColumns(on) {
        cachedColumns = null;
        cachedWindows = null;
        caching = on;
    }
    property bool caching: false
    property var cachedColumns: null
    property var cachedWindows: null

    function karouselColumns() {
        if (caching) {
            if (cachedColumns === null) {
                cachedColumns = computeKarouselColumns();
            }
            return cachedColumns;
        }
        return computeKarouselColumns();
    }

    function computeKarouselColumns() {
        if (desktop === null) {
            return [];
        }
        const area = KWinComponents.Workspace.clientArea(KWinComponents.Workspace.MaximizeArea, overviewRoot.targetScreen, desktop);
        return Layout.computeColumns(karouselWindows().map(window => ({ window: window, geometry: overviewRoot.geometryOf(window) })))
            .filter(column => Layout.isTiledColumn(column, area, Kirigami.Units.gridUnit * 4));
    }


    // a window dropped here can be put at a place among the columns: it's on this desktop, or this desktop is the current
    // one, which Karousel lays out, a window from another one is moved here first
    function placesWindow(window) {
        return hasWindow(window) || (desktop !== null && desktop === overviewRoot.activeDesktop);
    }

    // a window that isn't in a column here, but gets one when dropped here: it floats, or it's on another desktop and
    // this one is current
    function arrives(window) {
        return isFloating(window) || (!hasWindow(window) && placesWindow(window));
    }

    // a window on this desktop that Karousel doesn't tile
    function isFloating(window) {
        return karouselWindows().includes(window) && !karouselColumns().some(column => column.windows.includes(window));
    }

    function karouselWindows() {
        if (caching) {
            if (cachedWindows === null) {
                cachedWindows = computeKarouselWindows();
            }
            return cachedWindows;
        }
        return computeKarouselWindows();
    }

    function computeKarouselWindows() {
        return overviewRoot.desktopActions.windowsOn(desktop);
    }

    // lays out minimized windows one after another after the strip
    function updateMinimized() {
        const items = [];
        for (let i = 0; i < minimizedThumbs.count; i++) {
            const item = minimizedThumbs.itemAt(i);
            if (item !== null && item.visible) {
                items.push(item);
            }
        }
        if (items.length === 0) {
            minimizedEnd = 0;
            return;
        }
        const slots = Layout.minimizedSlots(items.map(item => item.width), toStripX(stripMaxX) + padding, Kirigami.Units.largeSpacing);
        items.forEach((item, i) => item.slotX = slots.xs[i]);
        minimizedEnd = slots.end;
    }

    // where a window's thumbnail is shown: in its spread out column, see fanWindows, otherwise at geometry, Karousel's
    // layout; back to that as the overview zooms into a window, so the zoom glides into the stack without a jump
    function shownGeometry(window, geometry) {
        const index = fanColumn === null ? -1 : fanColumn.windows.indexOf(window);
        if (index === -1) {
            return geometry;
        }
        // its own aspect, as the thumbnail keeps it, it would be letterboxed otherwise
        const aspect = window.frameGeometry.height > 0 ? window.frameGeometry.width / window.frameGeometry.height : 1;
        const target = Layout.fanOut(fanColumn, fanColumn.windows.length, index, overviewRoot.verticalGap, aspect);
        const t = overviewRoot.zoom;
        return Qt.rect(geometry.x + (target.x - geometry.x) * t, geometry.y + (target.y - geometry.y) * t,
                       geometry.width + (target.width - geometry.width) * t, geometry.height + (target.height - geometry.height) * t);
    }

    // the stacked column the keys or the pointer ask to spread out, null for none; not while dragging, which needs
    // Karousel's real layout to drop onto, searching, or Karousel's view is being synced
    function wantedFanColumn() {
        if (overviewRoot.draggedWindow !== null || overviewRoot.searching || syncingScroll) {
            return null;
        }
        const column = keyboardWindow !== null ? columns.find(column => column.windows.includes(keyboardWindow)) : columnAtPointer();
        return column !== undefined && column.windows.length > 1 && isStackedColumn(column) ? column : null;
    }

    // the column the pointer is over, or its grip strip above it: the column's whole area, the same whether it's
    // stacked or spread out, which happens within it, so that spreading it out doesn't move it from under the pointer
    function columnAtPointer() {
        const point = pointerPosition;
        if (point === null) {
            return undefined;
        }
        const grip = Kirigami.Units.gridUnit * 2;
        return columns.find(column => point.x >= toStripX(column.x) && point.x < toStripX(column.x + column.width)
            && point.y >= (column.y - screenGeometry.y) * thumbScale - grip && point.y < (column.bottom - screenGeometry.y) * thumbScale);
    }

    function pointerMoved(position) {
        // only when it really moved, not when the thumbnails moved under it
        if (position !== null && pointerPosition !== null && position.x === pointerPosition.x && position.y === pointerPosition.y) {
            return;
        }
        pointerPosition = position === null ? null : Qt.point(position.x, position.y);
        keyboardWindow = null;
        fanTimer.restart();
    }

    // stays the same while the overview zooms into a window, see shownGeometry
    function updateFan() {
        if (overviewRoot.closing) {
            return;
        }
        const column = wantedFanColumn();
        const windows = column === null ? [] : column.windows;
        if (windows.length !== fanWindows.length || windows.some((window, i) => window !== fanWindows[i])) {
            fanWindows = windows;
        }
    }

    // a moment after the pointer stops on a column, not on the way across it, and while it crosses the gaps between
    // the spread out windows
    Timer {
        id: fanTimer
        interval: 200
        onTriggered: row.updateFan()
    }

    Connections {
        target: row.overviewRoot
        // right away, the windows go back to where Karousel has them before they're dragged
        function onDraggedWindowChanged() {
            row.updateFan();
        }
        function onSearchingChanged() {
            row.updateFan();
        }
        // selected some other way than with the arrow keys, e.g. on another desktop
        function onSelectedWindowChanged() {
            if (row.keyboardWindow !== null && row.overviewRoot.selectedWindow !== row.keyboardWindow) {
                row.keyboardWindow = null;
                fanTimer.restart();
            }
        }
        // a fresh start each time the overview opens
        function onClosingChanged() {
            if (!row.overviewRoot.closing) {
                row.fanWindows = [];
                row.keyboardWindow = null;
            }
        }
    }
    onSyncingScrollChanged: updateFan()
    onColumnsChanged: fanTimer.restart()

    function thumbItems() {
        const items = [];
        for (let i = 0; i < thumbs.count; i++) {
            const item = thumbs.itemAt(i);
            if (item !== null && item.visible) {
                items.push(item);
            }
        }
        items.sort((a, b) => a.geometry.x - b.geometry.x || a.geometry.y - b.geometry.y);
        return items;
    }

    // the visible thumbnails in no particular order, cheaper than thumbItems() when the order doesn't matter
    function forEachThumb(f) {
        for (let i = 0; i < thumbs.count; i++) {
            const item = thumbs.itemAt(i);
            if (item !== null && item.visible && f(item)) {
                return item;
            }
        }
        return null;
    }

    function thumbForWindow(window) {
        return forEachThumb(thumb => thumb.window === window);
    }

    function thumbAt(point) {
        return forEachThumb(thumb => thumb.contains(thumb.mapFromItem(overviewRoot, point.x, point.y)));
    }

    function hasWindow(window) {
        return thumbForWindow(window) !== null;
    }

    function viewportFramePosition(item) {
        return viewportFrame.mapToItem(item, 0, 0);
    }

    // where the column of a window dropped at overviewX goes, among Karousel's columns,
    // or null if the window isn't in this row
    // a window that shares its column, dragged without it, leaves it for a column of its own at that place, among all the
    // columns, its old one too; with wholeColumn, or alone in it, the column moves
    function columnDrop(window, overviewX, wholeColumn) {
        const allColumns = karouselColumns();
        // -1 for a floating window or one from another desktop, which gets tiled there
        const source = Layout.columnIndex(allColumns, window);
        if (source === -1 && !arrives(window)) {
            return null;
        }
        const dropX = flick.contentItem.mapFromItem(overviewRoot, overviewX, 0).x;
        const centers = allColumns.map(column => toStripX(column.x + column.width / 2));
        if (source !== -1 && allColumns[source].windows.length > 1 && !wholeColumn) {
            const target = Layout.reorderTarget(centers, -1, dropX);
            return { columns: allColumns, source: source, target: target, expel: Layout.expelMoves(source, target) };
        }
        return { columns: allColumns, source: source, target: Layout.reorderTarget(centers, source, dropX), expel: null };
    }

    function reorderColumn(window, overviewX, wholeColumn) {
        hideInsertHint();
        const drop = columnDrop(window, overviewX, wholeColumn);
        if (drop === null) {
            return;
        }
        if (drop.expel !== null) {
            overviewRoot.karousel.moveWindow(window, drop.expel);
        } else if (drop.source === -1) {
            // tiled next to the last focused column first, then moved among the others
            const target = drop.target;
            overviewRoot.karousel.bringThen(window, row, () => {
                const source = karouselColumns().findIndex(column => column.windows.includes(window));
                if (source !== -1 && target !== source) {
                    overviewRoot.karousel.moveColumn(window, target - source);
                }
            });
        } else if (drop.target !== drop.source) {
            overviewRoot.karousel.moveColumn(window, drop.target - drop.source);
        }
    }

    function showInsertHint(window, overviewX, wholeColumn) {
        stackHint = null;
        moveHint = false;
        const drop = columnDrop(window, overviewX, wholeColumn);
        if (drop === null || (drop.expel === null && drop.target === drop.source)) {
            hideInsertHint();
            return;
        }
        if (drop.expel !== null) {
            const edges = drop.columns.map(column => ({ left: toStripX(column.x), right: toStripX(column.x + column.width) }));
            insertHintX = Layout.insertHintX(edges, drop.target) ?? NaN;
            return;
        }
        const otherColumns = drop.columns.filter((column, i) => i !== drop.source)
            .map(column => ({ left: toStripX(column.x), right: toStripX(column.x + column.width) }));
        insertHintX = Layout.insertHintX(otherColumns, drop.target) ?? NaN;
    }

    // shows where the window's own column goes beside another window's column, false when it's already there
    // with wholeColumn, the window's whole column goes there
    function showTileHint(window, tileWindow, side, wholeColumn) {
        stackHint = null;
        moveHint = false;
        const columns = karouselColumns();
        const source = Layout.columnIndex(columns, window);
        const target = Layout.columnIndex(columns, tileWindow);
        const floating = source === -1 && arrives(window);
        if (target === -1 || (!floating && (source === -1 || Layout.tileMoves(columns.map((column, i) => wholeColumn && i === source ? 1 : column.windows.length), source, target, side).length === 0))) {
            hideInsertHint();
            return false;
        }
        const edges = columns.map(column => ({ left: toStripX(column.x), right: toStripX(column.x + column.width) }));
        insertHintX = Layout.insertHintX(edges, side < 0 ? target : target + 1) ?? NaN;
        return true;
    }

    function hideInsertHint() {
        insertHintX = NaN;
    }

    // whether a column with several windows is in Karousel's stacked layout
    function isStackedColumn(column) {
        return Layout.isStacked(column.windows.map(window => overviewRoot.geometryOf(window)));
    }

    // whether the desktop has no windows of its own, in any activity; windows on all desktops don't count, removing it
    // would move the others elsewhere
    function isEmpty() {
        return !overviewRoot.windows.some(window => window.normalWindow && window.desktops.length === 1 && window.desktops[0] === desktop);
    }

    // whether a window is in a column with other windows
    function sharesColumn(window) {
        return karouselColumns().some(column => column.windows.length > 1 && column.windows.includes(window));
    }

    // whether a window dropped onto targetWindow can be stacked with it: Karousel stacks whole columns, so only when it's
    // alone in its column or that column is stacked already
    function canStackWith(targetWindow) {
        const column = karouselColumns().find(column => column.windows.includes(targetWindow));
        return column !== undefined && (column.windows.length === 1 || isStackedColumn(column));
    }

    // what dropping a window onto targetWindow does: the Karousel moves that put it right above (side -1) or below
    // targetWindow in its column, and that column, which ends up stacked or not; null when it's already like that
    function stackPlan(window, targetWindow, side, stacked) {
        const columns = karouselColumns();
        const source = Layout.columnIndex(columns, window);
        const target = Layout.columnIndex(columns, targetWindow);
        if (target === -1 || (source === -1 && !arrives(window))) {
            return null;
        }
        const column = columns[target];
        const index = column.windows.indexOf(targetWindow);
        // a floating window or one from another desktop gets tiled first, the moves come after that
        if (source === -1) {
            return { moves: null, column: column, index: index };
        }
        const moves = Layout.stackBesideMoves(columns.map(column => column.windows.length), source, columns[source].windows.indexOf(window),
                                              target, index, side);
        if (moves.length === 0 && isStackedColumn(column) === stacked) {
            return null;
        }
        return { moves: moves, column: column, index: index };
    }

    // shows the column the window would join and, unless it gets stacked, where in it; false when there's nothing to do
    function showStackHint(window, targetWindow, side, stacked) {
        hideInsertHint();
        moveHint = false;
        const plan = stackPlan(window, targetWindow, side, stacked);
        if (plan === null) {
            stackHint = null;
            return false;
        }
        const column = plan.column;
        // between the target and its neighbour on that side, or at the column's end
        const geometry = overviewRoot.geometryOf(targetWindow);
        const neighbour = column.windows[plan.index + side];
        let lineY = side < 0 ? geometry.y : geometry.y + geometry.height;
        if (neighbour !== undefined && neighbour !== window) {
            const other = overviewRoot.geometryOf(neighbour);
            lineY = side < 0 ? (other.y + other.height + geometry.y) / 2 : (geometry.y + geometry.height + other.y) / 2;
        }
        stackHint = {
            x: toStripX(column.x),
            y: (column.y - screenGeometry.y) * thumbScale,
            width: column.width * thumbScale,
            height: (column.bottom - column.y) * thumbScale,
            lineY: stacked ? NaN : (lineY - screenGeometry.y) * thumbScale,
        };
        return true;
    }

    function showMoveHint() {
        hideInsertHint();
        stackHint = null;
        moveHint = true;
    }

    function hideHints() {
        hideInsertHint();
        stackHint = null;
        moveHint = false;
    }

    // the margins let any part of the strip, also its ends, be panned to the wallpaper in the middle
    function minContentX() {
        return -flick.leftMargin;
    }

    function maxContentX() {
        return Math.max(minContentX(), flick.contentWidth - flick.width + flick.rightMargin);
    }

    function scrollTo(contentX) {
        snapAnimation.stop();
        flick.contentX = Layout.clamp(contentX, minContentX(), maxContentX());
    }

    // settles the row so that the column closest to the wallpaper's left edge lines up with it
    function snapToColumn() {
        if (columns.length === 0 || panHandler.active || flick.moving) {
            return;
        }
        if (scrollsKarousel && overviewRoot.draggedWindow === null) {
            if (syncingScroll) {
                resyncAfterSync = true;
            } else {
                syncKarouselScroll();
            }
            return;
        }
        const target = Layout.snapTarget(columns.map(column => toStripX(column.x)), flick.contentX + viewportLeft, viewportLeft, minContentX(), maxContentX());
        if (target !== null) {
            glideTo(target);
        }
    }

    function scheduleSnap() {
        snapTimer.restart();
    }

    function scrollBy(delta) {
        scrollTo(flick.contentX + delta);
    }

    // pans the preview smoothly by delta pixels, positive moves the content to the right,
    // the current desktop's real view follows when the panning stops, see snapToColumn
    function panBy(delta) {
        scrollBy(-delta);
        scheduleSnap();
    }

    function panning() {
        return panHandler.active || flick.moving || snapTimer.running;
    }

    // scrolls Karousel's real view by whole columns, so that the column at the wallpaper's left edge in the preview
    // is at the screen's left edge, then puts the view back on the wallpaper, where the windows now are
    function syncKarouselScroll() {
        // the active fullscreen or maximized window covers the screen whatever Karousel shows behind it, and the
        // wallpaper isn't where Karousel's view is then, see viewportShift
        if (viewportShift !== 0) {
            glideToViewport();
            return;
        }
        // Karousel's own columns, which its scroll key bindings count, not the floating windows, and also those the
        // search hides
        const lefts = karouselColumns().map(column => toStripX(column.x));
        if (lefts.length === 0) {
            glideToViewport();
            return;
        }
        const steps = Layout.scrollSteps(lefts, flick.contentX + viewportLeft, viewportFrame.x);
        if (steps === 0) {
            glideToViewport();
            return;
        }
        // Karousel's shortcuts go through D-Bus and it moves the windows one by one
        startKarouselSync(Kirigami.Units.longDuration * 2, Kirigami.Units.longDuration * 2);
        overviewRoot.karousel.scroll(steps);
    }

    // keeps the thumbnails where they are while Karousel moves the windows, until no window has moved for settleInterval,
    // or none did for firstInterval, see finishKarouselSync
    function startKarouselSync(firstInterval, settleInterval) {
        if (syncingScroll) {
            // e.g. focusing a window while the view is synced, wait for the slower of the two
            syncSettleInterval = Math.max(syncSettleInterval, settleInterval);
            syncTimer.interval = Math.max(syncTimer.interval, firstInterval);
            syncTimer.restart();
            return;
        }
        syncSettleInterval = settleInterval;
        syncTimer.interval = firstInterval;
        syncTimer.restart();
        snapAnimation.stop();
        // not a fullscreen or maximized window, its frame stays over the screen while Karousel moves its column
        const anchor = thumbItems().filter(thumb => !overviewRoot.sceneEffect.fillsScreen(thumb.window)).reduce((best, thumb) => best === null
            || Math.abs(thumb.layoutX - flick.contentX - viewportLeft) < Math.abs(best.layoutX - flick.contentX - viewportLeft) ? thumb : best, null);
        syncAnchor = anchor === null ? null : anchor.window;
        syncAnchorX = anchor === null ? NaN : toStripX(anchor.window.frameGeometry.x);
        holdThumbs = true;
        forEachThumb(thumb => { thumb.heldX = thumb.x - thumb.insetX; });
        syncingScroll = true;
    }

    // Karousel scrolls its view to the focused window, the preview glides after it instead of jumping,
    // also while the overview zooms into it
    // with center, Karousel then also scrolls it to the middle of the screen
    // activating it means the overview zooms into it after this, see OverviewScreen's activateWindow
    function focusWindow(window, activating = false, center = false) {
        const syncs = scrollsKarousel && overviewRoot.draggedWindow === null && hasWindow(window);
        if (syncs) {
            // Karousel moves the windows right away when the focus changes; when activating, also centering, which comes
            // later through D-Bus, the moves are taken in as they come until the overview zooms in, see rebaseHeld and
            // readyToZoom
            startKarouselSync(activating ? 5000 : Kirigami.Units.shortDuration, 0);
            syncWhileClosing = activating;
            lastKarouselMove = Date.now();
        }
        overviewRoot.focusWindow(window);
        if (syncs && center) {
            // once Karousel has scrolled for the focus change, its grouped scrolling can move a centered column to the
            // side for that; its centering toggles, from the middle it would scroll the window back to the side
            // a moment later: Karousel takes in the focus change of a stacked column a little later, and centering
            // before that narrows the column instead; the zoom waits for it, see readyToZoom
            centeringWindow = window;
            centeringTimer.restart();
        }
    }

    property var centeringWindow: null
    // the window centered, and until when the zoom waits for that, see readyToZoom
    property var centeredWindow: null
    property real centeringUntil: 0

    Timer {
        id: centeringTimer
        interval: 150
        onTriggered: {
            const window = row.centeringWindow;
            row.centeringWindow = null;
            // closed or no longer focused meanwhile, Karousel would center another one
            if (window === null || KWinComponents.Workspace.activeWindow !== window || row.isCentered(window)) {
                return;
            }
            row.overviewRoot.karousel.invoke([Layout.KiriShortcuts.scrollFocused]);
            // the zoom waits for it to arrive through D-Bus, see readyToZoom
            row.centeredWindow = window;
            row.centeringUntil = Date.now() + 400;
        }
    }

    // whether the window's column is in the middle of the area Karousel tiles in, give or take its rounding
    function isCentered(window) {
        const area = KWinComponents.Workspace.clientArea(KWinComponents.Workspace.MaximizeArea, overviewRoot.targetScreen, desktop);
        const column = karouselColumns().find(column => column.windows.includes(window));
        // apps like terminals round their size to their character cells, so their windows can be a little narrower than
        // the column Karousel centers; taking a centered one for one off center would scroll it away again
        return column !== undefined && Math.abs(column.x + column.width / 2 - (area.x + area.width / 2)) <= Kirigami.Units.smallSpacing * 2;
    }

    // Karousel is done moving the windows, they go where they really are, and the view moves by as much in the same frame,
    // so nothing moves on screen, then it glides to the wallpaper, Karousel's view can be a bit off from the preview,
    // e.g. because of the gaps or the ends of the strip
    // while zooming into a clicked window, Karousel's moves are taken in as they come, so it doesn't matter how late
    // they are: the held thumbnails and the view move by as much, so nothing moves on screen, and the glide to the
    // wallpaper starts over for what's left of the zoom
    function rebaseHeld() {
        if (syncAnchor === null || isNaN(syncAnchorX)) {
            return;
        }
        // from the window itself, this runs from the change handlers, before the thumbnails' bindings have caught up,
        // and Karousel can move a window back and forth within one rearrangement
        const x = toStripX(syncAnchor.frameGeometry.x);
        const delta = x - syncAnchorX;
        if (Math.abs(delta) < 0.01) {
            return;
        }
        syncAnchorX = x;
        lastKarouselMove = Date.now();
        // from where they are on screen, also those already gliding to their windows, see settleBlend, before the view
        // moves, which would move the glide along
        bakeHeld(delta);
        glideFrom = NaN;
        flick.contentX += delta;
        glideToViewport();
    }

    // the held thumbnails stay where they are on screen, shifted by delta with the view, from here on
    function bakeHeld(delta = 0) {
        forEachThumb(thumb => {
            if (!isNaN(thumb.heldX)) {
                thumb.heldX = thumb.x - thumb.insetX + delta;
            }
        });
    }

    // after clicking a window, the strip has glided so that the part of it on screen is under the wallpaper, so the
    // view is put exactly there, where the windows are on the screen, see OverviewScreen's activateWindow
    function finishKarouselSync(atViewport = false) {
        syncWhileClosing = false;
        glideFrom = NaN;
        const anchor = syncAnchor !== null ? thumbForWindow(syncAnchor) : null;
        const heldX = anchor !== null ? anchor.heldX : NaN;
        syncAnchor = null;
        syncingScroll = false;
        refreshBounds();
        if (atViewport) {
            flick.contentX = viewportFrame.x - viewportLeft;
        } else if (!isNaN(heldX)) {
            flick.contentX = Layout.clamp(flick.contentX + anchor.layoutX - anchor.insetX - heldX, minContentX(), maxContentX());
        }
        forEachThumb(thumb => { thumb.heldX = NaN; });
        // the thumbnails' bindings have already moved them, only then can they animate again,
        // unless syncing again already, see below
        Qt.callLater(() => {
            if (!row.syncingScroll) {
                row.holdThumbs = false;
            }
        });
        // when still panning, snapToColumn syncs again once it stops
        const resync = resyncAfterSync;
        resyncAfterSync = false;
        if (!panning() && !atViewport) {
            if (resync) {
                snapToColumn();
            } else {
                glideToViewport();
            }
        }
    }

    function glideToViewport() {
        if (syncWhileClosing) {
            // the clicked window on its way to where Karousel put it, starting and ending gently, it can be far;
            // all the way, the strip's ends aren't up to date while the thumbnails are held, so they don't limit it
            const target = viewportFrame.x - viewportLeft;
            bakeHeld();
            glideFrom = flick.contentX;
            glideTarget = target;
            glideTo(target, Kirigami.Units.longDuration * 1.5, Easing.InOutCubic);
        } else {
            glideTo(Layout.clamp(viewportFrame.x - viewportLeft, minContentX(), maxContentX()));
        }
    }

    // after clicking a window: Karousel is done moving the windows and the strip has glided to them,
    // the overview can zoom in
    function readyToZoom() {
        const centering = centeringTimer.running
            || (Date.now() < centeringUntil && centeredWindow !== null && !isCentered(centeredWindow));
        return !snapAnimation.running && !centering && Date.now() - lastKarouselMove > 40;
    }

    function glideTo(contentX, duration = Kirigami.Units.longDuration, easing = Easing.OutCubic) {
        snapAnimation.stop();
        snapAnimation.duration = duration;
        snapAnimation.easing.type = easing;
        snapAnimation.to = contentX;
        snapAnimation.start();
    }

    function centerOnViewport() {
        scrollTo(viewportFrame.x + viewportFrame.width / 2 - flick.width / 2);
    }

    // keeps the item within the wallpaper, uses where the thumbnail goes, not where its animation currently is
    function ensureVisible(item) {
        const x = item.layoutX ?? item.x;
        const width = item.layoutWidth ?? item.width;
        const left = flick.contentX + viewportLeft;
        if (x < left) {
            scrollTo(x - viewportLeft);
        } else if (x + width > left + viewportWidth) {
            scrollTo(x + width - viewportWidth - viewportLeft);
        }
    }

    // focusing the window makes Karousel scroll to it, like moving focus in Niri's overview
    function ensureWindowVisible(window) {
        const thumb = thumbForWindow(window);
        if (thumb !== null) {
            ensureVisible(thumb);
        }
    }

    function select(item, focus) {
        overviewRoot.selectedWindow = item.window;
        if (focus) {
            focusWindow(item.window);
        }
        // focusing it started a sync, which glides to where Karousel scrolled
        if (!focus || !syncingScroll) {
            ensureVisible(item);
        }
    }

    function selectNeighbour(delta) {
        const items = thumbItems();
        if (items.length === 0) {
            return;
        }
        const index = items.findIndex(thumb => thumb.window === overviewRoot.selectedWindow);
        const item = index === -1 ? items[delta > 0 ? 0 : items.length - 1] : items[Math.max(0, Math.min(items.length - 1, index + delta))];
        select(item, true);
        // selected with the keys, its stacked column spreads out, see fanWindows
        keyboardWindow = item.window;
        fanTimer.restart();
    }

    function selectClosestToViewport(focus) {
        const center = flick.contentX + flick.width / 2;
        let closest = null;
        for (const thumb of thumbItems()) {
            if (closest === null || Math.abs(thumb.x + thumb.width / 2 - center) < Math.abs(closest.x + closest.width / 2 - center)) {
                closest = thumb;
            }
        }
        if (closest !== null) {
            select(closest, focus);
        }
    }

    NumberAnimation {
        id: snapAnimation
        target: flick
        property: "contentX"
        easing.type: Easing.OutCubic
    }

    // Karousel moves the windows one by one after scrolling, the sync is done once they stop moving
    Timer {
        id: syncTimer
        onTriggered: row.finishKarouselSync()
    }

    Timer {
        id: boundsTimer
        interval: 0
        onTriggered: row.updateBounds()
    }

    // waits for a series of scroll events to end
    Timer {
        id: snapTimer
        interval: 200
        onTriggered: row.snapToColumn()
    }

    // right-click and drag pans the row, also over windows, and keeps going after release like a flick
    DragHandler {
        id: panHandler

        property real startContentX: 0
        property real lastVelocity: 0

        target: null
        acceptedButtons: Qt.RightButton
        // a touch has no buttons, Qt doesn't look at acceptedButtons for it, so it would take a window's drag
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        yAxis.enabled: false
        grabPermissions: PointerHandler.CanTakeOverFromAnything

        onActiveChanged: {
            if (active) {
                snapAnimation.stop();
                flick.cancelFlick();
                startContentX = flick.contentX;
                lastVelocity = 0;
            } else if (Math.abs(lastVelocity) > 100) {
                flick.flick(lastVelocity, 0);
            } else {
                row.snapToColumn();
            }
        }
        onTranslationChanged: {
            if (active) {
                row.scrollTo(startContentX - translation.x);
            }
        }
        onCentroidChanged: {
            if (active) {
                lastVelocity = centroid.velocity.x;
            }
        }
    }

    KWinComponents.WindowFilterModel {
        id: windowFilterModel
        activity: KWinComponents.Workspace.currentActivity
        desktop: row.desktop
        filter: row.overviewRoot.windowFilter
        // with the minimized ones, hidden in the strip, the model doesn't take a window back in when it's restored
        minimizedWindows: true
        windowType: ~KWinComponents.WindowFilterModel.Dock &
                    ~KWinComponents.WindowFilterModel.Desktop &
                    ~KWinComponents.WindowFilterModel.Notification &
                    ~KWinComponents.WindowFilterModel.CriticalNotification
        windowModel: KWinComponents.WindowModel {}
    }

    KWinComponents.WindowFilterModel {
        id: minimizedFilterModel
        activity: KWinComponents.Workspace.currentActivity
        desktop: row.desktop
        filter: row.overviewRoot.windowFilter
        minimizedWindows: true
        windowType: KWinComponents.WindowFilterModel.Normal | KWinComponents.WindowFilterModel.Dialog
        windowModel: KWinComponents.WindowModel {}
    }

    // the whole row lights up when a dragged window would move to this desktop, otherwise there's only the wallpaper
    Rectangle {
        width: row.width
        height: row.height
        visible: row.desktop !== null && row.moveHint
        color: row.style.highlightAlpha(0.25)
        border.width: 3
        border.color: Kirigami.Theme.highlightColor
        radius: Kirigami.Units.cornerRadius
        opacity: row.overviewRoot.zoom
    }

    // how far the wallpaper card seems to float above the overview, the selected desktop higher, the new desktop card lower
    property real elevation: desktop === null ? 0.5 : selected ? 2 : 1
    Behavior on elevation {
        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
    }

    // a shadow under the wallpaper instead of a frame around it, like Material's elevation: a tight ambient shadow
    // all around, and a soft one cast downwards that grows with the elevation
    Kirigami.ShadowedRectangle {
        x: row.cardLeft
        width: row.cardWidth
        height: row.height
        color: "transparent"
        radius: row.wallpaperRadius
        shadow.size: Kirigami.Units.gridUnit * 0.5
        shadow.color: Qt.rgba(0, 0, 0, 0.2)
        opacity: row.overviewRoot.zoom
    }

    Kirigami.ShadowedRectangle {
        x: row.cardLeft
        width: row.cardWidth
        height: row.height
        // only the shadow, a filling would show at the wallpaper's antialiased edges
        color: "transparent"
        radius: row.wallpaperRadius
        // lower than the windows on it, see WindowThumb
        shadow.size: Kirigami.Units.gridUnit * (0.5 + 0.75 * row.elevation)
        shadow.yOffset: Kirigami.Units.gridUnit * 0.25 * row.elevation
        shadow.color: Qt.rgba(0, 0, 0, 0.12 + 0.1 * row.elevation)
        opacity: row.overviewRoot.zoom
    }

    // the desktop's own wallpaper behind the part of the strip that is visible on screen, like Niri's workspaces,
    // the new desktop card shows the current desktop's, see-through, an empty desktop that isn't there yet
    Item {
        x: row.cardLeft
        width: row.cardWidth
        height: row.height
        clip: true
        opacity: row.desktop !== null ? 1 : (row.selected ? 0.6 : 0.35)
        layer.enabled: row.wallpaperRadius > 0
        layer.effect: RoundedCorners {
            radius: row.wallpaperRadius
        }

        KWinComponents.DesktopBackground {
            id: wallpaperItem
            width: row.screenGeometry.width
            height: row.screenGeometry.height
            scale: row.cardWidth / Math.max(1, row.screenGeometry.width)
            transformOrigin: Item.TopLeft
            activity: KWinComponents.Workspace.currentActivity
            desktop: row.desktop ?? KWinComponents.Workspace.currentDesktop
            outputName: row.overviewRoot.targetScreen.name
        }
    }

    // the blur behind translucent windows: blurred once, not for each window on every frame of the zoom or the panning;
    // as strong as the blur each window had of its own part, FastBlur's radius in the card's pixels, like the windows'
    Loader {
        id: blurLoader
        active: row.overviewRoot.config.BlurBehindWindows && row.desktop !== null

        sourceComponent: Item {
            // the blurred wallpaper, drawn only where the windows show it; live, but only redrawn when the wallpaper changes
            readonly property Item texture: blurredTexture

            width: row.screenGeometry.width * row.thumbScale
            height: row.screenGeometry.height * row.thumbScale

            FastBlur {
                id: wallpaperBlur
                anchors.fill: parent
                // FastBlur's largest radius, on a texture of half the size, so it's as strong as KWin's blur
                radius: 64
                source: ShaderEffectSource {
                    sourceItem: wallpaperItem
                    textureSize: Qt.size(Math.max(1, wallpaperBlur.width / 2), Math.max(1, wallpaperBlur.height / 2))
                }
            }

            ShaderEffectSource {
                id: blurredTexture
                sourceItem: wallpaperBlur
                hideSource: true
                visible: false
            }
        }
    }

    // highlights the new desktop card when a dragged window would go to a new desktop
    Rectangle {
        x: row.cardLeft
        width: row.cardWidth
        height: row.height
        visible: row.desktop === null && row.moveHint
        color: row.style.highlightAlpha(0.25)
        border.width: 3
        border.color: Kirigami.Theme.highlightColor
        radius: row.wallpaperRadius
    }

    Flickable {
        id: flick
        anchors.fill: parent
        // reaches a little above the row, where the strips to drag columns by are, above columns at the top of the screen:
        // a Flickable doesn't pass on events outside of itself; the margin keeps the content where it was, at the only
        // position the bounds allow
        anchors.topMargin: -Kirigami.Units.gridUnit * 2
        topMargin: Kirigami.Units.gridUnit * 2
        // not clipped, so that the wallpaper's shadow shows above and below the row
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: row.overviewRoot.draggedWindow === null
        contentWidth: Math.max((row.stripMaxX - row.stripMinX) * row.thumbScale + 2 * row.padding, row.minimizedEnd + row.padding)
        contentHeight: row.height
        leftMargin: row.viewportLeft
        rightMargin: row.viewportLeft

        onMovementEnded: row.snapToColumn()
        onFlickEnded: row.snapToColumn()

        // where the pointer is over the strip, see fanWindows; it sees the pointer over the thumbnails too, none of
        // them blocks hovering
        HoverHandler {
            onPointChanged: row.pointerMoved(hovered ? point.position : null)
            onHoveredChanged: row.pointerMoved(hovered ? point.position : null)
        }

        Item {
            width: flick.contentWidth
            height: flick.contentHeight

            TapHandler {
                onTapped: row.overviewRoot.desktopActions.switchToDesktop(row.desktop)
            }
        }

        // the part of the strip that is visible on screen, where the wallpaper and its shadow go, not drawn itself
        Item {
            id: viewportFrame
            x: row.toStripX(row.screenGeometry.x + row.viewportShift)
            width: row.screenGeometry.width * row.thumbScale
            height: row.height
        }

        // above each column with more than one window: a handle to drag the whole column by, and a button between
        // Karousel's stacked layout and the windows one under another
        Repeater {
            model: row.sharedColumns

            ColumnBar {
                strip: row
            }
        }

        DropHints {
            strip: row
        }

        Repeater {
            id: thumbs
            model: row.desktop !== null && !row.destroying ? windowFilterModel : null

            delegate: WindowThumb {
                // the linter doesn't match a component's own type inside its file
                strip: row // qmllint disable incompatible-type
                overviewRoot: row.overviewRoot
            }

            onItemAdded: row.scheduleUpdateBounds()
            onItemRemoved: row.scheduleUpdateBounds()
        }

        // minimized windows, smaller and dimmed after the strip, click one to restore it
        Repeater {
            id: minimizedThumbs
            model: row.showMinimized && !row.destroying ? minimizedFilterModel : null

            delegate: Item {
                id: minimizedThumb

                required property var window
                property real slotX: 0

                x: slotX
                y: (row.height - height) / 2
                width: window.frameGeometry.width * row.thumbScale * 0.6
                height: window.frameGeometry.height * row.thumbScale * 0.6
                visible: window.minimized && !window.skipSwitcher && (!row.overviewRoot.multipleScreens || window.output === row.overviewRoot.targetScreen)
                // less dimmed when it asks for attention, its ring would hardly show otherwise
                opacity: (minimizedHover.hovered && row.overviewRoot.draggedWindow === null || row.overviewRoot.needsAttention(window) ? 0.9 : 0.5)
                    * row.overviewRoot.zoom

                Accessible.role: Accessible.Button
                Accessible.name: window.caption

                onVisibleChanged: row.updateMinimized()
                onWidthChanged: row.updateMinimized()

                KWinComponents.WindowThumbnail {
                    anchors.fill: parent
                    wId: minimizedThumb.window.internalId
                    // larger like the other thumbnails, see WindowThumb
                    layer.enabled: row.overviewRoot.windowRadius > 0
                    layer.textureSize: row.overviewRoot.thumbTextureSize(width, height)
                    layer.smooth: true
                    layer.effect: RoundedCorners {
                        radius: row.overviewRoot.windowRadius * 0.6
                    }
                }

                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: Kirigami.Units.iconSizes.medium
                    height: width
                    source: "window-minimize"
                }

                AttentionRing {
                    windowRadius: row.overviewRoot.windowRadius * 0.6
                    baseColor: row.overviewRoot.attentionColor
                    visible: row.overviewRoot.needsAttention(minimizedThumb.window)
                }

                HoverHandler {
                    id: minimizedHover
                }

                TapHandler {
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onTapped: {
                        minimizedThumb.window.minimized = false;
                        row.overviewRoot.focusWindow(minimizedThumb.window);
                    }
                }
            }

            onItemAdded: row.updateMinimized()
            onItemRemoved: row.updateMinimized()
        }
    }

    // on the wallpaper, so in the wallpaper's colours rather than the overview's
    Rectangle {
        anchors.centerIn: parent
        width: Kirigami.Units.iconSizes.large
        height: width
        radius: width / 2
        color: Qt.rgba(0, 0, 0, row.selected ? 0.6 : 0.4)
        opacity: row.overviewRoot.zoom
        visible: row.desktop === null

        Kirigami.Icon {
            anchors.centerIn: parent
            width: Kirigami.Units.iconSizes.smallMedium
            height: width
            source: "list-add"
            color: "white"
            isMask: true
        }
    }

    DesktopPill {
        strip: row
    }

    Component.onCompleted: {
        updateBounds();
        centerOnViewport();
    }
}
