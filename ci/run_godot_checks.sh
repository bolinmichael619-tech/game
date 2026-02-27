#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

GODOT_BIN="${GODOT_BIN:-godot}"

if ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
  echo "Godot binary not found: $GODOT_BIN"
  echo "Install Godot 4.x or set GODOT_BIN to a valid executable."
  exit 127
fi

"$GODOT_BIN" --version
"$GODOT_BIN" --headless --path "$ROOT_DIR" --script res://scripts/ci_runner.gd
"$GODOT_BIN" --headless --path "$ROOT_DIR" --script res://scripts/ci_runner.gd -- --capture --capture-path=res://artifacts/campaign_map.png --settle-frames=8
