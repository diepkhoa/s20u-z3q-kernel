#!/usr/bin/env bash
# Temporary smoke test helper
clean_dir() {
  local target_dir="$1"
  rm -rf $target_dir/*
}

run_hook() {
  local user_cmd="$1"
  eval "$user_cmd"
}