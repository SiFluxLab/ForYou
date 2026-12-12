use serde::Deserialize;
use std::collections::BTreeMap;
use std::sync::Mutex;
use url::Url;
use zeroize::Zeroizing;

use super::storage::{state_mutex, update_state, CardModels};
use super::EndpointValidationDto;

const MAX_API_KEY_BYTES: usize = 4096;

static RUNTIME_TEXT_KEYS: Mutex<RuntimeKeyPool> = Mutex::new(RuntimeKeyPool::new());

static RUNTIME_IMAGE_KEYS: Mutex<RuntimeKeyPool> = Mutex::new(RuntimeKeyPool::new());

#[derive(Default)]
#[flutter_rust_bridge::frb(ignore)]
pub(super) struct RuntimeKeyPool {
    pub(super) legacy_slot: Option<String>,
    keys: BTreeMap<String, Zeroizing<String>>,
}

#[flutter_rust_bridge::frb(ignore)]
impl RuntimeKeyPool {
    const fn new() -> Self {
        Self {
            legacy_slot: None,
            keys: BTreeMap::new(),
        }
    }

    fn bound_slot<'a>(&'a self, binding: &'a Option<String>) -> Option<&'a str> {
        binding
            .as_deref()
            .or(self.legacy_slot.as_deref())
            .filter(|id| !id.is_empty())
    }

    pub(super) fn key(&self, binding: &Option<String>) -> Option<&Zeroizing<String>> {
        self.keys.get(self.bound_slot(binding)?)
    }
}

pub(super) fn key_pool(image: bool) -> &'static Mutex<RuntimeKeyPool> {
    if image {
        &RUNTIME_IMAGE_KEYS
    } else {
        &RUNTIME_TEXT_KEYS
    }
}

#[flutter_rust_bridge::frb(ignore)]
fn decode_runtime_vault(vault_json: &[u8]) -> Result<RuntimeKeyPool, String> {
    #[derive(Deserialize)]
    struct VaultEnvelope {
        version: i32,
        value: String,
    }
    #[derive(Deserialize)]
    struct KeySetV2V3 {
        keys: Vec<String>,
        #[serde(default)]
        active: Option<usize>,
        #[serde(default)]
        ids: Option<Vec<String>>,
        #[serde(default)]
        legacy: Option<String>,
    }
    let trimmed = std::str::from_utf8(vault_json)
        .map_err(|_| "密钥编码无效".to_string())?
        .trim();
    if trimmed.is_empty() {
        return Ok(RuntimeKeyPool::default());
    }
    let env: VaultEnvelope =
        serde_json::from_str(trimmed).map_err(|_| "无法解析密钥容器".to_string())?;
    let value = Zeroizing::new(env.value);
    let (ids, keys, legacy) = match env.version {
        1 => (
            vec!["legacy-0".to_string()],
            vec![value.to_string()],
            Some("legacy-0".to_string()),
        ),
        2 | 3 => {
            let ks: KeySetV2V3 =
                serde_json::from_str(&value).map_err(|_| "无法解析密钥集合".to_string())?;
            if let Some(ids) = ks.ids {
                // The `active` index in a bound key set is only for old
                // clients: `legacy: null` must not select any key by default.
                if ids.len() != ks.keys.len() {
                    return Err("密钥槽位与密钥集合不匹配".to_string());
                }
                (ids, ks.keys, ks.legacy)
            } else {
                let ids: Vec<_> = (0..ks.keys.len()).map(|i| format!("legacy-{i}")).collect();
                let legacy = ks.active.and_then(|i| ids.get(i).cloned());
                (ids, ks.keys, legacy)
            }
        }
        _ => return Err("不支持的密钥版本".to_string()),
    };
    Ok(runtime_key_pool(ids, keys, legacy))
}

struct VaultLifecycle {
    foreground: [bool; 2],
    headless_users: usize,
}

// Android runs the worker and Flutter bridges in the same process. Serialize
// vault ownership changes, not network requests, so a JNI snapshot cannot
// replace a newer foreground pool or clear one during foreground startup.
static VAULT_LIFECYCLE: Mutex<VaultLifecycle> = Mutex::new(VaultLifecycle {
    foreground: [false; 2],
    headless_users: 0,
});

#[flutter_rust_bridge::frb(ignore)]
pub(crate) struct HeadlessVaultGuard;

#[flutter_rust_bridge::frb(ignore)]
impl HeadlessVaultGuard {
    pub(crate) fn enter(text_vault: &[u8], image_vault: &[u8]) -> Result<Self, String> {
        let mut lifecycle = VAULT_LIFECYCLE.lock().unwrap_or_else(|e| e.into_inner());
        let decode = |image: bool, payload: &[u8]| {
            if lifecycle.foreground[image as usize] || payload.is_empty() {
                Ok(None)
            } else {
                decode_runtime_vault(payload).map(Some)
            }
        };
        let text = decode(false, text_vault)?;
        let image = decode(true, image_vault)?;
        for (is_image, pool) in [(false, text), (true, image)] {
            if let Some(pool) = pool {
                *key_pool(is_image).lock().unwrap_or_else(|e| e.into_inner()) = pool;
            }
        }
        lifecycle.headless_users += 1;
        Ok(Self)
    }
}

impl Drop for HeadlessVaultGuard {
    fn drop(&mut self) {
        let mut lifecycle = VAULT_LIFECYCLE.lock().unwrap_or_else(|e| e.into_inner());
        lifecycle.headless_users -= 1;
        if lifecycle.headless_users == 0 {
            for image in [false, true] {
                if !lifecycle.foreground[image as usize] {
                    *key_pool(image).lock().unwrap_or_else(|e| e.into_inner()) =
                        RuntimeKeyPool::default();
                }
            }
        }
    }
}

#[cfg(test)]
pub(crate) fn reset_foreground_keys_flag_for_test() {
    VAULT_LIFECYCLE.lock().unwrap().foreground = [false; 2];
}

fn runtime_key_pool(
    slot_ids: Vec<String>,
    secrets: Vec<String>,
    legacy_slot: Option<String>,
) -> RuntimeKeyPool {
    let keys = slot_ids
        .into_iter()
        .zip(secrets.into_iter().map(Zeroizing::new))
        .map(|(id, secret)| (id, normalize_secret(secret)))
        .filter(|(_, secret)| !secret.is_empty())
        .collect();
    RuntimeKeyPool { legacy_slot, keys }
}

pub(super) fn set_runtime_model_keys(
    image: bool,
    slot_ids: Vec<String>,
    secrets: Vec<String>,
    legacy_slot: Option<String>,
) {
    let pool = runtime_key_pool(slot_ids, secrets, legacy_slot);
    let mut lifecycle = VAULT_LIFECYCLE.lock().unwrap_or_else(|e| e.into_inner());
    *key_pool(image).lock().unwrap_or_else(|e| e.into_inner()) = pool;
    lifecycle.foreground[image as usize] = true;
}

pub(super) fn load_model_key_slot(card_id: String, image: bool) -> Option<String> {
    let state = state_mutex().lock().unwrap_or_else(|e| e.into_inner());
    let models = state.models_for(Some(&card_id))?;
    let pool = key_pool(image).lock().unwrap_or_else(|e| e.into_inner());
    pool.bound_slot(models.binding(image)).map(str::to_owned)
}

pub(super) fn bind_model_key_slot(
    card_id: String,
    image: bool,
    slot_id: Option<String>,
) -> Result<(), String> {
    update_state(|state| {
        let models = state.models_for_mut(Some(&card_id))?;
        set_model_key_binding(models, image, slot_id)
    })
}

pub(super) fn set_model_key_binding(
    models: &mut CardModels,
    image: bool,
    slot: Option<String>,
) -> Result<(), String> {
    if let Some(id) = &slot {
        let pool = key_pool(image).lock().unwrap_or_else(|e| e.into_inner());
        if !pool.keys.contains_key(id) {
            return Err("未找到对应的密钥槽位".into());
        }
    }
    let binding = if image {
        &mut models.image_key_slot
    } else {
        &mut models.text_key_slot
    };
    *binding = Some(slot.unwrap_or_default());
    Ok(())
}

fn normalize_secret(raw: Zeroizing<String>) -> Zeroizing<String> {
    let trimmed = raw.trim();
    let end = trimmed.floor_char_boundary(MAX_API_KEY_BYTES.min(trimmed.len()));
    if end == raw.len() {
        raw
    } else {
        Zeroizing::new(trimmed[..end].to_owned())
    }
}

fn same_origin(left: &str, right: &str) -> bool {
    match (Url::parse(left), Url::parse(right)) {
        (Ok(left), Ok(right)) => left.origin() == right.origin(),
        _ => false,
    }
}

pub(super) fn image_key_for(models: &CardModels, url: &str) -> Option<(Zeroizing<String>, bool)> {
    let image = key_pool(true).lock().unwrap_or_else(|e| e.into_inner());
    if let Some(slot) = image.bound_slot(&models.image_key_slot) {
        return image
            .keys
            .get(slot)
            .filter(|_| same_origin(url, &models.image_provider.base_url))
            .map(|key| (key.clone(), false));
    }
    drop(image);
    if !same_origin(url, &models.base_url) {
        return None;
    }
    let text = key_pool(false).lock().unwrap_or_else(|e| e.into_inner());
    text.key(&models.text_key_slot)
        .map(|key| (key.clone(), true))
}

pub(super) fn request_secret(
    explicit: Option<Zeroizing<String>>,
    saved: impl FnOnce() -> Zeroizing<String>,
) -> Zeroizing<String> {
    explicit
        .map(normalize_secret)
        .filter(|key| !key.is_empty())
        .unwrap_or_else(saved)
}

pub(super) fn image_secret_for(
    models: &CardModels,
    url: &str,
    explicit: Option<Zeroizing<String>>,
) -> Zeroizing<String> {
    request_secret(explicit, || {
        image_key_for(models, url).map_or_else(Default::default, |(key, _)| key)
    })
}

pub(super) fn image_probe_secret(
    card_id: Option<&str>,
    endpoint: &EndpointValidationDto,
    explicit: Option<Zeroizing<String>>,
) -> Zeroizing<String> {
    let state = state_mutex()
        .lock()
        .unwrap_or_else(|error| error.into_inner());
    state
        .models_for(card_id)
        .map_or_else(Default::default, |models| {
            image_secret_for(models, &endpoint.normalized_base_url, explicit)
        })
}

pub(super) fn clone_text_key(models: &CardModels) -> Zeroizing<String> {
    let pool = key_pool(false).lock().unwrap_or_else(|e| e.into_inner());
    pool.key(&models.text_key_slot).cloned().unwrap_or_default()
}

pub(super) fn text_probe_secret(
    models: &CardModels,
    endpoint: &EndpointValidationDto,
    explicit: Option<Zeroizing<String>>,
) -> Zeroizing<String> {
    request_secret(explicit, || {
        if same_origin(&endpoint.normalized_base_url, &models.base_url) {
            clone_text_key(models)
        } else {
            Zeroizing::default()
        }
    })
}

pub(super) fn mask_secret_preview_internal(trimmed: &str) -> String {
    if trimmed.is_empty() {
        return String::new();
    }
    let char_count = trimmed.chars().count();
    if char_count <= 8 {
        return "••••••••".to_string();
    }
    let prefix_len = if trimmed.starts_with("sk-ant-") {
        7
    } else if trimmed.starts_with("sk-") || trimmed.starts_with("AIza") {
        4
    } else {
        3
    };
    let prefix_end = trimmed
        .char_indices()
        .nth(prefix_len.min(char_count - 5))
        .unwrap()
        .0;
    let suffix_start = trimmed.char_indices().rev().nth(3).unwrap().0;
    format!(
        "{}••••••{}",
        &trimmed[..prefix_end],
        &trimmed[suffix_start..]
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::provider_config::storage::STATE_TEST_LOCK;
    use serde_json::{json, Value};

    fn envelope(version: u8, payload: Value) -> Vec<u8> {
        serde_json::to_vec(&json!({"version": version, "value": payload.to_string()})).unwrap()
    }

    #[test]
    fn bound_vault_does_not_treat_compatibility_index_as_default() {
        let payload = envelope(
            3,
            json!({
                "ids": ["one", "two"], "keys": ["fixture-one", "fixture-two"],
                "active": 0, "legacy": null,
            }),
        );
        let pool = decode_runtime_vault(&payload).unwrap();
        assert!(pool.key(&None).is_none());
        assert!(pool.key(&Some(String::new())).is_none());
        assert_eq!(
            pool.key(&Some("two".into())).map(|key| key.as_str()),
            Some("fixture-two"),
        );

        let migrated = decode_runtime_vault(&envelope(
            2,
            json!({"keys": ["fixture-one", "fixture-two"], "active": 1}),
        ))
        .unwrap();
        assert_eq!(migrated.legacy_slot.as_deref(), Some("legacy-1"));
        assert_eq!(migrated.key(&None).map(|key| key.as_str()), Some("fixture-two"));
    }

    #[test]
    fn jni_vault_cannot_overwrite_or_clear_foreground_keys() {
        let _state_lock = STATE_TEST_LOCK.lock().unwrap();
        let previous_text = std::mem::take(&mut *key_pool(false).lock().unwrap());
        let previous_image = std::mem::take(&mut *key_pool(true).lock().unwrap());
        let previous_foreground = VAULT_LIFECYCLE.lock().unwrap().foreground;
        reset_foreground_keys_flag_for_test();
        let slot = Some("role-slot".to_string());
        let text_key = || key_pool(false).lock().unwrap().key(&slot).cloned();
        let image_key = || key_pool(true).lock().unwrap().key(&slot).cloned();
        let background = envelope(
            3,
            json!({"ids": ["role-slot"], "keys": ["fixture-cold"], "legacy": null}),
        );
        let guard = HeadlessVaultGuard::enter(&background, &background).unwrap();
        assert_eq!(text_key().as_deref().map(String::as_str), Some("fixture-cold"));
        set_runtime_model_keys(
            false,
            vec!["role-slot".into()],
            vec!["fixture-current".into()],
            None,
        );
        let other_guard = HeadlessVaultGuard::enter(&background, &background).unwrap();
        assert_eq!(text_key().as_deref().map(String::as_str), Some("fixture-current"));
        assert_eq!(image_key().as_deref().map(String::as_str), Some("fixture-cold"));
        drop(guard);
        assert!(image_key().is_some());
        drop(other_guard);
        assert_eq!(text_key().as_deref().map(String::as_str), Some("fixture-current"));
        assert!(image_key().is_none());

        *key_pool(false).lock().unwrap() = previous_text;
        *key_pool(true).lock().unwrap() = previous_image;
        VAULT_LIFECYCLE.lock().unwrap().foreground = previous_foreground;
    }
}
