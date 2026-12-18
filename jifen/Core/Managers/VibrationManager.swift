//
//  VibrationManager.swift
//  jifen
//
//  Haptic feedback manager
//

import UIKit

/// Haptic feedback manager
class VibrationManager {
    static let shared = VibrationManager()
    
    private let preferences = PreferencesManager.shared
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let heavyImpact = UIImpactFeedbackGenerator(style: .heavy)
    
    private init() {
        selectionFeedback.prepare()
        lightImpact.prepare()
        mediumImpact.prepare()
        heavyImpact.prepare()
    }
    
    /// 约 30ms 的选择反馈（对齐 Android BUTTON_PRESS / HarmonyOS 30ms）
    func vibrateSelection() {
        guard preferences.vibrationEnabled else { return }
        selectionFeedback.selectionChanged()
        selectionFeedback.prepare()
    }
    
    func vibrateLight() {
        guard preferences.vibrationEnabled else { return }
        lightImpact.impactOccurred()
        lightImpact.prepare()
    }
    
    func vibrateMedium() {
        guard preferences.vibrationEnabled else { return }
        mediumImpact.impactOccurred()
        mediumImpact.prepare()
    }
    
    func vibrateHeavy() {
        guard preferences.vibrationEnabled else { return }
        heavyImpact.impactOccurred()
        heavyImpact.prepare()
    }
}

