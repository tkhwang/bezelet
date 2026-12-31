import Foundation

/// Calls back on the main queue when items are added to, removed from or renamed in a folder.
/// Follows the path: when the folder is replaced or appears later, the new one is watched.
final class FolderWatcher {
    private let folder: URL
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?

    init(_ folder: URL, onChange: @escaping () -> Void) {
        self.folder = folder
        self.onChange = onChange
        attach()
        if source == nil { lookAgain() }
    }

    deinit {
        pending?.cancel()
        source?.cancel()
    }

    private func attach() {
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let new = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main
        )
        new.setCancelHandler { close(descriptor) }
        new.setEventHandler { [weak self, unowned new] in
            guard let self else { return }
            // The source stays with the folder it was opened on, not with the path.
            if !new.data.isDisjoint(with: [.delete, .rename]) { self.detach() }
            // One refresh covers a burst. It is not put off by later events, which may go on for long.
            guard self.pending == nil else { return }
            self.schedule(after: 0.25) { [weak self] in
                guard let self else { return }
                if self.source == nil { self.attach() }
                if self.source == nil { self.lookAgain() }
                self.onChange()
            }
        }
        source = new
        new.resume()
    }

    private func detach() {
        source?.cancel()
        source = nil
    }

    /// Nothing is at the path; wait for a folder to appear there.
    private func lookAgain() {
        schedule(after: 1) { [weak self] in
            guard let self else { return }
            self.attach()
            if self.source == nil { self.lookAgain() } else { self.onChange() }
        }
    }

    private func schedule(after delay: TimeInterval, _ action: @escaping () -> Void) {
        let work = DispatchWorkItem { [weak self] in
            self?.pending = nil
            action()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
