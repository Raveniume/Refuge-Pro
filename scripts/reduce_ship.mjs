// Reduce hull detail for the first frame only. Preserve source vertices
// and colors, including material discontinuities and opaque glazing.
import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
const {MeshoptSimplifier:opt}=await import(pathToFileURL(process.argv[2]).href);
await opt.ready;
const input=fs.readFileSync(0);
if (input.toString('ascii',0,4)!=='RFU3') throw new Error('Expected a flight hull');
const count=input.readUInt32LE(4);
const sizes=Array.from({length:5},(_,i)=>input.readUInt32LE(8+i*4));
const points=new Float32Array(3*count);
const channels=new Float32Array(6*count);
for(let i=0;i<count;++i) {
 const p=28+16*i;
 for(let a=0;a<3;++a){
   points[3*i+a]=input.readInt16LE(p+2*a)/64000;
   channels[6*i+a]=input.readInt8(p+a+6)/127;
   channels[6*i+a+3]=input[p+a+9]/255;
 }
}
let k=28+count*16;
let prev=0;
let groups=[];
for(let j=0;j<5;++j){
 const ids=new Uint32Array(sizes[j]);
 for(let i=0;i<ids.length;i++,k+=4) {
   prev+=input.readInt32LE(k);
   if(prev<0 || prev>=count)throw new Error('Bad index');
   ids[i]=prev;
 }
 if(j!==0 && j!==4) continue;
 const target=3*(j===0?Number(process.argv[3]):Number(process.argv[4]));
 let result=ids,error=0;
 if(target<ids.length) [result,error]=opt.simplifyWithAttributes(
     ids,points,3,channels,6,[.074,.074,.074,.049,.049,.049],null,target,.23,
     ['Permissive','Prune','Sparse','PreserveFolds','ErrorAbsolute']);
 groups.push(result);
 process.stderr.write(result.length/3+' '+error.toFixed(5)+' ');
}
const header=Buffer.alloc(8);header.writeUInt32LE(groups[0].length,0);header.writeUInt32LE(groups[1].length,4);
process.stdout.write(Buffer.concat([header,...groups.map(v=>Buffer.from(v.buffer,v.byteOffset,v.byteLength))]));
