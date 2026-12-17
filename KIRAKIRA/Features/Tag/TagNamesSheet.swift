import SwiftUI

/// Tag names are read-only, including for signed-in users.
struct TagNamesSheet: View {
    let tag: VideoTag
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            List {
                if tag.tagNameList.isEmpty {
                    Text(.tagNamesEmpty).foregroundStyle(.secondary)
                }
                ForEach(Array(tag.tagNameList.enumerated()), id: \.offset) { _, group in
                    Section {
                        if group.tagName.isEmpty {
                            Text(.tagNamesEmpty).foregroundStyle(.secondary)
                        }
                        ForEach(Array(group.tagName.enumerated()), id: \.offset) { _, name in
                            row(name)
                        }
                    } header: {
                        Text(verbatim: languageName(group.lang))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
            .navigationTitle(.tagNames)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ name: VideoTag.Name) -> some View {
        let trimmed = name.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return LabeledContent {
            layout {
                if name.isDefault { Text(.tagDefaultName) }
                if name.isOriginalTagName { Text(.tagOriginalName) }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        } label: {
            if trimmed.isEmpty {
                Text(.tagNameMissing).foregroundStyle(.secondary)
            } else {
                Text(verbatim: trimmed).textSelection(.enabled)
            }
        }
    }

    private func languageName(_ code: String) -> String {
        switch code.lowercased() {
        case "other": String(localized: .tagOtherLanguage)
        case "zhs": locale.localizedString(forIdentifier: "zh-Hans") ?? code
        case "zht": locale.localizedString(forIdentifier: "zh-Hant") ?? code
        default: locale.localizedString(forIdentifier: code) ?? code
        }
    }
}

#Preview {
    TagNamesSheet(tag: VideoTag(tagId: 1, tagNameList: [
        .init(lang: "zhs", tagName: [.init(name: "我的世界", isDefault: true), .init(name: "麦块"), .init(name: "当个创世神")]),
        .init(lang: "en", tagName: [.init(name: "Minecraft", isDefault: true, isOriginalTagName: true), .init(name: "MC")]),
    ]))
}
