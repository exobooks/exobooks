# `import-feed-lines`

A write helper used as a mutation in `POST /commit` (see `POST /commit` in the core's documentation). It imports existing feed lines into ledger transactions — one two-line transaction per feed line between the feed's account and an offset account, linked via `link-feed-line` — dating each line by the four-step rule using an explicit IANA `timeZone` whenever an instant-to-date conversion is needed.

Importing all unimported, non-excluded lines of feed 1 into `Unknown:Uncategorized`:

```json
{"exobooksVersion": "0.69.0",
 "message": "Import October checking feed lines as uncategorized",
 "mutations": [
   {"type": "import-feed-lines",
    "feedId": 1,
    "offsetAccountFQN": "Unknown:Uncategorized",
    "timeZone": "America/Los_Angeles"}
 ]}
```

Importing specific feed lines directly to a known expense account:

```json
{"exobooksVersion": "0.69.0",
 "message": "Import AWS hosting charges",
 "mutations": [
   {"type": "import-feed-lines",
    "feedLineIds": [41, 42],
    "offsetAccountId": 14,
    "timeZone": "America/Los_Angeles"}
 ]}
```

## Fields

| Field | What |
|---|---|
| `type` | `"import-feed-lines"` |
| `feedId` | Numeric id of an existing feed (no tempid); imports all of its unimported, non-excluded feed lines in `(posted_on, id)` order. Give `feedId` or `feedLineIds`, not both. |
| `feedLineIds` | Non-empty array of distinct numeric ids of existing feed lines (no tempids), imported in the order given. All named feed lines must belong to feeds in the same ledger. Give `feedId` or `feedLineIds`, not both. |
| `offsetAccountId` | Numeric id of an existing account in the feed's ledger for the counter-side of each transaction (no tempid). Give `offsetAccountId` or `offsetAccountFQN`, not both. |
| `offsetAccountFQN` | Fully qualified name of an account in the feed's ledger for the counter-side of each transaction, such as `"Unknown:Uncategorized"` or `"Expenses:Hosting"`. Give `offsetAccountId` or `offsetAccountFQN`, not both. |
| `timeZone` | Optional IANA time zone name (such as `"America/Los_Angeles"` or `"UTC"`; offsets like `"+05:00"` and abbreviations like `"PST"` are refused 400, as is `null`). Required whenever any imported feed line needs an instant-to-date conversion (`transactedOn` is null and `transactedAt` or `postedAt` is present). |

## What it does

For each feed line being imported, the helper creates a two-line transaction whose `memo` is the feed line's `memo` (omitted when null):

- A line on the feed's account (`feed.account_id`) with the feed line's `amount`, `commodity`, `date` and optional `at`, linked to the feed line with `link-feed-line`.
- An offset line on `offsetAccountId` / `offsetAccountFQN` (in the feed's ledger) with the negated `amount`, the same `commodity` and `date`, and no `at`.

Each line's `date` and the feed-account line's `at` follow the four-step dating rule (see "Feeds, and importing from them" in the core's documentation, and "When it happened, and when the bank posted it" in the guide):

1. If the feed line has `transactedOn`, `date` is `transactedOn`, and `at` is `transactedAt` if present (otherwise omitted; `postedAt` is not copied). No `timeZone` is needed.
2. Otherwise, if it has `transactedAt`, `date` is the calendar day of `transactedAt` in `timeZone`, and `at` is `transactedAt`. Requires `timeZone`.
3. Otherwise, if it has `postedAt`, `date` is the calendar day of `postedAt` in `timeZone`, and `at` is `postedAt`. Requires `timeZone`.
4. Otherwise, `date` is `postedOn`, and `at` is omitted. No `timeZone` is needed.

If `timeZone` is omitted and any imported feed line hits step 2 or 3, the commit is refused 400 with `feedLineIds` in the error's `data` naming the lines that need conversion. When `timeZone` is given, it is always validated against the JVM's IANA time zone list, even if no imported line needs conversion.

The commit is refused 400 if a feed has no associated account (`update-feed` first), if `feedId` has no unimported, non-excluded feed lines, if any id in `feedLineIds` does not exist, is excluded, or is already imported, or if the feeds of `feedLineIds` belong to different ledgers. Core also checks that the offset account exists in the feed's ledger, is not a placeholder, and that every derived date falls within both accounts' `openedOn`/`closedOn` range, remapping errors back to this mutation's position.

Two write helpers in the same commit cannot import the same feed line. Synthetic tempids used internally to wire `create-transaction` to `link-feed-line` are stripped from the 200 answer's `ids`.

## What it is made of

Before the commit runs, the helper reads the books at the latest commit in one `POST /query`.

When `feedId` is given, it runs two queries (`?1` = `feedId`).

Check that the feed exists and read its account and ledger:

```sql
SELECT f.id, f.account_id, a.ledger_id
FROM feed f
LEFT JOIN account a ON a.id = f.account_id
WHERE f.id = ?1
```

Read the feed's unimported, non-excluded feed lines:

```sql
SELECT fl.id, fl.feed_id, fl.posted_on, fl.posted_at, fl.transacted_on, fl.transacted_at,
       fl.amount, c.code AS commodity, fl.memo
FROM feed_line fl
JOIN commodity c ON c.id = fl.commodity_id
WHERE fl.feed_id = ?1 AND fl.is_excluded = 0
  AND NOT EXISTS (SELECT 1 FROM line_feed_line x WHERE x.feed_line_id = fl.id)
ORDER BY fl.posted_on, fl.id
```

When `feedLineIds` is given, it runs one query (`?1` = `feedLineIds` as a JSON array):

```sql
SELECT fl.id, fl.feed_id, f.account_id, a.ledger_id,
       fl.posted_on, fl.posted_at, fl.transacted_on, fl.transacted_at,
       fl.amount, c.code AS commodity, fl.memo, fl.is_excluded,
       EXISTS (SELECT 1 FROM line_feed_line x WHERE x.feed_line_id = fl.id) AS is_imported
FROM feed_line fl
JOIN feed f ON f.id = fl.feed_id
LEFT JOIN account a ON a.id = f.account_id
JOIN commodity c ON c.id = fl.commodity_id
WHERE fl.id IN (SELECT value FROM json_each(?1))
ORDER BY fl.id
```

It then expands into two core mutations for each feed line (in `(posted_on, id)` order for `feedId`, or the order given in `feedLineIds`):

1. `{"type": "create-transaction", "memo": <memo>, "lines": [{"id": <internal-tempid>, "accountId": <feed.account_id>, "amount": <amount>, "commodity": <commodity>, "date": <date>, "at": <at>}, {"ledgerId": <account.ledger_id>, "accountId": <offsetAccountId> | "accountFQN": <offsetAccountFQN>, "amount": <-amount>, "commodity": <commodity>, "date": <date>}]}` (`memo` and `at` omitted when null).
2. `{"type": "link-feed-line", "lineId": <internal-tempid>, "feedLineId": <feed_line.id>}`.
