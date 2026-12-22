# Changelog

## Unreleased

### 2026-12-21

- Added a read-only structured edit preview check to `verify-mcp.py` and documented the native ToastCore save workflow. New Lab programmers receive a personal copy of the inherited size quota so stock `@verb` accepts eligible creations. Existing accounts keep their settings.

- Added `compare_objects` to the portable `@mcp` feature. Compare two objects or check an object against its primary parent. The default shows equal-valued overrides. Use `ignore_same_value` to hide them or set `differences_only` to false to include matches.
- Updated the [manual installer](moo/install.moo) and `verify-mcp.py`. The verifier checks parent comparison and an empty result for identical objects when both the feature and MCP server support the tool.

### 2026-12-20

- Added `verb_data_batch` and `object_data_batch` for paged source and property inspection. Both honor the attached programmer’s permissions and work with feature eval disabled.
- Added batch checks to `verify-mcp.py` and instructions for upgrading an existing feature.

Fresh installations include all three operations. Existing labs need the [feature upgrade](README.md#upgrade-an-existing-feature) and a matching [MOO MCP server](https://github.com/SindomeCorp/moo-mcp). Updating the checkout alone leaves the installed MOO verbs unchanged.

### 2026-11-19 to 2026-11-20

- Added local ToastStunt and ToastCore setup, a dedicated programmer account, optional Codex registration and a user service.
- Updated setup to fetch the latest upstream default branches. Added `disable-service.sh` and documented login, service management, checkpoints and alternate databases.
