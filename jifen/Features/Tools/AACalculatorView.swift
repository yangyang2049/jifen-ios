//
//  AACalculatorView.swift
//  jifen
//
//  AA calculator - pixel perfect copy from HarmonyOS
//

import SwiftUI

enum AACalculationPolicy {
    static let participantRange = 2...20

    static func totalAmount(from text: String, locale: Locale = .current) -> Double? {
        let decimalText = text.replacingOccurrences(of: locale.decimalSeparator ?? ".", with: ".")
        let normalized = decimalText.map { character in
            let digit = normalizedDecimalDigits(String(character), limit: 1)
            return digit.isEmpty ? String(character) : digit
        }.joined()
        guard let total = Double(normalized), total.isFinite, total > 0 else { return nil }
        return total
    }

    static func amountPerPerson(totalText: String, participants: Int, locale: Locale = .current) -> Double? {
        guard participantRange.contains(participants),
              let total = totalAmount(from: totalText, locale: locale) else {
            return nil
        }
        let value = total / Double(participants)
        return value.isFinite ? value : nil
    }
}

struct AACalculatorView: View {
    @Environment(\.dismiss) var dismiss
    @State private var totalAmount: String = ""
    @State private var participants: Int = 2
    @State private var amountPerPerson: Double = 0
    @State private var showResult = false
    @State private var showToast = false
    @State private var toastMessage = ""
    @FocusState private var isAmountFocused: Bool

    /// 输入框底色统一走 Theme.inputFieldBackground（浅/深均已按抬升层级定义）。
    private var fieldBackground: Color {
        Theme.inputFieldBackground
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Content area
            ScrollView {
                VStack(spacing: 24) {
                    // Total amount input
                    VStack(alignment: .leading, spacing: 8) {
                        Text(NSLocalizedString("total_amount", comment: "Total Amount"))
                            .font(.system(size: 16))
                            .foregroundColor(Theme.textPrimary)
                        
                        TextField(NSLocalizedString("enter_amount", comment: "Enter amount"), text: $totalAmount)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 18))
                            .foregroundColor(Theme.textPrimary)
                            .padding(Theme.padding)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(fieldBackground)
                            )
                            .focused($isAmountFocused)
                            .onChange(of: totalAmount) { _, _ in
                                showResult = false
                            }
                            .id("amount_input")
                        
                        // Quick amount buttons
                        VStack(spacing: 8) {
                            // First row
                            HStack(spacing: 8) {
                                ForEach([50, 100, 200], id: \.self) { amount in
                                    Button(action: {
                                        totalAmount = "\(amount)"
                                        showResult = false
                                        isAmountFocused = false
                                    }) {
                                        Text("¥\(amount)")
                                            .font(.system(size: 14))
                                            .foregroundColor(totalAmount == "\(amount)" ? Theme.actionForeground(on: Color(hex: "4CAF50")) : Theme.textSecondary)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 40)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .fill(totalAmount == "\(amount)" ? Color(hex: "4CAF50") : fieldBackground)
                                            )
                                    }
                                }
                            }
                            
                            // Second row
                            HStack(spacing: 8) {
                                ForEach([300, 500, 1000], id: \.self) { amount in
                                    Button(action: {
                                        totalAmount = "\(amount)"
                                        showResult = false
                                        isAmountFocused = false
                                    }) {
                                        Text("¥\(amount)")
                                            .font(.system(size: 14))
                                            .foregroundColor(totalAmount == "\(amount)" ? Theme.actionForeground(on: Color(hex: "4CAF50")) : Theme.textSecondary)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 40)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .fill(totalAmount == "\(amount)" ? Color(hex: "4CAF50") : fieldBackground)
                                            )
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    
                    // Participants selection
                    VStack(alignment: .leading, spacing: 12) {
                        Text(NSLocalizedString("participants", comment: "Participants"))
                            .font(.system(size: 16))
                            .foregroundColor(Theme.textPrimary)
                        
                        HStack(spacing: 12) {
                            Button(action: {
                                if participants > 2 {
                                    participants -= 1
                                    showResult = false
                                }
                            }) {
                                Image(systemName: "minus")
                                    .font(.system(size: 28))
                                    .foregroundStyle(Theme.textSecondary)
                                    .frame(width: 60, height: 60)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(fieldBackground)
                                    )
                            }
                            .disabled(participants <= 2)
                            .opacity(participants > 2 ? 1 : 0.3)
                            
                            VStack(spacing: 4) {
                                Text("\(participants)")
                                    .font(.system(size: 32, weight: .bold))
                                    .foregroundColor(Theme.positiveText)
                                
                                Text(NSLocalizedString("person", comment: "person"))
                                    .font(.system(size: 14))
                                    .foregroundColor(Theme.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            
                            Button(action: {
                                if participants < 20 {
                                    participants += 1
                                    showResult = false
                                }
                            }) {
                                Image(systemName: "plus")
                                    .font(.system(size: 28))
                                    .foregroundStyle(Theme.textSecondary)
                                    .frame(width: 60, height: 60)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(fieldBackground)
                                    )
                            }
                            .disabled(participants >= 20)
                            .accessibilityIdentifier("aa_participants_increase")
                            .opacity(participants < 20 ? 1 : 0.3)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    
                    // Result display area
                    if showResult {
                        VStack(spacing: 16) {
                            Divider()
                                .overlay(Theme.divider)
                            
                            VStack(spacing: 8) {
                                Text(NSLocalizedString("each_pays", comment: "Each Pays"))
                                    .font(.system(size: 14))
                                    .foregroundColor(Theme.textSecondary)
                                
                                Text("¥\(amountPerPerson, specifier: "%.2f")")
                                    .font(.system(size: 48, weight: .bold))
                                    .foregroundColor(Theme.goldText)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(Theme.lg)
                            .background(
                                RoundedRectangle(cornerRadius: 16)
                                    .fill(Color(hex: "4CAF50").opacity(0.1))
                            )
                            
                            // Detail information
                            VStack(spacing: 8) {
                                HStack {
                                    Text(NSLocalizedString("total_amount", comment: "Total Amount"))
                                        .font(.system(size: 14))
                                        .foregroundColor(Theme.textSecondary)
                                    Spacer()
                                    if let total = AACalculationPolicy.totalAmount(from: totalAmount) {
                                        Text("¥\(total, specifier: "%.2f")")
                                            .font(.system(size: 14))
                                            .foregroundColor(Theme.textPrimary)
                                    }
                                }
                                
                                HStack {
                                    Text(NSLocalizedString("participants", comment: "Participants"))
                                        .font(.system(size: 14))
                                        .foregroundColor(Theme.textSecondary)
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Text("\(participants)")
                                            .font(.system(size: 14))
                                            .foregroundColor(Theme.textPrimary)
                                        Text(NSLocalizedString("person", comment: "person"))
                                            .font(.system(size: 14))
                                            .foregroundColor(Theme.textSecondary)
                                    }
                                }
                                
                                Divider()
                                    .overlay(Theme.divider)
                                    .padding(.vertical, Theme.xs)
                                
                                HStack {
                                    Text(NSLocalizedString("each_pays", comment: "Each Pays"))
                                        .font(.system(size: 14))
                                        .foregroundColor(Theme.textSecondary)
                                    Spacer()
                                    Text("¥\(amountPerPerson, specifier: "%.2f")")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(Theme.positiveText)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(Theme.padding)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Theme.appCardBackground)
                            )
                        }
                    }
                    
                    // Button group (1:2 ratio)
                    HStack(spacing: 12) {
                        Button(action: reset) {
                            Text(NSLocalizedString("reset", comment: "Reset"))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(Theme.destructiveText)
                                .frame(height: 50)
                                .frame(maxWidth: .infinity)
                                .background(
                                    Capsule()
                                        .fill(Color(hex: "FF6B6B").opacity(0.15))
                                )
                        }
                        
                        Button(action: calculate) {
                            Text(NSLocalizedString("calculate", comment: "Calculate"))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(Theme.actionForeground(on: Color(hex: "4CAF50")))
                                .frame(height: 50)
                                .frame(maxWidth: .infinity)
                                .background(
                                    Capsule()
                                        .fill(Color(hex: "4CAF50"))
                                )
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.top, Theme.padding)
                }
                .frame(maxWidth: Theme.focusedContentMaxWidth)
                .padding(.horizontal, Theme.padding)
                .padding(.vertical, Theme.lg)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.backgroundColor.ignoresSafeArea())
        .navigationTitle(NSLocalizedString("aa_calculator_title", comment: "AA Calculator title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(NSLocalizedString("done", comment: "")) { isAmountFocused = false }
                    .accessibilityIdentifier("aa_finish_input")
            }
        }
        .overlay(
            toastMessage.isEmpty ? nil :
                VStack {
                    Spacer()
                    Text(toastMessage)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, Theme.spacing)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.black.opacity(0.8))
                        )
                        .padding(.horizontal, Theme.lg)
                        .padding(.bottom, 50)
                        .transition(.opacity)
                        .animation(.easeInOut, value: showToast)
                }
        )
    }
    
    private func calculate() {
        // Dismiss keyboard
        isAmountFocused = false

        guard let calculatedAmount = AACalculationPolicy.amountPerPerson(
            totalText: totalAmount,
            participants: participants
        ) else {
            showToastMessage(NSLocalizedString("aa_enter_valid_amount", value: "请输入有效金额", comment: ""))
            return
        }

        amountPerPerson = calculatedAmount
        showResult = true
        VibrationManager.shared.vibrateLight()
        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("aa_calculator"),
            .actionName: .string("result"),
            .participantCount: .int(participants),
            .result: .string(AnalyticsResult.success.rawValue)
        ])
    }

    private func showToastMessage(_ message: String) {
        toastMessage = message
        withAnimation {
            showToast = true
        }
        // Auto-hide after 2 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation {
                showToast = false
            }
            // Clear message after animation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                toastMessage = ""
            }
        }
    }
    
    private func reset() {
        totalAmount = ""
        participants = 2
        amountPerPerson = 0
        showResult = false
        isAmountFocused = false
        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("aa_calculator"),
            .actionName: .string("reset")
        ])
    }
}

#Preview {
    NavigationStack {
        AACalculatorView()
    }
}
