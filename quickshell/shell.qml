import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import Quickshell.Services.Mpris
import Quickshell.Services.Notifications
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    property bool overviewOpen: false
    property bool overviewVisible: false
    property int currentTab: 0
    property var clockDate: new Date()

    property var activePlayer: {
        const players = Mpris.players.values

        for (let i = 0; i < players.length; i++) {
            if (players[i].isPlaying)
                return players[i]
        }

        return players.length > 0 ? players[0] : null
    }

    property var weatherData: null
    property string weatherError: ""

    property real cpuUsage: 0
    property real ramUsage: 0
    property string cpuTemp: "N/A"

    property string gpuUsage: "N/A"
    property string gpuTemp: "N/A"
    property string gpuClock: "N/A"
    property real uptimeSeconds: 0
    property bool wifiEnabled: false
    property bool bluetoothEnabled: false
    property string batteryLevel: "N/A"
    property string powerMode: "unknown"
    property bool powerMenuOpen: false
    property bool powerOptionsOpen: false
    property bool powerOptionsVisible: false
    property bool notificationPopupVisible: false
    property bool notificationPopupPanelVisible: false
    property var latestNotification: null

    onNotificationPopupVisibleChanged: {
        if (notificationPopupVisible) {
            notificationPopupHideTimer.stop()
        } else if (notificationPopupPanelVisible) {
            notificationPopupHideTimer.restart()
        }
    }

    function formatUptime(seconds) {
        const days = Math.floor(seconds / 86400)
        const hours = Math.floor((seconds % 86400) / 3600)
        const minutes = Math.floor((seconds % 3600) / 60)

        if (days > 0)
            return days + "d " + hours + "h " + minutes + "m"

            return hours + "h " + minutes + "m"
    }

    // FOCUSED APPLICATION LABEL
    function focusedAppLabel() {
        const window = Hyprland.activeToplevel

        if (!window)
            return "🖥️ Desktop"

            const appId = String(window.appId || "").toLowerCase()

            if (appId.includes("chrome"))
                return "🌐 Chrome"
                if (appId.includes("brave"))
                    return "🦁 Brave"
                    if (appId.includes("firefox"))
                        return "🦊 Firefox"
                        if (appId.includes("dolphin"))
                            return "📁 Dolphin"
                            if (appId.includes("code") || appId.includes("vscode"))
                                return "💻 Visual Studio Code"
                                if (appId.includes("terminal") || appId.includes("alacritty") || appId.includes("kitty"))
                                    return "⌨️ Terminal"
                                    if (appId.includes("steam"))
                                        return "🎮 Steam"
                                        if (appId.includes("discord"))
                                            return "💬 Discord"
                                            if (appId.includes("spotify"))
                                                return "🎵 Spotify"

                                                // Use the desktop app ID when it is available, otherwise fall back
                                                // to the window title so the indicator never appears empty.
                                                const name = window.appId || window.title || "Application"
                                                return "▣ " + String(name).replace(/[-_.]/g, " ")
    }

    // OVERVIEW FUNCTIONS
    function showOverview() {
        closeTimer.stop()
        hideTimer.stop()
        overviewVisible = true
        overviewOpen = true
    }

    function closeOverview() {
        overviewOpen = false
        hideTimer.start()
    }

    // DESKTOP NOTIFICATIONS — CUSTOM POPUP ONLY
    NotificationServer {
        id: notificationServer
        keepOnReload: true
        persistenceSupported: true

        onNotification: notification => {
            notification.tracked = true
            root.latestNotification = {
                appName: notification.appName,
                summary: notification.summary,
                body: notification.body
            }
            root.notificationPopupPanelVisible = true
            root.notificationPopupVisible = false
            Qt.callLater(() => root.notificationPopupVisible = true)
            notificationPopupTimer.restart()
        }
    }

    Timer {
        id: notificationPopupTimer
        interval: 5500
        repeat: false
        onTriggered: root.notificationPopupVisible = false
    }

    // Remove the layer-shell surface shortly after the slide-out finishes.
    // This guarantees the hidden popup cannot intercept desktop clicks.
    Timer {
        id: notificationPopupHideTimer
        interval: 350
        repeat: false
        onTriggered: root.notificationPopupPanelVisible = false
    }

    // Keep the power panel alive for its slide-out, then remove its layer surface.
    Timer {
        id: powerOptionsHideTimer
        interval: 350
        repeat: false
        onTriggered: {
            if (!root.powerOptionsOpen)
                root.powerOptionsVisible = false
        }
    }

    // CLOCK
    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.clockDate = new Date()
    }

    // WEATHER
    Process {
        id: weatherProcess

        command: [
            "curl",
            "-fsS",
            "--max-time",
            "10",
            "https://wttr.in/?format=j1"
        ]

        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.weatherData = JSON.parse(this.text)
                    root.weatherError = ""
                } catch (error) {
                    root.weatherError = "Weather unavailable"
                }
            }
        }
    }

    Timer {
        interval: 900000
        running: true
        repeat: true
        onTriggered: weatherProcess.exec(weatherProcess.command)
    }

    // SYSTEM UPTIME
    Process {
        id: uptimeProcess
        command: ["sh", "-c", "awk '{print int($1)}' /proc/uptime"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                root.uptimeSeconds = Number(this.text.trim()) || 0
            }
        }
    }

    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: uptimeProcess.exec(uptimeProcess.command)
    }

    // PERFORMANCE
    Process {
        id: performanceProcess

        command: [
            "sh",
            "-c",
            "cpu=$(LC_ALL=C top -bn1 | awk -F, '/Cpu/ {for(i=1;i<=NF;i++) if ($i ~ /id/) {gsub(/[^0-9.]/, \"\", $i); printf \"%.0f\", 100-$i; exit}}'); ram=$(free -m | awk '/^Mem:/ {printf \"%.0f\", 100*$3/$2}'); temp=$(if command -v sensors >/dev/null 2>&1; then sensors | awk '/Tctl:/ {gsub(/[+°C]/, \"\", $2); print $2; found=1; exit} /edge:/ {gsub(/[+°C]/, \"\", $2); print $2; found=1; exit} END {if (!found) print \"N/A\"}'; else echo N/A; fi); gpu_dir=$(for d in /sys/class/drm/card*/device; do [ -r \"$d/gpu_busy_percent\" ] && { echo \"$d\"; break; }; done); gpu=N/A; gpu_temp=N/A; gpu_clock=N/A; if [ -n \"$gpu_dir\" ]; then gpu=$(cat \"$gpu_dir/gpu_busy_percent\" 2>/dev/null || echo N/A); for f in \"$gpu_dir\"/hwmon/hwmon*/temp*_input; do if [ -r \"$f\" ]; then gpu_temp=$(awk '{printf \"%.0f\", $1/1000}' \"$f\"); break; fi; done; if [ -r \"$gpu_dir/pp_dpm_sclk\" ]; then gpu_clock=$(awk 'index($0,\"*\") {print $2; exit}' \"$gpu_dir/pp_dpm_sclk\" | sed 's/[^0-9.]//g'); fi; fi; printf '%s %s %s %s %s %s\\n' \"${cpu:-0}\" \"${ram:-0}\" \"${temp:-N/A}\" \"${gpu:-N/A}\" \"${gpu_temp:-N/A}\" \"${gpu_clock:-N/A}\""
        ]

        stdout: StdioCollector {
            onStreamFinished: {
                const values = this.text.trim().split(/\s+/)

                if (values.length >= 6) {
                    root.cpuUsage = Number(values[0]) || 0
                    root.ramUsage = Number(values[1]) || 0
                    root.cpuTemp = values[2]
                    root.gpuUsage = values[3]
                    root.gpuTemp = values[4]
                    root.gpuClock = values[5] || "N/A"
                }
            }
        }
    }

    Timer {
        interval: 3000
        running: root.overviewVisible && root.currentTab === 2
        repeat: true
        onTriggered: performanceProcess.exec(performanceProcess.command)
    }

    Timer {
        id: closeTimer
        interval: 350

        onTriggered: {
            if (!topHover.hovered && !overviewHover.hovered)
                root.closeOverview()
        }
    }

    Timer {
        id: hideTimer
        interval: 280
        onTriggered: root.overviewVisible = false
    }

    // APP LAUNCHER - UNCHANGED
    Launcher {
        id: launcher
    }

    // Expose the launcher toggle over Quickshell IPC.
    // Hyprland can call this only when the Super key is released alone.
    IpcHandler {
        target: "launcher"

        function toggle() {
            launcher.toggle()
        }
    }

    // SIDEBAR STATUS AND QUICK CONTROLS
    Process {
        id: wifiStatusProcess
        command: ["sh", "-c", "nmcli -t -f WIFI general 2>/dev/null | head -n1"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                root.wifiEnabled = this.text.trim() === "enabled"
            }
        }
    }

    Process {
        id: bluetoothStatusProcess
        command: ["sh", "-c", "bluetoothctl show 2>/dev/null | awk '/Powered:/ {print $2; exit}'"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                root.bluetoothEnabled = this.text.trim() === "yes"
            }
        }
    }

    Process {
        id: batteryStatusProcess
        command: ["sh", "-c", "upower -e 2>/dev/null | grep -m1 'battery_' | xargs -r upower -i 2>/dev/null | awk '/percentage:/ {gsub(/%/, \"\", $2); print $2; exit}'"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                const value = this.text.trim()
                root.batteryLevel = value ? value + "%" : "N/A"
            }
        }
    }

    Process { id: wifiToggleProcess }
    Process { id: bluetoothToggleProcess }

    Process {
        id: powerModeStatusProcess
        command: ["sh", "-c", "powerprofilesctl get 2>/dev/null || echo unavailable"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.powerMode = this.text.trim() || "unavailable"
        }
    }

    Process { id: powerModeSetProcess }
    Process { id: powerActionProcess }

    Process {
        id: wifiSettingsProcess
        command: ["sh", "-c", "gnome-control-center wifi >/dev/null 2>&1 || nm-connection-editor >/dev/null 2>&1"]
    }

    Process {
        id: bluetoothSettingsProcess
        command: ["sh", "-c", "blueman-manager >/dev/null 2>&1 || gnome-control-center bluetooth >/dev/null 2>&1"]
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: {
            wifiStatusProcess.exec(wifiStatusProcess.command)
            bluetoothStatusProcess.exec(bluetoothStatusProcess.command)
            batteryStatusProcess.exec(batteryStatusProcess.command)
            powerModeStatusProcess.exec(powerModeStatusProcess.command)
        }
    }

    // LEFT SIDEBAR
    PanelWindow {
        anchors {
            top: true
            bottom: true
            left: true
        }

        implicitWidth: 45
        color: "#181825"

        // TOP: LOGO, WORKSPACES AND ACTIVE WINDOW
        Column {
            anchors {
                top: parent.top
                horizontalCenter: parent.horizontalCenter
                topMargin: 10
            }

            spacing: 12

            Text {
                font.family: "JetBrains Mono"
                text: "◆"
                color: "#cba6f7"
                font.pixelSize: 22
                anchors.horizontalCenter: parent.horizontalCenter
            }

            Rectangle {
                width: 30
                height: 1
                color: "#45475a"
                anchors.horizontalCenter: parent.horizontalCenter
            }

            Repeater {
                model: Hyprland.workspaces

                delegate: Rectangle {
                    required property var modelData

                    width: 33
                    height: 33
                    radius: 10

                    color: modelData.focused
                    ? "#cba6f7"
                    : modelData.active
                    ? "#45475a"
                    : "#252538"

                    Text {
                        font.family: "JetBrains Mono"
                        anchors.centerIn: parent
                        text: modelData.name
                        color: modelData.focused ? "#181825" : "#cdd6f4"
                        font.pixelSize: 13
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: modelData.activate()
                    }
                }
            }
        }

        // CENTERED ACTIVE-APPLICATION LABEL
        Item {
            width: 33
            height: 150
            anchors {
                verticalCenter: parent.verticalCenter
                horizontalCenter: parent.horizontalCenter
            }

            Text {
                font.family: "JetBrains Mono"
                width: 150
                height: 33
                anchors.centerIn: parent
                rotation: -90
                transformOrigin: Item.Center
                text: root.focusedAppLabel()
                color: "#a6adc8"
                font.pixelSize: 14
                fontSizeMode: Text.Fit
                minimumPointSize: 7
                elide: Text.ElideNone
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                wrapMode: Text.NoWrap
            }
        }

        // BOTTOM SECTION: CLOCK/CALENDAR, TRAY, THEN QUICK CONTROLS
        Column {
            anchors {
                bottom: parent.bottom
                horizontalCenter: parent.horizontalCenter
                bottomMargin: 10
            }

            spacing: 8

            // Clock and calendar shortcut
            Rectangle {
                width: 39
                height: 43
                radius: 9
                color: clockCalendarMouse.containsMouse ? "#45475a" : "#252538"

                Column {
                    anchors.centerIn: parent
                    spacing: 2

                    Text {
                        font.family: "JetBrains Mono"
                        text: Qt.formatDateTime(root.clockDate, "hh:mm")
                        color: "#cdd6f4"
                        font.pixelSize: 10
                        anchors.horizontalCenter: parent.horizontalCenter
                    }

                    Text {
                        font.family: "JetBrains Mono"
                        text: Qt.formatDate(root.clockDate, "dd MMM")
                        color: "#cba6f7"
                        font.pixelSize: 9
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                }

                MouseArea {
                    id: clockCalendarMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.currentTab = 0
                        root.showOverview()
                    }
                }
            }

            Rectangle {
                width: 30
                height: 1
                color: "#45475a"
                anchors.horizontalCenter: parent.horizontalCenter
            }

            // System tray
            Repeater {
                model: SystemTray.items

                delegate: Item {
                    required property var modelData

                    width: 33
                    height: 25

                    Image {
                        anchors.centerIn: parent
                        width: 18
                        height: 18
                        source: modelData.icon
                        fillMode: Image.PreserveAspectFit
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: modelData.activate()
                    }
                }
            }

            Rectangle {
                width: 30
                height: 1
                color: "#45475a"
                anchors.horizontalCenter: parent.horizontalCenter
            }

            // WIFI
            Rectangle {
                width: 35
                height: 30
                radius: 9
                color: wifiMouse.containsMouse
                ? "#45475a"
                : root.wifiEnabled ? "#313244" : "#252538"

                Canvas {
                    id: wifiIcon
                    width: 24
                    height: 24
                    anchors.centerIn: parent

                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = root.wifiEnabled ? "#cba6f7" : "#7f849c"
                        ctx.fillStyle = ctx.strokeStyle
                        ctx.lineWidth = 2.2
                        ctx.lineCap = "round"

                        ctx.beginPath()
                        ctx.arc(12, 20, 18, Math.PI * 1.22, Math.PI * 1.78)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.arc(12, 20, 12, Math.PI * 1.22, Math.PI * 1.78)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.arc(12, 20, 6, Math.PI * 1.22, Math.PI * 1.78)
                        ctx.stroke()

                        ctx.beginPath()
                        ctx.arc(12, 20, 1.6, 0, Math.PI * 2)
                        ctx.fill()

                        if (!root.wifiEnabled) {
                            ctx.strokeStyle = "#f38ba8"
                            ctx.lineWidth = 2
                            ctx.beginPath()
                            ctx.moveTo(4, 4)
                            ctx.lineTo(20, 22)
                            ctx.stroke()
                        }
                    }

                    Connections {
                        target: root
                        function onWifiEnabledChanged() { wifiIcon.requestPaint() }
                    }
                }

                MouseArea {
                    id: wifiMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor

                    onClicked: {
                        if (mouse.button === Qt.RightButton) {
                            wifiSettingsProcess.exec(wifiSettingsProcess.command)
                        } else {
                            wifiToggleProcess.command = [
                                "nmcli", "radio", "wifi",
                                root.wifiEnabled ? "off" : "on"
                            ]
                            wifiToggleProcess.exec(wifiToggleProcess.command)
                        }
                    }
                }
            }

            // BLUETOOTH
            Rectangle {
                width: 35
                height: 30
                radius: 9
                color: bluetoothMouse.containsMouse
                ? "#45475a"
                : root.bluetoothEnabled ? "#313244" : "#252538"

                Canvas {
                    id: bluetoothIcon
                    width: 24
                    height: 24
                    anchors.centerIn: parent

                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = root.bluetoothEnabled ? "#cba6f7" : "#7f849c"
                        ctx.lineWidth = 2.1
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"

                        ctx.beginPath()
                        ctx.moveTo(12, 2)
                        ctx.lineTo(19, 8)
                        ctx.lineTo(5, 18)
                        ctx.moveTo(12, 2)
                        ctx.lineTo(12, 22)
                        ctx.lineTo(19, 16)
                        ctx.lineTo(5, 6)
                        ctx.stroke()

                        if (!root.bluetoothEnabled) {
                            ctx.strokeStyle = "#f38ba8"
                            ctx.lineWidth = 2
                            ctx.beginPath()
                            ctx.moveTo(4, 4)
                            ctx.lineTo(20, 22)
                            ctx.stroke()
                        }
                    }

                    Connections {
                        target: root
                        function onBluetoothEnabledChanged() { bluetoothIcon.requestPaint() }
                    }
                }

                MouseArea {
                    id: bluetoothMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor

                    onClicked: {
                        if (mouse.button === Qt.RightButton) {
                            bluetoothSettingsProcess.exec(bluetoothSettingsProcess.command)
                        } else {
                            bluetoothToggleProcess.command = [
                                "bluetoothctl", "power",
                                root.bluetoothEnabled ? "off" : "on"
                            ]
                            bluetoothToggleProcess.exec(bluetoothToggleProcess.command)
                        }
                    }
                }
            }

            // BATTERY
            Rectangle {
                width: 39
                height: 30
                radius: 9
                anchors.horizontalCenter: parent.horizontalCenter
                color: batteryMouse.containsMouse || root.powerMenuOpen ? "#45475a" : "#252538"

                Row {
                    anchors.centerIn: parent
                    spacing: 3

                    Rectangle {
                        width: 15
                        height: 8
                        radius: 2
                        color: "transparent"
                        border.width: 1
                        border.color: {
                            const level = parseInt(root.batteryLevel)
                            if (isNaN(level)) return "#7f849c"
                                if (level <= 15) return "#f38ba8"
                                    if (level <= 30) return "#fab387"
                                        return "#a6e3a1"
                        }
                        anchors.verticalCenter: parent.verticalCenter

                        Rectangle {
                            anchors {
                                left: parent.left
                                leftMargin: 1
                                verticalCenter: parent.verticalCenter
                            }
                            width: {
                                const level = parseInt(root.batteryLevel)
                                return isNaN(level) ? 0 : Math.max(0, Math.min(11, level * 0.11))
                            }
                            height: 4
                            radius: 1
                            color: parent.border.color
                        }

                        Rectangle {
                            width: 2
                            height: 4
                            radius: 1
                            color: parent.border.color
                            anchors.left: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Text {
                        font.family: "JetBrains Mono"
                        text: root.batteryLevel
                        color: "#a6adc8"
                        font.pixelSize: 9
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    id: batteryMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.powerMenuOpen = !root.powerMenuOpen
                        if (root.powerMenuOpen)
                            powerModeStatusProcess.exec(powerModeStatusProcess.command)
                    }
                }
            }

            // POWER OPTIONS BUTTON
            Rectangle {
                width: 40
                height: 36
                radius: 10
                anchors.horizontalCenter: parent.horizontalCenter
                color: powerOptionsMouse.containsMouse || root.powerOptionsOpen ? "#45475a" : "#252538"

                Text {
                    anchors.centerIn: parent
                    text: "⏻"
                    color: "#f38ba8"
                    font.family: "JetBrains Mono"
                    font.pixelSize: 21
                }

                MouseArea {
                    id: powerOptionsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.powerOptionsOpen) {
                            // Slide out first; the timer hides the whole surface afterward.
                            root.powerOptionsOpen = false
                            powerOptionsHideTimer.restart()
                        } else {
                            powerOptionsHideTimer.stop()
                            root.powerOptionsVisible = true
                            Qt.callLater(() => {
                                root.powerOptionsOpen = true
                            })
                        }
                    }
                }
            }
        }
    }

    // POWER MODE PICKER
    PanelWindow {
        anchors {
            left: true
            bottom: true
        }
        implicitWidth: 220
        implicitHeight: 166
        visible: root.powerMenuOpen
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusiveZone: 0

        Rectangle {
            anchors.fill: parent
            anchors.margins: 8
            radius: 14
            color: "#181825"
            border.width: 1
            border.color: "#45475a"

            Column {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 7

                Row {
                    width: parent.width
                    height: 24

                    Text {
                        font.family: "JetBrains Mono"
                        text: "POWER MODE"
                        color: "#cba6f7"
                        font.pixelSize: 11
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Item { width: 1; height: 1 }

                    Text {
                        font.family: "JetBrains Mono"
                        text: root.powerMode.toUpperCase()
                        color: "#a6adc8"
                        font.pixelSize: 9
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Repeater {
                    model: [
                        { id: "power-saver", label: "Power saver", symbol: "☾" },
                        { id: "balanced", label: "Balanced", symbol: "◐" },
                        { id: "performance", label: "Performance", symbol: "⚡" }
                    ]

                    delegate: Rectangle {
                        required property var modelData
                        width: parent.width
                        height: 31
                        radius: 8
                        color: root.powerMode === modelData.id ? "#45475a" : powerModeMouse.containsMouse ? "#313244" : "#252538"

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 9

                            Text {
                                font.family: "JetBrains Mono"
                                text: modelData.symbol
                                color: root.powerMode === modelData.id ? "#cba6f7" : "#a6adc8"
                                font.pixelSize: 14
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Text {
                                font.family: "JetBrains Mono"
                                text: modelData.label
                                color: "#cdd6f4"
                                font.pixelSize: 11
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Item { width: 1; height: 1 }

                            Text {
                                font.family: "JetBrains Mono"
                                text: root.powerMode === modelData.id ? "✓" : ""
                                color: "#a6e3a1"
                                font.pixelSize: 13
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            id: powerModeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                powerModeSetProcess.command = ["powerprofilesctl", "set", modelData.id]
                                powerModeSetProcess.exec(powerModeSetProcess.command)
                                root.powerMode = modelData.id
                                root.powerMenuOpen = false
                                powerModeStatusProcess.exec(powerModeStatusProcess.command)
                            }
                        }
                    }
                }
            }
        }
    }

    // DESKTOP DIM — VISUAL ONLY, ALL POINTER INPUT PASSES THROUGH
    PanelWindow {
        id: powerOptionsDim

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        visible: root.powerOptionsVisible
        color: "transparent"

        // An empty mask keeps this fullscreen visual layer from intercepting clicks.
        mask: Region { width: 0; height: 0 }

        // Keep the dimmer below the power panel so the options stay undimmed.
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.exclusiveZone: 0
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            anchors.fill: parent
            color: "#99000000"
            opacity: root.powerOptionsOpen ? 1.0 : 0.0

            Behavior on opacity {
                NumberAnimation {
                    duration: 180
                    easing.type: Easing.OutCubic
                }
            }
        }
    }

    // CUSTOM POWER OPTIONS — LARGER PANEL AND BUTTON HIT TARGETS
    PanelWindow {
        id: powerOptionsPanel

        anchors {
            top: true
            right: true
        }

        margins {
            right: 10
            top: (screen.height - 380) / 2
        }

        implicitWidth: 90
        implicitHeight: 380

        visible: root.powerOptionsVisible
        color: "transparent"

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusiveZone: 0
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Item {
            anchors.fill: parent
            clip: true

            Item {
                width: parent.width
                height: parent.height

                x: root.powerOptionsOpen ? 0 : width

                Behavior on x {
                    NumberAnimation {
                        duration: 280
                        easing.type: Easing.OutCubic

                    }
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 5
                    radius: 16
                    color: "#181825"
                    border.width: 1
                    border.color: "#45475a"

                    Column {
                        anchors.centerIn: parent
                        spacing: 9

                        Repeater {
                            model: [
                                { label: "Lock screen", symbol: "🔒", command: ["loginctl", "lock-session"] },
                                { label: "Log out", symbol: "↪", command: ["hyprctl", "dispatch", "exit"] },
                                { label: "Suspend", symbol: "☾", command: ["systemctl", "suspend"] },
                                { label: "Restart", symbol: "↻", command: ["systemctl", "reboot"] },
                                { label: "Shut down", symbol: "⏻", command: ["systemctl", "poweroff"] }
                            ]

                            delegate: Rectangle {
                                required property var modelData

                                width: 66
                                height: 64
                                radius: 13

                                color: powerOptionMouse.containsMouse ? "#45475a" : "#252538"

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.symbol
                                    color: modelData.label === "Shut down" ? "#f38ba8" : "#cba6f7"
                                    font.family: modelData.label === "Lock screen" ? "Noto Color Emoji" : "DejaVu Sans"
                                    font.pixelSize: 24
                                }

                                MouseArea {
                                    id: powerOptionMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor

                                    onClicked: {
                                        powerActionProcess.command = modelData.command
                                        powerActionProcess.exec(powerActionProcess.command)
                                        root.powerOptionsOpen = false
                                        powerOptionsHideTimer.restart()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // NOTIFICATION POPUP — AUTOMATICALLY DISMISSES AFTER A FEW SECONDS
    PanelWindow {
        anchors {
            top: true
            right: true
        }

        margins {
            top: 12
            right: 12
        }

        // Collapse the layer-shell surface completely when the popup is hidden.
        // This prevents its transparent area from intercepting clicks on the desktop.
        implicitWidth: root.notificationPopupPanelVisible ? 360 : 0
        implicitHeight: root.notificationPopupPanelVisible ? 132 : 0

        visible: root.notificationPopupPanelVisible && root.latestNotification !== null
        color: "transparent"

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusiveZone: 0
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Item {
            anchors.fill: parent
            clip: true

            Rectangle {
                width: parent.width
                height: parent.height
                x: root.notificationPopupVisible ? 0 : width
                radius: 15
                color: "#181825"
                border.width: 1
                border.color: "#cba6f7"

                Behavior on x {
                    NumberAnimation {
                        duration: 300
                        easing.type: Easing.OutCubic
                    }
                }

                Column {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 6

                    Row {
                        width: parent.width
                        height: 18
                        spacing: 8

                        Text {
                            width: parent.width - 28
                            text: root.latestNotification ? (root.latestNotification.appName || "Notification") : "Notification"
                            color: "#cba6f7"
                            font.family: "JetBrains Mono"
                            font.pixelSize: 10
                            font.bold: true
                            elide: Text.ElideRight
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            text: "×"
                            color: "#a6adc8"
                            font.family: "DejaVu Sans"
                            font.pixelSize: 18
                            anchors.verticalCenter: parent.verticalCenter

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.notificationPopupVisible = false
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        text: root.latestNotification ? (root.latestNotification.summary || "New notification") : ""
                        color: "#cdd6f4"
                        font.family: "JetBrains Mono"
                        font.pixelSize: 13
                        font.bold: true
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: root.latestNotification ? root.latestNotification.body : ""
                        color: "#a6adc8"
                        font.family: "JetBrains Mono"
                        font.pixelSize: 10
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                }
            }
        }
    }

    // TOP EDGE HOVER TRIGGER
    PanelWindow {
        anchors {
            top: true
            left: true
            right: true
        }

        implicitHeight: 4
        color: "transparent"

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusiveZone: 0

        HoverHandler {
            id: topHover

            onHoveredChanged: {
                if (hovered)
                    root.showOverview()
                    else
                        closeTimer.restart()
            }
        }
    }

    // CAELES LITE OVERVIEW
    PanelWindow {
        id: overviewPanel

        anchors {
            top: true
            left: true
            right: true
        }

        implicitHeight: 600
        visible: root.overviewVisible
        color: "transparent"

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusiveZone: 0
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        HoverHandler {
            id: overviewHover

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop()
                    else
                        closeTimer.restart()
            }
        }

        Item {
            id: overviewContent

            width: parent.width
            height: parent.height

            y: root.overviewOpen ? 0 : -height

            Behavior on y {
                NumberAnimation {
                    duration: 280
                    easing.type: Easing.OutCubic
                }
            }

            Rectangle {
                anchors.fill: parent
                color: "#181825"
                radius: 18
                border.width: 1
                border.color: "#45475a"
            }

            Column {
                anchors {
                    fill: parent
                    margins: 25
                }

                spacing: 14

                // HEADER
                Row {
                    width: parent.width
                    height: 38

                    Text {
                        font.family: "JetBrains Mono"
                        text: "Caeleslite"
                        color: "#cba6f7"
                        font.pixelSize: 25
                        font.bold: true
                    }

                    Item {
                        width: 1
                        height: 1
                        anchors.horizontalCenter: parent.horizontalCenter
                    }

                    Text {
                        font.family: "JetBrains Mono"
                        text: Qt.formatDateTime(root.clockDate, "dddd, d MMMM")
                        color: "#a6adc8"
                        font.pixelSize: 12
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                // FOUR TABS
                Row {
                    width: parent.width
                    height: 43
                    spacing: 10

                    Repeater {
                        model: [
                            { label: "Dashboard", symbol: "⌂" },
                            { label: "Media", symbol: "♫" },
                            { label: "Performance", symbol: "◉" },
                            { label: "Workspaces", symbol: "▦" }
                        ]

                        delegate: Rectangle {
                            required property var modelData
                            required property int index

                            width: (parent.width - 30) / 4
                            height: 43
                            radius: 12

                            color: root.currentTab === index
                            ? "#cba6f7"
                            : "#252538"

                            Behavior on color {
                                ColorAnimation { duration: 150 }
                            }

                            Row {
                                anchors.centerIn: parent
                                spacing: 8

                                Text {
                                    font.family: "JetBrains Mono"
                                    text: modelData.symbol
                                    color: root.currentTab === index ? "#181825" : "#cba6f7"
                                    font.pixelSize: 17
                                }

                                Text {
                                    font.family: "JetBrains Mono"
                                    text: modelData.label
                                    color: root.currentTab === index ? "#181825" : "#cdd6f4"
                                    font.pixelSize: 11
                                    font.bold: true
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.currentTab = index
                            }
                        }
                    }
                }

                // TAB CONTENT
                Item {
                    width: parent.width
                    height: parent.height - 109

                    // DASHBOARD
                    Item {
                        anchors.fill: parent
                        visible: root.currentTab === 0

                        Column {
                            anchors.fill: parent
                            spacing: 14

                            // CLOCK AND CALENDAR
                            Row {
                                width: parent.width
                                height: 130
                                spacing: 12

                                Rectangle {
                                    width: (parent.width - 12) * 0.48
                                    height: 130
                                    radius: 16
                                    color: "#252538"

                                    Column {
                                        anchors.fill: parent
                                        anchors.margins: 15
                                        spacing: 4

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: Qt.formatDateTime(root.clockDate, "hh:mm")
                                            color: "#cba6f7"
                                            font.pixelSize: 38
                                            font.bold: true
                                        }

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: "Welcome back"
                                            color: "#cdd6f4"
                                            font.pixelSize: 15
                                            font.bold: true
                                        }

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: Qt.formatDateTime(root.clockDate, "dddd, d MMMM yyyy")
                                            color: "#a6adc8"
                                            font.pixelSize: 10
                                        }

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: "Uptime  •  " + root.formatUptime(root.uptimeSeconds)
                                            color: "#89b4fa"
                                            font.pixelSize: 11
                                            font.bold: true
                                        }
                                    }
                                }

                                Rectangle {
                                    width: parent.width - ((parent.width - 12) * 0.48) - 12
                                    height: 130
                                    radius: 16
                                    color: "#252538"

                                    Column {
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 5

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: Qt.formatDate(root.clockDate, "MMMM yyyy").toUpperCase()
                                            color: "#cba6f7"
                                            font.pixelSize: 11
                                            font.bold: true
                                        }

                                        Row {
                                            width: parent.width
                                            height: 12

                                            Repeater {
                                                model: ["S", "M", "T", "W", "T", "F", "S"]

                                                delegate: Text {
                                                    font.family: "JetBrains Mono"
                                                    required property string modelData
                                                    width: (parent.width - 12) / 7
                                                    text: modelData
                                                    color: "#7f849c"
                                                    font.pixelSize: 9
                                                    horizontalAlignment: Text.AlignHCenter
                                                }
                                            }
                                        }

                                        Grid {
                                            width: parent.width
                                            columns: 7
                                            spacing: 1

                                            Repeater {
                                                model: 42

                                                delegate: Rectangle {
                                                    required property int index
                                                    property int dayNumber: index - new Date(root.clockDate.getFullYear(), root.clockDate.getMonth(), 1).getDay() + 1

                                                    width: (parent.width - 6) / 7
                                                    height: 11
                                                    radius: 4
                                                    color: dayNumber === root.clockDate.getDate()
                                                    && dayNumber <= new Date(root.clockDate.getFullYear(), root.clockDate.getMonth() + 1, 0).getDate()
                                                    ? "#cba6f7" : "transparent"

                                                    Text {
                                                        font.family: "JetBrains Mono"
                                                        anchors.centerIn: parent
                                                        text: parent.dayNumber > 0
                                                        && parent.dayNumber <= new Date(root.clockDate.getFullYear(), root.clockDate.getMonth() + 1, 0).getDate()
                                                        ? parent.dayNumber : ""
                                                        color: parent.color === "#cba6f7" ? "#181825" : "#cdd6f4"
                                                        font.pixelSize: 9
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // WEATHER BOX
                            Rectangle {
                                width: parent.width
                                height: 220
                                radius: 16
                                color: "#252538"

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 20
                                    spacing: 14

                                    Row {
                                        width: parent.width

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: "LOCAL WEATHER"
                                            color: "#a6adc8"
                                            font.pixelSize: 11
                                            font.bold: true
                                        }

                                        Item {
                                            width: 1
                                            height: 1
                                        }

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: root.weatherData
                                            ? root.weatherData.nearest_area[0].areaName[0].value
                                            : "Finding location..."
                                            color: "#cba6f7"
                                            font.pixelSize: 12
                                        }
                                    }

                                    Row {
                                        spacing: 16

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: root.weatherData
                                            ? root.weatherData.current_condition[0].temp_C + "°"
                                            : "--°"
                                            color: "#cdd6f4"
                                            font.pixelSize: 48
                                            font.bold: true
                                        }

                                        Column {
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 5

                                            Text {
                                                font.family: "JetBrains Mono"
                                                text: root.weatherData
                                                ? root.weatherData.current_condition[0].weatherDesc[0].value
                                                : root.weatherError || "Waiting for weather"
                                                color: "#cdd6f4"
                                                font.pixelSize: 15
                                            }

                                            Text {
                                                font.family: "JetBrains Mono"
                                                text: root.weatherData
                                                ? "Feels like " + root.weatherData.current_condition[0].FeelsLikeC + "°C"
                                                : ""
                                                color: "#a6adc8"
                                                font.pixelSize: 11
                                            }
                                        }
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 1
                                        color: "#45475a"
                                    }

                                    Row {
                                        width: parent.width
                                        spacing: 10

                                        Repeater {
                                            model: [
                                                {
                                                    label: "Humidity",
                                                    value: root.weatherData
                                                    ? root.weatherData.current_condition[0].humidity + "%"
                                                    : "--"
                                                },
                                                {
                                                    label: "Wind",
                                                    value: root.weatherData
                                                    ? root.weatherData.current_condition[0].windspeedKmph + " km/h"
                                                    : "--"
                                                },
                                                {
                                                    label: "Feels like",
                                                    value: root.weatherData
                                                    ? root.weatherData.current_condition[0].FeelsLikeC + "°C"
                                                    : "--"
                                                }
                                            ]

                                            delegate: Rectangle {
                                                required property var modelData

                                                width: (parent.width - 20) / 3
                                                height: 55
                                                radius: 11
                                                color: "#313244"

                                                Column {
                                                    anchors.centerIn: parent
                                                    spacing: 5

                                                    Text {
                                                        font.family: "JetBrains Mono"
                                                        text: modelData.value
                                                        color: "#cba6f7"
                                                        font.pixelSize: 14
                                                        font.bold: true
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                    }

                                                    Text {
                                                        font.family: "JetBrains Mono"
                                                        text: modelData.label
                                                        color: "#a6adc8"
                                                        font.pixelSize: 10
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                font.family: "JetBrains Mono"
                                text: "Weather data supplied by wttr.in"
                                color: "#7f849c"
                                font.pixelSize: 10
                            }
                        }
                    }

                    // MEDIA
                    Item {
                        anchors.fill: parent
                        visible: root.currentTab === 1

                        Rectangle {
                            anchors.fill: parent
                            radius: 18
                            color: "#252538"

                            Row {
                                anchors.fill: parent
                                anchors.margins: 22
                                spacing: 24

                                Rectangle {
                                    width: 230
                                    height: 230
                                    radius: 16
                                    color: "#313244"
                                    anchors.verticalCenter: parent.verticalCenter

                                    Image {
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        source: root.activePlayer ? root.activePlayer.trackArtUrl : ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        visible: root.activePlayer !== null
                                    }

                                    Text {
                                        font.family: "JetBrains Mono"
                                        anchors.centerIn: parent
                                        text: "♫"
                                        color: "#cba6f7"
                                        font.pixelSize: 75
                                        visible: !root.activePlayer || root.activePlayer.trackArtUrl === ""
                                    }
                                }

                                Column {
                                    width: parent.width - 254
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 14

                                    Text {
                                        font.family: "JetBrains Mono"
                                        text: "NOW PLAYING"
                                        color: "#cba6f7"
                                        font.pixelSize: 11
                                        font.bold: true
                                    }

                                    Text {
                                        font.family: "JetBrains Mono"
                                        width: parent.width
                                        text: root.activePlayer
                                        ? root.activePlayer.trackTitle || "Unknown Title"
                                        : "Nothing playing"
                                        color: "#cdd6f4"
                                        font.pixelSize: 22
                                        font.bold: true
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        font.family: "JetBrains Mono"
                                        width: parent.width
                                        text: root.activePlayer
                                        ? root.activePlayer.trackArtist || "Unknown Artist"
                                        : "Start playing music in an app"
                                        color: "#a6adc8"
                                        font.pixelSize: 14
                                        wrapMode: Text.Wrap
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        font.family: "JetBrains Mono"
                                        text: root.activePlayer ? root.activePlayer.identity : ""
                                        color: "#7f849c"
                                        font.pixelSize: 10
                                    }

                                    Row {
                                        spacing: 12

                                        Rectangle {
                                            width: 42
                                            height: 42
                                            radius: 13
                                            color: "#313244"

                                            Text {
                                                font.family: "JetBrains Mono"
                                                anchors.centerIn: parent
                                                text: "◀"
                                                color: "#cdd6f4"
                                                font.pixelSize: 16
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                onClicked: {
                                                    if (root.activePlayer && root.activePlayer.canGoPrevious)
                                                        root.activePlayer.previous()
                                                }
                                            }
                                        }

                                        Rectangle {
                                            width: 48
                                            height: 48
                                            radius: 15
                                            color: "#cba6f7"

                                            Text {
                                                font.family: "JetBrains Mono"
                                                anchors.centerIn: parent
                                                text: root.activePlayer && root.activePlayer.isPlaying ? "Ⅱ" : "▶"
                                                color: "#181825"
                                                font.pixelSize: 19
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                onClicked: {
                                                    if (root.activePlayer && root.activePlayer.canTogglePlaying)
                                                        root.activePlayer.togglePlaying()
                                                }
                                            }
                                        }

                                        Rectangle {
                                            width: 42
                                            height: 42
                                            radius: 13
                                            color: "#313244"

                                            Text {
                                                font.family: "JetBrains Mono"
                                                anchors.centerIn: parent
                                                text: "▶"
                                                color: "#cdd6f4"
                                                font.pixelSize: 16
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                onClicked: {
                                                    if (root.activePlayer && root.activePlayer.canGoNext)
                                                        root.activePlayer.next()
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // PERFORMANCE
                    Item {
                        anchors.fill: parent
                        visible: root.currentTab === 2

                        Column {
                            anchors.fill: parent
                            spacing: 10

                            Text {
                                font.family: "JetBrains Mono"
                                text: "SYSTEM PERFORMANCE"
                                color: "#a6adc8"
                                font.pixelSize: 11
                                font.bold: true
                            }

                            // CPU CARD
                            Rectangle {
                                width: parent.width
                                height: 82
                                radius: 16
                                color: "#252538"

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 8

                                    Row {
                                        width: parent.width

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: "CPU usage"
                                            color: "#cdd6f4"
                                            font.pixelSize: 14
                                        }

                                        Item { width: 1; height: 1 }

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: Math.round(root.cpuUsage) + "%"
                                            color: "#cba6f7"
                                            font.pixelSize: 16
                                            font.bold: true
                                        }
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 9
                                        radius: 5
                                        color: "#313244"

                                        Rectangle {
                                            width: parent.width * Math.min(100, Math.max(0, root.cpuUsage)) / 100
                                            height: parent.height
                                            radius: 5
                                            color: "#cba6f7"
                                        }
                                    }
                                }
                            }

                            // MEMORY CARD
                            Rectangle {
                                width: parent.width
                                height: 82
                                radius: 16
                                color: "#252538"

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 8

                                    Row {
                                        width: parent.width

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: "Memory usage"
                                            color: "#cdd6f4"
                                            font.pixelSize: 14
                                        }

                                        Item { width: 1; height: 1 }

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: Math.round(root.ramUsage) + "%"
                                            color: "#89b4fa"
                                            font.pixelSize: 16
                                            font.bold: true
                                        }
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 9
                                        radius: 5
                                        color: "#313244"

                                        Rectangle {
                                            width: parent.width * Math.min(100, Math.max(0, root.ramUsage)) / 100
                                            height: parent.height
                                            radius: 5
                                            color: "#89b4fa"
                                        }
                                    }
                                }
                            }

                            // CPU TEMPERATURE
                            Rectangle {
                                width: parent.width
                                height: 58
                                radius: 16
                                color: "#252538"

                                Row {
                                    anchors.fill: parent
                                    anchors.margins: 16

                                    Text {
                                        font.family: "JetBrains Mono"
                                        text: "CPU temperature"
                                        color: "#cdd6f4"
                                        font.pixelSize: 14
                                    }

                                    Item { width: 1; height: 1 }

                                    Text {
                                        font.family: "JetBrains Mono"
                                        text: root.cpuTemp === "N/A" ? "Unavailable" : root.cpuTemp + " °C"
                                        color: "#cba6f7"
                                        font.pixelSize: 16
                                        font.bold: true
                                    }
                                }
                            }

                            // GPU CARD
                            Rectangle {
                                width: parent.width
                                height: 100
                                radius: 16
                                color: "#252538"

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 8

                                    Row {
                                        width: parent.width

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: "GPU • Radeon Graphics"
                                            color: "#cdd6f4"
                                            font.pixelSize: 14
                                            font.bold: true
                                        }

                                        Item { width: 1; height: 1 }

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: root.gpuUsage === "N/A" ? "N/A" : root.gpuUsage + "%"
                                            color: "#cba6f7"
                                            font.pixelSize: 16
                                            font.bold: true
                                        }
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 8
                                        radius: 4
                                        color: "#313244"

                                        Rectangle {
                                            width: parent.width * Math.min(100, Math.max(0, Number(root.gpuUsage) || 0)) / 100
                                            height: parent.height
                                            radius: 4
                                            color: "#cba6f7"
                                        }
                                    }

                                    Text {
                                        font.family: "JetBrains Mono"
                                        text: "Temperature: " +
                                        (root.gpuTemp === "N/A" ? "N/A" : root.gpuTemp + " °C") +
                                        "    Clock: " +
                                        (root.gpuClock === "N/A" ? "N/A" : root.gpuClock + " MHz")
                                        color: "#a6adc8"
                                        font.pixelSize: 10
                                    }
                                }
                            }

                            Text {
                                font.family: "JetBrains Mono"
                                text: "Updates every 3 seconds while this tab is open."
                                color: "#7f849c"
                                font.pixelSize: 10
                            }
                        }
                    }

                    // WORKSPACES
                    Item {
                        anchors.fill: parent
                        visible: root.currentTab === 3

                        Column {
                            anchors.fill: parent
                            spacing: 16

                            Text {
                                font.family: "JetBrains Mono"
                                text: "WORKSPACES"
                                color: "#a6adc8"
                                font.pixelSize: 11
                                font.bold: true
                            }

                            Row {
                                spacing: 10

                                Repeater {
                                    model: Hyprland.workspaces

                                    delegate: Rectangle {
                                        required property var modelData

                                        width: 85
                                        height: 48
                                        radius: 12

                                        color: modelData.focused ? "#cba6f7" : "#313244"

                                        Text {
                                            font.family: "JetBrains Mono"
                                            anchors.centerIn: parent
                                            text: modelData.name
                                            color: modelData.focused ? "#181825" : "#cdd6f4"
                                            font.pixelSize: 14
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                modelData.activate()
                                                root.closeOverview()
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: 1
                                color: "#45475a"
                            }

                            Text {
                                font.family: "JetBrains Mono"
                                text: "OPEN WINDOWS"
                                color: "#a6adc8"
                                font.pixelSize: 11
                                font.bold: true
                            }

                            GridView {
                                id: windowGrid

                                width: parent.width
                                height: 320

                                cellWidth: 245
                                cellHeight: 100

                                clip: true
                                model: Hyprland.toplevels

                                delegate: Rectangle {
                                    required property var modelData

                                    width: 225
                                    height: 88
                                    radius: 13

                                    color: "#313244"
                                    border.width: 1
                                    border.color: "#45475a"

                                    Column {
                                        anchors {
                                            fill: parent
                                            margins: 13
                                        }

                                        spacing: 9

                                        Text {
                                            font.family: "JetBrains Mono"
                                            width: parent.width
                                            text: modelData.title || "Untitled"
                                            color: "#cdd6f4"
                                            font.pixelSize: 13
                                            font.bold: true
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            font.family: "JetBrains Mono"
                                            text: "Workspace " +
                                            (modelData.workspace ? modelData.workspace.name : "?")
                                            color: "#a6adc8"
                                            font.pixelSize: 10
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor

                                        onClicked: {
                                            Hyprland.dispatch(
                                                "focuswindow address:" +
                                                modelData.address
                                            )

                                            root.closeOverview()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // SCREEN BORDER — VISUAL ONLY, DOES NOT INTERCEPT POINTER INPUT
    PanelWindow {
        id: screenBorder

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        visible: true
        color: "transparent"

        // Empty input region keeps the border completely click-through.
        mask: Region { width: 0; height: 0 }

        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.exclusiveZone: 0
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            anchors {
                top: parent.top
                bottom: parent.bottom
                left: parent.left
                right: parent.right
                topMargin: 8
                bottomMargin: 8
                leftMargin: 10
                rightMargin: 8
            }

            color: "transparent"
            radius: 18
            topLeftRadius: 18
            bottomLeftRadius: 18
            border.width: 2
            border.color: "#45475a"
        }
    }

}
