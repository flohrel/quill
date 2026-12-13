import QtQuick

// A QR code drawn from rows of "0101…" (1 = dark), as hotspot.js parseQr()
// returns them, with the 4-module margin scanners need. Takes no space
// without a matrix. Pure QtQuick so tests/tst_qrcode.qml can load it.
Rectangle {
    id: qr
    property var matrix: []
    property int moduleSize: 5
    property color light: "white"
    property color dark: "black"
    readonly property int quietZone: 4

    implicitWidth: matrix.length > 0 ? (matrix.length + quietZone * 2) * moduleSize : 0
    implicitHeight: implicitWidth
    visible: matrix.length > 0
    color: light
    radius: moduleSize

    onMatrixChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.centerIn: parent
        width: qr.matrix.length * qr.moduleSize
        height: width
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.fillStyle = qr.dark
            for (var y = 0; y < qr.matrix.length; y++)
                for (var x = 0; x < qr.matrix[y].length; x++)
                    if (qr.matrix[y][x] === "1")
                        ctx.fillRect(x * qr.moduleSize, y * qr.moduleSize, qr.moduleSize, qr.moduleSize)
        }
    }
}
