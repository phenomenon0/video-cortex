//! Canonical `.scene.cowrie` / `.film.cowrie` bundle format, strict JSON <-> Cowrie
//! bidirectional conversion, native binary asset embedding, fail-closed trust enforcement,
//! and canonical per-scene incremental render caching backed by `cowrie-core`.

use std::collections::BTreeMap;
use std::fmt;
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use cowrie_core::CowrieError;
use cowrie_core::canonical::{
    MAX_DEPTH, Value as CowrieValue, canonicalize_f64_bits, decode_frame_strict, dtype_to_str,
    encode_frame, is_valid_header_meta,
};
use cowrie_core::sha256::{Sha256, sha256_hex, to_hex};
use cowrie_core::trust::{authority_label as cowrie_authority_label, is_secret_path, is_tainted};
use serde::{Deserialize, Serialize};

pub use cowrie_core::trust::{
    AUTH_MODEL_SYNTH, AUTH_SYS_POLICY, AUTH_UNTRUSTED_EXT, AUTH_VERIFIED_TOOL, BIT_TAINTED,
    EPI_DERIVED, EPI_ESTIMATED, EPI_OBSERVED,
};

/// Top-level format identifier for vello-motion Cowrie bundles.
pub const BUNDLE_FORMAT_V1: &str = "vello-motion.bundle.v1";

/// Bundle kind for a single `SceneIr`.
pub const BUNDLE_KIND_SCENE: &str = "scene";

/// Bundle kind for a multi-scene `FilmIr`.
pub const BUNDLE_KIND_FILM: &str = "film";

/// URI prefix required for all asset references inside untrusted/tainted bundles.
pub const ASSET_URI_PREFIX: &str = "asset://";

/// Format identifier for canonical `<cid>.meta.cowrie` segment cache metadata frames.
pub const CACHE_META_FORMAT_V1: &str = "vello-motion.cache-meta.v1";

/// Domain-separation tag for canonical per-scene render cache CID computation.
pub const SCENE_CID_SCHEMA_V1: &str = "vello-motion.scene-cid.v1";

static TMP_FILE_SEQ: AtomicU64 = AtomicU64::new(0);

/// Result alias for `cowrie_bundle` operations.
pub type BundleResult<T> = std::result::Result<T, BundleError>;

/// Structured errors for canonical Cowrie bundle compilation, verification,
/// fail-closed trust gating, and incremental render caching.
#[derive(Debug)]
pub enum BundleError {
    /// Underlying strict canonical Cowrie codec or verification error.
    Cowrie(CowrieError),
    /// Filesystem I/O failure.
    Io {
        path: Option<PathBuf>,
        source: io::Error,
    },
    /// JSON serialization or `SceneIr` deserialization error.
    Json(serde_json::Error),
    /// Non-finite IEEE-754 floating-point value (`NaN`, `+Inf`, `-Inf`) rejected.
    NonFiniteFloat(f64),
    /// Encountered a Cowrie value variant unsupported in a strict schema position.
    UnsupportedCowrieValue(&'static str),
    /// Bundle structure or schema field violated `vello-motion.bundle.v1`.
    InvalidBundleFormat(String),
    /// Bundle `kind` was neither `"scene"` nor `"film"`.
    InvalidBundleKind(String),
    /// Authority/epistemic header metadata is invalid per Cowrie Plane A rules.
    InvalidTrustHeader { authority: u8, epistemic: u8 },
    /// Wire header `(authority, epistemic)` disagrees with the payload `"trust"` map
    /// or attempts to downgrade taint.
    TrustHeaderMismatch {
        header_authority: u8,
        header_epistemic: u8,
        body_authority: u8,
        body_epistemic: u8,
        body_tainted: bool,
    },
    /// Embedded asset name is empty, contains traversal (`..`), or violates hygiene rules.
    InvalidAssetName(String),
    /// Fail-closed trust membrane blocked an untrusted/tainted bundle from touching a
    /// host filesystem path, external URI, or unembedded asset reference.
    TaintedExternalPathBlocked {
        field_path: String,
        value: String,
        reason: String,
    },
    /// Cache CID is not a canonical 64-character lowercase SHA-256 hex string.
    InvalidCacheCid(String),
}

impl fmt::Display for BundleError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Cowrie(err) => write!(f, "Cowrie canonical error: {} (code={})", err, err.code()),
            Self::Io {
                path: Some(p),
                source,
            } => write!(f, "I/O error at {}: {}", p.display(), source),
            Self::Io { path: None, source } => write!(f, "I/O error: {}", source),
            Self::Json(err) => write!(f, "JSON error: {}", err),
            Self::NonFiniteFloat(v) => write!(f, "non-finite float rejected: {}", v),
            Self::UnsupportedCowrieValue(kind) => {
                write!(f, "unsupported Cowrie value kind in this context: {}", kind)
            }
            Self::InvalidBundleFormat(msg) => write!(f, "invalid Cowrie bundle format: {}", msg),
            Self::InvalidBundleKind(kind) => {
                write!(
                    f,
                    "invalid Cowrie bundle kind '{}': expected '{}' or '{}'",
                    kind, BUNDLE_KIND_SCENE, BUNDLE_KIND_FILM
                )
            }
            Self::InvalidTrustHeader {
                authority,
                epistemic,
            } => write!(
                f,
                "invalid Cowrie trust header: authority=0x{:02x}, epistemic=0x{:02x}",
                authority, epistemic
            ),
            Self::TrustHeaderMismatch {
                header_authority,
                header_epistemic,
                body_authority,
                body_epistemic,
                body_tainted,
            } => write!(
                f,
                "Cowrie trust header/body mismatch: header=(auth=0x{:02x}, epi=0x{:02x}) vs body=(auth=0x{:02x}, epi=0x{:02x}, tainted={})",
                header_authority, header_epistemic, body_authority, body_epistemic, body_tainted
            ),
            Self::InvalidAssetName(name) => {
                write!(f, "invalid embedded asset name '{}'", name)
            }
            Self::TaintedExternalPathBlocked {
                field_path,
                value,
                reason,
            } => write!(
                f,
                "TaintedExternalPathBlocked at '{}': '{}' ({})",
                field_path, value, reason
            ),
            Self::InvalidCacheCid(cid) => {
                write!(
                    f,
                    "invalid cache CID '{}': expected 64 lowercase hex characters",
                    cid
                )
            }
        }
    }
}

impl std::error::Error for BundleError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::Cowrie(err) => Some(err),
            Self::Io { source, .. } => Some(source),
            Self::Json(err) => Some(err),
            _ => None,
        }
    }
}

impl From<CowrieError> for BundleError {
    fn from(err: CowrieError) -> Self {
        Self::Cowrie(err)
    }
}

impl From<serde_json::Error> for BundleError {
    fn from(err: serde_json::Error) -> Self {
        Self::Json(err)
    }
}

/// Out-of-band authority, epistemic status, and sticky taint metadata carried both
/// in the Cowrie Plane A frame header and inside the canonical bundle `"trust"` object.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct BundleTrust {
    pub authority: u8,
    pub epistemic: u8,
    pub tainted: bool,
}

impl Default for BundleTrust {
    fn default() -> Self {
        Self::trusted()
    }
}

impl BundleTrust {
    /// Local verified-tool bundle (trusted, observed, untainted).
    pub const fn trusted() -> Self {
        Self {
            authority: AUTH_VERIFIED_TOOL,
            epistemic: EPI_OBSERVED,
            tainted: false,
        }
    }

    /// System-policy bundle (highest authority, observed, untainted).
    pub const fn sys_policy() -> Self {
        Self {
            authority: AUTH_SYS_POLICY,
            epistemic: EPI_OBSERVED,
            tainted: false,
        }
    }

    /// Untrusted external bundle (always tainted; fail-closed path gate enforced on load).
    pub const fn untrusted() -> Self {
        Self {
            authority: AUTH_UNTRUSTED_EXT,
            epistemic: EPI_OBSERVED,
            tainted: true,
        }
    }

    /// Model-synthesized bundle with explicit sticky taint propagation.
    pub const fn model_synth(tainted: bool) -> Self {
        Self {
            authority: if tainted {
                AUTH_MODEL_SYNTH | BIT_TAINTED
            } else {
                AUTH_MODEL_SYNTH
            },
            epistemic: EPI_DERIVED,
            tainted,
        }
    }

    /// Returns `true` if this bundle carries untrusted origin (`AUTH_UNTRUSTED_EXT`),
    /// sticky causal taint (`BIT_TAINTED`), or `self.tainted == true`.
    #[inline]
    pub fn is_tainted(&self) -> bool {
        self.tainted || is_tainted(self.authority)
    }

    /// Wire authority byte written into the Cowrie `COWR` frame header.
    /// Ensures `BIT_TAINTED` is set on the wire whenever `self.tainted` is `true`
    /// on a non-`AUTH_UNTRUSTED_EXT` lane so zero-alloc frame verification agrees.
    #[inline]
    pub fn effective_wire_authority(&self) -> u8 {
        if self.tainted && !is_tainted(self.authority) {
            self.authority | BIT_TAINTED
        } else {
            self.authority
        }
    }

    /// Human-readable Cowrie authority label (e.g. `"VERIFIED_TOOL"`, `"UNTRUSTED_EXT"`).
    pub fn authority_label(&self) -> String {
        cowrie_authority_label(self.effective_wire_authority())
    }

    /// Validate against Cowrie Plane A header rules and enforce sticky taint consistency.
    pub fn normalized(self) -> BundleResult<Self> {
        let wire_authority = self.effective_wire_authority();
        if !is_valid_header_meta(wire_authority, self.epistemic) {
            return Err(BundleError::InvalidTrustHeader {
                authority: self.authority,
                epistemic: self.epistemic,
            });
        }
        let eff_tainted = self.tainted || is_tainted(wire_authority);
        Ok(Self {
            authority: wire_authority,
            epistemic: self.epistemic,
            tainted: eff_tainted,
        })
    }
}

/// Output of compiling a JSON IR + binary assets into a canonical `.scene.cowrie` bundle.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CompiledBundle {
    pub bytes: Vec<u8>,
    pub cid_hex: String,
    pub json_bytes_len: usize,
    pub cowrie_bytes_len: usize,
}

/// Verified, trust-gated result of loading a canonical `.scene.cowrie` or `.film.cowrie` bundle.
#[derive(Debug, Clone, PartialEq)]
pub struct LoadedBundle {
    pub kind: String,
    pub ir_json: serde_json::Value,
    pub cid_hex: String,
    pub raw_bytes_len: usize,
    pub assets: BTreeMap<String, Vec<u8>>,
    pub trust: BundleTrust,
}

impl LoadedBundle {
    /// Resolve either an `"asset://<name>"` URI or a bare embedded `<name>` against `self.assets`.
    pub fn resolve_asset(&self, uri_or_name: &str) -> Option<&[u8]> {
        let key = uri_or_name
            .strip_prefix(ASSET_URI_PREFIX)
            .unwrap_or(uri_or_name);
        self.assets.get(key).map(Vec::as_slice)
    }

    /// Deserialize `self.ir_json` into a typed `SceneIr` (requires `kind == "scene"`).
    pub fn into_scene_ir(&self) -> BundleResult<crate::ir::SceneIr> {
        if self.kind != BUNDLE_KIND_SCENE {
            return Err(BundleError::InvalidBundleKind(self.kind.clone()));
        }
        let scene_ir: crate::ir::SceneIr = serde_json::from_value(self.ir_json.clone())?;
        Ok(scene_ir)
    }
}

/// Convert a finite `f64` into a canonical `cowrie_core::canonical::Value::FloatBits`,
/// rejecting `NaN`, `+Inf`, and `-Inf` cleanly.
pub fn f64_to_cowrie(f: f64) -> BundleResult<CowrieValue> {
    if !f.is_finite() {
        return Err(BundleError::NonFiniteFloat(f));
    }
    Ok(CowrieValue::from_f64(f))
}

/// Strict converter from `serde_json::Value` to canonical `cowrie_core::canonical::Value`.
///
/// - Preserves `null`, `bool`, `i64`, `u64`, finite `f64` (canonicalizing `-0.0 -> +0.0`
///   and rejecting non-finite floats), `string`, `array`, and `object`.
/// - Sorts all object keys deterministically in UTF-8 byte order to match Cowrie Plane A.
/// - Enforces `cowrie_core::canonical::MAX_DEPTH`.
pub fn json_to_cowrie(value: &serde_json::Value) -> BundleResult<CowrieValue> {
    json_to_cowrie_depth(value, 0)
}

fn json_to_cowrie_depth(value: &serde_json::Value, depth: usize) -> BundleResult<CowrieValue> {
    if depth > MAX_DEPTH {
        return Err(BundleError::Cowrie(CowrieError::MaxDepth));
    }
    match value {
        serde_json::Value::Null => Ok(CowrieValue::Null),
        serde_json::Value::Bool(b) => Ok(CowrieValue::Bool(*b)),
        serde_json::Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                Ok(CowrieValue::Int(i))
            } else if let Some(u) = n.as_u64() {
                Ok(CowrieValue::Uint(u))
            } else if let Some(f) = n.as_f64() {
                f64_to_cowrie(f)
            } else {
                Err(BundleError::NonFiniteFloat(f64::NAN))
            }
        }
        serde_json::Value::String(s) => Ok(CowrieValue::Str(s.clone())),
        serde_json::Value::Array(items) => {
            let mut out = Vec::with_capacity(items.len());
            for item in items {
                out.push(json_to_cowrie_depth(item, depth + 1)?);
            }
            Ok(CowrieValue::Array(out))
        }
        serde_json::Value::Object(map) => {
            let mut entries = Vec::with_capacity(map.len());
            for (k, v) in map {
                entries.push((k.clone(), json_to_cowrie_depth(v, depth + 1)?));
            }
            entries.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));
            Ok(CowrieValue::Map(entries))
        }
    }
}

/// Strict converter from `cowrie_core::canonical::Value` to `serde_json::Value`.
///
/// - Rejects non-finite floats (`NaN`, `+Inf`, `-Inf`) cleanly with `BundleError::NonFiniteFloat`.
/// - Rejects duplicate map keys with `BundleError::Cowrie(CowrieError::DuplicateKey)`.
/// - Represents `Value::Bytes` as `{"$bytes": "<hex>"}` and `Value::TensorRef` as
///   `{"$tensor": ..., "dtype": ..., "shape": [...], "space": ...}` matching `cowrie-core`
///   conventions (embedded bundle assets are decoded directly via [`cowrie_to_assets`] without
///   any hex/Base64 encoding).
pub fn cowrie_to_json(value: &CowrieValue) -> BundleResult<serde_json::Value> {
    cowrie_to_json_depth(value, 0)
}

fn cowrie_to_json_depth(value: &CowrieValue, depth: usize) -> BundleResult<serde_json::Value> {
    if depth > MAX_DEPTH {
        return Err(BundleError::Cowrie(CowrieError::MaxDepth));
    }
    match value {
        CowrieValue::Null => Ok(serde_json::Value::Null),
        CowrieValue::Bool(b) => Ok(serde_json::Value::Bool(*b)),
        CowrieValue::Int(i) => Ok(serde_json::Value::Number(serde_json::Number::from(*i))),
        CowrieValue::Uint(u) => Ok(serde_json::Value::Number(serde_json::Number::from(*u))),
        CowrieValue::FloatBits(bits) => {
            let f = f64::from_bits(canonicalize_f64_bits(*bits));
            if !f.is_finite() {
                return Err(BundleError::NonFiniteFloat(f));
            }
            let num = serde_json::Number::from_f64(f).ok_or(BundleError::NonFiniteFloat(f))?;
            Ok(serde_json::Value::Number(num))
        }
        CowrieValue::Str(s) => Ok(serde_json::Value::String(s.clone())),
        CowrieValue::Bytes(raw) => {
            let mut m = serde_json::Map::new();
            m.insert("$bytes".to_string(), serde_json::Value::String(to_hex(raw)));
            Ok(serde_json::Value::Object(m))
        }
        CowrieValue::Array(items) => {
            let mut out = Vec::with_capacity(items.len());
            for item in items {
                out.push(cowrie_to_json_depth(item, depth + 1)?);
            }
            Ok(serde_json::Value::Array(out))
        }
        CowrieValue::Map(entries) => {
            let mut map = serde_json::Map::new();
            for (k, v) in entries {
                let converted = cowrie_to_json_depth(v, depth + 1)?;
                if map.insert(k.clone(), converted).is_some() {
                    return Err(BundleError::Cowrie(CowrieError::DuplicateKey));
                }
            }
            Ok(serde_json::Value::Object(map))
        }
        CowrieValue::TensorRef {
            arena_idx,
            dtype,
            dims,
            space,
        } => {
            let dt = dtype_to_str(*dtype).ok_or(BundleError::Cowrie(CowrieError::InvalidContract))?;
            let mut m = serde_json::Map::new();
            m.insert(
                "$tensor".to_string(),
                serde_json::Value::Number(serde_json::Number::from(*arena_idx)),
            );
            m.insert("dtype".to_string(), serde_json::Value::String(dt.to_string()));
            m.insert(
                "shape".to_string(),
                serde_json::Value::Array(
                    dims.iter()
                        .map(|d| serde_json::Value::Number(serde_json::Number::from(*d)))
                        .collect(),
                ),
            );
            m.insert("space".to_string(), serde_json::Value::String(space.clone()));
            Ok(serde_json::Value::Object(m))
        }
    }
}

/// Validate an embedded asset key name (e.g. `"font.ttf"`, `"fonts/Inter-Bold.ttf"`,
/// `"audio/ch1_vo.wav"`). Rejects empty names, traversal (`..`, `.`), leading/trailing
/// slashes, backslashes, schemes (`:`), query/fragment delimiters (`?`, `#`), and control chars.
pub fn validate_asset_name(name: &str) -> BundleResult<()> {
    if name.is_empty() || name.len() > 512 {
        return Err(BundleError::InvalidAssetName(name.to_string()));
    }
    if name.trim() != name
        || name.starts_with('/')
        || name.ends_with('/')
        || name.contains('\\')
        || name.contains(':')
        || name.contains('?')
        || name.contains('#')
        || name.chars().any(|c| c.is_control())
    {
        return Err(BundleError::InvalidAssetName(name.to_string()));
    }
    for seg in name.split('/') {
        if seg.is_empty() || seg == "." || seg == ".." {
            return Err(BundleError::InvalidAssetName(name.to_string()));
        }
    }
    Ok(())
}

/// Convert an embedded binary asset map into a canonical `CowrieValue::Map` of native
/// `CowrieValue::Bytes` (zero Base64 expansion).
pub fn assets_to_cowrie(assets: &BTreeMap<String, Vec<u8>>) -> BundleResult<CowrieValue> {
    let mut entries = Vec::with_capacity(assets.len());
    for (name, bytes) in assets {
        validate_asset_name(name)?;
        entries.push((name.clone(), CowrieValue::Bytes(bytes.clone())));
    }
    entries.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));
    Ok(CowrieValue::Map(entries))
}

/// Extract a native binary asset map from a `CowrieValue::Map` whose values must all be
/// `CowrieValue::Bytes`.
pub fn cowrie_to_assets(value: &CowrieValue) -> BundleResult<BTreeMap<String, Vec<u8>>> {
    let entries = value.as_map().ok_or_else(|| {
        BundleError::InvalidBundleFormat("bundle 'assets' field must be a Cowrie map".to_string())
    })?;
    let mut assets = BTreeMap::new();
    for (name, val) in entries {
        validate_asset_name(name)?;
        let raw = match val {
            CowrieValue::Bytes(b) => b.clone(),
            _ => {
                return Err(BundleError::InvalidBundleFormat(format!(
                    "embedded asset '{}' must be native Cowrie Bytes",
                    name
                )));
            }
        };
        if assets.insert(name.clone(), raw).is_some() {
            return Err(BundleError::Cowrie(CowrieError::DuplicateKey));
        }
    }
    Ok(assets)
}

/// Compile a declarative JSON IR (`SceneIr` or `FilmIr`) plus native binary assets and
/// trust metadata into an exact canonical `COWR` bundle.
///
/// Key ordering and whitespace differences in the source JSON produce byte-for-byte
/// identical Cowrie bytes and an identical 64-char SHA-256 `cid_hex`.
pub fn compile_json_to_cowrie(
    ir_json: &serde_json::Value,
    kind: &str,
    assets: &BTreeMap<String, Vec<u8>>,
    trust: BundleTrust,
) -> BundleResult<CompiledBundle> {
    if kind != BUNDLE_KIND_SCENE && kind != BUNDLE_KIND_FILM {
        return Err(BundleError::InvalidBundleKind(kind.to_string()));
    }
    let norm_trust = trust.normalized()?;
    let json_bytes_len = serde_json::to_vec(ir_json)?.len();

    let ir_cowrie = json_to_cowrie(ir_json)?;
    let assets_cowrie = assets_to_cowrie(assets)?;
    let trust_cowrie = CowrieValue::Map(vec![
        (
            "authority".to_string(),
            CowrieValue::Int(norm_trust.authority as i64),
        ),
        (
            "epistemic".to_string(),
            CowrieValue::Int(norm_trust.epistemic as i64),
        ),
        ("tainted".to_string(), CowrieValue::Bool(norm_trust.tainted)),
    ]);

    let root = CowrieValue::Map(vec![
        ("assets".to_string(), assets_cowrie),
        (
            "format".to_string(),
            CowrieValue::Str(BUNDLE_FORMAT_V1.to_string()),
        ),
        ("ir".to_string(), ir_cowrie),
        ("kind".to_string(), CowrieValue::Str(kind.to_string())),
        ("trust".to_string(), trust_cowrie),
    ]);

    let bytes = encode_frame(&root, norm_trust.authority, norm_trust.epistemic)?;
    let cid_hex = sha256_hex(&bytes);
    let cowrie_bytes_len = bytes.len();

    Ok(CompiledBundle {
        bytes,
        cid_hex,
        json_bytes_len,
        cowrie_bytes_len,
    })
}

/// Atomically write a compiled `.scene.cowrie` / `.film.cowrie` bundle to disk.
pub fn write_cowrie_bundle(path: &Path, bundle: &CompiledBundle) -> BundleResult<()> {
    write_bytes_atomic(path, &bundle.bytes)
}

/// Strictly decode and trust-gate a canonical `.scene.cowrie` / `.film.cowrie` bundle from bytes.
pub fn decode_cowrie_bundle(raw: &[u8]) -> BundleResult<LoadedBundle> {
    let frame = decode_frame_strict(raw)?;
    let cid_hex = sha256_hex(raw);

    let entries = frame.value.as_map().ok_or_else(|| {
        BundleError::InvalidBundleFormat("bundle root must be a Cowrie map".to_string())
    })?;

    let mut format_opt: Option<&str> = None;
    let mut kind_opt: Option<&str> = None;
    let mut ir_opt: Option<&CowrieValue> = None;
    let mut assets_opt: Option<&CowrieValue> = None;
    let mut trust_opt: Option<&CowrieValue> = None;

    for (k, v) in entries {
        match k.as_str() {
            "format" => {
                format_opt = Some(v.as_str().ok_or_else(|| {
                    BundleError::InvalidBundleFormat("bundle 'format' must be a string".to_string())
                })?);
            }
            "kind" => {
                kind_opt = Some(v.as_str().ok_or_else(|| {
                    BundleError::InvalidBundleFormat("bundle 'kind' must be a string".to_string())
                })?);
            }
            "ir" => {
                ir_opt = Some(v);
            }
            "assets" => {
                assets_opt = Some(v);
            }
            "trust" => {
                trust_opt = Some(v);
            }
            other => {
                return Err(BundleError::InvalidBundleFormat(format!(
                    "unexpected top-level bundle key '{}'",
                    other
                )));
            }
        }
    }

    let format = format_opt.ok_or_else(|| {
        BundleError::InvalidBundleFormat("missing required top-level key 'format'".to_string())
    })?;
    if format != BUNDLE_FORMAT_V1 {
        return Err(BundleError::InvalidBundleFormat(format!(
            "unsupported bundle format '{}': expected '{}'",
            format, BUNDLE_FORMAT_V1
        )));
    }

    let kind = kind_opt.ok_or_else(|| {
        BundleError::InvalidBundleFormat("missing required top-level key 'kind'".to_string())
    })?;
    if kind != BUNDLE_KIND_SCENE && kind != BUNDLE_KIND_FILM {
        return Err(BundleError::InvalidBundleKind(kind.to_string()));
    }

    let trust_val = trust_opt.ok_or_else(|| {
        BundleError::InvalidBundleFormat("missing required top-level key 'trust'".to_string())
    })?;
    let trust = parse_and_verify_trust(trust_val, frame.authority, frame.epistemic)?;

    let assets_val = assets_opt.ok_or_else(|| {
        BundleError::InvalidBundleFormat("missing required top-level key 'assets'".to_string())
    })?;
    let assets = cowrie_to_assets(assets_val)?;

    let ir_val = ir_opt.ok_or_else(|| {
        BundleError::InvalidBundleFormat("missing required top-level key 'ir'".to_string())
    })?;
    let ir_json = cowrie_to_json(ir_val)?;

    // Fail-Closed Trust Gate: untrusted or tainted bundles may NEVER reference host paths.
    enforce_bundle_trust_gate(&ir_json, &assets, trust)?;

    Ok(LoadedBundle {
        kind: kind.to_string(),
        ir_json,
        cid_hex,
        raw_bytes_len: raw.len(),
        assets,
        trust,
    })
}

/// Read, strictly decode, and trust-gate a canonical `.scene.cowrie` / `.film.cowrie` file.
pub fn load_cowrie_bundle(path: &Path) -> BundleResult<LoadedBundle> {
    let raw = fs::read(path).map_err(|source| BundleError::Io {
        path: Some(path.to_path_buf()),
        source,
    })?;
    decode_cowrie_bundle(&raw)
}

fn parse_and_verify_trust(
    val: &CowrieValue,
    header_authority: u8,
    header_epistemic: u8,
) -> BundleResult<BundleTrust> {
    let entries = val.as_map().ok_or_else(|| {
        BundleError::InvalidBundleFormat("bundle 'trust' field must be a Cowrie map".to_string())
    })?;

    let mut authority_opt: Option<u8> = None;
    let mut epistemic_opt: Option<u8> = None;
    let mut tainted_opt: Option<bool> = None;

    for (k, v) in entries {
        match k.as_str() {
            "authority" => {
                authority_opt = Some(cowrie_to_u8(v).ok_or_else(|| {
                    BundleError::InvalidBundleFormat(
                        "bundle 'trust.authority' must be an integer in 0..=255".to_string(),
                    )
                })?);
            }
            "epistemic" => {
                epistemic_opt = Some(cowrie_to_u8(v).ok_or_else(|| {
                    BundleError::InvalidBundleFormat(
                        "bundle 'trust.epistemic' must be an integer in 0..=255".to_string(),
                    )
                })?);
            }
            "tainted" => match v {
                CowrieValue::Bool(b) => tainted_opt = Some(*b),
                _ => {
                    return Err(BundleError::InvalidBundleFormat(
                        "bundle 'trust.tainted' must be a boolean".to_string(),
                    ));
                }
            },
            other => {
                return Err(BundleError::InvalidBundleFormat(format!(
                    "unexpected key '{}' inside bundle 'trust'",
                    other
                )));
            }
        }
    }

    let body_authority = authority_opt.ok_or_else(|| {
        BundleError::InvalidBundleFormat("missing required key 'trust.authority'".to_string())
    })?;
    let body_epistemic = epistemic_opt.ok_or_else(|| {
        BundleError::InvalidBundleFormat("missing required key 'trust.epistemic'".to_string())
    })?;
    let body_tainted = tainted_opt.ok_or_else(|| {
        BundleError::InvalidBundleFormat("missing required key 'trust.tainted'".to_string())
    })?;

    // Header and body trust metadata MUST match exactly, and sticky taint cannot be scrubbed.
    let header_tainted = is_tainted(header_authority);
    if body_authority != header_authority
        || body_epistemic != header_epistemic
        || body_tainted != header_tainted
    {
        return Err(BundleError::TrustHeaderMismatch {
            header_authority,
            header_epistemic,
            body_authority,
            body_epistemic,
            body_tainted,
        });
    }

    Ok(BundleTrust {
        authority: body_authority,
        epistemic: body_epistemic,
        tainted: body_tainted,
    })
}

/// Fail-Closed Trust Gate for untrusted or tainted bundles.
///
/// If `trust.tainted || (trust.authority & (AUTH_UNTRUSTED_EXT | BIT_TAINTED)) != 0`,
/// recursively inspects every font, file, audio, image, sprite, media, and scene path
/// inside `ir_json`. Any reference that escapes to a host filesystem path, external URI,
/// secret path, or unembedded `asset://` key is rejected with
/// [`BundleError::TaintedExternalPathBlocked`].
pub fn enforce_bundle_trust_gate(
    ir_json: &serde_json::Value,
    assets: &BTreeMap<String, Vec<u8>>,
    trust: BundleTrust,
) -> BundleResult<()> {
    if !trust.is_tainted() {
        return Ok(());
    }
    scan_tainted_value(ir_json, assets, "ir", ScanContext::Normal)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ScanContext {
    /// Normal IR traversal.
    Normal,
    /// Strict asset-URI-only context (e.g., inside `"fonts"` map or explicit path-bearing keys).
    RequireAssetUri,
    /// `font_family` field: allows either bare semantic family alias OR `"asset://<embedded>"`.
    FontFamily,
    /// Display/vector text field (`text`, `label`, `d`, etc.) where slash characters may appear naturally.
    DisplayText,
}

fn scan_tainted_value(
    value: &serde_json::Value,
    assets: &BTreeMap<String, Vec<u8>>,
    field_path: &str,
    ctx: ScanContext,
) -> BundleResult<()> {
    match value {
        serde_json::Value::Null | serde_json::Value::Bool(_) | serde_json::Value::Number(_) => {
            Ok(())
        }
        serde_json::Value::String(s) => match ctx {
            ScanContext::RequireAssetUri => validate_embedded_asset_uri(s, assets, field_path),
            ScanContext::FontFamily => validate_tainted_font_family(s, assets, field_path),
            ScanContext::DisplayText => Ok(()),
            ScanContext::Normal => validate_non_display_string(s, assets, field_path),
        },
        serde_json::Value::Array(items) => {
            for (idx, item) in items.iter().enumerate() {
                let child_path = format!("{}[{}]", field_path, idx);
                let child_ctx = match (ctx, item) {
                    // For arrays of objects under a media key like `"audio": [{ "src": "...", "volume": 0.9 }]`,
                    // inspect the object's fields normally so numeric/metadata siblings aren't misclassified.
                    (ScanContext::RequireAssetUri, serde_json::Value::Object(_)) => {
                        ScanContext::Normal
                    }
                    _ => ctx,
                };
                scan_tainted_value(item, assets, &child_path, child_ctx)?;
            }
            Ok(())
        }
        serde_json::Value::Object(map) => {
            for (k, v) in map {
                let child_path = format!("{}.{}", field_path, k);
                let child_ctx = classify_key_context(k, v, ctx);
                scan_tainted_value(v, assets, &child_path, child_ctx)?;
            }
            Ok(())
        }
    }
}

fn classify_key_context(
    key: &str,
    val: &serde_json::Value,
    parent_ctx: ScanContext,
) -> ScanContext {
    let lower = key.to_ascii_lowercase();
    if lower == "font_family" {
        return ScanContext::FontFamily;
    }
    if is_path_map_key(&lower) {
        return ScanContext::RequireAssetUri;
    }
    if is_path_bearing_key(&lower) {
        // An object like `"audio": { "src": "asset://vo.wav", "volume": 0.8 }` should have its
        // child fields classified individually, whereas a scalar string `"audio": "/etc/passwd"`
        // or string list `"audio": ["/etc/passwd"]` must strictly be an embedded `asset://` URI.
        return match val {
            serde_json::Value::Object(_) => ScanContext::Normal,
            _ => ScanContext::RequireAssetUri,
        };
    }
    if parent_ctx == ScanContext::RequireAssetUri {
        return ScanContext::RequireAssetUri;
    }
    if is_display_text_key(&lower) {
        return ScanContext::DisplayText;
    }
    ScanContext::Normal
}

fn is_path_map_key(lower: &str) -> bool {
    matches!(
        lower,
        "fonts" | "font_map" | "files" | "file_map" | "audio_files" | "sprites" | "images"
    )
}

fn is_path_bearing_key(lower: &str) -> bool {
    matches!(
        lower,
        "path"
            | "file"
            | "filepath"
            | "file_path"
            | "src"
            | "source"
            | "uri"
            | "url"
            | "href"
            | "font"
            | "font_path"
            | "font_file"
            | "font_src"
            | "font_uri"
            | "font_url"
            | "ttf"
            | "otf"
            | "audio"
            | "audio_path"
            | "audio_file"
            | "audio_src"
            | "audio_uri"
            | "audio_url"
            | "audio_tracks"
            | "voice_wav"
            | "bed_wav"
            | "narration_path"
            | "narration_file"
            | "music"
            | "music_path"
            | "music_file"
            | "sfx"
            | "sfx_path"
            | "sound"
            | "sound_path"
            | "voiceover"
            | "voiceover_path"
            | "wav"
            | "mp3"
            | "ogg"
            | "flac"
            | "aac"
            | "image"
            | "image_path"
            | "image_file"
            | "image_src"
            | "sprite"
            | "sprite_path"
            | "sprite_src"
            | "texture"
            | "texture_path"
            | "left_texture"
            | "right_texture"
            | "normal_texture"
            | "mr_texture"
            | "env_hdri"
            | "hdri"
            | "video"
            | "video_path"
            | "video_src"
            | "media"
            | "media_path"
            | "scene_path"
            | "scene_file"
            | "ir_path"
            | "ir_file"
            | "include"
            | "include_path"
            | "vq_path"
            | "vq_file"
            | "codes_path"
            | "shader_path"
            | "channels"
            | "output_path"
            | "out_path"
            | "asset"
            | "asset_path"
            | "asset_uri"
    ) || lower.ends_with("_path")
        || lower.ends_with("_paths")
        || lower.ends_with("_file")
        || lower.ends_with("_files")
        || lower.ends_with("_filepath")
        || lower.ends_with("_src")
        || lower.ends_with("_uri")
        || lower.ends_with("_url")
        || lower.ends_with("_dir")
        || lower.ends_with("_root")
        || lower.ends_with("_texture")
        || lower.ends_with("_hdri")
}

fn is_display_text_key(lower: &str) -> bool {
    matches!(
        lower,
        "text"
            | "label"
            | "sublabel"
            | "prefix"
            | "suffix"
            | "d"
            | "title"
            | "subtitle"
            | "caption"
            | "description"
            | "comment"
            | "notes"
            | "narration"
            | "camera_notes"
            | "director_notes"
            | "beat"
            | "speaker"
            | "inline"
    )
}

fn validate_embedded_asset_uri(
    raw: &str,
    assets: &BTreeMap<String, Vec<u8>>,
    field_path: &str,
) -> BundleResult<()> {
    // Built-in `procedural://` textures are pure in-memory synthesis (zero host I/O).
    if let Some(proc_name) = raw.strip_prefix("procedural://") {
        if !proc_name.is_empty()
            && proc_name
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
        {
            return Ok(());
        }
    }
    // Curated gallery `shader://<collection>/<slug>` URIs (strictly safe relative segments, zero traversal).
    if let Some(shader_rel) = raw.strip_prefix("shader://") {
        let valid_segments = !shader_rel.is_empty()
            && !shader_rel.starts_with('/')
            && !shader_rel.ends_with('/')
            && shader_rel.split('/').all(|seg| {
                !seg.is_empty()
                    && seg != "."
                    && seg != ".."
                    && seg
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
            });
        if valid_segments {
            return Ok(());
        }
    }
    let Some(asset_name) = raw.strip_prefix(ASSET_URI_PREFIX) else {
        return Err(BundleError::TaintedExternalPathBlocked {
            field_path: field_path.to_string(),
            value: raw.to_string(),
            reason: format!(
                "untrusted/tainted bundle may only reference embedded '{}<name>' assets",
                ASSET_URI_PREFIX
            ),
        });
    };

    if validate_asset_name(asset_name).is_err() {
        return Err(BundleError::TaintedExternalPathBlocked {
            field_path: field_path.to_string(),
            value: raw.to_string(),
            reason: "invalid or path-escaping asset URI".to_string(),
        });
    }

    if !assets.contains_key(asset_name) {
        return Err(BundleError::TaintedExternalPathBlocked {
            field_path: field_path.to_string(),
            value: raw.to_string(),
            reason: format!("referenced asset '{}' is not embedded in bundle", asset_name),
        });
    }

    Ok(())
}

fn validate_tainted_font_family(
    raw: &str,
    assets: &BTreeMap<String, Vec<u8>>,
    field_path: &str,
) -> BundleResult<()> {
    if raw.starts_with(ASSET_URI_PREFIX) {
        return validate_embedded_asset_uri(raw, assets, field_path);
    }

    // `FontLibrary::find_font_path` treats `font_family` as a direct filesystem path if it
    // starts with `/` or ends with `.ttf`/`.otf`. Reject any path-like or file-extension value!
    let lower = raw.to_ascii_lowercase();
    let looks_like_font_file = has_host_file_extension(&lower);
    if looks_like_external_path_or_uri(raw)
        || looks_like_font_file
        || raw.contains('/')
        || raw.contains('\\')
        || raw.starts_with('.')
        || raw.contains("..")
        || is_secret_path(raw, &[])
    {
        return Err(BundleError::TaintedExternalPathBlocked {
            field_path: field_path.to_string(),
            value: raw.to_string(),
            reason: "untrusted/tainted font_family may not reference a host path or font file; use a bare alias mapped to 'asset://<name>'".to_string(),
        });
    }

    Ok(())
}

fn validate_non_display_string(
    raw: &str,
    assets: &BTreeMap<String, Vec<u8>>,
    field_path: &str,
) -> BundleResult<()> {
    if raw.starts_with(ASSET_URI_PREFIX) {
        return validate_embedded_asset_uri(raw, assets, field_path);
    }
    let lower = raw.to_ascii_lowercase();
    if looks_like_external_path_or_uri(raw)
        || has_host_file_extension(&lower)
        || is_secret_path(raw, &[])
    {
        return Err(BundleError::TaintedExternalPathBlocked {
            field_path: field_path.to_string(),
            value: raw.to_string(),
            reason: "external filesystem path, URI, or secret path blocked in untrusted/tainted bundle".to_string(),
        });
    }
    Ok(())
}

fn looks_like_external_path_or_uri(raw: &str) -> bool {
    let s = raw.trim();
    if s.is_empty() {
        return false;
    }
    if s.contains('\0') {
        return true;
    }
    if s.starts_with('/')
        || s.starts_with('\\')
        || s.starts_with("~/")
        || s == "~"
        || s.starts_with("./")
        || s.starts_with("../")
        || s == ".."
        || s.starts_with("$HOME")
        || s.starts_with("${HOME}")
    {
        return true;
    }
    if s.contains("://") {
        return true;
    }
    if s.contains("/../") || s.contains("\\..\\") || s.ends_with("/..") || s.ends_with("\\..") {
        return true;
    }
    let bytes = s.as_bytes();
    if bytes.len() >= 3
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'/' || bytes[2] == b'\\')
    {
        return true;
    }
    false
}

fn has_host_file_extension(lower: &str) -> bool {
    const EXTS: &[&str] = &[
        ".ttf", ".otf", ".ttc", ".woff", ".woff2", ".pfb", ".pfa", ".wav", ".mp3", ".ogg",
        ".flac", ".aac", ".m4a", ".png", ".jpg", ".jpeg", ".webp", ".svg", ".mp4", ".mov",
        ".mkv", ".webm", ".json", ".cowrie", ".wgsl", ".glsl",
    ];
    EXTS.iter().any(|ext| lower.ends_with(ext))
}

// =========================================================================
// CANONICAL PER-SCENE INCREMENTAL RENDER CACHE
// =========================================================================

/// Compute a 64-char SHA-256 hex content identifier for a rendered scene segment.
///
/// Encodes `(schema, scene_json, width, height, fps, encoder_tag, font_fingerprints)`
/// via `cowrie_core::canonical::encode_frame` and hashes with `cowrie_core::sha256`,
/// guaranteeing that key-reordered or whitespace-edited JSON produces the exact same CID.
pub fn compute_scene_cid(
    scene_json: &serde_json::Value,
    width: u32,
    height: u32,
    fps: u32,
    encoder_tag: &str,
    font_fingerprints: &BTreeMap<String, String>,
) -> BundleResult<String> {
    let scene_val = json_to_cowrie(scene_json)?;

    let mut fp_entries = Vec::with_capacity(font_fingerprints.len());
    for (font_key, digest) in font_fingerprints {
        fp_entries.push((font_key.clone(), CowrieValue::Str(digest.clone())));
    }
    fp_entries.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));

    let key_doc = CowrieValue::Map(vec![
        (
            "encoder_tag".to_string(),
            CowrieValue::Str(encoder_tag.to_string()),
        ),
        (
            "font_fingerprints".to_string(),
            CowrieValue::Map(fp_entries),
        ),
        ("fps".to_string(), CowrieValue::Int(fps as i64)),
        ("height".to_string(), CowrieValue::Int(height as i64)),
        ("scene".to_string(), scene_val),
        (
            "schema".to_string(),
            CowrieValue::Str(SCENE_CID_SCHEMA_V1.to_string()),
        ),
        ("width".to_string(), CowrieValue::Int(width as i64)),
    ]);

    let canonical_bytes = encode_frame(&key_doc, AUTH_VERIFIED_TOOL, EPI_DERIVED)?;
    Ok(sha256_hex(&canonical_bytes))
}

/// Compute a 64-char SHA-256 hex fingerprint of an in-memory byte slice (e.g., embedded font).
pub fn fingerprint_bytes_hex(bytes: &[u8]) -> String {
    sha256_hex(bytes)
}

/// Stream-hash a file on disk using hardware-accelerated `cowrie_core::sha256::Sha256`
/// (constant 64 KiB RAM buffer) and return its 64-char lowercase hex SHA-256 digest.
pub fn fingerprint_file_hex(path: &Path) -> BundleResult<String> {
    let (_, digest) = stream_hash_file(path)?;
    Ok(digest)
}

/// Canonical metadata stored alongside each cached segment in `<cache_dir>/<cid>.meta.cowrie`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SceneCacheMeta {
    pub scene_id: String,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub duration_frames: u32,
    pub encoder_tag: String,
    /// SHA-256 hex digest of `<cid>.mp4`. Auto-computed by `store_segment` if left empty.
    pub mp4_sha256: String,
    /// Exact byte length of `<cid>.mp4`. Auto-populated by `store_segment` if `0`.
    pub mp4_bytes: u64,
    /// Unix timestamp (seconds) when stored. Auto-populated by `store_segment` if `0`.
    pub created_unix_secs: u64,
}

impl SceneCacheMeta {
    /// Construct cache metadata for a rendered segment; `mp4_sha256` and `mp4_bytes`
    /// will be populated automatically by [`SceneCache::store_segment`].
    pub fn new(
        scene_id: impl Into<String>,
        width: u32,
        height: u32,
        fps: u32,
        duration_frames: u32,
        encoder_tag: impl Into<String>,
    ) -> Self {
        Self {
            scene_id: scene_id.into(),
            width,
            height,
            fps,
            duration_frames,
            encoder_tag: encoder_tag.into(),
            mp4_sha256: String::new(),
            mp4_bytes: 0,
            created_unix_secs: current_unix_secs(),
        }
    }
}

/// Content-addressed per-scene MP4 segment cache backed by canonical `.meta.cowrie` sidecars.
#[derive(Debug, Clone)]
pub struct SceneCache {
    cache_dir: PathBuf,
}

impl SceneCache {
    /// Create a cache handle rooted at `cache_dir` (directory created lazily on store).
    pub fn new(cache_dir: PathBuf) -> Self {
        Self { cache_dir }
    }

    /// Return the root cache directory.
    pub fn cache_dir(&self) -> &Path {
        &self.cache_dir
    }

    /// Return `<cache_dir>/<cid>.mp4` after strictly validating `cid`.
    pub fn segment_path(&self, cid: &str) -> BundleResult<PathBuf> {
        validate_cid_hex(cid)?;
        Ok(self.cache_dir.join(format!("{}.mp4", cid)))
    }

    /// Return `<cache_dir>/<cid>.meta.cowrie` after strictly validating `cid`.
    pub fn meta_path(&self, cid: &str) -> BundleResult<PathBuf> {
        validate_cid_hex(cid)?;
        Ok(self.cache_dir.join(format!("{}.meta.cowrie", cid)))
    }

    /// Load and strictly verify `<cache_dir>/<cid>.meta.cowrie`.
    pub fn load_meta(&self, cid: &str) -> BundleResult<SceneCacheMeta> {
        let meta_path = self.meta_path(cid)?;
        let raw = fs::read(&meta_path).map_err(|source| BundleError::Io {
            path: Some(meta_path),
            source,
        })?;
        decode_cache_meta(&raw, cid)
    }

    /// Look up a cached MP4 segment by canonical CID.
    ///
    /// Fails closed (returns `None`) if `cid` is invalid, either `<cid>.mp4` or
    /// `<cid>.meta.cowrie` is missing/corrupt, or `<cid>.mp4` fails byte-length or
    /// SHA-256 verification against `<cid>.meta.cowrie`.
    pub fn lookup_segment(&self, cid: &str) -> Option<PathBuf> {
        let mp4_path = self.segment_path(cid).ok()?;
        let meta = self.load_meta(cid).ok()?;

        let fs_meta = fs::metadata(&mp4_path).ok()?;
        if !fs_meta.is_file() || fs_meta.len() == 0 || fs_meta.len() != meta.mp4_bytes {
            return None;
        }

        let (actual_len, actual_sha) = stream_hash_file(&mp4_path).ok()?;
        if actual_len != meta.mp4_bytes || actual_sha != meta.mp4_sha256 {
            return None;
        }

        Some(mp4_path)
    }

    /// Atomically store `<cache_dir>/<cid>.mp4` and canonical `<cache_dir>/<cid>.meta.cowrie`.
    ///
    /// Streams `mp4_path` into a temp file while computing its SHA-256 in a single pass,
    /// commits `<cid>.mp4`, and only then commits `<cid>.meta.cowrie` so interrupted stores
    /// never leave a visible partial cache hit.
    pub fn store_segment(
        &self,
        cid: &str,
        mp4_path: &Path,
        meta: &SceneCacheMeta,
    ) -> BundleResult<PathBuf> {
        let dest_mp4 = self.segment_path(cid)?;
        let dest_meta = self.meta_path(cid)?;

        fs::create_dir_all(&self.cache_dir).map_err(|source| BundleError::Io {
            path: Some(self.cache_dir.clone()),
            source,
        })?;

        let same_file = match (fs::canonicalize(mp4_path), fs::canonicalize(&dest_mp4)) {
            (Ok(a), Ok(b)) => a == b,
            _ => false,
        };

        let (actual_bytes, actual_sha256) = if same_file {
            stream_hash_file(mp4_path)?
        } else {
            copy_and_hash_atomic(mp4_path, &dest_mp4)?
        };

        if actual_bytes == 0 {
            let _ = fs::remove_file(&dest_mp4);
            return Err(BundleError::InvalidBundleFormat(
                "cannot cache empty MP4 segment".to_string(),
            ));
        }

        if !meta.mp4_sha256.is_empty() && meta.mp4_sha256 != actual_sha256 {
            if !same_file {
                let _ = fs::remove_file(&dest_mp4);
            }
            return Err(BundleError::InvalidBundleFormat(format!(
                "MP4 SHA-256 mismatch: caller declared '{}' but file hashed to '{}'",
                meta.mp4_sha256, actual_sha256
            )));
        }

        let resolved = SceneCacheMeta {
            scene_id: meta.scene_id.clone(),
            width: meta.width,
            height: meta.height,
            fps: meta.fps,
            duration_frames: meta.duration_frames,
            encoder_tag: meta.encoder_tag.clone(),
            mp4_sha256: actual_sha256,
            mp4_bytes: actual_bytes,
            created_unix_secs: if meta.created_unix_secs == 0 {
                current_unix_secs()
            } else {
                meta.created_unix_secs
            },
        };

        let meta_bytes = encode_cache_meta(cid, &resolved)?;
        write_bytes_atomic(&dest_meta, &meta_bytes)?;

        Ok(dest_mp4)
    }
}

fn encode_cache_meta(cid: &str, meta: &SceneCacheMeta) -> BundleResult<Vec<u8>> {
    let val = CowrieValue::Map(vec![
        ("cid".to_string(), CowrieValue::Str(cid.to_string())),
        (
            "created_unix_secs".to_string(),
            u64_to_cowrie(meta.created_unix_secs),
        ),
        (
            "duration_frames".to_string(),
            CowrieValue::Int(meta.duration_frames as i64),
        ),
        (
            "encoder_tag".to_string(),
            CowrieValue::Str(meta.encoder_tag.clone()),
        ),
        (
            "format".to_string(),
            CowrieValue::Str(CACHE_META_FORMAT_V1.to_string()),
        ),
        ("fps".to_string(), CowrieValue::Int(meta.fps as i64)),
        ("height".to_string(), CowrieValue::Int(meta.height as i64)),
        ("mp4_bytes".to_string(), u64_to_cowrie(meta.mp4_bytes)),
        (
            "mp4_sha256".to_string(),
            CowrieValue::Str(meta.mp4_sha256.clone()),
        ),
        (
            "scene_id".to_string(),
            CowrieValue::Str(meta.scene_id.clone()),
        ),
        ("width".to_string(), CowrieValue::Int(meta.width as i64)),
    ]);
    Ok(encode_frame(&val, AUTH_VERIFIED_TOOL, EPI_OBSERVED)?)
}

fn decode_cache_meta(raw: &[u8], expected_cid: &str) -> BundleResult<SceneCacheMeta> {
    let frame = decode_frame_strict(raw)?;
    let root = &frame.value;

    let format = root
        .get("format")
        .and_then(CowrieValue::as_str)
        .ok_or_else(|| {
            BundleError::InvalidBundleFormat("cache meta missing 'format'".to_string())
        })?;
    if format != CACHE_META_FORMAT_V1 {
        return Err(BundleError::InvalidBundleFormat(format!(
            "unsupported cache meta format '{}'",
            format
        )));
    }

    let cid = root
        .get("cid")
        .and_then(CowrieValue::as_str)
        .ok_or_else(|| BundleError::InvalidBundleFormat("cache meta missing 'cid'".to_string()))?;
    if cid != expected_cid {
        return Err(BundleError::InvalidBundleFormat(format!(
            "cache meta CID mismatch: expected '{}', got '{}'",
            expected_cid, cid
        )));
    }

    let scene_id = root
        .get("scene_id")
        .and_then(CowrieValue::as_str)
        .ok_or_else(|| {
            BundleError::InvalidBundleFormat("cache meta missing 'scene_id'".to_string())
        })?
        .to_string();
    let width = root
        .get("width")
        .and_then(cowrie_to_u32)
        .ok_or_else(|| {
            BundleError::InvalidBundleFormat("cache meta missing valid 'width'".to_string())
        })?;
    let height = root
        .get("height")
        .and_then(cowrie_to_u32)
        .ok_or_else(|| {
            BundleError::InvalidBundleFormat("cache meta missing valid 'height'".to_string())
        })?;
    let fps = root
        .get("fps")
        .and_then(cowrie_to_u32)
        .ok_or_else(|| {
            BundleError::InvalidBundleFormat("cache meta missing valid 'fps'".to_string())
        })?;
    let duration_frames = root
        .get("duration_frames")
        .and_then(cowrie_to_u32)
        .ok_or_else(|| {
            BundleError::InvalidBundleFormat(
                "cache meta missing valid 'duration_frames'".to_string(),
            )
        })?;
    let encoder_tag = root
        .get("encoder_tag")
        .and_then(CowrieValue::as_str)
        .ok_or_else(|| {
            BundleError::InvalidBundleFormat("cache meta missing 'encoder_tag'".to_string())
        })?
        .to_string();
    let mp4_sha256 = root
        .get("mp4_sha256")
        .and_then(CowrieValue::as_str)
        .ok_or_else(|| {
            BundleError::InvalidBundleFormat("cache meta missing 'mp4_sha256'".to_string())
        })?
        .to_string();
    validate_cid_hex(&mp4_sha256)?;
    let mp4_bytes = root
        .get("mp4_bytes")
        .and_then(cowrie_to_u64)
        .ok_or_else(|| {
            BundleError::InvalidBundleFormat("cache meta missing valid 'mp4_bytes'".to_string())
        })?;
    let created_unix_secs = root
        .get("created_unix_secs")
        .and_then(cowrie_to_u64)
        .ok_or_else(|| {
            BundleError::InvalidBundleFormat(
                "cache meta missing valid 'created_unix_secs'".to_string(),
            )
        })?;

    Ok(SceneCacheMeta {
        scene_id,
        width,
        height,
        fps,
        duration_frames,
        encoder_tag,
        mp4_sha256,
        mp4_bytes,
        created_unix_secs,
    })
}

// =========================================================================
// INTERNAL HELPERS
// =========================================================================

fn validate_cid_hex(cid: &str) -> BundleResult<()> {
    if cid.len() == 64
        && cid
            .bytes()
            .all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
    {
        Ok(())
    } else {
        Err(BundleError::InvalidCacheCid(cid.to_string()))
    }
}

#[inline]
fn u64_to_cowrie(u: u64) -> CowrieValue {
    if u <= i64::MAX as u64 {
        CowrieValue::Int(u as i64)
    } else {
        CowrieValue::Uint(u)
    }
}

#[inline]
fn cowrie_to_u8(v: &CowrieValue) -> Option<u8> {
    match *v {
        CowrieValue::Int(n) if (0..=u8::MAX as i64).contains(&n) => Some(n as u8),
        CowrieValue::Uint(u) if u <= u8::MAX as u64 => Some(u as u8),
        _ => None,
    }
}

#[inline]
fn cowrie_to_u32(v: &CowrieValue) -> Option<u32> {
    match *v {
        CowrieValue::Int(n) if (0..=u32::MAX as i64).contains(&n) => Some(n as u32),
        CowrieValue::Uint(u) if u <= u32::MAX as u64 => Some(u as u32),
        _ => None,
    }
}

#[inline]
fn cowrie_to_u64(v: &CowrieValue) -> Option<u64> {
    match *v {
        CowrieValue::Int(n) if n >= 0 => Some(n as u64),
        CowrieValue::Uint(u) => Some(u),
        _ => None,
    }
}

fn current_unix_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn unique_tmp_path(dest: &Path) -> PathBuf {
    let pid = std::process::id();
    let seq = TMP_FILE_SEQ.fetch_add(1, Ordering::Relaxed);
    let file_name = dest
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("cowrie");
    let tmp_name = format!(".{}.{}.{}.tmp", file_name, pid, seq);
    match dest.parent() {
        Some(parent) if !parent.as_os_str().is_empty() => parent.join(tmp_name),
        _ => PathBuf::from(tmp_name),
    }
}

fn write_bytes_atomic(dest: &Path, bytes: &[u8]) -> BundleResult<()> {
    if let Some(parent) = dest.parent()
        && !parent.as_os_str().is_empty()
    {
        fs::create_dir_all(parent).map_err(|source| BundleError::Io {
            path: Some(parent.to_path_buf()),
            source,
        })?;
    }

    let tmp_path = unique_tmp_path(dest);
    let write_res = (|| -> io::Result<()> {
        let mut f = File::create(&tmp_path)?;
        f.write_all(bytes)?;
        f.flush()?;
        Ok(())
    })();

    if let Err(source) = write_res {
        let _ = fs::remove_file(&tmp_path);
        return Err(BundleError::Io {
            path: Some(tmp_path),
            source,
        });
    }

    fs::rename(&tmp_path, dest).map_err(|source| {
        let _ = fs::remove_file(&tmp_path);
        BundleError::Io {
            path: Some(dest.to_path_buf()),
            source,
        }
    })
}

fn stream_hash_file(path: &Path) -> BundleResult<(u64, String)> {
    let mut f = File::open(path).map_err(|source| BundleError::Io {
        path: Some(path.to_path_buf()),
        source,
    })?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    let mut total = 0u64;
    loop {
        let n = f.read(&mut buf).map_err(|source| BundleError::Io {
            path: Some(path.to_path_buf()),
            source,
        })?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        total = total.saturating_add(n as u64);
    }
    Ok((total, to_hex(&hasher.finalize())))
}

fn copy_and_hash_atomic(src: &Path, dest: &Path) -> BundleResult<(u64, String)> {
    let mut reader = File::open(src).map_err(|source| BundleError::Io {
        path: Some(src.to_path_buf()),
        source,
    })?;
    let tmp_path = unique_tmp_path(dest);

    let copy_res = (|| -> io::Result<(u64, String)> {
        let mut writer = File::create(&tmp_path)?;
        let mut hasher = Sha256::new();
        let mut buf = [0u8; 64 * 1024];
        let mut total = 0u64;
        loop {
            let n = reader.read(&mut buf)?;
            if n == 0 {
                break;
            }
            writer.write_all(&buf[..n])?;
            hasher.update(&buf[..n]);
            total = total.saturating_add(n as u64);
        }
        writer.flush()?;
        Ok((total, to_hex(&hasher.finalize())))
    })();

    let (total, digest) = match copy_res {
        Ok(res) => res,
        Err(source) => {
            let _ = fs::remove_file(&tmp_path);
            return Err(BundleError::Io {
                path: Some(tmp_path),
                source,
            });
        }
    };

    fs::rename(&tmp_path, dest).map_err(|source| {
        let _ = fs::remove_file(&tmp_path);
        BundleError::Io {
            path: Some(dest.to_path_buf()),
            source,
        }
    })?;

    Ok((total, digest))
}

#[cfg(test)]
mod tests {
    use super::*;
    use cowrie_core::canonical::{MAGIC_FRAME, verify_frame_zero_alloc};
    use serde_json::json;

    struct TempDirGuard(PathBuf);

    impl TempDirGuard {
        fn new(tag: &str) -> Self {
            let pid = std::process::id();
            let seq = TMP_FILE_SEQ.fetch_add(1, Ordering::Relaxed);
            let dir = PathBuf::from("/var/tmp")
                .join(format!("vello-motion-{}-{}-{}", tag, pid, seq));
            let _ = fs::remove_dir_all(&dir);
            fs::create_dir_all(&dir).expect("create temp test dir under /var/tmp");
            Self(dir)
        }

        fn path(&self) -> &Path {
            &self.0
        }
    }

    impl Drop for TempDirGuard {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn json_cowrie_roundtrip_and_non_finite_rejection() {
        let original = json!({
            "version": 1,
            "null_val": null,
            "flag_t": true,
            "flag_f": false,
            "small_int": 42,
            "neg_int": -123456789i64,
            "max_u64": u64::MAX,
            "whole_float": 1.0,
            "pi": 3.141592653589793,
            "canvas": {
                "width": 1920,
                "height": 1080,
                "fps": 30,
                "duration_frames": 150,
                "bg_color": "#090E1A"
            },
            "nodes": [
                {
                    "type": "text",
                    "text": "Canonical Cowrie Roundtrip 🚀",
                    "font_family": "sans",
                    "font_size": 36.5,
                    "color": "#FFFFFF"
                }
            ]
        });

        let compiled = compile_json_to_cowrie(
            &original,
            BUNDLE_KIND_SCENE,
            &BTreeMap::new(),
            BundleTrust::trusted(),
        )
        .expect("compile JSON to canonical Cowrie bundle");

        assert!(compiled.bytes.starts_with(MAGIC_FRAME));
        assert_eq!(compiled.cid_hex.len(), 64);
        assert_eq!(compiled.cowrie_bytes_len, compiled.bytes.len());
        assert_eq!(
            verify_frame_zero_alloc(&compiled.bytes).expect("zero-alloc wire verify"),
            (AUTH_VERIFIED_TOOL, EPI_OBSERVED)
        );

        let guard = TempDirGuard::new("roundtrip");
        let bundle_path = guard.path().join("scene.cowrie");
        write_cowrie_bundle(&bundle_path, &compiled).expect("write bundle");

        let loaded = load_cowrie_bundle(&bundle_path).expect("load bundle");
        assert_eq!(loaded.kind, BUNDLE_KIND_SCENE);
        assert_eq!(loaded.cid_hex, compiled.cid_hex);
        assert_eq!(loaded.raw_bytes_len, compiled.bytes.len());
        assert_eq!(loaded.trust, BundleTrust::trusted());
        assert!(loaded.assets.is_empty());
        assert_eq!(loaded.ir_json, original);

        // Non-finite floats MUST be rejected cleanly in both directions.
        assert!(matches!(
            f64_to_cowrie(f64::NAN),
            Err(BundleError::NonFiniteFloat(_))
        ));
        assert!(matches!(
            f64_to_cowrie(f64::INFINITY),
            Err(BundleError::NonFiniteFloat(_))
        ));
        assert!(matches!(
            f64_to_cowrie(f64::NEG_INFINITY),
            Err(BundleError::NonFiniteFloat(_))
        ));
        assert!(matches!(
            cowrie_to_json(&CowrieValue::FloatBits(f64::NAN.to_bits())),
            Err(BundleError::NonFiniteFloat(_))
        ));
        assert!(matches!(
            cowrie_to_json(&CowrieValue::FloatBits(f64::INFINITY.to_bits())),
            Err(BundleError::NonFiniteFloat(_))
        ));
    }

    #[test]
    fn canonical_invariance_key_order_and_whitespace() {
        let v1: serde_json::Value =
            serde_json::from_str(r#"{"a":1,"b":2}"#).expect("parse compact JSON");
        let v2: serde_json::Value =
            serde_json::from_str(r#"{  "b": 2,   "a": 1  }"#).expect("parse reordered JSON");

        let c1 = compile_json_to_cowrie(
            &v1,
            BUNDLE_KIND_SCENE,
            &BTreeMap::new(),
            BundleTrust::trusted(),
        )
        .expect("compile v1");
        let c2 = compile_json_to_cowrie(
            &v2,
            BUNDLE_KIND_SCENE,
            &BTreeMap::new(),
            BundleTrust::trusted(),
        )
        .expect("compile v2");

        assert_eq!(c1.bytes, c2.bytes, "canonical Cowrie bytes must match");
        assert_eq!(c1.cid_hex, c2.cid_hex, "SHA-256 CID must match");

        // Nested objects + `-0.0` vs `0.0` also canonicalize identically.
        let n1: serde_json::Value =
            serde_json::from_str(r#"{"z":{"y":-0.0,"x":[1,2]},"a":"ok"}"#).unwrap();
        let n2: serde_json::Value =
            serde_json::from_str(r#"{ "a": "ok", "z": { "x": [1, 2], "y": 0.0 } }"#).unwrap();
        let cn1 = compile_json_to_cowrie(
            &n1,
            BUNDLE_KIND_FILM,
            &BTreeMap::new(),
            BundleTrust::trusted(),
        )
        .unwrap();
        let cn2 = compile_json_to_cowrie(
            &n2,
            BUNDLE_KIND_FILM,
            &BTreeMap::new(),
            BundleTrust::trusted(),
        )
        .unwrap();
        assert_eq!(cn1.bytes, cn2.bytes);
        assert_eq!(cn1.cid_hex, cn2.cid_hex);
    }

    #[test]
    fn native_binary_asset_embedding_without_base64_expansion() {
        let ir = json!({
            "version": 1,
            "canvas": { "width": 1920, "height": 1080, "fps": 30, "duration_frames": 30 },
            "fonts": { "sans": "asset://Inter-Regular.ttf" },
            "nodes": []
        });

        // 4 KiB binary payload covering every byte value 0x00..=0xFF.
        let blob_4k: Vec<u8> = (0..4096usize)
            .map(|i| ((i.wrapping_mul(37) ^ (i >> 2)) & 0xFF) as u8)
            .collect();

        let base = compile_json_to_cowrie(
            &ir,
            BUNDLE_KIND_SCENE,
            &BTreeMap::new(),
            BundleTrust::trusted(),
        )
        .expect("compile without asset");

        let mut assets = BTreeMap::new();
        assets.insert("Inter-Regular.ttf".to_string(), blob_4k.clone());

        let with_asset =
            compile_json_to_cowrie(&ir, BUNDLE_KIND_SCENE, &assets, BundleTrust::trusted())
                .expect("compile with 4 KB binary asset");

        // Native TAG_BYTES framing adds only key + tag + varint length (a few dozen bytes),
        // strictly avoiding Base64's ~33% (+1368 bytes) expansion!
        let overhead = with_asset.cowrie_bytes_len - base.cowrie_bytes_len;
        assert!(
            overhead >= 4096 && overhead < 4096 + 64,
            "expected near-zero binary framing overhead over 4096 bytes, got {} bytes",
            overhead
        );
        let base64_size = (blob_4k.len() * 4) / 3;
        assert!(
            overhead < base64_size,
            "binary asset overhead ({}) must be strictly smaller than Base64 ({})",
            overhead,
            base64_size
        );

        let loaded = decode_cowrie_bundle(&with_asset.bytes).expect("decode embedded bundle");
        assert_eq!(
            loaded.resolve_asset("asset://Inter-Regular.ttf"),
            Some(blob_4k.as_slice())
        );
        assert_eq!(
            loaded.assets.get("Inter-Regular.ttf").map(Vec::as_slice),
            Some(blob_4k.as_slice())
        );
    }

    #[test]
    fn fail_closed_trust_gate_blocks_host_paths_and_allows_embedded_assets() {
        let guard = TempDirGuard::new("trust-gate");

        // 1. Untrusted bundle referencing `/etc/passwd` -> REJECTED.
        let ir_etc_passwd = json!({
            "version": 1,
            "canvas": { "width": 1920, "height": 1080, "fps": 30, "duration_frames": 30 },
            "fonts": { "sans": "/etc/passwd" },
            "nodes": []
        });
        let b1 = compile_json_to_cowrie(
            &ir_etc_passwd,
            BUNDLE_KIND_SCENE,
            &BTreeMap::new(),
            BundleTrust::untrusted(),
        )
        .unwrap();
        let p1 = guard.path().join("etc_passwd.cowrie");
        write_cowrie_bundle(&p1, &b1).unwrap();
        assert!(matches!(
            load_cowrie_bundle(&p1),
            Err(BundleError::TaintedExternalPathBlocked { .. })
        ));

        // 2. Untrusted bundle referencing `/usr/share/fonts/...` -> REJECTED.
        let ir_sys_font = json!({
            "version": 1,
            "canvas": { "width": 1920, "height": 1080, "fps": 30, "duration_frames": 30 },
            "fonts": { "sans": "/usr/share/fonts/rsms-inter-fonts/Inter-Regular.ttf" },
            "nodes": []
        });
        let b2 = compile_json_to_cowrie(
            &ir_sys_font,
            BUNDLE_KIND_SCENE,
            &BTreeMap::new(),
            BundleTrust::untrusted(),
        )
        .unwrap();
        assert!(matches!(
            decode_cowrie_bundle(&b2.bytes),
            Err(BundleError::TaintedExternalPathBlocked { .. })
        ));

        // 3. Tainted bundle smuggling direct host font path inside `node.font_family` -> REJECTED.
        let ir_direct_family = json!({
            "version": 1,
            "canvas": { "width": 1920, "height": 1080, "fps": 30, "duration_frames": 30 },
            "fonts": {},
            "nodes": [
                {
                    "type": "text",
                    "text": "Hello",
                    "font_family": "/usr/share/fonts/liberation-sans-fonts/LiberationSans-Regular.ttf"
                }
            ]
        });
        let b3 = compile_json_to_cowrie(
            &ir_direct_family,
            BUNDLE_KIND_SCENE,
            &BTreeMap::new(),
            BundleTrust {
                authority: AUTH_VERIFIED_TOOL,
                epistemic: EPI_OBSERVED,
                tainted: true,
            },
        )
        .unwrap();
        assert!(matches!(
            decode_cowrie_bundle(&b3.bytes),
            Err(BundleError::TaintedExternalPathBlocked { .. })
        ));

        // 4. Untrusted bundle referencing relative audio path or unembedded `asset://` -> REJECTED.
        let ir_rel_audio = json!({
            "version": 1,
            "audio_path": "../secret/narration.wav",
            "nodes": []
        });
        let b4 = compile_json_to_cowrie(
            &ir_rel_audio,
            BUNDLE_KIND_FILM,
            &BTreeMap::new(),
            BundleTrust::untrusted(),
        )
        .unwrap();
        assert!(matches!(
            decode_cowrie_bundle(&b4.bytes),
            Err(BundleError::TaintedExternalPathBlocked { .. })
        ));

        let ir_missing_asset = json!({
            "version": 1,
            "fonts": { "sans": "asset://font.ttf" },
            "nodes": []
        });
        let b5 = compile_json_to_cowrie(
            &ir_missing_asset,
            BUNDLE_KIND_SCENE,
            &BTreeMap::new(),
            BundleTrust::untrusted(),
        )
        .unwrap();
        assert!(matches!(
            decode_cowrie_bundle(&b5.bytes),
            Err(BundleError::TaintedExternalPathBlocked { .. })
        ));

        // 5. Untrusted bundle referencing ONLY `"asset://font.ttf"` embedded in `assets` -> ALLOWED!
        let ir_embedded = json!({
            "version": 1,
            "canvas": { "width": 1920, "height": 1080, "fps": 30, "duration_frames": 30 },
            "fonts": { "sans": "asset://font.ttf" },
            "nodes": [
                {
                    "type": "text",
                    "text": "Display text mentioning /usr/share/fonts is safe",
                    "font_family": "sans",
                    "font_size": 28
                }
            ]
        });
        let mut assets = BTreeMap::new();
        let fake_ttf = b"\x00\x01\x00\x00FAKE_EMBEDDED_TTF_BYTES".to_vec();
        assets.insert("font.ttf".to_string(), fake_ttf.clone());

        let b_ok = compile_json_to_cowrie(
            &ir_embedded,
            BUNDLE_KIND_SCENE,
            &assets,
            BundleTrust::untrusted(),
        )
        .unwrap();
        let p_ok = guard.path().join("untrusted_embedded_ok.cowrie");
        write_cowrie_bundle(&p_ok, &b_ok).unwrap();

        let loaded_ok = load_cowrie_bundle(&p_ok).expect("embedded untrusted bundle must load");
        assert!(loaded_ok.trust.is_tainted());
        assert_eq!(
            loaded_ok.resolve_asset("asset://font.ttf"),
            Some(fake_ttf.as_slice())
        );

        // 6. Trusted bundle referencing host font path -> ALLOWED.
        let b_trusted = compile_json_to_cowrie(
            &ir_sys_font,
            BUNDLE_KIND_SCENE,
            &BTreeMap::new(),
            BundleTrust::trusted(),
        )
        .unwrap();
        let loaded_trusted = decode_cowrie_bundle(&b_trusted.bytes).expect("trusted host font ok");
        assert!(!loaded_trusted.trust.is_tainted());
    }

    #[test]
    fn strict_wire_rejection_for_bad_magic_trailing_bytes_and_trust_tamper() {
        let ir = json!({ "version": 1, "nodes": [] });
        let compiled = compile_json_to_cowrie(
            &ir,
            BUNDLE_KIND_SCENE,
            &BTreeMap::new(),
            BundleTrust::trusted(),
        )
        .unwrap();

        // Bad magic rejected.
        let mut bad_magic = compiled.bytes.clone();
        bad_magic[0] = b'X';
        assert!(matches!(
            decode_cowrie_bundle(&bad_magic),
            Err(BundleError::Cowrie(CowrieError::BadMagic))
        ));

        // Trailing bytes rejected.
        let mut trailing = compiled.bytes.clone();
        trailing.push(0x00);
        assert!(matches!(
            decode_cowrie_bundle(&trailing),
            Err(BundleError::Cowrie(CowrieError::TrailingBytes))
        ));

        // Overlong non-canonical varint (`0x80 0x00` for 0) rejected.
        let non_canon_varint = b"COWR\x01\x02\x01\x00\x80\x00\x00";
        assert!(matches!(
            decode_cowrie_bundle(non_canon_varint),
            Err(BundleError::Cowrie(CowrieError::NonCanonicalVarint))
        ));

        // Unsorted map keys (dict `["a", "b"]`, map emits key idx 1 before idx 0) rejected.
        let unsorted_map: &[u8] = &[
            b'C', b'O', b'W', b'R', 0x01, AUTH_VERIFIED_TOOL, EPI_OBSERVED, 0x00,
            0x02, 0x01, b'a', 0x01, b'b',
            0x08, 0x02, 0x01, 0x00, 0x00, 0x00,
        ];
        assert!(matches!(
            decode_cowrie_bundle(unsorted_map),
            Err(BundleError::Cowrie(CowrieError::UnsortedMapKeys))
        ));

        // Crafted bundle trying to claim `tainted: false` in body under an `AUTH_UNTRUSTED_EXT` header -> rejected!
        let spoof_root = CowrieValue::Map(vec![
            ("assets".to_string(), CowrieValue::Map(vec![])),
            (
                "format".to_string(),
                CowrieValue::Str(BUNDLE_FORMAT_V1.to_string()),
            ),
            ("ir".to_string(), CowrieValue::Map(vec![])),
            (
                "kind".to_string(),
                CowrieValue::Str(BUNDLE_KIND_SCENE.to_string()),
            ),
            (
                "trust".to_string(),
                CowrieValue::Map(vec![
                    (
                        "authority".to_string(),
                        CowrieValue::Int(AUTH_UNTRUSTED_EXT as i64),
                    ),
                    ("epistemic".to_string(), CowrieValue::Int(EPI_OBSERVED as i64)),
                    ("tainted".to_string(), CowrieValue::Bool(false)),
                ]),
            ),
        ]);
        let spoof_bytes = encode_frame(&spoof_root, AUTH_UNTRUSTED_EXT, EPI_OBSERVED).unwrap();
        assert!(matches!(
            decode_cowrie_bundle(&spoof_bytes),
            Err(BundleError::TrustHeaderMismatch { .. })
        ));
    }

    #[test]
    fn scene_cache_cid_invariance_hit_miss_and_integrity() {
        let guard = TempDirGuard::new("scene-cache");
        let cache = SceneCache::new(guard.path().join("segments"));

        let scene_a: serde_json::Value = serde_json::from_str(
            r#"{"version":1,"canvas":{"width":1920,"height":1080,"fps":30,"duration_frames":90},"nodes":[{"id":"t1","type":"text","text":"Hello"}]}"#,
        )
        .unwrap();
        let scene_b: serde_json::Value = serde_json::from_str(
            r#"{
                "nodes": [ { "text": "Hello", "type": "text", "id": "t1" } ],
                "canvas": { "duration_frames": 90, "fps": 30, "height": 1080, "width": 1920 },
                "version": 1
            }"#,
        )
        .unwrap();

        let mut fonts = BTreeMap::new();
        fonts.insert("sans".to_string(), fingerprint_bytes_hex(b"inter-regular-v1"));
        fonts.insert("mono".to_string(), fingerprint_bytes_hex(b"source-code-pro-v1"));

        let cid_a = compute_scene_cid(&scene_a, 1920, 1080, 30, "h264_nvenc:p5:cq18", &fonts)
            .expect("compute cid_a");
        let cid_b = compute_scene_cid(&scene_b, 1920, 1080, 30, "h264_nvenc:p5:cq18", &fonts)
            .expect("compute cid_b");
        assert_eq!(cid_a.len(), 64);
        assert_eq!(cid_a, cid_b, "reordered/reformatted JSON must yield identical CID");

        // Changing encoder tag or font fingerprint must produce a distinct CID.
        let cid_diff_enc =
            compute_scene_cid(&scene_a, 1920, 1080, 30, "libx264:medium:crf18", &fonts).unwrap();
        assert_ne!(cid_a, cid_diff_enc);

        // Initial lookup -> miss.
        assert!(cache.lookup_segment(&cid_a).is_none());

        // Path-traversal CIDs are rejected fail-closed.
        assert!(cache.lookup_segment("../../etc/passwd").is_none());

        // Render a mock MP4 segment outside the cache dir and store it.
        let rendered_mp4 = guard.path().join("rendered_seg.mp4");
        let mp4_payload = b"\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isomFAKE_NVENC_PAYLOAD";
        fs::write(&rendered_mp4, mp4_payload).expect("write mock mp4");

        let meta = SceneCacheMeta::new("ch1_intro", 1920, 1080, 30, 90, "h264_nvenc:p5:cq18");
        let stored_path = cache
            .store_segment(&cid_a, &rendered_mp4, &meta)
            .expect("store segment");
        assert_eq!(stored_path, cache.segment_path(&cid_a).unwrap());
        assert!(stored_path.exists());

        let meta_path = cache.meta_path(&cid_a).unwrap();
        let meta_raw = fs::read(&meta_path).expect("read .meta.cowrie");
        assert!(meta_raw.starts_with(MAGIC_FRAME));
        assert!(verify_frame_zero_alloc(&meta_raw).is_ok());

        // Subsequent lookup -> HIT!
        let hit = cache.lookup_segment(&cid_b).expect("expected cache hit");
        assert_eq!(hit, stored_path);
        assert_eq!(fs::read(&hit).unwrap(), mp4_payload);

        let loaded_meta = cache.load_meta(&cid_a).expect("load cache meta");
        assert_eq!(loaded_meta.scene_id, "ch1_intro");
        assert_eq!(loaded_meta.width, 1920);
        assert_eq!(loaded_meta.height, 1080);
        assert_eq!(loaded_meta.fps, 30);
        assert_eq!(loaded_meta.duration_frames, 90);
        assert_eq!(loaded_meta.mp4_bytes, mp4_payload.len() as u64);
        assert_eq!(loaded_meta.mp4_sha256, fingerprint_bytes_hex(mp4_payload));

        // Bit-flip corruption in cached MP4 -> fail-closed MISS!
        let mut corrupt = fs::read(&stored_path).unwrap();
        corrupt[10] ^= 0xFF;
        fs::write(&stored_path, &corrupt).unwrap();
        assert!(
            cache.lookup_segment(&cid_a).is_none(),
            "corrupted cached MP4 must fail closed as cache miss"
        );
    }
}
