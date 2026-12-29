#!/usr/bin/env bats
load '../test_helper/common'

REPO="git@github.com:org/repo.git"

setup() {
  TEST_TMPDIR="$(mktemp -d)"
  SANDBOX_KEY_DIR="${TEST_TMPDIR}/keys"
  mkdir -p "$SANDBOX_KEY_DIR" "${TEST_TMPDIR}/bin"
  touch "${SANDBOX_KEY_DIR}/deploy_foo" "${SANDBOX_KEY_DIR}/deploy_foo.pub"
  export MOCK_LOG="${TEST_TMPDIR}/deleted.log" MOCK_KEYS="${TEST_TMPDIR}/keys.tsv"
  : > "$MOCK_LOG"
  : > "$MOCK_KEYS"
  # Mimics `gh repo deploy-key list|delete`; list is tab-separated when piped
  cat > "${TEST_TMPDIR}/bin/gh" << 'EOF'
#!/usr/bin/env bash
case "$3" in
  list)   cat "$MOCK_KEYS" ;;
  delete) echo "$4" >> "$MOCK_LOG" ;;
esac
EOF
  chmod +x "${TEST_TMPDIR}/bin/gh"
  PATH="${TEST_TMPDIR}/bin:${PATH}"
}

teardown() {
  rm -rf "$TEST_TMPDIR"
}

_key() { printf '%s\t%s\tread-write\tssh-ed25519 AAAA\t2026-01-01T00:00:00Z\n' "$1" "$2" >> "$MOCK_KEYS"; }

@test "deploy_key_cleanup: deletes only the exact match among similar names" {
  _key 1 sandbox-foo-2
  _key 2 sandbox-foo
  _key 3 my-sandbox-foo
  run deploy_key_cleanup foo "$REPO"
  assert_success
  run cat "$MOCK_LOG"
  assert_output "2"
}

@test "deploy_key_cleanup: leaves other sandboxes' keys alone when its own is gone" {
  _key 1 sandbox-foo-2
  run deploy_key_cleanup foo "$REPO"
  assert_success
  run cat "$MOCK_LOG"
  assert_output ""
}

@test "deploy_key_cleanup: does not treat dots in the name as wildcards" {
  _key 1 sandbox-a-b
  run deploy_key_cleanup a.b "$REPO"
  assert_success
  run cat "$MOCK_LOG"
  assert_output ""
}

@test "deploy_key_cleanup: deletes every key with the same title" {
  _key 1 sandbox-foo
  _key 2 sandbox-foo
  run deploy_key_cleanup foo "$REPO"
  assert_success
  run cat "$MOCK_LOG"
  assert_output "1
2"
}

@test "deploy_key_cleanup: removes the local key pair" {
  run deploy_key_cleanup foo "$REPO"
  assert_success
  [[ ! -e "${SANDBOX_KEY_DIR}/deploy_foo" && ! -e "${SANDBOX_KEY_DIR}/deploy_foo.pub" ]]
}
