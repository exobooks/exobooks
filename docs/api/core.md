# The exobooks core API

The **core** is the calls of the API that you couldn't do without: `POST /commit`, which makes every change to the books, and the calls that read them. The API documentation, which this document is under, says what the books are ("The books") and how any call is made and answered ("Calling the realm's API"), and the [helpers](helpers.md) are the calls made from these.

## Writing: `POST /commit`

```json
{"exobooksVersion": "0.69.0", "mutations": [...], "message": "Categorized October's card charges, as approved", "dryRun": false, "expectedHead": "<id>", "overrideWarnings": [...], "queriesAfter": [...]}
```

`exobooksVersion` is required: the version of exobooks the request was written against, the one this document describes. If a later version has broken what that version did, the request is answered 409 and changes nothing: read what has changed, at the address in the error's `data` as `changes`, and send the request again with `serverVersion`, also in `data`, as its `exobooksVersion`.

The mutations are applied in order as one commit, or not at all. Write helpers — optional mutation types built on core mutations, such as `merge-transactions` — are listed in the [helpers' documentation](helpers.md) and share a commit with core mutations. `message` (optional, except required and non-blank when `overrideWarnings` is non-empty) says what the commit is for and on whose authority; it is kept with the commit. `dryRun: true` checks everything and commits nothing; what it answers is below. `queriesAfter` (optional) ends the commit with queries, answered as `queryResults` from the books as the commit leaves them (below, under "Ending a commit with queries").

The answer:

```json
{"commit": "413917e9-7ec9-404a-8f07-d3ea80447a0d", "depth": 12, "ids": {"books": 1}, "skipped": []}
```

`commit` is the new commit's id and `depth` its number in the history. `ids` maps each tempid (below) to the id it named. `skipped` lists the positions of mutations that `ifAbsent` (below) found already applied; if nothing changed at all, no commit is made, `commit` is the latest one, and the answer has `"unchanged": true`.

A dry run makes no commit, so its answer has `"commit": null`, `"dryRun": true` and no `depth`, with the `ids` and `skipped` the commit would have had. It has no `unchanged` either, even when the commit would have changed nothing.

The answer also says what the write did to the balance assertions that aren't true (below, under "Balance assertions"), in one field, `untrueBalanceAssertions`: an object with `count`, how many the books have after the write, and with `added` and `cleared`, each a list of untrue assertions, one as that section gives it, and each left out when empty. So a write that leaves one untrue assertion more answers `{"count": 3, "added": [...]}`, and one that puts the last of them right `{"count": 0, "cleared": [...]}`. The field is left out when the books have none after the write and it added and cleared none. A dry run's is the one the commit would have had.

`expectedHead` (optional) makes a write apply only to the books as you read them. It is the id of the commit your reads answered with, as `commit`; when the request depends on several reads, make them all at one commit, by giving the first one's `commit` to the others (`?commit=<id>`, or `commit` in `POST /query`). If that is no longer the realm's latest commit, because someone else has committed since, nothing is committed and the request is answered **409**, with `expectedHead` and `head`, the latest commit, in the error's `data`:

```json
{"error": {"message": "expectedHead is not the realm's latest commit; nothing was committed",
           "data": {"expectedHead": "0c9f4a52-6f0e-4a8e-9d55-0f1f7ad1a0c3", "head": "413917e9-7ec9-404a-8f07-d3ea80447a0d"}}}
```

Without it, a write applies to whatever the rows it names hold by the time it arrives. Any commit moves the head, one that touched nothing you read included, so when refused, see what has changed (`GET /commits` lists the commits since yours, and `GET /commits/<id>` says what each changed), read again what the request depends on, and send it with the commit you then read. It is checked before anything else about the books, so a request that would change nothing is refused too, and on a dry run as on a commit: a dry run and the commit after it, sent with the same `expectedHead`, are applied to the same books.

When a write (`POST /commit` or `POST /commits/<id>/undo`, including `dryRun: true`) triggers a warning that is not covered by `overrideWarnings`, nothing is committed and the request is answered **409**, with `warnings` in the error's `data` (and each warning's `message` echoed in `contextForAgents`):

```json
{"error": {"message": "The commit triggered warnings that were not overridden; nothing was committed",
           "data": {"warnings": [
             {"type": "checkpoint-changed",
              "override": {"type": "checkpoint-changed", "checkpointId": 1},
              "message": "Would change figures on or before 2025-12-31 in ledger 1, which is covered by checkpoint \"2025 Form 1065\" (id 1).",
              "data": {"checkpointId": 1, "ledgerId": 1, "name": "2025 Form 1065", "throughDate": "2025-12-31", "commit": "413917e9-7ec9-404a-8f07-d3ea80447a0d"}}
           ]}}}
```

Each warning has `type`, a stable name for the kind of warning; `override`, a structured object to pass in `overrideWarnings` to confirm proceeding; `message`, a sentence saying what would happen; and `data`, an object of the values it concerns. The types are `checkpoint-changed` (below, under "Checkpoints"), `statement-changed` (below, under "Statements"), and `balance-assertion-untrue` and `balance-assertion-changed` (below, under "Balance assertions"); a write that triggers several is answered with every one of them whose `override` the request didn't carry. So a resend that overrides some of them is answered with the rest: keep the overrides already given and add the new ones. To proceed, resend the request with each warning's `override` object in `overrideWarnings` and a non-blank `message` explaining why. Callers running planned multi-commit backfills may also supply `overrideWarnings` (with a non-blank `message`) proactively; an unused valid override is accepted without error, while an unknown warning type or malformed override is answered 400. When all triggered warnings are overridden, the write succeeds 200 (with no `warnings` field) and records only the warnings that actually triggered as `overriddenWarnings` on the commit.

A write's 409s are told apart by what the error's `data` holds: `serverVersion`, when the server can't serve the request's `exobooksVersion`; `head`, when `expectedHead` isn't the latest commit; `warnings`; and, from an undo, `conflicts` (below, under "Undoing a commit").

A request that can't be applied changes nothing and is answered 400, with `mutation` in the error's `data`, the position of the one at fault counting from 0, and `line`, when it is one of a transaction's lines, counting from 0:

```json
{"error": {"message": "The lines don't balance", "data": {"mutation": 1, "ledgerId": 1, "commodity": "USD", "date": "2026-03-01", "sum": "0.01"}}}
```

A rule that takes several mutations to keep is tested at the end of the commit, on the books as the commit leaves them, so a commit may break it on the way to keeping it. `update-line` leaves its transaction's balance to the end this way (below, under "The mutations"), and the rules of statements are tested there too (below, under "Statements"). A commit that ends with such a rule broken changes nothing and is answered 400 too, with no `mutation`, since no one mutation is at fault, and with `broken` in the error's `data`: up to 100 of the things that break a rule, each with `reason`, the rule's name, and the row and values it concerns. It is answered so even when it also triggers a warning.

```json
{"error": {"message": "The commit would leave the books breaking their rules", "data": {"broken": [
  {"reason": "transaction-out-of-balance", "transactionId": 12, "ledgerId": 1, "commodity": "USD", "date": "2026-03-01", "sum": "100"},
  {"reason": "transaction-out-of-balance", "transactionId": 12, "ledgerId": 1, "commodity": "USD", "date": "2026-03-02", "sum": "-100"}
]}}}
```

### Ending a commit with queries

A commit and the queries it ends with are atomic: either the commit is made and every one of the queries is answered, or nothing is committed. The queries read the books as the commit leaves them.

Send `queriesAfter` with the mutations: an array of queries, each with its `sql` and, if it has placeholders, its `params`, as `POST /query` takes them in `queries` (below, under "SQL: `POST /query`"). The answer has `queryResults`, one for each query. The two names differ from `queries` and `results` there because a write's body and its answer hold more than queries: `queriesAfter` says that the queries run after the mutations, or after the inverse on an undo, and not before them, and `queryResults` says which part of a commit's answer it is.

They are for reading a figure that depends on a write in the same step as the write. The queries run in the commit's own transaction, after its last mutation, so no other write comes between the commit and what they read. And they are answered on a dry run too, from the books the commit would have left, which no other read can reach, since a dry run leaves no commit to read. So rehearse the write with `dryRun: true` and `queriesAfter`, read the figure, and then send the commit that uses it. Send the same `expectedHead` on both: if both are accepted, the figure was read from the books the commit was made on.

Here a card's October statement (id 31) is to be reconciled, and its balance through September 30 asserted against September's reconciled statement (id 30) once that is done. The rehearsal reconciles October's statement and runs the second query of [`helpers/statements.md`](helpers/statements.md) with `params: [30, null, null]` to read September's bridge across the card's full account subtree; once `on_no_statement_count` is `0` and `unexplained` is `"0"`, `book_balance` is the figure to assert:

```json
{"exobooksVersion": "0.69.0", "dryRun": true, "expectedHead": "0c9f4a52-6f0e-4a8e-9d55-0f1f7ad1a0c3",
 "mutations": [{"type": "update-statement", "statementId": 31, "reconciled": true, "addLines": [5502, 5510, 5514]}],
 "queriesAfter": [{"sql": "<second query from helpers/statements.md>",
                   "params": [30, null, null]}]}
```

```json
{"commit": null, "dryRun": true, "ids": {}, "skipped": [],
 "queryResults": [{"columns": ["statement_id", "book_balance", "on_later_statement_count", "on_later_statement_sum", "dated_after_end_count", "dated_after_end_sum", "on_no_statement_count", "on_no_statement_sum", "unexplained"],
                   "rows": [[30, "-242.1", 1, "-42.1", 0, "0", 0, "0", "0"]],
                   "rowCount": 1, "truncated": false}],
 "contextForAgents": ["A dry run: nothing was committed. The ids are those the commit would have made."]}
```

The commit then reconciles the statement and asserts the figure, on the books the figure was read from:

```json
{"exobooksVersion": "0.69.0", "expectedHead": "0c9f4a52-6f0e-4a8e-9d55-0f1f7ad1a0c3",
 "message": "Reconciled the Visa's October statement, and checked its balance through September",
 "mutations": [{"type": "update-statement", "statementId": 31, "reconciled": true, "addLines": [5502, 5510, 5514]},
               {"type": "create-balance-assertion", "ledgerId": 1, "accountId": 21, "commodity": "USD",
                "throughDate": "2026-09-30", "amount": "-242.10", "basisStatementId": 30}]}
```

`queryResults` has one entry for each query, in the order sent, as `POST /query` gives one in its `results`: `{"columns", "rows", "rowCount", "truncated"}`, with `rewritten` for an `EXPLAIN`. A note on a query is in `contextForAgents`, after the commit's own notes, and begins with the query it is about, as `queriesAfter[0]: `. An answer to a write without `queriesAfter` has no `queryResults`. A dry run's results are of the books the commit would have left. A commit that changes nothing, whose answer has `"unchanged": true`, answers them from the latest commit, which is the books as it leaves them.

The queries run last, once nothing else refuses the commit: `expectedHead`, a mutation that can't be applied, a rule tested at the commit's end, or a warning that isn't overridden. A commit refused for one of those runs none of them. If one of the queries can't be answered, the commit is refused: nothing is committed, and the request is answered 400 as `POST /query` answers a query it can't, with the query's position in `queriesAfter`, counting from 0, as `query` in the error's `data`, and in `contextForAgents`, after any hint, a note that nothing was committed:

```json
{"error": {"message": "no such column: nope (line 1, column 8)", "data": {"line": 1, "column": 8, "query": 1}},
 "contextForAgents": ["SELECT sql FROM sqlite_schema WHERE name = '<table>' shows a table's columns.",
                      "Nothing was committed: a commit is refused when one of its queriesAfter can't be answered."]}
```

A query can't be answered when it isn't one statement that begins `SELECT`, `WITH`, `VALUES` or `EXPLAIN`, when its `params` aren't values a query takes, when SQLite refuses it, when a result is an infinity, which JSON can't carry, or when it runs past the deadline. A `queriesAfter` that isn't a non-empty array of objects, or that has an object with a field other than `sql` and `params`, is answered 400 as the request's other fields are, before anything is applied.

The limits are those of `POST /query` (below, under "SQL: `POST /query`"), but for two. The queries a commit ends with have 10 seconds, all together, where a request to `POST /query` has 30: they run in the commit's transaction, and every other write to the realm waits for it. A query stopped there refuses the commit as any other does, with `"deadlineSeconds": 10` in the error's `data` and a note that says so; send a query that needs longer to `POST /query` once the commit is made, with the commit as its `commit`. And they aren't counted among the requests that run queries on a realm at once, so a write is never answered 429 for them.

### Naming rows, and tempids

A row is named by its numeric id. Inside the request that creates it, that id isn't known yet, so a mutation that creates a row may give it a temporary id, a **tempid**: `"id": "<any string>"`. Later mutations in the same request use the tempid where an id goes. A string is always a tempid and an integer always a real id: `"ledgerId": "books"` is the ledger this request creates, `"ledgerId": 1` the ledger whose id is 1. A tempid names one row of its request, and lasts only for that request; the answer's `ids` gives the real ids to use afterwards. A transaction's lines can have tempids too.

An account is named by `accountId`, or by `ledgerId` and `accountFQN` (its path, `"Expenses:Repairs"`); a `ledgerId` given with `accountId` must be the account's ledger, and a `ledgerId` given without `accountId` or `accountFQN` is refused. A parent account likewise by `parentId` or `parentFQN`. A facet is named by `facetId` or `facetFQN` (its path, `"Department:Engineering"`), and a parent facet by `parentId` (an integer id, a tempid, or explicit `null` for a root) or `parentFQN`. A commodity by its code. Other rows by `ledgerId`, `transactionId`, `lineId`, `counterpartyId`, `feedId`, `feedLineId`, `documentId`, `linkId`, `checkpointId`, `statementId` and `balanceAssertionId`.

### The mutations

A `?` marks an optional field.

| `type` | Fields |
|---|---|
| `create-commodity` | `code`, `description`?, `facetFQNs`?, `facetIds`? |
| `create-ledger` | `name`, `metadata`?, `facetFQNs`?, `facetIds`?; also makes the six root accounts |
| `update-ledger` | `ledgerId`, `name` |
| `create-account` | `ledgerId`, `parentFQN` or `parentId`, `name`, `openedOn`?, `closedOn`?, `placeholder`?, `description`?, `metadata`?, `facetFQNs`?, `facetIds`? |
| `update-account` | the account, and any of `name`, `parentFQN` or `parentId` (to move it), `placeholder`, `openedOn`, `closedOn`, `description` (null clears the last three) |
| `delete-account` | the account, which must have no lines, sub-accounts, feeds (move a feed with `update-feed`), statements or balance assertions; close an account that has lines instead |
| `create-counterparty` | `name`, `metadata`?, `facetFQNs`?, `facetIds`? |
| `update-counterparty` | `counterpartyId`, `name` |
| `delete-counterparty` | `counterpartyId`, which no line may name |
| `create-facet` | `parentId` (id, tempid, or explicit `null` for a root) or `parentFQN`, `name`, `placeholder`?, `multivalued`? (roots only), `description`?, `metadata`?, `facetFQNs`?, `facetIds`? |
| `update-facet` | `facetId` or `facetFQN`, and any of `name`, `parentId` (null promotes to root) or `parentFQN`, `placeholder`, `multivalued`, `description` (null clears), `metadata` (sets the keys it gives; a null value deletes one) |
| `delete-facet` | `facetId` or `facetFQN`, which must have no child facets and must not be assigned to any row |
| `assign-facet` | `facetId` or `facetFQN`, `table` (`ledger`, `account`, `transaction`, `line`, `counterparty`, `facet`, `commodity`, `feed`, `feed_line`, `document`, `link`, `checkpoint`, `statement` or `balance_assertion`), `rowId`; idempotent |
| `unassign-facet` | `facetId` or `facetFQN`, `table`, `rowId`; idempotent |
| `create-transaction` | `lines`, `memo`?, `metadata`?, `facetFQNs`?, `facetIds`? |
| `update-transaction` | `transactionId`, and `memo`, `lines`, or both |
| `update-line` | `lineId`, and any of `transactionId`, the account, `date`, `at`, `memo`, `counterpartyId` (null clears the last three), `metadata` (sets the keys it gives; a null value deletes one) |
| `delete-transaction` | `transactionId` |
| `create-metadata-key` | `name`, `description`?, `unique`? (neither, for a key exobooks defines) |
| `update-metadata-key` | `name` (not a key exobooks defines), and `description`, `unique`, or both |
| `set-metadata` | `table` (the row's table, as the schema names it: `ledger`, `account`, `transaction`, `line`, `counterparty`, `facet`, `commodity`, `feed`, `feed_line`, `document`, `link`, `checkpoint`, `statement` or `balance_assertion`), `rowId`, `key`, `value` (null deletes); idempotent |
| `create-feed` | `displayName`, the account?, `metadata`?, `facetFQNs`?, `facetIds`? |
| `update-feed` | `feedId`, and `displayName`, the account (`accountId` null clears it), or both |
| `delete-feed` | `feedId`; its feed lines are deleted with it, and none may be imported |
| `create-feed-line` | `feedId`, `postedOn`, `amount`, `commodity`, `postedAt`?, `transactedOn`?, `transactedAt`?, `memo`?, `record`?, `excluded`?, `note`?, `metadata`?, `facetFQNs`?, `facetIds`? |
| `update-feed-line` | `feedLineId`, and any of `postedOn`, `postedAt`, `transactedOn`, `transactedAt`, `amount`, `commodity`, `memo`, `record`, `excluded`, `note` (null clears `postedAt`, `transactedOn`, `transactedAt`, the memo, the record and the note), `metadata` (sets the keys it gives; a null value deletes one) |
| `delete-feed-line` | `feedLineId`, which must not be imported |
| `link-feed-line` | `lineId`, `feedLineId`: the line was imported from the feed line; idempotent |
| `unlink-feed-line` | `lineId`, `feedLineId`; idempotent |
| `create-document` | `name`, `mediaType`, `contentBase64` (up to 64 MiB decoded), `note`?, `metadata`?, `facetFQNs`?, `facetIds`? |
| `update-document` | `documentId`, and any of `name`, `mediaType`, `note` (null clears), `metadata` (sets the keys it gives; a null value deletes one) |
| `delete-document` | `documentId`; deletes its attachments and bytes |
| `attach-document` | `documentId`, `table` (`ledger`, `account`, `transaction`, `line`, `counterparty`, `facet`, `commodity`, `feed`, `feed_line`, `document`, `link`, `checkpoint`, `statement` or `balance_assertion`), `rowId`; idempotent |
| `detach-document` | `documentId`, `table`, `rowId`; idempotent |
| `create-link` | `lines`? (array of line ids), `note`?, `metadata`?, `facetFQNs`?, `facetIds`? |
| `update-link` | `linkId`, and any of `note` (null clears), `metadata` (sets the keys it gives; a null value deletes one) |
| `delete-link` | `linkId`; removes its memberships without deleting the lines |
| `link-lines` | `linkId`, `lines` (non-empty array of line ids); idempotent |
| `unlink-lines` | `linkId`, `lines` (non-empty array of line ids); idempotent |
| `create-checkpoint` | `name`, `commit`? (omit to name this commit), `ledgerId`?, `throughDate`?, `note`?, `metadata`?, `facetFQNs`?, `facetIds`? |
| `update-checkpoint` | `checkpointId`, and any of `name`, `commit`, `ledgerId`, `throughDate`, `note` (null clears the last three) |
| `delete-checkpoint` | `checkpointId` |
| `create-statement` | the account, `commodity`, `startsOn`, `endsOn`, `openingBalance`?, `closingBalance`?, `positiveTotal`?, `negativeTotal`?, `note`?, `metadata`?, `facetFQNs`?, `facetIds`?; and, to reconcile it at once, `reconciled`, `lines` (array of line ids), `discrepancyLineId`? |
| `update-statement` | `statementId`, and any of the account, `commodity`, `startsOn`, `endsOn`, `openingBalance`, `closingBalance`, `positiveTotal`, `negativeTotal`, `note` (null clears a figure or the note), `metadata` (sets the keys it gives; a null value deletes one), `reconciled`, `removeLines`, `addLines` (arrays of line ids), `discrepancyLineId` |
| `delete-statement` | `statementId`, of an unreconciled statement that no balance assertion names |
| `create-balance-assertion` | the account, `commodity`, `throughDate`, `amount`, `note` (optional with a basis), `basisStatementId`?, `metadata`?, `facetFQNs`?, `facetIds`? |
| `update-balance-assertion` | `balanceAssertionId`, `note`, `amount`?, `basisStatementId`? (null for none) |
| `delete-balance-assertion` | `balanceAssertionId` |

Any mutation that creates a row may also have `id`, a tempid, and every `create-*` mutation — and only `create-*` — takes `ifAbsent` (below, under "Metadata, and importing safely"). The association and metadata mutations (`attach-document`/`detach-document`, `link-feed-line`/`unlink-feed-line`, `link-lines`/`unlink-lines`, `assign-facet`/`unassign-facet`, and `set-metadata`) are inherently idempotent without `ifAbsent` and refuse it as an unknown field.

A line of `create-transaction` has the account, `amount`, `commodity` and `date`, and optionally `at`, `memo`, `counterpartyId`, `metadata`, `facetFQNs`, `facetIds` and `id`. A line isn't on a placeholder or dated outside its account's opening and closing dates.

`update-transaction`'s `lines` are all of the transaction's lines afterwards: an entry with `lineId` keeps that line (preserving its facets) and changes the fields it gives, one without is a new line (which may carry `facetFQNs`/`facetIds`), and a line of the transaction not listed is deleted (removing its facet assignments). So splitting a line into several is one `update-transaction`. `update-line` changes one line without its amount, which would unbalance the transaction. It can move a line's date, ledger or `transactionId` (an existing transaction id or a tempid, never null), which one line can't do and stay in balance, so transaction balance and non-empty transactions are tested at the end of the commit and not as the `update-line` is applied: to move a transaction to another day, move its lines together, with one `update-transaction` or with an `update-line` for each of them in one commit; to move a transaction's lines into another transaction, move them all with `update-line` and delete the emptied transaction with `delete-transaction` (or use the write helper [`merge-transactions`](helpers/merge-transactions.md)). A commit that leaves a transaction unbalanced is refused with `transaction-out-of-balance` as its `reason` and the `transactionId`, `ledgerId`, `commodity`, `date` and `sum` of each day left out of balance; one that leaves a transaction with no lines is refused with `transaction-without-lines` and its `transactionId`.

An example that sets up books and records a transaction from a bank's feed, which can be sent again without recording anything twice, since every create has `ifAbsent` and the transaction carries the bank's id under a unique key:

```json
{"exobooksVersion": "0.69.0", "mutations": [
  {"type": "create-commodity", "code": "USD", "description": "US dollar", "ifAbsent": true},
  {"type": "create-metadata-key", "name": "bank.id", "unique": true, "description": "The bank's id for a transaction", "ifAbsent": true},
  {"type": "create-ledger", "id": "books", "name": "Marlow Studio LLC", "ifAbsent": true},
  {"type": "create-account", "ledgerId": "books", "parentFQN": "Assets", "name": "Checking", "ifAbsent": true},
  {"type": "create-account", "ledgerId": "books", "parentFQN": "Expenses", "name": "Hosting", "ifAbsent": true},
  {"type": "create-counterparty", "id": "aws", "name": "Amazon Web Services", "ifAbsent": true},
  {"type": "create-transaction", "memo": "AMAZON WEB SERVICES aws.amazon.com", "ifAbsent": true, "metadata": {"bank.id": "txn_8Hq2"}, "lines": [
    {"ledgerId": "books", "accountFQN": "Assets:Checking", "amount": "-312.58", "commodity": "USD", "date": "2026-07-24", "counterpartyId": "aws"},
    {"ledgerId": "books", "accountFQN": "Expenses:Hosting", "amount": "312.58", "commodity": "USD", "date": "2026-07-24", "counterpartyId": "aws"}
  ]}
]}
```

### Metadata, and importing safely

Metadata is set with `"metadata": {"key": value}` on a create that lists `metadata` in the table above, each line included, or with `set-metadata`, which is how a commodity gets it (`rowId` its id or tempid). A key must be declared first, with `create-metadata-key`. A value is a string, an integer, a number, a boolean (kept as 1 or 0), or an object or array (kept as JSON). A key declared `"unique": true` has at most one row with each value across the whole realm (not per ledger or per feed), which the server enforces.

`exobooks` is exobooks' own namespace. A name that starts with `exobooks.` is one of the keys exobooks defines, which mean the same in every realm:

| Key | On | Value |
|---|---|---|
| `exobooks.plaid.account` | a feed that Plaid fills | The feed's account as Plaid last described it, without its balances |
| `exobooks.plaid.connection-id` | a feed that Plaid fills | The id of the Plaid connection that fills it, which the feeds of one connection share |
| `exobooks.plaid.institution` | a feed that Plaid fills | The bank or card issuer the feed's account is at: its `name`, and Plaid's `institutionId` for it |
| `exobooks.plaid.statement` | a document that is a statement Plaid gave | The statement as Plaid lists it: its `statement_id`, `month` and `year`, and `date_posted`, the day it was posted, if Plaid knows it |
| `exobooks.plaid.transaction-id` (unique) | a feed line | Plaid's id for the transaction the feed line is |

A realm declares one of them before using it, as it does any key, with `create-metadata-key` and the `name` alone: its description, and whether it is unique, are exobooks' to give, and `update-metadata-key` refuses to change them. Any other name starting with `exobooks.` is refused.

Every other name is yours to give a meaning to. By convention it is `<namespace>.<key>`, the key in kebab-case (`bill.ref`, `bank.account-id`), with a namespace of your choosing that keeps related keys together, and apart from the keys of other people and programs writing to the realm.

`"ifAbsent": true` makes a create safe to send again, when the row it would create can be found again: if that row exists, it does nothing, its tempids name the row that exists, and its position is listed in `skipped`. The row that exists is the one its unique keys' values identify, when its metadata gives a value for a unique key. Otherwise it is the one its natural key identifies, if its kind of row has one:

| Kind of row | Natural key |
|---|---|
| A commodity | its `code` |
| A ledger | its `name` |
| An account | its path in its ledger, from its parent and its `name` |
| A counterparty | its `name` |
| A facet | its path from its root (its FQN); skipped only if any explicitly supplied `placeholder` or `multivalued` matches the existing facet |
| A metadata key | its `name` |
| A transaction | none: with `ifAbsent` it needs a value for a unique key, in its metadata or a line's, and is refused without one |
| A feed | none, since its `displayName` need not be unique: with `ifAbsent` and no value for a unique key, a feed is always created |
| A feed line | none: with `ifAbsent` it needs a value for a unique key in its metadata, and is refused without one |
| A document | its content's SHA-256 hash (`document.sha256`) |
| A link | none: with `ifAbsent` it needs a value for a unique key in its metadata, and is refused without one |
| A checkpoint | its `ledgerId` and `name` (or `name` alone for a realm-level checkpoint) |
| A statement | its account, `commodity` and `endsOn`; and it is skipped only if it is what the request asks for, and refused if not (below, under "Statements") |
| A balance assertion | its account, `commodity` and `throughDate`; and it is skipped only if its `amount` is also the request's, and refused if not (below, under "Balance assertions") |

The codes, names and paths in the table are unique, so a create without `ifAbsent` that gives one already taken is refused. A `create-metadata-key` with `ifAbsent` is refused when a key of that name exists and its `unique` is not the request's, which is false if left out.

Unique keys make an import safe to run again: declare one for each external source's IDs and pass it on creates with `ifAbsent`. Values of a unique key are unique across the whole **realm** (not per ledger or feed) — see "Scoping unique metadata keys" in the guide for multi-company scoping patterns.

For a transaction, its own unique keys name the transaction and each line's name that line, and two lines that name the same line are refused. In any create, a key that names a row of another kind is refused, and so is a mix of keys of which some name rows and some don't. With `ifAbsent`, a unique-key match whose structural scope contradicts the request is also refused 400 rather than silently skipped. An account, transaction, line, feed (when given an account, including when the matched feed has no account yet), checkpoint (including ledger-scoped vs. realm-level), or link (when given lines) whose ledgers differ from those the create names, a feed line in another feed, a ledger with a different name, and a facet with a different parent or name are refused with `table`, `rowId` and the row's scope (its `ledgerIds`, its `feedId`, its `name` or its `fqn`) in `data`. A document with different bytes, a statement that isn't what the request asks for, and a balance assertion of another account, commodity, day or amount, or resting on another statement than the one the request names, are refused with what each kind's section gives in `data` (below, under "Documents and links", "Statements" and "Balance assertions"). With `ifAbsent`, a line given a tempid must carry a unique key, since that is what names the line when the request runs again.

So a rerun of the same import, or a retry after a timeout, changes nothing it already did as long as every create can be found again by its natural key or a unique metadata key (notably `create-feed`, which has no natural key and creates a new feed on every retry without a unique metadata key). Association and metadata mutations (`attach-document`/`detach-document`, `link-feed-line`/`unlink-feed-line`, `link-lines`/`unlink-lines`, `assign-facet`/`unassign-facet`, and `set-metadata`) are inherently idempotent without `ifAbsent` and refuse it as an unknown field; repeating them leaves the books unchanged without listing their positions in `skipped`.

A request sent with `expectedHead` is different: if it was committed and its answer lost, sending it again is refused, since its own commit moved the head. To tell that from someone else's commit, find the commit that follows your `expectedHead` in `GET /commits`: if the request was committed, that one is yours, with your `message` and, in `GET /commits/<id>`, your changes.

### Feeds, and importing from them

A **feed** is a source of transaction data for one account (a bank connection, CSV, or API pull), associated with a ledger account via `accountId` (nullable until set). Each record is a **feed line** (`postedOn`, `amount` in book sign, `commodity`, optional `memo` and raw JSON `record`). Feed lines can be updated later if the source revises a record.

A bank dates much of what it records twice, so a feed line has two days:

- **`postedOn`** is the day the institution posted it to the account, in the calendar the institution keeps, which need not be the books' (a bank whose statements run from midnight to midnight UTC posts on UTC days). Every feed line has one. It is nearly always the day the institution's statement lists the line under, so the feed lines posted in a statement's period are where to start when finding the lines it lists, but the statement's document decides, and can list a line posted just outside its period; which lines are on a statement is the statement's own record, `line.statement_id` (below, under "Statements").
- **`transactedOn`** is the day it happened, where the source gives that apart from the day it posted: the day a card was charged, which is usually a day or more before the charge posts. It is the day as the source gives it, and is never worked out from an instant: when the source gives only the instant it happened, that is `transactedAt`, and `transactedOn` is null. It is null whenever the source gives no such day, and is never a copy of `postedOn`: null says the source gave none.

`postedAt` and `transactedAt` are the instants of the two, when the source gives exact times, and a feed line can have a `transactedAt` and no `transactedOn`. A feed line holds its source's days and instants, and nothing on it depends on the books it is imported into: a day that takes a time zone to work out is worked out when a ledger line is dated (below), and written there. Nothing orders the two days, which can be in different calendars: a charge that its source dates where it was made, in Tokyo just after midnight on January 2, and that posts within the hour is posted on January 1 by a bank that keeps UTC days.

**exobooks stores no time zone in the schema**, on a ledger or anywhere else, and no core call takes one. Which day an instant falls on depends on a time zone, and choosing it is for whoever dates a ledger line — normally the ledger's default bookkeeping zone, kept in your workspace or as ordinary metadata on the ledger, and overridable per line when you have better evidence ("When it happened, and when the bank posted it", in the guide). Core mutations work out no day and check none, so a `date` is accepted as given (the write helper [`import-feed-lines`](helpers/import-feed-lines.md) accepts an explicit `timeZone` to convert feed-line instants into dates).

**Importing** links feed lines to ledger lines via `link-feed-line` (or the write helper [`import-feed-lines`](helpers/import-feed-lines.md), which creates two-line transactions using the four-step dating rule and `timeZone`). `link-feed-line` and `unlink-feed-line` are idempotent. A feed line is imported while any ledger line is linked to it (several can be) and cannot be deleted while linked; it becomes unimported again once all linked ledger lines are deleted or unlinked with `unlink-feed-line`. Once imported, the feed line and ledger line are independent. Mark feed lines that should not be imported (duplicates, excluded items) with `"excluded": true` and `note`.

Importing feed line 41 manually:

```json
{"exobooksVersion": "0.69.0", "mutations": [
  {"type": "create-transaction", "memo": "AMAZON WEB SERVICES aws.amazon.com", "lines": [
    {"id": "bank", "ledgerId": 1, "accountFQN": "Assets:Checking", "amount": "-312.58", "commodity": "USD", "date": "2026-07-24"},
    {"ledgerId": 1, "accountFQN": "Expenses:Hosting", "amount": "312.58", "commodity": "USD", "date": "2026-07-24"}
  ]},
  {"type": "link-feed-line", "lineId": "bank", "feedLineId": 41}
]}
```

### Documents and links

A **document** is a file kept in the realm: `create-document` takes its filename (`name`), MIME type (`mediaType`), base64 bytes (`contentBase64`, up to 64 MiB decoded), and optional `note` and `metadata`. Its bytes sit in a 1:1 side table `document_content` (keyed by `document_id`), separate from the `document` row so editing a document's name, note, metadata or attachments never rewrites its bytes into another commit. Because `sha256` (lowercase hex) is unique on `document`, uploading the same file again with `"ifAbsent": true` skips it and binds its tempid to the existing row; if `"ifAbsent": true` matches an existing document by a unique metadata key whose stored `sha256` differs from the uploaded bytes, the mutation is refused 400, with the `documentId`, its `sha256` and the upload's as `newSha256` in the error's `data`, rather than silently returning the old file. `attach-document` and `detach-document` are idempotent and attach or detach a document on zero, one, or many rows of any table (a transaction, a line, a counterparty, a link, a checkpoint, and so on); deleting a row removes its attachments without deleting the document. Download a document's raw bytes with `GET /documents/<id>/content`.

A **link** (`create-link`, and idempotent `link-lines` / `unlink-lines`) is an undirected group of related lines, with an optional `note` and its own metadata and attachments. Deleting a line removes it from its links without deleting the link; `delete-link` removes the group without deleting its lines. The guide describes patterns for documents and links.

### Facets

A **facet** is a node in a realm-wide hierarchy of accounting dimensions or labels (`Department:Engineering`, `Tag:NeedsReview`), stored in `facet` (table ID 6) and assigned to rows in `row_facet`. Each root tree is exclusive by default — at most one facet from that tree per row — unless the root sets `multivalued: true`.

A facet's `name` is one non-blank path segment with no `:`, unique among siblings (and unique among roots where `parent_id IS NULL`). `create-facet` requires `name` and either `parentId` (an integer id, tempid, or explicit `null` for a root) or `parentFQN`; omitting both is refused 400 so sibling values are not accidentally created as separate top-level roots. `placeholder` (default `false`) marks a grouping facet that cannot be assigned to rows (though other facets may still annotate a placeholder facet under `table: "facet"`). `multivalued` (default `false`) is root-only and refused on non-root facets; moving a multivalued root under a parent requires setting `multivalued: false` in the same mutation (or earlier). `update-facet` edits any of `name`, `parentId`/`parentFQN` (`parentId: null` promotes to root and may pass `multivalued: true` in the same mutation), `placeholder`, `multivalued`, `description` (null clears), and `metadata`, refusing cycles (`parent_id` must stay acyclic) and refusing `placeholder: true` while assigned. `delete-facet` refuses a facet that has child facets or is assigned to any row, and deletes the facet's own metadata, attachments, and annotations when allowed.

With `ifAbsent: true`, `create-facet` follows unique-metadata precedence (else natural key: the facet's FQN), refuses 400 if a unique-metadata match names a facet with a different parent or name or if an explicitly supplied `placeholder` or `multivalued` differs from the existing facet, and skips inline facets on a skipped create.

`assign-facet` and `unassign-facet` are idempotent and act on any row in `tables`; `unassign-facet` is exact (removing only the named facet, not descendants). Inline `"facetFQNs": [...]` and/or `"facetIds": [...]` (strings are tempids; duplicates across both arrays are deduplicated) are supported on every `create-*` mutation whose target is in `tables` (including lines in `create-transaction` and new lines in `update-transaction`, and excluding `create-metadata-key`). Inline facets are omitted on `update-*`: send `unassign-facet` before `assign-facet` in the same atomic `POST /commit` to recategorize an exclusive facet.

**Uniform exclusivity and no implicit inheritance:** For any root with `multivalued: false`, at most one facet from that root's tree may be assigned to any single `(table_id, row_id)`, uniformly across all tables. Exclusivity is validated as each mutation is applied (and across the resulting forest for all rows carrying a facet in the affected subtree whenever `update-facet` changes `parentId` or `multivalued`), reporting `mutation`, `line` (when applicable), `table`, `rowId`, `root`, and conflicting `facets` FQNs on refusal. Facets describe only the row they are assigned to — transaction facets do not implicitly apply to lines, and line filters read `line` facets (`table_id = 4`) only. Assigning and unassigning facets are non-warning (no `checkpoint-changed`, `statement-changed`, or balance-assertion warnings). Use `GET /helpers/facets` ([`helpers/facets.md`](helpers/facets.md)) to list the facet tree with computed FQNs and effective root cardinality.

### Checkpoints

A **checkpoint** names a commit of the realm (`commit`, a UUID). On `create-checkpoint`, `commit` is optional: omit it to name the commit the mutation is in (so closing a period and checkpointing it is one commit, with no self-warning because watched checkpoints are those in place when a commit starts), or give a UUID validated against the realm's history to pin an earlier commit. Explicit `"commit": null` is refused 400 (as on `expectedHead`), and `update-checkpoint` takes an explicit commit UUID whenever `commit` is given. `name` is unique within `ledgerId`, and unique among realm-level checkpoints where `ledgerId` is omitted. When `ledgerId` is given, that ledger must exist at `commit` (including a ledger created earlier in the same commit when `commit` is omitted). `throughDate` (`YYYY-MM-DD`, inclusive) is optional and requires `ledgerId`; without `throughDate`, the checkpoint is a plain commit bookmark that never emits write warnings. Checkpoints carry `metadata`, `row_facet`, and `attachment` under table ID 13 (so a filed tax return PDF or audit report attaches directly to the checkpoint).

Checkpoints never permanently lock the books, but a watched checkpoint (one with `throughDate` set) guards its period with a confirmable warning. Each `POST /commit` or `POST /commits/<id>/undo` (including `dryRun: true`) is checked against the watched checkpoints in place when it starts. If the write would change figures covered by a watched checkpoint and `overrideWarnings` does not include `{"type": "checkpoint-changed", "checkpointId": <id>}`, nothing is committed and the request is answered 409 with a `checkpoint-changed` warning in `error.data.warnings` (above, under "Writing: `POST /commit`"). Resending with that override object in `overrideWarnings` and a non-blank `message` commits cleanly and records `overriddenWarnings` on the commit.

Figure-changing edits for a checkpoint `(ledgerId, throughDate)` are those that change any account's net subtree total in some commodity on some date on or before `throughDate`, netting all line edits and account moves in the commit together. Net-zero rewrites (such as collapsing a same-day clearing transfer, splitting a line on the same account, commodity and date, or moving offsetting sibling accounts together) and harmless edits (memos, counterparties, `at`, facets, metadata, documents, attachments, links, feeds, account descriptions and pure account renames) do not warn.

No call compares the books with a checkpoint: read them at both commits. The helper `GET /helpers/accounts`, with `commit` the checkpoint's and `asOf` its `throughDate`, gives the accounts' totals as they were, and without `commit` as they are now. The commits that moved a watched checkpoint's figures since it was created are the ones that overrode its warning, which `GET /commits` gives as their `overriddenWarnings` (below, under "History, and undoing a commit"). The guide's recipe for tax filings, audits and period closes shows both.

### Statements

A **statement** is what an institution says about one account, with every account beneath it, in one commodity, for a period, `startsOn` through `endsOn`: the balances it opens and closes at, and often the totals in and out. An account has at most one statement in a commodity ending on a day. A statement carries a `note`, metadata, and documents attached to it (`table`: `statement`, table id 14): its file is a document, attached with `attach-document`.

The statement holds the institution's side (these lines, this movement); a balance assertion (below) holds the books' `line.date` balance on a day. They are independent because `line.date` and statement membership (`line.statement_id`) need not fall in the same period.

The four figures (`openingBalance`, `closingBalance`, `positiveTotal`, `negativeTotal`) are in book sign (`negativeTotal <= 0`, `positiveTotal >= 0`). The two totals sum items strictly by book sign — for a card, refunds/credits belong in `positiveTotal` with payments rather than netted against charges in `negativeTotal`. If a document prints net charges instead, sum by book sign from its items or omit both totals to reconcile on balances alone. Each figure is optional until the statement is reconciled.

A statement is recorded when its document arrives, **unreconciled**, and is **reconciled** when the lines of the books that it lists are put on it and account for its whole movement. A line is **on a statement** when the institution lists it there, on one statement at most (`line.statement_id`). The server never chooses the lines: you name them, by id or tempid, as the `lines` of a `create-statement` or the `addLines` of an `update-statement`, never by date, by feed or by default. They go only on a reconciled statement, so the first `addLines` comes with `"reconciled": true`, and `"reconciled": false` takes every line off. A line that is on another statement is refused, and one already on this statement changes nothing. `removeLines` takes lines off it, and a line that is on no statement changes nothing there. Reconciling a statement triggers no warning.

Here is a month of a card whose November statement is 30. December's statement is recorded, then reconciled with the lines it lists, and the card's balance is asserted through **November** (one cycle behind, once December's statement has listed November's late-posting charges) on November's statement:

```json
{"exobooksVersion": "0.69.0", "mutations": [
  {"type": "create-statement", "id": "dec", "ifAbsent": true, "accountId": 21, "commodity": "USD",
   "startsOn": "2025-12-01", "endsOn": "2025-12-31",
   "openingBalance": "-1850", "closingBalance": "-2410.75", "positiveTotal": "1850", "negativeTotal": "-2410.75"},
  {"type": "create-transaction", "memo": "INTEREST CHARGE", "lines": [
    {"id": "interest", "accountId": 21, "amount": "-25", "commodity": "USD", "date": "2025-12-31"},
    {"ledgerId": 1, "accountFQN": "Expenses:Interest", "amount": "25", "commodity": "USD", "date": "2025-12-31"}
  ]},
  {"type": "update-statement", "statementId": "dec", "reconciled": true, "addLines": [5502, 5510, 5514, "interest"]},
  {"type": "create-balance-assertion", "ifAbsent": true, "accountId": 21, "commodity": "USD",
   "throughDate": "2025-11-30", "amount": "-1892.10", "basisStatementId": 30}
]}
```

**A reconciled statement ties.** It gives a movement, by both balances or by both totals, and where it has all four they agree: its closing balance less its opening one is its two totals summed. That is asked when it is reconciled and not before. Its lines are in its account or beneath it, in its commodity, and sum to the movement. Where it gives a total, its lines on that side sum to it, so a pair of lines that cancel is not put on unseen. With no lines, it gives both totals and they are zero. An unreconciled statement has no lines. Nothing is asked of its lines' dates, of the statement before it, or of the books' balance.

The tie is tested at the end of a commit (above, under "Writing: `POST /commit`"), on the statements the commit touched, so that a line and the figure it belongs to can be corrected in one commit. A commit that would leave a statement not tying changes nothing and is answered 400, with `statement-out-of-balance` in `broken`. Here December's lines are one charge of 25 short:

```json
{"reason": "statement-out-of-balance", "statementId": 31, "ledgerId": 1, "accountId": 21, "commodity": "USD",
 "openingBalance": "-1850", "closingBalance": "-2410.75", "positiveTotal": "1850", "negativeTotal": "-2410.75",
 "lineSummary": {"count": 23, "positiveTotal": "1850", "negativeTotal": "-2385.75", "net": "-535.75"},
 "offBy": "25", "negativeTotalOffBy": "25"}
```

It gives the statement's figures under their own names, those it has, and what its lines come to as `lineSummary`, as the helper `GET /helpers/statements` does. What is wrong is in these, each there only when it applies:

| Key | What it says |
|---|---|
| `offBy` | The lines' net less the statement's movement, as an untrue balance assertion's `offBy` is the books' figure less the asserted one. |
| `positiveTotalOffBy`, `negativeTotalOffBy` | The lines' total on that side less the statement's. A statement whose net ties and whose totals don't has these two and no `offBy`. |
| `totalsOffBy` | The statement's two totals summed, less the movement its balances give: its own four figures disagree, as when one was misread. |
| `totalsSwapped` | True when the statement has no discrepancy, at least one side total disagrees, and the lines' positive and negative totals match `-negativeTotal` and `-positiveTotal` (the two totals were entered swapped with reversed signs). |
| `linesOutsideAccount`, `linesInOtherCommodity` | The ids of the lines on it that aren't in its account or beneath it, or aren't in its commodity. |

**Statements don't nest.** An account has no statement in a commodity while an account above it or beneath it has one: a card's statement covers its cardholders' sub-accounts, and none of them has a statement of its own. So an account can't be moved out from under a statement's account while it holds lines on that statement, which the tie refuses, nor to where one statement's account would be under another's. This is tested at the end of a commit too, and its entry in `broken` is `statement-nested-under-statement`, with the `statementId`, `ledgerId`, `accountId` and `commodity` of the lower account's statement, and the `aboveStatementId` and `aboveAccountId` of the one above it. An account that has statements can't be deleted.

**What nobody can explain is the statement's discrepancy.** When the lines a statement lists don't account for its movement and the difference can't be found, book the difference as one line in the statement's account whose other side is under `Unknown`, put it on the statement, and name it as `discrepancyLineId`, which is one of the lines the same mutation puts on. It is not zero, is dated in the statement's period, and is in a transaction whose one other line is under `Unknown`. That is asked when it is marked and not after, so the other side can move out of `Unknown` later, which is how a discrepancy is written off, and the mark stays. A statement with a discrepancy is held to its net movement only, and not to its totals. Un-reconciling the statement clears the mark and leaves the line, and so does taking the line off it.

**A reconciled statement isn't changed quietly.** A `POST /commit` or `POST /commits/<id>/undo` (including `dryRun: true`) is answered 409 with a `statement-changed` warning (above, under "Writing: `POST /commit`") for each statement that was reconciled when the write began, if what the write does in all is to un-reconcile it or delete it; to change its account, commodity, period or figures; to put a line on it or take one off; to change which line is its discrepancy; or to change the account, commodity or amount of a line on it, or delete one:

```json
{"type": "statement-changed",
 "override": {"type": "statement-changed", "statementId": 31},
 "message": "Would change statement 31, which is reconciled, of Liabilities:Visa in USD for 2025-12-01 through 2025-12-31: it would put line 5531 on it.",
 "data": {"statementId": 31, "ledgerId": 1, "accountId": 21, "commodity": "USD", "startsOn": "2025-12-01", "endsOn": "2025-12-31"}}
```

The statement must still tie when the commit ends: the override is for a change that has a reason, such as a statement the bank reissued, and not for a statement left out of balance. So the amount of a line on a reconciled statement changes only together with the figure that makes it tie, in one commit, with the override; changed alone, it is `statement-out-of-balance`. The date, memo, counterparty, facets, metadata and links of a line on it, the other lines of that line's transaction, and the statement's own note, facets, metadata and documents stay free.

The warning is tested on the write's net row changes, not mutation by mutation, so a line taken off and put back as it was is no change. An undo is a commit, held to the tie and to this warning in the same way: an undo of an update restores only the columns the update changed, and could otherwise put an old amount back on a line reconciled since.

With `ifAbsent`, a `create-statement` whose metadata gives no value for a unique key finds the statement that exists by its account, commodity and `endsOn`. It is skipped only if that statement is what the request asks for: of that account, commodity and period, with those figures, compared as numbers, and, if the request asks for it reconciled, reconciled with exactly those lines and that discrepancy. Otherwise the request is refused 400, with the `statementId` and, as `differs`, the fields in which the statement differs, since skipping it would leave a statement unreconciled behind an answer that said the request was applied.

The core has no read of its own for statements; `POST /query` reads `statement`, and [`GET /helpers/statements`](helpers/statements.md) computes each statement's `lineSummary` and, for a reconciled statement with a `closingBalance`, its `bridge` (`bookBalance` vs. `closingBalance`). Nothing stored depends on the bridge.

Some things are deliberately not enforced on writes: consecutive statements need not have matching `openingBalance`/`closingBalance` (restatements contribute to `unexplained` in the bridge), periods need not be contiguous or non-overlapping, feeds are never read during reconciliation, and unstated lines in the date range spanned by the covering statement account's reconciled statements and balance assertions (which can include gaps where an intermediate statement is missing or unreconciled, reported as `stranded-line`) are not blocked. The helper [`GET /helpers/problems`](helpers/problems.md) defines and lists stranded lines, unexplained statement bridges, and untrue assertions.

### Balance assertions

A **balance assertion** is a claim about the books that came from outside them: that an account, with every account beneath it, held `amount` of `commodity` at the end of the day `throughDate`. It says where the figure came from: in `note` ("Payoff letter of 2025-06-30 from the lender", "QuickBooks' balance when the books were moved"), by `basisStatementId`, the statement it rests on (below), or both. One with no basis needs a `note`. The account can be a placeholder or a root, since the claim is about everything beneath it. An account has at most one assertion for a commodity and a day. An assertion carries metadata, and documents attached to it (`table`: `balance_assertion`, table id 15), such as the lender's letter.

```json
{"type": "create-balance-assertion", "ledgerId": 1, "accountFQN": "Liabilities:Visa", "commodity": "USD",
 "throughDate": "2025-11-30", "amount": "-1892.10", "note": "November's statement, closing balance plus the two Nov 30 charges listed on December's statement"}
```

An assertion is **true** at a commit when the amounts of the lines in its account and every account beneath it, in its commodity, dated on or before `throughDate` (by `line.date`), sum to its `amount`; with no such lines the sum is zero. The two are compared numerically using each line's own amount (never `line_conversion`). For statements with timing differences, [`GET /helpers/statements`](helpers/statements.md) computes this figure as `bridge.bookBalance`. Before asserting against a statement, check `bridge.onNoStatement.count == 0` and `bridge.unexplained == "0"`: on cards or instant-dated bank accounts, hold back the assertion one statement cycle until the next statement lists post-cutoff lines (otherwise [`GET /helpers/problems`](helpers/problems.md) flags every line in `onNoStatement` as `stranded-line`; see the guide's recipe for reconciling bank, card, and vendor statements).

An assertion may be created untrue, and nothing refuses it: a figure taken from outside is often entered before the books reach it.

**An assertion can rest on a statement.** `basisStatementId` names the statement the figure was checked against: one that is reconciled when it is named, of the assertion's account and commodity, whose `endsOn` is the assertion's `throughDate`. While it is named, the statement can't be deleted, nor its account, commodity or `endsOn` changed, by a mutation or by an undo. It can be un-reconciled, which leaves the assertion guarding its balance. Undoing a commit that later removed or changed that basis restores the historical provenance even if the statement has since been un-reconciled, provided the statement still matches the assertion's account, commodity, and `throughDate`. The basis records what the writer rested the figure on, and is never worked out from the dates: a figure taken from a lender's letter doesn't come to rest on a statement because one was later recorded for that day. `update-balance-assertion` gives an assertion a basis, or with null takes it away, and changing a basis triggers no warning.

**While an assertion is true, it guards its balance.** A `POST /commit` or `POST /commits/<id>/undo` (including `dryRun: true`) that would leave untrue an assertion that existed and was true when the write began is answered 409 with a `balance-assertion-untrue` warning (above, under "Writing: `POST /commit`"), and commits nothing:

```json
{"type": "balance-assertion-untrue",
 "override": {"type": "balance-assertion-untrue", "balanceAssertionId": 7},
 "message": "Would leave balance assertion 7, which is true now, untrue: it asserts that Liabilities:Visa held -1892.1 in USD through 2025-11-30, and the books would have -1917.1.",
 "data": {"balanceAssertionId": 7, "ledgerId": 1, "accountId": 21, "commodity": "USD", "throughDate": "2025-11-30", "asserted": "-1892.1", "wouldBe": "-1917.1"}}
```

What can trigger it is the write's net change to the balance: lines added, deleted or changed in the account or beneath it, in the commodity, on or before the day, and accounts moved in or out from under it. It guards the balance and not the lines, so a write that leaves the balance as it was is accepted, whatever it does to the lines: an opening balance replaced by the history behind it, two lines that cancel, a line moved between two sub-accounts. A line after the day, in another commodity, or in an account outside the subtree triggers nothing, and neither does an assertion the write itself creates, or one that was already untrue.

One line can leave many assertions untrue: a charge found long after it happened moves every asserted balance of its account since that day, and of each account above it that has assertions. The 409 has a warning for every one of them, and each warning's `wouldBe` is the amount that assertion would have to assert to stay true.

**Changing an assertion's figure, or deleting it, needs a reason too.** A write whose net effect is to change an existing assertion's `amount`, or to delete the assertion, true or untrue, is answered 409 with `balance-assertion-changed`, whose `data` has `balanceAssertionId`, `ledgerId`, `accountId`, `commodity`, `throughDate`, `from` and `to`, `to` null for a deletion. `update-balance-assertion` always takes a `note`, with or without an `amount`, so that a figure is never changed under the note of where the figure before it came from: say where the new one comes from. Changing only its `note` triggers nothing, and neither does deleting an assertion that the same commit created.

Either warning is overridden as any is: resend the request with the warning's `override` in `overrideWarnings` and a `message` saying why. There are two ways past a true assertion that a real correction has to move, such as a charge that turns up after its month was asserted:

- Correct the figures in the same commit. One commit that writes the late line and, with `update-balance-assertion`, gives each assertion it moves its new `amount`, which is the `wouldBe` of that assertion's warning, and a `note` of what that figure was checked against, leaves every assertion true, so it triggers only `balance-assertion-changed`, once for each. This is the way to write a correction whose new balances you have checked.
- Override `balance-assertion-untrue`. The write commits and the assertion is left untrue, and every answer counts it, until its figure or the books are put right.

With `ifAbsent`, a `create-balance-assertion` whose metadata gives no value for a unique key finds the assertion that exists by its account, commodity and day. It is skipped only if that assertion's `amount` is also the request's, as a number, and, when the request names a basis, the assertion rests on that statement (an exact replay skips even if that retained basis statement has since been un-reconciled, whereas creating a new assertion on an un-reconciled statement is refused). If it differs the request is refused 400, with the `balanceAssertionId`, `accountId`, `throughDate` and `amount` it has, or its `balanceAssertionId` and `basisStatementId`, in the error's `data`, since skipping it would leave the old figure standing behind an answer that said the request was applied.

An assertion that isn't true is **untrue**. Which ones are untrue is worked out from the books at a commit and is not stored, so it can't be written, and an assertion stops being untrue when the books or its figure are put right. An untrue assertion never refuses a write: that an assertion is true is false of correct books for a while, and a refusal would stop the work that puts it right. What is refused is the write that would make a true assertion untrue.

An untrue assertion is given as an object:

```json
{"balanceAssertionId": 7, "ledgerId": 1, "accountId": 21, "commodity": "USD",
 "throughDate": "2025-11-30", "asserted": "-1892.1", "bookBalance": "-1917.1", "offBy": "-25"}
```

`asserted` is the assertion's amount, `bookBalance` what the books have, and `offBy` the books' figure less the asserted one.

A write's answer gives the untrue assertions it added and cleared, as the `added` and the `cleared` of its `untrueBalanceAssertions` (above, under "Writing: `POST /commit`"). An assertion is added when it is untrue after the write and wasn't before, whether the write created it untrue or made it untrue, and cleared when it was untrue before the write and isn't after, whether the write made it true or deleted it.

**Every answer that reads or writes the books counts the untrue assertions.** While any balance assertion is untrue at the commit an answer read, the answer carries `untrueBalanceAssertions`, an object whose `count` is how many are, such as `{"count": 2}`; when none is untrue, a read's answer has no such field. A write's has the same field, with what the write added and cleared beside the count, and so can have it with a `count` of 0, when it cleared the last. The answers that carry it are those of `POST /query`, a commit, an undo and a dry run of either, and every helper that reads and answers JSON. It is on `POST /query` because a query's figures come from the books as they are, and nothing else would say that a balance among them is one the books' own assertions dispute. The count is the whole realm's, whichever ledger the answer is about.

No core call lists untrue assertions or account standings; use [`GET /helpers/problems`](helpers/problems.md), [`GET /helpers/ledgers`](helpers/ledgers.md), and [`GET /helpers/standings`](helpers/standings.md).

A balance assertion is not a checkpoint. A checkpoint names the books as they were at a commit, and has no figure of its own; an assertion holds a figure that came from outside the books, for one account, and can be untrue.

## Reading

Every read of the books that answers JSON answers with `commit`, the id of the commit it read: the latest, unless the request names an earlier one, with `?commit=<id>` or, for `POST /query`, with `commit` in its body, which reads the books as they were then. The reads of the history, `GET /commits` and `GET /commits/<id>`, take no `commit` and refuse one: they take `before` and `after`, to page (below, under "History, and undoing a commit"). The export, which answers a file, names the commit in the file's name (below, under "The export"); `GET /documents/<id>/content` answers the document's bytes alone. A read of the books also answers with `untrueBalanceAssertions`, as `{"count": 2}`, while any balance assertion in the books it read is untrue (above, under "Balance assertions").

- `POST /query`: any question about the books, in SQL (below).
- `GET /documents/<id>/content`, optionally `?commit=<id>`: the raw bytes of document `<id>`, with its stored `Content-Type` and `Content-Disposition: attachment`.
- `GET /export`, optionally `?commit=<id>`: the realm's whole database as an SQLite file (below).
- `GET /commits` and `GET /commits/<id>`: the history, and what one commit changed (below, under "History, and undoing a commit").

For convenience reads (`ledgers`, `accounts`, `facets`, `statements`, `standings`, `problems`, `export/beancount`), see [`helpers.md`](helpers.md).

### SQL: `POST /query`

```json
{"exobooksVersion": "0.69.0", "commit": "<id>", "queries": [
  {"sql": "SELECT date, memo FROM line WHERE account_id = ? ORDER BY date", "params": [6]},
  {"sql": "SELECT count(*) FROM line WHERE account_id = ?", "params": [6]}]}
```

```json
{"commit": "413917e9-7ec9-404a-8f07-d3ea80447a0d", "results": [
  {"columns": ["date", "memo"], "rows": [["2026-10-03", "Rent"], ["2026-10-09", null]], "rowCount": 2, "truncated": false},
  {"columns": ["count(*)"], "rows": [[2]], "rowCount": 1, "truncated": false}]}
```

`queries` is an array of queries, one or more, each an object with its `sql` and, if it has placeholders, its `params`. A request with one query sends an array of one, and reads its answer as `results[0]`: there is no shorter form, and a body with a `sql` of its own is refused 400 as an unknown field. `commit` (optional) reads the books as they were at that commit. `exobooksVersion` is optional here, and works as it does on a commit. Send it with a query you save, so that a later version that breaks the query refuses it rather than answering something else.

The answer is `{"commit", "results": [...]}`, with `untrueBalanceAssertions` as on any read's answer. `results` has one entry for each query, in the order sent: `{"columns": [...], "rows": [[...], ...], "rowCount", "truncated"}`, with `rewritten` for an `EXPLAIN`. A note in `contextForAgents` begins with the query it is about, as `queries[1]: `.

The queries of one request run in the order sent, all on the books at the latest commit, or at `commit`, so what they answer agrees: a total and the lines it sums, an account and the statements on it. Queries sent one request at a time agree only if each names the commit that the first one read. If one of them can't be answered, the request is answered 400 with that query's error, its position in `queries`, counting from 0, as `query` in the error's `data`, and no results.

A query is one statement, in SQLite's dialect, that begins `SELECT`, `WITH`, `VALUES` or `EXPLAIN`, with `?` placeholders bound from `params` (strings, numbers, booleans as 1 or 0, null), on the realm's database at the latest commit or at `commit`. The server writes each placeholder as `?N`, the number SQLite gives it, so a compound `SELECT`, such as a `UNION`, ordered by an expression with a placeholder in it is refused: order it by a result column's alias or number, `ORDER BY 1`.

The tables are the ledger schema's: `schema.sql`, in the docs beside the API documentation, gives it, with comments on what each table and column means, and `SELECT name, sql FROM sqlite_schema` lists them from the realm itself. No mutation writes the table `line_conversion`, so it is empty. What to know:

- Name the columns you read. A new minor version of exobooks can add columns to a table, which changes what `SELECT *` returns and moves the columns after them in a join, and rows in an answer are arrays.
- A transaction's table is `transaction`, and `line.transaction_id` names a line's. `TRANSACTION` is a keyword of SQL, and a query here still names the table bare, as it does any table: `FROM transaction t`. A line has its own `date`; a transaction has none. A column named `date`, `through_date` or ending in `_on` holds a day, as `YYYY-MM-DD` text, so compare it with strings: `date <= '2025-12-31'`, `posted_on LIKE '2025-03-%'`. A column named `at` or ending in `_at` holds an instant, as whole seconds since 1970-01-01T00:00:00Z, which is not the form a commit takes one in: `strftime('%Y-%m-%dT%H:%M:%SZ', at, 'unixepoch')` reads one as a commit takes it, `2026-07-14T09:30:00Z`, and `unixepoch('2026-07-14T09:30:00Z')` makes one to compare it with. `datetime(at, 'unixepoch')` gives `2026-07-14 09:30:00`, with a space and no zone, which a commit refuses. Don't take a day from an instant in a query: read the day's own column.
- `line.account_id` is the account itself. An account with its sub-accounts is a `WITH RECURSIVE` over `account.parent_id`.
- Amounts are *bigdecs*, exact decimal numbers, and work as numbers in a query: `sum(amount)`, `amount * 1.1`, `amount > 100.50`, `abs`, `round`, `min`, `max`, `ORDER BY` and the rest give what they would on numbers, with no floating point. In an answer every amount is decimal text in its shortest form (`"-12.5"`, `"7500"`), named with `AS` or not; to show two places, use `printf('%.2f', amount)` or `bigdec_text(amount, 2)`, which round half away from zero. The server rewrites the query to calls of `bigdec_` functions; `EXPLAIN` and `EXPLAIN QUERY PLAN` give the statement it ran as `rewritten`. What to know about bigdecs in a query:
  - A whole number, or a column or expression of whole numbers, can be used with a bigdec as it is: `amount + 1`, `coalesce(sum(amount), 0)`.
  - A number with a decimal point is exact when it is directly beside a bigdec: in a comparison, in `BETWEEN` or `IN`, in arithmetic with it, or among the values of `coalesce`, `CASE`, `max` and the like. Anywhere else it is SQLite's floating point, and using that with a bigdec is an error: `amount < 0.1 + 0.2` is refused, and `amount < bigdec('0.3')` is what to write.
  - Text is never a bigdec, so a string or a `?` beside a bigdec is an error. `bigdec('12.50')` and `bigdec(?)` make a bigdec from text or an integer, with `params` holding the amount as a string, as everywhere in this API. A JSON number with a decimal point or an exponent, such as `5.5` or `5.0`, is floating point, so `bigdec(?)` refuses it.
  - `||`, `LIKE`, `CAST(amount AS TEXT)` and text functions such as `upper` and `substr` take a bigdec's text. `printf` and `format` take a bigdec with `%s` or `%.Nf`. A function that does neither, such as `date` or `json_object`, refuses a bigdec: give it `bigdec_text(amount)`.
  - Integer division is SQLite's: if `n` and `m` are integer columns, `amount * (n / m)` multiplies by `n / m` truncated toward zero. `amount * bigdec(n) / m` doesn't truncate. Bigdec division, and `avg`, round to 34 significant digits, half to even.
  - A compound `SELECT`, such as a `UNION`, whose parts put a whole number and a bigdec in one column makes the column a bigdec in every part. When the server rewrites a compound's result column, as it does for arithmetic or an aggregate on a bigdec or for that whole number, order the compound by a result column's alias or number, `ORDER BY 1`: an expression such as `ORDER BY x + 1` is refused, since SQLite matches it to a result column as written.
  - `metadata.value` and `json_extract(...)` can hold anything, so an amount stored there is made a bigdec with `bigdec(...)`: `bigdec(json_extract(value, '$.total'))`.
  - The `bigdec_` functions can be called too: `bigdec_sum`, `bigdec_avg`, `bigdec_abs`, `bigdec_neg`, `bigdec_add`, `bigdec_sub`, `bigdec_mul`, `bigdec_div`, `bigdec_round(x, n)`, `bigdec_text(x)` and `bigdec_text(x, n)`.
- Metadata is the table `metadata (table_id, row_id, key_id, value)`, with the keys in `metadata_key`. Table ids: 1 ledger, 2 account, 3 transaction, 4 line, 5 counterparty, 6 facet, 7 commodity, 9 feed, 10 feed_line, 11 document, 12 link, 13 checkpoint, 14 statement, 15 balance_assertion. Select `value` as it is: a value written as a string or a number comes back as one, and a boolean as 1 or 0, the same as those integers. Each transaction's `bank.id`, for example:

  ```sql
  SELECT t.id, t.memo, m.value FROM transaction t
  JOIN metadata m ON m.table_id = 3 AND m.row_id = t.id
  WHERE m.key_id = (SELECT id FROM metadata_key WHERE name = 'bank.id')
  ```

  Only a value written as an object or an array is different: it is kept as JSONB, a BLOB, so select `json(value)` to read it as JSON, or `json_extract(value, '$.x')` for one field of it. Don't wrap other values in `json()`, which refuses a plain string. Any other BLOB in an answer comes as `{"base64": ...}`.
- A query that doesn't parse, or that uses something as an amount that can't be one, is answered 400 with what to write instead, and its position in the query's text in the error's `data` as `line` and `column`, beside `query`. An error from SQLite is answered 400 with SQLite's message in the error's `data` as `sqlite`, often with a hint in `contextForAgents`.

The limits: the database can only be read; `ATTACH` is refused; a query is one statement; a request whose queries run longer than 30 seconds, all together, is stopped and refused, with `deadlineSeconds` in the error's `data`; no string or BLOB longer than 16 MiB may be made or read. A result holds at most 1,000,000 rows, and an answer 64 MiB of values, over all its results, each value counted at the most its JSON can take, so it may be cut somewhat early; when a result is cut, before the row that would pass the limit, its `truncated` is true and a note says what to do. At most 4 requests run queries on a realm at once, however many queries each has; another waits up to 10 seconds, then is answered 429. The queries a commit ends with are held to these limits too, but for a deadline of 10 seconds and no place among those 4 (above, under "Ending a commit with queries").

### History, and undoing a commit

`GET /commits` lists the realm's commits, latest first, up to 100 to an answer, and fewer when their messages come to more than 16 MiB:

```json
{"commit": "413917e9-7ec9-404a-8f07-d3ea80447a0d", "commits": [
  {"commit": "413917e9-7ec9-404a-8f07-d3ea80447a0d", "depth": 12, "at": "2026-11-18T15:02:11.204Z", "message": "Categorized October's card charges, as approved", "author": "ada@example.com"}
], "nextBefore": 12}
```

The `commit` outside the list is the latest one. In the list, `message`, `author`, `undoes` (the commit this one undid) and `overriddenWarnings` (the warning overrides that applied to this commit) appear when the commit has them. A server that has users records the one who made a commit as its `author`; the local server records none. `nextBefore`, present when there are earlier commits, goes in `?before=<depth>` to get the next page, which lists the commits numbered below it.

`GET /commits/<id>` says what one commit changed, row by row, in the tables of the ledger schema:

```json
{"commit": "413917e9-7ec9-404a-8f07-d3ea80447a0d", "depth": 12, "parent": "0c9f4a52-6f0e-4a8e-9d55-0f1f7ad1a0c3",
 "at": "2026-11-18T15:02:11.204Z", "message": "Recategorized the hosting charge",
 "changeCount": 1, "summary": {"line": {"update": 1}},
 "changes": [{"table": "line", "op": "update", "key": {"id": 41}, "old": {"account_id": 6}, "new": {"account_id": 9}}]}
```

`op` is `insert`, with the row as `new`; `delete`, with the row as `old`; or `update`, with the columns it changed as `old` and `new`. `key` is the row's primary key. Values are as `POST /query` gives them, except that a metadata value that is an object or an array is given as JSON, and `document_content.data` is given as `{"bytes": <length>}` rather than base64 (use `GET /documents/<id>/content?commit=<id>` for the bytes). `parent` is the commit before it, to read the books just before this one with `?commit=`. `summary` counts the rows of each table the commit inserted, updated and deleted, and `changeCount` is their total. An answer holds up to 1,000 changes, and fewer when they come to more than 16 MiB; `nextAfter`, present when there are more, goes in `?after=<position>` to get the next ones.

### Undoing a commit: `POST /commits/<id>/undo`

```json
{"exobooksVersion": "0.69.0", "message": "Entered twice, as Ada pointed out", "dryRun": false, "expectedHead": "<id>", "overrideWarnings": [...], "queriesAfter": [...]}
```

Undoing a commit writes the inverse of its changes as a new commit, so nothing leaves the history, and an undo can itself be undone. `exobooksVersion`, `message`, `dryRun`, `expectedHead`, `overrideWarnings` and `queriesAfter` work as they do on `POST /commit`, and the answer is a commit's, with `undid` the commit undone. So an undo can end with queries too, answered as `queryResults` from the books as the undo leaves them, or would leave them, on a dry run (above, under "Ending a commit with queries"). A commit that changed nothing has nothing to undo: no commit is made and the answer has `"unchanged": true`.

An undo applies only if it can be done cleanly. Later commits may have changed other columns of a row this commit changed, but a row whose changed columns hold something else is a conflict, and so is any change that leaves the books breaking one of their rules. A conflict changes nothing and is answered 409, with up to 100 of them as `conflicts` in the error's `data`:

```json
{"error": {"message": "The commit can't be undone: what it changed has changed since", "data": {"conflicts": [
  {"table": "line", "key": {"id": 41}, "op": "update", "reason": "row-changed", "columns": ["account_id"]}
]}}}
```

`reason` says what stands in the way:

| `reason` | What it means |
|---|---|
| `row-changed` | The row's `columns` hold something other than what this commit wrote. |
| `row-gone` | A row this commit wrote no longer exists. |
| `row-exists` | A row now has the key of one this commit deleted. |
| `constraint` | The schema refuses the row, as `sqlite` says: a name that is taken now, for example. |
| `row-referenced` | The row in `table`, `rowid`, names a row of `references` that the undo would remove. |
| `line-on-placeholder`, `line-outside-account-dates` | A line would be on a placeholder account, or dated outside its account's opening and closing dates. |
| `account-nested-under-itself` | An account would end up beneath itself. |
| `unique-value-shared` | Two rows would have the same value for the unique metadata key in `key`. |
| `transaction-without-lines` | A transaction would have no lines left. |
| `transaction-out-of-balance` | A transaction's lines would no longer sum to zero in each ledger, commodity and date. |
| `account-closed-before-opened` | An account's closing date would come before its opening date. |
| `statement-out-of-balance` | The statement in `key` would no longer tie: a reconciled one to its lines, or an unreconciled one by having lines (above, under "Statements"). |
| `statement-nested-under-statement` | The account of the statement in `key` would have a statement while an account above it has one in the same commodity. |
| `checkpoint-through-date-without-ledger` | A checkpoint would have `through_date` set with no `ledger_id`. |
| `checkpoint-duplicate-name` | Two realm-level checkpoints would share the same `name`. |
| `checkpoint-ledger-not-at-commit` | A checkpoint would have a `ledger_id` whose ledger did not exist at its `commit_id`. |
| `balance-assertion-off-its-statement` | The balance assertion in `key` would rest on a statement of another account or commodity, or one that ends on another day than its `throughDate`. |
| `facet-duplicate-root-name` | Two root facets would share the same `name`. |
| `facet-nested-under-itself` | A facet would end up beneath itself. |
| `facet-on-placeholder` | The placeholder facet in `key` would be assigned to a row. |
| `facet-exclusive-conflict` | A row would carry more than one facet under the exclusive root facet in `key`. |
| `metadata-on-missing-row`, `row-facet-on-missing-row`, `attachment-on-missing-row` | Metadata, a facet assignment or an attachment remains on the row in `table` and `key`, which the undo would remove. |

To undo such a commit, first undo or change what stands in the way, usually the later commits, latest first.

### The export: `GET /export`

`GET /export`, optionally `?commit=<id>`, gives the realm's whole database at that commit as an SQLite file (`application/vnd.sqlite3`) that any SQLite opens: every table above, everything in it. Keep it as a backup, or read it with your own tools. In another tool the table of transactions has to be quoted, `"transaction"`, since `TRANSACTION` is a keyword of SQL; only `POST /query` takes it bare.

Amounts in the SQLite file are bigdecs, which a plain SQLite can't do arithmetic on. To read one, decode its bytes: the single byte `80` (hex) is zero. Any other amount is ±0.d₁d₂…dₙ × 100^E, with base-100 digits dᵢ and the first and last not 0. Its first byte is `C0 + E` for a positive amount and `100 − (C0 + E)` (hex) for a negative one, and a byte follows for each digit: dᵢ for a positive amount; for a negative one, 99 − dᵢ for each digit but the last, and 100 − dₙ for the last. So `c1 0c 32` is 12.50, `3f 57 32` is −12.50, and `c2 18` is 2400.

One ledger as a Beancount file, for git, for searching and for Fava, is a helper's: `GET /helpers/export/beancount` ([`helpers/export/beancount.md`](helpers/export/beancount.md)).
