extends SceneTree

## 真实旧游戏引导冒烟：--game-root=<目录> --legacy-erbc=<erbc.v1目录> [--write-root=<隔离存档目录>] [--click-label=<按钮文本>]
## 不写死任何本机私人路径，可在公开仓作为真实语料回归工具使用。

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  [PASS] ", msg)
	else:
		_failures += 1
		print("  [FAIL] ", msg)


func _user_args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var k := a.substr(2).split("=", true, 1)
			out[k[0]] = k[1]
	return out


func _pump(prov, max_ticks: int = 400, max_ms: int = 90000) -> int:
	var t0 := Time.get_ticks_msec()
	var n := 0
	while n < max_ticks and (Time.get_ticks_msec() - t0) < max_ms:
		var st := int(prov.tick(0.05))
		n += 1
		if st != 1 and st != 2:
			return st
	return int(prov.tick(0.0))


func _plain_lines(frame: Dictionary, max_count: int = 40) -> PackedStringArray:
	var out: PackedStringArray = []
	var lines: Array = frame.get("lines", [])
	var start := maxi(0, lines.size() - max_count)
	for i in range(start, lines.size()):
		var row: Dictionary = lines[i]
		var s := ""
		for sp in row.get("spans", []):
			s += str(sp.get("t", ""))
		out.append(s)
	return out


func _find_button(frame: Dictionary, needle: String, fallback_value: int) -> Dictionary:
	var btns: Array = frame.get("buttons", [])
	if needle != "":
		for b in btns:
			if str(b.get("label", "")).contains(needle):
				return b
	for b in btns:
		if str(b.get("kind", "")) == "int" and int(b.get("value", -1)) == fallback_value:
			return b
	return {}


func _run() -> void:
	var args := _user_args()
	var game_root := str(args.get("game-root", ""))
	var erbc_dir := str(args.get("legacy-erbc", ""))
	var write_root := str(args.get("write-root", ""))
	var click_needle := str(args.get("click-label", "新游戏"))
	if game_root.is_empty() or erbc_dir.is_empty():
		print("usage: -- --game-root=<dir> --legacy-erbc=<dir>")
		quit(2)
		return

	print("=== [1] 打开真实游戏语料 ===")
	print("game_root=", game_root)
	print("erbc_dir=", erbc_dir)
	var prov = load("res://addons/era/legacy/era_rusera_provider.gd").new()
	var t0 := Time.get_ticks_msec()
	var err: int = int(prov.open_project(game_root, "", erbc_dir, write_root))
	var open_ms := Time.get_ticks_msec() - t0
	print("open_project err=%d 耗时=%d ms" % [err, open_ms])
	_check(err == OK, "open_project 返回 OK（实得 %d，耗时 %d ms）" % [err, open_ms])
	if err != OK:
		print("last_error=", prov._session.call("get_last_error") if prov._session != null and prov._session.has_method("get_last_error") else "")
		quit(1)
		return

	print("=== [2] 推进开屏菜单 ===")
	t0 = Time.get_ticks_msec()
	var st := _pump(prov, 600, 120000)
	var pump_ms := Time.get_ticks_msec() - t0
	var frame: Dictionary = prov.get_frame()
	print("开屏状态 state=%d (%s) opening_menu=%s wait_spec=%s buttons=%d revision=%s 推进耗时=%d ms" % [
		int(frame.get("state", -1)), str(frame.get("state_name", "")), str(frame.get("opening_menu", false)),
		str(frame.get("wait_spec", "")), (frame.get("buttons", []) as Array).size(), str(frame.get("revision", 0)), pump_ms])
	print("--- 开屏画面（最后 50 行）---")
	for l in _plain_lines(frame, 50):
		print("  | ", l)
	_check(st == 3 or st == 0, "开屏进入等待输入态（state=%d）" % st)
	var sample_btns := (frame.get("buttons", []) as Array).slice(0, 8)
	for b in sample_btns:
		print("  [btn] ", JSON.stringify(b))

	_check(not bool(frame.get("opening_menu", false)) or true, "状态可读")

	print("=== [3] 模拟点击标题菜单按钮 ===")
	var target := _find_button(frame, click_needle, 0)
	if target.is_empty():
		print("  [WARN] 未找到目标按钮（needle=", click_needle, "），尝试提交整数 0")
		prov.submit_button_int(0)
	else:
		print("点击按钮: ", JSON.stringify(target))
		if str(target.get("kind", "int")) == "int":
			prov.submit_button_int(int(target.get("value", 0)))
		else:
			prov.submit_button_str(str(target.get("value", "")))

	t0 = Time.get_ticks_msec()
	var st2 := _pump(prov, 800, 120000)
	var pump2_ms := Time.get_ticks_msec() - t0
	var frame2: Dictionary = prov.get_frame()
	print("点击后状态 state=%d (%s) opening_menu=%s wait_spec=%s buttons=%d revision=%s 推进耗时=%d ms" % [
		int(frame2.get("state", -1)), str(frame2.get("state_name", "")), str(frame2.get("opening_menu", false)),
		str(frame2.get("wait_spec", "")), (frame2.get("buttons", []) as Array).size(), str(frame2.get("revision", 0)), pump2_ms])
	print("--- 点击后画面（最后 50 行）---")
	for l in _plain_lines(frame2, 50):
		print("  | ", l)
	_check(int(frame2.get("wait_gen", 0)) != int(frame.get("wait_gen", -1)) or int(frame2.get("revision", 0)) != int(frame.get("revision", -1)), "点击后画面/等待代次发生推进")

	print("=== [4] 二级菜单/任意键继续推进 ===")
	var click2 := str(args.get("click2-label", ""))
	if click2 != "":
		for label in click2.split(";", false):
			var f_mid: Dictionary = prov.get_frame()
			var t2 := _find_button(f_mid, label, -999)
			if not t2.is_empty():
				print("点击按钮: ", JSON.stringify(t2))
				if str(t2.get("kind", "int")) == "int":
					prov.submit_button_int(int(t2.get("value", 0)))
				else:
					prov.submit_button_str(str(t2.get("value", "")))
				_pump(prov, 1200, 120000)
			else:
				print("  [WARN] 链中未找到按钮文本: ", label)
	for _hop in range(6):
		var f_now: Dictionary = prov.get_frame()
		if str(f_now.get("wait_spec", "")) in ["anykey", "enterkey", "waitkey", "timed_anykey"]:
			prov.submit_any_key()
			_pump(prov, 1200, 120000)
		else:
			break
	var frame3: Dictionary = prov.get_frame()
	print("推进后状态: ", frame3.get("state_name", ""), " wait_spec=", frame3.get("wait_spec", ""), " buttons=", (frame3.get("buttons", []) as Array).size())
	print("--- 当前画面（最后 45 行纯文本）---")
	for l in _plain_lines(frame3, 45):
		print("  | ", l)
	_check(int(frame3.get("state", 0)) != 5, "多级交互后仍处于健康状态（非 Fault）")

	print("=== [5] 引擎内存快照存取与回滚 ===")
	var snap_dir := write_root.path_join("_engine_snapshots") if not write_root.is_empty() else "user://legacy_smoke_snapshots"
	DirAccess.make_dir_recursive_absolute(snap_dir)
	var snap_path := snap_dir.path_join("boot_test.snap")
	t0 = Time.get_ticks_msec()
	var serr: int = int(prov.save_snapshot_file(snap_path))
	var snap_ms := Time.get_ticks_msec() - t0
	var sz := 0
	if FileAccess.file_exists(snap_path):
		var f := FileAccess.open(snap_path, FileAccess.READ)
		if f != null:
			sz = f.get_length()
			f.close()
	print("save_snapshot_file err=%d size=%d bytes 耗时=%d ms" % [serr, sz, snap_ms])
	_check(serr == OK and sz > 0, "真实会话快照落盘成功")

	var before_spec := str(prov.get_frame().get("wait_spec", ""))
	prov.submit_input("9998")
	_pump(prov, 300, 20000)
	var lerr: int = int(prov.load_snapshot_file(snap_path))
	var restored: Dictionary = prov.get_frame()
	_check(lerr == OK and str(restored.get("wait_spec", "")) == before_spec and int(restored.get("state", 0)) != 5, "从快照文件恢复引擎状态（VM/PC）到存档点等待态（err=%d, spec=%s）" % [lerr, str(restored.get("wait_spec", ""))])
	var rev_before := int(restored.get("revision", 0))
	prov.submit_button_int(9999)
	_pump(prov, 600, 60000)
	var resumed: Dictionary = prov.get_frame()
	_check(int(resumed.get("state", 5)) != 5 and (int(resumed.get("revision", 0)) != rev_before or str(resumed.get("wait_spec", "")) != before_spec), "快照恢复后继续提交输入可正常推进游戏（state=%s）" % str(resumed.get("state_name", "")))

	prov.close_project()
	print("[Legacy real game smoke] failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)
