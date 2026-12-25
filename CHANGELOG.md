# Changelog

Every release of exobooks, newest first. Versions are `major.minor.patch`
([semantic versioning](https://semver.org)). While the major version is 0, any release may
change the API, and this file says how. A release's jar is named `exobooks-<version>.jar`,
and a running server gives its version as the first line it prints and as `version` in the
answer to `GET /api/status`.

## 0.69.0 (2026-12-24)

The jar is `exobooks-0.69.0.jar`. The numbers 0.67.6 to 0.68.1 have no jar: what they changed for
the ledger and its documentation is listed here. Books made with an earlier version are migrated
when this version starts on them.

### Breaking

- A request that declares an `exobooksVersion` before 0.69.0 is answered 409: 0.69.0 breaks what came before.
- **A currency is now called a commodity:** what an amount is a quantity of, USD and shares of NVDA alike, has one name in the schema and the API, the word Ledger and Beancount use, where it was `currency`. In SQL, the table `currency` is `commodity`, and the column `currency_id` is `commodity_id` on `line`, `line_conversion`, `feed_line`, `statement` and `balance_assertion`. In `POST /commit`, `create-currency` is `create-commodity`, the field `currency` is `commodity` on a line, a feed line, a statement and a balance assertion, and a row of the table is named with `"table": "commodity"`. In answers, every `currency` is `commodity`: in the helpers' rows and the SQL on their pages, in the `data` of warnings and refusals, and in the rows of a commit's `changes`; a statement's `linesInOtherCurrency` is `linesInOtherCommodity`. In the UI, a report's `?currency=` is `?commodity=`, and a link saved with `?currency=` shows the report in the ledger's most used commodity. Nothing else about one changes: it keeps its id, its code and its table ID, 7. Existing books are migrated when this version starts on them.

### Added

- **A new official metadata key, `exobooks.plaid.statement`,** for a document that is a statement Plaid gave: the statement as Plaid lists it. The hosted version's Plaid integration sets it; `docs/api/core.md` lists it with the others.

### Guide

- Corrected the documentation where it differed from the server. In `docs/api/core.md`: decimal division and averages round to 34 significant digits, half to even, so `amount * bigdec(n) / m` avoids integer truncation but isn't always exact; a boolean metadata value reads back as 1 or 0; and `"metadata"` goes on the creates that list it, which `create-commodity` and `create-metadata-key` don't, a commodity getting metadata by `set-metadata`. The statement example there is now a whole request that is accepted. In `docs/guide.md`: a feed line's `postedOn` is the day the institution posted it to the account, as `docs/api/core.md` says.
- The recipe for reconciling statements has a section, “Where statements come from”: settle with your user, account by account, whether each statement comes from Plaid on the hosted version, from the institution's API or site, or from the user's own downloads and scans.

## 0.67.5 (2026-12-23)

The jar is `exobooks-0.67.5.jar`. The numbers 0.25.0 to 0.67.4 have no jar: what they changed for the
ledger and UI is listed here. Books made with 0.6.0, 0.16.2, 0.18.0, or 0.24.0 are migrated when this
version starts on them.

### Breaking

- **The UI is at `/app/`, where it was at `/ui/`:** `http://127.0.0.1:8420/app/`, which `/` goes to. The call that gives its address is `POST /api/app`, where it was `POST /api/ui`, and answers the new address as `url`. A link or a bookmark under `/ui/` is answered 404, and so is `POST /api/ui`.
- **Transactions must balance in each ledger, currency and date**, where they had to balance only in each ledger and currency across their days. A transfer that settles on a later day carries its amount between the days through a clearing account: `Assets:Checking` -100 and `Assets:Clearing` +100 on the first day, `Assets:Clearing` -100 and `Assets:Savings` +100 on the second. Existing transactions keep their lines. A refused commit names the dates that don't balance. An undo that would leave any transaction out of balance, including one made before this rule, is refused 409 with `transaction-out-of-balance` among its `conflicts`.
- A request that declares an `exobooksVersion` before 0.55.0 is answered 409: 0.55.0 breaks what came before.
- **Unused `tag` and `tagging` tables replaced by `facet` and `row_facet`:** the schema now stores hierarchical accounting dimensions and labels in `facet` (table ID `6`, with `is_multivalued` and `description`) and `row_facet`. Existing realms migrate automatically when opened (failing loudly if any unsupported legacy `tag` or `tagging` rows exist). In `POST /commits/<id>/undo`, conflict reason `tagging-on-missing-row` is renamed to `row-facet-on-missing-row`.
- **UI entry-link filter `tag/<name>` replaced by `facet/<id>`:** `/ledgers/<id>/lines/facet/<facetId>` filters by line facets only (`table_id = 4`) with subtree inclusion, staying stable across facet renames and moves.
- **`POST /query` takes `queries`, always, and answers `results`:** the body is `{"queries": [{"sql": "…", "params": […]}]}`, with `commit` and `exobooksVersion` as before, and the answer is `{"commit", "results": […]}`, one result for each query, each with its `columns`, `rows`, `rowCount` and `truncated`. One query is an array of one, and its rows are `results[0].rows`. A body with `sql` and `params` of its own is refused 400, as an unknown field. A note in `contextForAgents` always begins with the query it is about, `queries[0]: `, and an error about a query always has its position as `query` in its `data`. "SQL: `POST /query`" in `docs/api/core.md` describes it.
- **`GET /ledgers/<id>/beancount` is now `GET /helpers/export/beancount?ledgerId=<id>`:** it takes `?commit` as it did and gives the same file, with the commit it read in `X-Exobooks-Commit` and in the comment at the file's top. The old path is answered 404. It is a helper: the queries it reads the ledger with are on its page, `docs/api/helpers/export/beancount.md`.
- **`GET /checkpoints/<id>` is removed, and nothing takes its place.** What has moved since a checkpoint is read from `GET /helpers/accounts`, called with `asOf` the checkpoint's `throughDate`, at the checkpoint's commit (`?commit=<id>`) and again at the latest: the accounts whose `totals` differ are the ones that moved. The commits that moved the figures a checkpoint covers are those in `GET /commits` whose `overriddenWarnings` name it, since each had to override its `checkpoint-changed` warning to be made. That holds for a checkpoint with a `throughDate`, and for the commits made since it was created; no list is kept for a checkpoint without one, which warns of nothing. The warning's `message` no longer ends by pointing to the read.
- **`GET /ledgers/<id>/accounts` is now `GET /helpers/accounts?ledgerId=<id>`:** it takes `?asOf` and `?commit` as it did and answers what it answered, and the old path is answered 404. It is a helper, as `GET /helpers/ledgers` is.
- **`GET /ledgers` is now `GET /helpers/ledgers`:** it takes the parameter it took and answers what it answered, and the old path is answered 404. It is a helper: a call under `/helpers/` that you could do without, made of calls of the core API and nothing else (below, under "Added").
- **Every value the API defines is kebab-case:** a mutation's `type` is its old name with `-` for `_`, for every mutation: `create_transaction` is now `create-transaction`, `set_metadata` is `set-metadata`. So is a warning's `type`, in the warning and in the override sent back in `overrideWarnings`: `checkpoint_changed` is now `checkpoint-changed`, and the commits that overrode one give it so in `overriddenWarnings`. A name in the old spelling is refused 400. One `reason` of a refused undo has a new name: `account-under-itself` is now `account-nested-under-itself`. Keys and query parameters stay camelCase and SQL stays snake_case, so the case of a name says what kind of thing it is, as "Calling the realm's API" in `docs/api.md` says.
- **`table` names a table as the schema does:** in `set-metadata`, `attach-document` and `detach-document`, and in the `data` of an error, a feed line's table is `feed_line`, where it was `feedLine`. The others are as they were.
- **The table of transactions is `transaction`, and a line's column `transaction_id`:** they were `txn` and `line.txn_id`. Existing books are migrated when the server first opens them, and every commit's `changes` then give `"table": "transaction"`. A query names the table bare, `FROM transaction t JOIN line l ON l.transaction_id = t.id`, and one that names `txn` or `txn_id` fails. `TRANSACTION` is a keyword of SQL, so another tool reading the SQLite file of `GET /export` has to quote it: `"transaction"`.
- **A feed line has two days, and its `date` is renamed `postedOn`:** a feed line's `date` is now `postedOn` (`posted_on` in SQL), the day the institution posted it, and a feed line can also have `transactedOn`, the day it happened where the source gives that day apart (the day a card was charged), and the instants `postedAt` and `transactedAt`. Each is as the source gives it: `transactedOn` is null when the source gives no such day, also when it gives the instant, and is never worked out from `transactedAt`. `create-feed-line` and `update-feed-line` take `postedOn` and refuse `date`, and a query that reads `feed_line.date` fails: read `posted_on`. Existing feed lines keep their dates, as `posted_on`. "Feeds, and importing from them" in `docs/api/core.md` says what each day is.
- **A ledger line imported from a feed line is dated the day it happened:** its `date` is, taking the first there is, the feed line's `transactedOn`; the day of its `transactedAt`; the day of its `postedAt`; its `postedOn`. The day of an instant is worked out in a time zone its writer chooses — normally a consistent default for the ledger kept in your workspace or as ordinary metadata (such as `books.time-zone`), since exobooks stores no time zone in the schema and no core call takes one. Its `at` is the instant of the day it took. So the day of an instant is worked out in one place, when the ledger line is dated; a line is on the bank's day, `postedOn`, only when the source gives no instant; and a feed line's `postedOn` stays the bank's day, which is what matches the bank's statements. Core mutations accept the `date` you give them. The write helper `import-feed-lines` applies this rule and requires `timeZone` whenever it has to work out a day from an instant. Ledger lines already in the books keep their dates.
- **`exobooks.` is the namespace of the keys exobooks defines:** `create-metadata-key` refuses a name starting with `exobooks.` unless it is one of the keys exobooks defines, which `docs/api/core.md` lists under "Metadata, and importing safely". Such a key is declared with its `name` alone, and `update-metadata-key` refuses to change it. Every other name is yours, as before.

### Added

- **`import-feed-lines` write helper (`POST /commit`):** imports existing feed lines (all unimported, non-excluded lines of a `feedId`, or an explicit list of `feedLineIds`) into two-line transactions against `offsetAccountId` or `offsetAccountFQN` (such as `Unknown:Uncategorized`) and links each feed-account line via `link-feed-line`. Applies the four-step dating rule using an explicit IANA `timeZone` parameter (validated against IANA zone names and required whenever any imported feed line needs an instant-to-date conversion), setting `at` on the feed-account line only. `docs/api/helpers/import-feed-lines.md` describes it.
- **The 503 answered while the realm is being migrated says when to retry:** its `error.data` has `retryAfterSeconds`, 2, beside `migrating`, and the answer carries a `Retry-After` header. Send the same request again after that many seconds.
- **Facets write API (`POST /commit`):** new core mutations `create-facet`, `update-facet`, `delete-facet`, `assign-facet`, and `unassign-facet`, plus inline `facetFQNs` and `facetIds` on every `create-*` mutation targeting a table in `tables` (including lines in `create-transaction` and new lines in `update-transaction`). Roots are exclusive by default (at most one facet per root tree on any row, uniformly across all tables) unless the root sets `multivalued: true`; `create-facet` requires `parentId` (explicit `null` for a root) or `parentFQN`; and undo enforces matching facet invariants (`facet-duplicate-root-name`, `facet-nested-under-itself`, `facet-on-placeholder`, `facet-exclusive-conflict`).
- **`GET /helpers/facets` read helper:** lists the realm's facets in tree order (with `?commit=` support), returning computed `fqn`, `parentId`, `rootId`, `placeholder`, `multivalued`, effective `rootMultivalued`, and `description`.
- **Beancount export (`GET /helpers/export/beancount`) exports transaction and line facets.** Each entry carries `#tags` from the transaction and the lines of that entry alone. Each posting gives its line's facets as metadata under `facet-<root-slug>`. Tags can coincide after their names are made to fit Beancount's syntax, and several values under one root are joined with commas. For a lossless export use `GET /export`.
- **UI transaction detail shows facets:** `/transactions/<id>` displays transaction facets and links each line's facets to `facet/<id>`.
- **`create-checkpoint` can name the commit it is in:** `commit` is now optional on `create-checkpoint` — omit it to pin the commit the mutation lands in (so closing a period and creating its watched checkpoint is one commit, with no self-warning because watched checkpoints are those in place when a commit starts). Explicit `"commit": null` is refused 400, and `update-checkpoint` still takes an explicit commit UUID when changing `commit`.
- **`update-ledger` renames a ledger:** takes `ledgerId` and a non-blank `name`, refusing a name another ledger already has.
- **Several queries in one request, at one commit:** the queries of one `POST /query` are all answered from the books at one commit, the latest or the one `commit` names, so their figures agree: a total and the lines it sums, an account and the statements on it. One that can't be run refuses the request 400, with no results. The request counts as one query: its queries share the 30 seconds and the 64 MiB of an answer. "SQL: `POST /query`" in `docs/api/core.md` describes it.
- **A commit can end with queries (`queriesAfter`):** `POST /commit` and `POST /commits/<id>/undo` take an optional `queriesAfter`, an array of queries each with its `sql` and `params`, as `POST /query` takes them. They run after the commit's mutations, in its own transaction, and are answered as `queryResults`, in order, from the books as the commit leaves them, so no other write comes between the commit and what they read. The commit and its queries are atomic: either the commit is made and every query is answered, or, if a query can't be answered, the request is refused 400 with the query's error and nothing is committed. A dry run answers them too, from the books it rehearsed, so a figure that depends on a write can be read before the write is made: send the dry run and then the commit with the same `expectedHead`, and the figure was read from the books the commit is made on. The queries of one commit have 10 seconds between them, where `POST /query` has 30, since every other write to the realm waits for them; one that needs longer goes to `POST /query` afterwards, with the commit as its `commit`. "Ending a commit with queries" in `docs/api/core.md` has the details.
- **The API has a core and helpers:** a helper is a call you could do without, made of calls of the core and nothing else: a read under `GET /helpers/<name>`, or a write as a mutation type in `POST /commit`. `docs/api/helpers.md` lists them, and each has a page of its own, `docs/api/helpers/<name>.md`, which says what it takes and does and gives the queries and core mutations it is made of, so you can call it, or send its queries and mutations yourself, changed to suit. Read the pages of the helpers you call; you don't need the others. `docs/api/core.md` describes the core, and `docs/api.md` what the books are and how any call is made. The entries here and under "Breaking" name each one.
- **HTTP compression:** compressible responses of 256 bytes or more (JSON, text, HTML, Markdown, CSS, JavaScript, XML, SVG) negotiate Brotli (`br`) or `gzip` via `Accept-Encoding`, carry `Vary: Accept-Encoding`, and send `Content-Length` matching the encoded response size.
- **Balance assertions pin a balance that was checked:** `create-balance-assertion` says that an account, with every account beneath it, held `amount` of `currency` at the end of the day `throughDate`, and where the figure came from: a `note` (a lender's letter, the system the books were moved from), or `basisStatementId`, the reconciled statement it rests on, which is of its account and currency and ends on its day. `update-balance-assertion` gives it a new `note`, which it requires, and with it a new `amount` or `basisStatementId` if you give one; `delete-balance-assertion` removes it; and it takes metadata and attached documents (`table`: `balance_assertion`, table id 15). An assertion is true when the books' lines in that subtree and currency, dated on or before the day, sum to its amount. It may be created untrue. With `ifAbsent`, an existing assertion is skipped only if its account, currency, day and amount agree and, when the request names a `basisStatementId`, it rests on that statement. While an assertion rests on a statement, the statement can be un-reconciled, but its account, currency and last day can't change and it can't be deleted. An account that an assertion names can't be deleted.
- **A write that would move a checked balance says why:** a `POST /commit` or `POST /commits/<id>/undo`, or a dry run of either, that would leave untrue an assertion that was true before it is answered 409 with a `balance-assertion-untrue` warning for every such assertion, each giving the amount `asserted` and what the balance `wouldBe`. One whose net effect changes an assertion's `amount` or deletes it is answered 409 with `balance-assertion-changed`. Both are overridden as `checkpoint-changed` is, with the warning's `override` in `overrideWarnings` and a `message`. A commit that writes a late line and sets each assertion it moves to its new amount triggers only the second. Lines that leave the balance through the day as it was trigger nothing.
- **Untrue balance assertions, on every answer:** while any balance assertion of the realm is untrue, the answers of `POST /query`, every helper that reads and answers JSON, a commit, an undo and a dry run have `untrueBalanceAssertions`, an object with `count`, how many are, and have no such field when none is. In a write's answer the object also has `added`, the assertions that are untrue after it and weren't before, whether it made them untrue or created them so, and `cleared`, those that were untrue and no longer are, whether it made them true or deleted them; each is left out when empty, and a write that clears the last one answers `{"count": 0, "cleared": [...]}`. Each assertion in them has its `balanceAssertionId`, `ledgerId`, `accountId`, `currency`, `throughDate`, the amount `asserted`, the `bookBalance` and `offBy`. An untrue assertion refuses no write. It is worked out from the books, and nothing stores it.
- **Problems, from the helper `GET /helpers/problems`:** a problem is something in the books that wants looking into, and it is the helpers' word: the core has none. There are three types: a balance assertion that isn't true (`untrue-balance-assertion`), a line that no statement lists in a span that reconciled statements and a balance assertion both cover (`stranded-line`), and a reconciled statement with a closing balance whose bridge leaves a non-zero `unexplained` difference (`unexplained-statement-bridge`). The helper lists them, optionally at `?commit=<id>` and narrowed by `?ledgerId=`, `?accountId=` and `?type=`; an id that names no ledger or no account is answered 404. A stranded line gives its own account as `accountId` and the account whose statements should list it, which can be above that one, as `statementAccountId`, and `?accountId=` finds it by either. `GET /helpers/ledgers` counts them by type in `problemCounts`, such as `{"untrueBalanceAssertions": 2, "strandedLines": 1, "unexplainedStatementBridges": 1}`, for the realm and for each ledger, and has no such field where there is none. No answer of the core counts stranded lines or unexplained statement bridges, and a write that makes one says nothing of it, so the ledgers' counts, an account's standing and this helper are where they are seen.
- **An account's standing, from the helper `GET /helpers/standings`:** optionally `?ledgerId=<id>`, `?accountId=<id>` and `?commit=<id>`, it lists `standings`, one for each account in each currency it has a balance assertion or a reconciled statement of its own in, with its `accountId`, `ledgerId` and `currency`: `assertions` (`all-true` when every one of its assertions is true, `some-untrue` when any isn't, `none` when it has a reconciled statement and no assertion); `assertedThroughDate` and `latestBalanceAssertionId`, the day and the id of its latest assertion; `reconciledThroughDate`, the last day of its latest reconciled statement; and `problemCounts` if it has any problem.
- **Statements, and reconciling them:** a statement is what an institution says about one account, with its sub-accounts, in one currency, for a period. `create-statement` records it with the figures its document gives, in the books' sign: `openingBalance`, `closingBalance`, `positiveTotal` and `negativeTotal`, each optional until it is reconciled. It is reconciled, by `"reconciled": true` with `lines` on `create-statement` or `addLines` on `update-statement`, when the books' lines that it lists are put on it, each on one statement at most, named by id and never chosen by the server. `update-statement` also changes its figures, period and note, takes lines off with `removeLines`, and un-reconciles it with `"reconciled": false`; `delete-statement` deletes an unreconciled statement that no balance assertion names. A statement takes metadata and attached documents (`table`: `statement`, table id 14). With `ifAbsent` it is found by its account, currency and `endsOn`, and skipped only if it is what the request asks for; one that differs is refused, with what `differs`. An account that has statements can't be deleted. "Statements" in `docs/api/core.md` describes all of it.
- **A reconciled statement ties:** its lines are in its account or beneath it, in its currency, and sum to its movement, by its two balances or its two totals, and to each total it gives. This is tested at the end of a commit, and by an undo. A commit that would leave a statement not tying is answered 400 with `statement-out-of-balance` in `broken`: the statement's figures, what its lines come to as `lineSummary`, and `offBy`, `positiveTotalOffBy`, `negativeTotalOffBy`, `totalsOffBy`, `totalsSwapped`, `linesOutsideAccount` and `linesInOtherCurrency`, each where it applies. What nobody can explain is booked as one line against an account under `Unknown` and named as the statement's `discrepancyLineId`, and the statement is then held to its net movement alone. An account has no statement in a currency while an account above or beneath it has one (`statement-nested-under-statement`).
- **A write that would change a reconciled statement says why:** a `POST /commit` or `POST /commits/<id>/undo`, or a dry run of either, whose net effect is to un-reconcile or delete a reconciled statement, to change its account, currency, period or figures, to put a line on it or take one off, to change which line is its discrepancy, or to change the account, currency or amount of a line on it, is answered 409 with a `statement-changed` warning, overridden as the others are, with `{"type": "statement-changed", "statementId": <id>}` in `overrideWarnings` and a `message`. The statement must still tie. The date, memo, counterparty and metadata of a line on it, and the other lines of its transaction, change freely.
- **The helper `GET /helpers/statements`**, optionally `?statementId=<id>`, `?accountId=<id>`, `?ledgerId=<id>` and `?commit=<id>`: the statements, each with its own fields, what its lines come to (`lineSummary`) and, if it is reconciled and gives a closing balance, its `bridge`: what stands between its closing balance and the books' balance on its last day (`bookBalance`, `onLaterStatement`, `datedAfterEnd`, `onNoStatement`, `unexplained`). So the bridges of every statement of an account are read in one request. An id that names no statement, account or ledger is answered 404; an account's statements in a currency are together, in the order of `endsOn`. A statement's documents, the lines on it, the balance assertions that rest on it and its metadata are read with `POST /query`, as its page, `docs/api/helpers/statements.md`, says.
- **`merge-transactions` makes several transactions one (write helper):** used as a mutation in `POST /commit`, it expands from the pre-commit books into core mutations (`update-line`, `attach-document`, `assign-facet`, `delete-transaction`, `update-transaction`, `set-metadata`) so the lines of the transactions in `from` become lines of `transactionId`, each as it was, with its id, its metadata, its facets, its feed lines, its links and its attachments, and the transactions in `from` are deleted. It takes existing numeric transaction ids only (no tempids), and all write helpers in a commit must precede any core mutations. It is for what was recorded as several transactions and turns out to be one, such as a transfer imported once from each account's feed; lines that then cancel are yours to drop with `update-transaction`, in the same commit if you like. You give the one transaction's `memo`, always. It ends with the metadata, attachments and transaction facets of all of them; a metadata key they have different values for is refused, with the keys and values in the error's `data`, until `metadata` gives the value to keep or null, and conflicting facets under an exclusive root are refused by core. `docs/api/helpers/merge-transactions.md` describes it.
- **A sixth root, `Unknown`, for what isn't known yet:** every ledger has it beside `Assets`, `Liabilities`, `Equity`, `Income` and `Expenses`, existing ledgers included, and it is a root as they are: a placeholder that can't be renamed, moved or deleted. An account you make under it, such as `Unknown:Uncategorized`, holds the side of a transaction that isn't known yet: the category of an imported charge, the other end of a transfer, a difference with a statement that nobody can explain. The line moves to the account it belongs in, with `update-line`, once that is known, so the lines under `Unknown` are what is left to resolve. "The books" in `docs/api.md` describes it.
- **Links to the books' problems and to statements in the UI:** three more pages you can link your user to, under "Links to the UI" in `docs/api.md`. `/problems` lists the books' problems: each balance assertion that isn't true, with its account, its day, the amount asserted, what the books have, the difference and where the asserted figure came from; each line that no statement lists; and each reconciled statement whose bridge leaves something unexplained. `/statements/<id>` shows one statement: its figures beside what the lines on it come to, those lines, its document, the balance assertions that rest on it, the statement before it, and its bridge. `/accounts/<id>/statements` lists the statements of an account and of the accounts beneath it, each with the books' balance on its last day and what its bridge leaves unexplained. Each works after `/at/<n>`, as the other pages do.
- **The UI says when the books have a problem, and which balances have been checked:** every page of books that have a problem says how many and links to `/problems`, and a ledger with problems is marked where the ledgers are listed. On the chart of accounts, the income statement, the balance sheet and an account's lines, an account whose standing counts a problem is marked, and one whose balance assertions are all true shows the day it is checked through. An account's lines state factually what its latest balance assertion rests on (the statement, its document and any caveats, or its note when there is no statement), show each of its balance assertions at its day with a link to its basis statement and whether the books agree, and link to its statements. A page after `/at/<n>` shows the problems and the standings of the books at that commit.
- **A transaction in the UI shows its documents:** `/transactions/<id>` shows the documents attached to the transaction and those attached to each of its lines, each a link that downloads it. After `/at/<n>` it shows the documents attached at that commit.
- The UI's income statement and balance sheet show what is under `Unknown` as a section of its own, and the balance sheet balances with it. A statement of your own from a query has to count `Unknown` too, once anything is under it.
- `GET /helpers/export/beancount` exports an account under `Unknown` under `Equity:Unknown`, since Beancount has no sixth root.
- **`update-line` moves a line's day, ledger or `transactionId` a line at a time:** an `update-line` for each of a day's or transaction's lines, in one commit, moves them to another day, ledger or transaction together (deleting an emptied transaction with `delete-transaction`); before, `update-line` took no `transactionId` and refused to move a non-zero line to another ledger. Transaction balance (`transaction-out-of-balance`) and non-empty transactions (`transaction-without-lines`) are tested at the end of the commit for the lines `update-line` moved, and not as each one is applied. A commit that ends breaking either is answered 400 with `broken` in the error's `data` and no `mutation`. `create-transaction` and `update-transaction` refuse an unbalanced transaction as before. "Writing: `POST /commit`" in `docs/api/core.md` describes the refusal.
- **A write that applies only to the books as you read them (`expectedHead`):** `POST /commit` and `POST /commits/<id>/undo` take an optional `expectedHead`, the id of the commit your reads answered with. If someone else has committed since, nothing is committed and the request is answered 409, with `expectedHead` and `head`, the latest commit, in the error's `data`. It works on a dry run as on a commit. A request sent with it and committed is refused if sent again, so a retry after a lost answer has to check whether the commit that follows `expectedHead` is its own, as "Metadata, and importing safely" in `docs/api/core.md` says.
- **Account descriptions (`account.description`):** `create-account` and `update-account` accept an optional `description` (pass `null` on `update-account` to clear) to record what belongs in an account. `GET /helpers/accounts` returns `description` when set, `GET /helpers/export/beancount` exports it as `description` metadata on `open` directives, and the UI shows it on the Accounts and account lines pages.
- **Live web UI:** pages under `/app/` now stay connected over SSE and update in place whenever a new commit or undo lands (pages pinned under `/at/<n>/` stay on their commit). Account tree folding persists across navigation in the browser tab, commit timestamps on `/history` and `/commits/<n>` show in the viewer's time zone, and disconnected tabs show a status bar until reconnected.

### Changed

- **The server logs to files, in `log/` in the work directory:** a file for each day (UTC), with one EDN map per line. What went wrong in a request answered 500 is there, where it was printed on standard error. The server prints where it logs as it starts, on a line of its own, `Logging to: <path>`, before `Serving on`.
- **Larger documents (`create-document`):** a document may now be up to 64 MiB decoded (up from 16 MiB).

### Guide

- Corrected `docs/api/helpers/export/beancount.md`: a ledger past the query limits is refused 400 with a `contextForAgents` note, as `docs/api/helpers.md` says, where the page said the request fails with a 500.
- Clarified the one-cycle balance-assertion holdback and `stranded-line` span in `docs/api/core.md`, `docs/guide/recipes/checked-balances.md`, and `docs/guide/recipes/reconciling-statements.md`: check `bridge.onNoStatement.count == 0` before asserting against a statement, hold back assertions one cycle on cards and instant-dated bank accounts (otherwise `GET /helpers/problems` flags every line in `onNoStatement` as `stranded-line` through `min(reconciledThroughDate, assertedThroughDate)`), and updated the `create-balance-assertion` example in `core.md` accordingly.
- Updated `docs/guide/recipes/mercury.md` for date-windowed transaction backfills (avoiding HTTP 500 on large `offset` values), including `<id>:return` lines when reconciling checking statements, IO card `creditAccountPeriodId` grouping and the June 2026 autopay PDF transition, and REST statement endpoints for IO credit cards and Treasury (`GET /credit/{id}/statements`, `GET /treasury/{id}/statements`).
- Clarified reconciliation guidance: running `docs/api/helpers/statements.md`'s bridge query in dry-run `queriesAfter` across sub-accounts, `totalsSwapped` conditions, tempid matching for newly created statements, how opening-balance restatements contribute to `unexplained`, and how stranded-line spans cover ancestor accounts and gaps.
- Tightened `docs/guide.md`, the guide's recipes, and the API/helper/schema documentation to focus on exobooks-specific mechanics, invariants, and bank quirks while dropping general-accounting basics, large boilerplate JSON/SQL examples, and cross-file repetition. Removed `docs/guide/recipes/matching-payees.md` (deriving payee mappings from `feed_line` history is already noted in `docs/guide.md`), and corrected `docs/api.md` to reflect that ledgers can be renamed (`update-ledger`) and facets are supported.
- Added `docs/guide/recipes/dimensions-and-tags.md` ("Dimensions, classes, departments, and tags") covering facets vs. metadata, avoiding orphan roots, loose tags on top of a multivalued `Tag` root, recategorization, additive vs. overlapping SQL breakdowns, and point-in-time historical queries.
- Updated the guide recipes covered by helpers to point directly to their helper pages and drop repeated helper mechanics: `docs/guide/recipes/uncategorized-transactions.md` now points to the `merge-transactions` write helper (`docs/api/helpers/merge-transactions.md`), `docs/guide/recipes/checked-balances.md` and `docs/guide/recipes/reconciling-statements.md` point to `docs/api/helpers/standings.md`, `docs/api/helpers/problems.md`, and `docs/api/helpers/statements.md`, `docs/guide/recipes/filings-and-closes.md` points to `docs/api/helpers/accounts.md`, and `docs/guide/recipes/exporting.md` points to `docs/api/helpers/export/beancount.md` and notes checking `GET /helpers/problems?commit=<id>` before reporting from an export. Added matching pointers from the helper pages back to the recipes that use them.
- The API documentation, the schema's comments and the guide's recipes say what the server does where they didn't: `update-feed-line`'s `metadata` deletes a key given null; a read of a document's content and the exports have no `commit` field, the exports naming the commit in the file's name; a create with `ifAbsent` that finds a document, a statement or a balance assertion that differs is refused with what that kind's section gives in `data`; `strftime('%Y-%m-%dT%H:%M:%SZ', x, 'unixepoch')`, not `datetime`, reads an instant in the form a commit takes; a document attaches to a row of any table; `GET /export` holds every table, and the Beancount file leaves out checkpoints, statements and balance assertions too; `docs/guide/recipes/reconciling-statements.md` says that an account's standing reflects only whether its balance assertions are true, and their dates; and `docs/api.md` for this server says that statements, balance assertions and problems are here, that `POST /api/shutdown` answers with `exobooksVersion` as every answer does, and which requests are answered 503 while the books are migrated.
- "Showing your user the books" in the guide says to link to an account's statements, or to one statement, after you reconcile statements or record balances you checked, and to `/problems` when you leave a problem in the books or find one. `docs/guide/recipes/reconciling-statements.md` and `docs/guide/recipes/checked-balances.md` point to the same links where they say what to tell your user.
- "Statements" in `docs/api/core.md`, and `docs/guide/recipes/reconciling-statements.md`, say that a statement's two totals go by each item's sign, so a card's refunds and credits are in `positiveTotal` with its payments. When a statement prints its charges less its refunds, sum the two totals from its items, or leave both out and reconcile it on its two balances.
- "SQL: `POST /query`" in `docs/api/core.md` reads an instant as a commit takes it, with `strftime('%Y-%m-%dT%H:%M:%SZ', at, 'unixepoch')`, and says that `datetime(at, 'unixepoch')` gives a form that a commit refuses.
- `docs/guide/recipes/reconciling-statements.md` shows how to swap two lines between two reconciled statements in one commit.
- The Mercury recipe says which statement to put a card's autopay on across the June 2026 change to the PDFs, including the payment printed on both May's and June's statements. `GET /credit/{id}/statements` can leave months out.
- The guide's examples write a metadata key in kebab-case after its namespace, as the keys exobooks defines are: `mercury.transaction-id`, `mercury.account-id`, `bill.ap-line`, `books.time-zone`. The keys you have declared are yours and stay as they are.
- A new recipe, `docs/guide/recipes/reconciling-statements.md`, "Reconciling bank, card, and vendor statements": recording a statement and saying which lines it lists, when a balance can be recorded as checked, and what to do about a line no statement lists, a statement missing for good, a balance the bank restates, history that doesn't reach the first opening balance, and a vendor's statement.
- `docs/guide/recipes/checked-balances.md` rests a balance checked against a statement on the statement, with `basisStatementId`, and takes the figure to assert from the statement's bridge. "Feeds, and importing from them" in `docs/api/core.md`, and "When it happened, and when the bank posted it" in `docs/guide.md`, say that a line's statement is what says which period the bank posted it in, and that the feed is where to find the lines a statement lists.
- "Statement" in the documentation now means what an institution sends. A report is called an income statement, a balance sheet or a report.
- A new recipe, `docs/guide/recipes/checked-balances.md`: recording that an account agreed with its statement, a lender's letter or the system the books came from, which figure to assert for a card or a bank account, and what to do when a commit is refused because it would move a checked balance.
- The transfers part of `docs/guide/recipes/uncategorized-transactions.md` joins the two halves of a same-day transfer with `merge-transactions`, and the recipe says to put the bank's id on the bank account's line and not on the transaction, so that the id stays with the line through a merge.
- "What isn't known yet" in `docs/guide.md` says to put what isn't known under `Unknown` and not to guess, and a new recipe, `docs/guide/recipes/uncategorized-transactions.md`, has the accounts to make under it, how to match the two ends of a transfer that each account's feed brought, and how to book a difference with a statement.
- "When someone else may change the books while you work" in `docs/guide.md` says when to send `expectedHead`, and how to make every read of a task at one commit.
- "When it happened, and when the bank posted it" in `docs/guide.md` says which day a ledger line carries, how to compare the books with a statement, when to leave `transactedOn` null, how to manage a ledger's default time zone without storing one in the schema, why synthetic midnight timestamps (`00:00:00Z`) don't belong in `postedAt`/`transactedAt`, and what dating a line from the instant it posted costs: a bank account whose source gives instants no longer has its statement's closing balance as the books' balance on the statement's last day. The recipes on reconciling statements and on checked balances treat such an account as a card.
- The Mercury recipe dates card charges from `createdAt` and other transactions with a posting instant from `postedAt`, in the time zone you choose. A failed payment's return takes its instant from `failedAt`. Treasury transactions give a `canonicalDay` and no instant.
- "Pending transactions" in `docs/guide.md` says to keep a bank's pending transactions out of feeds and the ledger until they post, and why. The API documentation and the ledger schema's comments no longer give a pending charge as their example of a feed line that changes, or of a metadata key.
- "Scoping unique metadata keys" in `docs/guide.md` says how to name a key.
- `docs/guide.md` links to the section of the API documentation it refers to.
- Noted `account.description` in `docs/guide.md` under "What belongs in the books, and what belongs with you".
- `docs/guide.md` and "Metadata, and importing safely" in `docs/api/core.md` say when an import can be sent again after a timeout without recording anything twice. Every create must be able to find the row it made. In particular, `create-feed` with `ifAbsent` and no value for a unique metadata key makes another feed every time.

### Fixed

- **Large helper reads and query limits:** Filtered `GET /helpers/problems` reads and `GET /helpers/standings` / `GET /helpers/ledgers` summary reads are less likely to hit query limits on large books (`problems` filters in SQL; `standings` and `ledgers` aggregate counts in SQL). Requests that still exceed a query row, byte, value-size, or deadline limit now return 400 with `contextForAgents` guidance rather than failing 500 or returning partial results.
- **Account reference validation:** `update-statement`, `update-line`, `update-transaction`, `update-feed`, and `create-feed` now return 400 when given `ledgerId` without `accountId` or `accountFQN`, instead of silently ignoring `ledgerId`.
- **Reconciliation `ifAbsent` replays:** `create-statement` with `ifAbsent: true` now reports both `lines` and `discrepancyLineId` in `differs` when both differ on a reconciled statement, and `create-balance-assertion` with `ifAbsent: true` skips an exact replay whose retained `basisStatementId` was later un-reconciled (while still refusing new assertions on an un-reconciled statement).
- **UI snapshot consistency and mixed-currency lines:** UI pages now keep every read and document download on the single commit the page identifies, and mixed-currency account pages show each line's currency code beside its amount.
- `merge-transactions` tells two transactions' values for a metadata key apart as the books do, so a value that names its transaction can't be dropped as a duplicate of another: two objects with the same keys in different orders are two values, a conflict refused 400 with both in `conflicts` until `metadata` says which to keep, where before they were taken as one and the value of the transaction in `from` was lost, so an import that found that transaction by it recorded it again. An integer and the equal real, `1` and `1.0`, are one value, where before they were a conflict.
- A query that SQLite's tokenizer refuses, such as one with an unterminated `/*` comment or string, is answered 400 with the error and its `line` and `column` in the error's `data`, as other syntax errors are. One that began with such a comment was answered as a statement that isn't a `SELECT`. A query that quotes a name, as `sum("amount")` or `FROM "line"`, gets the same `contextForAgents` notes as one that writes it bare, and the hint on a plural table name covers `statements` and `balance_assertions`.
- **An undo can't leave a balance assertion resting on a statement of another account, currency or last day:** a `POST /commits/<id>/undo` of a commit that changed a statement's account, currency or `endsOn`, when a balance assertion has since come to rest on the statement, is refused 409 with `balance-assertion-off-its-statement` among its `conflicts`, as `update-statement` refuses the same change. Before, the undo was done, and left the assertion resting on a statement that didn't end on its day.
- An account's lines in the UI, at a month or a range of dates (`/accounts/<id>/2026-02`), start their running balance from the account's balance before the first day, so the Balance beside each line is the account's balance on that day. Before, it was the sum of the page's lines alone, beginning at zero, and a balance assertion shown among them could sit beside a balance that disagreed with it. The Balance column is shown only when the lines are all the account's, narrowed by dates at most: a page filtered by text, amount, facet or counterparty no longer has one. Two balance assertions with no line between them are shown in the order of the lines, and a page of an account's lines past their end shows none, where it showed every one.
- The UI's page "The books can't be shown", which says what the realm's API answered when it refused a read the page needed, is answered 503 where it was answered 502.
- **The documentation says what the server does:** the ledger schema's comments (`docs/schema.sql`) say that a commit or undo that would change figures a checkpoint covers is refused 409 unless overridden, as it has been since 0.24.0, that a document is found by its hash rather than its `name`, that a conversion is Beancount's `@@`, and that a feed line's `posted_on` is the day the institution posted it, which statement a line is on being `line.statement_id`; and the note on versions says that `POST /commits/<id>/undo` requires `exobooksVersion`, as `POST /commit` does.
- Starting the server no longer deletes files outside the work directory when `docs/guide`, or something in it, is a symbolic link to another directory: the link is removed and what it points to is left alone.
- UI pages at an earlier commit (`/at/<n>/...`) show that commit's ledgers: a ledger made after
  commit `n` is no longer among the ledgers such a page offers, and its own pages under `/at/<n>/`
  are answered 404. `/at/<n>/` goes to the first ledger's accounts at that commit, where before it
  went to the latest books.
- `GET /helpers/export/beancount` keeps a sub-account under its own parent when two sibling accounts' names become the same in Beancount's syntax, such as `Foo bar` and `Foo-bar`. The two are exported as `Foo-bar-<id>`, as before, and each one's sub-accounts now follow it: before, they were exported under a `Foo-bar` that was neither.
- A `HEAD` request is answered with the status and headers of the answer the server chose for it and no body, `Content-Length` giving that answer's length, except on a status that carries no body, such as `204` or `304`. The API's paths don't answer `HEAD`: `HEAD /api/status` is answered 404 where `GET /api/status` is 200, with no body and the 404's length.
- The UI's "Transacted" column, on a feed's lines (`/app/feeds/<id>`) and under "Imported from" on a transaction (`/app/transactions/<id>`), shows a feed line's `transacted_at` where its `transacted_on` is null, as a time with its zone in the browser's time zone (`2026-10-19 23:30:00 EDT`), where it was blank. A `transacted_on` is shown as before, a bare day, whether or not the feed line has a `transacted_at`.

## 0.24.0 (2026-12-03)

The jar is `exobooks-0.24.0.jar`. The numbers 0.19.0 to 0.23.6 have no jar: what they changed for
the ledger and UI is listed here. Books made with 0.6.0, 0.16.2, or 0.18.0 are migrated when this
version starts on them.

### Breaking

- A request that declares an `exobooksVersion` before 0.24.0, 0.18.0 included, is answered 409:
  0.24.0 breaks what came before.

### Added

- **Confirmable write warnings (`409` + `overrideWarnings`):** commits and undos (including `dryRun: true`) that change any account's net subtree total on any `(currency, date)` on or before a watched checkpoint's `throughDate` (checked against the watched checkpoints in place when the commit starts, netting line edits and account moves together) commit nothing and answer `409 Conflict` with `error.data.warnings` (each carrying `type`, `override`, `message`, and `data`). Resend with each warning's `override` object (`{"type": "checkpoint_changed", "checkpointId": <id>}`) in `overrideWarnings` and a non-blank `message` — or pass `overrideWarnings` proactively on planned backfills — to commit cleanly (`200 OK`, no `warnings` field) and record the triggered overrides as `overriddenWarnings` on the commit (`GET /commits`, `GET /commits/<id>`, and `GET /checkpoints/<id>`). Net-zero cleanups (such as collapsing a same-day clearing transfer, splitting a line on the same account, currency, and date, or moving offsetting sibling accounts together) and harmless edits stay silent.
- **Checkpoints** (`checkpoint` table, table ID 13): `create_checkpoint`, `update_checkpoint`, and `delete_checkpoint` mutations in `POST /commit` give any commit a human-readable name, with optional `ledgerId`, `throughDate`, `note`, and `metadata` (and accept attached documents via `attach_document`).
- `GET /checkpoints/<id>`, optionally `?commit=<id>`, returns the checkpoint (with its commit's `depth`), rolled-up account differences between the checkpoint's commit and the read commit, and the commits responsible in chronological order.
- Documents and attachments: `create_document`, `update_document`, `delete_document`, `attach_document` and `detach_document` store files (up to 16 MiB decoded, deduplicated by SHA-256) in the realm and attach them to any rows (`transaction`, `line`, `counterparty`, `link`, `account`, `ledger`, `checkpoint`, and the rest). `GET /api/documents/<docId>/content` (optionally `?commit=<id>`) downloads a document's raw bytes.
- Line links: `create_link`, `update_link`, `delete_link`, `link_lines` and `unlink_lines` group related lines — such as a bill's payable line and its payment lines, a receivable and its collections, a purchase and its refund, or split charges for one order — so open balances and settlements can be queried directly in SQL.
- `GET /ledgers/<id>/beancount`, optionally `?commit=<id>`, exports one ledger as a Beancount file (`text/plain; charset=utf-8`), with scalar metadata on accounts, currencies, transactions and lines (JSON object and array metadata omitted).

### Guide

- Added "Scoping unique metadata keys": comparing value-scoped ids (`<company-id>/Purchase.6`) and per-source key names (`qbo.<company>.id`, which also lets a shared counterparty carry ids from multiple companies without migrating an earlier import).
- Split the guide's recipes out of `docs/guide.md` into standalone pages under `docs/guide/recipes/` (`bills-and-invoices.md`, `filings-and-closes.md`, `matching-payees.md`, `exporting.md`, and `mercury.md`), leaving `docs/guide.md` with core principles, UI linking, and a table of contents linking to each recipe.
- Added "What belongs in the books, and what belongs with you": when to derive from SQL history, store row facts in `metadata`, or keep bookkeeping policies and workflows in the agent's own memory or workspace.
- Added "Matching feed lines to counterparties": an example SQL pattern for deriving repeat bank payees from linked `feed_line` history, plus pitfalls like shared payment rails and noisy store/order descriptors.
- Added "Checkpoints": use cases (tax returns, audited financial statements, lender/board packages, partner distributions, and plain commit bookmarks without `throughDate`) and how to use `GET /checkpoints/<id>` for opening-balance bridges.
- A part on documents, links, bills and invoices: when to track vendor invoices through `Liabilities:Accounts-Payable` with `link` vs. cash-basis `document` metadata, SQL queries for open bills and billed-vs.-paid tables, cash-basis attribution across year-end, and other patterns with `link`.
- Added "Exporting and backups": when to use SQLite (`GET /export`) vs. Beancount (`GET /ledgers/<id>/beancount`), and to write exports straight to a file.

### Fixed

- A `create_*` mutation with `ifAbsent: true` whose unique metadata matches an existing row in another structural scope is now refused 400 (with `table`, `rowId`, and the row's scope in `data`) instead of silently skipping and binding tempids to another ledger's row: accounts, transactions, lines, feeds (when given an account, including when the matched feed has no account yet), checkpoints (including ledger-scoped vs. realm-level), and links (when given lines) in another ledger; feed lines in another feed; and ledgers with a different name. Same-scope retries still skip as before.
- Transactions must balance to zero per ledger and currency (not only across the transaction as a whole), enforced on `create_transaction`, `update_transaction`, `update_line` and undo.
- The five root accounts (`Assets`, `Liabilities`, `Equity`, `Income`, `Expenses`) are created as placeholders (`is_placeholder = 1`), can't be made non-placeholders, and can't hold lines. Books made before are migrated when this version starts on them, and their roots' `is_placeholder` becomes 1.
- The UI answers 404 for a report's link with anything after its dates and unit, such as
  `/ui/ledgers/1/income/2026/months/missing`, which went to the report without it.
- A link to one of the pages you can link to, written under `/ui/at/<commit>/` with leading zeros in
  the commit number, as in `/ui/at/003/ledgers/1/lines`, goes to the link without them.
- Filtering a list of lines keeps the order it was in.
- The UI's `text/<words>` filter of a list of lines finds `%` and `_` in memos as the characters they
  are, as it does in counterparties' names and accounts' paths: `text/50%25` finds the memos that
  hold `50%`. Before, they stood for any characters, so that `text/%25` listed every line.
- `create_metadata_key` takes `id`, a tempid, as every other mutation that creates a row does, and
  the answer's `ids` gives the key's id. Before, it was refused 400 with "Unknown field".
- The server refuses to start with an option it doesn't know, an option without its value, or a
  `--port` that isn't a number from 0 to 65535, and says which. Before, it ignored the first two and
  started on its defaults, and failed on the port with a Java error.
- A create with `ifAbsent` whose metadata gives values for several unique keys, of which some name
  a row and some name none, is refused 400, as the documentation says. Before, it was skipped as
  already there, and the values that named no row were not kept.
- A mutation that names an account by `accountId` and also gives a `ledgerId` is refused 400 unless
  the account is in that ledger. Before, the `ledgerId` was ignored, so a request naming another
  ledger, or one that doesn't exist, changed or deleted the account anyway.
- An undo that would leave a checkpoint with a `ledger_id` whose ledger did not exist at its
  `commit_id` is refused 409, with the conflict reason `checkpoint-ledger-not-at-commit`, as
  `create_checkpoint` and `update_checkpoint` refuse one.

## 0.18.0 (2026-11-24)

The jar is `exobooks-0.18.0.jar`. The numbers 0.17.0 and 0.17.1 have no jar: they changed only the
hosted version at exobooks.ai.

### Breaking

- The API is under `/api`: the realm's API at `http://127.0.0.1:8420/api`, so that `POST /commit` is
  `POST http://127.0.0.1:8420/api/commit`, and the server's own calls are `GET /api/status`, which was
  `GET /`, and `POST /api/shutdown`. The old paths answer 404.

### Added

- exobooks' UI, for a person to read the books in a browser, at `http://127.0.0.1:8420/ui/`, which `/`
  goes to. `POST /api/ui` gives its address, for you to give your user links into it: the API
  documentation, under "Links to the UI", says which pages you can link to.

### Guide

- A part on showing your user the books: when a link to the UI is worth giving.

## 0.16.2 (2026-11-24)

The jar is `exobooks-0.16.2.jar`. The numbers 0.7.0 to 0.16.1 have no jar: what they changed is
listed here. Books made with 0.6.0 are migrated when this version starts on them.

### Breaking

- A ledger's name, and a counterparty's, is unique in the realm: `create_ledger`,
  `create_counterparty` and `update_counterparty` refuse a name another has. In a realm that had two
  or more with the same name, one keeps it and the others' names end with their ids: `"Sam (3)"`.
- The `currency` table's column `name` is now `description`, and `create_currency`'s field `name`
  is `description`.
- Every amount in an answer is in its shortest form, with no trailing zeros: `"2400"`,
  `"-312.5"`, `"0.125"`, where it was `"2400.00"` and `"-312.50"`. This holds for `POST /query`,
  the totals of `GET /ledgers/<id>/accounts`, and the amounts in errors.
- `bigdec_round` rounds half away from zero, as SQLite's `round` does: `bigdec_round(bigdec('2.5'))`
  is 3, where it was 2.
- Balance assertions are gone: the mutations `create_balance_assertion` and
  `delete_balance_assertion`, the table `balance_assertion`, `balanceAssertion` as a `table` of
  `set_metadata`, and the check of every commit and undo against them, which refused one with
  `failingAssertions`. A realm's balance assertions, and their metadata, are dropped when it is
  migrated, and its history no longer has them.
- A request that declares an `exobooksVersion` before 0.13.0, 0.6.0 included, is answered 409:
  0.7.0, 0.12.0 and 0.13.0 each broke what came before.

### Added

- The docs of this version in the work directory, written on every start: `docs/api.md`, this
  server's API documentation; `docs/guide.md`, a guide to keeping books well with the API, such as
  how to import from a particular bank; `docs/changelog.md`, this file; and `docs/schema.sql`, the
  ledger schema. The work directory's `README.md` points to them.

- Feeds and feed lines: a feed is a source of transaction data for one account, such as a bank
  account or a CSV of a card's statements, and its feed lines are the records it gives, each with a
  date, an amount, a memo and the source's record as JSON. `create_feed`, `update_feed`,
  `delete_feed`, `create_feed_line`, `update_feed_line` and `delete_feed_line` write them, and a
  feed line can be marked excluded, with a note. `link_feed_line` records that a ledger line was
  imported from a feed line, and `unlink_feed_line` undoes it; a feed line that is imported can't
  be deleted. The tables are `feed`, `feed_line` and `line_feed_line`. A feed's `displayName`
  need not be unique, so `create_feed` with `ifAbsent` finds a feed only by a unique key's value in
  its metadata, and with none creates one.
- `GET /commits` lists the realm's commits, latest first, with each one's time and message.
  `GET /commits/<id>` says what one commit changed, row by row. `POST /commits/<id>/undo` undoes a
  commit with a new commit, and answers 409 with the conflicts if later commits stand in its way.
- `POST /query` takes bigdecs, the type of amounts, as exact decimal numbers: `sum(amount)`,
  `amount * 1.1`, `amount > 100.50` and the like work without `bigdec_` functions. The server
  rewrites the query to call them, and an `EXPLAIN` answer gives the rewritten statement as
  `rewritten`. A computed amount named with `AS` comes back as decimal text, not a BLOB. Using as a
  bigdec what can't be one, such as a string, a `?` or a floating-point number, is answered 400
  with what to write instead, as `bigdec(?)`. `bigdec(?)` takes a string or an integer from
  `params`, and refuses a JSON number with a decimal point or an exponent.
- `bigdec_text(x, n)` writes a bigdec rounded to `n` decimal places, with exactly `n`.

### Fixed

- `update_transaction` takes a line's tempid as a line's `lineId`, as every other field that takes
  an id does. Before, a tempid that an earlier mutation in the same commit gave a line, such as the
  `create_transaction` before it, was refused 400 with "lineId isn't a line of the transaction".

### Guide

- Mercury: if your user banks at Mercury, read Mercury's own API with a read-only token the user
  makes, and write what it gives as feed lines, its failed payments and cardholders included; and
  how to use its statements.

## 0.6.0 (2026-11-18)

The jar is `exobooks-0.6.0.jar`. The numbers 0.3.0 to 0.5.1 have no jar: they went to the hosted
version at exobooks.ai.

Books made with 0.2.0 or earlier can't be opened: start this version on a new data directory.
From this version on, a newer version migrates the books it finds.

### Breaking

- `POST /commit` requires `exobooksVersion`, the version of exobooks the request was written
  against. Without it the request is answered 400. A request written against a version that a
  later one has broken is answered 409 and changes nothing, and the error's `data` gives
  `changes`, where to read what has changed, and `serverVersion`.
- `error` in an error's answer is an object, not a sentence: `message` is the sentence, and
  `data` an object of the values the error concerns, which are no longer written into the
  sentence. A refused commit's `mutation` and `failingAssertions` are in `error`'s `data`, not
  beside `error`. A refused mutation's sentence no longer begins with its type, and one about a
  transaction's line gives the line's position in `data` as `line`. An error from SQLite gives
  SQLite's message in `data` as `sqlite`.

### Added

- `POST /query` answers read-only SQL on the books, at the latest commit or an earlier one.
  It takes `exobooksVersion`, and refuses as `POST /commit` does.
- `GET /export`, optionally `?commit=<id>`, gives the books as an SQLite file.
- `POST /commit` takes `message`, kept with the commit, and `dryRun`, which checks everything
  and commits nothing.
- Mutations that change and delete: `update_account`, `delete_account`, `update_transaction`,
  `update_line` and `delete_transaction`.
- Counterparties: `create_counterparty`, `update_counterparty` and `delete_counterparty`, and
  `counterpartyId` on a line.
- Metadata: `create_metadata_key`, `update_metadata_key` and `set_metadata`, and `metadata` on
  what a mutation creates. A key declared `unique` has at most one row with each value.
- Balance assertions: `create_balance_assertion` and `delete_balance_assertion`. A commit that
  would break an assertion is refused, with `failingAssertions` in the error's `data`.
- `create_account` takes `parentId`, `openedOn`, `closedOn` and `placeholder`. A line can't be
  on a placeholder, or dated outside its account's opening and closing dates.
- A transaction's lines can have tempids.
- `GET /ledgers/<id>/accounts` gives each account's `id`, `parentId` and `placeholder`, and
  `openedOn` and `closedOn` if it has them.
- `exobooksVersion` in every JSON object answered, saying which version answered.
- `contextForAgents` on any answer: short notes about what the request may have got wrong, or
  what to know about the answer.
- The start line `Serving on http://127.0.0.1:<port>` adds how long the server took to start,
  `, started in <n> ms`.
- Migrations. A version of exobooks whose database schema is newer than the books' migrates
  them when it starts, while the server answers. Until it's done, `realm` in the answer to
  `GET /` has `"migrating": {"from": <n>, "to": <n>}`, the schema versions, the start line
  `Opened the realm in <path>, <n> commits` adds `; migrating it from schema version <n> to
  <n>, and until that's done its API answers 503`, and every request other than `GET /` and
  `POST /shutdown` is answered 503 with `migrating` in the error's `data`. Commit ids stay the
  same, so a read at a commit made before the migration still works. The books in the earlier
  schema are left on disk as they were. If the migration fails, `realm` in the answer to
  `GET /` has `error`, and the other requests are answered 500 with it.
- The data directory has a `README.md`, which the server writes each time it starts. It says
  that the books are read and changed through the API and not through the files there, gives
  the version and address of the server that last started on the directory, and says what
  each file is. No file in the directory opens with `sqlite3` or another tool.
- `"ifAbsent": true` on any `create_*` mutation makes it safe to send again: if the row it
  would create exists, the mutation does nothing, its tempid names the row that exists, and
  `skipped` in the answer lists its position; if nothing changed at all, no commit is made
  and the answer has `"unchanged": true`. The row that exists is the one the create's
  unique metadata values name, when it gives a value for a unique key, or else the one with
  its natural key: a currency with its code, a metadata key with its name, an account with
  its path in its ledger, a ledger or a counterparty with its name, a balance assertion with
  its account, currency, date and amount. A natural key that names more than one row is
  refused, as is a metadata key that exists but differs in being unique, and a transaction
  with `ifAbsent` but no value for a unique key, in its metadata or a line's.

### Changed

- The books are stored in a new form, so that commits keep their ids through migrations.
  This version can't open books made with 0.2.0 or 0.1.0: it says so and exits with status 1,
  and the fix is a new data directory. Books whose schema is newer than this version's, or
  not one of its versions at all, are refused the same way. Before, a database of another
  schema was refused with a list of the tables and indexes that differ.

### Fixed

- `POST /commit` answers a request with a query parameter 400, naming the parameter. Before,
  the parameter was ignored, so `POST /commit?dryRun=true` committed.

## 0.2.0 (2026-11-04)

The jar is `exobooks-0.2.0.jar`. Books made with 0.1.0 open as they are.

### Added

- Reads at an earlier commit. `GET /ledgers` and `GET /ledgers/<id>/accounts` take
  `?commit=<id>` and answer from the books as they were when that commit was made; on the
  chart of accounts it combines with `asOf`. A commit id that isn't a UUID is refused (400),
  and one that names no commit is answered 404.
- `POST /shutdown`, sent as `Content-Type: application/json` like any `POST`, answers
  `{"stopping": true}` and then stops the server, which exits with status 0. Without that
  content type it is refused (415), so a web page open in a browser can't stop the server.
- While a server runs, its process id is in `server.pid` in the data directory. The file is
  deleted when the server stops, by `POST /shutdown` or by a signal such as `kill`.

### Changed

- The answers to `GET /ledgers` and `GET /ledgers/<id>/accounts` now begin with `commit`, the
  id of the commit that was read, so the same state can be read again later. The rest of each
  answer is as before.
- `GET /ledgers` refuses a query parameter other than `commit` (400).
- One server runs on a data directory at a time. Before, a second server started on the same
  directory would open the same books, and two could write to them at once. Now the second
  start is refused, says which process has the directory, and exits with status 1. This is
  an operating system lock, not the presence of `server.pid`, so a file left behind by a
  server that was killed doesn't block the next start.
- A port that is already in use is refused with a message that says so and suggests
  `--port`, and status 1. Before, it was a Java stack trace.

## 0.1.0 (2026-11-04)

The first release of the local server: `java -jar exobooks-0.1.0.jar` starts it and keeps
running. Before this there was only `exobooks.jar`, a compatibility check that printed
`hello world` and exited (release `hello-0.1.0`); that check is gone.

### The server

- Runs on Java 26 and serves an HTTP API on `127.0.0.1`, port 8420. `--port <port>` changes
  the port. There is no authentication.
- Keeps the books in a versioned SQLite database in `exobooks-data`, in the directory it was
  started from. `--dir <directory>` puts them somewhere else. The directory is created if it
  doesn't exist. The server makes no network calls.
- Prints three lines on start: `exobooks 0.1.0`; then `Created a new realm in <path>` or
  `Opened the realm in <path>, <n> commits`, with the absolute path; then
  `Serving on http://127.0.0.1:<port>`.
- Refuses to start on a directory whose database was made with a different schema, and says
  which tables and indexes differ. There are no migrations yet: the fix is a new directory.
- Refuses a request whose `Host` isn't localhost or a loopback address (403), and a `POST`
  whose body isn't sent as `application/json` (415), so a web page open in a browser can't
  use the server.
- Any other path is answered 404, `{"error": ...}`.

### Writing

- `POST /commit` with `{"mutations": [...]}` applies the whole list as one commit, in order.
  The answer is `{"commit": <id>, "depth": <n>, "ids": {<tempid>: <id>}}`. A commit id is a
  UUID; `depth` counts the commits made so far.
- Mutation types: `create_currency` (`code`, optional `name`), `create_ledger` (`name`; also
  makes the root accounts `Assets`, `Liabilities`, `Equity`, `Income` and `Expenses`),
  `create_account` (`ledgerId`, `parentFQN`, `name`), and `create_transaction` (optional
  `memo`, and `lines`).
- A line has `ledgerId`, `accountFQN`, `amount`, `currency` and `date`, and optionally `at`
  and `memo`. The lines of a transaction must sum to zero in each currency. They may be in
  different ledgers.
- Accounts are named by path from a root, joined with colons (`Expenses:Software:Hosting`).
  A name can't contain a colon, and two accounts under one parent can't share a name.
- Amounts are JSON strings holding a plain decimal, positive a debit, with up to 64 digits on
  each side of the point. They are exact: nothing is rounded.
- `date` is `YYYY-MM-DD`. `at` is ISO 8601 with a zone.
- Tempids: a mutation that creates something may carry `"id": "<string>"`, and later
  mutations in the same request may use that string where an id goes. A string is always a
  tempid and a real id is always an integer. `ids` in the answer maps each tempid to the id
  assigned.
- A request that can't be applied changes nothing and is answered 400 with `error` and
  `mutation`, the position (from 0) of the mutation at fault. Unknown mutation types and
  unknown fields are refused.

### Reading

- `GET /` answers `{"service": "exobooks-local", "version": ..., "realm": {"head": <commit
  id>, "depth": <n>}}`.
- `GET /ledgers` lists every ledger, `{"ledgers": [{"id": ..., "name": ...}]}`, in id order.
- `GET /ledgers/<id>/accounts` is the chart of accounts: every account of the ledger in tree
  order as `{"fqn": ..., "totals": {<currency code>: <amount>}}`. An account's totals include
  its sub-accounts. Amounts come back as strings with at least two decimal places.
  `?asOf=YYYY-MM-DD` counts only lines dated on or before that day. Any other query parameter
  is refused (400), and a ledger that doesn't exist is answered 404.

### Not there yet

- Nothing can be changed or deleted once written: every mutation creates.
- History is recorded with every commit, but there is no call to read it, to read the books
  as of an earlier commit, or to back a commit out.
- No reads other than the two above: no list of transactions or lines.
- No conversions between currencies, counterparties, tags or metadata.
