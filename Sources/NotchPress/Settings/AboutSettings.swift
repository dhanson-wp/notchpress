import ServiceManagement
import SwiftUI

/// Version, license, and starting at login.
struct AboutSettings: View {
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.topthird.inset.filled").font(.system(size: 44)).foregroundStyle(.tint)
            Text("NotchPress").font(.title2.bold())
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")").foregroundStyle(.secondary)
            Text("Draft and publish to any WordPress site from your MacBook notch.").multilineTextAlignment(.center)
            Text("Open source under the MIT license.").font(.caption).foregroundStyle(.secondary)
            Toggle("Open NotchPress at login", isOn: $launchAtLogin)
                .padding(.top, 16)
                .onChange(of: launchAtLogin) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                    catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(30)
    }
}
