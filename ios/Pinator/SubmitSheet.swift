import SwiftUI

struct SubmitSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var author = ""
    @State private var agreed = false
    @State private var sending = false
    @State private var error = ""
    @State private var sent = false

    private var trimmedCount: Int {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if sent {
                        Text("Спасибо. Цитата ушла на проверку и появится у людей только после одобрения владельцем.")
                            .font(.body)
                        Button("Закрыть") { dismiss() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Text("Текст и, если хотите, автор. Пока владелец не одобрит, цитату не увидит никто, кроме него.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        ZStack(alignment: .topLeading) {
                            if text.isEmpty {
                                Text("Цитата или пословица")
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 6)
                            }
                            TextEditor(text: $text)
                                .frame(minHeight: 160)
                                .scrollContentBackground(.hidden)
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                        Text("\(trimmedCount)/800")
                            .font(.caption)
                            .foregroundStyle(trimmedCount > 800 ? Color.red : Color.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        TextField("Автор, если есть", text: $author)
                            .textFieldStyle(.roundedBorder)
                        Toggle(isOn: $agreed) {
                            Text("Текст не оскорбляет и не нарушает закон. Его опубликуют только после проверки.")
                                .font(.footnote)
                        }
                        .tint(Color(.systemGreen))
                        if !error.isEmpty {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                        Button {
                            Task { await send() }
                        } label: {
                            if sending {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Text("Отправить")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(sending || !agreed || trimmedCount < 10 || trimmedCount > 800)
                    }
                }
                .padding(20)
            }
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
            sent = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}
