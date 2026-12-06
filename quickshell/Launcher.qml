
import QtQuick
import Quickshell

PanelWindow {
    id: root

    property bool open: false

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    color: "transparent"
    exclusiveZone: 0
    focusable: open
    visible: false

    property var filteredApps: {
        const query = search.text.trim().toLowerCase()

        return DesktopEntries.applications.values
        .filter(function(app) {
            return !query
            || app.name.toLowerCase().includes(query)
            || (app.genericName || "").toLowerCase().includes(query)
            || (app.comment || "").toLowerCase().includes(query)
        })
        .sort(function(a, b) {
            return a.name.localeCompare(b.name)
        })
    }

    function toggle() {
        if (open) {
            open = false
            hideTimer.restart()
        } else {
            hideTimer.stop()
            visible = true
            open = true
            search.text = ""

            Qt.callLater(function() {
                search.forceActiveFocus()
            })
        }
    }

    onOpenChanged: {
        slideContainer.slideOffset =
        open ? 0 : slideContainer.height + 80
    }

    Timer {
        id: hideTimer
        interval: 500

        onTriggered: {
            if (!root.open)
                root.visible = false
        }
    }

    Item {
        id: slideContainer

        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: 35
        }

        width: 650
        height: 560

        property real slideOffset: height + 80

        transform: Translate {
            y: slideContainer.slideOffset
        }

        opacity: root.open ? 1 : 0

        Behavior on slideOffset {
            NumberAnimation {
                duration: 500
                easing.type: Easing.OutCubic
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: 250
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: 24
            color: "#181825"
            border.width: 1
            border.color: "#45475a"

            Column {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 18

                Row {
                    width: parent.width

                    Text {
                        text: "Applications"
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
                        text: "CAELES LITE"
                        color: "#7f849c"
                        font.pixelSize: 10
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 52
                    radius: 14
                    color: "#252538"

                    border.width: search.activeFocus ? 1 : 0
                    border.color: "#cba6f7"

                    Row {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12

                        Text {
                            text: "⌕"
                            color: "#cba6f7"
                            font.pixelSize: 23
                        }

                        Item {
                            width: parent.width - 40
                            height: parent.height

                            TextInput {
                                id: search

                                anchors.fill: parent
                                color: "#cdd6f4"
                                font.pixelSize: 15
                                verticalAlignment: TextInput.AlignVCenter
                                selectByMouse: true
                                clip: true

                                Keys.onEscapePressed: root.toggle()

                                Keys.onReturnPressed: {
                                    if (root.filteredApps.length > 0) {
                                        root.filteredApps[0].execute()
                                        root.toggle()
                                    }
                                }

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: "Search for an application..."
                                    color: "#7f849c"
                                    font.pixelSize: 15
                                    visible: search.text.length === 0
                                }
                            }
                        }
                    }
                }

                GridView {
                    id: appGrid

                    width: parent.width
                    height: 390
                    clip: true
                    cellWidth: 112
                    cellHeight: 112

                    model: root.filteredApps

                    delegate: Item {
                        required property var modelData

                        width: 104
                        height: 104

                        Rectangle {
                            anchors.fill: parent
                            radius: 15

                            color: appMouse.containsMouse
                            ? "#31304a"
                            : "transparent"

                            Behavior on color {
                                ColorAnimation {
                                    duration: 120
                                }
                            }

                            Column {
                                anchors.centerIn: parent
                                spacing: 9

                                Image {
                                    width: 44
                                    height: 44

                                    anchors.horizontalCenter: parent.horizontalCenter

                                    source: Quickshell.iconPath(
                                        modelData.icon,
                                        "application-x-executable"
                                    )

                                    sourceSize.width: 44
                                    sourceSize.height: 44
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }

                                Text {
                                    width: 88
                                    text: modelData.name
                                    color: "#cdd6f4"
                                    font.pixelSize: 11
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: appMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onClicked: {
                                    modelData.execute()
                                    root.toggle()
                                }
                            }
                        }
                    }
                }

                Text {
                    text: "Type to search  •  ENTER to launch  •  ESC to close"
                    color: "#7f849c"
                    font.pixelSize: 10
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }
    }
}
