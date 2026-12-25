# `GET /helpers/problems`

A **problem** is something in the books that wants looking into. The word is the helpers': the core has no notion of a problem, and what it knows of is the balance assertions that aren't true ("Balance assertions", in the core's documentation). This helper lists the books' problems, which are of three types: the balance assertions that aren't true, in the order of their ids, then the stranded lines, in the order of theirs, then the reconciled statements whose bridge leaves something unexplained, in the order of their ids.

```json
{"commit": "9b1a...", "untrueBalanceAssertions": {"count": 1},
 "problems": [
   {"type": "untrue-balance-assertion", "balanceAssertionId": 7, "ledgerId": 1, "accountId": 21, "commodity": "USD",
    "throughDate": "2025-11-30", "asserted": "-1892.1", "bookBalance": "-1917.1", "offBy": "-25"},
   {"type": "stranded-line", "lineId": 5311, "ledgerId": 1, "accountId": 24, "statementAccountId": 21, "commodity": "USD",
    "date": "2025-10-14", "amount": "-18.4"},
   {"type": "unexplained-statement-bridge", "statementId": 30, "ledgerId": 1, "accountId": 21, "commodity": "USD",
    "startsOn": "2025-11-01", "endsOn": "2025-11-30", "closingBalance": "-1817.1", "bookBalance": "-1917.1", "unexplained": "-100"}]}
```

Each problem has its `type`:

| `type` | What it is | Its key in a `problemCounts` |
|---|---|---|
| `untrue-balance-assertion` | A balance assertion that isn't true. | `untrueBalanceAssertions` |
| `stranded-line` | A line that no statement lists, in a span that reconciled statements and a balance assertion both cover. | `strandedLines` |
| `unexplained-statement-bridge` | A reconciled statement with a closing balance whose bridge to the books' balance leaves a non-zero `unexplained` difference. | `unexplainedStatementBridges` |

An untrue balance assertion is as a write's answer gives one, in the `added` and `cleared` of its `untrueBalanceAssertions`, with its `type` beside it, and "Balance assertions", in the core's documentation, says when an assertion is untrue and what its fields are. The guide's recipe for pinning a checked balance says how to trace and fix one.

A **stranded line** is a line on no statement, in an account that reconciled statements are on or one beneath it, in their commodity, dated from the start of the earliest of those statements through the earlier of two days: the day of the latest balance assertion on the statements' account in that commodity, and the end of the latest of those statements. Lines before that start are history not yet reconciled. Lines after that day are waiting, for their statement or for reconciling to reach them. With no assertion nothing is stranded. The second of the two days is there for an account asserted ahead of where it is reconciled, as one whose balances were carried over from other books is: reconciling its first statement doesn't strand every line since. A stranded line's `lineId` is the line's id, and its `ledgerId`, `accountId`, `commodity`, `date` and `amount` are the line's own. Its `statementAccountId` is the account whose reconciled statements should list it, which is the line's account or one above it: here a cardholder's sub-account of the card.

An **unexplained statement bridge** is a reconciled statement with a closing balance whose bridge ([`GET /helpers/statements`](statements.md)) has a non-zero `unexplained` amount. Its `statementId`, `ledgerId`, `accountId`, `commodity`, `startsOn`, `endsOn` and `closingBalance` are the statement's own, and `bookBalance` and `unexplained` are from its bridge.

A problem refuses no write. Core's `untrueBalanceAssertions.count` (present on every answer when non-zero) is realm-wide regardless of filters here and counts only untrue assertions; `problemCounts` is helper-only ([`GET /helpers/ledgers`](ledgers.md), [`GET /helpers/standings`](standings.md)) and counts all three problem types. This helper lists problems and omits `problemCounts`.

Besides `?commit=<id>`, it takes three parameters that narrow the list, and they can be combined:

| Parameter | The problems it keeps |
|---|---|
| `?type=<type>` | Those of that type: `untrue-balance-assertion`, `stranded-line`, or `unexplained-statement-bridge`. Another value is answered 400, with the `types` there are. |
| `?ledgerId=<id>` | Those in that ledger. |
| `?accountId=<id>` | Those of that account: the assertions on it, the statements on it whose bridge is unexplained, the stranded lines in it, and the stranded lines that its statements should list, wherever beneath it they are, which name it as their `statementAccountId`. So it lists every problem that the account's standing counts. With `?ledgerId`, the account is one of that ledger. |

An id that names no ledger or no account is answered 404, and so is an account that isn't in the ledger named with it, so that an empty list always means there are no such problems.

It is made of up to four queries, sent in one `POST /query`: the queries for the requested `type` (or all three when omitted) plus an existence check, each narrowed by `ledgerId` and `accountId` in SQL. The first finds untrue balance assertions (`?1` `ledgerId`, `?2` `accountId`, each null when omitted):

```sql
WITH RECURSIVE sub(ancestor, descendant) AS (
  SELECT DISTINCT b.account_id, b.account_id
  FROM balance_assertion b
  JOIN account a ON a.id = b.account_id
  WHERE (?1 IS NULL OR a.ledger_id = ?1) AND (?2 IS NULL OR b.account_id = ?2)
  UNION ALL
  SELECT s.ancestor, a.id FROM sub s JOIN account a ON a.parent_id = s.descendant),
books AS MATERIALIZED (
  SELECT b.id AS balance_assertion_id, a.ledger_id, b.account_id, c.code AS commodity, b.through_date,
         b.amount AS asserted,
         coalesce((SELECT sum(l.amount) FROM sub s JOIN line l ON l.account_id = s.descendant
                   WHERE s.ancestor = b.account_id AND l.commodity_id = b.commodity_id
                     AND l.date <= b.through_date), 0) AS book_balance
  FROM balance_assertion b
  JOIN account a ON a.id = b.account_id
  JOIN commodity c ON c.id = b.commodity_id
  WHERE (?1 IS NULL OR a.ledger_id = ?1) AND (?2 IS NULL OR b.account_id = ?2)),
untrue AS (
  SELECT balance_assertion_id, ledger_id, account_id, commodity, through_date, asserted, book_balance,
         book_balance - asserted AS off_by
  FROM books
  WHERE book_balance <> asserted)
SELECT balance_assertion_id, ledger_id, account_id, commodity, through_date, asserted, book_balance, off_by
FROM untrue
ORDER BY balance_assertion_id
```

The second finds the stranded lines, with `?1` as `ledgerId`, `?2` null, and `?3` as `accountId` (matching either the line's own account or the statement account whose span covers it):

```sql
WITH RECURSIVE span AS (
  SELECT s.account_id, a.ledger_id, s.commodity_id, min(s.starts_on) AS starts,
         min(max(s.ends_on), (SELECT max(b.through_date) FROM balance_assertion b
                              WHERE b.account_id = s.account_id AND b.commodity_id = s.commodity_id)) AS ends
  FROM statement s
  JOIN account a ON a.id = s.account_id
  WHERE s.is_reconciled = 1 AND (?1 IS NULL OR a.ledger_id = ?1) AND (?2 IS NULL OR s.account_id = ?2)
  GROUP BY s.account_id, s.commodity_id),
sub(ancestor, descendant) AS (
  SELECT account_id, account_id FROM span WHERE ends IS NOT NULL
  UNION
  SELECT s.ancestor, a.id FROM sub s JOIN account a ON a.parent_id = s.descendant),
stranded AS (
  SELECT l.id AS line_id, span.ledger_id, l.account_id, span.account_id AS statement_account_id,
         c.code AS commodity, l.date, l.amount
  FROM span
  JOIN sub ON sub.ancestor = span.account_id
  JOIN line l ON l.account_id = sub.descendant AND l.date BETWEEN span.starts AND span.ends
  JOIN commodity c ON c.id = l.commodity_id
  WHERE l.commodity_id = span.commodity_id AND l.statement_id IS NULL)
SELECT line_id, ledger_id, account_id, statement_account_id, commodity, date, amount
FROM stranded
WHERE (?3 IS NULL OR account_id = ?3 OR statement_account_id = ?3)
ORDER BY line_id
```

The third finds the reconciled statements whose bridge leaves something unexplained. It is the second query of [`GET /helpers/statements`](statements.md), which computes each statement's bridge, with `?1` null, `?2` as `accountId` and `?3` as `ledgerId`, and a `SELECT` that keeps the statements whose `unexplained` isn't zero and the columns a problem has:

```sql
WITH RECURSIVE picked AS (
  SELECT s.id, a.ledger_id, s.account_id, s.commodity_id, c.code AS commodity,
         s.starts_on, s.ends_on, s.closing_balance,
         (SELECT min(f.starts_on) FROM statement f
          WHERE f.account_id = s.account_id AND f.commodity_id = s.commodity_id
            AND f.is_reconciled = 1) AS first_starts_on
  FROM statement s
  JOIN account a ON a.id = s.account_id
  JOIN commodity c ON c.id = s.commodity_id
  WHERE s.is_reconciled = 1 AND s.closing_balance IS NOT NULL
    AND (?1 IS NULL OR s.id = ?1) AND (?2 IS NULL OR s.account_id = ?2) AND (?3 IS NULL OR a.ledger_id = ?3)),
sub(ancestor, descendant) AS (
  SELECT DISTINCT account_id, account_id FROM picked
  UNION ALL
  SELECT s.ancestor, a.id FROM sub s JOIN account a ON a.parent_id = s.descendant),
parts AS MATERIALIZED (
  SELECT p.id AS statement_id, p.ledger_id, p.account_id, p.commodity, p.starts_on, p.ends_on, p.closing_balance,
         coalesce(sum(CASE WHEN l.date <= p.ends_on THEN l.amount END), 0) AS book_balance,
         count(CASE WHEN l.date <= p.ends_on AND t.ends_on > p.ends_on THEN 1 END) AS on_later_statement_count,
         coalesce(sum(CASE WHEN l.date <= p.ends_on AND t.ends_on > p.ends_on THEN l.amount END), 0) AS on_later_statement_sum,
         count(CASE WHEN l.date > p.ends_on AND t.ends_on <= p.ends_on THEN 1 END) AS dated_after_end_count,
         coalesce(sum(CASE WHEN l.date > p.ends_on AND t.ends_on <= p.ends_on THEN l.amount END), 0) AS dated_after_end_sum,
         count(CASE WHEN l.id IS NOT NULL AND t.id IS NULL AND l.date BETWEEN p.first_starts_on AND p.ends_on THEN 1 END) AS on_no_statement_count,
         coalesce(sum(CASE WHEN t.id IS NULL AND l.date BETWEEN p.first_starts_on AND p.ends_on THEN l.amount END), 0) AS on_no_statement_sum
  FROM picked p
  JOIN sub ON sub.ancestor = p.account_id
  LEFT JOIN line l ON l.account_id = sub.descendant AND l.commodity_id = p.commodity_id
  LEFT JOIN statement t ON t.id = l.statement_id
  GROUP BY p.id),
bridge AS (
  SELECT statement_id, ledger_id, account_id, commodity, starts_on, ends_on, closing_balance, book_balance,
         on_later_statement_count, on_later_statement_sum, dated_after_end_count, dated_after_end_sum,
         on_no_statement_count, on_no_statement_sum,
         book_balance - closing_balance - on_later_statement_sum + dated_after_end_sum - on_no_statement_sum AS unexplained
  FROM parts)
SELECT statement_id, ledger_id, account_id, commodity, starts_on, ends_on, closing_balance, book_balance, unexplained
FROM bridge
WHERE unexplained <> 0
ORDER BY statement_id
```

The last query asks whether there is a ledger with the id that `ledgerId` gives, and an account with the id that `accountId` gives, in that ledger if one is named. The 404s are answered from it.

A row of each problem query becomes a problem as it is: each column's key is the column's name in camelCase, so that `balance_assertion_id` is `balanceAssertionId` and `off_by` is `offBy`, and `type` is added (`untrue-balance-assertion`, `stranded-line`, or `unexplained-statement-bridge`).
