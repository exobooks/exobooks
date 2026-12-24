# Dimensions, classes, departments, and tags

In exobooks, **facets** (`facet` + `row_facet`, table ID 6) are realm-wide trees for shared hierarchical dimensions and labels (`Department:Engineering`, `Location:US:Austin`, `Tag:NeedsReview`), whereas **metadata** holds per-row open-ended facts, numbers, blobs, or unique external IDs.

Every facet root is **exclusive by default** (at most one facet from that root's tree per row). Set `"multivalued": true` on a root for many-to-many trees such as loose tags (`Tag` with `"placeholder": true, "multivalued": true`) or multi-campaign attribution. Facets apply only to the row they are assigned to: **transaction facets do not inherit to lines**, so dimensional line reports must query `row_facet` with `table_id = 4`. Use `GET /helpers/facets` (`api/helpers/facets.md`) to inspect facet trees with computed FQNs, `rootId`, and `rootMultivalued`.

## Pitfalls specific to exobooks facets

- **Avoid orphan top-level roots:** Don't create sibling values like `Engineering` and `Sales` with `"parentId": null`. Separate roots have independent exclusivity rules, so a line could carry both `Engineering` and `Sales` and there is no shared root to roll up under. Create a placeholder root (`Department`, `"parentId": null, "placeholder": true`) and put values beneath it.
- **Recategorizing an exclusive facet takes two mutations in order:** Exclusivity is checked on every mutation, not at commit end. Moving a row from one value to another under an exclusive root requires `unassign-facet` followed by `assign-facet` in the same `POST /commit`.
- **SQL roll-ups and double-counting:**
  - Always test facet membership with `EXISTS` (not a raw `JOIN row_facet`) when rolling up subtrees so a line carrying multiple facets in a multivalued subtree is never double-counted.
  - Group synthetic rows by `(kind, facet_id)` rather than display label alone so a real facet named `Unassigned` never merges with the synthetic `Unassigned` bucket.
  - When rolling up beneath a **non-placeholder** parent (e.g., `Department:Engineering`), include a separate `'direct'` branch for lines assigned directly to the parent itself alongside its child subtrees.
  - For a **multivalued** root, child buckets overlap; compute the independent total separately rather than summing bucket totals.
- **Historical hierarchy vs. HEAD:** Renaming or reparenting a facet (`update-facet`) recasts all earlier transactions when queried at HEAD. To read reports under the org chart as it existed at a past filing or close, pass `?commit=<id>` to `GET /helpers/facets` and `"commit": "<id>"` to `POST /query` — facet names, parents, and assignments are versioned with the books.
- **UI links survive renames:** Link users to lines matching a facet subtree via `/ledgers/<id>/lines/facet/<facetId>` ("Links to the UI", in the API documentation); using the numeric `facetId` keeps links valid across renames and moves.
