#!/bin/sh
# Shared SDK/cache selection for build and test wrappers; caller retains explicit overrides.
# Validate the inherited SDK too: shells can prepopulate it with incomplete CLT defaults.
SDKROOT=$(python3 "$task_project_root/scripts/select_sdk.py")
export SDKROOT
task_cache_root="${TMPDIR:-/tmp}/ForgetfulChatBuild-$(id -u)"
: "${CLANG_MODULE_CACHE_PATH:=$task_cache_root/clang}"
: "${SWIFTPM_MODULECACHE_OVERRIDE:=$task_cache_root/swift}"
export CLANG_MODULE_CACHE_PATH SWIFTPM_MODULECACHE_OVERRIDE
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$SWIFTPM_MODULECACHE_OVERRIDE"
