//! Subnet CIDR and port range parsing + random selection.

use std::net::Ipv4Addr;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use serde::Deserialize;

const MIN_VALID_PORT: u16 = 1024;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct AddressRange {
    pub first: u32,
    pub count: u64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PortRange {
    pub min: u16,
    pub max: u16,
}

#[derive(Clone, Debug)]
pub struct Config {
    pub ranges: Vec<AddressRange>,
    pub total_addresses: u64,
    pub ports: Option<PortRange>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RawConfig {
    pub subnets: String,
    pub port_range: String,
}

impl Config {
    pub fn from_strings(subnets: &str, port_range: &str) -> Self {
        let ranges = parse_subnets(subnets);
        let total_addresses = ranges.iter().map(|r| r.count).sum();
        let ports = parse_port_range(port_range);
        Self {
            ranges,
            total_addresses,
            ports,
        }
    }

    pub fn random_endpoint(&self) -> Option<(String, u16)> {
        let ports = self.ports?;
        if self.total_addresses == 0 {
            return None;
        }
        let mut offset = next_u64() % self.total_addresses;
        let ip = self.ranges.iter().find_map(|range| {
            if offset < range.count {
                let addr = range.first.wrapping_add(offset as u32);
                Some(Ipv4Addr::from(addr).to_string())
            } else {
                offset -= range.count;
                None
            }
        })?;

        let span = u64::from(ports.max - ports.min) + 1;
        let port = ports.min + (next_u64() % span) as u16;
        Some((ip, port))
    }
}

/// Parses a run of 1 to `max_len` ASCII digits. Unlike `str::parse`, rejects a leading `+`.
fn parse_digits(input: &str, max_len: usize) -> Option<u32> {
    if input.is_empty() || input.len() > max_len || !input.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    input.parse().ok()
}

/// Parses a dotted-quad address, reading octets as decimal even with leading zeros.
/// `Ipv4Addr::from_str` rejects those, but both TypeScript plugins accept them.
fn parse_ipv4(input: &str) -> Option<Ipv4Addr> {
    let mut parts = input.split('.');
    let mut octets = [0_u8; 4];
    for octet in &mut octets {
        *octet = parse_digits(parts.next()?, 3)?.try_into().ok()?;
    }
    parts.next().is_none().then(|| Ipv4Addr::from(octets))
}

/// Parses a CIDR block into the range of usable host addresses.
/// Must accept exactly what `isValidCidr` in `video-guard-bypasser.ts` accepts,
/// so that every rejected value also shows the user an error.
/// Network and broadcast addresses are excluded, except for /31 and /32 blocks.
pub fn parse_cidr(cidr: &str) -> Option<AddressRange> {
    let (ip_str, prefix_str) = cidr.split_once('/')?;
    let ip: Ipv4Addr = parse_ipv4(ip_str)?;
    let prefix = parse_digits(prefix_str, 2)?;
    if prefix > 32 {
        return None;
    }

    let block_size: u64 = 1_u64 << (32 - prefix);
    let mask: u32 = if prefix == 0 {
        0
    } else {
        u32::MAX << (32 - prefix)
    };
    let network = u32::from(ip) & mask;

    if prefix <= 30 {
        Some(AddressRange {
            first: network.wrapping_add(1),
            count: block_size - 2,
        })
    } else {
        Some(AddressRange {
            first: network,
            count: block_size,
        })
    }
}

pub fn parse_subnets(input: &str) -> Vec<AddressRange> {
    input.split_whitespace().filter_map(parse_cidr).collect()
}

pub fn parse_port_range(input: &str) -> Option<PortRange> {
    let (a, b) = input.trim().split_once('-')?;
    let first: u16 = parse_digits(a.trim(), usize::MAX)?.try_into().ok()?;
    let second: u16 = parse_digits(b.trim(), usize::MAX)?.try_into().ok()?;
    if first < MIN_VALID_PORT || second < MIN_VALID_PORT {
        return None;
    }
    Some(PortRange {
        min: first.min(second),
        max: first.max(second),
    })
}

/// Lock-free xorshift64* PRNG seeded from system time + stack address.
fn next_u64() -> u64 {
    static STATE: AtomicU64 = AtomicU64::new(0);

    let mut cur = STATE.load(Ordering::Relaxed);
    if cur == 0 {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0x9E37_79B9_7F4A_7C15, |d| d.as_nanos() as u64);
        let seed = nanos ^ ((&raw const STATE as usize as u64).rotate_left(17)) | 1;
        let _ = STATE.compare_exchange(0, seed, Ordering::Relaxed, Ordering::Relaxed);
        cur = STATE.load(Ordering::Relaxed);
    }

    loop {
        let mut x = cur;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        let next = x.wrapping_mul(0x2545_F491_4F6C_DD1D);
        match STATE.compare_exchange_weak(cur, next, Ordering::Relaxed, Ordering::Relaxed) {
            Ok(_) => return next,
            Err(observed) => cur = observed,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cidr_excludes_network_and_broadcast_when_applicable() {
        let r = parse_cidr("190.98.192.0/18").unwrap();
        assert_eq!(Ipv4Addr::from(r.first), Ipv4Addr::new(190, 98, 192, 1));
        assert_eq!(r.count, (1 << 14) - 2);

        let slash32 = parse_cidr("1.2.3.4/32").unwrap();
        assert_eq!(Ipv4Addr::from(slash32.first), Ipv4Addr::new(1, 2, 3, 4));
        assert_eq!(slash32.count, 1);

        let slash31 = parse_cidr("1.2.3.4/31").unwrap();
        assert_eq!(slash31.count, 2);
    }

    #[test]
    fn cidr_syntax_matches_typescript_plugins() {
        assert_eq!(parse_cidr("190.098.192.0/18"), parse_cidr("190.98.192.0/18"));
        assert!(parse_cidr("190.098.192.0/18").is_some());
        assert_eq!(parse_cidr("1.2.3.4/08"), parse_cidr("1.2.3.4/8"));

        for bad in [
            "190.98.192.0/+18",
            "+190.98.192.0/18",
            "190.98.192.0/018",
            "0190.98.192.0/18",
            "190.98.192.0/33",
            "256.0.0.0/8",
            "1.2.3/8",
            "1.2.3.4.5/8",
            "1.2..4/8",
            "1.2.3.4/",
            "1.2.3.4",
        ] {
            assert_eq!(parse_cidr(bad), None, "{bad}");
        }
    }

    #[test]
    fn port_range_normalizes_order_and_validates_bounds() {
        assert_eq!(
            parse_port_range("20000 - 10000"),
            Some(PortRange {
                min: 10000,
                max: 20000
            })
        );
        assert_eq!(parse_port_range("80-10000"), None);
        assert_eq!(parse_port_range("10000-65536"), None);
        assert_eq!(parse_port_range("+10000-20000"), None);
        assert_eq!(parse_port_range("invalid"), None);
    }

    #[test]
    fn random_endpoint_stays_in_bounds() {
        let cfg = Config::from_strings("190.98.192.0/18", "10000-20000");
        for _ in 0..64 {
            let (ip, port) = cfg.random_endpoint().unwrap();
            let parsed: Ipv4Addr = ip.parse().unwrap();
            assert_eq!(parsed.octets()[0], 190);
            assert_eq!(parsed.octets()[1], 98);
            assert!((10000..=20000).contains(&port));
        }
    }

    #[test]
    fn invalid_config_has_no_fallback() {
        let bad_ports = Config::from_strings("190.98.192.0/18", "80-10000");
        assert!(bad_ports.ports.is_none());
        assert!(bad_ports.random_endpoint().is_none());

        let bad_subnets = Config::from_strings("not-a-cidr", "10000-20000");
        assert_eq!(bad_subnets.total_addresses, 0);
        assert!(bad_subnets.random_endpoint().is_none());
    }
}
