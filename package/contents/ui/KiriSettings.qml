import QtQuick
import QtCore as QC
import org.kde.kirigami as Kirigami
import "layout.js" as Layout

// Kiri's own settings the overview follows, so that its windows look as Kiri draws them; read from kwinrc each time the
// overview opens, Kiri's defaults where they aren't set
QtObject {
    id: kiri

    property int cornerRadius: 0
    property bool focusRingEnabled: true
    property int focusRingWidth: 4
    property color focusRingColor: "#7fc8ff"
    // Kiri keeps one empty desktop at the end and removes the others itself, except its named ones
    property bool dynamicDesktops: true

    function reload() {
        settings.sync();
        const value = (key, fallback) => {
            const read = settings.value(key, fallback);
            return read === undefined || read === null || String(read) === "" ? fallback : read;
        };
        const flag = (key, fallback) => String(value(key, fallback)) === "true";
        cornerRadius = Math.max(0, Number(value("cornerRadius", 0)) || 0);
        focusRingEnabled = flag("focusRingEnabled", true);
        focusRingWidth = Math.max(1, Number(value("focusRingWidth", 4)) || 4);
        const color = Layout.cssColor(value("focusRingActiveColor", "#7fc8ff"));
        focusRingColor = flag("focusRingUseAccent", false) || color === null ? Kirigami.Theme.highlightColor : Qt.rgba(color.r, color.g, color.b, color.a);
        dynamicDesktops = flag("dynamicDesktops", true);
    }

    readonly property QC.Settings settings: QC.Settings {
        category: "Script-kiri"
        location: QC.StandardPaths.writableLocation(QC.StandardPaths.GenericConfigLocation) + "/kwinrc"
    }

    Component.onCompleted: reload()
}
