extends RefCounted
## OwnerData: the one way to earn and pay, and that the player's company and the industries keep their money in it.

var passed: int = 0
var failures: int = 0

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(tree: SceneTree) -> int:
	GameTypes.ensure_initialized()
	var old_industries: IndustrySpawner = Managers.industries
	Managers.industries = IndustrySpawner.new()
	tree.root.add_child(Managers.industries)
	for test: StringName in [&"test_money", &"test_company", &"test_industry"]:
		if call(test) != true:
			check(false, "%s aborted" % test)
	Managers.industries.free()
	Managers.industries = old_industries
	print("Owner data tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

func test_money() -> bool:
	var city: OwnerData = OwnerData.of(EnumOwnerKind.CITY, "Dolinsk", 100.0)
	check(city.kind == EnumOwnerKind.CITY and city.owner_name == "Dolinsk" and not city.is_player(), "It knows who it is")
	city.earn(50.0)
	check(city.money == 150.0, "Earning adds up")
	city.earn(-20.0)
	check(city.money == 150.0, "Nobody earns less than nothing")
	check(not city.can_afford(151.0) and not city.spend(151.0) and city.money == 150.0, "Too expensive: nothing is paid")
	check(not city.spend(-10.0) and city.money == 150.0, "A negative price is refused")
	check(city.can_afford(150.0) and city.spend(150.0) and city.money == 0.0, "The last mark can be spent")
	return true

## The cash is the owner's money, whichever way it changes.
func test_company() -> bool:
	var company := CompanyData.new()
	check(company.as_owner.is_player() and company.as_owner.money == CompanyData.STARTING_CASH, "The company is the player, with the starting cash")
	check(company.spend(1000) and company.as_owner.money == CompanyData.STARTING_CASH - 1000.0 and company.spending == 1000, "Spending takes the owner's money and is booked")
	company.cash = 10.0
	check(company.as_owner.money == 10.0 and not company.spend(11) and company.spending == 1000, "Too little cash: nothing is booked")
	company.record_delivery(2.0, 0)
	check(company.as_owner.money == 10.0 + 2.0 * CompanyData.CARGO_UNIT_REWARD, "A delivery is earned by the owner")
	check(CompanyData.new().as_owner != company.as_owner, "Another company is another owner")
	return true

## Its name follows the industry's, and no two industries share an owner.
func test_industry() -> bool:
	var recipe := IndustryType.new("MILL", "Sawmill", null, 0, [], TransformedGood.of_dict({"boards": 1}))
	var mill := IndustryData.new("MILL", Vector3.ZERO, recipe)
	var other := IndustryData.new("MILL", Vector3.ZERO, recipe)
	check(mill.as_owner.kind == EnumOwnerKind.INDUSTRY and mill.as_owner.owner_name == "Sawmill", "An industry without a name of its own goes by its type")
	mill.ind_name = "VEB Holz"
	check(mill.as_owner.owner_name == "VEB Holz", "Renaming it renames the owner")
	check(mill.wealth == IndustryData.STARTING_WEALTH, "It starts with some wealth")
	mill.as_owner.earn(200.0)
	check(mill.wealth == IndustryData.STARTING_WEALTH + 200.0 and other.wealth == IndustryData.STARTING_WEALTH, "Its wealth is its own")
	mill.wealth = 5.0
	check(mill.as_owner.money == 5.0, "Both ways it is the same money")
	check(mill.owned_by == mill.as_owner and other.owned_by == other.as_owner, "At first every industry is its own")
	var company := CompanyData.new()
	mill.owned_by = company.as_owner
	check(mill.owned_by.is_player() and mill.as_owner.kind == EnumOwnerKind.INDUSTRY and mill.wealth == 5.0, "Belonging to the player, it still has money of its own")
	GlobalState.industries.erase(mill)
	GlobalState.industries.erase(other)
	return true
