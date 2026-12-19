extends Node

## 全局事件总线：用于跨场景/跨节点的解耦通信。
## 仅声明信号，不保存任何状态。状态集中在 GameManager 中。

## 得分变化。[param new_score] 为最新总分。
signal score_changed(new_score: int)

## 生命变化。[param new_health] 为最新生命值。
signal health_changed(new_health: int)

## 玩家实际回复生命。[param amount] 为实际回复量（满血消耗回血道具时为 0 且不会发出）。
signal player_healed(amount: int)

## 游戏结束。
signal game_over

## 宝箱请求答题。[param question] 为抽中的题目，[param chest] 为触发宝箱。
signal quiz_opened(question: QuestionData, chest: Chest)

## 答题闸门请求答题。[param question] 为抽中的题目，[param gate] 为触发闸门。
signal gate_quiz_opened(question: QuestionData, gate: QuizGate)

## 闸门已开启放行（供主场景释放对玩家的阻挡）。
signal gate_cleared(gate: QuizGate)

## 答题面板关闭。
signal quiz_closed

## 宝箱成功开启。[param rarity] 等级，[param reward] 奖励分数。
signal chest_opened(rarity: String, reward: int)

## 玩家撞击障碍。[param label] 为障碍名称（如「高栏」），[param damage] 为该障碍的伤害值。
signal player_hit(label: String, damage: int)

## 触屏/虚拟摇杆：请求向左移动一条道。
signal ui_move_left

## 触屏/虚拟摇杆：请求向右移动一条道。
signal ui_move_right

## 触屏/虚拟按钮：请求跳跃。
signal ui_jump

## 触屏/虚拟摇杆：纵向前进输入。[param value] 范围 -1.0（后退）~ 1.0（全速前进），0 表示无输入（停）。
signal ui_forward(value: float)

## 背包内容变化。[param inv] 为最新背包字典（id(String) -> count(int)）。
signal inventory_changed(inv: Dictionary)

## 道具使用结果。[param id] 道具 id，[param ok] 是否成功使用。
signal item_used(id: String, ok: bool)

## 获得道具（如宝箱掉落）。[param id] 为道具 id。
signal item_obtained(id: String)

## 历史最高分刷新。[param best] 为最新最高分。
signal best_changed(best: int)

## 玩家实际受到伤害。[param amount] 为实际扣血量（被护盾抵挡或处于受击冷却时为 0）。
signal player_damaged(amount: int)

## 玩家的护盾抵挡了一次伤害。
signal player_blocked

## 生命上限变化。[param max_hp] 为新的生命上限。
signal health_max_changed(max_hp: int)

## 无敌护罩状态变化。[param active] 为 true 表示无敌生效中。
signal godmode_changed(active: bool)

## 无敌护罩抵挡了一次伤害（不扣血、不闪红，仅给出提示）。
signal godmode_blocked

## 时间缓速状态变化。[param active] 为 true 表示缓速生效中。
signal slowtime_changed(active: bool)

## 爆裂符引爆完成。[param count] 为本次炸毁的障碍数量。
signal bomb_detonated(count: int)

## 幸运星生效：本次宝箱无视原等级，直接按史诗级奖励结算。
signal lucky_chest

## 护盾层数变化。[param charges] 为最新剩余层数。
signal shield_charges_changed(charges: int)

## 虚拟摇杆横向连续输入（平台跳跃模式全向移动用），范围 -1.0 ~ 1.0。
signal ui_move_x(value: float)
## 平台跳跃：到达/激活还原点。
signal platform_checkpoint(index: int, pos: Vector3)
## 平台跳跃：玩家从还原点复活。
signal platform_respawn(index: int)

## 「I to fly」技能答题请求：需要答对一道题才能起飞。
signal fly_quiz_opened(question: QuestionData)
## 「I to fly」技能答题结果。
signal fly_quiz_result(correct: bool)
## 飞行状态变化（active=是否飞行中，seconds_left=剩余秒数）。
signal fly_state_changed(active: bool, seconds_left: float)
## 飞行技能累计成功次数变化。
signal fly_charge_changed(count: int)
## 玩家花费分数复活成功。
signal game_revived

## 词包提示已激活（pack_id 为词包 id，sheet 为该词包的速查表内容）。
signal wordpack_activated(pack_id: String, sheet: Dictionary)
## 词包提示已消耗（一次答题结束后清除）。
signal wordpack_consumed(pack_id: String)

## 剧情：导演请求显示一条途中字幕。[param duration] 为 0 时由字幕 UI 按文本长度自适应。
signal story_subtitle(text: String, duration: float)
## 剧情：开场剧情播放完毕或已被跳过（用于解冻输入、启动途中旁白）。
signal story_intro_done
## 剧情：某条里程碑 beat 附带插画，请求全屏淡入展示（不冻结游戏）。
## [param image_key] 为图片基名（不含扩展名与目录），如 "grass_beat_1"。
signal story_beat_image(image_key: String)

## 跑酷地图抵达终点线：本局成功结束（冻结画面、结算最高分，并播放结局剧情）。
## 与 game_over（失败结束）互斥：触发后 run_finished 为 true。
signal run_finished
