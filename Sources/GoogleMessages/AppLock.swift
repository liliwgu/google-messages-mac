import AppKit
import LocalAuthentication

/// Locks the app behind Touch ID (or your Mac password).
///
/// When locked, the conversations and the To-Do list are hidden behind a lock
/// screen; messages keep arriving in the background. The app locks when it
/// opens, when your Mac sleeps or locks its screen, and after it's been left
/// alone for the chosen time. Turning the lock off asks for Touch ID too, so
/// someone at an unlocked Mac can't switch it off.
final class AppLock: NSObject {
    static let shared = AppLock()
    static let didChange = Notification.Name("AppLockDidChange")

    private static let enabledKey = "appLockEnabled"
    private static let minutesKey = "appLockMinutes"
    /// Choices for Lock After. -1 means only when the app opens (the default);
    /// 0 means also when the Mac sleeps or locks; others add an idle time in minutes.
    static let onlyAtLaunch = -1
    static let minuteChoices = [onlyAtLaunch, 0, 1, 5, 15, 60]

    var isEnabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }

    var minutes: Int {
        get { UserDefaults.standard.object(forKey: Self.minutesKey) as? Int ?? Self.onlyAtLaunch }
        set { UserDefaults.standard.set(newValue, forKey: Self.minutesKey) }
    }

    private(set) var isLocked = false
    private var inactiveSince: Date?
    private var timer: Timer?
    private var authenticating = false
    private var lastPromptEnded = Date.distantPast

    func start() {
        if isEnabled { lock() }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self, selector: #selector(systemHidden(_:)), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(systemHidden(_:)), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appResigned(_:)),
                                               name: NSApplication.didResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appActivated(_:)),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.checkIdle() }
    }

    @objc private func systemHidden(_ note: Notification) {
        guard minutes != Self.onlyAtLaunch else { return }
        lock()
    }
    @objc private func appResigned(_ note: Notification) { inactiveSince = Date() }
    @objc private func appActivated(_ note: Notification) {
        checkIdle()
        inactiveSince = nil
    }

    /// Locks when the app has been in the background, or the Mac untouched,
    /// for longer than the chosen time.
    private func checkIdle() {
        guard isEnabled, !isLocked, minutes > 0 else { return }
        let limit = TimeInterval(minutes * 60)
        let away = inactiveSince.map { Date().timeIntervalSince($0) } ?? 0
        let anyInput = CGEventType(rawValue: ~0) ?? .mouseMoved
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        if away >= limit || idle >= limit { lock() }
    }

    func lock() {
        guard isEnabled, !isLocked else { return }
        isLocked = true
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    func unlock(completion: ((Bool) -> Void)? = nil) {
        guard isLocked else { completion?(true); return }
        authenticate(reason: "unlock your messages") { [weak self] ok in
            guard let self else { return }
            if ok {
                self.isLocked = false
                self.inactiveSince = nil
                NotificationCenter.default.post(name: Self.didChange, object: self)
            }
            completion?(ok)
        }
    }

    /// Asks for Touch ID when you come back to a locked app, but not again
    /// straight after you cancelled (closing the prompt re-activates the app).
    func unlockOnReturn() {
        guard isLocked, Date().timeIntervalSince(lastPromptEnded) > 3 else { return }
        unlock()
    }

    /// Turning the lock on needs nothing; turning it off needs Touch ID.
    func setEnabled(_ on: Bool) {
        if on {
            UserDefaults.standard.set(true, forKey: Self.enabledKey)
            NotificationCenter.default.post(name: Self.didChange, object: self)
            return
        }
        authenticate(reason: "turn off the app lock") { ok in
            guard ok else { return }
            UserDefaults.standard.set(false, forKey: Self.enabledKey)
            self.isLocked = false
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }

    /// Touch ID, or the Mac password when there's no Touch ID or it fails.
    private func authenticate(reason: String, completion: @escaping (Bool) -> Void) {
        guard !authenticating else { return }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // A Mac with no login password has nothing to check against; don't lock you out.
            completion((error as? LAError)?.code == .passcodeNotSet)
            return
        }
        authenticating = true
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async {
                self.authenticating = false
                self.lastPromptEnded = Date()
                completion(ok)
            }
        }
    }
}

/// The lock screen drawn over the main window. Fully opaque, so nothing of
/// the conversations shows through.
final class LockView: NSView {
    var onUnlock: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true

        let image = NSImageView()
        image.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Locked")
        image.symbolConfiguration = .init(pointSize: 44, weight: .regular)
        image.contentTintColor = .secondaryLabelColor

        let title = NSTextField(labelWithString: "Messages is locked")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        let detail = NSTextField(labelWithString: "Unlock with Touch ID or your Mac password.")
        detail.textColor = .secondaryLabelColor

        let button = NSButton(title: "Unlock", target: self, action: #selector(unlockPressed(_:)))
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.keyEquivalent = "\r"

        let stack = NSStackView(views: [image, title, detail, button])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.setCustomSpacing(18, after: detail)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
    override var acceptsFirstResponder: Bool { true }
    // Swallow clicks and scrolling so nothing reaches the page underneath.
    override func mouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    @objc private func unlockPressed(_ sender: Any?) { onUnlock?() }
}
