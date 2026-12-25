# Mercury

What this page says of Mercury's API was last checked against Mercury on 2026-12-12.

**If your user banks at Mercury, read Mercury's own API, not Mercury through Plaid.** Mercury's API has everything Plaid gives for a Mercury account except Plaid's categories, and much that Plaid's format drops:

- **Who made each card charge.** Each card transaction has the `cardId` of the card it was made on, and `GET /cards` gives each card's holder (`nameOnCard`). Plaid gives one account for all of a company's cards, and no card or cardholder on any transaction. Mercury's statements show only each card's last four digits, so the API is the only place the cardholder's name appears.
- **Failed payments.** A payment that posted and was then returned is one transaction in Mercury's API, with `status` `failed` and both `postedAt` and `failedAt`. Through Plaid, such a payment has been seen to arrive as its return alone, without the debit it reverses — producing phantom income and a statement that won't reconcile.
- **The kind of each transaction.** `kind` distinguishes card charges, ACH, wires, checks, and internal transfers.
- **Mercury's ids.** A transaction's `id` is Mercury's own (Plaid's IDs change if the login is reconnected).
- **The user's notes and receipts:** `note`, `externalMemo`, and `attachments`.
- **Statements that list their transaction ids:** period, ending balance, and exact covered transaction IDs ("Statements", below).

## Getting access

Mercury uses a per-organization API token created by an org admin under Settings → API Tokens. Always request a **Read Only** token (shown once on creation; never ask for read-and-write). Send it as `Authorization: Bearer <token>` to `https://api.mercury.com/api/v1/...` (no IP allowlist needed for read-only). Keep it out of the books and logs. Mercury deletes tokens unused for 45 days (emailing admins a week prior).

Mercury's MCP server (`https://mcp.mercury.com/mcp`, `read` scope) works for ad-hoc lookups, but use the REST API for bulk imports so payloads don't pass through your context.

## Accounts and feeds

Mercury exposes checking/savings, IO credit cards, and Treasury under separate endpoints:

| Accounts | List | Transactions | Statements |
|---|---|---|---|
| Checking and savings | `GET /accounts` | `GET /account/{id}/transactions` | `GET /account/{id}/statements` |
| The IO card account (all of the company's cards) | `GET /credit` | `GET /account/{id}/transactions` | `GET /credit/{id}/statements` |
| Treasury | `GET /treasury` | `GET /treasury/{id}/transactions` (different shape) | `GET /treasury/{id}/statements` |

Make one feed per Mercury account with Mercury's account ID under a unique metadata key so re-imports find it with `ifAbsent`, then associate it with its ledger account via `update-feed`:

```json
{"exobooksVersion": "0.69.0", "mutations": [
  {"type": "create-commodity", "code": "USD", "description": "US dollar", "ifAbsent": true},
  {"type": "create-metadata-key", "name": "mercury.account-id", "unique": true, "description": "Mercury's id for the account a feed is of", "ifAbsent": true},
  {"type": "create-metadata-key", "name": "mercury.transaction-id", "unique": true, "description": "Mercury's id for the transaction a feed line is, or for its return", "ifAbsent": true},
  {"type": "create-metadata-key", "name": "mercury.cardholder", "description": "Who holds the Mercury card a charge was made on", "ifAbsent": true},
  {"type": "create-feed", "id": "checking", "displayName": "Mercury Checking ••4417", "ifAbsent": true,
   "metadata": {"mercury.account-id": "5b3e1f2a-0000-4c1d-9e8f-123456789abc"}}
]}
```

## Importing transactions as feed lines

Fetch `GET /account/{id}/transactions?start=YYYY-MM-DD&end=YYYY-MM-DD&limit=500&offset=<n>` in **30-day date windows** for multi-year backfills, paging `offset` within each window until a page has fewer than 500 items. Unbounded `offset` pagination across high-volume accounts (such as IO credit cards) fails with HTTP 500 once `offset` grows large. **Always pass `start`**: without it, Mercury returns only the last 30 days. Mercury returns instants only (no calendar days):

- **`postedOn`** is the UTC date of `postedAt`, and **`postedAt`** is `postedAt`. Mercury's statements run midnight-to-midnight UTC, so UTC `postedOn` matches statement periods (except card autopay, below).
- **`transactedAt`** is `createdAt` for card charges only (`kind == "creditCardTransaction"`), leaving **`transactedOn`** null. Leave both null for all other kinds (`createdAt` on outgoing payments can be when scheduled/entered).
- **`amount`** uses Mercury's sign directly (already matches exobooks' sign for both checking and IO card).
- **`memo`** is `counterpartyName` (plus `bankDescription` if it adds detail); **`record`** is the raw transaction JSON.
- **`metadata`** holds `mercury.transaction-id` (and `mercury.cardholder` from `GET /cards` for card charges).

Mapping by `status`:

| `status` | What to write |
|---|---|
| `sent` | One feed line. |
| `pending` | Nothing yet. |
| `failed`, with a `postedAt` | Two feed lines (statements show both): the debit at `postedAt` with `id`, and its return at `failedAt` with opposite amount and `<id>:return` as `mercury.transaction-id`. |
| `failed` with no `postedAt`, `cancelled`, `blocked` | Nothing (money never moved; includes declined card charges). |
| `reversed` | Not yet seen; check the statement before writing. |

Import the feed lines with `import-feed-lines` (`api/helpers/import-feed-lines.md`) and your ledger's `timeZone` — don't date ledger lines from UTC `postedOn`, which shifts late-afternoon Americas transactions to the next day.

For incremental updates, re-fetch from one week before the first unreconciled statement period (Mercury doesn't document which date `start` filters on) with `ifAbsent`, **and** query `GET /account/{id}/transactions?status=failed&start=<first day of books>` because a payment can fail weeks after posting.

Treasury transactions return `id`, `amount`, `balance`, `description`, `type`, and `canonicalDay` (no instant): use `canonicalDay` for `postedOn` and `date`, and verify sign against `balance` before importing.

## Statements

- **Checking/savings:** `GET /account/{id}/statements?start=YYYY-MM-DD&end=YYYY-MM-DD` (max 3 months per call) returns `startDate`/`endDate` (UTC), `endingBalance`, `transactions` (covered IDs), and `downloadUrl` (or `GET /statements/{id}/pdf`). For a failed payment, `transactions` lists only the base transaction ID once without a separate entry for its reversal: when reconciling from `transactions`, also include any `<id>:return` feed line whose `postedOn` falls within `startDate..endDate`. If the debit and return span two statements, each leg belongs to the statement covering its timestamp (`postedAt` vs `failedAt`); Mercury doesn't document whether the second statement repeats the base ID.
- **IO card:** `GET /credit/{id}/statements` works with a read-only token (no browser scraping needed), returning cycles with `startDate`, `endDate`, `endingBalance`, `details.accountDetails.startingBalance`, and PDF download links (paginated via `limit` up to 100 and `page.nextPage`; owed balances are negative). Every card transaction carries `creditAccountPeriodId`, which deterministically groups card transactions into statement cycles. **Known Mercury API quirk (seen Dec 2026):** this endpoint can return 200 while omitting middle months that exist as PDFs in Mercury's dashboard — verify period continuity and ask the user for missing PDFs from the dashboard. **Known PDF sign quirk:** Mercury IO PDFs have flipped printed charge and payment signs between months (e.g., negative charges in earlier months, positive charges in later months), so verify each statement's printed sign convention from its items and balances rather than assuming one convention across history.
- **Card autopay cutoff and June 2026 PDF transition:** Monthly card autopay can post just after `00:00 UTC` on the 1st (so `postedOn` is the 1st) while the prior month's PDF lists it at month-end. In June 2026, Mercury also redesigned IO card PDFs: through May 2026, PDFs printed the 5th-of-month autopay at the bottom of the closing cycle (closing balance zero); from June 2026 onward, PDFs print the closing balance before autopay and show the autopay on the *following* cycle's PDF; and in the May → June 2026 transition month, Mercury printed the June 5 autopay on **both** PDFs. Assign each autopay line to only one statement (shifting post-May-2026 autopays forward onto the following statement so cycles chain continuously without double-counting the transition payment), and reconcile card statements against the PDF rather than `postedOn` alone ([Reconciling bank, card, and vendor statements](reconciling-statements.md)).
- **Treasury:** `GET /treasury/{id}/statements` works with a read-only token and returns statement documents with `downloadUrl` (no browser scraping needed); filter to `documentType == "MonthlyStatement"`.

## If the user also has a Plaid connection to Mercury

Don't import both feeds for the same account. If a Plaid feed of a Mercury account already has imported lines, match them to Mercury's transactions by amount and Plaid's `datetime` (equals Mercury's `postedAt` to the second). If staying on Plaid, check for orphan return credits missing their original debit and verify against Plaid's reported balance.
