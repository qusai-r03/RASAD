# Jordan report areas

Source: SALB via OCHA HDX, [Jordan COD-AB v01](https://data.humdata.org/dataset/cod-ab-jor), valid from 11 April 2019, [CC BY 3.0 IGO](https://creativecommons.org/licenses/by/3.0/igo/). Archive SHA256 3d32813353cec50581393e1597860516ccf571960ad58d95218c712d5bc07353. RASD retained ADM3 geometry and adapted properties, using adm3_srcid for areaId, adding Arabic display labels and a governorate compatibility key. No endorsement is implied. These 89 administrative subdistricts are broader than neighborhoods and are not municipal jurisdiction boundaries.

Keep LOCATIONIQ_API_KEY set. Leave RASD_GEOJSON_PATH unset for the bundled layer. Do not point that variable at the ADM3 file. LocationIQ and the existing locality rules authorize a supported city independently. A point must be strictly inside one compatible subdistrict. Ambiguous or incompatible points remain unassigned. Custom city polygons still take precedence. The live LocationIQ path ignores the synthetic demo filename.

Use latitude then longitude. In the Android emulator set a single location before submitting a test report. Refresh the dashboard of an employee assigned to the matching city. Area totals include awaiting review. Official category counts require approval.

| City | Latitude | Longitude | ID | Area |
|---|---:|---:|---|---|
| Amman |32.015|35.873|JO11041|الجامعة|
| Amman |31.952|35.934|JO11011|قصبة عمان|
| Amman |31.987|35.994|JO11021|ماركا|
| Amman |31.960|35.820|JO11051|وادي السير|
| Irbid |32.555|35.850|JO21011|قصبة إربد|
| Irbid |32.502|35.860|JO21061|بني عبيد|

For coordinates across all 12 governorates see backend/geography/test_jordan_areas.py. LocationIQ acceptance needs live testing.

From the repository root with authorized Application Default Credentials run
python -m backend.backfill_areas --project rasd-5896e
for read-only counts. No IDs or coordinates are printed. Reads may incur costs. Review the counts and back up before explicitly appending --apply to write. Each write rechecks the report in a transaction and only sets a missing area pair. Existing or partial labels, unresolved proposals, incomplete coordinates, unconfirmed corrections and conflicts are skipped. Applied official coordinates take priority. Neither GPS nor city assignments are edited. Refresh the employee dashboard after changes.
