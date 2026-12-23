import MediaPlayer
#if os(iOS)
import AVFoundation
import UIKit
#elseif os(macOS)
import AppKit
import IOKit.pwr_mgt
#endif

class MediaSessionManager: NSObject {
    private let sendEvent: (Any) -> Void
    private var commandTargets: [Any] = []
    private var durationMs: Int64?
    private var currentArtworkUri: String?
    private var artworkDownloadTask: URLSessionDataTask?

    #if os(macOS)
    /// Power assertion id held while background keep-alive is enabled, to stop
    /// the Mac going to idle system sleep (which would suspend a cast control
    /// socket). 0 == not held.
    private var keepAliveAssertionID: IOPMAssertionID = 0
    #endif

    /// Opt-in background keep-alive. On macOS this prevents idle system sleep
    /// for as long as it is enabled; on iOS there is no equivalent runtime
    /// primitive (background survival depends on the `audio` UIBackgroundMode),
    /// so it is a no-op.
    func setBackgroundKeepAlive(_ enabled: Bool) {
        #if os(macOS)
        if enabled {
            guard keepAliveAssertionID == 0 else { return }
            IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "flutter_media_session background keep-alive" as CFString,
                &keepAliveAssertionID
            )
        } else if keepAliveAssertionID != 0 {
            IOPMAssertionRelease(keepAliveAssertionID)
            keepAliveAssertionID = 0
        }
        #endif
        // iOS: intentionally a no-op (no public wake/Wi-Fi-lock API).
    }

    init(eventSink: @escaping (Any) -> Void) {
        self.sendEvent = eventSink
        super.init()
    }

    deinit {
        deactivate()
    }

    // MARK: - Activate / Deactivate

    func activate() {
        #if os(iOS)
        configureAudioSession()
        #endif

        // Registering twice would duplicate every command target (and the route
        // change observer), so activating an already active session is a no-op.
        guard commandTargets.isEmpty else { return }

        let center = MPRemoteCommandCenter.shared()

        registerCommand(center.playCommand, action: "play")
        registerCommand(center.pauseCommand, action: "pause")
        registerCommand(center.nextTrackCommand, action: "skipToNext")
        registerCommand(center.previousTrackCommand, action: "skipToPrevious")
        registerCommand(center.stopCommand, action: "stop")
        registerCommand(center.skipBackwardCommand, action: "rewind")
        registerCommand(center.skipForwardCommand, action: "fastForward")
        registerCommand(center.changeShuffleModeCommand, action: "shuffle")
        registerCommand(center.changeRepeatModeCommand, action: "repeat")
        registerSeekCommand(center.changePlaybackPositionCommand)

        #if os(iOS)
        registerRouteChangeObserver()
        #endif
    }

    #if os(iOS)
    @discardableResult
    func configureAudioSession() -> Bool {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            return true
        } catch {
            print("FlutterMediaSession: Failed to configure AVAudioSession: \(error)")
            return false
        }
    }
    #endif

    func deactivate() {
        // Always drop the keep-alive assertion when the session is torn down.
        setBackgroundKeepAlive(false)

        // Cancel and clean up artwork download task synchronously to prevent task leak during deinit
        artworkDownloadTask?.cancel()
        artworkDownloadTask = nil
        currentArtworkUri = nil

        let center = MPRemoteCommandCenter.shared()

        for target in commandTargets {
            center.playCommand.removeTarget(target)
            center.pauseCommand.removeTarget(target)
            center.nextTrackCommand.removeTarget(target)
            center.previousTrackCommand.removeTarget(target)
            center.stopCommand.removeTarget(target)
            center.skipBackwardCommand.removeTarget(target)
            center.skipForwardCommand.removeTarget(target)
            center.changeShuffleModeCommand.removeTarget(target)
            center.changeRepeatModeCommand.removeTarget(target)
            center.changePlaybackPositionCommand.removeTarget(target)
        }
        commandTargets.removeAll()

        DispatchQueue.main.async {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }

        #if os(iOS)
        unregisterRouteChangeObserver()
        #endif
    }

    static func applySkipIntervals(forwardSeconds: Int, backwardSeconds: Int) {
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: forwardSeconds)]
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: backwardSeconds)]
    }

    func setSkipIntervals(forwardSeconds: Int, backwardSeconds: Int) {
        Self.applySkipIntervals(forwardSeconds: forwardSeconds, backwardSeconds: backwardSeconds)
    }

    // MARK: - Metadata

    func updateMetadata(title: String?, artist: String?, album: String?, artworkUri: String?, durationMs: Int64?) {
        let artworkUriCopy = artworkUri

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.durationMs = durationMs
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()

            info[MPMediaItemPropertyTitle] = title
            info[MPMediaItemPropertyArtist] = artist
            info[MPMediaItemPropertyAlbumTitle] = album
            info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue

            if let durationMs = durationMs, durationMs > 0 {
                info[MPMediaItemPropertyPlaybackDuration] = Double(durationMs) / 1000.0
            } else {
                info.removeValue(forKey: MPMediaItemPropertyPlaybackDuration)
            }

            MPNowPlayingInfoCenter.default().nowPlayingInfo = info

            self.currentArtworkUri = artworkUriCopy
            if let artworkUri = artworkUriCopy {
                self.loadArtwork(from: artworkUri)
            } else {
                self.artworkDownloadTask?.cancel()
                self.artworkDownloadTask = nil
                
                var currentInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
                currentInfo.removeValue(forKey: MPMediaItemPropertyArtwork)
                MPNowPlayingInfoCenter.default().nowPlayingInfo = currentInfo
            }
        }
    }

    // MARK: - Playback State

    func updatePlaybackState(status: String, positionMs: Int64, speed: Double, repeatMode: Int, shuffleModeEnabled: Bool) {
        #if os(iOS)
        if status == "playing" {
            // Re-assert the audio session: it may be deactivated between
            // activate() and first playback by other plugins or the system.
            do {
                try AVAudioSession.sharedInstance().setActive(true)
            } catch {
                print("FlutterMediaSession: Failed to set AVAudioSession active: \(error)")
            }
        }
        #endif

        DispatchQueue.main.async {
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()

            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(positionMs) / 1000.0
            info[MPNowPlayingInfoPropertyPlaybackRate] = status == "playing" ? speed : 0.0
            info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = speed

            MPNowPlayingInfoCenter.default().nowPlayingInfo = info

            let center = MPRemoteCommandCenter.shared()
            center.changeShuffleModeCommand.currentShuffleType = shuffleModeEnabled ? .items : .off

            let repeatType: MPRepeatType
            switch repeatMode {
            case 1:
                repeatType = .all
            case 2:
                repeatType = .one
            default:
                repeatType = .off
            }
            center.changeRepeatModeCommand.currentRepeatType = repeatType
        }
    }

    // MARK: - Available Actions

    func updateAvailableActions(_ actions: [String]?) {
        let center = MPRemoteCommandCenter.shared()

        if let actions = actions {
            let canPlayPause = actions.contains("play") || actions.contains("pause")
            center.playCommand.isEnabled = canPlayPause
            center.pauseCommand.isEnabled = canPlayPause
            center.nextTrackCommand.isEnabled = actions.contains("skipToNext")
            center.previousTrackCommand.isEnabled = actions.contains("skipToPrevious")
            center.stopCommand.isEnabled = actions.contains("stop")
            center.skipBackwardCommand.isEnabled = actions.contains("rewind")
            center.skipForwardCommand.isEnabled = actions.contains("fastForward")
            center.changeShuffleModeCommand.isEnabled = actions.contains("shuffle")
            center.changeRepeatModeCommand.isEnabled = actions.contains("repeat")
            center.changePlaybackPositionCommand.isEnabled = actions.contains("seekTo")
        } else {
            // nil = enable all
            center.playCommand.isEnabled = true
            center.pauseCommand.isEnabled = true
            center.nextTrackCommand.isEnabled = true
            center.previousTrackCommand.isEnabled = true
            center.stopCommand.isEnabled = true
            center.skipBackwardCommand.isEnabled = true
            center.skipForwardCommand.isEnabled = true
            center.changeShuffleModeCommand.isEnabled = true
            center.changeRepeatModeCommand.isEnabled = true
            center.changePlaybackPositionCommand.isEnabled = true
        }
    }

    // MARK: - Command Registration

    private func registerCommand(_ command: MPRemoteCommand, action: String) {
        command.isEnabled = true
        let target = command.addTarget { [weak self] _ in
            DispatchQueue.main.async {
                self?.sendEvent(action)
            }
            return .success
        }
        commandTargets.append(target)
    }

    private func registerSeekCommand(_ command: MPRemoteCommand) {
        command.isEnabled = true
        let target = command.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let positionMs = Int64(positionEvent.positionTime * 1000)
            DispatchQueue.main.async {
                self?.sendEvent([
                    "action": "seekTo",
                    "args": positionMs
                ])
            }
            return .success
        }
        commandTargets.append(target)
    }

    // MARK: - Artwork

    private func loadArtwork(from uri: String) {
        // Cancel previous download task if any
        artworkDownloadTask?.cancel()
        artworkDownloadTask = nil

        if uri.hasPrefix("http://") || uri.hasPrefix("https://") {
            guard let url = URL(string: uri) else { return }
            let task = URLSession.shared.dataTask(with: url) { [weak self] data, _, error in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    // Check if the URI has changed since we started loading
                    guard self.currentArtworkUri == uri else { return }
                    self.artworkDownloadTask = nil
                    
                    guard let data = data, error == nil else { return }
                    self.setArtworkFromData(data)
                }
            }
            artworkDownloadTask = task
            task.resume()
        } else {
            // Local file path
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let path = uri.hasPrefix("file://") ? String(uri.dropFirst(7)) : uri
                let url = URL(fileURLWithPath: path)
                guard let data = try? Data(contentsOf: url) else { return }
                
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    guard self.currentArtworkUri == uri else { return }
                    self.setArtworkFromData(data)
                }
            }
        }
    }

    private func setArtworkFromData(_ data: Data) {
        #if os(iOS)
        guard let image = UIImage(data: data) else { return }
        let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #elseif os(macOS)
        guard let image = NSImage(data: data) else { return }
        let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #endif

        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
        info[MPMediaItemPropertyArtwork] = artwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Route Change (iOS only)

    #if os(iOS)
    private func registerRouteChangeObserver() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    private func unregisterRouteChangeObserver() {
        NotificationCenter.default.removeObserver(
            self,
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
            return
        }

        if reason == .oldDeviceUnavailable {
            DispatchQueue.main.async { [weak self] in
                self?.sendEvent("pause")
            }
        }
    }
    #endif
}
