import UnibrowCore

/// The update's steps as the user sees them, as a state machine: checking, the offer, the install with its progress,
/// a failure with Try Again. Pure: `reduce` says what state follows an event and what the app has to do
/// (``Effect``); `AppDialogs.update(_:)` says what each state shows. `AppModel` runs the effects, `AppUpdater` does
/// the download and every check.
enum UpdateFlow {
    /// Whether this copy can replace itself, and if not, why.
    enum Ability: Equatable {
        case installs
        /// Not a signed release (built from source, or run outside an app bundle): there is no developer signature
        /// to compare a download with.
        case builtFromSource
        /// The build's extension keeps installing to itself (``AppExtension/installsUpdates``).
        case leftToBuild
    }

    enum Phase: Int, Equatable, CaseIterable, Sendable {
        case downloading, checking, restarting
    }

    /// A newer release and the version it would replace.
    struct Update: Equatable {
        let release: UpdateCheck.Release
        let current: String
    }

    enum State: Equatable {
        case idle
        /// Check for Updates… asked GitHub; no dialog yet.
        case checking
        case checkFailed
        case upToDate(current: String)
        /// A newer release this copy can install: Install Update / Later.
        case available(Update)
        /// A newer release this copy cannot install: Open Releases Page / Close.
        case manual(Update, Ability)
        case installing(Update, Phase)
        /// Try Again / Close.
        case failed(Update, AppUpdater.Failure)

        /// A check or an install runs: another one does not start.
        var isBusy: Bool {
            switch self {
            case .checking, .installing: true
            default: false
            }
        }

        var isInstalling: Bool {
            if case .installing = self { true } else { false }
        }
    }

    enum Event: Equatable {
        /// The menu's Check for Updates….
        case checkRequested
        /// GitHub's answer; `nil` when none came.
        case checked(UpdateCheck.Outcome?, current: String, Ability)
        /// The menu's Update to x.y.z: the click is the consent.
        case installRequested(Update, Ability)
        case reached(Phase)
        /// The install ended; `nil` when the new version is in place.
        case installed(AppUpdater.Failure?)
        case chose(UnibrowDialog.Choice)
    }

    /// What the app does next.
    enum Effect: Equatable {
        case check
        case install(Update)
        case openReleasesPage(Update)
        case relaunch
    }

    static func reduce(_ state: State, _ event: Event) -> (state: State, effect: Effect?) {
        switch (state, event) {
        case (_, .checkRequested) where !state.isBusy:
            return (.checking, .check)

        case (.checking, .checked(nil, _, _)):
            return (.checkFailed, nil)
        case (.checking, .checked(.upToDate?, let current, _)):
            return (.upToDate(current: current), nil)
        case (.checking, .checked(.newer(let release)?, let current, let ability)):
            let update = Update(release: release, current: current)
            return (ability == .installs ? .available(update) : .manual(update, ability), nil)

        case (_, .installRequested(let update, let ability)) where !state.isBusy:
            return ability == .installs ? start(update) : (.manual(update, ability), nil)

        case (.installing(let update, let phase), .reached(let next)) where next.rawValue > phase.rawValue:
            return (.installing(update, next), nil)
        case (.installing(let update, _), .installed(nil)):
            return (.installing(update, .restarting), .relaunch)
        case (.installing(let update, _), .installed(.notUpdatable?)):
            return (.manual(update, .builtFromSource), nil)
        case (.installing(let update, _), .installed(let failure?)):
            return (.failed(update, failure), nil)

        // A dialog closed by the app itself, or replaced by the next one, is not an answer.
        case (_, .chose(.dismissed)):
            return (state, nil)
        case (.available(let update), .chose(.primary)), (.failed(let update, _), .chose(.primary)):
            return start(update)
        case (.manual(let update, _), .chose(.primary)):
            return (.idle, .openReleasesPage(update))
        case (.checkFailed, .chose(.primary)):
            return (.checking, .check)
        case (.checkFailed, .chose), (.upToDate, .chose), (.available, .chose), (.manual, .chose), (.failed, .chose):
            return (.idle, nil)

        default:
            return (state, nil)
        }
    }

    private static func start(_ update: Update) -> (state: State, effect: Effect?) {
        (.installing(update, .downloading), .install(update))
    }
}
