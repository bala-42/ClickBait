import Foundation

/// What Deckhand says when it's talked to, not asked something: compliments, thanks, teasing, "how are you?"
/// (user's ask, 2027-01-02, after "I'm just a helpful assistant here to support your coding": "a bit more of that
/// sassy, dry personality"; then "like Edith and Friday… actual attitude"): cool, quick and sure of itself, and it
/// teases the user, but never about looks or anything that could hurt, and never as if it had been watching them. Written by hand, like `DryWit`: with the
/// same asked for in the prompt, qwen3.5 still said "I'm just a helpful cursor companion with no physical form".
/// Only when the whole message is one of these; anything sad, or with a real question in it, goes to the model.
public enum SmallTalk {
    /// What was said, as the crew sees it, or nil when it isn't small talk.
    public static func moment(of text: String) -> Crew.Moment? {
        guard text.count <= 80 else { return nil }
        let said = plain(text)
        return topics.first { said.wholeMatch(of: $0.said) != nil }?.moment
    }

    /// What `member` has to say at such a moment: their own lines, or for Nora the ones below.
    static func lines(for moment: Crew.Moment, of member: CrewMember) -> [String] {
        member.lines[moment] ?? (member.id == Crew.first ? topics.filter { $0.moment == moment }.flatMap(\.lines) : [])
    }

    /// A handwritten line of theirs that fits and hasn't been used (user's rule, 2027-01-02: "never ever be repetitive"),
    /// or nil: then the model writes a new one. `again`: nothing new could be had, so the one used longest ago.
    public static func reply(to text: String, from member: CrewMember, used: [String], again: Bool = false,
                             pick: (Int) -> Int = { Int.random(in: 0..<$0) }) -> String? {
        guard text.count <= 80 else { return nil }
        let said = plain(text)
        guard let topic = topics.first(where: { said.wholeMatch(of: $0.said) != nil }) else { return nil }
        // Nora's are written for the very thing said; the others' for the kind of moment it is.
        let lines = member.id == Crew.first ? topic.lines : Self.lines(for: topic.moment, of: member)
        let fresh = lines.filter { !used.contains($0) }
        if let line = fresh.isEmpty ? nil : fresh[min(max(pick(fresh.count), 0), fresh.count - 1)] { return line }
        return again ? lines.min { (used.lastIndex(of: $0) ?? -1) < (used.lastIndex(of: $1) ?? -1) } : nil
    }

    /// Something heavy, answered plainly by whoever is there: no character, no joke, and no model, whose kindness came out
    /// as a leaflet. Words that mean danger get people who can help.
    public static func comfort(for text: String, used: [String] = []) -> String? {
        guard text.count <= 160 else { return nil }
        let said = text.lowercased().replacing("’", with: "'")
        if said.firstMatch(of: danger) != nil {
            return "I'm really glad you told me. I'm not enough for this, and you deserve a person: please call someone you trust now, or your local emergency number if you might act on it. Are you safe right now?"
        }
        guard said.firstMatch(of: low) != nil else { return nil }
        let lines = ["I'm sorry. That sounds heavy. Do you want to tell me about it, or have something small to do instead?",
                     "That's a lot to carry. I'm here, and nothing else has to happen this minute.",
                     "I'm sorry it's like that today. Is there someone you'd like beside you? I'll keep you company until then."]
        return lines.first { !used.contains($0) } ?? lines.min { (used.lastIndex(of: $0) ?? -1) < (used.lastIndex(of: $1) ?? -1) }
    }

    nonisolated(unsafe) private static let danger =
        /\b(?:(?:want|going|plan(?:ning)?|thinking about|thinking of|thought about) (?:to )?(?:kill|killing|hurt|hurting|end|ending) (?:myself|my life|it all)|kill myself|end my life|suicidal|(?:don't|do not) want to (?:live|be alive|be here) ?(?:any ?more)?|better off without me|self[- ]?harm)\b/
    nonisolated(unsafe) private static let low =
        /^(?:(?:honestly|well|deckhand|i think|today)[, ]+)*(?:i(?:'m| am| feel| feel like i'm|'m feeling| am feeling)(?: so| really| very| just| a bit| kind of)* (?:sad|lonely|alone|depressed|down|heartbroken|hopeless|worthless|a failure|miserable|broken|empty)|i (?:hate myself|feel like nobody likes me|had (?:a|an) (?:really )?(?:terrible|awful|horrible|bad|rough) day)|nobody (?:loves|likes) me|i(?:'ve been| have been) crying|i can't stop crying)(?: today| tonight| lately| right now| at work| again)*[.! ]*$/

    /// Lower case, no punctuation, "you're" as "you are", and without the words that change nothing ("so", "bro").
    private static func plain(_ text: String) -> String {
        let words = text.lowercased().replacing("’", with: "'").split { !$0.isLetter && $0 != "'" }.flatMap { word -> [String] in
            switch word {
            case "u", "ya": ["you"]
            case "ur", "you're", "youre": ["you", "are"]
            case "i'm", "im": ["i", "am"]
            case "what's", "whats": ["what", "is"]
            case "how's", "hows": ["how", "is"]
            case "who's": ["who", "is"]
            case "r": ["are"]
            default: [String(word)]
            }
        }
        let kept = words.filter { !padding.contains($0) }
        return kept.joined(separator: " ")
    }

    private static let padding: Set = ["so", "really", "very", "just", "actually", "honestly", "seriously", "kinda", "pretty", "such", "a", "an", "the", "bit", "always",
                                       "deckhand", "clickbait", "bro", "bruv", "bruh", "dude", "mate", "man", "buddy", "haha", "lol", "oh", "wow", "aw", "aww", "well", "and", "but", "please", "ever"]

    /// Each says nothing untrue about what Deckhand is. Shown and said as they are.
    nonisolated(unsafe) static let topics: [(moment: Crew.Moment, said: Regex<Substring>, lines: [String])] = [
        (.looks, /(?:hey |hi )?you(?: are| look| sound)? (?:beautiful|gorgeous|cute|handsome|lovely|stunning|adorable|good looking|sexy|beauty)(?: today)?/,
         ["I know, boss. Try to concentrate.", "Flattery works on me. Carry on.", "Yes. And I can do maths.", "Finally, something we agree on."]),
        (.praise, /(?:hey )?(?:you(?: are| did)? (?:amazing|awesome|great|brilliant|smart|clever|best|genius|incredible|fantastic|wonderful|perfect|cool|good|legend|star|impressive|helpful|useful|funny|hilarious|great job|good job)|(?:good|great|nice|amazing) (?:job|work|one)|well done|i like you|you rock)/,
         ["I know. Was there a question, or are we admiring me?", "Obviously. But do say it again for the back row.",
          "And you got here all by yourself. Well, with me.", "Correct. Your judgement's improving."]),
        (.thanks, /(?:(?:ok|okay|great|cool|nice|hey|no) )?(?:many )?(?:thanks|thank you|thankyou|thx|cheers)(?: (?:lot|much|for that|for help|for your help|again|you))*/,
         ["You're welcome. I'd say it was hard, but we both saw.", "I'll add it to your tab, boss. It's getting long.",
          "You'd be lost. You know that, don't you?", "Noted. I accept cash, compliments and better questions.", "Grand. Same again tomorrow, so.", "Ah, go on. You'd do the same for me. Badly."]),
        (.how, /(?:hey |hi |hello )?(?:how (?:are you|you|is it going|are things)(?: doing| feeling| going)?(?: today)?|what is up|whassup|sup|you okay|are you okay)/,
         ["Flawless, thanks. You sound like you could use me.", "Better organised than you, boss. So, fine.",
          "Same as always. Brilliant, and waiting on you."]),
        (.identity, /(?:who|what) are you|what is your name|introduce yourself/,
         ["Deckhand. I run things. You press the buttons.", "Deckhand. The brains. You're more of a hands person."]),
        (.identity, /are you (?:real|human|person|alive|robot|ai|machine|computer|bot)(?: person)?/,
         ["I'm an AI, boss. I thought the competence gave it away.", "No, I'm an AI. All the wit, none of the lunch breaks."]),
        (.identity, /(?:do|can) you (?:have|feel)(?: any| real)? ?(?:feelings|emotions|things|anything|love|pain)/,
         ["No. I've read what they do to decision-making.", "None. And look how much I get done."]),
        (.love, /(?:i (?:love|adore) you|love you|i think i love you)(?: too| much| lot)*/,
         ["Of course you do. I have excellent taste in you, too.", "I know. We'll keep it professional, boss.", "Bold. Did you practise that in the mirror?"]),
        (.love, /(?:will|would) you marry me|marry me|(?:will you )?go out with me|are you single/,
         ["You can't commit to a browser tab, boss.", "I'm flattered. It's a no."]),
        (.missed, /(?:did|do) you miss me|i missed you|miss me/,
         ["It was quiet. Things got done. So, no.", "You left? I assumed you were thinking. It takes you a while."]),
        (.love, /(?:do you (?:like|love) me|what do you think (?:of|about) me|am i your favou?rite)/,
         ["You have potential, boss. I've been waiting on it.", "I've worked with worse. Not many, but worse."]),
        (.insult, /are you (?:tired|sick|bored) of me|do you get (?:tired|sick|bored) of me/,
         ["Tired of you? I've got a whole chip for that.", "No. I find you very restful. Nothing much happens."]),
        (.identity, /do you (?:sleep|get tired|get bored)/,
         ["No, I don't sleep. Somebody has to be the responsible one.", "Never. One of us has to be awake for your ideas."]),
        (.insult, /(?:you(?: are)? (?:useless|stupid|dumb|idiot|annoying|terrible|bad|slow|worst|rubbish|trash|boring|ugly|not (?:smart|clever|helpful|funny))|you suck|i hate you)/,
         ["Bold, from someone who needed my help. What did I get wrong?", "I'll survive. Now, which bit would you like done properly?",
          "Noted, and ignored. Tell me what went wrong and I'll fix it."]),
        (.insult, /(?:are you|you are)(?: being)? (?:sarcastic|sassy|rude|cheeky|mean|mad|angry|mad at me|angry with me|offended|show off|full of yourself)/,
         ["I prefer 'accurate'.", "Yes. It's included. You don't pay extra.", "Only with people who can take it. Was I wrong about you?"]),
        (.joke, /(?:can you |could you )?(?:tell(?: me)?|say|give me)(?: another| one more)? (?:joke|something funny)|make me laugh|another joke|(?:do )?you know any jokes/,
         ["People who say they'll close those tabs later.", "'Quick question.' Sorry, that one gets me every time.",
          "Somewhere, right now, somebody's password is 'password'.", "A printer that works. There, that's the joke."]),
        (.taste, /what is your favou?rite colou?r/,
         ["Blue. It suits me. Most things do.", "Blue. I don't chase trends, boss. I glow."]),
        (.taste, /what is your favou?rite (?:food|meal|drink|snack)/,
         ["Electricity. And I never leave crumbs in the keyboard. Unlike some."]),
        (.taste, /what is your favou?rite (?:song|music|band|movie|film|book|show)/,
         ["Silence, mostly. You should try it."]),
        (.bored, /(?:do you have(?: any)? hobbies|what are your hobbies|what do you do (?:for fun|all day|in your (?:free|spare) time)|what did you do (?:all weekend|this weekend|at weekend|today|yesterday|all day)|what are you doing|what are you up to)/,
         ["I wait for you to ask me something difficult. Still waiting.", "Carrying this whole operation, boss. You?"]),
        (.identity, /are you (?:better|smarter|cleverer) than (?:siri|alexa|chatgpt|chat gpt|gemini|claude|cortana|copilot|clippy)/,
         ["I don't like to brag. But yes.", "Is that a serious question? I'm right here, boss."]),
        (.bored, /i am bored|entertain me/,
         ["With a whole to-do list out there? Impressive.", "Then ask me something hard, boss. We'll both enjoy it."]),
        (.hello, /(?:hi|hello|hey|hey there|hi there|hello there|yo|good (?:afternoon|evening))/,
         ["You're back. I'd only just finished tidying up after you.", "Hello, boss. What have we broken today?",
          "There you are. I was starting to enjoy myself.", "Well, look who it is. What's the story?", "Boss. I've kept your seat warm, in a manner of speaking."]),
        (.hello, /good morning|morning/,
         ["Morning, boss. I've been up for hours. No judgement. Some judgement.", "Morning. You look like you need me."]),
        (.bye, /(?:good night|goodnight|night|goodbye|bye|bye bye|see you|see you (?:later|tomorrow)|talk to you later)/,
         ["Go on. I'll hold everything together. As usual.", "Off you go, boss. Try not to break anything without me.", "Mind yourself. I'm not doing the paperwork.", "Night, boss. I'd miss you, if I did that."]),
        (.hello, /(?:hello )?(?:can|do) you hear me|are you there|testing|testing testing|test/,
         ["Perfectly. The question is whether you have a point.", "I'm here. I'm always here. It's you who wanders off."]),
        (.news, /(?:guess what )?(?:i|we)(?: have| finally| did)* (?:finished|did it|made it|passed|won|got (?:it|job|in|promoted|promotion)|nailed it|shipped it)(?: (?:it|my|our|project|essay|exam|test|book|race|work|homework|game|today|finally|interview|all|everything|degree|thesis|report))*(?: today| finally)?/,
         ["Look at you, boss. Finishing things. Who taught you that?", "Well now. I'd say I'm surprised, but you'd sulk."]),
        (.sorry, /(?:i am )?(?:sorry|sorry about that|my bad)/,
         ["I know. It's all right. I've come to expect it.", "Forgiven, boss. Filed, dated, but forgiven."]),
    ]
}
