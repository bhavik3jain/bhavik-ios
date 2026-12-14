import Foundation

/// The words that tell something to take out of a cupboard from something to
/// do. Only `GatherReader` uses them, and only for the Gather checklist: a word
/// missing here puts one line too many on a list, never changes a recipe.
enum GatherWords {
    // MARK: Doing

    /// Says what goes in. "Add", "pour" and "sprinkle" are never things, so they
    /// start something new wherever they stand in a line.
    static let alwaysAdding: Set<String> = ["add", "pour", "sprinkle"]
    static let adding: Set<String> = alwaysAdding.union([
        "put", "throw", "drop", "toss", "stir", "mix", "fold", "whisk", "combine", "drizzle", "squeeze", "crack", "use", "take",
        "scatter", "spread", "dip", "place", "transfer", "move", "tip", "empty", "scrape", "spoon", "dump", "return", "bring",
        "splash", "beat", "include", "insert", "tuck", "rub", "coat", "season", "dust", "brush", "layer", "arrange", "pop",
        "chuck", "dissolve", "knead", "get", "grab", "gather", "need", "buy", "dunk", "incorporate",
    ])
    /// Something done to a thing that has to be out already.
    static let preparing: Set<String> = raw.union([
        "mince", "crush", "grind", "shred", "devein", "boil", "parboil", "blanch", "steam", "fry", "saute", "sautee", "roast",
        "toast", "bake", "brown", "sear", "grill", "broil", "microwave", "warm", "heat", "reheat", "melt", "soften", "caramelize",
        "caramelise", "marinate", "mash", "smash", "puree", "blend", "blitz", "juice", "zest", "pit", "stem", "cook", "pat", "char",
        "temper", "crumble", "tear", "break", "separate", "strain", "pound", "score", "skin", "shell", "hull", "husk", "poach",
        "simmer", "chill", "refrigerate", "freeze", "cool", "dry", "braise", "stew", "pickle", "smoke", "sweat", "steep", "cube",
        "quarter", "bash", "prick", "pierce", "clear", "prep",
    ])
    /// What's done to something straight from the cupboard, so one of these on
    /// its own under "Chickpeas" is about the chickpeas.
    static let raw: Set<String> = [
        "soak", "wash", "rinse", "peel", "chop", "cut", "dice", "slice", "drain", "defrost", "thaw", "halve", "grate", "trim", "clean",
        "core", "deseed",
    ]
    /// Two words for one thing done: "stir fry", "dry roast".
    static let firstOfTwo: Set<String> = ["stir", "deep", "pan", "shallow", "dry", "pressure", "slow", "flash", "par"]
    static let secondOfTwo: Set<String> = ["fry", "roast", "cook", "boil"]
    /// What goes in comes after "with", and before it is what it goes into.
    static let withFirst: Set<String> = ["fill", "stuff", "top", "garnish", "dress"]
    /// The same, and with no "with" there's nothing to take out.
    static let withOnly: Set<String> = ["serve", "cover", "finish", "line", "grease", "decorate", "wrap"]
    /// Nothing to take out, whatever follows.
    static let stopping: Set<String> = [
        "let", "leave", "wait", "keep", "make", "check", "cancel", "turn", "flip", "repeat", "enjoy", "remove", "open", "close", "set",
        "preheat", "prepare", "ensure", "allow", "start", "stop", "continue", "discard", "reserve", "shape", "form", "roll", "see",
        "look", "watch", "taste", "adjust", "be", "do", "try", "go", "run", "shake", "press", "release", "vent", "lower", "raise",
        "reduce", "increase", "switch", "lock", "seal", "forget", "remember", "eat", "store", "test", "pack", "plate", "assemble",
        "divide", "portion", "flatten", "rest", "bubble", "don't", "dont", "don’t", "never", "avoid", "skip", "omit", "without", "no",
        "serves", "makes", "yields", "note", "notes", "tips", "source", "have",
    ]
    /// Of those, the ones that say what something is made of, or how much of it
    /// to have by.
    static let making: Set<String> = ["make", "prepare", "keep", "have"]

    /// As often how a thing is as what's done to it: "brown sugar", "warm
    /// water", "dry yeast". Done only with "the", "it" or a number after it.
    static let adjectives: Set<String> = ["warm", "dry", "brown", "cool", "clean", "clear"]
    /// As often a thing as what's done: "lemon juice and zest", "jam and
    /// toast". After an "and" it's the thing unless "the" or "it" follows.
    static let nouns: Set<String> = [
        "juice", "zest", "mince", "toast", "spread", "dip", "pickle", "stew", "roast", "core", "shell", "skin", "crumble", "grill",
        "smoke", "stem", "pit", "husk", "cube", "rub",
    ]
    /// Those that are a thing when they're all a line says.
    static let nounsAlone: Set<String> = ["juice", "zest", "mince", "toast", "spread", "dip", "pickle"]
    /// Enough of both that an "and" in front decides nothing without a look at
    /// the next word.
    static let either: Set<String> = [
        "slice", "steam", "season", "cover", "top", "turn", "drizzle", "splash", "squeeze", "dust", "line", "dress", "plate", "press",
        "rest", "finish", "wrap", "score", "quarter", "cut", "cook", "store", "no", "roll",
    ]
    /// Things people also use as verbs: "butter the bread" is bread and butter.
    static let thingsAsVerbs: Set<String> = ["salt", "butter", "oil", "flour", "pepper", "sugar", "water", "cream"]

    // MARK: Small words

    static let connectors: Set<String> = ["and", "&", "+", ",", "or", "/"]
    static let leadIns: Set<String> = [
        "then", "and", "also", "now", "next", "finally", "lastly", "just", "first", "slowly", "gently", "carefully", "meanwhile",
        "quickly", "again", "please", "simply", "immediately", "or",
    ]
    static let determiners: Set<String> = ["the", "your", "this", "that", "these", "those", "its", "each", "every"]
    static let pronouns: Set<String> = ["it", "them", "they", "everything", "all", "both", "you", "we", "i", "this", "that"]
    /// "Once it's soft, add …": when, not what.
    static let whenWords: Set<String> = ["once", "when", "after", "if", "while", "as", "before", "until", "till", "whilst"]
    /// Ends what came before it: "leeks until soft".
    static let ending: Set<String> = [
        "until", "till", "while", "if", "when", "once", "before", "after", "so", "because", "unless", "which", "that", "from", "then",
    ]
    /// "Potatoes should be soft": a remark, not a list.
    static let remarks: Set<String> = ["should", "must", "will", "is", "are", "was", "has", "have", "needs", "gets", "becomes"]
    static let prepositions: Set<String> = [
        "in", "into", "to", "on", "onto", "from", "inside", "over", "under", "at", "using", "through", "out",
    ]
    static let placeArticles: Set<String> = [
        "the", "a", "an", "this", "that", "same", "hot", "warm", "big", "small", "other", "another", "large", "medium", "deep",
        "separate", "different", "clean", "main", "second", "first", "one", "heavy", "your", "cold",
    ]
    static let heat: Set<String> = ["low", "medium", "med", "high", "slow", "full", "gentle", "heat", "flame", "simmer"]
    /// Verbs' own little words: "mix in", "take out", "chop finely".
    static let particles: Set<String> = [
        "in", "on", "up", "out", "off", "over", "down", "back", "well", "finely", "roughly", "thinly", "lightly", "gently", "slowly",
        "quickly", "coarsely", "together", "just", "again", "nicely", "properly", "evenly", "too", "also", "aside", "with", "all", "both",
        "freshly", "carefully", "lengthwise", "first",
    ]
    /// How it should end up, after what it is: "pat the fish dry".
    static let states: Set<String> = [
        "soft", "crisp", "crispy", "golden", "tender", "hot", "warm", "cool", "smooth", "thick", "thin", "dry", "fine", "brown", "done", "ready",
        "open", "flat", "small", "covered", "uncovered",
    ]
    /// Full stops that don't end a sentence.
    static let shortened: Set<String> = [
        "approx", "no", "nos", "tbsp", "tbs", "tsp", "gm", "gms", "g", "kg", "ml", "min", "mins", "hr", "hrs", "oz", "lb", "lbs", "pkt", "st",
        "med", "lg", "sm", "opt", "vs", "eg", "etc",
    ]

    // MARK: Things

    /// What something is cut or made into, which isn't in any cupboard.
    static let shapes: Set<String> = [
        "piece", "pieces", "cube", "cubes", "strip", "strips", "paste", "powder", "slice", "slices", "half", "halves", "ring", "rings", "chunk",
        "chunks", "ball", "balls", "round", "rounds", "circle", "circles", "quarter", "quarters", "wedge", "wedges", "floret", "florets", "stick",
        "sticks", "shape", "shapes", "patty", "patties", "batter", "dough", "pocket", "pockets", "square", "squares", "triangle", "triangles", "dice",
        "shreds", "crumbs", "two", "layers", "layer", "hole", "holes", "slit", "slits",
    ]
    /// Those that could as well be something put in.
    static let madeUp: Set<String> = ["paste", "powder", "batter", "dough", "patty", "patties", "stick", "sticks"]
    /// "Into small pieces", "in thin, even slices".
    static let howCut: Set<String> = [
        "a", "the", "small", "big", "large", "medium", "thin", "thick", "fine", "long", "short", "even", "equal", "little", "bite", "size", "sized",
        "smooth", "rough", "coarse", "inch", "cm", "tiny", "neat", ",",
    ]
    /// The few that aren't something being done.
    static let thingsInIng: Set<String> = ["dressing", "icing", "seasoning", "topping", "stuffing", "filling", "pudding", "frosting", "pickling"]
    private static let equipment: Set<String> = [
        "lid", "lids", "foil", "film", "cling", "parchment", "tray", "trays", "plate", "plates", "dish", "dishes", "jar", "spatula", "fork",
        "knife", "sieve", "strainer", "colander", "rack", "skewer", "skewers", "towel", "cloth", "napkin", "heat", "flame", "gas", "fire", "burner",
        "timer", "fridge", "refrigerator", "freezer", "counter", "mode", "button", "valve", "vent", "pressure", "temperature", "cooker",
        "side", "sides", "edge", "edges", "top", "bottom", "middle", "lumps", "whistle", "whistles", "degree", "degrees", "cover",
        "hands",
    ]
    static let coolers: Set<String> = ["fridge", "refrigerator", "freezer", "tray", "plate", "jar", "dish", "cooker", "counter"]
    private static let units: Set<String> = [
        "cup", "cups", "tbsp", "tbsps", "tbs", "tablespoon", "tablespoons", "tsp", "tsps", "teaspoon", "teaspoons", "spoon", "spoons", "spoonful",
        "gm", "gms", "gram", "grams", "kg", "g", "ml", "l", "oz", "lb", "lbs", "nos", "no", "can", "cans", "tin", "tins", "pinch", "handful",
        "bunch", "sprig", "sprigs", "dash", "splash", "drizzle", "knob", "bit", "bits", "piece", "pieces", "size", "sized", "cut", "cuts",
        "packet", "packets", "amount", "lot", "lots", "couple", "drop", "drops", "rd", "th", "stick", "sticks", "touch",
    ]
    private static let small: Set<String> = [
        "a", "an", "the", "of", "and", "or", "with", "without", "for", "to", "in", "on", "into", "from", "at", "by", "as", "if", "be", "is", "are",
        "needed", "required", "necessary", "taste", "desired", "like", "you", "your", "i", "we", "it", "its", "them", "they", "this", "that",
        "these", "those", "little", "some", "few", "much", "many", "just", "about", "around", "approx", "very", "extra", "more", "another", "other",
        "others", "rest", "remaining", "leftover", "everything", "anything", "something", "all", "both", "each", "every", "any", "stuff", "thing", "things",
        "mixture", "mix", "content", "contents", "ingredients", "else", "again", "small", "medium", "large", "big", "full", "whole", "optional",
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "half", "first", "second", "third", "once", "twice", "time",
        "times", "minute", "minutes", "min", "mins", "hour", "hours", "second", "seconds", "day", "night", "overnight", "here", "there", "not", "only",
        "low", "high", "med", "slow", "per", "until", "till", "then", "now", "also", "so", "too", "enough", "up", "out", "off", "over", "down", "together",
        "stirring", "covering", "way", "step", "okay", "ok", "etc", "x",
    ]
    /// Says nothing about what a thing is.
    static let filler = units.union(small)
    static let nothingToTake = filler.union(equipment).union(states).union([
        "well", "nicely", "finely", "roughly", "thinly", "lightly", "gently", "slowly", "quickly", "properly", "evenly", "coarsely",
    ])

    // MARK: Which thing

    /// How something is, without making it something else: after "dry white
    /// beans", "white beans" is the same bag.
    static let describing: Set<String> = cut.union(cooked).union([
        "red", "green", "yellow", "white", "black", "brown", "fresh", "dry", "raw", "whole", "big", "small", "large", "medium", "ripe", "firm", "soft",
        "frozen", "hot", "cold", "warm", "thick", "thin", "spicy",
    ])
    static let cut: Set<String> = [
        "sliced", "diced", "chopped", "minced", "grated", "crushed", "peeled", "halved", "shredded", "cubed", "ground", "torn", "crumbled", "quartered",
        "trimmed", "washed", "rinsed", "drained", "beaten", "softened", "melted", "cut", "deseeded", "thawed",
    ]
    static let cooked: Set<String> = [
        "fried", "cooked", "boiled", "soaked", "roasted", "baked", "steamed", "sauteed", "grilled", "toasted", "mashed", "smashed", "marinated",
        "browned", "caramelized", "caramelised", "blended", "prepared", "warmed", "reheated", "chilled", "made",
    ]
    /// Words that need the one before them: "soy sauce" doesn't make "the sauce"
    /// a repeat, where "the rice" after "basmati rice" is one.
    static let kinds: Set<String> = [
        "sauce", "oil", "powder", "paste", "butter", "milk", "cream", "juice", "seed", "leaf", "flour", "sugar", "vinegar", "water", "cheese", "stock",
        "masala", "spice", "dressing", "syrup", "salt", "bread", "nut",
    ]
    /// "More lime", "the remaining oil": out already, if it's on the list.
    static let again: Set<String> = ["more", "remaining", "rest", "leftover"]

    /// Folds the ways one word gets typed: "Tomatoes" and "tomato", "chillies"
    /// and "chili".
    static func normal(_ word: String) -> String {
        if word.hasPrefix("chil"), ["chili", "chilli", "chile", "chily", "chilly", "chilis", "chillis", "chiles", "chilies", "chillies", "chillie"].contains(word) {
            return "chili"
        }
        if word == "leaves" { return "leaf" }
        guard word.count > 3, word.hasSuffix("s") else { return word }
        if word.hasSuffix("ss") || word.hasSuffix("us") || word.hasSuffix("is") { return word }
        if word.hasSuffix("ies"), word.count > 4 { return word.dropLast(3) + "y" }
        for ending in ["oes", "ches", "shes", "xes", "sses"] where word.hasSuffix(ending) { return String(word.dropLast(2)) }
        return String(word.dropLast())
    }

    /// The same word with one letter typed another way, long enough that it
    /// isn't a different one: "tortila" and "tortilla", never "batter" and
    /// "butter".
    static func isNearly(_ one: String, _ other: String) -> Bool {
        if one == other { return true }
        let (a, b) = (Array(one), Array(other))
        guard min(a.count, b.count) >= 7, abs(a.count - b.count) <= 1 else { return false }
        let start = zip(a, b).prefix { $0 == $1 }.count
        let end = zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count
        return start + end >= max(a.count, b.count) - 1
    }
}
