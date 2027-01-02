#pragma once

#include <cstddef>
#include <cstdint>

// C ABI exported by bridge/era-bridge (Rust staticlib). Keep in exact sync with src/lib.rs.
extern "C" {
void *era_bridge_open(const char *game_root, const char *erbc_dir, const char *write_root, const char *entry);
void era_bridge_close(void *h);
int era_bridge_is_open(const void *h);
int era_bridge_tick(void *h, uint64_t delta_ms);
int era_bridge_submit_choice(void *h, int64_t choice);
int era_bridge_submit_line(void *h, const char *text);
int era_bridge_state(const void *h);
int era_bridge_waiting(const void *h);
uint8_t *era_bridge_take_console(void *h, size_t *out_len);
uint8_t *era_bridge_take_events(void *h, size_t *out_len);
uint8_t *era_bridge_encode_snapshot(void *h, size_t *out_len);
int era_bridge_decode_snapshot(void *h, const uint8_t *data, size_t len);
uint8_t *era_bridge_frame_json(void *h, size_t *out_len);
uint8_t *era_bridge_gfx_bytes(const void *h, size_t *out_len);
int era_bridge_submit_cbg_click(void *h, int64_t value, int32_t x, int32_t y, int32_t client_h);
int era_bridge_submit_button_int(void *h, int64_t value);
int era_bridge_submit_button_str(void *h, const char *text);
int era_bridge_submit_any_key(void *h);
int era_bridge_call_function(void *h, const char *name);
char *era_bridge_last_error(const void *h);
void era_bridge_free_cstr(char *s);
void era_bridge_free_buffer(uint8_t *ptr, size_t len);
uint8_t *era_bridge_diagnostics_json(const void *h, size_t *out_len);

// L2 WASM Mod sandbox C ABI (bridge/era-bridge/src/wasm_abi.rs)
uint32_t era_wasm_abi_version(void);
uint8_t *era_wasm_all_capabilities_json(size_t *out_len);
void *era_wasm_sandbox_new(void);
void era_wasm_sandbox_free(void *h);
int64_t era_wasm_load_mod(void *h, const char *manifest_json, const uint8_t *wasm_ptr, size_t wasm_len);
int64_t era_wasm_load_mod_with_restore(void *h, const char *manifest_json, const uint8_t *wasm_ptr, size_t wasm_len, const uint8_t *payload_ptr, size_t payload_len);
int era_wasm_unload_mod(void *h, const char *mod_id);
uint8_t *era_wasm_call_hook(void *h, const char *mod_id, const char *hook, const uint8_t *input_ptr, size_t input_len, size_t *out_len);
uint8_t *era_wasm_snapshot_payload(void *h, const char *mod_id, size_t *out_len);
uint8_t *era_wasm_mod_ids_json(const void *h, size_t *out_len);
int64_t era_wasm_generation(const void *h, const char *mod_id);
int era_wasm_last_call_ok(const void *h);
int64_t era_wasm_last_fuel_used(const void *h);
int64_t era_wasm_last_commands_applied(const void *h);
char *era_wasm_last_error(const void *h);
}
