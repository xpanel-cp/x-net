#!/usr/bin/env bash
# ============================================================
#  xnet-disk-cleanup — the dashboard's "Free up" action for disk space.
#
#  Installed by install.sh as /opt/xnet/xnet-disk-cleanup (root-owned). The
#  panel runs it through sudo; the sudoers rule allows it only WITHOUT
#  arguments, and it accepts none, so nothing the browser sends can change what
#  it deletes. It does exactly three things:
#
#    1. journal  — journalctl --vacuum-size=200M (the journal shrinks to 200 MB)
#    2. syslog   — empty /var/log/syslog in place (rsyslog keeps writing to it)
#    3. rotated  — delete /var/log/syslog.1 and /var/log/syslog.*.gz
#
#  Backups, the database and the panel's files are never touched: nothing here
#  looks outside the journal and /var/log/syslog*. /var/log/auth.log is left
#  alone too (the panel reads it to attribute SSH sessions).
#
#  Output, one line per step, read by handlers/system_maintenance.go:
#    <journal|syslog|rotated> <ok|skipped|failed> [removed-file-count]
#  Exit status is 0 when no step failed. Every step runs even if one fails.
# ============================================================
set -u

LOG_DIR="/var/log"
JOURNAL_MAX="200M"

SYSLOG="${LOG_DIR}/syslog"
status=0

if [ "$#" -ne 0 ]; then
  echo "usage: xnet-disk-cleanup (takes no arguments)" >&2
  exit 2
fi

# 1. journal
if command -v journalctl >/dev/null 2>&1; then
  if journalctl --vacuum-size="$JOURNAL_MAX" >/dev/null 2>&1; then
    echo "journal ok"
  else
    echo "journal failed"; status=1
  fi
else
  echo "journal skipped"
fi

# 2. the current syslog, emptied in place. rsyslog appends (O_APPEND), so it
#    carries on at the new end of the file; deleting it instead would leave
#    rsyslog writing to an unlinked file until its next restart. A symlink is
#    never followed: truncating through one would empty whatever it points at.
if [ -f "$SYSLOG" ] && [ ! -L "$SYSLOG" ]; then
  if truncate --no-create -s 0 -- "$SYSLOG" 2>/dev/null; then
    echo "syslog ok"
  else
    echo "syslog failed"; status=1
  fi
else
  echo "syslog skipped"
fi

# 3. rotated copies of syslog only. rm never follows a symlink (it removes the
#    link itself), but links are skipped anyway: they are not syslog copies.
removed=0
failed=0
for f in "${LOG_DIR}/syslog.1" "${LOG_DIR}"/syslog.*.gz; do
  [ -f "$f" ] && [ ! -L "$f" ] || continue
  if rm -f -- "$f" 2>/dev/null; then
    removed=$((removed + 1))
  else
    failed=1
  fi
done
if [ "$failed" -ne 0 ]; then
  echo "rotated failed $removed"; status=1
elif [ "$removed" -eq 0 ]; then
  echo "rotated skipped 0"
else
  echo "rotated ok $removed"
fi

exit "$status"
