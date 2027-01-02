//! `era-bridge`：godot-era 的 Legacy ERB Rust 薄桥。
//!
//! 直接依赖 Rusera 的 `rusera-vm-session` 生产装配源 `SessionBootSpec`（不走计划退场的
//! `rusera-kernel-ffi` C ABI），向 `modules/era`（Godot custom_modules C++ 模块）导出稳定的
//! 不透明句柄 C ABI。所有可跨边界返回的缓冲均由本库分配并通过 `era_bridge_free_buffer` 释放。

use std::ffi::{c_char, CStr};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::{Path, PathBuf};
use std::ptr;

use rusera_vm_exec::FlatStmtSource;
#[cfg(test)]
use rusera_vm_exec::FlatImage;
use rusera_vm_session::{
    InputEvent, Session, SessionBootSpec, SessionState, WaitKind,
};
use serde_json::json;

mod legacy_frame;
mod legacy_rich;
mod wasm_abi;

pub const STATE_TITLE: i32 = 0;
pub const STATE_INITIALIZE: i32 = 1;
pub const STATE_RUNNING: i32 = 2;
pub const STATE_WAIT_INPUT: i32 = 3;
pub const STATE_FINISHED: i32 = 4;
pub const STATE_FAULT: i32 = 5;
pub const STATE_UNAVAILABLE: i32 = -1;

const WAIT_NONE: i32 = 0;
const WAIT_INPUT: i32 = 1;
const WAIT_TIME: i32 = 2;
const WAIT_OPENING_MENU: i32 = 3;

trait SessionOps {
    fn tick(&mut self, now_ms: u64) -> Result<(i32, bool, Option<i64>), String>;
    fn state_code(&self) -> i32;
    fn waiting_code(&self) -> i32;
    fn submit_input(&mut self, event: InputEvent);
    fn take_console_text(&mut self) -> String;
    fn export_snapshot(&self) -> Result<Vec<u8>, String>;
    fn import_snapshot(&mut self, bytes: &[u8]) -> Result<(), String>;
    fn take_event_summaries(&mut self) -> Vec<String>;
    fn frame_json(&self, game_root: &str) -> serde_json::Value;
    fn gfx_bytes(&self) -> Vec<u8>;
    fn submit_button(&mut self, kind: &str, int_val: i64, str_val: &str);
    fn submit_cbg_click(&mut self, value: i64, x: i32, y: i32, client_h: i32);
    fn submit_any_key(&mut self);
    fn call_func(&mut self, name: &str, now_ms: u64) -> Result<(), String>;
}

impl<S: FlatStmtSource> SessionOps for Session<S> {
    fn tick(&mut self, now_ms: u64) -> Result<(i32, bool, Option<i64>), String> {
        self.tick(now_ms)
            .map(|r| (state_to_code(r.state), r.budget_exhausted, r.returned))
            .map_err(|e| e.to_string())
    }

    fn state_code(&self) -> i32 {
        state_to_code(self.state())
    }

    fn waiting_code(&self) -> i32 {
        match self.waiting() {
            None => WAIT_NONE,
            Some(WaitKind::Input) => WAIT_INPUT,
            Some(WaitKind::Time { .. }) => WAIT_TIME,
            Some(WaitKind::OpeningMenu) => WAIT_OPENING_MENU,
        }
    }

    fn submit_input(&mut self, event: InputEvent) {
        self.submit_input(event);
    }

    fn take_console_text(&mut self) -> String {
        self.take_console_text()
    }

    fn export_snapshot(&self) -> Result<Vec<u8>, String> {
        self.export_snapshot().map_err(|e| e.to_string())
    }

    fn import_snapshot(&mut self, bytes: &[u8]) -> Result<(), String> {
        self.import_snapshot(bytes).map_err(|e| e.to_string())
    }

    fn take_event_summaries(&mut self) -> Vec<String> {
        self.take_events()
            .into_iter()
            .map(|e| format!("{e:?}"))
            .collect()
    }

    fn frame_json(&self, game_root: &str) -> serde_json::Value {
        legacy_frame::build_frame(self, game_root)
    }

    fn gfx_bytes(&self) -> Vec<u8> {
        legacy_rich::build_gfx_bytes(self)
    }

    fn submit_button(&mut self, kind: &str, int_val: i64, str_val: &str) {
        legacy_frame::submit_button_value(self, kind, int_val, str_val);
    }

    fn submit_cbg_click(&mut self, value: i64, x: i32, y: i32, client_h: i32) {
        if self.state() == SessionState::WaitInput {
            if let Ok(true) = self.submit_cbg_button(value, x, y, client_h.max(1) as u32, 0x10_0000) {
                return;
            }
        }
        legacy_frame::submit_button_value(self, "int", value, &value.to_string());
    }

    fn submit_any_key(&mut self) {
        self.submit_input(InputEvent::Line(String::new()));
    }

    fn call_func(&mut self, name: &str, now_ms: u64) -> Result<(), String> {
        self.call_function(name, now_ms)
            .map(|_| ())
            .map_err(|e| e.to_string())
    }
}

pub struct BridgeHandle {
    session: Option<Box<dyn SessionOps>>,
    now_ms: u64,
    tick_count: u64,
    last_error: String,
    game_root: String,
    erbc_dir: String,
    entry: String,
    warnings: Vec<String>,
    budget_exhausted: bool,
    returned: Option<i64>,
}

impl BridgeHandle {
    fn new_empty(game_root: String, erbc_dir: String, entry: String) -> Self {
        Self {
            session: None,
            now_ms: 0,
            tick_count: 0,
            last_error: String::new(),
            game_root,
            erbc_dir,
            entry,
            warnings: Vec::new(),
            budget_exhausted: false,
            returned: None,
        }
    }

    #[cfg(test)]
    fn from_session(
        session: Session<impl FlatStmtSource + 'static>,
        game_root: String,
        erbc_dir: String,
        entry: String,
        warnings: Vec<String>,
    ) -> Self {
        let mut h = Self::new_empty(game_root, erbc_dir, entry);
        h.warnings = warnings;
        h.session = Some(Box::new(session));
        h
    }
}

fn state_to_code(s: SessionState) -> i32 {
    match s {
        SessionState::Title => STATE_TITLE,
        SessionState::Initialize => STATE_INITIALIZE,
        SessionState::Running => STATE_RUNNING,
        SessionState::WaitInput => STATE_WAIT_INPUT,
        SessionState::Finished => STATE_FINISHED,
        SessionState::Fault => STATE_FAULT,
    }
}

fn state_name(code: i32) -> &'static str {
    match code {
        STATE_TITLE => "title",
        STATE_INITIALIZE => "initialize",
        STATE_RUNNING => "running",
        STATE_WAIT_INPUT => "wait_input",
        STATE_FINISHED => "finished",
        STATE_FAULT => "fault",
        _ => "unavailable",
    }
}

unsafe fn read_cstr(p: *const c_char) -> String {
    if p.is_null() {
        return String::new();
    }
    CStr::from_ptr(p).to_string_lossy().into_owned()
}

pub(crate) unsafe fn out_bytes(data: Vec<u8>, out_len: *mut usize) -> *mut u8 {
    let mut b = data.into_boxed_slice();
    if !out_len.is_null() {
        *out_len = b.len();
    }
    if b.is_empty() {
        // 非空悬挂指针表示 0 长度缓冲，统一由 slice 重建释放
        b = Box::new([0u8]);
        if !out_len.is_null() {
            *out_len = 0;
        }
    }
    let raw = Box::into_raw(b) as *mut u8;
    raw
}

/// 解析 ERB 工程目录与 erbc 目录：
/// - 若 erbc_dir 显式给定则直接用；
/// - 否则在 game_root 下依次查找 program.erbc（根目录本身）、erbc/、erbc.v1/、build/erbc/。
fn resolve_erbc_dir(game_root: &Path, explicit_erbc_dir: &str) -> PathBuf {
    if !explicit_erbc_dir.trim().is_empty() {
        return PathBuf::from(explicit_erbc_dir);
    }
    for rel in ["", "erbc", "erbc.v1", "build/erbc"] {
        let cand = if rel.is_empty() {
            game_root.to_path_buf()
        } else {
            game_root.join(rel)
        };
        if cand.join("program.erbc").is_file() {
            return cand;
        }
    }
    game_root.to_path_buf()
}

fn open_session_inner(
    game_root_str: &str,
    explicit_erbc_dir: &str,
    write_root_str: &str,
    entry_str: &str,
) -> BridgeHandle {
    let game_root = PathBuf::from(game_root_str);
    let erbc_dir = resolve_erbc_dir(&game_root, explicit_erbc_dir);
    let entry = if entry_str.trim().is_empty() {
        "SYSTEM_TITLE".to_string()
    } else {
        entry_str.trim().to_string()
    };
    let mut h = BridgeHandle::new_empty(
        game_root_str.to_string(),
        erbc_dir.to_string_lossy().into_owned(),
        entry.clone(),
    );
    let write_root_opt = if write_root_str.trim().is_empty() {
        None
    } else {
        Some(PathBuf::from(write_root_str))
    };
    if let Some(wr) = &write_root_opt {
        if wr.as_path() != game_root.as_path() {
            match seed_plugins_into_write_root(&game_root, wr) {
                Ok(0) => {}
                Ok(n) => h.warnings.push(format!("已从只读游戏根复制 {n} 个 plugins 种子文件到隔离写根")),
                Err(e) => h.warnings.push(format!("plugins 种子复制告警: {e}")),
            }
        }
    }
    let spec = SessionBootSpec {
        erbc_dir: erbc_dir.clone(),
        game_root: game_root.clone(),
        write_root: write_root_opt,
        entry: entry.clone(),
        max_lines: 2000,
        rand_seed: Some(20270101),
        ..SessionBootSpec::default()
    };
    match spec.open_erbc() {
        Ok(booted) => {
            h.warnings = booted.warnings.clone();
            h.session = Some(Box::new(booted.into_session()));
        }
        Err(e) => {
            h.last_error = e.to_string();
        }
    }
    h
}

/// 隔离写根下把游戏根 `plugins/` 中的普通文件以「复制、绝不覆盖已存在文件」补齐到写根。
/// 不用软链接/联接，杜绝脚本经 EXISTFILE/SAVE 写穿回原游戏目录；也不跟随符号链接出界。
fn seed_plugins_into_write_root(game_root: &Path, write_root: &Path) -> Result<usize, String> {
    let src_root = game_root.join("plugins");
    if !src_root.is_dir() {
        return Ok(0);
    }
    fn walk(src: &Path, dst: &Path, depth: u32, copied: &mut usize) -> Result<(), String> {
        if depth > 4 {
            return Ok(());
        }
        std::fs::create_dir_all(dst).map_err(|e| format!("{}: {e}", dst.display()))?;
        let rd = std::fs::read_dir(src).map_err(|e| format!("{}: {e}", src.display()))?;
        for ent in rd {
            let ent = ent.map_err(|e| e.to_string())?;
            let ft = ent.file_type().map_err(|e| e.to_string())?;
            let s = ent.path();
            let d = dst.join(ent.file_name());
            if ft.is_dir() {
                walk(&s, &d, depth + 1, copied)?;
            } else if ft.is_file() && !d.exists() {
                std::fs::copy(&s, &d).map_err(|e| format!("{} -> {}: {e}", s.display(), d.display()))?;
                *copied += 1;
            }
        }
        Ok(())
    }
    let mut copied = 0usize;
    walk(&src_root, &write_root.join("plugins"), 0, &mut copied)?;
    Ok(copied)
}

#[cfg(test)]
fn from_assembled_image(image: FlatImage, entry: &str) -> BridgeHandle {
    let spec = SessionBootSpec {
        entry: entry.to_string(),
        no_save_global: true,
        install_title_save_binding: false,
        rand_seed: Some(20270101),
        ..SessionBootSpec::default()
    };
    match spec.assemble_image(image) {
        Ok(booted) => {
            let w = booted.warnings.clone();
            BridgeHandle::from_session(booted.session, "<memory>".into(), "<memory>".into(), entry.to_string(), w)
        }
        Err(e) => {
            let mut h = BridgeHandle::new_empty("<memory>".into(), "<memory>".into(), entry.to_string());
            h.last_error = e.to_string();
            h
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_open(
    game_root: *const c_char,
    erbc_dir: *const c_char,
    write_root: *const c_char,
    entry: *const c_char,
) -> *mut BridgeHandle {
    let gr = read_cstr(game_root);
    let ed = read_cstr(erbc_dir);
    let wr = read_cstr(write_root);
    let en = read_cstr(entry);
    let res = catch_unwind(AssertUnwindSafe(|| open_session_inner(&gr, &ed, &wr, &en)));
    let h = res.unwrap_or_else(|_| {
        let mut h = BridgeHandle::new_empty(gr, ed, en);
        h.last_error = "era-bridge open panicked internally".to_string();
        h
    });
    Box::into_raw(Box::new(h))
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_close(h: *mut BridgeHandle) {
    if !h.is_null() {
        drop(Box::from_raw(h));
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_is_open(h: *const BridgeHandle) -> i32 {
    if h.is_null() {
        return 0;
    }
    (*h).session.is_some() as i32
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_tick(h: *mut BridgeHandle, delta_ms: u64) -> i32 {
    if h.is_null() || (*h).session.is_none() {
        return STATE_UNAVAILABLE;
    }
    let handle = &mut *h;
    handle.now_ms = handle.now_ms.saturating_add(delta_ms);
    handle.tick_count += 1;
    let session = handle.session.as_deref_mut().unwrap();
    match catch_unwind(AssertUnwindSafe(|| session.tick(handle.now_ms))) {
        Ok(Ok((code, budget_exhausted, returned))) => {
            handle.budget_exhausted = budget_exhausted;
            handle.returned = returned;
            code
        }
        Ok(Err(msg)) => {
            handle.last_error = msg;
            STATE_FAULT
        }
        Err(_) => {
            handle.last_error = "era-bridge tick panicked internally".to_string();
            STATE_FAULT
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_submit_choice(h: *mut BridgeHandle, choice: i64) -> i32 {
    if h.is_null() {
        return -1;
    }
    match (*h).session.as_deref_mut() {
        Some(s) => {
            s.submit_input(InputEvent::Choice(choice));
            0
        }
        None => -1,
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_submit_line(h: *mut BridgeHandle, text: *const c_char) -> i32 {
    if h.is_null() {
        return -1;
    }
    let line = read_cstr(text);
    match (*h).session.as_deref_mut() {
        Some(s) => {
            s.submit_input(InputEvent::Line(line));
            0
        }
        None => -1,
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_state(h: *const BridgeHandle) -> i32 {
    if h.is_null() {
        return STATE_UNAVAILABLE;
    }
    (*h).session.as_deref().map_or(STATE_UNAVAILABLE, |s| s.state_code())
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_waiting(h: *const BridgeHandle) -> i32 {
    if h.is_null() {
        return WAIT_NONE;
    }
    (*h).session.as_deref().map_or(WAIT_NONE, |s| s.waiting_code())
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_take_console(
    h: *mut BridgeHandle,
    out_len: *mut usize,
) -> *mut u8 {
    if h.is_null() {
        return out_bytes(Vec::new(), out_len);
    }
    let txt = match (*h).session.as_deref_mut() {
        Some(s) => s.take_console_text(),
        None => String::new(),
    };
    out_bytes(txt.into_bytes(), out_len)
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_take_events(
    h: *mut BridgeHandle,
    out_len: *mut usize,
) -> *mut u8 {
    if h.is_null() {
        return out_bytes(Vec::new(), out_len);
    }
    let evs = match (*h).session.as_deref_mut() {
        Some(s) => s.take_event_summaries(),
        None => Vec::new(),
    };
    let joined = if evs.is_empty() { String::new() } else { evs.join("\n") };
    out_bytes(joined.into_bytes(), out_len)
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_encode_snapshot(
    h: *mut BridgeHandle,
    out_len: *mut usize,
) -> *mut u8 {
    if h.is_null() {
        return out_bytes(Vec::new(), out_len);
    }
    match (*h).session.as_deref() {
        Some(s) => match s.export_snapshot() {
            Ok(bytes) => out_bytes(bytes, out_len),
            Err(e) => {
                (*h).last_error = e;
                out_bytes(Vec::new(), out_len)
            }
        },
        None => out_bytes(Vec::new(), out_len),
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_decode_snapshot(
    h: *mut BridgeHandle,
    data: *const u8,
    len: usize,
) -> i32 {
    if h.is_null() || (data.is_null() && len > 0) {
        return -1;
    }
    let bytes: &[u8] = if len == 0 {
        &[]
    } else {
        std::slice::from_raw_parts(data, len)
    };
    match (*h).session.as_deref_mut() {
        Some(s) => match s.import_snapshot(bytes) {
            Ok(()) => 0,
            Err(e) => {
                (*h).last_error = e;
                -1
            }
        },
        None => -1,
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_frame_json(h: *mut BridgeHandle, out_len: *mut usize) -> *mut u8 {
    if h.is_null() {
        return out_bytes(b"{\"lines\":[],\"buttons\":[]}".to_vec(), out_len);
    }
    let handle = &mut *h;
    let game_root = handle.game_root.clone();
    let v = match handle.session.as_deref() {
        Some(s) => match catch_unwind(AssertUnwindSafe(|| s.frame_json(&game_root))) {
            Ok(v) => v,
            Err(_) => {
                handle.last_error = "era-bridge frame_json panicked".to_string();
                json!({"lines": [], "buttons": [], "error": handle.last_error})
            }
        },
        None => json!({"lines": [], "buttons": [], "error": handle.last_error}),
    };
    out_bytes(serde_json::to_vec(&v).unwrap_or_default(), out_len)
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_gfx_bytes(h: *const BridgeHandle, out_len: *mut usize) -> *mut u8 {
    if h.is_null() {
        return out_bytes(Vec::new(), out_len);
    }
    let handle = &*h;
    let bytes = match handle.session.as_deref() {
        Some(s) => catch_unwind(AssertUnwindSafe(|| s.gfx_bytes())).unwrap_or_default(),
        None => Vec::new(),
    };
    out_bytes(bytes, out_len)
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_submit_cbg_click(h: *mut BridgeHandle, value: i64, x: i32, y: i32, client_h: i32) -> i32 {
    if h.is_null() {
        return -1;
    }
    let handle = &mut *h;
    let Some(s) = handle.session.as_deref_mut() else {
        return -1;
    };
    match catch_unwind(AssertUnwindSafe(|| s.submit_cbg_click(value, x, y, client_h))) {
        Ok(()) => 0,
        Err(_) => {
            handle.last_error = "era-bridge submit_cbg_click panicked".to_string();
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_submit_button_int(h: *mut BridgeHandle, value: i64) -> i32 {
    if h.is_null() {
        return -1;
    }
    match (*h).session.as_deref_mut() {
        Some(s) => {
            s.submit_button("int", value, "");
            0
        }
        None => -1,
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_submit_button_str(h: *mut BridgeHandle, text: *const c_char) -> i32 {
    if h.is_null() {
        return -1;
    }
    let val = read_cstr(text);
    match (*h).session.as_deref_mut() {
        Some(s) => {
            s.submit_button("str", 0, &val);
            0
        }
        None => -1,
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_submit_any_key(h: *mut BridgeHandle) -> i32 {
    if h.is_null() {
        return -1;
    }
    match (*h).session.as_deref_mut() {
        Some(s) => {
            s.submit_any_key();
            0
        }
        None => -1,
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_call_function(h: *mut BridgeHandle, name: *const c_char) -> i32 {
    if h.is_null() {
        return -1;
    }
    let fname = read_cstr(name);
    let handle = &mut *h;
    let now_ms = handle.now_ms;
    match handle.session.as_deref_mut() {
        Some(s) => match s.call_func(&fname, now_ms) {
            Ok(()) => 0,
            Err(e) => {
                handle.last_error = e;
                -1
            }
        },
        None => -1,
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_last_error(h: *const BridgeHandle) -> *mut c_char {
    let msg = if h.is_null() {
        "null handle".to_string()
    } else {
        (*h).last_error.clone()
    };
    match std::ffi::CString::new(msg.replace('\0', " ")) {
        Ok(cs) => cs.into_raw(),
        Err(_) => ptr::null_mut(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_free_cstr(s: *mut c_char) {
    if !s.is_null() {
        drop(std::ffi::CString::from_raw(s));
    }
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_free_buffer(ptr: *mut u8, len: usize) {
    if ptr.is_null() {
        return;
    }
    let real_len = if len == 0 { 1 } else { len };
    let slice = ptr::slice_from_raw_parts_mut(ptr, real_len);
    drop(Box::from_raw(slice));
}

#[no_mangle]
pub unsafe extern "C" fn era_bridge_diagnostics_json(
    h: *const BridgeHandle,
    out_len: *mut usize,
) -> *mut u8 {
    let v = if h.is_null() {
        json!({"open": false, "error": "null handle"})
    } else {
        let handle = &*h;
        let scode = handle.session.as_deref().map_or(STATE_UNAVAILABLE, |s| s.state_code());
        let wcode = handle.session.as_deref().map_or(WAIT_NONE, |s| s.waiting_code());
        json!({
            "open": handle.session.is_some(),
            "state": state_name(scode),
            "state_code": scode,
            "waiting_code": wcode,
            "now_ms": handle.now_ms,
            "tick_count": handle.tick_count,
            "budget_exhausted": handle.budget_exhausted,
            "returned": handle.returned,
            "game_root": handle.game_root,
            "erbc_dir": handle.erbc_dir,
            "entry": handle.entry,
            "warnings": handle.warnings,
            "last_error": handle.last_error,
        })
    };
    out_bytes(serde_json::to_vec(&v).unwrap_or_default(), out_len)
}

#[cfg(test)]
mod tests {
    use super::*;
    use rusera_vm_exec::{ProgramBuilder, Site, NO_EXPR, OP_PRINT, OP_RETURN, OP_WAIT_INPUT, OP_W19_LONG};
    use std::ffi::CString;

    unsafe fn take_bytes(p: *mut u8, len: usize) -> Vec<u8> {
        let v = if len == 0 {
            Vec::new()
        } else {
            std::slice::from_raw_parts(p, len).to_vec()
        };
        era_bridge_free_buffer(p, len);
        v
    }

    fn build_mini_game() -> FlatImage {
        let mut b = ProgramBuilder::new();
        let t1 = b.template_form("mini-title", &[]);
        b.add_func(func_meta("SYSTEM_TITLE", 0, 3));
        b.add_stmt(OP_PRINT, Site::Print { form: t1, newline: true, wait: false });
        b.add_stmt(OP_WAIT_INPUT, Site::WaitInput);
        b.add_stmt(OP_RETURN, Site::Return { expr: NO_EXPR });
        b.finish().expect("valid mini image")
    }

    fn func_meta(name: &str, entry: u32, end: u32) -> rusera_vm_exec::FuncMeta {
        rusera_vm_exec::FuncMeta {
            name: name.to_string(),
            entry,
            end,
            local_int: 0,
            local_str: 0,
            arg_int: 0,
            arg_str: 0,
            int_required: 0,
            str_required: 0,
            int_defaults: Vec::new(),
            str_defaults: Vec::new(),
        }
    }

    #[test]
    fn rich_stage_exports_islands_shapes_images_and_bg() {
        let mut b = ProgramBuilder::new();
        let island = b.str_const("<button value='9'>岛按钮</button><br>常驻面板");
        let bg = b.str_const("bg_pic");
        let bg_depth = b.int_const(5);
        let bg_opacity = b.int_const(200);
        let img_name = b.str_const("pic_sprite");
        let rw = b.int_const(500);
        let rh = b.int_const(100);
        let sw = b.int_const(40);
        b.add_stmt(OP_W19_LONG, Site::W19Long { kind: 43, a: island, b: NO_EXPR, c: NO_EXPR });
        b.add_stmt(OP_W19_LONG, Site::W19Long { kind: 49, a: bg, b: bg_depth, c: bg_opacity });
        b.add_stmt(OP_W19_LONG, Site::W19Long { kind: 52, a: img_name, b: NO_EXPR, c: NO_EXPR });
        b.add_stmt(OP_W19_LONG, Site::W19Long { kind: 16, a: rw, b: rh, c: NO_EXPR });
        b.add_stmt(OP_W19_LONG, Site::W19Long { kind: 17, a: sw, b: NO_EXPR, c: NO_EXPR });
        b.add_stmt(OP_WAIT_INPUT, Site::WaitInput);
        b.add_stmt(OP_RETURN, Site::Return { expr: NO_EXPR });
        let end = b.stmt_count();
        b.add_func(func_meta("SYSTEM_TITLE", 0, end));
        let img: FlatImage = b.finish().expect("valid rich image");

        let mut h = from_assembled_image(img, "SYSTEM_TITLE");
        let s = h.session.as_deref_mut().expect("session assembled");
        for _ in 0..16 {
            if s.state_code() == 3 {
                break;
            }
            s.tick(0).expect("tick to wait_input");
        }
        assert_eq!(s.state_code(), 3);
        let f = s.frame_json("");
        assert!(f.get("islands").and_then(|v| v.as_array()).map(|a| !a.is_empty()).unwrap_or(false), "islands non-empty: {f}");
        let extras = f.get("stage_extras").expect("stage_extras");
        let bgs = extras.get("bg_images").and_then(|v| v.as_array()).expect("bg_images");
        assert_eq!(bgs.len(), 1);
        assert_eq!(bgs[0].get("src").and_then(|v| v.as_str()), Some("bg_pic"));
        assert_eq!(bgs[0].get("depth").and_then(|v| v.as_i64()), Some(5));
        assert_eq!(bgs[0].get("opacity").and_then(|v| v.as_i64()), Some(200));
        let pimgs = extras.get("print_imgs").and_then(|v| v.as_array()).expect("print_imgs");
        assert_eq!(pimgs.len(), 1);
        assert_eq!(pimgs[0].get("src").and_then(|v| v.as_str()), Some("pic_sprite"));
        let nshapes = extras.get("native_shapes").and_then(|v| v.as_array()).expect("native_shapes");
        assert_eq!(nshapes.len(), 2);
        assert_eq!(nshapes[0].get("kind").and_then(|v| v.as_str()), Some("rect"));
        assert_eq!(nshapes[0].get("w").and_then(|v| v.as_i64()), Some(90));
        assert_eq!(nshapes[1].get("kind").and_then(|v| v.as_str()), Some("space"));
    }

    #[test]
    fn c_abi_lifecycle_console_input_snapshot_roundtrip_and_diagnostics() {
        unsafe {
            let mut h = from_assembled_image(build_mini_game(), "SYSTEM_TITLE");
            let hp = &mut h as *mut BridgeHandle;

            assert_eq!(era_bridge_is_open(hp), 1);
            assert_eq!(era_bridge_state(hp), STATE_WAIT_INPUT);
            assert_eq!(era_bridge_waiting(hp), WAIT_INPUT);

            let mut len: usize = 0;
            let txt = String::from_utf8_lossy(&take_bytes(era_bridge_take_console(hp, &mut len), len)).into_owned();
            assert!(txt.contains("mini-title"), "console text should contain mini-title: {txt:?}");
            // 二次读取不重复消费
            let txt2 = String::from_utf8_lossy(&take_bytes(era_bridge_take_console(hp, &mut len), len)).into_owned();
            assert!(txt2.is_empty(), "take_console_text must consume incrementally");

            // 在等待态导出内存快照
            let mut snap_len: usize = 0;
            let snap_ptr = era_bridge_encode_snapshot(hp, &mut snap_len);
            assert!(snap_len > 0, "snapshot must be non-empty");
            let snap_bytes = std::slice::from_raw_parts(snap_ptr, snap_len);
            assert_eq!(snap_bytes.len(), snap_len, "snapshot bytes view consistent");

            assert_eq!(era_bridge_submit_line(hp, CString::new("42").unwrap().as_ptr()), 0);
            let st = era_bridge_tick(hp, 16);
            let last_err = CStr::from_ptr(era_bridge_last_error(hp)).to_string_lossy().into_owned();
            assert_eq!(st, STATE_FINISHED, "input should resume SYSTEM_TITLE to Finished, last_error={last_err}");

            // Rusera 快照只保存变量面不保存调用栈：
            // 1) 恢复到仍在内核 live wait 的新实例 -> 保持 WaitInput 并继续推进到 Finished
            let mut h3 = from_assembled_image(build_mini_game(), "SYSTEM_TITLE");
            let h3p = &mut h3 as *mut BridgeHandle;
            assert_eq!(era_bridge_decode_snapshot(h3p, snap_ptr, snap_len), 0);
            assert_eq!(era_bridge_state(h3p), STATE_WAIT_INPUT, "fresh live-wait instance restores WaitInput");
            assert_eq!(era_bridge_tick(h3p, 16), STATE_WAIT_INPUT); // still waiting for fresh input
            assert_eq!(era_bridge_submit_choice(h3p, 7), 0);
            assert_eq!(era_bridge_tick(h3p, 16), STATE_FINISHED);

            // 2) 已 Finished 的实例内核等待已清空 -> 按 Rusera 设计降级回 Title（不假造 live wait）
            assert_eq!(era_bridge_decode_snapshot(hp, snap_ptr, snap_len), 0);
            assert_eq!(era_bridge_state(hp), STATE_TITLE, "finished kernel has no live wait, degrades to Title");

            // 3) 损坏字节在 apply 前拒绝，不污染当前会话状态
            let bad = b"not-a-valid-snapshot";
            assert_ne!(era_bridge_decode_snapshot(h3p, bad.as_ptr(), bad.len()), 0);
            assert_eq!(era_bridge_state(h3p), STATE_FINISHED);

            era_bridge_free_buffer(snap_ptr, snap_len);

            let diag: serde_json::Value = serde_json::from_slice(&take_bytes(era_bridge_diagnostics_json(h3p, &mut len), len)).expect("valid diagnostics JSON");
            assert_eq!(diag["open"], true);
            assert_eq!(diag["state"], "finished");
            assert_eq!(diag["tick_count"], 2);
        }
    }

    #[test]
    fn file_based_open_runs_real_erbc_trio_end_to_end() {
        unsafe {
            let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/mini-erb");
            let tmp_write = std::env::temp_dir().join(format!("era_bridge_test_write_{}", std::process::id()));
            std::fs::create_dir_all(&tmp_write).expect("create temp write root");

            let gr = CString::new(root.to_string_lossy().replace('\\', "/")).unwrap();
            let ed = CString::new("").unwrap(); // 自动发现 erbc.v1/
            let wr = CString::new(tmp_write.to_string_lossy().replace('\\', "/")).unwrap();
            let en = CString::new("").unwrap(); // 默认 SYSTEM_TITLE

            let hp = era_bridge_open(gr.as_ptr(), ed.as_ptr(), wr.as_ptr(), en.as_ptr());
            assert!(!hp.is_null());
            assert_eq!(era_bridge_is_open(hp), 1, "open_erbc must succeed on real fixture trio");
            assert_eq!(era_bridge_state(hp), STATE_WAIT_INPUT);

            let mut len: usize = 0;
            let txt1 = String::from_utf8_lossy(&take_bytes(era_bridge_take_console(hp, &mut len), len)).into_owned();
            assert!(txt1.contains("mini-title-line"), "expected mini-title-line from real erbc, got: {txt1:?}");

            let frame: serde_json::Value = serde_json::from_slice(&take_bytes(era_bridge_frame_json(hp, &mut len), len)).expect("valid frame JSON");
            assert_eq!(frame["state_code"].as_i64().unwrap_or(-1), frame["state"].as_i64().unwrap_or(-2));
            assert_eq!(frame["lines"].as_array().map(|a| !a.is_empty()).unwrap_or(false), true, "frame lines non-empty");
            let joined: String = frame["lines"].as_array().unwrap().iter()
                .flat_map(|l| l["spans"].as_array().unwrap().iter())
                .map(|sp| sp["t"].as_str().unwrap_or("").to_string())
                .collect();
            assert!(joined.contains("mini-title-line"), "frame spans contain visible line text, got {joined:?}");

            assert_eq!(era_bridge_submit_choice(hp, 0), 0);
            let st = era_bridge_tick(hp, 16);
            let last_err = CStr::from_ptr(era_bridge_last_error(hp)).to_string_lossy().into_owned();
            assert_eq!(st, STATE_FINISHED, "real erbc should finish after WAIT input, err={last_err}");
            let txt2 = String::from_utf8_lossy(&take_bytes(era_bridge_take_console(hp, &mut len), len)).into_owned();
            assert!(txt2.contains("mini-after-wait"), "expected post-wait print after resume, got: {txt2:?}");

            era_bridge_close(hp);
            let _ = std::fs::remove_dir_all(&tmp_write);
        }
    }

    #[test]
    fn file_based_open_handles_missing_erbc_cleanly_without_panic() {
        unsafe {
            let gr = CString::new("D:/nonexistent-godot-era-game-root").unwrap();
            let ed = CString::new("").unwrap();
            let wr = CString::new("").unwrap();
            let en = CString::new("SYSTEM_TITLE").unwrap();
            let hp = era_bridge_open(gr.as_ptr(), ed.as_ptr(), wr.as_ptr(), en.as_ptr());
            assert!(!hp.is_null());
            assert_eq!(era_bridge_is_open(hp), 0);
            let err = CStr::from_ptr(era_bridge_last_error(hp)).to_string_lossy().into_owned();
            assert!(!err.is_empty(), "last_error must explain why open failed");
            era_bridge_close(hp);
        }
    }
}
