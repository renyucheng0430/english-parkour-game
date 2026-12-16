extends RefCounted
## 语义化版本（SemVer 2.0.0）解析与比较。
##
## 只做更新判断需要的最小实现：
## - 支持 "1.2.3"、"v1.2.3" 前缀、预发布后缀 "-beta.1"、构建元数据 "+build"（忽略）
## - 比较优先级：主版本 > 次版本 > 修订号 > 预发布标识
## - 预发布小于同号正式版（1.2.3-beta < 1.2.3）
## - 任何非法输入都视为非法版本，由调用方决定如何处理，不静默当成 0.0.0


## 解析版本号。成功返回 {major, minor, patch, prerelease: PackedStringArray}，失败返回空字典。
static func parse(version: String) -> Dictionary:
	var text := version.strip_edges()
	if text.is_empty():
		return {}
	if text.begins_with("v") or text.begins_with("V"):
		text = text.substr(1)

	# 丢弃构建元数据（+ 之后的部分），语义化版本中它不参与比较
	var plus := text.find("+")
	if plus >= 0:
		text = text.substr(0, plus)

	var prerelease := PackedStringArray()
	var dash := text.find("-")
	if dash >= 0:
		prerelease = text.substr(dash + 1).split(".", false)
		text = text.substr(0, dash)
		if prerelease.is_empty():
			return {}

	var parts := text.split(".", false)
	if parts.size() != 3:
		return {}

	var numbers: Array[int] = []
	for part in parts:
		if not part.is_valid_int():
			return {}
		var value := part.to_int()
		if value < 0:
			return {}
		numbers.append(value)

	if prerelease.size() > 0:
		for identifier in prerelease:
			if identifier.is_empty() or not _is_valid_identifier(identifier):
				return {}

	return {
		"major": numbers[0],
		"minor": numbers[1],
		"patch": numbers[2],
		"prerelease": prerelease,
	}


## 是否是合法版本号。
static func is_valid(version: String) -> bool:
	return not parse(version).is_empty()


## 比较两个版本号：a > b 返回 1，a == b 返回 0，a < b 返回 -1。
## 只要有一侧非法，就退回字符串相等判断（相等 0，否则 -1），避免把坏数据当成“有更新”。
static func compare(a: String, b: String) -> int:
	var parsed_a := parse(a)
	var parsed_b := parse(b)
	if parsed_a.is_empty() or parsed_b.is_empty():
		return 0 if a.strip_edges() == b.strip_edges() else -1

	for key in ["major", "minor", "patch"]:
		var left: int = parsed_a[key]
		var right: int = parsed_b[key]
		if left != right:
			return 1 if left > right else -1

	var pre_a: PackedStringArray = parsed_a["prerelease"]
	var pre_b: PackedStringArray = parsed_b["prerelease"]
	return _compare_prerelease(pre_a, pre_b)


## 判断 a 是否严格高于 b。
static func is_newer(a: String, b: String) -> bool:
	return compare(a, b) > 0


static func _compare_prerelease(a: PackedStringArray, b: PackedStringArray) -> int:
	# 正式版（无预发布标识）优先级高于任何预发布版本
	if a.is_empty() and b.is_empty():
		return 0
	if a.is_empty():
		return 1
	if b.is_empty():
		return -1

	var count := mini(a.size(), b.size())
	for i in count:
		var left := a[i]
		var right := b[i]
		if left == right:
			continue
		var left_numeric := left.is_valid_int()
		var right_numeric := right.is_valid_int()
		if left_numeric and right_numeric:
			return 1 if left.to_int() > right.to_int() else -1
		# 数字标识符优先级低于字母标识符
		if left_numeric:
			return -1
		if right_numeric:
			return 1
		return 1 if left > right else -1

	if a.size() == b.size():
		return 0
	return 1 if a.size() > b.size() else -1


static func _is_valid_identifier(text: String) -> bool:
	for i in text.length():
		var code := text.unicode_at(i)
		var is_digit := code >= 48 and code <= 57
		var is_upper := code >= 65 and code <= 90
		var is_lower := code >= 97 and code <= 122
		var is_hyphen := code == 45
		if not (is_digit or is_upper or is_lower or is_hyphen):
			return false
	return true
