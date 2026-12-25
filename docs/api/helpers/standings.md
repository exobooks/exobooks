# `GET /helpers/standings`

An account's **standing** is what the books' own claims say of its balance in one commodity: whether its balance assertions are true, and the days it is asserted and reconciled through ("Balance assertions" and "Statements", in the core's documentation, say what each is). This helper lists the standing of each account that has a balance assertion or a reconciled statement of its own, in each commodity it has one in, by account id and then by commodity.

```json
{"commit": "9b1a...",
 "standings": [
   {"accountId": 21, "ledgerId": 1, "commodity": "USD", "assertions": "all-true",
    "assertedThroughDate": "2025-11-30", "latestBalanceAssertionId": 7, "reconciledThroughDate": "2025-12-31"}]}
```

`assertions` is always there:

| `assertions` | When |
|---|---|
| `all-true` | Every assertion on the account in that commodity is true. |
| `some-untrue` | At least one is untrue. |
| `none` | The account has a reconciled statement and no assertion, so nothing guards its balance. |

An account with an assertion has `assertedThroughDate` and `latestBalanceAssertionId` (the latest assertion's day and id, which is not always the untrue one). One with a reconciled statement has `reconciledThroughDate`, the `endsOn` of the latest. `problemCounts` (omitted when empty) counts the account's problems in that commodity: untrue assertions, stranded lines in the account or its sub-accounts (naming it as `statementAccountId`), and unexplained statement bridges. See [`GET /helpers/problems`](problems.md).

A standing reports balance-assertion agreement and dates only (not evidence quality such as attached documents or discrepancies). An account with neither an assertion nor a reconciled statement has no standing and isn't listed, and an assertion or a statement on a parent gives no standing to the accounts beneath it.

Besides `?commit=<id>`, it takes `?ledgerId=<id>`, which keeps the standings of that ledger's accounts, and `?accountId=<id>`, which keeps those of that account itself, and not of the accounts beneath it. With both, the account is one of that ledger. An id that names no ledger or no account is answered 404, and so is an account that isn't in the ledger named with it, so that an empty list always means that no such account has a standing. A standing is of the books at the commit read: it takes no `asOf`, and an account's totals are another helper's, `GET /helpers/accounts`, because a day limits which lines a total counts and has no meaning for a standing.

It is made of six queries, sent in one `POST /query`, each narrowed in SQL by `ledgerId` and `accountId`. The first gives the latest balance assertion of each account in each commodity, with `?1` as `ledgerId` and `?2` as `accountId`:

```sql
SELECT b.account_id, a.ledger_id, c.code AS commodity, b.id AS latest_balance_assertion_id,
       b.through_date AS asserted_through_date
FROM balance_assertion b
JOIN account a ON a.id = b.account_id
JOIN commodity c ON c.id = b.commodity_id
WHERE (?1 IS NULL OR a.ledger_id = ?1) AND (?2 IS NULL OR b.account_id = ?2)
  AND b.through_date = (SELECT max(through_date) FROM balance_assertion
                        WHERE account_id = b.account_id AND commodity_id = b.commodity_id)
```

The second gives the last day of each account's latest reconciled statement in each commodity, with `?1` as `ledgerId` and `?2` as `accountId`:

```sql
SELECT s.account_id, a.ledger_id, c.code AS commodity, max(s.ends_on) AS reconciled_through_date
FROM statement s
JOIN account a ON a.id = s.account_id
JOIN commodity c ON c.id = s.commodity_id
WHERE s.is_reconciled = 1 AND (?1 IS NULL OR a.ledger_id = ?1) AND (?2 IS NULL OR s.account_id = ?2)
GROUP BY s.account_id, s.commodity_id
```

The third, fourth and fifth return grouped counts per `(account_id, commodity)` from SQLite using the CTEs of [`GET /helpers/problems`](problems.md)'s first three queries, narrowed by `ledgerId` and `accountId` in SQL (`GROUP BY account_id, commodity` for untrue assertions and `WHERE unexplained <> 0` bridges; `GROUP BY statement_account_id, commodity` for stranded lines, binding `?2` to `accountId` on the statement account). The sixth asks whether the ledger and the account named are there, as [`GET /helpers/problems`](problems.md)'s existence check does, and the 404s are answered from it.
