# Industry production and stock

An industry linked to an interchange consumes and produces goods in the interchange's inventory. Deliver to any of its road or rail stops to supply the industry. The output is available at every stop in that interchange. The industry also exposes the same stock in the manual transfer dialog. An unconnected industry uses its own inventory.

Each interchange starts with a capacity of 60 units shared by all its stops and linked industries. Physical stops retain their positions and IDs for transfer reach and route actions. Click a rail platform or a road shelter to see the city above the station name, followed by stops, connected industries, connected home count, and live inventory. Passenger destinations use the interchange and show its city and station name. Click an industry to see its inventory location, recipe quantities, and current stock.

`IndustryProduction.run_cycle()` runs one batch on the existing five-second timer. Each batch checks all inputs and the space left after they are consumed. A successful batch consumes the inputs, adds the outputs, and signals the inventory once. When inputs are missing or a batch would exceed capacity, the stock stays as it was. A batch that drains stock can still run if older stock already exceeds capacity.

Raw producers such as coal mines have no inputs. Consumers such as coal plants remove their inputs every successful cycle. Recipes can use fractional cargo quantities, while passenger quantities use whole numbers. Recipes only use unassigned passengers, which keeps passengers with a destination available for their trips.

`IndustryRecipeCatalog` loads both catalogs for the simulation and the map editor's missing-producer check.

## Industry definitions

- [`game/jsondata/industry_buildings.json`](../game/jsondata/industry_buildings.json) gives each building a stable `key`, a `display_name` for the build picker, and its full `scene_path`. Set `construction` to `null` until placement is configured. A configured building supplies its `cost` (use `0` for a free building), `preview_scene_path`, and `materials` as a list of goods and amounts. The scene's `Constructable` child supplies the `placement_collision_shape`. Its optional `visual_model` references the `BuildingMesh3D` child whose local transform the preview copies. The mine picker uses the catalog price and preview. Construction material quantities are stored for future construction gameplay.
- [`game/jsondata/industries.json`](../game/jsondata/industries.json) gives each industry its own `key`, `display_name`, `building_key`, `workers`, `requires`, and `produces`. Coal mines and iron mines, for example, share the same mineshaft building. Each recipe quantity has a `good` and an `amount`, such as `{"good": "milk", "amount": 1.5}`. An input may add a `boost`, such as `{"good": "fertilizer", "amount": 1, "boost": 0.5}`. That makes it optional: the industry runs without it, and a batch that finds it in stock uses it and makes 50 % more of every output. Several boosts in stock add up. A mine with a boost also draws its deposit down faster. If the boosted batch would not fit the industry's storage, it runs without the boost and leaves the boost good in stock. Boosts are allowed only on inputs of industries that produce something, and they never cause a missing-producer warning.
- [`game/jsondata/goods.json`](../game/jsondata/goods.json) lists every good with its `key` and `category` (`PASSENGER`, `MAIL`, `FREIGHT`, `LIQUID` or `AGGREGATE`), for example `{"key": "milk", "category": "LIQUID"}`. `GoodsTypesLoader` rejects the whole file on a malformed row, an unknown category or a duplicate key. Recipe goods must appear here. Keys are lowercase words with underscores, because they also name the icon files in `assets/icons/goods/generated/<size>/<key>.png`. Livestock counts as `FREIGHT` until cattle wagons give it its own category.

Map placeholders still use the industry key. Their optional name takes precedence over the recipe's display name.

### Agricultural estates

The Estate recipe uses the optional `random_output` definition. Candidate outputs
use their `produces` amounts as relative weights, and `chances` gives each
candidate its independent selection probability. A site with no successful
rolls selects one candidate. A site-specific seed from the map, industry key
and horizontal position makes the mix and quantities reproducible across map
starts. The resolved recipe lives on the industry instance and is used by
production, the industry dialog and transport routing.

Estates produce a combined 0.04–0.10 cargo units per five-second batch,
or about 170–430 cargo units in 30 game days at the default clock pace.
Farm and Ranch recipes have also been reduced to early agricultural rates.
Future upgrades can increase the capacity and specialize production while
retaining the original estate and farm buildings. Seasonal production and
farm/ranch modernization are future features.


## Shops

Small stores, big stores and restaurants carry a `shop` definition in `industries.json`, such as
`{"kind": "STORE", "radius": 500}`. The kind is `STORE` or `RESTAURANT` (`EnumShopKind`), the radius is in world
metres: 500 for small stores and restaurants, 1000 for big stores. Only industries that produce nothing can be shops.

Every house uses the nearest store and the nearest restaurant whose radius reaches it (`ShopFinder`). Towns don't
matter: one shop can serve both Altstadt and Neustadt in Wernigerode. Clicking a house shows its two shops. So far this
is only information; shops still use up their recipe at a fixed speed.

## Town wealth

An industry remembers the nearest placed town when it spawns, using horizontal distance to the town center. Town wealth starts at zero. Each successful batch with inputs and no outputs adds **0.1 wealth per consumed unit** to that town, whether the goods come from the industry's own inventory or a connected interchange. Power plants, malls, shops, and restaurants currently qualify. Town wealth is available as a session value for future town growth.

## Mine depletion

Player-built mines draw their selected resource from deposit cells with centres
within **100 m** of the site. Each cell covers **16 × 16 m** and starts with
**800 reserve units at 100% richness**, scaled by the geology at its centre.
A successful batch drains the same fraction of each cell's remaining reserve.
Mines that overlap share those cells for the same resource. Mines about 200 m
apart can work separate ground. Rebuilding reuses any worked-out cells.

Tune **Depletion Factor** on the **Prospecting** node in the World Services scene.
It defaults to **1.0**, so each cargo unit uses one reserve unit. Doubling the
factor halves the amount a deposit can deliver. At full richness across the
whole area, one mine has roughly **34 hours** of uninterrupted production at
the current five-second batch cadence. Time spent waiting for storage to clear
doesn't use reserves. The final batch ships whatever is left, and the industry
dialog shows remaining reserves or **Deposit worked out**.

The session holds reserves in memory by cell coordinate and resource key.
Mineral PNGs and survey readings still describe initial geology. When save/load
is added, the cell balances must include exhausted cells, and loaded mines must
reattach to those shared records. Authored industries keep their catalog recipes.

A future **Deepen Mine** upgrade can extend a deposit's productive life for
money. Repeated upgrades should increase the cost and modify the existing
deposit records so all mines using those cells see the added reserves.

Run the focused headless checks from the project root.

```sh
godot --headless --path . --script res://tests/industry_production_test.gd -- --no-mcp
godot --headless --path . res://tests/interchanges_test.tscn -- --no-mcp
```

The production suite checks inputs, capacity, notifications, mine depletion,
passenger stock, fractional milk, and which batches earn town wealth. The radial action suite checks shared
mining areas and production into a real road stop. The interchange suite
delivers lumber at a road stop, runs a linked sawmill, checks the output from
a rail stop, and opens the station dialog from both physical models. It also
verifies that a plant drawing from shared stock credits its closest town.
