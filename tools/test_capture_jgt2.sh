#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/project/tools" "$scratch/bin"
cp "$repo/tools/capture_jgt2.sh" "$scratch/project/tools/"
cat > "$scratch/project/tools/godot" <<'GODOT'
#!/usr/bin/env bash
exit 0
GODOT
cat > "$scratch/bin/xvfb-run" <<'XVFB'
#!/usr/bin/env bash
echo "SCRIPT ERROR: Invalid access to property or key 'death'." >&2
exit 0
XVFB
chmod +x "$scratch/project/tools/godot" "$scratch/bin/xvfb-run"
if PATH="$scratch/bin:$PATH" bash "$scratch/project/tools/capture_jgt2.sh" "$scratch/output" >"$scratch/result" 2>&1; then
  echo "Capture accepted a zero-exit Godot script error." >&2
  exit 1
fi
grep -F "Godot script error in meadow/current." "$scratch/result"
