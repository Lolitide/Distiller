/**
 * 账号详情（设置页用户名片 → 点击已登录名片）。
 *
 * 只展示知了应用内的基本账号资料；
 * 华为 UnionID/OpenID、内部账号密码及任何原始令牌都不进入页面。
 */
import { HdsNavDestination } from '@kit.UIDesignKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { WindowInsets } from '../utils/WindowInsets';
import { MainTitleBar } from '../components/MainTitleBar';
import { AccountAvatar } from '../components/AccountAvatar';
import { Theme, ThemeStore } from '../utils/Theme';
import { AccountStore } from '../viewmodel/AccountStore';
import { AccountActionResult, AccountInfo } from '../service/auth/AccountTypes';
import { AccountService } from '../service/auth/AccountService';
import { NAV_STACK_KEY } from '../viewmodel/TaskNavParams';

const DOMAIN: number = 0x0000;
const TAG: string = 'B_AccountDetail';
const PAGE_SIDE_VP: number = 16;
const ROW_HEIGHT_VP: number = 56;
const ROW_SIDE_VP: number = 16;
const AVATAR_SIZE_VP: number = 80;
const LABEL_WIDTH_VP: number = 112;
const DIVIDER_WIDTH_VP: number = 0.5;
const ACTION_HEIGHT_VP: number = 48;

const EMPTY_ACCOUNT: AccountInfo = {
  id: '',
  display_name: '',
  provider: '',
  provider_label: '',
  created_at: '',
  last_login_at: '',
  last_login_method: '',
  status: ''
};

@Builder
export function AccountDetailPageBuilder() {
  B_AccountDetail();
}

@ComponentV2
export struct B_AccountDetail {
  @Local themeStore: ThemeStore = ThemeStore.instance();
  @Local accountStore: AccountStore = AccountStore.instance();
  @Local statusBarVp: number = 0;
  @Local refreshing: boolean = false;
  @Local leaving: boolean = false;

  aboutToAppear(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context !== undefined) {
      WindowInsets.topPx(context).then((px: number) => {
        this.statusBarVp = px > 0 ? this.getUIContext().px2vp(px) : 0;
      });
    }
    if (this.accountStore.hasSession()) {
      this.refreshProfile();
    }
  }

  @Computed
  get hasAccount(): boolean {
    return this.accountStore.hasSession();
  }

  @Computed
  get currentAccount(): AccountInfo {
    const info: AccountInfo | null = this.accountStore.account;
    return info !== null ? info : EMPTY_ACCOUNT;
  }

  private toast(message: ResourceStr): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      const err = error as Error;
      hilog.warn(DOMAIN, TAG, 'show toast failed: %{public}s', err.message);
    }
  }

  private leave(): void {
    AppStorage.get<NavPathStack>(NAV_STACK_KEY)?.pop();
  }

  private async refreshProfile(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context === undefined) {
      return;
    }
    this.refreshing = true;
    const res: AccountActionResult = await AccountService.refreshProfile(context);
    this.refreshing = false;
    if (!res.ok && !this.accountStore.hasSession()) {
      this.toast(res.message);
      this.leave();
    }
  }

  private confirmLogout(): void {
    try {
      this.getUIContext().showAlertDialog({
        title: '退出登录',
        message: '退出后需重新登录才能查看账号信息，本机任务与提醒不会受影响。',
        primaryButton: {
          value: '取消',
          action: () => {
          }
        },
        secondaryButton: {
          value: '退出登录',
          fontColor: this.themeStore.scheme.error,
          action: () => {
            this.logout();
          }
        }
      });
    } catch (error) {
      const err = error as Error;
      hilog.warn(DOMAIN, TAG, 'show logout dialog failed: %{public}s', err.message);
    }
  }

  private async logout(): Promise<void> {
    if (this.leaving) {
      return;
    }
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context === undefined) {
      return;
    }
    this.leaving = true;
    await AccountService.logout(context);
    this.leaving = false;
    this.toast('已退出登录');
    this.leave();
  }

  @Builder
  rowDivider() {
    Divider()
      .strokeWidth(DIVIDER_WIDTH_VP)
      .color(this.themeStore.scheme.outlineVariant)
      .margin({ left: ROW_SIDE_VP, right: ROW_SIDE_VP })
  }

  @Builder
  infoRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize($r('sys.float.ohos_id_text_size_body1'))
        .fontColor(this.themeStore.scheme.onSurfaceVariant)
        .width(LABEL_WIDTH_VP)
        .maxLines(1)
      Text(value)
        .fontSize($r('sys.float.ohos_id_text_size_body2'))
        .fontColor(this.themeStore.scheme.onSurface)
        .layoutWeight(1)
        .textAlign(TextAlign.End)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .constraintSize({ minHeight: ROW_HEIGHT_VP })
    .padding({ left: ROW_SIDE_VP, right: ROW_SIDE_VP, top: 8, bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  profileHero() {
    Column({ space: Theme.GAP_M }) {
      AccountAvatar({
        displayName: this.currentAccount.display_name,
        avatarSize: AVATAR_SIZE_VP,
        loggedIn: true
      })
      Text(this.currentAccount.display_name)
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.themeStore.scheme.onSurface)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Row({ space: Theme.GAP_XS }) {
        SymbolGlyph($r('sys.symbol.person_badge_checkmark_fill'))
          .fontSize(15)
          .fontColor([this.themeStore.scheme.primary])
        Text(this.currentAccount.provider_label)
          .fontSize($r('sys.float.ohos_id_text_size_body2'))
          .fontColor(this.themeStore.scheme.primary)
        Text('·')
          .fontSize($r('sys.float.ohos_id_text_size_body2'))
          .fontColor(this.themeStore.scheme.onSurfaceVariant)
        Text(this.currentAccount.id)
          .fontSize($r('sys.float.ohos_id_text_size_body2'))
          .fontColor(this.themeStore.scheme.onSurfaceVariant)
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ top: Theme.GAP_M, bottom: Theme.GAP_XL })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  infoCard() {
    Column() {
      this.infoRow('知了账号', this.currentAccount.id)
      this.rowDivider()
      this.infoRow('账号类型', this.currentAccount.provider_label)
      this.rowDivider()
      this.infoRow('账号状态', '正常')
    }
    .width('100%')
    .backgroundColor(this.themeStore.scheme.surfaceContainerLow)
    .borderRadius(Theme.RADIUS_CARD)
    .clip(true)
  }

  @Builder
  actions() {
    Column({ space: Theme.GAP_M }) {
      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Row({ space: Theme.GAP_S }) {
          SymbolGlyph($r('sys.symbol.power'))
            .fontSize(20)
            .fontWeight(FontWeight.Medium)
            .fontColor([this.themeStore.scheme.onError])
          Text(this.leaving ? '正在退出…' : '退出登录')
            .fontSize($r('sys.float.ohos_id_text_size_button1'))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.themeStore.scheme.onError)
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .width('100%')
      .height(ACTION_HEIGHT_VP)
      // 深红底 + 白字白图标：危险操作更醒目。
      .backgroundColor(this.themeStore.scheme.error)
      .borderRadius(ACTION_HEIGHT_VP / 2)
      .enabled(!this.leaving)
      .id('logoutAccountButton')
      .onClick(() => {
        this.confirmLogout();
      })
    }
    .width('100%')
    .margin({ top: Theme.GAP_XL })
  }

  @Builder
  accountContent() {
    Column() {
      Row().width('100%').height(MainTitleBar.SUB_PAGE_TITLE_BAR_VP + this.statusBarVp)

      Scroll() {
        Column() {
          this.profileHero()
          this.infoCard()
          this.actions()
          Row().height(32)
        }
        .width('100%')
        .padding({ left: PAGE_SIDE_VP, right: PAGE_SIDE_VP })
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  emptyContent() {
    Column({ space: Theme.GAP_L }) {
      Row().width('100%').height(MainTitleBar.SUB_PAGE_TITLE_BAR_VP + this.statusBarVp)
      SymbolGlyph($r('sys.symbol.person'))
        .fontSize(56)
        .fontColor([this.themeStore.scheme.onSurfaceVariant])
      Text('当前没有可展示的账号')
        .fontSize($r('sys.float.ohos_id_text_size_body1'))
        .fontColor(this.themeStore.scheme.onSurface)
      Text('登录状态可能已失效，请返回设置页重新登录。')
        .fontSize($r('sys.float.ohos_id_text_size_body2'))
        .fontColor(this.themeStore.scheme.onSurfaceVariant)
        .textAlign(TextAlign.Center)
      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Text('返回')
          .fontSize($r('sys.float.ohos_id_text_size_button1'))
          .fontColor(this.themeStore.scheme.onPrimary)
      }
      .height(ACTION_HEIGHT_VP)
      .padding({ left: 32, right: 32 })
      .backgroundColor(this.themeStore.scheme.primary)
      .borderRadius(ACTION_HEIGHT_VP / 2)
      .onClick(() => {
        this.leave();
      })
    }
    .width('100%')
    .height('100%')
    .padding({ left: PAGE_SIDE_VP, right: PAGE_SIDE_VP })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    HdsNavDestination() {
      Stack() {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.themeStore.scheme.surface)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
          .hitTestBehavior(HitTestMode.None)

        if (this.hasAccount) {
          this.accountContent()
        } else {
          this.emptyContent()
        }
      }
      .width('100%')
      .height('100%')
    }
    .titleBar({
      avoidLayoutSafeArea: true,
      style: MainTitleBar.style(this.themeStore.scheme.surface, this.themeStore.scheme.onSurface),
      content: {
        title: { mainTitle: '账号详情' }
      }
    })
    .hideBackButton(false)
  }
}
