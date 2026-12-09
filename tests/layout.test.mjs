import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

// layout.js is a QML JavaScript library, load it without the .pragma line
const source = readFileSync(new URL("../package/contents/ui/layout.js", import.meta.url), "utf8")
    .replace(/^\.pragma library$/m, "");
const Layout = {};
vm.runInNewContext(source + "\nObject.assign(exports, { KiriShortcuts, KiriComponent, clamp, stripBounds, computeColumns, reorderTarget, insertHintX, stackMoves, stackBesideMoves, isStacked, fanOut, arrangeFills, fillShift, sharedColumn, ownColumn, slotX, clearX, coversArea, expelMoves, columnIndex, isTiledColumn, dropZone, scrollSteps, placeAtEnd, tileMoves, minimizedSlots, snapTarget, zoomScale, zoomOffset, wheelStep, touchpadScroll, edgeScrollSpeed, emptyDesktops, innerGaps, cssColor, unparked });", { exports: Layout });

const rect = (x, y, width, height) => ({ x, y, width, height });
// objects from the vm context have that context's prototypes, which deepEqual tells apart
const plain = value => JSON.parse(JSON.stringify(value));

test("stripBounds covers the screen when there are no windows", () => {
    assert.deepEqual(plain(Layout.stripBounds(rect(0, 0, 1920, 1080), [])), { minX: 0, maxX: 1920 });
});

test("stripBounds includes off-screen columns", () => {
    const bounds = Layout.stripBounds(rect(0, 0, 1920, 1080), [rect(-800, 0, 700, 1000), rect(1500, 0, 900, 1000)]);
    assert.deepEqual(plain(bounds), { minX: -800, maxX: 2400 });
});

test("computeColumns groups windows sharing x and width, sorted from left to right", () => {
    const columns = Layout.computeColumns([
        { window: "c", geometry: rect(1000, 0, 500, 1000) },
        { window: "a1", geometry: rect(0, 0, 800, 490) },
        { window: "a2", geometry: rect(0.4, 510, 800, 490) },
        { window: "b", geometry: rect(810, 0, 180, 1000) },
    ]);
    assert.deepEqual(plain(columns.map(column => column.windows)), [["a1", "a2"], ["b"], ["c"]]);
    assert.equal(columns[0].y, 0);
    assert.equal(columns[0].bottom, 1000);
});

test("computeColumns groups a stacked column, whose windows are offset from each other", () => {
    const columns = Layout.computeColumns([
        { window: "s2", geometry: rect(20, 30, 760, 970) },
        { window: "s1", geometry: rect(0, 0, 760, 970) },
        { window: "s3", geometry: rect(40, 60, 760, 970) },
        { window: "b", geometry: rect(810, 0, 760, 1000) },
    ]);
    assert.deepEqual(plain(columns.map(column => column.windows)), [["s1", "s2", "s3"], ["b"]]);
    assert.equal(columns[0].x, 0);
    assert.equal(columns[0].width, 800);
});

test("computeColumns groups windows whose size is rounded to their character cells", () => {
    const columns = Layout.computeColumns([
        { window: "k1", geometry: rect(417, 6, 850, 700) },
        { window: "k2", geometry: rect(417, 718, 843, 716) },
        { window: "k3", geometry: rect(1275, 6, 890, 1428) },
    ]);
    assert.deepEqual(plain(columns.map(column => column.windows)), [["k1", "k2"], ["k3"]]);
});

test("computeColumns keeps a narrower window over a column out of it", () => {
    const columns = Layout.computeColumns([
        { window: "tiled", geometry: rect(0, 0, 800, 1000) },
        { window: "dialog", geometry: rect(200, 300, 400, 300) },
    ]);
    assert.deepEqual(plain(columns.map(column => column.windows)), [["tiled"], ["dialog"]]);
});

test("computeColumns of an empty row is empty", () => {
    assert.deepEqual(plain(Layout.computeColumns([])), []);
});

test("reorderTarget counts the other columns left of the drop point", () => {
    const centers = [100, 300, 500, 700];
    assert.equal(Layout.reorderTarget(centers, 0, 600), 2);
    assert.equal(Layout.reorderTarget(centers, 3, 200), 1);
    assert.equal(Layout.reorderTarget(centers, 1, 0), 0);
    assert.equal(Layout.reorderTarget(centers, 1, 1000), 3);
    assert.equal(Layout.reorderTarget(centers, 2, 500), 2);
});

test("insertHintX is between the neighbouring columns", () => {
    const edges = [{ left: 0, right: 100 }, { left: 110, right: 300 }, { left: 310, right: 400 }];
    assert.equal(Layout.insertHintX(edges, 0), 0);
    assert.equal(Layout.insertHintX(edges, 1), 105);
    assert.equal(Layout.insertHintX(edges, 2), 305);
    assert.equal(Layout.insertHintX(edges, 3), 400);
});

test("insertHintX without other columns has nowhere to show", () => {
    assert.equal(Layout.insertHintX([], 0), null);
});

test("snapTarget lines up the closest column with the left edge", () => {
    assert.equal(Layout.snapTarget([10, 400, 900], 380, 10, 0, 2000), 390);
    assert.equal(Layout.snapTarget([10, 400, 900], 700, 10, 0, 2000), 890);
});

test("snapTarget stays within the scroll range", () => {
    assert.equal(Layout.snapTarget([10, 400, 900], 900, 10, 0, 500), 500);
    assert.equal(Layout.snapTarget([5], 0, 10, 0, 500), 0);
    assert.equal(Layout.snapTarget([5], 0, 300, -400, 500), -295);
});

test("snapTarget without columns has nothing to snap to", () => {
    assert.equal(Layout.snapTarget([], 100, 10, 0, 500), null);
});

test("zoom starts with the viewport frame filling the screen and ends at the overview", () => {
    const fullScale = 2;
    const origin = 300;
    // at zoom 0, the frame's corner lands on the screen's corner
    assert.equal(Layout.zoomScale(fullScale, 0) * origin + Layout.zoomOffset(fullScale, origin, 0), 0);
    assert.equal(Layout.zoomScale(fullScale, 1), 1);
    assert.equal(Layout.zoomOffset(fullScale, origin, 1), -0);
});

test("wheelStep moves one desktop per notch", () => {
    assert.deepEqual(plain(Layout.wheelStep(0, -120)), { accumulated: 0, step: 1 });
    assert.deepEqual(plain(Layout.wheelStep(0, 120)), { accumulated: 0, step: -1 });
});

test("wheelStep accumulates small touchpad deltas", () => {
    let state = { accumulated: 0, step: 0 };
    const steps = [];
    for (let i = 0; i < 10; i++) {
        state = Layout.wheelStep(state.accumulated, -30);
        steps.push(state.step);
    }
    assert.deepEqual(steps, [0, 0, 0, 1, 0, 0, 0, 1, 0, 0]);
});

test("wheelStep restarts when the direction changes", () => {
    assert.deepEqual(plain(Layout.wheelStep(100, -30)), { accumulated: -30, step: 0 });
});

test("edgeScrollSpeed is fastest at the edges and zero in the middle", () => {
    assert.equal(Layout.edgeScrollSpeed(0, 1000, 100), -1);
    assert.equal(Layout.edgeScrollSpeed(50, 1000, 100), -0.5);
    assert.equal(Layout.edgeScrollSpeed(500, 1000, 100), 0);
    assert.equal(Layout.edgeScrollSpeed(950, 1000, 100), 0.5);
    assert.equal(Layout.edgeScrollSpeed(1010, 1000, 100), 1);
});

test("stackMoves joins the neighbouring column directly", () => {
    const S = Layout.KiriShortcuts;
    assert.deepEqual(plain(Layout.stackMoves([1, 1, 1], 1, 0)), [S.windowMoveLeft]);
    assert.deepEqual(plain(Layout.stackMoves([1, 1, 1], 1, 2)), [S.windowMoveRight]);
});

test("stackMoves moves the column next to the target first", () => {
    const S = Layout.KiriShortcuts;
    assert.deepEqual(plain(Layout.stackMoves([1, 2, 1, 1], 3, 0)), [S.columnMoveLeft, S.columnMoveLeft, S.windowMoveLeft]);
    assert.deepEqual(plain(Layout.stackMoves([1, 1, 2, 1], 0, 3)), [S.columnMoveRight, S.columnMoveRight, S.windowMoveRight]);
});

test("stackMoves takes the window out of a shared column first", () => {
    const S = Layout.KiriShortcuts;
    // out to a new column on the right, which is then next to the target on the right
    assert.deepEqual(plain(Layout.stackMoves([2, 1], 0, 1)), [S.windowMoveRight, S.windowMoveRight]);
    assert.deepEqual(plain(Layout.stackMoves([1, 3], 1, 0)), [S.windowMoveRight, S.columnMoveLeft, S.windowMoveLeft]);
    assert.deepEqual(plain(Layout.stackMoves([2, 1, 1], 0, 2)), [S.windowMoveRight, S.columnMoveRight, S.windowMoveRight]);
});

test("stackMoves onto its own column does nothing", () => {
    assert.deepEqual(plain(Layout.stackMoves([2, 1], 0, 0)), []);
});

test("minimizedSlots lays windows out one after another", () => {
    assert.deepEqual(plain(Layout.minimizedSlots([100, 50], 1000, 10)), { xs: [1000, 1110], end: 1160 });
    assert.deepEqual(plain(Layout.minimizedSlots([], 1000, 10)), { xs: [], end: 1000 });
});

test("shortcut names match Kiri's actions", () => {
    assert.equal(Layout.KiriShortcuts.columnMoveLeft, "column-move-left");
    assert.equal(Layout.KiriShortcuts.columnMoveRight, "column-move-right");
    assert.equal(Layout.KiriShortcuts.windowMoveLeft, "window-move-left");
    assert.equal(Layout.KiriShortcuts.windowMoveRight, "window-move-right");
    assert.equal(Layout.KiriShortcuts.scrollLeftColumn, "grid-scroll-left-column");
    assert.equal(Layout.KiriShortcuts.scrollRightColumn, "grid-scroll-right-column");
    assert.equal(Layout.KiriShortcuts.scrollFocused, "grid-scroll-focused");
    assert.equal(Layout.KiriShortcuts.windowMoveUp, "window-move-up");
    assert.equal(Layout.KiriShortcuts.windowMoveDown, "window-move-down");
    assert.equal(Layout.KiriShortcuts.columnToggleStacked, "column-toggle-tabbed");
    assert.equal(Layout.KiriShortcuts.windowToggleFloating, "window-toggle-floating");
    assert.equal(Layout.KiriShortcuts.columnMoveToDesktop + 3, "column-move-to-desktop-no-focus-3");
});

test("emptyDesktops leaves out desktops with windows and kept ones", () => {
    assert.deepEqual(plain(Layout.emptyDesktops(["a", "b", "c", "d"], [["a"], ["a", "c"]], ["b"])), ["d"]);
});

test("emptyDesktops never removes every desktop", () => {
    assert.deepEqual(plain(Layout.emptyDesktops(["a", "b"], [], [])), ["b"]);
});

test("innerGaps measures the smallest gap between columns and between windows in a column", () => {
    // two columns 8 px apart, the second one with two windows 4 px apart, and a third column further away
    const geometries = [rect(0, 0, 100, 500), rect(108, 0, 100, 248), rect(108, 252, 100, 248), rect(300, 0, 100, 500)];
    assert.deepEqual(plain(Layout.innerGaps(geometries)), { horizontal: 8, vertical: 4 });
});

test("innerGaps has nothing to measure with a single window", () => {
    assert.deepEqual(plain(Layout.innerGaps([rect(0, 0, 100, 500)])), { horizontal: null, vertical: null });
});

test("innerGaps takes the most common gap, a window Karousel doesn't tile can be close to a column", () => {
    // columns 8 px apart, and a floating window 2 px after the last one
    const geometries = [rect(0, 0, 100, 500), rect(108, 0, 100, 500), rect(216, 0, 100, 500), rect(318, 100, 50, 50)];
    assert.equal(Layout.innerGaps(geometries).horizontal, 8);
});

test("tileMoves moves a window alone in its column next to the target", () => {
    const S = Layout.KiriShortcuts;
    assert.deepEqual(plain(Layout.tileMoves([1, 1, 1], 0, 2, 1)), [S.columnMoveRight, S.columnMoveRight]);
    assert.deepEqual(plain(Layout.tileMoves([1, 1, 1], 0, 2, -1)), [S.columnMoveRight]);
    assert.deepEqual(plain(Layout.tileMoves([1, 1, 1], 2, 0, -1)), [S.columnMoveLeft, S.columnMoveLeft]);
    // already there
    assert.deepEqual(plain(Layout.tileMoves([1, 1], 0, 1, -1)), []);
});

test("tileMoves takes the window out of a shared column", () => {
    const S = Layout.KiriShortcuts;
    assert.deepEqual(plain(Layout.tileMoves([2, 1], 0, 1, -1)), [S.windowMoveRight]);
    assert.deepEqual(plain(Layout.tileMoves([1, 2], 1, 0, 1)), [S.windowMoveRight, S.columnMoveLeft]);
    // beside the column it was in
    assert.deepEqual(plain(Layout.tileMoves([3], 0, 0, 1)), [S.windowMoveRight]);
    assert.deepEqual(plain(Layout.tileMoves([3], 0, 0, -1)), [S.windowMoveRight, S.columnMoveLeft]);
});

test("stackBesideMoves puts the window above or below the target in its column", () => {
    const S = Layout.KiriShortcuts;
    // joins at the bottom, below the only window there already
    assert.deepEqual(plain(Layout.stackBesideMoves([1, 1], 0, 0, 1, 0, 1)), [S.windowMoveRight]);
    assert.deepEqual(plain(Layout.stackBesideMoves([1, 1], 0, 0, 1, 0, -1)), [S.windowMoveRight, S.windowMoveUp]);
    assert.deepEqual(plain(Layout.stackBesideMoves([1, 3], 0, 0, 1, 1, -1)), [S.windowMoveRight, S.windowMoveUp, S.windowMoveUp]);
    // within its own column
    assert.deepEqual(plain(Layout.stackBesideMoves([3], 0, 0, 0, 2, 1)), [S.windowMoveDown, S.windowMoveDown]);
    assert.deepEqual(plain(Layout.stackBesideMoves([3], 0, 2, 0, 1, -1)), [S.windowMoveUp]);
    // already there
    assert.deepEqual(plain(Layout.stackBesideMoves([3], 0, 0, 0, 1, -1)), []);
});

test("isStacked tells overlapping windows from ones one under another", () => {
    assert.equal(Layout.isStacked([rect(0, 0, 800, 970), rect(8, 32, 800, 970)]), true);
    assert.equal(Layout.isStacked([rect(0, 0, 800, 490), rect(0, 500, 800, 490)]), false);
    assert.equal(Layout.isStacked([rect(0, 0, 800, 1000)]), false);
});

test("expelMoves takes the window out of its column to where it's dropped", () => {
    const S = Layout.KiriShortcuts;
    // right after its old column, left of it, after the last one
    assert.deepEqual(plain(Layout.expelMoves(0, 1)), [S.windowMoveRight]);
    assert.deepEqual(plain(Layout.expelMoves(1, 1)), [S.windowMoveRight, S.columnMoveLeft]);
    assert.deepEqual(plain(Layout.expelMoves(0, 3)), [S.windowMoveRight, S.columnMoveRight, S.columnMoveRight]);
    assert.deepEqual(plain(Layout.expelMoves(1, 0)), [S.windowMoveRight, S.columnMoveLeft, S.columnMoveLeft]);
});

test("columnIndex finds the column with the window", () => {
    const columns = [{ windows: ["a"] }, { windows: ["b", "c"] }];
    assert.equal(Layout.columnIndex(columns, "c"), 1);
    assert.equal(Layout.columnIndex(columns, "d"), -1);
});

test("isTiledColumn tells tiled columns from floating windows", () => {
    const area = rect(0, 0, 1920, 1080);
    // full height, with gaps
    assert.equal(Layout.isTiledColumn({ y: 6, bottom: 1074 }, area, 72), true);
    // a window that can't be as tall, but more than half
    assert.equal(Layout.isTiledColumn({ y: 6, bottom: 700 }, area, 72), true);
    // floating, limited to half of the height
    assert.equal(Layout.isTiledColumn({ y: 6, bottom: 540 }, area, 72), false);
    assert.equal(Layout.isTiledColumn({ y: 300, bottom: 1074 }, area, 72), false);
});

test("dropZone splits a window into sides, top and bottom, and middle", () => {
    assert.deepEqual(plain(Layout.dropZone(-0.4, 0, true)), { kind: "tile", side: -1 });
    assert.deepEqual(plain(Layout.dropZone(0.3, -0.45, true)), { kind: "tile", side: 1 });
    assert.deepEqual(plain(Layout.dropZone(0, -0.4, true)), { kind: "beside", side: -1 });
    assert.deepEqual(plain(Layout.dropZone(0.2, 0.35, true)), { kind: "beside", side: 1 });
    assert.deepEqual(plain(Layout.dropZone(0.1, 0.1, true)), { kind: "stack", side: 1 });
    // a column that isn't stacked: its halves
    assert.deepEqual(plain(Layout.dropZone(0.1, -0.1, false)), { kind: "beside", side: -1 });
    assert.deepEqual(plain(Layout.dropZone(0.1, 0.1, false)), { kind: "beside", side: 1 });
    // the boundaries belong to the inner zone
    assert.deepEqual(plain(Layout.dropZone(0.25, 0, true)), { kind: "stack", side: 1 });
    assert.deepEqual(plain(Layout.dropZone(0, 0.3, true)), { kind: "stack", side: 1 });
});

test("scrollSteps counts the columns between the view and the target", () => {
    const lefts = [0, 500, 1000, 1500];
    assert.equal(Layout.scrollSteps(lefts, 20, 990), 2);
    assert.equal(Layout.scrollSteps(lefts, 1480, 510), -2);
    assert.equal(Layout.scrollSteps(lefts, 700, 600), 0);
});

test("placeAtEnd puts a column after the others and as tall, or in the middle of an empty desktop", () => {
    const area = rect(0, 0, 1920, 1080);
    assert.deepEqual(plain(Layout.placeAtEnd([], area, 800, 10)), { x: 560, y: 0, height: 1080 });
    assert.deepEqual(plain(Layout.placeAtEnd([rect(6, 6, 800, 520), rect(6, 536, 800, 538), rect(816, 6, 900, 1068)], area, 600, 10)),
        { x: 1726, y: 6, height: 1068 });
});

test("computeColumns keeps a floating window of the same width over a column out of it", () => {
    const columns = Layout.computeColumns([
        { window: "a", geometry: rect(0, 6, 1000, 700) },
        { window: "b", geometry: rect(0, 716, 1000, 700) },
        // floating, a bit to the side, over both
        { window: "floating", geometry: rect(150, 300, 1000, 540) },
        // floating, lined up with the column, but over it much more than a stacked column offsets its windows
        { window: "aligned", geometry: rect(2, 400, 1000, 540) },
    ]);
    assert.deepEqual(plain(columns.find(column => column.windows.includes("a")).windows), ["a", "b"]);
    assert.equal(columns.length, 3);
});

test("slotX finds a column's place among the other columns as they are now", () => {
    const slot = { x: 328, width: 933 };
    const area = { x: 32, width: 3408 };
    const column = x => ({ x: x, width: 933 });
    // the middle one, wherever Karousel has scrolled them since
    assert.equal(Layout.slotX(slot, [column(328), column(2210)], area, 8), 1269);
    assert.equal(Layout.slotX(slot, [column(2210), column(-613), column(328), column(3151)], area, 8), 1269);
    // the gap not measured yet
    assert.equal(Layout.slotX(slot, [column(328), column(2210)], area, 0), 1269);
    // the first or the last, the one on screen, with the gap between the others
    assert.equal(Layout.slotX(slot, [column(1277), column(2226)], area, 0), 328);
    assert.equal(Layout.slotX(slot, [column(1269), column(2210)], area, 8), 328);
    assert.equal(Layout.slotX(slot, [column(328), column(1269)], area, 8), 2210);
    // both on screen, the one nearer to where it was
    assert.equal(Layout.slotX({ x: 2000, width: 933 }, [column(1269)], area, 8), 2210);
    assert.equal(Layout.slotX(slot, [column(1269)], area, 8), 328);
    assert.equal(Layout.slotX(slot, [], area, 8), 328);
});

test("coversArea tells fullscreen and maximized geometries from tiled ones", () => {
    const area = rect(0, 0, 1920, 1036);
    // maximized, fullscreen
    assert.equal(Layout.coversArea(rect(0, 0, 1920, 1036), area), true);
    assert.equal(Layout.coversArea(rect(0, 0, 1920, 1080), area), true);
    // a full-width column keeps the outer gaps, a column maximized vertically only is narrower
    assert.equal(Layout.coversArea(rect(6, 6, 1908, 1024), area), false);
    assert.equal(Layout.coversArea(rect(500, 0, 640, 1036), area), false);
});

test("fanOut spreads a column's windows one under another, as tall as each other", () => {
    const column = { x: 100, y: 10, width: 900, bottom: 1010 };
    // as wide as the column
    assert.deepEqual(plain(Layout.fanOut(column, 2, 0, 0, 3)), { x: 100, y: 10, width: 900, height: 500 });
    assert.deepEqual(plain(Layout.fanOut(column, 2, 1, 0, 3)), { x: 100, y: 510, width: 900, height: 500 });
    // narrower, in the middle
    assert.deepEqual(plain(Layout.fanOut(column, 2, 1, 0, 1)), { x: 300, y: 510, width: 500, height: 500 });
    // with a gap between them
    const column3 = { x: 100, y: 10, width: 900, bottom: 1029 };
    assert.deepEqual(plain(Layout.fanOut(column3, 3, 0, 10, 3)), { x: 100, y: 10, width: 900, height: 333 });
    assert.deepEqual(plain(Layout.fanOut(column3, 3, 2, 10, 3)), { x: 100, y: 696, width: 900, height: 333 });
});

test("wheelStep keeps counting over events without vertical movement", () => {
    assert.deepEqual(plain(Layout.wheelStep(-60, 0)), { accumulated: -60, step: 0 });
});

test("touchpadScroll moves a desktop per stretch of a swipe and keeps a swipe to one direction", () => {
    const swipe = (moves, start = 0) => {
        let state = null;
        let pan = 0;
        const steps = [];
        moves.forEach(([dx, dy], i) => {
            const result = Layout.touchpadScroll(state, dx, dy, start + i * 10);
            state = result.state;
            pan += result.pan;
            if (result.step !== 0) {
                steps.push(result.step);
            }
        });
        return { state: state, pan: pan, steps: steps };
    };
    // a short swipe up, with a little sideways movement: one desktop, no panning
    const up = swipe(Array(10).fill([3, 30]));
    assert.deepEqual(up.steps, [-1]);
    assert.equal(up.pan, 0);
    // a longer one goes further
    assert.deepEqual(swipe(Array(30).fill([0, 30])).steps, [-1, -1, -1]);
    // sideways: pans, no desktop change
    const side = swipe(Array(20).fill([30, -4]));
    assert.deepEqual(side.steps, []);
    assert.equal(side.pan, 30 * 20);
    // all of a sideways swipe pans, also the start, before its direction was decided
    assert.equal(swipe(Array(5).fill([8, 0])).pan, 40);
    // going back the other way counts from there: 200 up, then 240 down is a desktop
    assert.deepEqual(swipe(Array(10).fill([0, 20]).concat(Array(12).fill([0, -20]))).steps, [1]);
    // a pause starts a new swipe, which decides its direction again
    const state = swipe(Array(10).fill([0, -30])).state;
    const second = Layout.touchpadScroll(state, 30, 0, state.last + 500);
    assert.equal(second.state.axis, "x");
});

test("arrangeFills and fillShift move the columns after a fullscreen window aside by how much wider it's shown", () => {
    // its place at 950, 933 wide, shown 3440 wide: the next column, a gap after its place, comes after it
    const fills = Layout.arrangeFills([{ slot: rect(950, 0, 933, 1440), x: 950, shown: rect(0, 0, 3440, 1440), gap: 0 }]);
    assert.equal(fills[0].shift, 0);
    assert.equal(Layout.fillShift(fills, 8), 0);
    assert.equal(Layout.fillShift(fills, 1891), 2507);
    // two of them, in any order: the second one is moved by the first
    const two = Layout.arrangeFills([{ slot: rect(1891, 0, 933, 1440), x: 1891, shown: rect(0, 0, 3440, 1440), gap: 0 }, { slot: rect(950, 0, 933, 1440), x: 950, shown: rect(0, 0, 3440, 1440), gap: 0 }]);
    assert.deepEqual(two.map(fill => [fill.x, fill.shift]), [[950, 0], [1891, 2507]]);
    assert.equal(Layout.fillShift(two, 2832), 5014);
    // shown as big as its place, e.g. in a column with other windows: nothing moves
    assert.equal(Layout.fillShift(Layout.arrangeFills([{ slot: rect(950, 0, 933, 1440), x: 950, shown: rect(0, 0, 933, 1440), gap: 0 }]), 1891), 0);
    // two with no known place, where they really are: one after the other, in the given order, a gap after each
    const unknown = Layout.arrangeFills([{ slot: null, x: 32, shown: rect(0, 0, 3408, 1440), gap: 8 }, { slot: null, x: 32, shown: rect(0, 0, 3408, 1440), gap: 8 }]);
    assert.deepEqual(unknown.map(fill => fill.shift), [0, 3416]);
    // a column just left of one stays where it is
    assert.equal(Layout.fillShift(unknown.slice(0, 1), 28), 0);
    assert.equal(Layout.fillShift(unknown.slice(0, 1), 32), 3416);
});

test("sharedColumn tells a window alone in its column from one sharing it", () => {
    const area = rect(0, 0, 1920, 1080);
    assert.equal(Layout.sharedColumn(rect(16, 16, 900, 1048), area, []), false);
    // stacked, the top one and the bottom one
    assert.equal(Layout.sharedColumn(rect(16, 16, 900, 1016), area, []), true);
    assert.equal(Layout.sharedColumn(rect(24, 48, 900, 1016), area, []), true);
    // the lower half of a column
    assert.equal(Layout.sharedColumn(rect(16, 548, 900, 516), area, []), true);
    // outer gaps that differ at the top and the bottom, told from a column of a single window
    const lone = { y: 0, bottom: 1064, windows: ["a"] };
    const pair = { y: 0, bottom: 500, windows: ["b", "c"] };
    assert.equal(Layout.sharedColumn(rect(16, 0, 900, 1064), area, [pair, lone]), false);
    assert.equal(Layout.sharedColumn(rect(16, 0, 900, 524), area, [pair, lone]), true);
});

test("ownColumn finds the column as wide as the window nearest to where it was", () => {
    const columns = [{ x: 16, width: 900 }, { x: 930, width: 640 }, { x: 1580, width: 900 }];
    assert.equal(Layout.ownColumn(columns, rect(1200, 16, 905, 1016), 36).x, 1580);
    assert.equal(Layout.ownColumn(columns, rect(200, 16, 905, 1016), 36).x, 16);
    assert.equal(Layout.ownColumn(columns, rect(200, 16, 1200, 1016), 36), null);
    // the one with room where it was, the lower half, before a nearer one as tall as the screen
    const split = [{ x: 16, y: 16, bottom: 1064, width: 900 }, { x: 1580, y: 16, bottom: 532, width: 900 }];
    assert.equal(Layout.ownColumn(split, rect(200, 548, 900, 516), 36).x, 1580);
});

test("clearX shows a window with no known place after the columns reaching over where it is", () => {
    assert.equal(Layout.clearX(0, [rect(-400, 0, 900, 1000), rect(508, 0, 600, 1000)], 8), 508);
    assert.equal(Layout.clearX(0, [rect(-900, 0, 892, 1000)], 8), 0);
});

test("cssColor reads Kiri's colours with the alpha last", () => {
    assert.deepEqual(plain(Layout.cssColor("#ff000080")), { r: 1, g: 0, b: 0, a: 128 / 255 });
    assert.deepEqual(plain(Layout.cssColor("#00ff00")), { r: 0, g: 1, b: 0, a: 1 });
    assert.deepEqual(plain(Layout.cssColor("#f008")), { r: 1, g: 0, b: 0, a: 136 / 255 });
    assert.equal(Layout.cssColor("blue"), null);
    assert.equal(Layout.cssColor(""), null);
    assert.equal(Layout.cssColor(undefined), null);
});

test("computeColumns puts the shown window of a tabbed column first", () => {
    const rect = { x: 0, y: 0, width: 500, height: 1000 };
    const columns = Layout.computeColumns([
        { window: { id: "a", stackingOrder: 3 }, geometry: rect },
        { window: { id: "b", stackingOrder: 5 }, geometry: rect },
        { window: { id: "c", stackingOrder: 4 }, geometry: rect },
    ]);
    assert.equal(columns.length, 1);
    assert.deepEqual(plain(columns[0].windows.map(window => window.id)), ["b", "c", "a"]);
    assert.equal(Layout.isStacked([rect, rect, rect]), true);
});

test("unparked moves a parked window back up to its screen", () => {
    // two screens one above the other, 1080 high each: parked at the bottom of both, 1080 below the lower one's top
    assert.deepEqual(plain(Layout.unparked({ x: 3000, y: 1088 + 1080, width: 500, height: 1000 }, 2160, 1080)),
                     { x: 3000, y: 1088, width: 500, height: 1000 });
    assert.deepEqual(plain(Layout.unparked({ x: 3000, y: 2160 + 8, width: 500, height: 1000 }, 2160, 0)),
                     { x: 3000, y: 8, width: 500, height: 1000 });
    const shown = { x: 100, y: 8, width: 500, height: 1000 };
    assert.equal(Layout.unparked(shown, 2160, 0), shown);
});
