/**
 * 设置页开头的用户名片。
 *
 * 未登录：引导进入登录页；已登录：展示基本账号资料，点开进入账号详情。
 * 状态来自跨页共享的 AccountStore，登录/退出后无需手动刷新设置页。
 */
import { Theme, ThemeStore } from '../utils/Theme';
import { AccountAvatar } from './AccountAvatar';
import { AccountStore } from '../viewmodel/AccountStore';
import { AccountInfo } from '../service/auth/AccountTypes';
import { NAV_STACK_KEY, ROUTE_ACCOUNT_DETAIL, ROUTE_LOGIN } from '../viewmodel/TaskNavParams';

const CARD_PADDING_VP: number = 16;
const CARD_MIN_HEIGHT_VP: number = 88;
const AVATAR_SIZE_VP: number = 56;

@ComponentV2
export struct AccountCard {
  @Local themeStore: ThemeStore = ThemeStore.instance();
  @Local accountStore: AccountStore = AccountStore.instance();

  @Computed
  get loggedIn(): boolean {
    return this.accountStore.hasSession();
  }

  @Computed
  get title(): string {
    const info: AccountInfo | null = this.accountStore.account;
    return info !== null ? info.display_name : '登录知了账号';
  }

  @Computed
  get subtitle(): string {
    const info: AccountInfo | null = this.accountStore.account;
    if (info !== null) {
      return info.provider_label + ' · ' + info.id;
    }
    return '使用华为账号或测试账号登录';
  }

  @Computed
  get trailingLabel(): string {
    return this.loggedIn ? '账号详情' : '去登录';
  }

  private open(): void {
    const stack: NavPathStack | undefined = AppStorage.get<NavPathStack>(NAV_STACK_KEY);
    if (stack === undefined) {
      return;
    }
    if (this.loggedIn) {
      stack.pushPathByName(ROUTE_ACCOUNT_DETAIL, '');
    } else {
      stack.pushPathByName(ROUTE_LOGIN, '');
    }
  }

  build() {
    Row({ space: Theme.GAP_M }) {
      AccountAvatar({
        displayName: this.title,
        avatarSize: AVATAR_SIZE_VP,
        loggedIn: this.loggedIn
      })

      Column({ space: Theme.GAP_XS }) {
        Text(this.title)
          .fontSize($r('sys.float.ohos_id_text_size_body1'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themeStore.scheme.onSurface)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.subtitle)
          .fontSize($r('sys.float.ohos_id_text_size_body2'))
          .fontColor(this.themeStore.scheme.onSurfaceVariant)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(Theme.ICON_CHEVRON)
        .fontColor([this.themeStore.scheme.primary])
    }
    .width('100%')
    .constraintSize({ minHeight: CARD_MIN_HEIGHT_VP })
    .padding(CARD_PADDING_VP)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.themeStore.scheme.surfaceContainerLow)
    .borderRadius(Theme.RADIUS_CARD)
    .border({ width: 1, color: this.themeStore.scheme.outlineVariant })
    .clip(true)
    .id('settingsAccountCard')
    .accessibilityText(this.title + '，' + this.subtitle + '，' + this.trailingLabel)
    .onClick(() => {
      this.open();
    })
  }
}
