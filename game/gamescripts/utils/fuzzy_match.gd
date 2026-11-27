## Forgiving text search for pick lists (StationPickerDialog): "knie" finds "Stralsund-Knieper",
## "str kn" finds it too, and "hbf" finds "Hauptbahnhof".
##
## How a query matches a text:
##   - case and German umlauts don't matter ("ä" = "a", "ß" = "ss"), so typing on any keyboard works;
##   - the query splits at spaces into words, and every word must match (in any order);
##   - a word matches when its letters appear in the text in order, gaps allowed (a subsequence).
## Higher scores rank first: a word found as one piece beats scattered letters, a piece at the
## start of a word in the text ("Kn" in "Knieper") beats one inside a word, and earlier beats later.
## Self-contained (no autoloads), so `--script` tests can use it directly.
class_name FuzzyMatch extends RefCounted

## No match.
const NONE: float = -1.0

## Score of `text` for `query`: NONE when it does not match, otherwise >= 0 (an empty query
## matches everything with 0).
static func score(query: String, text: String) -> float:
	var haystack: String = FuzzyMatch.normalize(text)
	var total: float = 0.0
	for word: String in FuzzyMatch.normalize(query).split(" ", false):
		var word_score: float = FuzzyMatch._word_score(word, haystack)
		if word_score == NONE:
			return NONE
		total += word_score
	return total

## Lower case, umlauts and ß spelt out plainly, separators (-, _, /, ·, .) as spaces.
static func normalize(text: String) -> String:
	var result: String = text.to_lower()
	for pair: Array in [["ä", "a"], ["ö", "o"], ["ü", "u"], ["ß", "ss"], ["é", "e"], ["è", "e"],
			["-", " "], ["_", " "], ["/", " "], ["·", " "], [".", " "]]:
		result = result.replace(pair[0], pair[1])
	return result

## One query word against the normalized text.
static func _word_score(word: String, haystack: String) -> float:
	# Found as one piece: best case. Prefer a piece at the start of a word, then an early one.
	var at: int = haystack.find(word)
	if at >= 0:
		var best: float = 100.0 - minf(at, 50.0)
		var from: int = at
		while from >= 0:
			if FuzzyMatch._is_word_start(haystack, from):
				return 200.0 - minf(from, 50.0)
			from = haystack.find(word, from + 1)
		return best
	# Scattered letters, in order. Each letter scores; letters right after the previous one and
	# letters starting a word score extra, so "hbf" ranks "Hauptbahnhof" above a random hit.
	var total: float = 0.0
	var previous: int = -2
	var position: int = 0
	for letter: String in word:
		var found: int = haystack.find(letter, position)
		if found < 0:
			return NONE
		total += 1.0
		if found == previous + 1:
			total += 3.0
		if FuzzyMatch._is_word_start(haystack, found):
			total += 5.0
		previous = found
		position = found + 1
	return total

static func _is_word_start(haystack: String, index: int) -> bool:
	return index == 0 or haystack[index - 1] == " " or haystack[index - 1] == "("
