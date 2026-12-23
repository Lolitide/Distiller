/**
 * service/system —— 系统能力子域
 *
 * 规划中的成员（见 docs/开发指南.md §9.1、§9.5）：
 *   ReminderService     提醒的统一出口
 *   NotificationService 通知授权（requestEnableNotification）
 *   PermissionService   权限申请与状态查询
 *
 * 已落地成员：
 *   MediaPickService    相册选图（系统 picker，**不需要权限**）；「添加任务 · 截图」用它
 *   TaskMediaCleanupService  清掉没人引用的截图副本（启动时扫一遍；见该文件顶部注释）
 *   TaskExpiryService   「已过期」扫描的唯一入口（启动 / 轮询 / 改到期时调；写逻辑在 store）
 *   TaskExportService   任务导出落地（系统保存面板 / 剪贴板）；FE-60
 *
 * 纪律：提醒有两条实现路径（代理提醒 / 日历）。ReminderService 对外只暴露
 * 「发布、撤销、查询」三个动作，内部走哪条路径由它自己决定——页面与 ViewModel 里
 * 不许出现 `if (用了日历)` 这类分支。
 */
export { MediaPickResult, pickSingleImage, copySharedImageToSandbox } from './MediaPickService';
export { TaskMediaCleanupService } from './TaskMediaCleanupService';
export { TaskExpiryService } from './TaskExpiryService';
export { TaskExportResult, TaskExportService } from './TaskExportService';
