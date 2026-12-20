import AppKit

protocol CaptureSource {
    var authorized: Bool { get }
    func start(completion: @escaping (Result<Data?,Error>) -> Void)
}

struct MacCapture: CaptureSource {
    var authorized: Bool { CGPreflightScreenCaptureAccess() }

    // Interactive still image only. No display sharing session or clipboard polling.
    static func selectionTask(output: URL) -> Process {
        let task = Process()
        task.executableURL = URL(fileURLWithPath:"/usr/sbin/screencapture")
        task.arguments = ["-i","-x","-o","-J","selection",output.path]
        return task
    }

    func start(completion: @escaping (Result<Data?,Error>) -> Void) {
        let file = FileManager.default.temporaryDirectory.child(UUID().uuidString+".png")
        let task = Self.selectionTask(output:file)
        task.terminationHandler = { process in
            let result = Result<Data?,Error> {
                defer { try? FileManager.default.removeItem(at:file) }
                if FileManager.default.fileExists(atPath:file.path) {
                    return try Data(contentsOf:file,options:.mappedIfSafe)
                }
                // Esc or Control-click can finish an interactive capture without a file.
                // Never re-enter the permission prompt automatically.
                if process.terminationReason == .uncaughtSignal {
                    throw PadError("macOS の撮影が中断されました。")
                }
                return nil
            }
            DispatchQueue.main.async {
                completion(result)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18) {
            do { try task.run() }
            catch { completion(.failure(error)) }
        }
    }
}
