import SwiftUI
import UIKit

/// Скрытое меню сервера. Открывается после 10 быстрых нажатий
/// на надпись «Пинатор» в верхней панели.
struct ServerSettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("topBarLiquidGlass") private var topBarLiquidGlass = false
    @FocusState private var urlFocused: Bool
    @State private var draftURL = ""
    @State private var urlError = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        dismissKeyboard()
                        if model.useDefaultServer() {
                            urlError = ""
                            draftURL = model.serverURL
                            Task { await model.refresh() }
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("По умолчанию")
                                    .foregroundStyle(.primary)
                                Text(AppModel.defaultServerHost)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            if model.isDefaultServer {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.primary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text("Сервер")
                }

                Section {
                    TextField("https://сервер", text: $draftURL)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .focused($urlFocused)
                    Button("Сохранить адрес") { saveURL() }
                    if !urlError.isEmpty {
                        Text(urlError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    Text("Сейчас: \(model.serverURL.isEmpty ? "не задан" : model.serverURL)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Другой адрес")
                } footer: {
                    Text("Адрес можно сменить здесь, без новой сборки приложения.")
                }

                Section {
                    Toggle("Верхняя панель: жидкое стекло", isOn: $topBarLiquidGlass)
                        .tint(Color(.systemGreen))
                } header: {
                    Text("Оформление")
                } footer: {
                    Text("Включает полупрозрачную верхнюю панель со стеклом, как у нижней.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture { dismissKeyboard() }
            .navigationTitle("Сервер")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .tint(.primary)
        .onAppear { draftURL = model.serverURL }
    }

    private func saveURL() {
        dismissKeyboard()
        if let message = model.updateServerURL(draftURL) {
            urlError = message
            return
        }
        urlError = ""
        draftURL = model.serverURL
        Task { await model.refresh() }
    }

    private func dismissKeyboard() {
        urlFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
