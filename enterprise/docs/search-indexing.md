# Conversation search indexing

Tracking: [CW-7523](https://linear.app/chatwoot/issue/CW-7523/opensearch-support-for-conversations).

## Live indexing

The `advanced_search_conversations` feature is off by default. No migration enables
it for existing accounts. When OpenSearch is configured, `db:chatwoot_prepare` and
`db:migrate` automatically run `search:setup_conversations` after database preparation.
This creates a missing conversation index without clearing an existing one. Community
Edition and installations without OpenSearch skip this step. A provisioning failure
fails the deployment command; correct the connection or permissions and rerun it.
Already-completed database migrations remain applied.

The explicit `bundle exec rails search:setup_conversations` command remains available
for operators. Setup creates the index only; it does not enable the account flag or backfill data.
After all web and worker processes run the new code, enable indexing for an account
with `Account.find(account_id).enable_features!('advanced_search_conversations')`.
Every conversation document includes `account_id` and `contact_id`. Contact details are
excluded; contact indexing is a separate feature. Activity timestamps remain available
for the planned conversation-filter migration.

Searchkick 5.5.2 owns the Redis ID queue and bulk jobs. Committed writes add IDs to
`Conversation.search_index.reindex_queue`; a scheduled job invokes Searchkick's
`ProcessQueueJob` every 30 seconds. It deduplicates each page and creates native
`ProcessBatchJob` jobs. Run workers for `async_database_migration` (and the configured
Searchkick queue if overridden). Queue delay and engine refresh add to visibility
latency; 30 seconds is a scheduling interval, not a guarantee.

Searchkick shares Alfred's existing Redis connection pool and its size/checkout timeout.
A small adapter yields the checked-out raw client because Searchkick uses raw commands
and its own `searchkick:` key prefixes. Alfred's other callers retain their `alfred:`
namespace. No additional pool or queue-key migration is needed; search queue traffic
shares the pool's connection capacity with existing Alfred operations.

Inspect pending IDs with `Conversation.search_index.reindex_queue.length`, and
monitor normal Sidekiq queue latency, retries and dead jobs. There are no custom
Redis leases, Lua scripts, throughput thresholds or external-version counters.
Searchkick uses current primary records when jobs run and removes missing records.
Contact edits and CSV contact imports do not enqueue conversation indexing.
Conversation contact-ID changes (including merges), message activity and historical
conversation imports capture the corresponding conversation updates. Deletes still enqueue cleanup when
an account's writer flag has been disabled. This cleanup also runs for accounts whose
flag was never enabled, which is why deployment provisions the index even with the flag off.

## Lifecycle and recovery

Setup runs during deployment and never clears an existing index. The scheduled drain leaves
IDs queued when the index is absent; normal application writes do not provision it.
Do not delete/recreate an active index while jobs are running. Disable search reads,
quiet indexing workers, provision/rebuild, and populate before restoring reads. Disable
OpenSearch automatic index creation for the conversation index in production so
already-enqueued bulk jobs cannot recreate an empty, incorrectly mapped index.

Searchkick's queue is best effort: it removes IDs before scheduling a bulk job, so
process death in that interval can lose an update. A database commit followed by a
failed Redis enqueue has the same need for repair. Ordinary job exceptions retry in
Sidekiq; concurrent bulk jobs can finish out of order. This implementation deliberately
uses Searchkick's behavior rather than recreating a reliable queue around it. Recover
with a backfill/rebuild; a missing match cannot be recovered by SQL authorization.

Message activity updates run before the database transaction commits, but search IDs
are queued only after all surrounding transactions commit. Rolled-back messages do
not enqueue. Redis errors and connection-pool checkout timeouts are captured through
`ChatwootExceptionTracker` inside the enqueue callback so message delivery and later
callbacks continue. The missed index update still requires reindexing for recovery.

Before a code rollback, disable producers and drain/cancel this feature's queued,
scheduled and retry jobs while their classes are available. Retain the index until
its retirement is explicitly scheduled. Enabling the account flag starts live indexing
when OpenSearch is configured; historical records require an explicit account reindex.
Search reads remain on PostgreSQL until the later reader PRs are deployed. Complete
backfill for enabled accounts before deploying those PRs, which use the same flag
to select OpenSearch reads. There is no separate read-activation flag or readiness marker.
