
const fs = require('node:fs');
const path = require('node:path');

const { initializeApp } = require('firebase/app');
const {
  getAuth,
  connectAuthEmulator,
  createUserWithEmailAndPassword,
  signInWithEmailAndPassword,
  signOut,
} = require('firebase/auth');

const {
  doc,
  collection,
  setDoc,
  getDoc,
  getDocs,
  query,
  where,
  Timestamp,
} = require('firebase/firestore');

const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');

const projectId = 'demo-rasd';
const nationalId = '9990001234';
const password = 'RasdDemo!2026';
const email = `${nationalId}@rasd.invalid`;
const municipalityId = 'test-municipality';

function check(actual, expected, label) {
  if (actual !== expected) {
    throw new Error(
      `${label}: expected ${expected}, got ${actual}`
    );
  }
  console.log(`PASS: ${label}`);
}

async function main() {
  const app = initializeApp({
    projectId,
    apiKey: 'demo-api-key',
    authDomain: `${projectId}.firebaseapp.com`,
  }, 'employee-fixture');

  const auth = getAuth(app);
  connectAuthEmulator(auth, 'http://127.0.0.1:9099');

  // Create a fictional Firebase Auth employee.
  const created = await createUserWithEmailAndPassword(
    auth,
    email,
    password
  );

  const employeeUid = created.user.uid;

  await signOut(auth);

  const signedIn = await signInWithEmailAndPassword(
    auth,
    email,
    password
  );

  check(
    signedIn.user.uid,
    employeeUid,
    'Employee signs in with Firebase Auth Emulator'
  );

  const env = await initializeTestEnvironment({
    projectId,
    firestore: {
      host: '127.0.0.1',
      port: 8080,
      rules: fs.readFileSync(
        path.resolve(__dirname, '../../firestore.rules'),
        'utf8'
      ),
    },
  });

  try {
    await env.clearFirestore();

    const now = Timestamp.fromDate(new Date());

    // Seed only the local emulator.
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();

      await setDoc(doc(db, 'employees', employeeUid), {
        nationalId,
        role: 'employee',
        accountStatus: 'active',
        municipalityId,
      });

      const reports = [
        {
          reportId: 'DEMO-001',
          areaId: 'test-area-a',
          areaName: 'Test Area A',
          status: 'pending',
        },
        {
          reportId: 'DEMO-002',
          areaId: 'test-area-a',
          areaName: 'Test Area A',
          status: 'in_progress',
        },
        {
          reportId: 'DEMO-003',
          areaId: 'test-area-b',
          areaName: 'Test Area B',
          status: 'resolved',
        },
        {
          reportId: 'DEMO-004',
          areaId: null,
          areaName: null,
          status: 'pending',
        },
      ];

      for (const report of reports) {
        await setDoc(doc(db, 'reports', report.reportId), {
          ...report,
          citizenId: 'demo-citizen',
          municipalityId,
          category: 'roads',
          description: 'Emulator test report',
          priority: 'medium',
          latitude: 0,
          longitude: 0,
          createdAt: now,
          imageUrl: null,
        });
      }

      await setDoc(doc(db, 'reports', 'OTHER-001'), {
        citizenId: 'other-citizen',
        municipalityId: 'another-test-municipality',
        areaId: 'other-area',
        category: 'roads',
        description: 'Cross-municipality test',
        status: 'pending',
        priority: 'medium',
        latitude: 0,
        longitude: 0,
        createdAt: now,
      });
    });

    // Evaluate rules using the UID authenticated above.
    const employee = env.authenticatedContext(employeeUid);
    const db = employee.firestore();

    const profile = await assertSucceeds(
      getDoc(doc(db, 'employees', employeeUid))
    );

    check(
      profile.data().municipalityId,
      municipalityId,
      'Employee municipality profile is readable'
    );

    const snapshot = await assertSucceeds(
      getDocs(query(
        collection(db, 'reports'),
        where('municipalityId', '==', municipalityId)
      ))
    );

    check(snapshot.size, 4, 'Municipality report query');

    const reports = snapshot.docs.map(d => d.data());

    const statusCount = (items, status) =>
      items.filter(r =>
        r.status.trim().toLowerCase().replaceAll('_', ' ')
        === status
      ).length;

    const areas = {};

    for (const report of reports) {
      const areaId = report.areaId?.trim();

      if (!areaId) continue;

      if (!areas[areaId]) {
        areas[areaId] = {
          areaId,
          areaName: report.areaName || areaId,
          totalCount: 0,
          pendingCount: 0,
          inProgressCount: 0,
          resolvedCount: 0,
        };
      }

      const area = areas[areaId];
      area.totalCount++;

      const status = report.status
        .trim().toLowerCase().replaceAll('_', ' ');

      if (status === 'pending') area.pendingCount++;
      if (status === 'in progress') area.inProgressCount++;
      if (status === 'resolved') area.resolvedCount++;
    }

    const result = {
      municipalityId,
      totalCount: reports.length,
      pendingCount: statusCount(reports, 'pending'),
      inProgressCount: statusCount(reports, 'in progress'),
      resolvedCount: statusCount(reports, 'resolved'),
      unassignedAreaCount: reports.filter(
        r => !r.areaId?.trim()
      ).length,
      areaStatistics: Object.values(areas),
    };

    check(result.totalCount, 4, 'Total report count');
    check(result.pendingCount, 2, 'Pending count');
    check(result.inProgressCount, 1, 'In-progress count');
    check(result.resolvedCount, 1, 'Resolved count');
    check(result.unassignedAreaCount, 1, 'Unassigned count');
    check(result.areaStatistics.length, 2, 'Area count');

    await assertFails(
      getDocs(query(
        collection(db, 'reports'),
        where(
          'municipalityId',
          '==',
          'another-test-municipality'
        )
      ))
    );

    console.log('PASS: Cross-municipality query denied');
    console.log('\nSample statistics:');
    console.log(JSON.stringify(result, null, 2));
    console.log('\nALL EMPLOYEE FIXTURE TESTS PASSED');
  } finally {
    await env.cleanup();
    await signOut(auth);
  }
}

main().catch(error => {
  console.error('TEST FAILED:', error);
  process.exitCode = 1;
});
