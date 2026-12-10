import AppKit
import Photos
import IslandCore

/// Your photos (spec 2026-12-10): reads Favorites, an album or the whole library in place with PhotoKit and has the
/// next break's photo ready before the break, under a "photo:" key in `BreakArtLibrary`. The break screen only ever
/// takes what is ready, so it never waits on Photos and never asks for access: only Settings calls
/// `requestAccess()`. Fetching, filtering and loading run off the main thread (libraries of tens of thousands); the
/// rotation pref is read and written here, on the main actor.
@MainActor
final class PhotoArtProvider: ObservableObject {
    static let shared = PhotoArtProvider()

    enum Access { case allowed, notAsked, denied }

    /// What Settings says about the source. `ready` means it has landscape photos, whether or not one is prepared
    /// right now (a photo that failed to download leaves the source ready and nothing prepared).
    enum Status: Equatable { case ready, empty(PhotoSource), noAccess, loading }

    /// Read from PhotoKit without asking: `authorizationStatus` never prompts.
    @Published private(set) var access: Access
    @Published private(set) var status: Status

    /// The prepared "photo:<id>" key, and the source it came from ("favorites", "album:<id>", "library").
    private var prepared: (key: String, source: String)?
    /// The source a load is running for, if one is.
    private var loading: String?
    /// Bumped by each load: a newer one supersedes an older one still running.
    private var generation = 0
    private var request: PhotoImageRequest?
    private var activeObserver: NSObjectProtocol?

    private init() {
        let access = Self.access(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        self.access = access
        status = access == .allowed ? .loading : .noAccess
        // Back from System Settings (Privacy & Security), access may have changed.
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let was = self.access
                self.refreshAccess()
                if self.access != was, Self.backgroundIsPhotos { self.prepare() }
            }
        }
    }

    static var backgroundIsPhotos: Bool {
        BreakBackground(rawValue: Prefs.string(.breaksBackground)) == .photos
    }

    func refreshAccess() {
        let current = Self.access(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        if current != access { access = current }
        if current != .allowed {
            dropPrepared()
            if status != .noAccess { status = .noAccess }
        }
    }

    /// Brings up the macOS Photos prompt. Settings only, when Your photos is chosen.
    func requestAccess() async -> Access {
        let answer = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        access = Self.access(answer)
        if access == .allowed { prepare() } else { refreshAccess() }
        return access
    }

    /// The user albums, by title, for the Settings album picker. Empty without access.
    func albums() async -> [(id: String, title: String)] {
        refreshAccess()
        guard access == .allowed else { return [] }
        let found = await Task.detached(priority: .userInitiated) { PhotoLibraryReader.albums() }.value
        return found.map { (id: $0.id, title: $0.title) }
    }

    /// Loads the next photo of the current source in the background. Does nothing without access, while a load for
    /// the same source runs, or when a photo of that source is already prepared.
    func prepare() {
        refreshAccess()
        guard access == .allowed else { return }
        let source = PhotoSource(rawValue: Prefs.string(.breaksPhotosSource)) ?? .prefDefault
        let album = Prefs.string(.breaksPhotosAlbum)
        let sourceKey = Self.sourceKey(source, album: album)
        if let prepared, prepared.source == sourceKey, BreakArtLibrary.image(prepared.key) != nil {
            if status != .ready { status = .ready }
            return
        }
        if loading == sourceKey { return }
        prepared = nil
        request?.cancel()
        let request = PhotoImageRequest()
        self.request = request
        generation += 1
        let generation = self.generation
        loading = sourceKey
        status = .loading
        let rotation = PhotoRotation(stored: Prefs.string(.breaksPhotosRotation))
        let size = Self.largestScreenPixels()
        Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                await PhotoLibraryReader.next(source: source, album: album, sourceKey: sourceKey, rotation: rotation,
                                              size: size, request: request)
            }.value
            self?.finish(result, generation: generation, source: source, sourceKey: sourceKey)
        }
    }

    /// The prepared key, cleared on return, so a photo is shown once. Nil when none is ready: that break shows a
    /// landscape.
    func take() -> String? {
        guard let prepared else { return nil }
        self.prepared = nil
        return prepared.key
    }

    /// The prepared key without taking it (the Settings preview).
    func peekKey() -> String? {
        prepared?.key
    }

    private func finish(_ result: PhotoLibraryReader.Result, generation: Int, source: PhotoSource, sourceKey: String) {
        guard generation == self.generation else { return }
        loading = nil
        request = nil
        switch result {
        case .empty:
            status = .empty(source)
        case .failed(let rotation):
            // Slow or failed download: nothing prepared, that break shows a landscape. The rotation moves on, so a
            // photo that will not load is not tried again first.
            save(rotation)
            status = .ready
        case .loaded(let identifier, let rotation, let image, let blurred):
            save(rotation)
            let key = PhotoArt.key(localIdentifier: identifier)
            BreakArtLibrary.store(Self.nsImage(image), key: key, blurred: blurred.map(Self.nsImage))
            prepared = (key, sourceKey)
            status = .ready
        }
    }

    /// Writes only a change: every write wakes each feature's sync.
    private func save(_ rotation: String) {
        if Prefs.string(.breaksPhotosRotation) != rotation { Prefs.set(rotation, .breaksPhotosRotation) }
    }

    private func dropPrepared() {
        prepared = nil
        loading = nil
        request?.cancel()
        request = nil
        generation += 1
    }

    static func sourceKey(_ source: PhotoSource, album: String) -> String {
        source == .album ? "album:\(album)" : source.rawValue
    }

    private static func access(_ status: PHAuthorizationStatus) -> Access {
        switch status {
        case .authorized, .limited: return .allowed
        case .notDetermined: return .notAsked
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    /// The largest screen in pixels: the photo is loaded to fill it.
    private static func largestScreenPixels() -> CGSize {
        let sizes = NSScreen.screens.map {
            CGSize(width: $0.frame.width * $0.backingScaleFactor, height: $0.frame.height * $0.backingScaleFactor)
        }
        return sizes.max { $0.width * $0.height < $1.width * $1.height } ?? CGSize(width: 2880, height: 1800)
    }

    private static func nsImage(_ image: CGImage) -> NSImage {
        NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}

/// The PhotoKit work, off the main thread.
enum PhotoLibraryReader {
    enum Result: Sendable {
        case empty
        case failed(rotation: String)
        case loaded(identifier: String, rotation: String, image: CGImage, blurred: CGImage?)
    }

    struct Album: Sendable {
        let id: String
        let title: String
    }

    /// Picks the next candidate with the rotation and loads it at `size` pixels.
    static func next(source: PhotoSource, album: String, sourceKey: String, rotation: PhotoRotation, size: CGSize,
                     request: PhotoImageRequest) async -> Result {
        guard let assets = fetch(source: source, album: album) else { return .empty }
        let candidates = landscapes(in: assets)
        var rotation = rotation
        var generator = SystemRandomNumberGenerator()
        guard let index = rotation.next(count: candidates.count, source: sourceKey, using: &generator) else {
            return .empty
        }
        let identifier = assets.object(at: candidates[index]).localIdentifier
        guard let image = await loadImage(identifier, size: size, request: request) else {
            return .failed(rotation: rotation.stored)
        }
        return .loaded(identifier: identifier, rotation: rotation.stored, image: image,
                       blurred: BreakArtLibrary.makeBlurred(image))
    }

    /// Images of the source, oldest first, hidden excluded. Nil for a missing album or Favorites.
    static func fetch(source: PhotoSource, album: String) -> PHFetchResult<PHAsset>? {
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        switch source {
        case .favorites:
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            guard let favorites = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumFavorites,
                                                                          options: nil).firstObject else { return nil }
            return PHAsset.fetchAssets(in: favorites, options: options)
        case .album:
            // A deleted album (or none chosen yet) has no candidates.
            guard !album.isEmpty,
                  let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [album], options: nil).firstObject
            else { return nil }
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            return PHAsset.fetchAssets(in: collection, options: options)
        case .library:
            return PHAsset.fetchAssets(with: .image, options: options)
        }
    }

    /// Indices into `assets` of the landscape-shaped images that are not screenshots. By enumeration: PhotoKit
    /// predicates cannot compare width with height, and an unsupported predicate throws.
    static func landscapes(in assets: PHFetchResult<PHAsset>) -> [Int] {
        var candidates: [Int] = []
        assets.enumerateObjects { asset, index, _ in
            if asset.mediaType == .image, asset.pixelWidth > asset.pixelHeight,
               !asset.mediaSubtypes.contains(.photoScreenshot) {
                candidates.append(index)
            }
        }
        return candidates
    }

    /// The photo at `size` pixels, filling it: high quality, downloaded from iCloud if needed. Nil on failure or
    /// cancellation.
    static func loadImage(_ identifier: String, size: CGSize, request: PhotoImageRequest) async -> CGImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        options.isSynchronous = false
        return await withCheckedContinuation { (continuation: CheckedContinuation<CGImage?, Never>) in
            let started = request.start {
                PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFill,
                                                      options: options) { image, info in
                    // High quality delivers once; a degraded first result would be followed by the real one.
                    if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                    continuation.resume(returning: image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
                }
            }
            if !started { continuation.resume(returning: nil) }
        }
    }

    static func albums() -> [Album] {
        var albums: [Album] = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            .enumerateObjects { collection, _, _ in
                if let title = collection.localizedTitle, !title.isEmpty {
                    albums.append(Album(id: collection.localIdentifier, title: title))
                }
            }
        return albums.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

/// One image request, cancellable from the main actor while PhotoKit runs it elsewhere.
final class PhotoImageRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var id: PHImageRequestID?
    private var cancelled = false

    /// Starts the request unless it was cancelled first.
    func start(_ make: () -> PHImageRequestID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled else { return false }
        id = make()
        return true
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let id = self.id
        lock.unlock()
        if let id { PHImageManager.default().cancelImageRequest(id) }
    }
}
