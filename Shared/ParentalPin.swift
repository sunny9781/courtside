import SwiftUI

/// 3.64 (Sunny): which parental PIN question is showing. `unlock` turns Adult content on once the PIN is right;
/// `checkOld` then `new` changes it. The PIN is 0000 until changed (Prefs.pin).
enum PinStep { case unlock, checkOld, new }

/// The parental PIN sheet for Settings › Hidden (all Apple apps; Android has its own number pad).
struct ParentalPinSheet: View {
    @Environment(AppModel.self) var model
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

/// 3.156: asked when an adult channel or film is opened, once each time the app is opened.
private struct AdultPin: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var step: PinStep?

    func body(content: Content) -> some View {
        content
            .parentalPin($step) { model.adultPinRight() }
            .onChange(of: model.adultAsk != nil) { _, asking in if asking { step = .unlock } }
            .onChange(of: step) { _, now in if now == nil { model.adultAsk = nil } }   // cancelled
    }
}

extension View {
    /// The parental PIN question for adult channels and films, once on each app's main screen.
    func adultPin() -> some View { modifier(AdultPin()) }

    /// Shows the parental PIN sheet while `step` is set.
    func parentalPin(_ step: Binding<PinStep?>, unlock: @escaping () -> Void) -> some View {
        sheet(isPresented: Binding(get: { step.wrappedValue != nil }, set: { if !$0 { step.wrappedValue = nil } })) {
            ParentalPinSheet(step: step, unlock: unlock)
        }
    }
}
