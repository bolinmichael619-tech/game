#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 /path/to/your/unity/project"
  exit 1
fi

UNITY_PROJECT_ROOT="$1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

if [ ! -d "$UNITY_PROJECT_ROOT/Assets" ]; then
  echo "Error: '$UNITY_PROJECT_ROOT' does not look like a Unity project (missing Assets/)."
  exit 2
fi

mkdir -p "$UNITY_PROJECT_ROOT/Assets/Editor"
cp "$REPO_ROOT/unity/Assets/Editor/AIAssistantWindow.cs" "$UNITY_PROJECT_ROOT/Assets/Editor/AIAssistantWindow.cs"

mkdir -p "$UNITY_PROJECT_ROOT/Assets/StreamingAssets"

cat <<MSG
Path B setup complete.

Copied:
  unity/Assets/Editor/AIAssistantWindow.cs
-> $UNITY_PROJECT_ROOT/Assets/Editor/AIAssistantWindow.cs

Next:
  1) Open Unity project
  2) Tools -> Ironbound -> AI Assistant
  3) Configure API URL/model/key
  4) Use Phase 1 for first safe generation pass
MSG
