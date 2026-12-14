'use strict'
const canvas = document.querySelector('canvas')
const ctx = canvas.getContext('2d', { alpha: false })
const pauseButton = document.getElementById('pause')
const status = document.getElementById('status')
const counter = document.getElementById('counter')
const point = document.getElementById('point')
const rows = document.getElementById('events')
const colors = ['#f4f4f4','#ffdb4d','#3ae6ee','#43d255','#ed60d3','#e4493e','#345bd8']
const recorded = new Set()
let frame = 0, last = 0, paused = false, currentPoint = null
let rateStart = null, rateFrames = 0, fps = '…'
function addEvent(type) {
  if(recorded.has(type)) return
  recorded.add(type)
  rows.textContent = [...recorded].join('\n')
}
function draw(t) {
  if (!paused && (frame===0 || t - last >= 1000/30-1)) {
    last = t
    const w = canvas.width/7
    for (let i=0;i<7;i++) {
      ctx.fillStyle=colors[i];ctx.fillRect(Math.floor(i*w),0,Math.ceil(w)+1,canvas.height)
    }
    frame++
    if (rateStart === null) rateStart = t
    else rateFrames++
    const elapsed = t-rateStart
    if (elapsed >= 500) {
      fps = (rateFrames*1000/elapsed).toFixed(1)
      rateStart=t; rateFrames=0
    }
    ctx.fillStyle = '#101828';ctx.fillRect(0,canvas.height-62,canvas.width,62)
    ctx.fillStyle = '#f7fafc';ctx.font = '22px system-ui'
    ctx.fillText('FRAME ' + frame + '   /   FPS ' + fps,18,canvas.height-22)
    if(currentPoint) {
      ctx.beginPath();ctx.arc(currentPoint.x,currentPoint.y,8,0,Math.PI*2)
      ctx.lineWidth=3;ctx.strokeStyle='#111827';ctx.stroke()
    }
    if(frame===1) addEvent('BENCH_UI_FIRST_DRAW')
    status.textContent = '会话：本地画面运行'
    counter.textContent = '帧：' + frame + ' · 当前 FPS：' + fps
    pauseButton.disabled = false
  }
  requestAnimationFrame(draw)
}
canvas.addEventListener('pointerdown', (event) => {
  if (!event.isTrusted || frame===0 || paused) return
  const rect = canvas.getBoundingClientRect()
  if (rect.width<=0 || rect.height<=0) return
  const x = Math.floor((event.clientX - rect.left)*canvas.width/rect.width)
  const y = Math.floor((event.clientY - rect.top)*canvas.height/rect.height)
  if (x<0||y<0||x>=canvas.width||y>=canvas.height) return
  currentPoint={x,y}
  point.textContent = '坐标：' + x + ', ' + y + '（仅当前页面，不导出）'
  addEvent('BENCH_APP_TOUCH')
})
pauseButton.addEventListener('click', (event) => {
  if (!event.isTrusted || frame===0) return
  paused=!paused
  if(!paused){rateStart=null;rateFrames=0;fps='…'}
  pauseButton.textContent=paused?'继续画面':'暂停画面'
  status.textContent=paused?'会话：已暂停':'会话：本地画面运行'
  addEvent('BENCH_BUTTON_TOGGLED')
})
requestAnimationFrame(draw)
