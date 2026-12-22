from types import SimpleNamespace
from unittest import TestCase
from unittest.mock import patch

from fastapi import FastAPI
from fastapi.testclient import TestClient

from backend.auth import session


class RecoveryTests(TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(session.router)
        self.client = TestClient(app)
        self.claims = dict(uid='u', email='1234567890@rasd.invalid',
                           firebase={'sign_in_provider': 'phone'},
                           auth_time=1000, phone_number='+962790000000')
        self.profile = dict(role='citizen', nationalId='1234567890',
                            phoneNumber='0790000000', phoneVerified=True,
                            accountStatus='active')
        self.account = SimpleNamespace(
            uid='u', disabled=False, email=self.claims['email'],
            phone_number=self.claims['phone_number'],
            provider_data=[SimpleNamespace(provider_id=x) for x in ('password', 'phone')])
        self.profiles = (self.profile, None)

    def check(self, status):
        with patch.object(session.auth, 'verify_id_token', return_value=self.claims) as verify, \
             patch.object(session.auth, 'get_user', return_value=self.account), \
             patch.object(session, 'load_account_profiles', return_value=self.profiles), \
             patch.object(session.time, 'time', return_value=1000):
            response = self.client.post('/auth/recovery-session',
                                        headers={'Authorization': 'Bearer example'})
            verify.assert_called_once_with('example', check_revoked=True)
            self.assertEqual(response.status_code, status)
            if status == 204:
                self.assertEqual(response.content, b'')
                self.assertEqual(response.headers['cache-control'], 'no-store')

    def test_both_roles(self):
        self.check(204)
        self.profile['role'] = 'employee'
        self.profiles = (None, self.profile)
        self.check(204)

    def test_no_token(self):
        self.assertEqual(self.client.post('/auth/recovery-session').status_code, 401)

    def test_recent_phone_only(self):
        for stamp in (700, 1001, None, '1000'):
            self.claims['auth_time'] = stamp
            self.check(403)
        self.claims.update(auth_time=1000, firebase={'sign_in_provider': 'password'})
        self.check(403)

    def test_missing_or_conflicting_profile(self):
        for profiles in ((None, None), (self.profile, self.profile)):
            self.profiles = profiles
            self.check(403)

    def test_profile_consistency(self):
        for field, value in [('phoneNumber', None), ('phoneNumber', '0790000001'),
                             ('phoneVerified', False), ('uid', 'other'),
                             ('accountStatus', 'disabled'), ('nationalId', '1234567891')]:
            with patch.dict(self.profile, {field: value}):
                self.check(403)

    def test_unlinked_or_disabled(self):
        for field, value in [('disabled', True), ('phone_number', None),
                             ('email', 'other'), ('provider_data', self.account.provider_data[:1]),
                             ('provider_data', self.account.provider_data[1:])]:
            with patch.object(self.account, field, value):
                self.check(403)
