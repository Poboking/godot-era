extends SceneTree

## era check：口上脚本静态校验 CLI（Agent / CI 友好）。
## 用法：
##   godot --headless --path <工程> -s res://addons/era/tools/era_check.gd -- --dir res://kojo
##   godot --headless --path <工程> -s res://addons/era/tools/era_check.gd -- --file a.erakojo --json
## 退出码：0 = 全部通过；1 = 有编译错误或无文件参数；2 = 参数目录/文件不存在。

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var targets: Array[String] = []
	var dirs: Array[String] = []
	var as_json := false
	var i := 0
	while i < args.size():
		var a := args[i]
		if a == "--dir" and i + 1 < args.size():
			dirs.append(args[i + 1])
			i += 2
		elif a == "--file" and i + 1 < args.size():
			targets.append(args[i + 1])
			i += 2
		elif a == "--json":
			as_json = true
			i += 1
		else:
			i += 1

	var invalid_paths: Array[String] = []
	for d in dirs:
		if not DirAccess.dir_exists_absolute(d):
			invalid_paths.append(d)
		else:
			_scan_dir(d, targets)
	for t in targets:
		if not FileAccess.file_exists(t):
			invalid_paths.append(t)

	var unique_targets: Array[String] = []
	for t in targets:
		if not unique_targets.has(t):
			unique_targets.append(t)
	unique_targets.sort()

	var results: Array[Dictionary] = []
	var total_errors := 0
	for path in unique_targets:
		if invalid_paths.has(path):
			continue
		var text := FileAccess.get_file_as_string(path)
		var sid := path.get_file().get_basename()
		var compiled: Dictionary = EraKojoCompiler.compile_string(text, sid)
		var errs: Array = compiled.get("errors", [])
		total_errors += errs.size()
		results.append({"file": path, "ok": bool(compiled.get("ok", false)), "errors": errs})

	var ok := total_errors == 0 and invalid_paths.is_empty() and (not dirs.is_empty() or not targets.is_empty())
	if as_json:
		print(JSON.stringify({"ok": ok, "checked": results.size(), "error_count": total_errors, "invalid_paths": invalid_paths, "results": results}, "  "))
	else:
		for r in results:
			if bool(r["ok"]):
				print("[OK] ", r["file"])
			else:
				for e in r["errors"]:
					print("[ERR] %s: %s" % [r["file"], str(e)])
		for bad in invalid_paths:
			print("[MISSING] ", bad)
		print("era check: checked=%d errors=%d invalid=%d ok=%s" % [results.size(), total_errors, invalid_paths.size(), str(ok)])

	if not invalid_paths.is_empty() or (dirs.is_empty() and targets.is_empty()):
		quit(2 if not invalid_paths.is_empty() else 1)
		return
	quit(0 if total_errors == 0 else 1)


func _scan_dir(dir_path: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fname := d.get_next()
	while fname != "":
		if fname.begins_with("."):
			fname = d.get_next()
			continue
		var full := dir_path.path_join(fname)
		if d.current_is_dir():
			_scan_dir(full, out)
		elif fname.get_extension().to_lower() == "erakojo":
			out.append(full)
		fname = d.get_next()
	d.list_dir_end()
