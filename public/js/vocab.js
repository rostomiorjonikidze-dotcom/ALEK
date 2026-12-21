// უცხოური ენების ლექსიკა (ქართული — ინგლისური — ფრანგული — გერმანული), თემების მიხედვით
// [ka, en, fr, de, pic]
export const THEMES = {
  greetings: { name: "მისალმება", words: [
    ["გამარჯობა", "hello", "bonjour", "Hallo", "👋"], ["ნახვამდის", "goodbye", "au revoir", "Tschüss", "🙋"],
    ["თუ შეიძლება", "please", "s'il vous plaît", "bitte", "🙏"], ["მადლობა", "thank you", "merci", "danke", "💐"],
    ["დიახ", "yes", "oui", "ja", "👍"], ["არა", "no", "non", "nein", "👎"],
    ["დილა მშვიდობისა", "good morning", "bonjour", "Guten Morgen", "🌅"], ["ღამე მშვიდობისა", "good night", "bonne nuit", "Gute Nacht", "🌙"] ] },
  colors: { name: "ფერები", words: [
    ["წითელი", "red", "rouge", "rot", "🔴"], ["ლურჯი", "blue", "bleu", "blau", "🔵"], ["მწვანე", "green", "vert", "grün", "🟢"],
    ["ყვითელი", "yellow", "jaune", "gelb", "🟡"], ["შავი", "black", "noir", "schwarz", "⚫"], ["თეთრი", "white", "blanc", "weiß", "⚪"],
    ["ნარინჯისფერი", "orange", "orange", "orange", "🟠"], ["ვარდისფერი", "pink", "rose", "rosa", "🌸"] ] },
  numbers: { name: "რიცხვები 1–10", words: [
    ["ერთი", "one", "un", "eins", "1️⃣"], ["ორი", "two", "deux", "zwei", "2️⃣"], ["სამი", "three", "trois", "drei", "3️⃣"],
    ["ოთხი", "four", "quatre", "vier", "4️⃣"], ["ხუთი", "five", "cinq", "fünf", "5️⃣"], ["ექვსი", "six", "six", "sechs", "6️⃣"],
    ["შვიდი", "seven", "sept", "sieben", "7️⃣"], ["რვა", "eight", "huit", "acht", "8️⃣"], ["ცხრა", "nine", "neuf", "neun", "9️⃣"], ["ათი", "ten", "dix", "zehn", "🔟"] ] },
  animals: { name: "ცხოველები", words: [
    ["კატა", "cat", "le chat", "die Katze", "🐱"], ["ძაღლი", "dog", "le chien", "der Hund", "🐶"], ["ჩიტი", "bird", "l'oiseau", "der Vogel", "🐦"],
    ["თევზი", "fish", "le poisson", "der Fisch", "🐟"], ["ცხენი", "horse", "le cheval", "das Pferd", "🐴"], ["ძროხა", "cow", "la vache", "die Kuh", "🐮"],
    ["კურდღელი", "rabbit", "le lapin", "das Kaninchen", "🐰"], ["დათვი", "bear", "l'ours", "der Bär", "🐻"] ] },
  family: { name: "ოჯახი", words: [
    ["დედა", "mother", "la mère", "die Mutter", "👩"], ["მამა", "father", "le père", "der Vater", "👨"], ["და", "sister", "la sœur", "die Schwester", "👧"],
    ["ძმა", "brother", "le frère", "der Bruder", "👦"], ["ბებია", "grandmother", "la grand-mère", "die Großmutter", "👵"], ["ბაბუა", "grandfather", "le grand-père", "der Großvater", "👴"],
    ["ჩვილი", "baby", "le bébé", "das Baby", "👶"], ["ოჯახი", "family", "la famille", "die Familie", "👪"] ] },
  food: { name: "საკვები", words: [
    ["ვაშლი", "apple", "la pomme", "der Apfel", "🍎"], ["პური", "bread", "le pain", "das Brot", "🍞"], ["რძე", "milk", "le lait", "die Milch", "🥛"],
    ["წყალი", "water", "l'eau", "das Wasser", "💧"], ["ყველი", "cheese", "le fromage", "der Käse", "🧀"], ["კვერცხი", "egg", "l'œuf", "das Ei", "🥚"],
    ["ბანანი", "banana", "la banane", "die Banane", "🍌"], ["ნამცხვარი", "cake", "le gâteau", "der Kuchen", "🍰"] ] },
  body: { name: "სხეული", words: [
    ["თავი", "head", "la tête", "der Kopf", "🙂"], ["თვალი", "eye", "l'œil", "das Auge", "👁️"], ["ყური", "ear", "l'oreille", "das Ohr", "👂"],
    ["ცხვირი", "nose", "le nez", "die Nase", "👃"], ["პირი", "mouth", "la bouche", "der Mund", "👄"], ["ხელი", "hand", "la main", "die Hand", "✋"],
    ["ფეხი", "foot", "le pied", "der Fuß", "🦶"], ["თმა", "hair", "les cheveux", "die Haare", "💇"] ] },
  school: { name: "სკოლა", words: [
    ["წიგნი", "book", "le livre", "das Buch", "📖"], ["კალამი", "pen", "le stylo", "der Stift", "🖊️"], ["ფანქარი", "pencil", "le crayon", "der Bleistift", "✏️"],
    ["ჩანთა", "bag", "le sac", "die Tasche", "🎒"], ["მასწავლებელი", "teacher", "le professeur", "der Lehrer", "🧑‍🏫"], ["სკოლა", "school", "l'école", "die Schule", "🏫"],
    ["სახაზავი", "ruler", "la règle", "das Lineal", "📏"], ["რვეული", "notebook", "le cahier", "das Heft", "📓"] ] },
  days: { name: "კვირის დღეები", words: [
    ["ორშაბათი", "Monday", "lundi", "Montag", "1"], ["სამშაბათი", "Tuesday", "mardi", "Dienstag", "2"], ["ოთხშაბათი", "Wednesday", "mercredi", "Mittwoch", "3"],
    ["ხუთშაბათი", "Thursday", "jeudi", "Donnerstag", "4"], ["პარასკევი", "Friday", "vendredi", "Freitag", "5"], ["შაბათი", "Saturday", "samedi", "Samstag", "6"], ["კვირა", "Sunday", "dimanche", "Sonntag", "7"] ] },
  weather: { name: "ამინდი და წელიწადის დროები", words: [
    ["მზე", "sun", "le soleil", "die Sonne", "☀️"], ["წვიმა", "rain", "la pluie", "der Regen", "🌧️"], ["თოვლი", "snow", "la neige", "der Schnee", "❄️"],
    ["ქარი", "wind", "le vent", "der Wind", "🌬️"], ["ზამთარი", "winter", "l'hiver", "der Winter", "⛄"], ["გაზაფხული", "spring", "le printemps", "der Frühling", "🌷"],
    ["ზაფხული", "summer", "l'été", "der Sommer", "🏖️"], ["შემოდგომა", "autumn", "l'automne", "der Herbst", "🍂"] ] },
  clothes: { name: "ტანსაცმელი", words: [
    ["პერანგი", "shirt", "la chemise", "das Hemd", "👔"], ["კაბა", "dress", "la robe", "das Kleid", "👗"], ["ფეხსაცმელი", "shoes", "les chaussures", "die Schuhe", "👟"],
    ["ქუდი", "hat", "le chapeau", "der Hut", "🎩"], ["პალტო", "coat", "le manteau", "der Mantel", "🧥"], ["წინდები", "socks", "les chaussettes", "die Socken", "🧦"],
    ["მაისური", "T-shirt", "le t-shirt", "das T-Shirt", "👕"], ["შარვალი", "trousers", "le pantalon", "die Hose", "👖"] ] },
  actions: { name: "მოქმედებები", words: [
    ["სირბილი", "to run", "courir", "laufen", "🏃"], ["ხტომა", "to jump", "sauter", "springen", "🤸"], ["კითხვა", "to read", "lire", "lesen", "📚"],
    ["წერა", "to write", "écrire", "schreiben", "✍️"], ["სიმღერა", "to sing", "chanter", "singen", "🎤"], ["ცურვა", "to swim", "nager", "schwimmen", "🏊"],
    ["ჭამა", "to eat", "manger", "essen", "🍽️"], ["ძილი", "to sleep", "dormir", "schlafen", "😴"] ] },
  home: { name: "სახლი", words: [
    ["სახლი", "house", "la maison", "das Haus", "🏠"], ["კარი", "door", "la porte", "die Tür", "🚪"], ["ფანჯარა", "window", "la fenêtre", "das Fenster", "🪟"],
    ["მაგიდა", "table", "la table", "der Tisch", "🍽️"], ["სკამი", "chair", "la chaise", "der Stuhl", "🪑"], ["საწოლი", "bed", "le lit", "das Bett", "🛏️"],
    ["სამზარეულო", "kitchen", "la cuisine", "die Küche", "🍳"], ["ბაღი", "garden", "le jardin", "der Garten", "🌳"] ] },
  phrases: { name: "პირველი წინადადებები", words: [
    ["რა გქვია?", "What is your name?", "Comment tu t'appelles ?", "Wie heißt du?", "❓"], ["მე მქვია ნინო.", "My name is Nino.", "Je m'appelle Nino.", "Ich heiße Nino.", "🙋‍♀️"],
    ["რამდენი წლის ხარ?", "How old are you?", "Quel âge as-tu ?", "Wie alt bist du?", "🎂"], ["მე რვა წლის ვარ.", "I am eight years old.", "J'ai huit ans.", "Ich bin acht Jahre alt.", "8️⃣"],
    ["სად ცხოვრობ?", "Where do you live?", "Où habites-tu ?", "Wo wohnst du?", "🗺️"], ["მე თბილისში ვცხოვრობ.", "I live in Tbilisi.", "J'habite à Tbilissi.", "Ich wohne in Tiflis.", "🏙️"],
    ["ეს რა არის?", "What is this?", "Qu'est-ce que c'est ?", "Was ist das?", "🤔"], ["ეს წიგნია.", "This is a book.", "C'est un livre.", "Das ist ein Buch.", "📖"] ] },
  likes: { name: "მიყვარს და მაქვს", words: [
    ["მე მიყვარს ვაშლი.", "I like apples.", "J'aime les pommes.", "Ich mag Äpfel.", "🍎"], ["მე მყავს კატა.", "I have a cat.", "J'ai un chat.", "Ich habe eine Katze.", "🐱"],
    ["მე მყავს ძმა.", "I have a brother.", "J'ai un frère.", "Ich habe einen Bruder.", "👦"], ["მე არ მიყვარს წვიმა.", "I don't like rain.", "Je n'aime pas la pluie.", "Ich mag keinen Regen.", "🌧️"],
    ["ჩემი საყვარელი ფერი ლურჯია.", "My favourite colour is blue.", "Ma couleur préférée est le bleu.", "Meine Lieblingsfarbe ist Blau.", "🔵"], ["მე შემიძლია ცურვა.", "I can swim.", "Je sais nager.", "Ich kann schwimmen.", "🏊"],
    ["დღეს მზიანი ამინდია.", "It is sunny today.", "Il fait beau aujourd'hui.", "Heute ist es sonnig.", "☀️"], ["მე სკოლაში დავდივარ.", "I go to school.", "Je vais à l'école.", "Ich gehe zur Schule.", "🏫"] ] },
};

export const LANG_NAMES = { en: { name: "ინგლისური", adv: "ინგლისურად", idx: 1 }, fr: { name: "ფრანგული", adv: "ფრანგულად", idx: 2 }, de: { name: "გერმანული", adv: "გერმანულად", idx: 3 } };
