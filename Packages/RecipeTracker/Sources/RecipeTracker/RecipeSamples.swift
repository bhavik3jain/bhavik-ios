#if DEBUG
import Foundation

/// Made-up recipes, one for each shape a real note comes in. `-RecipeSeed`
/// puts them in the store and the tests read them, so what's on a simulator
/// is what's tested.
///
/// Invented, every one: this repository is public, and nobody's own recipes
/// belong in it.
enum RecipeSamples {
    struct Sample: Sendable {
        let name: String
        let ways: [String]
        /// How many days ago it was cooked, for the seeder.
        var cookedDaysAgo: Int?
    }

    static let all = [
        lemonPotatoes, barleyBroth, tomatoGnocchi, blackBeanTacos, stuffedPeppers, fishTacos,
        oliveTapenade, tahiniDressing, empanadas, peanutNoodles, garlicBread, bananaBread,
    ]

    /// Where things happen, with a bowl that goes into the pan. Written down
    /// twice: the first time as it came, the second time in order.
    static let lemonPotatoes = Sample(
        name: "Lemon Potatoes",
        ways: [
            """
            butter in pan
            in a bowl:
            * two spoons honey
            * little bit mustard
            * 1-2 spoons lemon juice
            * add a little stock into bowl
            in pan:
            * sliced potatoes
            * paprika (just a pinch)
            * turn them once
            tip everything from bowl into pan
            a splash more stock if dry
            cook for 8 minutes
            """,
            """
            Pan:
            * Butter
            * Wait until it foams
            * Sliced potatoes
            * Lid on, leave for 6-7 mins

            Bowl:
            * Lemon zest
            * Little honey
            * Chopped parsley
            * Toasted almonds

            Final:
            * When the potatoes are crisp, scrape bowl into pan
            * Toss
            * Splash of stock
            """,
        ],
        cookedDaysAgo: 4
    )

    /// First lines with no heading, then the stove and the instant pot.
    static let barleyBroth = Sample(
        name: "Barley Broth",
        ways: [
            """
            * 1 cup barley
            * 3.5 cups stock
            * 9 mins pressure cook

            On stove:
            * butter
            * leeks + celery
            * Thyme

            In instant pot:
            * Salt
            * White pepper
            * Bay leaf
            * Vinegar
            """,
        ],
        cookedDaysAgo: 1
    )

    /// Numbered steps, one number used twice and one missed.
    static let tomatoGnocchi = Sample(
        name: "Tomato Gnocchi",
        ways: [
            """
            1.) Butter
            2.) Chopped shallots
            3.) Saute for 3 minutes
            4.) Add tomatoes and let it bubble
            5.) Add half cup cream and the gnocchi
            5.) Stir so nothing sticks
            7.) 2 minutes pressure cook
            8.) Add basil
            """,
        ]
    )

    /// The same dish twice, with no headings, starting the night before.
    static let blackBeanTacos = Sample(
        name: "Black Bean Tacos",
        ways: [
            """
            1.) soak black beans over night (2/3 cup)
            2.) 2 red onions peel and chop (small pieces)
            3.) 1 can sweetcorn
            4.) saute mode (oil, onions, cumin, smoked paprika, chipotle paste-3 cubes)
            5.) beans and sweetcorn
            6.) 18 minutes
            7.) warm the tortillas
            """,
            """
            1.) soak black beans over night (2/3 cup)
            2.) 2 red onions peel and chop (small pieces)
            3.) 4 garlic cloves
            4.) 1 lemon size piece of chocolate
            5.) 1/2 spoon cinnamon
            4.) put in instant pot - 20 mins
            7.) mash - sautee mode
            8.) add lime
            8.) add coriander
            9.) more lime if it needs it
            """,
        ],
        cookedDaysAgo: 9
    )

    /// Bullets under "* In pan:" and "* In pot:", and one line after them.
    static let stuffedPeppers = Sample(
        name: "Stuffed Peppers",
        ways: [
            """
            * Halve the peppers
            * Chop 2.5 onions
            * Steam for 4 mins in microwave. Keep them firm
            * In pan:
               * Oil
               * Brown the mince
               * Add corn
            * In pot:
               * Oil
               * Cumin
               * Tomatoes + smoked salt
               * 1 bay leaf
               * Put lid on and let simmer for 15 mins
            * Spoon mince into peppers
            """,
        ]
    )

    /// Parts with Ingredients and Method, the amounts after the names, and
    /// "Assembly" over two of the parts.
    static let fishTacos = Sample(
        name: "Fish Tacos",
        ways: [
            """
            For fish
            Ingredients:
            White fish 400 gm
            Rice flour 1/4 cup
            Smoked paprika 1 tsp
            Limes 1-2 nos.
            Salt to taste
            White pepper a pinch
            Oil to fry in

            Method:
            Pat the fish dry
            Add 1 TSP of cornflour and coat
            Refrigerate for 1-2 hours

            Fry on medium heat until crisp

            For slaw
            Ingredients:
            Red cabbage 1/2 cup packed
            Carrot 1/3rd cup
            Fresh dill few sprigs
            Yoghurt 3/4th cup

            Method
            Mix in a bowl

            Assembly
            For tacos
            Ingredients:
            Corn tortillas as required
            Hot sauce

            For plates
            Ingredients:
            Rice 2 cups
            Lime wedges
            """,
        ]
    )

    /// Plain paragraphs, a bold title, and a method nobody labelled.
    static let oliveTapenade = Sample(
        name: "Tapenade",
        ways: [
            """
            **Green Olive Tapenade**
            Ingredients:
            Green olives some 60 pieces
            Capers one big spoon
            Anchovies - use very little
            Olive oil around half to 3/4 cup
            thyme

            Rinse the olives on low heat till the salt is gone - do not boil
            Put olives and capers in chopper and grind into a rough paste.
            Add the oil slowly and grind again
            Keep overnite in fridge and take out one hour before serving
            """,
        ]
    )

    /// Amounts down the front and nowhere named: a plain list.
    static let tahiniDressing = Sample(
        name: "Tahini Dressing",
        ways: [
            """
            * Sesame seeds
            * 1 teaspoon of maple syrup
            * 1 teaspoon of sumac
            * 1/3 cup of tahini
            * 1/3 cup of cider vinegar
            * 2 tbsp of warm water
            """,
        ]
    )

    /// Two headings with no colon, and an oven nobody called a heading.
    static let empanadas = Sample(
        name: "Empanadas",
        ways: [
            """
            Filling
            1.) Soak the raisins
            2.) brown the beef
            3.) mix in olives

            Empanadas
            1.) roll and cut circles
            2.) fill and fold
            3.) bake
            """,
        ]
    )

    /// A web address, and the recipe written out under it.
    static let peanutNoodles = Sample(
        name: "Peanut Noodles",
        ways: [
            """
            https://www.example.com/peanut-noodles

            Peanut & lime sauce
            Ingredients:
            Peanut butter 3/4th cup
            Soy sauce 2 tbsp
            Lime juice 1/4 tsp (strained)

            For the noodles
            Ingredients:
            Egg noodles 250 gm
            Spring onions 2-3 nos.
            Water as required
            """,
        ]
    )

    /// Only a web address.
    static let garlicBread = Sample(name: "Garlic Bread", ways: ["https://www.youtube.com/watch?v=example0001"])

    /// Only a title.
    static let bananaBread = Sample(name: "Banana Bread", ways: [""])
}
#endif
