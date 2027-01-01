extends SceneTree

## L2 WASM 沙箱冒烟：在原版 Godot 上验证干净回退（exit 0），在含 EraModSandbox 的自定义 Godot 上验证完整沙箱（exit 0）。
## 运行：godot --headless --path <repo_root> -s res://tests/l2_wasm_smoke.gd

const FIXTURE_DIR := "res://tests/fixtures/mods"
const MOD_ID := "godot.test_hello"

var failures := 0
var checks := 0


func check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("[PASS] ", label)
	else:
		failures += 1
		printerr("[FAIL] ", label)


func _init() -> void:
	var has_class := ClassDB.class_exists("EraModSandbox")
	var ctx := EraContext.new()
	var mm := EraModManager.new()
	mm.mods_dir = "user://nonexistent_base_mods"
	mm.extra_mod_dirs = [FIXTURE_DIR]
	mm.set_enabled(MOD_ID, true)
	mm.load_enabled(ctx, [MOD_ID])

	if not has_class:
		check(mm.loaded_mods.has(MOD_ID), "原版无模块：Mod 仍进入已装载表（L1/元数据保留）")
		var r: Dictionary = mm.call_mod_hook(MOD_ID, "ping")
		check(not bool(r["ok"]), "原版无模块：call_mod_hook 干净返回 ok=false")
		var notes_joined := " ".join(mm.load_notes)
		check(notes_joined.contains("已跳过沙箱"), "原版无模块：load_notes 记录跳过原因")
		mm.unload_all(ctx)
		check(mm.loaded_mods.is_empty(), "原版无模块：unload_all 清理")
		print("L2 WASM smoke (vanilla fallback) checks=%d failures=%d" % [checks, failures])
		quit(0 if failures == 0 else 1)
		return

	# 自定义模块路径：直接 C++ 接口 + 管理器集成
	var sandbox = ClassDB.instantiate("EraModSandbox")
	check(bool(sandbox.is_available()), "EraModSandbox 实例可用")
	check(int(sandbox.get_abi_version()) == 1, "ABI 版本为 1")

	var gen: int = sandbox.load_from_dir("res://tests/fixtures/mods/l2-hello")
	check(gen > 0, "load_from_dir 装载成功（gen=%d）" % gen)
	var pong: String = sandbox.call_hook_text(MOD_ID, "ping", "")
	check(pong == "pong" and bool(sandbox.is_last_call_ok()), "ping 返回 pong（output=%s）" % pong)
	check(int(sandbox.get_last_fuel_used()) > 0 and int(sandbox.get_last_commands_applied()) >= 1, "燃料统计>0 且事务命令已提交")

	var snap: PackedByteArray = sandbox.snapshot_payload(MOD_ID)
	check(snap.size() > 0, "导出 WASM 私有快照字节非空")

	var bad_hook: String = sandbox.call_hook_text(MOD_ID, "not_declared_hook", "")
	check(bad_hook == "" and not bool(sandbox.is_last_call_ok()), "未声明 hook 失败返回空串且 ok=false")
	check(bool(sandbox.get_last_error().length() > 0) and bool(sandbox.is_loaded(MOD_ID)), "未声明 hook 错误可读且实例未毒化")

	# 坏 manifest（abi_version 错误）拒载且不崩
	var bad_dir := "user://l2_bad_mod_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(bad_dir)
	var bad_manifest := {
		"id": "godot.bad_abi", "version": "1.0.0", "abi_version": 999, "state_schema": 1,
		"hooks": ["ping"], "wasm": "mod.wasm",
	}
	var bf := FileAccess.open(bad_dir.path_join("era.mod.json"), FileAccess.WRITE)
	bf.store_string(JSON.stringify(bad_manifest))
	bf.close()
	DirAccess.copy_absolute(ProjectSettings.globalize_path(FIXTURE_DIR + "/l2-hello/mod.wasm"), ProjectSettings.globalize_path(bad_dir + "/mod.wasm"))
	check(int(sandbox.load_from_dir(bad_dir)) == 0 and str(sandbox.get_last_error()).length() > 0, "错误 abi_version 拒载且返回可读错误")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bad_dir + "/mod.wasm"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bad_dir + "/era.mod.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bad_dir))

	# 通过 EraModManager 调用与快照往返恢复（restore_from_dir 重新装载同一 Mod）
	var r_ok: Dictionary = mm.call_mod_hook(MOD_ID, "ping")
	check(bool(r_ok["ok"]) and str(r_ok["output"]) == "pong", "EraModManager.call_mod_hook 调用成功")
	var states: Dictionary = mm.export_wasm_states()
	check(states.has(MOD_ID) and str(states.get(MOD_ID, "")).length() > 0, "EraModManager.export_wasm_states 导出快照")
	if states.has(MOD_ID):
		var rr: Dictionary = mm.restore_wasm_state(MOD_ID, str(states[MOD_ID]))
		check(bool(rr["ok"]) and int(rr.get("generation", 0)) > gen, "EraModManager.restore_wasm_state 快照恢复并升代际")
		check(mm.call_mod_hook(MOD_ID, "ping")["output"] == "pong", "快照恢复后仍可正常执行 ping")
	else:
		check(false, "EraModManager.restore_wasm_state 快照恢复并升代际")
		check(false, "快照恢复后仍可正常执行 ping")

	sandbox.close()
	mm.unload_all(ctx)
	check(mm.loaded_mods.is_empty(), "卸载全部后清空 loaded_mods")
	print("L2 WASM smoke (custom module) checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
