# Third-Party Services & Subprocessors

This document summarizes the third-party services referenced in `.env.example` to help security and compliance teams complete GDPR Article 28 and SOC 2 vendor reviews.

> **Note:** For **self-hosted deployments**, data is only sent to the optional integrations you explicitly configure. For **Chatwoot Cloud**, refer to the official Privacy Policy and Data Processing Addendum at https://www.chatwoot.com/privacy-policy.

| Provider | Purpose | `.env.example` Reference |
| --- | --- | --- |
| Amazon Web Services (S3) | File & attachment storage | `S3_BUCKET_NAME`, `AWS_ACCESS_KEY_ID`, `AWS_REGION` |
| Stripe | Billing & subscription payments | `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET` |
| Slack | Workspace integration & OAuth | `SLACK_CLIENT_ID`, `SLACK_SIGNING_SECRET` |
| Google | OAuth authentication | `GOOGLE_OAUTH_CLIENT_ID`, `GOOGLE_OAUTH_CLIENT_SECRET` |
