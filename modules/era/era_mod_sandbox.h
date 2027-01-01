#pragma once

#include "core/object/ref_counted.h"
#include "core/variant/variant.h"

class EraModSandbox : public RefCounted {
	GDCLASS(EraModSandbox, RefCounted);

	void *handle = nullptr;
	String cpp_error;

	String read_error() const;

protected:
	static void _bind_methods();

public:
	EraModSandbox();
	~EraModSandbox();

	void close();
	bool is_available() const;
	int get_abi_version() const;

	int64_t load_mod(const String &p_manifest_json, const PackedByteArray &p_wasm_bytes);
	int64_t load_from_dir(const String &p_mod_dir);
	int64_t restore_from_dir(const String &p_mod_dir, const PackedByteArray &p_restore_payload);
	int unload_mod(const String &p_mod_id);

	PackedByteArray call_hook(const String &p_mod_id, const String &p_hook, const PackedByteArray &p_input = PackedByteArray());
	String call_hook_text(const String &p_mod_id, const String &p_hook, const String &p_input_text = "");

	PackedByteArray snapshot_payload(const String &p_mod_id);
	Array get_mod_ids() const;
	bool is_loaded(const String &p_mod_id) const;
	int get_generation(const String &p_mod_id) const;

	bool is_last_call_ok() const;
	int get_last_fuel_used() const;
	int get_last_commands_applied() const;
	String get_last_error() const;
};
