import SwiftUI
import SwiftData
import Observation
import LiftCore

/// One conversation with Coach. Messages live in memory only; nothing is
/// saved or sent anywhere.
@Observable
@MainActor
final class CoachChat {
    struct Message: Identifiable, Equatable {
        enum Role { case user, coach }
        enum State { case done, pending, streaming, failed }
        let id = UUID()
        let role: Role
        var text: String
        var state: State = .done
        /// The fixed doctor or physio reply (never from the model).
        var isReferral = false
        /// The question a failed reply can retry.
        var prompt: String? = nil
        /// A heart-rate or recovery answer written without Apple Health: offers
        /// to connect it, right here, instead of at launch.
        var offersHealth = false
    }

    private(set) var messages: [Message] = []
    var draft = ""
    private(set) var isResponding = false
    private let responder: CoachResponder
    private let refresh: () -> Void
    private let history: () -> CoachHistory
    private let health: HealthHooks
    private var task: Task<Void, Never>?

    /// Apple Health, read-only. `load` returns nil until the user has connected it.
    struct HealthHooks {
        var load: @MainActor (CoachHistory) async -> CoachHealth? = { _ in nil }
        var canAsk: @MainActor () -> Bool = { false }
        var connect: @MainActor () async -> Void = {}
    }

    init(responder: CoachResponder, refresh: @escaping () -> Void, history: @escaping () -> CoachHistory, health: HealthHooks = HealthHooks()) {
        self.responder = responder
        self.refresh = refresh
        self.history = history
        self.health = health
    }

    func prewarm() { responder.prewarm() }

    func send(_ raw: String? = nil) {
        let text = (raw ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isResponding else { return }
        if raw == nil { draft = "" }
        messages.append(Message(role: .user, text: text))
        // Pain, injury and warning signs never reach the model.
        let verdict = CoachSafety.check(text)
        if let fixed = CoachSafety.reply(for: verdict) {
            messages.append(Message(role: .coach, text: fixed, isReferral: true))
            return
        }
        ask(text)
    }

    func retry(_ message: Message) {
        guard let prompt = message.prompt, !isResponding, let i = messages.firstIndex(where: { $0.id == message.id }) else { return }
        messages.remove(at: i)
        ask(prompt)
    }

    /// The in-context Apple Health sheet, then the same question again with it.
    func connectHealth(_ message: Message) {
        guard !isResponding else { return }
        Task { [weak self] in
            guard let self else { return }
            await self.health.connect()
            self.update(message.id) { $0.offersHealth = false }
            self.retry(message)
        }
    }

    /// Clears the screen and the model's memory; returns an Undo.
    func clear() -> () -> Void {
        task?.cancel()
        isResponding = false
        let old = messages
        let restore = responder.reset()
        messages = []
        return { [weak self] in
            restore()
            self?.messages = old
        }
    }

    private func ask(_ prompt: String) {
        refresh()
        // Trend, bests, weekly volume, recent workouts, and heart rate or
        // recovery from Apple Health: the app writes the numbers. The model may
        // add one coaching sentence, which is dropped if it invents a figure
        // that is not in those facts or makes a medical claim.
        let kind = CoachComposer.kind(for: prompt)
        let wantsHealth = kind?.needsHealth == true
        let snapshot = history()
        let immediate = wantsHealth ? nil : CoachComposer.facts(for: prompt, in: snapshot)
        let reply = Message(role: .coach, text: immediate ?? "", state: immediate == nil ? .pending : .streaming, prompt: prompt)
        let id = reply.id
        messages.append(reply)
        isResponding = true
        task = Task { [weak self] in
            guard let self else { return }
            var facts = immediate
            if wantsHealth {
                // Read on the phone for this one answer; nil = not connected.
                let health = await self.health.load(snapshot)
                if Task.isCancelled { return }
                facts = CoachComposer.facts(for: prompt, in: snapshot, health: health)
                let offer = health == nil && self.health.canAsk()
                self.update(id) { $0.text = facts ?? ""; $0.state = .streaming; $0.offersHealth = offer }
            }
            let modelPrompt = facts.map { CoachComposer.coachingPrompt(question: prompt, facts: $0) } ?? prompt
            var latest = ""
            do {
                for try await text in self.responder.respond(to: modelPrompt) {
                    if Task.isCancelled { return }
                    latest = text
                    if let fixed = CoachSafety.screenReply(text) {
                        self.update(id) { $0.text = fixed; $0.state = .done; $0.isReferral = true; $0.offersHealth = false }
                        self.isResponding = false
                        return
                    }
                    if facts == nil {
                        self.update(id) { $0.text = text; $0.state = .streaming }
                    }
                }
                self.update(id) {
                    if let facts {
                        $0.text = CoachComposer.finish(facts: facts, coaching: latest)
                        $0.state = .done
                    } else if $0.text.isEmpty {
                        $0.text = "I couldn't answer that. Try asking another way."; $0.state = .failed
                    } else {
                        $0.state = .done
                    }
                }
            } catch CoachFailure.declined {
                if let facts {
                    self.update(id) { $0.text = CoachComposer.finish(facts: facts, coaching: ""); $0.state = .done }
                } else {
                    self.update(id) { $0.text = "I can't help with that one. Ask me about your training."; $0.state = .done; $0.prompt = nil }
                }
            } catch {
                if Task.isCancelled { return }
                if let facts {
                    self.update(id) { $0.text = CoachComposer.finish(facts: facts, coaching: ""); $0.state = .done }
                } else {
                    self.update(id) { $0.text = "I couldn't answer that."; $0.state = .failed }
                }
            }
            self.isResponding = false
        }
    }

    private func update(_ id: UUID, _ change: (inout Message) -> Void) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        change(&messages[i])
    }
}

/// The Coach tab: a plain chat over the user's own log.
struct CoachView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(ToastCenter.self) private var toasts
    @State private var chat: CoachChat?
    @State private var data = CoachDataBox(CoachHistory(sets: [], unit: .lb))
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if let chat { conversation(chat) } else { Theme.Colors.bgCanvas }
            }
            .background(Theme.Colors.bgCanvas.ignoresSafeArea())
            .navigationTitle("Coach")
            .toolbar {
                if let chat, !chat.messages.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            let undo = chat.clear()
                            toasts.show("Chat cleared", undo: undo)
                        } label: {
                            Image(systemName: "square.and.pencil")
                        }
                        .accessibilityLabel("New chat")
                    }
                }
            }
        }
        .onAppear(perform: start)
    }

    private func start() {
        guard chat == nil else { return }
        reload()
        guard let responder = CoachAvailability.makeResponder(data: data) else { return }
        let reader = HealthReader.shared
        let chat = CoachChat(responder: responder, refresh: reload, history: { data.history },
                             health: .init(load: { await reader.loadIfAsked(for: $0) },
                                           canAsk: { reader.canAsk },
                                           connect: { await reader.requestAccess() }))
        Task { await reader.refreshAskedState() }
        chat.prewarm()
        self.chat = chat
        #if DEBUG
        switch Fixtures.requested {
        case "co-02-example": chat.send(data.history.suggestions.first)
        case "co-03-referral": chat.send("My shoulder hurts when I bench. What should I do?")
        case "co-04-thinking": chat.send("Am I doing enough hard sets per week?")
        default: break
        }
        #endif
    }

    private func reload() {
        data.update(CoachDataBox.load(context, unit: settings.unit))
    }

    private func conversation(_ chat: CoachChat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.s4) {
                    #if DEBUG
                    if CoachExample.isRequested { exampleBanner }
                    #endif
                    if chat.messages.isEmpty {
                        emptyState(chat)
                    }
                    ForEach(chat.messages) { message in
                        MessageRow(message: message, onRetry: { chat.retry(message) }, onConnectHealth: { chat.connectHealth(message) })
                            .id(message.id)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .screenMargins()
                .padding(.vertical, Theme.Spacing.s4)
                .animation(Theme.Motion.crossfade, value: chat.messages.count)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: chat.messages.last?.text) { _, _ in
                guard let last = chat.messages.last else { return }
                withAnimation(Theme.Motion.crossfade) { proxy.scrollTo(last.id, anchor: .bottom) }
            }
            .safeAreaInset(edge: .bottom) { composer(chat) }
        }
    }

    private func emptyState(_ chat: CoachChat) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s4) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                Text("Fewer sets that count.")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("Heavy, clean and safe. Ask about your lifts.")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                ForEach(data.history.suggestions, id: \.self) { suggestion in
                    Button { chat.send(suggestion) } label: {
                        Text(suggestion)
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: Theme.Size.hit, alignment: .leading)
                            .padding(.horizontal, Theme.Spacing.s4)
                            .padding(.vertical, Theme.Spacing.s2)
                            .background(Theme.Colors.bgRaised, in: .continuous(Theme.Radius.chip))
                            .overlay(RoundedRectangle.smooth(Theme.Radius.chip).strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.cardStroke))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, Theme.Spacing.s4)
    }

    #if DEBUG
    private var exampleBanner: some View {
        Text("Example replies for screenshots (mocked), not the on-device model. Numbers come from the fixture log.")
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(Theme.Spacing.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Colors.bgSunken, in: .continuous(Theme.Radius.control))
    }
    #endif

    private func composer(_ chat: CoachChat) -> some View {
        let canSend = !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !chat.isResponding
        return HStack(alignment: .bottom, spacing: Theme.Spacing.s2) {
            TextField("Ask Coach", text: Binding(get: { chat.draft }, set: { chat.draft = $0 }), axis: .vertical)
                .lineLimit(1...5)
                .font(Theme.Fonts.body)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { chat.send() }
                .padding(.horizontal, Theme.Spacing.s4)
                .padding(.vertical, Theme.Spacing.s3)
                .background(Theme.Colors.bgSunken, in: .continuous(22))
                .accessibilityIdentifier("coach.input")
            Button { chat.send() } label: {
                Image(systemName: "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(canSend ? Theme.Colors.onAccent : Theme.Colors.textTertiary)
                    .frame(width: Theme.Size.hit, height: Theme.Size.hit)
                    .background(canSend ? Theme.Colors.accent : Theme.Colors.bgSunken, in: Circle())
            }
            .disabled(!canSend)
            .accessibilityLabel("Send")
            .accessibilityIdentifier("coach.send")
        }
        .screenMargins()
        .padding(.vertical, Theme.Spacing.s2)
        .background(Theme.Colors.bgCanvas)
    }
}

private struct MessageRow: View {
    let message: CoachChat.Message
    let onRetry: () -> Void
    let onConnectHealth: () -> Void

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: Theme.Spacing.s8)
                Text(message.text)
                    .font(Theme.Fonts.bodyNumber)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .padding(.horizontal, Theme.Spacing.s4)
                    .padding(.vertical, Theme.Spacing.s3)
                    .background(Theme.Colors.bgRaised2, in: .continuous(Theme.Radius.banner))
            }
        case .coach:
            switch message.state {
            case .pending:
                VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                    SkeletonLine(widthFraction: 0.9)
                    SkeletonLine(widthFraction: 0.75)
                    SkeletonLine(widthFraction: 0.5)
                }
                .padding(.vertical, Theme.Spacing.s1)
                .accessibilityLabel("Coach is answering")
            case .failed:
                HStack(spacing: Theme.Spacing.s3) {
                    Text(message.text).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textSecondary)
                    if message.prompt != nil {
                        Button("Try again", action: onRetry).buttonStyle(TextActionStyle())
                    }
                }
            case .done, .streaming:
                VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                    if message.isReferral {
                        Label("See a professional", systemImage: "cross.case")
                            .font(Theme.Fonts.label)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    Text(Self.rendered(message.text))
                        .font(Theme.Fonts.bodyNumber)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if message.offersHealth && message.state == .done {
                        VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                            Button(action: onConnectHealth) {
                                Label("Connect Apple Health", systemImage: "heart")
                            }
                            .buttonStyle(TextActionStyle())
                            .accessibilityIdentifier("coach.connectHealth")
                            Text("Read-only. Heart rate, workouts and sleep stay on your iPhone.")
                                .font(Theme.Fonts.caption)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                }
            }
        }
    }

    /// Bold and italics from the model's markdown; line breaks kept.
    static func rendered(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}
