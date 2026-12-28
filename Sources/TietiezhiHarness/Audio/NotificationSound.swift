import AVFoundation
import Foundation

/// Built-in notification sound theme for Tietiezhi Harness.
public enum NotificationSoundTheme: String, CaseIterable, Identifiable, Sendable {
    case moonGlow = "moonglow"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .moonGlow:
            return "月光水母"
        }
    }

    public var subtitle: String {
        switch self {
        case .moonGlow:
            return "Moon Glow · 生物荧光漂浮"
        }
    }
}

/// Distinct notification sound events triggered during AI agent workflows.
public enum NotificationSoundEvent: String, CaseIterable, Identifiable, Sendable {
    case completed
    case needsInput
    case error

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .completed:
            return "任务完成"
        case .needsInput:
            return "等待确认"
        case .error:
            return "执行失败"
        }
    }

    public var fileName: String {
        switch self {
        case .completed:
            return "moonglow-completed"
        case .needsInput:
            return "moonglow-input"
        case .error:
            return "moonglow-error"
        }
    }

    public var cafFileName: String {
        "\(fileName).caf"
    }

    /// Resolves the bundled `.caf` resource safely in both `.app` bundles (`Bundle.main`)
    /// and SwiftPM execution/testing environments (`Bundle.module`).
    public var soundURL: URL? {
        if let url = Bundle.main.url(forResource: fileName, withExtension: "caf", subdirectory: "Sounds") {
            return url
        }
        if let url = Bundle.main.url(forResource: fileName, withExtension: "caf") {
            return url
        }
        return Bundle.module.url(forResource: fileName, withExtension: "caf", subdirectory: "Sounds")
    }
}

/// Main-actor notification sound player backed by `AVAudioPlayer`.
@MainActor
public final class NotificationSoundPlayer {
    public static let shared = NotificationSoundPlayer()

    private static let mutedKey = "tietiezhi.sound.muted"
    private static let volumeKey = "tietiezhi.sound.volume"
    private static let defaultVolume: Float = 0.8

    private let defaults: UserDefaults
    private var activePlayers: [AVAudioPlayer] = []

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var theme: NotificationSoundTheme {
        .moonGlow
    }

    public var isMuted: Bool {
        get { defaults.bool(forKey: Self.mutedKey) }
        set { defaults.set(newValue, forKey: Self.mutedKey) }
    }

    public var volume: Float {
        get {
            guard defaults.object(forKey: Self.volumeKey) != nil else {
                return Self.defaultVolume
            }
            return min(max(defaults.float(forKey: Self.volumeKey), 0.0), 1.0)
        }
        set {
            defaults.set(min(max(newValue, 0.0), 1.0), forKey: Self.volumeKey)
        }
    }

    public func play(_ event: NotificationSoundEvent) {
        guard !isMuted else { return }
        let clampedVolume = min(max(volume, 0.0), 1.0)
        guard clampedVolume > 0.001, let url = event.soundURL else { return }

        activePlayers.removeAll { !$0.isPlaying }

        guard let player = try? AVAudioPlayer(contentsOf: url) else { return }
        player.volume = clampedVolume
        player.prepareToPlay()
        guard player.play() else { return }

        activePlayers.append(player)
        let cleanupDelay = max(player.duration + 0.25, 0.5)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(cleanupDelay))
            self?.activePlayers.removeAll { !$0.isPlaying }
        }
    }

    public func stopAll() {
        for player in activePlayers {
            player.stop()
        }
        activePlayers.removeAll()
    }
}
