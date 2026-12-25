# `GET /helpers/statements`

The statements ("Statements", in the core's documentation), each with what the lines on it come to and, for a reconciled one that gives a closing balance, its bridge to the books' balance. It is how to see whether a statement ties and what figure to assert on it, for one statement or for every statement of an account at once.

```json
{"commit": "9b1a...",
 "statements": [
   {"id": 30, "ledgerId": 1, "accountId": 21, "commodity": "USD", "startsOn": "2025-11-01", "endsOn": "2025-11-30",
    "openingBalance": "-1204.5", "closingBalance": "-1850", "positiveTotal": "1204.5", "negativeTotal": "-1850",
    "reconciled": true,
    "lineSummary": {"count": 19, "positiveTotal": "1204.5", "negativeTotal": "-1850", "net": "-645.5"},
    "bridge": {"bookBalance": "-1892.1", "onLaterStatement": {"count": 1, "sum": "-42.1"},
               "datedAfterEnd": {"count": 0, "sum": "0"}, "onNoStatement": {"count": 0, "sum": "0"},
               "unexplained": "0"}}]}
```

| Field | What it is |
|---|---|
| `id`, `ledgerId`, `accountId`, `commodity`, `startsOn`, `endsOn` | The statement, the ledger and the account it is of, its commodity's code, and its period. |
| `openingBalance`, `closingBalance`, `positiveTotal`, `negativeTotal` | The figures it gives, each one that it has. |
| `reconciled` | Whether it is reconciled. |
| `discrepancyLineId`, `note` | The line marked as its discrepancy, and its note, each if it has one. |
| `lineSummary` | Of the lines on it: `count`, `positiveTotal`, `negativeTotal` and `net`. The totals have the names of the statement's own, so the two are compared key by key. |
| `bridge` | For a reconciled statement that gives a closing balance, what stands between that balance and the books' balance on its last day (below). Another statement has no such field. |

The **bridge** accounts for the difference between a statement's closing balance and the books' balance of its account on its last day. The two rightly differ wherever something is dated on one side of that day and listed by the institution on the other:

| Field | What it is |
|---|---|
| `bookBalance` | The balance of the statement's account and its sub-accounts, in its commodity, through `endsOn`. |
| `onLaterStatement` | The lines dated through that day that are on a statement ending later: their `count` and `sum`. |
| `datedAfterEnd` | The lines dated after that day that are on this statement or an earlier one, as a bank on another calendar gives. |
| `onNoStatement` | The lines on no statement, dated from the start of the account's earliest reconciled statement through that day. |
| `unexplained` | What is left: `bookBalance` less `closingBalance`, less `onLaterStatement`, plus `datedAfterEnd`, less `onNoStatement`. |

`unexplained` is zero when prior history reaches the first statement's opening balance and each subsequent statement opens where the previous one closed. Non-zero `unexplained` is reported by [`GET /helpers/problems`](problems.md) as `unexplained-statement-bridge` and counted in `problemCounts`. Nothing stored depends on the bridge. The guide's recipe for reconciling statements covers asserting from the bridge and handling non-zero `unexplained`.

Besides `?commit=<id>`, it takes three parameters that narrow the list, and they can be combined:

| Parameter | The statements it keeps |
|---|---|
| `?statementId=<id>` | That statement. |
| `?accountId=<id>` | Those on that account. |
| `?ledgerId=<id>` | Those of that ledger's accounts. |

An id that names no ledger or no account is answered 404, and so is an account that isn't in the ledger named with it, so that an empty list always means there are no such statements. A `statementId` that names no statement is answered 404 too, and so is one whose statement isn't on the account or in the ledger named with it. Results are ordered by `accountId`, `commodity`, then `endsOn`.

It is made of three queries, sent in one `POST /query`. In the first two, `?1` is the `statementId`, `?2` the `accountId` and `?3` the `ledgerId`, each null when it isn't given. The first gives each statement with what the lines on it come to:

```sql
SELECT s.id, a.ledger_id, s.account_id, c.code AS commodity, s.starts_on, s.ends_on,
       s.opening_balance, s.closing_balance, s.positive_total, s.negative_total,
       s.is_reconciled AS reconciled, s.discrepancy_line_id, s.note,
       count(l.id) AS line_count,
       coalesce(sum(CASE WHEN l.amount > 0 THEN l.amount END), 0) AS line_positive_total,
       coalesce(sum(CASE WHEN l.amount < 0 THEN l.amount END), 0) AS line_negative_total,
       coalesce(sum(l.amount), 0) AS line_net
FROM statement s
JOIN account a ON a.id = s.account_id
JOIN commodity c ON c.id = s.commodity_id
LEFT JOIN line l ON l.statement_id = s.id
WHERE (?1 IS NULL OR s.id = ?1) AND (?2 IS NULL OR s.account_id = ?2) AND (?3 IS NULL OR a.ledger_id = ?3)
GROUP BY s.id
ORDER BY s.account_id, c.code, s.ends_on, s.id
```

The second gives the bridge of each of those statements that is reconciled and gives a closing balance. Its `parts` sums, for each statement, the lines of its account and of the accounts beneath it, in its commodity, by which side of its last day each is dated on and which statement it is on; `bridge` takes them from the difference, as `unexplained`; and the last `SELECT` keeps the columns the bridge has. The third query of [`GET /helpers/problems`](problems.md) is the same `WITH`, narrowed by `accountId` and `ledgerId`, with a `SELECT` of its own, so that the two helpers agree on `unexplained`:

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
SELECT statement_id, book_balance, on_later_statement_count, on_later_statement_sum,
       dated_after_end_count, dated_after_end_sum, on_no_statement_count, on_no_statement_sum, unexplained
FROM bridge
ORDER BY statement_id
```

The third asks whether the ledger and the account named are there, as the fourth query of [`GET /helpers/problems`](problems.md) does, and their 404s are answered from it. A `statementId` for which the first query answers no row is the other 404.

A row of the first becomes a statement: each column's key is the column's name in camelCase, `reconciled` is true for 1 and false for 0, a column that is null is left out, and the four columns that begin `line_` are its `lineSummary`, as `count`, `positiveTotal`, `negativeTotal` and `net`. Its `bridge` is the row of the second with its id as `statement_id`, if there is one: `book_balance` and `unexplained` under their names in camelCase, and each pair of `_count` and `_sum` columns as one object with `count` and `sum`.

Attached documents (`table_id = 14`), member lines (`line.statement_id`), dependent assertions (`balance_assertion.basis_statement_id`), and metadata are queried directly via `POST /query`; document bytes are read with `GET /documents/<id>/content`.
