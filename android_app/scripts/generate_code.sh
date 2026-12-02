#!/usr/bin/env bash
#
# Runs code generation safely in this environment.
#
# build_runner cannot complete here: after it removes conflicting outputs it
# crashes inside the analyzer during the load phase (see README "Code
# generation"). Since the project keeps *.g.dart files in the source tree,
# `--delete-conflicting-outputs` removes them before the crash, which would
# silently destroy generated code.
#
# This script snapshots every generated file, runs build_runner, and restores
# the snapshot if generation does not succeed.
#
# Usage: scripts/generate_code.sh
#
set -uo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_ROOT" || exit 1

BACKUP_DIR="${PROJECT_ROOT}/.generated_backup"
PATTERNS=("*.g.dart" "*.freezed.dart")

snapshot() {
  local existing
  existing=$(find lib \( -name "*.g.dart" -o -name "*.freezed.dart" \) -type f 2>/dev/null | wc -l | tr -d ' ')

  # Never overwrite an existing snapshot: if the generated files are already
  # missing, the previous snapshot is the only copy left.
  if [ "$existing" -eq 0 ]; then
    local snapshot_count
    snapshot_count=$(find "$BACKUP_DIR" \( -name "*.g.dart" -o -name "*.freezed.dart" \) -type f 2>/dev/null | wc -l | tr -d ' ')
    if [ "$snapshot_count" -gt 0 ]; then
      echo "Generated files are missing but a snapshot of ${snapshot_count} exists; keeping it." >&2
      echo "$snapshot_count"
      return
    fi
    echo "No generated files found and no snapshot exists." >&2
    echo "0"
    return
  fi

  rm -rf "$BACKUP_DIR"
  mkdir -p "$BACKUP_DIR"
  find lib -type d -exec mkdir -p "${BACKUP_DIR}/{}" \; >/dev/null 2>&1
  for pattern in "${PATTERNS[@]}"; do
    find lib -name "$pattern" -type f -print0 2>/dev/null |
      while IFS= read -r -d '' file; do
        cp "$file" "${BACKUP_DIR}/${file}"
      done
  done
  find "$BACKUP_DIR" -name "*.g.dart" -o -name "*.freezed.dart" | wc -l | tr -d ' '
}

restore() {
  local count
  count=$(find "$BACKUP_DIR" \( -name "*.g.dart" -o -name "*.freezed.dart" \) -type f 2>/dev/null | wc -l | tr -d ' ')
  if [ "$count" -eq 0 ]; then
    echo "ERROR: no snapshot to restore from." >&2
    exit 2
  fi
  cd "$BACKUP_DIR" || exit 2
  find . \( -name "*.g.dart" -o -name "*.freezed.dart" \) -type f -print0 |
    while IFS= read -r -d '' file; do
      rel="${file#./}"
      cp "$rel" "${PROJECT_ROOT}/${rel}"
    done
  cd "$PROJECT_ROOT" || exit 1
  echo "$count"
}

BEFORE=$(snapshot)
echo "Snapshotted ${BEFORE} generated file(s)."

# Non-interactive: build_runner prompts when outputs already exist on disk
# without a git repo, and crashes on a null answer. The timeout stops it hanging
# on that prompt.
set +e
timeout 180 dart run build_runner build --delete-conflicting-outputs </dev/null 2>&1
STATUS=$?
set -e

AFTER=$(find lib \( -name "*.g.dart" -o -name "*.freezed.dart" \) -type f 2>/dev/null | wc -l | tr -d ' ')

if [ "$STATUS" -ne 0 ] || [ "$AFTER" -ne "$BEFORE" ]; then
  echo ""
  echo "build_runner did not succeed (status=${STATUS}, files before=${BEFORE}, after=${AFTER})."
  echo "Restoring the snapshot of ${BEFORE} generated file(s)..."
  RESTORED=$(restore)
  echo "Restored ${RESTORED} generated file(s)."
  exit 1
fi

echo ""
echo "Generation succeeded. ${AFTER} generated file(s) present."
rm -rf "$BACKUP_DIR"
