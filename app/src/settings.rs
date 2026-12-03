use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AvailableWidget {
    pub id: String,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub category: String,
    #[serde(default)]
    pub source: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct IslandWidgetConfig {
    pub id: String,
    #[serde(default = "default_true")]
    pub enabled: bool,
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LumaniaSettings {
    #[serde(rename = "borderThickness")]
    pub border_thickness: u32,

    #[serde(rename = "dynamicWallpaperColor")]
    pub dynamic_wallpaper_color: bool,

    #[serde(rename = "wallpaperColorMode")]
    pub wallpaper_color_mode: String,

    #[serde(rename = "borderColor")]
    pub border_color: String,

    #[serde(rename = "cornerStyle")]
    pub corner_style: String,

    #[serde(rename = "cornerRadius")]
    pub corner_radius: u32,

    #[serde(rename = "islandBodyWidth")]
    pub island_body_width: u32,

    #[serde(rename = "showNowPlaying", default = "default_true")]
    pub show_now_playing: bool,

    #[serde(rename = "islandWidgets", default)]
    pub island_widgets: Vec<IslandWidgetConfig>,

    #[serde(rename = "wallpaperInstantSwitch")]
    pub wallpaper_instant_switch: bool,

    #[serde(rename = "wallpaperMaxVisibleThumbs")]
    pub wallpaper_max_visible_thumbs: u32,
}

impl Default for LumaniaSettings {
    fn default() -> Self {
        Self {
            border_thickness: 5,
            dynamic_wallpaper_color: true,
            wallpaper_color_mode: "accent".into(),
            border_color: "#ba5f58".into(),
            corner_style: "squircle".into(),
            corner_radius: 16,
            island_body_width: 206,
            show_now_playing: true,
            island_widgets: Vec::new(),
            wallpaper_instant_switch: false,
            wallpaper_max_visible_thumbs: 4,
        }
    }
}

impl LumaniaSettings {
    pub fn config_path() -> PathBuf {
        let home = env::var("HOME").unwrap_or_else(|_| "/home/rover".into());
        PathBuf::from(home).join(".config/omarchy/lumania.json")
    }

    pub fn load() -> Self {
        let path = Self::config_path();
        if path.exists() {
            if let Ok(content) = fs::read_to_string(&path) {
                if let Ok(settings) = serde_json::from_str::<LumaniaSettings>(&content) {
                    return settings;
                }
            }
        }
        Self::default()
    }

    pub fn save(&self) -> Result<(), String> {
        let path = Self::config_path();
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let json = serde_json::to_string_pretty(self)
            .map_err(|e| format!("Serialization error: {}", e))?;
        fs::write(&path, json).map_err(|e| format!("Failed to write config: {}", e))?;
        Ok(())
    }

    pub fn restart_shell() -> Result<String, String> {
        let output = Command::new("omarchy")
            .args(["restart", "shell"])
            .output()
            .map_err(|e| format!("Failed to run omarchy restart shell: {}", e))?;

        if output.status.success() {
            Ok("Lumania shell restarted successfully".into())
        } else {
            Err(String::from_utf8_lossy(&output.stderr).to_string())
        }
    }

    pub fn toggle_island_widget(&mut self, id: &str) {
        if let Some(entry) = self.island_widgets.iter_mut().find(|w| w.id == id) {
            entry.enabled = !entry.enabled;
        } else {
            self.island_widgets.push(IslandWidgetConfig {
                id: id.to_string(),
                enabled: true,
            });
        }
    }

    pub fn move_island_widget(&mut self, id: &str, delta: isize) {
        let Some(idx) = self.island_widgets.iter().position(|w| w.id == id) else {
            return;
        };
        let target = idx as isize + delta;
        if target < 0 || target >= self.island_widgets.len() as isize {
            return;
        }
        self.island_widgets.swap(idx, target as usize);
    }
}

fn scan_manifest_dir(dir: &Path, source: &str, out: &mut Vec<AvailableWidget>, seen: &mut HashSet<String>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_dir() {
            continue;
        }
        let manifest_path = path.join("manifest.json");
        let Ok(raw) = fs::read_to_string(&manifest_path) else {
            continue;
        };
        let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) else {
            continue;
        };
        let is_bar_widget = v
            .get("kinds")
            .and_then(|k| k.as_array())
            .map(|arr| arr.iter().any(|x| x.as_str() == Some("bar-widget")))
            .unwrap_or(false);
        let has_local_qml = source == "lumania-widget" && path.join("Widget.qml").is_file();
        if !is_bar_widget && !has_local_qml {
            continue;
        }
        let id = v
            .get("id")
            .and_then(|s| s.as_str())
            .map(|s| s.to_string())
            .unwrap_or_else(|| entry.file_name().to_string_lossy().to_string());
        if id == "lumania.island" || seen.contains(&id) {
            continue;
        }
        let bw = v.get("barWidget");
        let title = bw
            .and_then(|b| b.get("displayName"))
            .and_then(|s| s.as_str())
            .or_else(|| v.get("name").and_then(|s| s.as_str()))
            .unwrap_or(&id)
            .to_string();
        let description = bw
            .and_then(|b| b.get("description"))
            .and_then(|s| s.as_str())
            .or_else(|| v.get("description").and_then(|s| s.as_str()))
            .unwrap_or("")
            .to_string();
        let category = bw
            .and_then(|b| b.get("category"))
            .and_then(|s| s.as_str())
            .or_else(|| v.get("category").and_then(|s| s.as_str()))
            .unwrap_or("Bar Widget")
            .to_string();
        seen.insert(id.clone());
        out.push(AvailableWidget {
            id,
            title,
            description,
            category,
            source: source.to_string(),
        });
    }
}

pub fn discover_available_widgets() -> Vec<AvailableWidget> {
    let home = env::var("HOME").unwrap_or_else(|_| "/home/rover".into());
    let mut out = Vec::new();
    let mut seen = HashSet::new();

    // Prefer live snapshot written by IslandBar.qml (includes built-in bar widgets like omarchy.weather)
    let cache_path = PathBuf::from(&home).join(".cache/lumania/available-widgets.json");
    if let Ok(raw) = fs::read_to_string(&cache_path) {
        if let Ok(cached) = serde_json::from_str::<Vec<AvailableWidget>>(&raw) {
            for w in cached {
                if w.id != "lumania.island" && seen.insert(w.id.clone()) {
                    out.push(w);
                }
            }
        }
    }

    // Also scan user Omarchy plugins, system Omarchy plugins, and local lumania-widgets
    scan_manifest_dir(
        &PathBuf::from(&home).join(".config/omarchy/plugins"),
        "omarchy",
        &mut out,
        &mut seen,
    );
    scan_manifest_dir(
        Path::new("/usr/share/omarchy/shell/plugins"),
        "omarchy",
        &mut out,
        &mut seen,
    );
    scan_manifest_dir(
        &PathBuf::from(&home).join(".config/omarchy/lumania-widgets"),
        "lumania-widget",
        &mut out,
        &mut seen,
    );

    out.sort_by(|a, b| a.title.to_lowercase().cmp(&b.title.to_lowercase()));
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn legacy_json_deserializes_with_defaults() {
        let legacy = r##"{
            "borderThickness": 6,
            "dynamicWallpaperColor": true,
            "wallpaperColorMode": "accent",
            "borderColor": "#ba5f58",
            "cornerStyle": "squircle",
            "cornerRadius": 16,
            "islandBodyWidth": 206,
            "wallpaperInstantSwitch": false,
            "wallpaperMaxVisibleThumbs": 4
        }"##;
        let parsed: LumaniaSettings = serde_json::from_str(legacy).expect("legacy json should parse");
        assert!(parsed.show_now_playing);
        assert!(parsed.island_widgets.is_empty());
    }

    #[test]
    fn toggle_and_reorder_island_widgets() {
        let mut s = LumaniaSettings::default();
        s.toggle_island_widget("omarchy.weather");
        s.toggle_island_widget("shaun.plugin-updater");
        assert_eq!(s.island_widgets.len(), 2);
        assert!(s.island_widgets[0].enabled);

        s.move_island_widget("shaun.plugin-updater", -1);
        assert_eq!(s.island_widgets[0].id, "shaun.plugin-updater");
        assert_eq!(s.island_widgets[1].id, "omarchy.weather");

        s.toggle_island_widget("shaun.plugin-updater");
        assert!(!s.island_widgets[0].enabled);
    }
}
