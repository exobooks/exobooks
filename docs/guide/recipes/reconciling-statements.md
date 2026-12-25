# Reconciling bank, card, and vendor statements

A **statement** (`statement`, table ID 14) records an institution's opening/closing balances, totals, and exact line membership (`line.statement_id`); a **balance assertion** pins the books' `line.date` balance ([Pinning a balance you have checked](checked-balances.md)). Because items can happen in one period and post in the next, reconciled accounts use both.

## Where statements come from

A statement's figures are read from its document, and exobooks doesn't prescribe how the document reaches you. Before reconciling an account for the first time, settle with your user how each period's statement will arrive, account by account, and keep what you settle in your own notes: it is how you work, not part of the books.

- **From Plaid**, for an account whose feed Plaid fills on the hosted service: its Plaid integration lists the statements Plaid has and fetches one as a document attached to the feed (`/docs/integrations/plaid.md`). Plaid has them only for checking and savings accounts, at some banks, so a card's statements nearly always come another way.
- **From the institution**, through its API where it has one ([Mercury](mercury.md)), or by signing in to its site in a browser you drive, if your user agrees to that. Some institutions refuse a sign-in from an agent's browser, and then your user signs in.
- **From your user**, who downloads the PDFs, or scans the statements that come by mail, and gives you the files.

Whichever way a statement arrives, it is recorded the same way: `create-document` with the file, `create-statement` with the figures read from it, and `attach-document` to the statement.

## Recording and reconciling a statement

- **Bank net-refunds pitfall (`statement-out-of-balance`):** Card statements often print net charges (charges minus refunds) separately from payments; copying those fails with `statement-out-of-balance` showing opposing `positiveTotalOffBy` and `negativeTotalOffBy` (with `offBy` omitted, since net movement ties) because totals sum strictly by book sign (`api/core.md`). Sum by book sign from the document's items, or omit both totals (movement-only check); `totalsSwapped` flags swapped side totals with reversed signs.
- **Feed vs. document:** Use `feed_line.posted_on` (widening by a few days at period boundaries when needed) to find candidate lines, then match against the statement document — the document is authoritative. **An account with no feed is reconciled from the document alone.**
- **Drafting and concurrency:** Don't commit half-reconciled statements; rehearse with `dryRun: true` and send `expectedHead` ("When someone else may change the books while you work", in the guide).
- **Editing after reconciliation (`statement-changed` 409):** A reconciled statement guards its figures, period, line membership, and each member line's account, commodity, and amount. A line's `date`, `memo`, `counterparty`, `metadata`, and the other lines of its transaction remain freely editable (so you can categorize after reconciling). Re-assigning a line to another statement requires removing it from the first before adding it to the second; swapping two lines between statements takes three mutations in one commit (the tie is checked at commit end):

  ```json
  [{"type": "update-statement", "statementId": 31, "removeLines": [5502]},
   {"type": "update-statement", "statementId": 32, "removeLines": [5617], "addLines": [5502]},
   {"type": "update-statement", "statementId": 31, "addLines": [5617]}]
  ```

- **Unexplained differences:** Book the difference against `Unknown:Discrepancies` dated in the period, add it to the statement, and set `discrepancyLineId`. The statement then ties on net movement and remains marked with `discrepancyLineId` even if the `Unknown` line is later written off.

## Bridges and when to assert a balance

`GET /helpers/statements?statementId=<id>` (or `?accountId=<id>` for all statements in order; `api/helpers/statements.md`) computes a `bridge` between `closingBalance` and `bookBalance` on `endsOn` for each reconciled statement that has a `closingBalance` (totals-only reconciled statements have `lineSummary` but no `bridge`). Before asserting `bookBalance` with `basisStatementId`, verify `bridge.onNoStatement.count == 0` and `bridge.unexplained == "0"`.

- **Hold back assertions one cycle on cards and instant-dated bank accounts:** Assert through the **previous** statement's `endsOn` once the **next** statement is reconciled. Until the next statement arrives, late-posting charges (or evening transactions dated in local time that posted on the bank's next UTC day) sit in `onNoStatement` and can't be distinguished from erroneous lines. Asserting a statement while `bridge.onNoStatement` is non-empty immediately flags every line in `onNoStatement` as `stranded-line` in `GET /helpers/problems`, because `stranded-line` inspects unstated lines dated through `min(reconciledThroughDate, assertedThroughDate)` — holding back the assertion keeps those cutoff lines out of the stranded span until the next statement lists them. For accounts whose sources give calendar days with no posting lag (e.g., savings, loans), you can assert through the latest statement immediately.
- **Single-commit reconcile + assert:** To avoid a two-commit window (for accounts with `on_no_statement_count == 0`, or when reconciling the next statement and asserting the previous one together), run the reconciliation with `dryRun: true`, `expectedHead`, and `queriesAfter` containing the second bridge query from `api/helpers/statements.md` (params `[statementId, null, null]`, or `[null, accountId, null]` when creating the statement in the same commit — give the `create-statement` a tempid and match its `statement_id` row from `ids`, since the query orders by `statement_id`, not period). Read `book_balance`, `on_no_statement_count`, and `unexplained` from `queryResults`, then commit the reconciliation and `create-balance-assertion` together with the same `expectedHead`.
- **Check problems after reconciling:** Commits never check for `stranded-line` or `unexplained-statement-bridge` problems. Read `GET /helpers/standings?accountId=<id>` (`api/helpers/standings.md`) or `GET /helpers/problems?accountId=<id>` (`api/helpers/problems.md`) after reconciling, and link your user to `/accounts/<id>/statements` and `/ledgers/<id>/accounts`.
- **Why `unexplained` matters:** Reconciling a statement never validates the books' cumulative balance, so a statement can tie cleanly while its bridge has a non-zero `unexplained` (`unexplained-statement-bridge` in `GET /helpers/problems`). Likewise, `standings` only reflects balance-assertion agreement and dates, not evidence quality (attached PDFs or `discrepancy_line_id`).

## Special cases

- **Bank restates an opening balance:** A statement whose `openingBalance` differs from the prior `closingBalance` is accepted; the mismatch contributes to `bridge.unexplained` from that statement onward and can cancel an earlier residual (so inspect each bridge). When the bank actually posted an adjustment between statements, record an adjustment statement opening at the old close and closing at the new open (with an unused `endsOn` strictly between the prior and new statements' `endsOn` dates), attach the bank's notice, and reconcile it with the adjustment line.
- **Opening-balance cutoff (stranded-line trap):** Date opening balances and pre-history adjustment lines strictly **before** the first statement's `startsOn`. `GET /helpers/problems` flags any unstated line (`statement_id IS NULL`) dated between the earliest reconciled statement's `startsOn` and the earlier of the latest reconciled statement's `endsOn` and the latest balance assertion's `throughDate` (for the covering statement account — the line's account or an ancestor — in that commodity) as a `stranded-line` problem. Because that span is a single date range, gaps where an intermediate statement is missing or unreconciled also flag lines as stranded.
- **Missing statement:** When a statement cannot be obtained between two available ones, you can record a stand-in statement opening at the prior close and closing at the next open with an explanatory `note` (no document attached — note this caveat when reporting).
- **Non-nesting statements and vendor statements:** Statements cannot nest in the same commodity: reconcile a credit card with cardholder sub-accounts on the parent card account, and put a vendor that issues statements on its own sub-account (e.g., `Liabilities:Accounts-Payable:Acme-Roofers`) while keeping no statements on `Liabilities:Accounts-Payable` itself. An account holding reconciled lines cannot be moved out from under its statement's account.
