import SwiftUI

struct LoginView: View {
    let onLogin: (String, String) -> Void  // host, password

    @AppStorage("serverHost") private var host: String = "radio.vlsc.net:8888"
    @State private var password: String = ""
    @State private var showPassword = false
    @State private var rememberPassword = false
    @State private var storageError = false
    @FocusState private var focusedField: Field?

    enum Field { case host, pass }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 20) {
                Spacer()

                // Logo
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 56))
                    .foregroundColor(.orange)

                Text("Ham Radio")
                    .font(.largeTitle.weight(.bold))
                    .foregroundColor(.white)

                Text("FT-710 Remote Control")
                    .font(.subheadline)
                    .foregroundColor(.gray)

                Spacer().frame(height: 20)

                // Server field
                VStack(alignment: .leading, spacing: 4) {
                    Text("服务器地址")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    HStack {
                        Image(systemName: "network")
                            .foregroundColor(.gray)
                        TextField("radio.vlsc.net:8888", text: $host)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .font(.callout.monospaced())
                            .foregroundColor(.white)
                            .focused($focusedField, equals: .host)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .pass }
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(10)
                }

                // Password field
                VStack(alignment: .leading, spacing: 4) {
                    Text("密码")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    HStack {
                        Image(systemName: "lock")
                            .foregroundColor(.gray)
                        if showPassword {
                            TextField("密码", text: $password)
                                .autocapitalization(.none)
                                .font(.callout)
                                .foregroundColor(.white)
                        } else {
                            SecureField("密码", text: $password)
                                .font(.callout)
                                .foregroundColor(.white)
                        }
                        Button(action: { showPassword.toggle() }) {
                            Image(systemName: showPassword ? "eye.slash" : "eye")
                                .foregroundColor(.gray)
                                .font(.subheadline)
                        }
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(10)
                    .focused($focusedField, equals: .pass)
                    .submitLabel(.go)
                    .onSubmit { doLogin() }
                }

                Toggle("记住密码", isOn: Binding(
                    get: { rememberPassword },
                    set: { enabled in
                        if !enabled && !LoginKeychain.remove(for: address) {
                            storageError = true
                            return
                        }
                        rememberPassword = enabled
                    }
                ))
                .tint(.orange)
                .foregroundColor(.white)

                // Login button
                Button(action: doLogin) {
                    HStack {
                        Text("连接电台")
                            .font(.headline)
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(isFormValid ? Color.orange : Color.gray)
                    .cornerRadius(12)
                }
                .disabled(!isFormValid)

                Spacer()
            }
            .padding(.horizontal, 32)
        }
        .onChange(of: address, initial: true) { _, newAddress in
            showPassword = false
            let saved = LoginKeychain.load(for: newAddress)
            rememberPassword = saved != nil
            password = saved ?? ""
        }
        .alert("无法更新钥匙串", isPresented: $storageError) {
            Button("好", role: .cancel) {}
        } message: {
            Text("密码保存设置未能更新，请重试。")
        }
    }

    private var address: String { host.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isFormValid: Bool {
        !address.isEmpty && !password.isEmpty
    }

    private func doLogin() {
        guard isFormValid else { return }
        focusedField = nil
        if rememberPassword && !LoginKeychain.save(password, for: address) {
            storageError = true
            return
        }
        onLogin(address, password)
    }
}
