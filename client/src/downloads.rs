//! A public, disposable byte cache only for the installed Windows client.
//! An inaccessible cache must never prevent an update or redirect a portable copy.
use std::path::Path;

pub fn installed(package: &Path) -> bool {
    // Check the marker before consulting any machine locations. In particular
    // a dangling link or a failed inspection is not evidence of an MSI install.
    matches!(package.join("portable.dat").symlink_metadata(),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound)
        && package
            .join("InstallerUpdates.exe")
            .symlink_metadata()
            .is_ok_and(|meta| meta.is_file())
}

#[cfg(windows)]
pub fn shared() -> Option<std::path::PathBuf> {
    use std::os::windows::ffi::OsStrExt;
    use std::ptr::null_mut;
    use windows_sys::Win32::{
        Foundation::LocalFree,
        Security::{
            Authorization::{
                ConvertStringSecurityDescriptorToSecurityDescriptorW, SDDL_REVISION_1,
            },
            SECURITY_ATTRIBUTES,
        },
        Storage::FileSystem::CreateDirectoryW,
        UI::Shell::{CSIDL_COMMON_APPDATA, SHGetFolderPathW},
    };

    // Playback, discovery and pairing never need to provision the cache.
    let command = std::env::args_os().nth(1)?;
    if command != "modules" && command != "plugins" {
        return None;
    }
    let exe = std::env::current_exe().ok()?;
    if !installed(exe.parent()?) || std::env::var_os("STREAMING_MODULES").is_some() {
        return None;
    }
    let mut buffer = [0u16; 260];
    // SAFETY: SHGetFolderPathW takes a writable MAX_PATH buffer.
    if unsafe {
        SHGetFolderPathW(
            null_mut(),
            CSIDL_COMMON_APPDATA as i32,
            null_mut(),
            0,
            buffer.as_mut_ptr(),
        )
    } != 0
    {
        return None;
    }
    let base = String::from_utf16(&buffer[..buffer.iter().position(|&c| c == 0)?]).ok()?;
    let path = Path::new(&base).join("Tsuki-Downloads");
    if !path.is_absolute() {
        return None;
    }
    if let Err(error) = path.symlink_metadata() {
        if error.kind() != std::io::ErrorKind::NotFound {
            return None;
        }
        // Users may create new files and read existing ones. Do not grant
        // directory-wide modify/delete access or change an existing ACL.
        let sddl = windows_sys::core::w!(
            "D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;;0x1200ab;;;BU)(A;OIIO;FR;;;BU)(A;OIIO;FA;;;CO)"
        );
        let name: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
        let mut descriptor = null_mut();
        // SAFETY: both strings are terminated. The security descriptor stays
        // alive for CreateDirectoryW and is freed exactly once afterwards.
        unsafe {
            if ConvertStringSecurityDescriptorToSecurityDescriptorW(
                sddl,
                SDDL_REVISION_1,
                &mut descriptor,
                null_mut(),
            ) == 0
            {
                return None;
            }
            let attrs = SECURITY_ATTRIBUTES {
                nLength: size_of::<SECURITY_ATTRIBUTES>() as u32,
                lpSecurityDescriptor: descriptor,
                bInheritHandle: 0,
            };
            CreateDirectoryW(name.as_ptr(), &attrs);
            LocalFree(descriptor);
        }
    }
    path.symlink_metadata().ok()?.is_dir().then_some(path)
}

#[cfg(test)]
mod tests {
    #[test]
    fn portable_cannot_enable_machine_downloads() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        assert!(!super::installed(root));
        std::fs::write(root.join("InstallerUpdates.exe"), []).unwrap();
        assert!(super::installed(root));
        std::fs::write(root.join("portable.dat"), []).unwrap();
        assert!(!super::installed(root));
        std::fs::remove_file(root.join("portable.dat")).unwrap();
        std::fs::create_dir(root.join("portable.dat")).unwrap();
        assert!(!super::installed(root));
    }
}
