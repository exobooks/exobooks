# Exporting and backups

Write exports straight to a file (`curl -s ... -o <path>`) rather than reading them into your context. Neither export carries `untrueBalanceAssertions`, so check `GET /helpers/problems?commit=<id>` (`api/helpers/problems.md`) at the export's commit before reporting from it.

- **Exporting to [SQLite](https://sqlite.org/):** call `GET /export` ("The export: `GET /export`", in the core's documentation). Includes every table of the realm at one commit, but omits commit history; amounts are binary bigdecs, so plain `sqlite3` cannot sum them without decoding.
- **Exporting to [Beancount](https://beancount.github.io/):** call `GET /helpers/export/beancount?ledgerId=<id>` (`api/helpers/export/beancount.md`). Exports one ledger deterministically per commit and passes `bean-check`, but omits feeds, documents, links, checkpoints, statements, balance assertions, and commit history, so it is not a full backup.
