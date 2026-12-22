import SwiftUI
import UIKit

struct SubmitSheet: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case publicSubmit = "Публично"
        case localOnly = "Локально"
        var id: String { rawValue }
    }

    private enum Field {
        case text
        case author
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State private var mode: Mode = .publicSubmit
    @State private var text = ""
    @State private var author = ""
    @State private var localDate = Date()
    @State private var agreed = false
    @State private var sending = false
    @State private var error = ""
    @State private var sent = false
    @State private var sentMessage = ""

    private var trimmedCount: Int {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    private var canSubmit: Bool {
        if sending || trimmedCount > 800 { return false }
        switch mode {
        case .publicSubmit:
            return agreed && trimmedCount >= 10
        case .localOnly:
            return trimmedCount >= 1
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if sent {
                        Text(sentMessage)
                            .font(.body)
                        Button("Готово") { dismiss() }
                            .buttonStyle(GrayActionButtonStyle(fullWidth: false))
                    } else {
                        Picker("Куда сохранить", selection: $mode) {
                            ForEach(Mode.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: mode) { _, _ in
                            error = ""
                            dismissKeyboard()
                        }

                        Text(mode == .publicSubmit
                            ? "Текст и, если хотите, автор. Пока владелец не одобрит, цитату не увидит никто, кроме него."
                            : "Локально — только на этом устройстве, без отправки на сервер. В выбранную дату покажется эта цитата вместо серверной.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        ZStack(alignment: .topLeading) {
                            if text.isEmpty {
                                Text("Цитата или пословица")
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 6)
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: $text)
                                .frame(minHeight: 160)
                                .scrollContentBackground(.hidden)
                                .focused($focusedField, equals: .text)
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))

                        Text("\(trimmedCount)/800")
                            .font(.caption)
                            .foregroundStyle(trimmedCount > 800 ? Color.red : Color.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)

                        TextField("Автор, если есть", text: $author)
                            .textFieldStyle(.roundedBorder)
                            .focused($focusedField, equals: .author)

                        if mode == .publicSubmit {
                            Toggle(isOn: $agreed) {
                                Text("Текст не оскорбляет и не нарушает закон. Его опубликуют только после проверки.")
                                    .font(.footnote)
                            }
                            .tint(Color(.systemGreen))
                        } else {
                            DatePicker("Дата показа", selection: $localDate, displayedComponents: .date)
                                .datePickerStyle(.compact)
                                .environment(\.locale, Locale(identifier: "ru_RU"))
                        }

                        if !error.isEmpty {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }

                        Button {
                            dismissKeyboard()
                            if mode == .publicSubmit {
                                Task { await send() }
                            } else {
                                saveLocally()
                            }
                        } label: {
                            if sending {
                                ProgressView()
                                    .tint(.primary)
                            } else {
                                Text(mode == .publicSubmit ? "Отправить" : "Сохранить локально")
                            }
                        }
                        .buttonStyle(GrayActionButtonStyle(fullWidth: true))
                        .disabled(!canSubmit)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { dismissKeyboard() }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Отправить пинатор")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .tint(.primary)
    }

    private func send() async {
        sending = true
        error = ""
        defer { sending = false }
        do {
            try await model.submit(text: text, author: author)
            sentMessage = "Спасибо. Цитата ушла на проверку и появится у людей только после одобрения владельцем."
            sent = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveLocally() {
        let dayKey = QuoteFormatting.localDayString(now: localDate)
        model.saveLocalQuote(text: text, author: author, date: dayKey)
        sentMessage = "Сохранено локально на \(QuoteFormatting.fullDateTitle(for: dayKey)). Эта цитата будет видна только вам."
        sent = true
    }

    private func dismissKeyboard() {
        focusedField = nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// Серая кнопка с контрастным текстом, читаемая и в светлой, и в тёмной теме.
private struct GrayActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var fullWidth: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(isEnabled ? Color.primary : Color.primary.opacity(0.45))
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
            .background(
                Capsule()
                    .fill(Color(uiColor: configuration.isPressed ? .systemGray3 : .systemGray4))
                    .opacity(isEnabled ? 1 : 0.55)
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.98 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
