#!/usr/bin/env bash
# Shared environment for every scripts/ios/*.sh. SOURCE it, do not execute it.
#
# Why this exists: the original scripts each demanded BVN_DIR / STAGE_DIR /
# REPO_ROOT from the caller, but the workflow never exported them, so the
# convert, validate, stage, build and info steps all died immediately. Every
# path is now derived from this file's location (absolute, no temp-path
# guessing); each variable can still be overridden from the environment.
# shellcheck shell=bash

_env_here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export REPO_ROOT="${REPO_ROOT:-$(cd "$_env_here/../.." && pwd)}"
# The converters (tools/convert_*.py) hard-code ROOT = repo root, so BVN_DIR
# is always the repo root.
export BVN_DIR="$REPO_ROOT"

export APP_NAME="BleachVsNarutoPocket"
export BUILD_DIR="${BUILD_DIR:-$REPO_ROOT/build}"
export LOG_DIR="${LOG_DIR:-$REPO_ROOT/build-logs}"
export REPORT_DIR="${REPORT_DIR:-$REPO_ROOT/build-reports}"
export POCKET2D_DIR="${POCKET2D_DIR:-$BUILD_DIR/pocket2d}"
export STAGE_DIR="${STAGE_DIR:-$BUILD_DIR/stage}"
export APP_BUILD_DIR="${APP_BUILD_DIR:-$BUILD_DIR/app}"
export OUT_DIR="${OUT_DIR:-$BUILD_DIR/ipa}"
export APP_PATH="${APP_PATH:-$APP_BUILD_DIR/Build/Products/Release-iphoneos/$APP_NAME.app}"
export IPA_PATH="${IPA_PATH:-$OUT_DIR/$APP_NAME.ipa}"
export SCRATCH_DIR="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"

export BVN_VENV="${BVN_VENV:-$HOME/.local/share/bvn-venv}"
export FFDEC_DIR="${FFDEC_DIR:-$HOME/.local/share/ffdec}"
export FFDEC_RUN="${FFDEC_RUN:-$FFDEC_DIR/ffdec-run}"   # read by tools/convert_bvn.py
export DEPS_LOCK="${DEPS_LOCK:-$REPO_ROOT/ios-port/dependencies.lock}"
export POCKET2D_REPO_URL="${POCKET2D_REPO_URL:-https://github.com/qiulinfan/pocket2d.git}"

mkdir -p "$LOG_DIR" "$REPORT_DIR"

log()  { echo "[$(basename "${0:-env}" .sh)] $*"; }
warn() { echo "[$(basename "${0:-env}" .sh)] WARNING: $*" >&2; }
die()  { echo "[$(basename "${0:-env}" .sh)] ERROR: $*" >&2; exit 1; }
require_cmd() { command -v "$1" >/dev/null 2>&1 || die "required tool not found: $1 ${2:+($2)}"; }
# Absolute BASE_COMMIT (single source of truth; the workflow no longer repeats it).
pocket2d_base_commit() { tr -d '[:space:]' < "$REPO_ROOT/ios-port/pocket2d/BASE_COMMIT"; }
# Iterate dependencies.lock: prints "path url sha" separated by '|'.
lock_entries() { grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$DEPS_LOCK"; }
