// Reef Aquarium tray widget: all of the screensaver's settings in the tray popup.
// It reads and writes ~/.config/reef/reef.toml through ~/.local/bin/reef-config (installed by
// launcher/install.sh), turns the idle launcher (reef-idle.service) on and off, and previews.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    readonly property string service: "reef-idle.service"
    readonly property string tool: "\"$HOME/.local/bin/reef-config\""
    property bool active: false
    property bool known: false
    property bool loading: true
    property var cfg: ({})
    property var pending: ({})
    property string error: ""
    property bool quitted: false             // Quit used: the icon is gone from the tray

    readonly property var fish: [            // (row by row: long names on the left, short on the right)
        { key: "green_chromis", name: i18n("Green chromis"), most: 30 },
        { key: "blue_tang", name: i18n("Blue tang"), most: 10 },
        { key: "yellow_tang", name: i18n("Yellow tang"), most: 10 },
        { key: "ocellaris_clownfish", name: i18n("Clownfish"), most: 10 },
        { key: "royal_gramma", name: i18n("Royal gramma"), most: 10 },
        { key: "firefish_goby", name: i18n("Firefish"), most: 10 },
        { key: "mandarin_dragonet", name: i18n("Mandarin dragonet"), most: 10 },
        { key: "garden_eel", name: i18n("Garden eels"), most: 10 },
        { key: "cleaner_shrimp", name: i18n("Cleaner shrimp"), most: 3 },
        { key: "starfish", name: i18n("Starfish"), most: 10 },
    ]
    readonly property var screens: [
        { value: "span", text: i18n("One wide tank across two screens") },
        { value: "mirror", text: i18n("The same tank on every screen") },
        { value: "primary", text: i18n("Only the main screen") },
    ]
    readonly property var rates: [
        { value: 0, text: i18n("As fast as the screen") },
        { value: 60, text: i18n("60 fps") },
        { value: 30, text: i18n("30 fps (cooler, quieter)") },
    ]
    readonly property var lights: [
        { value: "clock", text: i18n("Follow the time of day") },
        { value: "day", text: i18n("Always day") },
        { value: "blue", text: i18n("Always blue (dawn and dusk)") },
        { value: "night", text: i18n("Always night (moonlight)") },
        { value: "cycle", text: i18n("A whole day in 24 minutes") },
    ]

    Plasmoid.icon: "preferences-desktop-screensaver"
    // right-click menu: Quit closes the tank if it is running, stops the idle launcher and takes
    // the icon out of the tray (a tray widget lives inside plasmashell, so hiding is its way of
    // exiting). Both come back at the next login, or as soon as reef-idle.service runs again.
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Start Reef Aquarium now")
            icon.name: "media-playback-start"
            onTriggered: root.preview()
        },
        PlasmaCore.Action {
            text: i18n("Quit Reef Aquarium")
            icon.name: "application-exit"
            onTriggered: root.quit()
        }
    ]
    Plasmoid.status: quitted ? PlasmaCore.Types.HiddenStatus : PlasmaCore.Types.ActiveStatus
    toolTipMainText: i18n("Reef Aquarium")
    toolTipSubText: !known ? "" : active
        ? i18n("On: starts after %1 min idle", Math.round((cfg.timeout || 300) / 60))
        : i18n("Off")

    function indexOf(list, value) {
        for (let i = 0; i < list.length; i++) if (list[i].value === value) return i
        return 0
    }
    function load() {
        exec.run(tool + " get", (code, out, err) => {
            if (code !== 0) { error = String(err || out).trim() || i18n("reef-config is missing: run launcher/install.sh"); return }
            try { loading = true; cfg = JSON.parse(out); error = "" } catch (e) { error = String(e) }
            loading = false
        })
        exec.run("systemctl --user is-active " + service + "; echo", (code, out) => {
            active = out.trim().split("\n")[0] === "active"
            known = true
        })
    }
    // a change: write it half a second later, with any others made meanwhile
    function set(key, value) {
        if (loading || cfg[key] === value) return
        const c = Object.assign({}, cfg); c[key] = value; cfg = c
        const p = Object.assign({}, pending); p[key] = value; pending = p
        writeTimer.restart()
    }
    function write() {
        const args = Object.keys(pending).map(k => {
            const v = pending[k]
            return k + "=" + (typeof v === "string" ? "'\"" + v + "\"'" : String(v))
        })
        const restart = pending.timeout !== undefined
        pending = ({})
        if (args.length === 0) return
        exec.run(tool + " set " + args.join(" ") + (restart ? " && systemctl --user try-restart " + service : "")
                 + " # " + Date.now(), (code, out, err) => {
            error = code === 0 ? "" : String(err || out).trim()
        })
    }
    function setEnabled(on) {
        exec.run("systemctl --user " + (on ? "enable --now " : "disable --now ") + service + " # " + Date.now(), load)
    }
    function quit() {
        root.expanded = false
        root.quitted = true
        exec.run("\"$HOME/.local/bin/reef\" --quit; systemctl --user stop " + service + " # " + Date.now(), load)
    }
    function preview() {
        root.expanded = false
        if (Object.keys(pending).length > 0) { writeTimer.stop(); write() }
        // a moment for the popup to close and the hand to leave the mouse
        exec.run("sleep 1.5; systemd-run --user --collect \"$HOME/.local/bin/reef\" --screensaver # " + Date.now())
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        property var callbacks: ({})
        onNewData: (source, data) => {
            const cb = callbacks[source]
            delete callbacks[source]
            disconnectSource(source)
            if (cb) cb(data["exit code"], data["stdout"], data["stderr"])
        }
        function run(cmd, cb) {
            if (cb) callbacks[cmd] = cb
            connectSource(cmd)
        }
    }
    Timer { id: writeTimer; interval: 500; onTriggered: root.write() }
    // while quit: back in the tray once the idle launcher is running again
    Timer {
        interval: 15000; repeat: true; running: root.quitted
        onTriggered: exec.run("systemctl --user is-active " + service + "; echo # " + Date.now(), (code, out) => {
            if (out.trim().split("\n")[0] === "active") { root.quitted = false; root.load() }
        })
    }
    Component.onCompleted: load()
    onExpandedChanged: if (root.expanded) root.load()

    // scrolls when the screen is too short for it all; the column takes the scroll area's width
    fullRepresentation: PlasmaComponents.ScrollView {
        id: scroll
        // never narrower than the content needs (the fish names in full, two to a row)
        // (plus the scroll bar's width: in the tray popup the bar takes its room out of the column,
        // and the two fish columns ran into each other)
        Layout.minimumWidth: column.implicitWidth + 2 * Kirigami.Units.largeSpacing
                             + Kirigami.Units.gridUnit * 1.5
        Layout.preferredWidth: Layout.minimumWidth
        Layout.preferredHeight: Math.min(column.implicitHeight + 2 * Kirigami.Units.largeSpacing, Kirigami.Units.gridUnit * 36)
        Layout.minimumHeight: Kirigami.Units.gridUnit * 12
        contentWidth: availableWidth
        contentHeight: column.implicitHeight + 2 * Kirigami.Units.largeSpacing

        ColumnLayout {
            id: column
            x: Kirigami.Units.largeSpacing
            y: Kirigami.Units.largeSpacing
            width: scroll.availableWidth - 2 * Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.smallSpacing

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                visible: root.error !== ""
                type: Kirigami.MessageType.Error
                text: root.error
            }
            RowLayout {
                Layout.fillWidth: true
                Kirigami.Heading { level: 3; text: i18n("Reef Aquarium"); Layout.fillWidth: true }
                PlasmaComponents.Button {
                    icon.name: "media-playback-start"
                    text: i18n("Preview")
                    onClicked: root.preview()
                }
            }
            RowLayout {
                Layout.fillWidth: true
                PlasmaComponents.Label { text: i18n("Start when the desktop is idle"); Layout.fillWidth: true }
                PlasmaComponents.Switch {
                    checked: root.active
                    onToggled: root.setEnabled(checked)
                }
            }

            GridLayout {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing
                columns: 2
                columnSpacing: Kirigami.Units.largeSpacing

                PlasmaComponents.Label { text: i18n("Idle time (minutes)") }
                PlasmaComponents.SpinBox {
                    from: 1; to: 120
                    value: Math.max(1, Math.round((root.cfg.timeout || 300) / 60))
                    onValueModified: root.set("timeout", value * 60)
                }
                PlasmaComponents.Label { text: i18n("Lighting") }
                PlasmaComponents.ComboBox {
                    Layout.fillWidth: true
                    model: root.lights; textRole: "text"
                    currentIndex: root.indexOf(root.lights, root.cfg.lighting)
                    onActivated: root.set("lighting", root.lights[currentIndex].value)
                }
                PlasmaComponents.Label { text: i18n("Two screens") }
                PlasmaComponents.ComboBox {
                    Layout.fillWidth: true
                    model: root.screens; textRole: "text"
                    currentIndex: root.indexOf(root.screens, root.cfg.multi_monitor)
                    onActivated: root.set("multi_monitor", root.screens[currentIndex].value)
                }
                PlasmaComponents.Label { text: i18n("Frame rate") }
                PlasmaComponents.ComboBox {
                    Layout.fillWidth: true
                    model: root.rates; textRole: "text"
                    currentIndex: root.indexOf(root.rates, root.cfg.max_fps)
                    onActivated: root.set("max_fps", root.rates[currentIndex].value)
                }
            }
            PlasmaComponents.CheckBox {
                text: i18n("Keep the screens on while it runs (no screen-off or lock)")
                checked: !!root.cfg.keep_awake
                onToggled: root.set("keep_awake", checked)
            }
            RowLayout {
                PlasmaComponents.CheckBox {
                    id: soundBox
                    text: i18n("Bubbling water sound")
                    checked: root.cfg.bubbles_sound !== false
                    onToggled: root.set("bubbles_sound", checked)
                }
                PlasmaComponents.ComboBox {
                    enabled: soundBox.checked
                    model: [i18n("Water 1"), i18n("Water 2"), i18n("Water 3")]
                    readonly property var names: ["water", "water2", "water3"]
                    currentIndex: Math.max(0, names.indexOf(root.cfg.water_sound || "water2"))
                    onActivated: root.set("water_sound", names[currentIndex])
                }
            }

            Kirigami.Heading { level: 4; text: i18n("Fish"); Layout.topMargin: Kirigami.Units.largeSpacing }
            GridLayout {                       // two fish to a row
                Layout.fillWidth: true
                columns: 2
                columnSpacing: Kirigami.Units.gridUnit
                rowSpacing: Kirigami.Units.smallSpacing
                Repeater {
                    model: root.fish
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        PlasmaComponents.Label {
                            text: modelData.name
                            Layout.fillWidth: true
                            Layout.minimumWidth: implicitWidth
                        }
                        PlasmaComponents.SpinBox {
                            from: 0; to: modelData.most
                            value: root.cfg[modelData.key] !== undefined ? root.cfg[modelData.key] : 0
                            onValueModified: root.set(modelData.key, value)
                        }
                    }
                }
            }
            PlasmaComponents.CheckBox {
                text: i18n("Zebra moray")
                checked: root.cfg.zebra_moray !== 0
                onToggled: root.set("zebra_moray", checked ? 1 : 0)
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.largeSpacing
                Layout.preferredWidth: Kirigami.Units.gridUnit * 20     // (wraps: no say in the width)
                wrapMode: Text.WordWrap
                opacity: 0.7
                font: Kirigami.Theme.smallFont
                text: i18n("Changes apply the next time the tank starts. Keep the idle time shorter than Plasma's screen lock, or the lock comes first. Any key, click or mouse move closes the tank.")
            }
        }
    }
}
