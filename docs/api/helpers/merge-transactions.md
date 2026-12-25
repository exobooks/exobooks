# `merge-transactions`

A write helper used as a mutation in `POST /commit` (see `POST /commit` in the core's documentation). It makes several existing transactions one, for what was recorded as several and turns out to be one, such as a transfer imported once from each account's feed.

```json
{"exobooksVersion": "0.69.0",
 "message": "Combine the two halves of the transfer to savings",
 "mutations": [
   {"type": "merge-transactions", "transactionId": 310, "from": [311], "memo": "Transfer to savings",
    "metadata": {"origin": "transfer"}},
   {"type": "update-transaction", "transactionId": 310, "lines": [{"lineId": 620}, {"lineId": 622}]}
 ]}
```

## Fields

| Field | What |
|---|---|
| `type` | `"merge-transactions"` |
| `transactionId` | Numeric id of the existing transaction that stays (no tempid). |
| `from` | Non-empty array of distinct numeric ids of other existing transactions to merge into `transactionId` (none equal to `transactionId`, no tempids). |
| `memo` | The surviving transaction's memo afterwards; always required (`null` for none), since the memos being combined say different things and nothing else can choose one. |
| `metadata` | Optional object of metadata key to value (`null` deletes a key) applied to `transactionId`, used to settle any keys the transactions disagree on and to set any other keys. |

## What it does

The lines of the transactions in `from` become lines of `transactionId`, and the transactions in `from` are deleted. No line is changed, added or removed: each keeps its id, its metadata, its facets, its feed lines, its links and its attachments, and since each transaction balanced, the one they become does. Lines that cancel afterwards, such as two lines under `Unknown`, are yours to drop with an `update-transaction` after it, in the same commit (as above) or a later one. The guide's recipe for uncategorized transactions and transfers explains when to drop or keep the `Unknown` lines (same-day merge vs. multi-day clearing account) and why source IDs belong on lines rather than transactions.

`transactionId` ends with the metadata, attachments and transaction facets of all the merged transactions. A metadata key that only some of them have, or that those that have it agree on, is kept. A key they have different values for is refused 400, with `conflicts` in the error's `data`, each entry having `key` and `values` (`[{"transactionId": ..., "value": ...}]`), unless `metadata` gives that key (with the value to keep, or `null` to drop it). Note that resolving a conflict on a `unique` transaction-level key frees the discarded value, so a later `ifAbsent` import using that discarded ID will create a duplicate transaction rather than matching the merged one. Any facet on a `from` transaction not already on `transactionId` is copied onto `transactionId` via `assign-facet`; if two merged transactions hold different facets under the same exclusive root, core refuses 400 at this mutation's position so you can unassign the unwanted facet first.

Two write helpers in the same commit cannot name the same transaction. Put follow-up core mutations (such as `update-transaction`, `update-line`, or `assign-facet`/`unassign-facet`) after `merge-transactions`, or send preparatory edits in an earlier commit.

## What it is made of

Before the commit runs, the helper reads the books at the latest commit in one `POST /query` of five queries, passing the ids of `transactionId` and `from` (or `from` alone) as a JSON array in `?1`.

Check that every named transaction exists (`?1` = `[transactionId, ...from]`):

```sql
SELECT id FROM transaction WHERE id IN (SELECT value FROM json_each(?1)) ORDER BY id
```

Find the lines to move (`?1` = `from`):

```sql
SELECT id FROM line WHERE transaction_id IN (SELECT value FROM json_each(?1)) ORDER BY id
```

Read metadata on all named transactions to detect conflicts and carry over keys from `from` (`?1` = `[transactionId, ...from]`). A key is a conflict when `distinct_values`, the count of its values among the named transactions as SQLite tells them apart, is more than one: the comparison that keeps a unique key's values apart, so two objects whose keys are in different orders are two values, and `1` and `1.0` are one.

```sql
WITH merged AS (
  SELECT row_id, key_id, value FROM metadata
  WHERE table_id = 3 AND row_id IN (SELECT value FROM json_each(?1))),
counted AS (
  SELECT key_id, count(DISTINCT value) AS distinct_values FROM merged GROUP BY key_id)
SELECT m.row_id AS transaction_id, k.name AS key, typeof(m.value) AS value_type,
       CASE WHEN typeof(m.value) = 'blob' THEN json(m.value) ELSE m.value END AS value,
       c.distinct_values
FROM merged m
JOIN metadata_key k ON k.id = m.key_id
JOIN counted c ON c.key_id = m.key_id
ORDER BY k.name, m.row_id
```

Read attachments on all named transactions to copy those not already on `transactionId` (`?1` = `[transactionId, ...from]`):

```sql
SELECT row_id AS transaction_id, document_id
FROM attachment
WHERE table_id = 3 AND row_id IN (SELECT value FROM json_each(?1))
ORDER BY document_id, row_id
```

Read facets on all named transactions to copy those not already on `transactionId` (`?1` = `[transactionId, ...from]`):

```sql
SELECT row_id AS transaction_id, facet_id
FROM row_facet
WHERE table_id = 3 AND row_id IN (SELECT value FROM json_each(?1))
ORDER BY facet_id, row_id
```

It then expands into core mutations in this order (deleting `from` before setting metadata so unique keys carried over from `from` are freed first):

1. `{"type": "update-line", "lineId": <id>, "transactionId": <transactionId>}` for each line of `from`, in id order.
2. `{"type": "attach-document", "documentId": <documentId>, "table": "transaction", "rowId": <transactionId>}` for each document attached to `from` not already on `transactionId`, in document id order.
3. `{"type": "assign-facet", "facetId": <facetId>, "table": "transaction", "rowId": <transactionId>}` for each facet assigned to `from` not already on `transactionId`, in facet id order.
4. `{"type": "delete-transaction", "transactionId": <id>}` for each id in `from`, in the order given.
5. `{"type": "update-transaction", "transactionId": <transactionId>, "memo": <memo>}`.
6. `{"type": "set-metadata", "table": "transaction", "rowId": <transactionId>, "key": <key>, "value": <value>}` for each metadata key carried over from `from` (not already on `transactionId`) and each key in the request's `metadata`, in key order.
