import Foundation

/// A dry last line after a spoken answer about something light (user's ask, 2027-01-02: "a bit of dry humor to
/// the personality of the voice"). Written by hand: qwen3.5 repeated the prompt's examples under any subject
/// ("Owls have yet to publish anything", on staplers), and on its own said "The thesis remains unwritten" to
/// someone whose Mac wouldn't start. So it's only ever one of these, and never near trouble: on a listed subject
/// always, and after a plain fact or how-to one time in three ("actual attitude", the same day).
public enum DryWit {
    /// The remark for this question and its answer, or nil. Nothing in `used` is said again. Anyone but Nora has only their own asides.
    public static func remark(question: String, answer: String, from member: CrewMember? = nil, used: [String] = [], pick: (Int) -> Int = { Int.random(in: 0..<$0) }) -> String? {
        let asked = words(question), all = asked + words(answer)
        guard (1...16).contains(asked.count), !asked.contains(where: personal.contains), asked.contains(where: english.contains),
              !all.contains(where: { word in trouble.contains { word.hasPrefix($0) } }) else { return nil }
        let asides = member.flatMap { $0.id == Crew.first ? nil : $0.asides } ?? general
        let onSubject = topics.first { topic in asked.contains { topic.words.contains($0) } }.map { member == nil || member?.id == Crew.first ? $0.lines : asides }
        let isPlain = asked.joined(separator: " ").prefixMatch(of: plainQuestion) != nil
        guard let lines = onSubject ?? (isPlain && pick(3) == 0 ? asides : nil) else { return nil }
        let fresh = lines.filter { !used.contains($0) }
        return fresh.isEmpty ? nil : fresh[min(max(pick(fresh.count), 0), fresh.count - 1)]
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacing("’", with: "'").split { !$0.isLetter && $0 != "'" }.map(String.init)
    }

    /// Their own cat, job or printer: it may matter to them.
    private static let personal: Set = ["my", "mine", "our", "i'm", "i've", "we're", "he's", "she's"]
    /// The lines are in English, so the question has to be.
    private static let english: Set = ["how", "what", "what's", "why", "who", "when", "where", "which", "tell", "explain", "does", "are"]
    /// How words begin that make a joke unwelcome, in the question or the answer. Too many is fine: it only stays plain.
    private static let trouble = ["abus", "accident", "atom", "auschwitz", "bomb", "concentration", "earthquake", "famine", "genocid", "gun", "hiroshima", "holocaust", "massacre", "nazi", "prison", "rape", "refugee", "slave", "terror", "tsunami", "weapon",
                                  "addict", "afraid", "allerg", "anxi", "attack", "bleed", "broke", "burn", "cancer", "can't", "chok",
                                  "crash", "cruel", "danger", "dead", "death", "debt", "depress", "die", "disease", "divorc", "doctor", "dying", "emergenc", "error",
                                  "fail", "fatal", "fire", "flood", "funeral", "grie", "harm", "hospital", "hurricane", "hurt", "ill", "infect", "injur", "insomn", "kill", "lawsuit", "legal",
                                  "lonel", "lose", "losing", "loss", "lost", "medic", "murder", "overdos", "pain", "poison", "pregnan", "risk", "sad", "seizure", "sick", "storm",
                                  "stuck", "suffer", "suicid", "symptom", "toxi", "unsafe", "vet", "victim", "violen", "war", "warn", "won't", "worr", "worse"]

    /// A fact or a how-to, where a bit of cheek can't land on anyone's bad day.
    nonisolated(unsafe) private static let plainQuestion = /(?:what(?: i|')s the (?:capital|difference|time|currency|tallest|largest|biggest|fastest|longest|plural|opposite)|how (?:tall|far|fast|heavy|big|long is|wide|high)|how many (?:days|hours|minutes|feet|miles|grams|ounces|cups|countries|planets|bones|keys)|who (?:invented|painted|composed|designed)|how do (?:i|you) (?:convert|spell|pronounce|make|cook|boil|rename|resize|zip|screenshot|merge|split|sort)|how does)\b/
    static let general = ["You're welcome, boss.", "And you had the whole internet for that.", "Do try me on something difficult one day.",
                          "We can both pretend you already knew.", "I'll wait while you act unsurprised.", "That one was free. The next costs you a compliment.",
                          "Write it down this time. We both know you won't.", "Next."]

    /// Each fits any answer on its subject, and nobody could take it for a fact. Words with a second meaning
    /// (cookies, cloud, disk space) are left out.
    static let topics: [(words: Set<String>, lines: [String])] = [
        (["cat", "cats", "kitten", "kittens"], ["The cat, naturally, has declined to comment.", "No cat has ever felt the need to explain this."]),
        (["dog", "dogs", "puppy", "puppies"], ["The dog, I'm sure, thinks it's going very well.", "Dogs remain in favour of all of this."]),
        (["printer", "printers"], ["It will still wait until you're late to do it.", "I work with computers, and even I don't trust printers."]),
        (["meeting", "meetings"], ["It could, of course, have been an email.", "Someone will still ask if you can see their screen."]),
        (["monday", "mondays"], ["Nobody asked for it, and yet it's very punctual.", "I have no days off, so they're all Mondays to me."]),
        (["coffee", "espresso", "latte", "cappuccino"], ["I run on electricity myself, which is much the same but with less foam.", "Civilisation is mostly this, with paperwork."]),
        (["tea"], ["Opinions on the milk are available, and nobody has asked for them.", "People have stopped speaking over less."]),
        (["pizza", "pizzas"], ["I'll be staying out of the pineapple question.", "I've never had any, and I'm told that's my loss. I'm coping."]),
        (["rice", "pasta", "spaghetti", "noodles"], ["You'll still make far too much. Everyone does.", "Nobody has ever measured out the right amount on the first try."]),
        (["cake", "cakes", "brownies"], ["The recipe says it serves eight. That's between you and the recipe.", "I'd taste it for you, but I have certain limitations."]),
        (["password", "passwords"], ["Please not the one with your birthday in it.", "The sticky note under the keyboard isn't a system."]),
        (["excel", "spreadsheet", "spreadsheets"], ["And nobody will ever know how long it took.", "Somewhere, a whole company depends on one of these and one person."]),
        (["powerpoint", "slides", "keynote"], ["Nobody has ever wished for more slides.", "The fly-in animation can stay where it is."]),
        (["bluetooth"], ["Or it will just connect to the speaker in another room.", "It works perfectly whenever nobody's watching."]),
        (["wifi", "router", "routers"], ["If not, there's the ancient ritual of turning it off and on again.", "It's always strongest in the room you aren't in."]),
        (["weather", "rain"], ["It's also the safest subject there is, so well chosen.", "Leave the umbrella at home and you'll find out."]),
        (["sky", "rainbow", "rainbows", "sunset", "sunsets"], ["It does all this for free, which seems unwise.", "Most people look at their phones instead."]),
        (["moon", "tide", "tides"], ["It's been doing this for ages without a single review.", "The Moon takes no questions."]),
        (["galaxy", "galaxies", "universe", "planet", "planets"], ["It does put the inbox in perspective.", "It's very large in there, and there's still nowhere to park."]),
        (["yawn", "yawning"], ["You're probably doing it now. I won't take it personally."]),
        (["sleep", "sleeping", "nap", "naps"], ["I've never tried it, but it gets excellent reviews.", "I'd do the same, but someone keeps holding down my keys."]),
        (["golf"], ["A long walk, with homework.", "It looks relaxing right up until someone swings."]),
        (["cricket"], ["Do set aside a few days.", "There's a break for tea, which I respect."]),
        (["football", "soccer"], ["Everyone on the sofa would've scored it, of course.", "The referee was wrong, whichever match this is."]),
        (["ikea", "furniture"], ["There'll be one screw left over. Don't think about it.", "The picture makes it look so easy."]),
        (["email", "emails", "inbox"], ["It'll be full again by lunch.", "Per my last email, as they say."]),
        (["blockchain", "crypto", "nft", "nfts"], ["Someone at a party will gladly explain it again, for longer.", "I understand it perfectly, and I'm still not sure why."]),
        (["microwave", "microwaves"], ["The middle will still be cold. It's tradition.", "Nobody has ever waited for the last second."]),
        (["penguin", "penguins"], ["Overdressed for all of it, too.", "They take themselves more seriously than the walk suggests."]),
        (["octopus", "octopuses", "squid"], ["It's probably cleverer than both of us, and doesn't go on about it."]),
        (["ai", "robot", "robots", "chatbot", "chatbots"], ["I'd say more, but I have an interest in the matter.", "Speaking as one of them, we mostly get asked about recipes."]),
    ]
}
