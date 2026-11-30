//
//  OnboardingView.swift
//  eva
//
//  First-time setup wizard
//  Design: Johnny Ive meets Dieter Rams - "Less, but better"
//

import SwiftUI
import AVFoundation
import AppKit
import KeyboardShortcuts

// MARK: - Onboarding Steps

enum OnboardingStep: Int, CaseIterable {
    case welcome = 0
    case permissions = 1
    case ready = 2
}

// MARK: - Main Onboarding View

struct OnboardingView: View {
    @ObservedObject private var permissions = PermissionManager.shared
    @Binding var isOnboardingComplete: Bool
    @EvaState private var currentStep: OnboardingStep = .welcome
    @EvaState private var stepTransition: Bool = false

    var body: some View {
        ZStack {
            // Deep background
            EvaColors.inkBlack
                .ignoresSafeArea()

            // Subtle gradient overlay
            LinearGradient(
                colors: [
                    EvaColors.midnightViolet.opacity(0.8),
                    EvaColors.inkBlack
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Minimal step indicator
                MinimalStepIndicator(currentStep: currentStep)
                    .padding(.top, 40)

                // Content
                Group {
                    switch currentStep {
                    case .welcome:
                        WelcomeStep(onContinue: { advanceTo(.permissions) })
                    case .permissions:
                        PermissionsStep(permissions: permissions, onContinue: { advanceTo(.ready) })
                    case .ready:
                        ReadyStep(onComplete: {
                            permissions.completeOnboarding()
                            isOnboardingComplete = true
                        })
                    }
                }
                .opacity(stepTransition ? 0 : 1)
            }
        }
        .frame(width: 420, height: 560)
        .task {
            await permissions.refresh()
        }
    }

    private func advanceTo(_ step: OnboardingStep) {
        withAnimation(.easeOut(duration: 0.15)) {
            stepTransition = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            currentStep = step
            withAnimation(.easeIn(duration: 0.2)) {
                stepTransition = false
            }
        }
    }
}

// MARK: - Minimal Step Indicator

struct MinimalStepIndicator: View {
    let currentStep: OnboardingStep

    var body: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingStep.allCases, id: \.self) { step in
                Circle()
                    .fill(step.rawValue <= currentStep.rawValue
                          ? EvaColors.royalGold
                          : EvaColors.ashGrey.opacity(0.3))
                    .frame(width: 6, height: 6)
            }
        }
    }
}

// MARK: - Step 1: Welcome

struct WelcomeStep: View {
    let onContinue: () -> Void
    @EvaState private var logoScale: CGFloat = 0.8
    @EvaState private var logoOpacity: CGFloat = 0
    @EvaState private var textOpacity: CGFloat = 0
    @EvaState private var buttonOpacity: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // Logo - minimal, confident
            ZStack {
                // Soft glow
                Circle()
                    .fill(EvaColors.royalGold.opacity(0.08))
                    .frame(width: 140, height: 140)
                    .blur(radius: 30)

                // Logo container
                Circle()
                    .fill(EvaColors.midnightViolet)
                    .frame(width: 88, height: 88)
                    .overlay(
                        Circle()
                            .strokeBorder(EvaColors.royalGold.opacity(0.2), lineWidth: 1)
                    )
                    .overlay(
                        EvaLogoShape()
                            .fill(EvaColors.royalGold)
                            .frame(width: 48, height: 48)
                    )
            }
            .scaleEffect(logoScale)
            .opacity(logoOpacity)
            .padding(.bottom, 48)

            // Title - typography as hero
            VStack(spacing: 8) {
                Text("Voice to Text")
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .foregroundColor(EvaColors.honeydew)

                Text("Instantly")
                    .font(.system(size: 32, weight: .light, design: .rounded))
                    .foregroundColor(EvaColors.royalGold)
            }
            .opacity(textOpacity)
            .padding(.bottom, 16)

            // Single line value prop
            Text("Private. Offline. Just works.")
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(EvaColors.ashGrey)
                .opacity(textOpacity)

            Spacer()
            Spacer()

            // Button - understated elegance
            Button(action: onContinue) {
                Text("Continue")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(EvaColors.midnightViolet)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(EvaColors.royalGold)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(ScaleButtonStyle())
            .opacity(buttonOpacity)
            .padding(.horizontal, 48)
            .padding(.bottom, 48)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.6).delay(0.1)) {
                logoScale = 1.0
                logoOpacity = 1
            }
            withAnimation(.easeOut(duration: 0.5).delay(0.3)) {
                textOpacity = 1
            }
            withAnimation(.easeOut(duration: 0.4).delay(0.5)) {
                buttonOpacity = 1
            }
        }
    }
}

// MARK: - Step 2: Permissions

struct PermissionsStep: View {
    @ObservedObject var permissions: PermissionManager
    let onContinue: () -> Void
    @EvaState private var contentOpacity: CGFloat = 0

    private var allGranted: Bool {
        permissions.microphoneStatus == .granted && permissions.accessibilityStatus == .granted
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // Header
            VStack(spacing: 12) {
                Text("Two permissions")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundColor(EvaColors.honeydew)

                Text("Eva needs these to work")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(EvaColors.ashGrey)
            }
            .padding(.bottom, 40)

            // Permission rows - clean, minimal
            VStack(spacing: 16) {
                PermissionRow(
                    icon: "mic.fill",
                    title: "Microphone",
                    subtitle: "To hear your voice",
                    isGranted: permissions.microphoneStatus == .granted,
                    isChecking: permissions.isCheckingPermissions && permissions.microphoneStatus == .unknown,
                    action: {
                        Task { await permissions.requestMicrophone() }
                    }
                )

                PermissionRow(
                    icon: "keyboard",
                    title: "Accessibility",
                    subtitle: "To type for you",
                    isGranted: permissions.accessibilityStatus == .granted,
                    isChecking: permissions.isCheckingPermissions && permissions.accessibilityStatus == .unknown,
                    action: permissions.requestAccessibility
                )
            }
            .padding(.horizontal, 40)

            Spacer()
            Spacer()

            // Continue
            VStack(spacing: 16) {
                Button(action: {
                    Task {
                        await permissions.refresh()
                        if allGranted { onContinue() }
                    }
                }) {
                    HStack(spacing: 8) {
                        if permissions.isCheckingPermissions {
                            ProgressView()
                                .scaleEffect(0.7)
                                .frame(width: 16, height: 16)
                                .tint(allGranted ? EvaColors.midnightViolet : EvaColors.honeydew)
                        }
                        Text(allGranted ? "Continue" : "Check status")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .foregroundColor(allGranted ? EvaColors.midnightViolet : EvaColors.honeydew)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(allGranted ? EvaColors.royalGold : EvaColors.ashGrey.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(ScaleButtonStyle())

                if !allGranted {
                    Button("Skip for now") {
                        onContinue()
                    }
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(EvaColors.ashGrey.opacity(0.6))
                }
            }
            .padding(.horizontal, 48)
            .padding(.bottom, 48)
        }
        .opacity(contentOpacity)
        .onAppear {
            withAnimation(.easeOut(duration: 0.4)) {
                contentOpacity = 1
            }
        }
    }
}

// MARK: - Permission Row

struct PermissionRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let isGranted: Bool
    let isChecking: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            // Icon
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isGranted ? EvaColors.royalGold.opacity(0.15) : EvaColors.ashGrey.opacity(0.1))
                    .frame(width: 44, height: 44)

                if isChecking {
                    ProgressView()
                        .scaleEffect(0.6)
                        .tint(EvaColors.ashGrey)
                } else {
                    Image(systemName: isGranted ? "checkmark" : icon)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(isGranted ? EvaColors.royalGold : EvaColors.ashGrey)
                }
            }

            // Text
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(EvaColors.honeydew)
                Text(subtitle)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(EvaColors.ashGrey)
            }

            Spacer()

            // Action
            if isGranted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(EvaColors.royalGold)
            } else if !isChecking {
                Button(action: action) {
                    Text("Enable")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(EvaColors.midnightViolet)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(EvaColors.royalGold)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(ScaleButtonStyle())
            }
        }
        .padding(16)
        .background(EvaColors.midnightViolet.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isGranted ? EvaColors.royalGold.opacity(0.3) : Color.white.opacity(0.06),
                    lineWidth: 1
                )
        )
    }
}

// MARK: - Step 3: Ready

struct ReadyStep: View {
    let onComplete: () -> Void
    @ObservedObject private var hotKeyManager = HotKeyManager.shared
    @EvaState private var showSettings = false
    @EvaState private var keyPressed = false
    @EvaState private var contentOpacity: CGFloat = 0
    @EvaState private var keyScale: CGFloat = 0.9

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // The hero: Fn key visualization
            VStack(spacing: 32) {
                // Key cap - premium, tactile feel
                KeyCapView(label: "Fn", isPressed: keyPressed)
                    .scaleEffect(keyScale)
                    .onAppear {
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.2)) {
                            keyScale = 1.0
                        }
                        // Animate key press demo
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            animateKeyPress()
                        }
                    }

                // Instruction - single memorable phrase
                VStack(spacing: 8) {
                    Text("Hold to talk")
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .foregroundColor(EvaColors.honeydew)

                    Text("Release to transcribe")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(EvaColors.ashGrey)
                }
            }

            Spacer()

            // Settings - progressive disclosure
            VStack(spacing: 16) {
                // Toggle for settings
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showSettings.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Prefer a keyboard shortcut?")
                            .font(.system(size: 12, weight: .regular))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .medium))
                            .rotationEffect(.degrees(showSettings ? 180 : 0))
                    }
                    .foregroundColor(EvaColors.ashGrey.opacity(0.7))
                }
                .buttonStyle(.plain)

                if showSettings {
                    SettingsCard(hotKeyManager: hotKeyManager)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.horizontal, 48)
            .padding(.bottom, 24)

            // Final CTA
            Button(action: onComplete) {
                Text("Start using Eva")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(EvaColors.midnightViolet)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(EvaColors.royalGold)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.horizontal, 48)
            .padding(.bottom, 48)
        }
        .opacity(contentOpacity)
        .onAppear {
            withAnimation(.easeOut(duration: 0.4)) {
                contentOpacity = 1
            }
        }
    }

    private func animateKeyPress() {
        withAnimation(.easeInOut(duration: 0.1)) {
            keyPressed = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            withAnimation(.easeInOut(duration: 0.1)) {
                keyPressed = false
            }
        }
    }
}

// MARK: - Key Cap View (Premium visualization)

struct KeyCapView: View {
    let label: String
    var isPressed: Bool = false

    var body: some View {
        ZStack {
            // Shadow/depth layer
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.5))
                .frame(width: 72, height: 72)
                .offset(y: isPressed ? 1 : 4)

            // Key base
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            EvaColors.royalGold,
                            EvaColors.royalGold.opacity(0.85)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 72, height: 72)
                .offset(y: isPressed ? 2 : 0)

            // Key top surface
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            EvaColors.royalGold.opacity(1.0),
                            EvaColors.royalGold.opacity(0.9)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 66, height: 66)
                .overlay(
                    // Subtle highlight
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.4), Color.white.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .offset(y: isPressed ? 2 : 0)

            // Label
            Text(label)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundColor(EvaColors.midnightViolet)
                .offset(y: isPressed ? 2 : 0)
        }
        .animation(.easeInOut(duration: 0.08), value: isPressed)
    }
}

// MARK: - Settings Card

struct SettingsCard: View {
    @ObservedObject var hotKeyManager: HotKeyManager

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Push to talk")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(EvaColors.honeydew)
                Spacer()
                Toggle("", isOn: $hotKeyManager.usePushToTalk)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }

            if !hotKeyManager.usePushToTalk {
                Divider()
                    .background(Color.white.opacity(0.1))

                HStack {
                    Text("Shortcut")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(EvaColors.ashGrey)
                    Spacer()
                    KeyboardShortcuts.Recorder(for: .toggleRecording)
                        .controlSize(.small)
                }
            }
        }
        .padding(16)
        .background(EvaColors.midnightViolet.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        )
    }
}

// MARK: - Scale Button Style

struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }
}
