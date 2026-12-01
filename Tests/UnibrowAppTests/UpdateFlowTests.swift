import Testing
import UnibrowCore
@testable import UnibrowApp

/// The update's steps: what follows each click and each answer, and what the app is asked to do.
@Suite("Update flow")
struct UpdateFlowTests {
    private let update = DialogGallery.update
    private var release: UpdateCheck.Release { update.release }

    /// Feeds events one after another; returns the last state and every effect.
    private func run(_ events: [UpdateFlow.Event], from start: UpdateFlow.State = .idle)
        -> (state: UpdateFlow.State, effects: [UpdateFlow.Effect])
    {
        var state = start
        var effects: [UpdateFlow.Effect] = []
        for event in events {
            let step = UpdateFlow.reduce(state, event)
            state = step.state
            if let effect = step.effect { effects.append(effect) }
        }
        return (state, effects)
    }

    @Test func aClickOnUpdateInstallsWithoutAskingAgain() {
        let result = run([.installRequested(update, .installs)])
        #expect(result.state == .installing(update, .downloading))
        #expect(result.effects == [.install(update)])
    }

    @Test func theInstallGoesThroughItsStepsAndRestarts() {
        let result = run([
            .installRequested(update, .installs), .reached(.downloading), .reached(.checking), .installed(nil),
        ])
        #expect(result.state == .installing(update, .restarting))
        #expect(result.effects == [.install(update), .relaunch])
    }

    /// A step reported late (after a later one) does not move the bar back.
    @Test func progressNeverGoesBack() {
        let result = run([.reached(.downloading)], from: .installing(update, .checking))
        #expect(result.state == .installing(update, .checking))
        #expect(run([.reached(.checking)], from: .idle).state == .idle)
    }

    @Test func aFailureOffersTryAgainAndNeverTheWebPage() {
        var result = run([.installRequested(update, .installs), .installed(.checksum)])
        #expect(result.state == .failed(update, .checksum))
        #expect(result.effects == [.install(update)])
        result = run([.chose(.primary)], from: result.state)
        #expect(result.state == .installing(update, .downloading))
        #expect(result.effects == [.install(update)])
        #expect(run([.chose(.secondary)], from: .failed(update, .download)) == (.idle, []))
    }

    @Test func checkingFindsANewerReleaseAndOffersToInstallIt() {
        var result = run([.checkRequested, .checked(.newer(release), current: "0.4.8", .installs)])
        #expect(result.state == .available(update))
        #expect(result.effects == [.check])
        result = run([.chose(.primary)], from: result.state)
        #expect(result.state == .installing(update, .downloading))
        #expect(result.effects == [.install(update)])
        #expect(run([.chose(.secondary)], from: .available(update)) == (.idle, []))
    }

    @Test func checkingSaysWhenUnibrowIsUpToDate() {
        let result = run([.checkRequested, .checked(.upToDate, current: "0.4.8", .installs)])
        #expect(result.state == .upToDate(current: "0.4.8"))
        #expect(run([.chose(.primary)], from: result.state) == (.idle, []))
    }

    @Test func aCheckWithoutAnAnswerCanBeTriedAgain() {
        let result = run([.checkRequested, .checked(nil, current: "0.4.8", .installs)])
        #expect(result.state == .checkFailed)
        #expect(run([.chose(.primary)], from: .checkFailed) == (.checking, [.check]))
        #expect(run([.chose(.secondary)], from: .checkFailed) == (.idle, []))
    }

    /// Only a copy that cannot replace itself is pointed at the releases page.
    @Test(arguments: [UpdateFlow.Ability.builtFromSource, .leftToBuild])
    func aCopyThatCannotReplaceItselfGetsTheReleasesPage(ability: UpdateFlow.Ability) {
        #expect(run([.installRequested(update, ability)]) == (.manual(update, ability), []))
        #expect(run([.checkRequested, .checked(.newer(release), current: "0.4.8", ability)]).state
            == .manual(update, ability))
        #expect(run([.chose(.primary)], from: .manual(update, ability)) == (.idle, [.openReleasesPage(update)]))
        #expect(run([.chose(.secondary)], from: .manual(update, ability)) == (.idle, []))
    }

    /// The updater itself found the copy unsigned: the same advice, not a retry that cannot work.
    @Test func anUnsignedCopyFoundDuringInstallGetsTheReleasesPage() {
        let result = run([.installed(.notUpdatable)], from: .installing(update, .downloading))
        #expect(result == (.manual(update, .builtFromSource), []))
    }

    @Test func nothingStartsTwice() {
        let installing = UpdateFlow.State.installing(update, .checking)
        #expect(run([.checkRequested], from: installing) == (installing, []))
        #expect(run([.installRequested(update, .installs)], from: installing) == (installing, []))
        #expect(run([.checkRequested], from: .checking) == (.checking, []))
        // Keys or stale clicks while only progress shows change nothing.
        #expect(run([.chose(.primary), .chose(.secondary)], from: installing) == (installing, []))
    }

    /// A dialog the app closed or replaced is not the user's answer.
    @Test func aDismissedDialogIsNotAnAnswer() {
        for state: UpdateFlow.State in [.available(update), .failed(update, .download), .checkFailed] {
            #expect(run([.chose(.dismissed)], from: state) == (state, []))
        }
    }

    @Test func everyStateWithADialogShowsOneAndTheRestShowNone() {
        #expect(AppDialogs.update(.idle) == nil)
        #expect(AppDialogs.update(.checking) == nil)
        let downloading = AppDialogs.update(.installing(update, .downloading))
        #expect(downloading?.progress == .init(steps: ["Download", "Check", "Restart"], current: 0))
        #expect(downloading?.primary == nil && downloading?.secondary == nil)
        #expect(AppDialogs.update(.installing(update, .restarting))?.progress?.current == 2)
        #expect(AppDialogs.update(.available(update))?.primary?.title == "Install Update")
        #expect(AppDialogs.update(.available(update))?.secondary == "Later")
        #expect(AppDialogs.update(.failed(update, .download))?.primary?.title == "Try Again")
        #expect(AppDialogs.update(.manual(update, .builtFromSource))?.primary?.title == "Open Releases Page")
        #expect(AppDialogs.update(.manual(update, .leftToBuild))?.secondary == "Close")
    }
}

private func == (
    lhs: (state: UpdateFlow.State, effects: [UpdateFlow.Effect]), rhs: (UpdateFlow.State, [UpdateFlow.Effect])
) -> Bool {
    lhs.state == rhs.0 && lhs.effects == rhs.1
}
