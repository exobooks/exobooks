-- exobooks ledger schema: the tables a realm's books are in, and what each
-- table and column means.
--
-- Written for exobase. Invariants the DDL does not state are in comments here,
-- enforced by the server.
-- The table of transactions is named transaction, bare, which exobase quotes
-- in the SQL it makes of this file: TRANSACTION is a keyword of SQLite, so
-- plain sqlite3 loads that SQL and not this file. Run with PRAGMA
-- foreign_keys = ON.
--
-- Conventions
--   ids        INTEGER PRIMARY KEY AUTOINCREMENT, unique per table, assigned
--              by the write path. A row named from another table is
--              (table_id, row_id), table ids below. Global ids rejected.
--              exobooks generates them; the user and agents never choose one.
--   name       a column named name is an identifier that the user or an agent
--              gives a row, and is unique, so that a create with ifAbsent can
--              find the row it made by it, unless the row is identified by its
--              content instead (a file by its hash). A hierarchical name is
--              unique as a path: an account's within its ledger
--              (Assets:Checking), a facet's within the realm. commodity.code is
--              such an identifier too.
--              Text that only labels or describes a row, and need not be
--              unique, is display_name or description.
--   booleans   INTEGER 0 or 1, column name prefixed is_.
--   instants   columns named at or suffixed _at: INTEGER seconds since 1970-01-01T00:00:00Z,
--              no sub-second part, no zone (a point in time, like
--              java.time.Instant truncated to seconds). Convert with
--              unixepoch('2026-11-03T14:02:11-05:00') and
--              strftime('%Y-%m-%dT%H:%M:%SZ', x, 'unixepoch'), which gives
--              '2026-11-03T19:02:11Z', the form a commit takes an instant in.
--              datetime(x, 'unixepoch') gives '2026-11-03 19:02:11', with a
--              space and no zone, which a commit refuses.
--   dates      columns named date or suffixed _on, and through_date: TEXT
--              'YYYY-MM-DD', a calendar day with no time of day and no zone,
--              four digits of year so dates sort and compare as text. A prefix
--              picks out a month or a year: date LIKE '2024-03-%'. A report
--              "as of" a date D includes every line dated D: date <= D.
--   decimals   BLOB: a bigdec, a decimal of arbitrary precision and scale in
--              a binary encoding, never text. Columns: line.amount,
--              line_conversion.amount, feed_line.amount,
--              balance_assertion.amount, and statement's opening_balance,
--              closing_balance, positive_total and negative_total. Its bytes
--              sort the way the values do, so ORDER BY, min, max, =, GROUP BY
--              and indexes work on them as they are. The SQLite that exobase
--              bundles has bigdec_ functions for the rest: bigdec('-12.50')
--              for a literal, bigdec_text(x) to read one, bigdec_sum(x) for an
--              exact sum. A decimal column has CHECK (bigdec_valid(...)),
--              which marks it as one, and refuses anything else.
--              Sign: positive is a debit (beancount).
--   commodity  a row of the commodity table, by id, so the line table stays
--              small. A currency is a commodity like any other.
--   memo       free text on a transaction and on a line; the same word for both.
--   metadata   not a column: the metadata table, indexed by key
--              and value; structured values are JSONB.
--   names      "ledger", not "entity", for a set of books. Table names
--              are singular.
--   foreign keys are declared.
--
-- Table ids, used wherever a row names a row of another table
-- (metadata.table_id, row_facet.table_id, attachment.table_id), small integers
-- because they are in every row of those tables:
--   1 ledger   2 account   3 transaction   4 line   5 counterparty   6 facet   7 commodity
--   9 feed   10 feed_line   11 document   12 link   13 checkpoint
--   14 statement   15 balance_assertion
--   (line_conversion, line_feed_line, document_content and link_line rows are
--   addressed through their parent row.)

-- A set of books: a company, a person, a household, a fund. The industry says
-- "entity"; we say ledger. One database, a realm, holds many
-- ledgers. No home currency and no time zone: reports take their target
-- commodity as a parameter, dating an instant takes a time zone from the
-- writer, and ledger-level defaults stay with the agent or in metadata.
CREATE TABLE ledger (
  id   INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL
) STRICT;
CREATE UNIQUE INDEX ledger_name ON ledger (name);

-- What an amount is a quantity of: a currency (USD, EUR), a company's shares
-- (NVDA), a kind of tire. A line holds an amount of one commodity; accounts
-- hold any mix. Cost basis and lots (beancount's {cost}) are not here yet.
CREATE TABLE commodity (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  code        TEXT NOT NULL,                  -- 'USD', 'NVDA'; beancount's commodity name
  description TEXT                            -- 'US dollar', 'NVIDIA common stock'
) STRICT;
CREATE UNIQUE INDEX commodity_code ON commodity (code);

-- Chart of accounts. A tree per ledger: the six roots have parent_id NULL
-- and names Assets, Liabilities, Equity, Income, Expenses, Unknown; everything
-- else has a parent in the same ledger. The accounts under Unknown hold the
-- other side of what isn't known yet, such as an imported line nobody has
-- categorized, so the lines under it are what is left to resolve. No account
-- type: no field is privileged until a feature needs it. No commodity. Deleting
-- an account that has lines is an application error; it is closed instead,
-- with a close date.
--   is_placeholder: may hold sub-accounts, never lines (GnuCash's word). The
--              six roots are always placeholders.
--   opened_on / closed_on: optional dates; the account's life runs from
--              opened_on through closed_on, both days included, unbounded on
--              a NULL side. A line is inside it by its date: a line dated on
--              the opening day or the closing day is inside.
--   description: optional free text saying what belongs in the account.
CREATE TABLE account (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  ledger_id      INTEGER NOT NULL REFERENCES ledger (id),
  parent_id      INTEGER REFERENCES account (id),   -- NULL only for the six roots
  name           TEXT NOT NULL,               -- one path segment; the path is derived
  is_placeholder INTEGER NOT NULL DEFAULT 0,
  opened_on      TEXT,
  closed_on      TEXT,
  description    TEXT
) STRICT;
CREATE INDEX account_parent ON account (parent_id);
CREATE INDEX account_ledger ON account (ledger_id);
-- Sibling names unique; the same name may recur elsewhere in the tree.
-- NULL parent_id (roots) is not covered by a UNIQUE index in SQLite; the
-- application keeps the six roots unique per ledger.
CREATE UNIQUE INDEX account_sibling_name ON account (ledger_id, parent_id, name);

-- Vendors, customers, employees, banks: anyone on the other side of a line.
-- One record whichever direction the money goes. Shared across a
-- database's ledgers so a household and its companies can share one vendor.
-- Kind, address, etc. are metadata until a feature needs them; name is
-- privileged so the UI has something to show. Two counterparties with the
-- same everyday name are told apart in their names.
CREATE TABLE counterparty (
  id   INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL
) STRICT;
CREATE UNIQUE INDEX counterparty_name ON counterparty (name);

-- A transaction: the thing that ties lines together. No date: every line has
-- its own, so a transfer settling on two days, or a depreciation schedule, is
-- one transaction. No ledger_id: a transaction belongs to the ledgers of its
-- lines' accounts, and may span two. No type: inferred from the lines, or
-- metadata.
-- Invariant (beancount's, per date): the lines' weights sum to zero per
-- ledger, commodity and date, where a line's weight is its amount in its
-- commodity, or its line_conversion amount in that commodity when it has one.
CREATE TABLE transaction (
  id   INTEGER PRIMARY KEY AUTOINCREMENT,
  memo TEXT
) STRICT;

-- A line: one posting (beancount "posting", QuickBooks "split").
--   date:  the accounting date, always present, and the authority: reports,
--          balances and queries read it.
--   at:    optional instant, when the source knew it. A core write never
--          derives date from at: whoever writes the line gives both. (The
--          import-feed-lines helper dates a line from a feed line's instant,
--          in the time zone its caller gives, when the feed line has no
--          transacted_on.)
--   amount, commodity_id: how much, of which commodity. What that was
--          worth in another commodity, when that matters, is line_conversion.
--   counterparty_id: on the line, not the transaction, because QuickBooks puts
--          customers on lines, and vendors go there the same way.
--   statement_id: the reconciled statement that lists the line, which is
--          where the institution posted it; NULL while none does. A line on
--          none, in a span that reconciled statements and a balance assertion
--          both cover, is a problem (a stranded line).
CREATE TABLE line (
  id                INTEGER PRIMARY KEY AUTOINCREMENT,
  transaction_id    INTEGER NOT NULL REFERENCES transaction (id),
  account_id        INTEGER NOT NULL REFERENCES account (id),
  amount            BLOB NOT NULL CHECK (bigdec_valid(amount)),
  commodity_id      INTEGER NOT NULL REFERENCES commodity (id),
  date              TEXT NOT NULL,
  at                INTEGER,
  counterparty_id   INTEGER REFERENCES counterparty (id),
  memo              TEXT,
  statement_id      INTEGER REFERENCES statement (id)
) STRICT;
CREATE INDEX line_transaction ON line (transaction_id);
CREATE INDEX line_account_date ON line (account_id, date);
CREATE INDEX line_date ON line (date);
CREATE INDEX line_counterparty ON line (counterparty_id);
CREATE INDEX line_statement ON line (statement_id);

-- A line's value in another commodity: the converted total, not a
-- per-unit rate, so it is exact ("these 3 EUR were 3.25 USD") and the balance
-- invariant is a plain sum. Beancount's "@@" on a posting, the total price;
-- QuickBooks' home amount. One row per line that needs it,
-- in a side table so the line table stays compact and so cost basis (lot
-- date, label, cost versus price: beancount's "{...}") can join it later
-- without widening line.
--   amount: the same sign as the line's amount.
--   commodity_id: the commodity the line is being valued in.
CREATE TABLE line_conversion (
  line_id      INTEGER PRIMARY KEY REFERENCES line (id),
  amount       BLOB NOT NULL CHECK (bigdec_valid(amount)),
  commodity_id INTEGER NOT NULL REFERENCES commodity (id)
) STRICT;

-- Hierarchical accounting dimensions and labels (Department:Engineering,
-- Tag:NeedsReview); exclusive — at most one facet per root tree on a row — by
-- default unless the root sets is_multivalued = 1 (JSON multivalued: true).
-- Realm-wide (no ledger_id), like counterparty and metadata_key.
--   name:           one path segment (non-blank, no ':'); unique per parent
--                   and unique across roots (parent_id IS NULL, enforced by
--                   the application).
--   is_placeholder: groups child facets, is never assigned to rows.
--   is_multivalued: root-only (CHECK below); 0 = exclusive tree, 1 = many-to-many
--                   tree (e.g. a Tag root for loose labels).
--   description:    optional free text saying what belongs under the facet.
CREATE TABLE facet (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  parent_id      INTEGER REFERENCES facet (id),
  name           TEXT NOT NULL,
  is_placeholder INTEGER NOT NULL DEFAULT 0,
  is_multivalued INTEGER NOT NULL DEFAULT 0,
  description    TEXT,
  CHECK (parent_id IS NULL OR is_multivalued = 0)
) STRICT;
CREATE INDEX facet_parent ON facet (parent_id);
CREATE UNIQUE INDEX facet_sibling_name ON facet (parent_id, name);

-- A facet assigned to a row of any table: table_id is a table id (above),
-- row_id the row.
CREATE TABLE row_facet (
  facet_id INTEGER NOT NULL REFERENCES facet (id),
  table_id INTEGER NOT NULL,
  row_id   INTEGER NOT NULL,
  PRIMARY KEY (facet_id, table_id, row_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX row_facet_row ON row_facet (table_id, row_id);

-- Metadata keys: every key is declared once via create-metadata-key, so
-- metadata rows carry a small integer instead of the string, and agents can
-- list what keys exist and what they mean.
--   name:  the key as users and agents write it, e.g. 'qbo.id', 'invoice.number'.
--          By convention <namespace>.<key>, with a namespace of the user's
--          choosing that keeps related keys together. A name starting with
--          'exobooks.' is one of the keys exobooks defines, which the API
--          documentation lists: create-metadata-key takes no other.
-- No value type per key for now (values are any type); an exobooks notion of
-- value types, including values that name a row of a table, is not designed.
--   is_unique: no two rows in the realm (across all tables and ledgers) have
--          the same value for this key, so a value names one row: an external
--          id such as 'qbo.<company>.id' or 'mercury.id'. Enforced by the write
--          path.
CREATE TABLE metadata_key (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  name        TEXT NOT NULL,
  description TEXT,
  is_unique   INTEGER NOT NULL DEFAULT 0
) STRICT;
CREATE UNIQUE INDEX metadata_key_name ON metadata_key (name);

-- Metadata values: one value per key per row of any table,
-- single-valued by the primary key for now. A lookup by key and value
-- is an index probe, not a scan: "the line whose qbo.id is
-- <company>/Purchase/42", "lines whose invoice.number is 104".
--   table_id / row_id: the row, by table id (above) and the row's id. Named
--          row_id, not rowid: the bare word is SQLite's implicit key.
--   value: ANY, so integers, reals and text are stored natively and compare
--          and sort as such in the index; booleans as 0 / 1 (SQLite has no
--          boolean); objects and arrays as JSONB (write with jsonb(?), read
--          with json() or json_extract()). Never NULL: absence is no row.
-- A key declared is_unique has at most one row per value across the whole
-- realm, which the write path enforces.
CREATE TABLE metadata (
  table_id INTEGER NOT NULL,
  row_id   INTEGER NOT NULL,
  key_id   INTEGER NOT NULL REFERENCES metadata_key (id),
  value    ANY NOT NULL,
  PRIMARY KEY (table_id, row_id, key_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX metadata_key_value ON metadata (key_id, value);

-- A feed: a source of transaction data for one account at a bank, a card or
-- anywhere else, whether it is fed continually (a Plaid connection) or once (a
-- CSV). Its records are feed lines, which an agent imports into the ledger as
-- lines of transactions.
--   display_name: what the feed is called, such as 'Checking CSV'; not unique,
--          so a unique metadata key names a feed, such as the source's id for it.
--   account_id: the ledger account the feed's lines are imported to, and so its
--          ledger; NULL until an agent associates one.
CREATE TABLE feed (
  id           INTEGER PRIMARY KEY AUTOINCREMENT,
  display_name TEXT NOT NULL,
  account_id   INTEGER REFERENCES account (id)
) STRICT;
CREATE INDEX feed_account ON feed (account_id);

-- One record from a feed, as its source gave it: what a bank calls a
-- transaction. Feed lines can be changed after they are written, as when the
-- source revises a record, independently of the ledger lines imported from them.
-- A feed line has up to two days and two instants, each as its source gives
-- it. Nothing on a feed line depends on the books it is imported into: a day
-- that takes a time zone to work out is worked out when a ledger
-- line is dated, and written there (line.date).
--   posted_on, posted_at: when the institution posted it to the account.
--          posted_on is that day in the calendar the institution keeps,
--          which is nearly always the day its statement lists it under;
--          which lines a statement lists is line.statement_id's to say.
--          Always present: a feed holds what has posted, and no pending
--          transactions.
--   transacted_on, transacted_at: when it happened, where the source says so
--          apart from when it posted: the day a card was charged, for one.
--          transacted_on is that day as the source gives it, and NULL when
--          the source gives no such day, also when it gives the instant,
--          which is then transacted_at alone. Never worked out from
--          transacted_at, and not a copy of posted_on: NULL says the source
--          gave none.
--   The two days can be in different calendars, so nothing orders them: a
--   charge that its source dates where it was made, in Tokyo just after
--   midnight on January 2, and that posts within the hour is posted on
--   January 1 by an institution that keeps UTC days.
--   amount: in the books' sign for the feed's account.
--   record: the source's record, whole, as JSON text; a CSV's row as an object.
--   is_excluded: the agent decided not to import it, such as a duplicate or a
--          personal charge on a company card; note says why.
-- A feed line is imported while a line_feed_line row names it.
CREATE TABLE feed_line (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  feed_id       INTEGER NOT NULL REFERENCES feed (id),
  posted_on     TEXT NOT NULL,
  posted_at     INTEGER,
  transacted_on TEXT,
  transacted_at INTEGER,
  amount        BLOB NOT NULL CHECK (bigdec_valid(amount)),
  commodity_id  INTEGER NOT NULL REFERENCES commodity (id),
  memo          TEXT,
  record        TEXT CHECK (json_valid(record)),
  is_excluded   INTEGER NOT NULL DEFAULT 0,
  note          TEXT
) STRICT;
CREATE INDEX feed_line_feed_posted_on ON feed_line (feed_id, posted_on);

-- Which ledger lines were imported from which feed lines; several ledger lines
-- can name one feed line. A feed line can't be deleted while a row here names
-- it, and is unimported again once none does: when the last ledger line linked
-- to it is deleted or unlinked.
CREATE TABLE line_feed_line (
  line_id      INTEGER NOT NULL REFERENCES line (id),
  feed_line_id INTEGER NOT NULL REFERENCES feed_line (id),
  PRIMARY KEY (line_id, feed_line_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX line_feed_line_feed_line ON line_feed_line (feed_line_id);

-- A file kept with the books: an invoice, a receipt, a bank statement, a
-- closing statement, a filed return. Content-deduplicated by its lowercase hex
-- SHA-256 hash; may exist before it is attached to any line or transaction, and
-- carries metadata and facets under table_id 11.
CREATE TABLE document (
  id         INTEGER PRIMARY KEY AUTOINCREMENT,
  sha256     TEXT NOT NULL UNIQUE,
  name       TEXT NOT NULL,
  media_type TEXT NOT NULL,
  size       INTEGER NOT NULL,
  note       TEXT
) STRICT;

-- The raw bytes of a document, in a 1:1 side table so editing a document's
-- name, note, metadata or attachments never writes its bytes into another
-- commit, and queries on document don't pull file bytes.
CREATE TABLE document_content (
  document_id INTEGER PRIMARY KEY REFERENCES document (id),
  data        BLOB NOT NULL
) STRICT;

-- Which documents are attached to which rows of any table (transaction, line,
-- counterparty, account, ledger, link, checkpoint, ...). Deleting a row
-- removes its attachments without deleting the document.
CREATE TABLE attachment (
  document_id INTEGER NOT NULL REFERENCES document (id),
  table_id    INTEGER NOT NULL,
  row_id      INTEGER NOT NULL,
  PRIMARY KEY (document_id, table_id, row_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX attachment_row ON attachment (table_id, row_id);

-- A group of related lines: a bill's payable line and its payment lines, a
-- receivable and its collections, a purchase and its refund, two charges for
-- one order, a prepaid or accrual and its settlement. Carries metadata, facets
-- and attachments under table_id 12.
CREATE TABLE link (
  id   INTEGER PRIMARY KEY AUTOINCREMENT,
  note TEXT
) STRICT;

-- The lines in each link group. Deleting a line removes it from its links.
CREATE TABLE link_line (
  link_id INTEGER NOT NULL REFERENCES link (id),
  line_id INTEGER NOT NULL REFERENCES line (id),
  PRIMARY KEY (link_id, line_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX link_line_line ON link_line (line_id);

-- A named commit in the realm's history: a tax filing, an audited balance sheet,
-- a lender or board package, or a save point before a large cleanup. Carries
-- metadata, facets and attachments under table_id 13.
--   ledger_id: optional; NULL for a realm-level checkpoint.
--   name: unique within ledger_id, and unique across realm-level checkpoints
--         (NULL ledger_id is not covered by SQLite's UNIQUE index; the
--         application enforces uniqueness there).
--   commit_id: a commit UUID of this realm, validated on write.
--   through_date: optional YYYY-MM-DD (inclusive). Requires ledger_id. When
--         set, a commit or undo that would change figures in that ledger on or
--         before through_date is refused 409 with a checkpoint-changed warning
--         naming this checkpoint, and commits nothing, unless overrideWarnings
--         names the checkpoint and the request carries a non-blank message.
CREATE TABLE checkpoint (
  id           INTEGER PRIMARY KEY AUTOINCREMENT,
  ledger_id    INTEGER REFERENCES ledger (id),
  name         TEXT NOT NULL,
  commit_id    TEXT NOT NULL,
  through_date TEXT,
  note         TEXT
) STRICT;
CREATE UNIQUE INDEX checkpoint_ledger_name ON checkpoint (ledger_id, name);
CREATE INDEX checkpoint_ledger_through ON checkpoint (ledger_id, through_date);

-- What an institution says about one account and its sub-accounts, in one
-- commodity, for a period (both days included, the institution's calendar).
-- Unreconciled (is_reconciled = 0), it has the document's figures and no
-- lines; reconciled, its lines (line.statement_id) account for its whole
-- movement: they are in its account or beneath it, in its commodity, and sum
-- to the movement its balances or its totals give, and to each total it
-- gives. No account has one in a commodity while an account above it has. A
-- commit or undo that would leave either broken is refused. One that would
-- change a reconciled statement (its figures, its period, which lines are on
-- it, or the account, commodity or amount of one of them) is refused 409 with
-- a warning naming it, and commits nothing, unless overrideWarnings names it
-- and the request carries a non-blank message. Carries metadata, facets and
-- attachments under table_id 14.
--   opening_balance, closing_balance, positive_total, negative_total: the
--          document's figures in the books' sign (positive_total >= 0,
--          negative_total <= 0, strictly by sign rather than debit/credit).
--   discrepancy_line_id: the one line on it that no document shows, its
--          discrepancy: what nobody can explain of its movement, booked
--          against an account under Unknown. A statement that has one is held
--          to its movement and not to its totals.
CREATE TABLE statement (
  id                  INTEGER PRIMARY KEY AUTOINCREMENT,
  account_id          INTEGER NOT NULL REFERENCES account (id),
  commodity_id        INTEGER NOT NULL REFERENCES commodity (id),
  starts_on           TEXT NOT NULL,
  ends_on             TEXT NOT NULL,
  opening_balance     BLOB CHECK (bigdec_valid(opening_balance)),
  closing_balance     BLOB CHECK (bigdec_valid(closing_balance)),
  positive_total      BLOB CHECK (bigdec_valid(positive_total)),
  negative_total      BLOB CHECK (bigdec_valid(negative_total)),
  is_reconciled       INTEGER NOT NULL DEFAULT 0 CHECK (is_reconciled IN (0, 1)),
  discrepancy_line_id INTEGER REFERENCES line (id),
  note                TEXT,
  CHECK (starts_on <= ends_on),
  CHECK (positive_total >= bigdec('0')),
  CHECK (negative_total <= bigdec('0')),
  CHECK (is_reconciled = 1 OR discrepancy_line_id IS NULL),
  CHECK (is_reconciled = 0
         OR (opening_balance IS NOT NULL AND closing_balance IS NOT NULL)
         OR (positive_total IS NOT NULL AND negative_total IS NOT NULL))
) STRICT;
CREATE UNIQUE INDEX statement_key ON statement (account_id, commodity_id, ends_on);

-- A balance assertion: a claim that the lines of an account and its
-- sub-accounts in a commodity, dated on or before through_date, sum to amount. It
-- is each line's own amount that counts, never its line_conversion's. True or
-- untrue at any commit; an untrue one is a problem, and refuses no write. A commit or undo that would make a true one untrue, or
-- change one's amount or delete it, is refused 409 with a warning naming it,
-- and commits nothing, unless overrideWarnings names it and the request
-- carries a non-blank message. Carries metadata, facets and attachments under
-- table_id 15.
--   through_date: the day, by the books' own dates (line.date), whose end the
--          amount is the balance at.
--   basis_statement_id: the reconciled statement its writer rested the
--          figure on, of the same account and commodity, ending on
--          through_date. NULL: note says where the figure came from.
CREATE TABLE balance_assertion (
  id                 INTEGER PRIMARY KEY AUTOINCREMENT,
  account_id         INTEGER NOT NULL REFERENCES account (id),
  commodity_id       INTEGER NOT NULL REFERENCES commodity (id),
  through_date       TEXT NOT NULL,
  amount             BLOB NOT NULL CHECK (bigdec_valid(amount)),
  basis_statement_id INTEGER REFERENCES statement (id),
  note               TEXT,
  CHECK (basis_statement_id IS NOT NULL OR (note IS NOT NULL AND note <> ''))
) STRICT;
CREATE UNIQUE INDEX balance_assertion_key ON balance_assertion (account_id, commodity_id, through_date);
CREATE INDEX balance_assertion_basis_statement ON balance_assertion (basis_statement_id);
