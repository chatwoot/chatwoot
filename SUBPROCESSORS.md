# Third-Party Services & Subprocessors

This document summarizes the default outbound transfers and primary optional third-party integrations declared in `.env.example` to help security and compliance teams complete GDPR Article 28 and SOC 2 vendor reviews.

> **Scope & Cloud Notice:** For **Chatwoot Cloud**, refer to the official Privacy Policy and Data Processing Addendum at https://www.chatwoot.com/privacy-policy. The table below is a **non-exhaustive** summary of the primary integrations declared in `.env.example`; operators may also configure additional channels, webhooks, or Super Admin settings (such as Captain AI providers) that process customer data.

## Default Outbound Transfers (Self-Hosted Instances)

Self-hosted production instances include two default outbound data flows to Chatwoot unless explicitly disabled or overridden:

1. **Chatwoot Hub version check & telemetry (`lib/chatwoot_hub.rb`):** `ChatwootHub.sync_with_hub` sends instance metadata (`installation_identifier`, version, `FRONTEND_URL` host, environment, edition) and, by default, aggregate usage counts (accounts, users, inboxes, conversations, message counts) to Chatwoot Hub. Set `DISABLE_TELEMETRY=true` to omit usage counts.
2. **Mobile push notification relay (`app/services/notification/push_notification_service.rb`):** `ENABLE_PUSH_RELAY_SERVER` defaults to `true` (`.env.example`). When agents use the official Chatwoot mobile app without custom Firebase credentials (`FIREBASE_PROJECT_ID` and `FIREBASE_CREDENTIALS`), push payloads (including notification title and message preview) are relayed through Chatwoot's push relay server. Set `ENABLE_PUSH_RELAY_SERVER=false` or configure your own Firebase credentials to disable relaying through Chatwoot.

## Optional Third-Party Integrations (`.env.example`)

The following external providers process data only when explicitly configured by the operator:

| Provider | Purpose | `.env.example` / Code Reference |
| --- | --- | --- |
| Amazon Web Services (S3 / SES / SNS) | File storage & inbound email ingress | `S3_BUCKET_NAME`, `AWS_ACCESS_KEY_ID`, `AWS_REGION`, `ACTION_MAILBOX_SES_SNS_TOPIC` |
| Sentry | Error & performance monitoring (`send_default_pii = true` in `config/initializers/sentry.rb` unless `DISABLE_SENTRY_PII` is set) | `SENTRY_DSN`, `ENABLE_SENTRY_TRANSACTIONS`, `DISABLE_SENTRY_PII` |
| Stripe | Billing & subscription payments | `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET` |
| Meta (Facebook & Instagram) | Messenger & Instagram messaging channels | `FB_APP_ID`, `FB_APP_SECRET`, `FB_VERIFY_TOKEN`, `IG_VERIFY_TOKEN` |
| X (Twitter) | Twitter / X channel integration | `TWITTER_APP_ID`, `TWITTER_CONSUMER_KEY`, `TWITTER_CONSUMER_SECRET`, `TWITTER_ENVIRONMENT` |
| Slack | Workspace integration & OAuth | `SLACK_CLIENT_ID`, `SLACK_CLIENT_SECRET`, `SLACK_SIGNING_SECRET` |
| Google | OAuth authentication and customer email ingestion/sending via Gmail API & IMAP/SMTP when the email channel is configured | `GOOGLE_OAUTH_CLIENT_ID`, `GOOGLE_OAUTH_CLIENT_SECRET` |
| Microsoft | Azure / Microsoft OAuth authentication and customer email ingestion/sending via Microsoft IMAP/SMTP when the email channel is configured | `AZURE_APP_ID`, `AZURE_APP_SECRET` |
| Inbound Email Providers (Mailgun, Mandrill, Postmark, SendGrid, Amazon SES) | Action Mailbox inbound email processing | `RAILS_INBOUND_EMAIL_SERVICE`, `MAILGUN_INGRESS_SIGNING_KEY`, `MANDRILL_INGRESS_API_KEY` |
| APM & GeoIP (Elastic APM, Scout, New Relic, Datadog, MaxMind) | Optional telemetry, APM & IP geolocation | `ELASTIC_APM_SERVER_URL`, `SCOUT_KEY`, `NEW_RELIC_LICENSE_KEY`, `DD_TRACE_AGENT_URL`, `IP_LOOKUP_API_KEY` |
