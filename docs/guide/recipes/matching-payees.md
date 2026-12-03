# Matching bank payees to vendors and customers

exobooks has no separate counterparty alias or pattern-matching table: because `feed_line` keeps the bank's raw `record` and `memo`, and `line_feed_line` links each feed line to the ledger `line` it became, past bookings already act as a lookup table.

One way to see how earlier feed lines in the realm were mapped to counterparties:

```sql
WITH history AS (
  SELECT coalesce(nullif(json_extract(f.record, '$.counterpartyName'), ''),
                  nullif(json_extract(f.record, '$.merchant_name'), ''),
                  nullif(f.memo, '')) AS bank_payee,
         c.id AS counterparty_id,
         c.name AS counterparty
  FROM feed_line f
  JOIN line_feed_line lf ON lf.feed_line_id = f.id
  JOIN line l ON l.id = lf.line_id
  JOIN counterparty c ON c.id = l.counterparty_id
)
SELECT bank_payee, counterparty_id, counterparty, count(*) AS n
FROM history
WHERE bank_payee IS NOT NULL
GROUP BY bank_payee, counterparty_id
ORDER BY bank_payee, n DESC
```

The `json_extract` path depends on the feed's source format (for example, `$.counterpartyName` for Mercury, `$.merchant_name` for Plaid, or `f.memo` for CSVs). A few things worth knowing when using this pattern:

- **Merges stay in sync automatically:** If two duplicate counterparties are combined by moving lines to the survivor, the query above resolves the old bank name to the survivor with no separate alias table to maintain.
- **Shared payment rails appear under multiple counterparties:** Strings from Venmo, PayPal, Zelle, marketplaces, or generic wire/transfer memos often map to more than one counterparty (multiple rows for the same `bank_payee`), so the bank string alone isn't enough to identify the payee.
- **Noisy descriptors vs. existing counterparties:** Checking `SELECT id, name FROM counterparty ORDER BY name` alongside feed history makes it easy to spot store numbers (`HOME DEPOT #1245`), order codes (`AMAZON.COM*...`), or legal-vs.-trade name differences without creating duplicate counterparties.
