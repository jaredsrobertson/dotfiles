#!/usr/bin/env bash
# Caps lock OSD — signals QuickShell to toggle caps state
# The LED state has a race condition (updates after keypress event),
# so we let QuickShell track the toggle internally
quickshell ipc call shell toggleOsdCapsLock
