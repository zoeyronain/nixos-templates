#!/usr/bin/env bash
# Set up Dependency-Track's alerting (e-mail + Discord). Runs on the dtrack CT as root;
# safe to run again (finds things by name and updates them in place).
#
#   . ~/projects/nixos-site/site-vars.sh
#   ssh zastra@$IP_DTRACK "sudo env SMTP_HOST=$MAILTRAP_HOST SMTP_PORT=$MAILTRAP_PORT \
#     SMTP_FROM=$MAILTRAP_FROM SMTP_USER=$MAILTRAP_USER MAIL_TO=$EMAIL_PERSONALMAIL \
#     DISCORD_USER_ID=$NAME_DISCORDUSERID [ENABLE=0|1] [TEST=1] bash -s" \
#     < dtrack/nixos/scripts/configure-alerts.sh
#
# What it sets (Dependency-Track 5.2 API, checked against the instance's own spec):
#   - managed secret SMTP_PASSWORD (POST /v2/secrets, PATCH /v2/secrets/{name}) from
#     /var/lib/secrets/smtp-password; the e-mail publisher only takes a secret's name
#   - e-mail publisher (PUT /v2/extension-points/notification-publisher/extensions/
#     email/config): host, port, user, sender; STARTTLS unless the port is 465 (TLS)
#   - rule daily-summary-email: scheduled (SUMMARY_CRON), NEW_VULNERABILITIES_SUMMARY
#     to MAIL_TO with the publisher's default template; nothing on days without news
#   - publisher "Discord" (webhook extension, PUT/POST /v1/notification/publisher) with
#     a Discord-shaped template: an embed per finding (colour by severity, component,
#     host, link) and, if DISCORD_USER_ID is set, a ping of that user only
#     (allowed_mentions). The Slack publisher doesn't work for Discord: its block-only
#     payload arrives empty at Discord's /slack endpoint (400 "Cannot send an empty
#     message").
#   - rule daily-summary-discord: the same summary via "Discord" (an embed per host)
#   - rule realtime-discord: BOM_PROCESSING_FAILED, and NEW_VULNERABILITY only for
#     known-exploited (KEV) vulnerabilities (realtime_filter below)
#   Why a daily summary instead of an alert per finding: every version change of a
#   vulnerable package makes all its findings "new" again (tested: one libssh2 bump on
#   one host = 11 alerts; the same bump on all 23 hosts = ~250). A filter can't tell
#   those apart: the notification carries no publish date, only ID/severity/KEV.
#   Rules: GET/PUT (create; /scheduled for scheduled ones)/POST (update)
#   /v1/notification/rule; publisher and trigger type can't be changed in place, so
#   such a rule is recreated. The old rules high-risk-email and all-vulns-discord
#   are deleted.
#   - vulnerability policy old-cve-on-current-nixpkgs (POST/PUT /v2/vuln-policies):
#     findings of a CVE published before POLICY_CUTOFF that isn't known-exploited
#     are marked False Positive and suppressed, on every host and again after every
#     version bump. Every host runs current nixpkgs, so a CVE that old still matching
#     is a wrong CPE/version-range match or already patched. Applies at the next
#     analysis of each host (next upload: scripts/sbom-upload.sh <hosts>).
#   Outbound: dt.outbound.allowed-destinations defaults to external,private, which
#   already allows the SMTP host and discord.com.
#
# POLICY_CUTOFF (default: two years before today, UTC) is the policy's date; running
# the script again moves it forward.
# SUMMARY_CRON (default "0 15 * * *", server time = UTC: 09:00 Central standard time, 10:00 in daylight time) sets when the
# summaries go out. ENABLE=1 turns all rules on, ENABLE=0 off; unset leaves them as they are (new
# rules start off). TEST=1 also sends a test notification through each rule.
#
# Needs: /var/lib/secrets/{dtrack-admin-api-key,smtp-password,discord-webhook}. The
# key belongs to the team `configure` (SYSTEM_CONFIGURATION + SECRET_MANAGEMENT +
# POLICY_MANAGEMENT).
# Secrets go to curl through stdin / a file descriptor, never the command line, and
# are never printed.
set -euo pipefail

api=${DTRACK_API:-http://127.0.0.1:8080/api}
sec=/var/lib/secrets
realtime_filter='group != Group.GROUP_NEW_VULNERABILITY || (has(subject.vulnerability.is_kev) && subject.vulnerability.is_kev)'
summary_cron=${SUMMARY_CRON:-0 15 * * *}
policy_cutoff=${POLICY_CUTOFF:-$(date -u -d '2 years ago' +%F)}
[[ $policy_cutoff =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "error: POLICY_CUTOFF must be YYYY-MM-DD" >&2; exit 1; }

die() {
  echo "error: $*" >&2
  exit 1
}

[ "$(id -u)" = 0 ] || die "run as root (sudo)"
for v in SMTP_HOST SMTP_PORT SMTP_FROM SMTP_USER MAIL_TO; do
  [ -n "${!v:-}" ] || die "$v is not set"
done
if [ -n "${DISCORD_USER_ID:-}" ] && ! [[ $DISCORD_USER_ID =~ ^[0-9]{17,20}$ ]]; then
  die "DISCORD_USER_ID must be a numeric Discord user ID"
fi
curl -sf --max-time 10 "$api/version" >/dev/null || die "Dependency-Track API unreachable at $api"
for f in dtrack-admin-api-key smtp-password discord-webhook; do
  [ -s "$sec/$f" ] || die "missing secret $sec/$f"
done

# dt <method> <path> [curl args]: API call with the admin key (fd, not argv). The JSON
# content type only goes with a body: body-less endpoints answer 415 to it.
dt() {
  local m=$1 p=$2 ct=()
  shift 2
  [ $# -gt 0 ] && ct=(-H 'Content-Type: application/json')
  curl -sS --fail-with-body --max-time 30 \
    -K <(printf 'header = "X-Api-Key: %s"\n' "$(tr -d '\n' <"$sec/dtrack-admin-api-key")") \
    "${ct[@]}" -X "$m" "$api$p" "$@"
}
# status <path>: HTTP status of a GET
status() {
  curl -s -o /dev/null -w '%{http_code}' --max-time 30 \
    -K <(printf 'header = "X-Api-Key: %s"\n' "$(tr -d '\n' <"$sec/dtrack-admin-api-key")") "$api$1"
}

# 1. SMTP password as a managed secret (value via stdin).
body=$(jq -n --rawfile v "$sec/smtp-password" '{value: ($v | rtrimstr("\n"))}')
case $(status /v2/secrets/SMTP_PASSWORD) in
  200) dt PATCH /v2/secrets/SMTP_PASSWORD --data-binary @- >/dev/null <<<"$body" ;;
  404) jq '. + {name: "SMTP_PASSWORD", description: "SMTP relay (Alertmanager'"'"'s)"}' <<<"$body" |
    dt POST /v2/secrets --data-binary @- >/dev/null ;;
  *) die "cannot read managed secrets (does team configure have SECRET_MANAGEMENT?)" ;;
esac
unset body
echo "secret SMTP_PASSWORD: set"

# 2. E-mail publisher.
if [ "$SMTP_PORT" = 465 ]; then ssl=true starttls=false; else ssl=false starttls=true; fi
jq -n --arg host "$SMTP_HOST" --argjson port "$SMTP_PORT" --arg user "$SMTP_USER" \
  --arg from "$SMTP_FROM" --argjson ssl $ssl --argjson starttls $starttls \
  '{config: {enabled: true, host: $host, port: $port, username: $user,
     password: "SMTP_PASSWORD", sslEnabled: $ssl, startTlsEnabled: $starttls,
     senderAddress: $from}}' |
  dt PUT /v2/extension-points/notification-publisher/extensions/email/config --data-binary @- >/dev/null
echo "e-mail publisher: $SMTP_HOST:$SMTP_PORT (starttls=$starttls, ssl=$ssl)"

publisher_uuid() { dt GET /v1/notification/publisher | jq -r --arg n "$1" '.[] | select(.extensionName == $n) | .uuid'; }
email_pub=$(publisher_uuid email)
[ -n "$email_pub" ] || die "e-mail publisher not found"

# 3. Discord publisher (webhook extension, own template). Pebble; the user ID goes in
#    as text (digits only, checked above).
if [ -n "${DISCORD_USER_ID:-}" ]; then
  ping="<@$DISCORD_USER_ID> " allow="[\"$DISCORD_USER_ID\"]"
else
  ping="" allow="[]"
fi
template=$(cat <<'EOF'
{%- set newVuln = notification.group == "GROUP_NEW_VULNERABILITY" -%}
{%- set summary = notification.group == "GROUP_NEW_VULNERABILITIES_SUMMARY" -%}
{%- if newVuln -%}{%- set sev = "" ~ subject.vulnerability.severity -%}{%- endif -%}
{%- if summary -%}
{%- set ov = subject.overview.newVulnerabilitiesCountBySeverityMap -%}
{
  "content": "@@PING@@{% if subject.overview.newVulnerabilitiesCount == 0 %}Daily summary: nothing new since the last one.{% else %}Daily summary: {{ subject.overview.newVulnerabilitiesCount }} new findings on {{ subject.overview.affectedProjectsCount }} hosts (critical {{ ov["CRITICAL"] | default(0) }}, high {{ ov["HIGH"] | default(0) }}, medium {{ ov["MEDIUM"] | default(0) }}, low {{ ov["LOW"] | default(0) }}; suppressed {{ subject.overview.suppressedNewVulnerabilitiesCount }}){% endif %}",
  "allowed_mentions": { "users": @@ALLOW@@ },
  "embeds": [
{%- for entry in subject.projectSummariesList %}{% if loop.index < 6 %}
{%- set c = entry.newVulnerabilitiesCountBySeverityMap -%}
{%- if loop.index > 0 %},{% endif %}
    {
      "title": "{{ entry.project.name | escape(strategy="json") }}",
      "color": {% if c["CRITICAL"] | default(0) > 0 %}9109504{% elseif c["HIGH"] | default(0) > 0 %}15158332{% elseif c["MEDIUM"] | default(0) > 0 %}15105570{% else %}15844367{% endif %},
      "description": "critical {{ c["CRITICAL"] | default(0) }} · high {{ c["HIGH"] | default(0) }} · medium {{ c["MEDIUM"] | default(0) }} · low {{ c["LOW"] | default(0) }}
{%- if c["CRITICAL"] | default(0) > 30 %}\nCritical: too many to list, see Dependency-Track{% elseif c["CRITICAL"] | default(0) > 0 %}\nCritical: {% for pf in subject.findingsByProjectList %}{% if pf.project.uuid == entry.project.uuid %}{% for f in pf.findingsList %}{% if not f.suppressed and ("" ~ f.vulnerability.severity) contains "CRITICAL" %}{{ f.vulnerability.vulnId | escape(strategy="json") }} ({{ f.component.name | escape(strategy="json") }}) {% endif %}{% endfor %}{% endif %}{% endfor %}{% endif %}"{% if baseUrl is not empty %},
      "url": "{{ baseUrl }}/projects/{{ entry.project.uuid }}"{% endif %}
    }
{%- endif %}{% endfor %}
  ]
}
{%- else -%}
{
  "content": "@@PING@@{{ notification.title | escape(strategy="json") }}",
  "allowed_mentions": { "users": @@ALLOW@@ },
  "embeds": [{
{%- if newVuln %}
    "title": "{{ subject.vulnerability.vulnId | escape(strategy="json") }} ({{ sev | escape(strategy="json") }})",
    "color": {% if sev contains "CRITICAL" %}9109504{% elseif sev contains "HIGH" %}15158332{% elseif sev contains "MEDIUM" %}15105570{% elseif sev contains "LOW" %}15844367{% else %}9807270{% endif %},
    "fields": [
      { "name": "Component", "value": "{{ subject.component | summarize | escape(strategy="json") }}" }{% if subject.project.name is not empty %},
      { "name": "Host", "value": "{{ subject.project.name | escape(strategy="json") }}", "inline": true }{% endif %},
      { "name": "Source", "value": "{{ subject.vulnerability.source | escape(strategy="json") }}", "inline": true }
    ]{% if baseUrl is not empty %},
    "url": "{{ baseUrl }}/vulnerabilities/{{ subject.vulnerability.source | escape(strategy="json") }}/{{ subject.vulnerability.vulnId | escape(strategy="json") }}"{% endif %}
{%- else %}
    "title": "{{ notification.title | escape(strategy="json") }}",
    "color": 9807270,
    "description": "{{ notification.content | escape(strategy="json") }}"
{%- endif %}
  }]
}
{%- endif %}
EOF
)
template=${template//@@PING@@/$ping}
template=${template//@@ALLOW@@/$allow}
pub_body=$(jq -n --arg t "$template" '{name: "Discord", description: "Discord webhook: embed per finding or per host (summary), optional user ping",
  extensionName: "webhook", templateMimeType: "application/json", template: $t}')
discord_pub=$(dt GET /v1/notification/publisher | jq -r '.[] | select(.name == "Discord") | .uuid')
if [ -z "$discord_pub" ]; then
  discord_pub=$(dt PUT /v1/notification/publisher --data-binary @- <<<"$pub_body" | jq -r .uuid)
  echo "publisher Discord: created"
else
  jq --arg u "$discord_pub" '. + {uuid: $u}' <<<"$pub_body" | dt POST /v1/notification/publisher --data-binary @- >/dev/null
  echo "publisher Discord: updated"
fi
[ -n "$discord_pub" ] || die "Discord publisher not created"

# rule <name> <publisher uuid> <notifyOn json> <filter or empty> <publisherConfig json> [cron] [skip unchanged: true|false]
# With a cron expression the rule is a scheduled one (summary; skipped when unchanged unless the last argument is false).
rule() {
  local name=$1 pub=$2 on=$3 filter=$4 pconf=$5 cron=${6:-} skip=${7:-true} cur uuid enabled trigger
  trigger=EVENT
  [ -n "$cron" ] && trigger=SCHEDULE
  cur=$(dt GET '/v1/notification/rule?pageSize=1000' | jq -c --arg n "$name" '[.[] | select(.name == $n)]')
  if [ "$(jq length <<<"$cur")" -gt 1 ]; then
    die "more than one rule named $name; delete the extras in the UI"
  fi
  uuid=$(jq -r '.[0].uuid // empty' <<<"$cur")
  enabled=$(jq -r '.[0].enabled // false' <<<"$cur")
  if [ -n "$uuid" ] && { [ "$(jq -r '.[0].publisher.uuid' <<<"$cur")" != "$pub" ] ||
    [ "$(jq -r '.[0].triggerType // "EVENT"' <<<"$cur")" != "$trigger" ]; }; then
    jq -n --arg u "$uuid" '{uuid: $u}' | dt DELETE /v1/notification/rule --data-binary @- >/dev/null
    echo "rule $name: publisher or trigger changed, recreating"
    uuid=
  fi
  if [ -z "$uuid" ]; then
    uuid=$(jq -n --arg n "$name" --arg p "$pub" \
      '{name: $n, level: "INFORMATIONAL", scope: "PORTFOLIO", publisher: {uuid: $p}}' |
      dt PUT "/v1/notification/rule$([ -n "$cron" ] && echo /scheduled)" --data-binary @- | jq -r .uuid)
    [ -n "$uuid" ] || die "rule $name: create failed"
    enabled=false
    echo "rule $name: created"
  fi
  case ${ENABLE:-} in 1) enabled=true ;; 0) enabled=false ;; esac
  # publisherConfig (may hold the webhook) via the environment, not jq's argv
  PC=$pconf jq -n --arg u "$uuid" --arg n "$name" --argjson on "$on" --arg f "$filter" \
    --argjson en "$enabled" --arg cron "$cron" --argjson skip "$skip" \
    '{uuid: $u, name: $n, level: "INFORMATIONAL", scope: "PORTFOLIO", enabled: $en,
      notifyOn: $on, notifyChildren: true, logSuccessfulPublish: false,
      filterExpression: (if $f == "" then null else $f end), publisherConfig: $ENV.PC}
     + (if $cron == "" then {} else {scheduleCron: $cron, scheduleSkipUnchanged: $skip} end)' |
    dt POST /v1/notification/rule --data-binary @- | jq -e .uuid >/dev/null ||
    die "rule $name: update rejected"
  echo "rule $name: enabled=$enabled${cron:+, schedule \"$cron\"}"
  # A scheduled rule with no projects is skipped ("Rule has no projects configured;
  # advancing schedule"), so it must list every project; run again after adding a host.
  if [ -n "$cron" ]; then
    local pu n=0
    # The key has no VIEW_PORTFOLIO on purpose (403 on /v1/project), so read the UUIDs
    # from the database; this script runs as root on the CT.
    for pu in $(sudo -u postgres psql -Atc 'select "UUID" from "PROJECT"' dtrack); do
      dt POST "/v1/notification/rule/$uuid/project/$pu" >/dev/null && n=$((n + 1))
    done
    echo "rule $name: $n projects attached"
  fi
  if [ "${TEST:-0}" = 1 ]; then
    dt POST "/v1/notification/publisher/test/$uuid" >/dev/null && echo "rule $name: test sent"
  fi
}

# 4. The rules; first remove the per-finding rules this script used to create.
for old in high-risk-email all-vulns-discord; do
  dt GET '/v1/notification/rule?pageSize=1000' | jq -r --arg n "$old" '.[] | select(.name == $n) | .uuid' |
    while read -r u; do
      jq -n --arg u "$u" '{uuid: $u}' | dt DELETE /v1/notification/rule --data-binary @- >/dev/null
      echo "rule $old: deleted (replaced by the daily summaries)"
    done
done

rule daily-summary-email "$email_pub" '["NEW_VULNERABILITIES_SUMMARY"]' "" \
  "$(jq -nc --arg to "$MAIL_TO" '{recipientAddresses: [$to], subjectPrefix: "[Dependency-Track] "}')" \
  "$summary_cron"

discord_conf=$(jq -nc --rawfile w "$sec/discord-webhook" \
  '{destinationUrl: ($w | rtrimstr("\n") | rtrimstr("/") | rtrimstr("/slack"))}')
rule daily-summary-discord "$discord_pub" '["NEW_VULNERABILITIES_SUMMARY"]' "" "$discord_conf" "$summary_cron" false
rule realtime-discord "$discord_pub" '["NEW_VULNERABILITY","BOM_PROCESSING_FAILED"]' "$realtime_filter" "$discord_conf"
unset discord_conf

# 5. Vulnerability policy: old CVEs on current nixpkgs -> False Positive, suppressed.
policy_name="old-cve-on-current-nixpkgs"
policy_body=$(jq -n --arg n "$policy_name" --arg d "$policy_cutoff" '{
  name: $n, author: "configure-alerts.sh", priority: 10, operation_mode: "APPLY",
  description: ("CVE published before " + $d + " (2 years before the last run of configure-alerts.sh) and not known-exploited: every host runs current nixpkgs, so a match this old is a wrong CPE/version-range match or already patched."),
  condition: ("has(vuln.published) && vuln.published < timestamp(\"" + $d + "T00:00:00Z\") && !vuln.is_kev"),
  analysis: {state: "FALSE_POSITIVE", justification: "CODE_NOT_PRESENT", suppress: true,
    details: ("Auto: CVE published before " + $d + " vs. current nixpkgs (policy " + $n + ").")}}')
policy_uuid=$(dt GET /v2/vuln-policies | jq -r --arg n "$policy_name" '.items[] | select(.name == $n) | .uuid')
if [ -z "$policy_uuid" ]; then
  dt POST /v2/vuln-policies --data-binary @- <<<"$policy_body" >/dev/null
  echo "policy $policy_name: created (cut-off $policy_cutoff)"
else
  dt PUT "/v2/vuln-policies/$policy_uuid" --data-binary @- <<<"$policy_body" >/dev/null
  echo "policy $policy_name: updated (cut-off $policy_cutoff)"
fi
