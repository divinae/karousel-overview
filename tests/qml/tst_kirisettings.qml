import QtQuick
import QtTest
import "../../package/contents/ui"
TestCase {
    name: "KiriSettings"
    KiriSettings { id: k }
    function test_values() {
        compare(k.cornerRadius, 12);
        compare(k.focusRingWidth, 3);
        verify(Math.abs(k.focusRingColor.a - 0x73 / 255) < 0.01, "alpha " + k.focusRingColor.a);
        verify(Math.abs(k.focusRingColor.r - 0x1a / 255) < 0.01, "red " + k.focusRingColor.r);
        compare(k.focusRingEnabled, true);
        compare(k.dynamicDesktops, true);
    }
}
