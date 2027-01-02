#pragma once

#include "core/io/json.h"
#include "core/object/ref_counted.h"
#include "core/templates/vector.h"
#include "core/variant/variant.h"

class EraErbSession : public RefCounted {
	GDCLASS(EraErbSession, RefCounted);

	void *handle = nullptr;
	bool running = false;
	String profile_name;
	String last_error_text;

	String read_error() const;
	Variant take_string_buffer(uint8_t *ptr, uint64_t len) const;

protected:
	static void _bind_methods();

public:
	EraErbSession() = default;
	~EraErbSession();

	Error open_project(const String &p_project_dir, const String &p_profile = "", const String &p_erbc_dir = "", const String &p_write_root = "");
	void close();
	bool is_open() const;
	bool is_running() const;

	int tick(double p_delta_sec = 0.0);
	Error submit_input(const Variant &p_input_value);
	Error submit_button_int(int64_t p_value);
	Error submit_button_str(const String &p_value);
	Error submit_any_key();
	Error call_function(const String &p_name);
	Dictionary get_frame();
	PackedByteArray get_gfx_bytes();
	Error submit_cbg_click(int64_t p_value, int32_t p_x, int32_t p_y, int32_t p_client_h);

	PackedByteArray encode_snapshot();
	Error decode_snapshot(const PackedByteArray &p_data);

	String take_console_text();
	String take_events();
	int get_state_code() const;
	int get_wait_kind_code() const;
	String get_last_error() const;
	Dictionary get_diagnostics() const;
};
