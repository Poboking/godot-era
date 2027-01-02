//! Legacy 富媒体帧投影：Emuera `<img>` / `<shape>` / `<button>` 内联节点、CSV 精灵名解析与 CBG 图层快照。
//! 只做只读投影与路径解析，不改写 Rusera 状态，不依赖 `rusera-desktop` / `wgpu` / `winit`。

use std::cell::RefCell;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::rc::Rc;

use rusera_vm_exec::FlatStmtSource;
use rusera_vm_host::host_logic::console_text::{cleared_ranges, html_attribute, html_unescape_entities, ClearButtonScan};
use rusera_vm_session::Session;
use rusera_vm_text::cp932;
use serde_json::{json, Value};

use crate::legacy_frame::color_hex;

pub struct SpriteResolver {
    res_root: PathBuf,
    by_name: HashMap<String, PathBuf>,
}

thread_local! {
    static RESOLVER_CACHE: RefCell<HashMap<String, Rc<SpriteResolver>>> = RefCell::new(HashMap::new());
}

fn is_safe_relative(rel: &str) -> bool {
    !rel.is_empty()
        && !rel.starts_with('/')
        && !rel.starts_with('\\')
        && !rel.contains(':')
        && rel.split(['/', '\\']).all(|seg| seg != "." && seg != "..")
}

fn decode_csv_text(bytes: &[u8]) -> String {
    let b = if bytes.starts_with(&[0xEF, 0xBB, 0xBF]) { &bytes[3..] } else { bytes };
    if let Ok(s) = std::str::from_utf8(b) {
        return s.to_string();
    }
    String::from_utf16_lossy(&cp932::decode(b))
}

fn walk_csv_files(dir: &Path, out: &mut Vec<PathBuf>) {
    let Ok(rd) = std::fs::read_dir(dir) else { return };
    let mut entries: Vec<PathBuf> = rd.filter_map(|e| e.ok().map(|x| x.path())).collect();
    entries.sort();
    for p in entries {
        if p.is_dir() {
            walk_csv_files(&p, out);
        } else if p.extension().and_then(|s| s.to_str()).map(|e| e.eq_ignore_ascii_case("csv")).unwrap_or(false) {
            out.push(p);
        }
    }
}

impl SpriteResolver {
    pub fn load(game_root: &Path) -> Self {
        let res_root = game_root.join("resources");
        let mut by_name: HashMap<String, PathBuf> = HashMap::new();
        let mut csvs = Vec::new();
        walk_csv_files(&res_root, &mut csvs);
        for csv in csvs {
            let Ok(bytes) = std::fs::read(&csv) else { continue };
            let text = decode_csv_text(&bytes);
            let parent_rel = csv.parent().and_then(|p| p.strip_prefix(&res_root).ok()).map(|p| p.to_path_buf()).unwrap_or_default();
            for line in text.lines() {
                let line = line.trim();
                if line.is_empty() || line.starts_with(';') {
                    continue;
                }
                let mut it = line.split(',');
                let Some(name) = it.next() else { continue };
                let Some(second) = it.next() else { continue };
                let name_up = name.trim().to_ascii_uppercase();
                let rel_raw = second.trim().replace('\\', "/");
                if name_up.is_empty() || rel_raw.is_empty() || rel_raw.eq_ignore_ascii_case("ANIME") || !rel_raw.contains('.') {
                    continue;
                }
                if !is_safe_relative(&rel_raw) {
                    continue;
                }
                let full_rel = if parent_rel.as_os_str().is_empty() { PathBuf::from(&rel_raw) } else { parent_rel.join(&rel_raw) };
                by_name.entry(name_up).or_insert_with(|| res_root.join(full_rel));
            }
        }
        Self { res_root, by_name }
    }

    fn with_extension_fallback(p: &Path) -> Option<PathBuf> {
        if p.is_file() {
            return Some(p.to_path_buf());
        }
        if p.extension().is_none() {
            for ext in ["webp", "png", "jpg", "jpeg", "bmp", "gif"] {
                let cand = p.with_extension(ext);
                if cand.is_file() {
                    return Some(cand);
                }
            }
        }
        None
    }

    pub fn resolve(&self, src: &str) -> Option<String> {
        let s = src.trim();
        if s.is_empty() {
            return None;
        }
        let cand = if s.contains('/') || s.contains('\\') {
            let rel = s.replace('\\', "/");
            if !is_safe_relative(&rel) {
                return None;
            }
            self.res_root.join(rel)
        } else if let Some(p) = self.by_name.get(&s.to_ascii_uppercase()) {
            p.clone()
        } else if s.contains('.') {
            self.res_root.join(s)
        } else {
            return None;
        };
        Self::with_extension_fallback(&cand).map(|p| p.to_string_lossy().replace('\\', "/"))
    }

    pub fn for_game_root(game_root: &str) -> Rc<Self> {
        RESOLVER_CACHE.with(|cell| {
            let mut map = cell.borrow_mut();
            if let Some(r) = map.get(game_root) {
                return Rc::clone(r);
            }
            let r = Rc::new(Self::load(Path::new(game_root)));
            map.insert(game_root.to_string(), Rc::clone(&r));
            r
        })
    }
}

fn parse_color_str(raw: &str) -> Option<i32> {
    let s = raw.trim();
    if s.is_empty() {
        return None;
    }
    if s.contains(',') {
        let parts: Vec<i32> = s.split(',').filter_map(|p| p.trim().parse::<i32>().ok()).collect();
        if parts.len() >= 3 {
            return Some(((parts[0] & 255) << 16) | ((parts[1] & 255) << 8) | (parts[2] & 255));
        }
    }
    let hex = s.strip_prefix('#').or_else(|| s.strip_prefix("0x")).or_else(|| s.strip_prefix("0X"));
    if let Some(h) = hex {
        if !h.is_empty() && h.len() <= 8 {
            return u32::from_str_radix(h, 16).ok().map(|v| (v & 0x00ff_ffff) as i32);
        }
    }
    if let Ok(v) = s.parse::<i32>() {
        return Some(v & 0x00ff_ffff);
    }
    let named = match s.to_ascii_lowercase().as_str() {
        "white" => 0xffffff,
        "black" => 0x000000,
        "red" => 0xff0000,
        "green" => 0x008000,
        "lime" => 0x00ff00,
        "blue" => 0x0000ff,
        "yellow" => 0xffff00,
        "orange" => 0xffa500,
        "purple" => 0x800080,
        "cyan" => 0x00ffff,
        "silver" | "gray" | "grey" => 0xc0c0c0,
        "pink" => 0xffc0cb,
        _ => return None,
    };
    Some(named)
}

fn parse_mixed(raw: Option<String>) -> Option<(f64, bool)> {
    let s = raw?.trim().to_string();
    if s.is_empty() {
        return None;
    }
    let (num_part, is_px) = if s.len() >= 2 && s[s.len() - 2..].eq_ignore_ascii_case("px") {
        (&s[..s.len() - 2], true)
    } else {
        (s.as_str(), false)
    };
    let n = num_part.trim().parse::<f64>().ok()?;
    Some((if is_px { n } else { n * 0.01 }, is_px))
}

#[derive(Clone)]
struct StyleState {
    fore: Option<String>,
    st: i32,
    btn: i64,
}

fn norm_tag(tag: &str) -> &str {
    match tag {
        "strong" => "b",
        "em" => "i",
        "strike" | "del" => "s",
        other => other,
    }
}

fn find_tag_end(src: &str, from: usize) -> Option<usize> {
    let bytes = src.as_bytes();
    let mut i = from;
    let mut quote: u8 = 0;
    while i < bytes.len() {
        let b = bytes[i];
        if quote != 0 {
            if b == quote {
                quote = 0;
            }
        } else if b == b'\'' || b == b'"' {
            quote = b;
        } else if b == b'>' {
            return Some(i);
        }
        i += 1;
    }
    None
}

fn push_text_node(out: &mut Vec<Value>, text: &str, st: &StyleState) {
    if text.is_empty() {
        return;
    }
    let unesc = html_unescape_entities(text);
    if unesc.is_empty() {
        return;
    }
    if let Some(last) = out.last_mut() {
        if last.get("k").and_then(|v| v.as_str()) == Some("text")
            && last.get("c").and_then(|v| v.as_str()).unwrap_or("") == st.fore.as_deref().unwrap_or("")
            && last.get("st").and_then(|v| v.as_i64()).unwrap_or(0) == st.st as i64
            && last.get("btn").and_then(|v| v.as_i64()).unwrap_or(-1) == st.btn
        {
            let merged = format!("{}{}", last["t"].as_str().unwrap_or(""), unesc);
            last["t"] = Value::String(merged);
            return;
        }
    }
    out.push(json!({
        "k": "text",
        "t": unesc,
        "c": st.fore.clone().unwrap_or_default(),
        "st": st.st,
        "btn": st.btn,
    }));
}

pub fn html_nodes(
    raw: &str,
    clear_scan: &mut ClearButtonScan,
    assets: &Rc<SpriteResolver>,
    font_size: f64,
    local_to_global_btn: &[i64],
) -> Vec<Value> {
    if raw.is_empty() {
        return Vec::new();
    }
    let src = raw.replace("<!--", "\u{1}").split('\u{1}').enumerate().map(|(idx, seg)| {
        if idx == 0 { seg.to_string() } else if let Some(end) = seg.find("-->") { seg[end + 3..].to_string() } else { String::new() }
    }).collect::<Vec<_>>().concat();
    let cleared = cleared_ranges(&src, clear_scan);

    let mut out: Vec<Value> = Vec::new();
    let mut stack: Vec<(String, StyleState)> = Vec::new();
    let mut cur = StyleState { fore: None, st: 0, btn: -1 };
    let mut buf = String::new();
    let mut pos = 0usize;
    let mut local_btn_idx = 0usize;

    while pos < src.len() {
        let rest = &src[pos..];
        if rest.starts_with('<') {
            let Some(rel_end) = find_tag_end(&src, pos + 1) else {
                buf.push('<');
                pos += 1;
                continue;
            };
            let tag_full = &src[pos + 1..rel_end];
            let tag_trim = tag_full.trim();
            let is_close = tag_trim.starts_with('/');
            let inner = if is_close { tag_trim[1..].trim_start() } else { tag_trim };
            let name_raw: String = inner.chars().take_while(|c| c.is_ascii_alphanumeric()).collect::<String>().to_lowercase();
            let tag_name = norm_tag(&name_raw).to_string();
            let attrs = inner[name_raw.len().min(inner.len())..].to_string();

            if tag_name == "br" && !is_close {
                push_text_node(&mut out, &buf, &cur);
                buf.clear();
                out.push(json!({"k": "text", "t": "\n", "c": "", "st": 0, "btn": -1}));
            } else if is_close {
                push_text_node(&mut out, &buf, &cur);
                buf.clear();
                if let Some(sp) = stack.iter().rposition(|(t, _)| *t == tag_name) {
                    let (_, prev) = stack.remove(sp);
                    cur = prev;
                }
            } else {
                match tag_name.as_str() {
                    "font" => {
                        push_text_node(&mut out, &buf, &cur);
                        buf.clear();
                        stack.push((tag_name.clone(), cur.clone()));
                        if let Some(c) = html_attribute(&attrs, "color").and_then(|v| parse_color_str(&v)) {
                            cur.fore = Some(color_hex(c));
                        }
                    }
                    "b" | "i" | "s" | "u" => {
                        push_text_node(&mut out, &buf, &cur);
                        buf.clear();
                        stack.push((tag_name.clone(), cur.clone()));
                        cur.st |= match tag_name.as_str() {
                            "b" => 1,
                            "i" => 2,
                            "s" => 4,
                            _ => 8,
                        };
                    }
                    "button" => {
                        push_text_node(&mut out, &buf, &cur);
                        buf.clear();
                        stack.push((tag_name.clone(), cur.clone()));
                        let in_clear = cleared.iter().any(|(a, b)| pos >= *a && pos < *b);
                        if in_clear {
                            cur.btn = -1;
                        } else {
                            let g = local_to_global_btn.get(local_btn_idx).copied().unwrap_or(-1);
                            local_btn_idx += 1;
                            cur.btn = g;
                        }
                    }
                    "nonbutton" => {
                        push_text_node(&mut out, &buf, &cur);
                        buf.clear();
                        stack.push((tag_name.clone(), cur.clone()));
                        cur.btn = -1;
                    }
                    "img" => {
                        push_text_node(&mut out, &buf, &cur);
                        buf.clear();
                        let src_attr = html_attribute(&attrs, "src").map(|s| html_unescape_entities(&s)).unwrap_or_default();
                        if !src_attr.is_empty() {
                            let resolved = assets.resolve(&src_attr).unwrap_or_default();
                            let wh = parse_mixed(html_attribute(&attrs, "width"));
                            let hh = parse_mixed(html_attribute(&attrs, "height"));
                            let w_px = wh.map(|(v, is_px)| if is_px { v } else { v * font_size }).unwrap_or(0.0);
                            let h_px = hh.map(|(v, is_px)| if is_px { v } else { v * font_size }).unwrap_or(0.0);
                            let yoff = html_attribute(&attrs, "ypos").and_then(|v| parse_mixed(Some(v))).map(|(v, is_px)| if is_px { v } else { v * font_size }).unwrap_or(0.0);
                            out.push(json!({
                                "k": "img",
                                "src": src_attr,
                                "path": resolved,
                                "w": (w_px.round() as i64).max(0),
                                "h": (h_px.round() as i64).max(0),
                                "y": (yoff.round() as i64),
                                "btn": cur.btn,
                            }));
                        }
                    }
                    "shape" => {
                        push_text_node(&mut out, &buf, &cur);
                        buf.clear();
                        let stype = html_attribute(&attrs, "type").unwrap_or_default().to_ascii_lowercase();
                        let pstr = html_attribute(&attrs, "param").unwrap_or_default();
                        let params: Vec<(f64, bool)> = pstr.split(',').filter_map(|part| parse_mixed(Some(part.trim().to_string()))).collect();
                        let to_px = |p: (f64, bool)| -> f64 { if p.1 { p.0 } else { p.0 * font_size } };
                        match stype.as_str() {
                            "space" => {
                                if let Some(&p0) = params.first() {
                                    let w = to_px(p0).round() as i64;
                                    if w > 0 {
                                        out.push(json!({"k": "space", "w": w, "btn": cur.btn}));
                                    }
                                }
                            }
                            "rect" => {
                                let (w, h) = match params.len() {
                                    1 => (to_px(params[0]), 2.0),
                                    2 => (to_px(params[0]), to_px(params[1])),
                                    4 => (to_px(params[2]), to_px(params[3])),
                                    _ => (0.0, 0.0),
                                };
                                let col = html_attribute(&attrs, "color").and_then(|c| parse_color_str(&c)).map(color_hex).unwrap_or_else(|| "#c0c0c0".to_string());
                                if w > 0.0 && h > 0.0 {
                                    out.push(json!({"k": "shape", "w": w.round() as i64, "h": h.round() as i64, "c": col, "btn": cur.btn}));
                                }
                            }
                            _ => {}
                        }
                    }
                    "div" => {
                        push_text_node(&mut out, &buf, &cur);
                        buf.clear();
                        stack.push((tag_name.clone(), cur.clone()));
                        if let Some(xoff) = html_attribute(&attrs, "xpos").and_then(|v| parse_mixed(Some(v))).map(|(v, is_px)| if is_px { v } else { v * font_size }) {
                            if xoff > 0.0 {
                                out.push(json!({"k": "space", "w": xoff.round() as i64, "btn": cur.btn}));
                            }
                        }
                    }
                    _ => {}
                }
            }
            pos = rel_end + 1;
        } else {
            let next_lt = rest.find('<').map(|r| pos + r).unwrap_or(src.len());
            buf.push_str(&src[pos..next_lt]);
            pos = next_lt;
        }
    }
    push_text_node(&mut out, &buf, &cur);
    out
}

fn parse_cfg_color(raw: Option<&String>, fallback: &str) -> String {
    raw.and_then(|s| parse_color_str(s)).map(color_hex).unwrap_or_else(|| fallback.to_string())
}

pub fn theme_json(s_cfg: &std::collections::BTreeMap<String, String>) -> Value {
    let get_ci = |key: &str| -> Option<&String> { s_cfg.iter().find(|(k, _)| k.eq_ignore_ascii_case(key)).map(|(_, v)| v) };
    let font_size = get_ci("FontSize").and_then(|v| v.trim().parse::<f64>().ok()).unwrap_or(18.0);
    let line_height = get_ci("LineHeight").and_then(|v| v.trim().parse::<f64>().ok()).filter(|v| *v >= font_size).unwrap_or(font_size * 1.25);
    let font_name = get_ci("FontName").map(|s| s.trim().to_string()).filter(|s| !s.is_empty()).unwrap_or_default();
    json!({
        "font_size": font_size,
        "line_height": line_height,
        "font_name": font_name,
        "fore": parse_cfg_color(get_ci("ForeColor"), "#c0c0c0"),
        "back": parse_cfg_color(get_ci("BackColor"), "#000000"),
        "focus": parse_cfg_color(get_ci("FocusColor"), "#ffff00"),
    })
}

fn cbg_filtered_snapshots<S: FlatStmtSource>(s: &Session<S>) -> Vec<rusera_vm_host::GfxLayerSnapshot> {
    let g = s.host().graphics();
    let mut wanted: HashMap<(i32, i32, i32), usize> = HashMap::new();
    for layer in g.cbg().layers() {
        *wanted.entry((layer.depth, layer.x, layer.y)).or_insert(0) += 1;
    }
    let snap = g.gfx_frame_snapshot();
    let mut out = Vec::new();
    for item in snap {
        let key = (item.z, item.x, item.y);
        if let Some(cnt) = wanted.get_mut(&key) {
            if *cnt > 0 {
                *cnt -= 1;
                out.push(item);
            }
        }
    }
    out
}

fn fnv1a(data: &[u8], h: &mut u64) {
    for b in data {
        *h ^= *b as u64;
        *h = h.wrapping_mul(0x100000001b3);
    }
}

pub fn combined_gfx_sig(cbg_sig: &str, extras: &Value) -> String {
    let mut h: u64 = 0xcbf29ce484222325;
    fnv1a(cbg_sig.as_bytes(), &mut h);
    if let Ok(b) = serde_json::to_vec(extras) {
        fnv1a(&b, &mut h);
    }
    format!("{:016x}", h)
}

pub fn gfx_meta_and_sig<S: FlatStmtSource>(s: &Session<S>) -> (Value, String) {
    let layers = cbg_filtered_snapshots(s);
    let mut h: u64 = 0xcbf29ce484222325;
    let mut meta = Vec::with_capacity(layers.len());
    for l in &layers {
        fnv1a(&l.rgba8, &mut h);
        for v in [l.id as i32, l.z, l.x, l.y, l.dst_w, l.dst_h, l.sx, l.sy, l.sw, l.sh, l.button_value, l.opacity as i32, l.is_button as i32] {
            fnv1a(&v.to_le_bytes(), &mut h);
        }
        meta.push(json!({
            "id": l.id,
            "z": l.z,
            "x": l.x,
            "y": l.y,
            "dst_w": l.dst_w,
            "dst_h": l.dst_h,
            "opacity": l.opacity,
            "tint": l.tint,
            "visible": l.visible,
            "is_button": l.is_button,
            "button_value": l.button_value,
            "tooltip": l.tooltip.clone().unwrap_or_default(),
        }));
    }
    (Value::Array(meta), format!("{:016x}", h))
}

pub fn stage_extras_json<S: FlatStmtSource>(s: &Session<S>, assets: &Rc<SpriteResolver>, font_size: f64) -> Value {
    use rusera_vm_host::display_commands::{BgImageOp, DisplayShapeKind};
    let g = s.host().graphics();

    let mut bgs: Vec<(String, i64, i64)> = Vec::new();
    for cmd in g.bg_image_cmds() {
        match cmd.op {
            BgImageOp::Set => {
                let dep = cmd.depth.unwrap_or(0);
                let op = cmd.opacity.unwrap_or(255);
                if let Some(slot) = bgs.iter_mut().find(|(n, _, _)| n == &cmd.name) {
                    *slot = (cmd.name.clone(), dep, op);
                } else {
                    bgs.push((cmd.name.clone(), dep, op));
                }
            }
            BgImageOp::Remove => bgs.retain(|(n, _, _)| n != &cmd.name),
            BgImageOp::Clear => bgs.clear(),
        }
    }
    bgs.sort_by_key(|(_, d, _)| *d);
    let bg_arr: Vec<Value> = bgs.into_iter().map(|(name, dep, op)| {
        let path = assets.resolve(&name).unwrap_or_default();
        json!({"src": name, "path": path, "depth": dep, "opacity": op.clamp(0, 255)})
    }).collect();

    let shapes = g.display_shapes();
    let s_start = shapes.len().saturating_sub(48);
    let mut shape_arr: Vec<Value> = Vec::new();
    for cmd in &shapes[s_start..] {
        let to_px = |v: i64, is_px: bool| -> f64 { if is_px { v as f64 } else { v as f64 * font_size / 100.0 } };
        match cmd.kind {
            DisplayShapeKind::Rect => {
                let (w, h) = match cmd.params.len() {
                    1 => (to_px(cmd.params[0].0, cmd.params[0].1), 2.0),
                    2 => (to_px(cmd.params[0].0, cmd.params[0].1), to_px(cmd.params[1].0, cmd.params[1].1)),
                    n if n >= 4 => (to_px(cmd.params[2].0, cmd.params[2].1), to_px(cmd.params[3].0, cmd.params[3].1)),
                    _ => (0.0, 0.0),
                };
                let col = cmd.color.map(|(r, gg, b)| color_hex(((r as i32) << 16) | ((gg as i32) << 8) | (b as i32))).unwrap_or_else(|| "#c0c0c0".to_string());
                if w > 0.0 && h > 0.0 {
                    shape_arr.push(json!({"kind": "rect", "w": w.round() as i64, "h": h.round() as i64, "c": col}));
                }
            }
            DisplayShapeKind::Space => {
                if let Some(&(v, is_px)) = cmd.params.first() {
                    let w = if is_px { v as f64 } else { v as f64 * font_size * 0.5 };
                    if w > 0.0 {
                        shape_arr.push(json!({"kind": "space", "w": w.round() as i64}));
                    }
                }
            }
        }
    }

    let imgs = g.print_images();
    let i_start = imgs.len().saturating_sub(16);
    let mut img_arr: Vec<Value> = Vec::new();
    for cmd in &imgs[i_start..] {
        let path = assets.resolve(&cmd.name).unwrap_or_default();
        let to_px = |v: i64, is_px: bool| -> f64 { if is_px { v as f64 } else { v as f64 * font_size / 100.0 } };
        let (w, h) = match cmd.params.len() {
            2 | 3 => (to_px(cmd.params[0].0, cmd.params[0].1), to_px(cmd.params[1].0, cmd.params[1].1)),
            n if n >= 4 => (to_px(cmd.params[2].0, cmd.params[2].1), to_px(cmd.params[3].0, cmd.params[3].1)),
            _ => (0.0, 0.0),
        };
        img_arr.push(json!({"src": cmd.name, "path": path, "w": w.round() as i64, "h": h.round() as i64}));
    }

    json!({"bg_images": bg_arr, "native_shapes": shape_arr, "print_imgs": img_arr})
}

pub fn row_image_fallback_nodes(
    existing_nodes: &[Value],
    row_images: &[rusera_vm_host::host_logic::console_model::ConsoleImageRef],
    assets: &Rc<SpriteResolver>,
    font_size: f64,
) -> Vec<Value> {
    let mut out = existing_nodes.to_vec();
    let have = out.iter().filter(|n| n.get("k").and_then(|v| v.as_str()) == Some("img")).count();
    if row_images.len() <= have {
        return out;
    }
    for im in row_images.iter().skip(have) {
        let path = assets.resolve(&im.src).unwrap_or_default();
        let w = if im.w_is_px { im.w as f64 } else { im.w as f64 * font_size / 100.0 }.max(0.0);
        let h = if im.h_is_px { im.h as f64 } else { im.h as f64 * font_size / 100.0 }.max(0.0);
        out.push(json!({
            "k": "img",
            "src": im.src,
            "path": path,
            "w": w.round() as i64,
            "h": h.round() as i64,
            "y": 0,
            "btn": -1,
        }));
    }
    out
}

pub fn build_gfx_bytes<S: FlatStmtSource>(s: &Session<S>) -> Vec<u8> {
    let layers = cbg_filtered_snapshots(s);
    let mut out = Vec::with_capacity(layers.iter().map(|l| l.rgba8.len() + 80).sum::<usize>().min(32 * 1024 * 1024));
    out.extend_from_slice(&(layers.len() as u32).to_le_bytes());
    for l in &layers {
        let tip = l.tooltip.clone().unwrap_or_default();
        let tip_bytes = tip.as_bytes();
        let fields = [
            l.id as i32, l.z, l.x, l.y, l.dst_w, l.dst_h, l.w, l.h, l.sx, l.sy, l.sw, l.sh, l.tint as i32,
        ];
        for f in fields {
            out.extend_from_slice(&f.to_le_bytes());
        }
        out.extend_from_slice(&[l.opacity, if l.visible { 1 } else { 0 }, if l.is_button { 1 } else { 0 }, l.blend]);
        out.extend_from_slice(&l.button_value.to_le_bytes());
        out.extend_from_slice(&(tip_bytes.len() as u32).to_le_bytes());
        out.extend_from_slice(tip_bytes);
        out.extend_from_slice(&l.rgba8);
    }
    out
}
