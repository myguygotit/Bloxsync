use std::env;
use std::fs;
use std::path::PathBuf;
use std::process::Command;

fn main() {
    println!("cargo:rerun-if-changed=bloxsync.ico");
    println!("cargo:rerun-if-changed=assets/logo.png");
    println!("cargo:rerun-if-changed=assets/logo-base64.txt");
    println!("cargo:rerun-if-changed=assets/dashboard.html");
    println!("cargo:rerun-if-changed=plugin/BloxSync.server.luau");

    let target_os = env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    if target_os != "windows" {
        return;
    }

    let manifest_dir = PathBuf::from(env::var("CARGO_MANIFEST_DIR").unwrap_or_else(|_| ".".into()));
    let ico_path = manifest_dir.join("bloxsync.ico");
    if !ico_path.exists() {
        println!("cargo:warning=bloxsync.ico not found; skipping Windows icon embedding");
        return;
    }

    let out_dir = PathBuf::from(env::var("OUT_DIR").expect("OUT_DIR must be set"));
    let rc_path = out_dir.join("icon.rc");
    let obj_path = out_dir.join("icon.o");

    // Use forward slashes in the .rc string literal for windres compatibility.
    let ico_escaped = ico_path.to_string_lossy().replace('\\', "/");
    let rc_content = format!("1 ICON \"{}\"\n", ico_escaped);
    if let Err(err) = fs::write(&rc_path, rc_content) {
        println!("cargo:warning=Failed to write icon.rc: {err}");
        return;
    }

    let status = Command::new("windres")
        .arg("--input-format=rc")
        .arg("--output-format=coff")
        .arg(&rc_path)
        .arg(&obj_path)
        .status();

    match status {
        Ok(s) if s.success() && obj_path.exists() => {
            println!("cargo:rustc-link-arg={}", obj_path.display());
        }
        Ok(s) => {
            println!("cargo:warning=windres exited with status {s}; continuing without embedded icon");
        }
        Err(err) => {
            println!("cargo:warning=windres unavailable ({err}); continuing without embedded icon");
        }
    }
}
