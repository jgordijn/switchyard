import Foundation

/// Calls `onChange` when a file is written, including editors and scripts that replace it atomically.
@MainActor
final class FileWatcher {
    private let url: URL
    private let onChange: @MainActor () -> Void
    private var source: DispatchSourceFileSystemObject?

    init(url: URL, onChange: @escaping @MainActor () -> Void) {
        self.url = url
        self.onChange = onChange
        start()
    }

    private func start() {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else {
            restart(after: 2)
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .extend, .delete, .rename],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.fileChanged() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    private func fileChanged() {
        guard let source else { return }
        if !source.data.isDisjoint(with: [.delete, .rename]) {
            // The file was replaced; watch the new one.
            source.cancel()
            self.source = nil
            restart(after: 0.2)
        }
        onChange()
    }

    private func restart(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.source == nil else { return }
                self.start()
                self.onChange()
            }
        }
    }
}
