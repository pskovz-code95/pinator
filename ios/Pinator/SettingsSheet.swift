import SwiftUI
import UIKit

struct SettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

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
                } header: {
                    Text("Уведомление")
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
            Task { await model.refreshNotificationAccess() }
        }
    }

    private var versionShort: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}
