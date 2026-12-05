
 // Dashboard test fixtures — local Firebase Emulator only.
const assert = require('node:assert/strict');
const { initializeApp, deleteApp } = require('firebase/app');

const {
  getAuth,
  connectAuthEmulator,
  createUserWithEmailAndPassword,
  signInWithEmailAndPassword,
} = require('firebase/auth');

const {
  initializeTestEnvironment,
} = require('@firebase/rules-unit-testing');

const {
  doc,
  setDoc,
  collection,
  getDocs,
  Timestamp,
} = require('firebase/firestore');

async function main() {
  const projectId = 'demo-rasd';

  const app = initializeApp({
    projectId,
    apiKey: 'demo-api-key',
    appId: '1:1234567890:web:1234567890abcdef',
  });

  const auth = getAuth(app);

  connectAuthEmulator(
    auth,
    'http://127.0.0.1:9099'
  );

  const password = 'LocalDemo123!';

  const env = await initializeTestEnvironment({
    projectId,
    firestore: {
      host: '127.0.0.1',
      port: 8080,
    },
  });

  try {
    // Prevent mixing dashboard fixtures with other test reports.
    await env.withSecurityRulesDisabled(async context => {
      const db = context.firestore();
      const existing = await getDocs(collection(db, 'reports'));

      if (!existing.empty) {
        throw new Error(
          'Reports already exist. Start a fresh local emulator session.'
        );
      }
    });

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
        credential = await createUserWithEmailAndPassword(
          auth,
          email,
          password
        );
      } catch (error) {
        if (error.code !== 'auth/email-already-in-use') {
          throw error;
        }

        credential = await signInWithEmailAndPassword(
          auth,
          email,
          password
        );
      }

      uids.push(credential.user.uid);
    }

    assert.equal(new Set(uids).size, accounts.length);

    await env.withSecurityRulesDisabled(async context => {
      const db = context.firestore();

      // Employee and citizen profiles.
      for (let i = 0; i < accounts.length; i++) {
        const [nationalId, role, cityId, cityName] = accounts[i];

        const profile = {
          nationalId,
          role,
          accountStatus: 'active',
          firstName: 'Demo',
          lastName: role + i,
        };

        if (cityId) {
          Object.assign(profile, {
            cityId,
            cityName,
            municipalityId: cityId,
          });
        }

        await setDoc(
          doc(
            db,
            role === 'employee' ? 'employees' : 'citizens',
            uids[i]
          ),
          profile
        );
      }

      // Report fixtures.
      const reports = [
        {
          reportId: 'GD-001',
          cityId: 'amman',
          cityName: 'Amman',
          areaId: 'jubaiha',
          areaName: 'Jubaiha',
          reviewStatus: 'approved',
          status: 'pending',
          officialCategory: 'pothole',
          owner: 2,
        },
        {
          reportId: 'GD-002',
          cityId: 'amman',
          cityName: 'Amman',
          areaId: 'jubaiha',
          areaName: 'Jubaiha',
          reviewStatus: 'approved',
          status: 'in_progress',
          officialCategory: 'pothole',
          owner: 2,
        },
        {
          reportId: 'GD-003',
          cityId: 'amman',
          cityName: 'Amman',
          areaId: 'sweileh',
          areaName: 'Sweileh',
          reviewStatus: 'approved',
          status: 'resolved',
          officialCategory: 'garbage',
          owner: 3,
        },
        {
          reportId: 'GD-004',
          cityId: 'amman',
          cityName: 'Amman',
          areaId: null,
          areaName: null,
          reviewStatus: 'approved',
          status: 'pending',
          officialCategory: 'pothole',
          owner: 2,
        },
        {
          reportId: 'GD-005',
          cityId: 'amman',
          cityName: 'Amman',
          areaId: 'jubaiha',
          areaName: 'Jubaiha',
          reviewStatus: 'awaiting_review',
          status: 'pending',
          officialCategory: null,
          owner: 3,
        },
        {
          reportId: 'GD-006',
          cityId: 'amman',
          cityName: 'Amman',
          areaId: 'sweileh',
          areaName: 'Sweileh',
          reviewStatus: 'rejected',
          status: 'pending',
          officialCategory: null,
          owner: 2,
        },
        {
          reportId: 'GD-007',
          cityId: 'amman',
          cityName: 'Amman',
          areaId: null,
          areaName: null,
          status: 'pending',
          officialCategory: null,
          owner: 3,
        },
        {
          reportId: 'GD-008',
          cityId: 'amman',
          cityName: 'Amman',
          areaId: 'sweileh',
          areaName: 'Sweileh',
          reviewStatus: 'approved',
          status: 'pending',
          officialCategory: 'invalid_category',
          owner: 2,
        },
        {
          reportId: 'GD-009',
          cityId: 'irbid',
          cityName: 'Irbid',
          areaId: 'area-a',
          areaName: 'Area A',
          reviewStatus: 'approved',
          status: 'pending',
          officialCategory: 'garbage',
          owner: 3,
        },
        {
          reportId: 'GD-010',
          cityId: null,
          cityName: null,
          areaId: null,
          areaName: null,
          reviewStatus: 'awaiting_review',
          status: 'pending',
          officialCategory: null,
          owner: 2,
        },
      ];

      const baseTime = Date.now() - 24 * 60 * 60 * 1000;

      for (let i = 0; i < reports.length; i++) {
        const { owner, ...report } = reports[i];

        const createdTime = baseTime + i * 60000;

        const data = {
          ...report,
          citizenId: uids[owner],
          municipalityId: report.cityId,
          category: 'pothole',
          aiPredictedCategory: 'garbage',
          citizenSelectedCategory: 'pothole',
          description: 'Dashboard test fixture ' + report.reportId,
          priority: 'medium',
          latitude: report.cityId === 'irbid' ? 32.55 : 31.95,
          longitude: report.cityId === 'irbid' ? 35.85 : 35.91,
          createdAt: Timestamp.fromMillis(createdTime),
          imageUrl: null,
        };

        if (
          report.reviewStatus === 'approved' ||
          report.reviewStatus === 'rejected'
        ) {
          data.reviewedBy =
            report.cityId === 'irbid' ? uids[1] : uids[0];

          data.reviewedAt =
            Timestamp.fromMillis(createdTime + 10000);
        }

        if (report.reviewStatus === 'rejected') {
          data.rejectionReason = 'Synthetic rejection reason';
        }

        if (
          report.status === 'in_progress' ||
          report.status === 'resolved'
        ) {
          data.workStartedAt =
            Timestamp.fromMillis(createdTime + 20000);
        }

        if (report.status === 'resolved') {
          data.resolvedAt =
            Timestamp.fromMillis(createdTime + 30000);
        }

        await setDoc(
          doc(db, 'reports', report.reportId),
          data
        );
      }

      const snapshot = await getDocs(collection(db, 'reports'));

      assert.equal(snapshot.size, 10);

      assert.equal(
        snapshot.docs.filter(d => d.data().cityId === 'amman').length,
        8
      );

      assert.equal(
        snapshot.docs.filter(d => d.data().cityId === 'irbid').length,
        1
      );
    });

    console.log('DASHBOARD FIXTURES SEEDED SUCCESSFULLY');
    console.log('Project: demo-rasd');
    console.log('Accounts: 4');
    console.log('Reports: 10');
    console.log('Amman reports: 8');
    console.log('Irbid reports: 1');
    console.log('Unassigned city reports: 1');
  } finally {
    await env.cleanup();
    await deleteApp(app);
  }
}

main().catch(error => {
  console.error('DASHBOARD SEED FAILED:', error);
  process.exitCode = 1;
});
