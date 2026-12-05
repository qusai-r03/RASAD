const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, collection, getDoc, getDocs, setDoc, updateDoc, deleteDoc, serverTimestamp, Timestamp } = require('firebase/firestore');

async function main() {
  const env = await initializeTestEnvironment({
    projectId: 'demo-rasd',
    firestore: {host: '127.0.0.1', port: 8080,
      rules: fs.readFileSync(path.resolve(__dirname, '../../firestore.city.operations.candidate.rules'), 'utf8')},
  });
  let passed = 0;
  async function check(label, operation) {
    await operation();
    console.log('PASS: ' + label);
    passed++;
  }
  try {
    await env.clearFirestore();
    await env.withSecurityRulesDisabled(async ctx => {
      const db = ctx.firestore();
      for (const [id, cityId, accountStatus] of [['e1','amman','active'],['e2','irbid','active'],['e3','amman','suspended']]) {
        await setDoc(doc(db,'employees',id), {role:'employee',cityId,accountStatus});
      }
      for (const id of ['c1','c2']) {
        await setDoc(doc(db,'citizens',id), {role:'citizen',accountStatus:'active'});
      }
      for (const [id, reviewStatus, cityId] of [['approved','approved','amman'],['pending','awaiting_review','amman'],['rejected','rejected','amman'],['other','approved','irbid']]) {
        await setDoc(doc(db,'reports',id), {citizenId:'c1',cityId,reviewStatus,status:'pending',priority:'medium'});
      }
    });
    const db = id => env.authenticatedContext(id).firestore();
    const ref = (uid,id) => doc(db(uid),'reports',id);
    const write = (uid,id,data) => updateDoc(ref(uid,id),data);
    const start = () => ({status:'in_progress',workStartedAt:serverTimestamp()});
    const resolve = () => ({status:'resolved',resolvedAt:serverTimestamp()});
    const confirm = () => ({citizenConfirmedAt:serverTimestamp()});
    await check('Cross-city start denied',()=>assertFails(write('e2','approved',start())));
    await check('Suspended employee start denied',()=>assertFails(write('e3','approved',start())));
    await check('Citizen start denied',()=>assertFails(write('c1','approved',start())));
    await check('Unreviewed start denied',()=>assertFails(write('e1','pending',start())));
    await check('Rejected start denied',()=>assertFails(write('e1','rejected',start())));
    await check('Skipping in_progress denied',()=>assertFails(write('e1','approved',resolve())));
    await check('Status without timestamp denied',()=>assertFails(write('e1','approved',{status:'in_progress'})));
    await check('Forged timestamp denied',()=>assertFails(write('e1','approved',{status:'in_progress',workStartedAt:Timestamp.fromMillis(0)})));
    await check('Status with protected field denied',()=>assertFails(write('e1','approved',{...start(),cityId:'irbid'})));
    await check('Premature citizen confirmation denied',()=>assertFails(write('c1','approved',confirm())));
    await check('Approved complaint starts with timestamp',()=>assertSucceeds(write('e1','approved',start())));
    await check('Repeated start denied',()=>assertFails(write('e1','approved',start())));
    await check('Cross-city resolution denied',()=>assertFails(write('e2','approved',resolve())));
    await check('Approved complaint resolves with timestamp',()=>assertSucceeds(write('e1','approved',resolve())));
    await check('Repeated resolution denied',()=>assertFails(write('e1','approved',resolve())));
    await check('Direct reopening denied',()=>assertFails(write('e1','approved',start())));
    await check('Other citizen confirmation denied',()=>assertFails(write('c2','approved',confirm())));
    await check('Employee confirmation denied',()=>assertFails(write('e1','approved',confirm())));
    await check('Forged confirmation timestamp denied',()=>assertFails(write('c1','approved',{citizenConfirmedAt:Timestamp.fromMillis(0)})));
    await check('Owner confirms resolved complaint',()=>assertSucceeds(write('c1','approved',confirm())));
    await check('Repeated confirmation denied',()=>assertFails(write('c1','approved',confirm())));
    await check('History timestamps preserved',async()=>{
      const snapshot=await assertSucceeds(getDoc(ref('e1','approved')));
      const data=snapshot.data();
      assert.equal(data.status,'resolved');
      assert.equal(data.cityId,'amman');
      assert(data.workStartedAt instanceof Timestamp);
      assert(data.resolvedAt instanceof Timestamp);
      assert(data.citizenConfirmedAt instanceof Timestamp);
      assert(data.workStartedAt.toMillis()<=data.resolvedAt.toMillis());
      assert(data.resolvedAt.toMillis()<=data.citizenConfirmedAt.toMillis());
    });
    const note=(uid,id='n1',report='approved')=>doc(db(uid),'reports',report,'employeeNotes',id);
    const payload=(uid,text='Inspection complete')=>({employeeId:uid,text,createdAt:serverTimestamp()});
    await check('Same-city employee adds note',()=>assertSucceeds(setDoc(note('e1'),payload('e1'))));
    await check('Same-city employee reads notes',()=>assertSucceeds(getDocs(collection(db('e1'),'reports','approved','employeeNotes'))));
    await check('Cross-city note create denied',()=>assertFails(setDoc(note('e2','n2'),payload('e2'))));
    await check('Cross-city note read denied',()=>assertFails(getDoc(note('e2'))));
    await check('Cross-city notes query denied',()=>assertFails(getDocs(collection(db('e2'),'reports','approved','employeeNotes'))));
    await check('Citizen internal note read denied',()=>assertFails(getDoc(note('c1'))));
    await check('Citizen note create denied',()=>assertFails(setDoc(note('c1','n2'),payload('c1'))));
    await check('Suspended employee note denied',()=>assertFails(setDoc(note('e3','n2'),payload('e3'))));
    await check('Spoofed author denied',()=>assertFails(setDoc(note('e1','n2'),payload('e2'))));
    await check('Empty note denied',()=>assertFails(setDoc(note('e1','n2'),payload('e1',''))));
    await check('Whitespace note denied',()=>assertFails(setDoc(note('e1','n2'),payload('e1','   '))));
    await check('Overlong note denied',()=>assertFails(setDoc(note('e1','n2'),payload('e1','a'.repeat(501)))));
    await check('Note forged timestamp denied',()=>assertFails(setDoc(note('e1','n2'),{...payload('e1'),createdAt:Timestamp.fromMillis(0)})));
    await check('Note extra fields denied',()=>assertFails(setDoc(note('e1','n2'),{...payload('e1'),role:'admin'})));
    await check('Note edit denied',()=>assertFails(updateDoc(note('e1'),{text:'changed'})));
    await check('Note delete denied',()=>assertFails(deleteDoc(note('e1'))));
    await check('Note on missing report denied',()=>assertFails(setDoc(note('e1','n2','missing'),payload('e1'))));
    await check('Direct review approval still denied',()=>assertFails(write('e1','pending',{reviewStatus:'approved'})));
    console.log('CITY OPERATIONS PASSED: '+passed);
  } finally { await env.cleanup(); }
}
main().catch(error=>{console.error('TEST FAILED:',error);process.exitCode=1;});
