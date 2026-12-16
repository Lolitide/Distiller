/**
 * 首次打开 App 的登录首屏（全屏覆盖层）。
 *
 * 视觉与交互统一由 AccountEntryScreen 提供；这里只负责把登录成功 / 暂不登录事件交给 A_Main。
 */
import { AccountEntryScreen } from '../components/AccountEntryScreen';

@ComponentV2
export struct A_Login {
  @Event onSuccess: () => void = () => {};
  @Event onSkip: () => void = () => {};

  build() {
    AccountEntryScreen({
      onSuccess: () => {
        this.onSuccess();
      },
      onSkip: () => {
        this.onSkip();
      }
    })
  }
}
