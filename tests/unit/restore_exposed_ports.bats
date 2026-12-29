#!/usr/bin/env bats
load '../test_helper/common'

_mock() {
  cat > "${TEST_TMPDIR}/bin/$1"
  chmod +x "${TEST_TMPDIR}/bin/$1"
}

setup() {
  TEST_TMPDIR="$(mktemp -d)"
  mkdir -p "${TEST_TMPDIR}/bin"
  export MOCK_LOG="${TEST_TMPDIR}/iptables.log"
  : > "$MOCK_LOG"
  export MOCK_IP="10.100.0.5" MOCK_DEVICES="" MOCK_LIST_STATUS=0 MOCK_RULE_EXISTS=no
  SANDBOX_PLATFORM="linux"
  OUTBOUND_IFACE="eth0"

  _mock sudo <<< $'#!/usr/bin/env bash\nexec "$@"'
  _mock incus << 'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "list "*) echo "${MOCK_IP:+$MOCK_IP (eth0)}" ;;
  "config device") printf '%s\n' "$MOCK_DEVICES"; exit "$MOCK_LIST_STATUS" ;;
esac
EOF
  _mock iptables << 'EOF'
#!/usr/bin/env bash
if [[ "$2" == "-C" ]]; then [[ "$MOCK_RULE_EXISTS" == yes ]]; exit; fi
echo "$*" >> "$MOCK_LOG"
EOF
  PATH="${TEST_TMPDIR}/bin:${PATH}"
}

teardown() {
  rm -rf "$TEST_TMPDIR"
}

@test "restore_exposed_port_rules: adds one rule per exposed port, ignoring other devices" {
  MOCK_DEVICES=$'ssh-proxy\napp-proxy\nport-5432-tcp\nport-5353-udp'
  run restore_exposed_port_rules agent-x
  assert_success
  run cat "$MOCK_LOG"
  assert_output "-w -I FORWARD -s 10.100.0.5 -o eth0 -p tcp --dport 5432 -j ACCEPT
-w -I FORWARD -s 10.100.0.5 -o eth0 -p udp --dport 5353 -j ACCEPT"
}

@test "restore_exposed_port_rules: succeeds with no exposed ports" {
  MOCK_DEVICES="ssh-proxy"
  run restore_exposed_port_rules agent-x
  assert_success
  run cat "$MOCK_LOG"
  assert_output ""
}

@test "restore_exposed_port_rules: does not duplicate an existing rule" {
  MOCK_DEVICES="port-5432-tcp"
  MOCK_RULE_EXISTS=yes
  run restore_exposed_port_rules agent-x
  assert_success
  run cat "$MOCK_LOG"
  assert_output ""
}

@test "restore_exposed_port_rules: fails if the container has no IP" {
  MOCK_IP=""
  run restore_exposed_port_rules agent-x
  assert_failure
}

@test "restore_exposed_port_rules: fails if devices cannot be listed" {
  MOCK_LIST_STATUS=1
  run restore_exposed_port_rules agent-x
  assert_failure
}
