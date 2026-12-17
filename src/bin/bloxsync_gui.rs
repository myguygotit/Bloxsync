#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use bloxsync::config::ConfigManager;
use bloxsync::dashboard;
use bloxsync::plugin_installer;
use bloxsync::server::{self, AppState, MapsSnapshot, StatusSnapshot};
use chrono::{DateTime, Local};
use eframe::egui::{self, Color32, CornerRadius, FontId, RichText, Stroke, Vec2};
use serde_json::json;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tray_icon::menu::{Menu, MenuEvent, MenuItem, PredefinedMenuItem};
use tray_icon::{MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent};

// Palette matching BloxSync Dark Slate + Red Accent
const BG: Color32 = Color32::from_rgb(11, 13, 20);
const SIDEBAR_BG: Color32 = Color32::from_rgb(15, 18, 27);
const CARD_BG: Color32 = Color32::from_rgb(19, 23, 34);
const CARD_BORDER: Color32 = Color32::from_rgb(32, 40, 58);
const INNER_BOX_BG: Color32 = Color32::from_rgb(9, 11, 16);
const FEED_BG: Color32 = Color32::from_rgb(7, 10, 15);
const RED_PRIMARY: Color32 = Color32::from_rgb(220, 38, 38);
const RED_HOVER: Color32 = Color32::from_rgb(239, 68, 68);
const GHOST_BG: Color32 = Color32::from_rgb(26, 33, 49);
const GHOST_BORDER: Color32 = Color32::from_rgb(43, 53, 78);
const TEXT_PRI: Color32 = Color32::from_rgb(248, 250, 252);
const TEXT_SEC: Color32 = Color32::from_rgb(148, 163, 184);
const TEXT_MUTED: Color32 = Color32::from_rgb(95, 112, 140);
const GREEN_DOT: Color32 = Color32::from_rgb(16, 185, 129);
const AMBER_DOT: Color32 = Color32::from_rgb(245, 158, 11);

#[cfg(windows)]
struct SingleInstanceGuard {
    handle: windows_sys::Win32::Foundation::HANDLE,
}

#[cfg(windows)]
impl SingleInstanceGuard {
    fn acquire_or_notify() -> Option<Self> {
        use windows_sys::Win32::Foundation::{GetLastError, ERROR_ALREADY_EXISTS};
        use windows_sys::Win32::System::Threading::CreateMutexW;
        use windows_sys::Win32::UI::WindowsAndMessaging::{
            MessageBoxW, MB_ICONINFORMATION, MB_OK,
        };

        let mut name: Vec<u16> = "Local\\BloxSyncGUI_SingleInstance".encode_utf16().collect();
        name.push(0);

        let handle = unsafe { CreateMutexW(std::ptr::null(), 1, name.as_ptr()) };
        if handle.is_null() {
            return Some(Self { handle: std::ptr::null_mut() });
        }
        let err = unsafe { GetLastError() };
        if err == ERROR_ALREADY_EXISTS {
            unsafe {
                windows_sys::Win32::Foundation::CloseHandle(handle);
            }
            let mut text: Vec<u16> = "BloxSync is already running (check the system tray)."
                .encode_utf16()
                .collect();
            text.push(0);
            let mut caption: Vec<u16> = "BloxSync".encode_utf16().collect();
            caption.push(0);
            unsafe {
                MessageBoxW(
                    std::ptr::null_mut(),
                    text.as_ptr(),
                    caption.as_ptr(),
                    MB_OK | MB_ICONINFORMATION,
                );
            }
            return None;
        }
        Some(Self { handle })
    }
}

#[cfg(windows)]
impl Drop for SingleInstanceGuard {
    fn drop(&mut self) {
        if !self.handle.is_null() {
            unsafe {
                windows_sys::Win32::Foundation::CloseHandle(self.handle);
            }
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Tab {
    Dashboard,
    Settings,
    Maps,
}

struct ToastState {
    message: String,
    ok: bool,
    expires_at: Instant,
}

struct BloxSyncGuiApp {
    state: Arc<AppState>,
    server_error: Arc<Mutex<Option<String>>>,
    shutdown_flag: Arc<AtomicBool>,
    server_shutdown_tx: Arc<Mutex<Option<tokio::sync::watch::Sender<bool>>>>,

    active_tab: Tab,
    logo_texture: Option<egui::TextureHandle>,

    // Cached snapshots
    status: StatusSnapshot,
    maps: MapsSnapshot,
    last_refresh: Instant,

    // Editable settings form state
    maps_dir_input: String,
    import_models: bool,
    import_model_locations: bool,
    group_duplicates: bool,
    duplicate_threshold_input: String,
    ignored_names_input: String,
    close_action: String,
    dont_ask_close_action: bool,
    settings_dirty: bool,

    // Folder browse channel
    browse_rx: Option<Receiver<Option<PathBuf>>>,

    // Close modal state
    show_close_modal: bool,
    modal_dont_ask: bool,
    force_exit: Arc<AtomicBool>,
    is_hidden_to_tray: Arc<AtomicBool>,

    // Tray icon kept alive for app lifetime
    _tray_icon: Option<TrayIcon>,
    toast: Option<ToastState>,
}

impl BloxSyncGuiApp {
    fn new(
        cc: &eframe::CreationContext<'_>,
        state: Arc<AppState>,
        server_error: Arc<Mutex<Option<String>>>,
        shutdown_flag: Arc<AtomicBool>,
        server_shutdown_tx: Arc<Mutex<Option<tokio::sync::watch::Sender<bool>>>>,
    ) -> Self {
        Self::configure_style(&cc.egui_ctx);

        let logo_texture = load_logo_texture(&cc.egui_ctx);
        let status = state.status_snapshot();
        let maps = state.maps_snapshot();
        let s = state.config.get_settings();

        let force_exit = Arc::new(AtomicBool::new(false));
        let is_hidden_to_tray = Arc::new(AtomicBool::new(false));

        let tray_icon = setup_tray_icon(
            cc.egui_ctx.clone(),
            Arc::clone(&state),
            Arc::clone(&force_exit),
            Arc::clone(&is_hidden_to_tray),
            Arc::clone(&shutdown_flag),
            Arc::clone(&server_shutdown_tx),
        );

        Self {
            state,
            server_error,
            shutdown_flag,
            server_shutdown_tx,
            active_tab: Tab::Dashboard,
            logo_texture,
            status,
            maps,
            last_refresh: Instant::now(),
            maps_dir_input: s.maps_dir,
            import_models: s.import_models,
            import_model_locations: s.import_model_locations,
            group_duplicates: s.group_duplicates,
            duplicate_threshold_input: s.duplicate_threshold.to_string(),
            ignored_names_input: s.ignored_model_names.join(", "),
            close_action: s.close_action,
            dont_ask_close_action: s.dont_ask_close_action,
            settings_dirty: false,
            browse_rx: None,
            show_close_modal: false,
            modal_dont_ask: false,
            force_exit,
            is_hidden_to_tray,
            _tray_icon: tray_icon,
            toast: None,
        }
    }

    fn configure_style(ctx: &egui::Context) {
        let mut visuals = egui::Visuals::dark();
        visuals.panel_fill = BG;
        visuals.window_fill = CARD_BG;
        visuals.window_stroke = Stroke::new(1.0_f32, CARD_BORDER);
        visuals.extreme_bg_color = INNER_BOX_BG;
        visuals.widgets.noninteractive.bg_fill = CARD_BG;
        visuals.widgets.noninteractive.bg_stroke = Stroke::new(1.0_f32, CARD_BORDER);
        visuals.widgets.noninteractive.fg_stroke = Stroke::new(1.0_f32, TEXT_SEC);
        visuals.widgets.inactive.bg_fill = GHOST_BG;
        visuals.widgets.inactive.bg_stroke = Stroke::new(1.0_f32, GHOST_BORDER);
        visuals.widgets.inactive.fg_stroke = Stroke::new(1.0_f32, TEXT_PRI);
        visuals.widgets.hovered.bg_fill = Color32::from_rgb(35, 45, 68);
        visuals.widgets.hovered.bg_stroke = Stroke::new(1.0_f32, Color32::from_rgb(70, 85, 120));
        visuals.widgets.hovered.fg_stroke = Stroke::new(1.0_f32, TEXT_PRI);
        visuals.widgets.active.bg_fill = RED_PRIMARY;
        visuals.widgets.active.fg_stroke = Stroke::new(1.0_f32, TEXT_PRI);
        visuals.selection.bg_fill = RED_PRIMARY;
        visuals.selection.stroke = Stroke::new(1.0_f32, RED_HOVER);
        ctx.set_visuals(visuals);
    }

    fn show_toast(&mut self, msg: impl Into<String>, ok: bool) {
        self.toast = Some(ToastState {
            message: msg.into(),
            ok,
            expires_at: Instant::now() + Duration::from_millis(3400),
        });
    }

    fn sync_settings_from_disk(&mut self) {
        let s = self.state.config.get_settings();
        self.maps_dir_input = s.maps_dir;
        self.import_models = s.import_models;
        self.import_model_locations = s.import_model_locations;
        self.group_duplicates = s.group_duplicates;
        self.duplicate_threshold_input = s.duplicate_threshold.to_string();
        self.ignored_names_input = s.ignored_model_names.join(", ");
        self.close_action = s.close_action;
        self.dont_ask_close_action = s.dont_ask_close_action;
        self.settings_dirty = false;
    }

    fn save_settings(&mut self) {
        let md = self.maps_dir_input.trim();
        let maps_dir = if md.is_empty() { "./maps" } else { md };
        let names: Vec<String> = self
            .ignored_names_input
            .split(',')
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .collect();
        let thresh = self
            .duplicate_threshold_input
            .trim()
            .parse::<usize>()
            .ok()
            .filter(|&n| n >= 1)
            .unwrap_or(5);
        self.duplicate_threshold_input = thresh.to_string();

        let patch = json!({
            "mapsDir": maps_dir,
            "importModels": self.import_models,
            "importModelLocations": self.import_model_locations,
            "groupDuplicates": self.group_duplicates,
            "duplicateThreshold": thresh,
            "ignoredModelNames": names,
            "closeAction": self.close_action,
            "dontAskCloseAction": self.dont_ask_close_action,
        });

        match self
            .state
            .update_settings_and_reset(&patch, Some("Settings updated"))
        {
            Ok(_) => {
                self.settings_dirty = false;
                self.status = self.state.status_snapshot();
                self.maps = self.state.maps_snapshot();
                self.show_toast("Configuration saved successfully.", true);
            }
            Err(err) => {
                self.show_toast(format!("Failed to save settings: {err}"), false);
            }
        }
    }

    fn trigger_exit(&self, ctx: &egui::Context) {
        self.force_exit.store(true, Ordering::Relaxed);
        self.shutdown_flag.store(true, Ordering::Relaxed);
        if let Some(ref tx) = *self.server_shutdown_tx.lock().unwrap() {
            let _ = tx.send(true);
        }
        ctx.send_viewport_cmd(egui::ViewportCommand::Visible(true));
        ctx.send_viewport_cmd(egui::ViewportCommand::Close);
    }

    fn minimize_to_tray(&mut self, ctx: &egui::Context) {
        self.is_hidden_to_tray.store(true, Ordering::Relaxed);
        ctx.send_viewport_cmd(egui::ViewportCommand::Visible(false));
    }

    fn handle_close_requested(&mut self, ctx: &egui::Context) {
        if self.force_exit.load(Ordering::Relaxed) {
            self.shutdown_flag.store(true, Ordering::Relaxed);
            if let Some(ref tx) = *self.server_shutdown_tx.lock().unwrap() {
                let _ = tx.send(true);
            }
            return;
        }

        if self.dont_ask_close_action {
            if self.close_action == "minimize" {
                ctx.send_viewport_cmd(egui::ViewportCommand::CancelClose);
                self.minimize_to_tray(ctx);
                return;
            } else if self.close_action == "exit" {
                self.trigger_exit(ctx);
                return;
            }
        }

        ctx.send_viewport_cmd(egui::ViewportCommand::CancelClose);
        self.modal_dont_ask = false;
        self.show_close_modal = true;
    }

    fn primary_button(ui: &mut egui::Ui, label: &str, width: f32) -> egui::Response {
        let btn = egui::Button::new(
            RichText::new(label)
                .color(TEXT_PRI)
                .font(FontId::proportional(13.0))
                .strong(),
        )
        .fill(RED_PRIMARY)
        .stroke(Stroke::new(1.0_f32, RED_HOVER))
        .corner_radius(CornerRadius::same(6))
        .min_size(Vec2::new(width, 34.0));
        ui.add(btn)
    }

    fn ghost_button(ui: &mut egui::Ui, label: &str, width: f32, height: f32) -> egui::Response {
        let btn = egui::Button::new(
            RichText::new(label)
                .color(TEXT_PRI)
                .font(FontId::proportional(12.5)),
        )
        .fill(GHOST_BG)
        .stroke(Stroke::new(1.0_f32, GHOST_BORDER))
        .corner_radius(CornerRadius::same(6))
        .min_size(Vec2::new(width, height));
        ui.add(btn)
    }

    fn draw_sidebar(&mut self, ctx: &egui::Context) {
        egui::SidePanel::left("sidebar")
            .exact_width(216.0)
            .resizable(false)
            .frame(
                egui::Frame::new()
                    .fill(SIDEBAR_BG)
                    .stroke(Stroke::new(1.0_f32, CARD_BORDER)),
            )
            .show(ctx, |ui| {
                ui.add_space(18.0);
                ui.vertical_centered(|ui| {
                    if let Some(ref tex) = self.logo_texture {
                        ui.image((tex.id(), Vec2::new(48.0, 48.0)));
                        ui.add_space(8.0);
                    }
                    ui.label(
                        RichText::new("BloxSync")
                            .color(TEXT_PRI)
                            .font(FontId::proportional(18.0))
                            .strong(),
                    );
                    ui.label(
                        RichText::new("Roblox Studio Bridge")
                            .color(TEXT_MUTED)
                            .font(FontId::proportional(11.0)),
                    );
                });

                ui.add_space(14.0);
                ui.separator();
                ui.add_space(10.0);

                ui.add_space(4.0);
                self.sidebar_section_label(ui, "NAVIGATION");

                if self.nav_button(ui, "Dashboard", self.active_tab == Tab::Dashboard) {
                    self.active_tab = Tab::Dashboard;
                }
                if self.nav_button(ui, "Settings", self.active_tab == Tab::Settings) {
                    self.active_tab = Tab::Settings;
                    if !self.settings_dirty {
                        self.sync_settings_from_disk();
                    }
                }
                if self.nav_button(ui, "Maps", self.active_tab == Tab::Maps) {
                    self.active_tab = Tab::Maps;
                    self.maps = self.state.maps_snapshot();
                }

                ui.add_space(18.0);
                self.sidebar_section_label(ui, "ACTIONS");

                if self.action_button(ui, "Reinstall Plugin") {
                    match self.state.reinstall_plugin() {
                        Ok(_) => self.show_toast("Studio plugin reinstalled.", true),
                        Err(err) => self.show_toast(format!("Install failed: {err}"), false),
                    }
                }
                if self.action_button(ui, "Open Maps Folder") {
                    match self.state.open_folder(true, None) {
                        Ok(_) => self.show_toast("Opened maps directory.", true),
                        Err((_, msg)) => self.show_toast(msg, false),
                    }
                }
                if self.action_button(ui, "Open App Folder") {
                    let pkg = self.state.config.get_package_dir();
                    let _ = Command::new("explorer.exe")
                        .arg(pkg)
                        .stdin(Stdio::null())
                        .stdout(Stdio::null())
                        .stderr(Stdio::null())
                        .spawn();
                    self.show_toast("Opened app directory.", true);
                }
                if self.action_button(ui, "Desktop Shortcut") {
                    let pkg = self.state.config.get_package_dir();
                    match plugin_installer::create_desktop_shortcut(&pkg) {
                        Ok(_) => self.show_toast("Desktop shortcut updated.", true),
                        Err(err) => self.show_toast(format!("Shortcut failed: {err}"), false),
                    }
                }

                // Bottom live status indicator
                let avail_h = ui.available_height();
                if avail_h > 46.0 {
                    ui.add_space(avail_h - 46.0);
                }
                ui.separator();
                ui.add_space(8.0);
                ui.horizontal(|ui| {
                    ui.add_space(14.0);
                    let studio_count = self.status.connected_studio_count;
                    let is_live = studio_count > 0 && self.status.active_map.is_some();
                    let err_opt = self.server_error.lock().unwrap().clone();

                    let (dot_color, label_text) = if err_opt.is_some() {
                        (RED_PRIMARY, "Port In Use".to_string())
                    } else if is_live {
                        let txt = if studio_count > 1 {
                            format!("Connected ({studio_count})")
                        } else {
                            "Connected".to_string()
                        };
                        (GREEN_DOT, txt)
                    } else {
                        (AMBER_DOT, "Ready".to_string())
                    };

                    let (rect, _) = ui.allocate_exact_size(Vec2::new(10.0, 10.0), egui::Sense::hover());
                    ui.painter().circle_filled(rect.center(), 4.0, dot_color);
                    ui.label(
                        RichText::new(label_text)
                            .color(TEXT_SEC)
                            .font(FontId::proportional(12.5)),
                    );
                });
            });
    }

    fn sidebar_section_label(&self, ui: &mut egui::Ui, title: &str) {
        ui.horizontal(|ui| {
            ui.add_space(16.0);
            ui.label(
                RichText::new(title)
                    .color(TEXT_MUTED)
                    .font(FontId::proportional(10.5))
                    .strong(),
            );
        });
        ui.add_space(4.0);
    }

    fn nav_button(&self, ui: &mut egui::Ui, label: &str, active: bool) -> bool {
        let desired = Vec2::new(194.0, 34.0);
        let mut clicked = false;
        ui.horizontal(|ui| {
            ui.add_space(10.0);
            let (rect, resp) = ui.allocate_exact_size(desired, egui::Sense::click());
            if resp.clicked() {
                clicked = true;
            }
            let hovered = resp.hovered();
            if active {
                ui.painter()
                    .rect_filled(rect, CornerRadius::same(6), Color32::from_rgb(28, 35, 52));
                let bar = egui::Rect::from_min_max(
                    egui::pos2(rect.left(), rect.top() + 6.0),
                    egui::pos2(rect.left() + 3.0, rect.bottom() - 6.0),
                );
                ui.painter().rect_filled(bar, CornerRadius::same(2), RED_PRIMARY);
            } else if hovered {
                ui.painter()
                    .rect_filled(rect, CornerRadius::same(6), Color32::from_rgb(22, 27, 40));
            }

            let dot_col = if active { RED_PRIMARY } else { TEXT_MUTED };
            let text_col = if active || hovered { TEXT_PRI } else { TEXT_SEC };
            ui.painter()
                .circle_filled(egui::pos2(rect.left() + 16.0, rect.center().y), 3.0, dot_col);
            ui.painter().text(
                egui::pos2(rect.left() + 30.0, rect.center().y),
                egui::Align2::LEFT_CENTER,
                label,
                FontId::proportional(13.5),
                text_col,
            );
        });
        ui.add_space(2.0);
        clicked
    }

    fn action_button(&self, ui: &mut egui::Ui, label: &str) -> bool {
        let desired = Vec2::new(194.0, 30.0);
        let mut clicked = false;
        ui.horizontal(|ui| {
            ui.add_space(10.0);
            let (rect, resp) = ui.allocate_exact_size(desired, egui::Sense::click());
            if resp.clicked() {
                clicked = true;
            }
            let hovered = resp.hovered();
            if hovered {
                ui.painter()
                    .rect_filled(rect, CornerRadius::same(6), Color32::from_rgb(22, 27, 40));
            }
            ui.painter().text(
                egui::pos2(rect.left() + 14.0, rect.center().y),
                egui::Align2::LEFT_CENTER,
                label,
                FontId::proportional(12.5),
                if hovered { TEXT_PRI } else { TEXT_SEC },
            );
        });
        clicked
    }

    fn draw_card<R>(ui: &mut egui::Ui, add_contents: impl FnOnce(&mut egui::Ui) -> R) -> R {
        egui::Frame::new()
            .fill(CARD_BG)
            .stroke(Stroke::new(1.0_f32, CARD_BORDER))
            .corner_radius(CornerRadius::same(10))
            .inner_margin(egui::Margin::same(18))
            .show(ui, add_contents)
            .inner
    }

    fn draw_dashboard(&mut self, ui: &mut egui::Ui) {
        ui.label(
            RichText::new("Dashboard")
                .color(TEXT_PRI)
                .font(FontId::proportional(22.0))
                .strong(),
        );
        ui.label(
            RichText::new("Live real-time bidirectional synchronization bridge with Roblox Studio")
                .color(TEXT_MUTED)
                .font(FontId::proportional(12.5)),
        );
        ui.add_space(10.0);
        ui.separator();
        ui.add_space(12.0);

        if let Some(ref err) = *self.server_error.lock().unwrap() {
            Self::draw_card(ui, |ui| {
                ui.label(
                    RichText::new(format!(
                        "Note: Could not bind local HTTP server ({err}). Another BloxSync instance may already be serving on port {}.",
                        self.state.config.get_port()
                    ))
                    .color(AMBER_DOT)
                    .font(FontId::proportional(12.5)),
                );
            });
            ui.add_space(12.0);
        }

        let is_connected =
            self.status.connected_studio_count > 0 && self.status.active_map.is_some();

        // Status Beacon Card
        let open_folder_clicked = Self::draw_card(ui, |ui| {
            ui.horizontal(|ui| {
                let (beacon_rect, _) =
                    ui.allocate_exact_size(Vec2::new(30.0, 30.0), egui::Sense::hover());
                let t = ui.input(|i| i.time) as f32;
                let phase = (t * 0.85) % 1.0;
                let center = beacon_rect.center();

                if is_connected {
                    let wave_r = 4.0 + 9.0 * phase;
                    let alpha = ((1.0 - phase) * 120.0) as u8;
                    ui.painter().circle_stroke(
                        center,
                        wave_r,
                        Stroke::new(1.5_f32, Color32::from_rgba_unmultiplied(16, 185, 129, alpha)),
                    );
                    ui.painter().circle_filled(
                        center,
                        8.0,
                        Color32::from_rgba_unmultiplied(16, 185, 129, 38),
                    );
                    ui.painter().circle_filled(center, 4.5, GREEN_DOT);
                } else {
                    let breath = 4.5 + 3.0 * (phase * std::f32::consts::PI).sin();
                    ui.painter().circle_filled(
                        center,
                        breath,
                        Color32::from_rgba_unmultiplied(245, 158, 11, 38),
                    );
                    ui.painter().circle_filled(center, 4.5, AMBER_DOT);
                }

                ui.add_space(8.0);
                ui.vertical(|ui| {
                    if let Some(ref active) = self.status.active_map.clone().filter(|_| is_connected) {
                        ui.label(
                            RichText::new(&active.place_name)
                                .color(TEXT_PRI)
                                .font(FontId::proportional(17.5))
                                .strong(),
                        );
                        let extra = if self.status.connected_studio_count > 1 {
                            format!("  *  {} Studios Active", self.status.connected_studio_count)
                        } else {
                            String::new()
                        };
                        ui.label(
                            RichText::new(format!(
                                "Place ID: {}  *  Folder: {}{}",
                                active.place_id, active.folder_name, extra
                            ))
                            .color(TEXT_SEC)
                            .font(FontId::proportional(12.0)),
                        );
                    } else {
                        ui.label(
                            RichText::new("Waiting for Roblox Studio...")
                                .color(TEXT_MUTED)
                                .font(FontId::proportional(16.5))
                                .strong(),
                        );
                        ui.label(
                            RichText::new("Open any place in Roblox Studio to start live-syncing files")
                                .color(TEXT_MUTED)
                                .font(FontId::proportional(12.0)),
                        );
                    }
                });

                ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                    Self::primary_button(ui, "Open Map Folder", 140.0).clicked()
                })
                .inner
            })
            .inner
        });

        if open_folder_clicked {
            match self.state.open_folder(false, None) {
                Ok(_) => self.show_toast("Opened active map folder.", true),
                Err((_, msg)) => self.show_toast(msg, false),
            }
        }

        ui.add_space(14.0);

        // Active Place Metrics Card
        Self::draw_card(ui, |ui| {
            ui.label(
                RichText::new("ACTIVE PLACE METRICS")
                    .color(RED_PRIMARY)
                    .font(FontId::proportional(10.5))
                    .strong(),
            );
            ui.add_space(10.0);

            let (pid_txt, folder_txt, synced_txt) =
                if let Some(ref active) = self.status.active_map.clone().filter(|_| is_connected) {
                    let synced = active
                        .last_synced_at
                        .as_deref()
                        .map(format_local_time)
                        .unwrap_or_else(|| "Never".to_string());
                    (active.place_id.clone(), active.folder_name.clone(), synced)
                } else {
                    ("\u{2014}".to_string(), "\u{2014}".to_string(), "Never".to_string())
                };

            ui.columns(3, |cols| {
                Self::metric_cell(&mut cols[0], "PLACE ID", &pid_txt);
                Self::metric_cell(&mut cols[1], "FOLDER NAME", &folder_txt);
                Self::metric_cell(&mut cols[2], "LAST SYNCED", &synced_txt);
            });
        });

        ui.add_space(14.0);

        // Live Activity Feed Card
        Self::draw_card(ui, |ui| {
            ui.label(
                RichText::new("LIVE ACTIVITY FEED")
                    .color(RED_PRIMARY)
                    .font(FontId::proportional(10.5))
                    .strong(),
            );
            ui.add_space(8.0);

            egui::Frame::new()
                .fill(FEED_BG)
                .stroke(Stroke::new(1.0_f32, Color32::from_rgb(20, 26, 40)))
                .corner_radius(CornerRadius::same(8))
                .inner_margin(egui::Margin::same(12))
                .show(ui, |ui| {
                    ui.set_min_height(210.0);
                    egui::ScrollArea::vertical()
                        .max_height(230.0)
                        .auto_shrink([false, false])
                        .show(ui, |ui| {
                            if self.status.recent_logs.is_empty() {
                                ui.label(
                                    RichText::new("Waiting for sync events...")
                                        .color(TEXT_MUTED)
                                        .monospace()
                                        .size(12.0),
                                );
                            } else {
                                for entry in self.status.recent_logs.iter().rev() {
                                    let ts = format_local_time(&entry.timestamp);
                                    let msg_col = match entry.level.as_str() {
                                        "ok" => GREEN_DOT,
                                        "del" => RED_HOVER,
                                        _ => Color32::from_rgb(96, 165, 250),
                                    };
                                    ui.horizontal(|ui| {
                                        ui.label(
                                            RichText::new(ts)
                                                .color(TEXT_MUTED)
                                                .monospace()
                                                .size(11.5),
                                        );
                                        ui.label(
                                            RichText::new(&entry.message)
                                                .color(msg_col)
                                                .monospace()
                                                .size(11.5),
                                        );
                                    });
                                }
                            }
                        });
                });
        });
    }

    fn metric_cell(ui: &mut egui::Ui, label: &str, value: &str) {
        egui::Frame::new()
            .fill(INNER_BOX_BG)
            .stroke(Stroke::new(1.0_f32, CARD_BORDER))
            .corner_radius(CornerRadius::same(7))
            .inner_margin(egui::Margin::same(12))
            .show(ui, |ui| {
                ui.set_min_width(ui.available_width());
                ui.label(
                    RichText::new(label)
                        .color(TEXT_MUTED)
                        .font(FontId::proportional(10.0))
                        .strong(),
                );
                ui.add_space(4.0);
                ui.label(
                    RichText::new(value)
                        .color(TEXT_PRI)
                        .monospace()
                        .size(13.0)
                        .strong(),
                );
            });
    }

    fn draw_settings(&mut self, ui: &mut egui::Ui) {
        ui.label(
            RichText::new("Settings")
                .color(TEXT_PRI)
                .font(FontId::proportional(22.0))
                .strong(),
        );
        ui.label(
            RichText::new("Configure BloxSync storage directory, sync filters, and window behavior")
                .color(TEXT_MUTED)
                .font(FontId::proportional(12.5)),
        );
        ui.add_space(10.0);
        ui.separator();
        ui.add_space(12.0);

        egui::ScrollArea::vertical().show(ui, |ui| {
            // Storage Directory
            Self::draw_card(ui, |ui| {
                ui.label(
                    RichText::new("STORAGE DIRECTORY")
                        .color(RED_PRIMARY)
                        .font(FontId::proportional(10.5))
                        .strong(),
                );
                ui.add_space(10.0);
                ui.label(RichText::new("Maps Output Directory").color(TEXT_SEC).size(12.0));
                ui.add_space(4.0);
                ui.horizontal(|ui| {
                    let input_w = (ui.available_width() - 120.0).max(160.0);
                    let resp = ui.add_sized(
                        [input_w, 32.0],
                        egui::TextEdit::singleline(&mut self.maps_dir_input),
                    );
                    if resp.changed() {
                        self.settings_dirty = true;
                    }
                    ui.add_space(8.0);
                    if Self::primary_button(ui, "Browse...", 102.0).clicked() && self.browse_rx.is_none()
                    {
                        let (tx, rx) = mpsc::channel();
                        self.browse_rx = Some(rx);
                        std::thread::spawn(move || {
                            let picked = rfd::FileDialog::new()
                                .set_title("Select where you want BloxSync to place your game maps:")
                                .pick_folder();
                            let _ = tx.send(picked);
                        });
                    }
                });
                ui.add_space(6.0);
                ui.label(
                    RichText::new(format!(
                        "Active Target: {}",
                        self.state.config.get_maps_dir().display()
                    ))
                    .color(RED_HOVER)
                    .size(11.5),
                );
            });

            ui.add_space(14.0);

            // Sync Options
            Self::draw_card(ui, |ui| {
                ui.label(
                    RichText::new("SYNC OPTIONS")
                        .color(RED_PRIMARY)
                        .font(FontId::proportional(10.5))
                        .strong(),
                );
                ui.add_space(10.0);

                ui.columns(2, |cols| {
                    if cols[0]
                        .checkbox(&mut self.import_models, "Import 3D Model folders from Workspace")
                        .changed()
                    {
                        self.settings_dirty = true;
                    }
                    cols[0].add_space(6.0);
                    if cols[0]
                        .checkbox(
                            &mut self.import_model_locations,
                            "Save Spatial Coordinates (model.json)",
                        )
                        .changed()
                    {
                        self.settings_dirty = true;
                    }
                    cols[0].add_space(6.0);
                    if cols[0]
                        .checkbox(
                            &mut self.group_duplicates,
                            "Group duplicates into _duplicates_catalog.json",
                        )
                        .changed()
                    {
                        self.settings_dirty = true;
                    }

                    cols[1].label(RichText::new("Duplicate Threshold").color(TEXT_SEC).size(12.0));
                    if cols[1]
                        .add_sized(
                            [cols[1].available_width().min(180.0), 28.0],
                            egui::TextEdit::singleline(&mut self.duplicate_threshold_input),
                        )
                        .changed()
                    {
                        self.settings_dirty = true;
                    }
                    cols[1].add_space(8.0);
                    cols[1].label(
                        RichText::new("Ignored Model Names (comma-separated)")
                            .color(TEXT_SEC)
                            .size(12.0),
                    );
                    if cols[1]
                        .add_sized(
                            [cols[1].available_width(), 28.0],
                            egui::TextEdit::singleline(&mut self.ignored_names_input),
                        )
                        .changed()
                    {
                        self.settings_dirty = true;
                    }
                });
            });

            ui.add_space(14.0);

            // Window Close Behavior
            Self::draw_card(ui, |ui| {
                ui.label(
                    RichText::new("WINDOW CLOSE BEHAVIOR")
                        .color(RED_PRIMARY)
                        .font(FontId::proportional(10.5))
                        .strong(),
                );
                ui.add_space(8.0);
                if ui
                    .radio_value(&mut self.close_action, "ask".to_string(), "Ask me every time")
                    .changed()
                {
                    self.settings_dirty = true;
                }
                if ui
                    .radio_value(
                        &mut self.close_action,
                        "minimize".to_string(),
                        "Minimize to System Tray (keep syncing)",
                    )
                    .changed()
                {
                    self.settings_dirty = true;
                }
                if ui
                    .radio_value(
                        &mut self.close_action,
                        "exit".to_string(),
                        "Exit BloxSync completely",
                    )
                    .changed()
                {
                    self.settings_dirty = true;
                }
                ui.add_space(6.0);
                if ui
                    .checkbox(&mut self.dont_ask_close_action, "Don't ask again when closing")
                    .changed()
                {
                    self.settings_dirty = true;
                }
            });

            ui.add_space(14.0);
            if Self::primary_button(ui, "Save Configuration", 180.0).clicked() {
                self.save_settings();
            }
            ui.add_space(20.0);
        });
    }

    fn draw_maps(&mut self, ui: &mut egui::Ui) {
        ui.label(
            RichText::new("Registered Maps")
                .color(TEXT_PRI)
                .font(FontId::proportional(22.0))
                .strong(),
        );
        ui.label(
            RichText::new("Every Roblox place mapped and isolated in your local workspace")
                .color(TEXT_MUTED)
                .font(FontId::proportional(12.5)),
        );
        ui.add_space(10.0);
        ui.separator();
        ui.add_space(12.0);

        let mut folder_to_open: Option<String> = None;

        Self::draw_card(ui, |ui| {
            ui.label(
                RichText::new("SYNCED PLACES REPOSITORY")
                    .color(RED_PRIMARY)
                    .font(FontId::proportional(10.5))
                    .strong(),
            );
            ui.add_space(10.0);

            if self.maps.maps.is_empty() {
                ui.label(
                    RichText::new("No maps registered yet. Open a place in Roblox Studio to begin.")
                        .color(TEXT_MUTED),
                );
                return;
            }

            let live_set: std::collections::HashSet<&str> = self
                .maps
                .connected_map_keys
                .iter()
                .map(|s| s.as_str())
                .collect();

            let mut entries: Vec<(&String, &bloxsync::map_manager::MapRecord)> =
                self.maps.maps.iter().collect();
            entries.sort_by(|(ka, a), (kb, b)| {
                let key_a = if a.map_key.is_empty() { ka.as_str() } else { a.map_key.as_str() };
                let key_b = if b.map_key.is_empty() { kb.as_str() } else { b.map_key.as_str() };
                let la = live_set.contains(key_a);
                let lb = live_set.contains(key_b);
                lb.cmp(&la).then_with(|| {
                    b.last_synced_at
                        .as_deref()
                        .unwrap_or("")
                        .cmp(a.last_synced_at.as_deref().unwrap_or(""))
                })
            });

            egui::ScrollArea::vertical()
                .max_height(460.0)
                .show(ui, |ui| {
                    egui::Grid::new("maps_grid")
                        .num_columns(5)
                        .spacing([14.0, 10.0])
                        .striped(true)
                        .show(ui, |ui| {
                            for hdr in ["PLACE NAME", "PLACE ID", "FOLDER NAME", "LAST SYNCED", "ACTION"]
                            {
                                ui.label(
                                    RichText::new(hdr)
                                        .color(TEXT_MUTED)
                                        .font(FontId::proportional(10.5))
                                        .strong(),
                                );
                            }
                            ui.end_row();

                            for (id, rec) in entries {
                                let mk = if rec.map_key.is_empty() {
                                    id.as_str()
                                } else {
                                    rec.map_key.as_str()
                                };
                                let is_live = live_set.contains(mk);
                                ui.horizontal(|ui| {
                                    ui.label(
                                        RichText::new(&rec.place_name)
                                            .color(if is_live { GREEN_DOT } else { TEXT_PRI })
                                            .strong(),
                                    );
                                    if is_live {
                                        ui.label(
                                            RichText::new("[LIVE]")
                                                .color(GREEN_DOT)
                                                .font(FontId::proportional(10.5))
                                                .strong(),
                                        );
                                    }
                                });

                                ui.label(
                                    RichText::new(&rec.place_id)
                                        .color(Color32::from_rgb(248, 113, 113))
                                        .monospace()
                                        .size(12.0),
                                );
                                ui.label(
                                    RichText::new(&rec.folder_name)
                                        .color(TEXT_SEC)
                                        .monospace()
                                        .size(11.5),
                                );
                                let sync_str = rec
                                    .last_synced_at
                                    .as_deref()
                                    .map(format_local_datetime)
                                    .unwrap_or_else(|| "Never".to_string());
                                ui.label(RichText::new(sync_str).color(TEXT_MUTED).size(11.5));

                                if Self::ghost_button(ui, "Open", 68.0, 26.0).clicked() {
                                    folder_to_open = Some(rec.folder_name.clone());
                                }
                                ui.end_row();
                            }
                        });
                });
        });

        if let Some(folder) = folder_to_open {
            match self.state.open_folder(false, Some(&folder)) {
                Ok(_) => self.show_toast(format!("Opened {folder}"), true),
                Err((_, msg)) => self.show_toast(msg, false),
            }
        }
    }

    fn draw_close_modal(&mut self, ctx: &egui::Context) {
        if !self.show_close_modal {
            return;
        }
        let mut choice: Option<&str> = None;
        egui::Window::new("Close BloxSync")
            .collapsible(false)
            .resizable(false)
            .anchor(egui::Align2::CENTER_CENTER, Vec2::ZERO)
            .show(ctx, |ui| {
                ui.set_min_width(360.0);
                ui.label(
                    RichText::new("What would you like to do?")
                        .color(TEXT_PRI)
                        .size(14.0)
                        .strong(),
                );
                ui.add_space(6.0);
                ui.label(
                    RichText::new(
                        "Minimizing keeps BloxSync running in your system tray so Studio stays synced.",
                    )
                    .color(TEXT_SEC)
                    .size(12.0),
                );
                ui.add_space(10.0);
                ui.checkbox(&mut self.modal_dont_ask, "Remember my choice (don't ask again)");
                ui.add_space(12.0);
                ui.horizontal(|ui| {
                    if Self::primary_button(ui, "Minimize to Tray", 136.0).clicked() {
                        choice = Some("minimize");
                    }
                    if Self::ghost_button(ui, "Exit BloxSync", 112.0, 34.0).clicked() {
                        choice = Some("exit");
                    }
                    if Self::ghost_button(ui, "Cancel", 80.0, 34.0).clicked() {
                        choice = Some("cancel");
                    }
                });
            });

        if let Some(c) = choice {
            self.show_close_modal = false;
            match c {
                "minimize" => {
                    if self.modal_dont_ask {
                        self.close_action = "minimize".to_string();
                        self.dont_ask_close_action = true;
                        let _ = self.state.update_settings_and_reset(
                            &json!({ "closeAction": "minimize", "dontAskCloseAction": true }),
                            None,
                        );
                    }
                    self.minimize_to_tray(ctx);
                }
                "exit" => {
                    if self.modal_dont_ask {
                        self.close_action = "exit".to_string();
                        self.dont_ask_close_action = true;
                        let _ = self.state.update_settings_and_reset(
                            &json!({ "closeAction": "exit", "dontAskCloseAction": true }),
                            None,
                        );
                    }
                    self.trigger_exit(ctx);
                }
                _ => {}
            }
        }
    }

    fn draw_toast(&mut self, ctx: &egui::Context) {
        let Some(ref t) = self.toast else {
            return;
        };
        if Instant::now() >= t.expires_at {
            self.toast = None;
            return;
        }
        let col = if t.ok { GREEN_DOT } else { RED_HOVER };
        egui::Area::new(egui::Id::new("toast_area"))
            .anchor(egui::Align2::RIGHT_BOTTOM, Vec2::new(-22.0, -22.0))
            .show(ctx, |ui| {
                egui::Frame::new()
                    .fill(CARD_BG)
                    .stroke(Stroke::new(1.2_f32, col))
                    .corner_radius(CornerRadius::same(8))
                    .inner_margin(egui::Margin::symmetric(16, 10))
                    .show(ui, |ui| {
                        ui.label(RichText::new(&t.message).color(col).strong().size(12.5));
                    });
            });
    }
}

impl eframe::App for BloxSyncGuiApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        if self.force_exit.load(Ordering::Relaxed) {
            self.trigger_exit(ctx);
            return;
        }

        if ctx.input(|i| i.viewport().close_requested()) {
            self.handle_close_requested(ctx);
        }

        // Poll folder picker result if open
        let picked_path = self.browse_rx.as_ref().and_then(|rx| rx.try_recv().ok());
        if let Some(opt_path) = picked_path {
            self.browse_rx = None;
            if let Some(p) = opt_path {
                let s = p.to_string_lossy().into_owned();
                self.maps_dir_input = s.clone();
                match self
                    .state
                    .update_settings_and_reset(&json!({ "mapsDir": s }), None)
                {
                    Ok(_) => {
                        self.settings_dirty = false;
                        self.status = self.state.status_snapshot();
                        self.maps = self.state.maps_snapshot();
                        self.show_toast("Maps folder updated.", true);
                    }
                    Err(err) => {
                        self.show_toast(format!("Failed to update folder: {err}"), false);
                    }
                }
            } else {
                self.show_toast("Folder selection cancelled.", false);
            }
        }

        // Refresh live snapshots periodically
        if self.last_refresh.elapsed() >= Duration::from_millis(500) {
            self.status = self.state.status_snapshot();
            if self.active_tab == Tab::Maps {
                self.maps = self.state.maps_snapshot();
            }
            self.last_refresh = Instant::now();
        }

        self.draw_sidebar(ctx);

        egui::CentralPanel::default()
            .frame(
                egui::Frame::new()
                    .fill(BG)
                    .inner_margin(egui::Margin::same(24)),
            )
            .show(ctx, |ui| match self.active_tab {
                Tab::Dashboard => self.draw_dashboard(ui),
                Tab::Settings => self.draw_settings(ui),
                Tab::Maps => self.draw_maps(ui),
            });

        self.draw_close_modal(ctx);
        self.draw_toast(ctx);

        // Animate beacon smoothly while visible (~20 FPS idle)
        if !self.is_hidden_to_tray.load(Ordering::Relaxed) {
            ctx.request_repaint_after(Duration::from_millis(50));
        }
    }
}

fn load_logo_texture(ctx: &egui::Context) -> Option<egui::TextureHandle> {
    let img = image::load_from_memory(dashboard::get_logo_png()).ok()?.to_rgba8();
    let size = [img.width() as usize, img.height() as usize];
    let color_img = egui::ColorImage::from_rgba_unmultiplied(size, img.as_raw());
    Some(ctx.load_texture("bloxsync_logo", color_img, egui::TextureOptions::LINEAR))
}

fn load_window_icon() -> Option<egui::IconData> {
    let img = image::load_from_memory(dashboard::get_logo_png()).ok()?.to_rgba8();
    let (w, h) = (img.width(), img.height());
    Some(egui::IconData {
        rgba: img.into_raw(),
        width: w,
        height: h,
    })
}

fn load_tray_icon() -> Option<tray_icon::Icon> {
    let img = image::load_from_memory(dashboard::get_logo_png()).ok()?.to_rgba8();
    let (w, h) = (img.width(), img.height());
    tray_icon::Icon::from_rgba(img.into_raw(), w, h).ok()
}

fn setup_tray_icon(
    ctx: egui::Context,
    state: Arc<AppState>,
    force_exit: Arc<AtomicBool>,
    is_hidden_to_tray: Arc<AtomicBool>,
    shutdown_flag: Arc<AtomicBool>,
    server_shutdown_tx: Arc<Mutex<Option<tokio::sync::watch::Sender<bool>>>>,
) -> Option<TrayIcon> {
    let menu = Menu::new();
    let item_open = MenuItem::new("Open BloxSync", true, None);
    let item_folder = MenuItem::new("Open Map Folder", true, None);
    let item_reinstall = MenuItem::new("Reinstall Studio Plugin", true, None);
    let item_exit = MenuItem::new("Exit BloxSync", true, None);

    let open_id = item_open.id().clone();
    let folder_id = item_folder.id().clone();
    let reinstall_id = item_reinstall.id().clone();
    let exit_id = item_exit.id().clone();

    let _ = menu.append(&item_open);
    let _ = menu.append(&PredefinedMenuItem::separator());
    let _ = menu.append(&item_folder);
    let _ = menu.append(&item_reinstall);
    let _ = menu.append(&PredefinedMenuItem::separator());
    let _ = menu.append(&item_exit);

    let mut builder = TrayIconBuilder::new()
        .with_tooltip("BloxSync - Roblox Studio Bridge")
        .with_menu(Box::new(menu));
    if let Some(icon) = load_tray_icon() {
        builder = builder.with_icon(icon);
    }

    let tray = builder.build().ok()?;

    let ctx_tray = ctx.clone();
    let hidden_tray = Arc::clone(&is_hidden_to_tray);
    TrayIconEvent::set_event_handler(Some(move |event: TrayIconEvent| {
        if let TrayIconEvent::DoubleClick {
            button: MouseButton::Left,
            ..
        }
        | TrayIconEvent::Click {
            button: MouseButton::Left,
            button_state: MouseButtonState::Up,
            ..
        } = event
        {
            hidden_tray.store(false, Ordering::Relaxed);
            ctx_tray.send_viewport_cmd(egui::ViewportCommand::Visible(true));
            ctx_tray.send_viewport_cmd(egui::ViewportCommand::Minimized(false));
            ctx_tray.send_viewport_cmd(egui::ViewportCommand::Focus);
            ctx_tray.request_repaint();
        }
    }));

    MenuEvent::set_event_handler(Some(move |event: MenuEvent| {
        if event.id == open_id {
            is_hidden_to_tray.store(false, Ordering::Relaxed);
            ctx.send_viewport_cmd(egui::ViewportCommand::Visible(true));
            ctx.send_viewport_cmd(egui::ViewportCommand::Minimized(false));
            ctx.send_viewport_cmd(egui::ViewportCommand::Focus);
            ctx.request_repaint();
        } else if event.id == folder_id {
            let _ = state.open_folder(false, None);
        } else if event.id == reinstall_id {
            let _ = state.reinstall_plugin();
            ctx.request_repaint();
        } else if event.id == exit_id {
            force_exit.store(true, Ordering::Relaxed);
            shutdown_flag.store(true, Ordering::Relaxed);
            if let Some(ref tx) = *server_shutdown_tx.lock().unwrap() {
                let _ = tx.send(true);
            }
            ctx.send_viewport_cmd(egui::ViewportCommand::Visible(true));
            ctx.send_viewport_cmd(egui::ViewportCommand::Close);
            ctx.request_repaint();
        }
    }));

    Some(tray)
}

fn format_local_time(iso: &str) -> String {
    DateTime::parse_from_rfc3339(iso)
        .map(|dt| dt.with_timezone(&Local).format("%H:%M:%S").to_string())
        .unwrap_or_else(|_| iso.to_string())
}

fn format_local_datetime(iso: &str) -> String {
    DateTime::parse_from_rfc3339(iso)
        .map(|dt| dt.with_timezone(&Local).format("%m/%d %H:%M").to_string())
        .unwrap_or_else(|_| iso.to_string())
}

fn main() {
    #[cfg(windows)]
    let _single_instance = match SingleInstanceGuard::acquire_or_notify() {
        Some(g) => g,
        None => return,
    };

    let package_dir = ConfigManager::detect_package_dir();
    let config = Arc::new(ConfigManager::from_env(package_dir));
    let port = config.get_port();
    let state = AppState::new(Arc::clone(&config));

    let server_error: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));
    let shutdown_flag = Arc::new(AtomicBool::new(false));
    let server_shutdown_tx: Arc<Mutex<Option<tokio::sync::watch::Sender<bool>>>> =
        Arc::new(Mutex::new(None));

    // Spawn in-process Tokio sync server thread
    let srv_state = Arc::clone(&state);
    let srv_err = Arc::clone(&server_error);
    let srv_flag = Arc::clone(&shutdown_flag);
    let srv_handle = std::thread::Builder::new()
        .name("bloxsync-server".to_string())
        .spawn(move || {
            let rt = tokio::runtime::Builder::new_multi_thread()
                .enable_all()
                .build()
                .expect("failed to build tokio runtime");

            rt.block_on(async move {
                match server::start_server(Arc::clone(&srv_state), port, true).await {
                    Ok(running) => {
                        while !srv_flag.load(Ordering::Relaxed) {
                            tokio::time::sleep(Duration::from_millis(100)).await;
                        }
                        running.shutdown().await;
                    }
                    Err(err) => {
                        *srv_err.lock().unwrap() = Some(err.to_string());
                        srv_state.push_activity("del", &format!("Server bind failed: {err}"));
                    }
                }
            });
        })
        .expect("failed to spawn server thread");

    let mut viewport = egui::ViewportBuilder::default()
        .with_title("BloxSync \u{2022} Roblox Studio Synchronization Bridge")
        .with_inner_size([980.0, 640.0])
        .with_min_inner_size([820.0, 540.0]);
    if let Some(icon) = load_window_icon() {
        viewport = viewport.with_icon(Arc::new(icon));
    }

    let options = eframe::NativeOptions {
        viewport,
        ..Default::default()
    };

    let ui_state = Arc::clone(&state);
    let ui_err = Arc::clone(&server_error);
    let ui_flag = Arc::clone(&shutdown_flag);
    let ui_tx = Arc::clone(&server_shutdown_tx);

    let _ = eframe::run_native(
        "BloxSync",
        options,
        Box::new(move |cc| {
            Ok(Box::new(BloxSyncGuiApp::new(
                cc, ui_state, ui_err, ui_flag, ui_tx,
            )))
        }),
    );

    shutdown_flag.store(true, Ordering::Relaxed);
    let _ = srv_handle.join();
}
