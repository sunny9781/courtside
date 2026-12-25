import SwiftUI

/// 3.64 (Sunny): which parental PIN question is showing. `ask` is for something locked, `turnOff` switches the lock off;
/// `checkOld` then `new` changes it. The PIN is 0000 until changed (Prefs.pin).
enum PinStep { case ask, turnOff, checkOld, new }

/// The parental PIN sheet (all Apple apps; Android has its own number pad).
struct ParentalPinSheet: View {
    @Environment(AppModel.self) var model
    @Binding var step: PinStep?
    /// Called when the PIN is right on `ask` and `turnOff`.
    let right: () -> Void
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
        case .checkOld: return hint
        case .turnOff: return "Enter the PIN to turn it off. \(hint)"
        default: return "This is locked. \(hint)"
        }
    }

    private var hint: String { Prefs.pin == "0000" ? "The PIN is 0000 until you change it in Settings › Hide & Lock." : "" }

    var body: some View {
        VStack(spacing: 18) {
            Text(tr(title)).font(.title2.bold()).foregroundStyle(Theme.text)
            Text(tr(detail)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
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
            Text(tr(error ?? " ")).foregroundStyle(Theme.danger)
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
        case .ask, .turnOff:
            if pin == Prefs.pin { right(); step = nil } else { wrong() }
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

/// 3.157: asked when something locked is opened or unlocked, once until the app is left.
private struct PinQuestion: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var step: PinStep?

    func body(content: Content) -> some View {
        content
            .parentalPin($step) { model.lock.right() }
            .onChange(of: model.lock.asking != nil) { _, asking in if asking { step = .ask } }
            .onChange(of: step) { _, now in if now == nil { model.lock.cancel() } }   // cancelled
            #if os(macOS)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in model.lock.close() }
            #else
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in model.lock.close() }
            #endif
    }
}

extension View {
    /// The parental PIN question for locked channels and films, once on each app's main screen.
    func pinQuestion() -> some View { modifier(PinQuestion()) }

    /// Shows the parental PIN sheet while `step` is set.
    func parentalPin(_ step: Binding<PinStep?>, right: @escaping () -> Void) -> some View {
        sheet(isPresented: Binding(get: { step.wrappedValue != nil }, set: { if !$0 { step.wrappedValue = nil } })) {
            ParentalPinSheet(step: step, right: right)
        }
    }
}
