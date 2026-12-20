import AppKit
import Darwin

// Run from the project directory. Only the GUI at this exact location is ours.
let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).resolvingSymlinksInPath()
let app = root.appendingPathComponent("DirectorPad.app")
let staged = root.appendingPathComponent(".build/dev/DirectorPad.app")
let ready = root.appendingPathComponent(".build/dev/ready")
let identifier = "jp.fladdict.DirectorPad"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func editors() -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier:identifier).filter {
        $0.activationPolicy == .regular &&
        $0.bundleURL?.resolvingSymlinksInPath().path == app.path
    }
}

func waitFor(_ seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() {
        if Date() >= deadline { return false }
        RunLoop.current.run(until:Date().addingTimeInterval(0.1))
    }
    return true
}

func codesign(_ arguments: [String]) throws {
    let task = Process()
    task.executableURL = URL(fileURLWithPath:"/usr/bin/codesign")
    task.arguments = arguments
    try task.run()
    task.waitUntilExit()
    if task.terminationStatus != 0 { fail("署名または検証に失敗しました。更新を中止しました。") }
}

// Only the editor at the tested path may be signed. A missing/locked key must
// stop the update before quit, never change the identity back to ad hoc.
func verifyAndSignStagedApp() throws {
    guard staged.resolvingSymlinksInPath().path == staged.path,
          Bundle(url:staged)?.bundleIdentifier == identifier else {
        fail("DirectorPad のアプリを確認できません。")
    }
    try codesign(["--verify","--strict",staged.path])
    let pin = try String(contentsOf:ready,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
    guard !pin.isEmpty else { return }
    let settings = root.appendingPathComponent(".directorpad-signing-identity")
    guard pin.count == 40, pin.allSatisfy({ $0.isASCII && $0.isHexDigit }),
          try String(contentsOf:settings,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines) == pin else {
        fail("開発用署名の指定が変わりました。再ビルドしてください。")
    }
    try codesign(["--force","--timestamp=none","--sign",pin,staged.path])
    let requirement = "identifier \"\(identifier)\" and certificate leaf = H\"\(pin)\""
    try codesign(["--verify","--strict","-R=" + requirement,staged.path])
    print("Verified pinned DirectorPad development signature")
}

func launch() throws {
    let task = Process()
    task.executableURL = URL(fileURLWithPath:"/usr/bin/open")
    task.arguments = ["-n",app.path]
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0,
          waitFor(15, { editors().contains { $0.isFinishedLaunching } }),
          let editor = editors().first else {
        fail("DirectorPad の起動完了を確認できません。")
    }
    print("DirectorPad ready (PID \(editor.processIdentifier)) — \(app.path)")
}

func restart() throws {
    let files = FileManager.default
    guard files.fileExists(atPath:ready.path) else {
        fail("検証済みのビルドがありません。先に ./build.sh prepare を実行してください。")
    }
    try verifyAndSignStagedApp()
    let installed = files.fileExists(atPath:app.path)
    if installed {
        guard app.resolvingSymlinksInPath().path == app.path, Bundle(url:app)?.bundleIdentifier == identifier else {
            fail("更新先がこのプロジェクトの DirectorPad ではありません。")
        }
    }
    let active = editors()
    guard active.count <= 1 else { fail("同じ場所から複数の編集画面が起動しています。") }
    if let editor = active.first {
        print("Requesting normal quit (PID \(editor.processIdentifier))")
        guard editor.terminate(), waitFor(15, { editor.isTerminated && editors().isEmpty }) else {
            fail("通常終了を確認できないため、更新を保留しました。強制終了はしていません。")
        }
    }

    // A staged build is single-use. Keep the previous contents until the next build.
    try files.removeItem(at:ready)
    if installed {
        let current = app.appendingPathComponent("Contents")
        let next = staged.appendingPathComponent("Contents")
        guard renamex_np(current.path,next.path,UInt32(RENAME_SWAP)) == 0 else {
            let error = String(cString:strerror(errno))
            try launch()
            fail("更新できなかったため元のアプリを開きました。\(error)")
        }
    } else {
        try files.moveItem(at:staged,to:app)
    }
    try launch()
}

do { try restart() } catch { fail(error.localizedDescription) }
