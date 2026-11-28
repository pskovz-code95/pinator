import SwiftUI

struct FavoritesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.favorites.isEmpty {
                    ContentUnavailableView {
                        Label("Пока пусто", systemImage: "heart")
                    } description: {
                        Text("Нажмите сердечко на цитате, которая отозвалась. Избранное хранится только на этом телефоне.")
                    }
                } else {
                    List {
                        ForEach(model.favorites) { quote in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(quote.text)
                                if let author = quote.author, !author.isEmpty {
                                    Text(author)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                            .swipeActions {
                                Button(role: .destructive) {
                                    model.removeFavorite(id: quote.id)
                                } label: {
                                    Text("Удалить")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Избранное")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .tint(.primary)
    }
}
