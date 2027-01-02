extends SceneTree

## 可点击控制台视图闭环测试：实例化 era_legacy_player.tscn，通过视图公开方法模拟点击按钮与输入，
## 可选保存一张真实渲染截图（--shot-out=<png路径>，仅在非 headless 下有效）。

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  [PASS] ", msg)
	else:
		_failures += 1
		print("  [FAIL] ", msg)


func _arg(key: String, def_val: String = "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + key + "="):
			return a.substr(key.length() + 3)
	return def_val


func _plain(frame: Dictionary) -> String:
	var out: PackedStringArray = []
	for l in frame.get("lines", []):
		var s := ""
		for sp in l.get("spans", []):
			s += str(sp.get("t", ""))
		out.append(s)
	return "\n".join(out)


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _run() -> void:
	var root_dir := _arg("game-root")
	var erbc_dir := _arg("legacy-erbc")
	var write_root := _arg("write-root")
	var shot_out := _arg("shot-out")
	var chain := _arg("click-chain", "开始游戏")
	if root_dir.is_empty() or erbc_dir.is_empty():
		quit(2)
		return

	var packed: PackedScene = load("res://addons/era/legacy/era_legacy_player.tscn")
	_check(packed != null, "era_legacy_player.tscn 可加载")
	var player := packed.instantiate()
	player.set("auto_open", false)
	player.set("game_root", root_dir)
	player.set("erbc_dir", erbc_dir)
	player.set("write_root", write_root)
	root.add_child(player)
	var err: int = int(player.call("open_game", root_dir, erbc_dir))
	_check(err == OK, "场景 open_game 返回 OK（实得 %d）" % err)

	var view = player.get("console_view")
	_check(view != null, "找到内嵌 EraLegacyConsoleView")
	await _frames(10)
	view.call("refresh_now", true)
	_check(bool(view.send_button.disabled) == false, "open_game 后输入/按钮控件处于可用状态")

	for label in chain.split(";", false):
		if label.is_empty():
			continue
		var f: Dictionary = view.get_last_frame()
		var btns: Array = f.get("buttons", [])
		var hit := -1
		for i in range(btns.size()):
			if str(btns[i].get("label", "")).contains(label):
				hit = i
				break
		_check(hit >= 0, "当前画面找到可点击按钮「%s」（共 %d 按钮）" % [label, btns.size()])
		if hit >= 0:
			var txt_bb: String = view.get_last_bbcode()
			var has_url := txt_bb.contains("[url=btn:%d]" % hit)
			_check(has_url, "RichTextLabel BBCode 中存在该按钮的 [url=btn:%d] 元标签" % hit)
			view.click_button_index(hit)
			for _i in range(30):
				await process_frame

	for _hop in range(8):
		var f_now: Dictionary = view.get_last_frame()
		if str(f_now.get("wait_spec", "")) in ["anykey", "enterkey", "waitkey", "timed_anykey"]:
			view.submit_any_key()
			for _i in range(30):
				await process_frame
		else:
			break

	var last_f: Dictionary = view.get_last_frame()
	print("UI 最终状态: ", last_f.get("state_name", ""), " wait_spec=", last_f.get("wait_spec", ""))
	print("--- UI 可见文本尾部 ---")
	var plain := _plain(last_f)
	var lines := plain.split("\n")
	var start := maxi(0, lines.size() - 25)
	for i in range(start, lines.size()):
		print("  | ", lines[i])

	if not shot_out.is_empty():
		await _frames(15)
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		if img != null and img.get_width() > 0:
			img.save_png(shot_out)
			print("截图已保存: ", shot_out, " ", img.get_width(), "x", img.get_height())

	print("[Legacy UI smoke] failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)
