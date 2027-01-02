import LocalAuthentication
import NorthKit
import Observation
import SwiftUI

/// The lock on kept progress photos. It is on until the person turns it off,
/// opens with Face ID, Touch ID or the passcode, and closes itself when the
/// app goes to the background. An iPhone without a passcode has nothing to ask
/// for, so there it cannot be used and the screen says so.
///
/// It guards what this app shows on this iPhone. It is not encryption, and
/// the words on screen do not claim it is.
@MainActor
@Observable
final class ProgressPhotoLock {
    private static let key = "progressPhotoLockOff"

    private(set) var isOn: Bool
    private(set) var isOpen = false
    private(set) var problem: String?
    /// False on an iPhone without a passcode.
    private(set) var isAvailable: Bool

    private let defaults: UserDefaults
    private let authenticate: (String) async throws -> Bool
    private let hasPasscode: @MainActor () -> Bool

    init(
        defaults: UserDefaults = .standard,
        hasPasscode: @escaping @MainActor () -> Bool = ProgressPhotoLock.deviceHasPasscode,
        authenticate: @escaping (String) async throws -> Bool = ProgressPhotoLock.askDevice
    ) {
        self.defaults = defaults
        self.hasPasscode = hasPasscode
        self.authenticate = authenticate
        isOn = !defaults.bool(forKey: Self.key)
        isAvailable = hasPasscode()
        // Not the scene phase: a view behind another tab may not be told.
        NotificationCenter.default.addObserver(
            self, selector: #selector(close), name: UIApplication.didEnterBackgroundNotification, object: nil
        )
    }

    /// Kept photos ask for proof before they are shown.
    var isGuarding: Bool { isOn && isAvailable }
    /// Photos may be loaded and shown.
    var showsPhotos: Bool { !isGuarding || isOpen }

    func open() async {
        guard !showsPhotos else { return }
        isOpen = await passes(String(localized: "Show your progress photos."))
    }

    @objc func close() {
        isOpen = false
        problem = nil
        isAvailable = hasPasscode()
    }

    /// Turning the lock off takes the same proof as opening it.
    func set(on: Bool) async {
        guard on != isOn else { return }
        if !on {
            guard await passes(String(localized: "Turn off the photo lock.")) else { return }
        }
        isOn = on
        isOpen = false
        defaults.set(!on, forKey: Self.key)
    }

    private func passes(_ reason: String) async -> Bool {
        problem = nil
        do {
            return try await authenticate(reason)
        } catch let error as LAError where [.userCancel, .appCancel, .systemCancel].contains(error.code) {
            return false
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    private static func deviceHasPasscode() -> Bool {
        var error: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) { return true }
        return error?.code != LAError.passcodeNotSet.rawValue
    }

    private static func askDevice(_ reason: String) async throws -> Bool {
        try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
    }
}

extension View {
    /// New links for kept photos when they are about to be looked at again:
    /// back in the app, or the lock just opened.
    func keepsPhotoLinksFresh(_ store: ProgressCheckStore, _ lock: ProgressPhotoLock) -> some View {
        modifier(FreshPhotoLinks(store: store, lock: lock))
    }
}

private struct FreshPhotoLinks: ViewModifier {
    let store: ProgressCheckStore
    let lock: ProgressPhotoLock
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await store.refreshLinks() } }
            }
            .onChange(of: lock.showsPhotos) { _, shows in
                if shows { Task { await store.refreshLinks() } }
            }
    }
}

/// A kept photo from its signed link. It is loaded only while the lock is
/// open, never written to the disk cache, and covered whenever the app is not
/// in front, which is when the app switcher takes its picture.
struct PrivateProgressPhoto: View {
    let url: String
    let lock: ProgressPhotoLock
    @Environment(\.scenePhase) private var scenePhase
    @State private var image: UIImage?

    /// Body photos stay out of the shared URL cache, which writes to disk.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    var body: some View {
        Rectangle()
            .fill(NorthColor.surface)
            .overlay {
                if !lock.showsPhotos {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary)
                } else if scenePhase == .active, let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipShape(.rect(cornerRadius: NorthRadius.small))
            .task(id: lock.showsPhotos ? url : nil) { await load() }
    }

    private func load() async {
        guard lock.showsPhotos else {
            image = nil
            return
        }
        guard let address = URL(string: url),
              let (data, _) = try? await Self.session.data(from: address) else { return }
        image = UIImage(data: data)
    }
}
