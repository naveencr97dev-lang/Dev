import Foundation

public enum Aisle: String, Codable, CaseIterable, Sendable {
    case produce = "Fruit & vegetables", meat = "Meat & fish", dairy = "Dairy & eggs", bakery = "Bakery"
    case pantry = "Pantry", spices = "Spices & baking", frozen = "Frozen", drinks = "Drinks", other = "Other"
}

/// What Ladle knows about a food: typical nutrition per 100 g, how heavy a cup or one piece is, and where shops keep it.
/// Figures are rounded typical values, good for an estimate and not for medical use.
public struct Food: Hashable, Sendable {
    public var names: [String]
    public var kcal, protein, carbs, fat, fibre: Double
    /// Grams in a US cup, 0 if nobody measures it in cups.
    public var perCup: Double
    /// Grams in one: an egg, an onion, a clove.
    public var each: Double
    public var aisle: Aisle
    public var isLiquid: Bool
    public var isStaple: Bool

    public var name: String { names[0] }
    /// Grams per millilitre.
    public var density: Double { perCup > 0 ? perCup / 236.588 : isLiquid ? 1 : 0.6 }
    var measuresInCups: Bool { perCup > 0 && !isLiquid && [.spices, .pantry].contains(aisle) && each == 0 }

    func weight(of unit: Unit?) -> Double? {
        switch unit {
        case .can: return 400
        case .jar: return 350
        case .packet: return 250
        case .bunch: return name == "spring onion" ? 100 : aisle == .produce ? 40 : nil
        case .stick: return name == "butter" ? 113 : each > 0 ? each : nil
        case .stalk: return each > 0 ? each : 40
        case .slice: return aisle == .bakery ? 35 : name == "bacon" ? 25 : 20
        case .fillet: return 150
        case .head: return name == "garlic" ? 45 : each > 0 ? each : 600
        case .clove: return 4
        case .cube: return 10
        case .block: return 200
        default: return each > 0 ? each : nil
        }
    }

    /// Finds the food a name is about. In English that's the last thing named ("lemon chicken", "whole-milk mozzarella"), by its longest known name ("peanut butter").
    public static func find(_ text: String) -> Food? {
        // What follows "with", "or" and the like is an extra or a stand-in.
        let low = text.lowercased()
        let cut = [" with ", " or ", " for ", " plus ", " in ", " from ", "/", ",", "(", " to "].compactMap { low.range(of: $0)?.lowerBound }.filter { $0 > low.startIndex }.min()
        return (cut.flatMap { last(words(String(low[..<$0]))) }) ?? last(words(text))
    }

    private static func last(_ w: [String]) -> Food? {
        for end in stride(from: w.count, to: 0, by: -1) {
            for n in stride(from: min(4, end), to: 0, by: -1) {
                if let f = index[w[(end - n)..<end].joined(separator: " ")] { return f }
            }
        }
        return nil
    }

    static func words(_ s: String) -> [String] {
        plain(s).split { !$0.isLetter }.map { singular(String($0)) }
    }

    /// Small letters without accents.
    static func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased() }

    static func singular(_ w: String) -> String {
        if w.count < 4 || w.hasSuffix("ss") || w.hasSuffix("us") || ["hummus", "couscous", "asparagus", "molasses", "swiss"].contains(w) { return w }
        if w.hasSuffix("ies") { return String(w.dropLast(3)) + "y" }
        if w.hasSuffix("oes") || w.hasSuffix("ches") || w.hasSuffix("shes") { return String(w.dropLast(2)) }
        if w == "leaves" { return "leaf" }
        if w == "loaves" { return "loaf" }
        return w.hasSuffix("s") ? String(w.dropLast()) : w
    }

    private static let index: [String: Food] = {
        var out: [String: Food] = [:]
        for f in all { for n in f.names { out[words(n).joined(separator: " ")] = f } }
        return out
    }()

    /// Names may be Czech, written without accents and in the forms recipes use.
    /// name, other names | kcal protein carbs fat fibre | g per cup | g each | aisle letter, then ~ for liquids and * for things most kitchens have
    static let all: [Food] = table.split(separator: "\n").compactMap { row in
        let p = row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard p.count == 5 else { return nil }
        let n = p[1].split(separator: " ").compactMap { Double($0) }
        let aisles: [Character: Aisle] = ["p": .produce, "m": .meat, "d": .dairy, "b": .bakery, "c": .pantry, "s": .spices, "f": .frozen, "k": .drinks, "o": .other]
        guard n.count == 5, let cup = Double(p[2]), let each = Double(p[3]), let a = p[4].first.flatMap({ aisles[$0] }) else { return nil }
        return Food(names: p[0].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }, kcal: n[0], protein: n[1], carbs: n[2], fat: n[3], fibre: n[4],
                    perCup: cup, each: each, aisle: a, isLiquid: p[4].contains("~"), isStaple: p[4].contains("*"))
    }

    private static let table = """
    onion,red onion,yellow onion,white onion,brown onion,cibule,cibuli,cibulka|40 1.1 9.3 0.1 1.7|150|140|p
    shallot|72 2.5 17 0.1 3.2|160|30|p
    spring onion,scallion,green onion|32 1.8 7.3 0.2 2.6|100|15|p
    garlic,garlic clove,cesnek,cesneku,cesnekem|149 6.4 33 0.5 2.1|136|4|p
    ginger,ginger root,zazvor,zazvoru|80 1.8 18 0.8 2|96|15|p
    leek,porek,porku|61 1.5 14 0.3 1.8|90|150|p
    carrot,mrkev,mrkve,mrkvi|41 0.9 9.6 0.2 2.8|125|65|p
    celery,celery stalk,celer,celeru|16 0.7 3 0.2 1.6|100|45|p
    potato,baby potato,new potato,russet potato,brambor,brambory,brambora,brambornych|77 2 17 0.1 2.2|150|180|p
    sweet potato,yam|86 1.6 20 0.1 3|133|150|p
    tomato,plum tomato,roma tomato,rajce,rajcata,rajcat|18 0.9 3.9 0.2 1.2|180|120|p
    cherry tomato,grape tomato|18 0.9 3.9 0.2 1.2|150|15|p
    canned tomato,chopped tomato,diced tomato,crushed tomato,tinned tomato,passata,tomato sauce,marinara sauce,krajena rajcata,krajenych rajcat,loupana rajcata|28 1.4 5.5 0.3 1.5|240|400|c
    tomato paste,tomato puree,rajcatovy protlak,rajcatoveho protlaku,protlak,protlaku|82 4.3 19 0.5 4.1|262|0|c
    sun dried tomato|213 5 23 14 6|110|8|c
    bell pepper,pepper red,red pepper,green pepper,yellow pepper,capsicum,paprika cervena,cervena paprika,zelena paprika,zluta paprika|28 1 6 0.3 2|150|130|p
    jalapeno,green chili,red chili,chili,chile,chilli,green chilli,red chilli,fresh chilli|35 1.8 8 0.3 2.5|90|15|p
    cucumber,okurka,okurky|15 0.7 3.6 0.1 0.5|120|250|p
    zucchini,courgette,cuketa,cukety,cuketu|17 1.2 3.1 0.3 1|125|200|p
    eggplant,aubergine,lilek,lilku|25 1 6 0.2 3|82|400|p
    broccoli,broccoli floret,brokolice,brokolici|34 2.8 7 0.4 2.6|90|350|p
    cauliflower,cauliflower floret,kvetak,kvetaku|25 1.9 5 0.3 2|107|600|p
    cabbage,red cabbage,white cabbage,napa cabbage,zeli|25 1.3 6 0.1 2.5|90|900|p
    brussels sprout|43 3.4 9 0.3 3.8|88|19|p
    spinach,baby spinach,spenat,spenatu|23 2.9 3.6 0.4 2.2|30|0|p
    kale|49 4.3 9 0.9 3.6|67|0|p
    lettuce,romaine,salad leaf,mixed green,salad green,rocket,arugula,watercress|17 1.3 3 0.3 1.6|40|300|p
    bok choy,pak choi|13 1.5 2.2 0.2 1|70|150|p
    mushroom,button mushroom,cremini,portobello,shiitake,zampion,zampiony,zampionu,houby,hub|22 3.1 3.3 0.3 1|80|18|p
    asparagus|20 2.2 3.9 0.1 2.1|134|16|p
    green bean,runner bean,french bean|31 1.8 7 0.2 2.7|110|6|p
    pea,green pea,frozen pea,hrasek,hrasku|81 5.4 14 0.4 5.1|145|0|f
    corn,sweetcorn,corn kernel,kukurice|86 3.3 19 1.4 2|165|100|f
    edamame|121 12 9 5 5|155|0|f
    pumpkin,butternut squash,butternut,acorn squash,squash,dyne,dyni|40 1 10 0.1 2|140|900|p
    pumpkin puree|34 1.1 8 0.3 2.9|245|0|c
    beet,beetroot|43 1.6 10 0.2 2.8|136|100|p
    radish|16 0.7 3.4 0.1 1.6|116|9|p
    fennel,fennel bulb|31 1.2 7 0.2 3.1|87|230|p
    avocado|160 2 8.5 15 6.7|150|150|p
    lemon,citron,citronu,citrony|29 1.1 9 0.3 2.8|212|65|p
    lime|30 0.7 11 0.2 2.8|200|50|p
    lemon juice,juice lemon,juice of lemon,lime juice,juice lime,juice of lime,citronova stava,stava z citronu,citronove stavy|24 0.4 7.5 0.2 0.3|244|45|p~
    lemon zest,lime zest,orange zest,zest|47 1.5 16 0.3 10|96|6|p
    orange,pomeranc,pomerance|47 0.9 12 0.1 2.4|180|130|p
    orange juice|45 0.7 10 0.2 0.2|248|0|k~
    apple,jablko,jablka,jablek|52 0.3 14 0.2 2.4|110|180|p
    banana,ripe banana,banan,banany,bananu|89 1.1 23 0.3 2.6|225|118|p
    strawberry,jahody,jahod|32 0.7 7.7 0.3 2|150|12|p
    blueberry,boruvky,boruvek|57 0.7 14 0.3 2.4|148|0|p
    raspberry|52 1.2 12 0.7 6.5|123|0|p
    berry,mixed berry,frozen berry,blackberry|50 1 12 0.4 5|140|0|f
    mango|60 0.8 15 0.4 1.6|165|200|p
    pineapple|50 0.5 13 0.1 1.4|165|900|p
    peach,nectarine|39 0.9 10 0.3 1.5|155|150|p
    pear|57 0.4 15 0.1 3.1|140|178|p
    grape|69 0.7 18 0.2 0.9|150|5|p
    cherry|63 1 16 0.2 2.1|150|8|p
    pomegranate,pomegranate seed|83 1.7 19 1.2 4|174|280|p
    watermelon|30 0.6 7.6 0.2 0.4|152|0|p
    cranberry,dried cranberry|308 0.2 83 1 5.3|120|0|c
    raisin,sultana,currant,rozinky,rozinek|299 3.1 79 0.5 3.7|150|0|c
    date,medjool date|277 1.8 75 0.2 6.7|150|20|c
    basil,basil leaf,bazalka,bazalky|23 3.2 2.7 0.6 1.6|20|0.5|p
    cilantro,coriander leaf,fresh coriander|23 2.1 3.7 0.5 2.8|16|0|p
    parsley,parsley leaf,flat leaf parsley,petrzel,petrzele,petrzelka,petrzelky|36 3 6.3 0.8 3.3|40|0|p
    mint,mint leaf|44 3.3 8.4 0.7 6.8|25|0.1|p
    dill,kopr,kopru|43 3.5 7 1.1 2.1|9|0|p
    chive,pazitka,pazitky|30 3.3 4.4 0.7 2.5|48|0|p
    rosemary,thyme,sage,tarragon,herb,fresh thyme,fresh rosemary,thyme leaf|105 5 22 5 14|40|1|p
    lemongrass|99 1.8 25 0.5 0|67|15|p
    chicken breast,boneless skinless chicken breast,kureci prsa,kurecich prsou,kureci prso|120 22.5 0 2.6 0|140|200|m
    chicken thigh,boneless skinless chicken thigh,kureci stehna,kureci stehno,kurecich stehen|140 19.5 0 6.5 0|140|110|m
    chicken,whole chicken,chicken drumstick,chicken wing,chicken leg,kure,kurete|190 19 0 12.5 0|140|150|m
    cooked chicken,rotisserie chicken,shredded chicken|190 29 0 7.5 0|140|0|m
    ground chicken,minced chicken,chicken mince|143 17.5 0 8 0|225|0|m
    turkey,ground turkey,turkey mince,minced turkey|148 19.7 0 7.7 0|225|0|m
    ground beef,minced beef,beef mince,mince,mlete maso,mleteho masa,mlete hovezi|215 18.6 0 15 0|225|0|m
    beef,steak,sirloin,stewing beef,beef chuck,chuck roast,flank steak,brisket,short rib,hovezi,hovezi maso,hoveziho masa|200 20 0 13 0|150|250|m
    lamb,ground lamb,lamb mince,lamb shoulder,lamb chop|250 17.5 0 20 0|150|150|m
    pork,pork shoulder,pork belly,pork loin,pork chop,pork tenderloin,ground pork,pork mince,veprove,veprove maso,veproveho masa,veprova kyta,veprova plec,krkovice|210 19 0 14 0|150|180|m
    bacon,pancetta,streaky bacon,lardon,slanina,slaniny,anglicka|400 13 1.3 38 0|130|25|m
    ham,prosciutto,sunka,sunky|145 21 1.5 6 0|140|28|m
    sausage,italian sausage,chorizo,bratwurst,klobasa,klobasy,klobasu|320 14 3 28 0|140|85|m
    pepperoni,salami|490 20 2 45 0|140|2|m
    salmon,smoked salmon,losos,lososa|205 20 0 13 0|140|150|m
    tuna,canned tuna,tunak,tunaka|116 25.5 0 0.8 0|150|150|m
    cod,white fish,haddock,tilapia,halibut,sea bass,fish|85 18.5 0 0.9 0|140|150|m
    shrimp,prawn,king prawn,krevety,krevet|90 20 0.5 0.7 0|145|12|m
    mussel,clam|80 12 3.5 2 0|150|15|m
    anchovy,anchovy fillet|210 29 0 10 0|150|4|c
    tofu,firm tofu,extra firm tofu,silken tofu|120 13 2.8 7 1.5|250|400|p
    tempeh|192 20 7.6 11 5|166|200|p
    egg,large egg,whole egg,vejce,vajec,vajicko,vajicka|143 12.6 0.7 9.5 0|243|50|d
    egg yolk,yolk,zloutek,zloutky,zloutku|322 16 3.6 27 0|243|18|d
    egg white,bilek,bilky,bilku|52 11 0.7 0.2 0|243|33|d
    milk,whole milk,semi skimmed milk,2 milk,mleko,mleka|60 3.3 4.8 3.2 0|244|0|d~
    skim milk,skimmed milk|34 3.4 5 0.1 0|245|0|d~
    almond milk,oat milk,plant milk,soy milk|35 1 4 1.6 0.4|244|0|d~
    buttermilk,podmasli|42 3.3 4.9 1 0|245|0|d~
    heavy cream,double cream,whipping cream,heavy whipping cream,cream,thickened cream,smetana ke slehani,smetany ke slehani,slehacka,slehacky|340 2.8 2.7 36 0|238|0|d~
    single cream,light cream,half and half,cooking cream,smetana,smetany|160 3 4 15 0|242|0|d~
    sour cream,creme fraiche,zakysana smetana,zakysane smetany|200 2.5 4.5 20 0|230|0|d
    yogurt,plain yogurt,natural yogurt,yoghurt,jogurt,jogurtu,bily jogurt|61 3.5 4.7 3.3 0|245|0|d
    greek yogurt,greek yoghurt,skyr|80 9 4 3.5 0|245|0|d
    butter,unsalted butter,salted butter,melted butter,maslo,masla|717 0.9 0.1 81 0|227|0|d*
    ghee|880 0 0 99.5 0|208|0|c
    margarine|715 0.2 0.7 80 0|227|0|d
    cheddar,cheese,shredded cheese,grated cheese,monterey jack,gouda,gruyere,swiss cheese,syr,syra,syru,eidam,eidamu|400 24 2 33 0|113|28|d
    mozzarella,mozzarella cheese,mozzarelly|290 22 2.5 21 0|113|125|d
    parmesan,parmesan cheese,pecorino,parmigiano,parmigiano reggiano,parmazan,parmazanu|410 36 4 27 0|100|0|d
    feta,feta cheese,goat cheese|270 14 4 22 0|150|0|d
    cream cheese,mascarpone,tvaroh,tvarohu|340 6 5 33 0|232|0|d
    ricotta,ricotta cheese|170 11 3 13 0|246|0|d
    cottage cheese|98 11 3.4 4.3 0|225|0|d
    halloumi,paneer|320 21 2 25 0|150|225|d
    bread,white bread,sourdough,toast,baguette,ciabatta,brioche,chleb,chleba,rohlik,rohliky,houska|265 9 49 3.2 2.7|45|35|b
    wholemeal bread,whole wheat bread|247 13 41 3.4 7|45|35|b
    tortilla,flour tortilla,corn tortilla,wrap|300 8 50 7.5 3.5|0|45|b
    pita,pitta,naan,flatbread|275 9 55 2 2.5|0|80|b
    burger bun,bun,hot dog bun|270 9 49 4 2.3|0|55|b
    breadcrumb,bread crumb,panko,panko breadcrumb,strouhanka,strouhanky|390 13 72 5 4.5|80|0|c
    flour,all purpose flour,plain flour,self raising flour,bread flour,cake flour,self rising flour,mouka,mouky,hladka mouka,hladke mouky,polohruba mouka,polohrube mouky,hruba mouka,hrube mouky|364 10 76 1 2.7|125|0|s*
    whole wheat flour,wholemeal flour|340 13 72 2.5 10.7|120|0|s
    almond flour,ground almond,almond meal|590 21 21 51 11|96|0|s
    cornstarch,cornflour,corn starch,skrob,skrobu,solamyl,solamylu|381 0.3 91 0.1 0.9|128|0|s*
    cornmeal,polenta|370 8 79 1.8 4|150|0|c
    oat,rolled oat,porridge oat,quick oat,old fashioned oat,ovesne vlocky,ovesnych vlocek,vlocky|380 13 68 6.5 10|90|0|c
    sugar,granulated sugar,white sugar,caster sugar,superfine sugar,cukr,cukru,cukr krupice,krupicovy cukr|387 0 100 0 0|200|0|s*
    brown sugar,light brown sugar,dark brown sugar,muscovado sugar,coconut sugar|380 0.1 98 0 0|213|0|s
    powdered sugar,icing sugar,confectioners sugar,confectioner sugar,mouckovy cukr,mouckoveho cukru,cukr moucka|389 0 100 0 0|120|0|s
    honey,med,medu|304 0.3 82 0 0.2|340|0|c
    maple syrup,agave,golden syrup,corn syrup,molasses,treacle,agave syrup|270 0 68 0.1 0|320|0|c
    vanilla extract,vanilla,vanilla essence,vanilla bean paste,vanilkovy cukr,vanilkoveho cukru,vanilla sugar|288 0 13 0 0|208|4|s*
    baking powder,prasek do peciva,prasku do peciva,kyprici prasek,kypriciho prasku|53 0 28 0 0|220|0|s*
    baking soda,bicarbonate of soda,bicarbonate soda,bicarb,jedla soda,jedle sody|0 0 0 0 0|220|0|s*
    yeast,instant yeast,dry yeast,active dry yeast,dried yeast,drozdi|325 40 41 7.6 27|150|7|s
    cocoa powder,cocoa,cacao powder,unsweetened cocoa powder,kakao,kakaa|228 20 58 14 33|85|0|s
    chocolate,dark chocolate,semisweet chocolate,bittersweet chocolate,cokolada,cokolady,horka cokolada|560 6.5 50 38 9|170|0|s
    chocolate chip,milk chocolate,white chocolate|510 5 62 28 4|170|0|s
    gelatin,gelatine|335 86 0 0 0|150|7|s
    salt,sea salt,kosher salt,table salt,flaky salt,fine salt,salt pepper,sul,soli|0 0 0 0 0|290|0|s*
    black pepper,pepper,ground pepper,ground black pepper,peppercorn,white pepper,pepr,pepre,cerny pepr|250 10 64 3.3 25|110|0|s*
    paprika,smoked paprika,chili powder,chilli powder,cayenne,cayenne pepper,chili flake,chilli flake,red pepper flake,sladka paprika,mleta paprika,mlete papriky|290 13 52 14 34|110|0|s
    cumin,ground cumin,cumin seed,kmin,kminu,rimsky kmin|375 18 44 22 10.5|100|0|s
    turmeric,garam masala,curry powder,ground coriander,coriander seed,ground turmeric,cardamom,allspice,five spice,taco seasoning,cajun seasoning,italian seasoning,zaatar,turmeric powder,tumeric,clove,star anise,saffron,mace,caraway,caraway seed,mustard seed,fennel seed,cream of tartar,seasoning,mixed spices|325 13 58 13 33|100|0|s
    cinnamon,ground cinnamon,nutmeg,ground ginger,ground clove,ground nutmeg,cinnamon stick,pumpkin pie spice,mixed spice,skorice|260 4 75 3 45|110|3|s
    oregano,dried oregano,dried basil,dried thyme,dried rosemary,mixed herb,bay leaf,dried parsley,dried dill,herbes de provence,majoranka,majoranky,tymian,tymianu,bobkovy list|265 9 65 5 40|50|0.3|s
    garlic powder,onion powder,garlic granule|335 16 74 0.9 11|140|0|s
    sesame seed,poppy seed|573 18 23 50 12|144|0|s
    chia seed,flaxseed,flax seed|500 18 38 33 31|165|0|c
    olive oil,extra virgin olive oil,olivovy olej,olivoveho oleje|884 0 0 100 0|216|0|c~*
    oil,vegetable oil,canola oil,sunflower oil,neutral oil,avocado oil,rapeseed oil,peanut oil,olej,oleje,oleji|884 0 0 100 0|218|0|c~*
    sesame oil,toasted sesame oil|884 0 0 100 0|218|0|c~
    coconut oil|862 0 0 100 0|218|0|c
    cooking spray,oil spray,olive oil spray|790 0 20 79 0|0|0|c*
    vinegar,white vinegar,apple cider vinegar,rice vinegar,red wine vinegar,white wine vinegar,cider vinegar,ocet,octa,octu|20 0 0.6 0 0|239|0|c~
    balsamic vinegar,balsamic glaze|88 0.5 17 0 0|255|0|c~
    soy sauce,tamari,light soy sauce,dark soy sauce,coconut amino,sojova omacka,sojove omacky|55 8 5 0.1 0.8|255|0|c~
    fish sauce,oyster sauce,worcestershire sauce,hoisin,hoisin sauce,worcestershire|80 3 16 0.5 0.3|280|0|c~
    sriracha,hot sauce,tabasco,chili sauce,sweet chili sauce|90 1.5 19 1 2|250|0|c~
    gochujang,miso,miso paste,harissa,curry paste,red curry paste,green curry paste|190 8 30 5 5|275|0|c
    ketchup,tomato ketchup,bbq sauce,barbecue sauce,kecup,kecupu|110 1.2 27 0.2 0.3|270|0|c
    mustard,dijon mustard,wholegrain mustard,yellow mustard,horcice,horcici|70 4 6 4 3.5|250|0|c
    mayonnaise,mayo,majoneza,majonezy|680 1 1 75 0|220|0|c
    pesto,basil pesto|450 5 6 45 2|240|0|c
    tahini|595 17 21 54 9|240|0|c
    peanut butter,almond butter,nut butter|590 24 21 50 6|256|0|c
    hummus|170 8 14 10 6|246|0|c
    jam,strawberry jam,marmalade|250 0.4 65 0.1 1|320|0|c
    chicken stock,chicken broth,stock,broth,vegetable stock,vegetable broth,beef stock,beef broth,bone broth,vyvar,vyvaru,kureci vyvar,zeleninovy vyvar|6 0.6 0.5 0.2 0|240|0|c~
    stock cube,bouillon cube,bouillon,bouillon powder|240 15 20 12 0|200|10|c
    coconut milk,coconut cream,kokosove mleko,kokosoveho mleka|200 2 3.5 21 0|240|400|c~
    water,boiling water,warm water,cold water,ice,ice water,hot water,ice cube,voda,vody,vodu|0 0 0 0 0|237|0|o~*
    white wine,red wine,wine,sherry,mirin,rice wine,shaoxing wine,sake|85 0.1 3 0 0|236|0|k~
    beer|43 0.5 3.6 0 0|240|330|k~
    coffee,espresso,instant coffee|2 0.1 0 0 0|237|0|k~
    rice,white rice,basmati rice,jasmine rice,long grain rice,arborio rice,risotto rice,sushi rice,ryze,ryzi|360 7 79 0.6 1.3|185|0|c
    brown rice|365 7.5 76 2.8 3.5|185|0|c
    cooked rice|130 2.7 28 0.3 0.4|160|0|c
    quinoa|368 14 64 6 7|170|0|c
    couscous,bulgur,bulgur wheat,farro,barley,pearl barley|365 13 76 1 8|175|0|c
    pasta,spaghetti,penne,fettuccine,linguine,macaroni,rigatoni,fusilli,tagliatelle,orzo,lasagna sheet,lasagne sheet,elbow macaroni,bucatini,lasagna noodle,lasagne,testoviny,testovin,spagety,spaget|371 13 75 1.5 3.2|100|18|c
    noodle,rice noodle,egg noodle,ramen,udon,soba,ramen noodle,nudle,nudli|360 9 76 2 2.5|100|80|c
    gnocchi|150 4 32 0.5 2|150|0|c
    chickpea,garbanzo bean,garbanzo,cizrna,cizrny|139 7 22 2.5 6.5|164|0|c
    black bean,kidney bean,white bean,cannellini bean,pinto bean,navy bean,butter bean,baked bean,refried bean,bean,fazole,fazoli|115 7.5 20 0.5 7|172|0|c
    lentil,red lentil,green lentil,brown lentil,cocka,cocky,cervena cocka,cervene cocky|352 25 63 1 11|192|0|c
    olive,black olive,kalamata olive,green olive|130 0.9 5 13 3.3|135|4|c
    caper,pickle,gherkin,cornichon|20 1.5 4 0.5 2|135|30|c
    almond,flaked almond,sliced almond,slivered almond,mandle,mandli|579 21 22 50 12.5|143|1.2|c
    walnut,pecan,vlasske orechy,vlasskych orechu,orechy,orechu|670 13 14 66 7|115|3|c
    cashew,cashew nut|553 18 30 44 3.3|137|1.5|c
    peanut|567 26 16 49 8.5|146|1|c
    pine nut|673 14 13 68 3.7|135|0|c
    pistachio,hazelnut,nut,mixed nut|590 18 24 50 10|125|1|c
    shredded coconut,desiccated coconut,coconut flake,coconut|660 7 24 64 16|80|0|c
    condensed milk,sweetened condensed milk|321 8 54 8.7 0|306|397|c
    evaporated milk|134 7 10 7.6 0|252|354|c~
    puff pastry,pie crust,shortcrust pastry,filo pastry,phyllo,pastry,pizza dough,pie dough|450 6 42 29 1.6|0|320|f
    ice cream,vanilla ice cream|207 3.5 24 11 0.7|132|0|f
    protein powder,whey protein|390 78 8 6 1|100|30|c
    marshmallow,graham cracker,biscuit,cookie,digestive biscuit,cracker|430 5 72 14 2.5|85|14|c
    """
}
