const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase/app');
const {getAuth,connectAuthEmulator,signInWithEmailAndPassword}=require('firebase/auth');
const {getFirestore,connectFirestoreEmulator,doc,getDoc,collection,query,where,getDocs}=require('firebase/firestore');
const base='http://127.0.0.1:8000';
async function main(){
 const apps=[];
 async function session(id){
  const app=initializeApp({projectId:'demo-rasd',apiKey:'demo-api-key',appId:'1:1234567890:web:1234567890abcdef'},id);
  apps.push(app);
  const auth=getAuth(app);connectAuthEmulator(auth,'http://127.0.0.1:9099');
  const db=getFirestore(app);connectFirestoreEmulator(db,'127.0.0.1',8080);
  const {user}=await signInWithEmailAndPassword(auth,id+'@rasd.invalid','LocalDemo123!');
  return {db,user,token:await user.getIdToken()};
 }
 async function submit(token,lat,lon){
  const form=new FormData();
  form.append('category','pothole');form.append('description','Local integration test');
  form.append('latitude',String(lat));form.append('longitude',String(lon));
  // Generate a visible, valid 96x64 RGB PNG with standard Node libraries.
  const {deflateSync}=require('node:zlib');
  function chunk(type,data){
   const name=Buffer.from(type), payload=Buffer.concat([name,data]);
   let crc=0xffffffff;
   for(const byte of payload){crc^=byte;for(let i=0;i<8;i++)crc=(crc>>>1)^((crc&1)?0xedb88320:0);}
   const size=Buffer.alloc(4), checksum=Buffer.alloc(4);
   size.writeUInt32BE(data.length);checksum.writeUInt32BE((crc^0xffffffff)>>>0);
   return Buffer.concat([size,payload,checksum]);
  }
  const header=Buffer.alloc(13);header.writeUInt32BE(96,0);header.writeUInt32BE(64,4);header[8]=8;header[9]=2;
  const pixels=Buffer.alloc(64*(1+96*3));
  for(let y=0;y<64;y++)for(let x=0;x<96;x++){
   const p=y*289+1+x*3, dark=((x-48)/23)**2+((y-32)/13)**2<1;
   pixels[p]=dark?35:135;pixels[p+1]=dark?38:140;pixels[p+2]=dark?42:145;
  }
  const png=Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),chunk('IHDR',header),chunk('IDAT',deflateSync(pixels)),chunk('IEND',Buffer.alloc(0))]);
  form.append('image',new Blob([png],{type:'image/png'}),'demo.png');
  return fetch(base+'/reports/',{method:'POST',headers:{Authorization:'Bearer '+token},body:form});
 }
 try{
  const health=await (await fetch(base+'/health')).json();
  assert.equal(health.project,'demo-rasd');assert.equal(health.mode,'local-integration');
  const citizen=await session('9000000003'), other=await session('9000000004');
  const amman=await session('9000000001'), irbid=await session('9000000002');
  assert.equal((await submit('invalid',31.95,35.91)).status,401);
  console.log('PASS: Invalid token rejected');
  assert.equal((await submit(amman.token,31.95,35.91)).status,403);
  console.log('PASS: Employee submission rejected');
  assert.equal((await submit(citizen.token,0,0)).status,422);
  console.log('PASS: Unsupported city rejected');
  const response=await submit(citizen.token,31.95,35.91);
  const body=await response.json();assert.equal(response.status,200,JSON.stringify(body));
  assert.equal(body.cityId,'amman');assert.equal(body.areaId,null);
  console.log('PASS: Citizen submission assigned city with unknown area');
  const image=await fetch(body.imageUrl,{headers:{Origin:'http://localhost:64703'}});assert.equal(image.status,200);
  assert.match(image.headers.get('content-type')||'',/^image\/png\b/);
  assert.equal(image.headers.get('access-control-allow-origin'),'http://localhost:64703');
  const bytes=Buffer.from(await image.arrayBuffer());assert.equal(bytes.readUInt32BE(16),96);assert.equal(bytes.readUInt32BE(20),64);
  console.log('PASS: Demo image stored locally');
  const ref=db=>doc(db,'reports',body.reportId);
  const own=(await getDoc(ref(citizen.db))).data();
  assert.equal(own.citizenId,citizen.user.uid);assert.equal(own.status,'pending');
  assert.equal(own.cityId,'amman');assert.equal(own.areaId,null);
  console.log('PASS: Citizen reads persisted report');
  assert.ok((await getDoc(ref(amman.db))).exists());
  const reports=await getDocs(query(collection(amman.db,'reports'),where('cityId','==','amman')));
  assert.ok(reports.docs.some(d=>d.id===body.reportId));
  console.log('PASS: Same-city employee read and query');
  await assert.rejects(getDoc(ref(irbid.db)),e=>e.code==='permission-denied');
  console.log('PASS: Other-city employee denied');
  await assert.rejects(getDoc(ref(other.db)),e=>e.code==='permission-denied');
  console.log('PASS: Other citizen denied');
  console.log('LOCAL E2E PASSED: 9 checks; reportId='+body.reportId);
 }finally{await Promise.all(apps.map(deleteApp));}
}
main().catch(e=>{console.error('LOCAL E2E FAILED:',e);process.exitCode=1;});
