//! Offline CLI to verify `locate::select_protocol_udp` against any Discord Phoenix
//! desktop binary (PE64 Windows, ELF Linux, or Mach-O macOS) from any host OS.
//!
//! Usage:
//!   cargo run --release --features offline --bin check-binary -- <path-to-discord-binary>

use std::env;
use std::fs;
use std::process;

use phoenix_sigs::file::{BinaryFile, Machine};
use phoenix_sigs::index::{Index, Isa};
use video_guard_bypasser_native::locate::select_protocol_udp;

fn main() {
    let Some(path) = env::args().nth(1) else {
        eprintln!("Usage: check-binary <path-to-discord-phoenix-binary>");
        process::exit(2);
    };

    let bytes = match fs::read(&path) {
        Ok(b) => b,
        Err(err) => {
            eprintln!("Failed to read {path}: {err}");
            process::exit(1);
        }
    };

    let binary = match BinaryFile::parse(&path, &bytes) {
        Ok(b) => b,
        Err(err) => {
            eprintln!("Failed to parse binary {path}: {err}");
            process::exit(1);
        }
    };

    let image = binary.image();
    let isa = match binary.machine() {
        Machine::X86_64 => Isa::X86_64 {
            win64: image.pdata.is_some(),
        },
        Machine::Aarch64 => Isa::Aarch64,
        other => {
            eprintln!("Unsupported architecture: {other:?}");
            process::exit(1);
        }
    };

    let index = Index::new(image, isa);
    match select_protocol_udp(&index) {
        Ok(found) => {
            let base = image
                .segments
                .iter()
                .map(|s| s.addr)
                .min()
                .unwrap_or(0);
            let func_size = index.function(found.builder).map(|f| f.size());
            if let Some(size) = func_size
                && size < 64
            {
                eprintln!(
                    "FAIL {path} ({isa:?}): located builder @ {:#x} is unexpectedly small ({size} bytes; possible thunk/stub)",
                    found.builder
                );
                process::exit(1);
            }
            let prologue = image
                .read(found.builder, 16)
                .map(|bytes| {
                    bytes
                        .iter()
                        .map(|b| format!("{b:02x}"))
                        .collect::<Vec<_>>()
                        .join(" ")
                })
                .unwrap_or_else(|| "<unreadable>".to_owned());

            println!("OK  {path}");
            println!("    format:   {:?}", image.format);
            println!("    ISA:      {isa:?}");
            println!(
                "    builder:  {:#x} (rva {:#x})",
                found.builder,
                found.builder.saturating_sub(base)
            );
            if let Some(size) = func_size {
                println!("    size:     {size} bytes");
            }
            println!("    prologue: {prologue}");
        }
        Err(err) => {
            eprintln!("FAIL {path} ({isa:?}): {err}");
            process::exit(1);
        }
    }
}
