from datetime import datetime, timedelta, timezone
from unittest import TestCase
from unittest.mock import MagicMock

from fastapi import HTTPException

from backend.reports.prediction_submission import (
    PredictionSubmission, InvalidPredictionReference, image_digest, submission_key,
)


class PredictionTests(TestCase):
    def setUp(self):
        self.db = MagicMock()
        docs = {name: MagicMock() for name in ('citizens', 'reports', 'aiPredictionReceipts')}
        self.db.collection.side_effect = docs.get
        self.key = submission_key('u', b'img', 'garbage', 'road', 31, 35)
        self.item = PredictionSubmission(self.db, 'a'*43, 'u', b'img', self.key)
        self.receipt = dict(citizenId='u', imageDigest=image_digest(b'img'),
                            usedAt=None, reportId=None,
                            expiresAt=datetime.now(timezone.utc) + timedelta(minutes=2),
                            prediction=dict(category='stray_dogs', confidence=.9, severity='high'))
        self.item.receipt.get.return_value.to_dict.return_value = self.receipt
        self.actor = dict(role='citizen', accountStatus='active')
        docs['citizens'].document.return_value.get.return_value.to_dict.return_value = self.actor
        self.report = MagicMock(id='r', path='reports/r')
        self.data = dict(reportId='r', citizenId='u', citizenSelectedCategory='garbage',
                         officialCategory=None, priority='medium')
        docs['reports'].document.return_value.get.return_value.to_dict.return_value = self.data
        self.tx = MagicMock()

    def test_atomic_fields(self):
        self.assertIsNone(self.item.stage(self.tx, self.report, self.data))
        payload = self.tx.create.call_args.args[1]
        self.assertEqual(payload['aiPredictedCategory'], 'stray_dogs')
        self.assertEqual(payload['citizenSelectedCategory'], 'garbage')
        self.assertIsNone(payload['officialCategory'])
        self.assertEqual(payload['priority'], 'medium')
        self.assertEqual(payload['suggestedPriority'], 'high')
        self.assertEqual(self.tx.update.call_args.args[1]['submissionKey'], self.key)

    def test_replay(self):
        self.receipt.update(usedAt=datetime.now(timezone.utc), reportId='r', submissionKey=self.key)
        self.assertEqual(self.item.stage(self.tx, self.report, self.data)['reportId'], 'r')
        self.tx.create.assert_not_called()
        self.tx.update.assert_not_called()
        self.item.key = submission_key('u', b'img', 'garbage', 'different', 31, 35)
        with self.assertRaises(InvalidPredictionReference):
            self.item.prior_result()

    def test_invalid_references(self):
        for field, value in [('citizenId', 'other'), ('imageDigest', image_digest(b'wrong')),
                             ('expiresAt', datetime.now(timezone.utc)), ('prediction', {})]:
            original = self.receipt[field]
            self.receipt[field] = value
            with self.assertRaises(InvalidPredictionReference):
                self.item.stage(self.tx, self.report, self.data)
            self.receipt[field] = original
        self.tx.create.assert_not_called()

    def test_disabled_before_commit(self):
        self.actor['accountStatus'] = 'suspended'
        with self.assertRaises(HTTPException) as error:
            self.item.stage(self.tx, self.report, self.data)
        self.assertEqual(error.exception.status_code, 403)
        self.tx.create.assert_not_called()
