# Prices: what goods cost

*Decided 2026-12-26, being built step by step (see below).*

The player is a trader: they **buy** goods from the producer when loading and **sell** them to whoever needs them when
unloading. Both prices move around the good's **base price**, by at most 60 %.

## Base prices

One per good, in DM per unit (half a tonne), in [`goods.json`](../game/jsondata/goods.json):

| | Goods |
|---|---|
| Raw | gravel 90, lumber 100, stone 110, ore 110, coal 120, beets 130, grains 150, oil 160 |
| Processed once | boards 240, concrete 300, ingots 310, bricks 320, chemicals 320, sugar 330 |
| Farm animals, fish, food | milk 250, fish 260, livestock 280, bread 370, alcohol 420, meat 440 |
| More work in it | paper 330, fertilizer 370, tools 400, rail tracks 500, machines 600, weapons 650 |

Each comes from the recipes (since 2026-12-28; until then there were only four levels): the ingredients, plus about 500 DM
of work per worker and day, divided by what is made in a day. So what is made quickly is cheap. The results are rounded by
hand and written down as fixed numbers: a new recipe or speed doesn't change them by itself. `balance.py` (see the end)
shows whether they still fit.

Passengers have no price, they pay fares.

## What moves the price

| | Storage empty | Storage full | Waiting | Range |
|---|---|---|---|---|
| **Buyers pay** | 150 % | 80 % | +2 % per day without the good, up to +10 % | **80–160 %** |
| **Producers want** | 120 % | 50 % | −2 % per day without a pickup, up to −10 % | **40–120 %** |

- **In the windows** the price stands next to its distance from the base price: "pays 415 DM (+19 %)". From 10 % on it has a
  colour: green is good for you, red is bad. Buyers should pay more than the base price, producers want less.
- Buyers are shops, factories and end consumers. Between empty and full the price moves evenly.
- **The gap** between buyers and producers is what the carrier earns. Without it, an average trip would bring nothing.
- **A bad trip loses money:** goods from a nearly empty producer to a nearly full shop.
- **The price moves while loading and unloading.** Splitting a load therefore gains nothing.
- **What counts as full:** the good's share where a station shares its room. Otherwise the room divided by the number of
  goods the industry needs, or makes.
- **What you have bought is yours**, also when you put it down again, wherever that is. Loading it again costs nothing, but
  there is no refund either. Your bag pays like a vehicle.
- **When money runs short,** vehicles load only as much as you can pay for.
- **When waiting begins and ends:** a factory waits for a good while it has too little for a batch, a shop once it is sold
  out. A producer waits while it has goods in stock that nobody fetches; any vehicle that loads some ends it, also an
  industry's own truck.
- **Distance has no price of its own.** Remote places are served less often, so they pay more by themselves.
- **Shops pay from their account.** They start with 30,000 DM. What a shop has no money for stays yours in its storage:
  you can load it again, or leave it there for the shop to sell. Then it pays you the base price. If two shops need the
  good, the one that can pay more buys it.
- **Neighbours pay each other.** What an industry uses and a neighbour at the same station has made, it buys at the
  neighbour's price at that moment. Until then it belongs to the neighbour, and you can load it. A shop pays out of what
  the residents just gave it, so it can always afford it.
- **Factories can't run out of money** for now. Many recipes turn a lot of goods into few: with an account of its own, a
  bakery would soon be broke.

## Example: 12 bread from the bakery to a big store with a goods shed

Room for 60 bread at the bakery, 20 at the store.

| | Bakery wants | Store pays | Profit |
|---|---|---|---|
| Bakery nearly empty, 8 bread in the store | 5,017 | 4,484 | **−533** |
| Bakery half full, 4 bread in the store | 4,085 | 5,106 | **1,021** |
| Bakery full and waiting for 3 days, store empty for 5 | 2,264 | 6,172 | **3,907** |

## Where the idea comes from: Ricardo

The base prices follow the **labour theory of value**. Adam Smith wrote about it in 1776, and David Ricardo worked it out
in his *Principles of Political Economy and Taxation* (1817): what a good is worth depends on how much labour it takes to
make it. That includes the labour in its materials and in the tools used. A machine is worth more than coal because the
miner's, the smelter's and the workshop's labour are all in it. Ricardo also knew that the price in the market is another
matter: it swings around this *natural price* with supply and demand. That is just how it works here: `goods.json` holds
the natural price, `GoodsPrice` the market. We do count the work, too: workers and days, as far as our recipes know them.

## Steps

0. Mines, forests and oil wells run at a sixth of their speed, so that storages aren't always full. **Written**
1. Base prices and the calculation, [GoodsPrice](../game/gamescripts/services/economy/goods_price.gd). **Written**
2. Every industry remembers how long it has waited, for each good ([GoodsWaiting](../game/gamescripts/resources/structures/industry/goods_waiting.gd)). **Written**
3. The windows show the prices: each good of an industry with what it pays or wants, each good at a station with the best
   price there ([IndustryPrices](../game/gamescripts/services/economy/industry_prices.gd)). **Written**
4. Selling: paid on unloading, and the goods then belong to the buyer, so nothing is sold twice. Unloaded where nobody
   needs them, they stay the player's and can be loaded again. **Written**
5. Buying: loading costs money, and the producers earn it
   ([GoodsTrade](../game/gamescripts/services/economy/goods_trade.gd)). **Written**
6. The industries' own trucks use the same prices, and only drive when that brings more than the rent
   ([private deliveries](private-deliveries.md)). **Written**
7. Shops with accounts of their own. Residents have no money or jobs, and it stays that way for now: when a shop sells
   something, it simply earns the money.
   - **7a** Goods in a storage have an owner, who knows what they cost
     ([GoodsOwners](../game/gamescripts/resources/goods/inventory/goods_owners.gd)). **Written**
   - **7b** Shops earn 25 % more than they paid for what they sell, and sell only their own goods. What another shop at
     the station has bought isn't there for them, so it doesn't lower their price either. **Written**
   - **7c** Shops pay from their account, with 30,000 DM to start; filling every shelf costs about 22,000. **Written**
   - **7d** Neighbours at one station buy from each other, such as a store from the butcher next door. **Written**
   - **7e** The shop window shows its money and what it earned in the last 24 hours
     ([ShopSales](../game/gamescripts/resources/structures/industry/shop_sales.gd)). **Written**

8. Town wealth in DM (user, 2026-12-27). Towns have no expenses yet.
   - **8a** Goods that a shop had fetched cost it the rent for the truck too, so its profit is real. **Written**
   - **8b** A shop keeps half of its profit. The other half goes to the towns its customers live in
     ([ShopCustomers](../game/gamescripts/resources/structures/industry/shop_customers.gd)). **Written**
   - **8c** Taxes: 0.30 DM per resident and day, times the town's happiness
     ([TownData](../game/gamescripts/resources/town/town.gd)). **Written**
   - **8d** Shops add 20 % in a poor town and up to 35 % in a rich one, instead of 25 %. A town is rich at 5 DM per
     resident. A shop between two towns goes by the average of its customers. **Written**
   - **8e** The town window shows the wealth, and a table with taxes and shop income of the last 24 hours
     ([TownBudget](../game/gamescripts/resources/town/town_budget.gd)). **Written**

## Changing it

- **One good:** its `price` in `goods.json`.
- **How far prices move:** the constants at the top of `goods_price.gd`.
- **Checking recipes and speeds:** `python3 tools/economy/balance.py` prints what every industry uses and makes in a game
  day, whether that gains or loses value, and whether the boosts pay off. It only reads.
