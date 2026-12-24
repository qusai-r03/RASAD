# Test register

2026-12-23 — `python -m unittest discover -s evaluation/tests -v`
reported 12 tests passing, covering current response parsing, unknown and
manual-priority behavior, image/path/duplicate validation, error handling,
metrics and CSV generation. HTTP responses are mocked; no Gemini API was
called. Historical mock results and the legacy dataset remain in the original
branch. They do not constitute real classifier accuracy.
