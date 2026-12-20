#!/bin/bash
# Runs a PowerShell command in the Windows guest through the qemu guest agent (as SYSTEM, in session 0: fine for files and
# services, NOT for automating PowerPoint, which needs a logged-in desktop session).
# guest-ps.sh "<powershell command>" [seconds] : run in the guest through the qemu agent, print stdout/stderr and exit code
D=${GUEST:-RDPWindows-pptx}
CMD="$1"
ENC=$(printf '%s' "$CMD" | iconv -f UTF-8 -t UTF-16LE | base64 -w0)
R=$(virsh qemu-agent-command $D "{\"execute\":\"guest-exec\",\"arguments\":{\"path\":\"powershell.exe\",\"arg\":[\"-NoProfile\",\"-NonInteractive\",\"-EncodedCommand\",\"$ENC\"],\"capture-output\":true}}" 2>&1) || { echo "$R"; exit 1; }
PID=$(echo "$R" | python3 -c 'import sys,json;print(json.load(sys.stdin)["return"]["pid"])')
for i in $(seq 1 ${2:-60}); do
  S=$(virsh qemu-agent-command $D "{\"execute\":\"guest-exec-status\",\"arguments\":{\"pid\":$PID}}")
  if echo "$S" | grep -q '"exited":true'; then
    echo "$S" | python3 -c '
import sys,json,base64
r=json.load(sys.stdin)["return"]
for k in ("out-data","err-data"):
    if k in r: sys.stdout.write(base64.b64decode(r[k]).decode("utf-8","replace"))
print("[exit %s]"%r.get("exitcode"))'
    exit 0
  fi
  sleep 1
done
echo "timeout waiting for the command"
