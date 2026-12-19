import SwiftUI
import UIKit

struct SearchInputModifier: ViewModifier {
    @Environment(\.locale) private var locale
    @Bindable var viewModel: SearchViewModel
    let focusTrigger: Int

    @State private var isSearchPresented = false
    @FocusState private var isSearchFocused: Bool
    @State private var searchField = WeakSearchField()

    func body(content: Content) -> some View {
        content
            .searchable(
                text: $viewModel.query,
                tokens: $viewModel.searchTokens,
                isPresented: $isSearchPresented,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text(viewModel.scope == .keyword ? .searchPromptKeyword : .searchPromptTag)
            ) { tag in
                Text(verbatim: tag.displayName(locale: locale))
            }
            .searchFocused($isSearchFocused)
            .searchScopes($viewModel.scope, activation: .onSearchPresentation) {
                ForEach(SearchMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .searchSuggestions {
                searchSuggestions
            }
            .onChange(of: focusTrigger) {
                isSearchPresented = true
                isSearchFocused = true
            }
            .onSubmit(of: .search) {
                syncComposition()
                viewModel.submit()
                if viewModel.scope == .tag {
                    isSearchFocused = true
                }
            }
            .onChange(of: viewModel.query) { syncComposition() }
            .onChange(of: isSearchFocused) {
                if !isSearchFocused { endEditing() }
            }
            .onChange(of: isSearchPresented) {
                if !isSearchPresented { viewModel.endSearchEditing() }
            }
            .onDisappear {
                endEditing()
                viewModel.endSearchEditing()
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) {
                trackField($0)
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidChangeNotification)) {
                trackField($0)
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)) {
                if let field = $0.object as? UISearchTextField, field === searchField.value {
                    endEditing()
                }
            }
            .task(id: viewModel.tagLookupID) {
                await viewModel.lookupTags()
            }
    }

    // The searchable binding includes provisional text. Only the active UIKit field exposes the marked range.
    private final class WeakSearchField {
        weak var value: UISearchTextField?
    }

    private func trackField(_ notification: Notification) {
        guard isSearchFocused, let field = notification.object as? UISearchTextField, field.isFirstResponder else {
            return
        }
        if let tracked = searchField.value, tracked !== field, tracked.isFirstResponder { return }
        searchField.value = field
        syncComposition()
    }

    private func syncComposition() {
        guard let field = searchField.value, field.isFirstResponder else { return }
        viewModel.isComposingIME = field.markedTextRange != nil
    }

    private func endEditing() {
        searchField.value = nil
        viewModel.isComposingIME = false
    }

    @ViewBuilder
    private var searchSuggestions: some View {
        switch viewModel.scope {
        case .keyword:
            ForEach(viewModel.keywordSuggestions, id: \.self) { keyword in
                Label(keyword, systemImage: "clock.arrow.circlepath")
                    .searchCompletion(keyword)
            }
        case .tag:
            switch viewModel.tagSuggestions {
            case .loading:
                HStack {
                    ProgressView()
                    Text(verbatim: viewModel.trimmedQuery)
                        .foregroundStyle(.secondary)
                }
            case .success(let tags):
                ForEach(tags) { tag in
                    tagSuggestionRow(tag)
                        .searchCompletion(tag)
                }
            case .empty:
                Text(.searchTagsEmpty)
                    .foregroundStyle(.secondary)
            case .error(let message):
                Text(message)
                    .foregroundStyle(.secondary)
            case .idle:
                EmptyView()
            }
        }
    }

    private func tagSuggestionRow(_ tag: VideoTag) -> some View {
        let name = tag.displayName(locale: locale)
        return Label {
            VStack(alignment: .leading) {
                Text(verbatim: name)
                if let original = tag.originalName, original != name {
                    Text(verbatim: original)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: "tag")
        }
    }
}

extension SearchMode {
    fileprivate var title: LocalizedStringResource {
        switch self {
        case .keyword: .searchScopeKeyword
        case .tag: .searchScopeTag
        }
    }
}
