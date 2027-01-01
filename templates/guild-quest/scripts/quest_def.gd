class_name GuildQuestDef
extends Resource

## 委托静态定义（只读 .tres）；运行时的报酬过滤与 Mod 合并结果只用于当次结算，不写回 .tres。

@export var id: String = ""
@export var title: String = ""
@export_multiline var description: String = ""
@export var recommended_power: int = 20
@export var reward_gold: int = 100
@export var renown_gain: int = 2
@export var fatigue_cost: int = 12
