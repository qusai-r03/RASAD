const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {initializeTestEnvironment,assertSucceeds,assertFails}=require('@firebase/rules-unit-testing');
const {doc,getDoc,setDoc,updateDoc,deleteDoc,writeBatch,serverTimestamp,Timestamp}=require('firebase/firestore');
async function main(){
 const env=await initializeTestEnvironment({projectId:'demo-rasd',firestore:{host:'127.0.0.1',port:8080,rules:fs.readFileSync(path.resolve(__dirname,'../../firestore.city.unified.candidate.rules'),'utf8')}});
 let passed=0;
 async function check(name,fn){await fn();passed++;console.log('PASS: '+name);}
 try{
  await env.clearFirestore();
  const resolvedAt=Timestamp.fromMillis(1000), confirmedAt=Timestamp.fromMillis(2000);
  const parent={cityId:'amman',citizenId:'c1',reviewStatus:'approved',status:'resolved',resolvedAt,citizenConfirmedAt:confirmedAt,workStartedAt:Timestamp.fromMillis(500)};
  const ids=['AAAAAAAAAAAAAAAAAAAA','BBBBBBBBBBBBBBBBBBBB','CCCCCCCCCCCCCCCCCCCC','DDDDDDDDDDDDDDDDDDDD','EEEEEEEEEEEEEEEEEEEE','FFFFFFFFFFFFFFFFFFFF'];
  await env.withSecurityRulesDisabled(async ctx=>{
   const db=ctx.firestore();
   for(const [uid,cityId,accountStatus] of [['e1','amman','active'],['e2','irbid','active'],['e3','amman','suspended']])await setDoc(doc(db,'employees',uid),{role:'employee',cityId,accountStatus});
   for(const uid of ['c1','c2'])await setDoc(doc(db,'citizens',uid),{role:'citizen',accountStatus:'active'});
   await setDoc(doc(db,'reports','r'),parent);
   for(let i=0;i<4;i++)await setDoc(doc(db,'reports','r','correctionRequests',ids[i]),{reportId:'r',citizenId:'c1',reasonType:i===1?'incorrect_location':'incorrect_status',reason:'Please review',status:'pending'});
  });
  const db=uid=>env.authenticatedContext(uid).firestore();
  const report=uid=>doc(db(uid),'reports','r');
  const req=(uid,id)=>doc(db(uid),'reports','r','correctionRequests',id);
  const audit=(uid,id)=>doc(db(uid),'reports','r','correctionRequests',id,'audit','decision');
  const create=(uid,id,overrides={})=>setDoc(req(uid,id),{reportId:'r',citizenId:uid,reasonType:'incorrect_status',reason:'Not fixed',status:'pending',createdAt:serverTimestamp(),...overrides});
  function decide(uid,id,decision='accepted',reopened=false,mutate=()=>{}){
   const firestore=db(uid);const batch=writeBatch(firestore);
   const note=decision==='rejected'?'Not substantiated':null;
   const update={status:decision,decisionReason:note,decidedBy:uid,decidedAt:serverTimestamp(),reopened};
   const event={reportId:'r',requestId:id,actorUid:uid,cityId:'amman',action:decision==='accepted'?'correction_accepted':'correction_rejected',createdAt:serverTimestamp(),
    oldValues:{requestStatus:'pending',complaintStatus:'resolved',resolvedAt,citizenConfirmedAt:confirmedAt},
    newValues:{requestStatus:decision,complaintStatus:reopened?'in_progress':'resolved',resolvedAt:reopened?null:resolvedAt,citizenConfirmedAt:reopened?null:confirmedAt,reopened,decisionReason:note}};
   const reportUpdate={status:'in_progress',resolvedAt:null,citizenConfirmedAt:null,lastCorrectionRequestId:id};
   mutate(update,event,reportUpdate);
   batch.update(doc(firestore,'reports','r','correctionRequests',id),update);
   if(reopened)batch.update(doc(firestore,'reports','r'),reportUpdate);
   batch.set(doc(firestore,'reports','r','correctionRequests',id,'audit','decision'),event);
   return batch.commit();
  }
  await check('Owner creates pending request',()=>assertSucceeds(create('c1',ids[4])));
  await check('Other citizen create denied',()=>assertFails(create('c2',ids[5])));
  await check('Employee cannot create citizen request',()=>assertFails(create('e1',ids[5])));
  await check('Forged reason type denied',()=>assertFails(create('c1',ids[5],{reasonType:'invalid'})));
  await check('Blank reason denied',()=>assertFails(create('c1',ids[5],{reason:'  '})));
  await check('Citizen reads own request',()=>assertSucceeds(getDoc(req('c1',ids[0]))));
  await check('Cross-city request read denied',()=>assertFails(getDoc(req('e2',ids[0]))));
  await check('Direct decision denied',()=>assertFails(updateDoc(req('e1',ids[0]),{status:'accepted'})));
  await check('Citizen decision denied',()=>assertFails(decide('c1',ids[0])));
  await check('Cross-city decision denied',()=>assertFails(decide('e2',ids[0])));
  await check('Suspended employee denied',()=>assertFails(decide('e3',ids[0])));
  await check('Reason type cannot be changed',()=>assertFails(decide('e1',ids[0],'accepted',false,u=>u.reasonType='other')));
  await check('Missing rejection reason denied',()=>assertFails(decide('e1',ids[0],'rejected',false,(u,e)=>{u.decisionReason=null;e.newValues.decisionReason=null;})));
  await check('Forged actor denied',()=>assertFails(decide('e1',ids[0],'accepted',false,(u,e)=>e.actorUid='e2')));
  await check('Location request cannot reopen',()=>assertFails(decide('e1',ids[1],'accepted',true)));
  await check('Rejected request cannot reopen',()=>assertFails(decide('e1',ids[0],'rejected',true)));
  await check('Direct reopening denied',()=>assertFails(updateDoc(report('e1'),{status:'in_progress',resolvedAt:null,citizenConfirmedAt:null,lastCorrectionRequestId:ids[0]})));
  await check('Acceptance without reopening succeeds',()=>assertSucceeds(decide('e1',ids[1])));
  await check('Rejection with reason succeeds',()=>assertSucceeds(decide('e1',ids[2],'rejected')));
  await check('Repeated decision denied',()=>assertFails(decide('e1',ids[1])));
  await check('Audit edit denied',()=>assertFails(updateDoc(audit('e1',ids[1]),{actorUid:'e2'})));
  await check('Audit delete denied',()=>assertFails(deleteDoc(audit('e1',ids[1]))));
  await check('Protected field change during reopen denied',()=>assertFails(decide('e1',ids[0],'accepted',true,(u,e,p)=>p.cityId='irbid')));
  await check('Eligible correction reopens atomically',()=>assertSucceeds(decide('e1',ids[0],'accepted',true)));
  await check('Reopen clears current resolution and retains prior history',async()=>{
   const p=(await getDoc(report('e1'))).data(),e=(await getDoc(audit('e1',ids[0]))).data();
   assert.equal(p.status,'in_progress');assert.equal(p.resolvedAt,null);assert.equal(p.citizenConfirmedAt,null);
   assert.equal(e.oldValues.resolvedAt.toMillis(),1000);assert.equal(e.oldValues.citizenConfirmedAt.toMillis(),2000);
  });
  await check('Second reopen while in progress denied',()=>assertFails(decide('e1',ids[3],'accepted',true)));
  async function auditedUpdate(uid, id, action, changes) {
    const firestore = db(uid);
    const ref = doc(firestore, 'reports', 'r');
    const before = (await getDoc(ref)).data();
    const fields = ['priority', 'officialCategory', 'status', 'workStartedAt',
      'resolvedAt', 'citizenConfirmedAt'];
    const oldValues = Object.fromEntries(fields.map(field => [field, before[field] ?? null]));
    const batch = writeBatch(firestore);
    batch.update(ref, {...changes, lastAuditId: id});
    batch.set(doc(firestore, 'reports', 'r', 'auditHistory', id), {
      reportId: 'r', actorUid: uid, cityId: before.cityId, action, oldValues,
      newValues: {...oldValues, ...changes}, createdAt: serverTimestamp(),
    });
    return batch.commit();
  }
  await check('Employee resolves the reopened report with an audit event', () =>
    assertSucceeds(auditedUpdate('e1', 'R'.repeat(20), 'resolution_changed', {
      status: 'resolved', resolvedAt: serverTimestamp(),
    })));
  await check('Citizen confirms the new resolution cycle', () =>
    assertSucceeds(auditedUpdate('c1', 'C'.repeat(20), 'citizen_confirmed', {
      citizenConfirmedAt: serverTimestamp(),
    })));
  await check('Duplicate confirmation in the new cycle is denied', () =>
    assertFails(auditedUpdate('c1', 'X'.repeat(20), 'citizen_confirmed', {
      citizenConfirmedAt: serverTimestamp(),
    })));
  await check('New cycle timestamps and original correction history remain intact', async()=>{
    const p=(await getDoc(report('e1'))).data();
    const prior=(await getDoc(audit('e1',ids[0]))).data();
    const resolved=(await getDoc(doc(db('e1'),'reports','r','auditHistory','R'.repeat(20)))).data();
    const confirmed=(await getDoc(doc(db('e1'),'reports','r','auditHistory','C'.repeat(20)))).data();
    assert.equal(p.status,'resolved');
    assert.ok(p.resolvedAt.toMillis()>2000);
    assert.ok(p.citizenConfirmedAt.toMillis()>=p.resolvedAt.toMillis());
    assert.equal(prior.oldValues.resolvedAt.toMillis(),1000);
    assert.equal(prior.oldValues.citizenConfirmedAt.toMillis(),2000);
    assert.equal(resolved.newValues.resolvedAt.toMillis(),p.resolvedAt.toMillis());
    assert.equal(confirmed.newValues.citizenConfirmedAt.toMillis(),p.citizenConfirmedAt.toMillis());
  });
  console.log('CORRECTIONS PASSED: '+passed);
 }finally{await env.cleanup();}
}
main().catch(e=>{console.error('TEST FAILED:',e);process.exitCode=1;});
