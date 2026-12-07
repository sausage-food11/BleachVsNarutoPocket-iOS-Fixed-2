#!/usr/bin/env bash
# Assemble the offline bundle that ships inside the IPA:
#   $STAGE_DIR/project/   converted game project (read from the app bundle)
#   $STAGE_DIR/.engine/   engine system resources (Pocket2D resolves it from cwd)
# and write a manifest (file counts + SHA-256 of paths/sizes) that validate_ipa.sh
# later compares against the tree inside the IPA.
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
[[ -d "$POCKET2D_DIR/.engine/system" ]] || die "engine checkout missing at $POCKET2D_DIR"
PY="${BVN_VENV}/bin/python"; [[ -x "$PY" ]] || PY=python3

rm -rf "$STAGE_DIR"; mkdir -p "$STAGE_DIR"
# Runtime content only. Development-only material (tools, docs, iOS sources,
# build outputs, submodules) is excluded; LICENSE stays (GPL).
rsync -a \
  --exclude '.git' --exclude '.github' --exclude '.gitignore' --exclude '.gitmodules' \
  --exclude 'external' --exclude 'tools' --exclude 'docs' --exclude 'tests' --exclude '.cache' \
  --exclude 'ios-port' --exclude 'ios' --exclude 'scripts' \
  --exclude 'build' --exclude 'build-logs' --exclude 'build-reports' \
  --exclude 'AGENTS.md' --exclude 'README*.md' --exclude 'AUDIT_REPORT.md' --exclude 'BUILD_STATUS.md' \
  --exclude 'CHANGED_FILES.md' --exclude '*.ipa' --exclude '.DS_Store' --exclude 'node_modules' \
  "$REPO_ROOT/" "$STAGE_DIR/project/"

P="$STAGE_DIR/project"
for f in game.config actions.json rendering.config scenes/main.scene fonts/bvn.ttf \
         component_types/BVNGame.lua component_types/generated/BVNConfig.lua component_types/generated/BVNMaps.lua; do
  [[ -s "$P/$f" ]] || die "staged project is missing $f"
done
for d in images/bvn audio/bvn data/bvn audio images; do [[ -d "$P/$d" ]] || die "staged project is missing $d/"; done

mkdir -p "$STAGE_DIR/.engine"
cp -R "$POCKET2D_DIR/.engine/system" "$STAGE_DIR/.engine/system"
[[ -n "$(ls -A "$STAGE_DIR/.engine/system")" ]] || die ".engine/system is empty"

"$PY" "$REPO_ROOT/scripts/ios/tree_manifest.py" "$P" > "$REPORT_DIR/stage_project_manifest.json"
"$PY" "$REPO_ROOT/scripts/ios/tree_manifest.py" "$STAGE_DIR/.engine" > "$REPORT_DIR/stage_engine_manifest.json"
log "OK: project $(du -sh "$P" | cut -f1) ($("$PY" -c "import json;print(json.load(open('$REPORT_DIR/stage_project_manifest.json'))['files'])") files) + .engine at $STAGE_DIR"
