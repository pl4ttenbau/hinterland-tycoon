## Writes numbers for the player: money, distances, amounts. All windows use this, so that a number looks the same
## everywhere (user, 2026-12-27).
##
## Europe writes 4.830 and 23,5, the US and the UK 4,830 and 23.5. The project setting STYLE_SETTING says which: "europe",
## "us", or "auto" for what the computer's language uses. A settings window can change `european` later. The tests are
## started with --numbers=us, so that they pass on every computer.
##
## Only for reading: files, coordinates and messages for us keep the plain point.
@tool
class_name DecimalStringHelper extends RefCounted

const STYLE_SETTING: String = "hinterland/text/number_style"
const STYLE_ARGUMENT: String = "--numbers="
## Languages that write 23.5. All others get the comma.
const POINT_LANGUAGES: Array[String] = ["en", "zh", "ja", "ko", "th", "hi", "he"]
## From here on, money is shortened: 23.5K DM. Below, single loads are paid for, and every mark counts.
const SHORT_MONEY_FROM: float = 10_000.0

## Whether 4830.5 is written 4.830,5 instead of 4,830.5.
static var european: bool = uses_comma(_style(), OS.get_locale())


## 2 km with one place: "2.0". Always as many decimal places as asked for.
static func fixed(value: float, places: int) -> String:
	var digits: String = ("%." + str(places) + "f") % absf(value)
	var parts: PackedStringArray = digits.split(".")
	var whole: String = parts[0]
	for index: int in range(whole.length() - 3, 0, -3):
		whole = whole.insert(index, "." if european else ",")
	# Nothing is written as "-0".
	var minus: String = "-" if value < 0.0 and digits.to_float() != 0.0 else ""
	if parts.size() < 2:
		return minus + whole
	return minus + whole + ("," if european else ".") + parts[1]


## 2 with up to one place: "2", but 2.5: "2.5". No zeros at the end.
static func trimmed(value: float, most_places: int) -> String:
	for places: int in most_places:
		if is_equal_approx(snappedf(value, pow(10.0, -places)), snappedf(value, pow(10.0, -most_places))):
			return fixed(value, places)
	return fixed(value, most_places)


## "4,830 DM", "23.5K DM", "12 Mio DM": whole marks, and shortened from 10,000 on.
static func money(amount: float) -> String:
	var size: float = absf(roundf(amount))
	if size < SHORT_MONEY_FROM:
		return money_exact(amount)
	# 999,960 would round to 1,000K, so it is a million already.
	if size < 999_950.0:
		# Rounded as a whole number first: 23.45 is stored as 23.4499…, which would become 23.4.
		return trimmed(roundf(amount / 100.0) / 10.0, 1) + "K DM"
	return trimmed(roundf(amount / 10_000.0) / 100.0, 2) + " Mio DM"


## "1,234,567 DM": every mark, for where someone wants to know exactly.
static func money_exact(amount: float) -> String:
	return fixed(roundf(amount), 0) + " DM"


## Whether numbers in this style ("europe", "us", else by language) have a decimal comma. `locale` as Godot gives it:
## "de_DE", "en_US".
static func uses_comma(style: String, locale: String) -> bool:
	match style:
		"europe": return true
		"us": return false
	return not POINT_LANGUAGES.has(locale.get_slice("_", 0).to_lower())


static func _style() -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(STYLE_ARGUMENT):
			return argument.trim_prefix(STYLE_ARGUMENT)
	return str(ProjectSettings.get_setting(STYLE_SETTING, "auto"))
