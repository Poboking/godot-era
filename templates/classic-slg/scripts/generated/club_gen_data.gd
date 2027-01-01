# 由 tools/gen_era_data.gd 自动生成，请勿手改。改数值请编辑 CSV 后重新运行生成命令。
extends RefCounted

static func get_table(table_name: String) -> Variant:
	match table_name:
		"ACTIONS": return ACTIONS
		"CHARACTERS": return CHARACTERS
		"ITEMS": return ITEMS
	return null

static func row(table_name: String, id: String) -> Dictionary:
	var t: Variant = get_table(table_name)
	if t is Dictionary:
		var v: Variant = (t as Dictionary).get(id, {})
		return v if v is Dictionary else {}
	return {}

const ACTIONS = {
	"study": { "id": "study", "name": "一起自习", "energy_cost": 15, "affection_gain": 6, "exp_gain": 10, "juel_gain": 4, "desc": "安静并排看书写作业，聊彼此喜欢的题材。" },
	"run": { "id": "run", "name": "晨练陪跑", "energy_cost": 20, "affection_gain": 6, "exp_gain": 12, "juel_gain": 5, "desc": "绕着操场慢跑几圈，互相喊加油。" },
	"cook": { "id": "cook", "name": "社团茶点制作", "energy_cost": 18, "affection_gain": 9, "exp_gain": 9, "juel_gain": 5, "desc": "在活动室小厨房试做曲奇和红茶。" },
	"movie": { "id": "movie", "name": "看社团老电影", "energy_cost": 12, "affection_gain": 8, "exp_gain": 6, "juel_gain": 4, "desc": "把投影仪搬出来看一部经典老片。" },
}
const ACTIONS_ORDER := ["study", "run", "cook", "movie"]

const CHARACTERS = {
	"mio": { "id": "mio", "name": "澪", "title": "文学部长", "desc": "冷静内敛的爱书人，课余喜欢读推理小说。", "level": 1, "juel": 20, "energy": 100, "max_energy": 100, "affection": 10, "mood": 60, "abl_study": 2, "abl_sport": 1, "abl_cook": 1 },
	"sora": { "id": "sora", "name": "空", "title": "田径部外援", "desc": "阳光直率的行动派，放学后常在操场加练。", "level": 1, "juel": 20, "energy": 110, "max_energy": 110, "affection": 15, "mood": 70, "abl_study": 1, "abl_sport": 2, "abl_cook": 1 },
}
const CHARACTERS_ORDER := ["mio", "sora"]

const ITEMS = {
	"tea": { "id": "tea", "name": "热红茶", "price": 80, "affection_effect": 6, "energy_effect": 20, "desc": "活动室常备的红茶，暖暖身子恢复体力。" },
	"book": { "id": "book", "name": "精装推理文库本", "price": 200, "affection_effect": 18, "energy_effect": 0, "desc": "送给爱书人的好书，好感大幅提升。" },
	"medal": { "id": "medal", "name": "社团纪念徽章", "price": 320, "affection_effect": 24, "energy_effect": 5, "desc": "刻着社团徽章的纪念章。" },
	"ticket": { "id": "ticket", "name": "祭典双人票", "price": 480, "affection_effect": 35, "energy_effect": 10, "desc": "夏日祭特别门票，适合邀约出游。" },
}
const ITEMS_ORDER := ["tea", "book", "medal", "ticket"]

