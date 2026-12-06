
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');

const {
  collection,
  doc,
  getDoc,
  getDocs,
  query,
  where,
  setDoc,
  updateDoc,
  deleteDoc,
  deleteField,
  serverTimestamp,
} = require('firebase/firestore');

async function main() {
  const env = await initializeTestEnvironment({
    projectId: 'demo-rasd',
    firestore: {
      host: '127.0.0.1',
      port: 8080,
      rules: fs.readFileSync(
        path.resolve(
          __dirname,
          '../../firestore.city.unified.candidate.rules'
        ),
        'utf8'
      ),
    },
  });

  let passed = 0;

  async function check(label, operation) {
    await operation();
    passed++;
    console.log('PASS: ' + label);
  }

  try {
    await env.clearFirestore();

    // Synthetic local test data only.
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();

      const employees = [
        ['ammanEmployee', 'amman', 'active'],
        ['irbidEmployee', 'irbid', 'active'],
        ['suspended', 'amman', 'suspended'],
        ['nullCity', null, 'active'],
        ['emptyCity', '', 'active'],
        ['spaceCity', '   ', 'active'],
        ['paddedCity', ' amman ', 'active'],
        ['numericCity', 42, 'active'],
        ['missingCity', undefined, 'active'],
        ['sCity', 's', 'active'],
      ];

      for (const [uid, cityId, status] of employees) {
        const data = {
          role: 'employee',
          accountStatus: status,
          municipalityId: 'amman',
        };

        if (cityId !== undefined) {
          data.cityId = cityId;
        }

        await setDoc(doc(db, 'employees', uid), data);
      }

      for (const uid of ['citizenA', 'citizenB']) {
        await setDoc(doc(db, 'citizens', uid), {
          role: 'citizen',
          accountStatus: 'active',
        });
      }

      await setDoc(doc(db, 'citizens', 'suspendedCitizen'), {
        role: 'citizen',
        accountStatus: 'suspended',
      });

      const base = {
        citizenId: 'citizenA',
        municipalityId: 'amman',
        category: 'pothole',
        aiPredictedCategory: 'garbage',
        citizenSelectedCategory: 'pothole',
        officialCategory: 'water_leak',
        reviewStatus: 'awaiting_review',
        status: 'pending',
        priority: 'medium',
        latitude: 31.95,
        longitude: 35.91,
      };

      const reports = [
        ['amman-a', 'amman', 'a'],
        ['amman-b', 'amman', 'b'],
        ['amman-no-area', 'amman', null],
        ['irbid-a', 'irbid', 'a'],
        ['legacy', undefined, 'a'],
        ['unassigned', null, null],
        ['empty', '', null],
        ['space', '   ', null],
        ['padded', ' amman ', null],
        ['numeric', 42, null],
        ['s-report', 's', null],
      ];

      for (const [id, cityId, areaId] of reports) {
        const data = {
          ...base,
          areaId,
        };

        if (cityId !== undefined) {
          data.cityId = cityId;
        }

        if (id === 'amman-b' || id === 'amman-no-area') {
          data.reviewStatus = 'approved';
        }

        if (id === 'irbid-a') {
          data.citizenId = 'citizenB';
          data.reviewStatus = 'approved';
        }

        await setDoc(doc(db, 'reports', id), data);
      }

      await setDoc(doc(db, 'reports', 'suspended-owned'), {
        ...base,
        citizenId: 'suspendedCitizen',
        cityId: null,
        areaId: null,
      });
    });

    const db = (uid) =>
      env.authenticatedContext(uid).firestore();

    const report = (uid, id) =>
      doc(db(uid), 'reports', id);

    const read = (uid, id) =>
      getDoc(report(uid, id));

    const write = (uid, id, data) =>
      updateDoc(report(uid, id), data);

    const cityQuery = (uid, cityId) =>
      query(
        collection(db(uid), 'reports'),
        where('cityId', '==', cityId)
      );

    const note = (uid, reportId, noteId) =>
      doc(
        db(uid),
        'reports',
        reportId,
        'employeeNotes',
        noteId
      );

    const noteData = (uid, text = 'Dashboard test note') => ({
      text,
      employeeId: uid,
      createdAt: serverTimestamp(),
    });

    // ==========================================
    // 1. CITY-BASED REPORT ACCESS
    // ==========================================

    for (const id of [
      'amman-a',
      'amman-b',
      'amman-no-area',
    ]) {
      await check('Own city read: ' + id, () =>
        assertSucceeds(read('ammanEmployee', id))
      );
    }

    await check('Amman query returns exactly three reports', async () => {
      const snapshot = await assertSucceeds(
        getDocs(cityQuery('ammanEmployee', 'amman'))
      );

      assert.deepEqual(
        snapshot.docs.map((d) => d.id).sort(),
        ['amman-a', 'amman-b', 'amman-no-area']
      );
    });

    await check('Irbid query returns only Irbid reports', async () => {
      const snapshot = await assertSucceeds(
        getDocs(cityQuery('irbidEmployee', 'irbid'))
      );

      assert.deepEqual(
        snapshot.docs.map((d) => d.id),
        ['irbid-a']
      );
    });

    await check('Amman employee cannot read Irbid report', () =>
      assertFails(read('ammanEmployee', 'irbid-a'))
    );

    await check('Irbid employee cannot read Amman report', () =>
      assertFails(read('irbidEmployee', 'amman-a'))
    );

    await check('Cross-city query denied', () =>
      assertFails(
        getDocs(cityQuery('ammanEmployee', 'irbid'))
      )
    );

    await check('Unfiltered query denied', () =>
      assertFails(
        getDocs(collection(db('ammanEmployee'), 'reports'))
      )
    );

    await check('Legacy municipality query denied', () =>
      assertFails(
        getDocs(
          query(
            collection(db('ammanEmployee'), 'reports'),
            where('municipalityId', '==', 'amman')
          )
        )
      )
    );

    await check('Legacy report denied to employee', () =>
      assertFails(read('ammanEmployee', 'legacy'))
    );

    await check('Unassigned city denied to employee', () =>
      assertFails(read('ammanEmployee', 'unassigned'))
    );

    await check('Suspended employee denied', () =>
      assertFails(read('suspended', 'amman-a'))
    );

    // ==========================================
    // 2. EMPLOYEE CITY VALIDATION
    // ==========================================

    const malformedProfiles = [
      ['nullCity', 'unassigned'],
      ['emptyCity', 'empty'],
      ['spaceCity', 'space'],
      ['paddedCity', 'padded'],
      ['numericCity', 'numeric'],
      ['missingCity', 'legacy'],
    ];

    for (const [uid, id] of malformedProfiles) {
      await check('Malformed city denied: ' + uid, () =>
        assertFails(read(uid, id))
      );
    }

    await check('Valid single-letter city ID allowed', () =>
      assertSucceeds(read('sCity', 's-report'))
    );

    await check('Employee cannot change own city', () =>
      assertFails(
        updateDoc(
          doc(db('ammanEmployee'), 'employees', 'ammanEmployee'),
          { cityId: 'irbid' }
        )
      )
    );

    // ==========================================
    // 3. CITIZEN ACCESS
    // ==========================================

    await check('Citizen reads own report', () =>
      assertSucceeds(read('citizenA', 'amman-a'))
    );

    await check('Citizen reads own legacy report', () =>
      assertSucceeds(read('citizenA', 'legacy'))
    );

    await check('Citizen reads own unassigned report', () =>
      assertSucceeds(read('citizenA', 'unassigned'))
    );

    await check('Citizen cannot read another citizen report', () =>
      assertFails(read('citizenB', 'amman-a'))
    );

    await check('Suspended citizen cannot read own report', () =>
      assertFails(read('suspendedCitizen', 'suspended-owned'))
    );

    await check('Citizen query returns only own reports', async () => {
      const snapshot = await assertSucceeds(
        getDocs(
          query(
            collection(db('citizenA'), 'reports'),
            where('citizenId', '==', 'citizenA')
          )
        )
      );

      assert.equal(snapshot.size, 10);

      for (const item of snapshot.docs) {
        assert.equal(item.data().citizenId, 'citizenA');
      }
    });

    await check('Guest access denied', () =>
      assertFails(
        getDoc(
          doc(
            env.unauthenticatedContext().firestore(),
            'reports',
            'amman-a'
          )
        )
      )
    );

    // ==========================================
    // 4. ATOMIC WRITE PROTECTION
    // ==========================================

    await check('Direct priority update without audit denied', () =>
      assertFails(
        write('ammanEmployee', 'amman-b', {
          priority: 'high',
        })
      )
    );

    await check('Direct category update without audit denied', () =>
      assertFails(
        write('ammanEmployee', 'amman-b', {
          officialCategory: 'garbage',
        })
      )
    );

    await check('Direct status update without audit denied', () =>
      assertFails(
        write('ammanEmployee', 'amman-b', {
          status: 'in_progress',
          workStartedAt: serverTimestamp(),
        })
      )
    );

    await check('Direct approval without audit denied', () =>
      assertFails(
        write('ammanEmployee', 'amman-a', {
          reviewStatus: 'approved',
        })
      )
    );

    await check('Direct rejection without audit denied', () =>
      assertFails(
        write('ammanEmployee', 'amman-a', {
          reviewStatus: 'rejected',
        })
      )
    );

    await check('Cross-city priority update denied', () =>
      assertFails(
        write('ammanEmployee', 'irbid-a', {
          priority: 'high',
        })
      )
    );

    await check('Citizen priority update denied', () =>
      assertFails(
        write('citizenA', 'amman-b', {
          priority: 'low',
        })
      )
    );

    await check('Suspended employee update denied', () =>
      assertFails(
        write('suspended', 'amman-b', {
          officialCategory: 'garbage',
        })
      )
    );

    await check('Unassigned area does not bypass atomic audit', () =>
      assertFails(
        write('ammanEmployee', 'amman-no-area', {
          priority: 'high',
        })
      )
    );

    await check('Invalid priority denied', () =>
      assertFails(
        write('ammanEmployee', 'amman-b', {
          priority: 'critical',
        })
      )
    );

    await check('Invalid category denied', () =>
      assertFails(
        write('ammanEmployee', 'amman-b', {
          officialCategory: 'unknown',
        })
      )
    );

    await check('Multiple direct field updates denied', () =>
      assertFails(
        write('ammanEmployee', 'amman-b', {
          priority: 'high',
          officialCategory: 'garbage',
        })
      )
    );

    // ==========================================
    // 5. PROTECTED REPORT FIELDS
    // ==========================================

    const protectedFields = [
      ['cityId', 'irbid'],
      ['cityName', 'Fake City'],
      ['areaId', 'other'],
      ['areaName', 'Fake Area'],
      ['municipalityId', 'other'],
      ['citizenId', 'citizenB'],
      ['aiPredictedCategory', 'pothole'],
      ['citizenSelectedCategory', 'garbage'],
      ['latitude', 32],
      ['longitude', 36],
    ];

    for (const [field, value] of protectedFields) {
      await check('Protected field denied: ' + field, () =>
        assertFails(
          write('ammanEmployee', 'amman-b', {
            [field]: value,
          })
        )
      );
    }

    await check('Protected field deletion denied', () =>
      assertFails(
        write('ammanEmployee', 'amman-b', {
          cityId: deleteField(),
        })
      )
    );

    await check('Client report creation denied', () =>
      assertFails(
        setDoc(
          report('ammanEmployee', 'new-report'),
          { cityId: 'amman' }
        )
      )
    );

    await check('Client report deletion denied', () =>
      assertFails(
        deleteDoc(report('ammanEmployee', 'amman-a'))
      )
    );

    // ==========================================
    // 6. INTERNAL EMPLOYEE NOTES
    // ==========================================

    await check('Own city employee can create note', () =>
      assertSucceeds(
        setDoc(
          note('ammanEmployee', 'amman-a', 'note-1'),
          noteData('ammanEmployee')
        )
      )
    );

    await check('Own city employee can read note', () =>
      assertSucceeds(
        getDoc(note('ammanEmployee', 'amman-a', 'note-1'))
      )
    );

    await check('Own city employee can list notes', () =>
      assertSucceeds(
        getDocs(
          collection(
            db('ammanEmployee'),
            'reports',
            'amman-a',
            'employeeNotes'
          )
        )
      )
    );

    await check('Cross-city note read denied', () =>
      assertFails(
        getDoc(note('irbidEmployee', 'amman-a', 'note-1'))
      )
    );

    await check('Cross-city note creation denied', () =>
      assertFails(
        setDoc(
          note('irbidEmployee', 'amman-a', 'note-2'),
          noteData('irbidEmployee')
        )
      )
    );

    await check('Citizen cannot read internal notes', () =>
      assertFails(
        getDoc(note('citizenA', 'amman-a', 'note-1'))
      )
    );

    await check('Citizen cannot create internal notes', () =>
      assertFails(
        setDoc(
          note('citizenA', 'amman-a', 'note-3'),
          noteData('citizenA')
        )
      )
    );

    await check('Suspended employee cannot create note', () =>
      assertFails(
        setDoc(
          note('suspended', 'amman-a', 'note-4'),
          noteData('suspended')
        )
      )
    );

    await check('Forged employee identity denied', () =>
      assertFails(
        setDoc(
          note('ammanEmployee', 'amman-a', 'note-5'),
          noteData('irbidEmployee')
        )
      )
    );

    await check('Empty note denied', () =>
      assertFails(
        setDoc(
          note('ammanEmployee', 'amman-a', 'note-6'),
          noteData('ammanEmployee', '')
        )
      )
    );

    await check('Whitespace-only note denied', () =>
      assertFails(
        setDoc(
          note('ammanEmployee', 'amman-a', 'note-7'),
          noteData('ammanEmployee', '   ')
        )
      )
    );

    await check('Note exceeding 500 characters denied', () =>
      assertFails(
        setDoc(
          note('ammanEmployee', 'amman-a', 'note-8'),
          noteData('ammanEmployee', 'a'.repeat(501))
        )
      )
    );

    await check('Note editing denied', () =>
      assertFails(
        updateDoc(
          note('ammanEmployee', 'amman-a', 'note-1'),
          { text: 'Edited note' }
        )
      )
    );

    await check('Note deletion denied', () =>
      assertFails(
        deleteDoc(
          note('ammanEmployee', 'amman-a', 'note-1')
        )
      )
    );

    await check('No area does not prevent note creation', () =>
      assertSucceeds(
        setDoc(
          note('ammanEmployee', 'amman-no-area', 'note-9'),
          noteData('ammanEmployee')
        )
      )
    );

    // ==========================================
    // 7. FINAL DATA INTEGRITY
    // ==========================================

    await check('Original report data preserved', async () => {
      const snapshot = await assertSucceeds(
        read('ammanEmployee', 'amman-a')
      );

      const data = snapshot.data();

      assert.equal(data.cityId, 'amman');
      assert.equal(data.priority, 'medium');
      assert.equal(data.reviewStatus, 'awaiting_review');
      assert.equal(data.aiPredictedCategory, 'garbage');
      assert.equal(data.latitude, 31.95);
      assert.equal(data.longitude, 35.91);
    });

    await check('Approved report remains unchanged', async () => {
      const snapshot = await assertSucceeds(
        read('ammanEmployee', 'amman-b')
      );

      const data = snapshot.data();

      assert.equal(data.cityId, 'amman');
      assert.equal(data.areaId, 'b');
      assert.equal(data.priority, 'medium');
      assert.equal(data.officialCategory, 'water_leak');
      assert.equal(data.reviewStatus, 'approved');
      assert.equal(data.status, 'pending');
    });

    console.log('');
    console.log('========================================');
    console.log('UNIFIED DASHBOARD SECURITY TESTS PASSED');
    console.log('TOTAL PASSED: ' + passed);
    console.log('========================================');

  } finally {
    await env.cleanup();
  }
}

main().catch((error) => {
  console.error('TEST FAILED:', error);
  process.exitCode = 1;
});
