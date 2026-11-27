extends SceneTree
## FuzzyMatch, the forgiving search of the station picker. Self-contained, so no suite is needed.

var failures: int = 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _initialize() -> void:
	check(FuzzyMatch.score("", "Anything") == 0.0, "An empty query matches everything")
	check(FuzzyMatch.score("knie", "Stralsund-Knieper") > 0.0, "A piece of a name matches")
	check(FuzzyMatch.score("KNIE", "Stralsund-Knieper") > 0.0, "Case does not matter")
	check(FuzzyMatch.score("str kni", "Stralsund-Knieper") > 0.0, "Every word must match, here both do")
	check(FuzzyMatch.score("kni str", "Stralsund-Knieper") > 0.0, "In any order")
	check(FuzzyMatch.score("str zzz", "Stralsund-Knieper") == FuzzyMatch.NONE, "One word not matching rejects the text")
	check(FuzzyMatch.score("hbf", "Hauptbahnhof") > 0.0, "Scattered letters in order match")
	check(FuzzyMatch.score("fbh", "Hauptbahnhof") == FuzzyMatch.NONE, "Letters out of order do not")
	check(FuzzyMatch.score("muhle", "Mühlentor") > 0.0 and FuzzyMatch.score("mühle", "Muhlentor") > 0.0, "Umlauts match their plain letters both ways")
	check(FuzzyMatch.score("strasse", "Langestraße") > 0.0, "ß matches ss")
	check(FuzzyMatch.score("kni", "Knieper") > FuzzyMatch.score("kni", "Am Bakniep"),
		"A piece at the start of a word ranks above one inside a word")
	check(FuzzyMatch.score("knie", "Knieper") > FuzzyMatch.score("knie", "Karl Nieme"),
		"One piece ranks above scattered letters")
	check(FuzzyMatch.score("markt", "Alter Markt") > FuzzyMatch.score("markt", "Am Großen Markt"),
		"Among word starts, the earlier one ranks higher")
	print("Fuzzy match tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)
