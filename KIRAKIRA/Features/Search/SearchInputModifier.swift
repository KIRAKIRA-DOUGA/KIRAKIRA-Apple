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
            .onChange(of: viewModel.submissionID) {
                if viewModel.showsResults {
                    isSearchPresented = true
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
            if !viewModel.keywordSuggestions.isEmpty {
                Section {
                    ForEach(viewModel.keywordSuggestions, id: \.self) { keyword in
                        Label {
                            Text(verbatim: keyword)
                                .foregroundStyle(Color(.label))
                        } icon: {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(Color(.secondaryLabel))
                        }
                        .searchCompletion(keyword)
                    }
                }
                .listSectionSeparator(.hidden)
            }
        case .tag:
            switch viewModel.tagSuggestions {
            case .loading:
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, 32)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            case .success(let tags):
                Section {
                    ForEach(tags) { tag in
                        tagSuggestionRow(tag)
                            .searchCompletion(tag)
                    }
                }
                .listSectionSeparator(.hidden)
            case .empty:
                ContentUnavailableView(.searchTagsEmpty, systemImage: "tag")
                    .padding(.vertical, 32)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            case .error(let message):
                ContentUnavailableView {
                    Label(message, systemImage: "xmark.octagon.fill")
                        .symbolRenderingMode(.multicolor)
                }
                .padding(.vertical, 32)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            case .idle:
                if !viewModel.recentTagSuggestions.isEmpty {
                    Section {
                        ForEach(viewModel.recentTagSuggestions) { tag in
                            tagSuggestionRow(tag, systemImage: "clock.arrow.circlepath")
                                .searchCompletion(tag)
                        }
                    }
                    .listSectionSeparator(.hidden)
                }
            }
        }
    }

    private func tagSuggestionRow(_ tag: VideoTag, systemImage: String = "tag") -> some View {
        let name = tag.displayName(locale: locale)
        return Label {
            VStack(alignment: .leading) {
                Text(verbatim: name)
                    .foregroundStyle(Color(.label))
                if let original = tag.originalName, original != name {
                    Text(verbatim: original)
                        .font(.footnote)
                        .foregroundStyle(Color(.secondaryLabel))
                }
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Color(.secondaryLabel))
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
