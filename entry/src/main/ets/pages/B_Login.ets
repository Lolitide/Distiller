/**
 * 设置页用户名片（未登录）→ 账号登录路由。
 *
 * 与首次打开 App 的登录首屏共用 AccountEntryScreen，视觉与协议门禁完全一致。
 * 路由页不显示系统标题栏；“暂不登录”会返回设置页，右上角保留内部测试账号入口。
 */
import { HdsNavDestination } from '@kit.UIDesignKit';
import { AccountEntryScreen } from '../components/AccountEntryScreen';
import { NAV_STACK_KEY } from '../viewmodel/TaskNavParams';

@Builder
export function LoginPageBuilder() {
  B_Login();
}

@ComponentV2
export struct B_Login {
  private leave(): void {
    AppStorage.get<NavPathStack>(NAV_STACK_KEY)?.pop();
  }

  build() {
    HdsNavDestination() {
      AccountEntryScreen({
        showBack: true,
        onSuccess: () => {
          this.leave();
        },
        onSkip: () => {
          this.leave();
        },
        onBack: () => {
          this.leave();
        }
      })
    }
    .hideTitleBar(true)
  }
}
