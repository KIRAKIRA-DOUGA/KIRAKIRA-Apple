import SwiftUI

struct SettingsBlockingView: View {
    let model: SettingsBlockingViewModel

    var body: some View {
        Group {
            if !model.isCurrentSession {
                LoadingView()
            } else if !model.isSignedIn {
                BlockingSignedOutView()
            } else if let counts = model.displayedCounts {
                BlockingOverviewList(counts: counts, refresh: model.load)
                    .id(model.revision)
            } else if let error = model.state.errorMessage {
                ErrorView(errorMessage: error)
                    .refreshable { await model.load() }
            } else {
                LoadingView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(.settingsBlockAndHide)
        .task(id: model.sessionID) { await model.loadIfNeeded() }
        .onChange(of: model.message) { _, message in
            if let message, model.isCurrentSession, model.isSignedIn {
                ToastManager.shared.show(message, style: .error)
            }
            model.clearMessage()
        }
        .onDisappear { model.disappear() }
    }
}

private struct BlockingOverviewList: View {
    let counts: BlockingCounts
    let refresh: () async -> Void

    var body: some View {
        List {
            Section(.blockingUsers) {
                categoryRow(.block)
                categoryRow(.hide)
            }
            Section(.blockingContent) {
                categoryRow(.tag)
                categoryRow(.keyword)
                categoryRow(.regex)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .scrollBounceBehavior(.always, axes: .vertical)
        .refreshable { await refresh() }
    }

    private func categoryRow(_ category: BlockingRuleCategory) -> some View {
        NavigationLink(value: SettingsPath.blockingRules(category)) {
            LabeledContent {
                Text(counts.values[category] ?? 0, format: .number)
                    .foregroundStyle(.secondary)
            } label: {
                Label(category.title, systemImage: category.systemImage)
            }
        }
    }
}

struct BlockingSignedOutView: View {
    var body: some View {
        ContentUnavailableView {
            Label(.logIn, systemImage: "person.crop.circle.badge.exclamationmark")
        }
    }
}

extension BlockingRuleCategory {
    var title: LocalizedStringResource {
        switch self {
        case .block: .blockingBlock
        case .hide: .blockingHide
        case .tag: .blockingTag
        case .keyword: .blockingKeyword
        case .regex: .blockingRegex
        }
    }

    var systemImage: String {
        switch self {
        case .block: "person.crop.circle.badge.xmark"
        case .hide: "eye.slash"
        case .tag: "tag"
        case .keyword: "text.word.spacing"
        case .regex: "curlybraces"
        }
    }
}

// MARK: - Previews

private struct BlockingSettingsPreview: View {
    @State private var model: SettingsBlockingViewModel

    init(rules: [BlockingRule] = []) {
        model = SettingsBlockingViewModel(
            service: BlockingPreviewService(rules: rules), session: BlockingPreviewSession()
        )
    }

    var body: some View {
        NavigationStack {
            SettingsBlockingView(model: model)
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: SettingsPath.self) { route in
                    if case .blockingRules(let category) = route {
                        SettingsBlockingRulesView(model: model.rulesModel(for: category))
                            .onAppear { model.disappear() }
                    }
                }
        }
    }
}

private final class BlockingPreviewSession: BlockingSessionProviding {
    let sessionID = UUID()
    let credentials: Credentials? = Credentials(
        email: "blocking-preview@example.invalid", token: "preview-only", uid: 1_000, uuid: "blocking-preview"
    )
}

private final class BlockingPreviewService: BlockingSettingsServiceProtocol {
    private var rules: [BlockingRuleCategory: [BlockingRule]]
    private var tags: [String: BlockingTag] = [:]

    init(rules: [BlockingRule]) {
        self.rules = Dictionary(grouping: rules, by: \.category)
    }

    func load(category: BlockingRuleCategory, page: Int, pageSize: Int, credentials: Credentials) async throws -> BlockingRulePage {
        let entries = rules[category, default: []]
        let visible = page == 0 ? entries : Array(entries.dropFirst((page - 1) * pageSize).prefix(pageSize))
        return BlockingRulePage(entries: visible, total: entries.count, page: page)
    }

    func change(category: BlockingRuleCategory, target: String, removing: Bool, credentials: Credentials) async throws -> BlockingMutationResult {
        try await Task.sleep(for: .seconds(1))
        try Task.checkCancellation()
        if removing {
            rules[category, default: []].removeAll { $0.target == target }
        } else {
            let user = (category.isUser ? Int(target) : nil).map(previewUser)
            let tag = category == .tag ? tags.values.first { String($0.tagId) == target } : nil
            let rule = BlockingRule(
                category: category, value: target, createdAt: .now,
                uid: user?.uid, username: user?.username, tag: tag
            )
            rules[category, default: []].insert(rule, at: 0)
        }
        return .confirmed
    }

    func lookupUser(uid: Int, credentials: Credentials) async throws -> BlockingUser {
        try await Task.sleep(for: .milliseconds(400))
        return previewUser(uid)
    }

    func searchTags(query: String, credentials: Credentials) async throws -> [BlockingTag] {
        try await Task.sleep(for: .milliseconds(400))
        try Task.checkCancellation()
        if let tag = tags[query] { return [tag] }
        let tag = BlockingTag(tagId: tags.count + 1, tagNameList: [
            .init(lang: "und", tagName: [.init(name: query, isDefault: true, isOriginalTagName: true)]),
        ])
        tags[query] = tag
        return [tag]
    }

    private func previewUser(_ uid: Int) -> BlockingUser {
        BlockingUser(uid: uid, username: "preview-user-\(uid)")
    }
}

#Preview("新增屏蔽规则 · 中文") {
    BlockingSettingsPreview(rules: [
        BlockingRule(category: .block, value: "7", createdAt: .distantPast, uid: 7, username: "preview-user-7"),
        BlockingRule(category: .keyword, value: "示例关键词", createdAt: .distantPast),
    ])
    .environment(\.locale, Locale(identifier: "zh-Hans"))
}

#Preview("Add Blocking Rules · English · Large Type") {
    BlockingSettingsPreview()
        .environment(\.locale, Locale(identifier: "en"))
        .environment(\.dynamicTypeSize, .accessibility3)
        .preferredColorScheme(.dark)
}
