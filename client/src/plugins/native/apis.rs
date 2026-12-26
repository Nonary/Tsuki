//! See plugin_api.h. Keep direct public tables alive through the consumer's
//! close, without opening another decoder, device or policy instance.
use super::*;

#[repr(C)]
struct Api {
    major: u32,
    size: u32,
}
#[repr(C)]
struct Import {
    size: u32,
    source: *const c_char,
    release: *const c_char,
    name: *const c_char,
    version: *const c_char,
    table: *const Api,
}
#[repr(C)]
struct Core {
    version: u32,
    size: u32,
    clock: unsafe extern "C" fn() -> u64,
}
unsafe extern "C" {
    fn ml_frame_clock() -> u64;
}
type Get = unsafe extern "C" fn(*const c_char, *const c_char) -> *const Api;
type Bind = unsafe extern "C" fn(*const c_char, *const Core, *const Import, u32) -> i32;

#[derive(Default)]
pub(crate) struct ApiBindings {
    _consumer: Option<Library>,
    modules: Vec<Library>,
}

impl ApiBindings {
    #[cfg(any(windows, target_os = "linux"))]
    pub(crate) fn pacing(p: &Provider) -> Result<Self> {
        // The pacing loader handles an unreadable optional wrapper by
        // keeping the next available policy in the stack.
        let Ok(lib) = Library::open(p.path()) else {
            return Ok(Self::default());
        };
        let mut bound = Self::bind(&lib, p)?;
        if !lib.symbol(c"m7_bind_apis_v1").is_null() || !p.provides.is_empty() {
            bound._consumer = Some(lib);
        }
        Ok(bound)
    }

    fn get(lib: &Library, name: &CString, version: &CString) -> Result<*const Api> {
        let symbol = lib.symbol(c"m7_get_api_v1");
        if symbol.is_null() {
            return Err("missing m7_get_api_v1".into());
        }
        let major = semver::Version::parse(version.to_str()?)?.major;
        // SAFETY: trusted package agrees to the static M7ApiV1 prefix.
        unsafe {
            let get: Get = std::mem::transmute(symbol);
            let table = get(name.as_ptr(), version.as_ptr());
            if table.is_null()
                || (*table).size < size_of::<Api>() as u32
                || u64::from((*table).major) != major
            {
                return Err("incompatible plugin API table".into());
            }
            Ok(table)
        }
    }

    pub(super) fn bind(lib: &Library, p: &Provider) -> Result<Self> {
        for (api, v) in &p.provides {
            Self::get(
                lib,
                &CString::new(api.as_str())?,
                &CString::new(v.as_str())?,
            )?;
        }
        let symbol = lib.symbol(c"m7_bind_apis_v1");
        if symbol.is_null() {
            return Ok(Self::default());
        }
        let mut bound = Self::default();
        let mut entries = Vec::new();
        let mut strings = Vec::new();
        for dep in p.imports() {
            let source = CString::new(dep.source.as_str())?;
            let release = CString::new(dep.version.as_str())?;
            let mut entry = Import {
                size: size_of::<Import>() as u32,
                source: source.as_ptr(),
                release: release.as_ptr(),
                name: ptr::null(),
                version: ptr::null(),
                table: ptr::null(),
            };
            strings.extend([source, release]);
            if dep.provides.is_empty() {
                entries.push(entry);
                continue;
            }
            let exporter = Library::open(&dep.path)?;
            for (name, v) in &dep.provides {
                let name = CString::new(name.as_str())?;
                let version = CString::new(v.as_str())?;
                entry.table = Self::get(&exporter, &name, &version)?;
                entry.name = name.as_ptr();
                entry.version = version.as_ptr();
                entries.push(Import { ..entry });
                strings.extend([name, version]);
            }
            bound.modules.push(exporter);
        }
        let contract = CString::new(p.descriptor.contract.as_str())?;
        let core = Core {
            version: 1,
            size: size_of::<Core>() as u32,
            clock: ml_frame_clock,
        };
        // SAFETY: arrays and strings survive the synchronous call. Modules
        // containing the immutable API tables are pinned by the return value.
        let bind: Bind = unsafe { std::mem::transmute(symbol) };
        if unsafe {
            bind(
                contract.as_ptr(),
                &core,
                entries.as_ptr(),
                entries.len() as u32,
            )
        } != 0
        {
            return Err(format!("{} rejected its public API bindings", p.id()).into());
        }
        Ok(bound)
    }
}

#[cfg(all(test, target_os = "linux"))]
#[test]
fn native_imports_are_direct_versioned_and_separate_from_core() -> Result<()> {
    use std::{fs, process::Command};
    let tmp = tempfile::tempdir()?;
    let root = tmp.path();
    let build = |name: &str, src: &str| -> Result<()> {
        let path = root.join(format!("{name}.c"));
        fs::write(&path, src)?;
        let status = Command::new("cc")
            .args(["-shared", "-fPIC", "-Werror", "-I"])
            .arg(Path::new(env!("CARGO_MANIFEST_DIR")).join("native"))
            .arg(path)
            .arg("-o")
            .arg(root.join(format!("core.{name}.so")))
            .status()?;
        assert!(status.success());
        Ok(())
    };
    build(
        "video-source.api",
        r#"
        #include "plugin_api.h"
        const M7ApiV1 *m7_get_api_v1(const char *name, const char *version) {
            static const M7ApiV1 api = {2, sizeof(M7ApiV1)};
            return !strcmp(name, "timing") && !strcmp(version, "2.1.0") ? &api : 0;
        }
    "#,
    )?;
    build(
        "video-filter.probe",
        r#"
        #include "plugin_api.h"
        int32_t m7_bind_apis_v1(const char *contract, const M7CoreV1 *core, const M7ImportV1 *imports, uint32_t count) {
            if (!core || core->version != 1 || !core->frame_clock_us || strcmp(contract, "video-filter/1")) return -1;
            core->frame_clock_us();
            if (!count) return 0;
            const char *source = "https://github.com/example/api";
            return count != 1 || strcmp(imports->release, "1.4.0") ||
                !m7_find_api(imports,count,source,"timing",2,sizeof(M7ApiV1)) ||
                m7_find_api(imports,count,source,"timing",3,sizeof(M7ApiV1));
        }
    "#,
    )?;
    let url = "https://github.com/example/api";
    let mut provider = serde_json::json!({"id":"core.video-source.api","name":"API","contract":"video-source/1","version":"1.4.0","source":url,"provides":{"timing":"2.1.0"}});
    let export = root.join("video-source.api.json");
    fs::write(&export, provider.to_string())?;
    let bind = |deps: serde_json::Value| -> Result<usize> {
        let mut p = serde_json::json!({"id":"core.video-filter.probe","name":"Probe","contract":"video-filter/1","version":"1.0.0"});
        p["optionalDependencies"] = deps;
        fs::write(root.join("video-filter.probe.json"), p.to_string())?;
        let selection = Slot::VideoFilter
            .arranged(root, &[])?
            .plugins
            .pop()
            .unwrap();
        let lib = Library::open(selection.provider.path())?;
        Ok(ApiBindings::bind(&lib, &selection.provider)?.modules.len())
    };
    assert_eq!(bind(serde_json::json!({}))?, 0);
    assert_eq!(bind(serde_json::json!({url:"^2"}))?, 0);
    assert_eq!(bind(serde_json::json!({url:"^1"}))?, 1);
    provider["provides"]["timing"] = "3.0.0".into();
    fs::write(export, provider.to_string())?;
    assert!(bind(serde_json::json!({url:"^1"})).is_err());
    Ok(())
}
