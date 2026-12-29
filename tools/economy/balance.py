"""Shows whether the recipes make sense: what each industry uses and makes in a game day, and what that is worth.

    python3 tools/economy/balance.py
    python3 tools/economy/balance.py --industries /tmp/try.json     # try other numbers without touching the game

Only reads the game's JSON files and prints; it changes nothing and needs no Godot. All values are at base prices
(goods.json). In the game, prices move around those (doc/prices.md), and a factory often waits for goods or room, so
these are the numbers of a factory that never stops.
"""

import argparse
import json
from pathlib import Path
import random
import re

PROJECT = Path(__file__).resolve().parents[2]
DATA = PROJECT / "game" / "jsondata"
SCRIPTS = PROJECT / "game" / "gamescripts"
# Sites to average over for industries with a random output, such as the estate.
RANDOM_SITES = 20000


def read_json(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def read_number(path, pattern):
    """A number out of a Godot file, so that it is written down in only one place."""
    match = re.search(pattern, path.read_text(encoding="utf-8"), re.MULTILINE)
    if match is None:
        raise SystemExit(f"{path}: found nothing that matches {pattern}")
    return float(match[1])


def average_site(industry):
    """What a batch makes on average over many sites; follows IndustryType.recipe_for_site()."""
    rows = {row["good"]: row["amount"] for row in industry["produces"]}
    if "random_output" not in industry:
        return rows
    settings = industry["random_output"]
    rng = random.Random(1)  # the same numbers in every run
    sums = dict.fromkeys(rows, 0.0)
    for _ in range(RANDOM_SITES):
        chosen = [good for good in rows if rng.random() < settings["chances"][good]] or [rng.choice(list(rows))]
        weights = {good: rows[good] * rng.uniform(0.5, 1.5) for good in chosen}
        total = rng.uniform(settings["min_total"], settings["max_total"])
        for good, weight in weights.items():
            sums[good] += total * weight / sum(weights.values())
    return {good: amount / RANDOM_SITES for good, amount in sums.items()}


class Industry:
    def __init__(self, data, day_seconds, default_batch_seconds):
        batches = day_seconds / data.get("batch_seconds", default_batch_seconds)
        self.key = data["key"]
        self.workers = data["workers"]
        self.uses = {}
        self.boosts = []  # (good, units per day, gain)
        for row in data["requires"]:
            if row.get("boost"):
                self.boosts.append((row["good"], row["amount"] * batches, row["boost"]))
            else:
                self.uses[row["good"]] = self.uses.get(row["good"], 0.0) + row["amount"] * batches
        self.makes = {good: amount * batches for good, amount in average_site(data).items()}


def worth(amounts, prices):
    return sum(prices[good] * amount for good, amount in amounts.items())


def listed(amounts):
    return ", ".join(f"{amount:.0f} {good}" for good, amount in amounts.items()) or "-"


def print_industries(industries, prices):
    print("INDUSTRIES, per game day without boosts, in DM at base prices")
    print(f"{'':20}{'in':>8}{'out':>8}{'gain':>9}{'per worker':>12}   goods")
    for industry in industries:
        # Shops and other end consumers make nothing that has a price.
        if worth(industry.makes, prices) <= 0.0:
            continue
        spent, earned = worth(industry.uses, prices), worth(industry.makes, prices)
        gain = earned - spent
        note = "   <- LOSES VALUE" if gain < 0.0 else ""
        print(f"{industry.key:20}{spent:8.0f}{earned:8.0f}{gain:+9.0f}{gain / max(1, industry.workers):+12.0f}"
              f"   {listed(industry.uses)} -> {listed(industry.makes)}{note}")


def print_boosts(industries, prices):
    print("\nBOOSTS, per game day: what the optional goods cost and what they add")
    for industry in industries:
        for good, amount, gain in industry.boosts:
            cost, added = amount * prices[good], worth(industry.makes, prices) * gain
            note = "" if added > cost else "   <- COSTS MORE THAN IT ADDS"
            print(f"{industry.key:20}{amount:6.1f} {good:12} cost {cost:6.0f}   +{gain:4.0%} adds {added:6.0f}{note}")


def print_goods(industries, demand, prices):
    print("\nGOODS, units per game day: one site of each maker, and how many such sites one user needs")
    for good, price in prices.items():
        if price <= 0.0:
            continue
        makers = [(i.key, i.makes[good]) for i in industries if i.makes.get(good)]
        print(f"{good} ({price:.0f} DM): " + (", ".join(f"{key} {amount:.0f}" for key, amount in makers) or "MADE NOWHERE"))
        best = max((amount for _, amount in makers), default=0.0)
        for industry in industries:
            if industry.uses.get(good):
                sites = f"{industry.uses[good] / best:5.1f} sites" if best else ""
                print(f"    {industry.key:20}{industry.uses[good]:6.0f}   {sites}")
        for industry in industries:
            for boost, amount, _ in industry.boosts:
                if boost == good:
                    print(f"    {industry.key:20}{amount:6.1f}   as a boost")
        by_100 = sum(goods.get(good, 0.0) for goods in demand.values())
        if by_100 and best:
            print(f"    {'residents':20}{by_100:6.2f}   per 100; one site feeds {best / by_100 * 100:.0f}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--industries", default=DATA / "industries.json", help="another industries.json to try")
    parser.add_argument("--goods", default=DATA / "goods.json", help="another goods.json to try")
    arguments = parser.parse_args()

    day_seconds = 60.0 * read_number(PROJECT / "project.godot", r"^clock/real_minutes_per_day=([\d.]+)")
    default_batch_seconds = read_number(SCRIPTS / "resources/structures/industry/industry_type.gd",
                                        r"^const DEFAULT_BATCH_SECONDS: float = ([\d.]+)")
    prices = {good["key"]: float(good.get("price", 0.0)) for good in read_json(arguments.goods)}
    industries = [Industry(data, day_seconds, default_batch_seconds) for data in read_json(arguments.industries)]
    demand = read_json(DATA / "resident_demand.json")

    print_industries(industries, prices)
    print_boosts(industries, prices)
    print_goods(industries, demand, prices)


if __name__ == "__main__":
    main()
