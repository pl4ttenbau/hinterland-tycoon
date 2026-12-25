# Idea: industries send their own trucks

*Noted 2026-12-24. An idea for later: nothing is designed or built yet.*

Industries send out their own trucks now and then, sparingly, so that a few goods trickle in at other
industries without the player.

## Why

Today nothing moves unless the player moves it. With the industries' own trucks, goods already move, just slowly
and badly. That makes the player's job clear: **make it more efficient**. It also makes a new map look alive from
the start.

## What already exists

- [IndustryConnectionFinder](../game/gamescripts/services/industry/industry_connection_finder.gd) knows who could
  deliver to whom: `targets_of(industry, all)` returns the possible targets, nearest first, as
  `PossibleIndustryConnection`s. A truck could pick its destination from these.
- `IndustryData.produced_total` and `transported_total` count what an industry has made and how much of it was
  carried away. The Industries tab of the World dialog (key M) shows both.

## Open questions

1. **Counting.** "Transported" should probably stay the player's share. What the industry carried itself could be a
   second number, so the player sees how much they have taken over.
2. **Money.** The player must not be paid for these trips. Today every vehicle that unloads at a stop or an industry
   counts as a company delivery (`InventoryRoles.DELIVERERS`), and `TransportCredit` counts it as transported.
3. **Real trucks or just numbers.** Real trucks on the road look good but cost frames. Perhaps only a few are
   real, or goods simply arrive after a while.
4. **How sparingly.** Enough to keep an industry from standing still, but little enough that a proper line is
   clearly better.
