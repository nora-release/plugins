# Presentations

Lets Nora's agent create and revise PowerPoint decks you can keep editing.

## What it can do

- **Plan** the story and a visual direction from your topic, audience and sources.
- **Build** an editable .pptx: native text, tables and charts, speaker notes, and generated images where a slide needs one.
- **Revise** an existing deck or build on your template.
- **Review** every slide as an image and fix overflow, overlap and contrast before handing it back.

## Try asking

- "Make a 10-slide pitch for our app from this one-pager."
- "Turn this report into a deck for the team meeting."
- "Restyle this PPT with our brand colors."

## Requirements

The agent runs `python-pptx` through [`uv`](https://docs.astral.sh/uv/). Slide review uses LibreOffice and Poppler (`pdftoppm`); the agent asks before installing them.
