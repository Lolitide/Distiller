/*
 * 任务列表页的「数据 ＋ 编辑态」store。
 *
 * 为什么要单独一个 store（而不是把状态挂在页面上）：
 * 编辑态要**同时**被三处读到 —— 导航栏右上角（编辑↔取消/全选）、底部悬浮栏（添加↔删除）、
 * 以及列表里的每张卡片（圆圈↔方框勾选框）。数据（分组）又必须留在列表这一侧。
 * 所以按 V2 的官方姿势做成 **`@ObservedV2` 对象 + `@Trace` 字段**，由 `A_Main` `new` 一个实例
 * （⚠️ 官方 FAQ：`@ObservedV2` 的类**必须 `new` 出来**才可观测，对象字面量不行）按引用传给
 * `MainTabBar` / `A_TaskList` / `TaskCard`。谁改了里面的 `@Trace` 字段，读到它的组件都会刷新。
 *
 * 字段与动作的边界：
 *   · `groups`  —— 分组数据（分组规则在 `TaskListViewModel.groupByDay`），删除会改它
 *   · `editing` —— 是否处于编辑（多选）模式
 *   · `selectedIds` —— 已勾选的任务 id（用**整体换新数组**的方式改，观测最稳）
 * 只做内存里的增删；真落库要走 `repository/`（见 `deleteSelected` 的 TODO）。
 */
import { Task, TaskAlarm, TaskPriority, TaskStatus, TaskStep } from '../model';
import { TaskDayGroup, TaskListViewModel } from './TaskListViewModel';
import { SettingsRepository } from '../repository/SettingsRepository';
import { TaskRepository } from '../repository/TaskRepository';
import { ReminderCoordinator } from '../service/system/ReminderCoordinator';
import { ManualParseResult, ManualParseService } from '../service/cloud/ManualParseService';
import { candidateToTask } from '../service/backend/TaskMapper';
import { common } from '@kit.AbilityKit';

/** 固定筛选项的键（与文案分开：以后"设置里让用户选固定哪几个"就是让用户勾这几个 key） */
export const FILTER_ALL: string = 'all';
export const FILTER_DONE: string = 'done';
export const FILTER_TODO: string = 'todo';
export const FILTER_URGENT: string = 'urgent';
/** 标签项的键前缀（键 = 前缀 + 标签原文） */
export const FILTER_TAG_PREFIX: string = 'tag:';

/** 一个筛选项（Chip）：`key` 给逻辑用、`label` 给显示用（标签项是用户数据，label 是纯字符串） */
export class TaskFilterChip {
  key: string = '';
  label: ResourceStr = '';

  constructor(key: string, label: ResourceStr) {
    this.key = key;
    this.label = label;
  }
}

/** 某个标签被点选的次数（`chips` 排序用；`clicks` 用数组整体替换的方式更新，保证可观测） */
export class TagUsage {
  tag: string = '';
  clicks: number = 0;
}

/** 一分钟的毫秒数：把「提前 N 分钟」换算成时间戳偏移 */
const MINUTE_MS: number = 60 * 1000;

/**
 * 固定项：**顺序即优先级，永远排在标签项前面**（需求方 2026-10-16）。
 * 「全部」是官方 ChipGroup 的必需品 —— 它的 `selectedIndexes` 默认 `[0]` 且单选模式下**总会有一个被选中**，
 * 没有「全部」就没法回到不过滤的状态。
 * TODO(需求方): 以后把「固定哪几个」开放到设置里 —— 就是让用户从这个数组里勾选子集。
 */
const FIXED_CHIPS: TaskFilterChip[] = [
  new TaskFilterChip(FILTER_ALL, $r('app.string.filter_all')),
  new TaskFilterChip(FILTER_DONE, $r('app.string.filter_done')),
  new TaskFilterChip(FILTER_TODO, $r('app.string.filter_todo')),
  new TaskFilterChip(FILTER_URGENT, $r('app.string.filter_urgent'))
];

@ObservedV2
export class TaskListStore {
  /** 全局唯一实例：列表页、同步服务、设置页都读同一份内存态 */
  private static shared: TaskListStore | undefined = undefined;

  static instance(): TaskListStore {
    if (TaskListStore.shared === undefined) {
      TaskListStore.shared = new TaskListStore();
    }
    return TaskListStore.shared;
  }

  /** 落盘/读取用的上下文（`init` 里缓存） */
  private dataContext: common.Context | undefined = undefined;

  /** 按天分好组的任务（真实数据；首次启动为空，由 `SyncService` 拉取候选填充） */
  @Trace groups: TaskDayGroup[] = TaskListViewModel.groupByDay([], new Date());
  /** 待确认消息：不进时间线，但和任务一起落盘 */
  @Trace pendingList: Task[] = [];
  /** 回收站：忽略的消息 + 删除的待办（保留原 status，只标记 trashKind） */
  @Trace trashList: Task[] = [];
  /** 是否处于编辑（多选）模式 */
  @Trace editing: boolean = false;
  /** 已勾选的任务 id */
  @Trace selectedIds: number[] = [];
  /** 当前生效的筛选键（默认「全部」） */
  @Trace activeFilter: string = FILTER_ALL;
  /** 标签项的点选次数（用于「按点击次数自动排序」） */
  @Trace tagUsages: TagUsage[] = [];

  /*
   * ── 分组展开状态的持久化（2026-10-20，需求方：「记住上次的展开状态」）──
   *
   * 为什么不是简单的 `@Trace expanded`：
   * `groupByDay` 每次重算都会造新组对象，默认只有「今天」那组展开（`findOrCreate` 里定的）。
   * `refreshGroups` 会**复用**旧对象，所以同一次运行内展开状态天然保留；
   * 但**杀进程重启**后组是全新的 → 状态丢失。于是把「用户手动设过的状态」记在下面这张表里，
   * 落盘交给 `SettingsRepository`（首选项），建组/合并时再套回去。
   *
   * 条目形如 `<组键>:1|0`，组键见 `TaskDayGroup.persistKey`（不用下标，见那里的说明）。
   * 这张表**不需要被 UI 观测**（只有建组/切换时才读），所以不加 `@Trace`。
   */
  private expandedOverrides: Map<string, boolean> = new Map();
  /** 写首选项要的 Context：`syncGroupExpand` 时缓存一份，供 `setGroupExpanded` 落盘 */
  private prefsContext: common.Context | undefined = undefined;
  /** 条目分隔符：`<组键>:1|0` 里的冒号（组键是纯数字或 `undated`，不含冒号） */
  private static readonly EXPAND_ENTRY_SEP: string = ':';
  /** 只保留最近这么多天的展开记录（更早的日期组已经不会再出现，留着只是占地方） */
  private static readonly EXPAND_KEEP_DAYS: number = 30;

  /** 勾选条数 */
  get selectedCount(): number {
    return this.selectedIds.length;
  }

  /** 有勾选才允许删除（底部删除按钮的灰/亮看它） */
  get canDelete(): boolean {
    return this.selectedIds.length > 0;
  }

  /** 当前列表里全部任务的数量（「全选」是否已经全勾上，看它） */
  get totalCount(): number {
    let total: number = 0;
    this.groups.forEach((group: TaskDayGroup) => {
      total += group.tasks.length;
    });
    return total;
  }

  /** 把分组摊平成一份任务列表（搜索页要从这里按关键词过滤） */
  allTasks(): Task[] {
    const tasks: Task[] = [];
    this.groups.forEach((group: TaskDayGroup) => {
      group.tasks.forEach((task: Task) => tasks.push(task));
    });
    this.pendingList.forEach((task: Task) => tasks.push(task));
    return tasks;
  }

  /** 待确认消息（按收集时间从新到早） */
  pendingTasks(): Task[] {
    const list: Task[] = this.pendingList.slice();
    list.sort((a: Task, b: Task) => b.createdAt - a.createdAt);
    return list;
  }

  /**
   * 未读待确认条数（组头右侧「红点 + 数字」）。
   *
   * 2026-11-05 需求方：「若一个消息还在解析，则暂时不算一条新消息……解析完了才 +1」——
   * 占位卡（`parsing === true`）先不计数；`runBackgroundAiParse` 结束时会把 `parsing` 置 false
   * 并 `refreshGroups()`（重排 `pendingList` 引用），界面此时才 +1。
   * 解析失败也置 false，于是失败卡同样计入——它确实需要用户点开处理。
   */
  pendingUnseenCount(): number {
    let n: number = 0;
    this.pendingList.forEach((task: Task) => {
      if (task.parsing !== true && task.pendingSeen !== true) {
        n++;
      }
    });
    return n;
  }

  /** 回收站某个分类（ignored / deleted），按删除前后时间从新到旧 */
  trashTasks(kind: string): Task[] {
    const list: Task[] = this.trashList.filter((task: Task) => task.trashKind === kind);
    list.sort((a: Task, b: Task) => b.createdAt - a.createdAt);
    return list;
  }

  /** 回收站总条数（设置页右侧文案） */
  get trashCount(): number {
    return this.trashList.length;
  }

  markPendingSeen(task: Task): void {
    if (task.pendingSeen !== true) {
      task.pendingSeen = true;
      this.persist();
    }
  }

  confirmPending(task: Task): void {
    task.status = TaskStatus.CONFIRMED;
    task.pendingSeen = true;
    task.userEdited = true;
    this.rebuildGroups(this.allTasks(), task.id);
    this.persist();
    this.reconcileReminders();
  }

  ignorePending(task: Task): void {
    const all: Task[] = this.allTasks();
    const kept: Task[] = all.filter((item: Task) => item.id !== task.id);
    task.trashKind = 'ignored';
    task.pendingSeen = true;
    this.trashList = [task].concat(this.trashList);
    this.rebuildGroups(kept);
    this.persist();
  }

  /**
   * 冷启动：从本机仓储读任务并分组（**不联网**；联网由 `SyncService.start()` 负责）。
   * 读不到就是空列表 —— 不再用 MOCK 数据，避免「演示数据混进真实候选」。
   */
  init(context: common.Context): void {
    this.dataContext = context;
    const loaded: Task[] = TaskRepository.load(context);
    const active: Task[] = [];
    const trash: Task[] = [];
    loaded.forEach((task: Task) => {
      if (task.trashKind === 'ignored' || task.trashKind === 'deleted') {
        trash.push(task);
      } else if (task.status === TaskStatus.DELETED) {
        // 旧版软删只改了 status；迁移到回收站，避免老数据凭空消失。
        task.trashKind = 'deleted';
        trash.push(task);
      } else {
        active.push(task);
      }
    });
    this.trashList = trash;
    // 上次进程在解析途中被杀：占位卡不能永远停在「正在解析中...」，改成失败态让用户重来
    active.forEach((task: Task) => {
      if (task.parsing === true) {
        task.parsing = false;
        // 2026-11-05：中断与失败走同一套 UI —— 标题「解析失败」+ 右侧「重新解析」
        task.parseFailed = true;
        task.name = '解析失败';
        task.note = '上次解析被中断，请重新解析';
      }
    });
    this.rebuildGroups(active);
    this.expireOverdue();
    // 启动即回写一次：把旧 `__ob_` 键文件/迁移数据规整成普通 JSON。
    // 但读出来是空列表时不要回写：文件可能只是暂时解析失败，直接写空会把唯一副本抹掉。
    if (active.length > 0 || trash.length > 0) {
      this.persist();
    }
  }

  /**
   * 把「提醒/日历意图」对账到系统句柄。
   * 失败不影响任务本身：提醒发布失败会把 `alarm` 回滚，并把文案留在 `ReminderCoordinator.lastError`。
   */
  async reconcileReminders(): Promise<void> {
    const ctx: common.Context | undefined = this.dataContext;
    if (ctx === undefined) {
      return;
    }
    const active: Task[] = this.allTasks().filter((task: Task) => task.status !== TaskStatus.PENDING_CONFIRM);
    await ReminderCoordinator.reconcile(active, ctx, () => {
      this.persist();
    });
    this.reminderError = ReminderCoordinator.lastError;
    const code: number = ReminderCoordinator.lastErrorCode;
    if (this.reminderError.length > 0) {
      const key: string = code.toString() + '|' + this.reminderError;
      if (key !== this.lastReminderFailureKey) {
        this.lastReminderFailureKey = key;
        if (this.reminderFailureListener !== undefined) {
          this.reminderFailureListener(this.reminderError, code);
        }
      }
    } else {
      this.lastReminderFailureKey = '';
    }
  }

  /**
   * 启动清理「幽灵提醒」：重装/清数据后系统里可能残留本应用的提醒（占满 30 条额度），
   * 任务表里却没有对应句柄。先全部撤销，再按当前任务表重新发布。
   */
  async resetStaleReminders(): Promise<void> {
    const ctx: common.Context | undefined = this.dataContext;
    if (ctx === undefined) {
      return;
    }
    const cleared: boolean = await ReminderCoordinator.cancelAll();
    if (cleared) {
      const tasks: Task[] = this.allTasks();
      for (let i = 0; i < tasks.length; i++) {
        tasks[i].reminderId = undefined;
        tasks[i].reminderAt = undefined;
      }
      this.persist();
    }
    await this.reconcileReminders();
  }

  /** 详情页等「直接改字段」的入口在离开/提交时调它，避免重启丢编辑。 */
  saveNow(): void {
    // 改期后要能「复活」：到未来 → EXPIRED 退回 CONFIRMED；同时重排 + 重新对账提醒
    this.expireOverdue();
    this.rebuildGroups(this.allTasks());
    this.persist();
    this.reconcileReminders();
  }

  /**
   * 状态机：把已过截止时间且未完成的任务标成 `EXPIRED`；期限被挪回将来的再退回 `CONFIRMED`。
   *
   * ⚠️ 合并说明（2026-10-25，`feature/mvp-completion` 并入 `FE/ui`）：这个方法原来在两支分支上
   * **各写了一份**（本支叫 `syncExpiredStatus`、MVP 支叫 `expireOverdue`，判定几乎相同）。
   * 现在**只保留一份实现**（`syncExpiredStatus`），这里退化成转发 —— MVP 支的调用点
   * （`init` / `saveNow` / A_Main 的分钟级定时器）不用改，行为与判定口径也只此一处。
   *
   * @returns 改了多少条
   */
  expireOverdue(): number {
    return this.syncExpiredStatus();
  }

  /**
   * 状态机：开始执行（待确认 / 已确认 → 进行中）。
   *
   * 同样收口到 `setStatus`（状态流转的唯一写入口）：`setStatus` 负责落盘、`finishedAt`、
   * 以及"完成前状态"记忆与响铃对账，这里只表达"开始执行"这一条业务语义。
   */
  startTask(task: Task): void {
    if (task.status === TaskStatus.CONFIRMED || task.status === TaskStatus.PENDING_CONFIRM) {
      this.setStatus(task, TaskStatus.IN_PROGRESS);
    }
  }

  /** 落盘：所有改内存态的动作末尾调它。失败只影响下次启动，不影响本次交互。 */
  private persist(): void {
    const ctx: common.Context | undefined = this.dataContext;
    if (ctx === undefined) {
      return;
    }
    TaskRepository.save(ctx, this.allTasks().concat(this.trashList));
  }

  /**
   * 按 `clientTaskId`（= 后端 `candidate_id`）把候选 upsert 进列表。
   *
   * 幂等：同一个候选重复拉取只更新内容；**用户自己的状态不动**
   * （`status` / `alarm` / `remindAt` / `finishedAt` / `reminderId`）——
   * 否则每次轮询都会把「已完成」刷回「未完成」。
   *
   * @returns 本机原来没有的条数
   */
  upsertAll(incoming: Task[]): number {
    const all: Task[] = this.allTasks();
    const byClient: Map<string, Task> = new Map<string, Task>();
    all.forEach((task: Task) => {
      const key: string | undefined = task.clientTaskId;
      if (key !== undefined && key.length > 0) {
        byClient.set(key, task);
      }
    });

    let added: number = 0;
    let maxId: number = this.maxIdOf(all);
    for (let i = 0; i < incoming.length; i++) {
      const next: Task = incoming[i];
      // 没有名称也没有备注的候选不入库，避免本机出现「空壳日程」
      const nm: string = next.name !== undefined ? next.name.trim() : '';
      const nt: string = next.note !== undefined ? next.note.trim() : '';
      if (nm.length === 0 && nt.length === 0) {
        continue;
      }
      const key: string | undefined = next.clientTaskId;
      const existed: Task | undefined = (key !== undefined && key.length > 0)
        ? byClient.get(key) : undefined;
      if (existed !== undefined) {
        TaskListStore.mergeIncoming(existed, next);
        continue;
      }
      maxId++;
      next.id = maxId;
      all.push(next);
      if (key !== undefined && key.length > 0) {
        byClient.set(key, next);
      }
      added++;
    }

    if (added > 0 || incoming.length > 0) {
      this.rebuildGroups(all);
      this.persist();
    }
    return added;
  }

  /** 把后端的新内容并进已存在的任务，但保留用户态字段 */
  private static mergeIncoming(target: Task, src: Task): void {
    // 用户改过内容的任务不再被 5 秒轮询整块覆盖（FE-79）；只同步服务端派生字段
    if (target.userEdited === true) {
      target.certainty = src.certainty;
      target.missingFields = src.missingFields;
      target.originDetail = src.originDetail;
      target.rawJson = src.rawJson;
      if (src.rawText !== undefined && src.rawText.length > 0) {
        target.rawText = src.rawText;
      }
      return;
    }
    target.name = src.name;
    target.note = src.note;
    target.dueAt = src.dueAt;
    target.dueText = src.dueText;
    target.place = src.place;
    target.who = src.who;
    target.priority = src.priority;
    target.level = src.level;
    target.category = src.category;
    // 2026-11-04：占位卡原本没有 source（详情页会显示「未知来源」），这里一并同步
    target.source = src.source;
    target.tags = src.tags;
    target.steps = src.steps;
    target.repeat = src.repeat;
    target.repeatText = src.repeatText;
    target.certainty = src.certainty;
    target.missingFields = src.missingFields;
    target.originDetail = src.originDetail;
    target.rawJson = src.rawJson;
    if (src.rawText !== undefined && src.rawText.length > 0) {
      target.rawText = src.rawText;
    }
  }

  private maxIdOf(list: Task[]): number {
    let maxId: number = 0;
    for (let i = 0; i < list.length; i++) {
      if (list[i].id > maxId) {
        maxId = list[i].id;
      }
    }
    return maxId;
  }

  /**
   * 读回「各分组展开状态」并套到现有分组上（`A_Main` 一进页面就调一次）。
   *
   * 读失败/没存过 → `expandedOverrides` 还是空的 → 各组保持 `groupByDay` 给的默认
   * （只有「今天」那组展开），行为与改造前完全一致，不会因为首选项坏了就全展开或全收起。
   */
  async syncGroupExpand(context: common.Context): Promise<void> {
    this.prefsContext = context;
    const entries: string[] = await SettingsRepository.getGroupExpanded(context);
    entries.forEach((entry: string) => {
      const sep: number = entry.indexOf(TaskListStore.EXPAND_ENTRY_SEP);
      if (sep <= 0) {
        return;
      }
      this.expandedOverrides.set(entry.substring(0, sep), entry.substring(sep + 1) === '1');
    });
    this.groups.forEach((group: TaskDayGroup) => this.applyExpandOverride(group));
  }

  /**
   * 展开/收起某一组：改状态 + 记住。
   *
   * 页面（`A_TaskList` 的组头）只调这一个入口 —— 直接写 `group.expanded = ...` 的话
   * 界面会变、但**下次启动就忘了**（需求方 2026-10-20 要的正是"记住"）。
   * 落盘是异步的，失败只影响"下次启动能不能记住"，不影响本次交互，所以不 await、不抛。
   */
  setGroupExpanded(group: TaskDayGroup, expanded: boolean): void {
    group.expanded = expanded;
    this.expandedOverrides.set(group.persistKey, expanded);
    const context: common.Context | undefined = this.prefsContext;
    if (context === undefined) {
      // 还没读过首选项（正常流程不会走到：`A_Main` 进页面就 sync）→ 本次运行有效、重启丢失
      return;
    }
    const entries: string[] = [];
    const oldestKept: number = Date.now() - TaskListStore.EXPAND_KEEP_DAYS * 24 * 60 * 60 * 1000;
    this.expandedOverrides.forEach((value: boolean, key: string) => {
      // 纯数字键＝某一天 0 点的时间戳：太早的日期组已经不会再出现在列表里，丢掉免得无限涨。
      // `undated` 这种非数字键 `Number()` 会给 NaN，走 `!isNaN` 分支一律保留。
      const dayStart: number = Number(key);
      if (!Number.isNaN(dayStart) && dayStart < oldestKept) {
        return;
      }
      entries.push(`${key}${TaskListStore.EXPAND_ENTRY_SEP}${value ? '1' : '0'}`);
    });
    SettingsRepository.setGroupExpanded(context, entries);
  }

  /** 把记住的展开状态套到这个组上；没记过就保持它自己的默认值（`groupByDay` 定的） */
  private applyExpandOverride(group: TaskDayGroup): void {
    const remembered: boolean | undefined = this.expandedOverrides.get(group.persistKey);
    if (remembered !== undefined) {
      group.expanded = remembered;
    }
  }

  /**
   * 重新分组 —— 任务的**日期类字段**变了（典型：详情页清掉到期时间）必须调它，
   * 否则 `groups` 还是创建时算好的那份，任务会赖在原来那天、不会掉进「未安排日期」。
   *
   * 🔴 为什么必须「**就地更新**」而不能整体换一批新对象（需求方 2026-10-16 报的
   * 「清掉到期时间后任务直接消失、没归入未安排日期」的真因）：
   *
   * 列表是用 `ForEach(this.store.groups, ..., (group) => `${group.sortValue}-${group.hasDate}`)`
   * 渲染的，而官方《ForEach：循环渲染》写明：「系统会为每个数组元素生成一个唯一且持久的键值……
   * **当键值变化时**，ArkUI 框架会视为该数组元素已被替换或修改，并会基于新的键值创建一个新的组件」
   * —— 反过来说，**键值不变的项不会重建**，它的内容还是按**旧的那个组对象**读出来的。
   * （FAQ `faqs-arkui-41` 也是同一句：「ForEach 会捕捉到 key 的变化，从而通过重建组件节点来刷新」。）
   *
   * 于是上一版「整批 new 一遍再赋给 groups」的写法会同时出两个错：
   *  ① 任务原来那天**空了** → 那一组从数组里消失 → 键值没了 → 旧节点被销毁；
   *  ② 「未安排日期」这一组的键值（`0-false`）**没变** → 节点被复用，而它闭包里抓的还是**旧组对象**
   *     （旧的 `tasks`、旧的 `expanded`）→ 新任务读不到。
   * 两头一夹，任务在界面上就哪儿都不在了。
   *
   * 修法：**同一个「那一天」沿用同一个组对象**，只改它的 `@Trace` 字段（`tasks` / `expanded`），
   * 让已经建好的节点按 V2 的常规路径刷新；只有**真的新增的那一天**才用新对象（新键 → 新节点）。
   * 附带好处：各组的展开/收起状态天然保留，不用再像上一版那样建 map 搬来搬去。
   */
  refreshGroups(expandTaskId?: number): void {
    this.rebuildGroups(this.allTasks(), expandTaskId);
  }

  /** `refreshGroups` / `addTask` / `upsertAll` 共用的「分组 + 就地复用同一天对象」 */
  private rebuildGroups(all: Task[], expandTaskId?: number): void {
    const pending: Task[] = [];
    const rest: Task[] = [];
    all.forEach((task: Task) => {
      if (task.status === TaskStatus.PENDING_CONFIRM) {
        pending.push(task);
      } else {
        rest.push(task);
      }
    });
    this.pendingList = pending;
    const rebuilt: TaskDayGroup[] = TaskListViewModel.groupByDay(rest, new Date());
    const merged: TaskDayGroup[] = [];
    rebuilt.forEach((fresh: TaskDayGroup) => {
      const kept: TaskDayGroup | undefined = this.findGroup(fresh.sortValue, fresh.hasDate);
      if (kept === undefined) {
        // 全新的一天：键值变了，ForEach 会新建节点，直接用新算出来的这份
        this.expandIfContains(fresh, expandTaskId);
        // 新组也要套用「记住的展开状态」（比如用户把某天收起了，那天后来又加进任务）
        this.applyExpandOverride(fresh);
        merged.push(fresh);
        return;
      }
      // 同一天：**复用旧对象**（对象身份不能变，见上面的注释），只换可观测的字段
      kept.tasks = fresh.tasks;
      this.expandIfContains(kept, expandTaskId);
      merged.push(kept);
    });
    this.groups = merged;
  }

  /**
   * 下一条任务的自增主键（取现有最大值 + 1；一条都没有就从 1 开始）。
   * `Task.id` 是**本机自增主键**，提醒的 `notificationId` 会由它确定性映射，所以必须唯一。
   */
  nextTaskId(): number {
    let maxId: number = 0;
    this.allTasks().forEach((task: Task) => {
      if (task.id > maxId) {
        maxId = task.id;
      }
    });
    // MOCK_TASKS 的 id 也在里面，所以这里不会撞号
    return maxId + 1;
  }

  /**
   * 新增一条任务（需求方 2026-10-17：「点击后创建一个任务」）。
   *
   * ⚠️ 为什么不能「先塞进 groups 里某一组再 refreshGroups」：`refreshGroups` 是从 `allTasks()`
   * （＝现有 `groups` 摊平）重新分组的，一条都还没有时**没有任何组可以落脚**，新任务就进不去。
   * 所以这里把新任务**并进这次重新分组的输入**里，再按同一套合并规则落盘；
   * 落进去之后它自然就在 `allTasks()` 里了，后续的 `refreshGroups()` 都带着它。
   */
  addTask(task: Task): void {
    const all: Task[] = this.allTasks();
    all.push(task);
    this.rebuildGroups(all, task.id);
    this.persist();
    this.reconcileReminders();
    // 新任务的标签可能带出新的筛选芯片：这里不用做别的，`chips` 是 `@Computed` 派生的
  }

  /** 后台解析占位卡的标题（列表里第一眼看到的就是它） */
  private static readonly PARSING_TITLE: string = '正在解析中...';

  /** 比 HTTP 读超时多留 10s 的兜底计时器：即便请求 Promise 异常悬挂，结果也会落成可重试的失败卡 */
  private static readonly PARSE_WATCHDOG_MS: number = 160000;

  /** 解析失败卡的标题（2026-11-05 需求方指定的文案：「解析失败」） */
  private static readonly PARSE_FAILED_TITLE: string = '解析失败';

  /**
   * 手动「AI 总结」：**先把半模态收掉**，再在「待确认消息」里放一张占位卡，
   * 解析在后台继续（store 是页面级单例，不随半模态销毁）。
   *
   * 为什么这样做（2026-11-04 需求方）：`/parse` 要跑 25s 量级的大模型，
   * 让用户对着半模态干等既没反馈、也容易以为卡死；把进度变成列表里的一张卡，
   * 用户可以先去干别的，解析完这张卡自己变成正常的待确认项。
   *
   * @param rawText  文本来源的原文（截图来源可为空，此时靠 OCR 后回填）
   * @param imageUri 截图来源的本地 URI；空串表示文本解析
   */
  startBackgroundAiParse(rawText: string, imageUri: string): void {
    const text: string = rawText.trim();
    const placeholder: Task = new Task();
    placeholder.id = this.nextTaskId();
    placeholder.status = TaskStatus.PENDING_CONFIRM;
    placeholder.name = TaskListStore.PARSING_TITLE;
    placeholder.rawText = text;
    placeholder.createdAt = Date.now();
    placeholder.pendingSeen = false;
    placeholder.pendingSource = imageUri.length > 0 ? 'image' : 'manual';
    placeholder.parsing = true;
    if (imageUri.length > 0) {
      // 失败后要能原样再解析一次，所以把本地 URI 一起留着（只在本机，不上传）
      placeholder.parseImageUri = imageUri;
    }
    this.addTask(placeholder);
    this.runBackgroundAiParse(placeholder, text, imageUri);
  }

  /**
   * 失败卡右侧的「重新解析」（2026-11-05 需求方）：
   * 卡片原地回到「正在解析中...」占位态再跑一遍；来源是图片时复用保存下来的本地 URI。
   */
  retryParse(task: Task): void {
    const text: string = task.rawText !== undefined ? task.rawText : '';
    const imageUri: string = task.parseImageUri !== undefined ? task.parseImageUri : '';
    task.parsing = true;
    task.parseFailed = false;
    task.name = TaskListStore.PARSING_TITLE;
    task.note = '';
    this.refreshGroups();
    this.persist();
    this.runBackgroundAiParse(task, text, imageUri);
  }

  /** 占位卡的后续：成功 → 原地换成解析结果；失败 → 改成可点开重试的失败态 */
  private async runBackgroundAiParse(target: Task, text: string, imageUri: string): Promise<void> {
    let result: ManualParseResult;
    let watchdogTimer: number = -1;
    try {
      const work: Promise<ManualParseResult> = imageUri.length > 0
        ? ManualParseService.parseImage(imageUri)
        : ManualParseService.parseText(text);
      const watchdog: Promise<ManualParseResult> = new Promise<ManualParseResult>(
        (resolve: (value: ManualParseResult) => void) => {
          watchdogTimer = setTimeout(() => {
            resolve({ ok: false, message: 'AI 总结超时，请重试', text: '', code: 'timeout' });
          }, TaskListStore.PARSE_WATCHDOG_MS);
        });
      result = await Promise.race<ManualParseResult>([work, watchdog]);
    } catch (error) {
      result = { ok: false, message: '解析时出错了，请重试', text: '' };
    } finally {
      if (watchdogTimer >= 0) {
        clearTimeout(watchdogTimer);
        watchdogTimer = -1;
      }
    }
    // 用户可能在解析途中把这张占位卡删了/挪进回收站：找不到就不再回填
    if (!this.containsTask(target.id)) {
      return;
    }
    try {
      if (!result.ok || result.candidate === undefined) {
        // 2026-11-05 需求方：标题固定「解析失败」，原文留在第二行，右侧给「重新解析」
        target.parsing = false;
        target.parseFailed = true;
        target.name = TaskListStore.PARSE_FAILED_TITLE;
        target.note = result.message.length > 0 ? result.message : '没能识别出任务内容';
        this.refreshGroups();
        this.persist();
        return;
      }
      const raw: string = text.length > 0 ? text : result.text;
      const mapped: Task = candidateToTask(result.candidate, target.id, raw, true);
      TaskListStore.mergeIncoming(target, mapped);
      target.parsing = false;
      target.parseFailed = false;
      target.pendingSeen = false;
      if (result.link !== undefined && result.link.length > 0) {
        target.linkUrl = result.link;
      }
      this.refreshGroups();
      this.persist();
    } catch (error) {
      // 保底：结果映射异常也不能让占位卡永远停在「正在解析中...」
      target.parsing = false;
      target.parseFailed = true;
      target.name = TaskListStore.PARSE_FAILED_TITLE;
      target.note = '解析结果处理失败，请重新解析';
      this.refreshGroups();
      this.persist();
    }
  }

  /** 这条任务是否还在活跃列表或回收站里 */
  private containsTask(id: number): boolean {
    return this.allTasks().some((task: Task) => task.id === id)
      || this.trashList.some((task: Task) => task.id === id);
  }

  /** 找「那一天」现在已经存在的组对象（判据与 `groupByDay` 的分组口径一致：日期键 + 有无日期） */
  private findGroup(sortValue: number, hasDate: boolean): TaskDayGroup | undefined {
    const current: TaskDayGroup[] = this.groups;
    for (let i = 0; i < current.length; i++) {
      if (current[i].hasDate === hasDate && current[i].sortValue === sortValue) {
        return current[i];
      }
    }
    return undefined;
  }

  /**
   * 指定的任务落进这一组时把这一组**展开** —— 否则它一换组就躲进收起的组里，
   * 看起来像任务被删掉了（需求方 2026-10-16：「清掉后发现这条任务直接没了」）。
   */
  private expandIfContains(group: TaskDayGroup, taskId?: number): void {
    if (taskId === undefined) {
      return;
    }
    const contains: boolean = group.tasks.some((task: Task) => task.id === taskId);
    if (contains) {
      group.expanded = true;
    }
  }

  /**
   * 删除**单条**任务（详情页右上角的删除按钮）。
   *
   * 与列表的多选删除不同，这里走**契约里的软删**：把 `status` 置成 `DELETED`。
   * `groupByDay` 本来就会过滤 `TaskStatus.DELETED`（§9.3「已删除任务不进时间线」），
   * 所以只要 `refreshGroups` 一次，列表里就立刻看不到它 —— 不需要动数组元素。
   *
   * 顺手把提醒收掉：`alarm` 置 OFF、`reminderId` 清空（已发布的本地提醒句柄跟着作废；
   * 真接 `ReminderService` 后这里要先撤销提醒再软删）。
   */
  deleteTask(taskId: number): boolean {
    const all: Task[] = this.allTasks();
    const found: Task | undefined = this.findTask(taskId);
    if (found === undefined) {
      return false;
    }
    found.trashKind = 'deleted';
    found.alarm = TaskAlarm.OFF;
    // 单条删除也必须撤销系统句柄：对账器只看得到活跃任务，删掉后它就「看不见」这条了
    const ctx: common.Context | undefined = this.dataContext;
    if (ctx !== undefined) {
      ReminderCoordinator.cancelNow(found, ctx);
    }
    this.trashList = [found].concat(this.trashList.filter((task: Task) => task.id !== taskId));
    const kept: Task[] = all.filter((task: Task) => task.id !== taskId);
    this.rebuildGroups(kept);
    this.persist();
    this.reconcileReminders();
    return true;
  }

  /** 按 id 在现有分组里找任务 */
  private findTask(taskId: number): Task | undefined {
    const all: Task[] = this.allTasks();
    for (let i = 0; i < all.length; i++) {
      if (all[i].id === taskId) {
        return all[i];
      }
    }
    return undefined;
  }

  /** 当前筛选下还剩多少任务（空状态、组头副标题都看它） */
  get visibleCount(): number {
    let total: number = 0;
    this.groups.forEach((group: TaskDayGroup) => {
      total += this.visibleTasks(group).length;
    });
    return total;
  }

  /**
   * 当前**有效**的筛选键。
   *
   * 🔴 为什么不能直接用 `activeFilter`（需求方 2026-10-16 报的 bug）：
   * 标签芯片是**跟着任务一起长出来的** —— 某个标签的任务被全删光之后，那个芯片就从 `chips` 里消失了，
   * 界面于是回到「全部」（`selectedIndexes` 找不到就退第 0 个），但 `activeFilter` 还指着那个**已经不存在的标签**，
   * 列表继续按老条件筛 → 出现「芯片显示全部、列表却说『没有符合条件的任务』」的自相矛盾。
   * 所以读筛选条件的地方一律走这个 getter：**芯片没了就等于没在筛**。
   */
  get effectiveFilter(): string {
    const key: string = this.activeFilter;
    if (key === FILTER_ALL) {
      return FILTER_ALL;
    }
    const list: TaskFilterChip[] = this.chips;
    for (let i = 0; i < list.length; i++) {
      if (list[i].key === key) {
        return key;
      }
    }
    return FILTER_ALL;
  }

  /** 现在是不是「有筛选条件但一条都没匹配上」（此时空状态的文案要换一句） */
  get filteredEmpty(): boolean {
    return this.effectiveFilter !== FILTER_ALL && this.visibleCount === 0;
  }

  /** 当前任务里出现过的标签（去重，不限顺序 —— 顺序由 `chips` 排） */
  get allTags(): string[] {
    const tags: string[] = [];
    this.groups.forEach((group: TaskDayGroup) => {
      group.tasks.forEach((task: Task) => {
        const own: string[] | undefined = task.tags;
        if (own === undefined) {
          return;
        }
        own.forEach((tag: string) => {
          if (tags.indexOf(tag) < 0) {
            tags.push(tag);
          }
        });
      });
    });
    return tags;
  }

  /**
   * 页面顶部那一排 Chip：**固定项在前（顺序固定）**，之后是标签项。
   * 标签项按「**点选次数降序 → 字典序**」排（需求方 2026-10-16：「可以根据用户的点击次数自动排序
   * 但是固定项的优先级最高 最开始用固定项+字典序吧」）—— 一开始次数都是 0，所以现在就是字典序。
   */
  get chips(): TaskFilterChip[] {
    const list: TaskFilterChip[] = [];
    FIXED_CHIPS.forEach((chip: TaskFilterChip) => {
      list.push(chip);
    });
    const tags: string[] = this.allTags;
    tags.sort((a: string, b: string) => {
      const clicksA: number = this.tagClicks(a);
      const clicksB: number = this.tagClicks(b);
      if (clicksA !== clicksB) {
        return clicksB - clicksA;
      }
      // 字典序（按码点比较，稳定可预期）
      if (a < b) {
        return -1;
      }
      return a > b ? 1 : 0;
    });
    tags.forEach((tag: string) => {
      list.push(new TaskFilterChip(`${FILTER_TAG_PREFIX}${tag}`, tag));
    });
    return list;
  }

  /** 某个标签被点选过几次 */
  tagClicks(tag: string): number {
    for (let i = 0; i < this.tagUsages.length; i++) {
      if (this.tagUsages[i].tag === tag) {
        return this.tagUsages[i].clicks;
      }
    }
    return 0;
  }

  /*
   * ── 标签（`Task.tags`）的**写入口**（2026-10-27 收口）──
   *
   * 为什么收口：标签现在有**两处**要改 ——
   *   ① 详情页标签卡里的内联输入（只影响本任务：加 / 删 / 改名）；
   *   ② 详情页「添加标签」时浮在输入法上方的**已有标签选择条**（本任务加删 + **全局删除**一个标签）。
   * 两处各自 `task.tags = next` 的话，「去空白 / 去重 / 换新数组（`@Trace` 只有换引用才通知界面）」
   * 这套口径迟早各写一份、然后漂移。所以加 / 删一律走下面三个方法。
   *
   * 落盘纪律：① 属于单任务编辑，跟详情页其它字段一样等离开页面时 `saveNow()` 统一落盘；
   * ② 的全局删除跨多条任务、且不可撤销，**当场落盘**。
   */

  /**
   * 给一个任务加一个标签（去空白、去重）。
   * @returns 是否真的加了（已经有的再点一次不会重复加）
   */
  addTagTo(task: Task, tag: string): boolean {
    const text: string = tag.trim();
    if (text.length === 0) {
      return false;
    }
    const own: string[] | undefined = task.tags;
    const current: string[] = own === undefined ? [] : own;
    if (current.indexOf(text) >= 0) {
      return false;
    }
    const next: string[] = current.slice();
    next.push(text);
    // 整体换新数组：`@Trace` 数组只有换引用才会通知界面
    task.tags = next;
    return true;
  }

  /** 从一个任务里删掉一个标签（只动本任务）。返回是否真的删了 */
  removeTagFrom(task: Task, tag: string): boolean {
    const own: string[] | undefined = task.tags;
    if (own === undefined || own.indexOf(tag) < 0) {
      return false;
    }
    task.tags = own.filter((each: string) => each !== tag);
    return true;
  }

  /**
   * **全局删掉一个标签**：把所有任务（含待确认消息）身上的这个标签都摘掉。
   *
   * 这是「已有标签选择条」里长按 → 标签变成「删除」→ 再点一次的落点，属于标签管理；
   * 语义是「这个标签以后不要了」，不是「从这一条任务上拿掉一个」，所以走 `removeTagFrom` 的不适用。
   *
   * 顺带收尾三件事：
   *  · 清掉它的点选次数（`tagUsages`），免得 `chips` 排序里留一条孤儿；
   *  · 正在按它筛选 → 把筛选键写回「全部」（`effectiveFilter` 只是兜底）；
   *  · **当场落盘**（跨多条任务、且删了不可恢复，不能等离开详情页）。
   *
   * @returns 受影响的任务条数（0 ＝ 没有任何任务带这个标签，什么都没写）
   */
  deleteTagEverywhere(tag: string): number {
    let changed: number = 0;
    const all: Task[] = this.allTasks();
    all.forEach((task: Task) => {
      if (this.removeTagFrom(task, tag)) {
        changed++;
      }
    });
    if (changed === 0) {
      return 0;
    }
    this.tagUsages = this.tagUsages.filter((usage: TagUsage) => usage.tag !== tag);
    if (this.activeFilter === `${FILTER_TAG_PREFIX}${tag}`) {
      this.activeFilter = FILTER_ALL;
    }
    this.persist();
    return changed;
  }

  /**
   * **演示模式关掉**时用：把 `clientTaskId` 以 `prefix` 开头的任务**软删**掉。
   *
   * 为什么按前缀而不是按 id：演示任务的 `clientTaskId` 固定带 `sample-` 前缀
   * （见 `mock/DemoTasks.ets`），而 `id` 是本机自增主键、重装/导入后会变；
   * 前缀只可能命中演示任务，不会误删用户自己写的或后端推来的任务。
   *
   * 与 `deleteTask` 同一条口径：软删（`status = DELETED`）—— `groupByDay` 会过滤掉已删任务，
   * 所以界面立刻看不到；同时关掉响铃并交给对账器撤销已发布的提醒句柄。
   *
   * @returns 删掉的条数（0 ＝ 当前没有演示任务，什么都不写）
   */
  removeTasksByClientIdPrefix(prefix: string): number {
    if (prefix.length === 0) {
      return 0;
    }
    let removed: number = 0;
    const all: Task[] = this.allTasks();
    all.forEach((task: Task) => {
      const key: string | undefined = task.clientTaskId;
      if (key === undefined || !key.startsWith(prefix)) {
        return;
      }
      if (task.status === TaskStatus.DELETED) {
        return;
      }
      task.status = TaskStatus.DELETED;
      task.alarm = TaskAlarm.OFF;
      removed++;
    });
    if (removed === 0) {
      return 0;
    }
    this.refreshGroups();
    this.persist();
    this.reconcileReminders();
    return removed;
  }

  /**
   * 按 Chip 的 key 过滤：
   * · `all` 不过滤；`done` 已完成；`todo` 未完成；`urgent` 紧急（`TaskPriority.URGENT`）；
   * · `tag:xxx` 任务身上的标签里有 xxx。
   */
  matchesFilter(task: Task): boolean {
    const key: string = this.effectiveFilter;
    if (key === FILTER_ALL) {
      return true;
    }
    if (key === FILTER_DONE) {
      return task.status === TaskStatus.COMPLETED;
    }
    if (key === FILTER_TODO) {
      return task.status !== TaskStatus.COMPLETED;
    }
    if (key === FILTER_URGENT) {
      return task.priority === TaskPriority.URGENT;
    }
    if (key.startsWith(FILTER_TAG_PREFIX)) {
      const tag: string = key.substring(FILTER_TAG_PREFIX.length);
      const own: string[] | undefined = task.tags;
      return own !== undefined && own.indexOf(tag) >= 0;
    }
    return true;
  }

  /** 某组里**当前筛选下可见**的任务（页面只渲染这个） */
  visibleTasks(group: TaskDayGroup): Task[] {
    return group.tasks.filter((task: Task) => this.matchesFilter(task));
  }

  /** 某组里当前筛选下可见、且未完成的条数（组头副标题的左半边） */
  visiblePendingCount(group: TaskDayGroup): number {
    let pending: number = 0;
    this.visibleTasks(group).forEach((task: Task) => {
      if (task.status !== TaskStatus.COMPLETED) {
        pending++;
      }
    });
    return pending;
  }

  /** 切筛选：顺便给标签项记一次点选次数（用于自动排序） */
  applyFilter(key: string): void {
    this.activeFilter = key;
    if (!key.startsWith(FILTER_TAG_PREFIX)) {
      return;
    }
    const tag: string = key.substring(FILTER_TAG_PREFIX.length);
    const next: TagUsage[] = [];
    let found: boolean = false;
    this.tagUsages.forEach((usage: TagUsage) => {
      if (usage.tag === tag) {
        const bumped: TagUsage = new TagUsage();
        bumped.tag = tag;
        bumped.clicks = usage.clicks + 1;
        next.push(bumped);
        found = true;
        return;
      }
      next.push(usage);
    });
    if (!found) {
      const created: TagUsage = new TagUsage();
      created.tag = tag;
      created.clicks = 1;
      next.push(created);
    }
    this.tagUsages = next;
  }

  isSelected(id: number): boolean {
    return this.selectedIds.indexOf(id) >= 0;
  }

  /**
   * 记「完成前是什么状态」，供再点一次圆圈时回退（需求方 2026-10-14：再点恢复未完成状态）。
   *
   * 放在 store（而不是页面）：**列表页和搜索页都要这套行为** —— 搜索页复用同一个 `TaskCard`
   * （需求方 2026-10-16：「把 List 页的那些 ListGroup、Card 直接弄过来复用」），
   * 行为也应当一套。它是 UI 的撤销记忆、`Task` 契约里没有这个字段，所以只活在内存里。
   */
  private statusBeforeCompleted: Map<number, TaskStatus> = new Map();

  /**
   * 点圆圈：未完成 → 完成；已完成 → 退回完成前的状态。
   *
   * v1 契约（字段表 §1）带来的两处变化：
   *  · 完成时要写 **`finishedAt`**（第 13 项：「完成态卡片显示的就是它」），退回时清空；
   *  · 「响铃提醒」的**用户意图**是 `alarm`（第 16 项），所以完成时把 `alarm` 置 OFF、退回时按
   *    「有提醒时间才开」恢复成 ON；`reminderId`（已发布句柄）跟着清空 —— 它由 `ReminderService` 给，
   *    页面里不许凭空造。
   *
   * 2026-10 起**不再自己写字段**，一律转 `setStatus`（状态流转的唯一写入口）：
   * 否则「点圆圈完成」和「详情页状态分段选完成」会各自实现一份 `finishedAt` 口径，迟早漂移。
   */
  toggleComplete(task: Task): void {
    if (task.status === TaskStatus.COMPLETED) {
      const previous: TaskStatus | undefined = this.statusBeforeCompleted.get(task.id);
      this.setStatus(task, previous === undefined ? TaskStatus.CONFIRMED : previous);
      return;
    }
    this.setStatus(task, TaskStatus.COMPLETED);
  }

  /**
   * 用户可写的四态，**数组顺序就是详情页「状态」分段的顺序**。
   * 已过期（4）只有系统能写；已删除（5）走 `deleteTask`（软删不可逆，不允许从这里复活）。
   */
  static readonly USER_STATUSES: TaskStatus[] = [
    TaskStatus.PENDING_CONFIRM,
    TaskStatus.CONFIRMED,
    TaskStatus.IN_PROGRESS,
    TaskStatus.COMPLETED
  ];

  /**
   * **六态状态机里用户可写那部分的唯一写入口**（待确认 / 已确认 / 进行中 / 已完成）。
   *
   * 为什么必须收口成一个方法：这次审计的原始缺陷正是「`IN_PROGRESS` 只有定义与 Mock、没有任何写入点」——
   * 各页面各自 `task.status = ...` 的结果就是状态机在某些态上根本跑不起来。
   * 现在详情页的状态分段、卡片的圆圈都走这里，规则只有一份。
   *
   * 落地规则：
   *  · **只接受 `USER_STATUSES` 里的四态**；已过期（系统写）、已删除（软删）一律拒绝；
   *  · 目标与当前相同 → 不算改动（不落盘、不触发刷新）；
   *  · 进入 **已完成**：写 `finishedAt`、记下"完成前状态"（点圆圈能退回）、自动关响铃
   *    （`alarm` 置 OFF、`reminderId` 清空）；
   *  · 从 **已完成** 离开：清 `finishedAt`、按「有提醒时间才开」恢复响铃（与 `toggleComplete` 旧行为一致）；
   *  · 已过期 / 已完成的任务改成 待确认 / 已确认 / 进行中 是允许的（"过期了但我还要做"、"手滑点完成"）。
   *
   * @returns 是否真的写了（页面拿它决定要不要弹提示）
   */
  setStatus(task: Task, status: TaskStatus): boolean {
    if (TaskListStore.USER_STATUSES.indexOf(status) < 0) {
      return false;
    }
    if (task.status === TaskStatus.DELETED || task.status === status) {
      return false;
    }
    const wasCompleted: boolean = task.status === TaskStatus.COMPLETED;
    if (status === TaskStatus.COMPLETED) {
      this.statusBeforeCompleted.set(task.id, task.status);
      task.status = status;
      task.finishedAt = Date.now();
      // 完成时自动关响铃：意图置 OFF；已发布句柄**不在这里直接清**，
      // 交给 `reconcileReminders` 撤销后再清（合并自 MVP 支，否则对账器不知道要撤销哪一条）
      task.alarm = TaskAlarm.OFF;
      this.persist();
      this.reconcileReminders();
      return true;
    }
    if (wasCompleted) {
      this.statusBeforeCompleted.delete(task.id);
      // 从完成态退回时把响铃提醒重新打开（需求方 2026-10-14）：只有带提醒时间的任务才有这个开关
      if (task.remindAt !== undefined) {
        task.alarm = TaskAlarm.ON;
      }
    }
    task.status = status;
    task.finishedAt = undefined;
    this.persist();
    this.reconcileReminders();
    return true;
  }

  /**
   * **系统侧「已过期」扫描** —— 六态里唯一「只有系统能写」的那一态（`EXPIRED = 4`）。
   *
   * 为什么要有它：全仓此前**没有任何 EXPIRED 的写入点** —— 它只出现在 `mock/MockTasks` 的假数据里，
   * 而 `TaskListViewModel.dueLabel` 只是**按 `due <= now` 现场显示**「已过期」文案、`status` 从不落地。
   * 于是「已过期」根本不是真实状态：筛选、组头计数、详情页状态分段、落盘都看不到它。
   *
   * 本方法**双向**同步，两条方向缺一不可：
    *   ① **到期未完成**（`dueAt <= now`，当前状态 ∈ 已确认 / 进行中）→ 写 `EXPIRED`；
   *   ② **已经是 EXPIRED 但期限被挪到将来（或清空）** → 回到 `CONFIRMED`。
   *      没有 ② 会留下一个永久的假过期：`dueLabel` **先看 `status === EXPIRED`**（见那里的分支），
   *      用户把期限往后改，卡片上仍会一直显示「已过期」。
   *
    * 明确**不碰**的四类：
    *   · `PENDING_CONFIRM` —— 先留在「待确认消息」让用户决定保留/忽略，不能被系统直接改成已过期；
    *   · `COMPLETED` —— `dueLabel` 的完成态分支（`COMPLETED` 时返回空串、不显示剩余时间）就靠这条守住：
    *     已完成的任务即使早过了截止时间，也不该被改写成「已过期」；
    *   · `DELETED` —— 软删不可逆；
    *   · 没有 `dueAt` 的任务 —— 没期限就没有「过期」可言（`dueText` 只是原文，不拿来猜时刻）。
   *
   * 过期时顺手关提醒：`alarm` 置 OFF、`reminderId` 清空（已经过期了再响没有意义）。
   * TODO(需求方): 真接 `service/system/ReminderService` 后，这里要先**撤销已发布的提醒**再改状态。
   *
   * @param now 判定基准（毫秒）；默认取当前时刻，测试/走查可以喂固定值
   * @returns 改了多少条（0 ＝ 全都没变，此时不落盘、不重新分组）
   */
  syncExpiredStatus(now: number = Date.now()): number {
    let changed: number = 0;
    const all: Task[] = this.allTasks();
    for (let i = 0; i < all.length; i++) {
      const task: Task = all[i];
      // 待确认任务先留在收件箱：即使原文里的截止时间已过，也要让用户先看到并决定
      // 「保留 / 忽略」，不能刚收到就被系统改成「已过期」而绕开待确认。
      if (task.status === TaskStatus.PENDING_CONFIRM
        || task.status === TaskStatus.COMPLETED
        || task.status === TaskStatus.DELETED) {
        continue;
      }
      const due: number | undefined = task.dueAt;
      const overdue: boolean = due !== undefined && due <= now;
      if (task.status === TaskStatus.EXPIRED) {
        // ② 反向：期限挪到将来 / 被清空 → 复活成「已确认」，否则界面会一直停在「已过期」
        if (!overdue) {
          task.status = TaskStatus.CONFIRMED;
          changed++;
        }
        continue;
      }
      if (!overdue) {
        continue;
      }
      // ① 正向：到期未完成 → 已过期
      task.status = TaskStatus.EXPIRED;
      // 已经过期了再响没有意义：意图置 OFF，句柄交给对账器撤销（不在这里直接清 `reminderId`）
      task.alarm = TaskAlarm.OFF;
      changed++;
    }
    if (changed > 0) {
      // 排序键是 `dueAt`（没动，组内顺序不变），但状态变了要让所有按 status 派生的读数跟上
      // （组头「未完成 x 项」、筛选、卡片图标…），也保证 `groups` 引用是最新那一份。
      this.refreshGroups();
      this.persist();
      // 过期即撤提醒：对账器按 `alarm=OFF` 把已发布的提醒收掉
      this.reconcileReminders();
    }
    return changed;
  }

  /**
   * 拨「响铃提醒」开关。
   *
   * v1 契约把"用户意图"和"已发布句柄"分开了：**`alarm`(0/1) 是意图**（字段表第 16 项，开关读它），
   * `reminderId` 是「已发布的本地提醒键」；官方语义里「`reminderId` 为空而 `alarm=1` ⇒ 开了但未生效」，
   * 所以这里**只置 `alarm`**，句柄交给服务。
   * TODO(需求方): 真接 `service/system/ReminderService` 后，这里要改成调用「发布提醒 / 撤销提醒」，
   * 成功后再写 `reminderId`，失败（如超 30 条报 1700002）则把 `alarm` 回滚。
   *
   * **关闭时只清 `reminderId`（已发布句柄），不清 `remindAt`** ——
   * 2026-10-19 作者确认：「不清理，保留给万一又打开时」。所以关掉再打开，提醒时刻还是原来那个。
   */
  setRemind(task: Task, isOn: boolean): void {
    task.alarm = isOn ? TaskAlarm.ON : TaskAlarm.OFF;
    if (!isOn) {
      // 句柄留给对账器撤销（先撤销、再清 `reminderId`）
      this.persist();
      this.reconcileReminders();
      return;
    }
    // 打开提醒时**按设置页的「提醒提前量」把提醒时刻算出来**（2026-10-19：
    // 「alarm 为开关，提醒时间日期由系统决定，用户也可在设置中自定义」）。
    // 只有任务有截止时间才算得出来；没有截止时间的任务保持原样（提醒时刻由用户在详情页手动设）。
    const due: number | undefined = task.dueAt;
    if (due === undefined) {
      return;
    }
    task.remindAt = due - this.remindLeadMinutes * MINUTE_MS;
    this.persist();
    this.reconcileReminders();
  }

  /**
   * 设置页的「提醒提前量」（分钟）：由页面读首选项后写进来。
   *
   * 为什么放在 store 而不是每处去读 `preferences`：提醒开关散落在列表卡片与详情页，
   * 各读一次会各自异步、还可能读到不同的值；收口成一个字段后，
   * `setRemind` 里算 `remindAt` 就是同步的、可预测的。
   */
  @Trace remindLeadMinutes: number = 0;
  /** 最近一次提醒发布失败的原因（设置页展示；为空表示正常） */
  @Trace reminderError: string = '';
  /** 提醒失败回调：页面注册后弹可执行提示（30 条上限 / 通知未开），同一条只弹一次 */
  private reminderFailureListener: ((message: string, code: number) => void) | undefined = undefined;
  private lastReminderFailureKey: string = '';

  setReminderFailureListener(listener: (message: string, code: number) => void): void {
    this.reminderFailureListener = listener;
  }

  /**
   * 点列表副卡片上某一步的圆圈：切换该步的完成态（`done` 存 0/1）。
   *
   * **必须整数组换新**：`Task.steps` 是 `@Trace` 的数组字段，原地改 `steps[i].done`
   * 不会触发 `@ObservedV2` 的刷新（数组元素的深层变更不在观测范围内），
   * 界面上会出现"点了没反应"。所以这里复制一份、替换元素、再整体赋回。
   */
  toggleStepDone(task: Task, index: number): void {
    const list: TaskStep[] | undefined = task.steps;
    if (list === undefined || index < 0 || index >= list.length) {
      return;
    }
    const next: TaskStep[] = list.slice();
    const old: TaskStep = next[index];
    const updated: TaskStep = new TaskStep();
    updated.content = old.content;
    updated.done = old.done === 1 ? 0 : 1;
    next[index] = updated;
    task.steps = next;
    this.persist();
  }

  /** 进入编辑（多选）模式：每次进来都从「一条没勾」开始 */
  enterEdit(): void {
    this.selectedIds = [];
    this.editing = true;
  }

  /** 退出编辑模式（右上角「取消」） */
  exitEdit(): void {
    this.editing = false;
    this.selectedIds = [];
  }

  /** 勾上 / 取消勾选一条 */
  toggleSelect(id: number): void {
    if (this.isSelected(id)) {
      this.selectedIds = this.selectedIds.filter((each: number) => each !== id);
      return;
    }
    const next: number[] = this.selectedIds.slice();
    next.push(id);
    this.selectedIds = next;
  }

  /**
   * 当前**筛选下可见**（能匹配上的）任务 id。
   * 「全选」的范围就是它 —— 也就是说在某个 Chip 下点全选，只勾这一条筛选下的任务。
   */
  visibleTaskIds(): number[] {
    const ids: number[] = [];
    this.groups.forEach((group: TaskDayGroup) => {
      group.tasks.forEach((task: Task) => {
        if (this.matchesFilter(task)) {
          ids.push(task.id);
        }
      });
    });
    this.pendingList.forEach((task: Task) => {
      if (this.matchesFilter(task)) {
        ids.push(task.id);
      }
    });
    return ids;
  }

  /**
   * 全选：**只勾当前筛选下的任务**（需求方 2026-10-16：「在某一个 Chip 下 编辑全选删除后是删除全部
   * 而不是删除这个 Chip 下的全部任务」—— 原来这里把 `groups` 里**所有**任务都勾上了，没看筛选）。
   *
   * ⚠️ 注意范围是「匹配当前筛选的全部任务」，**含折叠分组里的**：折叠只是显示状态，用户选的筛选才是范围。
   */
  selectAll(): void {
    this.selectedIds = this.visibleTaskIds();
  }

  /** 从回收站恢复：清掉 trashKind，回到原状态（待确认仍回待确认，普通任务回时间线） */
  restoreSelected(): number {
    const ids: number[] = this.selectedIds;
    if (ids.length === 0) {
      return 0;
    }
    const restore: Task[] = this.trashList.filter((task: Task) => ids.indexOf(task.id) >= 0);
    restore.forEach((task: Task) => {
      task.trashKind = undefined;
    });
    this.trashList = this.trashList.filter((task: Task) => ids.indexOf(task.id) < 0);
    this.rebuildGroups(this.allTasks().concat(restore));
    this.persist();
    this.exitEdit();
    return restore.length;
  }

  /** 回收站里彻底删除：只删本机记录，不再进任何列表 */
  purgeSelected(): number {
    const ids: number[] = this.selectedIds;
    if (ids.length === 0) {
      return 0;
    }
    const before: number = this.trashList.length;
    this.trashList = this.trashList.filter((task: Task) => ids.indexOf(task.id) < 0);
    this.persist();
    this.exitEdit();
    return before - this.trashList.length;
  }

  /** 回收站详情页：恢复单条（清 `trashKind`，回到原状态，与 `restoreSelected` 同一套逻辑） */
  restoreTask(taskId: number): boolean {
    const found: Task | undefined = this.trashList.find((task: Task) => task.id === taskId);
    if (found === undefined) {
      return false;
    }
    found.trashKind = undefined;
    this.trashList = this.trashList.filter((task: Task) => task.id !== taskId);
    this.rebuildGroups(this.allTasks().concat([found]));
    this.persist();
    return true;
  }

  /** 回收站详情页：彻底删除单条（只删本机记录，不再进任何列表） */
  purgeTask(taskId: number): boolean {
    const before: number = this.trashList.length;
    this.trashList = this.trashList.filter((task: Task) => task.id !== taskId);
    if (this.trashList.length === before) {
      return false;
    }
    this.persist();
    return true;
  }

  /**
   * 删除已勾选的任务：现在改为**进回收站**（保留原 `status`，只打 `trashKind='deleted'`），
   * 并自动退出编辑模式，返回处理的条数。
   */
  deleteSelected(): number {
    const ids: number[] = this.selectedIds;
    if (ids.length === 0) {
      return 0;
    }
    const all: Task[] = this.allTasks();
    const kept: Task[] = [];
    const removed: Task[] = [];
    all.forEach((task: Task) => {
      if (ids.indexOf(task.id) >= 0) {
        task.trashKind = 'deleted';
        removed.push(task);
      } else {
        kept.push(task);
      }
    });
    this.trashList = removed.concat(this.trashList);
    this.rebuildGroups(kept);
    this.persist();
    const ctx: common.Context | undefined = this.dataContext;
    if (ctx !== undefined) {
      removed.forEach((task: Task) => {
        task.alarm = TaskAlarm.OFF;
        ReminderCoordinator.cancelNow(task, ctx);
      });
    }
    if (this.effectiveFilter === FILTER_ALL) {
      this.activeFilter = FILTER_ALL;
    }
    this.exitEdit();
    return ids.length;
  }
}
