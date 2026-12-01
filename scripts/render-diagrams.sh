#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ $# -ne 1 || ! -f "$1" ]]; then
  echo "Usage: $0 /absolute/path/to/plantuml.jar" >&2
  exit 1
fi
plantuml_jar="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
cd "$repo_root"
java -Djava.awt.headless=true -jar "$plantuml_jar" -tsvg architecture/*.puml

# Явная подложка сохраняет белый фон также в SVG-просмотрщиках без CSS background.
python3 - <<'PY_SVG'
from pathlib import Path
import re
for p in Path("architecture").glob("*.puml"):
    svg = p.with_suffix(".svg")
    s = svg.read_text()
    s = re.sub(r"(<svg\b[^>]*>)", r'\1<rect width="100%" height="100%" fill="#FFFFFF"/>', s, count=1)
    svg.write_text(s)
PY_SVG
