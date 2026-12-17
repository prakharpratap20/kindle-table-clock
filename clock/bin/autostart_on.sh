#!/bin/sh
LOG=/mnt/us/extensions/clock/install.log
{
  echo "install $(date)"
  mntroot rw
  cp /mnt/us/extensions/clock/bin/tableclock.conf /etc/upstart/tableclock.conf && echo "copied"
  mntroot ro
  ls -la /etc/upstart/tableclock.conf
} > "$LOG" 2>&1
touch /tmp/tableclock.booted
