# Exporting and backups

Always write an export straight to a file (`curl -s ... -o <path>`) rather than reading it into your context.

- **Backups and full copies:** use `GET /export` (SQLite). It holds every ledger, feed, feed line and metadata value in the realm at one commit (though not the commit history). Note that amounts are binary bigdecs, so plain `sqlite3` can't sum them without decoding.
- **Diffing in git, searching, or viewing in Fava / Beancount tools:** use `GET /ledgers/<id>/beancount`. It is deterministic per commit and passes `bean-check`, but it is not a full backup: it exports one ledger and omits feeds, documents, attachments, links, commit history, and JSON object/array metadata.
