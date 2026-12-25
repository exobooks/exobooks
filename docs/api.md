# exobooks API: the local server

> **Version 0.69.0** · [changelog](changelog.md)

exobooks is a ledger system of record for bookkeeping agents: the books live in exobooks, a double-entry ledger with any number of ledgers and commodities and a history of every change, and the bookkeeping intelligence is your own AI agent, working the books from outside through this HTTP API. This server runs on the user's own machine and keeps the books on its disk. It makes no network calls.

This is the whole documentation of exobooks 0.69.0, the version of the server that wrote it. The server writes its docs into the `docs/` directory of its work directory each time it starts, so they always describe the server that last ran there:

| File | What it is |
|---|---|
| `api.md` | This documentation: how the server is run and reached, what the books are, and how any call is made. |
| `api/core.md` | The core: the calls you couldn't do without, and what each does. Read it before you make a call. |
| `api/helpers.md`, `api/helpers/` | The helpers: optional calls made from the core's. `api/helpers.md` lists them, and each has a page under `api/helpers/` that says what it takes, what it answers and what it is made of. |
| `guide.md`, `guide/recipes/` | How to keep books with exobooks: core principles, UI linking, and a table of contents linking to standalone recipe pages under `guide/recipes/` (bookkeeping tasks and particular banks). |
| `schema.sql` | The ledger schema, with comments on what each table and column means. |
| `changelog.md` | What changed in each version. |

**Scan `guide.md` and read the linked recipe for a task before you start it**, such as tracking bills or importing transactions from a user's bank. The guide is advice, and this documentation is what you can rely on.

**Status: early.** You can record and correct ledgers, accounts, transactions, counterparties, facets, metadata, feeds and their lines, documents and attachments, line links, checkpoints, statements and balance assertions; read the books with SQL at HEAD or any earlier commit, and list problems; list history and undo commits; export SQLite or Beancount; and link your user to the read-only UI. Commodities can't be changed or deleted once made, and ledgers can't be deleted. Everything here will change; the changelog says how.

## Starting and stopping the server

```sh
java -jar exobooks-0.69.0.jar [--dir <work directory>] [--port <port>]
```

This command does not return: the server runs until it is stopped. Start it as a background process and leave it running while you work. It prints four lines on standard output (Java may print notices of its own before them, on standard error):

```
exobooks 0.69.0
Created a new realm in /path/to/exobooks-data
Logging to: /path/to/exobooks-data/log
Serving on http://127.0.0.1:8420, started in 563 ms
```

- The first line is the version of the jar, which is also in its file name.
- A **realm** holds all of the books, in the **work directory**: `--dir`, or `exobooks-data` in the directory the server was started from, created if missing. Started on a directory that has books, the server prints `Opened the realm in ..., 12 commits` instead. If it says `Created a new realm` when you expected existing books, it was started on the wrong directory.
- What goes wrong in the server is logged in `log/` in the work directory, a file for each day (UTC) with one EDN map per line, and not printed. A request answered 500 is there with its exception.
- `--port` changes the port, 8420 by default.
- One server runs on a work directory at a time. It holds a lock on `server.pid` there, which has its process id while it runs and is deleted when it stops. A second start on the directory is refused and names that process. A `server.pid` left by a server that was killed doesn't block the next start.
- A start is refused, too, if the port is taken. A refused start says why and exits with status 1.
- Books made by a version with an earlier schema are migrated when the server starts, while it answers. Until that is done, `realm` in the answer to `GET /api/status` has `"migrating": {"from": <n>, "to": <n>}`, the schema versions, and every request under `/api/` or `/app/` is answered 503, with `{"error": {"message": ..., "data": {"migrating": {"from": <n>, "to": <n>}, "retryAfterSeconds": 2}}}` and a `Retry-After` header, and is to be sent again after that many seconds, but `GET /api/status`, `POST /api/shutdown` and `POST /api/app`, which are answered as ever; `GET /` still sends a browser to `/app/`, and a path outside `/api/` and `/app/` is still answered 404. Commit ids stay the same.
- Books this version can't open, made by a later version or by exobooks 0.2.0 or earlier, make the server say so and exit with status 1. Start it on a new directory, or, for a later version's books, use that version.

`GET /api/status` says the server is up, its version, and the realm's latest commit (`head`) and the number of commits made so far (`depth`):

```sh
curl -s http://127.0.0.1:8420/api/status
```

```json
{"service": "exobooks-local", "version": "0.69.0", "realm": {"head": "f770c3cc-77ef-43da-93d3-653fe08a3055", "depth": 0}, "exobooksVersion": "0.69.0"}
```

To stop it:

```sh
curl -s -X POST http://127.0.0.1:8420/api/shutdown -H 'Content-Type: application/json'
```

It answers `{"stopping": true, "exobooksVersion": "0.69.0"}` and exits. Ending the process with `kill` stops it cleanly too.

## The realm's address

The server has one realm, and the realm's API, which the rest of this document and the documents under it describe, is under `/api` at the server's address, `http://127.0.0.1:8420/api` (with the port it was started on). Its paths are under that address: `POST /commit` is `POST http://127.0.0.1:8420/api/commit`.

The server listens on 127.0.0.1 only and has no authentication. So that a web page open in a browser on the same machine can't use it, a request whose `Host` header isn't `localhost` or a loopback address is answered 403, and a `POST` whose body isn't sent as `Content-Type: application/json` is answered 415, `POST /api/shutdown` included. A path the server doesn't have is answered 404.

## Versions, and what has changed

exobooks has a version number, `major.minor.patch`, for everything you can depend on: the API's paths, fields, status codes and mutations, the ledger schema and its SQL functions, the rules a request is checked against, and whether existing books still open. The wording of errors and the notes in `contextForAgents` can change in any version.

A new major version may break what came before, a minor version adds to it, and a patch fixes a bug. While the major version is 0, a minor version may also break what came before, and its entry in the changelog says so under `### Breaking`.

The server prints its version on startup and returns it in `GET /api/status` and `exobooksVersion` on every JSON response. Send `exobooksVersion` in the body of `POST /commit` and `POST /commits/<id>/undo` (required) and optionally `POST /query`; a version broken by a later release is answered 409 without modifying the books.

`changelog.md`, beside this file, says what changed in each version up to this one, newest first. If you keep notes between sessions, record the version you last read, and when the server gives a newer one, read what changed: a workaround in your notes may no longer be needed. New versions are released at https://github.com/exobooks/exobooks/releases.

## The books

A **realm** holds books: any number of ledgers, and the history of every change to them.

- A **ledger** is one set of books: a company, a person, a household. Its name is unique in the realm.
- Each ledger has a tree of **accounts** under six roots that come with it: `Assets`, `Liabilities`, `Equity`, `Income`, `Expenses` and `Unknown`, whose accounts hold the other side of what isn't known yet (below). An account is named by its path from the root, joined with colons (`Assets:Checking`, `Expenses:Software:Hosting`), or by its numeric id. A name can't contain a colon. An account can be a *placeholder*, which holds sub-accounts but no lines, can have an opening and a closing date, outside which it holds no lines, and can have a *description* saying what belongs in it. The six roots are always placeholders and can't be renamed, moved or deleted.
- A **commodity** is what an amount is a quantity of: a currency such as `USD`, shares such as `NVDA`, or anything else an account keeps count of. It is named by its code, and may have a description, such as `US dollar`. It has to be created before it is used.
- A **transaction** is a memo and one or more **lines**. A line puts an amount of one commodity into one account on one date, and may name a **counterparty** (a vendor, a customer, anyone on the other side, its name unique in the realm) and carry a memo of its own. A transaction has no date of its own: each line has one.
- **Facets** are hierarchical accounting dimensions and labels (`Department:Engineering`, `Tag:NeedsReview`); exclusive — at most one facet per root tree on a row — by default unless the root sets `multivalued: true`. Facets are realm-wide and can be assigned to any row, with no implicit inheritance from a transaction to its lines.
- **Metadata** is key-value information on any row: an invoice number, another system's id for the row, a note. A key is declared before it is used, and a key declared *unique* has at most one row with each value across the whole realm.
- A **feed** is a source of transaction data for one account, such as a bank account or a card, and its **feed lines** are the records it gives, which are imported into the books as lines of transactions (in the core's documentation, under "Feeds, and importing from them").
- A **document** is a file kept with the books — an invoice, a receipt, a bank statement, a closing statement, a filed return — stored once by its SHA-256 hash and attached to any rows (transactions, lines, counterparties, links, and the rest).
- A **link** is a group of related lines: a bill's payable line and its payment lines, a receivable and its collections, a purchase and its refund, two charges for one order, or an accrual and its settlement.
- Every change is a **commit**: a batch of changes applied together and added to a history that is never overwritten. The books can be read as they were at any commit.
- A **checkpoint** gives a commit a human-readable name (such as a filed tax return, an audited balance sheet, or a pre-cleanup save point), optionally scoped to a ledger and a `throughDate` so later figure-changing commits through that day require an explicit warning override and can be compared against the checkpoint.
- A **statement** is what an institution says about one account, with its sub-accounts, in one commodity, for a period: the balances it opens and closes at, and often the totals in and out. It is recorded when its document arrives, and is *reconciled* when the books' lines that it lists are put on it and account for its whole movement. Once it is reconciled, a write that would change it needs an explicit warning override (in the core's documentation, under "Statements").
- A **balance assertion** says that an account, with its sub-accounts, held an amount of a commodity at the end of a day, and where the figure came from: the statement it rests on, a lender's letter, the system the books were imported from. While the books agree with it, a write that would stop them agreeing needs an explicit warning override. When they don't agree, the assertion is **untrue**: the answers that read or write the books count the untrue ones, none of them refuses a write, and the helper `GET /helpers/problems` lists them (in the core's documentation, under "Balance assertions").

**Positive is a debit, negative is a credit**, and the lines of a transaction sum to zero in each ledger, commodity and date. A transfer spanning multiple dates uses a clearing account so each date balances on its own.

**`Unknown` is for what isn't known yet.** A transaction needs every one of its sides, and one of them is often not known when the rest is: the category of a charge that a bank's feed gives, the other end of a transfer, the reason a statement and the books differ. That side goes in an account you make under `Unknown`, such as `Unknown:Uncategorized`, and is moved to the account it belongs in, with `update-line`, once that is known. So the lines under `Unknown` are what is left to resolve, each of them one thing, whatever they sum to: a line of +5 and one of -5 are two things to resolve. The books balance only with `Unknown` counted: a balance sheet has it as a section of its own. In every other way its accounts are made, written to and read as any others are.

Amounts are JSON strings holding a plain decimal, never JSON numbers: `"8500.00"`, `"-312.58"`. They are exact, with as many decimal places as they need. An answer gives an amount in its shortest form, with no trailing zeros: `"8500"`, `"-312.5"`, `"0.125"`. Formatting it for display, such as to two decimal places, is up to the client. Dates are `YYYY-MM-DD`: calendar days, with no time of day and no time zone. An instant, given where the exact time is known, is ISO 8601 with a zone: `"2026-07-14T09:30:00Z"`. A field that holds a day is named `date` or ends in `On` (`postedOn`) or in `Date` (`throughDate`, `assertedThroughDate`), and one that holds an instant is named `at` or ends in `At` (`postedAt`). Core calls never work out a day from an instant, and neither do readers: which day an instant falls on depends on a time zone, so whoever writes a row gives the day, and the instant with it if there is one (the write helper `import-feed-lines` converts instants to dates only when given an explicit `timeZone`). Where the source of a ledger line gives only an instant, the line's day is that instant's day in a time zone its writer chooses.

## Calling the realm's API

The API has a core and helpers. The **core** is the calls you couldn't do without: `POST /commit`, which makes every change to the books, and the few that read them, of which `POST /query` answers any question in SQL, about the tables of the ledger schema ([`schema.sql`](schema.sql), beside this document). [`api/core.md`](api/core.md) describes each of them. A **helper** is a call you could do without, made of calls of the core and nothing else: a read under `GET /helpers/<name>`, or a write as a mutation type in `POST /commit`. [`api/helpers.md`](api/helpers.md) lists them, and each has a page under `api/helpers/` that describes it and gives what it is made of, so you can call it or send its queries and core mutations yourself. What this section says of calling the API holds for both.

Every path, the core's and the helpers', is relative to the realm's own address. Bodies are JSON, sent as `Content-Type: application/json`; a body sent otherwise is answered 415. Unknown fields and query parameters are errors, so a misspelled one is reported rather than ignored.

The case of a name says what kind of thing it is. A key of a JSON object and a query parameter are camelCase: `accountId`, `?asOf`. A field that ends in `Count` holds a number, and one that ends in `Counts` an object from what is counted to its count, as `problemCounts` is. A value this API defines is kebab-case: a mutation's `type`, a warning's or a problem's `type`, a `reason`. A table or a column is named as the schema has it, in snake_case, wherever it appears: in a query, in the rows of a commit's `changes` and an undo's `conflicts`, and as the `table` a mutation names a row by. So one name can appear in three cases: `balance_assertion` is the table, `balanceAssertionId` a key, and `create-balance-assertion` a mutation. A metadata key's name is the same string wherever it appears, kebab-case after its namespace, as a key of `metadata` too: `"metadata": {"exobooks.plaid.transaction-id": "tx_91"}`.

An error is answered with a JSON object holding `error`, an object with `message`, a sentence saying what is wrong, and `data`, an object of the values it concerns, such as the field, the value sent, or the row at fault. The values are in `data` and not in the sentence, so read them from there:

```json
{"error": {"message": "Unknown query parameter", "data": {"parameter": "dryRun", "parameters": []}}}
```

`data` is left out when there are no values to give. Which fields it has depends on the error; those the documentation names, such as `mutation` on a refused commit, are part of the API, and the others are there to help and may change, as the sentences may.

Every JSON object the server answers carries `exobooksVersion`, the version of exobooks that answered.

Any answer, an error included, may carry `contextForAgents`: a list of short notes about what the request may have got wrong, or what to know about the answer, each saying what to do instead. Read them. They are how the server points out a query that runs but means something other than what was probably intended.

## Links to the UI

exobooks has a read-only UI for viewing books; you can link your user directly to views of it (see "Showing your user the books", in the guide).

`POST /app`, with `{}`, gives the address to put a page's path after, `url`, and from a server whose UI asks your user to sign in, `signinUrl`, the same signed in, and `expiresAt`. The free local server's UI answers only its own machine and asks nobody to sign in:

```json
{"url": "http://127.0.0.1:8420/app"}
```

A server that asks your user to sign in answers with all three:

```json
{"url": "https://books.example/app/realm/<id>", "signinUrl": "https://books.example/app/s/k3J9xQ2mP7aZ", "expiresAt": "..."}
```

A link is a page's path, from the table below, after `signinUrl` when the answer has one, and after `url` when it doesn't: `http://127.0.0.1:8420/app/accounts/42/2026-10`, or `https://books.example/app/s/k3J9xQ2mP7aZ/accounts/42/2026-10`. `signinUrl` signs your user's browser in, to read only. It works until `expiresAt`, any number of times, so make one link after another from it, but call `POST /app` again for each reply of yours that has links, and never reuse an older one. The UI can't change the books: changes go through you.

Write a link from the paths below and nothing else: they are part of this API, and they go on working. Rows are named by their ids, never their names.

| Path | What it shows |
|---|---|
| `/commits/<n>` | What commit number `n` changed, `depth` in `GET /commits` and in a commit's answer. |
| `/changes/<n>..<m>` | What commits `n` to `m` changed, both included: what you did in a session, for your user to review. |
| `/transactions/<id>` | One transaction: its lines, its facets and its lines' facets, its metadata, the documents attached to it and to its lines, and the feed lines it was imported from. |
| `/accounts/<id>`, `/counterparties/<id>`, `/transactions/<id>,<id>,...`, `/ledgers/<id>/lines` | A list of lines: an account's (its sub-accounts' included), a counterparty's, some transactions', or a ledger's, followed by any of the filters below. |
| `/ledgers/<id>/accounts`, `/ledgers/<id>/income`, `/ledgers/<id>/balances` | The chart of accounts, the income statement and the balance sheet, followed by dates, then `months`, `quarters` or `years`, either or both: `/ledgers/1/income/2026/quarters`. Both reports show what is under `Unknown` as a section of its own. |
| `/feeds/<id>` | A feed's lines, and with `/unimported`, `/imported` or `/excluded` after it, those alone. |
| `/statements/<id>` | One statement: its figures beside what the lines on it come to, those lines, its document, the balance assertions that rest on it, the statement before it, and its bridge. |
| `/accounts/<id>/statements` | The statements of an account and of the accounts beneath it, the latest first, each with its figures, its document, whether it is reconciled, and from its bridge the books' balance on its last day and what is left unexplained. It takes no filters. |
| `/problems` | The books' problems: each balance assertion that isn't true, with its account, its day, the amount asserted, what the books have, the difference and where the asserted figure came from; each line that no statement lists where one should; and each reconciled statement whose bridge leaves something unexplained. |

The filters of a list of lines follow its path, in any number, each once: dates as they are, `2026`, `2026-10`, `2026-10-05` or a range with both ends included, `2026-01..2026-03`, either end left out to leave it open; `over/<amount>` and `under/<amount>`, which compare a line's amount whatever its sign; `account/<id>` (its sub-accounts' included), `counterparty/<id>`, `facet/<id>` (its sub-facets' included, matching line facets only) and `text/<words>`, which looks in memos, counterparties' names and accounts' paths; and `marked/<transaction id>,...`, which marks those transactions' lines among the rest. Percent-encode text: `text/web%20hosting`. So `/accounts/42/2026-10/over/1000/marked/317,318` is account 42's lines in October 2026 over 1,000, with transactions 317 and 318 marked. `statements` is not a filter: `/accounts/42/statements` is the account's statements, and not a list of lines.

Any of the paths after `/at/<n>`, `/at/12/ledgers/1/balances`, shows the books as they were at commit number `n` (`depth` from `GET /commits/<id>`). Without `/at/<n>`, a page shows the books at HEAD when opened.

The UI says where the books stand on pages you didn't link to as well. While the books have a problem, every page says how many they have and links to `/problems`, and a ledger that has one is marked where the ledgers are listed. On the chart of accounts, the income statement, the balance sheet and an account's lines, an account whose standing counts a problem is marked, with a link to it in `/problems`; one whose balance assertions are all true shows the day its balance is checked through; and one with no standing shows nothing. An account's lines say what its latest balance assertion rests on (the statement, its document and any factual caveats, or its note when there is no statement), and when filtered by nothing but dates they show each of its balance assertions at its day among them, with whether it is true, a link to the statement it rests on and, when it isn't true, what the books have and the difference, and they link to its statements. All of it is of the commit the page shows: `/at/12/problems` lists the problems the books had at commit 12.
