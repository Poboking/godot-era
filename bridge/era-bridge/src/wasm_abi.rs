//! L2 WASM Mod 沙箱 C ABI：薄封装 Rusera `rusera-mod-wasm`（wasmi=2.0.6 deterministic + fuel + 事务命令缓冲）。
//! 一个 `era_wasm_sandbox_new` 句柄对应一个 `ModRuntime`（可装载多个带依赖/能力白名单的 Mod）。
//! 缓冲释放统一复用 `era_bridge_free_buffer` 与 `era_bridge_free_cstr`。

use std::ffi::{c_char, c_void, CStr, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr;

use rusera_mod_sdk::abi::{ABI_VERSION, ALL_CAPABILITIES};
use rusera_mod_wasm::{Manifest, ModRuntime};

use crate::out_bytes;

struct WasmSandbox {
    rt: ModRuntime,
    last_error: String,
    last_call_ok: bool,
    last_fuel_used: u64,
    last_commands_applied: u64,
}

impl WasmSandbox {
    fn new() -> Self {
        Self {
            rt: ModRuntime::new(),
            last_error: String::new(),
            last_call_ok: true,
            last_fuel_used: 0,
            last_commands_applied: 0,
        }
    }

    fn fail(&mut self, msg: String) {
        self.last_call_ok = false;
        self.last_error = msg;
        self.last_fuel_used = 0;
        self.last_commands_applied = 0;
    }
}

unsafe fn cstr_arg(p: *const c_char) -> String {
    if p.is_null() {
        String::new()
    } else {
        CStr::from_ptr(p).to_string_lossy().into_owned()
    }
}

unsafe fn slice_arg<'a>(p: *const u8, len: usize) -> Option<&'a [u8]> {
    if len == 0 {
        return Some(&[]);
    }
    if p.is_null() {
        None
    } else {
        Some(std::slice::from_raw_parts(p, len))
    }
}

unsafe fn hmut<'a>(h: *mut c_void) -> Option<&'a mut WasmSandbox> {
    (h as *mut WasmSandbox).as_mut()
}

unsafe fn hconst<'a>(h: *const c_void) -> Option<&'a WasmSandbox> {
    (h as *const WasmSandbox).as_ref()
}

unsafe fn make_error_cstr(msg: &str) -> *mut c_char {
    let clean: Vec<char> = msg.chars().filter(|c| *c != '\0').collect();
    match CString::new(clean.into_iter().collect::<String>()) {
        Ok(cs) => cs.into_raw(),
        Err(_) => ptr::null_mut(),
    }
}

#[no_mangle]
pub extern "C" fn era_wasm_abi_version() -> u32 {
    ABI_VERSION
}

#[no_mangle]
pub extern "C" fn era_wasm_all_capabilities_json(out_len: *mut usize) -> *mut u8 {
    let json = serde_json::to_vec(&ALL_CAPABILITIES).unwrap_or_else(|_| b"[]".to_vec());
    unsafe { out_bytes(json, out_len) }
}

#[no_mangle]
pub extern "C" fn era_wasm_sandbox_new() -> *mut c_void {
    let s = catch_unwind(|| WasmSandbox::new());
    match s {
        Ok(sb) => Box::into_raw(Box::new(sb)) as *mut c_void,
        Err(_) => ptr::null_mut(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_sandbox_free(h: *mut c_void) {
    if !h.is_null() {
        drop(Box::from_raw(h as *mut WasmSandbox));
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_load_mod(
    h: *mut c_void,
    manifest_json: *const c_char,
    wasm_ptr: *const u8,
    wasm_len: usize,
) -> i64 {
    era_wasm_load_mod_with_restore(h, manifest_json, wasm_ptr, wasm_len, ptr::null(), 0)
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_load_mod_with_restore(
    h: *mut c_void,
    manifest_json: *const c_char,
    wasm_ptr: *const u8,
    wasm_len: usize,
    payload_ptr: *const u8,
    payload_len: usize,
) -> i64 {
    let Some(sb) = hmut(h) else { return 0 };
    let res = catch_unwind(AssertUnwindSafe(|| {
        let manifest_str = cstr_arg(manifest_json);
        let Some(wasm) = slice_arg(wasm_ptr, wasm_len) else {
            return Err("wasm 指针为空但长度非 0".to_string());
        };
        let manifest = Manifest::parse(&manifest_str).map_err(|e| format!("manifest 校验失败: {}", e))?;
        let payload = if payload_len > 0 {
            match slice_arg(payload_ptr, payload_len) {
                Some(p) => Some(p.to_vec()),
                None => return Err("snapshot payload 指针为空但长度非 0".to_string()),
            }
        } else {
            None
        };
        sb.rt
            .load_mod_with_restore(manifest, wasm, payload)
            .map_err(|e| format!("{}", e))
    }));
    match res {
        Ok(Ok(gen)) => {
            sb.last_call_ok = true;
            sb.last_error.clear();
            gen as i64
        }
        Ok(Err(msg)) => {
            sb.fail(msg);
            0
        }
        Err(_) => {
            sb.fail("load_mod 内部 panic 已拦截".to_string());
            0
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_unload_mod(h: *mut c_void, mod_id: *const c_char) -> i32 {
    let Some(sb) = hmut(h) else { return -1 };
    let res = catch_unwind(AssertUnwindSafe(|| sb.rt.unload_mod(&cstr_arg(mod_id))));
    match res {
        Ok(Ok(())) => {
            sb.last_call_ok = true;
            sb.last_error.clear();
            0
        }
        Ok(Err(e)) => {
            sb.fail(format!("{}", e));
            -1
        }
        Err(_) => {
            sb.fail("unload_mod panic 已拦截".to_string());
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_call_hook(
    h: *mut c_void,
    mod_id: *const c_char,
    hook: *const c_char,
    input_ptr: *const u8,
    input_len: usize,
    out_len: *mut usize,
) -> *mut u8 {
    let Some(sb) = hmut(h) else {
        if !out_len.is_null() { *out_len = 0; }
        return ptr::null_mut();
    };
    let res = catch_unwind(AssertUnwindSafe(|| {
        let Some(input) = slice_arg(input_ptr, input_len) else {
            return Err("input 指针为空但长度非 0".to_string());
        };
        sb.rt
            .call_hook(&cstr_arg(mod_id), &cstr_arg(hook), input)
            .map_err(|e| format!("{}", e))
    }));
    match res {
        Ok(Ok(r)) => {
            sb.last_call_ok = true;
            sb.last_error.clear();
            sb.last_fuel_used = r.fuel_used;
            sb.last_commands_applied = r.commands_applied as u64;
            out_bytes(r.output, out_len)
        }
        Ok(Err(msg)) => {
            sb.fail(msg);
            if !out_len.is_null() { *out_len = 0; }
            ptr::null_mut()
        }
        Err(_) => {
            sb.fail("call_hook panic 已拦截".to_string());
            if !out_len.is_null() { *out_len = 0; }
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_snapshot_payload(
    h: *mut c_void,
    mod_id: *const c_char,
    out_len: *mut usize,
) -> *mut u8 {
    let Some(sb) = hmut(h) else {
        if !out_len.is_null() { *out_len = 0; }
        return ptr::null_mut();
    };
    let res = catch_unwind(AssertUnwindSafe(|| {
        sb.rt.snapshot_mod(&cstr_arg(mod_id)).map(|s| s.payload).map_err(|e| format!("{}", e))
    }));
    match res {
        Ok(Ok(payload)) => {
            sb.last_call_ok = true;
            sb.last_error.clear();
            out_bytes(payload, out_len)
        }
        Ok(Err(msg)) => {
            sb.fail(msg);
            if !out_len.is_null() { *out_len = 0; }
            ptr::null_mut()
        }
        Err(_) => {
            sb.fail("snapshot_mod panic 已拦截".to_string());
            if !out_len.is_null() { *out_len = 0; }
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_mod_ids_json(h: *const c_void, out_len: *mut usize) -> *mut u8 {
    let ids: Vec<String> = match hconst(h) {
        Some(sb) => sb.rt.mod_ids(),
        None => Vec::new(),
    };
    let json = serde_json::to_vec(&ids).unwrap_or_else(|_| b"[]".to_vec());
    out_bytes(json, out_len)
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_generation(h: *const c_void, mod_id: *const c_char) -> i64 {
    match hconst(h) {
        Some(sb) => sb.rt.generation(&cstr_arg(mod_id)).unwrap_or(0) as i64,
        None => 0,
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_last_call_ok(h: *const c_void) -> i32 {
    match hconst(h) {
        Some(sb) if sb.last_call_ok => 1,
        _ => 0,
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_last_fuel_used(h: *const c_void) -> i64 {
    hconst(h).map_or(0, |sb| sb.last_fuel_used as i64)
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_last_commands_applied(h: *const c_void) -> i64 {
    hconst(h).map_or(0, |sb| sb.last_commands_applied as i64)
}

#[no_mangle]
pub unsafe extern "C" fn era_wasm_last_error(h: *const c_void) -> *mut c_char {
    match hconst(h) {
        Some(sb) => make_error_cstr(&sb.last_error),
        None => make_error_cstr("null wasm sandbox handle"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const HELLO_WASM: &[u8] = include_bytes!("../tests/fixtures/hello_guest.wasm");

    fn hello_manifest(caps_extra: &str, hooks_extra: &str) -> String {
        format!(
            "{{\"id\":\"godot.test_hello\",\"version\":\"1.0.0\",\"abi_version\":{},\"state_schema\":1,\
              \"capabilities\":[\"log\",\"console.write\",\"notify\"{}],\"hooks\":[\"ping\",\"greet\",\"counter\"{}]}}",
            ABI_VERSION, caps_extra, hooks_extra
        )
    }

    #[test]
    fn l2_wasm_load_ping_snapshot_restore_and_nonfatal_errors() {
        unsafe {
            let sb = era_wasm_sandbox_new();
            assert!(!sb.is_null());
            let m = CString::new(hello_manifest("", "")).unwrap();
            let gen = era_wasm_load_mod(sb, m.as_ptr(), HELLO_WASM.as_ptr(), HELLO_WASM.len());
            assert!(gen > 0, "load failed: {:?}", CStr::from_ptr(era_wasm_last_error(sb)));
            assert_eq!(era_wasm_generation(sb, c"godot.test_hello".as_ptr()), gen);

            let mut out_len: usize = 0;
            let out = era_wasm_call_hook(sb, c"godot.test_hello".as_ptr(), c"ping".as_ptr(), ptr::null(), 0, &mut out_len);
            assert!(!out.is_null() && era_wasm_last_call_ok(sb) == 1);
            assert_eq!(std::slice::from_raw_parts(out, out_len), b"pong");
            crate::era_bridge_free_buffer(out, out_len);
            assert!(era_wasm_last_commands_applied(sb) >= 1, "ping 的 notify 命令应提交到世界");

            // 快照导出后用 restore 路径重新装载
            let sp = era_wasm_snapshot_payload(sb, c"godot.test_hello".as_ptr(), &mut out_len);
            assert!(!sp.is_null() && era_wasm_last_call_ok(sb) == 1);
            let sp_slice = std::slice::from_raw_parts(sp, out_len).to_vec();
            crate::era_bridge_free_buffer(sp, out_len);
            assert!(era_wasm_unload_mod(sb, c"godot.test_hello".as_ptr()) == 0);

            let gen2 = era_wasm_load_mod_with_restore(
                sb, m.as_ptr(), HELLO_WASM.as_ptr(), HELLO_WASM.len(), sp_slice.as_ptr(), sp_slice.len(),
            );
            assert!(gen2 > gen, "restore 后应分配新代际");

            // 未声明 hook：非致命，报错后 ping 仍可用
            let bad_out = era_wasm_call_hook(sb, c"godot.test_hello".as_ptr(), c"not_declared".as_ptr(), ptr::null(), 0, &mut out_len);
            assert!(bad_out.is_null() && era_wasm_last_call_ok(sb) == 0);
            assert!(!CStr::from_ptr(era_wasm_last_error(sb)).to_bytes().is_empty());
            crate::era_bridge_free_cstr(era_wasm_last_error(sb));

            let ok_out = era_wasm_call_hook(sb, c"godot.test_hello".as_ptr(), c"ping".as_ptr(), ptr::null(), 0, &mut out_len);
            assert!(!ok_out.is_null() && era_wasm_last_call_ok(sb) == 1, "非致命错误后实例不应被毒化");
            crate::era_bridge_free_buffer(ok_out, out_len);

            era_wasm_sandbox_free(sb);
        }
    }

    #[test]
    fn l2_wasm_rejects_bad_wasm_unknown_cap_and_bad_abi_without_panic() {
        unsafe {
            let sb = era_wasm_sandbox_new();
            let m = CString::new(hello_manifest("", "")).unwrap();
            let bad_wasm = b"not a wasm module";
            assert_eq!(era_wasm_load_mod(sb, m.as_ptr(), bad_wasm.as_ptr(), bad_wasm.len()), 0);
            assert_eq!(era_wasm_last_call_ok(sb), 0);

            let bad_cap = CString::new(hello_manifest(",\"fs.exec\"", "")).unwrap();
            assert_eq!(era_wasm_load_mod(sb, bad_cap.as_ptr(), HELLO_WASM.as_ptr(), HELLO_WASM.len()), 0);

            let bad_abi = CString::new(hello_manifest("", "").replace(&format!("\"abi_version\":{}", ABI_VERSION), "\"abi_version\":999")).unwrap();
            assert_eq!(era_wasm_load_mod(sb, bad_abi.as_ptr(), HELLO_WASM.as_ptr(), HELLO_WASM.len()), 0);
            crate::era_bridge_free_cstr(era_wasm_last_error(sb));

            era_wasm_sandbox_free(sb);
        }
    }
}
