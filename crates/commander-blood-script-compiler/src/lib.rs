//! In-process compiler API for editable Commander Blood and BBB game scripts.
//!
//! The recovered compiler implementation remains shared with the reverse-
//! engineering tools. Runtime startup uses the profile/DESCRIPT compilers;
//! source recovery tools can also compile standalone sequel COD programs.

// Re-linting these shared modules through this narrow wrapper produces
// duplicate, context-dependent lints.
#![allow(dead_code, clippy::all)]

// Shared unit tests also exercise the tools runtime and compare with its x86
// oracle. Keep those dependencies test-only instead of pulling the runtime into
// the compiler's production module graph (or disabling the shared tests).
#[cfg(test)]
use commander_blood_tools::{
    VIEWPORT_H, VIEWPORT_W, bloodprg, bridge, engine, levels, palette, recomp, vm_drive,
};

#[path = "../../../src/bas_cfg.rs"]
mod bas_cfg;
#[path = "../../../src/dialogue_catalog.rs"]
mod dialogue_catalog;
#[path = "../../../src/bloodscript.rs"]
mod bloodscript;
#[path = "../../../src/descript.rs"]
mod descript;
#[path = "../../../src/descript_source.rs"]
mod descript_source;
#[path = "../../../src/font.rs"]
mod font;
#[path = "../../../src/presentation_catalog.rs"]
mod presentation_catalog;
#[path = "../../../src/script.rs"]
mod script;
#[path = "../../../src/ship3d.rs"]
mod ship3d;
#[path = "../../../src/util.rs"]
mod util;
#[path = "../../../src/vm.rs"]
mod vm;
#[path = "../../../src/vm_cfg.rs"]
mod vm_cfg;
#[path = "../../../src/vm_profile.rs"]
mod vm_profile;
#[path = "../../../src/vm_source.rs"]
mod vm_source;

/// Compile readable DESCRIPT source into the original `DESCRIPT.DES` image.
pub use descript_source::compile as compile_descript;
/// Compile one unified BloodScript source into its original VM images.
pub use vm_profile::compile as compile_profile;
/// Recover one unified BloodScript profile and verify its exact recompilation.
pub use vm_profile::decompile as decompile_profile;
/// Compare every resource owned by two profiles byte for byte.
pub use vm_profile::require_same_profile;
/// The compiled images and explicit game dialect for one BloodScript profile.
pub use vm_profile::{ProfileDialect, ProfileImages};

/// Source recovery report, including unresolved byte and opcode counts.
pub use bloodscript::Decompilation;
/// Compile a standalone BloodScript program, not its companion resource bundle.
pub use bloodscript::compile_with_dictionary as compile_program;
/// Recover sequel COD statements with BBB instruction framing.
pub use bloodscript::decompile_big_bug_bang_cod;
/// Recover structured sequel COD using companion DEB and VAR ownership.
pub use bloodscript::decompile_structured_big_bug_bang_cod_with_symbols;
/// Recover a standalone BAS image without assigning it a companion dictionary.
pub use bloodscript::decompile_unbound_bas;
/// Decode a script directory into source symbols.
pub use script::parse_deb as parse_source_directory;
/// Decode exact CP437 dictionary words for source recovery and recompilation.
pub use script::parse_dictionary as parse_source_dictionary;
/// Export static dialogue and control-flow graphs without executing the VM.
pub use dialogue_catalog::analyze as analyze_dialogue;
