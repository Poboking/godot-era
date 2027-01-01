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
char *era_bridge_last_error(const void *h);
void era_bridge_free_cstr(char *s);
void era_bridge_free_buffer(uint8_t *ptr, size_t len);
uint8_t *era_bridge_diagnostics_json(const void *h, size_t *out_len);
}
