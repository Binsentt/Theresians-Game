class_name DialoguePaginator
extends RefCounted

## Wraps authored dialogue without changing word order or story content, then
## divides it into fixed-size pages that fit the shared dialogue panel.
static func paginate_lines(
		source_lines: Array,
		font: Font,
		font_size: int,
		max_width: float,
		max_lines_per_page: int = 2,
		speaker_name: String = ""
) -> Array[String]:
	var pages: Array[String] = []
	var page_line_limit := maxi(1, max_lines_per_page)
	for raw_value in source_lines:
		var source_text := strip_speaker_prefix(String(raw_value), speaker_name).replace("\r", " ").replace("\n", " ").replace("\t", " ")
		if source_text.is_empty():
			continue
		var wrapped := _wrap_words(source_text, font, maxi(1, font_size), maxf(80.0, max_width))
		for start in range(0, wrapped.size(), page_line_limit):
			var page_lines: Array[String] = []
			var page_end := mini(start + page_line_limit, wrapped.size())
			for line_index in range(start, page_end):
				page_lines.append(wrapped[line_index])
			pages.append("\n".join(page_lines))
	return pages


static func strip_speaker_prefix(source_line: String, speaker_name: String) -> String:
	var line := source_line.strip_edges()
	var speaker := speaker_name.strip_edges()
	if not speaker.is_empty():
		var prefix := speaker + ":"
		if line.begins_with(prefix):
			return line.substr(prefix.length()).strip_edges()
	return line


static func normalize_pages(pages: Array[String]) -> String:
	var normalized: Array[String] = []
	for page in pages:
		var page_words := page.replace("\n", " ").strip_edges()
		if not page_words.is_empty():
			normalized.append(page_words)
	return " ".join(normalized)


static func _wrap_words(text: String, font: Font, font_size: int, max_width: float) -> Array[String]:
	var result: Array[String] = []
	if font == null:
		result.append(text)
		return result
	var current := ""
	for word in text.split(" ", false):
		var candidate := word if current.is_empty() else current + " " + word
		if font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x <= max_width:
			current = candidate
			continue
		if not current.is_empty():
			result.append(current)
		current = ""
		if font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x <= max_width:
			current = word
			continue
		# A single unusually long token must not widen or clip the fixed panel.
		for character in word:
			var next_fragment := current + character
			if not current.is_empty() and font.get_string_size(next_fragment, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x > max_width:
				result.append(current)
				current = character
			else:
				current = next_fragment
	if not current.is_empty():
		result.append(current)
	return result
