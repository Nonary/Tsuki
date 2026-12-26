//! Broker for local library actions. A selection references a registered
//! action, never a command, host address, arbitrary path or URL.
use super::{ACTIONS, packaged::Preferences};
use crate::control::{App, Cancellation, Endpoint, Paired, Result, Server};
use serde_json::{Value, json};
use tsuki_sdk::{
    actions::{Action, Menu},
    launch::Contract,
};

fn menus(prefs: &mut Preferences, source: &Server) -> Vec<Menu> {
    ACTIONS
        .iter()
        .filter_map(|(module, describe)| {
            let ad = offer(source, module.id)?;
            let config = prefs.linked(*module).ok();
            let mut menu = std::panic::catch_unwind(|| describe(ad, config.as_ref())).ok()??;
            if menu.contract.client != module.id || !menu.valid() {
                return None;
            }
            if config.is_none() || !ad.matches(menu.contract, menu.source) {
                menu.actions.clear();
            }
            Some(menu)
        })
        .collect()
}

fn offer<'a>(peer: &'a Server, client: &str) -> Option<&'a tsuki_sdk::launch::Feature> {
    if !peer.paired_session_control {
        return None;
    }
    let mut matches = peer.features.iter().filter(|f| f.client == client);
    let first = matches.next()?;
    matches.next().is_none().then_some(first)
}

fn supports(peer: &Server, contract: Contract, key: &str) -> bool {
    offer(peer, contract.client).is_some_and(|f| f.matches(contract, key))
}

fn destination(mut endpoint: Endpoint, action: &Action) -> Result<Endpoint> {
    if let Some(port) = action.port {
        if port == endpoint.0.port() {
            return Err("Choose a different destination port".into());
        }
        endpoint.0.set_port(port);
    }
    Ok(endpoint)
}

fn choice(c: Contract, action: &Action) -> String {
    format!(
        "{}:{}:{}",
        c.client,
        action.id,
        action.port.unwrap_or_default()
    )
}

pub(crate) fn library(endpoint: Endpoint, source: &Server) -> Result<Vec<Value>> {
    let mut rows = Vec::new();
    for menu in menus(&mut Preferences::default(), source) {
        let c = menu.contract;
        for a in menu.actions {
            let peer = destination(endpoint, &a).and_then(|ep| {
                if a.port.is_none() {
                    return Ok(source.id.clone());
                }
                if !Paired::configured(ep).unwrap_or(false) {
                    return Err(format!(
                        "Pair the destination on port {} and reopen the library.",
                        ep.0.port()
                    )
                    .into());
                }
                let dest = Paired::open(ep)
                    .and_then(|p| p.server())
                    .map_err(|_| "The paired destination is offline. Reopen the library.")?;
                if dest.id == source.id || !supports(&dest, c, a.target) {
                    return Err("The destination does not offer this action.".into());
                }
                Ok(dest.id)
            });
            let request = peer
                .as_ref()
                .ok()
                .filter(|id| !id.is_empty() && id.len() <= 256)
                .map(|id| format!("{}:{}", choice(c, &a), hex::encode(id)));
            let message = peer.err().map(|e| e.to_string()).unwrap_or_default();
            let (key, label) = a.preference.unwrap_or_default();
            rows.push(json!({"client":c.client,"label":a.label,"request":request,
                "remote":a.port.is_some(),"primary":a.primary,"message":message,
                "preference":if key.is_empty(){String::new()}else{format!("{}.{key}",c.client)},
                "preferenceLabel":label}));
        }
        if menu.configure || !menu.message.is_empty() {
            rows.push(json!({"client":c.client,"configure":menu.configure,"message":menu.message}));
        }
    }
    // Invalid contributions cannot break ordinary library enumeration.
    if rows.len() > 32 || serde_json::to_vec(&rows)?.len() > 32768 {
        crate::incident::warn(
            "library.actions",
            "Library actions unavailable",
            "Local action limits exceeded",
            "Ordinary library entries remain available",
        );
        rows.clear();
    }
    Ok(rows)
}

pub(crate) struct Target {
    pub endpoint: Endpoint,
    pub action: Action,
    pub app_key: Option<String>,
    contract: Contract,
    source: Endpoint,
    source_key: &'static str,
    source_id: String,
    destination_id: String,
}

pub(crate) fn resolve(
    prefs: &mut Preferences,
    endpoint: Endpoint,
    source: &Server,
    request: &str,
) -> Result<Target> {
    select(menus(prefs, source), endpoint, source, request)
}

fn select(menus: Vec<Menu>, endpoint: Endpoint, source: &Server, request: &str) -> Result<Target> {
    let (selected, id) = request.rsplit_once(':').ok_or("Invalid local action")?;
    if id.len() % 2 != 0 || !id.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err("Invalid target identity".into());
    }
    let mut result = None;
    for menu in menus {
        if !menu.valid() || !supports(source, menu.contract, menu.source) {
            continue;
        }
        for action in menu.actions {
            if choice(menu.contract, &action) != selected {
                continue;
            }
            if result.is_some()
                || id.is_empty()
                || id.len() > 512
                || (hex::encode(&source.id) == id) == action.port.is_some()
            {
                return Err("Ambiguous or mismatched launch target".into());
            }
            result = Some(Target {
                endpoint: destination(endpoint, &action)?,
                action,
                app_key: None,
                contract: menu.contract,
                source: endpoint,
                source_key: menu.source,
                source_id: source.id.clone(),
                destination_id: id.into(),
            });
        }
    }
    result.ok_or_else(|| "Action withdrawn or settings changed. Reopen the library.".into())
}

impl Target {
    pub fn path(&self, resume: bool) -> Result<String> {
        if self.action.port.is_some() && self.app_key.is_none() {
            return Err("Missing destination app identity".into());
        }
        self.contract
            .path(self.action.target, resume)
            .ok_or_else(|| "Invalid launch contract".into())
    }
    pub fn verify(&self, dest: &Server) -> Result<()> {
        if hex::encode(&dest.id) != self.destination_id
            || !supports(dest, self.contract, self.action.target)
        {
            return Err("The selected target has changed or is unavailable".into());
        }
        Ok(())
    }
    pub fn revalidate(&self, host: &Paired, stop: &Cancellation) -> Result<()> {
        if stop.stopped() {
            return Err("Launch cancelled".into());
        }
        let dest = host.check_target(stop)?;
        self.verify(&dest)?;
        let source = if self.action.port.is_some() {
            Paired::open(self.source)?.check_target(stop)?
        } else {
            dest
        };
        if source.id != self.source_id
            || !supports(&source, self.contract, self.source_key)
            || !menus(&mut Preferences::default(), &source)
                .iter()
                .any(|menu| {
                    menu.contract == self.contract && menu.actions.iter().any(|a| a == &self.action)
                })
        {
            return Err("Source permission or local action withdrawn".into());
        }
        Ok(())
    }
}

pub(crate) fn same_app(a: &App, b: &App) -> bool {
    a.id == b.id
        && a.title == b.title
        && a.identity == b.identity
        && a.stable_key.is_some()
        && a.stable_key == b.stable_key
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::control::{SessionAction, protocol_tests::Peer};
    use crate::plugins::client_protocol::Protocol;
    use std::thread;

    #[test]
    fn independent_action_uses_paired_transport_and_only_registered_paths() -> Result<()> {
        let (peer, host) = Peer::paired()?;
        let endpoint = Endpoint::parse("127.0.0.1:47989")?;
        let info = r#"<hostname>test</hostname><uniqueid>fixture</uniqueid><PairStatus>1</PairStatus>
            <appversion>7.1.0.0</appversion><state>TEST_SERVER_FREE</state><currentgame>0</currentgame>
            <VibeshinePairedSessionControl>1</VibeshinePairedSessionControl>
            <VibeshinePlugins version="1"><Feature provider="studio" id="review" version="2" client="core.review" capability="mix"/></VibeshinePlugins>"#;
        let mut source = thread::scope(|scope| {
            let reply = scope.spawn(|| peer.reply("serverinfo", info));
            let source = host.server();
            reply.join().unwrap().unwrap();
            source
        })?;
        let rows = library(endpoint, &source)?;
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0]["label"], "Review the mix");
        assert_eq!(rows[0]["preference"], "core.review.listen");
        let request = rows[0]["request"].as_str().unwrap();
        assert_eq!(
            request,
            format!("core.review:listen:0:{}", hex::encode("fixture"))
        );
        assert!(select(vec![], endpoint, &source, request).is_err());
        let target = resolve(&mut Preferences::default(), endpoint, &source, request)?;
        target.verify(&source)?;
        let audio = crate::session::AudioRoute {
            pad: Default::default(),
            speaker_mask: 3,
            host_speakers: false,
            portable: false,
            optimize: false,
        };
        let stop = Cancellation::default();
        let recheck = |body: &str| {
            thread::scope(|scope| {
                let reply = scope.spawn(|| peer.reply("serverinfo", body));
                let allowed = target.revalidate(&host, &stop);
                reply.join().unwrap().unwrap();
                allowed
            })
        };
        recheck(info)?;
        assert!(recheck(&info.replace("mix", "withdrawn")).is_err());
        let send = |action| {
            host.launch(
                &Protocol::default(),
                42,
                action,
                Some(&target),
                "",
                "",
                audio,
                Default::default(),
                false,
                crate::video::Mode::default(),
                &stop,
            )
        };
        for (action, path, result) in [
            (SessionAction::Launch, "review-v2/mix/launch", "gamesession"),
            (
                SessionAction::ResumePaired,
                "review-v2/mix/resume",
                "resume",
            ),
        ] {
            let body =
                format!("<{result}>1</{result}><sessionUrl0>rtsp://127.0.0.1:48010</sessionUrl0>");
            let request = thread::scope(|scope| {
                let reply = scope.spawn(|| peer.reply(path, &body));
                let started = send(action);
                let query = reply.join().unwrap().unwrap();
                started.map(|_| query)
            })?;
            assert!(request.contains("appid=42"));
        }
        let mut conflict = source.features[0].clone();
        conflict.id = "other".into();
        source.features.push(conflict);
        assert!(library(endpoint, &source)?.is_empty());
        assert!(target.verify(&source).is_err());
        source.features.pop();
        source.features[0].version = 1;
        assert!(library(endpoint, &source)?.is_empty());
        assert!(resolve(&mut Preferences::default(), endpoint, &source, request).is_err());
        assert!(target.verify(&source).is_err());
        source.features[0].version = 2;
        source.id = "other".into();
        assert!(target.verify(&source).is_err());
        source.id = "fixture".into();
        source.paired_session_control = false;
        assert!(target.verify(&source).is_err());
        stop.stop();
        assert!(target.revalidate(&host, &stop).is_err());
        assert!(send(SessionAction::Launch).is_err());
        Ok(())
    }

    #[test]
    fn local_policy_and_destination_identity_are_rechecked() -> Result<()> {
        let (peer, host) = Peer::paired()?;
        let endpoint = Endpoint::parse("127.0.0.1:47989")?;
        let info = r#"<hostname>test</hostname><uniqueid>fixture</uniqueid><PairStatus>1</PairStatus>
            <appversion>7.1.0.0</appversion><state>TEST_SERVER_FREE</state><currentgame>0</currentgame>
            <VibeshinePairedSessionControl>1</VibeshinePairedSessionControl>
            <VibeshinePlugins version="1"><Feature provider="multiuser" id="multiseat" version="1" client="core.multiseat" capability="console"/></VibeshinePlugins>"#;
        let mut source = thread::scope(|scope| {
            let reply = scope.spawn(|| peer.reply("serverinfo", info));
            let source = host.server();
            reply.join().unwrap().unwrap();
            source
        })?;
        let describe = |enabled: bool, port: u16| {
            super::super::multiseat::Multiseat::describe(
                &source.features[0],
                Some(
                    &[
                        ("enabled".into(), enabled.into()),
                        ("port".into(), port.into()),
                    ]
                    .into(),
                ),
            )
            .unwrap()
        };
        let request = format!("core.multiseat:isolated:48189:{}", hex::encode("other"));
        assert!(select(vec![describe(false, 48189)], endpoint, &source, &request).is_err());
        assert!(select(vec![describe(true, 48190)], endpoint, &source, &request).is_err());
        assert!(
            select(
                vec![describe(true, 48189)],
                endpoint,
                &source,
                &request.replace("6f74686572", &hex::encode("fixture"))
            )
            .is_err()
        );
        let mut target = select(vec![describe(true, 48189)], endpoint, &source, &request)?;
        assert!(target.path(false).is_err());
        target.app_key = Some("00".into());
        assert_eq!(target.path(false)?, "seat-v1/isolated/launch");
        assert_eq!(target.endpoint.0.ip(), endpoint.0.ip());
        source.id = "other".into();
        assert!(target.verify(&source).is_err());
        source.features[0].capability = "isolated".into();
        target.verify(&source)?;
        Ok(())
    }

    #[test]
    fn titles_and_numeric_ids_are_not_cross_library_identity() {
        let app = |key: Option<&str>| App {
            stable_key: key.map(String::from),
            identity: None,
            id: 42,
            title: "Mix".into(),
            details: None,
        };
        assert!(!same_app(&app(None), &app(None)));
        assert!(!same_app(&app(Some("01ab")), &app(Some("01cd"))));
        assert!(same_app(&app(Some("01ab")), &app(Some("01ab"))));
    }
}
