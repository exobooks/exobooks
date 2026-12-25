# `GET /helpers/accounts`

The accounts of one ledger as a tree, each with its totals: where a session learns the accounts' ids and names, and where a balance is read. The accounts are in tree order: each root in the order of its id, which is the order a ledger makes its roots in, then the accounts beneath it by name, a parent before its children. Three of a ledger's accounts, of the many its answer has:

```json
{"commit": "9b1a...", "ledgerId": 1,
 "accounts": [
   {"id": 2, "fqn": "Liabilities", "parentId": null, "placeholder": true, "totals": {"USD": "-2890.15"}},
   {"id": 21, "fqn": "Liabilities:Visa", "parentId": 2, "placeholder": false, "openedOn": "2024-03-01",
    "description": "The company card, ending 4417", "totals": {"USD": "-2890.15"}},
   {"id": 3, "fqn": "Equity", "parentId": null, "placeholder": true, "totals": {}}]}
```

| Field | What it is |
|---|---|
| `id`, `fqn` | The account's id, and its fully qualified name: the names from its root down, joined with colons. |
| `parentId` | The id of the account it is under, which is null for a root. |
| `placeholder` | Whether it is a placeholder, which holds sub-accounts but no lines. |
| `openedOn`, `closedOn`, `description` | Each one that the account has. |
| `totals` | By commodity, the sum of the lines of the account and of every account beneath it. A commodity they have no line in isn't there, so an account with no lines has `{}`. |

It takes `?ledgerId=<id>`, which it needs: without it the request is answered 400. A `ledgerId` that names no ledger is answered 404. `?asOf=YYYY-MM-DD` counts in `totals` only the lines dated on or before that day, and a value that isn't a day is answered 400. `asOf` and `commit` ask different things: `commit` says which commit of the books to read, and `asOf` which of that commit's lines to count, by their dates. The accounts listed are the commit's, whatever `asOf` is. The guide's recipe for tax filings, audits, and period closes uses this helper with `asOf` at a checkpoint's commit and at the latest to build an opening-balance bridge.

It is made of two queries, sent in one `POST /query`. The first lists the accounts of ledger `?1` in tree order, each with its fully qualified name. Its `place` is an account's place among those with its parent, the roots by id and the others by name, and its `sort_key` the places from the root down, each at a fixed width, so that an account's children come before the sibling after it whatever their names are: `Visa`'s sub-accounts before `Visa-Old`.

```sql
WITH RECURSIVE placed AS (
  SELECT id, parent_id, name,
         row_number() OVER (PARTITION BY parent_id
                            ORDER BY CASE WHEN parent_id IS NULL THEN id END, name) AS place
  FROM account WHERE ledger_id = ?1),
tree(id, fqn, sort_key) AS (
  SELECT id, name, printf('%08d', place) FROM placed WHERE parent_id IS NULL
  UNION ALL
  SELECT p.id, t.fqn || ':' || p.name, t.sort_key || printf('%08d', p.place)
  FROM tree t JOIN placed p ON p.parent_id = t.id)
SELECT a.id, t.fqn, a.parent_id, a.is_placeholder AS placeholder, a.opened_on, a.closed_on, a.description
FROM tree t JOIN account a ON a.id = t.id
ORDER BY t.sort_key
```

The second gives each account's total in each commodity, over its own lines and those of every account beneath it, in ledger `?1`, counting the lines dated on or before the day `?2`, or every line when `?2` is null, as it is without `asOf`:

```sql
WITH RECURSIVE sub(ancestor, descendant) AS (
  SELECT id, id FROM account WHERE ledger_id = ?1
  UNION ALL
  SELECT s.ancestor, a.id FROM sub s JOIN account a ON a.parent_id = s.descendant)
SELECT s.ancestor AS account_id, c.code AS commodity, sum(l.amount) AS total
FROM sub s
JOIN line l ON l.account_id = s.descendant
JOIN commodity c ON c.id = l.commodity_id
WHERE ?2 IS NULL OR l.date <= ?2
GROUP BY s.ancestor, c.code
```

A row of the first becomes an account: each column's key is the column's name in camelCase, `placeholder` is true for 1 and false for 0, and a column that is null is left out, except `parent_id`. Its `totals` are the rows of the second that name it as their `account_id`, each `total` under its `commodity`. Every ledger has its roots, so a `ledgerId` for which the first query answers no row names no ledger, and that is the 404.
