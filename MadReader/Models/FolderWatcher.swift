import Foundation

/// Watches the open folder (recursively) via FSEvents and coalesces bursts of
/// events (git checkout, editor saves) into one debounced callback.
///
/// The stream is scheduled on the main run loop, so `noteEvents` and the
/// debounced callback run on the main thread. Owned by the process-lifetime
/// `AppState` singleton; `start` switches paths (stopping any prior stream).
@MainActor
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private var debounce: DispatchWorkItem?
    private var pendingPaths: Set<String> = []
    private let onQuiesce: ([String]) -> Void

    init(onQuiesce: @escaping ([String]) -> Void) {
        self.onQuiesce = onQuiesce
    }

    func start(url: URL) {
        stop()
        pendingPaths = []

        let info = Unmanaged.passUnretained(self).toOpaque()
        // C callback: no captures allowed — the owner arrives via `info`.
        // The stream runs on its own serial queue; hop to the main thread
        // before touching MainActor-owned state.
        let callback: FSEventStreamCallback = { _, info, numEvents, eventPaths, _, _ in
            guard numEvents > 0, let info,
                  let paths = Unmanaged<CFArray>.fromOpaque(info).takeUnretainedValue() as? [String]
            else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            DispatchQueue.main.async { watcher.noteEvents(paths) }
        }

        var context = FSEventStreamContext(
            version: 0, info: info, retain: nil, release: nil, copyDescription: nil)
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagIgnoreSelf)
        guard let newStream = FSEventStreamCreate(
            kCFAllocatorDefault, callback, &context,
            [url.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.5, flags)
        else { return }

        let queue = DispatchQueue(label: "com.madreader.fswatcher")
        FSEventStreamSetDispatchQueue(newStream, queue)
        guard FSEventStreamStart(newStream) else {
            FSEventStreamSetDispatchQueue(newStream, nil)
            FSEventStreamRelease(newStream)
            return
        }
        stream = newStream
    }

    func stop() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamSetDispatchQueue(stream, nil)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
        debounce?.cancel()
        debounce = nil
        pendingPaths = []
    }

    /// Runs on the main thread (stream scheduled on the main run loop).
    fileprivate func noteEvents(_ paths: [String]) {
        // Our own writes / Finder noise we don't care about.
        let meaningful = paths.filter { !$0.hasSuffix(".DS_Store") }
        guard !meaningful.isEmpty else { return }
        pendingPaths.formUnion(meaningful)
        debounce?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let batch = Array(self.pendingPaths)
            self.pendingPaths = []
            self.onQuiesce(batch)
        }
        debounce = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }
}
