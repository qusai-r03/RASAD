# Dataset documentation

## Status and labels

The app's category confirmation screen contains four temporary choices:
`حفرة في الطريق`, `نفايات متراكمة`, `إنارة شوارع`, and `تسرب مياه`. These are
the only complaint labels used here; they are not yet a production taxonomy.
The evaluator uses stable identifiers shown in `evaluation/README.md`.
`unrelated` is reserved for negative examples and is not an app complaint type.

## Collected dataset snapshot

The audited snapshot contains 92 valid images: 20 in each of the four complaint
categories and 12 unrelated images. The 92 image files pass Pillow validation;
their Commons source page, author, and license metadata were checked against
Wikimedia Commons (92/92), and SHA-256 found zero byte-identical duplicates.
The importer downloads Wikimedia 960-pixel thumbnails to keep requests
practical; the original file page remains the license and attribution source.

Some Commons files are sequential photographs of one incident. These are
retained as distinct source images; zero byte-identical duplicates does not
mean that every sample depicts an independent incident.

Every image must have a manifest row with a relative path, expected category,
expected priority, source page, license, creator, title, and optional tags.
The manifest is the source of truth for image counts. Do not count unlisted files as dataset examples. Two visually reviewed
unrelated images (`street_lighting/012.jpg` and `street_lighting/020.jpg`)
remain in their original folder because the requested file relocation was
denied. Their manifest labels are `unrelated`; this is a known folder-layout
exception, not a change to the original image bytes.

## Sources and license handling

Candidate image sources are Wikimedia Commons and Openverse-indexed Creative
Commons media. For every retained image, preserve its original source page,
creator, license identifier/version, and title in `manifest.csv`. Only include
images whose source page confirms a license that permits redistribution;
attribute each author and retain any share-alike or non-commercial conditions.
Images are stored without synthetic content. Exact duplicate bytes are rejected
by SHA-256 during manifest validation.

## Image layout

```text
evaluation/dataset/
  manifest.csv
  images/
    pothole/
    garbage_accumulation/
    street_lighting/
    water_leak/
    unrelated/
```

Quality tags such as `edge_case`, `dark`, `blurry`, and `multi_issue` describe
the original photograph; they must not be used to imply that an image was
artificially altered. Current visual-review counts are 7 `edge_case`, 2 `dark`,
1 `blurry`, and 3 `multi_issue` tags; tags may overlap.

## Expected priority

The current backend stores `priority="medium"` for every submitted report,
while the confirmation screen temporarily displays a high severity value.
Until the team defines a priority policy, use `medium` only when testing the
backend's current persisted value and do not claim it is an image-derived
ground-truth severity. Unrelated samples use `not_applicable`.

## Quality coverage

The manifest includes tagged dark/low-light examples
(`images/pothole/002.jpg` and `images/street_lighting/010.jpg`), an ambiguous
small pothole, and difficult lighting/damage examples (`edge_case`); three
garbage samples depict multiple issues (`multi_issue`). The images are
unmodified source photographs; some were downloaded as Wikimedia's
proportion-preserving thumbnail rendition. No local image edits were made.

Each complaint-category target and the unrelated-image target is met in this
snapshot. `medium` on complaint records reproduces the backend's fixed stored
priority; it is not visual ground truth or a priority inferred from the image.
Unrelated samples use `not_applicable`. Before treating the collection as a
final benchmark, have a domain reviewer check scene-level duplication,
relevance, and priority labels.

To extend or recreate the Commons collection, run
`python evaluation/dataset/import_wikimedia_commons.py`. It only accepts
redistributable Commons licenses, records attribution in the manifest, verifies
image bytes, and avoids exact duplicate content.
