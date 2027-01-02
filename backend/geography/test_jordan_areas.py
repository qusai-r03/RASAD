import json
import os
import unittest
from unittest.mock import patch, MagicMock

from shapely.geometry import shape

from backend.backfill_areas import inspect_report, plan
from backend.geography.jordan_areas import area_at, DATA
from backend.reports import routes, location_validation, test_routes


class JordanAreaTests(unittest.TestCase):
    def test_all_89_interiors_and_shared_edges(self):
        features = json.loads(DATA.read_text(encoding="utf-8"))["features"]
        self.assertEqual(len(features), 89)
        for feature in features:
            props = feature["properties"]
            geometry = shape(feature["geometry"])
            point = geometry.representative_point()
            self.assertEqual(area_at(props["cityKey"], point.y, point.x),
                             (props["areaId"], props["areaName"]))
            edge = geometry.boundary.representative_point()
            self.assertIsNone(area_at(props["cityKey"], edge.y, edge.x))

    def test_sample_coordinates(self):
        for city, lat, lon, code in [
            ("amman",32.015,35.873,"JO11041"), ("amman",31.952,35.934,"JO11011"),
            ("amman",31.987,35.994,"JO11021"), ("amman",31.960,35.820,"JO11051"),
            ("irbid",32.555,35.850,"JO21011"), ("irbid",32.502,35.860,"JO21061"),
            ("zarqa",32.072,36.088,"JO13011"), ("salt",32.040,35.727,"JO12011"),
            ("aqaba",29.532,35.006,"JO34011"), ("madaba",31.716,35.794,"JO14011"),
            ("mafraq",32.340,36.200,"JO22011"), ("jerash",32.275,35.890,"JO23011"),
            ("ajloun",32.330,35.750,"JO24011"), ("karak",31.180,35.700,"JO31011"),
            ("tafilah",30.834,35.604,"JO32011"), ("maan",30.195,35.735,"JO33011"),
        ]:
            self.assertEqual(area_at(city, lat, lon)[0], code)
        self.assertIsNone(area_at("irbid", 32.015, 35.873))
        self.assertIsNone(area_at("amman", 35.873, 32.015))

    @patch.dict(os.environ, {"LOCATIONIQ_API_KEY": "test", "RASD_GEOJSON_PATH": ""})
    def test_submission_persists_area_and_preserves_gps(self):
        service = routes.get_geographic_service()
        api = test_routes.ReportCreationTests("test_successful_report_creation")
        api.setUp()
        self.addCleanup(api.doCleanups)
        api.geographic_service_factory.return_value = service
        with patch.object(service, "_lookup", return_value={"country_code":"jo","city":"Amman"}):
            result = api.submit(latitude="32.015", longitude="35.873")
        self.assertEqual(result.status_code, 200, result.text)
        saved = api.report_document.set.call_args.args[0]
        for record in (saved, result.json()):
            self.assertEqual(record["areaId"], "JO11041")
            self.assertEqual(record["areaName"], "الجامعة")
        self.assertEqual((saved["latitude"],saved["longitude"]), (32.015,35.873))

    @patch.dict(os.environ, {"LOCATIONIQ_API_KEY":"test"})
    def test_correction_ignores_synthetic_suburb(self):
        with patch("backend.geography.service.LocationIQGeographicAssignmentService._lookup",
                   return_value={"country_code":"jo","city":"Irbid","suburb":"invented"}):
            assignment, issue = location_validation.resolve_assignment(32.502,35.860)
        self.assertIsNone(issue)
        self.assertEqual(assignment["areaId"], "JO21061")

    def test_backfill_selects_only_trusted_pair_and_is_idempotent(self):
        row = dict(cityId="amman",latitude=32.015,longitude=35.873)
        original = dict(row)
        reason, fields = plan(row)
        self.assertEqual(fields, dict(areaId="JO11041",areaName="الجامعة"))
        self.assertEqual(row, original)
        self.assertFalse(plan({**row, **fields})[1])
        self.assertFalse(plan(dict(row, officialLatitude=31.952))[1])
        self.assertFalse(plan(dict(row, areaName="legacy"))[1])
        snapshot = MagicMock(id="abc")
        snapshot.to_dict.return_value = dict(row, officialLatitude=31.952,officialLongitude=35.934)
        stream = snapshot.reference.collection.return_value.select.return_value.stream
        stream.return_value = []
        self.assertEqual(inspect_report(snapshot)[0],"unconfirmed_official")
        proposal = MagicMock()
        proposal.to_dict.return_value = dict(reportId="abc",cityId="amman",status="applied",
                                             proposedLatitude=31.952,proposedLongitude=35.934)
        stream.return_value = [proposal]
        expected = dict(officialAreaId="JO11011", officialAreaName="قصبة عمان")
        self.assertEqual(inspect_report(snapshot)[1],expected)
        snapshot.reference.update.assert_not_called()
        transaction = MagicMock()
        inspect_report(snapshot,transaction)
        transaction.update.assert_called_once_with(snapshot.reference,expected)
        proposal.to_dict.return_value = dict(status="pending_geographic_validation")
        self.assertEqual(inspect_report(snapshot)[0],"review_proposal")
