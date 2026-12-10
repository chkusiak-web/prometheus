"""Pick ~1,500 everyday staples from the USDA catalog files for the app's built-in food list.

Usage: python3 scripts/build_food_staples.py public/foods.json path/to/catalog/survey.json ios/Prometheus/FoodStaples.json

Survey (FNDDS) foods are what people say they ate, so they lead; SR Legacy adds plain raw and cooked
basics. Restaurant and brand rows, baby foods and long, very specific names are left to online search.
"""
import json
import re
import sys

SKIP = re.compile(r"\b(baby|babyfood|infant|toddler|formula|nfs\b.*\bnfs|school lunch|"
                  r"^fast foods|from school|frozen meal|lean cuisine|weight watchers|"
                  r"meal replacement|lunchable|carbonated|in syrup|canned, heavy)\b", re.I)
BRAND = re.compile(r"^[A-Z0-9'&.\- ]{3,}(,|\s·)")
PLAIN = re.compile(r"\b(raw|cooked|boiled|baked|roasted|grilled|broiled|steamed|dry|plain|whole|fresh)\b", re.I)
COMMON = re.compile(r"\b(milk|egg|bread|rice|pasta|chicken|beef|pork|turkey|fish|salmon|tuna|shrimp|cheese|yogurt|"
                    r"butter|oil|apple|banana|orange|berr|grape|potato|tomato|lettuce|spinach|broccoli|carrot|onion|"
                    r"bean|lentil|oat|cereal|nut|almond|peanut|avocado|coffee|tea|juice|sandwich|pizza|burger|taco|"
                    r"burrito|salad|soup|cookie|cake|chocolate|ice cream|tortilla|bagel|muffin|pancake|waffle|bacon|"
                    r"sausage|ham|hot dog|fries|chips|popcorn|cracker|hummus|tofu|quinoa|corn|pepper|cucumber|"
                    r"mushroom|squash|pear|peach|mango|pineapple|melon|cherr|lemon|lime|kiwi|honey|jam|syrup|sugar|"
                    r"cream|sauce|dressing|mayonnaise|ketchup|mustard|wine|beer|soda|water|smoothie|protein)", re.I)


NICHE = re.compile(r"\b(alaska native|navajo|hopi|apache|shoshone|puerto rican|glutinous|NS as to|as ingredient|"
                   r"margarine|animal fat|meat drippings|dehydrated|powder|unenriched|without salt|stabilized)\b", re.I)


def score(name, survey):
    parts = [p.strip() for p in name.split(",")]
    s = len(name) / 12 + 1.5 * (len(parts) - 1)
    if NICHE.search(name):
        s += 5
    if survey:
        s -= 4
    if COMMON.search(name):
        s -= 6
    if PLAIN.search(name):
        s -= 2
    if re.search(r"\bNFS\b", name):
        s -= 1
    # The everyday way to eat it: plain cooked grains and beans, lean meat, skin off.
    if re.search(r"(no added fat|skin not eaten|lean only eaten|without sauce|plain|, raw|boiled or poached)$", name, re.I):
        s -= 5
    return s


def main(legacy_path, survey_path, out_path, limit=1500):
    legacy = json.load(open(legacy_path))
    survey = json.load(open(survey_path))
    rows, seen = [], set()
    for source, items in (("survey", survey), ("legacy", legacy)):
        for row in items:
            name = row[0]
            if SKIP.search(name) or BRAND.match(name) or len(name) > 70 or row[1] <= 0 and row[2:5] == [0, 0, 0]:
                continue
            key = re.sub(r"[^a-z0-9]+", " ", name.lower()).strip()
            if key in seen:
                continue
            seen.add(key)
            rows.append((score(name, source == "survey"), row))
    rows.sort(key=lambda pair: pair[0])
    picked = [row for _, row in rows[:limit]]
    picked.sort(key=lambda row: row[0].lower())
    with open(out_path, "w") as out:
        out.write("[\n" + ",\n".join(json.dumps(row, separators=(",", ":")) for row in picked) + "\n]\n")
    print(f"{len(picked)} staples from {len(survey)} survey + {len(legacy)} legacy foods")


if __name__ == "__main__":
    main(*sys.argv[1:4])
