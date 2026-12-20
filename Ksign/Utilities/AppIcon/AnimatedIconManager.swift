//
//  AnimatedIconManager.swift
//  usign
//
//  Plays the uSign icon animation on the home screen while uSign is in the
//  background: the u stretches into a stroke, flies like a bird, and settles
//  back into a u. Off by default. Frames are the usign_anim_NN alternate icons.
//

import UIKit
import AVFoundation

final class AnimatedIconManager: NSObject {
	static let shared = AnimatedIconManager()

	static let enabledKey = "usign.animatedAppIcon"
	static let frameCount = 72
	static let framesPerSecond: Double = 24
	/// Stops on its own after this long so it cannot drain the battery all day
	static let maxDuration: TimeInterval = 5 * 60

	static var isEnabled: Bool {
		UserDefaults.standard.bool(forKey: enabledKey)
	}

	static var isSupported: Bool {
		USAlternateIconIsSupported()
	}

	private var _timer: Timer?
	private var _startTime: CFTimeInterval = 0
	private var _lastFrame = -1
	private var _isSetting = false
	private var _backgroundTask: UIBackgroundTaskIdentifier = .invalid
	// Own silent audio so installs starting or stopping theirs cannot cut this off
	private let _engine = AVAudioEngine()
	private var _engineReady = false

	private override init() {}

	/// Call once at launch
	func install() {
		let center = NotificationCenter.default
		center.addObserver(self, selector: #selector(_didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
		center.addObserver(self, selector: #selector(_willEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
		// A previous run may have been killed mid animation
		_resetIfStuckOnFrame()
	}

	/// Called when the toggle is turned off
	func disable() {
		_stop()
		_resetIfStuckOnFrame()
	}

	// MARK: Lifecycle

	@objc private func _didEnterBackground() {
		// Only animate the uSign icon, not a Ksign or Kana icon the user picked
		guard Self.isEnabled, Self.isSupported, _isOnPrimaryIcon else { return }
		_start()
	}

	@objc private func _willEnterForeground() {
		guard _timer != nil else { return }
		_stop()
		USSetAlternateIconSilently(nil, nil)
	}

	private var _isOnPrimaryIcon: Bool {
		let name = UIApplication.shared.alternateIconName
		return name == nil || name!.hasPrefix("usign_anim_")
	}

	private func _resetIfStuckOnFrame() {
		if UIApplication.shared.alternateIconName?.hasPrefix("usign_anim_") == true {
			USSetAlternateIconSilently(nil, nil)
		}
	}

	// MARK: Animation

	private func _start() {
		_stop()
		_backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
			self?._stop()
		}
		_startSilentAudio()
		_startTime = CACurrentMediaTime()
		_lastFrame = -1
		let timer = Timer(timeInterval: 1.0 / Self.framesPerSecond, repeats: true) { [weak self] _ in
			self?._tick()
		}
		RunLoop.main.add(timer, forMode: .common)
		_timer = timer
	}

	private func _tick() {
		let elapsed = CACurrentMediaTime() - _startTime
		if elapsed > Self.maxDuration {
			_stop()
			USSetAlternateIconSilently(nil, nil)
			return
		}
		// Frame from elapsed time, so a late timer skips frames instead of slowing down
		let frame = Int(elapsed * Self.framesPerSecond) % Self.frameCount
		// One change at a time so LaunchServices is never flooded
		guard frame != _lastFrame, !_isSetting else { return }
		_lastFrame = frame
		_isSetting = true
		USSetAlternateIconSilently(String(format: "usign_anim_%02d", frame)) { [weak self] _, _ in
			DispatchQueue.main.async { self?._isSetting = false }
		}
	}

	private func _stop() {
		_timer?.invalidate()
		_timer = nil
		_isSetting = false
		_stopSilentAudio()
		if _backgroundTask != .invalid {
			UIApplication.shared.endBackgroundTask(_backgroundTask)
			_backgroundTask = .invalid
		}
	}

	// MARK: Keep alive

	private func _startSilentAudio() {
		do {
			try AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
			try AVAudioSession.sharedInstance().setActive(true)
			if !_engineReady {
				let silence = AVAudioSourceNode { _, _, _, audioBufferList -> OSStatus in
					for buffer in UnsafeMutableAudioBufferListPointer(audioBufferList) {
						memset(buffer.mData, 0, Int(buffer.mDataByteSize))
					}
					return noErr
				}
				_engine.attach(silence)
				_engine.connect(silence, to: _engine.mainMixerNode, format: nil)
				_engineReady = true
			}
			try _engine.start()
		} catch {
			print("Animated icon could not keep uSign awake: \(error)")
		}
	}

	private func _stopSilentAudio() {
		// The session is left active because an install may be using it
		_engine.stop()
	}
}
