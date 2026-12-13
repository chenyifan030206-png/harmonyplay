# Stage 入口

src/main/ets 下按职责分层。pages 为 ArkUI，platform 封装系统接口和沙箱，connection 为 BMW 档案、连接抽象与状态码，diagnostics 管理会话和时间轴，github 管理字段投影与可靠投递，config 管理有效参数。Build.ts 在构建前由 Git 生成。
