import QtQuick
import QtQml.Models as DockModels
import org.kde.plasma.core as DockCore
import QtQuick.Layouts
import QtQuick.Window
import org.kde.taskmanager as TaskManager
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

Item {
    id: taskIcon

    property var    taskModel:     null
    property int    taskIndex:     0
    property int    baseSize:      48
    property real   maxScale:      1.4
    property int    hoverLift:     0
    property int    hoveredIndex:  -1
    property string launcherUrl:   ""

    property var    decoration:    null
    property bool   isLauncher:    false
    property bool   isWindow:      false
    property bool   isActive:      false
    property bool   isMinimized:   false
    property bool   isGroupParent: false
    property string appName:       ""

    property bool pinned: false
    property int childCount: 0

    signal pinRequested(string url)

    function modelIndex() {
        return taskModel.makeModelIndex(taskIndex)
    }

    function windowIndex(i) {
        return isGroupParent
            ? taskModel.makeModelIndex(taskIndex, i)
            : modelIndex()
    }

    function closeWindows() {
        if (isGroupParent) {
            const parent = modelIndex()
            const count = taskModel.rowCount(parent)
            if (!count || count !== childCount) return
            const key = nbKey
            for (let i = count - 1; i >= 0; --i) {
                if (!nbReady() || !isGroupParent || nbKey !== key) break
                const child = windowIndex(i)
                if (child.valid) taskModel.requestClose(child)
            }
        } else if (isWindow) {
            taskModel.requestClose(modelIndex())
        }
    }

    signal hoverEntered()
    signal hoverExited()
    signal removeRequested(string url)
    signal reorderStarted()
    signal reorderMoved(real mouseLocalX)
    signal reorderEnded()

    implicitWidth:  baseSize
    implicitHeight: baseSize

    // ── Magnification ─────────────────────────────────────────────────────────
    readonly property real magnification: hoveredIndex >= 0 && taskIndex === hoveredIndex ? 1.0 : 0.0


    readonly property real iconTarget: baseSize * (1.0 + (maxScale - 1.0) * magnification)
    property real iconDrawSize: baseSize
    onIconTargetChanged: iconDrawSize = iconTarget
    Behavior on iconDrawSize { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    // ── Drag state: 0=idle, 1=horiz(reorder), 2=vert(remove) ─────────────────
    property int  dragMode:  0
    property real pressedX:  0
    property real pressedY:  0

    opacity: dragMode === 2 ? 0.4 : 1.0
    Behavior on opacity { NumberAnimation { duration: 120 } }

    // ── App icon ──────────────────────────────────────────────────────────────
    Kirigami.Icon {
        id: drawnIcon
        // Lift the icon proportional to its magnification — hovered icons rise
        // by hoverLift px, neighbours rise less, far icons not at all.
        anchors {
            bottom:           parent.bottom
            bottomMargin:     3 + Math.round(taskIcon.hoverLift * taskIcon.magnification)
            horizontalCenter: parent.horizontalCenter
        }
        Behavior on anchors.bottomMargin { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        width:  taskIcon.iconDrawSize
        height: taskIcon.iconDrawSize
        source: taskIcon.decoration
        smooth: true; antialiasing: true
        opacity: taskIcon.isMinimized ? 0.55 : 1.0
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }

    // Trash icon during remove-drag
    Kirigami.Icon {
        anchors.centerIn: parent
        width:  taskIcon.baseSize * 0.5
        height: taskIcon.baseSize * 0.5
        source: "user-trash-symbolic"
        visible: taskIcon.dragMode === 2
    }

    // ── Running dot ───────────────────────────────────────────────────────────
    Rectangle {
        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 1 }
        width: 4; height: 4; radius: 2
        visible: taskIcon.isGroupParent || (taskIcon.isWindow && !taskIcon.isLauncher)
        color:   taskIcon.isActive ? "#ffffff" : "#60626e"
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    QQC2.ToolTip.visible: mouseArea.containsMouse && !taskIcon.isGroupParent && !taskIcon.isWindow && !flyout.active && taskIcon.dragMode === 0 && taskIcon.appName !== ""
    QQC2.ToolTip.text:    taskIcon.appName
    QQC2.ToolTip.delay:   700


    property var dockHost: null
    property int dockEdge
    property var singleIds
    property string singleTitle
    property bool singleActive
    readonly property var panelWindow: taskIcon.Window.window
    readonly property bool dockShown: visible && opacity > 0 && !!panelWindow && panelWindow.visible && panelWindow.opacity > 0
    readonly property int totalWindows: isGroupParent ? members.count : (isWindow && !isLauncher ? 1 : 0)
    property int page: 0
    property int memberRevision: 0
    onMemberRevisionChanged: {
        nbLastRow = -1
        if (nbPopupKey) dismissDock()
    }

    // Observe child roles through QML. No roleNames() or cached QModelIndex.
    Item {
        visible: false
        Repeater {
            id: members
            onItemAdded: ++taskIcon.memberRevision
            onItemRemoved: ++taskIcon.memberRevision
            model: DockModels.DelegateModel {
                model: taskIcon.taskModel && taskIcon.isGroupParent && taskIcon.taskIndex >= 0 ? taskIcon.taskModel : null
                rootIndex: taskIcon.taskModel && taskIcon.isGroupParent && taskIcon.taskIndex >= 0
                           ? taskIcon.modelIndex() : taskIcon.taskModel ? taskIcon.taskModel.index(-1, -1) : undefined
                delegate: Item {
                    required property var model
                    readonly property var ids: model.WinIdList
                    readonly property string titleText: String(model.display || qsTr("Window"))
                    readonly property bool selected: !!model.IsActive
                }
            }
        }
    }


    property string nbPressedKey: ""
    property string nbPopupKey: ""
    property double nbLastTime: 0
    property int nbPriorActive: -1
    property int nbLastRow: -1
    property string nbLastKey: ""
    readonly property string nbKey: JSON.stringify([
        dockHost ? dockHost.nbEpoch : -1, taskIndex, String(launcherUrl),
        isGroupParent, isLauncher, isWindow, childCount, nbIds(singleIds)
    ])

    function nbIds(ids) {
        const keys = []
        if (ids) for (let i = 0; i < ids.length; ++i) keys.push(String(ids[i]))
        return keys
    }
    readonly property bool nbDebug: false
    function nbTrace(reason) {
        if (nbDebug) console.log("[DockClick]", reason, "row", taskIndex,
                                  "group", isGroupParent, "members", members.count)
    }
    function nbReady() {
        return !!taskModel && !!dockHost && dockShown && taskIndex >= 0 &&
               taskIndex < taskModel.rowCount() && modelIndex().valid
    }
    function nbDismissOwner() {
        const owner = dockHost && dockHost.nonobeamOwner
        if (owner) owner.dismissDock()
    }
    onNbKeyChanged: {
        if (nbPopupKey && nbPopupKey !== nbKey) dismissDock()
        if (nbPressedKey && nbPressedKey !== nbKey) cancelGesture()
        nbLastRow = -1
    }
    Connections {
        target: taskIcon.dockHost
        function onNbEpochChanged() { taskIcon.cancelGesture(); taskIcon.dismissDock() }
    }
    function cycleWindow() {
        dismissDock()
        if (!nbReady()) return
        const base = modelIndex()
        const count = taskModel.rowCount(base)
        let active = -1
        const focused = taskModel.activeTask
        if (focused && focused.valid && focused.parent.valid &&
            focused.parent.row === taskIndex && focused.row < count)
            active = focused.row
        if (active < 0 && members.count === count) {
            for (let i = 0; i < count; ++i) {
                const child = members.itemAt(i)
                if (child && child.selected) { active = i; break }
            }
        }
        const observed = active
        const now = Date.now()
        // KWin may acknowledge the previous request after a second click.
        if (nbLastKey === nbKey && nbLastRow >= 0 && nbLastRow < count &&
            now >= nbLastTime && now - nbLastTime < 300 && (active < 0 || active === nbPriorActive))
            active = nbLastRow
        if (count > 0) {
            const next = (active + 1) % count
            const idx = taskModel.makeModelIndex(taskIndex, next)
            if (idx.valid) {
                nbPriorActive = observed
                nbLastTime = now
                nbLastKey = nbKey
                nbLastRow = next
                nbTrace("activate child " + next)
                taskModel.requestActivate(idx)
                return
            }
        }
        nbTrace("activate parent")
        taskModel.requestActivate(base)
    }


    function dismissDock() {
        nbPopupKey = ""
        openDelay.stop()
        leaveDelay.stop()
        if (flyout.item) flyout.item.visible = false
        flyout.active = false
        if (dockHost && dockHost.nonobeamOwner === taskIcon)
            dockHost.nonobeamOwner = null
    }

    function openDock(menu) {
        openDelay.stop()
        if (!nbReady() || dockHost.dragActive || (!menu && !totalWindows)) return
        const old = dockHost.nonobeamOwner
        if (old && old !== taskIcon) old.dismissDock()
        dismissDock()
        dockHost.nonobeamOwner = taskIcon
        page = 0
        flyout.menu = menu
        nbPopupKey = nbKey
        flyout.active = true
        checkPointer()
    }

    function checkPointer() {
        if (!flyout.active) return
        if (mouseArea.containsMouse || flyout.inside) leaveDelay.stop()
        else leaveDelay.restart()
    }

    Connections {
        target: taskIcon.panelWindow
        function onVisibilityChanged() {
            if (taskIcon.panelWindow && taskIcon.panelWindow.visibility === Window.Hidden)
                taskIcon.dismissDock()
        }
    }
    Connections {
        target: taskIcon.panelWindow
        function onScreenChanged() { taskIcon.cancelGesture(); taskIcon.dismissDock() }
    }
    onDockShownChanged: if (!dockShown) { cancelGesture(); dismissDock() }
    onTotalWindowsChanged: {
        page = 0
        if (nbPopupKey) dismissDock()
    }
    Connections {
        target: taskIcon
        function onTaskIndexChanged() { taskIcon.dismissDock() }
        function onIsGroupParentChanged() { taskIcon.dismissDock() }
        function onLauncherUrlChanged() { taskIcon.dismissDock() }
    }

    Timer {
        id: openDelay
        interval: 350
        onTriggered: if (mouseArea.containsMouse && !mouseArea.pressed && taskIcon.dockHost && !taskIcon.dockHost.dragActive)
                         taskIcon.openDock(false)
    }
    Timer {
        id: leaveDelay
        interval: 260
        onTriggered: if (!mouseArea.containsMouse && !flyout.inside) taskIcon.dismissDock()
    }
    Loader {
        id: flyout
        active: false
        property bool menu: false
        property bool inside: false
        onInsideChanged: taskIcon.checkPointer()
        onActiveChanged: if (!active) inside = false
        onStatusChanged: if (status === Loader.Error) taskIcon.dismissDock()
        sourceComponent: DockCore.Dialog {
            id: dialog
            visualParent: taskIcon
            location: taskIcon.dockEdge
            flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint |
                   (flyout.menu ? Qt.Tool : Qt.ToolTip | Qt.WindowDoesNotAcceptFocus)
            hideOnWindowDeactivate: flyout.menu
            Component.onCompleted: {
                visible = true
                if (flyout.menu) requestActivate()
            }
            onVisibleChanged: if (!visible && taskIcon.nbPopupKey && flyout.active && flyout.item === dialog)
                                  taskIcon.dismissDock()

            mainItem: Item {
                id: body
                readonly property int available: Math.max(180, taskIcon.Screen.width - 80)
                readonly property int cardWidth: Math.min(244, available)
                readonly property int capacity: Math.max(1, Math.min(4, Math.floor((available + 8) / (cardWidth + 8))))
                readonly property int startAt: taskIcon.page * capacity
                readonly property int shown: Math.max(0, Math.min(capacity, taskIcon.totalWindows - startAt))
                onCapacityChanged: taskIcon.page = 0
                width: flyout.menu ? Math.min(available, 290) : Math.max(1, shown * (cardWidth + 8) - 8)
                height: flyout.menu ? actions.implicitHeight : 184 + (paging.visible ? 42 : 0)
                focus: true
                Keys.onEscapePressed: taskIcon.dismissDock()
                HoverHandler {
                    onHoveredChanged: flyout.inside = hovered
                }

                Column {
                    id: actions
                    visible: flyout.menu
                    width: parent.width
                    spacing: 3
                    Repeater {
                        model: [
                            [qsTr("New window"), "window-new", true],
                            [taskIcon.pinned ? qsTr("Unpin from dock") : qsTr("Pin to dock"),
                             taskIcon.pinned ? "window-unpin" : "window-pin", !!taskIcon.launcherUrl],
                            [taskIcon.isMinimized ? qsTr("Restore") : qsTr("Minimize"), "window-minimize", taskIcon.isWindow && !taskIcon.isGroupParent],
                            [qsTr("Maximize / Restore"), "window-maximize", taskIcon.isWindow && !taskIcon.isGroupParent],
                            [qsTr("Show windows"), "view-grid", taskIcon.isGroupParent],
                            [taskIcon.isGroupParent ? qsTr("Close windows on this desktop") : qsTr("Close window"), "window-close", taskIcon.totalWindows > 0]
                        ]
                        delegate: QQC2.ItemDelegate {
                            required property int index
                            required property var modelData
                            width: actions.width
                            height: Math.max(44, implicitHeight)
                            visible: modelData[2]
                            text: modelData[0]
                            icon.name: modelData[1]
                            font.pixelSize: 16
                            hoverEnabled: true
                            onClicked: taskIcon.runAction(index)
                        }
                    }
                }
                Row {
                    spacing: 8
                    Repeater {
                        model: flyout.menu ? 0 : body.shown
                        delegate: DockWindowPreview {
                            required property int index
                            readonly property int rowNumber: body.startAt + index
                            readonly property var member: {
                                const revision = taskIcon.memberRevision
                                return taskIcon.isGroupParent && rowNumber < members.count
                                    ? members.itemAt(rowNumber) : null
                            }
                            width: body.cardWidth
                            height: 184
                            ids: member ? member.ids : (taskIcon.isGroupParent ? [] : taskIcon.singleIds)
                            titleText: member ? member.titleText : taskIcon.singleTitle
                            selected: member ? member.selected : taskIcon.singleActive
                            captureAllowed: flyout.active && dialog.visible && taskIcon.dockShown &&
                                            taskIcon.nbPopupKey === taskIcon.nbKey
                            fallbackIcon: taskIcon.decoration
                            onChosen: function(closeIt, token) { taskIcon.chooseWindow(rowNumber, closeIt, token) }
                        }
                    }
                }
                Row {
                    id: paging
                    visible: !flyout.menu && taskIcon.totalWindows > body.capacity
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    spacing: 10
                    QQC2.ToolButton {
                        text: "‹"
                        Accessible.name: qsTr("Previous page")
                        enabled: taskIcon.page > 0
                        onClicked: --taskIcon.page
                    }
                    QQC2.Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: (taskIcon.page + 1) + " / " + Math.ceil(taskIcon.totalWindows / body.capacity)
                    }
                    QQC2.ToolButton {
                        text: "›"
                        Accessible.name: qsTr("Next page")
                        enabled: body.startAt + body.shown < taskIcon.totalWindows
                        onClicked: ++taskIcon.page
                    }
                }
            }
        }
    }

    function chooseWindow(row, closeIt, expectedId) {
        if (!nbReady() || nbPopupKey !== nbKey || row < 0 || row >= totalWindows) {
            dismissDock()
            return
        }
        const base = modelIndex()
        if (isGroupParent && taskModel.rowCount(base) !== members.count) {
            dismissDock()
            return
        }
        const item = isGroupParent ? members.itemAt(row) : null
        const ids = isGroupParent ? (item ? item.ids : null) : singleIds
        if (!expectedId || !ids || String(ids[0]) !== expectedId) {
            nbTrace("stale preview")
            dismissDock()
            return
        }
        const identity = nbKey
        dismissDock()
        if (identity !== nbKey || !nbReady()) return
        const idx = windowIndex(row)
        if (!idx.valid) return
        if (closeIt) taskModel.requestClose(idx)
        else taskModel.requestActivate(idx)
    }

    function runAction(action) {
        const identity = nbPopupKey
        dismissDock()
        if (!nbReady() || identity !== nbKey) return
        switch (action) {
        case 0: taskModel.requestNewInstance(modelIndex()); break
        case 1:
            if (pinned) removeRequested(launcherUrl)
            else pinRequested(launcherUrl)
            break
        case 2: taskModel.requestToggleMinimized(modelIndex()); break
        case 3: taskModel.requestToggleMaximized(modelIndex()); break
        case 4: openDock(false); break
        case 5: closeWindows(); break
        }
    }


    property int gestureButton: Qt.NoButton
    property bool suppressClick: false

    function cancelGesture() {
        if (dragMode === 1 && dockHost) dockHost.stopReorder()
        dragMode = 0
        gestureButton = Qt.NoButton
        nbPressedKey = ""
        suppressClick = true
    }

    Component.onDestruction: {
        if (dragMode === 1 && dockHost) dockHost.stopReorder()
        if (dockHost && dockHost.nonobeamOwner === taskIcon) dockHost.nonobeamOwner = null
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        anchors.topMargin: Math.min(0, Math.floor(drawnIcon.y))
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onEntered: {
            taskIcon.hoverEntered()
            if (!flyout.active && taskIcon.totalWindows && !pressed &&
                taskIcon.dockHost && !taskIcon.dockHost.dragActive)
                openDelay.restart()
            taskIcon.checkPointer()
        }
        onExited: {
            taskIcon.hoverExited()
            openDelay.stop()
            taskIcon.checkPointer()
        }
        onCanceled: {
            taskIcon.nbTrace("cancel")
            taskIcon.cancelGesture()
            taskIcon.dismissDock()
        }
        onPressed: function(mouse) {
            if (taskIcon.gestureButton !== Qt.NoButton || !taskIcon.nbReady()) {
                taskIcon.cancelGesture()
                return
            }
            openDelay.stop()
            taskIcon.nbDismissOwner()
            taskIcon.gestureButton = mouse.button
            taskIcon.nbPressedKey = taskIcon.nbKey
            taskIcon.suppressClick = false
            const point = mapToGlobal(mouse.x, mouse.y)
            taskIcon.pressedX = point.x
            taskIcon.pressedY = point.y
            taskIcon.nbTrace("press")
        }

        onPositionChanged: function(mouse) {
            if (taskIcon.gestureButton !== Qt.LeftButton || !(pressedButtons & Qt.LeftButton)) return
            const point = mapToGlobal(mouse.x, mouse.y)
            const dx = Math.abs(point.x - taskIcon.pressedX)
            const dy = taskIcon.pressedY - point.y
            const limit = Math.max(8, Qt.styleHints.startDragDistance)
            if (!taskIcon.dragMode) {
                if (dx >= limit && dx > Math.abs(dy) * 1.5) {
                    taskIcon.suppressClick = true
                    taskIcon.dragMode = 1
                    taskIcon.reorderStarted()
                } else if (dy > 40 && taskIcon.pinned && taskIcon.launcherUrl) {
                    taskIcon.suppressClick = true
                    taskIcon.dragMode = 2
                }
            }
            if (taskIcon.dragMode === 1) taskIcon.reorderMoved(mouse.x)
            else if (taskIcon.dragMode === 2 && dy < 30) taskIcon.dragMode = 0
        }

        onReleased: function(mouse) {
            if (mouse.button !== taskIcon.gestureButton || taskIcon.nbPressedKey !== taskIcon.nbKey ||
                !taskIcon.nbReady()) {
                taskIcon.cancelGesture()
                return
            }
            const mode = taskIcon.dragMode
            taskIcon.gestureButton = Qt.NoButton
            taskIcon.dragMode = 0
            taskIcon.nbPressedKey = ""
            if (mode === 1) {
                taskIcon.reorderEnded()
                return
            }
            if (mode === 2) {
                if (taskIcon.pinned && taskIcon.pressedY - mapToGlobal(mouse.x,mouse.y).y >= 30)
                    taskIcon.removeRequested(taskIcon.launcherUrl)
                return
            }
            if (taskIcon.suppressClick || !contains(Qt.point(mouse.x, mouse.y))) return
            taskIcon.nbTrace("release")
            if (mouse.button === Qt.RightButton) {
                taskIcon.openDock(true)
                return
            }
            const idx = taskIcon.modelIndex()
            if (taskIcon.isGroupParent) taskIcon.cycleWindow()
            else if (taskIcon.isLauncher) taskIcon.taskModel.requestNewInstance(idx)
            else if (taskIcon.isActive && taskIcon.isWindow && !taskIcon.isMinimized)
                taskIcon.taskModel.requestToggleMinimized(idx)
            else taskIcon.taskModel.requestActivate(idx)
        }
    }
}
