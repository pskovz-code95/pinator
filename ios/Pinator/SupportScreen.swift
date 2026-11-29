import SwiftUI
import UIKit

struct SupportScreen: View {
    @Environment(AppModel.self) private var model
    @State private var toast = ""

    var body: some View {
        let info = model.visibleSupport
        let intro = SupportText.nonEmpty(info.intro)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let intro {
                    Text(intro)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if info.methods.isEmpty && intro == nil {
                    Text("Способы поддержки пока не добавлены.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(info.methods) { method in
                        methodCard(method)
                    }
                }
                if !toast.isEmpty {
                    Text(toast)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(MosaicBackground())
        .navigationTitle("Поддержать проект")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.refreshSupport() }
    }

    private func methodCard(_ method: SupportMethod) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(method.title)
                .font(.headline)
            if let detail = method.detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if BuildFlags.allowsExternalSupport, let link = method.link, let url = URL(string: link) {
                Button("Открыть ссылку") {
                    UIApplication.shared.open(url)
                }
                .font(.subheadline)
            }
            if BuildFlags.allowsExternalSupport, let value = method.copyText {
                HStack(alignment: .firstTextBaseline) {
                    Text(value)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                    Spacer(minLength: 8)
                    Button("Скопировать") { copy(value) }
                        .font(.subheadline)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .systemBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
    }

    private func copy(_ value: String) {
        UIPasteboard.general.string = value
        toast = "Скопировано"
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if toast == "Скопировано" {
                toast = ""
            }
        }
    }
}