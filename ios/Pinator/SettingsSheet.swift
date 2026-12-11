import SwiftUI
import UIKit

struct SettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draftURL = ""
    @State private var urlError = ""

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    NavigationLink("Поддержать проект") {
                        SupportScreen()
                    }
                } footer: {
                    Text("Зачем проекту помощь.")
                }

                Section {
                    Toggle(
                        "Каждый день",
                        isOn: Binding(
                            get: { model.notificationsOn },
                            set: { enabled in Task { await model.setNotifications(enabled: enabled) } }
                        )
                    )
                    .tint(Color(.systemGreen))
                    DatePicker(
                        "Время",
                        selection: Binding(
                            get: { model.notificationTime },
                            set: { date in Task { await model.setNotificationTime(date) } }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    if model.notificationAccess == "denied" {
                        Button("Разрешить в настройках iPhone") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                    Text("Напоминание ставит сам телефон. Отдельная рассылка и платный аккаунт Apple для этого не нужны.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Уведомление")
                }

                Section {
                    TextField("https://сервер", text: $draftURL)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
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
                    Text("Сервер")
                } footer: {
                    Text("Адрес можно сменить здесь, без новой сборки приложения.")
                }

                Section {
                    Text("Идея: Сергей Шеремет, 2011")
                    Text("Реализация: Сергей Жогаль, Михаил Жогаль, Grok Bot, 2026")
                    Text("Одна одобренная цитата в день. Свои тексты попадают к другим людям только после проверки владельцем. Прошлые дни листаются влево.")
                    LabeledContent("Версия", value: versionShort)
                    LabeledContent("Сборка", value: buildNumber)
                    LabeledContent("В памяти", value: "\(model.quotes.count)")
                    Button("Обновить цитаты") { Task { await model.refresh() } }
                } header: {
                    Text("О приложении")
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .tint(.primary)
        .onAppear {
            draftURL = model.serverURL
            Task { await model.refreshNotificationAccess() }
        }
    }

    private var versionShort: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    private func saveURL() {
        if let message = model.updateServerURL(draftURL) {
            urlError = message
            return
        }
        urlError = ""
        draftURL = model.serverURL
        Task { await model.refresh() }
    }
}
