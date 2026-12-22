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
	var page_line_limit := maxi(1, max_lines_per_page)
	var available_width := maxf(80.0, max_width)
	var pages := _build_pages(source_lines, font, maxi(1, font_size), available_width, page_line_limit, speaker_name)
	if font != null and pages.size() > 1:
		# Reserve room for continuation markers only when this dialogue actually
		# spans pages. One-page dialogue keeps its original wrapping width.
		var marker_width := font.get_string_size("...", HORIZONTAL_ALIGNMENT_LEFT, -1.0, maxi(1, font_size)).x
		available_width = maxf(40.0, available_width - marker_width)
		pages = _build_pages(source_lines, font, maxi(1, font_size), available_width, page_line_limit, speaker_name)
	for page_index in range(pages.size() - 1):
		pages[page_index] += "..."
	return pages


static func _build_pages(
		source_lines: Array,
		font: Font,
		font_size: int,
		available_width: float,
		page_line_limit: int,
		speaker_name: String
) -> Array[String]:
	var pages: Array[String] = []
	for raw_value in source_lines:
		var source_text := strip_speaker_prefix(String(raw_value), speaker_name).replace("\r", " ").replace("\n", " ").replace("\t", " ")
		if source_text.is_empty():
			continue
		var wrapped := _wrap_words(source_text, font, maxi(1, font_size), available_width)
		for start in range(0, wrapped.size(), maxi(1, page_line_limit)):
			var page_lines: Array[String] = []
			var page_end := mini(start + maxi(1, page_line_limit), wrapped.size())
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
	for page_index in range(pages.size()):
		var page := pages[page_index]
		# Strip only the presentation marker added above. Authored ellipses remain
		# intact, including when they appear at the end of a non-final page.
		if page_index < pages.size() - 1 and page.ends_with("..."):
			page = page.substr(0, page.length() - 3)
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
