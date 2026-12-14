export enum Stage {
  Idle, Discovery, Confirmation, Projection, Disconnected, Failed
}
export enum Scenario {
  Normal, NoPeer, Interrupted
}
export enum ScreenPreset {
  Wide, Standard, Compact
}
export enum ScreenPage {
  Home, Media
}
export class Dimensions {
  readonly width: number
  readonly height: number
  constructor(width: number, height: number) {
    this.width = width
    this.height = height
  }
}
export class Session {
  readonly stage: Stage
  readonly scenario: Scenario
  readonly deadline: number
  readonly reason: string
  readonly log: string[]
  constructor(stage: Stage, scenario: Scenario, deadline: number, reason: string, log: string[]) {
    this.stage = stage
    this.scenario = scenario
    this.deadline = deadline
    this.reason = reason
    this.log = log
  }
}
export function idle(scenario: Scenario): Session {
  return new Session(Stage.Idle, scenario, 0, '', [])
}
function next(s: Session, stage: Stage, deadline: number, reason: string): Session {
  return new Session(stage, s.scenario, deadline, reason, s.log.concat([reason]).slice(-10))
}
export function start(s: Session, now: number): Session {
  if (s.stage !== Stage.Idle && s.stage !== Stage.Disconnected && s.stage !== Stage.Failed) return s
  return next(s, Stage.Discovery, now + (s.scenario === Scenario.NoPeer ? 3500 : 900), '开始查找虚拟车机')
}
export function advance(s: Session, now: number): Session {
  if (s.deadline === 0 || now < s.deadline) return s
  if (s.stage === Stage.Discovery) {
    if (s.scenario === Scenario.NoPeer) return next(s, Stage.Failed, 0, '查找超时：未发现虚拟车机')
    return next(s, Stage.Confirmation, now + 20000, '找到虚拟车机，等待用户确认')
  }
  if (s.stage === Stage.Confirmation) return next(s, Stage.Failed, 0, '等待确认超时')
  if (s.stage === Stage.Projection) return next(s, Stage.Failed, 0, '模拟链路中断，可选择正常场景重试')
  return s
}
export function confirm(s: Session, now: number): Session {
  if (s.stage !== Stage.Confirmation) return s
  if (now >= s.deadline) return advance(s, now)
  return next(s, Stage.Projection, s.scenario === Scenario.Interrupted ? now + 5500 : 0, '已打开本地虚拟车机画面')
}
export function disconnect(s: Session): Session {
  if (s.stage !== Stage.Discovery && s.stage !== Stage.Confirmation && s.stage !== Stage.Projection) return s
  return next(s, Stage.Disconnected, 0, '模拟会话已结束')
}
export function screenSpec(preset: ScreenPreset): Dimensions {
  if (preset === ScreenPreset.Wide) return new Dimensions(1920, 720)
  if (preset === ScreenPreset.Standard) return new Dimensions(1280, 720)
  return new Dimensions(1024, 768)
}
export function fit(box: Dimensions, content: Dimensions): Dimensions {
  if (!Number.isFinite(box.width) || !Number.isFinite(box.height) || !Number.isFinite(content.width) ||
    !Number.isFinite(content.height) || box.width <= 0 || box.height <= 0 ||
    content.width <= 0 || content.height <= 0) return new Dimensions(0, 0)
  const k = Math.min(box.width / content.width, box.height / content.height)
  return new Dimensions(content.width * k, content.height * k)
}
