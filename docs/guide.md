# Keeping books with exobooks

How to use exobooks' data model and primitives well, plus quirks of specific banks. The [API documentation](api.md), [core documentation](api/core.md), and [helpers documentation](api/helpers.md) are the contract; this guide is non-contractual advice. Before starting a task listed under "Recipes" below, read that page first.

## What belongs in the books, and what belongs with you

exobooks is the ledger, not the bookkeeper. It holds **what happened** and source evidence; **how to decide what to write next** lives in your own memory or workspace.

1. **Derivable from the books — query it, don't store it.** Repeat bank-payee-to-counterparty mappings (from `feed_line` → `line_feed_line` → `line.counterparty_id`), a payee's usual expense account, running balances, and unpaid remainders are already in the ledger.
2. **A durable fact about a row any reader needs — store it in the realm.** Put account boundaries in `account.description`; put external source IDs (`mercury.transaction-id`, `qbo.id`), account numbers, institution details, invoice numbers, or row-specific clarifications in `metadata` or attached `document`s so another session, agent, or SQLite export has them.
3. **Policy, judgment, or workflow — keep it with you.** Categorization playbooks, capitalization thresholds, approval habits, bank-fetch scripts, and follow-up tasks belong in your workspace or memory, not realm metadata.

## Scoping unique metadata keys

Custom metadata keys should be namespaced (`<namespace>.<key>`, e.g., `bill.ref`, `mercury.transaction-id`); `exobooks.` is reserved for keys exobooks defines ([Metadata, and importing safely](api/core.md#metadata-and-importing-safely)).

A metadata key declared `"unique": true` is unique across the **whole realm** — every ledger, feed, and table — not per ledger. When external systems number rows independently (two QuickBooks companies both have `Purchase.6` and `Vendor.12`), keep IDs apart in one of two ways:

1. **Scope the value (one key, prefixed values):** e.g. `qbo.id` = `"<company-id>/Purchase.6"`. Simple cross-ledger queries, but a shared `counterparty` row (which has no `ledger_id`) can only hold one value per key, so it cannot carry two companies' vendor IDs under one `qbo.id` key.
2. **Scope the key name (one unique key per source):** e.g. `qbo.<company>.id` = `"Purchase.6"`. Keeps raw IDs verbatim and lets one shared `counterparty` carry IDs from multiple companies at once.

## Pending transactions

`feed_line` has no pending flag and statements list only posted transactions, so exclude pending transactions before writing feed lines or importing into the ledger.

## What isn't known yet

Every ledger comes with a sixth root, `Unknown` ("The books", in the API documentation). Put unknown sides of imported transactions under it (such as `Unknown:Uncategorized`) rather than guessing a category or using an account under `Expenses`: the UI and reports treat `Unknown` as a separate section. Give each unknown item its own line — unresolved work is the **count** of lines under `Unknown`, not their net sum. See [Uncategorized transactions, transfers, and unexplained differences](guide/recipes/uncategorized-transactions.md).

## When it happened, and when the bank posted it

A ledger line's `date` is when the event happened in the books' calendar; a feed line's `postedOn` is the day the institution posted it to the account, in the institution's calendar: it finds a statement's candidate lines, and `line.statement_id` records which statement lists a line, which can differ at a period's edges. Core mutations never convert instants to dates (`import-feed-lines` performs that conversion given an explicit `timeZone`, below). A feed line stores what its source gave (`transactedOn`, `transactedAt`, `postedAt`, `postedOn`): when a source gives only `postedAt` with no posting date, derive the required `postedOn` from `postedAt` in the **institution's** calendar (not the ledger's time zone), whereas if a source gives only `transactedAt`, leave `transactedOn` null.

Exobooks stores no time zone in the schema, and no core call takes one. Keep a ledger's default IANA time zone (e.g., `America/Los_Angeles`) in your workspace or ordinary ledger metadata (`books.time-zone`) so period cutoffs stay consistent across sessions; ask your user if unknown. When inheriting books with no recorded zone, compare `at` with `date` on existing lines as a fallback. The write helper [`import-feed-lines`](api/helpers/import-feed-lines.md) accepts `timeZone` explicitly and applies the four-step dating rule: `transactedOn`, else day of `transactedAt`, else day of `postedAt`, else `postedOn` (and sets `line.at` to the matching instant if present).

Write `transactedAt` or `postedAt` only when the source provides an actual time of day, never a synthetic midnight like `00:00:00Z` (converting synthetic UTC midnight into a western zone shifts lines backward by a day). Write `transactedOn` or `transactedAt` only when the source's date is genuinely when the event happened (e.g., a card charge date), not when a payment was scheduled, entered, or approved; when unsure what a source date means, leave both null.

Because `line.date` can differ from `postedOn` (late-posting card charges, or UTC bank postings late in the day in the Americas), a reconciled account's book balance on a statement's `endsOn` need not equal the statement's `closingBalance`. Don't move `line.date` to force them to match; use statement membership (`line.statement_id`) and the statement's `bridge` ([Reconciling bank, card, and vendor statements](guide/recipes/reconciling-statements.md)).

## When someone else may change the books while you work

Another session, another agent, or a bank integration can commit between your read and your write. Where a write depends on what you just read (reconciliation, user-approved edits, splits, recategorizations, undos), use `expectedHead`:

1. Take `commit` from your first read and pass it to every subsequent read (`?commit=<id>` on helpers, `GET /export`, `GET /documents/<id>/content`; `"commit"` in `POST /query`) so all reads see one snapshot. (`GET /commits` and `GET /commits/<id>` read history and refuse `commit`.)
2. Send that commit as `expectedHead` on both any dry run (using `queriesAfter` to read post-commit figures from the dry run) and the final commit.
3. On 409 with `data.head`, inspect commits since yours; if none affect your write, retry with `data.head`, otherwise re-read from there.

Skip `expectedHead` on pure `ifAbsent` imports so a timed-out request can be retried verbatim (with `expectedHead`, retrying after an already-committed timeout returns 409). That requires every created row to be findable on retry by natural key or a unique metadata key — notably `create-feed`, which has no natural key and creates a duplicate feed if retried without a unique metadata key.

## Showing your user the books

Link your user to exobooks' UI ("Links to the UI", in the API documentation) whenever it beats pasting a table or asking them to take your word for a change:

- After commits to review, link to `/changes/<n>..<m>`.
- When asking about transactions, link to `/transactions/<id>,<id>` or mark them in context with `/accounts/<id>/<dates>/marked/<id>,<id>`.
- When reporting a figure, link to the underlying lines or report.
- After reconciling or asserting balances, link to `/accounts/<id>/statements` or `/statements/<id>` (and `/ledgers/<id>/accounts` for checked-through dates).
- When you find or leave a problem (an untrue assertion, stranded line, or unexplained statement bridge), link to `/problems` and say what resolves it.

## Recipes

### Bookkeeping

- [Bills, invoices, and receipts](guide/recipes/bills-and-invoices.md): modeling AP/AR, partial payments, bundled wires, and cash-basis attribution with `link` and `document`.
- [Dimensions, classes, departments, and tags](guide/recipes/dimensions-and-tags.md): facet roots, exclusive vs. multivalued trees, recategorization, non-double-counting SQL roll-ups, and historical org-chart queries.
- [Tax filings, audits, and period closes](guide/recipes/filings-and-closes.md): pinning commits with checkpoints, pairing `commit` and `throughDate`, opening-balance bridges, and tracking post-filing overrides.
- [Uncategorized transactions, transfers, and unexplained differences](guide/recipes/uncategorized-transactions.md): `Unknown` sub-accounts, unique-key placement for `merge-transactions`, two-feed transfers, statement discrepancies, and custom reports.
- [Reconciling bank, card, and vendor statements](guide/recipes/reconciling-statements.md): where statements come from, statement totals and refund signs, feedless reconciliation, single-commit dry-run bridges, when to assert a card's balance, stranded lines, bank restatements, and opening-balance cutoffs.
- [Pinning a balance you have checked, and what to do when a write would move it](guide/recipes/checked-balances.md): `basisStatementId` vs. `note`, resolving `balance-assertion-untrue` 409s, bisecting untrue assertions across commits, and assertions vs. checkpoints.
- [Exporting and backups](guide/recipes/exporting.md): SQLite backups vs. Beancount exports, binary `bigdec` caveats, and checking problems at the export commit.

### Banks

- [Mercury](guide/recipes/mercury.md): why Mercury's REST API beats Plaid, read-only tokens, endpoints and status mapping (including failed-payment returns), statement quirks, and deduplicating against Plaid.
