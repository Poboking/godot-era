extends SceneTree

## 精炼高价值验证集（godot --headless --path . -s res://tests/run_tests.gd）
## 覆盖框架关键架构不变量，同步执行，断言失败计数与退出码严格挂钩。

var passed: int = 0
var failed: int = 0
var _failures: Array = []


func _initialize() -> void:
	print("=== godot-era core verification start ===")

	_test_character_and_rng()
	_report("character deep copy & orphan mod slice & RNG state serialize")
	_test_kojo_compile_errors()
	_report("kojo compiler syntax & closed-world label check")
	_test_kojo_cursor_resume()
	_report("kojo cursor save/restore idempotence & conditions")
	_test_phase_router()
	_report("phase router stack args & flow_epoch invalidation")
	_test_save_atomicity()
	_report("atomic save write, .bak recovery & slot listing")
	_test_mods()
	_report("mod L3 hook lifecycle, orphan slices & profiles")
	_test_legacy_fallback()
	_report("legacy provider graceful fallback on vanilla Godot")
	_test_kojo_dry_run()
	_report("kojo dry run sandbox, label start & condition filter")
	_test_mod_registry()
	_report("mod registry validation, semver filter, hashed dir & safe zip install")
	_test_scene_ui_binding()
	_report("scene-based UI root_ui binding & default .tscn instantiation")

	print("\n=== RESULT: %d passed, %d failed ===" % [passed, failed])
	for f in _failures:
		print("  FAIL -> ", f)
	quit(0 if failed == 0 else 1)


var _stage_before_failed: int = 0

func _report(label_s: String) -> void:
	if failed == _stage_before_failed:
		print("  [PASS] ", label_s)
	else:
		print("  [FAIL] ", label_s)
	_stage_before_failed = failed


func check(cond: bool, msg: String) -> bool:
	if cond:
		passed += 1
		return true
	failed += 1
	_failures.append(msg)
	print("    ASSERT FAIL: ", msg)
	return false


func _json_roundtrip(d: Dictionary) -> Dictionary:
	var s := JSON.stringify(d)
	var j := JSON.new()
	if j.parse(s) != OK or not (j.data is Dictionary):
		return {}
	return j.data


func _test_character_and_rng() -> void:
	var def := EraCharacterDef.new()
	def.id = &"mio"
	def.name = "澪"
	def.base_fields = {"param": {"affection": 10, "energy": 100}, "base": {"juel": 5}}
	def.talents = PackedStringArray(["认真"])
	def.tags = PackedStringArray(["部长"])

	var c1 := EraCharacter.from_def(def)
	var c2 := EraCharacter.from_def(def)
	c1.add_field("param", "affection", 25)
	c1.set_tag("临时标签", true)
	check(c1.num("param", "affection") == 35, "c1 affection = 35")
	check(c2.num("param", "affection") == 10, "c2 原型深拷贝未被污染")
	check(int(def.base_fields["param"]["affection"]) == 10, "只读 def.base_fields 未被修改")
	check(c1.has_talent("认真") and not c1.has_talent("不存在"), "talent 查找")

	var state := EraGameState.new(12345)
	state.set_var("money", 888)
	state.clock["day"] = 7
	state.register_character(c1, "mio")
	state.get_mod_slice("disabled_mod", true)["secret"] = 42
	for i in 5:
		state.rng.randi_range(1, 100000)

	# RNG 序列接续验证
	var expected_seq: Array = []
	var seq_state := EraGameState.new()
	seq_state.deserialize(state.serialize())
	for i in 8:
		expected_seq.append(seq_state.rng.randi_range(1, 1000000))

	var snap: Dictionary = _json_roundtrip(state.serialize())
	var state2 := EraGameState.new()
	state2.deserialize(snap)
	var got_seq: Array = []
	for i in 8:
		got_seq.append(state2.rng.randi_range(1, 1000000))
	check(expected_seq == got_seq, "RNG 跨 JSON 存档往返后随机序列严格接续一致")

	state2.get_mod_slice("disabled_mod", false)["after_load"] = true
	var orphan_before := JSON.stringify(state2.get_mod_slice("disabled_mod", false))
	var orphan_roundtrip := JSON.stringify(_json_roundtrip(state2.serialize()).get("mod_data", {}).get("disabled_mod", {}))
	check(orphan_before == orphan_roundtrip, "孤儿 Mod 分片序列化往返不丢失")
	check(int(state2.get_var("money")) == 888 and state2.get_day() == 7, "全局变量与日期恢复")
	check(state2.order.has("mio") and state2.get_char("mio") != null, "角色注册顺序与对象恢复")
	check(state2.get_char("mio") != c1, "反序列化生成独立角色对象实例")
	state2.get_char("mio").add_field("param", "affection", 100)
	check(c1.num("param", "affection") == 35, "修改读档后实例不影响原实例（深拷贝独立）")


func _test_kojo_compile_errors() -> void:
	var good_text := "\n".join([
		"# 注释行",
		"@label start",
		"蕾米莉亚(微笑)：你好，钱有 {{ money }}",
		"（旁白）：她点了点头。",
		"蕾米莉亚：选一个吧",
		"@choice \"花钱\" -> pay if money >= 100",
		"@choice \"离开\" -> bye",
		"@label pay",
		"@set money = money - 100",
		"@jump end_lbl",
		"@label bye",
		"@label end_lbl",
		"@end",
	])
	var res1: Dictionary = EraKojoCompiler.compile_string(good_text, "g1")
	check(bool(res1["ok"]) and (res1["errors"] as Array).is_empty(), "合法脚本编译通过: " + str(res1["errors"]))
	var r: EraKojoResource = res1["resource"]
	check(r.labels.has("start") and r.labels.has("pay"), "labels 表建立")

	var bad_text := "@choice 没加引号 -> x\n@jump ghost_label\n@unknown_cmd 123"
	var res2: Dictionary = EraKojoCompiler.compile_string(bad_text, "bad")
	var errs2: Array = res2["errors"]
	check(not bool(res2["ok"]) and errs2.size() >= 3, "编译期抓出未闭合选择/不存在标签/未知指令，errors=%s" % str(errs2))


func _test_kojo_cursor_resume() -> void:
	var script_text := "\n".join([
		"@label start",
		"@set local.step = 7",
		"看板娘：初始金币 {{ money }}",
		"@set money = money - 50",
		"@call bump",
		"看板娘(微笑)：扣完 50 还剩 {{ money }}，步数 {{ local.step }}",
		"@choice \"继续扣十\" -> branch_a if money >= 50",
		"@choice \"离开\" -> bye",
		"@label branch_a",
		"@set money = money - 10",
		"看板娘：进入扣十分支",
		"@jump bye",
		"@label bye",
		"看板娘：再见",
		"@end",
	])
	var comp := EraKojoCompiler.compile_string(script_text, "resume_test")
	if not check(bool(comp["ok"]), "resume 脚本编译成功: " + str(comp["errors"])):
		return
	var kres: EraKojoResource = comp["resource"]

	var ctx := EraContext.new()
	ctx.game.set_var("money", 100)
	var call_counter: Array = [0]
	var player := EraKojoPlayer.new(ctx)
	player.register_function("bump", func() -> void: call_counter[0] = int(call_counter[0]) + 1)

	var last_say: Array = []
	var last_choices: Array = []
	player.say_requested.connect(func(line: Dictionary) -> void: last_say.clear(); last_say.append(line))
	player.choices_requested.connect(func(opts: Array) -> void: last_choices.clear(); last_choices.append(opts))

	player.start(kres, "start")
	check(last_say.size() == 1 and str(last_say[0]["text"]) == "初始金币 100", "首行 say 正常呈现与插值: " + str(last_say))

	player.advance()
	check(str(last_say[0]["text"]).contains("扣完 50 还剩 50"), "推进跨过 @set 后停在下一句 say，text=" + str(last_say[0]["text"]))
	player.advance()
	check(player.is_waiting_choice() and last_choices.size() == 1 and last_choices[0].size() == 2, "money=50 满足条件，两个选项都展示，实际=%d" % last_choices[0].size())

	var game_snap := _json_roundtrip(ctx.game.serialize())
	var kojo_snap := _json_roundtrip(player.save_state())
	player.advance()
	check(player.is_waiting_choice(), "choice 行上 advance 不误推进")
	player.choose(1)
	check(str(last_say[0]["text"]) == "再见", "原会话 choose 离开分支")

	# 新建环境读档恢复 choice 行：money=50 不变，bump 调用次数不重复累加
	var ctx2 := EraContext.new()
	ctx2.game.deserialize(game_snap)
	var calls_before: int = int(call_counter[0])
	var p2 := EraKojoPlayer.new(ctx2)
	p2.register_function("bump", func() -> void: call_counter[0] = int(call_counter[0]) + 1)
	var restored_choices: Array = []
	var restored_say: Array = []
	p2.choices_requested.connect(func(opts: Array) -> void: restored_choices.clear(); restored_choices.append_array(opts))
	p2.say_requested.connect(func(line: Dictionary) -> void: restored_say.append(line))
	p2.restore_state(kres, kojo_snap)
	check(p2.is_waiting_choice() and restored_choices.size() == 2, "读档后在原 choice 行重现选项，不重复执行 @set/@call")
	check(int(ctx2.game.get_var("money")) == 50 and int(call_counter[0]) == calls_before, "读档恢复无重复扣款副作用 money=%s" % str(ctx2.game.get_var("money")))

	p2.choose(0)
	check(int(ctx2.game.get_var("money")) == 40 and str(restored_say.back()["text"]).contains("扣十分支"), "读档后继续选择分支并正确扣款到 40，实际 money=%s" % str(ctx2.game.get_var("money")))

	# 条件分支过滤：money=30 时高消费选项隐藏
	var ctx3 := EraContext.new()
	ctx3.game.set_var("money", 30)
	var p3 := EraKojoPlayer.new(ctx3)
	var opts3: Array = []
	p3.choices_requested.connect(func(opts: Array) -> void: opts3.clear(); opts3.append_array(opts))
	p3.restore_state(kres, kojo_snap)
	check(opts3.size() == 1 and str(opts3[0]["text"]) == "离开" and not p3.choose(1), "当前资金不足 50 时条件不满足的选项不展示且越界选择被拒绝")


func _test_phase_router() -> void:
	var ctx := EraContext.new()
	var router := ctx.phases
	var test_script: Script = load("res://tests/test_phase_stub.gd")
	router.register_phase("home", test_script)
	router.register_phase("shop", test_script)

	router.start("home", {})
	router.push("shop", {"page": 2})
	var top := router.current()
	top.on_action("page_up")
	var epoch_before := router.flow_epoch

	var flow_snap := _json_roundtrip(router.serialize())
	router.start("home", {})
	check(router.depth() == 1 and not router.is_epoch_valid(epoch_before), "重开流程后旧 epoch 令牌失效且栈清空")

	var ok := router.restore(flow_snap)
	var cur := router.current()
	check(ok and router.depth() == 2 and cur.phase_id == "shop", "读档恢复整个 Phase 路由栈深度与栈顶阶段")
	check(int(cur.args.get("page", 0)) == 3 and int(cur.get_phase_state().get("marker", 0)) == 30, "子界面局部参数（商店页码）与自定义状态恢复")

	var ep_now := router.flow_epoch
	router.push("home", {})
	router.pop()
	check(router.is_epoch_valid(ep_now), "push/pop 子阶段保持父协程 epoch 有效（便于父阶段 await 子界面结果）")


func _test_save_atomicity() -> void:
	var dir_path := "user://test_saves_%d" % Time.get_ticks_usec()
	var mgr := EraSaveManager.new()
	mgr.save_dir = dir_path

	var st := EraGameState.new(99)
	var ctx := EraContext.new()
	ctx.phases.register_phase("home", load("res://tests/test_phase_stub.gd"))
	ctx.phases.start("home", {"page": 5})
	st.set_var("money", 1234)

	var env1 := mgr.make_envelope(st, ctx.phases)
	env1["meta"]["caption"] = "第一次"
	var e1 := mgr.write_slot("槽位1", env1)
	check(e1 == OK and mgr.has_slot("槽位1"), "首次写档成功")
	var back1 := mgr.read_slot("槽位1")
	check(int(back1.get("state", {}).get("vars", {}).get("money", 0)) == 1234, "读档数据一致")

	st.set_var("money", 2222)
	mgr.write_slot("槽位1", mgr.make_envelope(st, ctx.phases))
	var files: Array = []
	var d := DirAccess.open(dir_path)
	if d != null:
		for fn in d.get_files():
			files.append(str(fn))
	check(files.size() == 1 and files[0].ends_with(".json"), "原子替换后目录仅保留正式 .json 文件，实际=%s" % str(files))
	check(int(mgr.read_slot("槽位1")["state"]["vars"]["money"]) == 2222, "覆盖写后读到最新数据")

	# 手动放置有效 .bak 并损坏主档，验证回滚
	var p1 := mgr.slot_path("槽位1")
	DirAccess.copy_absolute(p1, p1 + ".bak")
	var f := FileAccess.open(p1, FileAccess.WRITE)
	f.store_string("{ broken json")
	f.close()
	var recovered := mgr.read_slot("槽位1")
	check(bool(recovered.get("_recovered_from_backup", false)) and int(recovered["state"]["vars"]["money"]) == 2222, "主档损坏时自动从 .bak 回滚恢复")
	mgr.delete_slot("槽位1")
	DirAccess.remove_absolute(p1 + ".bak")
	DirAccess.remove_absolute(dir_path)


func _test_mods() -> void:
	var mod_root := "user://test_mods_%d" % Time.get_ticks_usec()
	var mod_dir := mod_root.path_join("pack_one")
	DirAccess.make_dir_recursive_absolute(mod_dir)
	DirAccess.make_dir_recursive_absolute(mod_dir.path_join("data"))

	var manifest := {"id": "pack_one", "name": "测试包", "version": "1.0", "priority": 5, "entry": "mod_main.gd"}
	var f1 := FileAccess.open(mod_dir.path_join("era.mod.json"), FileAccess.WRITE)
	f1.store_string(JSON.stringify(manifest))
	f1.close()

	var mod_src := "\n".join([
		"extends RefCounted",
		"var _api = null",
		"func mod_init(api):",
		"\t_api = api",
		"\tapi.on('price_mod', _on_price, 5)",
		"\tapi.on('pack_ping', _on_ping)",
		"\tvar slice: Dictionary = api.ctx.game.get_mod_slice('pack_one', true)",
		"\tslice['init_times'] = int(slice.get('init_times', 0)) + 1",
		"func mod_unload():",
		"\t_api = null",
		"func _on_price(value, _ctx):",
		"\treturn int(value) + 7",
		"func _on_ping(payload):",
		"\tpayload['hit'] = true",
	])
	var f2 := FileAccess.open(mod_dir.path_join("mod_main.gd"), FileAccess.WRITE)
	f2.store_string(mod_src)
	f2.close()

	var f3 := FileAccess.open(mod_dir.path_join("data/rules.json"), FileAccess.WRITE)
	f3.store_string(JSON.stringify({"crit_rate": 0.25, "source": "pack_one"}))
	f3.close()

	var ctx := EraContext.new()
	var mm := EraModManager.new()
	mm.mods_dir = mod_root.path_join("empty_base")
	mm.extra_mod_dirs = [mod_root]
	mm.allow_gdscript_mods = true
	mm.profile_dir = mod_root.path_join("profiles")
	mm.set_enabled("pack_one", true)
	mm.set_mod_config("pack_one", {"difficulty": "hard"})
	mm.load_enabled(ctx)

	check(mm.loaded_mods.size() == 1, "Mod 扫描与加载成功，notes=" + str(mm.load_notes))
	check(int(ctx.hooks.filter("price_mod", 10)) == 17, "L3 Mod 钩子 filter 生效")
	check(float((mm.get_l1_table("rules", {}) as Dictionary).get("crit_rate", 0.0)) == 0.25, "L1 JSON 数据表覆盖读取")

	ctx.game.get_mod_slice("pack_one", true)["custom_val"] = 999
	var snap_state := _json_roundtrip(ctx.game.serialize())
	mm.unload_all(ctx)
	check(int(ctx.hooks.filter("price_mod", 10)) == 10, "Mod 卸载后所有来源钩子自动清理，无悬挂回调")
	ctx.game.deserialize(snap_state)
	var mg := EraSaveManager.new()
	mg.save_dir = mod_root.path_join("saves")
	mg.write_slot("s", mg.make_envelope(ctx.game, ctx.phases))
	var reloaded_state := EraGameState.new()
	reloaded_state.deserialize(mg.read_slot("s")["state"])
	check(int(reloaded_state.get_mod_slice("pack_one", false).get("custom_val", 0)) == 999, "Mod 禁用期间孤儿数据分片跨存档往返完整保留")

	mm.set_enabled("pack_one", true)
	mm.set_mod_config("pack_one", {"difficulty": "nightmare"})
	check(mm.save_profile("夜战整合包") == OK, "保存 Mod Profile")
	mm.set_enabled("pack_one", false)
	mm.set_mod_config("pack_one", {})
	check(mm.load_profile("夜战整合包") and mm.is_enabled("pack_one") and str(mm.get_mod_config("pack_one").get("difficulty")) == "nightmare", "加载 Mod Profile 恢复启用集与配置")


func _test_kojo_dry_run() -> void:
	var text := "# 注释\n@label start\n旁白：初始金钱 {{ money }}\n@set money = money + 10\n@choice \"花钱\" -> buy if money >= 60\n@choice \"离开\" -> leave\n@label buy\n旁白：买完\n@label leave\n@call missing_fn\n旁白：离开了，钱={{ money }}\n"
	var dry := EraKojoDryRun.new()
	check(dry.load_text(text, "t"), "DryRun 编译带标签/条件选项脚本")
	check(",".join(dry.labels) == "start,buy,leave", "DryRun 按源码顺序列出 labels")
	dry.start("", {"money": 20})
	var first_say := ""
	for e in dry.transcript:
		if e.get("kind") == "say":
			first_say = str(e["text"])
			break
	check(first_say == "初始金钱 20" and dry.can_advance(), "DryRun 初始沙箱变量参与插值并停在 say")
	dry.advance()
	var opts := dry.get_pending_options()
	check(opts.size() == 1 and str(opts[0]["text"]) == "离开", "DryRun 条件选项按沙箱变量过滤（money=30 隐藏 >=60）")
	dry.choose(0)
	var has_warn := false
	var last_say := ""
	for e in dry.transcript:
		if e.get("kind") == "warn":
			has_warn = true
		if e.get("kind") == "say":
			last_say = str(e["text"])
	check(has_warn and last_say == "离开了，钱=30", "DryRun 未注册 @call 记提示不中断，沙箱 @set 生效")
	dry.start("leave", {"money": 5})
	last_say = ""
	for e in dry.transcript:
		if e.get("kind") == "say":
			last_say = str(e["text"])
	check(last_say == "离开了，钱=5", "DryRun 指定标签启动直达入口")
	var hl := EraKojoCodeHighlighter.new()
	check(hl.keyword_colors.size() >= 10, "EraKojoCodeHighlighter 关键字色表就绪")


func _test_legacy_fallback() -> void:
	var prov := EraRuseraProvider.new()
	var errors_captured: Array = []
	prov.error_reported.connect(func(msg: String) -> void: errors_captured.append(msg))
	check(not prov.is_available(), "原版 Godot 未挂 C++ 模块时 is_available 为 false")
	var err := prov.open_project("C:/nonexistent_erb_project")
	check(err == ERR_UNAVAILABLE and errors_captured.size() == 1, "Legacy 桥在缺少模块时优雅返回 ERR_UNAVAILABLE 并发信号而非崩溃")
	check(not str(prov.get_diagnostics().get("provider", "")).is_empty(), "诊断接口可正常输出")
	var view := EraLegacyConsoleView.new()
	view.bind_provider(prov)
	check(view.submit_line("x") == ERR_UNCONFIGURED and prov.take_console_text() == "", "Legacy 控制台视图在未开档时安全返回 ERR_UNCONFIGURED")
	view.free()


func _test_mod_registry() -> void:
	var reg := EraModRegistry.new()
	var bad := reg.load_index_dict({"schema": 1, "mods": [{"id": "../evil", "version": "1.0", "files": {}}]})
	check(not bool(bad["ok"]), "Registry 拒绝非法 id、非三段版本与空文件表索引")

	var idx_res := reg.load_from_file("res://registry/index.json")
	check(bool(idx_res["ok"]) and reg.entries.size() >= 1, "官方 registry/index.json 通过 schema/哈希字段校验")

	var entry: Dictionary = reg.find_latest("godot.test_hello", "0.1.0")
	check(not entry.is_empty() and EraModRegistry.is_compatible(entry, "0.1.0"), "Registry 按 era_min 区间找到兼容最新版本")
	check(reg.find_latest("godot.test_hello", "0.0.1").is_empty(), "低于 era_min 的框架版本不匹配兼容条目")

	var install_root := "user://registry_install_%d" % Time.get_ticks_usec()
	var src_dir := "res://registry/packages/godot.test_hello/1.0.0"
	var inst: Dictionary = reg.install_package_dir(src_dir, entry, install_root)
	check(bool(inst["ok"]) and FileAccess.file_exists(str(inst["path"]).path_join("mod.wasm")), "install_package_dir 按哈希表安装 Mod 到目标目录")

	# 篡改期望 sha256 应拒绝安装
	var wrong_entry := entry.duplicate(true)
	wrong_entry["files"]["mod.wasm"] = "0".repeat(64)
	var inst_bad: Dictionary = reg.install_package_dir(src_dir, wrong_entry, install_root)
	check(not bool(inst_bad["ok"]), "文件 sha256 不符时拒绝安装")

	# 构造含子目录前缀的正常 zip 与路径穿越恶意 zip
	var zip_ok_path := install_root.path_join("good.zip")
	var zp := ZIPPacker.new()
	zp.open(zip_ok_path)
	zp.start_file("pkg/era.mod.json")
	zp.write_file('{"id":"zip.good","version":"1.0.0"}'.to_utf8_buffer())
	zp.close_file()
	zp.close()
	var zinst: Dictionary = reg.install_zip(zip_ok_path, install_root.path_join("zips"))
	check(bool(zinst["ok"]) and FileAccess.file_exists(str(zinst["path"]).path_join("era.mod.json")), "install_zip 正确剥离单层子目录前缀安装 Mod")

	var bad_zip_path := install_root.path_join("evil.zip")
	var zp2 := ZIPPacker.new()
	zp2.open(bad_zip_path)
	zp2.start_file("era.mod.json")
	zp2.write_file('{"id":"zip.evil","version":"1.0.0"}'.to_utf8_buffer())
	zp2.close_file()
	zp2.start_file("../escape.txt")
	zp2.write_file("bad".to_utf8_buffer())
	zp2.close_file()
	zp2.close()
	var zbad: Dictionary = reg.install_zip(bad_zip_path, install_root.path_join("zips"))
	check(not bool(zbad["ok"]) and not FileAccess.file_exists(install_root.path_join("escape.txt")), "install_zip 拦截 zip-slip 路径穿越条目")

	var zhash_bad: Dictionary = reg.install_zip(zip_ok_path, install_root.path_join("zips2"), "f".repeat(64))
	check(not bool(zhash_bad["ok"]), "install_zip 整包 sha256 不匹配时拒绝解压")


func _test_scene_ui_binding() -> void:
	var custom_root := MarginContainer.new()
	var lbl := Label.new()
	lbl.name = "StatusLabel"
	custom_root.add_child(lbl)
	var con := EraConsoleView.new()
	con.name = "ConsoleView"
	custom_root.add_child(con)
	var title := Label.new()
	title.name = "PhaseTitle"
	custom_root.add_child(title)
	var br := EraBlockRenderer.new()
	br.name = "BlockRenderer"
	custom_root.add_child(br)

	var app := EraApp.new()
	app.bind_root_ui(custom_root)
	check(app.root_ui == custom_root and app.status_label == lbl and app.console_view == con and app.block_renderer == br and app.phase_title_label == title, "bind_root_ui 保留创作者场景节点并绑定既有引用")
	var fired: Array = []
	app.external_action_handler = func(a: Variant) -> void: fired.append(a)
	br.block_action.emit("custom_act")
	check(fired == ["custom_act"], "场景内 BlockRenderer 信号经 EraApp 路由到 action 处理")

	var scene := load("res://addons/era/ui/scenes/era_default_ui.tscn") as PackedScene
	check(scene != null, "内置 era_default_ui.tscn 可作为 PackedScene 加载")
	var app2 := EraApp.new()
	if scene != null:
		var inst := scene.instantiate() as Control
		app2.bind_root_ui(inst)
		check(inst != null and app2.console_view != null and app2.block_renderer != null, "era_default_ui.tscn 实例化后按节点名完成绑定")
		inst.free()
	custom_root.free()
	app.free()
	app2.free()
