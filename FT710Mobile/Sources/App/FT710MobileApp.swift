import SwiftUI
import Security
import UIKit

@main
struct FT710MobileApp: App {
    @AppStorage("serverHost") private var savedHost: String = "radio.vlsc.net:8888"
    @State private var isLoggedIn: Bool = false
    @State private var viewModel: RadioViewModel?

    var body: some Scene {
        WindowGroup {
            if isLoggedIn, let vm = viewModel {
                ContentView()
                    .environmentObject(vm)
                    .preferredColorScheme(.dark)
                    .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            } else {
                LoginView { host, pass in
                    savedHost = host
                    let vm = RadioViewModel(serverHost: host, password: pass)
                    viewModel = vm
                    vm.powerOnAsync()
                    isLoggedIn = true
                }
                .preferredColorScheme(.dark)
            }
        }
    }
}

enum LoginKeychain {
    private static func query(for host: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.hamradio.ft710mobile.login",
            kSecAttrAccount as String: host,
        ]
    }

    static func save(_ password: String, for host: String) -> Bool {
        var item = query(for: host)
        let values = [kSecValueData as String: Data(password.utf8)]
        let status = SecItemUpdate(item as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecValueData as String] = Data(password.utf8)
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func remove(for host: String) -> Bool {
        let status = SecItemDelete(query(for: host) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    static func load(for host: String) -> String? {
        var query = Self.query(for: host)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
