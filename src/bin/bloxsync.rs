use bloxsync::config::ConfigManager;
use bloxsync::plugin_installer;
use bloxsync::server::{self, AppState};
use clap::{Parser, Subcommand};
use std::path::PathBuf;
use std::sync::Arc;

#[derive(Parser, Debug)]
#[command(
    name = "bloxsync",
    version,
    about = "Zero-config Roblox Studio <-> IDE synchronization engine"
)]
struct Cli {
    /// Custom project root directory (defaults to current working directory)
    #[arg(long, short = 'd', global = true)]
    dir: Option<PathBuf>,

    /// Custom maps output directory
    #[arg(long, short = 'm', global = true)]
    maps: Option<PathBuf>,

    /// Port to listen on (defaults to BLOXSYNC_PORT or 38888)
    #[arg(long, short = 'p', global = true)]
    port: Option<u16>,

    #[command(subcommand)]
    command: Option<Commands>,
}

#[derive(Subcommand, Debug)]
enum Commands {
    /// Start sync server in current folder or specified path
    #[command(alias = "start")]
    Serve {
        /// Optional target project directory
        path: Option<PathBuf>,
    },
    /// Install Studio plugin to %LOCALAPPDATA%/Roblox/Plugins
    #[command(name = "install-plugin", alias = "plugin")]
    InstallPlugin,
    /// Show active map and sync status
    #[command(alias = "info")]
    Status,
    /// List all registered maps in active directory
    #[command(alias = "list")]
    Maps,
    /// Create a Desktop shortcut for BloxSyncGUI.exe
    Shortcut,
}

#[tokio::main]
async fn main() {
    let cli = Cli::parse();
    let package_dir = ConfigManager::detect_package_dir();
    let config = Arc::new(ConfigManager::from_env(package_dir));

    let target_dir = match &cli.command {
        Some(Commands::Serve { path }) => cli.dir.as_deref().or(path.as_deref()),
        _ => cli.dir.as_deref(),
    };

    if target_dir.is_some() || cli.maps.is_some() {
        config.set_workspace_dir(target_dir, cli.maps.as_deref());
    }
    if let Some(p) = cli.port {
        config.set_port(p);
    }

    let cmd = cli.command.unwrap_or(Commands::Serve { path: None });

    match cmd {
        Commands::Serve { .. } => {
            let port = config.get_port();
            let state = AppState::new(Arc::clone(&config));
            match server::start_server(state, port, true).await {
                Ok(running) => {
                    if let Err(err) = tokio::signal::ctrl_c().await {
                        eprintln!("[BloxSync CLI] Signal wait error: {err}");
                    }
                    println!("\n[BloxSync] Shutting down...");
                    running.shutdown().await;
                }
                Err(err) => {
                    eprintln!("Failed to start BloxSync server on port {port}: {err}");
                    std::process::exit(1);
                }
            }
        }

        Commands::InstallPlugin => {
            let pkg = config.get_package_dir();
            if let Err(err) = plugin_installer::install_plugin(Some(&pkg), true) {
                eprintln!("[Install] Failed to install plugin: {err}");
                std::process::exit(1);
            }
        }

        Commands::Status => {
            let mm = bloxsync::map_manager::MapManager::new(Arc::clone(&config));
            let active = mm.get_active_map();
            let registry = mm.get_registry();
            println!("--- BloxSync Status ---");
            println!("Working Directory: {}", config.get_root_dir().display());
            println!("Maps Directory: {}", config.get_maps_dir().display());
            match active {
                Some(a) => println!("Last Active Map: {} ({})", a.place_name, a.place_id),
                None => println!("Last Active Map: None connected yet"),
            }
            println!("Total Registered Maps: {}", registry.maps.len());
            for (id, m) in &registry.maps {
                println!(
                    " - [{}] \"{}\" -> {} (Synced: {})",
                    id,
                    m.place_name,
                    m.folder_name,
                    m.last_synced_at.as_deref().unwrap_or("Never")
                );
            }
        }

        Commands::Maps => {
            let mm = bloxsync::map_manager::MapManager::new(Arc::clone(&config));
            let maps = mm.get_all_maps();
            println!("Maps Directory: {}", config.get_maps_dir().display());
            for (id, m) in &maps {
                println!(" * {} (ID: {})", m.place_name, id);
                println!("   Path: {}", m.folder_name);
                println!("   History: {} events", m.history.len());
            }
        }

        Commands::Shortcut => {
            let pkg = config.get_package_dir();
            match plugin_installer::create_desktop_shortcut(&pkg) {
                Ok(p) => println!("[Shortcut] Desktop shortcut created: {}", p.display()),
                Err(err) => {
                    eprintln!("[Shortcut] Failed: {err}");
                    std::process::exit(1);
                }
            }
        }
    }
}
