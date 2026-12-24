# Dataset plan — current team taxonomy

The legacy snapshot on the original branch contains 20 pothole, 20 garbage,
20 street-light, 20 water-leak and 12 unrelated labeled photos (92 total).
It was documented as having zero byte-identical duplicates, but some incidents
have multiple views. This is historical evidence, not a completed benchmark
for the new classes. Preserve source and license metadata locally.

| Team label | Existing candidate pool | Next step |
|---|---|---|
| pothole | 20 | Review for privacy, relevance and independent incidents |
| garbage | 20 (formerly garbage_accumulation) | Review and map the label |
| damaged_sidewalk | Not established | Collect and independently label |
| stray_dogs | Not established | Collect and independently label; ownership/abandonment may be ambiguous |
| unknown | 12 formerly unrelated; old out-of-scope classes are additional candidates | Review independently and retain ambiguous cases as unknown |

Follow the team pilot plan: four distinct examples per known class plus four
unknowns (20 cases). Expand only after coordinating budget and quota with Qusai.
Use separate, privacy-cleared images for prompt development and held-out tests.
Never upload images or raw results to GitHub; use `evaluation/private/dataset/`
or the backend team's existing private evaluation directory. Check visible
people, plates, addresses, metadata, attribution, and near-duplicates before
sharing images with the provider. A source license alone does not establish
privacy clearance.

Create the local `manifest.csv` from the header in
`manifest_template.csv`. Record categories before seeing predictions. Priority
is an independently reviewed visible-severity proxy, not the actual municipal
priority. Use `not_applicable` when no valid severity label exists. Do not
reuse the previous fixed medium placeholder as ground truth.

Rubric (provisional; obtain independent review): low = minor damage with
ample passage; medium = partial obstruction; high = near-total obstruction
or a clear major hazard. Unknown/insufficient evidence is ungraded.
