alias t := test
alias fmt := format

paths := "--path:src --path:../nim-everywhere/src --path:../nim-acp/src --path:../nim-agent-harbor/src"

# Build: the reprobuild graph (`repro.nim`) with its test, bench and lint
# collections left out, which compiles every test module, native and JS. CI
# runs the same command. `build-native` and `build-js` below compile the same
# modules directly with the compiler, for a quick edit loop.
build:
    repro build

build-native:
    nim c {{paths}} tests/test_acp_launch_prefix.nim
    nim c {{paths}} tests/test_agents.nim
    nim c {{paths}} tests/test_consumers.nim
    nim c {{paths}} tests/test_session_load_client.nim
    nim c {{paths}} tests/test_native_stdio_acp_transport.nim
    nim c {{paths}} tests/test_codex_acp_smoke.nim
    nim c {{paths}} tests/test_inject_prompt_client.nim
    nim c {{paths}} tests/test_nimcache_is_worktree_local.nim
    nim c {{paths}} tests/test_activity_modules_are_transport_free.nim
    nim c {{paths}} tests/test_agent_harbor_domain.nim
    nim c {{paths}} tests/test_agent_harbor_fleet_fold.nim
    nim c {{paths}} tests/test_activity_groups.nim
    nim c {{paths}} tests/test_review_record.nim
    nim c {{paths}} tests/test_change_diff.nim
    nim c {{paths}} tests/test_inbox.nim
    nim c {{paths}} tests/test_inbox_cursor.nim
    nim c {{paths}} tests/test_instruction_composer.nim
    nim c {{paths}} tests/test_operator_action_requests.nim
    nim c {{paths}} tests/test_approval_request_decisions.nim
    nim c {{paths}} tests/test_result_commands.nim
    nim c {{paths}} tests/test_suggested_actions.nim
    nim c {{paths}} tests/test_prompt_context.nim
    nim c {{paths}} tests/test_activity_model.nim
    nim c {{paths}} tests/test_evidence_call.nim
    nim c {{paths}} tests/test_activity_text.nim
    nim c {{paths}} tests/test_activity_feed.nim
    nim c {{paths}} tests/test_workspace.nim
    nim c {{paths}} tests/test_agent_tabs.nim
    nim c {{paths}} tests/test_diff_walk.nim
    nim c {{paths}} tests/test_test_run_model.nim
    nim c {{paths}} tests/test_open_services.nim
    nim c {{paths}} tests/test_control_center.nim
    nim c {{paths}} tests/test_test_runs.nim
    nim c {{paths}} tests/test_trace_links.nim

build-js:
    nim js {{paths}} tests/test_agents.nim
    nim js {{paths}} tests/test_consumers.nim
    nim js {{paths}} tests/test_session_load_client.nim
    nim js {{paths}} tests/test_agent_harbor_domain.nim
    nim js {{paths}} tests/test_agent_harbor_fleet_fold.nim
    nim js {{paths}} tests/test_activity_groups.nim
    nim js {{paths}} tests/test_review_record.nim
    nim js {{paths}} tests/test_change_diff.nim
    nim js {{paths}} tests/test_inbox.nim
    nim js {{paths}} tests/test_inbox_cursor.nim
    nim js {{paths}} tests/test_instruction_composer.nim
    nim js {{paths}} tests/test_operator_action_requests.nim
    nim js {{paths}} tests/test_approval_request_decisions.nim
    nim js {{paths}} tests/test_result_commands.nim
    nim js {{paths}} tests/test_suggested_actions.nim
    nim js {{paths}} tests/test_prompt_context.nim
    nim js {{paths}} tests/test_activity_model.nim
    nim js {{paths}} tests/test_evidence_call.nim
    nim js {{paths}} tests/test_activity_text.nim
    nim js {{paths}} tests/test_activity_feed.nim
    nim js {{paths}} tests/test_workspace.nim
    nim js {{paths}} tests/test_agent_tabs.nim
    nim js {{paths}} tests/test_diff_walk.nim
    nim js {{paths}} tests/test_test_run_model.nim
    nim js {{paths}} tests/test_open_services.nim
    nim js {{paths}} tests/test_control_center.nim
    nim js {{paths}} tests/test_test_runs.nim
    nim js {{paths}} tests/test_trace_links.nim

# Test: run the native and JS test corpus through `repro test` (one build edge
# and one execute edge per module; the JS modules run under node). CI runs the
# same command. `test-native` and `test-js` below run the same modules directly
# with the compiler. Both `test-js` and the graph's JS edges judge a run with
# `tools/nim-js-test-gate.mjs`, which also fails a module whose log has a
# failure sentinel or no `[OK]` line.
test:
    repro test

test-native:
    nim c -r {{paths}} tests/test_activity.nim
    nim c -r {{paths}} tests/test_activity_groups.nim
    nim c -r {{paths}} tests/test_instruction_composer.nim
    nim c -r {{paths}} tests/test_operator_action_requests.nim
    nim c -r {{paths}} tests/test_approval_request_decisions.nim
    nim c -r {{paths}} tests/test_result_commands.nim
    nim c -r {{paths}} tests/test_suggested_actions.nim
    nim c -r {{paths}} tests/test_prompt_context.nim
    nim c -r {{paths}} tests/test_activity_model.nim
    nim c -r {{paths}} tests/test_evidence_call.nim
    nim c -r {{paths}} tests/test_activity_text.nim
    nim c -r {{paths}} tests/test_activity_feed.nim
    nim c -r {{paths}} tests/test_workspace.nim
    nim c -r {{paths}} tests/test_agent_tabs.nim
    nim c -r {{paths}} tests/test_diff_walk.nim
    nim c -r {{paths}} tests/test_test_run_model.nim
    nim c -r {{paths}} tests/test_open_services.nim
    nim c -r {{paths}} tests/test_control_center.nim
    nim c -r {{paths}} tests/test_agent_harbor_domain.nim
    nim c -r {{paths}} tests/test_agent_harbor_fleet_fold.nim
    nim c -r {{paths}} tests/test_review_record.nim
    nim c -r {{paths}} tests/test_change_diff.nim
    nim c -r {{paths}} tests/test_inbox.nim
    nim c -r {{paths}} tests/test_inbox_cursor.nim
    nim c -r {{paths}} tests/test_test_runs.nim
    nim c -r {{paths}} tests/test_trace_links.nim
    nim c -r {{paths}} tests/test_acp_launch_prefix.nim
    nim c -r {{paths}} tests/test_harbor_lifecycle_threads.nim
    nim c -r {{paths}} tests/test_harbor_rest_native.nim
    nim c -r {{paths}} tests/test_agents.nim
    nim c -r {{paths}} tests/test_consumers.nim
    nim c -r {{paths}} tests/test_session_load_client.nim
    nim c -r {{paths}} tests/test_native_stdio_acp_transport.nim
    nim c -r {{paths}} tests/test_codex_acp_smoke.nim
    nim c -r {{paths}} tests/test_inject_prompt_client.nim
    nim c -r {{paths}} tests/test_nimcache_is_worktree_local.nim
    nim c -r {{paths}} tests/test_activity_modules_are_transport_free.nim
    nim c -r {{paths}} tests/test_session_event_types.nim

test-js:
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_activity.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_activity_groups.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_instruction_composer.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_operator_action_requests.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_approval_request_decisions.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_result_commands.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_suggested_actions.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_prompt_context.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_activity_model.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_evidence_call.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_activity_text.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_activity_feed.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_workspace.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_agent_tabs.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_diff_walk.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_test_run_model.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_open_services.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_control_center.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_agent_harbor_domain.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_agent_harbor_fleet_fold.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_review_record.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_change_diff.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_inbox.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_inbox_cursor.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_test_runs.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_trace_links.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_agents.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_consumers.nim
    bash tools/nim-js-test-gate.sh {{paths}} tests/test_session_load_client.nim

lint: lint-nim lint-nix lint-ci

lint-nim:
    nim check {{paths}} tests/test_acp_launch_prefix.nim
    nim check {{paths}} tests/test_agents.nim
    nim check {{paths}} tests/test_consumers.nim
    nim check {{paths}} tests/test_session_load_client.nim
    nim check {{paths}} tests/test_native_stdio_acp_transport.nim
    nim check {{paths}} tests/test_codex_acp_smoke.nim
    nim check {{paths}} tests/test_inject_prompt_client.nim
    nim check {{paths}} tests/test_nimcache_is_worktree_local.nim
    nim check {{paths}} tests/test_activity_modules_are_transport_free.nim
    nim check {{paths}} tests/test_agent_harbor_domain.nim
    nim check {{paths}} tests/test_agent_harbor_fleet_fold.nim
    nim check {{paths}} tests/test_activity_groups.nim
    nim check {{paths}} tests/test_review_record.nim
    nim check {{paths}} tests/test_change_diff.nim
    nim check {{paths}} tests/test_inbox.nim
    nim check {{paths}} tests/test_inbox_cursor.nim
    nim check {{paths}} tests/test_test_runs.nim
    nim check {{paths}} tests/test_trace_links.nim
    nim check {{paths}} tests/test_instruction_composer.nim
    nim check {{paths}} tests/test_operator_action_requests.nim
    nim check {{paths}} tests/test_approval_request_decisions.nim
    nim check {{paths}} tests/test_result_commands.nim
    nim check {{paths}} tests/test_suggested_actions.nim
    nim check {{paths}} tests/test_prompt_context.nim
    nim check {{paths}} tests/test_activity_model.nim
    nim check {{paths}} tests/test_evidence_call.nim
    nim check {{paths}} tests/test_activity_text.nim
    nim check {{paths}} tests/test_activity_feed.nim
    nim check {{paths}} tests/test_workspace.nim
    nim check {{paths}} tests/test_agent_tabs.nim
    nim check {{paths}} tests/test_diff_walk.nim
    nim check {{paths}} tests/test_test_run_model.nim
    nim check {{paths}} tests/test_open_services.nim

lint-nix:
    nixfmt --check flake.nix

# No workflow takes an App token, and every test file is run by some CI job (tools/check-*.sh; each check's own test first).
lint-ci:
    bash tools/check-no-app-token.sh .
    bash tools/test-check-tests-in-ci.sh
    bash tools/check-tests-in-ci.sh .

format: format-nim format-nix

format-nim:
    nimpretty src/nim_agents.nim src/nim_agents/*.nim src/nim_agents/agent_harbor/*.nim tests/*.nim

format-nix:
    nixfmt flake.nix

bump-version version:
    sed -i "s/^version       = .*/version       = \"{{version}}\"/" nim_agents.nimble
    printf "%s\n" "{{version}}" > VERSION

# Entering the dev shell from another git repository must write nothing there.
# Runs `nix develop`, so it is not part of the in-shell test recipes.
test-dev-shell:
    bash tests/test_dev_shell_writes_nothing_elsewhere.sh
    bash tests/test_dev_shell_linked_worktree.sh

# The flake's git hooks are the named standard hook set plus this repository's
# own. Evaluates the flake and builds its generated pre-commit configuration, so
# it is not part of the in-shell test recipes either.
test-hook-set:
    bash tests/test_flake_standard_hook_set.sh

# Every test file is run by a CI job (tools/check-tests-in-ci.sh, in `just lint`), except these, each with its reason:
# ci-excluded: tests/test_harbor_persistent_live.nim — opt-in real Harbor REST/provider integration: it needs an isolated Agent Harbor server, a provider command and an artifacts dir from an outside harness (ISONIM_TEST_HARBOR_URL, ISONIM_TEST_ACP_PROVIDER, ISONIM_TEST_ARTIFACTS), and no repository provides that harness yet
