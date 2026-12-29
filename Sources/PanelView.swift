import SwiftUI

struct PanelView: View {
    @ObservedObject var model: AwakeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("Keep Mac awake", detail: model.isOn ? "On, even with the lid closed" : "Off, sleeps normally",
                isOn: Binding(get: { model.isOn }, set: { _ in model.toggle() }))
                .font(.headline)

            if let message = model.message {
                Text(message).font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if model.screenLocks {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your Mac asks for a password after the display turns off, which blocks computer use. Set it to Never in Lock Screen settings.")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Lock Screen Settings", action: model.openLockSettings)
                }
            }

            Divider()

            row("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin))
            row("Turn off at \(AwakeModel.batteryFloor)% battery", isOn: $model.stopsOnLowBattery)

            Divider()

            HStack {
                Text("Click the eye to switch. Right-click for this panel.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    private func row(_ title: String, detail: String? = nil, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
    }
}
