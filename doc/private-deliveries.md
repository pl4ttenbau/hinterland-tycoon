# Private deliveries: industries order their own trucks

Now and then an industry orders a rented truck, without the player: to send its goods to another industry, or to fetch
what it needs. So goods already
move from the start, just slowly and badly, and the player's job is clear: **make it more efficient**. It also makes a
new map look alive.

## What happens

1. Every 1.5 to 2.5 game hours, one industry is drawn at random: twice the cash, twice the chance. When it has no
   sensible trip, another is drawn.
2. It pays the rent for a truck, one way or the other:
   - **Sending:** it loads its goods for the nearest industry that needs them. It tries this first.
   - **Fetching:** it orders a good it needs from the nearest industry that has enough of it.
3. The truck starts at the producer, drives there on the roads, unloads and disappears. Now the producer gets its money.
   For goods it sent, that is the target's [price](prices.md) of the moment. For goods that were fetched, it is what the
   producer wanted at its own door when the truck left.
4. If the target is full or the road there is gone, the truck drives back and unloads at the sender. If it can't do that
   either, or hasn't moved for a minute, it disappears with a warning in the log and the goods go back without it.

The player can't drive these trucks or take their goods, and isn't paid for the deliveries.

## When an industry orders a truck

All of this has to be true:

- **Stock:** a full load, and as much again that stays behind for the player's trains. Goods the player unloaded at the
  same station don't count and are never taken.
- **Target:** has room for the load and less than one truckload of the good. Industries that can't work without the good
  come before those that only get a boost from it.
- **Road:** both have a road within 60 m, and the roads are connected.
- **Worth it:** the target pays more than the sender would ask at its own door, by more than the rent.
- **Cash:** who sends needs the rent. Who fetches needs the rent and the price of the goods, factories too. A shop also
  needs the money for what is sent to it.
- **Truck:** there is a truck for this kind of good. There is none for liquids yet.

It doesn't matter whether a line of the player already serves the connection.

## Wealth

Every industry has money of its own (`IndustryData.wealth`). It earns when the player loads its goods ([prices](prices.md))
and when its own trucks deliver some. So industries the player serves well send more trucks themselves.

The chance to be drawn follows the cash: ten times the money is ten times the chance. So popular industries look after
themselves. **The player's business is where they don't:** producers nobody fetches from want little for their goods, and
consumers nobody sends to pay a lot.

A power plant or a barracks makes nothing to sell, so it never earns enough to order anything itself.

## Numbers

| What | Value | Where |
|---|---|---|
| Starting wealth | 1,000 DM | `IndustryData.STARTING_WEALTH` |
| Starting wealth of shops | 30,000 DM | `IndustryData.STARTING_WEALTH_OF_SHOPS` |
| Rent for a truck of 12 units | 300 DM + 100 DM per km of road | `IndustryTruckPlanner.RENT_*` |
| Rent for other trucks | in proportion to their capacity | `IndustryTruckPlanner.rent()` |
| Time between two trucks | 90 to 150 game minutes | `PrivateDeliveryService.*_WAIT_MINUTES` |
| Trucks on the road at once | 6 | `PrivateDeliveryService.MAX_TRUCKS` |
| Gives up when stuck | after 60 seconds | `IndustryTruckRun.STUCK_SECONDS` |

How far a trip pays depends on the prices: from a full producer to an empty buyer, a truck with 12 boards still makes a
profit at 20 km, and a nearly full buyer isn't worth the way even next door. 1 km is 1000 metres of the game world, as in the Industries tab.

## Where it shows

The Industries tab of the World dialog (key M) has the columns "Own trucks" (the share of an industry's production
that left with rented trucks, sent or fetched; "Transported" is the player's share) and "Wealth". For the selected industry, the line above its
connections says where its truck is heading. A click on a truck shows whose it is, what it carries and where it's going.

## The classes

| Class | Job |
|---|---|
| [PrivateDeliveryService](../game/gamescripts/services/industry/private_delivery_service.gd) | when a truck leaves, and who orders it |
| [IndustryTruckPlanner](../game/gamescripts/services/industry/industry_truck_planner.gd) | which trip an industry would make; changes nothing |
| [IndustryTruckTrip](../game/gamescripts/resources/structures/industry/industry_truck_trip.gd) | the planned trip |
| [IndustryTruckRun](../game/gamescripts/nodes/industry/industry_truck_run.gd) | the drive: loads, pays, unloads, brings back |
| [IndustryPrices](../game/gamescripts/services/economy/industry_prices.gd) | what the target pays, and what the goods are worth at the sender's door |

The trucks are in `VehiclePlacer.hired_trucks`, not in the player's `road_vehicles`. Whatever asks whether something is
in the way has to use `all_road_vehicles()`.

## Ideas for later

- **Owners:** every truck belongs to the industry that rented it (`VehicleData.owned_by`), and the player can only drive
  their own. Industries could belong to someone, too.
- **Trucks that fit the time** of the map, once there are enough models. `IndustryTruckPlanner.truck_for()` chooses them.
- A truck for liquids; trucks that park at the industry instead of disappearing.
