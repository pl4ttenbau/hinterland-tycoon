extends SceneTree
## DecimalStringHelper: how numbers and money are written, the European and the American way. Self-contained, so no suite is
## needed.

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _same(text: String, expected: String) -> void:
	check(text == expected, "Written \"%s\", expected \"%s\"" % [text, expected])

func _initialize() -> void:
	var before: bool = DecimalStringHelper.european
	DecimalStringHelper.european = false
	_same(DecimalStringHelper.money(0), "0 DM")
	_same(DecimalStringHelper.money(100), "100 DM")
	_same(DecimalStringHelper.money(4830.4), "4,830 DM")
	_same(DecimalStringHelper.money(9999.4), "9,999 DM")
	_same(DecimalStringHelper.money(9999.6), "10K DM")
	_same(DecimalStringHelper.money(20_000), "20K DM")
	_same(DecimalStringHelper.money(23_450), "23.5K DM")
	_same(DecimalStringHelper.money(233_800), "233.8K DM")
	_same(DecimalStringHelper.money(999_900), "999.9K DM")
	_same(DecimalStringHelper.money(999_960), "1 Mio DM")
	_same(DecimalStringHelper.money(1_240_000), "1.24 Mio DM")
	_same(DecimalStringHelper.money(12_000_000), "12 Mio DM")
	_same(DecimalStringHelper.money(1_500_000_000), "1,500 Mio DM")
	_same(DecimalStringHelper.money(-4830), "-4,830 DM")
	_same(DecimalStringHelper.money(-23_400), "-23.4K DM")
	_same(DecimalStringHelper.money(-0.3), "0 DM")
	_same(DecimalStringHelper.money_exact(1_234_567.4), "1,234,567 DM")
	_same(DecimalStringHelper.fixed(2, 1), "2.0")
	_same(DecimalStringHelper.fixed(1234.56, 1), "1,234.6")
	_same(DecimalStringHelper.trimmed(2, 1), "2")
	_same(DecimalStringHelper.trimmed(2.5, 1), "2.5")
	_same(DecimalStringHelper.trimmed(0.45, 3), "0.45")
	_same(DecimalStringHelper.trimmed(0.125, 3), "0.125")
	_same(DecimalStringHelper.trimmed(10, 1), "10")

	DecimalStringHelper.european = true
	_same(DecimalStringHelper.money(4830), "4.830 DM")
	_same(DecimalStringHelper.money(23_450), "23,5K DM")
	_same(DecimalStringHelper.money(12_500_000), "12,5 Mio DM")
	_same(DecimalStringHelper.money_exact(1_234_567), "1.234.567 DM")
	_same(DecimalStringHelper.fixed(1234.56, 1), "1.234,6")
	_same(DecimalStringHelper.trimmed(2.5, 1), "2,5")

	check(DecimalStringHelper.uses_comma("auto", "de_DE") and DecimalStringHelper.uses_comma("auto", "fr") and DecimalStringHelper.uses_comma("", "pl_PL"), "Most of Europe has a comma")
	check(not DecimalStringHelper.uses_comma("auto", "en_US") and not DecimalStringHelper.uses_comma("auto", "en_GB") and not DecimalStringHelper.uses_comma("auto", "en"), "English has a point")
	check(DecimalStringHelper.uses_comma("europe", "en_US") and not DecimalStringHelper.uses_comma("us", "de_DE"), "The setting comes before the language")
	DecimalStringHelper.european = before
	print("Decimal string tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)
