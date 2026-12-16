/**
 * 华为账号登录确认层。
 *
 * 外层登录页已经完成协议勾选与主题化按钮；点击后先挂载 Account Kit 官方的
 * LoginPanel 半模态登录面板，由用户在官方面板内再次确认后才返回授权码。
 * LoginPanel 要求 @Link show 使用 @State，因此这里用 V1 @Component 做薄封装，
 * 供 V2 的 AccountEntryScreen 在需要时条件挂载。
 */
import { LoginPanel, loginComponentManager } from '@kit.AccountKit';
import { BusinessError } from '@kit.BasicServicesKit';

@Component
export struct HuaweiLoginConfirmation {
  /** 是否展示官方半模态；挂载时即为 true，关闭后父组件会卸载本层 */
  @State show: boolean = true;
  /** 用户在官方面板确认后拿到的一次性 Authorization Code */
  onAuthorizationCode: (code: string) => void = () => {};
  /** 官方面板关闭、用户取消或登录出错 */
  onError: (error: BusinessError) => void = () => {};
  /** 关闭/取消后由父组件清掉挂载标记 */
  onDismiss: () => void = () => {};
  /** 官方面板里的协议勾选状态变化时，同步外层的协议状态 */
  onAgreementChange: (accepted: boolean) => void = () => {};

  /** 外层已同意协议，这里直接把官方组件的协议状态设为 ACCEPTED，避免再次勾选。 */
  private controller: loginComponentManager.LoginPanelController =
    new loginComponentManager.LoginPanelController()
      .setAgreementStatus(loginComponentManager.AgreementStatus.ACCEPTED)
      .onClickLoginWithHuaweiIDButton((error: BusinessError,
        response: loginComponentManager.HuaweiIDCredential) => {
        this.show = false;
        if (error) {
          this.onError(error);
          return;
        }
        if (response && response.authorizationCode.length > 0) {
          this.onAuthorizationCode(response.authorizationCode);
        } else {
          this.onAuthorizationCode('');
        }
      })
      .onClickCloseButton(() => {
        this.show = false;
        this.onDismiss();
      })
      .onChangeAgreementStatus((error: BusinessError, status: loginComponentManager.AgreementStatus) => {
        if (!error) {
          this.onAgreementChange(status === loginComponentManager.AgreementStatus.ACCEPTED);
        }
      });

  private params: loginComponentManager.LoginPanelParams = {
    appInfo: {
      appIcon: $r('app.media.app_icon_panel'),
      appName: '知了',
      appDescription: '登录后可启 AI 总结功能，高效记事'
    },
    // 外层页面已有完整协议勾选；这里仅说明华为登录的身份核验范围。
    privacyText: [{
      text: '仅核验华为账号身份，不获取头像、昵称或手机号',
      type: loginComponentManager.TextType.PLAIN_TEXT
    }],
    loginType: loginComponentManager.LoginType.ID
  };

  build() {
    if (this.show) {
      Stack() {
        LoginPanel({
          show: this.show,
          params: this.params,
          controller: this.controller
        })
        .onAppear(() => {
          // 组件挂载后同步一次协议状态，使官方面板的协议勾选与外层保持一致。
          setTimeout(() => {
            this.controller.setAgreementStatus(loginComponentManager.AgreementStatus.ACCEPTED);
          }, 120);
        })
      }
      .width('100%')
      .height('100%')
    }
  }
}
