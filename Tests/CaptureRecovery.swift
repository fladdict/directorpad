import AppKit

final class CaptureStub: CaptureSource {
    var grant = false
    var checks = 0
    var authorized: Bool {
        checks += 1
        return grant
    }
    var starts = 0
    var finish: ((Result<Data?,Error>) -> Void)?
    func start(completion: @escaping (Result<Data?,Error>) -> Void) {
        precondition(grant)
        starts += 1
        finish = completion
    }
}

// The real entry point, with no permission requests, screenshots or clipboard reads.
func testCaptureRecovery(_ png: Data) throws {
    let root = FileManager.default.temporaryDirectory.child("CaptureTests-"+UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let output = root.child("selected area.png")
    let task = MacCapture.selectionTask(output:output)
    precondition(task.executableURL?.path == "/usr/sbin/screencapture")
    precondition(task.arguments == ["-i","-x","-o","-J","selection",output.path])
    let source = CaptureStub()
    let pad = Pad(try Store(root:root),captureSource:source)
    try pad.open(png)
    let previous = pad.board
    // An absent grant only shows inline help, without starting a picker or leaving the editor.
    for _ in 0..<3 {
        pad.capture()
        precondition(pad.showCaptureHelp && !pad.capturing && pad.failure == nil && pad.panel == nil)
        precondition(source.starts == 0 && pad.board == previous)
    }
    precondition(source.checks == 3)
    source.grant = true
    pad.capture()
    pad.capture()
    precondition(pad.capturing && !pad.showCaptureHelp && source.starts == 1 && source.checks == 4)
    let delayed = source.finish
    source.finish?(.success(nil))
    precondition(!pad.capturing && pad.failure == nil && pad.board == previous)
    precondition(!pad.showCaptureHelp && source.starts == 1)
    pad.capture()
    delayed?(.success(png))
    precondition(pad.capturing && source.starts == 2 && pad.recent.count == 1)
    source.finish?(.failure(PadError("test error")))
    precondition(pad.failure?.contains("⌘V") == true && !pad.capturing && pad.board == previous)
    pad.failure = nil
    pad.capture()
    source.finish?(.success(png))
    precondition(pad.failure == nil && pad.recent.count == 2 && pad.board != previous && !pad.capturing)
    source.finish?(.success(png))
    precondition(pad.recent.count == 2 && pad.requests.isEmpty && Pad(pad.store).board == pad.board)
    print("PASS  native interactive selection only, cancellation, retry, late results, single import and no sharing")

    let reopened = Pad(pad.store,captureSource:source)
    precondition(!reopened.capturing && !reopened.showCaptureHelp && source.checks == 6)
    reopened.capture()
    precondition(reopened.capturing && source.starts == 4)
    source.finish?(.success(nil))
    source.grant = false
    reopened.capture()
    precondition(reopened.showCaptureHelp && !reopened.capturing && source.starts == 4)
    precondition(reopened.board == pad.board && reopened.failure == nil)
    try reopened.open(png)
    precondition(!reopened.showCaptureHelp && reopened.recent.count == 3)
    print("PASS  absent, granted, restored and revoked access, no automatic permission prompt, file fallback")
}
