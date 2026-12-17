#!/bin/sh
LOG=/mnt/us/extensions/clock/install.log
{
  echo "uninstall $(date)"
  mntroot rw
  rm -f /etc/upstart/tableclock.conf && echo "removed"
  mntroot ro
} > "$LOG" 2>&1
