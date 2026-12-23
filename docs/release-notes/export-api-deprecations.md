# Export storage and API changes

## Private storage for export files

Contact and conversation exports require private Active Storage. On self-hosted installations, new contact exports fail at publication if the configured service or any of its mirrors has `public: true`. Previously completed contact exports on a public service appear unavailable in **Settings → Data → Exports**, and their download endpoint returns HTTP 404.

Before upgrading, configure private storage for new exports, including every mirror. Changing the default service only affects new files. To keep existing, unexpired exports downloadable, make their current storage private or migrate their blobs to a private service. You can also create a fresh export on the private service.

## Deprecated API endpoints

The release that introduces conversation exports deprecates two endpoints. Both remain available throughout that release. Update integrations before the following feature release.

| Deprecated endpoint | Migration |
| --- | --- |
| `GET /api/v2/accounts/:account_id/reports/conversations_summary` | For aggregate metrics, call `GET /api/v2/accounts/:account_id/reports/summary` with `type=account`, the same `since`, `until`, and `business_hours` parameters. Read the current-period fields from the JSON response. Clients that require the old CSV layout must format those values as CSV. |
| `POST /api/v1/accounts/:account_id/data_exports/:id/rerun` | To start a new contact export, send the previous entry’s `export_options` as the JSON body of `POST /api/v1/accounts/:account_id/data_exports`. A successful request returns a new export ID. To retry a failed or stalled export under its existing ID, use `POST /api/v1/accounts/:account_id/data_exports/:id/retry` when `can_retry` is true. |

The legacy contact export field `can_rerun` is deprecated alongside the rerun endpoint.
