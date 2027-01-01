class_name EraModApi
extends RefCounted

## 传给 L3 GDScript Mod 入口 mod_init(api) 的安全操作接口。

var mod_id: String = ""
var ctx = null
var manager = null


func _init(p_mod_id: String, p_ctx, p_manager) -> void:
	mod_id = p_mod_id
	ctx = p_ctx
	manager = p_manager


## 注册钩子，来源自动记为当前 Mod ID；Mod 卸载时全部自动注销，不留悬挂回调。
func on(hook_name: String, cb: Callable, priority: int = 0) -> void:
	ctx.hooks.register_hook(hook_name, cb, priority, mod_id)


func emit_event(hook_name: String, payload: Dictionary = {}) -> void:
	ctx.hooks.emit_event(hook_name, payload)


func filter(hook_name: String, value: Variant, context: Dictionary = {}) -> Variant:
	return ctx.hooks.filter(hook_name, value, context)


func get_data(table_name: String, default_value: Variant = null) -> Variant:
	return manager.get_l1_table(table_name, default_value)


## 跨读档保留的 Mod 私有存档分片（Mod 被禁用再重新开启时分片仍在）
func state_slice() -> Dictionary:
	return ctx.game.get_mod_slice(mod_id, true)


func config() -> Dictionary:
	return manager.get_mod_config(mod_id)
