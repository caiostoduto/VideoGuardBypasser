//! Binary locator for Discord Phoenix's `SelectProtocol` UDP payload builder.
//!
//! In `libdiscord/crates/voice/src/protocol.rs`, the UDP `SelectProtocol` payload
//! is constructed by a dedicated function taking `(address: &str, port: u16, mode: &str, ...)`
//! and returning a `serde_json::Value` (`sret`). It uniquely references all of the
//! JSON keys `"protocol"`, `"data"`, `"address"`, `"port"`, `"mode"`, `"codecs"`,
//! and `"rtc_connection_id"`.
//!
//! Depending on compiler version and optimization level, each key may appear as:
//! - a direct `.rodata` / literal-pool load (`Op::Addr`, `Op::Global`, or `Op::VecGlobal`),
//! - a promoted static `&str` slot (`StrSlot` in read-only data), or
//! - LLVM-inlined immediate integer stores (`Op::Imm` / `Op::Store` for short keys).

use std::collections::{BTreeSet, HashSet};

use phoenix_hook::arm64::Insn;
use phoenix_sigs::Found;
use phoenix_sigs::index::{Index, Native, Op, Value};
use serde::{Deserialize, Serialize};

const PROTOCOL_SOURCE: &str = "crates/voice/src/protocol.rs";

const REQUIRED_KEYS: [&[u8]; 7] = [
    b"protocol",
    b"data",
    b"address",
    b"port",
    b"mode",
    b"codecs",
    b"rtc_connection_id",
];

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SelectProtocolUdp {
    /// Entry address of the UDP `SelectProtocol` JSON builder function.
    pub builder: usize,
}

struct FuncEvidence {
    start: usize,
    addrs: HashSet<usize>,
    imms: HashSet<u64>,
}

/// Locates the UDP `SelectProtocol` builder function in Discord Phoenix.
pub fn select_protocol_udp(ix: &Index<'_>) -> Found<SelectProtocolUdp> {
    let source_funcs: HashSet<usize> = ix.source(PROTOCOL_SOURCE).into_iter().map(|f| f.start).collect();
    let candidates = candidate_funcs(ix, &source_funcs);
    if candidates.is_empty() {
        return Err("no SelectProtocol UDP candidate functions found".to_owned());
    }

    let total_candidates = candidates.len();
    let mut matching: Vec<FuncEvidence> = candidates
        .into_iter()
        .filter_map(|start| collect_evidence(ix, start))
        .collect();

    for key in REQUIRED_KEYS {
        matching.retain(|ev| func_has_key(ix, ev, key));
        if matching.is_empty() {
            return Err(format!(
                "no function loads all SelectProtocol UDP keys (eliminated at \"{}\" across {total_candidates} candidates)",
                String::from_utf8_lossy(key)
            ));
        }
    }

    if matching.len() > 1 {
        let with_udp: Vec<FuncEvidence> = matching
            .iter()
            .filter(|ev| has_str_ref(ix, &ev.addrs, b"udp"))
            .map(|ev| FuncEvidence {
                start: ev.start,
                addrs: ev.addrs.clone(),
                imms: ev.imms.clone(),
            })
            .collect();
        if !with_udp.is_empty() {
            matching = with_udp;
        }
    }

    if matching.len() > 1 {
        let in_protocol: Vec<FuncEvidence> = matching
            .iter()
            .filter(|ev| source_funcs.contains(&ev.start))
            .map(|ev| FuncEvidence {
                start: ev.start,
                addrs: ev.addrs.clone(),
                imms: ev.imms.clone(),
            })
            .collect();
        if !in_protocol.is_empty() {
            matching = in_protocol;
        }
    }

    matching.sort_unstable_by_key(|ev| ev.start);

    match matching.as_slice() {
        [only] => Ok(SelectProtocolUdp { builder: only.start }),
        many => {
            let list = many
                .iter()
                .map(|ev| format!("{:#x}", ev.start))
                .collect::<Vec<_>>()
                .join(", ");
            Err(format!(
                "ambiguous SelectProtocol UDP builder ({} candidates: {list})",
                many.len()
            ))
        }
    }
}

fn candidate_funcs(ix: &Index<'_>, source_funcs: &HashSet<usize>) -> Vec<usize> {
    let mut seeds = BTreeSet::new();
    seeds.extend(source_funcs.iter().copied());
    for needle in [
        b"rtc_connection_id".as_slice(),
        b"udp".as_slice(),
        b"fixed_keyframe_interval".as_slice(),
    ] {
        seeds.extend(funcs_referencing_str(ix, needle));
    }
    seeds.into_iter().collect()
}

fn funcs_referencing_str(ix: &Index<'_>, needle: &[u8]) -> HashSet<usize> {
    let mut funcs = HashSet::new();
    for hit in ix.text(needle) {
        for func in ix.flat_loaders(hit..hit + 1) {
            funcs.insert(func.start);
        }
        for slot in ix.strs_over(hit) {
            if slot.ptr == hit && slot.len == needle.len() {
                for func in ix.flat_loaders(slot.slot..slot.slot + 1) {
                    funcs.insert(func.start);
                }
            }
        }
    }
    funcs
}

fn collect_evidence(ix: &Index<'_>, start: usize) -> Option<FuncEvidence> {
    let func = ix.func(start).ok()?;
    let mut addrs = HashSet::new();
    let mut imms = HashSet::new();
    // Hold ADRP page bases separately so a page base (offset 0x000) used only
    // as the high part of an ADRP+ADD/LDR pair is not mistaken for a reference
    // to whatever string or StrSlot happens to sit at page offset 0.
    let mut adrp_pages = [None::<usize>; 32];

    for step in func.flat_steps() {
        if let Native::Arm64(Insn::Adrp { rd, page }) = step.native {
            adrp_pages[usize::from(rd)] = Some(page);
            continue;
        }
        match step.op {
            Op::Addr { target, .. }
            | Op::Global { target, store: false }
            | Op::VecGlobal { target, .. } => {
                addrs.insert(target);
                let page = target & !0xfff;
                for slot in &mut adrp_pages {
                    if *slot == Some(page) {
                        *slot = None;
                    }
                }
            }
            Op::Imm { value, .. }
            | Op::Store { value: Value::Imm(value), .. } => {
                imms.insert(value);
            }
            _ => {}
        }
    }

    for page in adrp_pages.into_iter().flatten() {
        addrs.insert(page);
    }

    Some(FuncEvidence { start, addrs, imms })
}

fn func_has_key(ix: &Index<'_>, ev: &FuncEvidence, key: &[u8]) -> bool {
    has_str_ref(ix, &ev.addrs, key) || has_inline_key(&ev.imms, key)
}

fn has_str_ref(ix: &Index<'_>, addrs: &HashSet<usize>, needle: &[u8]) -> bool {
    let width = ix.image.pointer_width;
    addrs.iter().any(|&addr| {
        if ix.image.read(addr, needle.len()) == Some(needle) {
            return true;
        }
        let Some(ptr) = ix.image.read_usize(addr) else {
            return false;
        };
        let Some(len) = ix.image.read_usize(addr + width) else {
            return false;
        };
        len == needle.len() && ix.image.read(ptr, len) == Some(needle)
    })
}

fn has_inline_key(imms: &HashSet<u64>, key: &[u8]) -> bool {
    let has_u16 = |slice: &[u8]| imms.contains(&u64::from(le16(slice)));
    let has_u32 = |slice: &[u8]| imms.contains(&u64::from(le32(slice)));
    let has_u64 = |slice: &[u8]| imms.contains(&le64(slice));

    match key.len() {
        4 => has_u32(key),
        6 => {
            (has_u32(&key[0..4]) && (has_u16(&key[4..6]) || has_u32(&key[2..6])))
                || (has_u16(&key[0..2]) && has_u32(&key[2..6]))
        }
        7 => {
            has_u32(&key[0..4])
                && (has_u32(&key[3..7]) || (has_u16(&key[4..6]) && imms.contains(&u64::from(key[6]))))
        }
        8 => has_u64(key) || (has_u32(&key[0..4]) && has_u32(&key[4..8])),
        17 => has_u64(&key[0..8]) && (has_u64(&key[8..16]) || has_u64(&key[9..17])),
        _ => false,
    }
}

fn le16(bytes: &[u8]) -> u16 {
    u16::from_le_bytes([bytes[0], bytes[1]])
}

fn le32(bytes: &[u8]) -> u32 {
    u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]])
}

fn le64(bytes: &[u8]) -> u64 {
    u64::from_le_bytes([
        bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
    ])
}

#[cfg(test)]
mod tests {
    use std::borrow::Cow;

    use phoenix_hook::image::{DataHits, Format, FunctionStarts, Image, Segment};
    use phoenix_sigs::index::Isa;

    use super::*;

    const TEXT_BASE: usize = 0x10_0000;
    const RODATA_BASE: usize = 0x20_0000;
    const DATA_BASE: usize = 0x30_0000;

    fn encode_uleb128(mut value: usize, out: &mut Vec<u8>) {
        loop {
            let mut byte = (value & 0x7f) as u8;
            value >>= 7;
            if value != 0 {
                byte |= 0x80;
            }
            out.push(byte);
            if value == 0 {
                break;
            }
        }
    }

    fn arm64_adrp(pc: usize, target: usize, rd: u32) -> u32 {
        let delta = ((target & !0xfff) as isize - (pc & !0xfff) as isize) >> 12;
        let imm = (delta as u32) & 0x1f_ffff;
        let immlo = imm & 0x3;
        let immhi = (imm >> 2) & 0x7_ffff;
        0x9000_0000 | (immlo << 29) | (immhi << 5) | (rd & 0x1f)
    }

    fn arm64_add_imm(rd: u32, rn: u32, imm12: u32) -> u32 {
        0x9100_0000 | ((imm12 & 0xfff) << 10) | ((rn & 0x1f) << 5) | (rd & 0x1f)
    }

    fn arm64_ldr_q(rt: u32, rn: u32, offset: u32) -> u32 {
        assert_eq!(offset % 16, 0);
        0x3dc0_0000 | (((offset / 16) & 0xfff) << 10) | ((rn & 0x1f) << 5) | (rt & 0x1f)
    }

    fn arm64_movz_w(rd: u32, imm16: u16, shift: u32) -> u32 {
        let hw = shift / 16;
        0x5280_0000 | (hw << 21) | (u32::from(imm16) << 5) | (rd & 0x1f)
    }

    fn arm64_movk_w(rd: u32, imm16: u16, shift: u32) -> u32 {
        let hw = shift / 16;
        0x7280_0000 | (hw << 21) | (u32::from(imm16) << 5) | (rd & 0x1f)
    }

    fn arm64_movz_x(rd: u32, imm16: u16, shift: u32) -> u32 {
        let hw = shift / 16;
        0xd280_0000 | (hw << 21) | (u32::from(imm16) << 5) | (rd & 0x1f)
    }

    fn arm64_movk_x(rd: u32, imm16: u16, shift: u32) -> u32 {
        let hw = shift / 16;
        0xf280_0000 | (hw << 21) | (u32::from(imm16) << 5) | (rd & 0x1f)
    }

    const ARM64_RET: u32 = 0xd65f_03c0;

    fn emit_load_addr(words: &mut Vec<u32>, target: usize, rd: u32) {
        let pc = TEXT_BASE + words.len() * 4;
        words.push(arm64_adrp(pc, target, rd));
        words.push(arm64_add_imm(rd, rd, (target & 0xfff) as u32));
    }

    fn emit_ldr_q_addr(words: &mut Vec<u32>, target: usize, rn: u32, rt: u32) {
        let pc = TEXT_BASE + words.len() * 4;
        words.push(arm64_adrp(pc, target, rn));
        words.push(arm64_ldr_q(rt, rn, (target & 0xfff) as u32));
    }

    fn emit_mov_u32(words: &mut Vec<u32>, rd: u32, value: u32) {
        words.push(arm64_movz_w(rd, (value & 0xffff) as u16, 0));
        if (value >> 16) != 0 {
            words.push(arm64_movk_w(rd, ((value >> 16) & 0xffff) as u16, 16));
        }
    }

    fn emit_mov_u64(words: &mut Vec<u32>, rd: u32, value: u64) {
        words.push(arm64_movz_x(rd, (value & 0xffff) as u16, 0));
        for shift in [16u32, 32, 48] {
            let part = ((value >> shift) & 0xffff) as u16;
            if part != 0 {
                words.push(arm64_movk_x(rd, part, shift));
            }
        }
    }

    struct TestImageBuilder {
        rodata: Vec<u8>,
        data: Vec<u8>,
        code: Vec<u32>,
        func_offsets: Vec<usize>,
    }

    impl TestImageBuilder {
        fn new() -> Self {
            Self {
                rodata: Vec::new(),
                data: Vec::new(),
                code: Vec::new(),
                func_offsets: Vec::new(),
            }
        }

        fn add_rodata(&mut self, bytes: &[u8]) -> usize {
            while !self.rodata.len().is_multiple_of(16) {
                self.rodata.push(0);
            }
            let addr = RODATA_BASE + self.rodata.len();
            self.rodata.extend_from_slice(bytes);
            addr
        }

        fn add_str_slot(&mut self, ptr: usize, len: usize) -> usize {
            while !self.data.len().is_multiple_of(8) {
                self.data.push(0);
            }
            let addr = DATA_BASE + self.data.len();
            self.data.extend_from_slice(&ptr.to_le_bytes());
            self.data.extend_from_slice(&len.to_le_bytes());
            addr
        }

        fn add_location(&mut self, file_ptr: usize, file_len: usize, line: u32, col: u32) -> usize {
            let addr = self.add_str_slot(file_ptr, file_len);
            self.data.extend_from_slice(&line.to_le_bytes());
            self.data.extend_from_slice(&col.to_le_bytes());
            addr
        }

        fn start_func(&mut self) -> usize {
            let off = self.code.len() * 4;
            self.func_offsets.push(off);
            TEXT_BASE + off
        }

        fn finish(self) -> Image<'static> {
            let mut text_bytes: Vec<u8> = self
                .code
                .iter()
                .flat_map(|word| word.to_le_bytes())
                .collect();
            let fstarts_addr = TEXT_BASE + text_bytes.len();
            let mut prev = 0usize;
            for (i, &off) in self.func_offsets.iter().enumerate() {
                let delta = if i == 0 { off + 1 } else { off - prev };
                encode_uleb128(delta, &mut text_bytes);
                prev = off;
            }
            let fstarts_len = TEXT_BASE + text_bytes.len() - fstarts_addr;

            Image {
                path: "test".to_owned(),
                format: Format::MachO,
                build_id: None,
                segments: vec![
                    Segment {
                        addr: TEXT_BASE,
                        bytes: Cow::Owned(text_bytes),
                        executable: true,
                        writable: false,
                    },
                    Segment {
                        addr: RODATA_BASE,
                        bytes: Cow::Owned(self.rodata),
                        executable: false,
                        writable: false,
                    },
                    Segment {
                        addr: DATA_BASE,
                        bytes: Cow::Owned(self.data),
                        executable: false,
                        writable: false,
                    },
                ],
                eh_frame_hdr: None,
                arm_exidx: None,
                pdata: None,
                guard_dispatch: None,
                pointer_width: size_of::<usize>(),
                function_starts: Some(FunctionStarts::new(
                    fstarts_addr,
                    fstarts_len,
                    TEXT_BASE - 1,
                )),
                data_hits: DataHits::default(),
            }
        }
    }

    fn emit_inlined_udp_short_keys(words: &mut Vec<u32>) {
        // "protocol" as 64-bit immediate
        emit_mov_u64(words, 9, le64(b"protocol"));
        // "data" as 32-bit immediate
        emit_mov_u32(words, 9, le32(b"data"));
        // "address" as overlapping 32-bit immediates ("addr" + "ress")
        emit_mov_u32(words, 9, le32(b"addr"));
        emit_mov_u32(words, 9, le32(b"ress"));
        // "port" and "mode" as 32-bit immediates
        emit_mov_u32(words, 9, le32(b"port"));
        emit_mov_u32(words, 9, le32(b"mode"));
        // "codecs" as 32-bit + 16-bit immediates ("code" + "cs")
        emit_mov_u32(words, 9, le32(b"code"));
        emit_mov_u32(words, 9, u32::from(le16(b"cs")));
    }

    #[test]
    fn has_inline_key_matches_split_and_overlapping_immediates() {
        let arm64_imms: HashSet<u64> = [
            le64(b"protocol"),
            u64::from(le32(b"data")),
            u64::from(le32(b"addr")),
            u64::from(le32(b"ress")),
            u64::from(le32(b"port")),
            u64::from(le32(b"mode")),
            u64::from(le32(b"code")),
            u64::from(le16(b"cs")),
            le64(b"rtc_conn"),
            le64(b"ection_i"),
        ]
        .into_iter()
        .collect();
        for key in REQUIRED_KEYS {
            assert!(has_inline_key(&arm64_imms, key), "arm64 failed for {key:?}");
        }

        let x86_imms: HashSet<u64> = [
            u64::from(le32(b"prot")),
            u64::from(le32(b"ocol")),
            u64::from(le32(b"data")),
            u64::from(le32(b"addr")),
            u64::from(le16(b"es")),
            u64::from(b's'),
            u64::from(le32(b"port")),
            u64::from(le32(b"mode")),
            u64::from(le16(b"co")),
            u64::from(le32(b"decs")),
            le64(b"rtc_conn"),
            le64(b"ction_id"),
        ]
        .into_iter()
        .collect();
        for key in REQUIRED_KEYS {
            assert!(has_inline_key(&x86_imms, key), "x86 failed for {key:?}");
        }

        // Negative cases: missing a required chunk
        let incomplete: HashSet<u64> = [
            u64::from(le32(b"prot")),
            u64::from(le32(b"addr")),
            u64::from(le32(b"code")),
            le64(b"rtc_conn"),
        ]
        .into_iter()
        .collect();
        assert!(!has_inline_key(&incomplete, b"protocol"));
        assert!(!has_inline_key(&incomplete, b"data"));
        assert!(!has_inline_key(&incomplete, b"address"));
        assert!(!has_inline_key(&incomplete, b"codecs"));
        assert!(!has_inline_key(&incomplete, b"rtc_connection_id"));
    }

    #[test]
    fn locates_builder_with_inlined_keys_and_udp_str_slot() {
        let mut b = TestImageBuilder::new();
        let udp_ptr = b.add_rodata(b"udp");
        let udp_slot = b.add_str_slot(udp_ptr, 3);
        let rtc_ptr = b.add_rodata(b"rtc_connection_id");

        let builder = b.start_func();
        emit_load_addr(&mut b.code, udp_slot, 0);
        emit_inlined_udp_short_keys(&mut b.code);
        emit_load_addr(&mut b.code, rtc_ptr, 9);
        b.code.push(ARM64_RET);

        let image = b.finish();
        let ix = Index::new(&image, Isa::Aarch64);
        assert_eq!(select_protocol_udp(&ix), Ok(SelectProtocolUdp { builder }));
    }

    #[test]
    fn locates_builder_with_legacy_rodata_keys() {
        let mut b = TestImageBuilder::new();
        let addrs: Vec<usize> = REQUIRED_KEYS.iter().map(|k| b.add_rodata(k)).collect();

        let builder = b.start_func();
        for addr in addrs {
            emit_load_addr(&mut b.code, addr, 9);
        }
        b.code.push(ARM64_RET);

        let image = b.finish();
        let ix = Index::new(&image, Isa::Aarch64);
        assert_eq!(select_protocol_udp(&ix), Ok(SelectProtocolUdp { builder }));
    }

    #[test]
    fn disambiguates_udp_builder_from_webrtc_builder() {
        let mut b = TestImageBuilder::new();
        let udp_ptr = b.add_rodata(b"udp");
        let udp_slot = b.add_str_slot(udp_ptr, 3);
        let webrtc_ptr = b.add_rodata(b"webrtc");
        let webrtc_slot = b.add_str_slot(webrtc_ptr, 6);
        let rtc_ptr = b.add_rodata(b"rtc_connection_id");

        // Decoy WebRTC builder carrying all 7 keys + "webrtc"
        let _webrtc_fn = b.start_func();
        emit_load_addr(&mut b.code, webrtc_slot, 0);
        emit_inlined_udp_short_keys(&mut b.code);
        emit_load_addr(&mut b.code, rtc_ptr, 9);
        b.code.push(ARM64_RET);

        // Real UDP builder carrying all 7 keys + "udp"
        let udp_fn = b.start_func();
        emit_load_addr(&mut b.code, udp_slot, 0);
        emit_inlined_udp_short_keys(&mut b.code);
        emit_load_addr(&mut b.code, rtc_ptr, 9);
        b.code.push(ARM64_RET);

        let image = b.finish();
        let ix = Index::new(&image, Isa::Aarch64);
        assert_eq!(select_protocol_udp(&ix), Ok(SelectProtocolUdp { builder: udp_fn }));
    }

    #[test]
    fn locates_builder_when_rtc_connection_id_uses_vec_global() {
        let mut b = TestImageBuilder::new();
        let src_bytes = b"libdiscord/crates/voice/src/protocol.rs";
        let src_ptr = b.add_rodata(src_bytes);
        let loc_addr = b.add_location(src_ptr, src_bytes.len(), 433, 5);
        let rtc_ptr = b.add_rodata(b"rtc_connection_id");

        let builder = b.start_func();
        emit_inlined_udp_short_keys(&mut b.code);
        emit_ldr_q_addr(&mut b.code, rtc_ptr, 9, 0);
        emit_load_addr(&mut b.code, loc_addr, 3);
        b.code.push(ARM64_RET);

        let image = b.finish();
        let ix = Index::new(&image, Isa::Aarch64);
        assert_eq!(select_protocol_udp(&ix), Ok(SelectProtocolUdp { builder }));
    }
}
