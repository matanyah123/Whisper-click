//
//  OverlayWindow.swift
//  leanring-buddy
//
//  System-wide transparent overlay window for Clicky's voice feedback UI.
//

import AppKit
import SwiftUI

class OverlayWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        level = .screenSaver
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        hasShadow = false
        hidesOnDeactivate = false
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct VoiceFeedbackOverlayView: View {
    let screenFrame: CGRect
    @ObservedObject var companionManager: CompanionManager

    @State private var feedbackPosition: CGPoint
    @State private var isMouseOnThisScreen: Bool
    @State private var timer: Timer?
    @State private var feedbackOpacity: Double = 0

    init(screenFrame: CGRect, companionManager: CompanionManager) {
        self.screenFrame = screenFrame
        self.companionManager = companionManager

        let mouseLocation = NSEvent.mouseLocation
        let localX = mouseLocation.x - screenFrame.origin.x
        let localY = screenFrame.height - (mouseLocation.y - screenFrame.origin.y)
        _feedbackPosition = State(initialValue: CGPoint(x: localX + 35, y: localY + 25))
        _isMouseOnThisScreen = State(initialValue: screenFrame.contains(mouseLocation))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.001)

            VoiceFeedbackWaveformView(audioPowerLevel: companionManager.currentAudioPowerLevel)
                .opacity(isMouseOnThisScreen && companionManager.voiceState == .listening ? feedbackOpacity : 0)
                .position(feedbackPosition)
                .animation(.spring(response: 0.2, dampingFraction: 0.6, blendDuration: 0), value: feedbackPosition)
                .animation(.easeIn(duration: 0.15), value: companionManager.voiceState)

            VoiceFeedbackSpinnerView()
                .opacity(isMouseOnThisScreen && shouldShowSpinner ? feedbackOpacity : 0)
                .position(feedbackPosition)
                .animation(.spring(response: 0.2, dampingFraction: 0.6, blendDuration: 0), value: feedbackPosition)
                .animation(.easeIn(duration: 0.15), value: companionManager.voiceState)

            VoiceFeedbackCompletionMarkView(isSuccess: companionManager.voiceState == .copiedToClipboard)
                .opacity(isMouseOnThisScreen && shouldShowCompletionMark ? feedbackOpacity : 0)
                .position(feedbackPosition)
                .animation(.spring(response: 0.2, dampingFraction: 0.6, blendDuration: 0), value: feedbackPosition)
                .animation(.easeIn(duration: 0.15), value: companionManager.voiceState)

            if let languageSwitchFeedbackText = companionManager.languageSwitchFeedbackText {
                VoiceFeedbackLanguageSwitchView(languageName: languageSwitchFeedbackText)
                    .opacity(isMouseOnThisScreen ? feedbackOpacity : 0)
                    .position(feedbackPosition)
                    .animation(.spring(response: 0.2, dampingFraction: 0.6, blendDuration: 0), value: feedbackPosition)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(width: screenFrame.width, height: screenFrame.height)
        .ignoresSafeArea()
        .onAppear {
            updateFeedbackPosition()
            startTrackingMouse()

            withAnimation(.easeIn(duration: 0.25)) {
                feedbackOpacity = 1
            }
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
        }
    }

    private func startTrackingMouse() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { _ in
            updateFeedbackPosition()
        }
    }

    private func updateFeedbackPosition() {
        let mouseLocation = NSEvent.mouseLocation
        isMouseOnThisScreen = screenFrame.contains(mouseLocation)

        let swiftUIPosition = convertScreenPointToSwiftUICoordinates(mouseLocation)
        feedbackPosition = CGPoint(x: swiftUIPosition.x + 35, y: swiftUIPosition.y + 25)
    }

    private func convertScreenPointToSwiftUICoordinates(_ screenPoint: CGPoint) -> CGPoint {
        let x = screenPoint.x - screenFrame.origin.x
        let y = (screenFrame.origin.y + screenFrame.height) - screenPoint.y
        return CGPoint(x: x, y: y)
    }

    private var shouldShowSpinner: Bool {
        companionManager.voiceState == .preparingToRecord || companionManager.voiceState == .transcribing
    }

    private var shouldShowCompletionMark: Bool {
        companionManager.voiceState == .copiedToClipboard || companionManager.voiceState == .failed
    }
}

private struct VoiceFeedbackLanguageSwitchView: View {
    let languageName: String

    var body: some View {
        Text(languageName)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundColor(DS.Colors.overlayCursorBlue)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.black.opacity(0.62))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(DS.Colors.overlayCursorBlue.opacity(0.55), lineWidth: 1)
            )
            .shadow(color: DS.Colors.overlayCursorBlue.opacity(0.6), radius: 6, x: 0, y: 0)
    }
}

private struct VoiceFeedbackWaveformView: View {
    let audioPowerLevel: CGFloat

    private let barCount = 5
    private let listeningBarProfile: [CGFloat] = [0.4, 0.7, 1.0, 0.7, 0.4]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 36.0)) { timelineContext in
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<barCount, id: \.self) { barIndex in
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(DS.Colors.overlayCursorBlue)
                        .frame(
                            width: 2,
                            height: barHeight(
                                for: barIndex,
                                timelineDate: timelineContext.date
                            )
                        )
                }
            }
            .shadow(color: DS.Colors.overlayCursorBlue.opacity(0.6), radius: 6, x: 0, y: 0)
            .animation(.linear(duration: 0.08), value: audioPowerLevel)
        }
    }

    private func barHeight(for barIndex: Int, timelineDate: Date) -> CGFloat {
        let animationPhase = CGFloat(timelineDate.timeIntervalSinceReferenceDate * 3.6) + CGFloat(barIndex) * 0.35
        let normalizedAudioPowerLevel = max(audioPowerLevel - 0.008, 0)
        let easedAudioPowerLevel = pow(min(normalizedAudioPowerLevel * 2.85, 1), 0.76)
        let reactiveHeight = easedAudioPowerLevel * 10 * listeningBarProfile[barIndex]
        let idlePulse = (sin(animationPhase) + 1) / 2 * 1.5
        return 3 + reactiveHeight + idlePulse
    }
}

private struct VoiceFeedbackSpinnerView: View {
    @State private var isSpinning = false

    var body: some View {
        Circle()
            .trim(from: 0.15, to: 0.85)
            .stroke(
                AngularGradient(
                    colors: [
                        DS.Colors.overlayCursorBlue.opacity(0.0),
                        DS.Colors.overlayCursorBlue
                    ],
                    center: .center
                ),
                style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
            )
            .frame(width: 14, height: 14)
            .rotationEffect(.degrees(isSpinning ? 360 : 0))
            .shadow(color: DS.Colors.overlayCursorBlue.opacity(0.6), radius: 6, x: 0, y: 0)
            .onAppear {
                withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) {
                    isSpinning = true
                }
            }
    }
}

private struct VoiceFeedbackCompletionMarkView: View {
    let isSuccess: Bool

    @State private var scale: CGFloat = 0.6

    var body: some View {
        Image(systemName: isSuccess ? "checkmark" : "xmark")
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(isSuccess ? DS.Colors.success : DS.Colors.warning)
            .frame(width: 22, height: 22)
            .background(
                Circle()
                    .fill(Color.black.opacity(0.56))
            )
            .overlay(
                Circle()
                    .stroke(
                        isSuccess ? DS.Colors.success.opacity(0.85) : DS.Colors.warning.opacity(0.85),
                        lineWidth: 1.5
                    )
            )
            .shadow(
                color: isSuccess ? DS.Colors.success.opacity(0.65) : DS.Colors.warning.opacity(0.65),
                radius: 7,
                x: 0,
                y: 0
            )
            .scaleEffect(scale)
            .onAppear {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.62)) {
                    scale = 1
                }
            }
    }
}

@MainActor
final class OverlayWindowManager {
    private var overlayWindows: [OverlayWindow] = []

    func showOverlay(onScreens screens: [NSScreen], companionManager: CompanionManager) {
        hideOverlay()

        for screen in screens {
            let window = OverlayWindow(screen: screen)
            let contentView = VoiceFeedbackOverlayView(
                screenFrame: screen.frame,
                companionManager: companionManager
            )
            let hostingView = NSHostingView(rootView: contentView)
            hostingView.frame = screen.frame
            window.contentView = hostingView

            overlayWindows.append(window)
            window.orderFrontRegardless()
        }
    }

    func hideOverlay() {
        for window in overlayWindows {
            window.orderOut(nil)
            window.contentView = nil
        }
        overlayWindows.removeAll()
    }
}
