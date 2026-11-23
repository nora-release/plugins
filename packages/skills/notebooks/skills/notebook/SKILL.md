---
name: notebook
description: |
  Read and edit Jupyter notebooks (.ipynb): list cells, replace a cell's source, insert or delete cells, clear outputs.
  Use whenever a task touches an .ipynb file.
metadata:
  displayName: Notebook
  icon: book.pages
  color: orange
  placeholder: Say which notebook and what to change
---

# Notebook

An .ipynb file is JSON. Edit it with a small Python script so the structure stays valid; do not hand-edit the JSON with `edit`, where one misplaced quote breaks the whole notebook.

## List cells

```bash
python3 - "$NB" <<'PY'
import json, sys
nb = json.load(open(sys.argv[1]))
for i, c in enumerate(nb["cells"]):
    src = "".join(c.get("source", []))
    first = src.splitlines()[0][:80] if src else ""
    print(f"{i}: [{c['cell_type']}] id={c.get('id','-')} | {first}")
PY
```

## Change cells

One helper covers replace, insert, and delete. Source lines keep their trailing `\n` except the last.

```bash
python3 - "$NB" replace 3 "$(cat new_cell.py)" <<'PY'
import json, sys, uuid
path, op, index = sys.argv[1], sys.argv[2], int(sys.argv[3])
text = sys.argv[4] if len(sys.argv) > 4 else ""
kind = sys.argv[5] if len(sys.argv) > 5 else "code"
nb = json.load(open(path))
lines = text.splitlines(keepends=True)
def cell():
    c = {"id": uuid.uuid4().hex[:8], "cell_type": kind, "metadata": {}, "source": lines}
    if kind == "code":
        c.update(outputs=[], execution_count=None)
    return c
if op == "replace":
    nb["cells"][index]["source"] = lines
elif op == "insert":          # insert before index; use len(cells) to append
    nb["cells"].insert(index, cell())
elif op == "delete":
    del nb["cells"][index]
json.dump(nb, open(path, "w"), indent=1, ensure_ascii=False)
open(path, "a").write("\n")
PY
```

Usage: `replace <i> <text>`, `insert <i> <text> [code|markdown]`, `delete <i>`.

## Clear outputs / run

```bash
jupyter nbconvert --clear-output --inplace "$NB"
jupyter nbconvert --to notebook --execute --inplace "$NB"
```

If `jupyter` is missing, `uv run --with jupyter jupyter nbconvert …` runs it without installing.

## Rules

- List the cells first; indexes shift after an insert or delete.
- Keep a copy (`cp "$NB" "$NB.bak"`) before big edits, and remove it when done.
