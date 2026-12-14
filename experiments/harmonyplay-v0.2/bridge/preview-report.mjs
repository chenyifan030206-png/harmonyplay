import { openSync, readSync, closeSync } from 'node:fs'
import { importProbe } from './ProbeImport.ts'
import { preview } from './ReportGate.ts'
const [, , location, inputPath] = process.argv
if (!['EMULATOR', 'PHONE'].includes(location) || !inputPath || process.argv.length!==4) {
  console.error('Usage: node --experimental-transform-types preview-report.mjs PHONE|EMULATOR report.json')
  process.exitCode=2
} else {
  let fd
  try {
    fd=openSync(inputPath,'r')
    const buffer=Buffer.alloc(32769)
    let count=0
    while(count<buffer.length){
      const n=readSync(fd,buffer,count,buffer.length-count,null)
      if(!n)break
      count+=n
    }
    if(count>32768)throw Error('Too large')
    const report=importProbe(buffer.toString('utf8',0,count),location)
    console.log(preview(report).text)
  } catch {
    console.error('Cannot read a valid offline capability report for the selected environment.')
    process.exitCode=1
  } finally { if(fd!==undefined)closeSync(fd) }
}
