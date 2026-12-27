import QtQuick
import org.kde.taskmanager as Tasks
import org.kde.pipewire as PW

Item {
    id: stream
    required property string windowUuid
    readonly property bool ready: capture.nodeId > 0 &&
        ("ready" in video ? video.ready :
         "isReadyForPainting" in video ? video.isReadyForPainting :
         "readyForPainting" in video ? video.readyForPainting :
         "streamSize" in video ? video.streamSize.width > 0 && video.streamSize.height > 0 :
         video.enabled)
    Tasks.ScreencastingRequest {
        id: capture
        uuid: stream.windowUuid
    }
    // Leave the consumer visible while waiting for frames. The card covers
    // it with the fallback until this particular stream is ready.
    PW.PipeWireSourceItem {
        id: video
        nodeId: capture.nodeId
        anchors.centerIn: parent
        readonly property real aspect: "streamSize" in video && video.streamSize.height > 0
            ? video.streamSize.width / video.streamSize.height : 0
        width: aspect > 0 ? Math.min(parent.width, parent.height * aspect) : parent.width
        height: aspect > 0 ? Math.min(parent.height, parent.width / aspect) : parent.height
    }
}
