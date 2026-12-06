const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { after, before, beforeEach, test } = require('node:test');

const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');

const {
  Timestamp,
  collection,
  doc,
  getDoc,
  getDocs,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
} = require('firebase/firestore');

let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: 'demo-rasd',
    firestore: {
      host: '127.0.0.1',
      port: 8080,
      rules: fs.readFileSync(
        path.resolve(__dirname, '../../firestore.rules'),
        'utf8',
      ),
    },
  });
});

beforeEach(async () => {
  await testEnv.clearFirestore();
});

after(async () => {
  await testEnv?.cleanup();
});

async function seedData({
  citizens = [],
  employees = [],
  reports = [],
  notes = [],
}) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();

    for (const { id, data } of citizens) {
      await setDoc(doc(db, `citizens/${id}`), data);
    }

    for (const { id, data } of employees) {
      await setDoc(doc(db, `employees/${id}`), data);
    }

    for (const { id, data } of reports) {
      await setDoc(doc(db, `reports/${id}`), data);
    }

    for (const { reportId, id, data } of notes) {
      await setDoc(doc(db, `reports/${reportId}/employeeNotes/${id}`), data);
    }
  });
}

function activeEmployee(cityId, extra = {}) {
  return {
    role: 'employee',
    accountStatus: 'active',
    ...(cityId === undefined ? {} : { cityId }),
    ...extra,
  };
}

function report(overrides = {}) {
  return {
    citizenId: 'citizen-owner',
    cityId: 'amman',
    reviewStatus: 'approved',
    status: 'pending',
    ...overrides,
  };
}

test('active employees can access reports only in their assigned city', async () => {
  await seedData({
    employees: [
      { id: 'employee-amman', data: activeEmployee('amman') },
      { id: 'employee-irbid', data: activeEmployee('irbid') },
      {
        id: 'employee-suspended',
        data: activeEmployee('amman', { accountStatus: 'suspended' }),
      },
      { id: 'employee-no-city', data: activeEmployee(undefined) },
    ],
    reports: [
      { id: 'amman-report', data: report() },
      { id: 'irbid-report', data: report({ cityId: 'irbid' }) },
    ],
  });

  const amman = testEnv.authenticatedContext('employee-amman').firestore();
  const irbid = testEnv.authenticatedContext('employee-irbid').firestore();
  const suspended = testEnv
      .authenticatedContext('employee-suspended')
      .firestore();
  const noCity = testEnv.authenticatedContext('employee-no-city').firestore();

  await assertSucceeds(getDoc(doc(amman, 'reports/amman-report')));
  await assertFails(getDoc(doc(irbid, 'reports/amman-report')));
  await assertFails(getDoc(doc(amman, 'reports/irbid-report')));
  await assertFails(getDoc(doc(suspended, 'reports/amman-report')));
  await assertFails(getDoc(doc(noCity, 'reports/amman-report')));

  const ammanReports = await assertSucceeds(
    getDocs(query(collection(amman, 'reports'), where('cityId', '==', 'amman'))),
  );
  assert.equal(ammanReports.size, 1);
  await assertFails(
    getDocs(query(collection(amman, 'reports'), where('cityId', '==', 'irbid'))),
  );
});

test('only approved reports can follow the sequential status transitions', async () => {
  await seedData({
    employees: [{ id: 'employee-amman', data: activeEmployee('amman') }],
    reports: [
      { id: 'valid-cycle', data: report() },
      { id: 'missing-timestamp', data: report() },
      { id: 'wrong-timestamp', data: report() },
      { id: 'unapproved', data: report({ reviewStatus: 'pending' }) },
    ],
  });

  const db = testEnv.authenticatedContext('employee-amman').firestore();

  await assertSucceeds(
    updateDoc(doc(db, 'reports/valid-cycle'), {
      status: 'in_progress',
      workStartedAt: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    updateDoc(doc(db, 'reports/valid-cycle'), {
      status: 'resolved',
      resolvedAt: serverTimestamp(),
    }),
  );
  await assertFails(
    updateDoc(doc(db, 'reports/valid-cycle'), {
      status: 'pending',
      workStartedAt: serverTimestamp(),
    }),
  );

  await assertFails(
    updateDoc(doc(db, 'reports/missing-timestamp'), {
      status: 'in_progress',
    }),
  );
  await assertFails(
    updateDoc(doc(db, 'reports/wrong-timestamp'), {
      status: 'in_progress',
      workStartedAt: Timestamp.fromDate(new Date(0)),
    }),
  );
  await assertFails(
    updateDoc(doc(db, 'reports/unapproved'), {
      status: 'in_progress',
      workStartedAt: serverTimestamp(),
    }),
  );
});

test('only same-city employees can read and add internal notes', async () => {
  await seedData({
    citizens: [
      {
        id: 'citizen-owner',
        data: { role: 'citizen', accountStatus: 'active' },
      },
    ],
    employees: [
      { id: 'employee-amman', data: activeEmployee('amman') },
      { id: 'employee-irbid', data: activeEmployee('irbid') },
    ],
    reports: [{ id: 'noted-report', data: report() }],
    notes: [
      {
        reportId: 'noted-report',
        id: 'existing-note',
        data: {
          text: 'Inspection scheduled',
          employeeId: 'employee-amman',
          createdAt: Timestamp.fromDate(new Date(0)),
        },
      },
    ],
  });

  const amman = testEnv.authenticatedContext('employee-amman').firestore();
  const irbid = testEnv.authenticatedContext('employee-irbid').firestore();
  const citizen = testEnv.authenticatedContext('citizen-owner').firestore();
  const ammanNotes = collection(amman, 'reports/noted-report/employeeNotes');

  await assertSucceeds(getDoc(doc(ammanNotes, 'existing-note')));
  await assertSucceeds(getDocs(ammanNotes));
  await assertFails(
    getDoc(doc(irbid, 'reports/noted-report/employeeNotes/existing-note')),
  );
  await assertFails(
    getDoc(doc(citizen, 'reports/noted-report/employeeNotes/existing-note')),
  );

  await assertSucceeds(
    setDoc(doc(ammanNotes, 'new-note'), {
      text: 'Crew dispatched',
      employeeId: 'employee-amman',
      createdAt: serverTimestamp(),
    }),
  );
  await assertFails(
    setDoc(doc(ammanNotes, 'wrong-author'), {
      text: 'Crew dispatched',
      employeeId: 'employee-irbid',
      createdAt: serverTimestamp(),
    }),
  );
  await assertFails(
    setDoc(doc(irbid, 'reports/noted-report/employeeNotes/other-city-note'), {
      text: 'Unauthorized',
      employeeId: 'employee-irbid',
      createdAt: serverTimestamp(),
    }),
  );
});

test('only the report owner can confirm a resolved report once', async () => {
  await seedData({
    citizens: [
      {
        id: 'citizen-owner',
        data: { role: 'citizen', accountStatus: 'active' },
      },
      {
        id: 'citizen-other',
        data: { role: 'citizen', accountStatus: 'active' },
      },
    ],
    reports: [
      {
        id: 'resolved-report',
        data: report({ status: 'resolved', citizenConfirmedAt: null }),
      },
    ],
  });

  const owner = testEnv.authenticatedContext('citizen-owner').firestore();
  const otherCitizen = testEnv
      .authenticatedContext('citizen-other')
      .firestore();
  const resolvedReport = doc(owner, 'reports/resolved-report');

  await assertFails(
    updateDoc(doc(otherCitizen, 'reports/resolved-report'), {
      citizenConfirmedAt: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    updateDoc(resolvedReport, { citizenConfirmedAt: serverTimestamp() }),
  );
  await assertFails(
    updateDoc(resolvedReport, { citizenConfirmedAt: serverTimestamp() }),
  );
});
