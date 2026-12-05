{ site, ... }:
let
  telegramTokenFile = "/var/lib/secrets/alertmanager-telegram-token";
  smtpPasswordFile = "/var/lib/secrets/alertmanager-smtp-password";
in
{
  services.prometheus.alertmanager = {
    enable = true;
    listenAddress = "127.0.0.1";
    port = 9093;
    # Skip build-time validation since /run/credentials/* only exists at runtime
    checkConfig = false;

    configuration = {
      global = {
        resolve_timeout = "5m";
        smtp_smarthost = "mail.${site.domain.lab}:587"; # Adjust to your SMTP host:port
        smtp_from = "alertmanager@${site.domain.lab}";
        smtp_auth_username = "alertmanager@${site.domain.lab}";
        smtp_auth_password_file = "/run/credentials/alertmanager.service/smtp-password";
        smtp_require_tls = true;
      };

      route = {
        receiver = "telegram-and-email";
        group_by = [ "alertname" "instance" ];
        group_wait = "30s";
        group_interval = "5m";
        repeat_interval = "4h";
      };

      receivers = [
        {
          name = "telegram-and-email";

          telegram_configs = [
            {
              bot_token_file = "/run/credentials/alertmanager.service/telegram-token";
              chat_id = 123456789; # Replace with your numeric Telegram user or group chat ID
              parse_mode = "HTML";
              send_resolved = true;
              message = ''
                <b>[{{ .Status | toUpper }}{{ if eq .Status "firing" }}:{{ .Alerts.Firing | len }}{{ end }}] {{ .CommonLabels.alertname }}</b>
                {{ range .Alerts -}}
                • <b>{{ .Labels.instance }}</b>: {{ .Annotations.summary }}
                {{ .Annotations.description }}
                {{ end -}}
              '';
            }
          ];

          email_configs = [
            {
              to = "you@example.com"; # Replace with your destination address
              send_resolved = true;
              headers = {
                Subject = ''[{{ .Status | toUpper }}] {{ .CommonLabels.alertname }} ({{ .CommonLabels.instance }})'';
              };
            }
          ];
        }
      ];
    };
  };

  systemd.services.alertmanager = {
    unitConfig.ConditionPathExists = [
      telegramTokenFile
      smtpPasswordFile
    ];
    serviceConfig.LoadCredential = [
      "telegram-token:${telegramTokenFile}"
      "smtp-password:${smtpPasswordFile}"
    ];
  };
}

