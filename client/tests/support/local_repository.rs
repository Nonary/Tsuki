use std::{
    fs,
    path::Path,
    process::{Child, Command, Stdio},
    thread,
    time::{Duration, Instant},
};

pub struct Repository {
    child: Child,
    pub root: tempfile::TempDir,
    pub url: String,
}

impl Repository {
    pub fn start() -> Self {
        let root = super::scratch();
        let child = Command::new("python3")
            .arg(Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/support/https_repository.py"))
            .arg(root.path())
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .spawn()
            .expect("start TLS fixture (requires Python 3 and OpenSSL 3+ in PATH)");
        let mut repo = Self {
            child,
            root,
            url: String::new(),
        };
        let until = Instant::now() + Duration::from_secs(15);
        loop {
            if let Ok(url) = fs::read_to_string(repo.root.path().join("url")) {
                repo.url = url;
                return repo;
            }
            if let Some(status) = repo.child.try_wait().unwrap() {
                let log = std::io::read_to_string(repo.child.stderr.take().unwrap()).unwrap();
                panic!("TLS fixture exited {status}: {log}");
            }
            assert!(Instant::now() < until, "TLS fixture did not become ready");
            thread::sleep(Duration::from_millis(20));
        }
    }
}
impl Drop for Repository {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}
