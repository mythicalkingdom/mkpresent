#!/bin/bash
# pptx-render.sh file.pptx [...] : have the REAL PowerPoint (in the RDPWindows-pptx VM) open each file and export a PNG per
# slide and a PDF. Results: vmshare/out/<name>-Slide<N>.PNG, <name>-powerpoint.pdf, render.log.
# Needs: the VM running with markm logged in at the console (see docs/DESIGN.md), the scheduled task "mkpresent-render".
set -e
here=$(cd "$(dirname "$0")/.." && pwd); share="$here/vmshare"
[ "$(virsh domstate RDPWindows-pptx 2>/dev/null)" = running ] || { echo "RDPWindows-pptx is not running"; exit 1; }
rm -f "$share"/in/*.pptx "$share"/out/*
for f in "$@"; do cp "$f" "$share/in/"; done
"$here/tools/guest-ps.sh" 'Start-ScheduledTask -TaskName "mkpresent-render"' 30 >/dev/null
for i in $(seq 1 180); do sleep 2; grep -q "^done" "$share/out/render.log" 2>/dev/null && break; done
cat "$share/out/render.log"
