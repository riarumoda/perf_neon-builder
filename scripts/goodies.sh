#!/bin/bash

# KernelSU
if [ "$KERNELSU" = true ]; then
  source scripts/goodies/lineage_hide.sh
  if [ "$IS_GKI" = true ]; then
    source scripts/goodies/kernelsu-gki.sh
  else
    chmod +x scripts/goodies/kernelsu.sh
    source scripts/goodies/kernelsu.sh
  fi
fi

# Baseband Guard
if [ "$BBG" = true ]; then
  chmod +x scripts/goodies/baseband.sh
  source scripts/goodies/baseband.sh
fi

# NoMount
if [ "$NOMOUNT" = true ]; then
  chmod +x scripts/goodies/nomount.sh
  source scripts/goodies/nomount.sh
fi

# Droidspaces
if [ "$DROIDSPACES" = true ]; then
  chmod +x scripts/goodies/droidspaces.sh
  source scripts/goodies/droidspaces.sh
fi
