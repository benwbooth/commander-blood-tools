/// Locate shared test fixtures independently of the package running the tests.
#[cfg(test)]
pub fn test_workspace_path(relative: &str) -> std::path::PathBuf {
    std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .find(|root| root.join("crates/commander-blood-script-compiler/Cargo.toml").is_file())
        .expect("shared tests must run from the Commander Blood workspace")
        .join(relative)
}

/// Find original test resources in either the imported cache or legacy flat tree.
#[cfg(test)]
pub fn test_original_resource_dir(required: &str) -> std::path::PathBuf {
    ["output/_tmp_iso/resources", "output/_tmp_iso", "accuracy/cblood_install/cblood", "output/scripts"]
        .into_iter()
        .map(test_workspace_path)
        .find(|directory| directory.join(required).is_file())
        .unwrap_or_else(|| panic!("original test resource {required} is unavailable"))
}

pub fn media_stem(name: &str) -> String {
    let base = name
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or(name)
        .trim()
        .to_ascii_lowercase();
    match base.rsplit_once('.') {
        Some((stem, _)) => stem.to_string(),
        None => base,
    }
}

pub fn safe_file_stem(name: &str) -> String {
    let mut out = String::new();
    for ch in name.chars() {
        if ch.is_ascii_alphanumeric() {
            out.push(ch.to_ascii_lowercase());
        } else if ch == '_' || ch == '-' {
            out.push(ch);
        } else if !out.ends_with('_') {
            out.push('_');
        }
    }
    out.trim_matches('_').to_string()
}
