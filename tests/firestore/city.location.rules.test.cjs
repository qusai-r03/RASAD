const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {initializeTestEnvironment,assertSucceeds,assertFails}=require('@firebase/rules-unit-testing');
const {doc,collection,getDoc,getDocs,setDoc,updateDoc,deleteDoc,serverTimestamp,Timestamp}=require('firebase/firestore');
async function main(){
 const env=await initializeTestEnvironment({projectId:'demo-rasd',firestore:{host:'127.0.0.1',port:8080,rules:fs.readFileSync(path.resolve(__dirname,'../../firestore.city.location.candidate.rules'),'utf8')}});
 let passed=0;
 async function check(name,fn){await fn();passed++;console.log('PASS: '+name);}
 try{
  await env.clearFirestore();
  const base={cityId:'amman',areaId:'jubaiha',citizenId:'c1',reviewStatus:'approved',status:'pending',latitude:31.95,longitude:35.91};
  await env.withSecurityRulesDisabled(async ctx=>{
   const db=ctx.firestore();
   for(const [uid,cityId,accountStatus] of [['e1','amman','active'],['e2','irbid','active'],['e3','amman','suspended']])await setDoc(doc(db,'employees',uid),{role:'employee',cityId,accountStatus});
   await setDoc(doc(db,'citizens','c1'),{role:'citizen',accountStatus:'active'});
   await setDoc(doc(db,'reports','r'),base);
   await setDoc(doc(db,'reports','pending'),{...base,reviewStatus:'awaiting_review'});
  });
  const db=uid=>env.authenticatedContext(uid).firestore();
  const ref=(uid,id='p',report='r')=>doc(db(uid),'reports',report,'locationProposals',id);
  const payload=(uid='e1',report='r')=>({reportId:report,actorUid:uid,cityId:'amman',originalLatitude:31.95,originalLongitude:35.91,proposedLatitude:31.96,proposedLongitude:35.92,reason:'Correct road position',status:'pending_geographic_validation',createdAt:serverTimestamp()});
  const reject=(changes)=>assertFails(setDoc(ref('e1','invalid'),{...payload(),...changes}));
  await check('Cross-city proposal denied',()=>assertFails(setDoc(ref('e2'),payload('e2'))));
  await check('Suspended employee denied',()=>assertFails(setDoc(ref('e3'),payload('e3'))));
  await check('Citizen proposal denied',()=>assertFails(setDoc(ref('c1'),payload('c1'))));
  await check('Unapproved report proposal denied',()=>assertFails(setDoc(ref('e1','p','pending'),payload('e1','pending'))));
  await check('Missing report denied',()=>assertFails(setDoc(ref('e1','p','missing'),payload('e1','missing'))));
  await check('Invalid latitude denied',()=>reject({proposedLatitude:91}));
  await check('Invalid longitude denied',()=>reject({proposedLongitude:-181}));
  await check('NaN denied',()=>reject({proposedLatitude:NaN}));
  await check('Unchanged coordinates denied',()=>reject({proposedLatitude:31.95,proposedLongitude:35.91}));
  await check('Blank reason denied',()=>reject({reason:'   '}));
  await check('Long reason denied',()=>reject({reason:'a'.repeat(501)}));
  await check('Forged original coordinate denied',()=>reject({originalLatitude:0}));
  await check('Forged actor denied',()=>reject({actorUid:'e2'}));
  await check('Forged city denied',()=>reject({cityId:'irbid'}));
  await check('Forged report denied',()=>reject({reportId:'pending'}));
  await check('Forged timestamp denied',()=>reject({createdAt:Timestamp.fromMillis(0)}));
  await check('Client approval denied',()=>reject({status:'approved'}));
  await check('Client supplied target city denied',()=>reject({targetCityId:'irbid'}));
  await check('Valid proposal saved',()=>assertSucceeds(setDoc(ref('e1'),payload())));
  await check('Same-city employee reads proposals',()=>assertSucceeds(getDocs(collection(db('e1'),'reports','r','locationProposals'))));
  await check('Cross-city read denied',()=>assertFails(getDoc(ref('e2'))));
  await check('Citizen internal proposal read denied',()=>assertFails(getDoc(ref('c1'))));
  await check('Proposal modification denied',()=>assertFails(updateDoc(ref('e1'),{status:'approved'})));
  await check('Proposal deletion denied',()=>assertFails(deleteDoc(ref('e1'))));
  await check('Direct official GPS write denied',()=>assertFails(updateDoc(doc(db('e1'),'reports','r'),{officialLatitude:31.96,officialLongitude:35.92})));
  await check('Direct original GPS write denied',()=>assertFails(updateDoc(doc(db('e1'),'reports','r'),{latitude:31.96})));
  await check('Direct area reassignment denied',()=>assertFails(updateDoc(doc(db('e1'),'reports','r'),{areaId:'other'})));
  await check('Report remains unchanged after proposal',async()=>{const data=(await assertSucceeds(getDoc(doc(db('e1'),'reports','r')))).data();assert.deepEqual(data,base);});
  console.log('LOCATION PROPOSALS PASSED: '+passed);
 }finally{await env.cleanup();}
}
main().catch(e=>{console.error('TEST FAILED:',e);process.exitCode=1;});
