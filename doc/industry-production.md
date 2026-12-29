# Industry production and stock

An industry linked to an interchange consumes and produces goods in the interchange's inventory. Deliver to any of its road or rail stops to supply the industry. The output is available at every stop in that interchange. The industry also exposes the same stock in the manual transfer dialog. An unconnected industry uses its own inventory.

Each interchange starts with a capacity of 60 units shared by all its stops and linked industries. Physical stops retain their positions and IDs for transfer reach and route actions. Click a rail platform or a road shelter to see the city above the station name, followed by stops, connected industries, connected home count, and live inventory. Passenger destinations use the interchange and show its city and station name. Click an industry to see its inventory location, recipe quantities, and current stock.

`IndustryProduction.run_cycle()` runs one batch on the existing five-second timer (some less often, see [Consumption](consumption.md)). Each batch checks all inputs and the space left after they are consumed. A successful batch consumes the inputs, adds the outputs, and signals the inventory once. When inputs are missing or a batch would exceed capacity, the stock stays as it was. A batch that drains stock can still run if older stock already exceeds capacity.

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


## Consumption

How shops sell to residents, how fast each industry uses its inputs, and when the player is paid is described in
[Consumption](consumption.md).

## Town wealth

A town's wealth is its money in DM and starts at zero. It gets half of the profit that shops make on its residents, and
taxes: 0.30 DM per resident and day, times the town's happiness. Other industries, such as power plants, don't add to it. See step 8 in [Prices](prices.md).

## Mine depletion

Player-built mines draw their selected resource from deposit cells with centres
within **100 m** of the site. Each cell covers **16 × 16 m** and starts with
**800 reserve units at 100% richness**, scaled by the geology at its centre.
A successful batch drains the same fraction of each cell's remaining reserve.
Mines that overlap share those cells for the same resource. Mines about 200 m
apart can work separate ground. Rebuilding reuses any worked-out cells.

On ground with **50% richness** a mine makes as much per day as the coal mine,
iron mine or quarry in `industries.json`, at the same pace of one batch per game
hour: 96 coal, 144 ore, or 60 stone or gravel. Few places are richer; output
follows the richness up and down (`MinePlacement.recipe_for()`). Tools speed
these mines up too, and draw the deposit down faster.

Tune **Depletion Factor** on the **Prospecting** node in the World Services scene.
It defaults to **1.0**, so each cargo unit uses one reserve unit. Doubling the
factor halves the amount a deposit can deliver. When the whole area is as rich
as the site, one coal mine has roughly **100 hours** of uninterrupted
production, an iron mine 70, a stone or gravel mine 160. Time spent waiting for storage to clear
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
passenger stock, fractional milk. The radial action suite checks shared
mining areas and production into a real road stop. The interchange suite
delivers lumber at a road stop, runs a linked sawmill, checks the output from
a rail stop, and opens the station dialog from both physical models. It also
verifies that a plant draws from shared stock.
