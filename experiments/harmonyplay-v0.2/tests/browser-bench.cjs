const path=require('node:path')
const {pathToFileURL}=require('node:url')
const assert=require('node:assert/strict')
const { chromium }=require('playwright')
;(async()=>{
 const b=await chromium.launch({executablePath:process.env.CHROMIUM_PATH||'/usr/bin/chromium',headless:true})
 try{
  for(const viewport of [{width:360,height:720},{width:1280,height:720}]){
   const p=await b.newPage({viewport})
   const errors=[]
   p.on('pageerror',e=>errors.push(e.message))
   await p.goto(pathToFileURL(path.resolve(__dirname,'../bench/index.html')).href)
   await p.waitForFunction(()=>document.getElementById('events').textContent.includes('BENCH_UI_FIRST_DRAW'))
   await p.locator('canvas').click({position:{x:50,y:45}})
   assert.match(await p.locator('#point').textContent(),/坐标：\d+, \d+/)
   assert.match(await p.locator('#events').textContent(),/BENCH_APP_TOUCH/)
   await p.locator('#pause').click()
   assert.match(await p.locator('#status').textContent(),/已暂停/)
   const still=await p.locator('#counter').textContent()
   await p.waitForTimeout(150)
   assert.equal(await p.locator('#counter').textContent(),still)
   await p.locator('#pause').click()
   await p.waitForFunction(s=>document.getElementById('counter').textContent!==s,still)
   assert.equal(errors.length,0)
   console.log('HOST Chromium', viewport.width, 'first draw, UI click coords, pause and resume OK')
   await p.close()
  }
 }finally{await b.close()}
})().catch(error=>{console.error(error);process.exitCode=1})
