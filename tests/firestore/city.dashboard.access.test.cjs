const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { collection, doc, getDoc, getDocs, query, where, setDoc, updateDoc, deleteDoc, deleteField } = require('firebase/firestore');

async function main() {
  const env = await initializeTestEnvironment({
    projectId: 'demo-rasd',
    firestore: {
      host: '127.0.0.1', port: 8080,
      rules: fs.readFileSync(path.resolve(__dirname, '../../firestore.city.review.candidate.rules'), 'utf8'),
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
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      for (const [uid, id, status] of [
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
      ]) {
        const data = {role: 'employee', accountStatus: status, municipalityId: 'amman'};
        if (id !== undefined) data.cityId = id;
        await setDoc(doc(db, 'employees', uid), data);
      }
      for (const uid of ['citizenA', 'citizenB']) {
        await setDoc(doc(db, 'citizens', uid), {role: 'citizen', accountStatus: 'active'});
      }
      const base = {citizenId: 'citizenA', municipalityId: 'amman', category: 'pothole',
        aiPredictedCategory: 'garbage', citizenSelectedCategory: 'pothole',
        officialCategory: 'water_leak', reviewStatus: 'awaiting_review',
        status: 'pending', priority: 'medium', latitude: 31.95, longitude: 35.91};
      for (const [id, cityId, areaId] of [
        ['amman-a', 'amman', 'a'], ['amman-b', 'amman', 'b'],
        ['amman-no-area', 'amman', null], ['irbid-a', 'irbid', 'a'],
        ['legacy', undefined, 'a'], ['unassigned', null, null],
        ['empty', '', null], ['space', '   ', null],
        ['padded', ' amman ', null], ['numeric', 42, null], ['s-report', 's', null],
      ]) {
        const data = {...base, areaId};
        if (cityId !== undefined) data.cityId = cityId;
        await setDoc(doc(db, 'reports', id), data);
      }
    });
    const db = uid => env.authenticatedContext(uid).firestore();
    const report = (uid, id) => doc(db(uid), 'reports', id);
    const cityQuery = (uid, id) => query(collection(db(uid), 'reports'), where('cityId', '==', id));
    const read = (uid, id) => getDoc(report(uid, id));
    const write = (uid, id, data) => updateDoc(report(uid, id), data);
    for (const id of ['amman-a', 'amman-b', 'amman-no-area']) {
      await check('Own city read: ' + id, () => assertSucceeds(read('ammanEmployee', id)));
    }
    await check('City query returns exactly three reports across areas', async () => {
      const snapshot = await assertSucceeds(getDocs(cityQuery('ammanEmployee', 'amman')));
      assert.deepEqual(snapshot.docs.map(d => d.id).sort(), ['amman-a', 'amman-b', 'amman-no-area']);
    });
    await check('Cross-city read denied even with matching municipality', () => assertFails(read('ammanEmployee', 'irbid-a')));
    await check('Cross-city query denied', () => assertFails(getDocs(cityQuery('ammanEmployee', 'irbid'))));
    await check('Unfiltered report query denied', () => assertFails(getDocs(collection(db('ammanEmployee'), 'reports'))));
    await check('Legacy municipality query denied', () => assertFails(getDocs(query(collection(db('ammanEmployee'), 'reports'), where('municipalityId', '==', 'amman')))));
    await check('Legacy report denied to employee', () => assertFails(read('ammanEmployee', 'legacy')));
    await check('Unassigned report denied to employee', () => assertFails(read('ammanEmployee', 'unassigned')));
    await check('Suspended employee denied', () => assertFails(read('suspended', 'amman-a')));
    for (const [uid, id] of [['nullCity','unassigned'],['emptyCity','empty'],['spaceCity','space'],['paddedCity','padded'],['numericCity','numeric'],['missingCity','legacy']]) {
      await check('Malformed city profile denied: ' + uid, () => assertFails(read(uid, id)));
    }
    await check('Valid single-letter city ID is not rejected by whitespace regex', () => assertSucceeds(read('sCity', 's-report')));
    await check('Citizen owns legacy report', () => assertSucceeds(read('citizenA', 'legacy')));
    await check('Citizen owns unassigned report', () => assertSucceeds(read('citizenA', 'unassigned')));
    await check('Other citizen denied', () => assertFails(read('citizenB', 'amman-a')));
    await check('Guest denied', () => assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), 'reports', 'amman-a'))));
    await check('Own city priority update', () => assertSucceeds(write('ammanEmployee', 'amman-a', {priority: 'high'})));
    await check('Own city category update', () => assertSucceeds(write('ammanEmployee', 'amman-b', {officialCategory: 'garbage'})));
    await check('No area does not block own city priority', () => assertSucceeds(write('ammanEmployee', 'amman-no-area', {priority: 'high'})));
    await check('Cross-city priority denied', () => assertFails(write('ammanEmployee', 'irbid-a', {priority: 'high'})));
    await check('Cross-city category denied', () => assertFails(write('ammanEmployee', 'irbid-a', {officialCategory: 'garbage'})));
    await check('Citizen priority denied', () => assertFails(write('citizenA', 'amman-a', {priority: 'low'})));
    await check('Suspended employee category denied', () => assertFails(write('suspended', 'amman-a', {officialCategory: 'garbage'})));
    await check('Invalid priority denied', () => assertFails(write('ammanEmployee', 'amman-a', {priority: 'critical'})));
    await check('Invalid category denied', () => assertFails(write('ammanEmployee', 'amman-a', {officialCategory: 'unknown'})));
    for (const [field, value] of [['cityId','irbid'],['cityName','Fake'],['areaId','other'],['areaName','Fake'],['municipalityId','other'],['citizenId','citizenB'],['aiPredictedCategory','pothole'],['citizenSelectedCategory','garbage'],['latitude',32],['longitude',36]]) {
      await check('Protected field denied: ' + field, () => assertFails(write('ammanEmployee', 'amman-a', {[field]: value})));
    }
    await check('Protected field deletion denied', () => assertFails(write('ammanEmployee', 'amman-a', {cityId: deleteField()})));
    await check('Multiple field update denied', () => assertFails(write('ammanEmployee', 'amman-a', {priority: 'low', officialCategory: 'garbage'})));
    await check('Direct review approval denied pending trusted backend', () => assertFails(write('ammanEmployee', 'amman-a', {reviewStatus: 'approved'})));
    await check('Direct review rejection denied pending trusted backend', () => assertFails(write('ammanEmployee', 'amman-a', {reviewStatus: 'rejected'})));
    await check('Cross-city review denied', () => assertFails(write('ammanEmployee', 'irbid-a', {reviewStatus: 'approved'})));
    await check('Direct status update denied pending Member 4 integration', () => assertFails(write('ammanEmployee', 'amman-a', {status: 'in_progress'})));
    await check('Employee cannot change own city assignment', () => assertFails(updateDoc(doc(db('ammanEmployee'), 'employees', 'ammanEmployee'), {cityId: 'irbid'})));
    await check('Client report creation denied', () => assertFails(setDoc(report('ammanEmployee', 'new'), {cityId: 'amman'})));
    await check('Client report deletion denied', () => assertFails(deleteDoc(report('ammanEmployee', 'amman-a'))));
    await check('Original data and review state preserved', async () => {
      const snapshot = await assertSucceeds(read('ammanEmployee', 'amman-a'));
      const data = snapshot.data();
      assert.equal(data.cityId, 'amman');
      assert.equal(data.priority, 'high');
      assert.equal(data.reviewStatus, 'awaiting_review');
      assert.equal(data.aiPredictedCategory, 'garbage');
      assert.equal(data.latitude, 31.95);
    });
    console.log('CITY RULES PASSED: ' + passed);
  } finally {
    await env.cleanup();
  }
}
main().catch(error => { console.error('TEST FAILED:', error); process.exitCode = 1; });
