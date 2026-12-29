extends Node

## 标签页路由单例：页面不再调用 change_scene_to_file / reload_current_scene，
## 统一通过本服务请求壳层（ui/TabHost.gd）打开 / 关闭 / 切换标签。
##
## 注意：不声明 class_name —— Godot 4 禁止 class_name 与 autoload 单例同名
## （会报 “Class hides an autoload singleton”），公开 API 均通过单例调用。

## 常驻壳层实例（由 ui/TabHost.gd 在 _ready 里注册）。
var host: Node = null
## 顶部标签栏高度（像素）：页面用它给顶部内容留出安全区。
var bar_height: float = 46.0

func register(h: Node) -> void:
	host = h

## 顶部安全区高度（= 标签栏高度，随窗口高度缩放）。
func safe_top() -> float:
	return bar_height

func open_home() -> void:
	if _alive():
		host.call("open_home")

func open_wordpack() -> void:
	if _alive():
		host.call("open_wordpack")

func open_report() -> void:
	if _alive():
		host.call("open_report")

## 打开（或切到）「AI 老师」标签页：与首页/词包/报告共用同一个标签容器。
func open_ai_teacher() -> void:
	if _alive():
		host.call("open_ai_teacher")

## 启动新的一局：只允许 1 个游戏标签，已存在则先关闭旧游戏标签。
func launch_game(scene_path: String, title: String, accent: Color) -> void:
	if _alive():
		host.call("open_game", scene_path, title, accent)

## 关闭游戏标签：本局进行中时先弹「放弃本局」确认。
func close_game() -> void:
	if _alive():
		host.call("close_game")

## 关闭游戏标签（不确认）：用于平台传送门 / 结局返回等玩家已主动结束本局的路径。
func close_game_now() -> void:
	if _alive():
		host.call("close_game_now")

## 重开本局（HUD 的 R 键）：关闭当前游戏标签并用同一张地图新开一局。
func restart_game() -> void:
	if _alive():
		host.call("restart_game")

func toast(text: String) -> void:
	if _alive():
		host.call("show_toast", text)

func has_game() -> bool:
	return _alive() and bool(host.call("has_game"))

func _alive() -> bool:
	return host != null and is_instance_valid(host)
