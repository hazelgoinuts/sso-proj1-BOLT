#!/usr/bin/env bash
# docs/design.md -> docs/design.pdf without LaTeX: pandoc makes one self-contained
# HTML page, headless Chrome prints it. Needs pandoc, Google Chrome and python3 with pypdf.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
mkdir -p work
pandoc docs/design.md -f gfm -t html5 -s --embed-resources --resource-path=docs \
  --css docs/design.css --metadata pagetitle="BOLT 新优化：按 profile 插入 x86 分支跳转提示" -o work/design.html
PROFILE="$(mktemp -d)"
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --disable-gpu \
  --no-pdf-header-footer --user-data-dir="$PROFILE" --print-to-pdf=docs/design.pdf \
  "file://$ROOT/work/design.html" > /dev/null 2>&1
rm -rf "$PROFILE"
# keep only the title in the PDF metadata (the browser writes its user-agent as Creator)
python3 -c 'import pypdf,sys; r=pypdf.PdfReader(sys.argv[1]); w=pypdf.PdfWriter(clone_from=r); w.metadata=None; w.add_metadata({"/Title": r.metadata.get("/Title", "")}); w.write(sys.argv[1]); print(len(r.pages), "pages")' docs/design.pdf
ls -l docs/design.pdf
