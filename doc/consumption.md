# Consumption: who uses up which goods, and how fast

Every good ends somewhere: residents buy it in a shop, an end consumer such as a power plant uses it up, or a factory
turns it into something else. All amounts here are **units per game day**. A day lasts 12 real minutes, a truck carries
about 12 units, and one unit weighs half a tonne.

## Residents and shops

Small stores, big stores and restaurants sell to the people living around them.

1. **Reach:** 500 m for small stores and restaurants, 1000 m for big stores.
2. **Choice:** a house uses the nearest store and the nearest restaurant that reach it. Nobody counts twice, and a new
   shop takes customers from the old one. Towns don't matter: one shop can serve both Altstadt and Neustadt in
   Wernigerode.
3. **Demand:** the more customers, the more it sells.
4. **Sale:** once per game hour, each good on its own. Missing bread doesn't stop the meat. Two shops at one station each
   sell only what they have bought themselves.
5. **Money:** residents pay 20 % more than the goods cost the shop, up to 35 % in a rich town. Half of that profit goes to the towns the customers live
   in ([prices](prices.md)).

What 100 residents buy per day:

| Good | Store | Restaurant |
|---|---|---|
| Bread | 0.9 | – |
| Meat | 0.9 | – |
| Milk | 0.45 | – |
| Alcohol | 0.45 | 0.6 |
| Fish | – | 0.6 |
| Coal | 0.5, big stores only | – |
| Machines | 0.1, big stores only | – |

For example:

- A house of 8 people buys about 0.2 units a day in a small store, 1 unit in five days.
- A small store with 300 customers sells about 8 units a day. A truck lasts a day and a half, or 18 real minutes.
- A restaurant with 300 customers sells 3.6 units a day, a big store with 900 customers about 30.

That is some ten times what people really eat, so a game day stands for more than a week of shopping.

Clicking a house shows its store and restaurant. Clicking a shop shows its customers and what they buy per day. A house
without a shop in reach buys nothing.

## How well a town is supplied

Each town remembers what its residents wanted of each good and what they got, over the last game day or so
(`TownSupply`). Older sales fade out, so one late truck doesn't ruin the figure.

- **Where people live counts,** not where the shop is: a store in Altstadt also supplies Neustadt.
- **Everyone wants everything,** also coal, machines and a restaurant. Who has no shop for it goes without. With shelves
  that are always full, a town gets at most:

| Shops in reach | Supply |
|---|---|
| None | 0% |
| Restaurant | 27% |
| Small store | 60% |
| Small store and restaurant | 87% |
| Big store and restaurant | 100% |

100% isn't needed: 30% is already good early in the game.

The town window shows the supply, also good by good, and the **happiness**: the average of supply and transport (how many
passengers were picked up instead of giving up). Happiness is only shown so far, nothing depends on it.

## End consumers

They need their complete recipe and run once per game hour.

| Industry | Uses per day |
|---|---|
| Coal Plant | 96 coal |
| Builders' Yard | 48 bricks, 48 boards, 48 concrete |
| Printing House | 72 paper |
| Barracks | 72 alcohol, 48 meat, 24 weapons |

## Factories

They run once per game hour too, but only when all inputs are there and the product fits in the storage. So these are
upper limits. Ranches are the exception: they run every 5 real seconds with small amounts.

| Industry | Uses per day, at most | Makes |
|---|---|---|
| Ranch | 13 grains | 13 livestock, 8.6 milk |
| Fishery | 48 lumber, 24 grains | 120 fish |
| Charcoal Burner | 72 lumber | 48 coal |
| Sugar Mill | 144 beets | 72 sugar |
| Brewery | 144 grains, 48 sugar | 72 alcohol |
| Bakery | 120 grains, 24 sugar, 24 milk | 48 bread |
| Butcher | 72 livestock | 72 meat |
| Smelter | 72 ore, 72 coal | 72 ingots |
| Sawmill | 216 lumber | 72 boards |
| Brickworks | 120 gravel | 48 bricks |
| Cement Works | 96 stone, 48 gravel | 72 concrete |
| Paper Mill | 144 lumber, 48 chemicals | 48 paper |
| Fertilizer Factory | 48 chemicals, 120 beets | 48 fertilizer |
| Smithy | 48 ingots, 24 coal, 48 lumber | 48 tools, 24 rail_tracks |
| Workshop | 72 ingots, 48 coal | 24 weapons, 24 machines |
| Refinery | 144 oil | 96 chemicals |

## Farms and mines

They need nothing. Fertilizer and tools are optional and only raise the output, which is given without them here. Mines,
forests and oil wells run once per game hour; farms run every 5 real seconds with small amounts.

| Industry | Optional, per day | Makes |
|---|---|---|
| Farm | 4.3 fertilizer, 4.3 tools | 17.3 grains, 8.6 beets |
| Coal Mine | 24 tools | 96 coal |
| Iron Mine | 24 tools | 144 ore |
| Quarry | 24 tools | 192 stone, 72 gravel |
| Forest | – | 240 lumber |
| Oil Well | – | 216 oil |

## Who gets paid

The player is paid on unloading, by whoever needs the good there, at the [price](prices.md) of the moment. The goods then
belong to the buyer, and no vehicle can load them again. Where nobody needs them, there is no pay and they stay the
player's, to be loaded again. Should an industry there use them after all, it pays the base price then, or 40 % of it where the good is also made.

An industry shares its storage with its station. A shop sells what is stored there even if nobody delivered it, and
the player gets nothing for that.

## Sharing the room of a station

A station has room for 60 units of cargo, plus what its buildings add. So that one good can't take all of it, the
station window has the box **Share room equally**: each good that the shops and factories there need gets the same
share. A big store sells six goods, so each gets 10 units.

- **Default:** on where only shops need goods, off where a factory or an end consumer does too.
- **Full station:** nothing is thrown away when the box is ticked. A good above its share can't be unloaded until enough
  is used up. The others come in up to their share even when the station is full, so it can hold more than its room for
  a while.
- **Goods nobody there needs** still wait for free room.
- **Fisheries and ranches** make more than they use, so their products get a share too.
- **Vehicles** keep what doesn't fit and drive on. Industries' own trucks ignore the shares, as they only unload complete
  loads.

A shop without a station has its own storage and doesn't share it.

## Where to change it

| What | Where |
|---|---|
| What residents buy | [`resident_demand.json`](../game/jsondata/resident_demand.json), units per 100 residents and day |
| Goods and reach of a shop | `shop` in [`industries.json`](../game/jsondata/industries.json): `kind` (`STORE` or `RESTAURANT`), `radius` in world metres, `goods`; its `requires` stays empty |
| Recipes of the others | `requires` in `industries.json`, per batch |
| Pace | `batch_seconds` in `industries.json`, 5 when missing |

[ShopFinder](../game/gamescripts/services/industry/shop_finder.gd) finds the shop of a house.
[PopulationConsumptionManager](../game/gamescripts/services/economy/population_consumption_manager.gd) counts the customers of a shop
and sells to them. [ConsumptionDemandLoader](../game/gamescripts/services/typeloaders/consumption_demand_loader.gd)
reads what they want. [IndustryProduction](../game/gamescripts/nodes/industry/industry_production.gd) sets the pace and
uses up the goods.

[InterchangeData](../game/gamescripts/resources/infr/station/interchange_data.gd) works out the shares, and
[GoodsInventory](../game/gamescripts/resources/goods/inventory/goods_inventory.gd) (`room_for()`) applies them.

## Ideas for later

- **Shops as merchants:** the shop buys the goods from the player on delivery and keeps the income from its sales.
- **Two groups of residents:** peasants and bourgeois want different goods, and only fancy houses have bourgeois.
- **Happiness with consequences:** so far it is only shown.
- **Prices** by supply and demand: being built, see [Prices](prices.md).
