mod crypto_backup;
mod group_thread;
mod group_engine;
mod manager;
mod models;
mod muse_scripts;
mod proxy_relay;
mod relay;
mod updater;
mod usage;

use manager::AppManager;
use serde_json::Value;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use tauri::menu::{MenuBuilder, MenuItemBuilder};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, LogicalPosition, LogicalSize, Manager, State};

static QUIT_REQUESTED: AtomicBool = AtomicBool::new(false);

#[tauri::command]
async fn muse_dispatch(
  app: AppHandle,
  mgr: State<'_, Arc<AppManager>>,
  webview: tauri::Webview,
  method: String,
  args: Vec<Value>,
) -> Result<Value, String> {
  if webview.label() != "manager" {
    return Err("仅主管理视图可调用本地桥接".into());
  }
  mgr.dispatch(&app, &method, args).await
}

fn toggle_main_window(app: &AppHandle) {
  if let Some(win) = app.get_window("main") {
    if win.is_visible().unwrap_or(false) && win.is_focused().unwrap_or(false) {
      let _ = win.hide();
    } else {
      let _ = win.unminimize();
      let _ = win.show();
      let _ = win.set_focus();
    }
  }
}

pub fn run() {
  let app_version = env!("CARGO_PKG_VERSION").to_string();
  let mgr = Arc::new(AppManager::new(&app_version));

  tauri::Builder::default()
    .plugin(tauri_plugin_notification::init())
    .manage(Arc::clone(&mgr))
    .setup(move |app| {
      let show_item = MenuItemBuilder::with_id("tray_toggle", "显示 / 隐藏 Muse Switcher").build(app)?;
      let upd_item = MenuItemBuilder::with_id("tray_update", "检查更新…").build(app)?;
      let quit_item = MenuItemBuilder::with_id("tray_quit", "退出 Muse Switcher").build(app)?;
      let tray_menu = MenuBuilder::new(app)
        .item(&show_item)
        .item(&upd_item)
        .separator()
        .item(&quit_item)
        .build()?;

      let mgr_tray = Arc::clone(&mgr);
      let mut tray_builder = TrayIconBuilder::new()
        .tooltip("Muse Switcher")
        .menu(&tray_menu)
        .on_menu_event(move |app_handle, ev| match ev.id().as_ref() {
          "tray_toggle" => toggle_main_window(app_handle),
          "tray_update" => {
            let m = Arc::clone(&mgr_tray);
            let a = app_handle.clone();
            tauri::async_runtime::spawn(async move {
              let _ = m.perform_update_check(&a, false).await;
            });
          }
          "tray_quit" => {
            QUIT_REQUESTED.store(true, Ordering::SeqCst);
            app_handle.exit(0);
          }
          _ => {}
        })
        .on_tray_icon_event(|tray, event| {
          if let TrayIconEvent::Click {
            button: MouseButton::Left,
            button_state: MouseButtonState::Up,
            ..
          } = event
          {
            toggle_main_window(tray.app_handle());
          }
        });
      if let Some(icon) = app.default_window_icon() {
        tray_builder = tray_builder.icon(icon.clone());
      }
      let _ = tray_builder.build(app)?;

      let main_window = tauri::window::WindowBuilder::new(app, "main")
        .title("Muse Switcher")
        .inner_size(1360.0, 880.0)
        .min_inner_size(980.0, 640.0)
        .build()?;

      if let Some(saved) = mgr.saved_window_bounds_sync() {
        let w = saved.width.max(980);
        let h = saved.height.max(640);
        let visible_on_monitor = main_window
          .available_monitors()
          .ok()
          .map(|mons| {
            mons.iter().any(|mon| {
              let mp = mon.position();
              let ms = mon.size();
              let mx1 = mp.x;
              let my1 = mp.y;
              let mx2 = mp.x.saturating_add(ms.width as i32);
              let my2 = mp.y.saturating_add(ms.height as i32);
              let wx1 = saved.x;
              let wy1 = saved.y;
              let wx2 = saved.x.saturating_add(w as i32);
              let wy2 = saved.y.saturating_add(h as i32);
              let overlap_w = wx2.min(mx2) - wx1.max(mx1);
              let overlap_h = wy2.min(my2) - wy1.max(my1);
              overlap_w >= 120 && overlap_h >= 80
            })
          })
          .unwrap_or(false);
        let _ = main_window.set_size(tauri::PhysicalSize::new(w, h));
        if visible_on_monitor {
          let _ = main_window.set_position(tauri::PhysicalPosition::new(saved.x, saved.y));
        }
        if saved.maximized {
          let _ = main_window.maximize();
        }
      }

      let init_scale = main_window.scale_factor().unwrap_or(1.0);
      let init_phys = main_window
        .inner_size()
        .unwrap_or(tauri::PhysicalSize::new(1360, 880));
      let init_w = (init_phys.width as f64 / init_scale).max(980.0);
      let init_h = (init_phys.height as f64 / init_scale).max(640.0);

      let manager_builder =
        tauri::webview::WebviewBuilder::new("manager", tauri::WebviewUrl::App("index.html".into()))
          .disable_drag_drop_handler()
          .on_navigation(|url| {
            url.scheme() == "tauri"
              || url.domain() == Some("tauri.localhost")
              || (cfg!(dev) && url.host_str() == Some("localhost"))
          });

      let _manager_wv = main_window.add_child(
        manager_builder,
        LogicalPosition::new(0.0, 0.0),
        LogicalSize::new(init_w, init_h),
      )?;

      let app_for_ev = app.handle().clone();
      let mgr_for_ev = Arc::clone(&mgr);
      main_window.on_window_event(move |event| match event {
        tauri::WindowEvent::Resized(_)
        | tauri::WindowEvent::Moved(_)
        | tauri::WindowEvent::ScaleFactorChanged { .. } => {
          let a = app_for_ev.clone();
          let m = Arc::clone(&mgr_for_ev);
          tauri::async_runtime::spawn(async move {
            m.recompute_bounds(&a).await;
            m.save_window_bounds_from_window(&a, false).await;
          });
        }
        tauri::WindowEvent::CloseRequested { api, .. } => {
          mgr_for_ev.flush_window_bounds_sync(&app_for_ev);
          if !QUIT_REQUESTED.load(Ordering::SeqCst) {
            let minimize = mgr_for_ev.minimize_to_tray_enabled_fast();
            if minimize {
              api.prevent_close();
              if let Some(win) = app_for_ev.get_window("main") {
                let _ = win.hide();
              }
            }
          }
        }
        _ => {}
      });

      let app_boot = app.handle().clone();
      let mgr_boot = Arc::clone(&mgr);
      tauri::async_runtime::spawn(async move {
        mgr_boot.run_startup_tasks(&app_boot).await;
      });

      Ok(())
    })
    .invoke_handler(tauri::generate_handler![muse_dispatch])
    .build(tauri::generate_context!())
    .expect("error while building Muse Switcher Windows app")
    .run(|_, _| {});
}
