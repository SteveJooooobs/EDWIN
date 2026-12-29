#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
if [[ "${EDWIN_TEST_SCOPE:-}" == shortcuts || "${EDWIN_TEST_SCOPE:-}" == controls || "${EDWIN_TEST_SCOPE:-}" == board || "${EDWIN_TEST_SCOPE:-}" == subtask || "${EDWIN_TEST_SCOPE:-}" == groups || "${EDWIN_TEST_SCOPE:-}" == trash || "${EDWIN_TEST_SCOPE:-}" == pins || "${EDWIN_TEST_SCOPE:-}" == layout || "${EDWIN_TEST_SCOPE:-}" == scroll || "${EDWIN_TEST_SCOPE:-}" == project ]]; then
    exec bash deploy/build.sh "--$EDWIN_TEST_SCOPE"
fi
mkdir -p .build
swiftc src/model.swift src/storage.swift src/bridge.swift src/agents.swift src/codex_session.swift tests/main.swift -o .build/check
.build/check "$@"

swiftc src/model.swift src/storage.swift src/inbox_list.swift tests/inbox.swift -o .build/check-inbox
.build/check-inbox

swiftc src/model.swift src/bridge.swift src/codex_session.swift src/agents.swift src/installer.swift tests/updates.swift -o .build/check-updates
.build/check-updates
