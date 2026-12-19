//! Binary locator for Discord Phoenix's `SelectProtocol` UDP payload builder.
//!
//! In `libdiscord/crates/voice/src/protocol.rs`, the UDP `SelectProtocol` payload
//! is constructed by a dedicated function taking `(address: &str, port: u16, mode: &str, ...)`
//! and returning a `serde_json::Value` (`sret`). It uniquely loads all of the
//! JSON keys `"protocol"`, `"data"`, `"address"`, `"port"`, `"mode"`, `"codecs"`,
//! and `"rtc_connection_id"`.

use std::collections::HashSet;

use phoenix_sigs::{Found, index::Index};
use serde::{Deserialize, Serialize};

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

/// Locates the UDP `SelectProtocol` builder function in Discord Phoenix.
pub fn select_protocol_udp(ix: &Index<'_>) -> Found<SelectProtocolUdp> {
    let mut iter = REQUIRED_KEYS.iter();
    let first = iter.next().expect("REQUIRED_KEYS is non-empty");
    let mut common = funcs_loading(ix, first);
    if common.is_empty() {
        return Err(format!(
            "no functions load \"{}\"",
            String::from_utf8_lossy(first)
        ));
    }

    for key in iter {
        let next = funcs_loading(ix, key);
        common.retain(|f| next.contains(f));
        if common.is_empty() {
            return Err(format!(
                "no function loads all SelectProtocol UDP keys (eliminated at \"{}\")",
                String::from_utf8_lossy(key)
            ));
        }
    }

    let mut found: Vec<usize> = common.into_iter().collect();
    found.sort_unstable();

    match found.as_slice() {
        [builder] => Ok(SelectProtocolUdp { builder: *builder }),
        many => {
            let list = many
                .iter()
                .map(|a| format!("{a:#x}"))
                .collect::<Vec<_>>()
                .join(", ");
            Err(format!(
                "ambiguous SelectProtocol UDP builder ({} candidates: {list})",
                many.len()
            ))
        }
    }
}

fn funcs_loading(ix: &Index<'_>, needle: &[u8]) -> HashSet<usize> {
    ix.text(needle)
        .into_iter()
        .flat_map(|hit| ix.flat_loaders(hit..hit + 1))
        .map(|func| func.start)
        .collect()
}
