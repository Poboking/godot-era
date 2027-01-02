#include "era_erb_session.h"

#include "bridge_abi.h"
#include "core/config/project_settings.h"
#include "core/io/dir_access.h"
#include "core/io/json.h"
#include "core/math/math_funcs.h"
#include "core/object/class_db.h"
#include "core/object/method_bind.h"

#include <algorithm>
#include <cstring>

void EraErbSession::_bind_methods() {
	ClassDB::bind_method(D_METHOD("open_project", "project_dir", "profile", "erbc_dir", "write_root"), &EraErbSession::open_project, DEFVAL(""), DEFVAL(""), DEFVAL(""));
	ClassDB::bind_method(D_METHOD("close"), &EraErbSession::close);
	ClassDB::bind_method(D_METHOD("is_open"), &EraErbSession::is_open);
	ClassDB::bind_method(D_METHOD("is_running"), &EraErbSession::is_running);
	ClassDB::bind_method(D_METHOD("tick", "delta_sec"), &EraErbSession::tick, DEFVAL(0.0));
	ClassDB::bind_method(D_METHOD("submit_input", "input_value"), &EraErbSession::submit_input);
	ClassDB::bind_method(D_METHOD("submit_button_int", "value"), &EraErbSession::submit_button_int);
	ClassDB::bind_method(D_METHOD("submit_button_str", "value"), &EraErbSession::submit_button_str);
	ClassDB::bind_method(D_METHOD("submit_any_key"), &EraErbSession::submit_any_key);
	ClassDB::bind_method(D_METHOD("call_function", "name"), &EraErbSession::call_function);
	ClassDB::bind_method(D_METHOD("get_frame"), &EraErbSession::get_frame);
	ClassDB::bind_method(D_METHOD("get_gfx_bytes"), &EraErbSession::get_gfx_bytes);
	ClassDB::bind_method(D_METHOD("submit_cbg_click", "value", "x", "y", "client_h"), &EraErbSession::submit_cbg_click);
	ClassDB::bind_method(D_METHOD("encode_snapshot"), &EraErbSession::encode_snapshot);
	ClassDB::bind_method(D_METHOD("decode_snapshot", "data"), &EraErbSession::decode_snapshot);
	ClassDB::bind_method(D_METHOD("take_console_text"), &EraErbSession::take_console_text);
	ClassDB::bind_method(D_METHOD("take_events"), &EraErbSession::take_events);
	ClassDB::bind_method(D_METHOD("get_state_code"), &EraErbSession::get_state_code);
	ClassDB::bind_method(D_METHOD("get_wait_kind_code"), &EraErbSession::get_wait_kind_code);
	ClassDB::bind_method(D_METHOD("get_last_error"), &EraErbSession::get_last_error);
	ClassDB::bind_method(D_METHOD("get_diagnostics"), &EraErbSession::get_diagnostics);
}

EraErbSession::~EraErbSession() {
	close();
}

Error EraErbSession::open_project(const String &p_project_dir, const String &p_profile, const String &p_erbc_dir, const String &p_write_root) {
	close();
	profile_name = p_profile;

	ProjectSettings *ps = ProjectSettings::get_singleton();
	String gr = ps != nullptr ? ps->globalize_path(p_project_dir) : p_project_dir;
	gr = gr.replace("\\", "/").strip_edges();

	String base = gr.rstrip("/");
	base = base.get_file();
	if (base.is_empty()) {
		base = "legacy";
	}
	base = base.validate_filename();
	if (base.is_empty()) {
		base = "legacy";
	}
	if (!p_profile.is_empty()) {
		base += "_" + p_profile.validate_filename();
	}

	String wr;
	if (!p_write_root.is_empty()) {
		wr = ps != nullptr ? ps->globalize_path(p_write_root) : p_write_root;
		DirAccess::make_dir_recursive_absolute(wr);
	} else {
		String wr_rel = "user://legacy_erb/" + base;
		DirAccess::make_dir_recursive_absolute(wr_rel);
		wr = ps != nullptr ? ps->globalize_path(wr_rel) : wr_rel;
	}
	wr = wr.replace("\\", "/");

	String ed;
	if (!p_erbc_dir.is_empty()) {
		ed = ps != nullptr ? ps->globalize_path(p_erbc_dir) : p_erbc_dir;
		ed = ed.replace("\\", "/");
	}

	String entry = "";
	CharString gr_u = gr.utf8();
	CharString wr_u = wr.utf8();
	CharString en_u = entry.utf8();
	CharString ed_u = ed.utf8();

	handle = era_bridge_open(gr_u.get_data(), ed_u.get_data(), wr_u.get_data(), en_u.get_data());
	if (handle == nullptr || !era_bridge_is_open(handle)) {
		last_error_text = read_error();
		if (handle != nullptr) {
			era_bridge_close(handle);
			handle = nullptr;
		}
		running = false;
		WARN_PRINT(("EraErbSession open_project failed: " + last_error_text).utf8().get_data());
		return ERR_CANT_OPEN;
	}
	running = true;
	last_error_text = "";
	return OK;
}

void EraErbSession::close() {
	if (handle != nullptr) {
		era_bridge_close(handle);
		handle = nullptr;
	}
	running = false;
}

bool EraErbSession::is_open() const {
	return handle != nullptr && era_bridge_is_open(handle) != 0;
}

bool EraErbSession::is_running() const {
	return running && is_open();
}

int EraErbSession::tick(double p_delta_sec) {
	if (handle == nullptr) {
		return -1;
	}
	uint64_t delta_ms = 16;
	if (p_delta_sec > 0.0) {
		delta_ms = (uint64_t)std::max(1.0, Math::round(p_delta_sec * 1000.0));
	}
	return era_bridge_tick(handle, delta_ms);
}

Error EraErbSession::submit_input(const Variant &p_input_value) {
	if (handle == nullptr) {
		return ERR_UNAVAILABLE;
	}
	switch (p_input_value.get_type()) {
		case Variant::INT:
		case Variant::FLOAT: {
			int err = era_bridge_submit_choice(handle, (int64_t)p_input_value);
			return err == 0 ? OK : FAILED;
		}
		case Variant::STRING:
		case Variant::STRING_NAME: {
			String s = p_input_value;
			CharString cs = s.utf8();
			int err = era_bridge_submit_line(handle, cs.get_data());
			return err == 0 ? OK : FAILED;
		}
		default:
			return ERR_INVALID_PARAMETER;
	}
}

Error EraErbSession::submit_button_int(int64_t p_value) {
	if (handle == nullptr) {
		return ERR_UNAVAILABLE;
	}
	return era_bridge_submit_button_int(handle, p_value) == 0 ? OK : FAILED;
}

Error EraErbSession::submit_button_str(const String &p_value) {
	if (handle == nullptr) {
		return ERR_UNAVAILABLE;
	}
	CharString cs = p_value.utf8();
	return era_bridge_submit_button_str(handle, cs.get_data()) == 0 ? OK : FAILED;
}

Error EraErbSession::submit_any_key() {
	if (handle == nullptr) {
		return ERR_UNAVAILABLE;
	}
	return era_bridge_submit_any_key(handle) == 0 ? OK : FAILED;
}

Error EraErbSession::call_function(const String &p_name) {
	if (handle == nullptr) {
		return ERR_UNAVAILABLE;
	}
	CharString cs = p_name.utf8();
	return era_bridge_call_function(handle, cs.get_data()) == 0 ? OK : FAILED;
}

Dictionary EraErbSession::get_frame() {
	if (handle == nullptr) {
		return Dictionary();
	}
	size_t len = 0;
	uint8_t *ptr = era_bridge_frame_json(handle, &len);
	Variant parsed = take_string_buffer(ptr, (uint64_t)len);
	String json_text = parsed.get_type() == Variant::STRING ? String(parsed) : String();
	Variant j = JSON::parse_string(json_text);
	if (j.get_type() == Variant::DICTIONARY) {
		return j;
	}
	return Dictionary();
}

PackedByteArray EraErbSession::get_gfx_bytes() {
	PackedByteArray out;
	if (handle == nullptr) {
		return out;
	}
	size_t len = 0;
	uint8_t *ptr = era_bridge_gfx_bytes(handle, &len);
	if (ptr != nullptr && len > 0) {
		out.resize((int64_t)len);
		memcpy(out.ptrw(), ptr, len);
	}
	if (ptr != nullptr) {
		era_bridge_free_buffer(ptr, len);
	}
	return out;
}

Error EraErbSession::submit_cbg_click(int64_t p_value, int32_t p_x, int32_t p_y, int32_t p_client_h) {
	if (handle == nullptr) {
		return ERR_UNAVAILABLE;
	}
	return era_bridge_submit_cbg_click(handle, p_value, p_x, p_y, p_client_h) == 0 ? OK : FAILED;
}

PackedByteArray EraErbSession::encode_snapshot() {
	PackedByteArray out;
	if (handle == nullptr) {
		return out;
	}
	size_t len = 0;
	uint8_t *ptr = era_bridge_encode_snapshot(handle, &len);
	if (ptr != nullptr && len > 0) {
		out.resize((int64_t)len);
		memcpy(out.ptrw(), ptr, len);
	}
	if (ptr != nullptr) {
		era_bridge_free_buffer(ptr, len);
	}
	return out;
}

Error EraErbSession::decode_snapshot(const PackedByteArray &p_data) {
	if (handle == nullptr) {
		return ERR_UNAVAILABLE;
	}
	if (p_data.is_empty()) {
		return ERR_INVALID_DATA;
	}
	int err = era_bridge_decode_snapshot(handle, p_data.ptr(), (size_t)p_data.size());
	return err == 0 ? OK : ERR_INVALID_DATA;
}

Variant EraErbSession::take_string_buffer(uint8_t *ptr, uint64_t len) const {
	if (ptr == nullptr || len == 0) {
		if (ptr != nullptr) {
			era_bridge_free_buffer(ptr, len);
		}
		return String();
	}
	String s = String::utf8(reinterpret_cast<const char *>(ptr), (int)len);
	era_bridge_free_buffer(ptr, len);
	return s;
}

String EraErbSession::take_console_text() {
	if (handle == nullptr) {
		return String();
	}
	size_t len = 0;
	uint8_t *ptr = era_bridge_take_console(handle, &len);
	return take_string_buffer(ptr, (uint64_t)len);
}

String EraErbSession::take_events() {
	if (handle == nullptr) {
		return String();
	}
	size_t len = 0;
	uint8_t *ptr = era_bridge_take_events(handle, &len);
	return take_string_buffer(ptr, (uint64_t)len);
}

int EraErbSession::get_state_code() const {
	return handle != nullptr ? era_bridge_state(handle) : -1;
}

int EraErbSession::get_wait_kind_code() const {
	return handle != nullptr ? era_bridge_waiting(handle) : 0;
}

String EraErbSession::read_error() const {
	if (handle == nullptr) {
		return "EraErbSession handle is null";
	}
	char *s = era_bridge_last_error(handle);
	String out;
	if (s != nullptr) {
		out = String::utf8(s);
		era_bridge_free_cstr(s);
	}
	return out;
}

String EraErbSession::get_last_error() const {
	return read_error();
}

Dictionary EraErbSession::get_diagnostics() const {
	Dictionary out;
	if (handle == nullptr) {
		out["open"] = false;
		out["state"] = "unavailable";
		return out;
	}
	size_t len = 0;
	uint8_t *ptr = era_bridge_diagnostics_json(handle, &len);
	Variant parsed = take_string_buffer(ptr, (uint64_t)len);
	String json_text = parsed.get_type() == Variant::STRING ? String(parsed) : String();
	Variant j = JSON::parse_string(json_text);
	if (j.get_type() == Variant::DICTIONARY) {
		return j;
	}
	out["open"] = is_open();
	out["parse_error"] = true;
	return out;
}
