import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct SettingsBlockingRulesViewModelTests {
    private func rule(_ value: String, category: BlockingRuleCategory = .keyword, uid: Int? = nil) -> BlockingRule {
        BlockingRule(category: category, value: value, createdAt: Date(timeIntervalSince1970: 1_700_000_000), uid: uid)
    }

    private func page(_ entries: [BlockingRule] = [], total: Int? = nil, number: Int = 1) -> BlockingRulePage {
        BlockingRulePage(entries: entries, total: total ?? entries.count, page: number)
    }

    private func makeModel(_ service: MockBlockingService, category: BlockingRuleCategory = .keyword,
                           session: MockBlockingSession? = nil) -> SettingsBlockingRulesViewModel {
        SettingsBlockingRulesViewModel(category: category, service: service, session: session ?? MockBlockingSession())
    }

    private func add(_ input: String, to model: SettingsBlockingRulesViewModel) {
        model.openEditor()
        model.inputChanged(input)
        model.submitEditor()
    }

    @Test

    func loadedEmptyCollectionEnablesAddButNotPagination() async {
        let service = MockBlockingService()
        let model = makeModel(service)
        #expect(!model.canAdd)
        await model.load()
        #expect(model.canAdd)
        #expect(!model.canLoadMore)
        #expect(service.reads.map(\.page) == [1])
        #expect(service.reads.map(\.pageSize) == [20])
    }

    @Test

    func paginationDeduplicatesAndFailureRetainsContentAndRetriesSamePage() async {
        let service = MockBlockingService()
        let first = rule("first")
        let second = rule("second")
        service.loadHandler = { _, _, _, _ in self.page([first], total: 4) }
        let model = makeModel(service)
        await model.load()
        service.loadHandler = { _, _, _, _ in throw URLError(.timedOut) }
        model.loadMore()
        await model.waitForOperations()
        #expect(model.state.value?.entries == [first])
        #expect(model.appendError != nil)
        #expect(model.canLoadMore)
        service.loadHandler = { _, page, _, _ in self.page([first, second], total: 4, number: page) }
        model.loadMore()
        await model.waitForOperations()
        #expect(model.state.value?.entries == [first, second])
        #expect(model.appendError == nil)
        #expect(service.reads.map(\.page) == [1, 2, 2])
        service.loadHandler = { _, page, _, _ in self.page([], total: 4, number: page) }
        model.loadMore()
        await model.waitForOperations()
        #expect(!model.canLoadMore)
        #expect(model.state.value?.entries == [first, second])
        #expect(service.reads.map(\.page) == [1, 2, 2, 3])
    }

    @Test

    func refreshSuccessAndSessionTransitionClearPreviousAppendError() async {
        let service = MockBlockingService()
        let session = MockBlockingSession()
        let first = (1...20).map { rule("server-\($0)") }
        service.loadHandler = { _, page, _, _ in self.page(first, total: 40, number: page) }
        let model = makeModel(service, session: session)
        await model.load()
        service.loadHandler = { _, _, _, _ in throw URLError(.timedOut) }
        model.loadMore()
        await model.waitForOperations()
        #expect(model.appendError != nil)
        #expect(model.state.value?.entries == first)

        let refreshed = Array(first.prefix(10))
        service.loadHandler = { _, page, _, _ in self.page(refreshed, total: 10, number: page) }
        await model.load()
        #expect(model.state.value?.entries == refreshed)
        #expect(model.state.value?.total == 10)
        #expect(model.appendError == nil)
        #expect(!model.canLoadMore)

        service.loadHandler = { _, page, _, _ in self.page(first, total: 40, number: page) }
        await model.load()
        service.loadHandler = { _, _, _, _ in throw URLError(.timedOut) }
        model.loadMore()
        await model.waitForOperations()
        #expect(model.appendError != nil)
        session.transition(to: nil)
        model.synchronizeSession()
        #expect(model.appendError == nil)
        #expect(model.state.value == nil)
        #expect(!model.canLoadMore)
        #expect(service.reads.map(\.page) == [1, 2, 1, 1, 2])
        #expect(service.writes.isEmpty)
    }

    @Test

    func paginationDoesNotOverlapAnotherAppendOrRefresh() async {
        let gate = BlockingAsyncGate<BlockingRulePage>()
        let service = MockBlockingService()
        service.loadHandler = { _, _, _, _ in self.page([self.rule("first")], total: 3) }
        let model = makeModel(service)
        await model.load()
        service.loadHandler = { _, _, _, _ in try await gate.value() }
        model.loadMore()
        await gate.waitUntilStarted()
        model.loadMore()
        await model.load()
        #expect(service.reads.count == 2)
        #expect(model.isAppending)
        #expect(!model.canAdd)
        gate.resume(.success(page([rule("second")], total: 3, number: 2)))
        await model.waitForOperations()
        #expect(!model.isAppending)
    }

    @Test

    func userRemovalUsesUIDNeverStoredUUIDAndMissingUIDCannotRemove() async {
        for category in [BlockingRuleCategory.block, .hide] {
            let service = MockBlockingService()
            let valid = rule("stored-user-uuid", category: category, uid: 42)
            let legacy = rule("other-uuid-without-uid", category: category)
            service.loadHandler = { _, _, _, _ in self.page([valid, legacy]) }
            let model = makeModel(service, category: category)
            await model.load()
            #expect(!model.canRemove(legacy))
            model.remove(legacy)
            #expect(service.writes.isEmpty)
            service.loadHandler = { _, page, _, _ in self.page([], number: page) }
            model.remove(valid)
            await model.waitForOperations()
            #expect(service.writes == [.init(category: category, target: "42", removing: true, uid: 1)])
            #expect(service.reads.map(\.page) == [1, 1])
            #expect(model.state.value?.entries == [])
            #expect(model.successID != nil)
        }
    }

    @Test

    func textLimitCountsUTF16RatherThanCharactersForKeywordAndRegex() async {
        for category in [BlockingRuleCategory.keyword, .regex] {
            let service = MockBlockingService()
            let model = makeModel(service, category: category)
            await model.load()
            model.openEditor()
            model.inputChanged(String(repeating: "😀", count: 16))
            model.submitEditor()
            await model.waitForOperations()
            #expect(model.editor?.error != nil)
            #expect(service.writes.isEmpty)
            let limit = String(repeating: "😀", count: 15)
            model.inputChanged(" \n\(limit) \n")
            model.submitEditor()
            await model.waitForOperations()
            #expect(service.writes.map(\.target) == [limit])
            #expect(model.successID != nil)
        }
    }

    @Test

    func invalidAndSelfUIDNeverLookupOrWrite() async {
        let service = MockBlockingService()
        let model = makeModel(service, category: .block)
        await model.load()
        model.openEditor()
        for input in ["", "0", "-1", "+42", "9007199254740992", "not-a-uid", "1"] {
            model.inputChanged(input)
            model.submitEditor()
            await model.waitForOperations()
            #expect(model.editor?.error != nil)
        }
        #expect(service.lookupUIDs.isEmpty)
        #expect(service.writes.isEmpty)
    }

    @Test

    func userMustPreviewMatchingLookupBeforeWrite() async {
        let service = MockBlockingService()
        let model = makeModel(service, category: .block)
        await model.load()
        add("42", to: model)
        await model.waitForOperations()
        #expect(service.lookupUIDs == [42])
        #expect(model.editor?.profile?.uid == 42)
        #expect(service.writes.isEmpty)
        model.submitEditor()
        await model.waitForOperations()
        #expect(service.writes.map(\.target) == ["42"])
    }

    @Test

    func tagSearchRequiresSelectionAndOnlyAcceptsReturnedTags() async {
        let service = MockBlockingService()
        let found = VideoTag(tagId: 42, tagNameList: [])
        service.searchHandler = { _, _ in [found] }
        let model = makeModel(service, category: .tag)
        await model.load()
        add("tag query", to: model)
        await model.waitForOperations()
        #expect(service.searchQueries == ["tag query"])
        #expect(service.writes.isEmpty)
        model.selectTag(VideoTag(tagId: 99, tagNameList: []))
        #expect(service.writes.isEmpty)
        model.selectTag(found)
        await model.waitForOperations()
        #expect(service.writes.map(\.target) == ["42"])
    }

    @Test

    func confirmedWriteReconcilesExactlyOnceAndKeepsSuccessWhenReadFails() async {
        let service = MockBlockingService()
        let model = makeModel(service)
        await model.load()
        service.loadHandler = { _, _, _, _ in throw URLError(.timedOut) }
        add("confirmed", to: model)
        await model.waitForOperations()
        #expect(service.writes.count == 1)
        #expect(service.reads.map(\.page) == [1, 1])
        #expect(model.state.value?.entries.map(\.target) == ["confirmed"])
        #expect(model.state.value?.total == 1)
        #expect(model.successID != nil)
        #expect(model.message != nil)
        #expect(!model.showConfirmationError)
        #expect(model.canAdd)
    }

    @Test

    func confirmedRemovalRestartsPaginationAfterSynchronizationFailureOrCancellation() async {
        let failures: [Error] = [URLError(.timedOut), CancellationError()]
        for failure in failures {
            let service = MockBlockingService()
            let original = (1...40).map { rule("server-\($0)") }
            let firstPage = Array(original.prefix(20))
            service.loadHandler = { _, page, _, _ in self.page(firstPage, total: 40, number: page) }
            let model = makeModel(service)
            await model.load()
            let synchronization = BlockingAsyncGate<BlockingRulePage>()
            service.loadHandler = { _, _, _, _ in try await synchronization.value() }
            model.remove(original[0])
            await synchronization.waitUntilStarted()
            let success = model.successID
            #expect(success != nil)
            #expect(!model.isWriting)
            synchronization.resume(.failure(failure))
            await model.waitForOperations()
            #expect(model.state.value?.entries == Array(firstPage.dropFirst()))
            #expect(model.state.value?.total == 39)
            #expect(model.successID == success)
            #expect(!model.showConfirmationError)
            #expect(model.canLoadMore)
            #expect(service.reads.map(\.page) == [1, 1])

            // Deletion shifts original item 21 onto page one. Skipping directly to page
            // two would permanently lose it from the pre-deletion pagination chain.
            let restartedFirst = Array(original[1...20])
            let restartedSecond = Array(original[21...39])
            service.loadHandler = { _, page, _, _ in
                self.page(page == 1 ? restartedFirst : restartedSecond, total: 39, number: page)
            }
            model.loadMore()
            await model.waitForOperations()
            #expect(service.reads.map(\.page) == [1, 1, 1])
            #expect(model.state.value?.entries == restartedFirst)
            #expect(model.state.value?.entries.contains(original[20]) == true)
            #expect(model.successID == success)
            #expect(model.canLoadMore)

            model.loadMore()
            await model.waitForOperations()
            #expect(service.reads.map(\.page) == [1, 1, 1, 2])
            #expect(model.state.value?.entries == Array(original.dropFirst()))
            #expect(model.state.value?.entries.filter { $0.id == original[20].id }.count == 1)
            #expect(model.state.value?.total == 39)
            #expect(model.successID == success)
            #expect(!model.canLoadMore)
            #expect(service.writes == [.init(category: .keyword, target: original[0].value, removing: true, uid: 1)])
        }
    }

    @Test

    func confirmedWriteOverlaySurvivesStaleCompleteReadAndLaterRefresh() async {
        let service = MockBlockingService()
        let model = makeModel(service)
        await model.load()
        add("confirmed", to: model)
        await model.waitForOperations()
        #expect(model.state.value?.entries.map(\.target) == ["confirmed"])
        #expect(model.state.value?.total == 1)
        await model.load()
        #expect(model.state.value?.entries.map(\.target) == ["confirmed"])
        #expect(model.state.value?.total == 1)
        #expect(service.writes.count == 1)
        #expect(service.reads.map(\.page) == [1, 1, 1])
    }

    @Test

    func refreshUsesServerTotalOnceConfirmedAdditionAppearsInReadModel() async {
        let service = MockBlockingService()
        let model = makeModel(service)
        await model.load()
        // The confirmed write's first synchronization is stale, so its overlay is needed.
        add("confirmed", to: model)
        await model.waitForOperations()
        #expect(model.state.value?.total == 1)
        service.loadHandler = { _, page, _, _ in
            self.page([self.rule("confirmed"), self.rule("another-server-rule")], number: page)
        }
        await model.load()
        #expect(model.state.value?.entries.count == 2)
        // A stale overlay estimate must not override the caught-up server total.
        #expect(model.state.value?.total == 2)
        #expect(service.writes.count == 1)
    }

    @Test

    func staleAdditionCountDoesNotTruncatePaginationWhenServerTotalGrowsToSixty() async {
        let service = MockBlockingService()
        let first = (0..<20).map { rule("server-\($0)") }
        service.loadHandler = { _, page, _, _ in self.page(first, total: 20, number: page) }
        let model = makeModel(service)
        await model.load()
        add("confirmed", to: model)
        await model.waitForOperations()
        #expect(model.state.value?.total == 21)
        #expect(service.reads.map(\.page) == [1, 1])
        service.loadHandler = { _, page, _, _ in
            switch page {
            case 1: return self.page(first, total: 60, number: page)
            case 2: return self.page((20..<40).map { self.rule("server-\($0)") }, total: 60, number: page)
            default:
                return self.page((40..<59).map { self.rule("server-\($0)") } + [self.rule("confirmed")], total: 60, number: page)
            }
        }
        await model.load()
        #expect(model.state.value?.total == 60)
        #expect(model.canLoadMore)
        model.loadMore()
        await model.waitForOperations()
        #expect(model.state.value?.entries.count == 41)
        #expect(model.state.value?.total == 60)
        #expect(model.canLoadMore, "Pagination must follow the raw server total, not the old estimate of 21")
        model.loadMore()
        await model.waitForOperations()
        #expect(model.state.value?.entries.count == 60)
        #expect(model.state.value?.entries.filter { $0.target == "confirmed" }.count == 1)
        #expect(model.state.value?.total == 60)
        #expect(!model.canLoadMore)
        #expect(service.reads.map(\.page) == [1, 1, 1, 2, 3])
        #expect(service.writes.count == 1)
    }

    @Test

    func removalOverlaySurvivesPartialAbsenceUntilCompleteSnapshotRetiresIt() async {
        let service = MockBlockingService()
        let victim = rule("removed")
        let first = (1..<20).map { rule("server-\($0)") }
        service.loadHandler = { _, page, _, _ in self.page([victim] + first, total: 40, number: page) }
        let model = makeModel(service)
        await model.load()
        let partial = (1...20).map { rule("server-\($0)") }
        service.loadHandler = { _, page, _, _ in self.page(partial, total: 40, number: page) }
        model.remove(victim)
        await model.waitForOperations()
        #expect(model.state.value?.total == 39)
        #expect(model.canLoadMore)
        // A later partial page can still contain the stale removed target.
        service.loadHandler = { _, page, _, _ in
            self.page([victim] + (21..<30).map { self.rule("server-\($0)") }, total: 40, number: page)
        }
        model.loadMore()
        await model.waitForOperations()
        #expect(!(model.state.value?.entries.contains(victim) == true))
        #expect(model.canLoadMore)
        // Other clients remove enough rules for a complete snapshot to fit on page one.
        let complete = (1..<11).map { rule("server-\($0)") }
        service.loadHandler = { _, page, _, _ in self.page(complete, number: page) }
        await model.load()
        #expect(model.state.value?.total == 10)
        // Once a complete absence retires the overlay, a later external re-add is visible.
        service.loadHandler = { _, page, _, _ in self.page([victim] + complete, number: page) }
        await model.load()
        #expect(model.state.value?.entries.contains(victim) == true)
        #expect(model.state.value?.total == 11)
        #expect(service.reads.map(\.page) == [1, 1, 2, 1, 1])
        #expect(service.writes.count == 1)
    }

    @Test

    func invalidTextSnapshotCannotConfirmRemovalEvenWithMatchingCount() async {
        let invalidValues = [String(repeating: "a", count: 31), String(repeating: "😀", count: 15) + "a", " \n\t"]
        for category in [BlockingRuleCategory.keyword, .regex] {
            for invalid in invalidValues {
                let service = MockBlockingService()
                service.changeHandler = { _, _, _, _ in .unconfirmed }
                let original = rule("valid", category: category)
                service.loadHandler = { _, page, _, _ in self.page([original], number: page) }
                let model = makeModel(service, category: category)
                await model.load()
                service.loadHandler = { _, page, _, _ in
                    self.page([self.rule(invalid, category: category)], number: page)
                }
                model.remove(original)
                await model.waitForOperations()
                #expect(model.state.value?.entries == [original])
                #expect(model.showConfirmationError)
                #expect(!model.canAdd)
                #expect(model.successID == nil)
                #expect(service.reads.map(\.page) == [1, 0])
                service.loadHandler = { _, page, _, _ in self.page([], number: page) }
                model.retryConfirmation()
                await model.waitForOperations()
                #expect(model.canAdd)
                #expect(model.successID != nil)
                #expect(service.reads.map(\.page) == [1, 0, 0])
                #expect(service.writes.count == 1)
            }
        }
    }

    @Test

    func unconfirmedMatchingSnapshotSucceedsAfterExactlyOneFullRead() async {
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        let model = makeModel(service)
        await model.load()
        service.loadHandler = { _, page, _, _ in self.page([self.rule("new")], number: page) }
        add("new", to: model)
        await model.waitForOperations()
        #expect(service.reads.map(\.page) == [1, 0])
        #expect(service.writes.count == 1)
        #expect(model.successID != nil)
        #expect(model.editor == nil)
        #expect(model.canAdd)
        #expect(!model.showConfirmationError)
    }

    @Test

    func unchangedSnapshotKeepsPendingAndRepeatedRetriesAreReadOnly() async {
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        let model = makeModel(service)
        await model.load()
        add("new", to: model)
        await model.waitForOperations()
        #expect(!model.canAdd)
        #expect(model.successID == nil)
        #expect(model.showConfirmationError)
        model.showConfirmationError = false
        model.submitEditor()
        #expect(service.writes.count == 1)
        service.loadHandler = { _, _, _, _ in throw URLError(.timedOut) }
        model.retryConfirmation()
        await model.waitForOperations()
        #expect(model.showConfirmationError)
        model.showConfirmationError = false
        model.retryConfirmation()
        await model.waitForOperations()
        #expect(model.showConfirmationError)
        #expect(service.writes.count == 1)
        #expect(service.reads.map(\.page) == [1, 0, 0, 0])
        service.loadHandler = { _, page, _, _ in self.page([self.rule("new")], number: page) }
        model.retryConfirmation()
        await model.waitForOperations()
        #expect(model.canAdd)
        #expect(!model.showConfirmationError)
        #expect(model.successID != nil)
        #expect(service.writes.count == 1)
        #expect(service.reads.map(\.page) == [1, 0, 0, 0, 0])
    }

    @Test

    func incompleteCountCannotConfirmAdditionEvenWhenTargetAppears() async {
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        let original = rule("old")
        service.loadHandler = { _, _, _, _ in self.page([original]) }
        let model = makeModel(service)
        await model.load()
        service.loadHandler = { _, _, _, _ in self.page([self.rule("new")], total: 2, number: 0) }
        add("new", to: model)
        await model.waitForOperations()
        #expect(model.state.value?.entries == [original])
        #expect(model.showConfirmationError)
        #expect(!model.canAdd)
        #expect(model.successID == nil)
        #expect(service.reads.map(\.page) == [1, 0])
        #expect(service.writes.count == 1)
    }

    @Test

    func incompleteCountCannotConfirmRemovalFromMissingTarget() async {
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        let original = rule("old")
        service.loadHandler = { _, _, _, _ in self.page([original]) }
        let model = makeModel(service)
        await model.load()
        service.loadHandler = { _, _, _, _ in self.page([], total: 1, number: 0) }
        model.remove(original)
        await model.waitForOperations()
        #expect(model.state.value?.entries == [original])
        #expect(model.showConfirmationError)
        #expect(!model.canAdd)
        #expect(model.successID == nil)
    }

    @Test

    func unconfirmedRemovalResolvesOnlyAfterCompleteAbsence() async {
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        let original = rule("old")
        service.loadHandler = { _, _, _, _ in self.page([original]) }
        let model = makeModel(service)
        await model.load()
        model.remove(original)
        await model.waitForOperations()
        #expect(model.showConfirmationError)
        #expect(model.successID == nil)
        service.loadHandler = { _, page, _, _ in self.page([], number: page) }
        model.retryConfirmation()
        await model.waitForOperations()
        #expect(model.state.value?.entries == [])
        #expect(model.successID != nil)
        #expect(model.canAdd)
        #expect(service.writes.count == 1)
        #expect(service.reads.map(\.page) == [1, 0, 0])
    }

    @Test

    func confirmedUserRulesUpdateSharedRelationshipWithoutAnotherWrite() async throws {
        for category in [BlockingRuleCategory.block, .hide] {
            let api = ControlledRelationshipAPI()
            let session = AuthSession(credentials: BlockingTestSupport.credentials)
            let relationships = RelationshipStore(apiService: api, session: session)
            let user = relationships.relationship(for: 42)
            relationships.seedUploader(uid: 42, isFollowing: true, isSelf: false, session: session.snapshot)
            let oldRevision = user.revision
            let service = MockBlockingService()
            let overview = SettingsBlockingViewModel(service: service, session: session, relationships: relationships)
            let model = overview.rulesModel(for: category)
            await model.load()
            add("42", to: model)
            await model.waitForOperations()
            model.submitEditor()
            #expect(user.isLoading)
            await model.waitForOperations()
            #expect(!user.isLoading)
            #expect(user.isBlocked == (category == .block))
            #expect(user.isHidden == (category == .hide))
            #expect(user.isFollowing == (category == .hide))
            #expect(user.revision > oldRevision)
            let added = try #require(model.state.value?.entries.first)

            // The stale sync omitted the addition. A full empty snapshot now confirms
            // the reverse operation and must retire that local addition as well.
            service.changeHandler = { _, _, _, _ in .unconfirmed }
            model.remove(added)
            await model.waitForOperations()
            #expect(!user.isBlocked && !user.isHidden)
            #expect(model.successID != nil)
            #expect(model.state.value?.entries == [])
            #expect(model.state.value?.total == 0)
            #expect(service.reads.map(\.page) == [1, 1, 0])
            #expect(service.writes.map(\.removing) == [false, true])
            #expect(await api.requestCount == 0)
        }
    }

    @Test
    func confirmedReadditionRetiresStaleRemovalOverlay() async {
        let service = MockBlockingService()
        let original = rule("repeat")
        service.loadHandler = { _, page, _, _ in self.page([original], number: page) }
        let model = makeModel(service)
        await model.load()
        model.remove(original)
        await model.waitForOperations()
        #expect(model.state.value?.entries == [])
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        add("repeat", to: model)
        await model.waitForOperations()
        #expect(model.state.value?.entries == [original])
        #expect(model.state.value?.total == 1)
        #expect(model.successID != nil)
        #expect(model.editor == nil)
        #expect(service.reads.map(\.page) == [1, 1, 0])
        #expect(service.writes.count == 2)
    }

    @Test
    func rejectedAndUnresolvedRulesDoNotPublishUntilConfirmed() async {
        let session = AuthSession(credentials: BlockingTestSupport.credentials)
        let relationships = RelationshipStore(apiService: ControlledRelationshipAPI(), session: session)
        let user = relationships.relationship(for: 42)
        let service = MockBlockingService()
        let model = SettingsBlockingRulesViewModel(
            category: .hide, service: service, session: session, relationships: relationships
        )
        await model.load()
        add("42", to: model)
        await model.waitForOperations()
        service.changeHandler = { _, _, _, _ in throw BlockingSettingsError.rejected }
        model.submitEditor()
        await model.waitForOperations()
        #expect(!user.isHidden && !user.isLoading)
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        model.submitEditor()
        await model.waitForOperations()
        #expect(model.showConfirmationError)
        #expect(!user.isHidden && !user.isLoading)

        let hidden = rule("server-uuid", category: .hide, uid: 42)
        service.loadHandler = { _, page, _, _ in self.page([hidden], number: page) }
        model.retryConfirmation()
        await model.waitForOperations()
        #expect(user.isHidden)
        relationships.seedUploader(uid: 42, isFollowing: true, isSelf: false, session: session.snapshot)
        #expect(user.isFollowing)
        #expect(service.writes.count == 2)
        #expect(service.reads.map(\.page) == [1, 0, 0])
    }

    @Test
    func sessionTransitionReleasesSharedRelationshipAndDiscardsLateWrite() async {
        let session = AuthSession(credentials: BlockingTestSupport.credentials)
        let relationships = RelationshipStore(apiService: ControlledRelationshipAPI(), session: session)
        let user = relationships.relationship(for: 42)
        let service = MockBlockingService()
        let gate = BlockingAsyncGate<BlockingMutationResult>()
        service.changeHandler = { _, _, _, _ in try await gate.value() }
        let model = SettingsBlockingRulesViewModel(
            category: .block, service: service, session: session, relationships: relationships
        )
        await model.load()
        add("42", to: model)
        await model.waitForOperations()
        model.submitEditor()
        await gate.waitUntilStarted()
        #expect(user.isLoading)
        let transition = Task {
            session.activate(BlockingTestSupport.credentials)
            model.synchronizeSession()
            #expect(!user.isLoading)
            gate.resume(.success(.confirmed))
        }
        await model.waitForOperations()
        await transition.value
        await model.load()
        #expect(!user.isBlocked)
        #expect(!relationships.relationship(for: 42).isBlocked)
        #expect(service.writes.count == 1)
    }

    @Test
    func definiteRejectionDoesNotReadOrLeavePending() async {
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in throw BlockingSettingsError.rejected }
        let model = makeModel(service)
        await model.load()
        add("rejected", to: model)
        await model.waitForOperations()
        #expect(model.editor?.error != nil)
        #expect(model.successID == nil)
        #expect(!model.showConfirmationError)
        #expect(model.canAdd)
        #expect(!model.canLoadMore)
        #expect(service.reads.map(\.page) == [1])
        #expect(service.writes.count == 1)
    }

    @Test

    func writingProtectionEndsBeforeReadOnlyConfirmationCompletes() async {
        let gate = BlockingAsyncGate<BlockingRulePage>()
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        let model = makeModel(service)
        await model.load()
        service.loadHandler = { _, _, _, _ in try await gate.value() }
        add("new", to: model)
        await gate.waitUntilStarted()
        #expect(!model.isWriting)
        #expect(model.isConfirming)
        #expect(!model.canAdd)
        gate.resume(.success(page([rule("new")], number: 0)))
        await model.waitForOperations()
        #expect(!model.isConfirming)
        #expect(model.canAdd)
    }

    @Test

    func initialAndRefreshCancellationDoNotShowErrors() async {
        let service = MockBlockingService()
        let model = makeModel(service)
        service.loadHandler = { _, _, _, _ in throw CancellationError() }
        await model.load()
        #expect(model.state.value == nil)
        #expect(model.state.errorMessage == nil)
        #expect(!model.state.isLoading)
        service.loadHandler = { _, _, _, _ in self.page([self.rule("loaded")]) }
        await model.load()
        let previous = model.state.value
        service.loadHandler = { _, _, _, _ in throw CancellationError() }
        await model.load()
        #expect(model.state.value == previous)
        #expect(model.message == nil)
        #expect(!model.showConfirmationError)
    }

    @Test

    func queuedWriteCancelledOnDisappearanceNeverReachesService() async {
        let service = MockBlockingService()
        let model = makeModel(service)
        await model.load()
        add("never sent", to: model)
        model.disappear()
        await model.waitForOperations()
        // A new structured read also verifies that no pending mutation was created.
        await model.load()
        #expect(service.writes.isEmpty)
        #expect(service.reads.map(\.page) == [1, 1])
        #expect(model.canAdd)
        #expect(!model.isWriting)
        #expect(model.successID == nil)
    }

    @Test

    func cancelledSentWriteReconcilesOnReentryWithoutAutomaticReplay() async {
        let gate = BlockingAsyncGate<BlockingMutationResult>()
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in try await gate.value() }
        let model = makeModel(service)
        await model.load()
        add("sent", to: model)
        await gate.waitUntilStarted()
        // The controller runs only after waitForOperations has captured the old task.
        let controller = Task {
            model.disappear()
            gate.resume(.success(.confirmed))
        }
        await model.waitForOperations()
        await controller.value
        #expect(model.successID == nil)
        #expect(model.message == nil)
        #expect(!model.showConfirmationError)
        service.loadHandler = { _, page, _, _ in self.page([self.rule("sent")], number: page) }
        await model.load()
        #expect(service.writes.count == 1)
        #expect(service.reads.map(\.page) == [1, 0])
        #expect(model.successID != nil)
        #expect(model.canAdd)
    }

    @Test

    func cancellationFromMutationKeepsPendingWithoutAlertUntilLaterRead() async {
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in throw CancellationError() }
        let model = makeModel(service)
        await model.load()
        add("uncertain", to: model)
        await model.waitForOperations()
        #expect(!model.canAdd)
        #expect(!model.isWriting)
        #expect(!model.showConfirmationError)
        #expect(model.message == nil)
        #expect(model.editor?.error == nil)
        #expect(service.reads.map(\.page) == [1])
        service.loadHandler = { _, page, _, _ in self.page([self.rule("uncertain")], number: page) }
        await model.load()
        #expect(model.canAdd)
        #expect(service.writes.count == 1)
        #expect(service.reads.map(\.page) == [1, 0])
    }

    @Test

    func cancelledConfirmationKeepsPendingAndHasNoErrorAlert() async {
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        let model = makeModel(service)
        await model.load()
        service.loadHandler = { _, _, _, _ in throw CancellationError() }
        add("new", to: model)
        await model.waitForOperations()
        #expect(!model.canAdd)
        #expect(!model.showConfirmationError)
        #expect(!model.isConfirming)
        #expect(model.message == nil)
        #expect(service.writes.count == 1)
        #expect(service.reads.map(\.page) == [1, 0])
    }

    @Test

    func lateReadAfterLeavingCannotReplaceNewContentInSameSession() async {
        let gate = BlockingAsyncGate<BlockingRulePage>()
        let service = MockBlockingService()
        service.loadHandler = { _, _, _, _ in try await gate.value() }
        let model = makeModel(service)
        let old = Task { await model.load() }
        await gate.waitUntilStarted()
        model.disappear()
        service.loadHandler = { _, _, _, _ in self.page([self.rule("new")]) }
        await model.load()
        gate.resume(.success(page([rule("old")])))
        await old.value
        #expect(model.state.value?.entries.map(\.target) == ["new"])
        #expect(model.canAdd)
    }

    @Test

    func oldWriteCannotClearNewWriteProgressAfterSameSessionReentry() async {
        let oldGate = BlockingAsyncGate<BlockingMutationResult>()
        let newGate = BlockingAsyncGate<BlockingMutationResult>()
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in try await oldGate.value() }
        let model = makeModel(service)
        await model.load()
        add("old", to: model)
        await oldGate.waitUntilStarted()
        let controller = Task {
            model.disappear()
            service.loadHandler = { _, page, _, _ in self.page([self.rule("old")], number: page) }
            await model.load()
            service.changeHandler = { _, _, _, _ in try await newGate.value() }
            add("new", to: model)
            await newGate.waitUntilStarted()
            oldGate.resume(.success(.confirmed))
        }
        await model.waitForOperations()
        await controller.value
        #expect(model.isWriting)
        #expect(model.successID == nil)
        #expect(service.writes.map(\.target) == ["old", "new"])
        newGate.resume(.success(.confirmed))
        await model.waitForOperations()
        #expect(!model.isWriting)
        #expect(model.successID != nil)
        #expect(model.state.value?.entries.contains { $0.target == "new" } == true)
    }

    @Test

    func sessionTransitionCancelsQueuedWriteAndClearsContent() async {
        let service = MockBlockingService()
        let session = MockBlockingSession()
        let model = makeModel(service, session: session)
        await model.load()
        add("queued", to: model)
        session.transition(to: nil)
        model.synchronizeSession()
        await model.waitForOperations()
        await model.load()
        #expect(service.writes.isEmpty)
        #expect(model.state.value == nil)
        #expect(model.editor == nil)
        #expect(!model.isSignedIn)
        #expect(!model.isWriting)
    }

    @Test

    func sessionChangeDiscardsSentWriteAndPendingOperation() async {
        let gate = BlockingAsyncGate<BlockingMutationResult>()
        let service = MockBlockingService()
        let session = MockBlockingSession()
        service.changeHandler = { _, _, _, _ in try await gate.value() }
        let model = makeModel(service, session: session)
        await model.load()
        add("old account", to: model)
        await gate.waitUntilStarted()
        let controller = Task {
            session.transition(to: BlockingTestSupport.credentials)
            model.synchronizeSession()
            gate.resume(.success(.confirmed))
        }
        await model.waitForOperations()
        await controller.value
        await model.load()
        #expect(service.reads.map(\.page) == [1, 1])
        #expect(service.writes.count == 1)
        #expect(model.successID == nil)
        #expect(model.canAdd)
        #expect(model.state.value?.entries == [])
    }

    @Test

    func staleUserLookupCannotReplaceNewLookupOrClearItsProgress() async {
        let oldGate = BlockingAsyncGate<BlockingUser>()
        let newGate = BlockingAsyncGate<BlockingUser>()
        let service = MockBlockingService()
        service.lookupHandler = { uid, _ in
            if uid == 42 { return try await oldGate.value() }
            return try await newGate.value()
        }
        let model = makeModel(service, category: .block)
        await model.load()
        add("42", to: model)
        await oldGate.waitUntilStarted()
        let controller = Task {
            model.inputChanged("43")
            model.submitEditor()
            await newGate.waitUntilStarted()
            oldGate.resume(.success(BlockingUser(uid: 42)))
        }
        await model.waitForOperations()
        await controller.value
        #expect(model.isLookingUp)
        #expect(model.editor?.profile == nil)
        #expect(model.editor?.input == "43")
        newGate.resume(.success(BlockingUser(uid: 43)))
        await model.waitForOperations()
        #expect(model.editor?.profile?.uid == 43)
        #expect(!model.isLookingUp)
        #expect(service.lookupUIDs == [42, 43])
        #expect(service.writes.isEmpty)
    }

    @Test

    func closingEditorDiscardsLateTagSearch() async {
        let gate = BlockingAsyncGate<[VideoTag]>()
        let service = MockBlockingService()
        service.searchHandler = { _, _ in try await gate.value() }
        let model = makeModel(service, category: .tag)
        await model.load()
        add("old query", to: model)
        await gate.waitUntilStarted()
        let controller = Task {
            model.closeEditor()
            model.openEditor()
            model.inputChanged("new query")
            gate.resume(.success([VideoTag(tagId: 42, tagNameList: [])]))
        }
        await model.waitForOperations()
        await controller.value
        #expect(model.editor?.input == "new query")
        #expect(model.editor?.tags == nil)
        #expect(!model.isLookingUp)
        #expect(service.writes.isEmpty)
    }

    @Test

    func lookupSessionTransitionDiscardsLateProfile() async {
        let gate = BlockingAsyncGate<BlockingUser>()
        let service = MockBlockingService()
        let session = MockBlockingSession()
        service.lookupHandler = { _, _ in try await gate.value() }
        let model = makeModel(service, category: .block, session: session)
        await model.load()
        add("42", to: model)
        await gate.waitUntilStarted()
        let controller = Task {
            session.transition(to: nil)
            model.synchronizeSession()
            gate.resume(.success(BlockingUser(uid: 42)))
        }
        await model.waitForOperations()
        await controller.value
        #expect(model.editor == nil)
        #expect(!model.isLookingUp)
        #expect(!model.isSignedIn)
        #expect(service.writes.isEmpty)
    }

    @Test

    func unauthorizedConfirmationClearsAccountContentAndDoesNotReplay() async {
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        let model = makeModel(service)
        await model.load()
        service.loadHandler = { _, _, _, _ in throw BlockingSettingsError.unauthorized }
        add("new", to: model)
        await model.waitForOperations()
        #expect(!model.isSignedIn)
        #expect(model.state.value == nil)
        #expect(model.successID == nil)
        #expect(!model.showConfirmationError)
        await model.load()
        #expect(service.writes.count == 1)
        #expect(service.reads.map(\.page) == [1, 0])
    }

    @Test

    func realServiceMalformedWriteResponseUsesOneMatchingConfirmationRead() async throws {
        let transport = MockBlockingTransport()
        transport.listResponse = try BlockingTestSupport.list()
        let model = SettingsBlockingRulesViewModel(category: .keyword, service: BlockingSettingsService(transport: transport), session: MockBlockingSession())
        await model.load()
        // Missing mutation payload simulates a write whose response cannot be decoded.
        transport.listResponse = try BlockingTestSupport.list([BlockingTestSupport.entry(.keyword, value: "new")], count: 1)
        add("new", to: model)
        await model.waitForOperations()
        #expect(transport.writes.map(\.target) == ["new"])
        #expect(transport.loads == 2)
        #expect(transport.lastPage == 0)
        #expect(transport.lastPageSize == 20)
        #expect(model.state.value?.entries.map(\.target) == ["new"])
        #expect(model.successID != nil)
        #expect(model.canAdd)
    }

    @Test

    func realServiceDifferingSnapshotRemainsPendingAndRetryNeverWrites() async throws {
        let transport = MockBlockingTransport()
        transport.listResponse = try BlockingTestSupport.list()
        let model = SettingsBlockingRulesViewModel(category: .keyword, service: BlockingSettingsService(transport: transport), session: MockBlockingSession())
        await model.load()
        transport.listResponse = try BlockingTestSupport.list([BlockingTestSupport.entry(.keyword, value: "actual-server-value")], count: 1)
        add("attempted", to: model)
        await model.waitForOperations()
        #expect(model.state.value?.entries.map(\.target) == ["actual-server-value"])
        #expect(model.successID == nil)
        #expect(!model.canAdd)
        #expect(model.showConfirmationError)
        model.showConfirmationError = false
        transport.error = BlockingSettingsError.unauthorized
        model.retryConfirmation()
        await model.waitForOperations()
        #expect(!model.isSignedIn)
        #expect(model.state.value == nil)
        #expect(transport.writes.count == 1)
        #expect(transport.loads == 3)
        #expect(transport.lastPage == 0)
    }

    @Test

    func realServiceIncompleteSnapshotAndReadFailurePreservePendingContent() async throws {
        let transport = MockBlockingTransport()
        transport.listResponse = try BlockingTestSupport.list()
        let model = SettingsBlockingRulesViewModel(category: .keyword, service: BlockingSettingsService(transport: transport), session: MockBlockingSession())
        await model.load()
        transport.listResponse = try BlockingTestSupport.list([BlockingTestSupport.entry(.keyword, value: "new")], count: 2)
        add("new", to: model)
        await model.waitForOperations()
        #expect(model.state.value?.entries == [])
        #expect(!model.canAdd)
        #expect(model.showConfirmationError)
        #expect(model.successID == nil)
        transport.error = URLError(.timedOut)
        model.showConfirmationError = false
        model.retryConfirmation()
        await model.waitForOperations()
        #expect(model.state.value?.entries == [])
        #expect(model.showConfirmationError)
        #expect(transport.writes.count == 1)
        #expect(transport.loads == 3)
        #expect(transport.lastPage == 0)
    }

    @Test

    func realServiceUserDeletionUsesMappedUIDInsteadOfWireUUID() async throws {
        let transport = MockBlockingTransport()
        var entry = BlockingTestSupport.entry(.block, value: "wire-rule-uuid")
        entry["uid"] = 42
        transport.listResponse = try BlockingTestSupport.list([entry], count: 1)
        transport.mutationResponse = try BlockingTestSupport.decode(["success": true])
        let model = SettingsBlockingRulesViewModel(category: .block, service: BlockingSettingsService(transport: transport), session: MockBlockingSession())
        await model.load()
        let loaded = try #require(model.state.value?.entries.first)
        transport.listResponse = try BlockingTestSupport.list()
        model.remove(loaded)
        await model.waitForOperations()
        #expect(transport.writes == [.init(category: .block, target: "42", removing: true)])
        #expect(transport.loads == 2)
        #expect(transport.lastPage == 1)
        #expect(model.state.value?.entries == [])
        #expect(model.successID != nil)
    }

    @Test

    func realServiceConfirmedWriteStaysSuccessfulWhenSynchronizationIsMalformed() async throws {
        let transport = MockBlockingTransport()
        transport.listResponse = try BlockingTestSupport.list()
        transport.mutationResponse = try BlockingTestSupport.decode(["success": true])
        let model = SettingsBlockingRulesViewModel(category: .keyword, service: BlockingSettingsService(transport: transport), session: MockBlockingSession())
        await model.load()
        transport.listResponse = nil
        add("confirmed", to: model)
        await model.waitForOperations()
        #expect(model.successID != nil)
        #expect(model.state.value?.entries.map(\.target) == ["confirmed"])
        #expect(model.state.value?.total == 1)
        #expect(model.canAdd)
        #expect(!model.showConfirmationError)
        #expect(transport.loads == 2)
        #expect(transport.writes.count == 1)
        #expect(transport.lastPage == 1)
    }
}
