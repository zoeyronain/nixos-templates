#!/usr/bin/env bash
# Write secrets/standby-metrics-token (sops): the token with which Prometheus reads the
# standby server's metrics. It is made by that cluster (Secret remote-reader-token), can
# read nothing else and does not expire. Asks for nothing and prints nothing secret.
#
#   monitoring/nixos/scripts/standby-token.sh
#
# Run it again after the cluster was set up anew or the token was deleted there.
# Needs the standby's kubeconfig (KUBECONFIG) and the public age keys in .sops.yaml.
set -euo pipefail
cd "$(dirname "$0")/.."
export KUBECONFIG=${KUBECONFIG:-$HOME/projects/talos-terranix/standby/out/kubeconfig}
if ! command -v sops >/dev/null || ! command -v kubectl >/dev/null; then
  exec nix --extra-experimental-features 'nix-command flakes' shell \
    nixpkgs#sops nixpkgs#kubectl -c "./scripts/$(basename "$0")" "$@"
fi
out=${OUT:-secrets/standby-metrics-token}

umask 077
tmp=$(mktemp -d -p /dev/shm)
trap 'find "$tmp" -type f -exec shred -fu {} + 2>/dev/null; rm -rf "$tmp"' EXIT

kubectl -n kube-state-metrics get secret remote-reader-token -o jsonpath='{.data.token}' | base64 -d >"$tmp/plain"
[ "$(wc -c <"$tmp/plain")" -gt 100 ] || { echo "the cluster has no token yet; nothing was saved" >&2; exit 1; }
sops encrypt --input-type binary --output-type json --filename-override "$out" "$tmp/plain" >"$tmp/enc"
grep -q 'ENC\[' "$tmp/enc" || { echo "encryption failed; nothing was saved" >&2; exit 1; }
install -m 644 "$tmp/enc" "$out"
echo "wrote monitoring/nixos/$out"
