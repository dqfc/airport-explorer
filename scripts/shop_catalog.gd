class_name ShopCatalog
## What each airport shop sells. Prices are in US dollars and converted to the
## airport's currency for display.

const C_BOX := Color(0.85, 0.82, 0.75)

## name -> Array of [item, price_usd, colour on the shelf]
const ITEMS := {
	"Duty Free": [["Eau de parfum 50 ml", 89.0, Color(0.85, 0.7, 0.85)], ["Single malt whisky 1 l", 64.0, Color(0.7, 0.45, 0.15)],
		["Box of chocolates", 18.0, Color(0.45, 0.25, 0.12)], ["Lipstick", 32.0, Color(0.75, 0.1, 0.2)], ["Face cream", 55.0, Color(0.95, 0.95, 0.97)],
		["Gin 1 l", 38.0, Color(0.7, 0.85, 0.9)], ["Sunglasses", 140.0, Color(0.1, 0.1, 0.1)], ["Cigars (box of 5)", 45.0, Color(0.55, 0.35, 0.2)]],
	"Coffee": [["Flat white", 4.8, Color(0.9, 0.85, 0.75)], ["Espresso", 3.2, Color(0.25, 0.15, 0.08)], ["Croissant", 3.9, Color(0.85, 0.6, 0.3)],
		["Blueberry muffin", 4.2, Color(0.45, 0.3, 0.45)], ["Bag of coffee beans", 14.0, Color(0.3, 0.2, 0.12)], ["Iced latte", 5.5, Color(0.85, 0.78, 0.65)]],
	"Books & News": [["Bestselling thriller", 16.0, Color(0.15, 0.15, 0.2)], ["Travel guide", 24.0, Color(0.95, 0.75, 0.1)], ["Newspaper", 3.0, Color(0.9, 0.9, 0.88)],
		["Glossy magazine", 8.0, Color(0.85, 0.2, 0.4)], ["Crossword book", 7.0, Color(0.2, 0.45, 0.75)], ["Children's picture book", 12.0, Color(0.3, 0.75, 0.4)],
		["Phrasebook", 11.0, Color(0.85, 0.35, 0.15)]],
	"Noodle Bar": [["Beef noodle soup", 14.0, Color(0.7, 0.45, 0.25)], ["Vegetable stir-fry noodles", 12.0, Color(0.55, 0.7, 0.3)], ["Gyoza (6 pcs)", 8.0, Color(0.95, 0.9, 0.8)],
		["Bottle of green tea", 3.5, Color(0.5, 0.75, 0.35)], ["Spring rolls", 6.5, Color(0.85, 0.65, 0.3)]],
	"Pharmacy": [["Travel pillow", 25.0, Color(0.3, 0.4, 0.7)], ["Sunscreen SPF 50", 15.0, Color(0.95, 0.85, 0.2)], ["Painkillers", 7.0, Color(0.95, 0.95, 0.95)],
		["Toothbrush and toothpaste", 6.0, Color(0.2, 0.6, 0.85)], ["Hand sanitiser", 4.0, Color(0.7, 0.9, 0.95)], ["Earplugs", 5.0, Color(1.0, 0.55, 0.1)],
		["Eye mask", 9.0, Color(0.15, 0.15, 0.25)], ["Compression socks", 19.0, Color(0.2, 0.2, 0.22)]],
	"Electronics": [["Noise-cancelling headphones", 299.0, Color(0.1, 0.1, 0.12)], ["Universal travel adapter", 29.0, Color(0.95, 0.95, 0.95)], ["Power bank", 45.0, Color(0.2, 0.2, 0.25)],
		["USB-C cable", 19.0, Color(0.9, 0.9, 0.9)], ["Wireless earbuds", 159.0, Color(0.95, 0.95, 0.97)], ["Bluetooth speaker", 79.0, Color(0.2, 0.35, 0.6)],
		["Instant camera", 99.0, Color(0.6, 0.8, 0.9)]],
	"Sweets": [["Bag of gummy bears", 4.5, Color(0.95, 0.3, 0.3)], ["Giant chocolate bar", 9.0, Color(0.4, 0.2, 0.1)], ["Lollipop", 2.0, Color(0.95, 0.5, 0.8)],
		["Tin of toffees", 12.0, Color(0.85, 0.15, 0.15)], ["Liquorice", 4.0, Color(0.1, 0.1, 0.1)], ["Mixed pick 'n' mix", 8.0, Color(0.6, 0.8, 0.3)]],
	"Fashion": [["Cotton T-shirt", 35.0, Color(0.9, 0.9, 0.92)], ["Silk scarf", 120.0, Color(0.75, 0.2, 0.35)], ["Baseball cap", 28.0, Color(0.15, 0.25, 0.5)],
		["Leather wallet", 85.0, Color(0.4, 0.22, 0.1)], ["Linen shirt", 79.0, Color(0.8, 0.75, 0.65)], ["Watch", 249.0, Color(0.7, 0.7, 0.72)], ["Trainers", 110.0, Color(0.95, 0.95, 0.95)]],
	"Currency Exchange": [],
	"Burger Grill": [["Cheeseburger", 13.0, Color(0.8, 0.5, 0.2)], ["Fries", 5.0, Color(0.95, 0.8, 0.3)], ["Milkshake", 6.5, Color(0.95, 0.75, 0.8)],
		["Veggie burger", 12.0, Color(0.5, 0.65, 0.3)], ["Soft drink", 3.5, Color(0.8, 0.1, 0.1)]],
	"Sushi": [["Salmon nigiri (6 pcs)", 14.0, Color(0.95, 0.55, 0.35)], ["California roll", 11.0, Color(0.9, 0.9, 0.85)], ["Miso soup", 4.5, Color(0.7, 0.55, 0.3)],
		["Bento box", 18.0, Color(0.2, 0.2, 0.2)], ["Edamame", 5.0, Color(0.45, 0.7, 0.3)]],
	"Souvenirs": [["Postcard", 2.0, Color(0.4, 0.7, 0.9)], ["Fridge magnet", 6.0, Color(0.95, 0.4, 0.2)], ["Keyring", 8.0, Color(0.85, 0.75, 0.2)],
		["Snow globe", 22.0, Color(0.8, 0.9, 1.0)], ["Mug", 15.0, Color(0.95, 0.95, 0.95)], ["Teddy bear pilot", 26.0, Color(0.6, 0.4, 0.2)], ["Model airliner", 45.0, Color(0.9, 0.92, 0.95)]],
	"Wine & Spirits": [["Bottle of red wine", 28.0, Color(0.4, 0.05, 0.1)], ["Champagne", 65.0, Color(0.2, 0.3, 0.2)], ["Vodka 1 l", 30.0, Color(0.85, 0.9, 0.95)],
		["Rum 1 l", 34.0, Color(0.6, 0.35, 0.1)], ["Craft beer six-pack", 18.0, Color(0.85, 0.6, 0.15)], ["White wine", 24.0, Color(0.9, 0.85, 0.55)]],
	"Bakery": [["Baguette", 3.5, Color(0.85, 0.6, 0.3)], ["Cinnamon roll", 4.5, Color(0.75, 0.5, 0.25)], ["Pain au chocolat", 3.8, Color(0.8, 0.55, 0.25)],
		["Sourdough loaf", 7.0, Color(0.75, 0.55, 0.35)], ["Cheese sandwich", 7.5, Color(0.95, 0.85, 0.5)], ["Fruit tart", 5.5, Color(0.9, 0.35, 0.35)]],
}

const RATES := {"USD": 1.0, "GBP": 0.79, "EUR": 0.92, "AED": 3.67, "SGD": 1.34, "JPY": 150.0, "AUD": 1.52}
const SYMBOLS := {"USD": "$", "GBP": "£", "EUR": "€", "AED": "AED ", "SGD": "S$", "JPY": "¥", "AUD": "A$"}


## Items for one shop, with souvenirs naming the airport's city.
static func items_for(shop: String, ap: Dictionary) -> Array:
	var out: Array = []
	for it in ITEMS.get(shop, []):
		var nm: String = it[0]
		if shop == "Souvenirs" and nm != "Teddy bear pilot" and nm != "Model airliner":
			nm = "%s %s" % [ap.get("city", ""), nm.to_lower()]
		out.append([nm, it[1], it[2]])
	return out


static func currency_code(ap: Dictionary) -> String:
	var c: String = ap.get("currency", "USD")
	var i := c.find("(")
	return c.substr(i + 1, 3) if i >= 0 else "USD"


static func local_price(usd: float, ap: Dictionary) -> float:
	var code := currency_code(ap)
	var v := usd * float(RATES.get(code, 1.0))
	if code == "JPY":
		return roundf(v / 10.0) * 10.0
	if v >= 5.0:
		return ceilf(v) - 0.01
	return snappedf(v, 0.1)


static func format(amount: float, ap: Dictionary) -> String:
	var code := currency_code(ap)
	var sym: String = SYMBOLS.get(code, code + " ")
	if code == "JPY":
		return "%s%d" % [sym, int(amount)]
	return "%s%.2f" % [sym, amount]
