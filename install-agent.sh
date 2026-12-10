#!/usr/bin/env bash
set -euo pipefail

agent=${1:-}
case "$agent" in
  copilot)
    cli=copilot
    config_dir=${COPILOT_HOME:-"$HOME/.copilot"}
    ;;
  claude)
    cli=claude
    config_dir=${CLAUDE_CONFIG_DIR:-"$HOME/.claude"}
    ;;
  *)
    echo "Usage: bash install-agent.sh copilot|claude" >&2
    exit 2
    ;;
esac

for command_name in herdr "$cli" jq python3; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "Missing required command: $command_name" >&2
    exit 1
  fi
done

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
mkdir -p "$config_dir"
settings="$config_dir/settings.json"

# Fail before installing anything if the existing settings cannot be preserved.
python3 - "$settings" "$agent" <<'PY'
import json
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
agent = sys.argv[2]
if path.exists():
    with path.open(encoding="utf-8") as settings_file:
        value = json.load(settings_file)
    if not isinstance(value, dict):
        raise SystemExit(f"{path} must contain a JSON object")
    if agent == "copilot":
        feature_flags = value.get("feature_flags", {})
        if not isinstance(feature_flags, dict):
            raise SystemExit("Copilot feature_flags must be an object")
        flags = feature_flags.get("enabled", [])
        if not isinstance(flags, list) or any(not isinstance(flag, str) for flag in flags):
            raise SystemExit("Copilot feature_flags.enabled must be an array of strings")
        if not isinstance(value.get("footer", {}), dict):
            raise SystemExit("Copilot footer must be an object")
PY

if [ -e "$settings" ]; then
  backup=$(python3 - "$settings" <<'PY'
import datetime
import pathlib
import shutil
import sys

path = pathlib.Path(sys.argv[1])
stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
backup = path.with_name(path.name + ".bak-" + stamp)
suffix = 1
while backup.exists():
    backup = path.with_name(path.name + f".bak-{stamp}-{suffix}")
    suffix += 1
shutil.copy2(path, backup)
print(backup)
PY
)
  printf 'Existing settings backed up to %s\n' "$backup"
fi

dest="$config_dir/herdr-sidepane"
mkdir -p "$dest"
cp "$here/sidepane/statusline.sh" "$here/sidepane/view.sh" "$here/sidepane/toggle.sh" "$dest/"
chmod u+x "$dest/statusline.sh" "$dest/view.sh" "$dest/toggle.sh"

# Herdr owns the agent hook; its installer preserves other settings and hooks.
herdr integration install "$agent"

status_command="bash $(printf '%q' "$dest/statusline.sh") $(printf '%q' "$agent")"
python3 - "$settings" "$status_command" "$agent" <<'PY'
import datetime
import json
import os
import pathlib
import shutil
import sys
import tempfile

path = pathlib.Path(sys.argv[1])
command = sys.argv[2]
agent = sys.argv[3]
settings = {}
if path.exists():
    with path.open(encoding="utf-8") as settings_file:
        settings = json.load(settings_file)
if not isinstance(settings, dict):
    raise SystemExit(f"{path} must contain a JSON object")

settings["statusLine"] = {"type": "command", "command": command}
if agent == "copilot":
    feature_flags = settings.setdefault("feature_flags", {})
    if not isinstance(feature_flags, dict):
        raise SystemExit("Copilot feature_flags must be an object")
    flags = feature_flags.setdefault("enabled", [])
    if not isinstance(flags, list):
        raise SystemExit("Copilot feature_flags.enabled must be an array")
    if any(not isinstance(flag, str) for flag in flags):
        raise SystemExit("Copilot feature_flags.enabled must contain only strings")
    feature_flags["enabled"] = sorted(set(flags + ["STATUS_LINE"]))
    footer = settings.setdefault("footer", {})
    if not isinstance(footer, dict):
        raise SystemExit("Copilot footer must be an object")
    footer["showCustom"] = True

mode = path.stat().st_mode & 0o777 if path.exists() else 0o600
fd, temporary = tempfile.mkstemp(prefix=path.name + ".", dir=path.parent)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as output:
        json.dump(settings, output, indent=2)
        output.write("\n")
    os.chmod(temporary, mode)
    os.replace(temporary, path)
except BaseException:
    try:
        os.unlink(temporary)
    except FileNotFoundError:
        pass
    raise
PY

printf 'Installed Herdr %s integration and side pane configuration.\n' "$agent"
printf 'Restart %s inside Herdr to activate it.\n' "$cli"
