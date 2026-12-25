# `GET /helpers/export/beancount`

One ledger as a Beancount file, to diff in git, to search, or to open in Fava and the other tools that read Beancount. It takes `?ledgerId=<id>`, which it needs: without it the request is answered 400, and a `ledgerId` that names no ledger is answered 404.

Its answer is the file and not JSON: `text/plain; charset=utf-8`, as an attachment named `exobooks-ledger-<ledgerId>-<commit>.beancount`. The id of the commit it read is in the `X-Exobooks-Commit` header and in a comment at the file's top; the answer carries no `untrueBalanceAssertions`. The start of one, and a transaction of it:

```beancount
;; -*- mode: beancount; coding: utf-8; -*-
;; commit: 9b1a...

option "title" "Marlow Studio LLC"
option "operating_currency" "USD"

1900-01-01 commodity USD
  name: "US dollar"

2024-03-01 open Liabilities:Visa
  description: "The company card, ending 4417"
1900-01-01 open Expenses:Repairs

2025-11-03 * "Acme Roofers" "Gutter repair"
  Liabilities:Visa -420 USD
  Expenses:Repairs 420 USD
```

Each commodity the ledger's lines use is declared with a `commodity` directive and as an `operating_currency`. Each account but the roots is opened on its `openedOn`, or on `1900-01-01` when it has none, or on the day of its earliest line when that is earlier, and an account with a `closedOn` is closed. The transactions are in the order of their dates, and one whose lines have more than one date is an entry for each date when each balances alone, and otherwise one entry on its earliest date, with the other lines' dates as their `date`. The counterparty that a transaction's lines share is its payee, its memo its narration, and a line's conversion is its total price (`@@`). Facets on transactions and lines are exported in two places: each exported entry carries `#tags` for the sorted distinct union of `/`-separated sanitized paths from the transaction's own facets and the facets of the lines belonging to that specific entry (so multi-date and multi-ledger splits never leak line facets across entries), and each posting carries exact line-level facet metadata keyed per root as `facet-<root-slug>: "<subpath>"` (comma-separated sorted subpaths when a multivalued root has multiple values on one line, or the root name for a standalone root facet). Because Beancount `#tags` allow only `[A-Za-z0-9-_/.]+`, tag sanitization is lossy — disallowed characters collapse to `-` and leading/trailing `-` are stripped, so distinct facet paths such as `A B` and `A-B` produce the same `#A-B` tag — while posting metadata preserves exact line subpaths (and user metadata keys starting with `facet-` are prefixed `m_` so they never collide). When a multivalued root has multiple values on one line, they are joined with `", "` in posting metadata, which is ambiguous if a facet name itself contains a comma; for a completely lossless backup, use `GET /export`. Metadata on accounts, commodities, transactions and lines is exported where its value is a string, a number or a boolean (which is 1 or 0), under its key made to fit Beancount's syntax (`qbo.id` is `qbo_id`), and a value that is a JSON object or array is left out. Beancount has five roots and no `Unknown`, so an account under `Unknown` is exported under `Equity:Unknown`: `Unknown:Uncategorized` is `Equity:Unknown:Uncategorized`. A name that Beancount wouldn't take, of an account, a commodity or a facet, is changed to one it would.

The file is the same for a commit every time, and passes `bean-check`. It is not a backup: it has one ledger, and none of its feeds, documents, attachments, links, checkpoints, statements or balance assertions, nor the commit history. `GET /export`, in the core's documentation, gives the whole realm.

It is made of seven queries, sent in one `POST /query`. The queries give the rows, and the rest is formatting, which no query does: to make another file from the same books, send them and write the file your way. The first gives the name of ledger `?1`, and a `ledgerId` for which it answers no row is the 404:

```sql
SELECT name FROM ledger WHERE id = ?1
```

The second is the first query of `GET /helpers/accounts`, which that helper's page gives: the ledger's accounts in tree order, with their fully qualified names. The third gives the realm's commodities:

```sql
SELECT id, code, description FROM commodity
```

The fourth gives the lines of ledger `?1`, a transaction's together, each with its transaction's memo, its counterparty's name and its conversion, where it has them. A transaction with lines in another ledger too is exported with the lines it has in this one:

```sql
SELECT l.id, l.transaction_id, t.memo AS transaction_memo, l.account_id, l.amount, l.commodity_id, l.date,
       cp.name AS counterparty, l.memo, lc.amount AS conversion_amount, lc.commodity_id AS conversion_commodity_id
FROM line l
JOIN account a ON a.id = l.account_id
JOIN transaction t ON t.id = l.transaction_id
LEFT JOIN counterparty cp ON cp.id = l.counterparty_id
LEFT JOIN line_conversion lc ON lc.line_id = l.id
WHERE a.ledger_id = ?1
ORDER BY l.transaction_id, l.id
```

The fifth gives the realm's metadata keys, all of them, so that a key has the same name in every ledger's file:

```sql
SELECT id, name FROM metadata_key
```

The sixth gives the metadata that isn't a JSON object or array, on the accounts of ledger `?1` (table 2), on the transactions with a line in it (table 3), on its lines (table 4), and on the realm's commodities (table 7):

```sql
SELECT m.table_id, m.row_id, m.key_id, m.value
FROM metadata m
WHERE typeof(m.value) != 'blob'
  AND (m.table_id = 7
       OR (m.table_id = 2 AND m.row_id IN (SELECT id FROM account WHERE ledger_id = ?1))
       OR (m.table_id = 3 AND m.row_id IN (SELECT l.transaction_id FROM line l JOIN account a ON a.id = l.account_id
                                           WHERE a.ledger_id = ?1))
       OR (m.table_id = 4 AND m.row_id IN (SELECT l.id FROM line l JOIN account a ON a.id = l.account_id
                                           WHERE a.ledger_id = ?1)))
```

The seventh gives the facets on the transactions with a line in ledger `?1` (table 3) and on the lines of ledger `?1` (table 4), each with its root id and name, its colon-separated subpath beneath the root (null for a root facet itself), and its `/`-separated path for `#tags`:

```sql
WITH RECURSIVE tree(id, root_id, root_name, subpath, tag_path) AS (
  SELECT id, id, name, NULL, name FROM facet WHERE parent_id IS NULL
  UNION ALL
  SELECT f.id, t.root_id, t.root_name,
         CASE WHEN t.subpath IS NULL THEN f.name ELSE t.subpath || ':' || f.name END,
         t.tag_path || '/' || f.name
  FROM tree t JOIN facet f ON f.parent_id = t.id)
SELECT rf.table_id, rf.row_id, t.root_id, t.root_name, t.subpath, t.tag_path
FROM row_facet rf
JOIN tree t ON t.id = rf.facet_id
WHERE (rf.table_id = 3 AND rf.row_id IN (SELECT l.transaction_id FROM line l JOIN account a ON a.id = l.account_id
                                         WHERE a.ledger_id = ?1))
   OR (rf.table_id = 4 AND rf.row_id IN (SELECT l.id FROM line l JOIN account a ON a.id = l.account_id
                                         WHERE a.ledger_id = ?1))
```

Because it reads the ledger in one `POST /query`, a ledger whose rows don't fit one query's answer can't be exported this way: a result holds at most 1,000,000 rows and an answer 64 MiB of values, over all seven results, and past either the request is refused 400, with a `contextForAgents` note. `GET /export` has no such limit.
