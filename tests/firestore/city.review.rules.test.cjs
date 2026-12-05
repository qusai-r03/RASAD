const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc, deleteDoc, writeBatch, serverTimestamp, Timestamp } = require('firebase/firestore');
async function main() {
  const env = await initializeTestEnvironment({projectId:'demo-rasd',firestore:{host:'127.0.0.1',port:8080,
    rules:fs.readFileSync(path.resolve(__dirname,'../../firestore.city.review.candidate.rules'),'utf8')}});
  let passed=0;
  async function check(label, fn){await fn();passed++;console.log('PASS: '+label);}
  try {
    await env.clearFirestore();
    await env.withSecurityRulesDisabled(async ctx=>{
      const db=ctx.firestore();
      for(const [uid,cityId,accountStatus] of [['e1','amman','active'],['e2','irbid','active'],['e3','amman','suspended']]){
        await setDoc(doc(db,'employees',uid),{role:'employee',cityId,accountStatus});
      }
      await setDoc(doc(db,'citizens','c1'),{role:'citizen',accountStatus:'active'});
      for(const id of ['approve','reject','invalid','legacy','race','other']){
        const data={citizenId:'c1',cityId:id==='other'?'irbid':'amman',status:'pending',priority:'medium',category:'pothole',aiPredictedCategory:'garbage'};
        if(id!=='legacy')data.reviewStatus='awaiting_review';
        await setDoc(doc(db,'reports',id),data);
      }
    });
    const db=uid=>env.authenticatedContext(uid).firestore();
    const ref=(uid,id)=>doc(db(uid),'reports',id);
    const event=(uid,id)=>doc(db(uid),'reports',id,'auditHistory','initial-review');
    function payload(uid,id,decision='approved',options={}){
      const {category='pothole',priority='high',reason='Duplicate complaint',legacy=false}=options;
      const approved=decision==='approved';
      return {
        update:{reviewStatus:decision,reviewedBy:uid,reviewedAt:serverTimestamp(),rejectionReason:approved?null:reason,
          ...(approved?{officialCategory:category,priority}: {})},
        audit:{reportId:id,actorUid:uid,action:approved?'complaint_approved':'complaint_rejected',
          cityId:id==='other'?'irbid':'amman',createdAt:serverTimestamp(),
          oldValues:{reviewStatus:legacy?null:'awaiting_review',officialCategory:null,priority:'medium'},
          newValues:{reviewStatus:decision,officialCategory:approved?category:null,priority:approved?priority:'medium',rejectionReason:approved?null:reason}}
      };
    }
    function commit(uid,id,decision='approved',options={},mutate=()=>{}){
      const data=payload(uid,id,decision,options);mutate(data);
      const firestore=db(uid);const batch=writeBatch(firestore);
      batch.update(doc(firestore,'reports',id),data.update);
      batch.set(doc(firestore,'reports',id,'auditHistory','initial-review'),data.audit);
      return batch.commit();
    }
    await check('Report-only approval denied',()=>assertFails(updateDoc(ref('e1','invalid'),payload('e1','invalid').update)));
    await check('Audit-only creation denied',()=>assertFails(setDoc(event('e1','invalid'),payload('e1','invalid').audit)));
    await check('Cross-city review denied',()=>assertFails(commit('e2','invalid')));
    await check('Suspended employee review denied',()=>assertFails(commit('e3','invalid')));
    await check('Citizen review denied',()=>assertFails(commit('c1','invalid')));
    await check('Invalid category denied',()=>assertFails(commit('e1','invalid','approved',{category:'bad'})));
    await check('Invalid priority denied',()=>assertFails(commit('e1','invalid','approved',{priority:'critical'})));
    await check('Empty rejection reason denied',()=>assertFails(commit('e1','invalid','rejected',{reason:''})));
    await check('Whitespace rejection reason denied',()=>assertFails(commit('e1','invalid','rejected',{reason:'  '})));
    await check('Overlong rejection reason denied',()=>assertFails(commit('e1','invalid','rejected',{reason:'a'.repeat(501)})));
    await check('Forged audit actor denied',()=>assertFails(commit('e1','invalid','approved',{},d=>d.audit.actorUid='e2')));
    await check('Forged reviewer denied',()=>assertFails(commit('e1','invalid','approved',{},d=>d.update.reviewedBy='e2')));
    await check('Forged audit old value denied',()=>assertFails(commit('e1','invalid','approved',{},d=>d.audit.oldValues.priority='low')));
    await check('Forged audit new value denied',()=>assertFails(commit('e1','invalid','approved',{},d=>d.audit.newValues.priority='low')));
    await check('Forged audit city denied',()=>assertFails(commit('e1','invalid','approved',{},d=>d.audit.cityId='irbid')));
    await check('Forged timestamp denied',()=>assertFails(commit('e1','invalid','approved',{},d=>d.audit.createdAt=Timestamp.fromMillis(0))));
    await check('Protected field change denied',()=>assertFails(commit('e1','invalid','approved',{},d=>d.update.cityId='irbid')));
    await check('Rejection cannot change category',()=>assertFails(commit('e1','invalid','rejected',{},d=>d.update.officialCategory='garbage')));
    await check('Failed batch leaves report and audit unchanged',async()=>{
      const snap=await assertSucceeds(getDoc(ref('e1','invalid')));
      assert.equal(snap.data().reviewStatus,'awaiting_review');
      assert.equal((await assertSucceeds(getDoc(event('e1','invalid')))).exists(),false);
    });
    await check('Atomic approval succeeds',()=>assertSucceeds(commit('e1','approve')));
    await check('Atomic rejection succeeds',()=>assertSucceeds(commit('e1','reject','rejected')));
    await check('Legacy pending review can be approved',()=>assertSucceeds(commit('e1','legacy','approved',{legacy:true})));
    await check('Repeated review denied',()=>assertFails(commit('e1','approve')));
    await check('Approved to rejected denied',()=>assertFails(commit('e1','approve','rejected')));
    await check('Audit edit denied',()=>assertFails(updateDoc(event('e1','approve'),{actorUid:'e2'})));
    await check('Audit delete denied',()=>assertFails(deleteDoc(event('e1','approve'))));
    await check('Cross-city audit read denied',()=>assertFails(getDoc(event('e2','approve'))));
    await check('Citizen internal audit read denied',()=>assertFails(getDoc(event('c1','approve'))));
    await check('Approval preserves resolution and original classification',async()=>{
      const report=(await assertSucceeds(getDoc(ref('e1','approve')))).data();
      const audit=(await assertSucceeds(getDoc(event('e1','approve')))).data();
      assert.equal(report.status,'pending');assert.equal(report.category,'pothole');
      assert.equal(report.aiPredictedCategory,'garbage');assert.equal(report.reviewStatus,'approved');
      assert.equal(report.reviewedBy,'e1');assert.equal(report.priority,'high');
      assert.equal(report.reviewedAt.toMillis(),audit.createdAt.toMillis());
      assert.equal(audit.newValues.reviewStatus,'approved');
    });
    await check('Concurrent decisions allow exactly one winner',async()=>{
      const results=await Promise.allSettled([commit('e1','race'),commit('e1','race','rejected')]);
      assert.equal(results.filter(x=>x.status==='fulfilled').length,1);
      const report=(await getDoc(ref('e1','race'))).data();
      const audit=(await getDoc(event('e1','race'))).data();
      assert.equal(report.reviewStatus,audit.newValues.reviewStatus);
    });
    console.log('ATOMIC REVIEW PASSED: '+passed);
  }finally{await env.cleanup();}
}
main().catch(e=>{console.error('TEST FAILED:',e);process.exitCode=1;});
