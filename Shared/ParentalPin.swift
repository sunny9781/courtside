import SwiftUI

/// 3.63 (Sunny): which parental PIN question is showing. `unlock` turns Adult content on once the PIN is right;
/// `checkOld` then `new` changes it. The PIN is 0000 until changed (Prefs.pin).
enum PinStep { case unlock, checkOld, new }

/// The parental PIN sheet for Settings › Hidden (all Apple apps; Android has its own number pad).
struct ParentalPinSheet: View {
    @EnvironmentObject var model: AppModel
    @Binding var step: PinStep?
    /// Called when the PIN is right on `unlock`.
    let unlock: () -> Void
    @State private var pin = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    private var title: String {
        switch step {
        case .checkOld: return "Current PIN"
        case .new: return "New PIN"
        default: return "Parental PIN"
        }
    }

    private var detail: String {
        switch step {
        case .new: return "Four digits."
        case .checkOld: return "It's 0000 until you change it."
        default: return "Enter the PIN to show adult content. It's 0000 until you change it."
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            Text(title).font(.title2.bold()).foregroundStyle(Theme.text)
            Text(detail).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            SecureField("PIN", text: $pin)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .focused($focused)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .onSubmit(check)
                .onChange(of: pin) {
                    // Only digits, four at most; the fourth one checks it (Apple TV checks when its keyboard closes).
                    let digits = String(pin.filter(\.isNumber).prefix(4))
                    if digits != pin { pin = digits }
                    #if !os(tvOS)
                    if digits.count == 4 { check() }
                    #endif
                }
            Text(error ?? " ").foregroundStyle(Theme.danger)
            HStack(spacing: 20) {
                Button("Cancel") { step = nil }
                Button("OK", action: check)
            }
        }
        .padding(30)
        .frame(minWidth: 320)
        .onAppear { focused = true }
        .onChange(of: step) { pin = ""; error = nil; focused = true }
    }

    private func check() {
        switch step {
        case .unlock:
            if pin == Prefs.pin { unlock(); step = nil } else { wrong() }
        case .checkOld:
            if pin == Prefs.pin { step = .new } else { wrong() }
        case .new:
            guard pin.count == 4 else { error = "Four digits"; return }
            UserDefaults.standard.set(pin, forKey: Prefs.parentalPin)
            model.notice = "Parental PIN changed"
            step = nil
        case nil:
            break
        }
    }

    private func wrong() {
        error = "Wrong PIN"
        pin = ""
    }
}

extension View {
    /// Shows the parental PIN sheet while `step` is set.
    func parentalPin(_ step: Binding<PinStep?>, unlock: @escaping () -> Void) -> some View {
        sheet(isPresented: Binding(get: { step.wrappedValue != nil }, set: { if !$0 { step.wrappedValue = nil } })) {
            ParentalPinSheet(step: step, unlock: unlock)
        }
    }
}
