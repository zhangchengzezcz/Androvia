#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu
exec "$(dirname "$0")/启动 Androvia 01.command" "${1:-auto}" 02
