#include "era_mod_sandbox.h"

#include "bridge_abi.h"
#include "core/config/project_settings.h"
#include "core/io/dir_access.h"
#include "core/io/file_access.h"
#include "core/io/json.h"
#include "core/object/class_db.h"
#include "core/object/method_bind.h"

#include <cmath>
#include <cstring>

void EraModSandbox::_bind_methods() {
	ClassDB::bind_method(D_METHOD("close"), &EraModSandbox::close);
	ClassDB::bind_method(D_METHOD("is_available"), &EraModSandbox::is_available);
	ClassDB::bind_method(D_METHOD("get_abi_version"), &EraModSandbox::get_abi_version);
	ClassDB::bind_method(D_METHOD("load_mod", "manifest_json", "wasm_bytes"), &EraModSandbox::load_mod);
	ClassDB::bind_method(D_METHOD("load_from_dir", "mod_dir"), &EraModSandbox::load_from_dir);
	ClassDB::bind_method(D_METHOD("restore_from_dir", "mod_dir", "restore_payload"), &EraModSandbox::restore_from_dir);
	ClassDB::bind_method(D_METHOD("unload_mod", "mod_id"), &EraModSandbox::unload_mod);
	ClassDB::bind_method(D_METHOD("call_hook", "mod_id", "hook", "input"), &EraModSandbox::call_hook, DEFVAL(PackedByteArray()));
	ClassDB::bind_method(D_METHOD("call_hook_text", "mod_id", "hook", "input_text"), &EraModSandbox::call_hook_text, DEFVAL(""));
	ClassDB::bind_method(D_METHOD("snapshot_payload", "mod_id"), &EraModSandbox::snapshot_payload);
	ClassDB::bind_method(D_METHOD("get_mod_ids"), &EraModSandbox::get_mod_ids);
	ClassDB::bind_method(D_METHOD("is_loaded", "mod_id"), &EraModSandbox::is_loaded);
	ClassDB::bind_method(D_METHOD("get_generation", "mod_id"), &EraModSandbox::get_generation);
	ClassDB::bind_method(D_METHOD("is_last_call_ok"), &EraModSandbox::is_last_call_ok);
	ClassDB::bind_method(D_METHOD("get_last_fuel_used"), &EraModSandbox::get_last_fuel_used);
	ClassDB::bind_method(D_METHOD("get_last_commands_applied"), &EraModSandbox::get_last_commands_applied);
	ClassDB::bind_method(D_METHOD("get_last_error"), &EraModSandbox::get_last_error);
}

EraModSandbox::EraModSandbox() {
	handle = era_wasm_sandbox_new();
}

EraModSandbox::~EraModSandbox() {
	close();
}

void EraModSandbox::close() {
	if (handle != nullptr) {
		era_wasm_sandbox_free(handle);
		handle = nullptr;
	}
}

bool EraModSandbox::is_available() const {
	return handle != nullptr;
}

int EraModSandbox::get_abi_version() const {
	return (int)era_wasm_abi_version();
}

int64_t EraModSandbox::load_mod(const String &p_manifest_json, const PackedByteArray &p_wasm_bytes) {
	if (handle == nullptr) {
		cpp_error = "EraModSandbox handle is null";
		return 0;
	}
	CharString m_u = p_manifest_json.utf8();
	return era_wasm_load_mod(handle, m_u.get_data(), p_wasm_bytes.ptr(), (size_t)p_wasm_bytes.size());
}

static String _normalize_semver(const String &p_v) {
	PackedStringArray parts = p_v.split(".", false);
	while (parts.size() < 3) {
		parts.push_back("0");
	}
	String out;
	for (int i = 0; i < 3; i++) {
		String seg = parts[i];
		if (not seg.is_valid_int()) {
			return "0.1.0";
		}
		if (i > 0) {
			out += ".";
		}
		out += seg;
	}
	return out;
}

// Godot JSON 解析把所有数字转成 double；Rust serde 的整数类型（u32/u64）不接受 1.0。
static Variant _intify_numbers(const Variant &p_val) {
	if (p_val.get_type() == Variant::FLOAT) {
		double d = (double)p_val;
		if (std::isfinite(d) && std::floor(d) == d) {
			return Variant((int64_t)d);
		}
		return p_val;
	}
	if (p_val.get_type() == Variant::DICTIONARY) {
		Dictionary in = p_val;
		Dictionary out;
		Array keys = in.keys();
		for (int i = 0; i < keys.size(); i++) {
			Variant k = keys[i];
			out[k] = _intify_numbers(in[k]);
		}
		return out;
	}
	if (p_val.get_type() == Variant::ARRAY) {
		Array in = p_val;
		Array out;
		for (int i = 0; i < in.size(); i++) {
			out.push_back(_intify_numbers(in[i]));
		}
		return out;
	}
	return p_val;
}

int64_t EraModSandbox::load_from_dir(const String &p_mod_dir) {
	return restore_from_dir(p_mod_dir, PackedByteArray());
}

int64_t EraModSandbox::restore_from_dir(const String &p_mod_dir, const PackedByteArray &p_restore_payload) {
	cpp_error = "";
	ProjectSettings *ps = ProjectSettings::get_singleton();
	String dir = ps != nullptr ? ps->globalize_path(p_mod_dir) : p_mod_dir;
	dir = dir.replace("\\", "/").rstrip("/");
	String manifest_path = dir + "/era.mod.json";
	if (!FileAccess::exists(manifest_path)) {
		cpp_error = "缺少 era.mod.json：" + manifest_path;
		return 0;
	}
	Variant parsed = JSON::parse_string(FileAccess::get_file_as_string(manifest_path));
	if (parsed.get_type() != Variant::DICTIONARY) {
		cpp_error = "era.mod.json 不是合法 JSON 对象";
		return 0;
	}
	Dictionary m = parsed;

	String manifest_json;
	String eff_id;
	Variant wm = m.get("wasm_manifest", Variant());
	if (wm.get_type() == Variant::DICTIONARY) {
		Dictionary wmd = _intify_numbers(wm);
		manifest_json = JSON::stringify(wmd);
		eff_id = String(wmd.get("id", m.get("id", dir.get_file())));
	} else {
		Dictionary synth;
		String dir_name = dir.get_file();
		synth["id"] = String(m.get("id", dir_name));
		synth["version"] = _normalize_semver(String(m.get("version", "1.0.0")));
		synth["abi_version"] = (int64_t)era_wasm_abi_version();
		synth["state_schema"] = _intify_numbers(m.get("state_schema", 1));
		synth["capabilities"] = m.get("wasm_capabilities", Array());
		synth["hooks"] = m.get("wasm_hooks", Array());
		manifest_json = JSON::stringify(synth);
		eff_id = String(synth["id"]);
	}

	String wasm_rel = String(m.get("wasm", "mod.wasm"));
	String wasm_path = dir + "/" + wasm_rel;
	if (!FileAccess::exists(wasm_path)) {
		cpp_error = "缺少 WASM 文件：" + wasm_path;
		return 0;
	}
	PackedByteArray bytes = FileAccess::get_file_as_bytes(wasm_path);
	if (handle == nullptr) {
		cpp_error = "EraModSandbox handle is null";
		return 0;
	}
	CharString m_u = manifest_json.utf8();
	if (p_restore_payload.size() > 0) {
		// load_mod_with_restore 拒绝同 id 重复装载；已装载时先取旧快照卸载，失败则用旧快照回滚。
		bool was_loaded = is_loaded(eff_id);
		PackedByteArray old_payload = was_loaded ? snapshot_payload(eff_id) : PackedByteArray();
		CharString id_u = eff_id.utf8();
		if (was_loaded) {
			era_wasm_unload_mod(handle, id_u.get_data());
		}
		int64_t new_gen = era_wasm_load_mod_with_restore(handle, m_u.get_data(), bytes.ptr(), (size_t)bytes.size(), p_restore_payload.ptr(), (size_t)p_restore_payload.size());
		if (new_gen > 0) {
			cpp_error = "";
			return new_gen;
		}
		String orig_err = read_error();
		if (was_loaded && old_payload.size() > 0) {
			era_wasm_load_mod_with_restore(handle, m_u.get_data(), bytes.ptr(), (size_t)bytes.size(), old_payload.ptr(), (size_t)old_payload.size());
		} else if (was_loaded) {
			era_wasm_load_mod(handle, m_u.get_data(), bytes.ptr(), (size_t)bytes.size());
		}
		cpp_error = orig_err;
		return 0;
	}
	return era_wasm_load_mod(handle, m_u.get_data(), bytes.ptr(), (size_t)bytes.size());
}

int EraModSandbox::unload_mod(const String &p_mod_id) {
	if (handle == nullptr) {
		return ERR_UNAVAILABLE;
	}
	CharString id_u = p_mod_id.utf8();
	return era_wasm_unload_mod(handle, id_u.get_data()) == 0 ? OK : FAILED;
}

PackedByteArray EraModSandbox::call_hook(const String &p_mod_id, const String &p_hook, const PackedByteArray &p_input) {
	PackedByteArray out;
	if (handle == nullptr) {
		return out;
	}
	CharString id_u = p_mod_id.utf8();
	CharString hk_u = p_hook.utf8();
	size_t len = 0;
	uint8_t *ptr = era_wasm_call_hook(handle, id_u.get_data(), hk_u.get_data(), p_input.ptr(), (size_t)p_input.size(), &len);
	if (ptr != nullptr) {
		if (len > 0) {
			out.resize((int64_t)len);
			memcpy(out.ptrw(), ptr, len);
		}
		era_bridge_free_buffer(ptr, len);
	}
	return out;
}

String EraModSandbox::call_hook_text(const String &p_mod_id, const String &p_hook, const String &p_input_text) {
	PackedByteArray bytes = p_input_text.to_utf8_buffer();
	PackedByteArray out = call_hook(p_mod_id, p_hook, bytes);
	if (!is_last_call_ok()) {
		return String();
	}
	return String::utf8(reinterpret_cast<const char *>(out.ptr()), (int)out.size());
}

PackedByteArray EraModSandbox::snapshot_payload(const String &p_mod_id) {
	PackedByteArray out;
	if (handle == nullptr) {
		return out;
	}
	CharString id_u = p_mod_id.utf8();
	size_t len = 0;
	uint8_t *ptr = era_wasm_snapshot_payload(handle, id_u.get_data(), &len);
	if (ptr != nullptr) {
		if (len > 0) {
			out.resize((int64_t)len);
			memcpy(out.ptrw(), ptr, len);
		}
		era_bridge_free_buffer(ptr, len);
	}
	return out;
}

Array EraModSandbox::get_mod_ids() const {
	if (handle == nullptr) {
		return Array();
	}
	size_t len = 0;
	uint8_t *ptr = era_wasm_mod_ids_json(handle, &len);
	Array out;
	if (ptr != nullptr) {
		String text = String::utf8(reinterpret_cast<const char *>(ptr), (int)len);
		era_bridge_free_buffer(ptr, len);
		Variant j = JSON::parse_string(text);
		if (j.get_type() == Variant::ARRAY) {
			return Array(j);
		}
	}
	return out;
}

bool EraModSandbox::is_loaded(const String &p_mod_id) const {
	return handle != nullptr && era_wasm_generation(handle, p_mod_id.utf8().get_data()) > 0;
}

int EraModSandbox::get_generation(const String &p_mod_id) const {
	if (handle == nullptr) {
		return 0;
	}
	return (int)era_wasm_generation(handle, p_mod_id.utf8().get_data());
}

bool EraModSandbox::is_last_call_ok() const {
	return handle != nullptr && era_wasm_last_call_ok(handle) != 0;
}

int EraModSandbox::get_last_fuel_used() const {
	if (handle == nullptr) {
		return 0;
	}
	return (int)era_wasm_last_fuel_used(handle);
}

int EraModSandbox::get_last_commands_applied() const {
	if (handle == nullptr) {
		return 0;
	}
	return (int)era_wasm_last_commands_applied(handle);
}

String EraModSandbox::read_error() const {
	if (!cpp_error.is_empty()) {
		return cpp_error;
	}
	if (handle == nullptr) {
		return "EraModSandbox handle is null";
	}
	char *s = era_wasm_last_error(handle);
	String out;
	if (s != nullptr) {
		out = String::utf8(s);
		era_bridge_free_cstr(s);
	}
	return out;
}

String EraModSandbox::get_last_error() const {
	return read_error();
}
