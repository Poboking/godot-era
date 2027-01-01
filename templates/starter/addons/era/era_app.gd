class_name EraApp
extends Node

## 框架组合根：负责把 EraContext、UI 层、存档、Mod、口上播放装配在一起。
## 不使用全局单例，创作者在场景里放一个 EraApp（或直接 new 后 add_child）即可。
## 界面优先来自场景：在 .tscn 里搭好节点后赋给 root_ui（或调用 bind_root_ui），
## 框架会按节点名绑定 StatusLabel / ConsoleView / PhaseTitle / BlockRenderer（位置与外观由 .tscn 决定）。
## 未指定 root_ui 且开启 auto_build_default_ui 时，自动实例化 ui_scene（默认 era_default_ui.tscn）。

signal ui_message(text: String)
signal view_rendered

@export var auto_build_default_ui: bool = true
@export var ui_scene: PackedScene = null
@export var save_dir: String = "user://saves":
	set(value):
		save_dir = value
		if save_mgr != null:
			save_mgr.save_dir = value
@export var mods_dir: String = "user://mods":
	set(value):
		mods_dir = value
		if mod_mgr != null:
			mod_mgr.mods_dir = value
@export var theme_preset: EraThemePreset = null
@export var allow_gdscript_mods: bool = false:
	set(value):
		allow_gdscript_mods = value
		if mod_mgr != null:
			mod_mgr.allow_gdscript_mods = value
@export var extra_mod_dirs: Array = []:
	set(value):
		extra_mod_dirs = value
		if mod_mgr != null:
			mod_mgr.extra_mod_dirs = value

var ctx: EraContext
var save_mgr: EraSaveManager
var mod_mgr: EraModManager

@export var root_ui: Control
var status_label: Label
var console_view: EraConsoleView
var phase_title_label: Label
var block_renderer: EraBlockRenderer

var _kojo_finish_cb: Callable = Callable()
var _kojo_running_ui: bool = false
var _kojo_choice_options: Array = []
var _connected_phase: EraPhase = null
## script_id -> EraKojoResource 解析函数：func(script_id: String) -> EraKojoResource（用于读档恢复口上游标）
var kojo_script_resolver: Callable = Callable()
## 宿主自定义动作回调（当当前阶段未处理按钮时转发）：func(action_id) -> void
var external_action_handler: Callable = Callable()


func _init() -> void:
	ctx = EraContext.new()
	ctx.ui = self
	save_mgr = EraSaveManager.new()
	mod_mgr = EraModManager.new()


func _ready() -> void:
	save_mgr.save_dir = save_dir
	mod_mgr.mods_dir = mods_dir
	mod_mgr.extra_mod_dirs = extra_mod_dirs
	mod_mgr.allow_gdscript_mods = allow_gdscript_mods
	ctx.phases.phase_changed.connect(_on_phase_changed)
	_bind_kojo_ui()
	if root_ui != null:
		bind_root_ui(root_ui)
	elif auto_build_default_ui:
		build_default_ui()


func _exit_tree() -> void:
	_unhook_current_phase()
	if ctx != null and ctx.phases.phase_changed.is_connected(_on_phase_changed):
		ctx.phases.phase_changed.disconnect(_on_phase_changed)


func build_default_ui() -> void:
	if root_ui == null:
		var scene := ui_scene if ui_scene != null else load("res://addons/era/ui/scenes/era_default_ui.tscn") as PackedScene
		if scene != null:
			var inst := scene.instantiate()
			if inst is Control:
				root_ui = inst as Control
				add_child(root_ui)
	if root_ui != null:
		bind_root_ui(root_ui)


## 绑定场景中已有的 UI 根节点：保留 .tscn 的全部布局与节点结构，只接管数据与信号。
func bind_root_ui(ui: Control) -> void:
	if ui == null:
		return
	root_ui = ui
	status_label = _find_ui_node(ui, "StatusLabel", "Label") as Label
	console_view = _find_ui_node(ui, "ConsoleView", "") as EraConsoleView
	if console_view == null:
		console_view = _find_typed(ui, "EraConsoleView") as EraConsoleView
	phase_title_label = _find_ui_node(ui, "PhaseTitle", "Label") as Label
	block_renderer = _find_ui_node(ui, "BlockRenderer", "") as EraBlockRenderer
	if block_renderer == null:
		block_renderer = _find_typed(ui, "EraBlockRenderer") as EraBlockRenderer
	if block_renderer != null and not block_renderer.block_action.is_connected(_on_block_action):
		block_renderer.block_action.connect(_on_block_action)
	root_ui.theme = theme_preset.build_theme() if theme_preset != null else EraThemePreset.new().build_theme()
	refresh_status()
	_refresh_current_view()


static func _find_ui_node(base: Node, node_name: String, type_name: String) -> Node:
	var named := base.find_child(node_name, true, false)
	if named != null and (type_name.is_empty() or named.get_class() == type_name or (named.get_script() != null)):
		return named
	return null


static func _find_typed(base: Node, script_class: String) -> Node:
	for c in base.get_children():
		var sc: Script = c.get_script() as Script
		if sc != null and sc.get_global_name() == StringName(script_class):
			return c
		var deep := _find_typed(c, script_class)
		if deep != null:
			return deep
	return null


func set_status_text(text_s: String) -> void:
	if status_label != null:
		status_label.text = text_s


func refresh_status() -> void:
	if status_label != null and ctx != null:
		status_label.text = "Day %d · Turn %d" % [ctx.game.get_day(), ctx.game.get_turn()]


func print_line(text_s: String) -> void:
	if console_view != null:
		console_view.append_plain(text_s)


func print_bbcode(bbcode_text: String) -> void:
	if console_view != null:
		console_view.append_text(bbcode_text)


func show_blocks(blocks: Array, title_s: String = "") -> void:
	if title_s != "" and phase_title_label != null:
		phase_title_label.text = title_s
	if block_renderer != null:
		block_renderer.render_blocks(blocks)
	view_rendered.emit()


func start_phase(phase_id: String, p_args: Dictionary = {}) -> EraPhase:
	return ctx.phases.start(phase_id, p_args)


func push_phase(phase_id: String, p_args: Dictionary = {}) -> EraPhase:
	return ctx.phases.push(phase_id, p_args)


func pop_phase(result: Variant = null) -> bool:
	return ctx.phases.pop(result)


## 挂载自定义 .tscn 页面到当前界面顶层（调用方监听 page.finished）
func open_screen_page(scene: PackedScene, data: Dictionary = {}) -> EraScreenPage:
	var node := scene.instantiate()
	if node is EraScreenPage:
		node.configure(data, ctx)
	else:
		push_warning("open_screen_page: 场景根节点不是 EraScreenPage，将直接挂载")
	add_child(node)
	return node if node is EraScreenPage else null


## 播放口上脚本（默认接入内置文本流 + 选项按钮），结束后回调 on_finish 或回到当前阶段
func play_kojo(kojo_res: EraKojoResource, entry_label: String = "", on_finish: Callable = Callable()) -> void:
	_kojo_finish_cb = on_finish
	_kojo_running_ui = true
	_kojo_choice_options.clear()
	_unhook_current_phase()
	ctx.kojo.target_char = ctx.kojo.target_char
	ctx.kojo.start(kojo_res, entry_label)


func stop_kojo() -> void:
	_kojo_running_ui = false
	_kojo_finish_cb = Callable()
	_kojo_choice_options.clear()
	ctx.kojo.reset()
	_refresh_current_view()


func _bind_kojo_ui() -> void:
	ctx.kojo.say_requested.connect(_on_kojo_say)
	ctx.kojo.choices_requested.connect(_on_kojo_choices)
	ctx.kojo.script_finished.connect(_on_kojo_finished)


func _on_kojo_say(line: Dictionary) -> void:
	if not _kojo_running_ui:
		return
	var speaker := str(line.get("speaker", ""))
	var face := str(line.get("face", ""))
	var text_s := str(line.get("text", ""))
	if console_view != null:
		var label_part := ""
		if not speaker.is_empty():
			label_part = "[b]%s%s[/b]：" % [EraConsoleView.esc_bbcode(speaker), ("（%s）" % EraConsoleView.esc_bbcode(face)) if not face.is_empty() else ""]
		console_view.append_text(label_part + EraConsoleView.esc_bbcode(text_s))
	_kojo_choice_options.clear()
	show_blocks([
		{"type": "button", "id": "__kojo_next", "content": "▼ 继续", "accelerator": "space"}
	], speaker)


func _on_kojo_choices(options: Array) -> void:
	if not _kojo_running_ui:
		return
	_kojo_choice_options = options
	var blocks: Array = []
	for i in options.size():
		blocks.append({
			"type": "button",
			"id": i,
			"content": str(options[i]["text"]),
			"accelerator": str(i + 1),
		})
	show_blocks(blocks, "")


func _on_kojo_finished() -> void:
	if not _kojo_running_ui:
		return
	_kojo_running_ui = false
	_kojo_choice_options.clear()
	var cb := _kojo_finish_cb
	_kojo_finish_cb = Callable()
	if cb.is_valid():
		cb.call()
	else:
		_refresh_current_view()


func _on_block_action(action_id: Variant) -> void:
	if _kojo_running_ui:
		if str(action_id) == "__kojo_next":
			ctx.kojo.advance()
			return
		# 口上选项 id 是过滤后数组索引
		if action_id is int or (action_id is float and is_equal_approx(action_id, round(action_id))):
			ctx.kojo.choose(int(action_id))
			return
	var cur := ctx.phases.current()
	if cur != null:
		cur.on_action(action_id)
		# 若处理动作后当前阶段未发 render_requested（例如只改了内部数值），确保视图刷新
		cur.refresh()
	elif external_action_handler.is_valid():
		external_action_handler.call(action_id)


func _on_phase_changed(current_phase, _depth: int) -> void:
	_refresh_current_view()
	_hook_current_phase(current_phase)
	refresh_status()


func _unhook_current_phase() -> void:
	if _connected_phase != null:
		if _connected_phase.render_requested.is_connected(_on_phase_render):
			_connected_phase.render_requested.disconnect(_on_phase_render)
		_connected_phase = null


func _hook_current_phase(current_phase) -> void:
	_unhook_current_phase()
	if current_phase != null and current_phase is EraPhase:
		_connected_phase = current_phase
		if not current_phase.render_requested.is_connected(_on_phase_render):
			current_phase.render_requested.connect(_on_phase_render)


func _on_phase_render(vm: Dictionary) -> void:
	if _kojo_running_ui:
		return
	show_blocks(vm.get("blocks", []), str(vm.get("title", "")))
	var text_s := str(vm.get("text", ""))
	if text_s != "" and console_view != null and _last_phase_text != text_s:
		console_view.append_plain(text_s)


var _last_phase_text: String = ""


func _refresh_current_view() -> void:
	if _kojo_running_ui:
		return
	refresh_status()
	_hook_current_phase(ctx.phases.current())
	var cur := ctx.phases.current()
	if cur != null:
		cur.refresh()


## 写存档（封装 game + phase stack + kojo cursor）
func save_game(slot_name: String, caption: String = "") -> Error:
	var meta := {"caption": caption}
	var env := save_mgr.make_envelope(ctx.game, ctx.phases, ctx.kojo, meta)
	return save_mgr.write_slot(slot_name, env)


## 读存档：恢复游戏数据（含孤儿 Mod 分片）、重挂 Mod 钩子、恢复阶段路由栈与口上游标。
func load_game(slot_name: String) -> bool:
	var env := save_mgr.read_slot(slot_name)
	if env.is_empty():
		return false
	# 1. 先停掉口上并作废所有旧协程 epoch
	_kojo_running_ui = false
	_kojo_finish_cb = Callable()
	ctx.kojo.reset()
	# 2. 恢复纯数据状态
	ctx.game.deserialize(env.get("state", {}))
	# 3. 重新挂载已启用 Mod 的钩子（数据切片由 ctx.game.mod_data 提供，孤儿分片原样保留）
	mod_mgr.load_enabled(ctx)
	# 4. 恢复阶段路由栈（内部 clear_stack 会自增 flow_epoch）
	ctx.phases.restore(env.get("flow", {}))
	# 5. 若存档停在口上交互行且能解析到对应脚本，恢复游标继续呈现
	var kojo_data: Dictionary = env.get("kojo", {})
	if bool(kojo_data.get("running", false)) and not str(kojo_data.get("cursor", "")).is_empty() and kojo_script_resolver.is_valid():
		var kres = kojo_script_resolver.call(str(kojo_data.get("script_id", "")))
		if kres is EraKojoResource:
			_kojo_running_ui = true
			_kojo_finish_cb = Callable()
			ctx.kojo.restore_state(kres, kojo_data)
			refresh_status()
			return true
	_refresh_current_view()
	return true
