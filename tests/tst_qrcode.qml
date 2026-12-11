import QtQuick
import QtTest
import "../bar/overlays"

// QR code view (#8). Pure QtQuick (no qs.* imports), so it loads here.
TestCase {
    name: "qrcode"
    when: windowShown
    width: 400; height: 400
    visible: true   // a TestCase is hidden by default, and so are its children

    Component { id: qrC; QrCode { light: "white"; dark: "black" } }

    function rows(n) { var out = []; for (var i = 0; i < n; i++) out.push("1".repeat(n)); return out }

    function test_size_includes_quiet_zone() {
        var qr = createTemporaryObject(qrC, this, { matrix: rows(25), moduleSize: 5 })
        compare(qr.implicitWidth, 165)
        compare(qr.implicitHeight, 165)
        compare(qr.visible, true)
    }
    function test_empty_matrix_takes_no_space() {
        var qr = createTemporaryObject(qrC, this, { matrix: [], moduleSize: 5 })
        compare(qr.implicitWidth, 0)
        compare(qr.visible, false)
    }
    function test_pixels() {
        var qr = createTemporaryObject(qrC, this, { matrix: ["10", "01"], moduleSize: 10 })
        waitForRendering(qr)
        tryVerify(function () { return Qt.colorEqual(grabImage(qr).pixel(45, 45), "black") })
        var img = grabImage(qr)
        verify(Qt.colorEqual(img.pixel(55, 45), "white"))
        verify(Qt.colorEqual(img.pixel(45, 55), "white"))
        verify(Qt.colorEqual(img.pixel(55, 55), "black"))
        verify(Qt.colorEqual(img.pixel(5, 5), "white"))      // quiet zone
    }
    function test_repaints_on_change() {
        var qr = createTemporaryObject(qrC, this, { matrix: ["10", "01"], moduleSize: 10 })
        tryVerify(function () { return Qt.colorEqual(grabImage(qr).pixel(45, 45), "black") })
        qr.matrix = ["01", "10"]
        tryVerify(function () { return Qt.colorEqual(grabImage(qr).pixel(45, 45), "white") })
        tryVerify(function () { return Qt.colorEqual(grabImage(qr).pixel(55, 45), "black") })
    }
}
