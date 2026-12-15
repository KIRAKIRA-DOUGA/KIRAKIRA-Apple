import PhotosUI
import SwiftUI

struct SettingsProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: SettingsProfileViewModel
    @State private var discard = false
    @State private var photo: PhotosPickerItem?
    @State private var crop: AvatarSource?

    init(services: AppServices) {
        model = SettingsProfileViewModel(auth: services.auth, api: services.apiService)
    }

    var body: some View {
        let operation = model.operation
        editor
            .navigationTitle(.settingsProfile)
            .modifier(
                AccountEditProtection(operation: operation, retry: model.pending == nil ? nil : { model.retry() })
            )
            .preference(key: SettingsEditingPreferenceKey.self, value: model.dirty)
            .navigationBarBackButtonHidden(model.dirty || operation.writing)
            .interactiveDismissDisabled(model.dirty || operation.writing)
            .toolbar {
                if model.dirty && !operation.writing {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .cancel) {
                            discard = true
                        } label: {
                            Text(.actionCancel)
                        }
                        .confirmationDialog(
                            .discardChangesDescription, isPresented: $discard, titleVisibility: .visible
                        ) {
                            Button(.discardChanges, role: .destructive) { dismiss() }
                            Button(.actionCancel, role: .cancel) {}
                        }
                    }
                }
            }
            .task { await model.load() }
            .onChange(of: model.finished) { if model.finished { dismiss() } }
            .task(id: photo) { await selectPhoto(photo) }
            .sheet(item: $crop) { source in
                AvatarCropView(image: source.image) { model.jpeg = $0 }
            }
    }

    private func selectPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        let data = try? await item.loadTransferable(type: Data.self)
        guard model.operation.current, item == photo else { return }
        photo = nil
        guard let data, let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else {
            model.operation.error = String(localized: .profilePictureError)
            return
        }
        crop = AvatarSource(image: image)
    }

    @ViewBuilder private var editor: some View {
        @Bindable var model = model
        let operation = model.operation
        Group {
            if let draft = Binding<ProfileDraft>($model.draft) {
                let jpeg = model.jpeg
                Form {
                    Section {
                        PhotosPicker(selection: $photo, matching: .images) {
                            VStack(spacing: 8) {
                                Group {
                                    if let data = jpeg, let image = UIImage(data: data) {
                                        Image(uiImage: image).resizable().clipShape(Circle())
                                    } else {
                                        UserAvatarView(imageId: draft.wrappedValue.avatar)
                                    }
                                }
                                .frame(width: 96, height: 96)
                                Text(.profileAvatar)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }.listRowBackground(Color.clear)
                    ProfileFields(draft: draft, tag: $model.tag, originalGender: model.state.value?.gender ?? "")
                }
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .disabled(operation.busy || model.pending != nil)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        if operation.busy {
                            ProgressView().accessibilityLabel(Text(.accountWorking))
                        } else if model.pending != nil {
                            Button(.accountSync, systemImage: "arrow.clockwise", action: model.retry)
                        } else {
                            Button(.actionOk, systemImage: "checkmark", role: .confirm, action: model.save)
                                .disabled(
                                    !model.dirty || !draft.wrappedValue.validNames
                                        || draft.wrappedValue.signature.utf16.count > 200)
                        }
                    }
                }
            } else if let message = model.state.errorMessage {
                ErrorView(errorMessage: message).refreshable { await model.load() }
            } else {
                LoadingView()
            }
        }
    }
}

private struct ProfileFields: View {
    @Binding var draft: ProfileDraft
    @Binding var tag: String
    let originalGender: String

    var body: some View {
        Section {
            TextField(.settingsProfileUsername, text: $draft.username)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField(.settingsProfileNickname, text: $draft.userNickname)
        } footer: {
            if !draft.validNames { Text(.profileNameRule) }
        }
        Section {
            TextField(.settingsProfileBio, text: $draft.signature, axis: .vertical)
        } footer: {
            Text(verbatim: "\(draft.signature.utf16.count) / 200")
                .foregroundStyle(draft.signature.utf16.count > 200 ? .red : .secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        Section {
            Picker(.profileGender, selection: $draft.gender) {
                Text(.profileUnset).tag("")
                Text(.profileMale).tag("male")
                Text(.profileFemale).tag("female")
                Text(.profileOther).tag("other")
                if !["", "male", "female", "other"].contains(originalGender) {
                    Text(verbatim: originalGender).tag(originalGender)
                }
            }
            ProfileBirthdayRow(value: $draft.userBirthday)
        }
        Section(.profileLabels) {
            ForEach(draft.label) { item in Text(verbatim: item.labelName) }
                .onDelete { draft.label.remove(atOffsets: $0) }
            HStack {
                TextField(.profileAddLabel, text: $tag).onSubmit(addTag)
                Button(.profileAddLabel, systemImage: "plus.circle.fill", action: addTag)
                    .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(tag.isEmpty)
            }
        }
    }

    private func addTag() {
        draft.addTag(tag)
        tag = ""
    }
}

extension ProfileBirthday {
    fileprivate func formatted(locale: Locale, as identifier: Calendar.Identifier? = nil) -> String {
        date.formatted(
            Date.FormatStyle(
                date: .long, time: .omitted, locale: locale, calendar: Calendar(identifier: identifier ?? calendar)))
    }
}

private struct ProfileBirthdayRow: View {
    @Binding var value: String
    @Environment(\.locale) private var locale
    @State private var showingPicker = false

    var body: some View {
        Button {
            showingPicker = true
        } label: {
            LabeledContent {
                if let birthday = ProfileBirthday(value) {
                    Text(verbatim: birthday.formatted(locale: locale))
                } else {
                    Text(.profileUnset)
                }
            } label: {
                Text(.settingsProfileBirthday)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingPicker) {
            ProfileBirthdayPicker(value: $value)
        }
    }
}

private struct ProfileBirthdayPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Binding private var value: String
    @State private var selection: ProfileBirthday
    @State private var contentHeight: CGFloat = 0

    init(value: Binding<String>) {
        _value = value
        var birthday = ProfileBirthday(value.wrappedValue) ?? ProfileBirthday()
        let range = ProfileBirthday.range
        birthday.date = min(max(birthday.date, range.lowerBound), range.upperBound)
        selection = birthday
    }

    private var pickerLocale: Locale {
        var components = Locale.Components(locale: locale)
        components.calendar = selection.calendar
        return Locale(components: components)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    Picker(.profileCalendar, selection: $selection.calendar) {
                        Text(.profileGregorian).tag(Calendar.Identifier.gregorian)
                        Text(.profileLunar).tag(Calendar.Identifier.chinese)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    DatePicker(
                        .settingsProfileBirthday, selection: $selection.date, in: ProfileBirthday.range,
                        displayedComponents: .date
                    )
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .environment(\.locale, pickerLocale)
                    .environment(\.calendar, Calendar(identifier: selection.calendar))
                    .id(selection.calendar)

                    if !value.isEmpty {
                        Button(role: .destructive) {
                            value = ""
                            dismiss()
                        } label: {
                            Text(.profileClearBirthday)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                    }
                }
                .padding(.top, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentSize.height + geometry.contentInsets.top
            } action: { _, height in
                contentHeight = height
            }
            .navigationTitle(.settingsProfileBirthday)
            .navigationSubtitle(
                Text(verbatim: selection.calendar == .chinese ? selection.formatted(locale: locale, as: .gregorian) : "")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.actionCancel, systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(.actionDone, systemImage: "checkmark", role: .confirm) {
                        value = selection.encoded(preserving: value)
                        dismiss()
                    }
                }
            }
        }
        .presentationSizing(.form.fitted(horizontal: false, vertical: true))
        .presentationDetents([contentHeight > 0 ? .height(contentHeight) : .medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct AvatarSource: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct AvatarCropView: View {
    let image: UIImage
    let save: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var turns = 0
    @State private var zoom = 1.0
    @State private var offset = CGSize.zero
    @GestureState private var drag = CGSize.zero
    private let side: CGFloat = 256
    private var scale: CGFloat { side / min(image.size.width, image.size.height) * zoom }
    private var position: CGSize {
        bounded(CGSize(width: offset.width + drag.width, height: offset.height + drag.height))
    }
    private func bounded(_ proposed: CGSize) -> CGSize {
        let size = image.size
        let x = ((turns.isMultiple(of: 2) ? size.width : size.height) * scale - side) / 2
        let y = ((turns.isMultiple(of: 2) ? size.height : size.width) * scale - side) / 2
        return CGSize(width: min(x, max(-x, proposed.width)), height: min(y, max(-y, proposed.height)))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Image(uiImage: image).resizable()
                    .frame(width: image.size.width * scale, height: image.size.height * scale)
                    .rotationEffect(.degrees(Double(turns) * 90))
                    .offset(position)
                    .frame(width: side, height: side).clipShape(Circle()).contentShape(Circle())
                    .gesture(
                        DragGesture().updating($drag) { value, state, _ in state = value.translation }
                            .onEnded { value in
                                offset = bounded(
                                    CGSize(
                                        width: offset.width + value.translation.width,
                                        height: offset.height + value.translation.height))
                            })
                Slider(value: $zoom, in: 1...4) { Text(.profileCrop) }.padding()
                Button(.profileRotate, systemImage: "rotate.right") {
                    turns += 1
                    offset = .zero
                }
            }
            .navigationTitle(.profileCrop)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(.actionCancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(.actionDone, action: finish) }
            }
        }
    }

    private func finish() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let data = renderer.jpegData(withCompressionQuality: 0.9) { context in
            context.cgContext.translateBy(x: side / 2 + position.width, y: side / 2 + position.height)
            context.cgContext.rotate(by: CGFloat(turns) * .pi / 2)
            context.cgContext.scaleBy(x: scale, y: scale)
            image.draw(at: CGPoint(x: -image.size.width / 2, y: -image.size.height / 2))
        }
        save(data)
        dismiss()
    }
}
