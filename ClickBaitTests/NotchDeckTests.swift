import AppKit
import ClickBaitCore
import EventKit
import SwiftUI
import Testing
@testable import ClickBait

/// The notch's card deck: its order, moving along it, and each card drawn (PNGs in the
/// temporary folder, as `NotchSmokeTests`).
@MainActor
struct NotchDeckTests {
    func makeNotch() throws -> (NotchController, AppSettings) {
        let settings = AppSettings(defaults: try #require(UserDefaults(suiteName: "NotchDeckTests-\(UUID())")))
        return (NotchController(settings: settings, speech: SpeechModelManager(settings: settings),
                                speaker: Speaker(settings: settings)), settings)
    }

    private func entry(_ question: String, _ kind: BackgroundJob.Kind) -> BackgroundJobs.Entry {
        .init(job: BackgroundJob(question: question, kind: kind, homeBundleID: nil, homePID: nil, conversation: Conversation()), task: nil)
    }

    @Test func jobsStackPastManagerNewestFirst() throws {
        let (notch, _) = try makeNotch()
        let seven = NotchController.Model.Tab.cards
        #expect(notch.model.deck == [.toolbox, .music, .shelf, .home, .ask, .mirror, .monitor])
        let newest = entry("b", .answer), oldest = entry("a", .files)
        notch.jobsChanged([newest, oldest])
        #expect(notch.model.deck == seven + [.job(newest.id), .job(oldest.id)])
        notch.jobsChanged([oldest])
        #expect(notch.model.deck == seven + [.job(oldest.id)])
    }

    @Test func paperGrainIsThereButFaint() throws {
        let clock = ContinuousClock()
        var sheet: CGImage?
        let took = clock.measure { sheet = PaperGrain.draw(width: 1280, height: 728, felt: true) }
        print("paper grain drawn in \(took)")
        let rep = NSBitmapImageRep(cgImage: try #require(sheet))
        #expect(PaperGrain.felt?.width == Int(DeckLayout.card.width * 2) && PaperGrain.felt?.height == Int(DeckLayout.card.height * 2))
        var total = 0.0, marked = 0
        for x in stride(from: 0, to: 1280, by: 16) {
            for y in stride(from: 0, to: 728, by: 16) {
                let alpha = try #require(rep.colorAt(x: x, y: y)).alphaComponent
                total += alpha
                if alpha > 0 { marked += 1 }
            }
        }
        #expect(marked > 2_000 && total / 3_680 < 0.1)  // words stay as readable as on the flat colour
        let mat = clock.measure { sheet = MatGrain.draw(width: 1280, height: 728) }
        print("mat drawn in \(mat)")
        #expect(sheet != nil)
    }

    @Test func browsingMovesEndsTheHintAndKeepsTheCameraOff() throws {
        let (notch, settings) = try makeNotch()
        defer { StudioModel.shared.cameraWaits = false }
        #expect(!settings.notchDeckSeen)
        notch.model.browse(.mirror)
        #expect(notch.model.tab == .mirror)
        #expect(StudioModel.shared.cameraWaits)
        #expect(settings.notchDeckSeen)
        notch.model.browse(.settings)  // not a card
        #expect(notch.model.tab == .mirror)
    }

    @Test func everyCardIsTheSameSizeInTheMiddle() throws {
        let (notch, _) = try makeNotch()
        for card in notch.model.deck {
            notch.model.tab = card
            #expect(notch.model.onStage)
            #expect(notch.model.pageSize?.width == DeckLayout.size.width && notch.model.pageSize?.height == DeckLayout.size.height)
        }
        notch.model.tab = .settings  // not a card
        #expect(!notch.model.onStage)
    }

    @Test func theNextCardStartsAtItsFrontPage() throws {
        let (notch, _) = try makeNotch()
        defer { StudioModel.shared.cameraWaits = false }
        notch.model.browse(.shelf)
        #expect(notch.model.tab == .shelf && notch.model.tool == nil)
        notch.model.tool = .main
        notch.model.browse(.music)
        #expect(notch.model.tab == .music && notch.model.tool == nil)
    }

    @Test func anotherAppsCoverShowsInPlayback() throws {
        let (notch, _) = try makeNotch()
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        let cover = NSImage(size: NSSize(width: 160, height: 90), flipped: false) { NSColor.systemOrange.setFill(); $0.fill(); return true }
        let picture = try #require(cover.tiffRepresentation).base64EncodedString()
        let json = #"{"app":"com.apple.finder","title":"A talk from anywhere","artist":"","duration":600,"elapsed":60,"at":0,"rate":0,"artwork":"\#(picture)"}"#
        notch.music.show(try #require(SystemPlaying.parse(Data(json.utf8))))
        #expect(notch.music.hasTrack && notch.music.artwork != nil && notch.music.sourceName == "Finder")
        try #require(notch.snapshot(.expanded, tab: .music)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "deck-playback-other.png"))
    }

    @Test func codeLooksLikeVSCodeAndTheRingFitsItsTarget() throws {
        let swift = "import Foundation\n\n// Is it the same backwards?\nfunc isPalindrome(_ word: String) -> Bool {\n    let letters = word.lowercased()\n    guard letters.count > 1 else { return true }\n    return letters == String(letters.reversed())  // \"level\"\n}"
        let python = "def average(prices):\n    \"\"\"An empty cart is 0.\"\"\"\n    return sum(prices) / len(prices) if prices else 0"
        let (notch, _) = try makeNotch()
        let chat = ChatModel()
        chat.addUser("palindrome check in swift?")
        chat.setAssistant("Here's a short one.\n\n```swift\n\(swift)\n```")
        notch.model.chat = chat
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(notch.snapshot(.expanded, tab: .ask, tool: .main)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "lookup-code.png"))
        let sheet = VStack(spacing: 14) {
            CodeBlock(language: "swift", code: swift)
            CodeBlock(language: "python", code: python)
            CodeBlock(language: "json", code: "{\n  \"name\": \"Deckhand\",\n  \"cards\": 7\n}")
            Text("Clear History…").frame(width: 240, height: 22).background(.white).padding(TargetRing.gap + TargetRing.glow).overlay(TargetRingView())
            HStack {
                GlassPellet()
                HoldRing(start: .now.addingTimeInterval(-NotchPanel.openDwell * 0.6), tone: .idle)
                HoldRing(start: .distantPast, tone: .idle)
            }
        }.padding(16).frame(width: 460).background(Color.gray)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        try NSBitmapImageRep(cgImage: #require(renderer.cgImage)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "code-blocks.png"))

        let ring = TargetRing(), primary = try #require(NSScreen.screens.first).frame.height
        ring.show(Rect(x: 100, y: 200, width: 240, height: 22))
        #expect(ring.frame == CGRect(x: 89, y: primary - 222 - 11, width: 262, height: 44))
        ring.show(nil)
        #expect(ring.frame == nil)
    }

    @Test func thePopUpLooksLikeLookup() async throws {
        let chat = ChatModel()
        chat.addUser("write a palindrome check in python")
        chat.setAssistant("Here's a short one.\n\n```python\nprint(word == word[::-1])\n```")
        chat.addUser("who designed the opera house in Sydney?")
        chat.setAssistant("I'm not sure, but I think it was Jørn Utzon.")
        chat.internet = InternetMode()
        chat.onClear = {}
        chat.offerLookUp()
        chat.isGrown = true
        let host = NSHostingView(rootView: ChatView(model: chat))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        for _ in 0..<3 {  // the bubbles are measured, then the window fits them, as `ChatController` does
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            window.setContentSize(chat.cardSize)
        }
        #expect(chat.cardSize.width == ChatView.width && chat.cardSize.height > 300)
        let rep = try #require(host.sharpRep())
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "chat-window.png"))
        let dark = NSColor(Paper.sheet).usingAppearance(.darkAqua), light = NSColor(Paper.sheet).usingAppearance(.aqua)
        #expect(dark < 0.2 && light > 0.9)
    }

    /// An answer arriving as the chat opens (user's report, 2027-01-02: "could be a lot smoother"): the companion stays until
    /// the card has its size, which then holds still while it grows; the words that came meanwhile follow.
    @Test func theChatGrowsInOneMove() async throws {
        let chat = ChatController()
        var measured = false
        chat.companion = .init(leave: { measured = chat.model.cardSize.height > 100; return .idle }, spawn: {}, land: { _ in })
        chat.open(logoAt: CGPoint(x: 200, y: 600), tucked: true)
        chat.model.addUser("What's the difference?")
        chat.model.isBusy = true
        chat.model.setAssistant("One runs many machines.")
        chat.untuck()
        chat.model.setAssistant("One runs many machines. The other runs one.")
        #expect(chat.model.messages.last?.text == "One runs many machines." && !measured)
        for _ in 0..<100 where chat.model.holdsWords { try await Task.sleep(for: .milliseconds(20)) }
        #expect(measured && chat.model.isGrown && chat.model.messages.last?.text == "One runs many machines. The other runs one.")
        // Finished while growing: nothing is lost.
        chat.model.holdsWords = true
        chat.model.setAssistant("Done.")
        chat.model.isBusy = false
        #expect(chat.model.messages.last?.text == "Done.")
        chat.close()
    }

    /// The companion's triangle is the chat's outline, stretched (user's ask, 2027-01-01).
    @Test func theCompanionTurnsIntoTheChat() throws {
        let size = NSHostingView(rootView: ChatView(model: ChatModel()).card).fittingSize
        func step(_ open: CGFloat) -> some View {
            ChatView(model: ChatModel()).card.modifier(ChatMorph(open: open, size: size, companion: ChatView.logoCenter, tone: .idle))
        }
        func drawn(_ view: some View) throws -> NSBitmapImageRep {
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            return try #require(host.sharpRep(scale: 1))
        }
        let steps = VStack(alignment: .leading, spacing: 16) { ForEach([0, 0.12, 0.25, 0.4, 0.55, 0.7, 0.82, 0.92, 1], id: \.self) { step($0) } }
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try drawn(steps.padding(24).background(.gray)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "chat-morph.png"))
        let first = try drawn(step(0)), last = try drawn(step(1)), logo = ChatView.logoCenter
        #expect((first.colorAt(x: Int(logo.x), y: Int(logo.y))?.alphaComponent ?? 0) > 0.9)
        #expect((first.colorAt(x: first.pixelsWide / 2, y: first.pixelsHigh / 2)?.alphaComponent ?? 1) < 0.01)
        #expect((last.colorAt(x: last.pixelsWide / 2, y: last.pixelsHigh / 2)?.alphaComponent ?? 0) > 0.9)
    }

    @Test func toolboxOpensOnItsGalleryAndFansOutNotes() throws {
        let (notch, _) = try makeNotch()
        let model = notch.model, said = (ToolHooks.capture, ToolHooks.tool)
        defer { (ToolHooks.capture, ToolHooks.tool) = said }
        var used: [String] = []
        ToolHooks.capture = { used.append($0.rawValue) }
        ToolHooks.tool = { used.append("\($0)") }
        model.browse(.toolbox)
        #expect(model.showsGallery && model.fan == nil && model.holdsOpen)
        for card in ToolCard.allCases where card != .mic {  // it would mute this Mac's
            let from = NotchController.Model.Tool.fan(card.group)
            model.tool = from
            model.use(card)
            #expect(model.tool == (card.opens ? .kit(card) : from), "\(card)")
            model.toolBack()
            #expect(model.tool == (card.opens ? from : nil), "back from \(card)")
        }
        NotchTimerClock.shared.choose(.pomodoro)
        model.use(.timer)
        #expect(NotchTimerClock.shared.mode == .pomodoro)  // the tab last used
        NotchTimerClock.shared.choose(.timer)
        #expect(used == ["screenshot", "recording", "text", "colour", "note", "qr", "markup"])
        model.use(.group(.capture))
        #expect(model.fan == .capture && !model.showsGallery)
        model.browse(.home)
        #expect(model.fan == nil && model.tool == nil && !model.showsGallery)
    }

    @Test func lookupIsACardUntilYouUseIt() throws {
        let (notch, _) = try makeNotch()
        let model = notch.model
        model.chat.addUser("what's a monad?")
        model.browse(.ask)
        #expect(model.tool == nil)  // the blue card, a conversation or not
        model.tool = .main
        model.browse(.home)
        model.browse(.ask)
        #expect(model.tool == nil)
        // Only a message sent brings up the chat.
        var sent: [String] = []
        model.chat.onSend = { text, _ in sent.append(text) }
        model.chat.draft = "  "
        model.ask()
        #expect(model.tool == nil && sent.isEmpty)
        let kept = ["what's a monad?", "plan a week in Lisbon with two kids and a grandmother", "fix my csv script", "gift ideas for a gardener", "summarise the lease", "names for a cat"].map { ChatModel.Kept(id: UUID(), title: $0, last: "Here is a short answer to start with.") }
        (model.chat.chats, model.chat.chat) = (kept, kept[0].id)
        model.chat.draft = "find my passport"
        #expect(model.tool == nil)
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(notch.snapshot(.expanded, tab: .ask, chat: model.chat)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "lookup-typed.png"))
        model.ask()
        #expect(model.tool == .main && sent == ["find my passport"] && model.chat.draft.isEmpty)
        model.tool = nil
        for (name, tool) in [("card", NotchController.Model.Tool?.none), ("chat", .main)] {
            try #require(notch.snapshot(.expanded, tab: .ask, chat: model.chat, tool: tool)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "lookup-\(name).png"))
        }
    }

    /// To look at: Think harder on and off, "Look it up" offline and online, and the brains' storage and memory.
    @Test func lookupOffersTheWebAndThinking() throws {
        let (notch, settings) = try makeNotch()
        let chat = ChatModel(), internet = InternetMode(), folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func draw(_ name: String, _ tool: NotchController.Model.Tool?) throws {
            try #require(notch.snapshot(.expanded, tab: .ask, chat: chat, tool: tool)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "lookup-\(name).png"))
        }
        chat.internet = internet
        try draw("think-off", nil)
        chat.thinksHarder = true
        try draw("think-on", nil)
        chat.messages = [.init(role: .user, text: "Who won the 1992 Booker Prize?"), .init(role: .assistant, text: "I don't have that information.")]
        chat.offerLookUp()
        try draw("offer-offline", .main)
        internet.toggle()
        chat.thinksHarder = false
        try draw("offer-online", .main)
        chat.addUser("Look it up")
        (chat.isBusy, chat.doing) = (true, "looking it up…")
        try draw("looking", .main)
        (chat.isBusy, chat.doing) = (false, nil)
        let page = WebPassage(title: "Booker Prize", url: try #require(URL(string: "https://en.wikipedia.org/wiki/Booker_Prize")), text: "", source: .wikipedia)
        chat.messages.append(.init(role: .assistant, text: "Michael Ondaatje and Barry Unsworth shared it."))
        chat.setSources([page, page])
        #expect(chat.messages.last?.sources.count == 1)
        try draw("sources", .main)
        let brains = NSHostingView(rootView: BrainPicker(settings: settings).padding(16).frame(width: 520).background(Color(nsColor: .windowBackgroundColor)))
        brains.frame.size = brains.fittingSize
        brains.layoutSubtreeIfNeeded()
        let picture = try #require(brains.bitmapImageRepForCachingDisplay(in: brains.bounds))
        brains.cacheDisplay(in: brains.bounds, to: picture)
        try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "brains.png"))
    }

    @Test func homesCalendarPicksADayAndTurnsMonths() throws {
        let day = HomeDay.shared, calendar = Calendar.current
        defer { day.pick(.now) }
        let last = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 15)))
        day.pick(last)
        #expect(day.picked == calendar.startOfDay(for: last))
        day.step(1)
        #expect(calendar.dateComponents([.year, .month, .day], from: day.picked) == DateComponents(year: 2027, month: 1, day: 1))
        #expect(calendar.component(.month, from: day.month) == 1)  // the month follows
        day.turn(1)
        #expect(calendar.component(.month, from: day.month) == 2 && calendar.component(.month, from: day.picked) == 1)
        let (notch, _) = try makeNotch()
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        day.pick(try #require(calendar.date(byAdding: .day, value: calendar.component(.day, from: .now) > 15 ? -6 : 6, to: .now)))
        try #require(notch.snapshot(.expanded, tab: .home)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "home-day.png"))
    }

    @Test func homesReminderIsForThePickedDayUnlessItNamesOne() throws {
        let calendar = Calendar.current, day = try #require(calendar.date(from: DateComponents(year: 2027, month: 3, day: 9)))
        let plain = ReminderStore.parts("call the bank", on: day)
        #expect(plain.title == "call the bank" && plain.due == DateComponents(year: 2027, month: 3, day: 9))
        let named = ReminderStore.parts("call the bank tomorrow", on: day)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: .now))
        #expect(named.title == "call the bank" && named.due?.day == calendar.component(.day, from: tomorrow))
        #expect(ReminderStore.parts("call the bank", on: nil).due == nil)
        let (notch, _) = try makeNotch()
        notch.model.hovered = .shelf
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(notch.snapshot(.expanded, tab: .home)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "home-hover.png"))
        HomeDay.shared.debugFill(events: [.init(title: "Standup", time: day), .init(title: "Lunch with Sam", time: day)],
                                 reminders: ["call the bank", "pay rent", "book the train", "water the plants", "send the form"].map { .init(title: $0, time: nil) })
        for playing in [false, true] {
            if playing { notch.music.debugFake(title: "Green Light", artist: "Lorde", duration: 234, position: 177, artwork: NSImage(size: NSSize(width: 60, height: 60))) }
            try #require(notch.snapshot(.expanded, tab: .home)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "home-list-\(playing).png"))
        }
        HomeDay.shared.debugEmpty()
        let editor = NSHostingView(rootView: AgendaEditor(entry: .init(kind: .event, key: "", title: "Lunch with Sam", date: day.addingTimeInterval(46800), timed: true), onSave: { _ in }, onCancel: {})
            .padding(14).frame(width: 310).background(Color(red: 0.83, green: 0.93, blue: 0.83)).foregroundStyle(Paper.ink))
        editor.frame = CGRect(origin: .zero, size: editor.fittingSize)
        editor.layoutSubtreeIfNeeded()
        let picture = try #require(editor.bitmapImageRepForCachingDisplay(in: editor.bounds))
        editor.cacheDisplay(in: editor.bounds, to: picture)
        try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "home-editor.png"))
    }

    /// Run by the test below: they share the one week, so never at the same time.
    private func daysAheadMoveThings() throws {
        let calendar = Calendar.current, week = HomeWeek.shared
        let today = calendar.startOfDay(for: .now)
        func day(_ count: Int, _ hour: Int = 0) throws -> Date {
            let start = try #require(calendar.date(byAdding: .day, value: count, to: today))
            return try #require(calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start))
        }
        let (next, after) = (try day(1), try day(2)), (nineNext, fiveAfter) = (try day(1, 9), try day(2, 17))
        // An event over several days goes on by as many as it's dragged, from any of them.
        let trip = AgendaEntry(kind: .event, key: "t", title: "Trip", date: try day(0, 9), timed: true)
        #expect(trip.moved(from: next, to: after)?.date == nineNext)
        #expect(trip.moved(from: today, to: nil) == nil && trip.moved(from: today, to: today) == nil)
        // An overdue reminder goes to the day itself, at its time.
        let late = AgendaEntry(kind: .reminder, key: "l", title: "Call", date: try day(-4, 17), timed: true)
        #expect(late.moved(from: today, to: after)?.date == fiveAfter)
        let loose = try #require(late.moved(from: today, to: nil))
        #expect(loose.someday && !loose.timed)
        #expect(loose.moved(from: nil, to: next).map { !$0.someday && !$0.timed && $0.date == next } == true)
        #expect(AgendaEntry(kind: .event, key: "h", title: "Holiday", date: today, timed: false, editable: false).moved(from: today, to: next) == nil)
        #expect(HomeWeek.read("Renew the passport someday.", on: today).day == nil && HomeWeek.read("call mom", on: today).day == today)
        #expect(HomeWeek.preview("Call mom", on: nil) == "call mom · someday" && HomeWeek.preview(" ", on: today) == nil)
        #expect(ReminderStore.parts("call mom tomorrow at 5 pm", on: today).due?.hour == 17)

        week.open(on: today)
        defer { week.debugEmpty() }
        let review = AgendaEntry(kind: .event, key: "r", title: "Design review", date: try day(0, 18), timed: true, others: true)
        week.debugFill([nil: [.init(kind: .reminder, key: "p", title: "renew passport", date: .distantPast, timed: false, someday: true)],
                        today: [.init(kind: .reminder, key: "b", title: "call the bank", date: try day(0, 17), timed: true), review,
                                .init(kind: .reminder, key: "s", title: "prep slides", date: today, timed: false)],
                        next: [.init(kind: .event, key: "g", title: "Gym", date: try day(1, 19), timed: true)],
                        after: [.init(kind: .event, key: "n", title: "New Year’s Day", date: after, timed: false, editable: false, holiday: true)]])
        let (notch, _) = try makeNotch()
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func picture(_ name: String) throws {
            try #require(notch.snapshot(.expanded, tab: .home, tool: .week)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name).png"))
        }
        // Others are invited: asked first, then it moves.
        #expect(!week.drop(review, from: today, to: next))
        #expect(week.lists[today]?.contains(review) == true)
        try picture("home-week-asks")
        week.answer(true)
        #expect(week.lists[today]?.count == 2 && week.lists[next]?.map(\.title) == ["Design review", "Gym"])
        #expect(week.tag == nil)  // where it landed says it
        try picture("home-week")
        #expect(HomeWeekPage.day(at: CGPoint(x: 599, y: 100)) == 3 && HomeWeekPage.day(at: CGPoint(x: 10, y: 260)) == nil)
    }

    /// One with no time counts as midnight: on its own day, not the day before (user's report, 2026-12-30).
    @Test func aRemindersDayIsItsOwn() throws {
        let calendar = Calendar.current, store = EKEventStore(), today = calendar.startOfDay(for: .now)
        func day(_ count: Int) throws -> Date { try #require(calendar.date(byAdding: .day, value: count, to: today)) }
        func shows(_ due: Date, timed: Bool = false, on day: Date) throws -> Bool {
            let reminder = EKReminder(eventStore: store)
            reminder.dueDateComponents = calendar.dateComponents(timed ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: due)
            return try #require(MorningBrief.due(on: day, in: store)).evaluate(with: reminder)
        }
        #expect(try shows(day(1), on: day(1)) && !shows(day(1), on: today) && !shows(day(1), on: day(2)))
        #expect(try shows(day(1).addingTimeInterval(86340), timed: true, on: day(1)))
        #expect(try shows(today, on: today) && shows(day(-3), on: today))  // overdue ones too
    }

    /// A real press, drag and release on the days ahead.
    @Test func theDaysAheadAreDraggedByHand() async throws {
        try daysAheadMoveThings()
        let calendar = Calendar.current, week = HomeWeek.shared, today = calendar.startOfDay(for: .now), size = CalculatorPage.size
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        week.open(on: today)
        defer { week.debugEmpty() }
        week.debugFill([today: [.init(kind: .reminder, key: "b", title: "call the bank", date: today, timed: false),
                                .init(kind: .event, key: "g", title: "Gym", date: today.addingTimeInterval(68400), timed: true)]])
        let (notch, _) = try makeNotch()
        let host = FirstClickView(rootView: AnyView(HomeWeekPage(model: notch.model).padding(12)))
        host.frame = NSRect(x: 0, y: 0, width: size.width + 24, height: size.height + 24)
        let window = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.alphaValue = 0
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(200))
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) async throws {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x + 12, y: size.height + 12 - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
            try await Task.sleep(for: .milliseconds(16))
        }
        func drag(from: CGPoint, to: CGPoint) async throws {
            try await send(.leftMouseDown, from.x, from.y)
            for step in 1...12 {
                let along = CGFloat(step) / 12
                try await send(.leftMouseDragged, from.x + (to.x - from.x) * along, from.y + (to.y - from.y) * along)
            }
            try await send(.leftMouseUp, to.x, to.y)
            try await Task.sleep(for: .milliseconds(100))
        }
        let left = HomeWeekPage.width + HomeWeekPage.gap
        try await drag(from: CGPoint(x: left + 60, y: 73), to: CGPoint(x: 2 * left + 60, y: 120))  // by its words
        #expect(week.lists[next]?.map(\.title) == ["call the bank"])
        try await drag(from: CGPoint(x: left + 120, y: 73), to: CGPoint(x: 2 * left + 60, y: 200))  // by the space beside them
        #expect(week.lists[next]?.map(\.title) == ["Gym", "call the bank"])
        try await drag(from: CGPoint(x: 2 * left + 16, y: 109), to: CGPoint(x: 60, y: 150))  // by its circle, to someday
        #expect(week.lists[nil]?.map(\.title) == ["call the bank"])

        // The same in the whole notch, with its cards round it.
        week.debugFill([today: [.init(kind: .reminder, key: "b", title: "call the bank", date: today, timed: false)]])
        var hand: Task<Void, Error>?
        let size2 = NSSize(width: DeckLayout.size.width + 60, height: DeckLayout.size.height + 30)
        _ = await notch.film(tab: .home, tool: .week, at: 1) {
            hand = Task { @MainActor in
                let panel = try #require(NSApp.windows.first { $0.frame.minX < -15000 && $0.frame.width == size2.width })
                let corner = CGPoint(x: (size2.width - DeckLayout.card.width) / 2 + DeckLayout.page.leading,
                                     y: DeckLayout.cardTop(DeckLayout.top(notch.model.notch)) + DeckLayout.strip + DeckLayout.page.top)
                @MainActor func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) async throws {
                    panel.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: corner.x + x, y: size2.height - corner.y - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                    windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
                    try await Task.sleep(for: .milliseconds(16))
                }
                try await send(.leftMouseDown, left + 60, 73)
                for step in 1...12 { try await send(.leftMouseDragged, left + 60 + CGFloat(step) * left / 12, 73 + CGFloat(step) * 4) }
                try await send(.leftMouseUp, 2 * left + 60, 121)
            }
        }
        try await hand?.value
        #expect(week.lists[next]?.map(\.title) == ["call the bank"])
    }

    /// On a calendar never saved: only this country's holidays are flagged, others are left out.
    @Test func onlyThisCountrysHolidayCalendarCounts() {
        let calendar = EKCalendar(for: .event, eventStore: EKEventStore())
        calendar.title = "Holidays in Singapore"
        #expect(HolidayCalendars.kind(of: calendar, here: "SG") == .none)  // the user's own, whatever its name
        #expect(HolidayCalendars.kind(title: "Holidays in Singapore", address: nil, marked: false, here: "SG") == .here)
        #expect(HolidayCalendars.kind(title: "US Holidays", address: "https://calendars.icloud.com/holidays/us_en.ics", marked: true, here: "SG") == .elsewhere)
        #expect(HolidayCalendars.kind(title: "Birthdays", address: nil, marked: false, here: "SG") == .none)
        #expect(HolidayCalendars.kind(title: "Holidays", address: nil, marked: true, here: "SG") == .elsewhere)
    }

    @Test func homeFollowsTheDayAndFlagsAHoliday() async throws {
        let calendar = Calendar.current
        func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date { try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9))) }
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch"), (notch, _) = try makeNotch()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        HomeDay.shared.pick(.now)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: .now))
        HomeDay.shared.catchUp(now: tomorrow)
        #expect(calendar.isDate(HomeDay.shared.picked, inSameDayAs: tomorrow))
        HomeDay.shared.pick(try date(2030, 5, 4))
        HomeDay.shared.catchUp(now: tomorrow)
        #expect(calendar.isDate(HomeDay.shared.picked, inSameDayAs: try date(2030, 5, 4)))
        HomeDay.shared.pick(try date(2027, 1, 1))
        await HomeDay.shared.refresh()
        HomeDay.shared.debugFill(events: [.init(title: "Lunch with Sam", time: .now)], reminders: [.init(title: "call the bank", time: nil)], holiday: "New Year’s Day")
        try #require(notch.snapshot(.expanded, tab: .home)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "home-holidays.png"))
        HomeDay.shared.debugEmpty()
    }

    @Test func aChromeThatHasQuitHasNoTabs() {
        #expect(ChromeTabs.readAll(pid: 99_999).isEmpty && ChromeTabs.read(pid: 99_999, at: nil).isEmpty)
    }

    /// On unsaved items: the user's own calendar is never touched.
    @Test func changingAnEventOrReminderKeepsTheRest() throws {
        let store = EKEventStore(), calendar = Calendar.current
        let nine = try #require(calendar.date(from: DateComponents(year: 2027, month: 3, day: 9, hour: 9))), ten = nine.addingTimeInterval(3600)
        let event = EKEvent(eventStore: store)
        (event.title, event.startDate, event.endDate) = ("Standup", nine, nine.addingTimeInterval(900))
        var entry = AgendaEntry(kind: .event, key: "", title: "Daily", date: nine, timed: true)
        AgendaStore.apply(entry, to: event)
        #expect(event.title == "Daily" && event.startDate == nine && event.endDate == nine.addingTimeInterval(900))
        entry.date = ten
        AgendaStore.apply(entry, to: event)
        #expect(event.startDate == ten && event.endDate == ten.addingTimeInterval(900) && !event.isAllDay)  // as long as before
        (entry.timed, entry.date) = (false, calendar.startOfDay(for: ten))
        AgendaStore.apply(entry, to: event)
        #expect(event.isAllDay && calendar.isDate(event.startDate, inSameDayAs: ten) && calendar.isDate(event.endDate, inSameDayAs: ten))
        (entry.timed, entry.date) = (true, nine)
        AgendaStore.apply(entry, to: event)
        #expect(!event.isAllDay && event.startDate == nine && event.endDate == ten)  // an hour

        // An all-day trip renamed is still as long; moved, too.
        let trip = EKEvent(eventStore: store), day = calendar.startOfDay(for: nine), later = try #require(calendar.date(byAdding: .day, value: 7, to: day))
        (trip.title, trip.startDate, trip.endDate, trip.isAllDay) = ("Lisbon", day, try #require(calendar.date(byAdding: .day, value: 2, to: day)), true)
        let length = trip.endDate.timeIntervalSince(trip.startDate)
        var moved = AgendaEntry(kind: .event, key: "", title: "Porto", date: trip.startDate, timed: false)
        AgendaStore.apply(moved, to: trip)
        #expect(trip.title == "Porto" && trip.endDate.timeIntervalSince(trip.startDate) == length)
        moved.date = later
        AgendaStore.apply(moved, to: trip)
        #expect(trip.isAllDay && calendar.isDate(trip.startDate, inSameDayAs: later) && abs(trip.endDate.timeIntervalSince(trip.startDate) - length) < 7200)

        let reminder = EKReminder(eventStore: store)
        reminder.dueDateComponents = DateComponents(year: 2027, month: 3, day: 9)
        var due = AgendaEntry(kind: .reminder, key: "", title: "Pay rent", date: day, timed: false)
        AgendaStore.apply(due, to: reminder, moved: false)
        #expect(reminder.title == "Pay rent" && reminder.dueDateComponents?.hour == nil && (reminder.alarms ?? []).isEmpty)
        (due.date, due.timed) = (ten, true)
        AgendaStore.apply(due, to: reminder, moved: true)
        #expect(reminder.dueDateComponents?.hour == 10 && reminder.alarms?.map(\.absoluteDate) == [ten])
        due.timed = false
        AgendaStore.apply(due, to: reminder, moved: true)
        #expect(reminder.dueDateComponents?.hour == nil && (reminder.alarms ?? []).isEmpty)
    }

    @Test func aBoxOnTheScreenIsThatPartOfTheWindow() {
        let window = CGRect(x: 100, y: 50, width: 1000, height: 500)
        #expect(MonitorModel.part(of: window, under: CGRect(x: 600, y: 50, width: 500, height: 250)) == CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5))
        // What's past the window's edge is left out.
        #expect(MonitorModel.part(of: window, under: CGRect(x: 0, y: 300, width: 350, height: 900)) == CGRect(x: 0, y: 0.5, width: 0.25, height: 0.5))
        #expect(MonitorModel.part(of: window, under: CGRect(x: 1097, y: 60, width: 200, height: 200)) == nil)
    }

    /// Another tab in front never shows: the watched one's picture stays, and carries on when it's back.
    @Test func watchStaysOnItsTab() async throws {
        func frame() throws -> CVPixelBuffer {
            var made: CVPixelBuffer?
            CVPixelBufferCreate(nil, 8, 8, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
            return try #require(made)
        }
        let monitor = MonitorModel()
        func shows(_ frame: CVPixelBuffer) -> Bool {
            guard let shown = monitor.layer.contents, let surface = CVPixelBufferGetIOSurface(frame)?.takeUnretainedValue() else { return false }
            return (shown as AnyObject) === surface
        }
        var front = true, title = "Mine"
        monitor.pinned(to: .init(inFront: { front }, title: { title }))
        let mine = try frame(), early = try frame(), other = try frame(), back = try frame()
        monitor.take(mine)
        #expect(monitor.layer.contents == nil)  // not before the browser has said
        await monitor.ask()
        try await Task.sleep(for: .milliseconds(400))
        #expect(shows(mine) && !monitor.waiting)
        monitor.take(early)  // the other tab's, before the title changed
        (front, title) = (false, "Other")
        monitor.take(other)
        try await Task.sleep(for: .milliseconds(100))
        #expect(shows(mine) && monitor.waiting)
        (front, title) = (true, "Mine, changed")
        monitor.take(back)
        try await Task.sleep(for: .milliseconds(500))
        #expect(shows(back) && !monitor.waiting)

        // With a video in it, that plays on while its tab is behind another, whole.
        let video = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        var letGo = false
        monitor.pinned(to: .init(inFront: { front }, title: { title }, video: { $0 ? video : nil }, letGo: { letGo = true }))
        front = false
        await monitor.ask()
        #expect(monitor.borrowed && !monitor.waiting && (monitor.layer.contents as AnyObject) === video)
        front = true
        monitor.take(back)
        try await Task.sleep(for: .milliseconds(500))
        #expect(shows(back) && !monitor.borrowed)
        monitor.pinned(to: nil)
        #expect(letGo)
    }

    @Test func everyToolIsUnderOneTile() {
        let shown = ToolGroup.allCases.flatMap(\.tools)
        #expect(shown.count == ToolCard.allCases.count && Set(shown) == Set(ToolCard.allCases))
        for group in ToolGroup.allCases { #expect(group.headline.hasPrefix("\(group.tools.count) ")) }
    }

    @Test func theArrowsGoRoundTheTools() throws {
        let (notch, _) = try makeNotch()
        let model = notch.model
        model.browse(.toolbox)
        #expect(!model.toolKey(x: 1, y: 0) && model.picked == nil)  // still between the cards
        #expect(model.toolKey(x: 0, y: 1) && model.picked == .group(.capture))
        #expect(model.toolKey(x: -1, y: 0) && model.picked == .group(.capture))
        #expect(model.toolKey(x: 1, y: 0) && model.picked == .group(.desk))
        #expect(model.toolKey(x: 0, y: 1) && model.picked == .group(.upkeep))
        #expect(model.toolKey(x: 0, y: 1) && model.picked == .group(.upkeep))
        model.use(.group(.controls))
        #expect(model.toolKey(x: 1, y: 0) && model.picked == .tool(.displays))
        #expect(model.toolKey(x: 1, y: 0) && model.picked == .tool(.volume))
        for _ in 0..<4 { _ = model.toolKey(x: 1, y: 0) }
        #expect(model.picked == .tool(.mic))  // the end of the first row
        #expect(model.toolKey(x: -1, y: 0) && model.toolKey(x: 0, y: 1) && model.picked == .tool(.windows))
        model.use(.group(.desk))
        #expect(model.toolKey(x: 1, y: 0) && model.toolKey(x: 0, y: 1) && model.picked == .tool(.timer))
        #expect(model.toolKey(x: 1, y: 0) && model.toolKey(x: 0, y: -1) && model.picked == .tool(.note))
    }

    /// Pointed at while the notes are being drawn, the lined page stays in; then it comes out by itself.
    @Test func theLinedPageWaitsForTheDrawings() async throws {
        let (notch, _) = try makeNotch()
        let model = notch.model, folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, moment) in [("early", 0.9), ("done", NoteLayout.drawn(6) + 0.6)] {
            let picture = try #require(await notch.film(tab: .toolbox, tool: nil, at: moment) {
                model.use(.group(.capture))
                model.picked = .tool(.text)
            })
            #expect(model.drawing == (name == "early" && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion))
            try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "note-page-\(name).png"))
        }
        model.tool = nil
        #expect(!model.drawing)
    }

    /// A card under the pointer grows and tilts: all of it stays in the window, on either side, with jobs or not.
    @Test func aLiftedCardIsNeverCutOff() {
        let side: CGFloat = DeckLayout.size.width / 2 - 15.9, bottom: CGFloat = DeckLayout.size.height - 15.9
        for four in [false, true] {
            for away in -4...4 where away != 0 && (four || abs(away) < 4) {
                let place = DeckFan.place(away, out: true, four: four)
                let move = DeckFan.inward(x: place.x, y: place.y, scale: place.scale, tilt: place.tilt)
                let grown = place.scale * DeckFan.lift.scale
                let turn = CGFloat(place.tilt + (away < 0 ? -1 : 1) * -DeckFan.lift.tilt) * .pi / 180
                for corner in [CGPoint(x: -80, y: -59), CGPoint(x: 80, y: -59), CGPoint(x: -80, y: 59), CGPoint(x: 80, y: 59)] {
                    let across: CGFloat = corner.x * cos(turn) - corner.y * sin(turn)
                    let down: CGFloat = corner.x * sin(turn) + corner.y * cos(turn)
                    let x: CGFloat = place.x + move.width + across * grown
                    let y: CGFloat = place.y + 59 + move.height + down * grown
                    #expect(abs(x) <= side, "\(away) \(four)")
                    #expect(y >= 0 && y <= bottom, "\(away) \(four)")
                }
            }
        }
    }

    @Test func notesStayInsideTheFan() {
        func top(_ place: NoteLayout.Place) -> CGFloat { place.y + NoteLayout.size.height / 2 * (1 - place.scale) }
        for group in ToolGroup.allCases {
            let places = group.tools.map(NoteLayout.place)
            #expect(places.map(\.turn).sorted() == (0..<group.tools.count).map(Double.init), "each has its own turn")
            #expect(places.last?.turn == 0 && places.first?.turn == 1)
            for (index, place) in places.enumerated() {
                let page = top(place) + NoteLayout.planTop(low: index >= NoteLayout.across(places.count)) * place.scale
                let half = NoteLayout.size.width / 2 * place.scale, top = top(place)
                #expect(abs(place.x) + NoteLayout.room * place.scale + half + 10 < DeckLayout.size.width / 2)
                #expect(place.x + (NoteLayout.room - NoteLayout.reach) * place.scale - half > -DeckLayout.size.width / 2, "its yellow page")
                #expect(top > 32 + NotesHead.size.height && page + NoteLayout.plan.height * place.scale + 16 < DeckLayout.size.height)
            }
        }
    }

    @Test func undoListsNothingUntilTurnedOnAndForgetsAfterADay() throws {
        let defaults = try #require(UserDefaults(suiteName: "UndoTests-\(UUID())"))
        let history = UndoHistory(defaults: defaults), home = NSHomeDirectory(), now = Date()
        #expect(!history.on && history.entries.isEmpty)
        history.record([FileMove(from: "\(home)/Desktop/a.txt", to: "\(home)/.Trash/a.txt"), FileMove(from: "\(home)/Desktop/b.txt", to: "\(home)/.Trash/b.txt")], at: now)
        #expect(history.entries.map(\.words) == ["Trashed 2 files from Desktop"])  // together
        history.record([FileMove(from: "\(home)/Desktop/c.txt", to: "\(home)/Desktop/d.txt")], at: now)
        #expect(history.entries.first?.words == "Renamed d.txt from c.txt")
        history.prune(now: now.addingTimeInterval(25 * 3600))
        #expect(history.entries.isEmpty)
    }

    @Test func undoPutsAFileBack() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "UndoTests-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = folder.appending(path: "old.txt").path, new = folder.appending(path: "new.txt").path
        try "hello".write(toFile: new, atomically: true, encoding: .utf8)
        let history = UndoHistory(defaults: try #require(UserDefaults(suiteName: "UndoTests-\(UUID())")))
        history.record([FileMove(from: old, to: new)])
        #expect(await history.undo(try #require(history.entries.first)) == "new.txt is back ✓")
        #expect(try String(contentsOfFile: old, encoding: .utf8) == "hello")
        #expect(history.entries.isEmpty)
    }

    @Test func theClipboardIsSearchedByWords() {
        let link = ClipboardHistory.Entry(text: "https://github.com/bala", at: Date()), picture = ClipboardHistory.Entry(picture: "a.png", at: Date())
        #expect(link.matches("") && link.matches("BALA github") && !link.matches("bala gitlab"))
        #expect(picture.matches("pict") && !picture.matches("github"))
    }

    @Test func keyboardsAndMiceHaveNoDisconnect() {
        #expect(BluetoothDevice.look(name: "Magic Keyboard", major: 0).input)
        #expect([WiFiState(), .init(on: true), .init(on: true, signal: -52, speed: 866), .init(on: true, signal: -70), .init(on: true, signal: -80)].map(\.words)
            == ["Off", "On, not connected", "Connected · strong signal · 866 Mbps", "Connected · good signal", "Connected · weak signal"])
        print("ACCESSORIES", BluetoothDevices.accessories())
        #expect(BluetoothDevices.accessories().values.allSatisfy { (0...100).contains($0) })
        #expect(!BluetoothDevice.look(name: "Balaji's AirPods Pro", major: 0).input)
        #expect(BluetoothDevice.look(name: "Balaji's AirPods Pro", major: 0).symbol == "airpodspro")
    }

    /// Pictures of the motions, to look at: `TEST_RUNNER_CLICKBAIT_FILM=1` (half a minute).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_FILM"] != nil)) func film() async throws {
        let (notch, settings) = try makeNotch()
        settings.notchDeckSeen = true
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = notch.model
        let films: [(String, NotchController.Model.Tab, NotchController.Model.Tool?, () -> Void)] = [
            ("tool-close", .toolbox, .kit(.timer), { model.toolBack() }),
            ("notes-out", .toolbox, nil, { model.use(.group(.capture)) }), ("note-hover", .toolbox, .fan(.capture), { model.picked = .tool(.text) }),
            ("note-open", .toolbox, .fan(.desk), { model.use(.timer) }), ("uninstall-open", .toolbox, .fan(.upkeep), { model.use(.uninstall) }),
            ("lookup-open", .home, nil, { model.tab = .ask }), ("lookup-chat", .ask, nil, { model.tool = .main }), ("lookup-back", .ask, .main, { model.tool = nil }),
        ]
        for (name, tab, tool, change) in films {
            for (index, moment) in [0.05, 0.12, 0.2, 0.3, 0.45, 0.8].enumerated() {
                let picture = try #require(await notch.film(tab: tab, tool: tool, at: moment, change))
                try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "film-\(name)-\(index).png"))
            }
        }
    }

    /// The white cards come out though they were built before they were asked for: from their tile once Toolbox is still, and
    /// back from a tool opened directly (user's report, 2026-12-31: "what happened to the toolbox white cards?").
    @Test(arguments: [nil, NotchController.Model.Tool.kit(.timer)]) func cardsBuiltEarlyStillComeOut(tool: NotchController.Model.Tool?) async throws {
        let (notch, settings) = try makeNotch()
        settings.notchDeckSeen = true
        let model = notch.model
        model.settled = true
        let picture = try #require(await notch.film(tab: .toolbox, tool: tool, at: 1.6) {
            if tool == nil { model.use(.group(.desk)) } else { model.toolBack() }
        })
        #expect(model.fan == .desk)
        // The cards' warm white covers a good part of the picture; without them there's only the heading.
        var white = 0, seen = 0
        for x in stride(from: 0, to: picture.pixelsWide, by: 12) {
            for y in stride(from: 0, to: picture.pixelsHigh, by: 12) {
                guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                seen += 1
                if min(color.redComponent, color.greenComponent, color.blueComponent) > 0.8 { white += 1 }
            }
        }
        print("CARDS", tool as Any, white, "of", seen)
        #expect(Double(white) > Double(seen) * 0.1)
    }

    /// Pointed at once its cards are out and drawn, a card's lined page slides out, though the cards were built before they were
    /// asked for (user's report, 2027-01-01: "where are the notes that slide out from behind the 6 toolbox cards").
    @Test(arguments: [true, false], [ToolCard.text, .windows]) func theLinedPageComesOut(builtEarly: Bool, card: ToolCard) async throws {
        let (notch, settings) = try makeNotch()
        settings.notchDeckSeen = true
        let model = notch.model
        model.settled = builtEarly
        func yellow(_ pointedAt: Bool) async throws -> Int {
            let picture = try #require(await notch.film(tab: .toolbox, tool: nil, at: NoteLayout.drawn(6) + 1.6) {
                model.use(.group(card.group))
                if pointedAt { Task { try? await Task.sleep(for: .seconds(NoteLayout.drawn(6) + 0.6)); model.picked = .tool(card) } }
            })
            let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "page-\(builtEarly)-\(card)-\(pointedAt).png"))
            var count = 0
            for x in stride(from: 0, to: picture.pixelsWide, by: 8) {
                for y in stride(from: 0, to: picture.pixelsHigh, by: 8) {
                    guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if color.redComponent > 0.85, color.redComponent - color.blueComponent > 0.18 { count += 1 }
                }
            }
            return count
        }
        let without = try await yellow(false), with = try await yellow(true)
        print("PAGE", builtEarly, card, without, with)
        #expect(with > without + 80)
    }

    /// The opening and the closing, a frame each, to compare: `TEST_RUNNER_CLICKBAIT_FILM=1`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_FILM"] != nil)) func filmFold() async throws {
        let (notch, _) = try makeNotch()
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch"), model = notch.model
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, moment) in [0.08, 0.2, 0.32, 0.44, 0.56].enumerated() {
            let opening = try #require(await notch.film(tab: .music, from: .collapsed, at: moment) { model.state = .expanded })
            try opening.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "fold-open-\(index).png"))
            let closing = try #require(await notch.film(tab: .music, at: moment) { (model.folding, model.state) = (true, .collapsed) })
            try closing.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "fold-close-\(index).png"))
        }
        model.folding = false
    }

    @Test func aGrowingToolStartsExactlyOverItsPlace() {
        // The open card shrunk onto its note, and the note grown onto the open card.
        for size in [DeckLayout.tile, NoteLayout.size] {
            let full = ToolGrowth.full(size)
            #expect(abs(full.width * size.width - DeckLayout.card.width) < 0.01 && abs(full.height * size.height - DeckLayout.card.height) < 0.01)
            #expect(ToolGrowth.middle(32, size) + size.height / 2 == 32 + DeckLayout.card.height / 2)
        }
    }

    @Test func muteIsKeptAndTurningASwitchOnEndsIt() throws {
        let defaults = try #require(UserDefaults(suiteName: "NotchDeckTests-\(UUID())")), settings = AppSettings(defaults: defaults)
        #expect(!settings.muted)
        settings.muted = true
        #expect(settings.soundCues && settings.speakAnswers && AppSettings(defaults: defaults).muted)
        (settings.soundCues, settings.speakAnswers) = (false, false)
        #expect(settings.muted)
        settings.soundCues = true
        #expect(!settings.muted)
    }

    /// A file from the ring, whatever card was open, ends as one dropped on Lookup does (user's reports, 2026-12-27).
    @Test func theRingsChatLooksLikeADroppedFiles() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let picture = folder.appending(path: "ring-picture.png")
        let drawn = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { NSColor.systemTeal.setFill(); $0.fill(); return true }
        try NSBitmapImageRep(data: #require(drawn.tiffRepresentation))?.representation(using: .png, properties: [:])?.write(to: picture)
        var dropped: NSBitmapImageRep?
        for (name, tab, tool, old) in [("dropped", .ask, nil, false), ("ring-toolbox", .toolbox, .kit(.switches), false), ("ring-home", .home, nil, false),
                                       ("ring-chat", .ask, .main, true)] as [(String, NotchController.Model.Tab, NotchController.Model.Tool?, Bool)] {
            let (notch, _) = try makeNotch(), chat = ChatModel()
            notch.model.chat = chat
            if old { chat.messages = [.init(role: .user, text: "Which painting is this?"), .init(role: .assistant, text: "The Mona Lisa.")] }
            let film = await notch.film(tab: tab, tool: tool, at: 2.5) {
                chat.messages = []
                chat.addUser("ring-picture.png", files: [picture])
                chat.isBusy = true
                notch.showLookup()
            }
            let shot = try #require(film)
            try shot.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "way-\(name).png"))
            guard let dropped else { dropped = shot; continue }
            var off = 0, all = 0
            // The open card's panel: the side cards may be lifted.
            for x in stride(from: shot.pixelsWide / 4, to: shot.pixelsWide * 3 / 4, by: 8) {
                for y in stride(from: 0, to: shot.pixelsHigh, by: 8) {
                    all += 1
                    if let a = dropped.colorAt(x: x, y: y), let b = shot.colorAt(x: x, y: y), abs(a.redComponent - b.redComponent) > 0.2 { off += 1 }
                }
            }
            #expect(Double(off) / Double(all) < 0.005, "\(name): the field, back arrow or answer is missing")
        }
    }

    /// From the ring with another card open: the card first, then its chat (user's report, 2026-12-27).
    @Test func theRingOpensLookupAsAClickDoes() async throws {
        let (notch, _) = try makeNotch()
        notch.model.state = .expanded
        defer { notch.model.state = .collapsed }
        notch.model.tab = .toolbox
        notch.model.tool = .kit(.switches)
        notch.model.chat.addUser("notes.txt")
        notch.showLookup()
        #expect(notch.model.tab == .ask && notch.model.tool == nil)
        #expect(notch.model.sliding != NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        try await Task.sleep(for: .seconds(1.5))
        #expect(!notch.model.sliding && notch.model.tool == .main)
        // Again, on its chat: it stays there.
        notch.showLookup()
        #expect(notch.model.tool == .main)
    }

    /// Sending, and the answer coming, leave the cursor in the field (user, 2027-01-02: "should not have to click to reply").
    @Test func theNextMessageNeedsNoClick() async throws {
        let (notch, _) = try makeNotch(), chat = ChatModel()
        notch.model.chat = chat
        notch.model.tab = .ask
        notch.model.tool = .main
        chat.messages = [.init(role: .user, text: "hi"), .init(role: .assistant, text: "Hello.")]
        chat.onSend = { text, _ in chat.addUser(text); chat.isBusy = true }
        let host = FirstClickView(rootView: AnyView(LookupChat(model: notch.model, chat: chat, onWalk: { _ in }, onClose: {}) { EmptyView() }.frame(height: 400)))
        host.frame = NSRect(x: 0, y: 0, width: DeckLayout.card.width, height: 400)
        let window = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.alphaValue = 0
        window.orderFrontRegardless()
        defer { window.close() }
        func field() -> NSTextView? { (window.firstResponder as? NSTextView).flatMap { $0.isEditable ? $0 : nil } }
        try await Task.sleep(for: .milliseconds(400))
        for turn in 1...2 {
            let typing = try #require(field(), "turn \(turn): the cursor isn't in the field")
            typing.insertText("question \(turn)", replacementRange: typing.selectedRange())
            typing.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            try await Task.sleep(for: .milliseconds(200))
            #expect(chat.messages.last?.text == "question \(turn)" && field() != nil, "turn \(turn): lost on sending")
            chat.setAssistant("An answer.")
            chat.isBusy = false
            try await Task.sleep(for: .milliseconds(200))
            #expect(field() != nil && notch.model.editing, "turn \(turn): lost once answered")
        }
    }

    /// "shelf it!" while something's held over Inventory; not for the Shelf's own on its way out, nor once let go.
    @Test func aDragToTheTopSaysShelfIt() throws {
        let (notch, _) = try makeNotch(), model = notch.model, say = TakeMeThere.say
        var said: [String?] = []
        TakeMeThere.say = { said.append($0) }
        defer { TakeMeThere.say = say; model.state = .collapsed }
        let screen = try #require(NSScreen.screens.first)
        model.activeDisplay = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        model.state = .expanded
        notch.showWatch()
        model.tab = .shelf
        let top = CGPoint(x: screen.frame.midX, y: screen.frame.maxY - 60), away = CGPoint(x: screen.frame.minX + 5, y: screen.frame.minY + 5)
        for point in [away, top, top, away, top] { notch.dragMoved(to: point) }
        #expect(said == ["shelf it!", nil, "shelf it!"])
        notch.dragEnded()
        #expect(said.last == .some(nil) && said.count == 4)
        for point in [top, away, top] { notch.dragMoved(to: point) }
        #expect(said.count == 4)
    }

    /// Only the open notch takes the keyboard, and typing with the cursor nowhere goes into Lookup's field.
    @Test func typingGoesToTheOpenChat() throws {
        let (notch, _) = try makeNotch(), model = notch.model
        let screens = NSScreen.screens.compactMap { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
        model.state = .expanded
        defer { model.state = .collapsed }
        for screen in screens {
            model.activeDisplay = screen
            notch.showWatch()
            #expect(notch.keyboardDisplays == [screen])
        }
        model.sliding = false
        model.tab = .ask
        model.tool = .main
        model.editing = false
        let asked = model.chat.focusRequest
        #expect(!notch.typeOn(" ") && !notch.typeOn("\r") && !notch.typeOn("\u{F702}") && !notch.typeOn("\u{7F}"))
        #expect(notch.typeOn("o") && notch.typeOn("k") && notch.typeOn(" ") && model.chat.draft == "ok " && model.chat.focusRequest == asked + 3)
        model.editing = true
        #expect(!notch.typeOn("x"))
        model.editing = false
        model.tab = .home
        #expect(!notch.typeOn("x") && model.chat.draft == "ok ")
    }

    /// The user was locked out for the whole five minutes (2026-12-27): Done must be found, and work, once locked.
    @Test func cleaningsDoneWorksOnceLocked() async throws {
        let cleaning = CleaningMode()
        cleaning.allowed = true
        let window = NSPanel(contentRect: NSRect(x: 200, y: 200, width: 620, height: 320), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.alphaValue = 0
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: CleaningPage(cleaning: cleaning).frame(width: 620, height: 320))
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(400))
        let before = try #require(cleaning.done())
        cleaning.on = true
        try await Task.sleep(for: .milliseconds(600))
        let done = cleaning.done()
        let spot = try #require(done)
        #expect(spot == before)
        let primary = try #require(NSScreen.screens.first).frame.height
        let at = CGPoint(x: spot.midX - window.frame.minX, y: primary - spot.midY - window.frame.minY)
        #expect(!cleaning.takes(1, key: 0, at: CGPoint(x: spot.midX, y: spot.midY)))
        for (type, wait) in [(NSEvent.EventType.leftMouseDown, 60), (.leftMouseUp, 300)] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            window.sendEvent(event)
            try await Task.sleep(for: .milliseconds(wait))
        }
        #expect(!cleaning.on)
    }

    @Test func cleaningTakesAllButDone() {
        let cleaning = CleaningMode(), outside = CGPoint(x: 5, y: 5), inside = CGPoint(x: 120, y: 110)
        cleaning.allowed = true
        #expect(!cleaning.takes(1, key: 0, at: outside))  // Done lost: the click gets through
        cleaning.start()
        #expect(!cleaning.on)  // no Done showing (or no Accessibility): it never says it's locked
        cleaning.done = { CGRect(x: 100, y: 100, width: 80, height: 30) }
        for type in CleaningMode.taken { #expect(cleaning.takes(type, key: 12, at: outside)) }
        #expect(cleaning.wiped == [12] && cleaning.padWiped)
        // A press on Done gets through whole, even let go beside it; one that began elsewhere doesn't.
        #expect(!cleaning.takes(1, key: 0, at: inside) && !cleaning.takes(6, key: 0, at: outside) && !cleaning.takes(2, key: 0, at: outside))
        #expect(cleaning.takes(1, key: 0, at: outside) && cleaning.takes(2, key: 0, at: inside) && cleaning.takes(3, key: 0, at: inside))
        let codes = KeyboardDrawing.rows.flatMap { $0 }.map(\.code)
        #expect(Set(codes).count == codes.count)
    }

    @Test func toolsDraw() throws {
        let (notch, _) = try makeNotch()
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fronts: [(String, NotchController.Model.Tool?, ToolSpot?)] = [("gallery", nil, .group(.desk))]
            + ToolGroup.allCases.flatMap { group in [(group.rawValue, .fan(group), nil), ("\(group.rawValue)-picked", .fan(group), .tool(group.tools[1])), ("\(group.rawValue)-low", .fan(group), .tool(group.tools[4]))] }
        for (name, tool, picked) in fronts {
            notch.model.picked = picked
            try #require(notch.snapshot(.expanded, tab: .toolbox, tool: tool)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "box-\(name).png"))
        }
        notch.model.picked = nil
        DisplaysModel.shared.debugFill([.init(id: 2, name: "X270 PRO", builtIn: false, level: 0.6, inputs: [0x11, 0x12, 0x0F, 0x10], input: 0x11),
                                        .init(id: 1, name: "This Mac", builtIn: true, level: 0.38)], keyboard: 0.13, nightShift: false, trueTone: true)
        defer { DisplaysModel.shared.debugFill([], keyboard: nil, nightShift: nil, trueTone: nil) }
        for card in ToolCard.allCases where card.opens {
            try #require(notch.snapshot(.expanded, tab: .toolbox, tool: .kit(card))).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "tools-\(card).png"))
        }
        let cleaning = CleaningMode.shared
        #expect(!cleaning.on)
        for (name, wiped, on) in [("ready", [], false), ("locked", [12, 13, 14, 15, 0, 1, 2, 3, 49], true)] as [(String, Set<Int>, Bool)] {
            (cleaning.allowed, cleaning.wiped, cleaning.padWiped, cleaning.on) = (true, wiped, on, on)
            try #require(notch.snapshot(.expanded, tab: .toolbox, tool: .kit(.cleaning))).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "tools-cleaning-\(name).png"))
        }
        (cleaning.wiped, cleaning.padWiped, cleaning.on) = ([], false, false)
        #expect(!QuitAppsPage.open().contains { ["com.apple.finder", Bundle.main.bundleIdentifier].contains($0.bundleIdentifier) })
        let ports = [PortProgram(id: 901, path: "/opt/homebrew/bin/node", name: "node", folder: "my-site", ports: [3000]),
                     PortProgram(id: 902, path: "/opt/homebrew/bin/postgres", name: "postgres", folder: nil, ports: [5432]),
                     PortProgram(id: 903, path: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", name: "Control Centre", folder: nil, ports: [5000, 7000])]
        #expect(ports.map(\.mayStop) == [true, true, false])
        let kept = folder.appending(path: "snippets-\(UUID()).json"), snippets = Snippets(file: kept)
        defer { try? FileManager.default.removeItem(at: kept) }
        for text in ["12 Example Road", " Best wishes,\nSam ", "12 Example Road", "  "] { snippets.add(text) }
        #expect(snippets.all.map(\.text) == ["Best wishes,\nSam", "12 Example Road"])
        #expect(Snippets(file: kept).all == snippets.all)  // there after a restart
        let grids = try (WindowGrid.allCases.map { ($0, false, .even) } + [(.sixths, true, .even), (.thirds, false, .smallFirst), (.thirds, true, .bigFirst)]).map { (grid: WindowGrid, rows: Bool, split: WindowSplit) in
            let name = "windows-\(grid)\(rows ? "-rows" : "")\(split == .even ? "" : "-\(split)")", defaults = try #require(UserDefaults(suiteName: "ClickBaitTests-\(name)"))
            defaults.set(rows, forKey: "windowsRows")
            defaults.set(split.rawValue, forKey: "windowsSplit")
            defaults.set(grid.rawValue, forKey: "windowsGrid")
            let page = WindowsPage(app: .current, allowed: true, pointed: .init(screen: 0, place: grid.places(rows: rows, split: split)[1]))
            return (name, AnyView(page.defaultAppStorage(defaults)))
        }
        for (name, page) in [("devices", AnyView(DevicesPage(wifi: .init(on: true, signal: -52, speed: 866)))), ("ports", AnyView(PortsPage(programs: ports))), ("switches", AnyView(SwitchesPage())), ("switches-ask", AnyView(SwitchesPage(asking: true))),
                             ("snippets", AnyView(SnippetList(snippets: snippets)))] + grids {
            let view = NSHostingView(rootView: page.padding(20).frame(width: DeckLayout.card.width, height: DeckLayout.card.height - 59).background(NotchController.Model.Tab.toolbox.note))
            view.appearance = NSAppearance(named: .aqua)
            view.frame = CGRect(x: 0, y: 0, width: DeckLayout.card.width, height: DeckLayout.card.height - 59)
            view.layoutSubtreeIfNeeded()
            try view.sharpRep()?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "batch-\(name).png"))
        }
        let apps = AppRemover.installed()
        #expect(!apps.contains { $0.url.path.hasPrefix("/System/") || Bundle(url: $0.url)?.bundleIdentifier?.hasPrefix("com.apple.") == true })
        let plan = AppRemover.Plan(app: URL(fileURLWithPath: "/Applications/Example.app"), name: "Example", bundleID: "org.example.app",
                                   leftovers: ["Caches/org.example.app", "Preferences/org.example.app.plist"].map { URL(fileURLWithPath: "/Users/me/Library/" + $0) }, bytes: 120_000_000)
        for (name, page) in [("list", UninstallPage(apps: apps)), ("ask", UninstallPage(apps: apps, plan: plan))] {
            let view = NSHostingView(rootView: page.padding(20).frame(width: DeckLayout.card.width, height: DeckLayout.card.height - 59).background(NotchController.Model.Tab.toolbox.note))
            view.appearance = NSAppearance(named: .aqua)
            view.frame = CGRect(x: 0, y: 0, width: DeckLayout.card.width, height: DeckLayout.card.height - 59)
            view.layoutSubtreeIfNeeded()
            try view.sharpRep()?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "uninstall-\(name).png"))
        }
    }

    /// Spotlight and Present find the window in use: not a helper, not Deckhand's, nor another app's.
    @Test func theWindowInUseIsFound() {
        func window(_ id: CGWindowID, _ app: pid_t, _ name: String = "", layer: Int = 0, alpha: Double = 1) -> [String: Any] {
            [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: app, kCGWindowName as String: name,
             kCGWindowLayer as String: layer, kCGWindowAlpha as String: alpha]
        }
        let list = [window(1, 9, "Dimming"), window(2, 5, "Menu", layer: 25), window(3, 7), window(4, 7, "Page"), window(5, 8, "Note"), window(6, 6, "Gone", alpha: 0)]
        #expect(ScreenSwitches.front(in: list, app: 7, own: 9)?.window == 4)
        #expect(ScreenSwitches.front(in: list, app: 8, own: 9)?.window == 5)
        #expect(ScreenSwitches.front(in: list, app: 9, own: 9)?.app == 7)  // Deckhand in front: the top one
        #expect(ScreenSwitches.front(in: list, app: 6, own: 9) == nil)  // the desktop: nothing lit
        #expect(ScreenSwitches.dimmed(5, behind: 4, in: list, own: 9) == 5)
        #expect(ScreenSwitches.dimmed(3, behind: 4, in: list, own: 9) == nil)  // in front of it
        #expect(ScreenSwitches.dimmed(4, behind: 4, in: list, own: 9) == nil)
        #expect(ScreenSwitches.dimmed(5, behind: nil, in: list, own: 9) == nil)
    }

    /// Spotlight's dimming lets the desktop's picture through the windows under it, once there is one.
    @Test func theDimmingIsSeeThrough() throws {
        let dim = SeeThroughDim(frame: CGRect(x: 0, y: 0, width: 40, height: 40))
        let parts = try #require(dim.layer?.sublayers)
        #expect(parts.map(\.opacity) == [0, 0.45])
        let context = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        dim.show(try #require(context.makeImage()))
        #expect(parts.map(\.opacity) == [0.6, 0.35] && parts[0].contents != nil)
    }

    /// Spotlight waits for a window first; the switch again calls it off, with nothing dimmed.
    @Test func spotlightAsksWhichWindow() {
        let screen = ScreenSwitches()
        var said: [Bool] = []
        screen.onChoosing = { said.append($0) }
        screen.toggleSpotlight()
        #expect(screen.choosing && !screen.spotlight)
        screen.toggleSpotlight()
        #expect(!screen.choosing && !screen.spotlight)
        #expect(said == [true, false])
        var lit = 0
        screen.onLit = { lit += 1 }
        for window: CGWindowID? in [1, 1, nil, 1, 2, 1] { screen.moved(to: window) }
        #expect(lit == 3)  // each switch, not the desktop and back
        said = []
        screen.onAiming = { said.append($0) }
        for window: CGWindowID? in [4, 5, 5, 5, nil, 5] { screen.aim(at: window) }
        #expect(said == [true, false])  // once it rests there, not in passing
    }

    /// Clipboard's larger look: a screenshot fits, a small picture isn't blown up, short words don't need one.
    @Test func copiedThingsPreviewLarger() throws {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), most = CopyPreview.most(on: screen)
        #expect(CopyPreviewCard.size(of: CGSize(width: 1512, height: 982), most: most) == CGSize(width: 680, height: 442))
        #expect(CopyPreviewCard.size(of: CGSize(width: 400, height: 1360), most: most) == CGSize(width: 144, height: 491))
        #expect(CopyPreviewCard.size(of: CGSize(width: 64, height: 64), most: most) == CGSize(width: 64, height: 64))
        // By the pointer, never under it, and all on the screen, from anywhere in the notch's list.
        for x in stride(from: 456.0, through: 1056, by: 50) {
            for y in stride(from: 560.0, through: 940, by: 38) {
                let card = CopyPreview.place(CGSize(width: 704, height: 536), at: CGPoint(x: x, y: y), on: screen)
                #expect(screen.contains(card) && !card.contains(CGPoint(x: x, y: y)))
            }
        }
        let day = Date.now.addingTimeInterval(-300)
        #expect(!ClipboardHistory.Entry(text: "hello", at: day).isWorthPreviewing)
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let drawn = NSImage(size: NSSize(width: 1512, height: 982), flipped: false) { NSColor.systemTeal.setFill(); $0.fill(); return true }
        let tiff = try #require(drawn.tiffRepresentation)
        let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        let picture = try #require(NSImage(data: png))  // as the history keeps it
        let words = String(repeating: "The quick brown fox jumps over the lazy dog, then does it again. ", count: 30)
        let cards: [(String, ClipboardHistory.Entry, NSImage?)] = [
            ("picture", .init(picture: "a.png", at: day), picture), ("text", .init(text: words, at: day), nil),
            ("colour", .init(text: "#F49DBB", at: day), nil), ("white", .init(text: "#FFFFFF", at: day), nil),
            ("file", .init(text: "Plan.png", files: ["/Users/me/Desktop/Plan for the garden.png"], at: day), picture),
        ]
        for (name, entry, image) in cards {
            #expect(entry.isWorthPreviewing)
            let card = CopyPreviewCard(entry: entry, image: image, most: most), size = NSHostingView(rootView: card).fittingSize
            func morph(_ open: CGFloat) -> CopyMorphView { CopyMorphView(card: card, open: open, size: size, companion: CGPoint(x: 11, y: 11)) }
            if name == "colour" {  // on its way out of the companion
                let steps = HStack(alignment: .top, spacing: 24) { ForEach([0, 0.05, 0.12, 0.25, 0.5, 0.8, 1], id: \.self) { morph($0) } }
                let strip = NSHostingView(rootView: steps.padding(24).background(.gray))
                strip.frame = CGRect(origin: .zero, size: strip.fittingSize)
                strip.layoutSubtreeIfNeeded()
                try strip.sharpRep(scale: 1)?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "copied-morph.png"))
            }
            let view = NSHostingView(rootView: morph(1))
            view.frame = CGRect(origin: .zero, size: view.fittingSize)
            #expect(view.frame.width <= most.width + 24 && view.frame.height <= most.height + 80)
            view.layoutSubtreeIfNeeded()
            let rep = try #require(view.sharpRep())
            try rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "copied-\(name).png"))
            let spot = try #require(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 3)?.usingColorSpace(.sRGB))
            #expect(image == nil || spot.blueComponent - spot.redComponent > 0.3)  // the picture itself is there
        }
    }

    /// Esc goes back a step at a time, and one press counts once.
    @Test func escapeGoesBackAStepThenCloses() async throws {
        let (notch, _) = try makeNotch(), model = notch.model
        defer { model.state = .collapsed }
        func press() async throws { notch.stepBack(); notch.stepBack(); try await Task.sleep(for: .milliseconds(220)) }
        (model.state, model.tab) = (.expanded, .toolbox)
        model.tool = .kit(.switches)
        try await press()
        #expect(model.fan == ToolCard.switches.group && model.state == .expanded)
        try await press()
        #expect(model.tool == nil && model.state == .expanded)
        try await press()
        #expect(model.state == .collapsed)
        (model.state, model.tab) = (.expanded, .settings)
        try await press()
        #expect(model.tab == .home && model.state == .expanded)
    }

    /// Pick, then act: the Shelf's actions are for all the files picked, and the only file there needs no picking.
    @Test func theShelfActsOnWhatsPicked() async throws {
        let files = ["a.png", "b.png"].map { URL(fileURLWithPath: "/tmp/\($0)") }
        var asked: [(DropRing.Option, Int?, [URL])] = []
        let before = ShelfDrop.act
        ShelfDrop.act = { asked.append(($0, $1, $2)) }
        defer { ShelfDrop.act = before }
        func press(_ x: CGFloat, _ y: CGFloat, _ picked: [URL], opened: DropRing.Option? = nil) async throws {
            let host = FirstClickView(rootView: ShelfActions(files: picked, opened: opened))
            host.frame = NSRect(x: 0, y: 0, width: 346, height: ShelfActions.height)
            let window = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.alphaValue = 0
            window.orderFrontRegardless()
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(150))
            host.layoutSubtreeIfNeeded()
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: ShelfActions.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
                try await Task.sleep(for: .milliseconds(120))
            }
        }
        // Two pictures: Ask, Copy, Move to, Zip, then the second row.
        try await press(130, 12, files)
        #expect(asked.count == 1 && asked[0].0 == .copy && asked[0].1 == nil && asked[0].2 == files)
        try await press(215, 12, files)  // Move to has places to choose from: nothing done yet
        #expect(asked.count == 1)
        try await press(130, 12, files, opened: .moveTo)  // past "‹ Move to", the first place
        #expect(asked.count == 2 && asked[1].0 == .moveTo && asked[1].1 == 0)
    }

    /// The calculator's own keys, clicked where they're drawn; its paper is there after a restart, until it's torn off.
    @Test func theCalculatorPrintsItsSums() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch"), file = folder.appending(path: "paper-\(UUID()).json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: file) }
        let model = CalculatorModel(file: file), size = CalculatorPage.size
        let host = FirstClickView(rootView: AnyView(CalculatorPage(model: model).padding(12).background(Color(red: 0.949, green: 0.533, blue: 0.463))))
        host.frame = NSRect(x: 0, y: 0, width: size.width + 24, height: size.height + 24)
        host.appearance = NSAppearance(named: .aqua)  // the notch's
        let window = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.alphaValue = 0
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(150))
        func click(_ at: CGPoint) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: at.x + 12, y: size.height + 12 - at.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        func press(_ keys: CalcKey...) async throws {
            for key in keys {
                let frame = try #require(CalculatorPage.places.first { $0.key == key }).frame
                try await click(CGPoint(x: frame.midX, y: frame.midY - 6))
            }
        }
        func picture(_ name: String) throws { try host.sharpRep()?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "calculator-\(name).png")) }
        try picture("blank")
        try await press(.one, .fraction, .two, .plus, .one, .fraction, .three, .equals)
        #expect(model.calculator.screen == "5/6" && model.held == nil)
        try await press(.seven, .seven, .times, .six, .equals, .root, .two, .equals)
        #expect(model.calculator.paper.map(\.answer) == ["5/6", "462", "1.41421356237"])
        try await Task.sleep(for: .milliseconds(500))  // it has fed
        #expect(model.feed == 0)
        try picture("printed")
        try await click(CGPoint(x: 85, y: 137))  // 462, the line above the last
        #expect(model.calculator.screen == "462")
        try await press(.second)
        model.press(.memoryAdd, tap: false)
        try await Task.sleep(for: .milliseconds(400))
        try picture("second")
        model.release()
        #expect(CalculatorModel(file: file).calculator.paper == model.calculator.paper)
        try await press(.tear)
        try await Task.sleep(for: .milliseconds(1300))
        #expect(model.calculator.paper.isEmpty && CalculatorModel(file: file).calculator.paper.isEmpty)
        try picture("torn")
    }

    /// A card seen before slides in with its page on it, exactly where the live one comes up.
    @Test func aCardSlidesInWithItsPicture() async throws {
        let (notch, _) = try makeNotch(), model = notch.model
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { (model.sliding, model.pictures) = (false, [:]) }
        for tab in [NotchController.Model.Tab.toolbox, .home, .ask] {
            model.sliding = false
            let live = try #require(await notch.film(tab: tab, at: 0) {})
            // Held on its picture, with no live page.
            let held = try #require(await notch.film(tab: tab == .home ? .music : .home, at: 0.8) { model.sliding = true; model.tab = tab })
            for (rep, name) in [(live, "live"), (held, "held")] { try rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "picture-\(name)-\(tab).png")) }
            var off = 0, all = 0
            let scale = CGFloat(live.pixelsWide) / live.size.width, top = DeckLayout.cardTop(DeckLayout.top(model.notch)) + DeckLayout.strip
            for y in stride(from: top + 4, to: top + 270, by: 6) {
                for x in stride(from: live.size.width / 2 - 300, to: live.size.width / 2 + 300, by: 6) {
                    guard let a = live.colorAt(x: Int(x * scale), y: Int(y * scale)), let b = held.colorAt(x: Int(x * scale), y: Int(y * scale)) else { continue }
                    all += 1
                    if abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent) > 0.3 { off += 1 }
                }
            }
            print("PICTURE \(tab) off \(off) of \(all)")
            #expect(all > 4_000 && Double(off) / Double(all) < 0.02, "\(tab)")
        }
    }

    /// Folded, the card stays in front for a while; the camera's page doesn't.
    @Test func foldedItRemembersTheCard() async throws {
        let (notch, _) = try makeNotch(), model = notch.model
        for (tab, tool, after) in [(NotchController.Model.Tab.toolbox, NotchController.Model.Tool.kit(.units), NotchController.Model.Tool?.some(.kit(.units))), (.monitor, .main, nil)] {
            (model.state, model.tab) = (.expanded, tab)
            model.tool = tool
            notch.debugClose()
            try await Task.sleep(for: .seconds(1))
            #expect(model.state == .collapsed && model.tab == tab && model.tool == after && !model.folding)
        }
    }

    /// Start folds the notch, which stays a little open with the time; the alarm's light is behind the card only.
    @Test func startingTheTimerFoldsToACountdown() throws {
        let (notch, _) = try makeNotch(), clock = NotchTimerClock.shared, model = notch.model
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func save(_ rep: NSBitmapImageRep?, _ name: String) throws { try #require(rep).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name).png")) }
        defer { clock.reset(); clock.choose(.timer); model.backlight = nil }
        clock.reset()
        clock.choose(.stopwatch)
        (model.state, model.tab, model.tool) = (.expanded, .toolbox, .kit(.timer))
        clock.start()
        #expect(model.state == .expanded && !model.activity)  // its page is where it's read
        clock.choose(.timer)
        clock.start()
        #expect(model.state == .collapsed && model.activity)
        model.notch = nil
        try save(notch.snapshot(.collapsed, activity: true), "countdown-monitor")
        model.notch = Rect(x: 0, y: 0, width: 185, height: 32)
        try save(notch.snapshot(.collapsed, activity: true), "countdown-macbook")
        clock.pause()
        #expect(!model.activity)
        model.backlight = NotchGlow.ruby
        let lit = try #require(notch.snapshot(.expanded, tab: .toolbox, tool: .kit(.timer)))
        try save(lit, "alarm-open")
        func red(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            let scale = CGFloat(lit.pixelsWide) / lit.size.width
            guard let c = lit.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) else { return 0 }
            return c.redComponent - c.greenComponent
        }
        let middle = lit.size.width / 2
        #expect(red(middle - DeckLayout.card.width / 2 - 10, 218) > 0.15)  // beside the card
        #expect(red(middle - DeckLayout.housing / 2 - 12, 60) < 0.05)  // and nothing past its panel
    }

    /// Clocks' machines, clicked where they're drawn; the pictures are to look at.
    @Test func theClockMachinesWork() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch"), clock = NotchTimerClock.shared, size = CalculatorPage.size
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let heard = clock.onRunning
        clock.onRunning = nil
        defer { clock.ringing = false; clock.onStopAlarm = nil; clock.reset(); clock.choose(.timer); clock.minutes = 15; clock.onRunning = heard }
        clock.reset()
        clock.choose(.timer)
        clock.minutes = 15
        let host = FirstClickView(rootView: AnyView(NotchTimerView().padding(12).background(Color(red: 0.949, green: 0.533, blue: 0.463))))
        host.frame = NSRect(x: 0, y: 0, width: size.width + 24, height: size.height + 24)
        host.appearance = NSAppearance(named: .aqua)  // the notch's
        let window = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.alphaValue = 0
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(200))
        /// `at`: on the machine, under the tabs.
        func click(_ at: CGPoint) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: at.x + 12, y: size.height + 12 - 33 - at.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
                try await Task.sleep(for: .milliseconds(60))
            }
        }
        func picture(_ name: String) throws { try host.sharpRep()?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "clocks-\(name).png")) }

        try picture("timer-ready")
        let main = CGPoint(x: 520, y: 52), reset = CGPoint(x: 520, y: 108)
        try await click(main)
        #expect(clock.running)  // once, not on and off again
        try await Task.sleep(for: .milliseconds(1500))
        try picture("timer-running")
        try await click(main)
        #expect(!clock.running && clock.held && clock.shown(at: .now) < 900)
        try await click(reset)
        #expect(!clock.held && clock.shown(at: .now) == 900)
        var stopped = false
        (clock.ringing, clock.onStopAlarm) = (true, { stopped = true })
        try await Task.sleep(for: .milliseconds(500))
        try picture("timer-ringing")
        try await click(main)
        #expect(stopped && !clock.running)
        clock.ringing = false

        clock.choose(.pomodoro)
        try await Task.sleep(for: .milliseconds(100))
        try await click(CGPoint(x: 528, y: 58))
        #expect(clock.running)
        try await Task.sleep(for: .milliseconds(1200))
        try picture("pomodoro")

        clock.choose(.stopwatch)
        try await Task.sleep(for: .milliseconds(100))
        clock.split()
        #expect(clock.splits.isEmpty)  // not while it stands still
        let start = CGPoint(x: 263, y: 208), split = CGPoint(x: 370, y: 208)
        try await click(start)
        #expect(clock.running)
        for count in 1...3 {
            try await Task.sleep(for: .milliseconds(500))
            try await click(split)
            #expect(clock.splits.count == count)
        }
        #expect(clock.splits.allSatisfy { $0 > 0.4 && $0 < 2 })  // each its own length, not the total
        try await Task.sleep(for: .milliseconds(500))
        try picture("stopwatch-running")
        try await click(CGPoint(x: 534, y: 104))  // an older split, in the log
        try await click(start)
        #expect(!clock.running && clock.elapsedBefore > 0.5)
        try await Task.sleep(for: .milliseconds(600))
        try picture("stopwatch-paused")
        #expect(clock.shown(at: Date()) > clock.splits.reduce(0, +))
        try await click(CGPoint(x: 441, y: 208))
        #expect(clock.elapsedBefore == 0 && clock.splits.isEmpty)
    }

    /// The companion's own triangle at one end, the whole card at the other, and never a jump between.
    @Test func theCompanionGrowsIntoTheCard() {
        let companion = CGPoint(x: 11, y: 11), whole = CGRect(x: 0, y: 0, width: 240, height: 360)
        func outline(_ open: CGFloat) -> CGRect {
            let small = CGRect(x: companion.x - 8, y: companion.y - 8, width: 16, height: 16)
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * open }
            let rect = CGRect(x: mix(small.minX, 0), y: mix(small.minY, 0), width: mix(16, 240), height: mix(16, 360))
            return CopyOutline(rect: rect, open: open).path(in: .zero).boundingRect
        }
        let triangle = EquilateralTriangle().path(in: CGRect(x: -8, y: -8, width: 16, height: 16))
            .applying(CGAffineTransform(rotationAngle: CompanionTriangle.restingAngle * .pi / 180)).boundingRect.offsetBy(dx: companion.x, dy: companion.y)
        let start = outline(0), end = outline(1)
        for (a, b) in [(start.minX, triangle.minX), (start.minY, triangle.minY), (start.maxX, triangle.maxX), (start.maxY, triangle.maxY)] { #expect(abs(a - b) < 0.5) }
        for (a, b) in [(end.minX, whole.minX), (end.minY, whole.minY), (end.maxX, whole.maxX), (end.maxY, whole.maxY)] { #expect(abs(a - b) < 0.5) }
        let corner = CopyOutline(rect: whole, open: 1).path(in: .zero)
        #expect(corner.contains(CGPoint(x: 4.5, y: 4.5)) && !corner.contains(CGPoint(x: 2.5, y: 2.5)))  // round, not cut off
        var last = start
        for step in 1...100 {
            let next = outline(CGFloat(step) / 100)
            #expect(next.width > last.width && next.height > last.height && next.height - last.height < 8)
            last = next
        }
    }

    /// A click says "copied" once, the preview stays away from the pill, and is back after it if the pointer is still there.
    @Test func copyingAnItemSaysSo() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "clipboard-\(UUID())"), board = NSPasteboard(name: .init("clipboard-\(UUID())"))
        defer { try? FileManager.default.removeItem(at: folder); board.releaseGlobally() }
        let history = ClipboardHistory(folder: folder, board: board), preview = CopyPreview(), overlay = OverlayController()
        board.clearContents()
        board.setString("two lines,\nso worth a preview", forType: .string)
        history.check()
        let entry = try #require(history.entries.first)
        var said = 0
        (preview.overlay, preview.say) = (overlay, { said += 1 })
        preview.point(at: entry)
        #expect(preview.current == entry.id)
        preview.copied(entry)
        #expect(preview.current == nil)
        preview.point(at: entry)
        #expect(preview.current == nil)
        for _ in 0..<60 where preview.current == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(preview.current == entry.id && said == 1)
        preview.copied(entry)  // this time the pointer leaves
        preview.leave(entry.id)
        try await Task.sleep(for: CopyPreview.saying + .milliseconds(300))
        #expect(preview.current == nil && said == 2)
    }

    /// The same thing is never in the list twice, whoever puts it back on the clipboard (user's report, 2026-12-28).
    @Test func copyingFromTheClipboardAddsNothing() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "clipboard-\(UUID())"), board = NSPasteboard(name: .init("clipboard-\(UUID())"))
        defer { try? FileManager.default.removeItem(at: folder); board.releaseGlobally() }
        let history = ClipboardHistory(folder: folder, board: board)
        func copied(_ things: [any NSPasteboardWriting]) { board.clearContents(); board.writeObjects(things); history.check() }
        func drawn(_ color: NSColor) -> NSImage { NSImage(size: NSSize(width: 60, height: 40), flipped: false) { color.setFill(); $0.fill(); return true } }
        copied([drawn(.systemTeal)])
        copied(["one" as NSString])
        copied([URL(fileURLWithPath: "/tmp/one") as NSURL])
        copied([drawn(.systemPink)])
        let before = history.entries
        #expect(before.count == 4)
        for entry in before {
            let now = history.entries
            history.copy(entry)
            history.check()
            #expect(history.entries == now)
            // Dictation and ⌥⌘ borrow the clipboard and put back what was there.
            let saved = (board.pasteboardItems ?? []).map { item in item.types.compactMap { type in item.data(forType: type).map { (type, $0) } } }
            copied(saved.map { parts in
                let item = NSPasteboardItem()
                for (type, data) in parts { item.setData(data, forType: type) }
                return item
            })
            #expect(Set(history.entries.map(\.id)) == Set(before.map(\.id)))
        }
    }

    /// Typing, the keys and the menus agree, and money waits for its rates.
    @Test func unitsConvertAndShowTheirWorking() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch"), kept = folder.appending(path: "rates-\(UUID()).json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: kept) }
        let units = UnitsModel(file: kept)
        units.internet = InternetMode()
        func picture(_ name: String, menu: String? = nil) throws {
            CardMenuList.pictured = menu
            defer { CardMenuList.pictured = nil }
            let page = UnitsPage(units: units).cardTool().frame(width: DeckLayout.card.width, height: DeckLayout.card.height - 59)
                .background { ZStack { NotchController.Model.Tab.toolbox.note; PaperGrain() } }
            let view = NSHostingView(rootView: page)
            view.appearance = NSAppearance(named: .aqua)
            view.frame = CGRect(x: 0, y: 0, width: DeckLayout.card.width, height: DeckLayout.card.height - 59)
            view.layoutSubtreeIfNeeded()
            try view.sharpRep()?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "units-\(name).png"))
        }
        units.text = "5 km to ft"
        #expect(units.kind == .length && units.answer.map { abs($0 - 16_404.199) < 0.01 } == true && units.also.count == 6)
        try picture("length")
        units.chooseTo(MeasureUnit.all(.length)[7])
        #expect(units.text == "5" && units.to.symbol == "mi")
        units.swap()
        #expect(units.from.symbol == "mi" && units.value == 5)
        units.chooseFrom(units.to)
        #expect(units.from != units.to)
        units.text = "12*"
        #expect(units.answer == nil)
        units.text = "12*3 kg"
        #expect(units.kind == .weight && units.value == 36)
        units.choose(.temperature)
        units.text = "37"
        try picture("temperature")
        units.text = "256 MB to GB"
        try picture("data")
        units.text = "$20 in eur"
        #expect(units.kind == .currency && units.answer == nil && !units.fetching)  // Internet Mode is off: nothing's asked for
        try picture("no-rates")
        let table = "[" + ["USD": 1.0695, "GBP": 0.83718, "JPY": 173.21, "INR": 99.3505, "SGD": 1.3894, "AUD": 1.6412, "CAD": 1.5362, "CHF": 0.9249]
            .map { #"{"date":"DAY","base":"EUR","quote":"\#($0)","rate":\#($1)}"# }.joined(separator: ",") + "]"
        for (name, days) in [("old", 20.0), ("money", 1), ("live", 0)] {
            let day = Date.now.addingTimeInterval(-days * 86_400).formatted(.iso8601.year().month().day())
            units.keep(try #require(ExchangeRates(answer: Data(table.replacingOccurrences(of: "DAY", with: day).utf8))))
            #expect(units.answer.map { abs($0 - 18.70) < 0.01 } == true && units.rates?.isOld() == (name == "old"))
            if name == "live" {
                try #require(units.rates?.isFresh() == true)  // so nothing is asked for
                var told = 0
                units.internet?.onTurnOn = { told += 1 }
                for _ in 0..<3 { units.internet?.toggle() }  // on, off, on
                #expect(told == 2)
            }
            try picture(name)
        }
        #expect(!units.fetching)
        #expect(UnitsModel(file: kept).rates == units.rates)  // there after a restart
        // Every key is found where it's drawn.
        #expect(UnitsMachine.kind(at: .zero) == nil)
        #expect(Set(stride(from: 0.0, to: 236, by: 3).flatMap { x in stride(from: 0.0, to: 196, by: 3).compactMap { UnitsMachine.kind(at: CGPoint(x: x, y: $0)) } }).count == 8)
    }

    /// A real server of our own: found by its port, then stopped.
    @Test func aServerIsFoundByItsPortAndStopped() async throws {
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        server.arguments = ["-lk", "127.0.0.1", "48731"]
        try server.run()
        defer { if server.isRunning { server.terminate() } }
        var found: PortProgram?
        for _ in 0..<20 where found == nil {
            try await Task.sleep(for: .milliseconds(100))
            found = await PortProgram.listening()?.first { $0.ports.contains(48731) }
        }
        let program = try #require(found)
        #expect(program.id == server.processIdentifier && program.name == "nc" && program.mayStop)
        #expect(await program.stop())
        #expect(!server.isRunning)
    }

    @Test func theRowStopsAtEitherEnd() throws {
        let deck = try makeNotch().0.model.deck
        #expect(NotchDeck.card(from: .toolbox, by: -1, in: deck) == nil)
        #expect(NotchDeck.card(from: .monitor, by: 1, in: deck) == nil)
        #expect(NotchDeck.card(from: .home, by: 1, in: deck) == .ask)
    }

    /// A dropdown opens inside its card, whatever is near its button.
    @Test func dropdownsStayInTheirCard() {
        let card = CGRect(x: 100, y: 40, width: 600, height: 340)
        for button in [CGRect(x: 110, y: 50, width: 90, height: 28), CGRect(x: 640, y: 60, width: 50, height: 28), CGRect(x: 300, y: 340, width: 90, height: 28)] {
            for rows in [2, 9, 60] {
                let list = CardMenuList.frame(button: button, size: CGSize(width: 220, height: CGFloat(rows) * CardMenuList.row + 12), in: card)
                #expect(card.contains(list) && !list.intersects(button), "\(button) \(rows)")
            }
        }
    }

    /// Esc closes an open dropdown and not its card, even when the same press is seen twice.
    @Test func escClosesTheDropdownFirst() async throws {
        #expect(!CardMenuList.tookEscape())
        var closes = 0
        CardMenuList.close = { closes += 1 }
        #expect(CardMenuList.tookEscape() && CardMenuList.tookEscape() && closes == 1)
        try await Task.sleep(for: .milliseconds(300))
        #expect(!CardMenuList.tookEscape())
    }

    /// Each card's dropdown, open, to look at.
    @Test func dropdownsWearTheirCard() throws {
        let (notch, settings) = try makeNotch()
        settings.notchDeckSeen = true
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch"), studio = StudioModel.shared
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (mode, text) = (studio.mode, studio.text)
        defer { (studio.mode, studio.text, CardMenuList.pictured) = (mode, text, nil) }
        (studio.mode, studio.text) = (.prompter, "# Hello\nHi there.\n\n# What it is\nA companion.\n\n# How it helps\nIt points.\n\n# Goodbye\nThanks.")
        for (name, menu, tab, tool) in [("prompter", "", NotchController.Model.Tab.mirror, NotchController.Model.Tool.main), ("prompter-open", "Jump to a cue", .mirror, .main),
                                        ("volume-open", "Output", .toolbox, .kit(.volume)), ("agents-open", "Spending over", .toolbox, .kit(.agents))] {
            CardMenuList.pictured = menu
            try #require(notch.snapshot(.expanded, tab: tab, tool: tool)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "menu-\(name).png"))
        }
    }

    @Test func paperDraws() throws {
        let (notch, settings) = try makeNotch()
        settings.notchDeckSeen = true
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func save(_ rep: NSBitmapImageRep?, _ name: String) throws {
            try #require(rep).representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
        }
        try save(notch.snapshot(.expanded, tab: .home), "stage-home")
        try save(notch.snapshot(.expanded, tab: .monitor), "stage-monitor")
        for (name, tab, tool) in [("home", NotchController.Model.Tab.home, NotchController.Model.Tool.main), ("shelf", .shelf, .main),
                                  ("player", .music, .main), ("studio", .mirror, .main), ("health", .monitor, .main), ("watch", .monitor, .watch)] {
            StudioModel.shared.cameraWaits = true
            try save(notch.snapshot(.expanded, tab: tab, tool: tool), "tool-" + name)
        }
        StudioModel.shared.cameraWaits = false
        notch.model.holding = 0
        try save(notch.snapshot(.collapsed), "handle")
        notch.model.holding = nil
        let working = entry("Turning ten pictures into JPEGs", .files)
        var done = entry("What does this error mean?", .answer)
        done.job.complete(answer: "The settings file is missing, so the app has no address to connect to.", conversation: Conversation())
        notch.jobsChanged([working, done])
        try save(notch.snapshot(.expanded, tab: .home), "stage-jobs")
        try save(notch.snapshot(.expanded, tab: .job(working.id)), "stage-working")
        try save(notch.snapshot(.expanded, tab: .job(done.id)), "stage-done")
    }

    /// Read from this Mac: a sensor that's there gives a believable temperature.
    @Test func healthShowsTemperatures() async throws {
        let sampler = HealthSampler()
        await sampler.sample()
        let read = sampler.temperatures
        print("Temperatures: \(read)")
        let memory = try #require(sampler.memory)
        print("RAM: \(memory)")
        #expect(memory.used > 0 && memory.used + memory.cached + memory.free <= memory.total + memory.total / 20 && [1, 2, 4].contains(memory.pressure))
        for value in [read.cpu, read.gpu, read.battery, read.disk].compactMap({ $0 }) { #expect(value > 10 && value < 115) }
        let size = CGSize(width: DeckLayout.card.width - 40, height: 285)
        let view = NSHostingView(rootView: HealthPage(sampler: sampler).frame(width: size.width, height: size.height).padding(20)
            .background(Color(hex: 0xDCC0EF)).environment(\.colorScheme, .light))
        view.frame = CGRect(x: 0, y: 0, width: size.width + 40, height: size.height + 40)
        view.layoutSubtreeIfNeeded()
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(view.sharpRep()).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "health-heat.png"))
    }

    /// Keep awake outlives a restart of Deckhand, until its hour is up or it's switched off.
    @Test func keepAwakeSurvivesARestart() throws {
        let name = "keep-awake-test-\(UUID().uuidString)", store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        func reopened() -> KeepAwake { let awake = KeepAwake(store: store); awake.resume(); return awake }
        let first = KeepAwake(store: store)
        #expect(first.words == "For an hour")
        _ = first.next()
        #expect(first.words == "60 min left")
        let end = try #require(first.endsAt)
        first.pause()
        #expect(!first.on)
        let second = reopened()
        let left = try #require(second.endsAt)
        #expect(second.on && abs(left.timeIntervalSince(end)) < 1)
        _ = second.next()  // until turned off
        second.pause()
        let third = reopened()
        #expect(third.on && third.endsAt == nil && third.words == "Until turned off")
        // The front's two buttons, on and off, at their size there.
        let pairs = HStack(spacing: 12) {
            VStack(spacing: 12) {
                CardChoice("Keep awake", "cup.and.saucer", "For an hour", small: true) {}
                CardChoice("Lid closed", "laptopcomputer", "Mac sleeps", small: true) {}
            }
            .frame(width: 142)
            VStack(spacing: 12) {
                CardChoice("Awake", "cup.and.saucer.fill", third.words, small: true) {}
                CardChoice("Stays awake", "laptopcomputer.slash", "Lid closed too", small: true) {}
            }
            .frame(width: 142)
        }
        let view = NSHostingView(rootView: pairs.frame(height: 150).padding(12).background(NotchController.Model.Tab.monitor.note))
        view.appearance = NSAppearance(named: .aqua)
        view.frame = CGRect(origin: .zero, size: view.fittingSize)
        view.layoutSubtreeIfNeeded()
        try view.sharpRep()?.representation(using: .png, properties: [:])?.write(to: FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch/awake-buttons.png"))
        _ = third.next()  // off
        #expect(!reopened().on)
        store.set(Date.now.addingTimeInterval(-5), forKey: "keepAwakeUntil")
        #expect(!reopened().on)
    }

    /// The copy that holds the lid goes when Deckhand lets go of it, however that happens.
    @Test func theLidIsLetGo() async throws {
        let process = Process(), pipe = Pipe()
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["--hold-lid"]
        process.standardInput = pipe
        try process.run()
        try await Task.sleep(for: .seconds(1))
        #expect(process.isRunning)
        try pipe.fileHandleForWriting.close()
        for _ in 0..<30 where process.isRunning { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!process.isRunning && process.terminationStatus == 0)
        if process.isRunning { process.terminate() }
    }

    @Test func theDropRingDraws() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, kinds, target) in [("rest", [DropRing.Kind.image], DropRing.Target?.none), ("shrink", [.image], .choice(.shrink, 1)),
                                      ("convert", [.image], .choice(.convert, 1)), ("move", [.archive], .option(.moveTo)), ("peek", [.archive], .option(.peek)), ("folder", [.folder], .option(.zip)), ("outside", [.other], nil), ("ask", [.pdf], .option(.ask)), ("keep", [.text], .option(.shelf)),
                                      ("many", Array(repeating: .image, count: 12), .choice(.moveTo, 1))] {
            let model = DropRingController.Model()
            (model.drag, model.count, model.target, model.open) = (.init(kinds, largest: 24_000_000), kinds.count, target, true)
            // Half on white, half on black: it lies over anything.
            let view = NSHostingView(rootView: DropRingView(model: model).background(HStack(spacing: 0) { Color.white; Color.black }))
            view.frame = CGRect(x: 0, y: 0, width: 468, height: 468)
            view.layoutSubtreeIfNeeded()
            try #require(view.sharpRep(scale: 2)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "ring-\(name).png"))
        }
    }

    @Test func theRingKnowsWhatOtherAppsDrag() {
        func item(_ carried: [String: String]) -> NSPasteboardItem {
            let item = NSPasteboardItem()
            for (type, value) in carried { item.setString(value, forType: .init(type)) }
            return item
        }
        #expect(DropRingController.kind(of: item(["public.utf8-plain-text": "hello"])) == .text)
        #expect(DropRingController.kind(of: item(["public.url": "https://example.com", "public.tiff": "x"])) == .image)
        #expect(DropRingController.kind(of: item(["com.apple.pasteboard.promised-file-content-type": "public.mpeg-4", "public.url": "x"])) == .video)
        // Files, by what they are and not only their names.
        #expect(DropRingController.kind(of: URL(filePath: "/System/Library")) == .folder && DropRingController.kind(of: URL(filePath: "/System/Applications/Notes.app")) == .folder)
        #expect(DropRingController.kind(of: URL(filePath: "/System/Library/Sounds/Ping.aiff")) == .wordless && DropRingController.kind(of: URL(filePath: "/etc/hosts")) == .other)
        // The file being dragged is drawn over the ring, and the ring is over everything else.
        #expect(WindowLayers.dropRing.rawValue < Int(CGWindowLevelForKey(.draggingWindow)) && WindowLayers.dropRing.rawValue > WindowLayers.dock.rawValue)
    }

    @Test func whatsDraggedShowsThroughTheRing() {
        let veil = DropRingController.makeVeil(.init())
        #expect(veil.level.rawValue > Int(CGWindowLevelForKey(.draggingWindow)) && veil.ignoresMouseEvents && abs(veil.alphaValue - 0.6) < 0.01)
    }

    /// A big photo asked under 2 MB: under it, and not much smaller than it had to be.
    @Test func shrinksToTheSizeAskedFor() async throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-shrink-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: place) }
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let width = 2400, height = 1600
        var pixels = [UInt8](repeating: 255, count: width * height * 4), seed: UInt32 = 7
        for index in pixels.indices where index % 4 != 3 { seed = seed &* 1_664_525 &+ 1_013_904_223; pixels[index] = UInt8(seed >> 25) }
        let drawn = pixels.withUnsafeMutableBytes { bytes in
            CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }
        let photo = place.appending(path: "photo.jpg")
        try NSBitmapImageRep(cgImage: #require(drawn)).representation(using: .jpeg, properties: [.compressionFactor: 1])?.write(to: photo)
        let before = try #require(photo.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        try #require(before > 2_000_000)
        let made = try #require(try await FileActions.perform(.shrink(toBytes: 2_000_000), on: [photo]).1.first)
        let size = try #require(made.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(size <= 2_000_000 && size > 900_000, "\(before) → \(size)")
        // Small enough already: nothing's made, and the job still has the file to show.
        let left = try await FileActions.run(.shrink(toBytes: 5_000_000), reveal: false, files: [made])
        #expect(left.made.isEmpty && left.from == [made] && left.message.hasPrefix("It's already under 5 MB ("), "\(left.message)")
    }

    /// Dropped on Ask: a chat with the file in it, which stays open wherever the pointer is.
    @Test func askShowsTheFileInAChat() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let picture = folder.appending(path: "Dinner receipt.png")
        let drawn = NSImage(size: CGSize(width: 600, height: 420), flipped: false) { rect in
            NSColor(white: 0.96, alpha: 1).setFill(); rect.fill()
            ("Kopi House\n2 laksa  $17.00\n1 kopi  $2.40\nTotal  $19.40" as NSString).draw(in: rect.insetBy(dx: 40, dy: 30), withAttributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black])
            return true
        }
        try NSBitmapImageRep(data: #require(drawn.tiffRepresentation))?.representation(using: .png, properties: [:])?.write(to: picture)
        let kept = FileManager.default.temporaryDirectory.appending(path: "NotchChats-\(UUID())")
        defer { try? FileManager.default.removeItem(at: kept) }
        try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
        let (notch, _) = try makeNotch(), chat = NotchChat(folder: kept)
        chat.brain = { ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] ?? "" }
        chat.pictureBrain = { ProcessInfo.processInfo.environment["CLICKBAIT_PICTURE_BRAIN"] }
        notch.model.chat = chat.model
        chat.ask(about: [picture])
        (notch.model.tab, notch.model.tool) = (.ask, .main)
        #expect(chat.model.messages.first?.files == [picture] && notch.model.holdsOpen)
        guard ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] != nil else { chat.startNew(); return }
        func settle() async throws { let limit = Date().addingTimeInterval(80); while chat.model.isBusy, Date() < limit { try await Task.sleep(for: .milliseconds(200)) } }
        try await settle()
        print("ASK first: \(chat.model.messages.last?.text ?? "-")")
        try #require(notch.snapshot(.expanded, tab: .ask, chat: chat.model, tool: .main)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "lookup-file.png"))
        chat.send("How much was the total? Just the amount.")
        try await settle()
        print("ASK then: \(chat.model.messages.last?.text ?? "-")")
        #expect(chat.model.messages.last?.text.contains("19.40") == true)
    }

    /// A real drop's pasteboard on Lookup: asked about, not put on the Shelf. The card says so under the drag.
    @Test func lookupTakesDrops() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "dropped.txt")
        try "Rent is due on 3 January.".write(to: file, atomically: true, encoding: .utf8)
        let (notch, _) = try makeNotch(), board = NSPasteboard(name: .init("ClickBaitTests-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.writeObjects([file as NSURL])
        var asked: [URL] = []
        notch.model.askAbout = { asked = $0 }
        #expect(notch.model.drop(toAsk: board))
        for _ in 0..<50 where asked.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(asked.map(\.lastPathComponent) == ["dropped.txt"] && !notch.shelf.files.contains(file))
        notch.model.dropsToAsk = true
        for (name, tool) in [("card", NotchController.Model.Tool?.none), ("chat", .main)] {
            let chat = ChatModel()
            if tool != nil { chat.messages = [.init(role: .user, text: "Which painting is this?"), .init(role: .assistant, text: "The Mona Lisa, by Leonardo da Vinci.")] }
            try #require(notch.snapshot(.expanded, tab: .ask, chat: chat, tool: tool)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "lookup-drop-\(name).png"))
        }
    }

    /// Dropped on an open chat: in that chat, once it's done answering; elsewhere, a chat of its own.
    @Test func filesJoinTheOpenChat() throws {
        let kept = FileManager.default.temporaryDirectory.appending(path: "NotchChats-\(UUID())")
        defer { try? FileManager.default.removeItem(at: kept) }
        try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
        let chat = NotchChat(folder: kept), file = URL(fileURLWithPath: "/tmp/gone.txt")
        chat.model.messages = [.init(role: .user, text: "Hi"), .init(role: .assistant, text: "Hello!")]
        #expect(chat.ask(about: [file], here: true) && chat.model.messages.count == 3)
        #expect(!chat.ask(about: [file], here: true) && chat.model.messages.count == 3)  // busy
        #expect(chat.ask(about: [file]) && chat.model.messages.count == 1)
        chat.startNew()
    }

    @Test func filesMoveAndComeBack() throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-ring-\(UUID().uuidString)")
        let target = place.appending(path: "to"), file = place.appending(path: "a.txt")
        defer { try? FileManager.default.removeItem(at: place) }
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try "mine".write(to: file, atomically: true, encoding: .utf8)
        try "theirs".write(to: target.appending(path: "a.txt"), atomically: true, encoding: .utf8)
        let (moved, problem) = FileActions.move([file, place.appending(path: "gone.txt")], to: target)
        #expect(moved.count == 1 && problem != nil && moved.first?.to.lastPathComponent != "a.txt")
        #expect(try String(contentsOf: target.appending(path: "a.txt"), encoding: .utf8) == "theirs")
        #expect(FileActions.putBack(moved) == 1 && FileManager.default.fileExists(atPath: file.path))
    }

    @Test func theShelfKeepsTheLastTen() {
        let shelf = ShelfStore(), files = (1...11).map { URL(fileURLWithPath: "/tmp/\($0).txt") }
        shelf.add(Array(files.prefix(10)))
        #expect(shelf.files.count == 10)
        shelf.add([files[10]])
        #expect(shelf.files == Array(files.dropFirst()))
    }

    @Test func clearEmptiesTheShelfAndLeavesTheFiles() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "Shelf-\(UUID()).txt")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let shelf = ShelfStore()
        shelf.select([file])
        shelf.removeAll()
        #expect(shelf.files.isEmpty && shelf.selectedFiles.isEmpty && FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aSideSaysHowManyMoreItHas() throws {
        #expect(DeckFan.more(-1, front: 3, count: 7) == 0 && DeckFan.more(1, front: 3, count: 7) == 0)  // Home, no jobs
        #expect(DeckFan.more(1, front: 0, count: 7) == 2)  // Toolbox
        #expect(DeckFan.more(-1, front: 5, count: 11) == 1 && DeckFan.more(1, front: 5, count: 11) == 1)
        let (notch, _) = try makeNotch()
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(notch.snapshot(.expanded, tab: .toolbox)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "more-toolbox.png"))
        notch.jobsChanged([entry("Why is this red?", .answer), entry("Explain this chart", .snip), entry("How do I export a PDF?", .walkthrough), entry("Zip these", .files)])
        try #require(notch.snapshot(.expanded, tab: .home)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "more-home.png"))
        var done = entry("What does this error in the build log mean?", .answer), walk = entry("How do I export a PDF from Preview?", .walkthrough)
        done.job.complete(answer: "A file is missing.", conversation: Conversation())
        walk.job.complete(answer: "Steps", conversation: Conversation())
        notch.jobsChanged([])
        notch.jobsChanged([done, walk])
        try #require(notch.snapshot(.expanded, tab: .home)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "tiles-ready.png"))
    }

    @Test func aJobsCardIsItsWholeChat() throws {
        var job = entry("What does this error mean?", .answer)
        #expect(job.thread.map(\.text) == ["What does this error mean?"])
        job.chatMessages = [.init(role: .user, text: "What does this error mean?"), .init(role: .assistant, text: "The sett")]
        #expect(job.thread.map(\.role) == [.user])  // half-written: the working bubble shows it
        job.job.complete(answer: "The settings file is missing.", conversation: Conversation())
        job.chatMessages[1].text = "The settings file is missing."
        #expect(job.thread.map(\.text) == ["What does this error mean?", "The settings file is missing."])
        job.job.reopen(asking: "How do I make one?")
        #expect(job.thread.map(\.text) == ["What does this error mean?", "The settings file is missing.", "How do I make one?"])
        job.chatMessages.append(.init(role: .user, text: "How do I make one?"))
        #expect(job.thread.count == 3)
        job.job.complete(answer: "Copy the example.", conversation: Conversation())
        job.chatMessages.append(.init(role: .assistant, text: "Copy `settings.example.json`, rename it to `settings.json` and start the app again."))
        job.suggestions = ["What goes in it?", "Why did it go missing?"]
        var failed = entry("Why is this red?", .snip)
        failed.job.fail("the model stopped")
        #expect(failed.thread.last?.role == .error)
        var walk = entry("How do I export a PDF?", .walkthrough)
        walk.walkthrough = PendingWalkthrough(plan: TutorialPlan(intro: "Here's how.", steps: [TutorialStep(target: "File", instruction: "Open the File menu"), TutorialStep(target: "Export", instruction: "Choose Export as PDF…")]), app: "Preview", question: "q", display: "How do I export a PDF?")
        walk.job.complete(answer: "Steps", conversation: Conversation())

        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var shrunk = entry("Shrinking the picture", .files)
        let file = folder.appending(path: "Holiday in Penang (small).jpg")
        try Data(count: 1_900_000).write(to: file)
        shrunk.madeFiles = [file]
        shrunk.job.complete(answer: "Shrunk it to 1.9 MB", conversation: Conversation())
        #expect(MadeFile.about(file).hasSuffix("· 1.9 MB") && MadeFile.about(folder.appending(path: "gone.jpg")) == "moved or deleted")
        #expect(!MadeFile.about(folder).contains("·"))

        let (notch, _) = try makeNotch()
        notch.jobsChanged([job, failed, walk, shrunk])
        for (name, entry) in [("chat", job), ("failed", failed), ("walk", walk), ("files", shrunk)] {
            try #require(notch.snapshot(.expanded, tab: .job(entry.id))).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "job-\(name).png"))
        }
    }

    @Test func callsYouByTheNameYouTyped() throws {
        let defaults = try #require(UserDefaults(suiteName: "NameTests-\(UUID())"))
        let settings = AppSettings(defaults: defaults)
        #expect(AppSettings.callsYou(defaults) == AppSettings.macName)
        settings.userName = "  Captain Bala "
        #expect(AppSettings.callsYou(defaults) == "Captain Bala")
        #expect(AppSettings(defaults: defaults).userName == "  Captain Bala ")
        settings.userName = " "
        #expect(AppSettings.callsYou(defaults) == AppSettings.macName)
    }

    @Test func eachTaskHasItsOwnMat() throws {
        let (notch, _) = try makeNotch()
        let jobs = [entry("Why is this red?", .answer), entry("Explain this chart", .snip), entry("How do I export a PDF?", .walkthrough), entry("Zip these", .files)]
        notch.jobsChanged(jobs)
        #expect(jobs.map { notch.model.mat(.job($0.id)) } == [CompanionTone.processing, .capture, .tutorial, .action].map(\.color))
        #expect(notch.model.mat(.home) == nil)
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(notch.snapshot(.expanded, tab: .home)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "mat-home.png"))
        for (name, job) in zip(["answer", "snip", "walkthrough", "files"], jobs) {
            try #require(notch.snapshot(.expanded, tab: .job(job.id))).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "mat-\(name).png"))
        }
    }

    @Test func aHowToInLookupShowsItsStepsAndTheTracker() async throws {
        let plan = TutorialPlan(intro: "Here's how to export it as a PDF.", steps: ["Open the File menu", "Choose Export as PDF…", "Click Save"].map { TutorialStep(target: $0, instruction: $0) })
        let steps = PendingWalkthrough(plan: plan, app: "Preview", question: "how do I export a pdf?", display: "how do I export a pdf?", inLookup: true)
        let folder = FileManager.default.temporaryDirectory.appending(path: "NotchDeck-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder)
        chat.plan = { _ in steps }
        chat.send("how do I export a pdf?")
        for _ in 0..<100 where chat.model.isBusy { try await Task.sleep(for: .milliseconds(20)) }
        #expect(chat.model.messages.last?.walkthrough == steps)
        #expect(chat.model.messages.last?.text.contains("2. Choose Export as PDF…") == true)

        let (notch, _) = try makeNotch()
        notch.model.chat = chat.model
        let pictures = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
        try #require(notch.snapshot(.expanded, tab: .ask, tool: .main)).representation(using: .png, properties: [:])?.write(to: pictures.appending(path: "lookup-steps.png"))
        let titles = plan.steps.map(\.instruction)
        let states: [StepTracker.Steps] = [.init(titles: titles, index: 1), .init(titles: titles, index: 1, missed: true), .init(titles: titles, index: 3)]
        let trackers = states.map { state in
            let tracker = StepTracker()
            tracker.show(state)
            return tracker
        }
        defer { trackers.forEach { $0.close() } }
        let sheet = HStack { ForEach(trackers.indices, id: \.self) { StepTrackerView(tracker: trackers[$0], opened: $0 == 0) } }.padding(10).background(Color.gray)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        try NSBitmapImageRep(cgImage: #require(renderer.cgImage)).representation(using: .png, properties: [:])?.write(to: pictures.appending(path: "step-tracker.png"))
    }

    @Test func aWrongClickIsSaidGentlyAndOnlyForAMoment() {
        let now = Date()
        #expect(!TutorialController.showsMiss(nil, now: now))
        #expect(!TutorialController.showsMiss(now.addingTimeInterval(-0.3), now: now))  // it may still turn out right
        #expect(TutorialController.showsMiss(now.addingTimeInterval(-2), now: now))
        #expect(!TutorialController.showsMiss(now.addingTimeInterval(-5), now: now))
    }

    @Test func aFinishedJobsCardGoesBackToHome() throws {
        let (notch, _) = try makeNotch()
        let job = entry("Convert these", .files)
        notch.jobsChanged([job])
        notch.model.browse(.job(job.id))
        #expect(notch.model.tab == .job(job.id))
        notch.jobsChanged([])
        #expect(notch.model.tab == .home)
    }

    @Test func everyCardDraws() throws {
        let (notch, settings) = try makeNotch()
        StudioModel.shared.cameraWaits = true
        defer { StudioModel.shared.cameraWaits = false }
        let running = entry("Convert these ten pictures to JPEG", .files)
        var done = entry("What does this error mean?", .answer)
        done.job.complete(answer: "The settings file is missing, so the app has no address to connect to. Create it from the example and start again.",
                          conversation: Conversation())
        notch.jobsChanged([done, running])
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let cards: [(String, NotchController.Model.Tab)] = [
            ("job-running", .job(running.id)), ("job-done", .job(done.id)), ("studio", .mirror),
            ("inventory", .shelf), ("home-hint", .home), ("lookup", .ask), ("playback", .music), ("monitor", .monitor), ("toolbox", .toolbox),
        ]
        for (name, tab) in cards {
            if name == "lookup" { settings.notchDeckSeen = true }
            let rep = try #require(notch.snapshot(.expanded, tab: tab), "\(name)")
            try rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "deck-\(name).png"))
        }
        notch.shelf.add((1...9).map { URL(fileURLWithPath: "/tmp/\($0) holiday photo.png") })
        try #require(notch.snapshot(.expanded, tab: .shelf)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "deck-inventory-files.png"))
        notch.shelf.toggleSelection(notch.shelf.files[1])
        try #require(notch.snapshot(.expanded, tab: .shelf)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "deck-inventory-picked.png"))
        notch.shelf.toggleSelection(notch.shelf.files[1])
        notch.shelf.add([URL(fileURLWithPath: "/tmp/10 holiday photo.png")])
        notch.shelf.selectAll()
        try #require(notch.snapshot(.expanded, tab: .shelf)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "deck-inventory-ticked.png"))
        // Settings, a song playing, and a display with a camera.
        try #require(notch.snapshot(.expanded, tab: .settings)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "page-settings.png"))
        settings.notchDeckSeen = true
        try #require(notch.snapshot(.expanded, tab: .home, keys: true)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "deck-keys.png"))
        notch.model.notch = Rect(x: 0, y: 0, width: 185, height: 32)
        notch.music.debugFake(title: "Green Light", artist: "Lorde", duration: 234, position: 177, artwork: NSImage(size: NSSize(width: 200, height: 200), flipped: false) { NSColor.systemTeal.setFill(); $0.fill(); return true })
        for (name, tab) in [("home", NotchController.Model.Tab.home), ("playback", .music), ("toolbox", .toolbox)] {
            try #require(notch.snapshot(.expanded, tab: tab)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "playing-\(name).png"))
        }
        print("DECK_RENDERS \(folder.path)")
    }

    /// A lifted card's move is made inside its own turned, smaller view: it must come out as the move meant.
    @Test func aLiftedCardMovesInByWhatWasMeant() {
        for away in [-4, -3, -1, 1, 3, 4] {
            let place = DeckFan.place(away, out: true, four: abs(away) == 4), turn = place.tilt * .pi / 180
            let meant = DeckFan.inward(x: place.x, y: place.y, scale: place.scale, tilt: place.tilt)
            let inside = DeckFan.inside(meant, scale: place.scale, tilt: place.tilt)
            // Scaled, then turned, as the view is.
            let (x, y) = (inside.width * place.scale, inside.height * place.scale)
            #expect(abs(x * cos(turn) - y * sin(turn) - meant.width) < 0.001 && abs(x * sin(turn) + y * cos(turn) - meant.height) < 0.001)
        }
    }

    /// The page is built after the slide, never during it, and not at all for a card only passed.
    @Test func aSlidingCardIsOnlyItsFrame() async throws {
        let (notch, _) = try makeNotch()
        notch.model.browse(.toolbox)
        #expect(notch.model.sliding)
        try await Task.sleep(for: .milliseconds(150))
        notch.model.browse(.shelf)
        try await Task.sleep(for: .milliseconds(200))
        #expect(notch.model.sliding, "the second swipe starts the wait again")
        try await Task.sleep(for: .milliseconds(400))
        #expect(!notch.model.sliding && notch.model.tab == .shelf)
    }
}

private extension NSColor {
    /// How bright it is in that look, 0…1.
    func usingAppearance(_ name: NSAppearance.Name) -> CGFloat {
        var bright: CGFloat = 0
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance { bright = usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0 }
        return bright
    }
}

/// Takes a click without being the front window, as the notch's does.
private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
