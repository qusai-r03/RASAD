# Municipal locality coverage — Weeks 5–6 integration

Updated 2026-12-24. RASD retains the existing 12 city IDs; city IDs are
application routing destinations, not IDs for every Jordanian municipality.

## Source-backed coverage

The registry covers the principal municipality's published locality rows,
plus selected explicitly documented city areas. English alternatives are
curated exact transliterations, not live-confirmed LocationIQ outputs.

| RASD destination | Additional records | Official source |
| --- | ---: | --- |
| Amman | 22 | [Greater Amman Municipality area directory](https://media.ammancity.gov.jo/AR/List/معلومات_اتصال_المناطق), [Tareq](https://www.ammancity.gov.jo/site_doc/tareq.pdf) |
| Irbid | 23 | [Ministry of Local Administration: Irbid](https://www.mola.gov.jo/AR/Pages/محافظة_إربد), [Greater Irbid Municipality areas](https://irbid.gov.jo/?page_id=7690), [municipal strategic plan](https://irbid.gov.jo/wp-content/uploads/2021/02/الخطة-الاستراتيجية-.pdf) |
| Salt | 8 | [Ministry: Balqa](https://mola.gov.jo/AR/Pages/محافظة_البلقاء) |
| Madaba | 7 | [Ministry: Madaba](https://mola.gov.jo/AR/Pages/محافظة_مأدبا) |
| Mafraq | 5 | [Ministry: Mafraq](https://www.mola.gov.jo/AR/Pages/محافظة_المفرق) |
| Jerash | 2 | [Ministry: Jerash](https://www.mola.gov.jo/AR/Pages/محافظة_جرش) |
| Ajloun | 4 | [Ministry: Ajloun](https://www.mola.gov.jo/AR/Pages/محافظة_عجلون) |
| Karak | 10 | [Ministry: Karak](https://www.mola.gov.jo/AR/Pages/محافظة_الكرك) |
| Tafilah | 7 | [Ministry: Tafilah](https://www.mola.gov.jo/AR/Pages/محافظة_الطفيلة) |
| Zarqa | 0 | [Ministry: Zarqa](https://mola.gov.jo/AR/Pages/محافظة_الزرقاء) — only the city is listed for Zarqa municipality |
| Maan | 0 | [Ministry: Maan](https://www.mola.gov.jo/AR/Pages/محافظة_معان) — only the city is listed for Greater Maan municipality |
| Aqaba | 4 | [ASEZA: documented city neighborhoods](https://aseza.jo/Ar/NewsDetails/inspects), [master plan](https://www.aseza.jo/Ar/Pages/الخطة_الشمولية); not the entire special economic zone |

92 additional locality records, 367 exact name entries including their Arabic
names. The full registry is in `backend/geography/municipal_localities.py`.

## Resolution contract

- Require Jordan (country_code=jo). Existing direct city/town names retain their
  mapping; a recognized contradictory governorate is rejected.
- Use city/town first, or village/hamlet if absent. Additional records need
  both an exact locality match and the corresponding exact governorate.
- No assignment from state, county, road, neighborhood or suburb alone.
- Do not silently map independent municipalities (Ramtha, Russeifa, Sahab,
  etc.) to the capital of their governorate.
- Bare Aydoun with Irbid maps to Irbid; full Aydoun Bani Hasan with Mafraq
  maps to Mafraq. Bare Aydoun with Mafraq does not map automatically.
- Verified GeoJSON remains authoritative for area assignment, including the
  original conflict check. A registry match alone leaves areaId/areaName null.
- No GPS change, no Firestore schema change, no new cities, no secret changes.

## Limitations and verification

This is an explicit allowlist, not a complete national boundary map.
Unknown spellings, unmapped neighborhoods and missing/unknown governorates
may still be rejected unless existing verified GeoJSON resolves them. The
Aqaba list is a verified subset, not an exhaustive list of city neighborhoods.
Other MOLA directories list principal-municipality localities rather than
every neighborhood. Additional names require source verification and tests.

Mocked address tests cover each curated alias, Arabic/English governorates,
independent municipalities, ambiguity, and rural address fields. Live
LocationIQ verification for every record requires actual geocoder responses;
the tests do not claim that those responses have all been observed.
