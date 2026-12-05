// Local emulator fixture only. No real project or credentials.
const assert = require('node:assert/strict');
const { initializeApp, deleteApp } = require('firebase/app');
const { getAuth, connectAuthEmulator, createUserWithEmailAndPassword, signInWithEmailAndPassword } = require('firebase/auth');
const { initializeTestEnvironment } = require('@firebase/rules-unit-testing');
const { doc, setDoc, Timestamp } = require('firebase/firestore');

async function main() {
  const app = initializeApp({ projectId: 'demo-rasd', apiKey: 'demo-api-key', appId: '1:1234567890:web:1234567890abcdef' });
  const auth = getAuth(app);
  connectAuthEmulator(auth, 'http://127.0.0.1:9099');
  const password = 'LocalDemo123!';
  const env = await initializeTestEnvironment({
    projectId: 'demo-rasd',
    firestore: {host: '127.0.0.1', port: 8080},
  });
  try {
    const accounts = [
      ['9000000001', 'employee', 'amman', 'Amman'],
      ['9000000002', 'employee', 'irbid', 'Irbid'],
      ['9000000003', 'citizen', null, null],
      ['9000000004', 'citizen', null, null],
    ];
    const uids = [];
    for (const [nationalId] of accounts) {
      const email = nationalId + '@rasd.invalid';
      let credential;
      try {
        credential = await createUserWithEmailAndPassword(auth, email, password);
      } catch (error) {
        if (error.code !== 'auth/email-already-in-use') throw error;
        credential = await signInWithEmailAndPassword(auth, email, password);
      }
      uids.push(credential.user.uid);
    }
    assert.equal(new Set(uids).size, accounts.length);
    await env.withSecurityRulesDisabled(async context => {
      const db = context.firestore();
      for (let i = 0; i < accounts.length; i++) {
        const [nationalId, role, cityId, cityName] = accounts[i];
        const profile = {nationalId, role, accountStatus: 'active', firstName: 'Demo', lastName: role + i};
        if (cityId) Object.assign(profile, {cityId, cityName, municipalityId: cityId});
        await setDoc(doc(db, role === 'employee' ? 'employees' : 'citizens', uids[i]), profile);
      }
      for (const [reportId, cityId, cityName, areaId, areaName, owner] of [
        ['DEMO-AMMAN-A','amman','Amman','jubaiha','Jubaiha',2],
        ['DEMO-AMMAN-B','amman','Amman','sweileh','Sweileh',3],
        ['DEMO-AMMAN-NO-AREA','amman','Amman',null,null,2],
        ['DEMO-IRBID-A','irbid','Irbid','area-a','Area A',3],
        ['DEMO-UNASSIGNED',null,null,null,null,2],
      ]) {
        await setDoc(doc(db, 'reports', reportId), {
          reportId, citizenId: uids[owner], cityId, cityName, areaId, areaName,
          municipalityId: cityId, category: 'pothole', description: 'Synthetic fixture ' + reportId,
          status: 'pending', priority: 'medium', reviewStatus: 'awaiting_review',
          latitude: 31.95, longitude: 35.91, createdAt: Timestamp.now(), imageUrl: null,
        });
      }
    });
    console.log('SEEDED: 4 demo accounts and 5 reports in demo-rasd.');
  } finally {
    await env.cleanup();
    await deleteApp(app);
  }
}
main().catch(error => {console.error('SEED FAILED:', error); process.exitCode = 1;});
