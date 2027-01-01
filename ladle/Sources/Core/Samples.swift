import Foundation

/// A few everyday recipes written for Ladle, so there's something to try before the first import.
public enum Samples {
    public static func recipes() -> [Recipe] {
        texts.compactMap { tags, text in
            guard var r = Importer.text(text)?.recipe else { return nil }
            r.tags = tags
            return r
        }
    }

    static let texts: [([String], String)] = [
        (["Dinner", "Pasta"], """
        Tomato and basil spaghetti
        Serves 4. Prep: 10 min
        Cook: 25 min
        Ingredients
        400 g spaghetti
        2 tbsp olive oil
        1 onion, finely chopped
        3 cloves garlic, sliced
        2 (400 g) cans chopped tomatoes
        1 tsp sugar
        1 handful basil leaves
        50 g parmesan, grated
        Method
        Warm the olive oil in a wide pan over medium heat. Add the onion and cook for 8 minutes, until soft and golden.
        Stir in the garlic for 1 minute, then add the tomatoes and sugar. Simmer for 15 minutes.
        Meanwhile, boil the spaghetti in salted water for 9 minutes. Keep a cup of the water.
        Toss the spaghetti with the sauce and a splash of the water. Tear in the basil and top with parmesan.
        """),
        (["Dinner", "Chicken"], """
        Lemon chicken with potatoes
        Serves 4
        Prep: 15 min
        Cook: 50 min
        Ingredients
        8 chicken thighs
        800 g potatoes, cut into wedges
        1 lemon
        4 cloves garlic
        3 tbsp olive oil
        2 tsp dried oregano
        1 tsp salt
        Method
        Heat the oven to 200°C.
        Put the potatoes in a large roasting tin with the olive oil, oregano, salt and garlic. Turn to coat.
        Sit the chicken on top, squeeze over the lemon and add the squeezed halves to the tin.
        Roast for 50 minutes, turning the potatoes halfway, until the chicken is deep golden and cooked through.
        """),
        (["Breakfast"], """
        Blueberry oat pancakes
        Serves 2
        Prep: 10 min
        Cook: 15 min
        Ingredients
        1 cup rolled oats
        1 banana
        2 eggs
        1/2 cup (120 ml) milk
        1 tsp baking powder
        1/2 cup blueberries
        1 tbsp butter
        Maple syrup, to serve
        Method
        Blend the oats, banana, eggs, milk and baking powder until smooth. Leave to thicken for 5 minutes.
        Melt a little butter in a pan over medium heat. Pour in small rounds and dot with blueberries.
        Cook for 2 minutes each side, until puffed and golden. Serve with maple syrup.
        """),
        (["Lunch", "Vegetarian"], """
        Red lentil soup
        Serves 4
        Prep: 10 min
        Cook: 30 min
        Ingredients
        1 tbsp olive oil
        1 onion, chopped
        2 carrots, diced
        2 cloves garlic, crushed
        2 tsp ground cumin
        300 g red lentils
        1.2 l vegetable stock
        1 (400 g) can chopped tomatoes
        1 lemon
        Method
        Warm the olive oil in a large pot. Soften the onion and carrots for 8 minutes.
        Add the garlic and cumin and stir for 1 minute.
        Tip in the lentils, stock and tomatoes. Simmer for 20 minutes, until the lentils fall apart.
        Blend half the soup if you like it smooth. Season and finish with lemon juice.
        """),
        (["Dessert", "Baking"], """
        Banana bread
        Serves 10
        Prep: 15 min
        Cook: 55 min
        Ingredients
        3 ripe bananas
        1/2 cup (113 g) butter, melted
        3/4 cup (150 g) brown sugar
        2 eggs
        1 1/2 cups (190 g) flour
        1 tsp baking soda
        1/2 tsp salt
        1 tsp cinnamon
        1/2 cup (60 g) walnuts, chopped
        Method
        Heat the oven to 175°C and line a loaf tin.
        Mash the bananas, then whisk in the butter, sugar and eggs.
        Fold in the flour, baking soda, salt and cinnamon until no dry streaks remain. Stir in the walnuts.
        Bake for 55 minutes, until a skewer comes out clean. Cool in the tin for 15 minutes before slicing.
        """),
        (["Dinner", "Quick"], """
        Beef and broccoli noodles
        Serves 3
        Prep: 10 min
        Cook: 12 min
        Ingredients
        400 g beef steak, thinly sliced
        250 g egg noodles
        300 g broccoli florets
        3 tbsp soy sauce
        1 tbsp honey
        2 cloves garlic, minced
        1 tbsp ginger, grated
        1 tbsp sesame oil
        2 spring onions, sliced
        Method
        Mix the soy sauce, honey, garlic and ginger. Toss half of it with the beef.
        Cook the noodles for 4 minutes, adding the broccoli for the last 2 minutes. Drain.
        Heat the sesame oil in a hot wok and fry the beef for 2 minutes.
        Add the noodles, broccoli and the rest of the sauce. Toss for 1 minute and scatter with spring onions.
        """),
    ]
}
