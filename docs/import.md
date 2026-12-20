# Importing recipes

**Neues Rezept** (new recipe) has three tabs: **Von Hand** (by hand), **Von URL** (from a web address) and **Datei**
(file). Imported recipes belong to the shared collection like every other recipe.

## From a web address

Paste the address of a recipe page and press **Rezept laden** (load recipe). CookSwifty reads the recipe data the page
embeds for search engines (schema.org `Recipe` in JSON-LD; most recipe sites, e.g. Chefkoch, have it) and fills the
recipe form: title, description, servings, times, ingredients, steps (section names become headings), source address
and the image. **Nothing is saved until you press Speichern** (save), so check and adjust the form first.

- An address without `http://` or `https://` is tried with `https://`.
- If a recipe with the same source address (or, without one, the same title) exists, a hint with a link is shown;
  you can still save a second copy.
- The image is kept for an hour while you edit the form. If it cannot be loaded, the form says so.
- Pages without recipe data are rejected with a message; there is no guessing from the page text.

For safety CookSwifty only loads `http`/`https` addresses, never addresses in your local network or other reserved ranges, also not in IPv6 forms that carry such an
address (NAT64, 6to4) and not after a redirect, follows at most 5 redirects, gives up when a page does not answer for 10 seconds or takes more than 20 seconds in all and loads at most 5 MB of
HTML and 10 MB per image.

## From a file

Upload one file of up to 200 MB:

| File | Where it comes from |
|------|---------------------|
| Mealie ZIP of one recipe | Mealie recipe page → **⋮** → **Download** |
| Mealie ZIP of all recipes | Mealie **Data Management → Recipes** (`/group/data/recipes`): select all recipes, then **Export**; download the ZIP when it is ready |
| Mealie JSON | the JSON inside those ZIPs, or Mealie's JSON editor |
| schema.org JSON | a `Recipe` object, a list of them or a `@graph` |

ZIP files are read in memory; only the recipe JSON files and their `images/original.webp` are used, one recipe's image
at a time. Paths that point outside the archive are ignored. The limits count the bytes actually unpacked (not the sizes
the archive claims): at most 5 MB per recipe JSON, 10 MB per image and 1 GB in all; an archive over 1 GB is rejected.
A damaged or oversized entry only fails its own recipe (or image); the rest is imported.

The upload shows its progress in percent; only during the upload must the page stay open. Then the import runs on
the server and a progress page shows how many recipes are done. You may close it: the running or last import is
linked under **Neues Rezept → Datei** (new recipe → file). Each person runs one import at a time. The progress is kept
in memory for a day; after a restart it is gone, but the recipes created so far stay, and importing the file again
skips them.

After the import a summary lists what was **angelegt** (created, with links), **übersprungen** (skipped because it
already exists), **fehlerhaft** (failed, with the reason) and **angelegt, aber nicht alles übernommen** (created recipes
with a part left out, e.g. a comment without a matching account).
Importing the same file again creates nothing twice.

### What is taken over from Mealie

| Mealie | CookSwifty |
|--------|------------|
| name, description, notes | title; description with the notes appended |
| ingredients | one line each (`display`, else the original text, else quantity, unit, food and note); ingredient titles become headings |
| instructions | one step each; step titles become headings |
| servings / yield, times | servings and prepare, cook and total minutes |
| original URL | source: a web address is linked and used to find duplicates; plain text (e.g. „Recipe Keeper“) is kept as text |
| image | the recipe image |
| rating (average) | **your own** stars, rounded to whole stars |
| comments | with Mealie's date: an admin's import puts each comment under the account with the same user name (case-insensitive); anyone else's import takes over only their own comments |
| date added | the recipe's creation date |

Not taken over: categories, tags, tools, nutrition, assets, households and shopping lists. Comments that cannot be put
under an account (no CookSwifty account with the same user name, `preferred_username` from your OIDC provider, or
someone else's comment in a non-admin import) are listed in the summary. To bring over everyone's comments, let an
admin run the import.

## Reverse proxy

Uploads go through your reverse proxy, which must allow request bodies of 200 MB (see
[Installation](installation.md#reverse-proxy)); otherwise large Mealie exports fail before they reach CookSwifty.
