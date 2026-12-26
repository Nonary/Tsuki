//! Recommendations are data from a pinned peer. Only linked, locally enabled
//! providers can turn a known contract into a launch action.
use super::recommendations::Feature;
use super::{manifest::Setting, packaged::Preferences};
use crate::control::{Endpoint, Paired, Result, Server};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Seat {
    Console,
    Isolated,
}

impl Seat {
    pub fn path(self, resume: bool) -> &'static str {
        match (self, resume) {
            (Self::Console, false) => "seat-v1/console/launch",
            (Self::Console, true) => "seat-v1/console/resume",
            (Self::Isolated, false) => "seat-v1/isolated/launch",
            (Self::Isolated, true) => "seat-v1/isolated/resume",
        }
    }
}

pub(crate) struct Multiseat;
super::builtin!(
    Multiseat,
    "multiseat",
    "Multiseat",
    "multiseat/1",
    Self::settings
);

impl Multiseat {
    fn settings() -> Vec<Setting> {
        vec![
            Setting {
                key: "enabled".into(),
                label: "Enable Multiseat".into(),
                help: "Show session choices on paired Amaterasu PCs. Managed sessions use the console pairing. Reopen the library after saving.".into(),
                kind: "boolean".into(), default: false.into(), min: None, max: None, choices: vec![],
            },
            Setting {
                key: "port".into(),
                label: "Legacy isolated desktop port".into(),
                help: "Only for older hosts with two independent pairings. Managed sessions use the console directly.".into(),
                kind: "integer".into(), default: 48189.into(), min: Some(1029), max: Some(65514), choices: vec![],
            }
        ]
    }

    fn port(prefs: &mut Preferences) -> Result<Option<u16>> {
        let config = prefs.linked(Self::MODULE)?;
        Ok(config["enabled"]
            .as_bool()
            .ok_or("Invalid Multiseat setting")?
            .then_some(
                config["port"]
                    .as_u64()
                    .ok_or("Invalid Multiseat port")?
                    .try_into()?,
            ))
    }

    fn advertised(features: &[Feature]) -> Result<Option<Seat>> {
        let Some(f) = features
            .iter()
            .find(|f| f.id == "multiseat" && f.provider == "multiuser")
        else {
            return Ok(None);
        };
        if f.client == Self::MODULE.id && f.version == 1 {
            match f.capability.as_str() {
                "console" => return Ok(Some(Seat::Console)),
                "isolated" => return Ok(Some(Seat::Isolated)),
                _ => (),
            }
        }
        Err("Unsupported Multiseat plugin or version".into())
    }

    // A separate, versioned capability is required on both discovery and
    // preflight. Older shared-console hosts must never qualify by accident.
    fn managed(features: &[Feature]) -> bool {
        features.iter().any(|f| {
            f.provider == "multiuser"
                && f.id == "multiseat-managed"
                && f.client == Self::MODULE.id
                && f.version == 1
                && f.capability == "session-worker"
        })
    }

    // Version 2 multiplexes two streams in the same interactive desktop.
    // Older hosts incorrectly advertised this as an isolated session.
    fn console_only(features: &[Feature]) -> bool {
        features.iter().any(|f| {
            f.provider == "multiuser"
                && f.id == "multiseat-local"
                && f.client == Self::MODULE.id
                && f.version == 2
        })
    }

    fn unavailable(features: &[Feature]) -> &'static str {
        let status = features
            .iter()
            .find(|f| {
                f.provider == "multiuser"
                    && f.id == "multiseat-local"
                    && f.client == Self::MODULE.id
                    && f.version == 2
            })
            .map(|f| f.capability.as_str());
        match status {
            Some("profile-unbound") => "This pairing has no managed Windows profile.",
            Some("profile-invalid") => {
                "The host could not verify the managed Windows profile for this pairing."
            }
            Some("session-inactive") => {
                "The paired device has no active Windows session separate from the console."
            }
            Some("session-ambiguous") => {
                "Several Windows sessions match the paired device. No desktop was selected."
            }
            Some("session-unavailable") => "The host could not verify Windows session ownership.",
            Some("display-unverified") => {
                "The paired Windows session has no verified exclusive display worker."
            }
            _ => {
                "This host shares the Windows console. A separate Windows session is required for isolation."
            }
        }
    }

    fn library(endpoint: Endpoint, source: &Server) -> Option<(&'static str, u16)> {
        if !source.paired_session_control {
            return None;
        }
        match Self::advertised(&source.features) {
            Ok(None) => return None,
            Err(_) => return Some(("unsupported", 0)),
            Ok(Some(Seat::Isolated)) => return Some(("isolated", 0)),
            Ok(Some(Seat::Console)) => (),
        }
        let port = match Self::port(&mut Preferences::default()) {
            Ok(Some(port)) => port,
            Ok(None) => return Some(("disabled", 0)),
            Err(_) => return Some(("unavailable", 0)),
        };
        if Self::managed(&source.features) {
            return Some(("local", 0));
        }
        if Self::console_only(&source.features) {
            return Some(("console-only", 0));
        }
        let target = Self::endpoint(endpoint, port);
        Some((
            if target.0 == endpoint.0 {
                "conflict"
            } else if !Paired::configured(target).unwrap_or(false) {
                "unpaired"
            } else {
                match Paired::open(target).and_then(|p| p.server()) {
                    Ok(dest) if Self::compatible(&source.id, &dest) => "ready",
                    Ok(_) => "incompatible",
                    Err(_) => "offline",
                }
            },
            port,
        ))
    }

    fn compatible(source: &str, dest: &Server) -> bool {
        source != dest.id
            && dest.paired_session_control
            && matches!(Self::advertised(&dest.features), Ok(Some(Seat::Isolated)))
    }

    fn endpoint(mut endpoint: Endpoint, port: u16) -> Endpoint {
        endpoint.0.set_port(port);
        endpoint
    }

    fn resolve(
        prefs: &mut Preferences,
        endpoint: Endpoint,
        request: &str,
    ) -> Result<(Seat, Endpoint)> {
        let port = Self::port(prefs)?
            .ok_or("Multiseat is disabled. Enable it in Plugins and reopen the library.")?;
        if request == "console" {
            return Ok((Seat::Console, endpoint));
        }
        if request == "isolated" {
            return Ok((Seat::Isolated, endpoint));
        }
        if request != format!("isolated:{port}") || endpoint.0.port() == port {
            return Err("Isolated desktop settings changed. Reopen the library.".into());
        }
        Ok((Seat::Isolated, Self::endpoint(endpoint, port)))
    }
}

impl super::launch::Provider for Multiseat {
    fn descriptor(&self) -> super::Descriptor {
        Self::MODULE
    }

    fn library_row(&self, endpoint: Endpoint, server: &Server) -> Option<String> {
        let (status, port) = Self::library(endpoint, server)?;
        Some(format!("multiseat {status} {port}"))
    }

    fn argument<'a>(&self, flag: &'a str) -> Option<&'a str> {
        flag.strip_prefix("--seat=")
    }

    fn prepare(
        &self,
        value: &str,
        endpoint: Endpoint,
        app_id: u32,
        options: &crate::session::Options,
        preferences: &mut Preferences,
        protocol: &super::client_protocol::Protocol,
    ) -> Result<super::launch::Destination> {
        let mut expected = options
            .library_host
            .clone()
            .ok_or("Multiseat needs a selected paired library")?;
        let mut resume = options.resume_requested;
        let mut run = None;
        let mut source_app = None;
        let (role, target) = Self::resolve(preferences, endpoint, value)?;
        if role == Seat::Isolated {
            if options.invocation.is_some() {
                return Err("A console invocation cannot be forwarded to another desktop".into());
            }
            let console = Paired::open(endpoint)?;
            let (source, query) = console.list_info(protocol)?;
            if source.id != expected
                || !source.paired_session_control
                || Multiseat::advertised(&source.features)? != Some(Seat::Console)
            {
                return Err("The selected console no longer offers Multiseat".into());
            }
            if target.0 == endpoint.0 && Self::managed(&source.features) {
                // The isolated status endpoint reports only this pairing's
                // active or retained worker. Ignore the console's run and role.
                return Ok(super::launch::Destination {
                    status_path: "seat-v1/isolated/serverinfo",
                    endpoint,
                    expected,
                    run: None,
                    resume: None,
                    foreground_only: true,
                    local_audio: Some("Isolated desktop sound is available only on the client."),
                    path: |resume| Seat::Isolated.path(resume),
                    busy: "The independent Windows desktop is unavailable or busy. The console is unchanged.",
                    validate: Box::new(|server, _| {
                        if server.paired_session_control
                            && Self::managed(&server.features)
                            && Self::advertised(&server.features)? == Some(Seat::Console)
                        {
                            Ok(())
                        } else {
                            Err("The paired host withdrew isolated streaming".into())
                        }
                    }),
                });
            }
            if target.0 == endpoint.0 || Self::console_only(&source.features) {
                return Err(Self::unavailable(&source.features).into());
            }
            let apps = console.apps(&query, Some(protocol))?;
            let mut matches = apps.into_iter().filter(|a| a.id == app_id);
            source_app = Some(matches.next().ok_or("App no longer in console library")?);
            if matches.next().is_some() {
                return Err("Ambiguous console app".into());
            }
            let isolated = Paired::open(target)
                .map_err(|_| "Pair the legacy isolated host before streaming")?;
            let (dest, _) = isolated.list_info(protocol)?;
            if !Self::compatible(&source.id, &dest) {
                return Err("The paired destination is not a separate isolated desktop".into());
            }
            // Bind only this desktop's run stamp, never the console's.
            if dest.app == app_id {
                run = dest.run.clone();
            }
            resume = Some(dest.session_action(app_id, resume)?.is_resume());
            expected = dest.id;
        }

        Ok(super::launch::Destination {
            status_path: "serverinfo",
            endpoint: target,
            expected,
            run,
            resume,
            foreground_only: true,
            local_audio: Some(
                "Local audio is unavailable. Multiseat cannot switch to host speakers.",
            ),
            path: match role {
                Seat::Isolated => |resume| Seat::Isolated.path(resume),
                Seat::Console => |resume| Seat::Console.path(resume),
            },
            busy: "That desktop is busy or its paused game belongs to another device. No stream was replaced.",
            validate: Box::new(move |server, app| {
                if !server.paired_session_control
                    || Self::advertised(&server.features)? != Some(role)
                {
                    return Err("The selected desktop no longer offers this session".into());
                }
                if source_app.is_some_and(|source| {
                    source.title != app.title || source.identity != app.identity
                }) {
                    return Err("This game does not match the isolated desktop library".into());
                }
                Ok(())
            }),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::plugins::recommendations::features;
    #[test]
    fn only_known_compatible_recommendations_are_actionable() {
        let valid = r#"<Feature id="multiseat" client="core.multiseat" provider="multiuser" version="1" capability="console"/>"#;
        let parse = |f: &str| {
            let xml =
                format!(r#"<root><VibeshinePlugins version="1">{f}</VibeshinePlugins></root>"#);
            let doc = roxmltree::Document::parse(&xml).unwrap();
            features(doc.root_element())
        };
        assert_eq!(
            Multiseat::advertised(&parse(valid).unwrap()).unwrap(),
            Some(Seat::Console)
        );
        for capability in [
            "isolated",
            "console-only",
            "session-inactive",
            "display-unverified",
        ] {
            let shared = valid
                .replace("id=\"multiseat\"", "id=\"multiseat-local\"")
                .replace("\"1\"", "\"2\"")
                .replace("console", capability);
            let status = parse(&shared).unwrap();
            assert!(Multiseat::console_only(&status));
            assert!(!Multiseat::managed(&status));
            if capability == "session-inactive" {
                assert!(Multiseat::unavailable(&status).contains("no active Windows session"));
            }
        }
        let managed = valid
            .replace("id=\"multiseat\"", "id=\"multiseat-managed\"")
            .replace("console", "session-worker");
        assert!(Multiseat::managed(&parse(&managed).unwrap()));
        for bad in [
            managed.replace("session-worker", "isolated"),
            managed.replace("multiuser", "other"),
            managed.replace("core.multiseat", "foreign"),
            managed.replace("\"1\"", "\"2\""),
        ] {
            assert!(!Multiseat::managed(&parse(&bad).unwrap()));
        }
        assert!(parse(&valid.repeat(2)).is_none());
        assert!(parse(&valid.replace("core.multiseat", "https://example.invalid")).is_none());
        assert!(parse(&valid.replace("console", &"x".repeat(65))).is_none());
        for wrong in [
            valid.replace("core.multiseat", "foreign"),
            valid.replace("console", "unknown"),
            valid.replace("\"1\"", "\"2\""),
        ] {
            assert!(Multiseat::advertised(&parse(&wrong).unwrap()).is_err());
        }
        assert_eq!(
            Multiseat::advertised(&parse(&valid.replace("multiuser", "other")).unwrap()).unwrap(),
            None
        );
        assert!(super::super::settings::supported(&Multiseat::settings()));
    }
}
