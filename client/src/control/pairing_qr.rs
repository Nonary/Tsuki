//! Optional Amaterasu phone approval. Only the local GUI receives the QR matrix.
//! Discovery is untrusted: never accept a supplied URL, DNS name, or redirect.
use super::{Endpoint, Node, PinPrompt, Result, X509, document, optional, random, sha256};
use openssl::hash::MessageDigest;
use qrcode::QrCode;
use std::net::IpAddr;

pub(super) struct Host {
    port: u16,
    certificate: [u8; 32],
}

pub(super) struct Offer {
    pub modules: String,
    pub salt: [u8; 16],
    secret: [u8; 32],
    certificate: [u8; 32],
}

impl Host {
    pub fn parse(root: Node<'_, '_>) -> Option<Self> {
        let port = optional(root, "TsukiPairPort")?.parse().ok()?;
        let fingerprint = optional(root, "TsukiPairCert")?;
        if fingerprint.len() != 64 || optional(root, "TsukiPairVersion") != Some("1") {
            return None;
        }
        Some(Self {
            port,
            certificate: hex::decode(fingerprint).ok()?.try_into().ok()?,
        })
    }

    pub fn offer(&self, endpoint: Endpoint, cert: &X509) -> Result<Offer> {
        let IpAddr::V4(ip) = endpoint.0.ip() else {
            return Err("expected IPv4".into());
        };
        if !ip.is_private() || endpoint.0.port().checked_add(2) != Some(self.port) {
            return Err("unavailable LAN pairing endpoint".into());
        }
        let client = cert.digest(MessageDigest::sha256())?;
        let secret = random::<32>()?;
        let salt = commitment(&self.certificate, &client, &secret)?;
        let url = format!("https://{ip}:{}/pair/qr#{}", self.port, hex::encode(secret));
        let code = QrCode::new(url.as_bytes())?;
        let modules = code
            .to_colors()
            .into_iter()
            .map(|color| {
                if color == qrcode::Color::Dark {
                    '1'
                } else {
                    '0'
                }
            })
            .collect();
        Ok(Offer {
            modules,
            salt,
            secret,
            certificate: self.certificate,
        })
    }
}

// Commit to both DER fingerprints in the existing 16-byte random salt field.
// Only the client, the scanning browser and the approving host learn the QR secret.
fn commitment(host: &[u8], client: &[u8], secret: &[u8; 32]) -> Result<[u8; 16]> {
    let digest = sha256(&[b"Tsuki-QR-v1", host, client, secret])?;
    Ok(digest[..16].try_into()?)
}

pub(super) fn approval<'a>(xml: &str, cert: &X509, prompt: &'a PinPrompt) -> Result<&'a [u8]> {
    let doc = document(xml)?;
    let mut markers = doc
        .root_element()
        .children()
        .filter(|n| n.has_tag_name("TsukiPairQR"));
    let Some(marker) = markers.next() else {
        return Ok(prompt.pin.as_bytes());
    };
    let qr = prompt.qr.as_ref().ok_or("unsolicited QR approval")?;
    if marker.text() != Some("1")
        || markers.next().is_some()
        || cert.digest(MessageDigest::sha256())?.as_ref() != qr.certificate
    {
        return Err("QR approval does not match this host".into());
    }
    Ok(&qr.secret)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::control::Identity;
    use std::cell::Cell;

    #[test]
    fn lan_offer_preserves_manual_pin_and_checks_host_before_qr() -> Result<()> {
        let host = Identity::new()?.cert;
        let client = Identity::new()?.cert;
        let fingerprint = host.digest(MessageDigest::sha256())?;
        let xml = format!(
            r#"<root status_code="200"><TsukiPairPort>48991</TsukiPairPort><TsukiPairVersion>1</TsukiPairVersion><TsukiPairCert>{}</TsukiPairCert></root>"#,
            hex::encode(fingerprint)
        );
        let provider = Host::parse(document(&xml)?.root_element()).unwrap();
        let ep = Endpoint::parse("192.168.0.12:48989")?;
        let offer = provider.offer(ep, &client)?;
        assert_ne!(provider.offer(ep, &client)?.salt, offer.salt);
        assert!(
            provider
                .offer(Endpoint::parse("192.168.0.12:48990")?, &client)
                .is_err()
        );
        assert!(
            provider
                .offer(Endpoint::parse("192.0.2.1:48989")?, &client)
                .is_err()
        );
        let side = offer.modules.len().isqrt();
        assert_eq!(side * side, offer.modules.len());
        assert!(side <= 65 && offer.modules.bytes().all(|b| matches!(b, b'0' | b'1')));
        let mut prompt = PinPrompt {
            pin: "0023".into(),
            qr: Some(offer),
            shown: Cell::new(false),
        };
        let approved = r#"<root status_code="200"><TsukiPairQR>1</TsukiPairQR></root>"#;
        assert_eq!(approval(&xml, &host, &prompt)?, b"0023");
        assert_eq!(
            approval(approved, &host, &prompt)?,
            prompt.qr.as_ref().unwrap().secret
        );
        assert!(approval(approved, &client, &prompt).is_err());
        prompt.qr = None;
        assert!(approval(approved, &host, &prompt).is_err());
        assert!(Host::parse(document(approved)?.root_element()).is_none());
        Ok(())
    }

    #[test]
    fn interoperable_salt() -> Result<()> {
        assert_eq!(
            hex::encode(commitment(&[1; 32], &[2; 32], &[3; 32])?),
            "e1d913711a9ab78d9f35c9790bd96d11"
        );
        Ok(())
    }
}
