//! Recommendations are data from a pinned peer. Only linked, locally enabled
//! providers can turn a known contract into a launch action.
use super::manifest::{Config, Setting};
use tsuki_sdk::{
    actions::{Action, Menu},
    launch::{Contract, Feature},
};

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
                help: "Show session choices on paired Amaterasu PCs. Pair the isolated desktop separately on the same PC. Reopen the library after saving.".into(),
                kind: "boolean".into(), default: false.into(), min: None, max: None, choices: vec![],
            },
            Setting {
                key: "port".into(),
                label: "Isolated desktop port".into(),
                help: "Use the HTTP port selected when starting the isolated host. Each desktop needs its own pairing and matching game library.".into(),
                kind: "integer".into(), default: 48189.into(), min: Some(1029), max: Some(65514), choices: vec![],
            }
        ]
    }

    pub(super) fn describe(f: &Feature, config: Option<&Config>) -> Option<Menu> {
        let contract = Contract {
            provider: "multiuser",
            feature: "multiseat",
            client: Self::MODULE.id,
            version: 1,
            namespace: "seat",
        };
        if f.provider != contract.provider || f.id != contract.feature {
            return None;
        }
        let mut menu = Menu {
            contract,
            source: "console",
            actions: vec![],
            message: String::new(),
            configure: true,
        };
        let port = config
            .and_then(|c| c.get("port")?.as_u64())
            .filter(|n| (1029..=65514).contains(n));
        let enabled = config.and_then(|c| c.get("enabled")?.as_bool());
        if f.matches(contract, "isolated") {
            menu.configure = false;
            menu.message = "This library belongs to the isolated desktop.".into();
        } else if !f.matches(contract, menu.source) {
            menu.message = "This host needs another version of Multiseat.".into();
        } else if enabled == Some(false) {
            menu.message = "Enable Multiseat to choose a desktop.".into();
        } else if let (Some(true), Some(port)) = (enabled, port) {
            menu.actions = vec![
                Action {
                    id: "isolated",
                    label: "Isolated session",
                    target: "isolated",
                    port: Some(port as u16),
                    primary: false,
                    preference: Some(("isolated", "Always launch in an isolated session")),
                    focused: true,
                },
                Action {
                    id: "console",
                    label: "Console session",
                    target: "console",
                    port: None,
                    primary: true,
                    preference: None,
                    focused: true,
                },
            ];
        } else {
            menu.message = "Check Multiseat settings and reopen the library.".into();
        }
        Some(menu)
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
        let config = Config::from([
            ("enabled".into(), true.into()),
            ("port".into(), 48189.into()),
        ]);
        let menu = |s: &str| Multiseat::describe(&parse(s).unwrap()[0], Some(&config)).unwrap();
        assert_eq!(menu(valid).actions.len(), 2);
        assert!(parse(&valid.repeat(2)).is_none());
        for wrong in [
            valid.replace("core.multiseat", "foreign"),
            valid.replace("console", "unknown"),
            valid.replace("\"1\"", "\"2\""),
        ] {
            assert!(menu(&wrong).actions.is_empty());
        }
        assert!(super::super::settings::supported(&Multiseat::settings()));
    }
}
