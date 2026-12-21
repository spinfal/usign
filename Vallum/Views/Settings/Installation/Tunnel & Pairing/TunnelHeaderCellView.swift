//
//  TunnelHeaderView.swift
//  Feather
//
//  Created by samara on 29.04.2025.
//

import SwiftUI

struct TunnelHeaderView: View {
	@State var lastHeartbeatTime = Date()
	
	var body: some View {
		HStack {
			Text(.localized("Status"))
			Spacer()
			TunnelPulseRing(lastHeartbeat: $lastHeartbeatTime)
		}
		.onReceive(NotificationCenter.default.publisher(for: .heartbeat)) { _ in
			lastHeartbeatTime = Date()
		}
	}
}

struct TunnelPulseRing: View {
	@State private var _animationProgress = 0.0
	
	private let _animationDuration = 10.0
	private let _colorStartThreshold = 0.5
	private let _colorTransitionDuration = 9.0
	
	@Binding var lastHeartbeat: Date
	/// True once the dot has reached its end state, so the timeline can stop redrawing
	@State private var _isStale = false

	var body: some View {
		TimelineView(.animation(minimumInterval: nil, paused: _isStale)) { timeline in
			let timeSinceHeartbeat = timeline.date.timeIntervalSince(lastHeartbeat)
			let progress = min(1.0, max(0.0, timeSinceHeartbeat / _animationDuration))
			
			let colorTransitionProgress = min(1.0,
				max(0.0, (timeSinceHeartbeat - _colorStartThreshold) / _colorTransitionDuration)
			)
			
			Circle()
				.fill(Color(
					red: colorTransitionProgress,
					green: 1.0 - (0.7 * colorTransitionProgress),
					blue: 0.0
				))
				.frame(width: 10, height: 10)
				.scaleEffect(1.0 - (0.5 * progress))
				.opacity(1.0 - (0.7 * progress))
				.animation(.easeInOut(duration: 0.3), value: lastHeartbeat)
		}
		.task(id: lastHeartbeat) {
			_isStale = false
			// A little past the duration so the last drawn frame is the fully faded one
			try? await Task.sleep(nanoseconds: UInt64((_animationDuration + 0.2) * 1_000_000_000))
			if !Task.isCancelled {
				_isStale = true
			}
		}
	}
}
