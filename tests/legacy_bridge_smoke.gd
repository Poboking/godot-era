extends SceneTree

## 在编译了 modules/era 的自定义 Godot 4.8 二进制上运行：
##   godot-custom --headless --path <repo> -s res://tests/legacy_bridge_smoke.gd
## 验证：ClassDB 注册、EraRuseraProvider 驱动真实 mini-erb .erbc、控制台文本、输入恢复、快照与 UI。

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failures: Array[String] = []
	var assert_ok := func(cond: bool, label: String) -> void:
		if cond:
			print("  [PASS] " + label)
		else:
			failures.append(label)
			push_error("  [FAIL] " + label)

	assert_ok.call(ClassDB.class_exists("EraErbSession"), "ClassDB 已注册 EraErbSession")
	if not ClassDB.class_exists("EraErbSession"):
		print("[Legacy smoke] EraErbSession missing -> failures=1")
		quit(1)
		return

	var provider := EraRuseraProvider.new()
	assert_ok.call(provider.is_available(), "EraRuseraProvider.is_available 为 true")
	var open_err := provider.open_project("res://bridge/era-bridge/tests/fixtures/mini-erb")
	assert_ok.call(open_err == OK, "open_project(mini-erb) 返回 OK（实得 %d）" % open_err)

	var view := EraLegacyConsoleView.new()
	root.add_child(view)
	view.bind_provider(provider)

	var console_acc := ""
	for i in range(40):
		provider.tick(0.016)
		console_acc += provider.take_console_text()
		var diag := provider.get_diagnostics()
		var sess: Dictionary = diag.get("session", {}) if diag.get("session", {}) is Dictionary else {}
		if int(sess.get("state_code", -1)) == 3:
			break
	assert_ok.call(console_acc.contains("mini-title-line"), "Legacy SYSTEM_TITLE 输出 mini-title-line")

	var snap := provider.encode_snapshot()
	assert_ok.call(snap.size() > 0, "encode_snapshot 生成非空快照")
	assert_ok.call(provider.decode_snapshot(snap) == OK, "decode_snapshot 恢复同一会话快照返回 OK")

	provider.submit_input(0)
	var finished := false
	for i in range(40):
		provider.tick(0.016)
		console_acc += provider.take_console_text()
		if provider._session != null and int(provider._session.call("get_state_code")) == 4:
			finished = true
			break
	assert_ok.call(finished and console_acc.contains("mini-after-wait"), "提交输入后恢复执行并输出 mini-after-wait 至 Finished")

	provider.close_project()
	assert_ok.call(not provider.is_running(), "close_project 后运行标志复位")
	view.queue_free()
	await process_frame

	print("[Legacy smoke] failures=%d" % failures.size())
	quit(0 if failures.is_empty() else 1)
