# Bills, invoices, and receipts

exobooks has no `bill` or `invoice` table. Combine **documents** (`document` + `attachment`) and **links** (`link` + `link_line`) with ordinary double-entry accounts.

## How the primitives fit together

- **Links (`create-link`, `link-lines`) are undirected and operate on lines, not transactions.** Grouping an invoice's payable line with its payment payable lines lets `sum(line.amount)` give the exact remaining balance (a transaction always sums to zero), avoids directional guesswork across sessions, and lets one bundled wire settle multiple bills via one AP line per bill in the payment transaction. The same pattern works for AR (`Assets:Accounts-Receivable`), purchase+refund expense lines, split-shipment charges, and prepaid/accrual amortization schedules.
- **Attachments (`attach-document`) connect files to any row** (a `link`, `transaction`, `line`, `counterparty`, etc.) without requiring a link — keep links for high-cardinality line clusters, attachments for source files, and facets ([Dimensions, classes, departments, and tags](dimensions-and-tags.md)) for low-cardinality reporting dimensions.

## Tracking bills through AP with `link`

1. **Booking and idempotency:** Book the expense/asset against `Liabilities:Accounts-Payable`, put the payable line in a `link`, and attach the invoice PDF to the `link` (or transaction). Use distinct unique metadata keys on the payable line (e.g., `bill.ap-line`) and on the `link` (e.g., `bill.ref`) with `"ifAbsent": true` so retrying the commit never duplicates the bill.
2. **Disambiguating bill links in SQL:** Because a line can belong to more than one link (e.g., a bill link and a project link), filter bill queries explicitly by your bill link's metadata key (e.g., `bill.ref` on `table_id = 12`). To guarantee open-bill totals tie to the `Liabilities:Accounts-Payable` balance, verify every tracked AP line belongs to **exactly one** bill link (`HAVING count(bm.row_id) <> 1` returns no rows).
3. **Cash-basis ledgers with AP/AR:** If a cash-basis ledger books a bill in one year and pays it in the next, an ordinary `sum(amount)` P&L is accrual. When a bill has a single offset account or is paid in full in one payment, tracing the payment's AP line through `link_line` to the bill transaction's offset lines gives exact cash-basis attribution to the payment date. If a single bill mixes different offset accounts (e.g., an expense and a refundable deposit) and is only **partially** paid across a year boundary, the link alone cannot tell which component was settled — book separate payable lines/links per component or apply an explicit allocation rule when reporting.
