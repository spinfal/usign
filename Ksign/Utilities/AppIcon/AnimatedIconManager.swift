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
	static let frameCount = 96
	static let framesPerSecond: Double = 24
	/// Stops on its own after this long so it cannot drain the battery all day
	static let maxDuration: TimeInterval = 5 * 60

	static var isEnabled: Bool {
		UserDefaults.standard.bool(forKey: enabledKey)
	}

	/// OS version saved when icon changes turned out to need the user's OK
	static let blockedOSVersionKey = "usign.animatedAppIcon.blockedOSVersion"
	/// A frame change slower than this is waiting on the system icon alert.
	/// Kept well above a slow write by a busy lsd but below a human tap on the alert.
	static let frameTimeout: CFTimeInterval = 3.0

	static var isSupported: Bool {
		// From iOS 26.1 lsd shows an alert for every icon change, even through LaunchServices
		let alertsOnEveryChange = ProcessInfo.processInfo.isOperatingSystemAtLeast(
			OperatingSystemVersion(majorVersion: 26, minorVersion: 1, patchVersion: 0)
		)
		guard !alertsOnEveryChange, USAlternateIconIsSupported() else { return false }
		return UserDefaults.standard.string(forKey: blockedOSVersionKey) != ProcessInfo.processInfo.operatingSystemVersionString
	}

	private var _timer: Timer?
	private var _startTime: CFTimeInterval = 0
	private var _lastFrame = -1
	private var _isSetting = false
	private var _requestStart: CFTimeInterval = 0
	private var _requestID = 0
	// Only frame changes are timed, since a slow reset is not an alert
	private var _inFlightIsFrame = false
	private var _overdueTicks = 0
	// Set when the app may be suspended with a change in flight, so a late answer proves nothing
	private var _requestOutlivedBackgroundTime = false
	private var _lastAppliedName: String?
	private var _resetWhenIdle = false
	private var _didBackOff = false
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
		_lastAppliedName = UIApplication.shared.alternateIconName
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
		guard Self.isEnabled, Self.isSupported, !_didBackOff, _isOnPrimaryIcon else { return }
		_start()
	}

	@objc private func _willEnterForeground() {
		guard _timer != nil else { return }
		_stop()
		// A change pending this long is waiting on the system alert
		if _isSetting, _inFlightIsFrame, !_requestOutlivedBackgroundTime, CACurrentMediaTime() - _requestStart > Self.frameTimeout {
			_backOff()
			return
		}
		_resetToPrimary()
	}

	private var _isOnPrimaryIcon: Bool {
		let name = UIApplication.shared.alternateIconName
		return name == nil || name!.hasPrefix("usign_anim_")
	}

	private func _resetIfStuckOnFrame() {
		// Without silent changes this reset would show the system alert
		guard Self.isSupported else { return }
		if UIApplication.shared.alternateIconName?.hasPrefix("usign_anim_") == true {
			_resetToPrimary()
		}
	}

	// MARK: Animation

	private func _start() {
		_stop()
		_resetWhenIdle = false
		// A change cut off by suspension may never be answered, so do not wait on it
		if _isSetting, _requestOutlivedBackgroundTime {
			_isSetting = false
		}
		_backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
			self?._backgroundTimeExpired()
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
		guard !_didBackOff else { return }
		let now = CACurrentMediaTime()
		// One change at a time so LaunchServices is never flooded
		if _isSetting {
			// Two overdue ticks in a row, so a briefly busy main queue can deliver the answer first
			if _inFlightIsFrame, now - _requestStart > Self.frameTimeout {
				_overdueTicks += 1
				if _overdueTicks >= 2 {
					_backOff()
				}
			}
			return
		}
		let elapsed = now - _startTime
		if elapsed > Self.maxDuration {
			_stop()
			_resetToPrimary()
			return
		}
		// Frame from elapsed time, so a late timer skips frames instead of slowing down
		let frame = Int(elapsed * Self.framesPerSecond) % Self.frameCount
		guard frame != _lastFrame else { return }
		_lastFrame = frame
		let name = String(format: "usign_anim_%02d", frame)
		guard name != _lastAppliedName else { return }
		_apply(name)
	}

	private func _resetToPrimary() {
		// Wait for the change in flight instead of sending a second one
		if _isSetting {
			// A reset already in flight needs no second one
			if _inFlightIsFrame {
				_resetWhenIdle = true
			}
			return
		}
		_apply(nil)
	}

	private func _apply(_ name: String?) {
		guard !_didBackOff, !_isSetting else { return }
		_isSetting = true
		_requestID += 1
		_overdueTicks = 0
		_requestOutlivedBackgroundTime = false
		let id = _requestID
		let start = CACurrentMediaTime()
		_requestStart = start
		_inFlightIsFrame = (name != nil)
		USSetAlternateIconSilently(name) { [weak self] success, error in
			// Timed here because the main queue can be busy, for example at launch
			let duration = CACurrentMediaTime() - start
			DispatchQueue.main.async {
				self?._didFinish(id: id, name: name, duration: duration, success: success, error: error)
			}
		}
	}

	private func _didFinish(id: Int, name: String?, duration: CFTimeInterval, success: Bool, error: Error?) {
		guard !_didBackOff else { return }
		// EAGAIN means an earlier change is still waiting on the system alert
		if let error = error as NSError?, error.domain == NSPOSIXErrorDomain, error.code == 35 {
			_backOff()
			return
		}
		// Answer to a request given up after a suspension
		guard id == _requestID else { return }
		// A slow frame means iOS showed its alert and waited for the user
		if name != nil, !_requestOutlivedBackgroundTime, duration > Self.frameTimeout {
			_backOff()
			return
		}
		_isSetting = false
		if success {
			_lastAppliedName = name
		}
		if _resetWhenIdle {
			_resetWhenIdle = false
			_apply(nil)
		}
	}

	/// This iOS asks the user before each change, so stop for good on this OS version.
	/// The icon is not reset here because that would show one more alert.
	private func _backOff() {
		guard !_didBackOff else { return }
		_didBackOff = true
		_resetWhenIdle = false
		_stop()
		let defaults = UserDefaults.standard
		// Saved before the toggle flips so the settings screen already reads it as unsupported
		defaults.set(ProcessInfo.processInfo.operatingSystemVersionString, forKey: Self.blockedOSVersionKey)
		defaults.set(false, forKey: Self.enabledKey)
		print("Animated icon stopped because iOS asks before every icon change")
	}

	private func _backgroundTimeExpired() {
		// The app can be suspended now, and suspended time would make the answer look slow
		if _isSetting {
			_requestOutlivedBackgroundTime = true
		}
		_stop()
	}

	private func _stop() {
		_timer?.invalidate()
		_timer = nil
		// _isSetting stays as is so nothing is sent while a change is still in flight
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
