import Foundation

// Meal photos. Apple's on-device image classifier (Vision, built into iOS; nothing downloaded, nothing sent)
// returns labels with confidences. A photo can't tell how much was eaten or what's in a homemade dish, so a photo
// only *suggests food names*: the user picks the right ones, and each still needs values and an amount.
// Labels are limited to the food labels in Vision's taxonomy (checked against the 1,303 identifiers on macOS 26.6).

public struct PhotoFoodSuggestions: Sendable, Equatable {
    /// Specific foods, most confident first, as display names ("fried rice" style names are not invented).
    public var foods: [String]
    /// True when the photo looks like food but nothing specific was recognised.
    public var genericFoodOnly: Bool
    public var isEmpty: Bool { foods.isEmpty && !genericFoodOnly }
    public static let none = PhotoFoodSuggestions(foods: [], genericFoodOnly: false)
}

public enum PhotoFood {
    public static let minimumConfidence: Float = 0.30
    public static let maxSuggestions = 4

    /// Food labels that name something a person could log. Living animals (goldfish), places (rice_field), objects
    /// (teapot, toaster) and ambiguous labels ("fish", which is usually an aquarium) are left out.
    static let specific: [String: String] = {
        let ids = """
        almond anchovy antipasti apple apricot artichoke asparagus avocado bagel banana bean beef beer blackberry blueberry
        bread broccoli brownie burrito butter cake cake_regular candy carrot cereal cheese cheesecake cherry chestnut chocolate
        chocolate_chip cocktail coconut coffee cookie corn crab cranberry croissant cucumber cupcake curry donut dumpling egg
        eggplant falafel fig fried_chicken fried_egg fries fruitcake garlic gingerbread grape grapefruit green_beans
        grilled_chicken guacamole ham hamburger hummus ice_cream juice kebab kiwi lemon lettuce lime lobster mango mangosteen
        meatball melon milkshake muffin mushroom naan nachos oatmeal omelet onion oranges oyster pancake passionfruit pasta pea
        peach peanut pear pepper_veggie pepperoni pie pierogi pineapple pizza plum popcorn potato pretzel pumpkin radish
        raspberry red_wine rice salad salmon samosa sandwich sausage scrambled_eggs shellfish_prepared smoothie soup
        sparkling_wine spinach starfruit steak strawberry sushi taco tapioca_pearls tea_drink tomato tuna waffle watermelon
        wedding_cake white_bread white_wine wine yogurt zucchini
        bacon biryani crepe honey hotdog jelly paella pudding quesadilla quinoa ramen risotto scone shawarma spaghetti tempura
        """
        var map: [String: String] = [:]
        for id in ids.split(whereSeparator: \.isWhitespace).map(String.init) { map[id] = displayName(id) }
        return map
    }()

    /// Labels that only say "this is food".
    static let generic: Set<String> = ["food", "fruit", "vegetable", "dessert", "drink", "meat", "baked_goods", "seafood", "berry", "citrus_fruit", "frozen_dessert", "nut"]

    static func displayName(_ id: String) -> String {
        switch id {
        case "cake_regular": "cake"
        case "pepper_veggie": "pepper"
        case "tea_drink": "tea"
        case "shellfish_prepared": "shellfish"
        case "oranges": "orange"
        case "chocolate_chip": "chocolate chip cookie"
        case "hotdog": "hot dog"
        default: id.replacingOccurrences(of: "_", with: " ")
        }
    }

    public static func suggestions(_ observations: [(identifier: String, confidence: Float)]) -> PhotoFoodSuggestions {
        let confident = observations.filter { $0.confidence.isFinite && $0.confidence >= minimumConfidence }
            .sorted { $0.confidence > $1.confidence }
        var names: [String] = []
        for o in confident {
            guard let n = specific[o.identifier], !names.contains(n) else { continue }
            names.append(n)
            if names.count == maxSuggestions { break }
        }
        let generic = names.isEmpty && confident.contains { Self.generic.contains($0.identifier) }
        return PhotoFoodSuggestions(foods: names, genericFoodOnly: generic)
    }
}
