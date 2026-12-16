class_name StepProp
extends StaticBody3D

## 可站立的台阶（平台）：跑道上凸起的一块实体，玩家跳上去可以稳稳站住。
## 与低栏（Hurdle）的区别：低栏是「必须跳过」的障碍，踩空会撞上；
## 台阶是「可以站上去」的实体，跳上去还能继续往前跑。
##
## 外观（BoxMesh）与碰撞体（BoxShape3D）全部由代码构建，不依赖任何外部贴图资源。
##
## 尺寸约束（见 world/TrackConfig.gd）：
##   宽 3.2 米 < 车道间距 4.0 米 → 留出侧向余量，玩家仍需换道配合；
##   高 0.8~1.2 米 < 1.6 米 —— 玩家最大跳跃高度 ≈ 1.92 米，跳得上去但要跳一跳。

## 台阶高度（相对跑道顶面 y=0.5 向上凸起的高度，0.8~1.2 米）。
var height: float = 1.0
## 主题色（由 TrackGenerator 传入，与地图配色协调），用于顶面发光边缘条。
var accent: Color = Color(0.1, 0.8, 0.9)

## 底面沉入跑道面的深度（米）：避免台阶底面与跑道顶面完全共面而产生闪烁。
const BASE_SINK: float = 0.1

func _ready() -> void:
	_build()

## 构建外观与碰撞体。
## 碰撞盒顶面恰好落在 0.5 + height，底面沉入跑道 0.1 米。
func _build() -> void:
	var w: float = TrackConfig.STEP_WIDTH
	var d: float = TrackConfig.STEP_DEPTH
	var box_h: float = height + BASE_SINK
	var center_y: float = 0.5 + height - box_h / 2.0

	# 碰撞体：玩家可以站上去（这是台阶与障碍的本质区别 —— 必须有碰撞体）。
	var col := CollisionShape3D.new()
	col.name = "Col"
	var shape := BoxShape3D.new()
	shape.size = Vector3(w, box_h, d)
	col.shape = shape
	col.position = Vector3(0.0, center_y, 0.0)
	add_child(col)

	# 主体网格
	var body := MeshInstance3D.new()
	body.name = "Body"
	var bm := BoxMesh.new()
	bm.size = Vector3(w, box_h, d)
	body.mesh = bm
	body.position = Vector3(0.0, center_y, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.44, 0.46, 0.55)
	mat.roughness = 0.85
	body.material_override = mat
	add_child(body)

	# 顶面发光边缘条：提示「这里有台阶，可以站上去」。
	var edge := MeshInstance3D.new()
	edge.name = "Edge"
	var em := BoxMesh.new()
	em.size = Vector3(w + 0.14, 0.09, d + 0.14)
	edge.mesh = em
	edge.position = Vector3(0.0, 0.5 + height + 0.03, 0.0)
	var emat := StandardMaterial3D.new()
	emat.albedo_color = accent
	emat.emission = accent
	emat.emission_energy = 1.0
	emat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	edge.material_override = emat
	add_child(edge)
