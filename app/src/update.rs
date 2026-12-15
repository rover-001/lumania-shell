use serde::Deserialize;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

pub const EXPECTED_PLUGIN_ID: &str = "lumania.island";
pub const EXPECTED_REPO_HTTPS: &str = "https://github.com/rover-001/lumania-shell.git";
const ALLOWED_ORIGIN_URLS: &[&str] = &[
    "https://github.com/rover-001/lumania-shell.git",
    "https://github.com/rover-001/lumania-shell",
    "git@github.com:rover-001/lumania-shell.git",
    "git@github.com:rover-001/lumania-shell",
    "ssh://git@github.com/rover-001/lumania-shell.git",
];

#[derive(Debug, Clone, Deserialize)]
#[allow(dead_code)]
pub struct Manifest {
    pub id: Option<String>,
    pub name: String,
    pub version: String,
    pub description: String,
}

#[derive(Debug, Clone, PartialEq)]
#[allow(dead_code)]
pub enum UpdateStatus {
    Idle,
    Checking,
    UpToDate,
    UpdateAvailable(usize),
    DirtyWorktree,
    Updating,
    Success(String),
    Failed(String),
}

#[derive(Debug, Clone)]
pub struct UpdateManager {
    pub project_dir: PathBuf,
    pub current_version: String,
    pub current_commit: String,
    pub commit_message: String,
    pub pending_commit: Option<String>,
    pub status: UpdateStatus,
    pub logs: Vec<String>,
}

impl UpdateManager {
    pub fn new() -> Self {
        let project_dir = Self::find_project_dir();
        let (version, _) = Self::read_manifest(&project_dir);
        let commit = Self::run_git(&project_dir, &["rev-parse", "--short", "HEAD"])
            .unwrap_or_else(|_| "unknown".into());
        let message = Self::run_git(&project_dir, &["log", "-1", "--pretty=%s"])
            .unwrap_or_else(|_| "Lumania Shell release".into());

        Self {
            project_dir,
            current_version: version,
            current_commit: commit.trim().to_string(),
            commit_message: message.trim().to_string(),
            pending_commit: None,
            status: UpdateStatus::Idle,
            logs: Vec::new(),
        }
    }

    pub fn is_valid_commit_sha(sha: &str) -> bool {
        let s = sha.trim();
        s.len() == 40 && s.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
    }

    pub fn is_allowed_origin_url(url: &str) -> bool {
        let normalized = url.trim().trim_end_matches('/');
        ALLOWED_ORIGIN_URLS.contains(&normalized)
    }

    pub fn verify_checkout(dir: &Path) -> Result<PathBuf, String> {
        let canon = fs::canonicalize(dir)
            .map_err(|e| format!("Checkout path unavailable: {}", e))?;

        let manifest_path = canon.join("manifest.json");
        let content = fs::read_to_string(&manifest_path)
            .map_err(|_| "Missing manifest.json in checkout".to_string())?;
        let manifest: Manifest = serde_json::from_str(&content)
            .map_err(|e| format!("Invalid manifest.json: {}", e))?;
        if manifest.id.as_deref() != Some(EXPECTED_PLUGIN_ID) {
            return Err(format!(
                "Unexpected plugin id in manifest.json (expected '{}')",
                EXPECTED_PLUGIN_ID
            ));
        }

        if !canon.join("qml/DynamicIsland.qml").exists() && !canon.join("DynamicIsland.qml").exists()
        {
            return Err("Checkout is missing DynamicIsland.qml".into());
        }

        let toplevel_raw = Self::run_git(&canon, &["rev-parse", "--show-toplevel"])
            .map_err(|e| format!("Checkout is not a git repository: {}", e.trim()))?;
        let toplevel = fs::canonicalize(toplevel_raw.trim())
            .map_err(|e| format!("Could not resolve git toplevel: {}", e))?;
        if toplevel != canon {
            return Err("Checkout path does not match git repository root".into());
        }

        let origin_url = Self::run_git(&canon, &["remote", "get-url", "origin"])
            .map_err(|_| "Repository is missing 'origin' remote".to_string())?;
        if !Self::is_allowed_origin_url(&origin_url) {
            return Err(format!(
                "Unexpected origin remote '{}' (expected {})",
                origin_url.trim(),
                EXPECTED_REPO_HTTPS
            ));
        }

        Ok(canon)
    }

    pub fn find_project_dir() -> PathBuf {
        let home = env::var("HOME").unwrap_or_else(|_| "/home/rover".into());
        let candidates = [
            PathBuf::from(format!("{}/.config/omarchy/plugins/lumania.island", home)),
            PathBuf::from(format!("{}/Projects/lumania shell", home)),
        ];

        for c in &candidates {
            if let Ok(verified) = Self::verify_checkout(c) {
                return verified;
            }
        }
        candidates[0].clone()
    }

    pub fn read_manifest(dir: &PathBuf) -> (String, String) {
        let path = dir.join("manifest.json");
        if let Ok(content) = fs::read_to_string(path) {
            if let Ok(manifest) = serde_json::from_str::<Manifest>(&content) {
                return (manifest.version, manifest.name);
            }
        }
        ("0.1.1".into(), "Lumania Island".into())
    }

    pub fn check_for_updates(&mut self) {
        self.status = UpdateStatus::Checking;
        self.pending_commit = None;
        self.logs.push("Verifying checkout authenticity...".into());

        if let Err(e) = Self::verify_checkout(&self.project_dir) {
            self.logs.push(format!("Verification failed: {}", e));
            self.status = UpdateStatus::Failed(format!("Unverified checkout: {}", e));
            return;
        }

        // Note local modifications
        if let Ok(status_out) = Self::run_git(&self.project_dir, &["status", "--porcelain"]) {
            if !status_out.trim().is_empty() {
                self.logs.push("Local modifications detected in workspace.".into());
            }
        }

        // Fetch strictly from the expected upstream HTTPS URL without running hooks or tags
        self.logs.push(format!("Fetching refs/heads/main from {}...", EXPECTED_REPO_HTTPS));
        if let Err(e) = Self::run_git(
            &self.project_dir,
            &[
                "fetch",
                "--quiet",
                "--no-tags",
                "--",
                EXPECTED_REPO_HTTPS,
                "refs/heads/main",
            ],
        ) {
            self.status = UpdateStatus::Failed(format!("Fetch failed: {}", e.trim()));
            return;
        }

        let target_sha = match Self::run_git(&self.project_dir, &["rev-parse", "--verify", "FETCH_HEAD^{commit}"]) {
            Ok(out) => out.trim().to_string(),
            Err(e) => {
                self.status = UpdateStatus::Failed(format!("Could not resolve fetched commit: {}", e.trim()));
                return;
            }
        };

        if !Self::is_valid_commit_sha(&target_sha) {
            self.status = UpdateStatus::Failed("Fetched commit hash is invalid".into());
            return;
        }

        if Self::run_git(
            &self.project_dir,
            &["merge-base", "--is-ancestor", "HEAD", &target_sha],
        )
        .is_err()
        {
            self.status = UpdateStatus::Failed(
                "Remote history diverged from HEAD; refusing non-fast-forward update.".into(),
            );
            return;
        }

        let range = format!("HEAD..{}", target_sha);
        let behind_count = match Self::run_git(&self.project_dir, &["rev-list", "--count", &range]) {
            Ok(s) => match s.trim().parse::<usize>() {
                Ok(n) => n,
                Err(_) => {
                    self.status = UpdateStatus::Failed("Could not parse commit count".into());
                    return;
                }
            },
            Err(e) => {
                self.status = UpdateStatus::Failed(format!("Could not compare versions: {}", e.trim()));
                return;
            }
        };

        if behind_count > 0 {
            self.pending_commit = Some(target_sha.clone());
            self.status = UpdateStatus::UpdateAvailable(behind_count);
            self.logs.push(format!(
                "Found {} new commit(s); pinned target {}.",
                behind_count,
                &target_sha[..12]
            ));
        } else {
            self.status = UpdateStatus::UpToDate;
            self.logs.push("Lumania Shell is up to date.".into());
        }
    }

    pub fn perform_update(&mut self) {
        self.status = UpdateStatus::Updating;
        self.logs.push("Starting Lumania Shell update...".into());

        let target_sha = match self.pending_commit.clone() {
            Some(sha) if Self::is_valid_commit_sha(&sha) => sha,
            _ => {
                self.status = UpdateStatus::Failed(
                    "No verified target commit pinned. Run 'Check for Updates' first.".into(),
                );
                return;
            }
        };

        if let Err(e) = Self::verify_checkout(&self.project_dir) {
            self.pending_commit = None;
            self.status = UpdateStatus::Failed(format!("Unverified checkout: {}", e));
            return;
        }

        match Self::run_git(&self.project_dir, &["status", "--porcelain"]) {
            Ok(status_out) if !status_out.trim().is_empty() => {
                self.status = UpdateStatus::Failed(
                    "Local modifications detected; commit or stash changes before updating. Keeping current shell running.".into(),
                );
                return;
            }
            Err(e) => {
                self.status = UpdateStatus::Failed(format!("Could not verify worktree state: {}", e.trim()));
                return;
            }
            Ok(_) => {}
        }

        if Self::run_git(
            &self.project_dir,
            &["merge-base", "--is-ancestor", "HEAD", &target_sha],
        )
        .is_err()
        {
            self.pending_commit = None;
            self.status = UpdateStatus::Failed(
                "Target commit is not a fast-forward descendant of HEAD. Keeping current shell running.".into(),
            );
            return;
        }

        // Step 1: Verify the target commit ships helpers for this architecture BEFORE advancing HEAD
        let host_arch = Self::host_arch();
        let arch = match host_arch {
            Ok(a) => a,
            Err(e) => {
                self.pending_commit = None;
                self.status = UpdateStatus::Failed(format!("{} Keeping current shell running.", e));
                return;
            }
        };
        let required_helpers = [
            "bin/lumania-vis".to_string(),
            "bin/lumania-colors".to_string(),
            "bin/lumania-status".to_string(),
            format!("bin/{}/lumania-vis", arch),
            format!("bin/{}/lumania-colors", arch),
            format!("bin/{}/lumania-status", arch),
        ];
        for rel in &required_helpers {
            let spec = format!("{}:{}", target_sha, rel);
            if Self::run_git(&self.project_dir, &["cat-file", "-e", &spec]).is_err() {
                self.pending_commit = None;
                let msg = format!(
                    "Target commit is missing shipped helper '{}'; keeping current shell running.",
                    rel
                );
                self.logs.push(msg.clone());
                self.status = UpdateStatus::Failed(msg);
                return;
            }
        }

        // Step 2: Fast-forward strictly to the verified immutable commit SHA
        self.logs.push(format!("Fast-forwarding to pinned commit {}...", &target_sha[..12]));
        if let Err(e) = Self::run_git(&self.project_dir, &["merge", "--ff-only", &target_sha]) {
            self.status = UpdateStatus::Failed(format!("Git fast-forward failed: {}", e.trim()));
            return;
        }

        let head_sha = match Self::run_git(&self.project_dir, &["rev-parse", "--verify", "HEAD^{commit}"]) {
            Ok(s) => s.trim().to_string(),
            Err(e) => {
                self.status = UpdateStatus::Failed(format!("Could not verify HEAD commit: {}", e.trim()));
                return;
            }
        };
        if head_sha != target_sha {
            self.pending_commit = None;
            self.status = UpdateStatus::Failed(
                "HEAD does not match pinned target commit; keeping current shell running.".into(),
            );
            return;
        }

        self.pending_commit = None;

        // Step 3: Verify shipped helpers exist and are executable (no local compiler needed)
        self.logs.push(format!("Verifying shipped {} helpers...", arch));
        for rel in &required_helpers {
            let helper_path = self.project_dir.join(rel);
            if !Self::is_executable_file(&helper_path) {
                let msg = format!(
                    "Shipped helper '{}' is missing or not executable; keeping current shell running.",
                    rel
                );
                self.logs.push(msg.clone());
                self.status = UpdateStatus::Failed(msg);
                return;
            }
        }
        self.logs.push("Shipped helpers verified.".into());

        // Step 4: Restart Omarchy Shell only after verification succeeded
        self.logs.push("Reloading Omarchy shell bar...".into());
        match Command::new("omarchy").args(["restart", "shell"]).output() {
            Ok(out) if out.status.success() => {
                self.logs.push("Omarchy shell restarted successfully.".into());
            }
            Ok(out) => {
                let msg = format!(
                    "omarchy restart shell exited with code {:?}.",
                    out.status.code()
                );
                self.logs.push(msg.clone());
                self.status = UpdateStatus::Failed(msg);
                return;
            }
            Err(e) => {
                let msg = format!("omarchy restart shell failed: {}", e);
                self.logs.push(msg.clone());
                self.status = UpdateStatus::Failed(msg);
                return;
            }
        }

        // Update version and commit in state
        let (v, _) = Self::read_manifest(&self.project_dir);
        self.current_version = v;
        self.current_commit = Self::run_git(&self.project_dir, &["rev-parse", "--short", "HEAD"])
            .map(|s| s.trim().to_string())
            .unwrap_or_else(|_| "unknown".into());

        self.status = UpdateStatus::Success("Update complete! Shell is running latest build.".into());
    }

    fn host_arch() -> Result<&'static str, String> {
        match env::consts::ARCH {
            "x86_64" => Ok("x86_64"),
            "aarch64" => Ok("aarch64"),
            other => Err(format!("Unsupported architecture '{}'.", other)),
        }
    }

    fn is_executable_file(path: &Path) -> bool {
        use std::os::unix::fs::PermissionsExt;
        fs::metadata(path)
            .map(|m| m.is_file() && (m.permissions().mode() & 0o111 != 0))
            .unwrap_or(false)
    }

    fn run_git(dir: &Path, args: &[&str]) -> Result<String, String> {
        let output = Command::new("git")
            .args([
                "-c",
                "protocol.allow=never",
                "-c",
                "protocol.https.allow=always",
                "-c",
                "core.hooksPath=/dev/null",
            ])
            .args(args)
            .current_dir(dir)
            .output()
            .map_err(|e| format!("git error: {}", e))?;

        if output.status.success() {
            Ok(String::from_utf8_lossy(&output.stdout).to_string())
        } else {
            Err(String::from_utf8_lossy(&output.stderr).to_string())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::PermissionsExt;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn make_temp_dir(label: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!("lumania-update-test-{}-{}-{}", label, std::process::id(), nanos));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn init_valid_repo(dir: &Path, origin_url: &str, plugin_id: &str) -> String {
        fs::create_dir_all(dir.join("qml")).unwrap();
        fs::write(
            dir.join("manifest.json"),
            format!(
                r#"{{"id":"{}","name":"Lumania Island","version":"0.2.0","description":"test"}}"#,
                plugin_id
            ),
        )
        .unwrap();
        fs::write(dir.join("qml/DynamicIsland.qml"), "Item {}\n").unwrap();
        fs::write(dir.join("build.sh"), "#!/bin/sh\nexit 0\n").unwrap();
        fs::set_permissions(dir.join("build.sh"), fs::Permissions::from_mode(0o755)).unwrap();

        let run = |args: &[&str]| {
            let out = Command::new("git").args(args).current_dir(dir).output().unwrap();
            assert!(out.status.success(), "git {:?} failed: {}", args, String::from_utf8_lossy(&out.stderr));
            String::from_utf8_lossy(&out.stdout).trim().to_string()
        };
        run(&["init", "-b", "main"]);
        run(&["config", "user.name", "Test"]);
        run(&["config", "user.email", "test@example.com"]);
        run(&["remote", "add", "origin", origin_url]);
        run(&["add", "."]);
        run(&["commit", "-m", "initial"]);
        run(&["rev-parse", "HEAD"])
    }

    #[test]
    fn validates_commit_sha_strictly() {
        assert!(UpdateManager::is_valid_commit_sha("0123456789abcdef0123456789abcdef01234567"));
        assert!(!UpdateManager::is_valid_commit_sha("origin/main"));
        assert!(!UpdateManager::is_valid_commit_sha("0123456789abcdef"));
        assert!(!UpdateManager::is_valid_commit_sha("0123456789ABCDEF0123456789ABCDEF01234567"));
        assert!(!UpdateManager::is_valid_commit_sha("0123456789abcdef0123456789abcdef0123456g"));
    }

    #[test]
    fn validates_allowed_origin_urls() {
        assert!(UpdateManager::is_allowed_origin_url("https://github.com/rover-001/lumania-shell.git"));
        assert!(UpdateManager::is_allowed_origin_url("https://github.com/rover-001/lumania-shell/"));
        assert!(UpdateManager::is_allowed_origin_url("git@github.com:rover-001/lumania-shell.git"));
        assert!(!UpdateManager::is_allowed_origin_url("https://github.com/evil/lumania-shell.git"));
        assert!(!UpdateManager::is_allowed_origin_url("https://github.com/rover-001/lumania-shell-fork.git"));
        assert!(!UpdateManager::is_allowed_origin_url("file:///tmp/lumania-shell"));
    }

    #[test]
    fn verify_checkout_enforces_manifest_toplevel_and_origin() {
        let ok_dir = make_temp_dir("ok");
        init_valid_repo(&ok_dir, EXPECTED_REPO_HTTPS, EXPECTED_PLUGIN_ID);
        assert!(UpdateManager::verify_checkout(&ok_dir).is_ok());
        assert!(UpdateManager::verify_checkout(&ok_dir.join("qml")).is_err());

        let bad_origin = make_temp_dir("bad-origin");
        init_valid_repo(&bad_origin, "https://github.com/attacker/lumania-shell.git", EXPECTED_PLUGIN_ID);
        assert!(UpdateManager::verify_checkout(&bad_origin).is_err());

        let bad_id = make_temp_dir("bad-id");
        init_valid_repo(&bad_id, EXPECTED_REPO_HTTPS, "other.plugin");
        assert!(UpdateManager::verify_checkout(&bad_id).is_err());

        let _ = fs::remove_dir_all(&ok_dir);
        let _ = fs::remove_dir_all(&bad_origin);
        let _ = fs::remove_dir_all(&bad_id);
    }

    fn with_fake_omarchy(f: impl FnOnce(&Path)) {
        use std::sync::{Mutex, OnceLock};
        static PATH_LOCK: OnceLock<Mutex<()>> = OnceLock::new();
        let _guard = PATH_LOCK.get_or_init(|| Mutex::new(())).lock().unwrap();

        let fake_bin = make_temp_dir("fake-bin");
        let marker = fake_bin.join("restarted");
        let fake_omarchy = fake_bin.join("omarchy");
        fs::write(&fake_omarchy, format!("#!/bin/sh\ntouch '{}'\nexit 0\n", marker.display())).unwrap();
        fs::set_permissions(&fake_omarchy, fs::Permissions::from_mode(0o755)).unwrap();

        let old_path = env::var("PATH").unwrap_or_default();
        unsafe {
            env::set_var("PATH", format!("{}:{}", fake_bin.display(), old_path));
        }
        f(&marker);
        unsafe {
            env::set_var("PATH", old_path);
        }
        let _ = fs::remove_dir_all(&fake_bin);
    }

    #[test]
    fn perform_update_refuses_target_missing_helpers_without_advancing_head() {
        let dir = make_temp_dir("missing-helpers");
        let base_sha = init_valid_repo(&dir, EXPECTED_REPO_HTTPS, EXPECTED_PLUGIN_ID);

        // Create a second commit that does NOT ship bin/<arch>/* helpers
        fs::write(dir.join("README.md"), "updated\n").unwrap();
        assert!(Command::new("git").args(["add", "README.md"]).current_dir(&dir).output().unwrap().status.success());
        assert!(Command::new("git").args(["commit", "-m", "missing helpers"]).current_dir(&dir).output().unwrap().status.success());
        let next_sha = String::from_utf8_lossy(
            &Command::new("git")
                .args(["rev-parse", "HEAD"])
                .current_dir(&dir)
                .output()
                .unwrap()
                .stdout,
        )
        .trim()
        .to_string();

        // Reset HEAD back to base_sha while keeping next_sha reachable in the object db
        assert!(Command::new("git").args(["reset", "--hard", &base_sha]).current_dir(&dir).output().unwrap().status.success());

        let mut mgr = UpdateManager {
            project_dir: dir.clone(),
            current_version: "0.2.0".into(),
            current_commit: base_sha[..7].into(),
            commit_message: "initial".into(),
            pending_commit: Some(next_sha.clone()),
            status: UpdateStatus::UpdateAvailable(1),
            logs: Vec::new(),
        };

        with_fake_omarchy(|marker| {
            mgr.perform_update();
            let head_after = String::from_utf8_lossy(
                &Command::new("git").args(["rev-parse", "HEAD"]).current_dir(&dir).output().unwrap().stdout,
            )
            .trim()
            .to_string();
            assert!(matches!(mgr.status, UpdateStatus::Failed(_)), "expected Failed status, got {:?}", mgr.status);
            assert_eq!(head_after, base_sha, "HEAD must NOT advance when target commit lacks shipped helpers");
            assert!(!marker.exists(), "shell restart must NOT run when shipped helpers are missing");
        });

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn perform_update_uses_shipped_helpers_without_running_build() {
        let dir = make_temp_dir("shipped-ok");
        let base_sha = init_valid_repo(&dir, EXPECTED_REPO_HTTPS, EXPECTED_PLUGIN_ID);
        let arch = UpdateManager::host_arch().unwrap();

        // Make build.sh fail if it were ever called
        fs::write(dir.join("build.sh"), "#!/bin/sh\nexit 99\n").unwrap();
        fs::create_dir_all(dir.join(format!("bin/{}", arch))).unwrap();
        for rel in [
            "bin/lumania-vis".to_string(),
            "bin/lumania-colors".to_string(),
            "bin/lumania-status".to_string(),
            format!("bin/{}/lumania-vis", arch),
            format!("bin/{}/lumania-colors", arch),
            format!("bin/{}/lumania-status", arch),
        ] {
            let p = dir.join(rel);
            fs::write(&p, "#!/bin/sh\nexit 0\n").unwrap();
            fs::set_permissions(&p, fs::Permissions::from_mode(0o755)).unwrap();
        }
        assert!(Command::new("git").args(["add", "."]).current_dir(&dir).output().unwrap().status.success());
        assert!(Command::new("git").args(["commit", "-m", "ship helpers"]).current_dir(&dir).output().unwrap().status.success());
        let next_sha = String::from_utf8_lossy(
            &Command::new("git").args(["rev-parse", "HEAD"]).current_dir(&dir).output().unwrap().stdout,
        )
        .trim()
        .to_string();

        assert!(Command::new("git").args(["reset", "--hard", &base_sha]).current_dir(&dir).output().unwrap().status.success());

        let mut mgr = UpdateManager {
            project_dir: dir.clone(),
            current_version: "0.2.0".into(),
            current_commit: base_sha[..7].into(),
            commit_message: "initial".into(),
            pending_commit: Some(next_sha.clone()),
            status: UpdateStatus::UpdateAvailable(1),
            logs: Vec::new(),
        };

        with_fake_omarchy(|marker| {
            mgr.perform_update();
            let head_after = String::from_utf8_lossy(
                &Command::new("git").args(["rev-parse", "HEAD"]).current_dir(&dir).output().unwrap().stdout,
            )
            .trim()
            .to_string();
            assert!(matches!(mgr.status, UpdateStatus::Success(_)), "expected Success status, got {:?}", mgr.status);
            assert_eq!(head_after, next_sha, "HEAD should match pinned target commit");
            assert!(marker.exists(), "shell restart should run after shipped helpers are verified");
        });

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn perform_update_refuses_unpinned_or_dirty_checkout() {
        let dir = make_temp_dir("dirty");
        let sha = init_valid_repo(&dir, EXPECTED_REPO_HTTPS, EXPECTED_PLUGIN_ID);

        // Unpinned
        let mut mgr = UpdateManager {
            project_dir: dir.clone(),
            current_version: "0.2.0".into(),
            current_commit: sha[..7].into(),
            commit_message: "initial".into(),
            pending_commit: None,
            status: UpdateStatus::UpdateAvailable(1),
            logs: Vec::new(),
        };
        mgr.perform_update();
        assert!(matches!(mgr.status, UpdateStatus::Failed(_)));

        // Dirty worktree
        fs::write(dir.join("dirty.txt"), "local change\n").unwrap();
        mgr.pending_commit = Some(sha);
        mgr.perform_update();
        assert!(matches!(mgr.status, UpdateStatus::Failed(_)));

        let _ = fs::remove_dir_all(&dir);
    }
}
