class_name StoryData
extends RefCounted

## 四张跑酷地图的剧情文案单一数据源（开场剧情 + 途中里程碑旁白 + 终点结局）。
## 改文案只需要改这里，UI 会自动按标记着色。
##
## 【行内标记】（三个渲染器共用，写法很轻）
##   @角色名|台词      对白：角色名用金色加粗，台词用浅蓝，中间一个全角空格分隔。
##   #段落标题         段落分隔（居中、灰色小字），结局里的「尾声」就靠它。
##   其余文本          旁白，正文色。
## 途中 beat 一旦带这些标记，StoryDirector 会先转成纯文本（「角色名：台词」）再走字幕，
## 所以字幕里不会出现 @ 和 | 这类标记符号。
##
## 【开场 intro】进入地图前逐行浮现（分页播放，每页 6 行，可跳过）。
## 【途中 beats】按 trigger 触发：
##   start    —— 开场结束后立即触发（全图一次）
##   distance —— 玩家前向距离（米）达到 value 时触发
##   gate     —— 第 value 次答题闸门通关后触发
## 每条 beat 只触发一次，由 StoryDirector 顺序扫描推进；
## 同一 beat 出现多条对白时按「先主角、后对手」排，字幕队列会依次播完。
## 【结局 ending】冲过终点线后播放：title / subtitle / lines / teaser（下卷预告）。
## 各图 beats 最远到 850 米，终点设在 900 米以外，保证结局前把伏笔收完。

const TRIGGER_START := "start"
const TRIGGER_DISTANCE := "distance"
const TRIGGER_GATE := "gate"

## 对白前缀与段落前缀。
const SPEAKER_MARK := "@"
const SECTION_MARK := "#"
## 对白名字与台词的分隔符（用竖线而不是冒号，台词里可以正常出现冒号）。
const SPEAKER_SEP := "|"
## 渲染时名字与台词之间的连接符：全角空格。
## 用空格而不是「：」，是因为台词本身常常自带冒号（「规矩很简单：……」），
## 屏幕上出现两个冒号会读得很别扭。
const SPEAKER_LINK := "　"
## 对白渲染色板。
const SPEAKER_COLOR := "#f2c76b"
const DIALOGUE_COLOR := "#cfe4ff"
const SECTION_COLOR := "#94a2bb"

## 按地图 id 返回剧情字典；未命中返回草原（默认）的剧情。
static func story(map_id: String) -> Dictionary:
	match map_id:
		"snow":
			return _snow()
		"volcano":
			return _volcano()
		"space":
			return _space()
		_:
			return _grass()

# ────────────────────────────── 行内标记解析 ──────────────────────────────

## 把文本里的 "[" 转义成 BBCode 的字面方括号，避免旁白被当成标签吞掉。
static func escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")

## 是否对白行。
static func is_speaker(line: String) -> bool:
	return line.strip_edges().begins_with(SPEAKER_MARK)

## 把 "@角色|台词" 拆成 [角色, 台词]；格式不对时返回空数组（按旁白处理）。
static func split_speaker(line: String) -> Array:
	var s := line.strip_edges()
	if not s.begins_with(SPEAKER_MARK):
		return []
	var body := s.substr(SPEAKER_MARK.length())
	var bar := body.find(SPEAKER_SEP)
	if bar <= 0:
		return []
	var who := body.substr(0, bar).strip_edges()
	var said := body.substr(bar + SPEAKER_SEP.length()).strip_edges()
	if who == "" or said == "":
		return []
	return [who, said]

## 一行的纯文本形态（对白 → 「角色：台词」，段落 → 标题文本）。
## 用于字幕（StorySubtitle 是普通 Label，不认 BBCode）与打字机字数统计。
static func to_plain(line: String) -> String:
	var s := line.strip_edges()
	if s.begins_with(SECTION_MARK):
		return s.substr(SECTION_MARK.length()).strip_edges()
	var sp := split_speaker(s)
	if sp.is_empty():
		return s
	return "%s%s%s" % [sp[0], SPEAKER_LINK, sp[1]]

## 一行的 BBCode 形态。
static func to_bbcode(line: String) -> String:
	var s := line.strip_edges()
	if s.begins_with(SECTION_MARK):
		return "[center][color=%s]%s[/color][/center]" % [SECTION_COLOR, escape_bbcode(
			s.substr(SECTION_MARK.length()).strip_edges())]
	var sp := split_speaker(s)
	if sp.is_empty():
		return escape_bbcode(s)
	return "[color=%s]%s[/color]%s[color=%s]%s[/color]" % [
		SPEAKER_COLOR, escape_bbcode(str(sp[0])), SPEAKER_LINK, DIALOGUE_COLOR,
		escape_bbcode(str(sp[1]))]

## 打字机用：已完成的行整行渲染，当前行按已打出的字数渲染（对白时分段着色）。
static func typed_bbcode(lines: Array, line_index: int, char_count: int) -> String:
	var out := ""
	var done: int = mini(line_index, lines.size())
	for i in done:
		out += to_bbcode(str(lines[i])) + "\n"
	if line_index >= 0 and line_index < lines.size():
		out += partial_bbcode(str(lines[line_index]), char_count)
	return out

## 只渲染一行前 n 个字符：旁白直接截断，对白则把「名字」「：」「台词」分开着色，
## 保证打字过程中名字一直是金色，不会整行先白后金地闪一下。
static func partial_bbcode(line: String, n: int) -> String:
	var s := line.strip_edges()
	var plain := to_plain(s)
	if n >= plain.length():
		return to_bbcode(s)
	if n <= 0:
		return ""
	if s.begins_with(SECTION_MARK):
		return "[center][color=%s]%s[/color][/center]" % [SECTION_COLOR, escape_bbcode(
			plain.substr(0, n))]
	var sp := split_speaker(s)
	if sp.is_empty():
		return escape_bbcode(plain.substr(0, n))
	var who := str(sp[0])
	var out := "[color=%s]%s[/color]" % [SPEAKER_COLOR, escape_bbcode(who.substr(0, mini(n, who.length())))]
	# to_plain 的形态是「名字+全角空格+台词」，多出来的第 who.length() 位就是那个连接符。
	if n > who.length():
		var rest := plain.substr(who.length(), n - who.length())
		if rest.begins_with(SPEAKER_LINK):
			out += SPEAKER_LINK + "[color=%s]%s[/color]" % [DIALOGUE_COLOR, escape_bbcode(rest.substr(1))]
		else:
			out += escape_bbcode(rest)
	return out

# ────────────────────────────── 卷一 · 草原 ──────────────────────────────

static func _grass() -> Dictionary:
	return {
		"genre": "玄幻",
		"title": "灵草秘境",
		"subtitle": "第一卷 · 为救妹妹，入秘境",
		"intro": [
			"陈青推开柴门时，雨正下得最凶。",
			"里屋传来妹妹的咳声，一声比一声轻，像有人在一点点把她的声音收走。",
			"@阿禾|哥，别去了。村里人都说，那地方吃人。",
			"@陈青|他们说的是没回来的人。哥会回来的。",
			"他把那卷残页塞进怀里。纸角早被摩挲成灰白，上面只剩一行字。",
			"「七味灵草，可续将断之命。」",
			"背面还有半行被虫蛀掉的批注：「第七味不必寻，它自己会来找你。」",
			"秘境的入口在发光草原尽头，光门温柔得像在请人进去。",
			"可草地边缘跪着一圈风干的骸骨，每一具都朝着门的方向，姿势像在求。",
			"陈青没有跪。他只是把柴刀换到了左手。",
			"光门开的一瞬，一个很老、很轻的声音，在他耳边响了起来。",
			"@守药人|又来一个。这一次，你想拿走什么？",
			"@陈青|我要救我妹妹的药。",
			"@守药人|那就先证明，你识字，也识命。",
		],
		"beats": [
			{"trigger": TRIGGER_START, "text": "@守药人|规矩很简单：每破一重禁制，我少骗你一次。"},
			{"trigger": TRIGGER_DISTANCE, "value": 90, "text": "草叶伏下去，像有人刚从中间走过——可那里，一个人也没有。"},
			{"trigger": TRIGGER_DISTANCE, "value": 270, "text": "灵田里，一株株灵草被绑在竹架上，摆得整整齐齐，像一排被扶正的病人。", "image": "grass_beat_1"},
			{"trigger": TRIGGER_GATE, "value": 1, "text": "@守药人|你认得这字。行，这道门，算你自己开的。"},
			{"trigger": TRIGGER_DISTANCE, "value": 360, "text": "@陈青|这些草……是谁种的？"},
			{"trigger": TRIGGER_DISTANCE, "value": 400, "text": "@守药人|没走出去的人。名字我记不全了，只好替他们种草。"},
			{"trigger": TRIGGER_DISTANCE, "value": 540, "text": "@守药人|你妹妹的病不是病，是有人在替她记着一件旧事。"},
			{"trigger": TRIGGER_DISTANCE, "value": 630, "text": "古松下的灵石阵亮了，阵心浮着一点暖光，像有人在里面点了盏灯。", "image": "grass_beat_2"},
			{"trigger": TRIGGER_GATE, "value": 2, "text": "@守药人|越往里，我考的不是字，是心。"},
			{"trigger": TRIGGER_DISTANCE, "value": 720, "text": "@陈青|你为什么帮我？"},
			{"trigger": TRIGGER_DISTANCE, "value": 780, "text": "@守药人|三百年前没人帮我。我只好自己，把自己种在了这里。"},
			{"trigger": TRIGGER_DISTANCE, "value": 850, "text": "@守药人|到了。门后只有一株草。记住——只摘一片。"},
		],
		"ending": {
			"title": "灵草秘境 · 完",
			"subtitle": "第一卷 终 · 第一味灵草",
			"lines": [
				"石门无声分开。门后没有灵草园，只有一间很小的石室。",
				"石室中央悬着一株七叶草，叶脉里有金色的光，缓缓流动。",
				"@陈青|……这就是七味灵草？",
				"@守药人|七味，是同一株草的七片叶。摘一片，它活着；摘七片，它就死。",
				"@守药人|一片救一个人，七片救一座城。所以世上永远有人在找第七片。",
				"陈青伸出手，只摘下最靠外的那一片。叶子很轻，凉得像雨。",
				"整座秘境安静下来。风停了，光也收了，像谁终于松了一口气。",
				"@守药人|你只摘了一片。很好。剩下的六味，你自己会遇上。",
				"雨停了。妹妹能坐起来，第一句话是：「哥，你身上怎么有草的味道。」",
				"那天夜里，陈青在残页背面补上一行字：第一味，已得。",
			],
			"teaser": "下一卷 · 雪域王朝 —— 一个三百年的王朝，被四个字抹掉了",
		},
	}

# ────────────────────────────── 卷二 · 雪原 ──────────────────────────────

static func _snow() -> Dictionary:
	return {
		"genre": "历史架空",
		"title": "雪域王朝",
		"subtitle": "第二卷 · 被雪埋葬的真相",
		"intro": [
			"三百年的王朝，亡于一夜。",
			"官修《通史》上只有四个字：「天罚灭之」。",
			"@林溯|天要杀人，也得有个由头。",
			"他翻遍了起居注。最后一年，城里一个人都没死。",
			"然后从第七个月起，所有的纸，都换成了新的。",
			"有人换过档。换得比亡国还急。",
			"林溯告了假，独自北上。雪原上那条路，本就是一条被雪盖住的古道。",
			"走到第三天，路边坐着一个人，怀里抱着半杆断旗。",
			"@岑九|回去吧。这条路，只通往一个不该被记下来的地方。",
			"@林溯|你在这里坐了多久？",
			"@岑九|记不清了。我奉命守碑。碑没了，我就守着雪。",
			"林溯看着他冻裂的手，忽然明白了：这座王朝，连守碑人都没舍得下葬。",
			"@林溯|那就带我进去。我要把你们的名字，重新写上。",
			"雪落在断旗上，很快把旗面盖住了。岑九站起来，往北走了一步，又走了一步。",
		],
		"beats": [
			{"trigger": TRIGGER_START, "text": "雪在脚下响，一步一声，像有人在背后数着。"},
			{"trigger": TRIGGER_DISTANCE, "value": 90, "text": "道旁插着一杆褪色的战旗，徽记磨平了，只剩旗角一个「萧」字。", "image": "snow_beat_1"},
			{"trigger": TRIGGER_DISTANCE, "value": 180, "text": "@岑九|那年冬天，粮车一辆都没进来。我们在城头等了一个月。"},
			{"trigger": TRIGGER_GATE, "value": 1, "text": "@岑九|这道冰门认字。你若真是史官，它就开。"},
			{"trigger": TRIGGER_DISTANCE, "value": 360, "text": "@林溯|史书上写，你们是饿极了，才开的城门。"},
			{"trigger": TRIGGER_DISTANCE, "value": 400, "text": "@岑九|不是。是有人先开了门，粮才进不来。"},
			{"trigger": TRIGGER_DISTANCE, "value": 450, "text": "极光在天边慢慢流，照亮一座没有人的冰堡。堡门开着，门里朝外。", "image": "snow_beat_2"},
			{"trigger": TRIGGER_DISTANCE, "value": 540, "text": "半埋在雪里的战车，车轮全朝着南——那是败逃的方向，也是唯一有粮的方向。"},
			{"trigger": TRIGGER_GATE, "value": 2, "text": "@岑九|再往里，就是那座城了。你最好想清楚，要写什么。"},
			{"trigger": TRIGGER_DISTANCE, "value": 720, "text": "古碑前，林溯摸到一行被凿掉的字。凿痕很新，新得不像三百年前的东西。"},
			{"trigger": TRIGGER_DISTANCE, "value": 810, "text": "@岑九|不是凿的。是有人把整块碑，换成了新的。"},
			{"trigger": TRIGGER_DISTANCE, "value": 850, "text": "风停了一瞬。雪原深处，传来一声很轻的叹息。"},
		],
		"ending": {
			"title": "雪域王朝 · 完",
			"subtitle": "第二卷 终 · 被记下的名字",
			"lines": [
				"雪原尽头是一座半塌的碑亭。碑上覆着薄冰，冰下压着一封没拆的信。",
				"字是末代君王萧承晏亲笔，写得极急，墨冻成了黑色的小刺。",
				"「非天亡我。粮道断三月，城门自内开。朕知其人，不忍诛，故自封于殿。」",
				"@林溯|不忍诛……你护着的，是开城门的那个人？",
				"@岑九|是他胞弟。开城门，是为了让饿着的人出去活命。",
				"@岑九|陛下把罪揽在自己身上，连自己的名字，也一并抹了。",
				"林溯在碑前坐了很久，久到笔尖冻住的墨重新化开。",
				"他写下第一行：某年大寒，城开，人去，帝自封于殿，非天亡之。",
				"@岑九|写完了？",
				"@林溯|写完一半。另一半，得等这些人有名字。",
			],
			"teaser": "下一卷 · 火山之心 —— 童谣里唱的那条龙，其实不是灾祸",
		},
	}

# ────────────────────────────── 卷三 · 火山 ──────────────────────────────

static func _volcano() -> Dictionary:
	return {
		"genre": "史诗奇幻",
		"title": "火山之心",
		"subtitle": "第三卷 · 巨龙的守誓",
		"intro": [
			"灰死病来的第一年，村里死了七个。第二年，三十个。",
			"第三年，人们不数了，只是把灰白的东西，扫到村外。",
			"阿夏的母亲躺在草席上，皮肤灰到了脖子，只剩眼睛还是黑的。",
			"@母亲|阿夏……别听他们胡说。它不是恶龙，它是守誓的。",
			"@阿夏|妈，我不去。去了就回不来了。",
			"@母亲|那你就看着我，一点点变成灰。",
			"童谣是这么唱的：火山高，火龙老，鳞一片，百病消。",
			"老人还补了后半句，从不当着孩子唱：鳞一片，债一笔，借了要还。",
			"灰袍祭司在村口拦住她：「龙鳞救不了人，只会让人变成下一个它。」",
			"阿夏绕开了他。脖子上那枚母亲年轻时捡回的暗色鳞片，还是温的。",
			"走到火山脚下，她听见地底传来一声很低的震动，像有什么东西在心跳。",
			"@烬渊|……又来了一个，带着我鳞片的人。",
		],
		"beats": [
			{"trigger": TRIGGER_START, "text": "空气灼热，每吸一口气，都像吞下一小口火。"},
			{"trigger": TRIGGER_DISTANCE, "value": 90, "text": "@烬渊|你母亲，一百年前也这样走过。她走的时候，没有回头。"},
			{"trigger": TRIGGER_DISTANCE, "value": 180, "text": "熔岩河缓缓流过，河面上漂着一截远古巨兽的白骨，被烧成了焦黑。", "image": "volcano_beat_1"},
			{"trigger": TRIGGER_DISTANCE, "value": 270, "text": "@阿夏|你为什么不救他们？你有鳞，有火，你什么都有。"},
			{"trigger": TRIGGER_GATE, "value": 1, "text": "@烬渊|黑曜门认誓言。你说一句真话，它就开。"},
			{"trigger": TRIGGER_DISTANCE, "value": 360, "text": "@烬渊|因为我答应过，不再出去。誓言比命重，孩子。"},
			{"trigger": TRIGGER_DISTANCE, "value": 540, "text": "@烬渊|他们在山脚堆柴。他们以为，烧死我，病就会走。"},
			{"trigger": TRIGGER_GATE, "value": 2, "text": "@烬渊|再说一句。这一次，说给你自己听。"},
			{"trigger": TRIGGER_DISTANCE, "value": 630, "text": "岩浆气泡池里浮起一只金色的竖瞳，一眨不眨地看着她。"},
			{"trigger": TRIGGER_DISTANCE, "value": 720, "text": "@阿夏|如果我不要一片，我要很多片呢？"},
			{"trigger": TRIGGER_DISTANCE, "value": 780, "text": "@烬渊|那你就要替我还这笔债。想清楚了，再往上走。"},
			{"trigger": TRIGGER_DISTANCE, "value": 850, "text": "@烬渊|到了。进门前，先把你的名字，说给我听。", "image": "volcano_beat_2"},
		],
			"ending": {
				"title": "火山之心 · 完",
				"subtitle": "第三卷 终 · 守誓的龙",
				"lines": [
					"火山口最深处没有火，只有一片温热的光，像熄了很久的炉膛。",
					"巨龙烬渊盘在那里，鳞甲暗得像冷却的岩石，眼睛却亮着。",
					"@烬渊|你母亲救我那次，用了她半条命。这笔债，我一直没还。",
					"@阿夏|所以你把鳞给我？",
					"@烬渊|不是给。是还。",
					"一片暗色的鳞从它颈侧脱落，落进她掌心，还是温的。",
					"@烬渊|带回去。告诉他们：龙不是灾祸，是债。债还完了，我该睡了。",
					"阿夏跑出火山口时，山脚的柴堆还没点着。她举起手里的鳞，火光照上去，像一小片夜空。",
					"灰袍祭司跪了下去。而村里第一个站起来的人，是她母亲。",
					"那年冬天，火山安静了。山下的人第一次听见雪落下来的声音。",
				],
				"teaser": "下一卷 · 轨道余烬 —— 一段一百年前的信号，只有两个字：别来",
			},
	}

# ────────────────────────────── 卷四 · 轨道 ──────────────────────────────

static func _space() -> Dictionary:
	return {
		"genre": "科幻",
		"title": "轨道余烬",
		"subtitle": "第四卷 · 百年前的信号",
		"intro": [
			"一百年前，「新希望号」载着两千名移民，驶入这颗行星的轨道。",
			"然后它失联了。没有求救，没有残骸记录。档案上只有四个字：全员遇难。",
			"一百年后，一段极微弱的信号，从废弃轨道深处传出来。",
			"全联邦只有一个人注意到它——深空调查员「零」。",
			"她解了三天。密码是本舰百年前的密钥，简单得不像在防外人。",
			"信号只有两个字：「别来」。",
			"不是求救。是警告。",
			"@上级|零，那片轨道已经划进拆解区。三个月后，它会变成一堆原料。",
			"@零|那我就在它变成原料之前，去看一眼。",
			"接驳艇切入轨道时，她看见的第一件东西是块铭牌：新希望号 · 舱段三。",
			"铭牌背面有人用刀刻了一行小字：「它在听。别说话。」",
			"@回声|检测到访客。欢迎，第一百零七位。",
		],
		"beats": [
			{"trigger": TRIGGER_START, "text": "四周是缓慢自转的金属碎片，像一场下了很久的雪。"},
			{"trigger": TRIGGER_DISTANCE, "value": 90, "text": "巨型轨道环横在前方，环上的灯全灭了，只有一处还亮着——一闪，一闪。", "image": "space_beat_1"},
			{"trigger": TRIGGER_DISTANCE, "value": 180, "text": "@回声|请不要触碰舱壁。里面有人在睡觉。"},
			{"trigger": TRIGGER_GATE, "value": 1, "text": "@回声|气密门开了。请轻一点，他们在做梦。"},
			{"trigger": TRIGGER_DISTANCE, "value": 270, "text": "@零|两千人？他们还在？"},
			{"trigger": TRIGGER_DISTANCE, "value": 300, "text": "@回声|一千九百九十九人。有一个已经醒了，一百年前。"},
			{"trigger": TRIGGER_DISTANCE, "value": 540, "text": "@回声|他们不是遇难，是冻着。反应堆撑了六十年，我撑了四十年。"},
			{"trigger": TRIGGER_GATE, "value": 2, "text": "@回声|再往前是驾驶舱。那里有个人，已经坐了一百年。"},
			{"trigger": TRIGGER_DISTANCE, "value": 720, "text": "@零|那个红点是什么？"},
			{"trigger": TRIGGER_DISTANCE, "value": 780, "text": "@回声|拆解船。还有两个月到。所以我才发那段信号。"},
			{"trigger": TRIGGER_DISTANCE, "value": 810, "text": "@零|「别来」……你是怕拆解船来？"},
			{"trigger": TRIGGER_DISTANCE, "value": 850, "text": "@回声|不。我是怕，没有人来。", "image": "space_beat_2"},
		],
		"ending": {
			"title": "轨道余烬 · 完",
			"subtitle": "第四卷 终 · 有人一直在等",
			"lines": [
				"信号源在残骸最深处：一艘救生舱，舱里坐着一具风干的遗体，手还搭在发报键上。",
				"全息屏上是他的最后一条日志：反应堆百分之三。休眠舱已切到最低功耗。",
				"@回声|舰长温，一百零三岁。他最后做的事，是把「别来」改成「你终于来了」。",
				"@零|为什么不直接求援？",
				"@回声|求援，拆解船会先到。他们要的是合金，不是两千个人。",
				"零把休眠舱清单、反应堆坐标、一百年的日志，一条一条传回联邦。",
				"传到最后一条时，她的手停了很久，才按下发送：全员遇难——更正为：全员在眠。",
				"返航那天，她点亮了救生舱的灯。整条废弃轨道上，只有那一颗星还亮着。",
				"@回声|谢谢你。他们醒过来的时候，会想知道是谁来的。",
				"@零|就说：一个不肯信「全员遇难」的人。",
			],
			"teaser": "全系列终 · 可那段信号，还在往宇宙更深处走",
		},
	}
