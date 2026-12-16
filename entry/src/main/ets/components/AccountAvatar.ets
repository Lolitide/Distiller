/**
 * 账号头像：只使用应用内资料的首字或默认人形图标，不读取华为头像。
 */
import { ThemeStore } from '../utils/Theme';

@ComponentV2
export struct AccountAvatar {
  @Param displayName: string = '';
  @Param avatarSize: number = 56;
  @Param loggedIn: boolean = true;
  @Local themeStore: ThemeStore = ThemeStore.instance();

  @Computed
  get initial(): string {
    const name: string = this.displayName.trim();
    return name.length > 0 ? name.substring(0, 1).toUpperCase() : '知';
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.loggedIn) {
        Text(this.initial)
          .fontSize(this.avatarSize * 0.4)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themeStore.scheme.onPrimaryContainer)
      } else {
        SymbolGlyph($r('sys.symbol.person'))
          .fontSize(this.avatarSize * 0.46)
          .fontColor([this.themeStore.scheme.onSurfaceVariant])
      }
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
    .borderRadius(this.avatarSize / 2)
    .backgroundColor(this.loggedIn
      ? this.themeStore.scheme.primaryContainer
      : this.themeStore.scheme.surfaceContainerHighest)
    .clip(true)
  }
}
