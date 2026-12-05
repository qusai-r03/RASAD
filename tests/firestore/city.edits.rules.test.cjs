const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {initializeTestEnvironment,assertSucceeds,assertFails}=require('@firebase/rules-unit-testing');
const {doc,collection,getDoc,setDoc,updateDoc,deleteDoc,writeBatch,serverTimestamp,Timestamp}=require('firebase/firestore');
async function main(){
 const env=await initializeTestEnvironment({projectId:'demo-rasd',firestore:{host:'127.0.0.1',port:8080,rules:fs.readFileSync(path.resolve(__dirname,'../../firestore.city.edits.candidate.rules'),'utf8')}});
 let passed=0;
 async function check(name,fn){await fn();passed++;console.log('PASS: '+name);}
 try {
  await env.clearFirestore();
  const base={cityId:'amman',citizenId:'c1',reviewStatus:'approved',priority:'medium',officialCategory:'pothole',status:'pending'};
  await env.withSecurityRulesDisabled(async ctx=>{
   const db=ctx.firestore();
   for(const [uid,cityId,accountStatus] of [['e1','amman','active'],['e2','irbid','active'],['e3','amman','suspended']])await setDoc(doc(db,'employees',uid),{role:'employee',cityId,accountStatus});
   for(const uid of ['c1','c2'])await setDoc(doc(db,'citizens',uid),{role:'citizen',accountStatus:'active'});
   await setDoc(doc(db,'reports','r'),base);
   await setDoc(doc(db,'reports','pending'),{...base,reviewStatus:'awaiting_review'});
  });
  const db=uid=>env.authenticatedContext(uid).firestore();
  const ref=(uid,id='r')=>doc(db(uid),'reports',id);
  const fields=['priority','officialCategory','status','workStartedAt','resolvedAt','citizenConfirmedAt'];
  const values=data=>Object.fromEntries(fields.map(k=>[k,data[k]??null]));
  let current={...base};
  function prepare(uid,action,changes,reportId='r',before=current){
   const firestore=db(uid),report=doc(firestore,'reports',reportId),event=doc(collection(report,'auditHistory'));
   const data={reportId,actorUid:uid,action,cityId:before.cityId,oldValues:values(before),newValues:values({...before,...changes}),createdAt:serverTimestamp()};
   return {firestore,report,event,data,update:{...changes,lastAuditId:event.id}};
  }
  function commit(uid,action,changes,mutate=()=>{},id='r',before=current){
   const p=prepare(uid,action,changes,id,before);mutate(p);
   const batch=writeBatch(p.firestore);batch.update(p.report,p.update);batch.set(p.event,p.data);return batch.commit();
  }
  async function refresh(){current=(await getDoc(ref('e1'))).data();}
  await check('Direct priority denied',()=>assertFails(updateDoc(ref('e1'),{priority:'high'})));
  await check('Direct category denied',()=>assertFails(updateDoc(ref('e1'),{officialCategory:'garbage'})));
  await check('Direct status denied',()=>assertFails(updateDoc(ref('e1'),{status:'in_progress',workStartedAt:serverTimestamp()})));
  await check('Audit only denied',()=>{const p=prepare('e1','priority_changed',{priority:'high'});return assertFails(setDoc(p.event,p.data));});
  await check('Report link without audit denied',()=>{const p=prepare('e1','priority_changed',{priority:'high'});return assertFails(updateDoc(p.report,p.update));});
  await check('Cross-city edit denied',()=>assertFails(commit('e2','priority_changed',{priority:'high'})));
  await check('Suspended employee edit denied',()=>assertFails(commit('e3','priority_changed',{priority:'high'})));
  await check('Citizen employee edit denied',()=>assertFails(commit('c1','priority_changed',{priority:'high'})));
  await check('Unapproved edit denied',()=>assertFails(commit('e1','priority_changed',{priority:'high'},()=>{},'pending',{...base,reviewStatus:'awaiting_review'})));
  await check('Invalid priority denied',()=>assertFails(commit('e1','priority_changed',{priority:'bad'})));
  await check('Invalid category denied',()=>assertFails(commit('e1','category_corrected',{officialCategory:'bad'})));
  await check('No-op denied',()=>assertFails(commit('e1','priority_changed',{priority:'medium'})));
  await check('Forged actor denied',()=>assertFails(commit('e1','priority_changed',{priority:'high'},p=>p.data.actorUid='e2')));
  await check('Forged before denied',()=>assertFails(commit('e1','priority_changed',{priority:'high'},p=>p.data.oldValues.priority='low')));
  await check('Forged after denied',()=>assertFails(commit('e1','priority_changed',{priority:'high'},p=>p.data.newValues.priority='low')));
  await check('Forged city denied',()=>assertFails(commit('e1','priority_changed',{priority:'high'},p=>p.data.cityId='irbid')));
  await check('Forged event timestamp denied',()=>assertFails(commit('e1','priority_changed',{priority:'high'},p=>p.data.createdAt=Timestamp.fromMillis(0))));
  await check('Protected field denied',()=>assertFails(commit('e1','priority_changed',{priority:'high'},p=>p.update.cityId='irbid')));
  await check('Priority update with audit',async()=>{await assertSucceeds(commit('e1','priority_changed',{priority:'high'}));await refresh();assert.equal(current.priority,'high');});
  const firstId=current.lastAuditId;
  await check('Category update with audit',async()=>{await assertSucceeds(commit('e1','category_corrected',{officialCategory:'garbage'}));await refresh();assert.equal(current.officialCategory,'garbage');});
  await check('Old audit ID reuse denied',()=>assertFails(updateDoc(ref('e1'),{priority:'low',lastAuditId:firstId})));
  await check('Skip status denied',()=>assertFails(commit('e1','resolution_changed',{status:'resolved',resolvedAt:serverTimestamp()})));
  await check('Start with audit',async()=>{await assertSucceeds(commit('e1','resolution_changed',{status:'in_progress',workStartedAt:serverTimestamp()}));await refresh();assert(current.workStartedAt instanceof Timestamp);});
  await check('Resolve with audit',async()=>{await assertSucceeds(commit('e1','resolution_changed',{status:'resolved',resolvedAt:serverTimestamp()}));await refresh();assert(current.resolvedAt instanceof Timestamp);});
  await check('Direct confirmation denied',()=>assertFails(updateDoc(ref('c1'),{citizenConfirmedAt:serverTimestamp()})));
  await check('Other citizen confirmation denied',()=>assertFails(commit('c2','citizen_confirmed',{citizenConfirmedAt:serverTimestamp()})));
  await check('Owner confirmation with audit',async()=>{await assertSucceeds(commit('c1','citizen_confirmed',{citizenConfirmedAt:serverTimestamp()}));await refresh();assert(current.citizenConfirmedAt instanceof Timestamp);});
  await check('Repeat confirmation denied',()=>assertFails(commit('c1','citizen_confirmed',{citizenConfirmedAt:serverTimestamp()})));
  const event=doc(db('e1'),'reports','r','auditHistory',firstId);
  await check('Audit immutable',()=>assertFails(updateDoc(event,{action:'fake'})));
  await check('Audit delete denied',()=>assertFails(deleteDoc(event)));
  await check('Audit records actual previous and new values',async()=>{const a=(await assertSucceeds(getDoc(event))).data();assert.equal(a.oldValues.priority,'medium');assert.equal(a.newValues.priority,'high');assert.equal(a.actorUid,'e1');});
  await check('Concurrent edits with stale before allow one winner',async()=>{
   const results=await Promise.allSettled([commit('e1','priority_changed',{priority:'low'}),commit('e1','priority_changed',{priority:'medium'})]);
   assert.equal(results.filter(r=>r.status==='fulfilled').length,1);
  });
  console.log('ATOMIC EDITS PASSED: '+passed);
 }finally{await env.cleanup();}
}
main().catch(e=>{console.error('TEST FAILED:',e);process.exitCode=1;});
