extends Node

## 最小回归断言（headless）：TabHost 的「关闭确认」与「局中再开局确认」。
## 覆盖两点：
##   1. 确认框显示期间当前游戏页被冻结（frozen + process/physics 停），取消后按原状态还原，
##      且不覆盖开场剧情 / 答题面板已经置的 frozen=true；
##   2. 局中再次开局先弹「放弃本局？」确认，取消后原局仍在，确认后才替换。
## 运行：godot --headless --path . res://tests/TabHostConfirmTest.tscn
## 退出码：0 = 全部通过，1 = 有断言失败。
##
## 用测试场景而不是 --script 启动：--script 的主循环不会注册 autoload，
## TabHost 依赖 GameManager / TabService，必须以项目的场景运行方式启动。

const TabHostScene = preload("res://ui/TabHost.tscn")
## 测试用极简「游戏场景」：只是个 Node3D，足以验证 GamePage 的冻结/还原语义。
const FAKE_GAME_PATH := "user://tabhost_test_fake_game.tscn"

var _failures: int = 0
var _checks: int = 0

func _ready() -> void:
	_run.call_deferred()

func _check(ok: bool, what: String) -> void:
	_checks += 1
	if ok:
		print("  PASS  ", what)
	else:
		_failures += 1
		printerr("  FAIL  ", what)

func _run() -> void:
	await get_tree().process_frame
	_build_fake_game()

	var host: Node = TabHostScene.instantiate()
	add_child(host)
	await get_tree().process_frame
	await get_tree().process_frame

	GameManager.frozen = false
	GameManager.game_over = false
	GameManager.run_finished = false
	# 原局启动时的全局配置（首页 / 报告页在 launch 之前写入这些字段）。
	var base_map: MapConfig = Maps.all()[0]
	GameManager.selected_map = base_map
	GameManager.selected_wordpack = ""
	GameManager.quiz_source = "bank"
	GameManager.vocab_unit = 0
	GameManager.review_mode = false
	StudyTracker.set_review_mode(false)
	host.call("open_game", FAKE_GAME_PATH, "测试局", Color(1, 1, 1))
	await get_tree().process_frame

	var game_index: int = int(host.get("_game_tab"))
	_check(game_index >= 0, "开局后存在游戏标签")
	var tabs: Array = host.get("_tabs")
	var page: Node = tabs[game_index]["page"]
	GameManager.player = page.call("game_root") as Node3D
	_check(page.can_process(), "开局后游戏页正常 process")

	# ① 关闭局中标签：弹确认 → 冻结；取消 → 按原状态还原
	host.call("close_game")
	await get_tree().process_frame
	var confirm_root: Control = host.get("_confirm_root")
	_check(confirm_root != null and confirm_root.visible, "关闭局中标签会弹确认框")
	_check(GameManager.frozen, "确认框期间 GameManager.frozen = true")
	_check(not page.can_process(), "确认框期间游戏页 process/physics 停")
	host.call("_on_confirm_cancel")
	await get_tree().process_frame
	_check(not confirm_root.visible, "取消后确认框关闭")
	_check(not GameManager.frozen, "取消后 frozen 还原为 false")
	_check(page.can_process(), "取消后游戏页恢复 process")
	_check(int(host.get("_game_tab")) == game_index, "取消后原局仍在")

	# ①b 开场剧情 / 答题面板已把 frozen 置为 true 时不能被覆盖
	GameManager.frozen = true
	host.call("close_game")
	await get_tree().process_frame
	_check(GameManager.frozen, "确认框期间保持冻结")
	host.call("_on_confirm_cancel")
	await get_tree().process_frame
	_check(GameManager.frozen, "取消后保留原有的 frozen=true（不覆盖剧情/答题状态）")
	GameManager.frozen = false

	# ② 局中再开局：先弹确认，取消不切局
	var tab_count: int = (host.get("_tabs") as Array).size()
	# 模拟首页 / 报告页：在 launch 之前就把新局的选择写进全局配置。
	GameManager.selected_map = Maps.all()[1]
	GameManager.selected_wordpack = "grass"
	GameManager.quiz_source = "vocab"
	GameManager.vocab_unit = 3
	GameManager.review_mode = true
	StudyTracker.set_review_mode(true)
	host.call("open_game", FAKE_GAME_PATH, "第二局", Color(1, 1, 1))
	await get_tree().process_frame
	_check(confirm_root.visible, "局中再开局会弹放弃确认")
	_check((host.get("_tabs") as Array).size() == tab_count, "确认期间不新建游戏标签")
	_check(int(host.get("_game_tab")) == game_index, "确认期间仍是原局")
	host.call("_on_confirm_cancel")
	await get_tree().process_frame
	_check(not confirm_root.visible, "取消后确认框关闭")
	_check(int(host.get("_game_tab")) == game_index, "取消后原局还在")
	_check((host.get("_tabs") as Array).size() == tab_count, "取消后标签数不变")
	_check(is_instance_valid(page) and page.get_parent() != null, "取消后原游戏页未被释放")
	_check(GameManager.player == page.call("game_root"), "取消后玩家引用仍是原局")
	_check(GameManager.selected_map == base_map, "取消后地图配置回滚为原局所用")
	_check(GameManager.selected_wordpack == "", "取消后词包配置回滚为原局所用")
	_check(GameManager.quiz_source == "bank", "取消后抽题来源回滚为原局所用")
	_check(GameManager.vocab_unit == 0, "取消后背单词单元回滚为原局所用")
	_check(not GameManager.review_mode, "取消后复习开关回滚为原局状态")
	_check(not StudyTracker.is_review_mode(), "取消后 StudyTracker 复习开关同步回滚")

	# ②b 确认「放弃并开局」后才替换为新局（新局沿用调用方写入的配置，不回滚）
	GameManager.quiz_source = "vocab"
	GameManager.vocab_unit = 3
	host.call("open_game", FAKE_GAME_PATH, "第二局", Color(1, 1, 1))
	await get_tree().process_frame
	host.call("_on_confirm_accept")
	await get_tree().process_frame
	await get_tree().process_frame
	var new_index: int = int(host.get("_game_tab"))
	_check(new_index >= 0, "确认后新局已打开")
	_check(new_index == game_index, "游戏标签始终只有一个")
	var tabs2: Array = host.get("_tabs")
	var new_page: Node = tabs2[new_index]["page"]
	_check(new_page != page, "确认后换成新的游戏页")
	_check(not is_instance_valid(page), "确认后旧局页面已释放")
	_check(GameManager.player == null, "确认后旧局引用已清理")
	_check(not GameManager.frozen, "新局不残留冻结")
	_check(GameManager.quiz_source == "vocab" and GameManager.vocab_unit == 3,
		"确认开局后不回滚调用方写入的新局配置")

	# 收尾：清掉全局引用，退出码反映断言结果
	host.queue_free()
	GameManager.player = null
	GameManager.frozen = false
	GameManager.game_over = false
	GameManager.run_finished = false
	GameManager.selected_map = null
	GameManager.selected_wordpack = ""
	GameManager.quiz_source = "bank"
	GameManager.vocab_unit = 0
	GameManager.review_mode = false
	StudyTracker.set_review_mode(false)
	await get_tree().process_frame
	print("TabHost 确认流程断言：%d 项，失败 %d 项" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

## 生成一个只含 Node3D 根的游戏场景，供 GamePage.setup 加载。
func _build_fake_game() -> void:
	if ResourceLoader.exists(FAKE_GAME_PATH):
		return
	var packed := PackedScene.new()
	var fake_root := Node3D.new()
	fake_root.name = "FakeGameRoot"
	packed.pack(fake_root)
	fake_root.free()
	var err := ResourceSaver.save(packed, FAKE_GAME_PATH)
	if err != OK:
		printerr("无法写入测试场景 %s（错误码 %d）" % [FAKE_GAME_PATH, err])
