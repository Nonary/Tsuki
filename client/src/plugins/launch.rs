//! Trusted linked extensions of the GameStream provider. Discovery only
//! supplies data. A selected local action can propose a paired destination,
//! never replace the host pin check, app lookup or session transport.
use super::{Descriptor, LAUNCH_PROVIDERS, client_protocol::Protocol, packaged::Preferences};
use crate::{
    control::{App, Endpoint, Result, Server},
    session::Options,
};

pub(crate) trait Provider: Sync {
    fn descriptor(&self) -> Descriptor;
    fn library_row(&self, endpoint: Endpoint, server: &Server) -> Option<String>;
    fn argument<'a>(&self, flag: &'a str) -> Option<&'a str>;
    fn prepare(
        &self,
        value: &str,
        endpoint: Endpoint,
        app_id: u32,
        options: &Options,
        preferences: &mut Preferences,
        protocol: &Protocol,
    ) -> Result<Destination>;
}

pub(crate) struct Request {
    provider: &'static dyn Provider,
    value: String,
}

type Validation = Box<dyn FnOnce(&Server, &App) -> Result<()>>;

/// A proposal consists of data and a final consistency check. The host
/// independently preflights the pinned destination before binding its app.
pub(crate) struct Destination {
    pub status_path: &'static str,
    pub endpoint: Endpoint,
    pub expected: String,
    pub validate: Validation,
    pub run: Option<String>,
    pub resume: Option<bool>,
    pub foreground_only: bool,
    pub local_audio: Option<&'static str>,
    pub path: fn(bool) -> &'static str,
    pub busy: &'static str,
}

pub(crate) fn project(endpoint: Endpoint, server: &Server) {
    for provider in LAUNCH_PROVIDERS {
        if let Some(row) = provider.library_row(endpoint, server) {
            println!("{row}");
        }
    }
}

impl Request {
    pub fn parse(flag: &str) -> Option<Self> {
        LAUNCH_PROVIDERS.iter().find_map(|&provider| {
            provider.argument(flag).map(|value| Self {
                provider,
                value: value.into(),
            })
        })
    }

    pub fn prepare(
        self,
        endpoint: Endpoint,
        app_id: u32,
        options: &Options,
        preferences: &mut Preferences,
        protocol: &Protocol,
    ) -> Result<Destination> {
        self.provider.prepare(
            &self.value,
            endpoint,
            app_id,
            options,
            preferences,
            protocol,
        )
    }
}

#[cfg(all(test, not(feature = "multiseat")))]
#[test]
fn absent_provider_has_no_action_or_catalog_page() {
    assert!(Request::parse("--seat=console").is_none());
    assert!(!super::compiled().any(|d| d.id == "core.multiseat"));
}
