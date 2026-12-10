import SwiftUI

/// The Mind tab's daily reading: one quote every day, plus a word, an idea or a fact that take turns by day.
enum MindDaily {
    struct Quote { let text: String; let source: String }
    struct Entry { let kind: Kind; let title: String; let detail: String; let body: String; let question: String? }
    enum Kind { case word, idea, fact }

    /// Days since 2026-01-01 for a "yyyy-MM-dd" key, so every calendar day gets a stable pick.
    static func dayNumber(_ key: String) -> Int {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let start = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 1))
        else { return 0 }
        return Int((date.timeIntervalSince(start) / 86_400).rounded())
    }

    static func quote(for key: String) -> Quote {
        quotes[positive(dayNumber(key), quotes.count)]
    }

    /// Word, idea and fact take turns, one per day.
    static func entry(for key: String) -> Entry {
        let day = dayNumber(key)
        let index = Int((Double(day) / 3).rounded(.down))
        switch positive(day, 3) {
        case 0:
            let w = words[positive(index, words.count)]
            return Entry(kind: .word, title: w.0, detail: w.1, body: w.2, question: nil)
        case 1:
            let i = ideas[positive(index, ideas.count)]
            return Entry(kind: .idea, title: i.0, detail: "", body: i.1, question: i.2)
        default:
            let f = facts[positive(index, facts.count)]
            return Entry(kind: .fact, title: "", detail: f.1, body: f.0, question: nil)
        }
    }

    private static func positive(_ value: Int, _ count: Int) -> Int { ((value % count) + count) % count }

    static let quotes: [Quote] = [
        Quote(text: "The impediment to action advances action. What stands in the way becomes the way.", source: "Marcus Aurelius, Meditations"),
        Quote(text: "We suffer more often in imagination than in reality.", source: "Seneca, Letters to Lucilius"),
        Quote(text: "The limits of my language mean the limits of my world.", source: "Ludwig Wittgenstein, Tractatus"),
        Quote(text: "How we spend our days is, of course, how we spend our lives.", source: "Annie Dillard, The Writing Life"),
        Quote(text: "Life can only be understood backwards; but it must be lived forwards.", source: "Søren Kierkegaard, Journals"),
        Quote(text: "The mind is not a vessel to be filled, but a fire to be kindled.", source: "After Plutarch, On Listening"),
        Quote(text: "A journey of a thousand miles begins beneath one's feet.", source: "Laozi, Tao Te Ching"),
        Quote(text: "Waste no more time arguing what a good man should be. Be one.", source: "Marcus Aurelius, Meditations"),
        Quote(text: "Attention is the rarest and purest form of generosity.", source: "Simone Weil"),
        Quote(text: "It is not that we have a short time to live, but that we waste a lot of it.", source: "Seneca, On the Shortness of Life"),
        Quote(text: "One must imagine Sisyphus happy.", source: "Albert Camus, The Myth of Sisyphus"),
        Quote(text: "First say to yourself what you would be; and then do what you have to do.", source: "Epictetus, Discourses"),
        Quote(text: "To know what you know and to know what you do not know, that is true knowledge.", source: "Confucius, Analects"),
        Quote(text: "He who has a why to live can bear almost any how.", source: "Friedrich Nietzsche, Twilight of the Idols"),
        Quote(text: "Inspiration is for amateurs. The rest of us just show up and get to work.", source: "Chuck Close"),
        Quote(text: "Character is destiny.", source: "Heraclitus"),
        Quote(text: "If I have seen further it is by standing on the shoulders of giants.", source: "Isaac Newton, letter to Robert Hooke"),
        Quote(text: "Philosophy begins in wonder.", source: "Plato, Theaetetus"),
        Quote(text: "Begin at once to live, and count each separate day as a separate life.", source: "Seneca, Letters to Lucilius"),
        Quote(text: "Fall seven times, stand up eight.", source: "Japanese proverb"),
        Quote(text: "No man ever steps in the same river twice.", source: "Heraclitus"),
        Quote(text: "Well begun is half done.", source: "Aristotle, Politics"),
        Quote(text: "Do what you can, with what you have, where you are.", source: "Theodore Roosevelt"),
        Quote(text: "The unexamined life is not worth living.", source: "Socrates, in Plato's Apology"),
        Quote(text: "Writing is thinking on paper.", source: "William Zinsser"),
        Quote(text: "Learning without thought is labor lost; thought without learning is perilous.", source: "Confucius, Analects"),
        Quote(text: "Very little is needed to make a happy life; it is all within yourself, in your way of thinking.", source: "Marcus Aurelius, Meditations"),
        Quote(text: "Man is condemned to be free.", source: "Jean-Paul Sartre"),
    ]

    /// (word, pronunciation · part of speech, meaning)
    static let words: [(String, String, String)] = [
        ("Sonder", "/ˈsɒn.dər/ · noun", "The sudden sense that every stranger has a life as vivid and tangled as yours."),
        ("Akrasia", "/əˈkreɪ.zi.ə/ · noun", "Acting against your own better judgment. Knowing the right thing and not doing it."),
        ("Eudaimonia", "/juː.dɪˈmoʊ.ni.ə/ · noun", "Aristotle's word for a life that goes well: flourishing, not just feeling good."),
        ("加油 jiāyóu", "Mandarin · verb", "Literally \"add oil.\" What you shout to someone to say: keep going, you've got this."),
        ("Sprezzatura", "/ˌsprɛt.səˈtʊər.ə/ · noun", "Hard-won skill worn so lightly it looks effortless."),
        ("Liminal", "/ˈlɪm.ɪ.nəl/ · adjective", "On a threshold. The in-between stretch where the old thing has ended and the new hasn't begun."),
        ("Ataraxia", "/ˌæt.əˈræk.si.ə/ · noun", "A calm, untroubled mind. The Stoics and Epicureans both chased it."),
        ("Metanoia", "/ˌmɛt.əˈnɔɪ.ə/ · noun", "A change of mind so deep it changes the way you live."),
        ("Kairos", "/ˈkaɪ.rɒs/ · noun", "The right moment, as opposed to clock time. The opening you have to notice to use."),
        ("无为 wúwéi", "Mandarin · noun", "\"Effortless action.\" Doing by not forcing, like water finding its way."),
        ("Apophenia", "/ˌæp.əˈfiː.ni.ə/ · noun", "Seeing meaningful patterns in random noise."),
        ("Wabi-sabi", "/ˌwɑː.biˈsɑː.bi/ · noun", "Beauty in things that are worn, imperfect and passing."),
        ("Sisu", "/ˈsiː.suː/ · Finnish noun", "Grit that shows up after you think you've run out."),
        ("Palimpsest", "/ˈpæl.ɪmp.sɛst/ · noun", "A page written over, with the old writing still showing through."),
        ("Equanimity", "/ˌɛk.wəˈnɪm.ɪ.ti/ · noun", "Staying level when things go very well or very badly."),
        ("缘分 yuánfèn", "Mandarin · noun", "The fated thread that brings two people together, or doesn't."),
        ("Saudade", "/saʊˈdɑː.də/ · Portuguese noun", "A longing for something loved and gone, held with some sweetness."),
        ("Numinous", "/ˈnjuː.mɪ.nəs/ · adjective", "Charged with a sense of something greater; awe that feels close to holy."),
        ("Lacuna", "/ləˈkjuː.nə/ · noun", "A gap. A missing piece in a text, an argument, or what you know."),
        ("Verisimilitude", "/ˌvɛr.ɪ.sɪˈmɪl.ɪ.tjuːd/ · noun", "The feel of being true. What a good scene has even when it's invented."),
        ("Mudita", "/muːˈdiː.tə/ · Pali noun", "Joy in someone else's good fortune. The opposite of envy."),
        ("吃苦 chīkǔ", "Mandarin · verb", "Literally \"eat bitterness.\" To bear hardship now for something worth it later."),
        ("Flâneur", "/flɑːˈnɜːr/ · noun", "Someone who wanders a city with no aim except to watch it closely."),
        ("Hiraeth", "/ˈhɪər.aɪθ/ · Welsh noun", "Homesickness for a home you can't return to, or that never quite was."),
        ("Apricity", "/əˈprɪs.ɪ.ti/ · noun", "The warmth of the sun on a cold winter day."),
        ("Sophrosyne", "/soʊˈfrɒz.ɪ.ni/ · noun", "Self-mastery that comes from knowing yourself well. The Greek virtue of the sound mind."),
        ("Serendipity", "/ˌsɛr.ənˈdɪp.ɪ.ti/ · noun", "Finding something good you weren't looking for, because you were paying attention."),
        ("Ephemeral", "/ɪˈfɛm.ər.əl/ · adjective", "Lasting a very short time. Most moods are."),
    ]

    /// (idea, one line, a question to chew on)
    static let ideas: [(String, String, String)] = [
        ("Chesterton's fence", "Don't tear down a fence until you know why someone put it up.", "Which habit did you drop before you knew what it was doing?"),
        ("Inversion", "Solve a problem backwards: ask what would guarantee failure, then avoid that.", "What would make sure this week goes badly?"),
        ("The map is not the territory", "Every model leaves things out. The world is always more than your picture of it.", "Where is your plan for today wrong?"),
        ("Second-order thinking", "Ask \"and then what?\" The first effect is rarely the last.", "What does today's easy choice cost next month?"),
        ("Occam's razor", "When two explanations fit, start with the simpler one.", "What's the simplest reason you skipped it last time?"),
        ("Parkinson's law", "Work expands to fill the time you give it.", "What would you finish if it had half the time?"),
        ("The spacing effect", "You remember more from short reviews spread out than from one long cram.", "What can you review for five minutes today?"),
        ("Hanlon's razor", "Don't explain by malice what carelessness explains well enough.", "Whose slight are you still reading too much into?"),
        ("Goodhart's law", "When a measure becomes a target, it stops being a good measure.", "Which number are you gaming instead of improving?"),
        ("Via negativa", "You often get better by removing things, not adding them.", "What could you stop doing this week?"),
        ("Circle of competence", "Know where your real knowledge ends, and be careful past that edge.", "What do you only think you understand?"),
        ("Desirable difficulty", "Learning that feels harder usually sticks better.", "Where are you choosing the comfortable kind of practice?"),
        ("Sunk cost", "Time already spent is gone either way. Judge the next hour on its own.", "What are you finishing only because you started?"),
        ("The Zeigarnik effect", "Unfinished tasks nag at the mind more than finished ones.", "What open loop could you close in ten minutes?"),
        ("Amor fati", "Love your fate: treat what happens as material, not as an insult.", "What went wrong lately that you could use?"),
        ("Survivorship bias", "You only hear from the ones who made it, so success looks easier than it is.", "Whose advice are you taking only because they won?"),
        ("The Lindy effect", "The longer an idea has lasted, the longer it is likely to last.", "Which old book have you been putting off?"),
        ("Premortem", "Before you start, imagine it failed and ask why.", "If today's plan falls apart, what's the likely reason?"),
        ("The peak-end rule", "We judge an experience mostly by its best moment and how it ended.", "How do you want today to end?"),
        ("First principles", "Break a problem down to what you know is true, then build up again.", "What do you believe about this only because others do?"),
        ("Hofstadter's law", "It always takes longer than you expect, even when you account for this law.", "What are you underestimating today?"),
        ("Memento mori", "Remember you will die. Not to be grim, but to stop wasting time.", "What would you stop postponing?"),
        ("Regression to the mean", "An unusually good or bad day is usually followed by a more normal one.", "Are you overreacting to one bad day?"),
        ("Kaizen", "Small, constant improvements beat rare big pushes.", "What's 1% better than yesterday?"),
        ("Opportunity cost", "The real price of anything is what you gave up to get it.", "What did your last free hour cost you?"),
        ("The ship of Theseus", "Replace every plank and is it the same ship? Change slowly enough and you become someone new.", "Which part of you have you already replaced?"),
    ]
    /// (fact, field)
    static let facts: [(String, String)] = [
        ("Cleopatra lived closer in time to the Moon landing than to the building of the Great Pyramid.", "History"),
        ("Your brain is about 2% of your body weight but burns about 20% of its energy.", "Neuroscience"),
        ("Sharks are older than trees. They've been around about 450 million years; trees, about 385 million.", "Biology"),
        ("A day on Venus is longer than its year: 243 Earth days to spin once, 225 to circle the Sun.", "Astronomy"),
        ("Oxford was teaching students by 1096, more than two centuries before the Aztecs founded Tenochtitlan.", "History"),
        ("Octopuses have three hearts and blue blood.", "Biology"),
        ("Chinese characters have been written continuously for over 3,000 years, back to Shang dynasty oracle bones.", "Language"),
        ("In 1885 Hermann Ebbinghaus memorized nonsense syllables to measure forgetting. Most of it faded within a day unless reviewed.", "Psychology"),
        ("There are more possible games of chess than atoms in the observable universe.", "Math"),
        ("Sunlight takes about 8 minutes and 20 seconds to reach Earth.", "Physics"),
        ("The Eiffel Tower grows about 15 cm taller in summer as its iron expands in the heat.", "Physics"),
        ("Botanically, bananas are berries and strawberries are not.", "Botany"),
        ("While you sleep, your brain flushes out waste faster than it does while you're awake.", "Neuroscience"),
        ("The shortest war on record, between Britain and Zanzibar in 1896, lasted under an hour.", "History"),
        ("Wombats produce cube-shaped droppings.", "Biology"),
        ("Saturn is less dense than water. In a big enough bathtub, it would float.", "Astronomy"),
        ("\"Muscle\" comes from the Latin musculus, \"little mouse,\" for how a flexed muscle moves under the skin.", "Language"),
        ("Nintendo was founded in 1889 to make playing cards.", "History"),
        ("Hummingbirds are the only birds that can fly backwards.", "Biology"),
        ("The Great Wall of China can't be seen from the Moon with the naked eye.", "Myth-busting"),
        ("Venus spins the opposite way from most planets, so its Sun rises in the west.", "Astronomy"),
        ("Signals in your fastest nerves travel at up to about 120 meters per second.", "Neuroscience"),
        ("Honey sealed in ancient Egyptian tombs has been found still edible after thousands of years.", "Chemistry"),
        ("A group of crows is called a murder.", "Language"),
    ]
}

/// The black quote card at the top of Mind.
struct MindQuoteCard: View {
    let quote: MindDaily.Quote
    let dayLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TODAY'S QUOTE · " + dayLabel.uppercased()).font(.prometheusLabel).kerning(1.2)
                .foregroundStyle(Color(hex: "#3FA9F5"))
            Text("“\(quote.text)”").font(Archivo.font(17, weight: 700, width: 92, relativeTo: .headline))
                .foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Text(quote.source).font(.prometheusCaptionBold).foregroundStyle(.white.opacity(0.55))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

/// Word / idea / fact of the day: the quote card with its colors flipped (cobalt card, black label).
struct MindDailyCard: View {
    let entry: MindDaily.Entry

    var body: some View {
        let label = switch entry.kind {
        case .word: "WORD OF THE DAY"
        case .idea: "IDEA OF THE DAY"
        case .fact: "FACT OF THE DAY"
        }
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.detail.isEmpty || entry.kind != .fact ? label : label + " · " + entry.detail.uppercased())
                .font(.prometheusLabel).kerning(1.2).foregroundStyle(Palette.ink)
            if !entry.title.isEmpty {
                Text(entry.title).font(Archivo.display(30, relativeTo: .title1))
                    .lineLimit(2).minimumScaleFactor(0.6)
            }
            Text(entry.body).font(Archivo.font(17, weight: 700, width: 92, relativeTo: .headline))
                .fixedSize(horizontal: false, vertical: true)
            if entry.kind == .word {
                Text(entry.detail).font(.prometheusCaptionBold).foregroundStyle(.white.opacity(0.7))
            }
            if let question = entry.question {
                Text(question).font(.prometheusCaptionBold).foregroundStyle(.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background(Palette.pillar("mind"), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}
