const fs=require('node:fs');
const path=require('node:path');
const {spawnSync}=require('node:child_process');
const suites=['city.review.rules.test.cjs','city.edits.rules.test.cjs','city.location.rules.test.cjs','city.corrections.rules.test.cjs','city.dashboard.unified.test.cjs'];
for(const name of suites){
 const original=path.join(__dirname,name);
 const temp=path.join(__dirname,'.unified-'+process.pid+'-'+name);
 try{
  fs.writeFileSync(temp,fs.readFileSync(original,'utf8').replace(/firestore\.city\.(review|edits|location|unified)\.candidate\.rules/g,'firestore.rules'),{flag:'wx'});
  const result=spawnSync(process.execPath,[temp],{stdio:'inherit'});
  if(result.error)throw result.error;
  if(result.status!==0)throw Error('Suite failed: '+name);
 }finally{if(fs.existsSync(temp))fs.unlinkSync(temp);}
}
console.log('UNIFIED REGRESSION PASSED: 5 suites (190 expected checks)');
