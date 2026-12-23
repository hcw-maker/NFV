extends Node
## Linux/ufw only: opens the game port while hosting and closes it when the game ends.
##
## One system password prompt (pkexec) starts a small root helper that adds the rule,
## waits for this process to end by any means, then removes it. The rule is never
## written to ufw's saved configuration, so a reboot also clears it.

const HELPER := """
set -u
pid="$1"; port="$2"
case "$pid$port" in *[!0-9]*) exit 2;; esac
dev=$(ip -4 route show default | awk '{for (i = 1; i < NF; i++) if ($i == "dev") {print $(i + 1); exit}}')
net=$(ip -4 route show dev "$dev" scope link | awk '$1 ~ /[/]/ {print $1; exit}')
[ -n "$net" ] || { echo NONET; exit 3; }
rule="-s $net -i $dev -p udp --dport $port -m comment --comment NeedForVelocity -j ACCEPT"
trap 'iptables -D ufw-user-input $rule' EXIT
trap 'exit 0' TERM INT HUP
trap '' PIPE
iptables -I ufw-user-input $rule || { trap - EXIT; echo FAILED; exit 4; }
echo OPEN
tail --pid="$pid" -f /dev/null &
wait $!
kill $! 2>/dev/null
exit 0
"""

var status := ""
var _pipe := {}
var _open := false

## True when a local ufw is on and has no standing rule for the port.
static func needed(port: int) -> bool:
	if OS.get_name() != "Linux" or not FileAccess.file_exists("/usr/bin/pkexec"):
		return false
	if not "ENABLED=yes" in FileAccess.get_file_as_string("/etc/ufw/ufw.conf"):
		return false
	for line in FileAccess.get_file_as_string("/etc/ufw/user.rules").split("\n"):
		if line.begins_with("### tuple ### allow udp") and str(port) in line.get_slice(" ", 5).split(","):
			return false
	return true

func open(port: int) -> void:
	if _open or not _pipe.is_empty() or not needed(port):
		return
	_pipe = OS.execute_with_pipe("/usr/bin/pkexec", ["/usr/bin/bash", "-c", HELPER, "nfv-firewall", str(OS.get_process_id()), str(port)], false)
	status = "Firewall: type your password in the system prompt" if not _pipe.is_empty() else "Firewall: could not ask for permission"

func _process(_dt: float) -> void:
	if _pipe.is_empty():
		return
	if not _open and "OPEN" in _pipe.stdio.get_line():
		_open = true
		status = "Firewall: open until you quit the game"
	elif not OS.is_process_running(_pipe.pid):
		status = "Firewall: closed" if _open else "Firewall: not opened. Player 2 may not be able to join"
		_open = false
		_pipe = {}
