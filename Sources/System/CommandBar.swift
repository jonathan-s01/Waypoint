// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's command bar (plan 4.11, 4 Dec 2026): VO-H, then C. It is the Anywhere list: type, and what Waypoint already
// knows (apps, menu commands, actions, window parts, commands) narrows as you type, with no model. The last row is
// "Ask the model": it gives the typed words and the names of those same known things to a language model on this Mac
// (System/CommandBarModel.swift), and what comes back is checked against the list (CommandBarLogic.validate), said in
// one sentence, and run only on Return. Risky steps need a second Return. Each step is run by the Anywhere result
// itself, so the model never does anything the list could not: it does not click or type. Nothing leaves the Mac.
import AppKit

@MainActor
enum CommandBar {
    private enum Phase { case idle, thinking, planned, confirming, running }

    private static var phase = Phase.idle
    /// Counts every request and every end of one: a late answer, or a key meant for an earlier request, finds it changed.
    private static var generation = 0
    private static var work: Task<Void, Never>?

    static func open() {
        Anywhere.open { request, all in ask(request, all) }
    }

    // MARK: Asking

    private static func ask(_ request: String, _ all: [Anywhere.Candidate]) {
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { Tones.edge(); return }
        work?.cancel()
        generation += 1
        let gen = generation
        phase = .thinking
        let entries = all.map(\.entry)
        let (system, user) = CommandBarLogic.prompt(request: text, entries: entries, frontApp: NSWorkspace.shared.frontmostApplication?.localizedName)
        let startPid = API.focusPid
        Log.io("command bar: asking, \(text.count) characters, \(entries.count) tools")
        Speech.speakMessage(String(localized: "thinking. Escape cancels", comment: "Command bar: spoken while the language model on this Mac works out a plan"))
        waitForKey(gen) { _ in false }
        work = Task { @MainActor in
            let ticker = Task { @MainActor in
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled, gen == generation, phase == .thinking { Speech.speakMessage(String(localized: "still thinking", comment: "Command bar: spoken when the language model takes a while")) }
            }
            defer { ticker.cancel() }
            // Off main: the model can take many seconds, and speech and keys go on meanwhile.
            let call = Task.detached(priority: .userInitiated) { try await CommandModel.reply(system: system, user: user) }
            let reply: (text: String, backend: CommandModelBackend)
            do {
                reply = try await withTaskCancellationHandler { try await call.value } onCancel: { call.cancel() }
            } catch {
                guard gen == generation, !(error is CancellationError) else { return }
                finish(gen)
                Log.io("command bar: no plan, \(describe(error))")
                Speech.speakMessage(message(for: error))
                return
            }
            guard gen == generation, !Task.isCancelled else { return }
            guard API.focusPid == startPid else {
                finish(gen)
                Log.io("command bar: dropped, the app in front changed")
                Speech.speakMessage(String(localized: "dropped: you moved to another app", comment: "Command bar: spoken when the answer came after the person went elsewhere"))
                return
            }
            apply(reply.text, backend: reply.backend, entries: entries, all: all, gen: gen)
        }
    }

    private static func apply(_ text: String, backend: CommandModelBackend, entries: [AnywhereEntry], all: [Anywhere.Candidate], gen: Int) {
        guard let parsed = CommandBarLogic.parseReply(text) else {
            finish(gen)
            Log.io("command bar: \(backend.logName) gave an answer that was not a plan")
            Speech.speakMessage(String(localized: "the model's answer was not a plan I can use", comment: "Command bar: spoken when the model's reply could not be read"))
            return
        }
        switch CommandBarLogic.validate(parsed, entries: entries) {
        case .rejected(let why):
            finish(gen)
            Log.io("command bar: rejected a plan from \(backend.logName): \(why)")
            Speech.speakMessage(String(localized: "the model suggested something that is not one of my commands, so I did nothing", comment: "Command bar: spoken when the plan names something Waypoint does not have"))
        case .cannot:
            finish(gen)
            Log.io("command bar: \(backend.logName) found no way")
            Speech.speakMessage(String(localized: "I could not find a way to do that with the commands I know", comment: "Command bar: spoken when the model found no plan"))
        case .plan(let plan):
            Log.io("command bar: \(backend.logName) planned \(plan.steps.count) steps\(plan.isRisky ? ", risky" : "")")
            phase = .planned
            Speech.speakMessage(String(localized: "\(plan.sentence). Return runs it, Escape cancels", comment: "Command bar: a plan, said aloud: %@ is its steps"))
            waitForKey(gen) { g in
                guard ["enter", "numpadEnter"].contains(g.keyName), g.modifiers.isEmpty else { return false }
                confirmOrRun(plan, all: all, gen: gen)
                return true
            }
        }
    }

    /// The first Return runs a plan; a plan with a risky step says so and waits for a second.
    private static func confirmOrRun(_ plan: CommandPlan, all: [Anywhere.Candidate], gen: Int) {
        guard plan.isRisky, phase == .planned else { run(plan, all: all, gen: gen); return }
        phase = .confirming
        Speech.speakMessage(String(localized: "this will \(plan.riskySentence), which may be hard to undo. Press Return again to confirm, Escape cancels", comment: "Command bar: spoken before a risky plan; %@ is the risky steps"))
        waitForKey(gen) { g in
            guard ["enter", "numpadEnter"].contains(g.keyName), g.modifiers.isEmpty else { return false }
            run(plan, all: all, gen: gen)
            return true
        }
    }

    // MARK: Keys

    /// Waits for the next key while a request is open: Escape cancels it; `handle` takes the key (true if it was its
    /// own). A key that is not, while thinking, goes on to the app and the wait continues; while a plan waits it drops
    /// the plan and goes on to the app, so a plan is never left waiting behind other work.
    private static func waitForKey(_ gen: Int, _ handle: @escaping (KeyboardGesture) -> Bool) {
        InputManager.captureNext = { g in
            guard gen == generation else { return }
            guard let g else { cancel(gen); return }
            if handle(g) { return }
            if phase == .thinking {
                if g.modifiers.contains(.turnover) { Tones.edge() } else { g.send() }
                waitForKey(gen, handle)
            } else {
                finish(gen)
                Speech.speakMessage(String(localized: "plan dropped", comment: "Command bar: spoken when a key other than Return or Escape ends a plan that was waiting"))
                if !g.modifiers.contains(.turnover) { g.send() }
            }
        }
    }

    private static func cancel(_ gen: Int) {
        guard gen == generation else { return }
        work?.cancel()
        finish(gen)
        Speech.speakMessage(String(localized: "cancelled", comment: "Spoken message"))
    }

    /// The request is over: the next one starts fresh and late answers to this one are ignored.
    private static func finish(_ gen: Int) {
        guard gen == generation else { return }
        generation += 1
        phase = .idle
        InputManager.captureNext = nil
    }

    // MARK: Running

    /// Each step is the Anywhere result it names, run as choosing it in the list would. A step after switching apps
    /// is looked up once that app is in front. Anything missing stops the rest: the plan was for a window that is not there.
    private static func run(_ plan: CommandPlan, all: [Anywhere.Candidate], gen: Int) {
        guard gen == generation else { return }
        phase = .running
        InputManager.captureNext = nil
        work = Task { @MainActor in
            var pool = all
            var previous: PlannedStep?
            for step in plan.steps {
                if let previous { await settle(after: previous) }
                guard gen == generation, !Task.isCancelled else { return }
                if step.late { pool = Anywhere.gather() }
                guard let candidate = candidate(for: step, in: pool) else {
                    finish(gen)
                    Log.io("command bar: stopped, a step was not found")
                    Speech.speakMessage(String(localized: "could not find \(step.name), so I stopped", comment: "Command bar: spoken when a step of a plan is not there: %@ is its name"))
                    return
                }
                if !step.risky, CommandBarLogic.isRisky(name: candidate.entry.name, kind: candidate.entry.kind, entryID: candidate.entry.id, afterOpening: nil) {
                    finish(gen)
                    Log.io("command bar: stopped, a step turned out to be risky")
                    Speech.speakMessage(String(localized: "\(step.name) needs a confirmation, so I stopped", comment: "Command bar: spoken when a step found only as it ran turns out to be risky: %@ is its name"))
                    return
                }
                Anywhere.run(candidate)
                previous = step
            }
            finish(gen)
        }
    }

    private static func candidate(for step: PlannedStep, in pool: [Anywhere.Candidate]) -> Anywhere.Candidate? {
        if let id = step.entryID { return pool.first { $0.entry.id == id } }
        guard let entry = CommandBarLogic.resolve(step.name, kind: step.tool.kind, in: pool.map(\.entry)) else { return nil }
        return pool.first { $0.entry.id == entry.id }
    }

    /// Time for the last step to take effect: a switch of apps waits until the app is in front (up to four seconds).
    private static func settle(after step: PlannedStep) async {
        if step.tool == .openApp {
            let wanted = AnywhereRanking.words(step.name)
            for _ in 0..<27 {
                let front = AnywhereRanking.words(NSWorkspace.shared.frontmostApplication?.localizedName ?? "")
                if front == wanted { break }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        try? await Task.sleep(for: .milliseconds(450))
    }

    // MARK: What was said

    private static func message(for error: Error) -> String {
        switch error as? CommandModelError {
        case .noModel:
            return String(localized: "No language model is available on this Mac. Turn on Apple Intelligence, or start Ollama. The list still finds commands as you type", comment: "Command bar: spoken when there is no local model to ask")
        case .timedOut:
            return String(localized: "the model took too long, so I stopped", comment: "Command bar: spoken when the language model did not answer in time")
        default:
            return String(localized: "the model could not answer", comment: "Command bar: spoken when the language model failed")
        }
    }

    /// For the log: the kind of failure, never what was asked.
    private static func describe(_ error: Error) -> String {
        switch error as? CommandModelError {
        case .noModel: return "no model"
        case .timedOut: return "timed out"
        case .failed(let why): return why
        case nil: return String(describing: type(of: error))
        }
    }
}
