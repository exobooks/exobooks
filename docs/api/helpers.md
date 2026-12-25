# The exobooks helpers

A **helper** is a call of the API that you could do without: it is made of one or more calls of the core API, which the [core's documentation](core.md) describes, and of nothing else. A helper is a convenience and never the only way: it reads and writes the books through the core as you would, and each has a page of its own, listed below, which gives what it is made of, so you can call it, or send its queries and core mutations yourself with [`POST /query`](core.md#sql-post-query) and [`POST /commit`](core.md#writing-post-commit), changed to suit your work. The API documentation, which this document is under, says what the books are and how any call is made, and the guide says how to keep books well with either.

## Calling a helper

### Read helpers

A helper that reads is `GET /helpers/<name>`, under the realm's own address as the core's paths are. One that lists is named for what it lists, in the plural: `GET /helpers/problems`. An export is `export/<format>`: `GET /helpers/export/beancount`. Everything a read helper takes is a query parameter, in camelCase, and no id is in the path: `GET /helpers/problems?accountId=21`.

Every helper that reads takes `?commit=<id>`, which reads the books as they were at that commit, and without it reads the latest. What it answers is of the books at one commit: it sends its queries in one `POST /query`, as `queries`. Its answer is a JSON object with `commit`, the id of the commit it read, and `untrueBalanceAssertions`, as `{"count": 2}`, while any balance assertion in the books it read is untrue, as a read of the core has ([Balance assertions](core.md#balance-assertions), in the core's documentation). `GET /helpers/export/beancount` is the one that answers otherwise: its answer is a file, which names the commit it read in a header and in a comment at its top, and it carries no `untrueBalanceAssertions`.

`problemCounts` is helper-only and counts problems by type; [`GET /helpers/problems`](helpers/problems.md) defines each type and which helpers report `problemCounts`.

A name that is no helper's is answered 404, with the read helpers' names:

```json
{"error": {"message": "No such helper", "data": {"helper": "ledger", "helpers": ["accounts", "export/beancount", "facets", "ledgers", "problems", "standings", "statements"]}}}
```

Requesting a write helper with `GET /helpers/<name>` is answered 400, pointing to `POST /commit`.

A query parameter the helper doesn't take is answered 400, with `parameter` and the `parameters` it takes in the error's `data`, and so is one that takes a row's id and is given something that isn't a whole number, with `parameter` and `value`. What the core refuses of a helper's request, the helper answers as the core did: a `commit` that isn't a commit's id is answered 400 and one that names no commit of the realm 404, and when too many queries are running on the realm the answer is 429. If a helper's query hits `POST /query`'s row, byte, value-size, or deadline limits, the helper never returns partial results: it refuses 400 with a `contextForAgents` note advising you to narrow its parameters or send its documented SQL directly to `POST /query`.

### Write helpers

A helper that writes is a mutation `type` in [`POST /commit`](core.md#writing-post-commit), named in kebab-case as core mutation types are: `{"type": "merge-transactions", ...}`. It shares a commit with other mutations, is atomic with them, supports `dryRun`, `expectedHead`, `overrideWarnings` and `queriesAfter`, and undoes as one commit.

Before the core commit runs, the helper reads the books as they are at the latest commit with one `POST /query`, expands into core mutations, and submits the expanded commit to core pinned to that commit's head. Because it reads the books before the commit starts, a write helper takes existing row ids (no tempids), and all write helpers in a commit must come before any core mutations. Errors and `skipped` report your original mutation positions, and the 200 answer has the same shape as any other `POST /commit`.

## The helpers

Each helper's page says what it takes and what it does, and gives the queries and core mutations it is made of. Read the page of a helper before you first call it; the others you can leave unread.

- [ledgers](helpers/ledgers.md): `GET /helpers/ledgers`, the realm's ledgers, each with its id, its name and a count of its problems.
- [accounts](helpers/accounts.md): `GET /helpers/accounts?ledgerId=<id>`, a ledger's accounts as a tree, each with its id, its fully qualified name and its totals by commodity, as of a day with `?asOf`.
- [facets](helpers/facets.md): `GET /helpers/facets`, the realm's facets as a tree, each with its id, its fully qualified name, its root and its effective cardinality.
- [problems](helpers/problems.md): `GET /helpers/problems`, the books' problems, which are what in them wants looking into: the balance assertions that aren't true, the stranded lines and the statements whose bridge leaves something unexplained, narrowed with `?type`, `?ledgerId` and `?accountId`.
- [standings](helpers/standings.md): `GET /helpers/standings`, where each account stands: whether its balance assertions are true, and the days it is asserted and reconciled through, narrowed with `?ledgerId` and `?accountId`.
- [statements](helpers/statements.md): `GET /helpers/statements`, the statements, each with what its lines come to and its bridge to the books' balance, narrowed with `?statementId`, `?accountId` and `?ledgerId`.
- [import-feed-lines](helpers/import-feed-lines.md): mutation `import-feed-lines` in `POST /commit`, imports feed lines (by `feedId` or `feedLineIds`) into two-line transactions against an offset account and links them, applying the four-step dating rule with an explicit IANA `timeZone`.
- [merge-transactions](helpers/merge-transactions.md): mutation `merge-transactions` in `POST /commit`, combines one or more transactions into another, moving their lines, metadata, attachments and facets and deleting the merged transactions.
- [export/beancount](helpers/export/beancount.md): `GET /helpers/export/beancount?ledgerId=<id>`, one ledger as a Beancount file, for git, for searching and for Fava.
