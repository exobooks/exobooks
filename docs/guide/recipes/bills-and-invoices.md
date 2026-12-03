# Bills, invoices, and receipts

exobooks has no separate `bill` or `invoice` table: no fixed workflow of draft/open/paid statuses, due dates, or credit memos. Instead, two small primitives — **documents** (`document` + `attachment`) and **links** (`link` + `link_line`) — combine with ordinary double-entry accounts to handle invoices, bills, partial payments, bundled wires, refunds, split orders, and cash-basis attribution without locking you into one way of keeping books.

## What each primitive is for

- **Documents (`create_document`, `attach_document`) hold source evidence:** invoices, receipts, bank statements, closing statements, filed returns. A document is deduplicated by its SHA-256 hash with its raw bytes in a side table `document_content` (so editing its name, note, metadata, or attachments never duplicates bytes in commit history), can exist before it is attached to any line or transaction, carries its own metadata and tags, and can be attached to any number of rows (`transaction`, `line`, `counterparty`, `link`, `account`, `ledger`). Read a document's raw bytes with `GET /documents/<id>/content`.
- **Links (`create_link`, `link_lines`) group related lines:** a bill's payable line and its payment lines, a receivable and its collections, a purchase and its refund, two card charges for one split-shipment order, or a prepaid/accrual line and its amortization/settlement lines. Links are **undirected** (no guesswork about whether an earlier session pointed `payment -> bill` or `bill -> payment`) and operate on **lines, not transactions**: a transaction always sums to zero, whereas grouping the payable, receivable, or expense lines lets `sum(line.amount)` compute the exact unpaid or net balance, and lets one payment transaction settle several bills cleanly by putting one payable line per bill in the payment transaction.
- **Keep links, tags, and attachments distinct:** tags are low-cardinality hierarchical reporting dimensions (department, property, cardholder); links are high-cardinality clusters tying specific lines together; attachments connect source files to rows (not every linked pair has a PDF, and one PDF like a closing statement can attach to many unrelated lines).

## Tracking vendor invoices against payments: two ways

Choose the pattern that fits the vendor and the ledger; both use the same primitives and can coexist in the same ledger.

### 1. Ordinary cash purchases, or cash-basis tracking without AP

For routine spending paid immediately (utilities, retail, one-off services), book an ordinary cash-basis transaction (`Assets:Checking` against `Expenses:...` or `Assets:...`), upload the receipt or invoice with `create_document`, and attach it to the transaction or expense line with `attach_document`.

If a cash-basis ledger wants to track an unpaid or disputed invoice **without** putting a liability on the balance sheet:

1. Upload the invoice PDF with `create_document` as soon as it arrives, attach it to the vendor's `counterparty`, and store its structured facts in metadata on the `document` (for example `invoice.number`, `invoice.date`, `invoice.amount`).
2. When payments are made, attach the same `document` to each payment's expense or asset line. If one wire covers multiple invoices, split the expense/asset side into one line per invoice and attach each invoice's document to its line.
3. Join `document`, `metadata`, `attachment`, and `line` to compare billed vs. paid.

This keeps zero payable entries on a cash-basis balance sheet and fits disputed invoices you refuse to recognize as liabilities. The tradeoff is that billed amounts live in untyped metadata (not double-entry `bigdec` lines) and rely on keeping metadata key conventions consistent across sessions.

### 2. Tracked vendor invoices through `Liabilities:Accounts-Payable` (recommended for ongoing billing)

Whenever you care about exact billed-vs.-paid balances — contractors, retainers, multi-installment jobs, or any real AP/AR — book tracked invoices through an accounts-payable account and tie them with `link`. Because double entry enforces the math, unpaid remainders are exact `bigdec`s with no ad-hoc metadata schema, and it works even when an invoice arrives in email text with no PDF.

**Step 1 — Record the invoice when it arrives:** book the expense or asset against `Liabilities:Accounts-Payable` (with the vendor as `counterparty`), upload the invoice PDF, create a `link` holding the payable line, and attach the document to the `link` (or the transaction). Give the payable line a unique metadata key (`bill.apLine`) distinct from the link's unique key (`bill.ref`) and set `"ifAbsent": true` on `create_transaction` so retrying the whole request is safe and never creates a duplicate liability:

```json
{"exobooksVersion": "0.24.0", "message": "Record Acme Roofers invoice #104", "mutations": [
  {"type": "create_currency", "code": "USD", "description": "US dollar", "ifAbsent": true},
  {"type": "create_ledger", "id": "books", "name": "Marlow Studio LLC", "ifAbsent": true},
  {"type": "create_account", "ledgerId": "books", "parentFQN": "Assets", "name": "Checking", "ifAbsent": true},
  {"type": "create_account", "ledgerId": "books", "parentFQN": "Liabilities", "name": "Accounts-Payable", "ifAbsent": true},
  {"type": "create_account", "ledgerId": "books", "parentFQN": "Expenses", "name": "Repairs", "ifAbsent": true},
  {"type": "create_counterparty", "id": "roofer", "name": "Acme Roofers", "ifAbsent": true},
  {"type": "create_metadata_key", "name": "bill.ref", "unique": true, "description": "Unique reference identifying a vendor bill link", "ifAbsent": true},
  {"type": "create_metadata_key", "name": "bill.apLine", "unique": true, "description": "Unique reference identifying a vendor bill's payable line", "ifAbsent": true},
  {"type": "create_document", "id": "inv104", "name": "acme-inv-104.pdf", "mediaType": "application/pdf",
   "contentBase64": "JVBERi0xLjQgaW52b2ljZSAxMDQK", "note": "Invoice #104", "ifAbsent": true},
  {"type": "create_transaction", "id": "bill104", "memo": "Acme Roofers invoice #104", "ifAbsent": true, "lines": [
    {"ledgerId": "books", "accountFQN": "Expenses:Repairs", "amount": "10000.00", "currency": "USD", "date": "2026-09-15", "counterpartyId": "roofer"},
    {"id": "bill104-ap", "ledgerId": "books", "accountFQN": "Liabilities:Accounts-Payable", "amount": "-10000.00", "currency": "USD", "date": "2026-09-15", "counterpartyId": "roofer",
     "metadata": {"bill.apLine": "acme:104"}}
  ]},
  {"type": "create_link", "id": "link104", "lines": ["bill104-ap"], "note": "Acme Roofers invoice #104",
   "metadata": {"bill.ref": "acme:104"}, "ifAbsent": true},
  {"type": "attach_document", "documentId": "inv104", "table": "link", "rowId": "link104"}
]}
```

**Step 2 — Record each payment and add its payable line to the link:** for a partial payment (say a $6,000 deposit), book checking against `Liabilities:Accounts-Payable` and call `link_lines`. For one wire paying two invoices at once ($6,000 toward #104 and $2,500 toward #105), put one `Assets:Checking` line (`-8500.00`) and **two** `Liabilities:Accounts-Payable` lines (`+6000.00` and `+2500.00`), and link each payable line to its own invoice's `link` — no separate allocation table is needed.

**Step 3 — Query open bills, billed-vs.-settled tables, and AP integrity checks in SQL:**

Because a line may legally belong to more than one link (for instance, both a bill link and a project-correspondence link), **identify bill links explicitly by their `bill.ref` metadata key** and verify that every tracked payable line belongs to **exactly one** bill link.

Every unpaid or partially paid bill on `Liabilities:Accounts-Payable` (replace `?` with the AP account id):

```sql
SELECT k.id AS link_id, m.value AS bill_ref, k.note, c.code AS currency, sum(l.amount) AS remaining
FROM link k
JOIN metadata m ON m.table_id = 12 AND m.row_id = k.id
JOIN metadata_key mk ON mk.id = m.key_id AND mk.name = 'bill.ref'
JOIN link_line kl ON kl.link_id = k.id
JOIN line l ON l.id = kl.line_id
JOIN currency c ON c.id = l.currency_id
WHERE l.account_id = ?
GROUP BY k.id, l.currency_id
HAVING sum(l.amount) <> 0
ORDER BY min(l.date)
```

Verify that no payable line is missing a bill link (which would disappear from the open-bills query) or assigned to more than one bill link (which would be double-counted), so the open-bills total reconciles to the `Liabilities:Accounts-Payable` account balance:

```sql
SELECT l.id AS line_id, l.date, l.amount, c.code AS currency, count(bm.row_id) AS bill_link_count
FROM line l
JOIN currency c ON c.id = l.currency_id
LEFT JOIN link_line kl ON kl.line_id = l.id
LEFT JOIN metadata bm ON bm.table_id = 12 AND bm.row_id = kl.link_id
  AND bm.key_id = (SELECT id FROM metadata_key WHERE name = 'bill.ref')
WHERE l.account_id = ?
GROUP BY l.id
HAVING count(bm.row_id) <> 1
ORDER BY l.date, l.id
```

A vendor's bills against settlements — select the vendor's bills through their originating `bill.apLine` lines (which also supply `bill_date`), then sum all payable lines in each bill group so payments whose payable line omitted `counterparty_id` are still counted (positive lines on AP reduce the payable, covering both cash payments and vendor credit memos — join the other lines of each transaction if you want cash payments separately):

```sql
SELECT k.id AS link_id, m.value AS bill_ref, k.note, bl.date AS bill_date, c.code AS currency,
       sum(CASE WHEN l.amount < 0 THEN -l.amount ELSE bigdec('0') END) AS billed,
       sum(CASE WHEN l.amount > 0 THEN l.amount ELSE bigdec('0') END) AS settled,
       -sum(l.amount) AS owed,
       (SELECT d.name FROM attachment a JOIN document d ON d.id = a.document_id
        WHERE a.table_id = 12 AND a.row_id = k.id LIMIT 1) AS document
FROM link k
JOIN metadata m ON m.table_id = 12 AND m.row_id = k.id
JOIN metadata_key mk ON mk.id = m.key_id AND mk.name = 'bill.ref'
JOIN link_line bkl ON bkl.link_id = k.id
JOIN metadata bm ON bm.table_id = 4 AND bm.row_id = bkl.line_id
JOIN metadata_key bmk ON bmk.id = bm.key_id AND bmk.name = 'bill.apLine'
JOIN line bl ON bl.id = bkl.line_id
JOIN link_line kl ON kl.link_id = k.id
JOIN line l ON l.id = kl.line_id
JOIN currency c ON c.id = l.currency_id
WHERE bl.account_id = ? AND bl.counterparty_id = ? AND l.account_id = bl.account_id
GROUP BY k.id, bl.date, l.currency_id
ORDER BY bl.date
```

**Cash-basis ledgers with AP/AR entries:** if a cash-basis entity books a bill in December and pays it in January, an ordinary `sum(amount)` P&L is accrual (it puts the expense in December). When a bill has a single offset account or is paid in full in a single cash payment, tracing the January payment's AP line through `link_line` back to the bill transaction's offset lines gives unambiguous cash-basis attribution to the settlement date. Note the limit: if a single bill mixes different offset accounts (for example, $800 of repairs and a $200 refundable security deposit against one $1,000 payable) and is only **partially** paid across a year boundary, the link alone cannot say which component the partial payment settled — either record separate payable lines/links per component when booking, or apply an explicit cash-basis allocation rule when reporting.

## Other patterns with `link`

- **Receivables and collections:** the mirror image of AP on `Assets:Accounts-Receivable` (positive receivable line, negative collection lines; `HAVING sum(l.amount) <> 0` finds uncollected receivables).
- **Purchases and refunds:** link the original expense line (`+200.00`) and the refund's expense line (`-50.00`); `sum(l.amount)` gives the exact net spend (`150.00`).
- **Multiple charges for one order:** link the expense lines of each split charge and attach the order confirmation `document` to the `link`.
- **Prepaids and accruals:** link the initial `Assets:Prepaid` (or accrued liability) line with each monthly amortization or settlement line; `sum(l.amount)` is the exact remaining unamortized balance.
