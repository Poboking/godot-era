extends SceneTree

## 富媒体渲染冒烟：验证内联图片解析、<shape> 图元、悬浮岛与 CBG 二进制快照一致性，并保存多阶段截图。
## 参数：--game-root= --legacy-erbc= --write-root= --shot-prefix= [--click-chain=]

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


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _stats(frame: Dictionary) -> Dictionary:
	var c := {"text": 0, "img": 0, "img_resolved": 0, "shape": 0, "space": 0, "nodes_img_btns": 0}
	for l in frame.get("lines", []):
		for n in l.get("nodes", []):
			var k := str(n.get("k", "text"))
			if c.has(k):
				c[k] += 1
			if k == "img":
				var p := str(n.get("path", ""))
				if not p.is_empty() and FileAccess.file_exists(p):
					c["img_resolved"] += 1
				if int(n.get("btn", -1)) >= 0:
					c["nodes_img_btns"] += 1
	return c


func _save_shot(path: String) -> void:
	if path.is_empty() or DisplayServer.get_name() == "headless":
		return
	await _frames(4)
	var img := root.get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png(path)
		print("SHOT=", path)


func _gfx_bin_count(view, expected: int) -> void:
	if expected == 0:
		return
	var provider = view.get("provider")
	var bytes: PackedByteArray = provider.get_gfx_bytes()
	var ok := bytes.size() >= 4
	var count := 0
	if ok:
		var spb := StreamPeerBuffer.new()
		spb.big_endian = false
		spb.data_array = bytes
		count = int(spb.get_u32())
		ok = count == expected
	_check(ok, "CBG 二进制图层包计数与元数据一致（meta=%d, bin=%d）" % [expected, count])


func _run() -> void:
	var root_dir := _arg("game-root")
	var erbc_dir := _arg("legacy-erbc")
	var write_root := _arg("write-root")
	var prefix := _arg("shot-prefix")
	var chain := _arg("click-chain")
	if root_dir.is_empty() or erbc_dir.is_empty():
		quit(2)
		return

	root.size = Vector2i(1440, 960)
	create_timer(70.0).timeout.connect(func() -> void:
		print("WATCHDOG_TIMEOUT")
		quit(9)
	)
	var packed: PackedScene = load("res://addons/era/legacy/era_legacy_player.tscn")
	var player := packed.instantiate()
	player.set("auto_open", false)
	player.set("game_root", root_dir)
	player.set("erbc_dir", erbc_dir)
	player.set("write_root", write_root)
	root.add_child(player)
	var err: int = int(player.call("open_game", root_dir, erbc_dir))
	_check(err == OK, "open_game 返回 OK")
	var view = player.get("console_view")
	if err != OK or view == null:
		print("OPEN_FAILED quit early")
		quit(4)
		return
	for _i in range(40):
		await process_frame
		view.call("refresh_now", true)

	var f: Dictionary = view.get_last_frame()
	var st := _stats(f)
	var parsed: String = view.console_label.get_parsed_text()
	print("TITLE_STATS ", JSON.stringify(st), " gfx=", (f.get("gfx", []) as Array).size(), " islands=", (f.get("islands", []) as Array).size(), " buttons=", (f.get("buttons", []) as Array).size())
	_check(st["img"] > 0, "标题帧存在 <img> 富媒体节点（%d 个）" % st["img"])
	_check(st["img_resolved"] > 0, "标题帧图片文件真实解析命中磁盘（%d 个）" % st["img_resolved"])
	_check(not parsed.contains("<img") and not parsed.contains("<shape"), "渲染文本中无未解析的 <img>/<shape> 裸标签")
	_check(view._img_tex_cache.size() > 0, "Godot 已加载内联图片纹理（缓存数 %d）" % view._img_tex_cache.size())
	_gfx_bin_count(view, (f.get("gfx", []) as Array).size())
	await _save_shot(prefix + "_title.png" if not prefix.is_empty() else "")

	var labels := chain.split(";", false)
	var step_idx := 0
	for label in labels:
		if label.is_empty():
			continue
		if label == "<anykey>":
			view.call("submit_any_key")
			for _i in range(30):
				await process_frame
				view.call("refresh_now", true)
			continue
		view.call("refresh_now", true)
		f = view.get_last_frame()
		var btns: Array = f.get("buttons", [])
		var hit := -1
		for i in range(btns.size()):
			if str(btns[i].get("label", "")).contains(label):
				hit = i
				break
		if hit < 0:
			var sample: Array = []
			for b in btns.slice(maxi(0, btns.size() - 24)):
				sample.append(str(b.get("label", "")))
			print("AVAILABLE_LABELS_TAIL=", JSON.stringify(sample))
		_check(hit >= 0, "找到按钮「%s」（共 %d 个按钮）" % [label, btns.size()])
		if hit < 0:
			break
		_check(str(view.get_last_bbcode()).contains("[url=btn:%d]" % hit), "BBCode 兼容索引包含 btn:%d" % hit)
		view.call("click_button_index", hit)
		for _i in range(40):
			await process_frame
			view.call("refresh_now", true)
		f = view.get_last_frame()
		var sf := _stats(f)
		var parsed_f: String = view.console_label.get_parsed_text()
		print("STEP_%d label=%s stats=%s gfx=%d cbg_btns=%d islands=%d img_tex_cache=%d" % [step_idx, label, JSON.stringify(sf), (f.get("gfx", []) as Array).size(), (view.get("_cbg_buttons") as Array).size(), (f.get("islands", []) as Array).size(), view._img_tex_cache.size()])
		_check(not parsed_f.contains("<img") and not parsed_f.contains("<shape"), "步骤 %d 无裸 HTML 标签残留" % step_idx)
		_gfx_bin_count(view, (f.get("gfx", []) as Array).size())
		await _save_shot("%s_step%d.png" % [prefix, step_idx] if not prefix.is_empty() else "")
		step_idx += 1

	print("RICH_SMOKE_DONE failures=", _failures)
	quit(0 if _failures == 0 else 1)
