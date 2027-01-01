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

	Error open_project(const String &p_project_dir, const String &p_profile = "");
	void close();
	bool is_open() const;
	bool is_running() const;

	int tick(double p_delta_sec = 0.0);
	Error submit_input(const Variant &p_input_value);

	PackedByteArray encode_snapshot();
	Error decode_snapshot(const PackedByteArray &p_data);

	String take_console_text();
	String take_events();
	int get_state_code() const;
	int get_wait_kind_code() const;
	String get_last_error() const;
	Dictionary get_diagnostics() const;
};
