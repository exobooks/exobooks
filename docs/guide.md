# Keeping books with exobooks

How to do bookkeeping well with exobooks: how it is meant to be used, recipes for common work, and how to work with particular banks. The API documentation says what each call does, and you can rely on it. This guide is advice: how to use the calls well. When you have a good reason to work differently, do.

Before you start a task listed under "Recipes" below, read that page first.

## What belongs in the books, and what belongs with you

exobooks is the ledger, not the bookkeeper. It holds **what happened** and the source evidence behind it; **how to decide what to write next** lives with you, in whatever memory facility you have — a filesystem, a git repository, or your environment's built-in agentic memory.

When deciding whether to store something in the realm or keep it in your own memory:

1. **Derivable from the books — query it, don't store it.** Repeat bank-payee-to-counterparty mappings (from linked `feed_line` history), a payee's usual expense account (from past `line`s), running balances, and unpaid remainders are already in the ledger. Storing a second copy in metadata only creates something that drifts out of sync.
2. **A fact about a row that any reader of the books needs — store it in `metadata` (or attach a `document`).** External source IDs (`mercury.transactionId`, `qbo.id`), account numbers, institution details, invoice numbers, or a short note clarifying a specific row belong in the realm so any future session, another agent, or a SQLite export has them.
3. **Policy, judgment, or workflow — keep it in your own memory or workspace.** Rules about which payees get a counterparty, capitalization thresholds, materiality guidelines, categorization playbooks, approval habits, bank-fetch scripts, and real-world follow-up tasks belong with you rather than in realm metadata.

## Scoping unique metadata keys

A metadata key declared `"unique": true` is unique across the whole **realm** — across every ledger, feed, and table, not per ledger. Many external systems number each company, bank account, vendor, or CSV file on its own (two QuickBooks companies both have `Account.143`, `Purchase.6`, and `Vendor.12`; two bank accounts both have check `#1001`; two vendors both send invoice `#104`).

Two patterns keep those ids apart without needing ledger-scoped keys:

1. **Scope the value (one key, prefixed values):** store `<scope>/<id>` under a shared key — for example `qbo.id` = `"<company-id>/Purchase.6"`, `bill.ref` = `"acme:104"`, or `csv.row` = `"checking-2026-10/1"`. This keeps cross-ledger queries on a single key (`WHERE mk.name = 'qbo.id'`) and works for any granularity (company, account, vendor, file). The tradeoff is that `metadata` stores at most one value per key per row, so a shared `counterparty` used by two companies (such as one `"Home Depot"` row) cannot hold both companies' vendor ids under a single `qbo.id` key.
2. **Scope the key name (one unique key per external source):** declare a separate unique key per source — for example `qbo.<company>.id` = `"Purchase.6"` — and keep the source's raw ids verbatim. This lets a single shared `counterparty` row carry ids from multiple companies at once (`qbo.companyA.id = "Vendor.12"` and `qbo.companyB.id = "Vendor.47"`) and lets a second company join a realm without rewriting an earlier company's metadata values. The tradeoff is that cross-ledger queries across sources filter by a prefix (`mk.name LIKE 'qbo.%.id'`).

Pay special attention to **counterparties**: because counterparties belong to the realm and have no ledger, the server cannot reject a cross-company collision on `create_counterparty` by ledger. Scoping the value or key is what keeps two companies' `Vendor.12` apart.

## Showing your user the books

You can link your user to pages of exobooks' UI (the API documentation, under "Links to the UI"). Link where your user would otherwise read a table you pasted, or take your word for what you did:

- After commits your user should check, link to what they changed, `/changes/<n>..<m>`, rather than describing each change.
- When you ask your user about some transactions, link to them, `/transactions/<id>,<id>`, or mark them among their account's lines, `/accounts/<id>/<dates>/marked/<id>,<id>`, so that your user sees them beside what came before and after.
- When you report a figure, link to the lines or the statement behind it, so that your user can check it.

## Recipes

### Bookkeeping

- [Bills, invoices, and receipts](guide/recipes/bills-and-invoices.md): tracking vendor bills and customer invoices (with or without AP/AR), attaching source PDFs, partial payments, bundled wires, refunds, split orders, prepaids, and cash-basis year-end reporting.
- [Tax filings, audits, and period closes](guide/recipes/filings-and-closes.md): pinning the books as filed for tax returns, audits, lender or board packages, distributions, and pre-cleanup snapshots, getting warned on prior-period edits, and producing an accountant's opening-balance bridge.
- [Matching bank payees to vendors and customers](guide/recipes/matching-payees.md): resolving bank transaction descriptions from past bookkeeping history, and handling shared payment rails (Venmo, PayPal, Zelle) and noisy card descriptors.
- [Exporting and backups](guide/recipes/exporting.md): taking full SQLite backups of the books or exporting a ledger to Beancount for git diffs, search, or Fava.

### Banks

- [Mercury](guide/recipes/mercury.md): importing checking, savings, IO card, and treasury accounts directly from Mercury's read-only API, handling failed-payment returns and monthly statements, and avoiding duplicates with Plaid.
