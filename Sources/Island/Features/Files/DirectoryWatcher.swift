import Foundation

/// Calls `onChange` on the main queue whenever a folder's contents change. Opening the folder is what
/// triggers macOS's Desktop or Downloads permission prompt, and the prompt holds the calling thread until
/// it is answered, so `open` does the first open and listing on a background queue and only then hops
/// to main. A nil watcher means access was refused.
final class DirectoryWatcher {
    private let source: DispatchSourceFileSystemObject

    private init(descriptor: Int32, onChange: @escaping () -> Void) {
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename], queue: .main)
        source.setEventHandler(handler: onChange)
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    deinit {
        source.cancel()
    }

    /// Opens and lists `url` off the main thread, then calls `completion` on main with the watcher (nil when
    /// access was refused) and the folder's current file names.
    static func open(url: URL, onChange: @escaping () -> Void,
                     completion: @escaping (DirectoryWatcher?, [String]) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let descriptor = Darwin.open(url.path, O_EVTONLY)
            let names = descriptor >= 0 ? ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []) : []
            DispatchQueue.main.async {
                let watcher = descriptor >= 0 ? DirectoryWatcher(descriptor: descriptor, onChange: onChange) : nil
                completion(watcher, names)
            }
        }
    }
}
