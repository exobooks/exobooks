# Pinning a balance you have checked, and what to do when a write would move it

A **balance assertion** (`balance_assertion`, table ID 15) pins an account subtree's `line.date`-based book balance for a commodity through a day ("Balance assertions", in the core's documentation).

## Basis and evidence

- For a balance checked against a reconciled statement that has a `closingBalance`, pass `basisStatementId` and omit `note` (the statement carries the PDF). Assert `bridge.bookBalance` from `GET /helpers/statements` once `bridge.onNoStatement.count == 0` and `bridge.unexplained == "0"`, not always the statement closing balance ([Reconciling bank, card, and vendor statements](reconciling-statements.md)); on cards and instant-dated bank accounts, hold back the assertion one cycle until the next statement reconciles, or every line in `onNoStatement` is immediately flagged as `stranded-line` in `GET /helpers/problems`. A totals-only statement has no `bridge` or closing balance to assert from.
- For a balance checked against another source (lender payoff letter, migration trial balance, cash count), set `note` and attach the source file with `attach-document` (`table: "balance_assertion"`).
- An assertion can be written on a parent account to guard its whole subtree.

## Handling `balance-assertion-untrue` (409)

A commit that would make a currently true assertion untrue is refused 409 with `balance-assertion-untrue` (`asserted` and `wouldBe` for every affected assertion, including parent accounts and later dates). Rehearse edits touching checked periods with `dryRun: true`, and inspect each warning before deciding how to proceed:

- **The write itself is wrong (most common):** Check `wouldBe - asserted` for a duplicate import, wrong date, or wrong account. Fix the write rather than overriding or altering the assertion.
- **Valid net-zero reorganization:** Replacing an opening balance with detailed history, splitting a lump line, or moving lines between sub-accounts triggers no `balance-assertion-untrue` warning **for any assertion whose `(subtree, commodity, throughDate)` net balance is unchanged**, provided the deletion and replacement are in **one commit**. (A single commit that preserves a parent's balance can still trigger warnings on an asserted child account, an earlier `throughDate`, a reconciled statement, or a watched checkpoint.)
- **Valid historical change that alters checked balances:** Send the new line together with an `update-balance-assertion` for every listed warning (setting `amount` to `wouldBe` and a new `note` citing what the revised figure was verified against — `update-balance-assertion` requires a `note`). That triggers `balance-assertion-changed` instead; resend with those overrides and an explanatory `message`.
- **Valid write when you cannot re-verify yet:** Override `balance-assertion-untrue` with an explanatory `message`. Book reads and writes count outstanding untrue assertions in `untrueBalanceAssertions`, and `GET /helpers/problems` and `/problems` in the UI list them until fixed.

## Finding what broke an untrue assertion

`GET /helpers/problems` (`api/helpers/problems.md`) reports `offBy` (books minus asserted). To locate the commit that introduced the current mismatch, walk backward from HEAD through `GET /commits` checking `GET /helpers/problems?commit=<id>` until the assertion is last true or absent, then inspect the following commit with `GET /commits/<id>` (bisection works only over an interval known to have a single transition, since an assertion can flip untrue, be fixed, and become untrue again).

## Balance assertions vs. checkpoints

A [checkpoint](filings-and-closes.md) pins an entire ledger's history at a filing or close with no figure of its own; a balance assertion pins one account's external balance on a day. Closed books usually use both.
