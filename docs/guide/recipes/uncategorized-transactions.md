# Uncategorized transactions, transfers, and unexplained differences

## Accounts under `Unknown`

Every ledger comes with a placeholder root `Unknown` ("The books", in the API documentation). Create sub-accounts beneath it — conventionally `Unknown:Uncategorized` for imported lines not yet categorized and `Unknown:Discrepancies` for unexplained statement differences — rather than under `Expenses`, so the UI and reports treat them as unfinished work. Keep each unknown item on its own line (`Unknown` tracks work left by **line count**, never by net balance). To show unresolved lines to your user, link to `/accounts/<unknown-root-id>`.

When importing existing feed lines into `Unknown:Uncategorized`, use the write helper `import-feed-lines` (`api/helpers/import-feed-lines.md`). When creating transactions manually from a feed with `ifAbsent`, put the bank's unique transaction ID on the **bank account's line** (not on the transaction) under a separate unique key from the feed line's unique key — keeping it on the line ensures it survives `merge-transactions` (below) without a unique-key collision.

## Transfers between two accounts that each have a feed

Import each account's feed independently with its offset under `Unknown`, then resolve matching opposite-sign pairs in one of two ways:

- **Clearing account (required when the two sides are on different dates):** Move both `Unknown` lines to a clearing account (e.g., `Assets:Transfers-in-Transit`) with `update-line`, and optionally link them with `create-link`. Because exobooks requires every transaction to balance **per date**, multi-day transfers cannot delete the intermediate lines.
- **Same-day merge:** Combine the two transactions with the write helper `merge-transactions` (`api/helpers/merge-transactions.md`) and drop the two cancelling `Unknown` lines with `update-transaction` in the same commit:

  ```json
  [{"type": "merge-transactions", "transactionId": 310, "from": [311], "memo": "Transfer to savings"},
   {"type": "update-transaction", "transactionId": 310, "lines": [{"lineId": 620}, {"lineId": 622}]}]
  ```

  Because `merge-transactions` takes existing numeric transaction IDs (no tempids), import both halves before merging them.

## Differences nobody can explain

Book an untraceable statement difference as its own transaction between the statement's account and `Unknown:Discrepancies`, dated within the statement's period, put it on the statement, and set it as `discrepancyLineId` ([Reconciling bank, card, and vendor statements](reconciling-statements.md)). Keep each discrepancy on a separate line even if two cancel.

## Custom reports

Any custom SQL balance sheet must include `Unknown` as its own section, or assets won't equal liabilities + equity + net income. The Beancount export maps `Unknown` to `Equity:Unknown` because Beancount has only five roots.
