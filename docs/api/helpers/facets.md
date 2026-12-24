# `GET /helpers/facets`

The realm's facets as a tree, each with its fully qualified name, its root, and its effective cardinality: where a session learns the facets' ids, paths, and whether each root tree is exclusive or multivalued. The facets are in tree order: roots alphabetically by name, then the facets beneath each by name, a parent before its children.

```json
{"commit": "9b1a...",
 "facets": [
   {"id": 1, "fqn": "Department", "parentId": null, "rootId": 1, "placeholder": true, "multivalued": false, "rootMultivalued": false, "description": "Operating departments"},
   {"id": 2, "fqn": "Department:Engineering", "parentId": 1, "rootId": 1, "placeholder": false, "multivalued": false, "rootMultivalued": false},
   {"id": 3, "fqn": "Tag", "parentId": null, "rootId": 3, "placeholder": true, "multivalued": true, "rootMultivalued": true},
   {"id": 4, "fqn": "Tag:NeedsReview", "parentId": 3, "rootId": 3, "placeholder": false, "multivalued": false, "rootMultivalued": true}]}
```

| Field | What it is |
|---|---|
| `id`, `fqn` | The facet's id, and its fully qualified name: the names from its root down, joined with colons. |
| `parentId` | The id of the facet it is under, which is null for a root. |
| `rootId` | The id of the root facet at the top of its tree (its own `id` for a root). |
| `placeholder` | Whether it is a placeholder, which groups child facets and cannot be assigned to rows. |
| `multivalued` | The facet's stored `is_multivalued` flag (only true on multivalued roots). |
| `rootMultivalued` | The effective cardinality of the facet's tree (whether its root has `multivalued: true`). |
| `description` | Present when set. |

It takes only `?commit=<id>`, resolving the facet tree and paths as they existed at that commit. Facets are realm-wide, so there is no `ledgerId` parameter. The guide's recipe for dimensions, classes, departments, and tags shows how to structure roots and query dimensional breakdowns with SQL.

It is made of one query, sent via `POST /query`:

```sql
WITH RECURSIVE placed AS (
  SELECT id, parent_id, name,
         row_number() OVER (PARTITION BY parent_id ORDER BY name) AS place
  FROM facet),
tree(id, fqn, root_id, root_multivalued, sort_key) AS (
  SELECT p.id, p.name, p.id, f.is_multivalued, printf('%08d', p.place)
  FROM placed p JOIN facet f ON f.id = p.id
  WHERE p.parent_id IS NULL
  UNION ALL
  SELECT p.id, t.fqn || ':' || p.name, t.root_id, t.root_multivalued, t.sort_key || printf('%08d', p.place)
  FROM tree t JOIN placed p ON p.parent_id = t.id)
SELECT f.id, t.fqn, f.parent_id, t.root_id, f.is_placeholder AS placeholder,
       f.is_multivalued AS multivalued, t.root_multivalued, f.description
FROM tree t JOIN facet f ON f.id = t.id
ORDER BY t.sort_key
```

Each row becomes a facet object: column names become camelCase keys, `placeholder`, `multivalued`, and `rootMultivalued` become booleans (`1` -> `true`, `0` -> `false`), and null columns are omitted except `parentId`.
