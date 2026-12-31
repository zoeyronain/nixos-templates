#!/usr/bin/env bash
# Dependency-Track vulnerability policies from triage: findings checked against the
# pinned nixpkgs (patches applied in the derivation), upstream advisories, and the
# kernel CNA's per-stable-release fix data (cve.org). Each policy suppresses its
# findings on every host. Policies pinned to a package version stop matching when the
# version changes; re-check those packages then. Runs on the dtrack CT as root; safe
# to run again (finds policies by name and updates them):
#
#   . ~/projects/nixos-site/site-vars.sh
#   ssh zastra@$IP_DTRACK "sudo env MODE=LOG bash -s" < dtrack/nixos/scripts/triage-policies.sh
#
# MODE=LOG creates missing policies in log-only mode (dry run) and leaves existing
# ones untouched; MODE=DISABLED turns all of them off; default APPLY creates/updates.
# Every condition ends in !vuln.is_kev: a CVE on the KEV list is never suppressed.
# Policies removed from the JSON below are not deleted; delete them in the UI/API.
# Takes effect at each host's next analysis (scripts/sbom-upload.sh <hosts>). Needs
# POLICY_MANAGEMENT on the key's team (configure). The policies are the JSON at the
# end of this file.
set -euo pipefail

api=${DTRACK_API:-http://127.0.0.1:8080/api}
sec=/var/lib/secrets
mode=${MODE:-APPLY}

die() {
  echo "error: $*" >&2
  exit 1
}

[ "$(id -u)" = 0 ] || die "run as root (sudo)"
case $mode in APPLY | LOG | DISABLED) ;; *) die "MODE must be APPLY, LOG or DISABLED" ;; esac
[ -s "$sec/dtrack-admin-api-key" ] || die "missing secret $sec/dtrack-admin-api-key"

policy_json() {
  cat <<'JSON'
[
 {
  "name": "nixpkgs-patched-libssh2-1.11.1",
  "description": "nixpkgs 4533d9293756 applies patches for these CVEs to libssh2 1.11.1 (pkgs/by-name/li/libssh2/package.nix). Checked 2026-12-06.",
  "condition": "component.name == \"libssh2\" && component.version == \"1.11.1\" && vuln.id in [\"CVE-2025-15661\", \"CVE-2026-55199\", \"CVE-2026-55200\", \"CVE-2026-58050\", \"CVE-2026-58051\", \"CVE-2026-66032\", \"CVE-2026-66033\", \"CVE-2026-66034\", \"CVE-2026-66035\", \"CVE-2026-7598\"] && !vuln.is_kev",
  "analysis": {
   "state": "RESOLVED",
   "details": "Patched in nixpkgs (patches list of the libssh2 derivation).",
   "suppress": true
  },
  "author": "triage-policies.sh",
  "priority": 20,
  "operation_mode": "APPLY"
 },
 {
  "name": "nixpkgs-patched-busybox-1.37.0",
  "description": "nixpkgs 4533d9293756 applies patches for these CVEs to busybox 1.37.0 (pkgs/by-name/bu/busybox/package.nix). Checked 2026-12-06.",
  "condition": "component.name == \"busybox\" && component.version == \"1.37.0\" && vuln.id in [\"CVE-2025-46394\", \"CVE-2025-60876\"] && !vuln.is_kev",
  "analysis": {
   "state": "RESOLVED",
   "details": "Patched in nixpkgs (patches list of the busybox derivation).",
   "suppress": true
  },
  "author": "triage-policies.sh",
  "priority": 20,
  "operation_mode": "APPLY"
 },
 {
  "name": "nixpkgs-patched-avahi-0.8",
  "description": "nixpkgs 4533d9293756 applies patches for these CVEs to avahi 0.8 (pkgs/by-name/av/avahi/package.nix). Checked 2026-12-06.",
  "condition": "component.name == \"avahi\" && component.version == \"0.8\" && vuln.id in [\"CVE-2025-68276\", \"CVE-2025-68468\", \"CVE-2025-68471\", \"CVE-2026-24401\", \"CVE-2026-34933\"] && !vuln.is_kev",
  "analysis": {
   "state": "RESOLVED",
   "details": "Patched in nixpkgs (patches list of the avahi derivation).",
   "suppress": true
  },
  "author": "triage-policies.sh",
  "priority": 20,
  "operation_mode": "APPLY"
 },
 {
  "name": "nixpkgs-patched-libsndfile-1.2.2",
  "description": "nixpkgs 4533d9293756 applies the CVE-2026-37555 patch to libsndfile 1.2.2 (pkgs/by-name/li/libsndfile/package.nix). Checked 2026-12-06.",
  "condition": "component.name == \"libsndfile\" && component.version == \"1.2.2\" && vuln.id == \"CVE-2026-37555\" && !vuln.is_kev",
  "analysis": {
   "state": "RESOLVED",
   "details": "Patched in nixpkgs (patches list of the libsndfile derivation).",
   "suppress": true
  },
  "author": "triage-policies.sh",
  "priority": 20,
  "operation_mode": "APPLY"
 },
 {
  "name": "not-affected-code-not-present",
  "description": "avahi 0.8: CVE-2025-59529 is introduced by the CVE-2024-52615 commit, which nixpkgs leaves commented out. Linux 6.18: CVE-2026-43131 was introduced after 6.18 (kernel CNA record). Checked 2026-12-06.",
  "condition": "((component.name == \"avahi\" && component.version == \"0.8\" && vuln.id == \"CVE-2025-59529\") || (component.name == \"linux\" && component.version.startsWith(\"6.18.\") && vuln.id in [\"CVE-2026-43131\"])) && !vuln.is_kev",
  "analysis": {
   "state": "NOT_AFFECTED",
   "justification": "CODE_NOT_PRESENT",
   "details": "The vulnerable code is not in this build (see policy description).",
   "suppress": true
  },
  "author": "triage-policies.sh",
  "priority": 20,
  "operation_mode": "APPLY"
 },
 {
  "name": "glibc-cve-2026-6238-before-2.44",
  "description": "glibc advisory GLIBC-SA-2026-0012 (CVE-2026-6238) lists versions 2.0.1 to 2.43 as affected; the hosts run 2.44. Checked 2026-12-06.",
  "condition": "component.name == \"glibc\" && component.version.startsWith(\"2.44\") && vuln.id == \"CVE-2026-6238\" && !vuln.is_kev",
  "analysis": {
   "state": "FALSE_POSITIVE",
   "details": "Upstream advisory: affected 2.0.1 to 2.43.",
   "suppress": true
  },
  "author": "triage-policies.sh",
  "priority": 20,
  "operation_mode": "APPLY"
 },
 {
  "name": "linux-fixed-in-6.18-stable",
  "description": "Kernel CNA records (cve.org) list a 6.18 stable release at or below 6.18.66 as fixed for each of these CVEs; matches only 6.18.66 and later 6.18 releases. Checked 2026-12-06.",
  "condition": "component.name == \"linux\" && component.matches_range(\"vers:generic/>=6.18.66|<6.19\") && vuln.id in [\"CVE-2025-71289\", \"CVE-2025-71306\", \"CVE-2025-71308\", \"CVE-2025-71313\", \"CVE-2026-100072\", \"CVE-2026-23327\", \"CVE-2026-23328\", \"CVE-2026-23371\", \"CVE-2026-23374\", \"CVE-2026-23377\", \"CVE-2026-23442\", \"CVE-2026-23459\", \"CVE-2026-31420\", \"CVE-2026-31501\", \"CVE-2026-31560\", \"CVE-2026-31589\", \"CVE-2026-31709\", \"CVE-2026-31771\", \"CVE-2026-31777\", \"CVE-2026-43009\", \"CVE-2026-43022\", \"CVE-2026-43045\", \"CVE-2026-43053\", \"CVE-2026-43115\", \"CVE-2026-43191\", \"CVE-2026-43204\", \"CVE-2026-43228\", \"CVE-2026-43299\", \"CVE-2026-43308\", \"CVE-2026-43310\", \"CVE-2026-43311\", \"CVE-2026-43344\", \"CVE-2026-43391\", \"CVE-2026-43414\", \"CVE-2026-43443\", \"CVE-2026-45897\", \"CVE-2026-45901\", \"CVE-2026-45945\", \"CVE-2026-45961\", \"CVE-2026-45963\", \"CVE-2026-45991\", \"CVE-2026-46008\", \"CVE-2026-46032\", \"CVE-2026-46054\", \"CVE-2026-46092\", \"CVE-2026-46130\", \"CVE-2026-46203\", \"CVE-2026-46210\", \"CVE-2026-46245\", \"CVE-2026-46252\", \"CVE-2026-46298\", \"CVE-2026-46302\", \"CVE-2026-46311\", \"CVE-2026-46330\", \"CVE-2026-52949\", \"CVE-2026-52956\", \"CVE-2026-52960\", \"CVE-2026-52965\", \"CVE-2026-52988\", \"CVE-2026-53005\", \"CVE-2026-53007\", \"CVE-2026-53008\", \"CVE-2026-53009\", \"CVE-2026-53017\", \"CVE-2026-53024\", \"CVE-2026-53025\", \"CVE-2026-53027\", \"CVE-2026-53078\", \"CVE-2026-53089\", \"CVE-2026-53090\", \"CVE-2026-53102\", \"CVE-2026-53108\", \"CVE-2026-53113\", \"CVE-2026-53124\", \"CVE-2026-53178\", \"CVE-2026-53222\", \"CVE-2026-53232\", \"CVE-2026-53257\", \"CVE-2026-53260\", \"CVE-2026-53285\", \"CVE-2026-53292\", \"CVE-2026-53308\", \"CVE-2026-53313\", \"CVE-2026-53401\", \"CVE-2026-64013\", \"CVE-2026-64019\", \"CVE-2026-64020\", \"CVE-2026-64040\", \"CVE-2026-64057\", \"CVE-2026-64067\", \"CVE-2026-64068\", \"CVE-2026-64079\", \"CVE-2026-64082\", \"CVE-2026-64117\", \"CVE-2026-64123\", \"CVE-2026-64146\", \"CVE-2026-64154\", \"CVE-2026-64159\", \"CVE-2026-64210\", \"CVE-2026-64283\", \"CVE-2026-64325\", \"CVE-2026-64341\", \"CVE-2026-64388\", \"CVE-2026-64400\", \"CVE-2026-98049\", \"CVE-2026-98131\", \"CVE-2026-98134\", \"CVE-2026-98162\"] && !vuln.is_kev",
  "analysis": {
   "state": "RESOLVED",
   "details": "Fixed in the 6.18 stable series at or before 6.18.66 (kernel CNA data).",
   "suppress": true
  },
  "author": "triage-policies.sh",
  "priority": 20,
  "operation_mode": "APPLY"
 },
 {
  "name": "linux-fixed-in-6.18.69",
  "description": "Kernel CNA records (cve.org) list 6.18.67, 6.18.68 or 6.18.69 as the first fixed 6.18 release for each of these CVEs; matches only 6.18.69 and later 6.18 releases. Checked 2026-12-31.",
  "condition": "component.name == \"linux\" && component.matches_range(\"vers:generic/>=6.18.69|<6.19\") && vuln.id in [\"CVE-2026-100073\", \"CVE-2026-43042\", \"CVE-2026-46017\", \"CVE-2026-46153\", \"CVE-2026-53091\", \"CVE-2026-98118\"] && !vuln.is_kev",
  "analysis": {
   "state": "RESOLVED",
   "details": "Fixed in the 6.18 stable series at or before 6.18.69 (kernel CNA data).",
   "suppress": true
  },
  "author": "triage-policies.sh",
  "priority": 20,
  "operation_mode": "APPLY"
 },
 {
  "name": "ffmpeg-9.1-fixed-d5873be",
  "description": "CVE-2025-25468 and CVE-2025-25469 are fixed by FFmpeg commit d5873be583ad (2025-01-13, avformat/iamf_parse); NVD's range is the date 'before 2025-01-13', which DT cannot compare with a version. The commit is an ancestor of tag n9.1 (GitHub compare). Checked 2026-12-06.",
  "condition": "(component.name == \"ffmpeg\" || component.name == \"ffmpeg-headless\") && component.version == \"9.1\" && vuln.id in [\"CVE-2025-25468\", \"CVE-2025-25469\"] && !vuln.is_kev",
  "analysis": {
   "state": "RESOLVED",
   "details": "Fixed by FFmpeg commit d5873be583ada9e1fb887e2fe8dcfd4b12e0efcd, contained in n9.1.",
   "suppress": true
  },
  "author": "triage-policies.sh",
  "priority": 20,
  "operation_mode": "APPLY"
 }
]
JSON
}

# dt <method> <path> [curl args]: API call with the admin key (fd, not argv); the JSON
# Content-Type only when a body is passed.
dt() {
  local m=$1 p=$2 ct=()
  shift 2
  [ $# -gt 0 ] && ct=(-H 'Content-Type: application/json')
  curl -sS --fail-with-body --max-time 30 \
    -K <(printf 'header = "X-Api-Key: %s"\n' "$(tr -d '\n' <"$sec/dtrack-admin-api-key")") \
    "${ct[@]}" -X "$m" "$api$p" "$@"
}

policies=$(policy_json)
existing=$(dt GET '/v2/vuln-policies?limit=1000')
n=$(jq length <<<"$policies")
for i in $(seq 0 $((n - 1))); do
  body=$(jq -c --argjson i "$i" --arg m "$mode" '.[$i] + {operation_mode: $m}' <<<"$policies")
  name=$(jq -r .name <<<"$body")
  uuid=$(jq -r --arg n "$name" '.items[] | select(.name == $n) | .uuid' <<<"$existing")
  if [ -z "$uuid" ]; then
    dt POST /v2/vuln-policies --data-binary @- <<<"$body" >/dev/null
    echo "policy $name: created ($mode)"
  elif [ "$mode" = LOG ]; then
    # A dry run must not touch a live policy: switching it to LOG would stop its
    # suppression until the next APPLY.
    echo "policy $name: exists, left as is (LOG only creates missing policies)"
  else
    dt PUT "/v2/vuln-policies/$uuid" --data-binary @- <<<"$body" >/dev/null
    echo "policy $name: updated ($mode)"
  fi
done
