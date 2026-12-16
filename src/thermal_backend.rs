use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

fn read(path: &Path) -> Option<String> {
    fs::read_to_string(path).ok().map(|s| s.trim().to_string())
}

fn sensor_temperature(directory: &Path, prefer_package: bool) -> Option<i32> {
    let mut values = Vec::new();
    let entries = fs::read_dir(directory).ok()?;
    for entry in entries.flatten() {
        let path = entry.path();
        let filename = path.file_name()?.to_str()?;
        if !filename.starts_with("temp") || !filename.ends_with("_input") {
            continue;
        }
        let Some(raw) = read(&path).and_then(|s| s.parse::<i32>().ok()) else { continue };
        if !(0..=150_000).contains(&raw) {
            continue;
        }
        let label_path = path.with_file_name(filename.replace("_input", "_label"));
        let label = read(&label_path).unwrap_or_default().to_lowercase();
        values.push((raw / 1000, label));
    }
    if prefer_package {
        if let Some((temperature, _)) = values.iter().find(|(_, label)| {
            label.contains("package") || label.contains("tctl") || label.contains("tdie")
        }) {
            return Some(*temperature);
        }
    }
    values.into_iter().map(|(temperature, _)| temperature).max()
}

fn hwmon_directories() -> Vec<PathBuf> {
    fs::read_dir("/sys/class/hwmon")
        .into_iter()
        .flatten()
        .flatten()
        .map(|entry| entry.path())
        .collect()
}

fn find_sensor(names: &[&str], prefer_package: bool) -> Option<i32> {
    let mut matches = Vec::new();
    for directory in hwmon_directories() {
        let Some(name) = read(&directory.join("name")) else { continue };
        let name = name.to_lowercase();
        if names.iter().any(|candidate| name.contains(candidate)) {
            if let Some(temperature) = sensor_temperature(&directory, prefer_package) {
                matches.push(temperature);
            }
        }
    }
    matches.into_iter().max()
}

fn thermal_zone_cpu() -> Option<i32> {
    let entries = fs::read_dir("/sys/class/thermal").ok()?;
    for entry in entries.flatten() {
        let directory = entry.path();
        let kind = read(&directory.join("type")).unwrap_or_default().to_lowercase();
        if kind.contains("cpu") || kind.contains("package") || kind.contains("soc") {
            if let Some(raw) = read(&directory.join("temp")).and_then(|s| s.parse::<i32>().ok()) {
                if (0..=150_000).contains(&raw) { return Some(raw / 1000); }
            }
        }
    }
    None
}

fn nvidia_smi_temperature() -> Option<i32> {
    let output = Command::new("nvidia-smi")
        .args(["--query-gpu=temperature.gpu", "--format=csv,noheader,nounits"])
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    String::from_utf8_lossy(&output.stdout)
        .lines()
        .filter_map(|line| line.trim().parse::<i32>().ok())
        .max()
}

fn main() {
    let cpu = find_sensor(&["coretemp", "k10temp", "zenpower", "cpu_thermal", "cpu-thermal"], true)
        .or_else(thermal_zone_cpu);
    let gpu = find_sensor(&["amdgpu", "nvidia", "nouveau", "i915", "xe", "gpu"], false)
        .or_else(nvidia_smi_temperature);
    let cpu_json = cpu.map_or("null".to_string(), |value| value.to_string());
    let gpu_json = gpu.map_or("null".to_string(), |value| value.to_string());
    println!("{{\"cpu\":{},\"gpu\":{}}}", cpu_json, gpu_json);
}
