#!/usr/bin/env bash
# Phase 0 preflight for NVKE quickstart-local. Run ON the VM.
# Exit 0 = all gates pass. Any FAIL = stop (fix or terminate the VM).
set -u
# PROFILE=post1 (quickstart-local, docs min 6 CPU/12 GiB) or post2 (local-site, 10 CPU/24 GiB)
PROFILE=${PROFILE:-post1}
if [[ $PROFILE == post2 ]]; then MINCPU=10; MINRAM=23; else MINCPU=6; MINRAM=11; fi
fail=0
pass() { printf 'PASS  %s\n' "$1"; }
bad()  { printf 'FAIL  %s\n' "$1"; fail=1; }
info() { printf 'INFO  %s\n' "$1"; }

info "profile: $PROFILE (min ${MINCPU} CPU / ${MINRAM}+ GiB)"
info "date: $(date -u +%FT%TZ)"
info "os: $(. /etc/os-release; echo "$PRETTY_NAME")"
info "kernel: $(uname -r)"

. /etc/os-release
[[ "$ID" == "ubuntu" && "$VERSION_ID" == "24.04" ]] && pass "Ubuntu 24.04" || bad "OS is $PRETTY_NAME (want Ubuntu 24.04)"

c=$(nproc); [[ $c -ge $MINCPU ]] && pass "CPU $c (>=$MINCPU)" || bad "CPU $c (<$MINCPU)"
m=$(free -g | awk '/^Mem:/{print $2}'); [[ $m -ge $MINRAM ]] && pass "RAM ${m}G (>=$MINRAM)" || bad "RAM ${m}G (<$MINRAM)"
d=$(df -BG --output=size / | tail -1 | tr -dc 0-9); u=$(df --output=pcent / | tail -1 | tr -dc 0-9)
[[ $d -ge 100 ]] && pass "disk ${d}G (>=100)" || bad "disk ${d}G (<100)"
[[ $u -lt 70 ]] && pass "disk use ${u}% (<70)" || bad "disk use ${u}% (>=70)"

if sudo -n true 2>/dev/null; then pass "passwordless sudo"; else bad "no passwordless sudo"; fi

if sudo modprobe tpm_vtpm_proxy 2>/dev/null && [[ -e /dev/vtpmx ]]; then pass "tpm_vtpm_proxy + /dev/vtpmx"
else bad "tpm_vtpm_proxy not loadable (try: sudo apt-get install -y linux-modules-extra-\$(uname -r))"; fi

if command -v docker >/dev/null; then
  docker info >/dev/null 2>&1 && pass "docker without sudo" || bad "docker needs sudo (usermod -aG docker \$USER, re-login)"
else info "docker not installed yet (bootstrap will install)"; fi

i=$(sysctl -n fs.inotify.max_user_instances); [[ $i -ge 1024 ]] && pass "inotify instances $i" || bad "inotify instances $i (<1024; sysctl -w fs.inotify.max_user_instances=1024)"

busy=""
for p in 179 2222 5432 7233 8080 8081 10350 18080 30440 30443; do
  ss -ltnH "sport = :$p" | grep -q . && busy="$busy $p"
done
[[ -z "$busy" ]] && pass "required ports free" || bad "ports in use:$busy"

echo; [[ $fail -eq 0 ]] && echo "PREFLIGHT: ALL PASS" || echo "PREFLIGHT: FAILED"
exit $fail
