import SwiftUI

// macOS 13 (Ventura) support: the same look and behavior on macOS 14 and newer,
// a plain equivalent on macOS 13 where the newer SwiftUI API does not exist.

extension View {
    /// onChange with old and new value on every macOS version.
    @ViewBuilder func onChangeOf<V: Equatable>(_ value: V, perform: @escaping (V, V) -> Void) -> some View {
        if #available(macOS 14, *) {
            onChange(of: value) { old, new in perform(old, new) }
        } else {
            // The closure is made with the view, so the captured value is the one before the change
            onChange(of: value) { [value] new in perform(value, new) }
        }
    }

    /// Pulsing symbol (waiting for a card); still on macOS 13.
    @ViewBuilder func pulseEffect(_ active: Bool) -> some View {
        if #available(macOS 14, *) { symbolEffect(.pulse, options: .repeating, isActive: active) } else { self }
    }

    /// Symbol swap animation (checkmark replacing an icon); a plain swap on macOS 13.
    @ViewBuilder func replaceTransition() -> some View {
        if #available(macOS 14, *) { contentTransition(.symbolEffect(.replace)) } else { self }
    }
}

extension ShapeStyle where Self == AnyShapeStyle {
    /// Card and panel fill (`.background.secondary` on macOS 14).
    static var panelFill: AnyShapeStyle {
        if #available(macOS 14, *) { AnyShapeStyle(.background.secondary) }
        else { AnyShapeStyle(Color(nsColor: .controlBackgroundColor)) }
    }
}

/// Opens Podešavanja (Cmd + ,) on every macOS version.
struct SettingsButton<Label: View>: View {
    @ViewBuilder let label: () -> Label
    var body: some View {
        if #available(macOS 14, *) {
            SettingsLink(label: label)
        } else {
            Button(action: { NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) }, label: label)
        }
    }
}
