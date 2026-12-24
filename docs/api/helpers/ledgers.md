# `GET /helpers/ledgers`

The realm's ledgers, in the order of their ids, each with its `id` and `name`, and with a `problemCounts` of its own while it has any problem, which says which ledgers the realm's problems are in. It takes `?commit=<id>` and nothing else.

```json
{"commit": "9b1a...", "untrueBalanceAssertions": {"count": 1},
 "problemCounts": {"untrueBalanceAssertions": 1, "strandedLines": 1},
 "ledgers": [{"id": 1, "name": "Marlow Studio LLC", "problemCounts": {"untrueBalanceAssertions": 1, "strandedLines": 1}},
             {"id": 2, "name": "Home"}]}
```

A `problemCounts` is this helper's count of problems, which [`GET /helpers/problems`](problems.md) defines and lists: an object with a count for each type of problem there is any of, `untrueBalanceAssertions`, `strandedLines` and `unexplainedStatementBridges`. The one beside `commit` counts the problems of all the ledgers, and is left out when there are none. A ledger's counts its own, and a ledger with no problem has no such field.

`untrueBalanceAssertions.count` is the core's realm-wide count and always matches top-level `problemCounts.untrueBalanceAssertions` (see [`GET /helpers/problems`](problems.md)).

It is made of four queries, sent in one `POST /query`. The first lists the ledgers:

```sql
SELECT id, name FROM ledger ORDER BY id
```

The other three return grouped counts per ledger from SQLite using the CTEs of [`GET /helpers/problems`](problems.md)'s first three queries with narrowing parameters null (`SELECT ledger_id, count(*) AS count ... GROUP BY ledger_id`, with `WHERE unexplained <> 0` for statement bridges).
