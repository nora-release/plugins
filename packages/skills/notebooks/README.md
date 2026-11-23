# Notebooks

Lets Nora's agent read and edit Jupyter notebooks (.ipynb).

## What it can do

- List a notebook's cells.
- Replace, insert and delete code and Markdown cells without breaking the file.
- Clear outputs, or run the whole notebook.

## Try asking

- "Add a cell after the data load that plots the monthly totals."
- "Clear the outputs in analysis.ipynb."
- "Rerun this notebook and tell me which cell fails."

## Requirements

Python 3. Running or clearing a notebook uses Jupyter, through [`uv`](https://docs.astral.sh/uv/) when it isn't installed.
