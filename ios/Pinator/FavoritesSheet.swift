import SwiftUI
import UIKit

struct FavoritesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var searchFocused: Bool
    @State private var isSearching: Bool
    @State private var searchQuery: String

    init(initialSearching: Bool = false, initialQuery: String = "") {
        _isSearching = State(initialValue: initialSearching)
        _searchQuery = State(initialValue: initialQuery)
    }

    private var filteredFavorites: [Quote] {
        FavoritesSearch.filter(model.favorites, query: searchQuery)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isSearching {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            TextField("Поиск по тексту или автору", text: $searchQuery)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.search)
                                .focused($searchFocused)
                            if !searchQuery.isEmpty {
                                Button {
                                    searchQuery = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Очистить поиск")
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

                        Button("Отмена") {
                            closeSearch()
                        }
                        .font(.body)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }

                Group {
                    if model.favorites.isEmpty {
                        ContentUnavailableView {
                            Label("Пока пусто", systemImage: "heart")
                        } description: {
                            Text("Нажмите сердечко на цитате, которая отозвалась. Избранное хранится только на этом телефоне.")
                        }
                    } else if filteredFavorites.isEmpty {
                        ContentUnavailableView {
                            Label("Ничего не найдено", systemImage: "magnifyingglass")
                        } description: {
                            Text("Попробуйте другой запрос по тексту цитаты или автору.")
                        }
                    } else {
                        List {
                            ForEach(filteredFavorites) { quote in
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
                        .scrollDismissesKeyboard(.interactively)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { dismissKeyboard() }
            }
            .navigationTitle("Избранное")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if isSearching {
                            closeSearch()
                        } else {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isSearching = true
                            }
                            DispatchQueue.main.async {
                                searchFocused = true
                            }
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("Поиск")
                }
            }
        }
        .tint(.primary)
    }

    private func closeSearch() {
        dismissKeyboard()
        withAnimation(.easeInOut(duration: 0.2)) {
            searchQuery = ""
            isSearching = false
        }
    }

    private func dismissKeyboard() {
        searchFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
