//! Legacy 控制台结构化帧投影：把 `Session` 的 `HostConsole` 行表投影成 Godot 端可直接
//! 拼 BBCode 的 spans + 按钮值表。HTML 行走 Rusera 官方 `project_html_line`（剥标签、还原实体、
//! 提取按钮字色与区间），纯文本行沿用控制台段样式。不依赖 `rusera-desktop`/`wgpu`/`winit`。

use rusera_vm_exec::{FlatStmtSource, WaitSpec};
use rusera_vm_host::host_logic::console_model::{
    ButtonValue as HostButtonValue, ConsoleDisplayLine, ConsoleImageRef, LineAlign,
};
use rusera_vm_host::host_logic::console_text::ClearButtonScan;
use rusera_vm_host::host_logic::html_print::{project_html_line, HtmlLineProjection};
use rusera_vm_session::{InputEvent, Session, SessionState, WaitKind};
use serde_json::{json, Value};

use crate::{state_name, STATE_WAIT_INPUT};

const MAX_FRAME_LINES: usize = 500;

fn u16_idx_to_byte(s: &str, target_u16: i32) -> Option<usize> {
    if target_u16 < 0 {
        return None;
    }
    let target = target_u16 as usize;
    let mut pos = 0usize;
    for (byte_pos, ch) in s.char_indices() {
        if pos == target {
            return Some(byte_pos);
        }
        pos += ch.len_utf16();
    }
    if pos == target {
        Some(s.len())
    } else {
        None
    }
}

pub(crate) fn color_hex(rgb: i32) -> String {
    format!("#{:06x}", (rgb as u32) & 0x00ff_ffff)
}

fn align_code(a: LineAlign) -> i32 {
    match a {
        LineAlign::Left => 0,
        LineAlign::Center => 1,
        LineAlign::Right => 2,
    }
}

struct ButtonRange {
    bs: usize,
    be: usize,
    global_idx: usize,
    color: String,
}

fn push_button_entry(buttons: &mut Vec<Value>, value: &HostButtonValue, label: &str) -> usize {
    let idx = buttons.len();
    let v = match value {
        HostButtonValue::Int(n) => json!({"kind": "int", "value": *n, "label": label}),
        HostButtonValue::Str(s) => json!({"kind": "str", "value": s.clone(), "label": label}),
    };
    buttons.push(v);
    idx
}

fn images_json(images: &[ConsoleImageRef]) -> Vec<Value> {
    images
        .iter()
        .map(|im| json!({"src": im.src, "w": im.w, "h": im.h, "y": im.y}))
        .collect()
}

fn plain_line_spans(line: &ConsoleDisplayLine, buttons: &mut Vec<Value>) -> Vec<Value> {
    let mut text = String::new();
    let mut seg_bounds: Vec<(usize, usize, i32, i32)> = Vec::new();
    for seg in &line.segments {
        let bs = text.len();
        text.push_str(&seg.text);
        let be = text.len();
        if seg.fore_color != 0 || seg.style_mask != 0 || bs != be {
            seg_bounds.push((bs, be, seg.fore_color, seg.style_mask));
        }
    }

    let mut ranges: Vec<ButtonRange> = Vec::new();
    for b in &line.buttons {
        if b.label.is_empty() && b.start_col == b.end_col {
            continue;
        }
        let mut byte_span = u16_idx_to_byte(&text, b.text_start)
            .and_then(|bs| u16_idx_to_byte(&text, b.text_end).map(|be| (bs, be)));
        if let Some((bs, be)) = byte_span {
            if bs >= be || be > text.len() || (!b.label.is_empty() && text.get(bs..be) != Some(b.label.as_str())) {
                byte_span = None;
            }
        }
        if byte_span.is_none() && !b.label.is_empty() {
            if let Some(bs) = text.find(&b.label) {
                byte_span = Some((bs, bs + b.label.len()));
            }
        }
        let global_idx = push_button_entry(buttons, &b.value, &b.label);
        if let Some((bs, be)) = byte_span {
            let overlaps = ranges.iter().any(|r| bs < r.be && be > r.bs);
            if !overlaps && bs < be {
                ranges.push(ButtonRange { bs, be, global_idx, color: String::new() });
            }
        }
    }
    build_spans(&text, &seg_bounds, &ranges, 0)
}

fn find_label_loose(hay: &str, needle: &str) -> Option<(usize, usize)> {
    let h_chars: Vec<(usize, char)> = hay.char_indices().collect();
    let n_chars: Vec<char> = needle.chars().collect();
    let hi_end = hay.len();
    for start_idx in 0..h_chars.len() {
        if h_chars[start_idx].1.is_whitespace() {
            continue;
        }
        let mut hi = start_idx;
        let mut ni = 0usize;
        let mut end_byte = h_chars[start_idx].0;
        while ni < n_chars.len() && hi < h_chars.len() {
            let (bpos, hc) = h_chars[hi];
            if n_chars[ni].is_whitespace() && hc.is_whitespace() {
                let mut last_end = bpos;
                while hi < h_chars.len() && h_chars[hi].1.is_whitespace() {
                    last_end = h_chars[hi].0 + h_chars[hi].1.len_utf8();
                    hi += 1;
                }
                end_byte = last_end;
                ni += 1;
                continue;
            }
            if hc == n_chars[ni] {
                end_byte = bpos + hc.len_utf8();
                hi += 1;
                ni += 1;
            } else {
                break;
            }
        }
        if ni == n_chars.len() {
            if end_byte <= hi_end {
                return Some((h_chars[start_idx].0, end_byte));
            }
        }
    }
    None
}

fn html_line_spans(
    _raw_text: &str,
    proj: &HtmlLineProjection,
    base_color: i32,
    buttons: &mut Vec<Value>,
) -> (Vec<Value>, Vec<i64>) {
    let mut local_map: Vec<i64> = Vec::with_capacity(proj.buttons.len());
    if proj.visible.is_empty() && !proj.images.is_empty() {
        let label = format!("[图片: {}]", proj.images[0].src);
        for opt in &proj.buttons {
            local_map.push(push_button_entry(buttons, &opt.value, &opt.label) as i64);
        }
        return (vec![json!({"t": label, "c": "#8c8c8c", "st": 2, "btn": -1})], local_map);
    }
    let mut ranges: Vec<ButtonRange> = Vec::new();
    let mut cursor = 0usize;
    for opt in &proj.buttons {
        let global_idx = push_button_entry(buttons, &opt.value, &opt.label) as i64;
        local_map.push(global_idx);
        if opt.label.is_empty() {
            continue;
        }
        let span = find_label_loose(&proj.visible[cursor.min(proj.visible.len())..], &opt.label)
            .map(|(a, b)| (cursor.min(proj.visible.len()) + a, cursor.min(proj.visible.len()) + b))
            .or_else(|| find_label_loose(&proj.visible, &opt.label));
        if let Some((bs, be)) = span {
            cursor = be;
            let overlaps = ranges.iter().any(|r| bs < r.be && be > r.bs);
            if !overlaps {
                let col = opt.color_rgb.map(color_hex).unwrap_or_default();
                ranges.push(ButtonRange { bs, be, global_idx: global_idx as usize, color: col });
            }
        }
    }
    (build_spans(&proj.visible, &[], &ranges, base_color), local_map)
}

fn build_spans(
    text: &str,
    seg_bounds: &[(usize, usize, i32, i32)],
    ranges: &[ButtonRange],
    base_color: i32,
) -> Vec<Value> {
    let mut cuts: Vec<usize> = vec![0, text.len()];
    for (bs, be, _, _) in seg_bounds {
        if *bs <= text.len() {
            cuts.push(*bs);
        }
        if *be <= text.len() {
            cuts.push(*be);
        }
    }
    for r in ranges {
        cuts.push(r.bs);
        cuts.push(r.be);
    }
    cuts.sort_unstable();
    cuts.dedup();

    let mut out: Vec<Value> = Vec::new();
    for pair in cuts.windows(2) {
        let (a, b) = (pair[0], pair[1]);
        if a >= b || b > text.len() {
            continue;
        }
        let mut fore = base_color;
        let mut style = 0i32;
        for (s_bs, s_be, s_fore, s_style) in seg_bounds {
            if *s_bs <= a && b <= *s_be {
                if *s_fore != 0 {
                    fore = *s_fore;
                }
                style = *s_style;
                break;
            }
        }
        let mut btn_idx: i64 = -1;
        let mut btn_color = String::new();
        for r in ranges {
            if r.bs <= a && b <= r.be {
                btn_idx = r.global_idx as i64;
                btn_color = r.color.clone();
                break;
            }
        }
        if !btn_color.is_empty() {
            fore = i32::from_str_radix(btn_color.trim_start_matches('#'), 16).unwrap_or(fore);
        }
        let slice = &text[a..b];
        let f_hex = if fore > 0 { color_hex(fore) } else { String::new() };
        let prev_same = out.last().and_then(|v: &Value| {
            let same_style = v["c"].as_str().unwrap_or("") == f_hex.as_str()
                && v["st"].as_i64().unwrap_or(0) == style as i64
                && v["btn"].as_i64().unwrap_or(-1) == btn_idx;
            if same_style { Some(()) } else { None }
        }).is_some();
        if prev_same {
            let new_t = format!("{}{}", out.last().unwrap()["t"].as_str().unwrap_or(""), slice);
            out.last_mut().unwrap()["t"] = Value::String(new_t);
        } else {
            out.push(json!({"t": slice, "c": f_hex, "st": style, "btn": btn_idx}));
        }
    }
    if out.is_empty() {
        out.push(json!({"t": "", "c": "", "st": 0, "btn": -1}));
    }
    out
}

pub fn build_frame<S: FlatStmtSource>(s: &Session<S>, game_root: &str) -> Value {
    let assets = crate::legacy_rich::SpriteResolver::for_game_root(game_root);
    let theme = crate::legacy_rich::theme_json(&s.config_map());
    let font_size = theme.get("font_size").and_then(|v| v.as_f64()).unwrap_or(18.0);
    let (gfx_meta, cbg_sig) = crate::legacy_rich::gfx_meta_and_sig(s);
    let stage_extras = crate::legacy_rich::stage_extras_json(s, &assets, font_size);
    let gfx_sig = crate::legacy_rich::combined_gfx_sig(&cbg_sig, &stage_extras);

    let console = s.host().console();
    let sink = console.line_sink();
    let mut rows: Vec<&ConsoleDisplayLine> = sink.lines_slice().iter().collect();
    if let Some(p) = sink.pending_line() {
        if !p.segments.is_empty() || !p.buttons.is_empty() {
            rows.push(p);
        }
    }
    let start = rows.len().saturating_sub(MAX_FRAME_LINES);
    let mut buttons: Vec<Value> = Vec::new();
    let mut lines: Vec<Value> = Vec::new();
    let mut clear = ClearButtonScan::default();
    let mut rich_clear = ClearButtonScan::default();
    let mut sources: Vec<(String, i32)> = Vec::new();
    let mut next_group: i32 = 0;

    for row in &rows[start..] {
        let raw_text = row.text_of();
        let is_html = raw_text.contains('<') || !row.images.is_empty() || !row.html_options.is_empty();
        let (spans, align, nodes) = if is_html {
            let proj = project_html_line(&raw_text, &mut clear, &mut sources, &mut next_group);
            let base_color = row.segments.iter().map(|sg| sg.fore_color).find(|c| *c != 0).unwrap_or(0);
            let align = if proj.align != LineAlign::Left { align_code(proj.align) } else { align_code(row.alignment) };
            let (sp, local_map) = html_line_spans(&raw_text, &proj, base_color, &mut buttons);
            let nodes = crate::legacy_rich::html_nodes(&raw_text, &mut rich_clear, &assets, font_size, &local_map);
            (sp, align, nodes)
        } else {
            let sp = plain_line_spans(row, &mut buttons);
            let nodes: Vec<Value> = sp.iter().map(|v| json!({
                "k": "text",
                "t": v.get("t").cloned().unwrap_or(Value::String(String::new())),
                "c": v.get("c").cloned().unwrap_or(Value::String(String::new())),
                "st": v.get("st").cloned().unwrap_or(json!(0)),
                "btn": v.get("btn").cloned().unwrap_or(json!(-1)),
            })).collect();
            (sp, align_code(row.alignment), nodes)
        };
        let bg = row.back_color.filter(|c| *c > 0).map(color_hex).unwrap_or_default();
        let nodes = crate::legacy_rich::row_image_fallback_nodes(&nodes, &row.images, &assets, font_size);
        lines.push(json!({
            "align": align,
            "bg": bg,
            "images": images_json(&row.images),
            "spans": spans,
            "nodes": nodes,
        }));
    }

    let mut island_lines: Vec<Value> = Vec::new();
    let mut isl_clear = ClearButtonScan::default();
    let mut isl_rich_clear = ClearButtonScan::default();
    for island in console.html_islands() {
        let raw = island.to_string();
        for part in split_island_raw(&raw) {
            let proj = project_html_line(&part, &mut isl_clear, &mut sources, &mut next_group);
            let base_color = theme.get("fore").and_then(|v| v.as_str()).unwrap_or("#c0c0c0")
                .trim_start_matches('#').pipe_i32();
            let align = align_code(proj.align);
            let (spans, local_map) = html_line_spans(&part, &proj, base_color, &mut buttons);
            let nodes = crate::legacy_rich::html_nodes(&part, &mut isl_rich_clear, &assets, font_size, &local_map);
            island_lines.push(json!({"align": align, "bg": "", "spans": spans, "nodes": nodes}));
        }
    }

    let opening_menu = matches!(s.waiting(), Some(WaitKind::OpeningMenu));
    let (wait_spec_name, min_v, max_v, max_len, timeout_ms) = match s.wait_spec() {
        None => ("none", 0, 0, 0, 0),
        Some(WaitSpec::AnyKey) => ("anykey", 0, 0, 0, 0),
        Some(WaitSpec::EnterKey { .. }) => ("enterkey", 0, 0, 0, 0),
        Some(WaitSpec::Text { max_len, timeout_ms }) => ("text", 0, 0, *max_len as i64, *timeout_ms as i64),
        Some(WaitSpec::Number { min, max, timeout_ms }) => ("number", *min, *max, 0, *timeout_ms as i64),
        Some(WaitSpec::WaitKey) => ("waitkey", 0, 0, 0, 0),
        Some(WaitSpec::Click { .. }) => ("click", 0, 0, 0, 0),
        Some(WaitSpec::TimedAnyKey { timeout_ms }) => ("timed_anykey", 0, 0, 0, *timeout_ms as i64),
        Some(WaitSpec::Void { timeout_ms }) => ("void", 0, 0, 0, *timeout_ms as i64),
        Some(WaitSpec::TimedWaitKey { timeout_ms }) => ("timed_waitkey", 0, 0, 0, *timeout_ms as i64),
    };

    let state_code = match s.state() {
        SessionState::Title => 0,
        SessionState::Initialize => 1,
        SessionState::Running => 2,
        SessionState::WaitInput => STATE_WAIT_INPUT,
        SessionState::Finished => 4,
        SessionState::Fault => 5,
    };

    json!({
        "state": state_code,
        "state_code": state_code,
        "state_name": state_name(state_code),
        "opening_menu": opening_menu,
        "wait_gen": s.wait_gen(),
        "host_input_await": s.host_input_await(),
        "revision": sink.revision(),
        "wait_spec": wait_spec_name,
        "min": min_v,
        "max": max_v,
        "max_len": max_len,
        "timeout_ms": timeout_ms,
        "default_int": s.wait_default_int(),
        "default_str": s.wait_default_str(),
        "input_macro_enabled": s.input_macro_enabled(),
        "buttons": buttons,
        "lines": lines,
        "islands": island_lines,
        "theme": theme,
        "gfx": gfx_meta,
        "gfx_sig": gfx_sig,
        "stage_extras": stage_extras,
    })
}

fn split_island_raw(raw: &str) -> Vec<String> {
    let lower = raw.to_ascii_lowercase();
    if !lower.contains("<br") {
        return vec![raw.to_string()];
    }
    let mut out = Vec::new();
    let mut rest = raw;
    loop {
        let lo = rest.to_ascii_lowercase();
        if let Some(p) = lo.find("<br") {
            out.push(rest[..p].to_string());
            let end = rest[p..].find('>').map(|e| p + e + 1).unwrap_or(rest.len());
            rest = &rest[end..];
        } else {
            if !rest.is_empty() || out.is_empty() {
                out.push(rest.to_string());
            }
            break;
        }
    }
    out
}

trait HexParsePipe {
    fn pipe_i32(&self) -> i32;
}

impl HexParsePipe for str {
    fn pipe_i32(&self) -> i32 {
        i32::from_str_radix(self, 16).unwrap_or(0xc0c0c0)
    }
}

pub fn submit_button_value<S: FlatStmtSource>(s: &mut Session<S>, kind: &str, int_val: i64, str_val: &str) {
    let opening = matches!(s.waiting(), Some(WaitKind::OpeningMenu));
    if kind == "int" {
        if opening {
            s.submit_input(InputEvent::Choice(int_val));
        } else {
            s.submit_input(InputEvent::Line(int_val.to_string()));
        }
    } else if opening {
        if let Ok(n) = str_val.trim().parse::<i64>() {
            s.submit_input(InputEvent::Choice(n));
        }
    } else {
        s.submit_input(InputEvent::Line(str_val.to_string()));
    }
}
