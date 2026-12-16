/**
 * 统一账号登录页：首次打开 App 的第一屏与设置页用户名片进入的登录路由共用。
 *
 * 版式参考华为账号登录页：从上到下只有应用 logo、“华为账号登录”、
 * 小字“登录后可启 AI 总结功能，高效记事”、主题深色官方图文登录按钮（官方白色华为 logo 在文字左侧）、
 * “暂不登录”和底部协议。
 * 右上角保留“测试账号登录 >”，点击后从底部弹出内部测试账号表单。
 * 协议未勾选时，华为官方按钮和内部测试账号都不能提交登录。
 */
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { authentication } from '@kit.AccountKit';
import { util } from '@kit.ArkTS';
import { Theme, ThemeStore } from '../utils/Theme';
import { WindowInsets } from '../utils/WindowInsets';
import { AccountService } from '../service/auth/AccountService';
import { AccountActionResult } from '../service/auth/AccountTypes';
import { UserAgreementText } from './UserAgreementText';
import { PrivacyPolicyText } from './PrivacyPolicyText';

const SHEET_NONE: number = 0;
const SHEET_TERMS: number = 1;
const SHEET_PRIVACY: number = 2;
const SHEET_TEST: number = 3;
const SHEET_HUAWEI_CONFIRM: number = 4;

const PAGE_SIDE_VP: number = 24;
const CONTENT_TOP_VP: number = 170;
const LOGO_SIZE_VP: number = 88;
const LOGO_RADIUS_VP: number = 22;
const BUTTON_HEIGHT_VP: number = 54;
const INPUT_HEIGHT_VP: number = 48;
const SUBMIT_HEIGHT_VP: number = 48;
const HEADING_TOP_VP: number = 32;
const BUTTON_TOP_VP: number = 62;

@ComponentV2
export struct AccountEntryScreen {
  /** 设置页用户名片进入时显示左上角返回按钮；首次打开 App 的首屏不显示 */
  @Param showBack: boolean = false;
  /** 登录完成、等待上层切换引导时的过渡态 */
  @Param handoffBusy: boolean = false;
  @Event onSuccess: () => void = () => {};
  @Event onSkip: () => void = () => {};
  @Event onBack: () => void = () => {};
  @Local themeStore: ThemeStore = ThemeStore.instance();
  @Local statusBarVp: number = 0;
  @Local bottomVp: number = 0;
  @Local agreed: boolean = false;
  @Local busy: boolean = false;
  @Local errorMessage: string = '';
  @Local sheetShown: boolean = false;
  @Local sheetMode: number = SHEET_NONE;
  @Local huaweiAuthBusy: boolean = false;
  @Local testUsername: string = '';
  @Local testPassword: string = '';
  @Local testBusy: boolean = false;
  @Local testError: string = '';
  /** 用户已在本页自定义确认半模态点击“确定使用华为账号登录”，等半模态收起后再拉起官方授权 */
  private pendingHuaweiAuth: boolean = false;

  aboutToAppear(): void {
    this.statusBarVp = this.getUIContext().px2vp(WindowInsets.topPxCached());
    this.bottomVp = this.getUIContext().px2vp(WindowInsets.bottomPxCached());
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context !== undefined) {
      WindowInsets.topPx(context).then((px: number) => {
        if (px > 0) {
          this.statusBarVp = this.getUIContext().px2vp(px);
        }
      });
      WindowInsets.bottomPx(context).then((px: number) => {
        if (px > 0) {
          this.bottomVp = this.getUIContext().px2vp(px);
        }
      });
    }
  }

  @Computed
  get sheetTitle(): string {
    if (this.sheetMode === SHEET_TERMS) {
      return '知了 · 信息助手 用户协议';
    }
    if (this.sheetMode === SHEET_PRIVACY) {
      return '隐私政策';
    }
    if (this.sheetMode === SHEET_TEST) {
      return '测试账号登录';
    }
    return '';
  }

  private setAgreement(accepted: boolean): void {
    this.agreed = accepted;
    if (accepted) {
      this.errorMessage = '';
    }
  }

  private toggleAgreement(): void {
    this.setAgreement(!this.agreed);
  }

  private showAgreementRequired(): void {
    this.errorMessage = '请先勾选并同意用户协议和隐私政策';
  }

  private openDoc(kind: number): void {
    this.sheetMode = kind;
    this.sheetShown = true;
  }

  private handleHuaweiError(error: BusinessError): void {
    if (error.code === 1001502012) {
      this.errorMessage = '已取消华为账号授权';
    } else if (error.code === 1001502001) {
      this.errorMessage = '请先登录设备的华为账号后重试';
    } else if (error.code === 1001502005) {
      this.errorMessage = '网络异常，请检查网络后重试';
    } else if (error.code === 1001500001) {
      this.errorMessage = '应用签名校验未通过，请使用已登记指纹的正式签名包';
    } else if (error.code === 1001500002) {
      return;
    } else if (error.code === 1005300001) {
      this.showAgreementRequired();
    } else {
      this.errorMessage = '华为账号登录未完成，请重试';
    }
  }

  /** 点击主题化华为按钮：先弹出本页自定义确认半模态（不重复勾选），确认后再调用 Account Kit 官方登录请求。 */
  private startHuaweiLogin(): void {
    if (this.busy || this.handoffBusy || this.huaweiAuthBusy) {
      return;
    }
    if (!this.agreed) {
      this.showAgreementRequired();
      return;
    }
    this.errorMessage = '';
    this.sheetMode = SHEET_HUAWEI_CONFIRM;
    this.sheetShown = true;
  }

  /** 自定义半模态里点“确定使用华为账号登录” */
  private confirmHuaweiLogin(): void {
    if (this.huaweiAuthBusy || this.handoffBusy) {
      return;
    }
    this.pendingHuaweiAuth = true;
    this.sheetShown = false;
  }

  /**
   * 自定义确认半模态收起后，调用 Account Kit 官方登录请求（自定义按钮登录）。
   * 外层已经完成协议勾选与确认，这里无需再让用户勾选；若系统需要华为账号登录/授权，
   * 仍由华为官方页面完成，成功后只拿一次性授权码交给后端。
   */
  private startHuaweiAuthorization(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context === undefined) {
      this.errorMessage = '无法读取应用上下文，请重试';
      return;
    }
    this.errorMessage = '';
    this.huaweiAuthBusy = true;
    try {
      const request: authentication.LoginWithHuaweiIDRequest =
        new authentication.HuaweiIDProvider().createLoginWithHuaweiIDRequest();
      request.forceLogin = true;
      request.state = util.generateRandomUUID();
      const expectedState: string = request.state;
      new authentication.AuthenticationController(context).executeRequest(request)
        .then((response: authentication.AuthenticationResponse) => {
          this.huaweiAuthBusy = false;
          const loginResponse: authentication.LoginWithHuaweiIDResponse =
            response as authentication.LoginWithHuaweiIDResponse;
          const receivedState: string = loginResponse.state || '';
          if (expectedState !== receivedState) {
            this.errorMessage = '华为账号授权校验失败，请重试';
            return;
          }
          const code: string | undefined = loginResponse.data !== undefined
            ? loginResponse.data.authorizationCode : undefined;
          if (code !== undefined && code.length > 0) {
            this.completeHuaweiLogin(code);
          } else {
            this.errorMessage = '未获取到华为账号授权码，请重试';
          }
        })
        .catch((error: BusinessError) => {
          this.huaweiAuthBusy = false;
          this.handleHuaweiError(error);
        });
    } catch (error) {
      this.huaweiAuthBusy = false;
      this.handleHuaweiError(error as BusinessError);
    }
  }

  private async completeHuaweiLogin(code: string): Promise<void> {
    if (this.busy || this.handoffBusy) {
      return;
    }
    if (!this.agreed) {
      this.showAgreementRequired();
      return;
    }
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context === undefined) {
      this.errorMessage = '无法读取应用上下文，请重试';
      return;
    }
    this.busy = true;
    this.errorMessage = '';
    const res: AccountActionResult = await AccountService.loginWithHuawei(code, context);
    this.busy = false;
    if (res.ok) {
      this.onSuccess();
    } else {
      this.errorMessage = res.message;
    }
  }

  private openTestLogin(): void {
    if (this.busy || this.handoffBusy) {
      return;
    }
    this.testUsername = '';
    this.testPassword = '';
    this.testError = '';
    this.sheetMode = SHEET_TEST;
    this.sheetShown = true;
  }

  /** 测试账号半模态提交：必须已同意协议、账号密码非空，并由后端校验密码通过后才建立会话。 */
  private async submitTestLogin(): Promise<void> {
    if (this.testBusy || this.handoffBusy) {
      return;
    }
    if (!this.agreed) {
      this.testError = '请先关闭弹窗，勾选并同意用户协议和隐私政策';
      return;
    }
    const username: string = this.testUsername.trim();
    if (username.length === 0 || this.testPassword.length === 0) {
      this.testError = '请输入测试账号和密码';
      return;
    }
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context === undefined) {
      this.testError = '无法读取应用上下文，请重试';
      return;
    }
    this.testBusy = true;
    this.testError = '';
    const res: AccountActionResult = await AccountService.loginWithPassword(username, this.testPassword, context);
    this.testBusy = false;
    if (res.ok) {
      this.testPassword = '';
      this.sheetShown = false;
      this.onSuccess();
    } else {
      this.testError = res.message;
    }
  }

  @Builder
  brandLogo() {
    Column() {
      Stack() {
        Image($r('app.media.background'))
          .width(LOGO_SIZE_VP)
          .height(LOGO_SIZE_VP)
          .objectFit(ImageFit.Cover)
        Image($r('app.media.foreground'))
          .width(LOGO_SIZE_VP)
          .height(LOGO_SIZE_VP)
          .objectFit(ImageFit.Cover)
      }
      .width(LOGO_SIZE_VP)
      .height(LOGO_SIZE_VP)
      .borderRadius(LOGO_RADIUS_VP)
      .clip(true)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  huaweiLoginButton() {
    Button({ type: ButtonType.Capsule, stateEffect: true }) {
      Row({ space: Theme.GAP_S }) {
        Image($r('app.media.huawei_id_logo_white'))
          .width(24)
          .height(24)
          .objectFit(ImageFit.Contain)
          .draggable(false)
        Text('华为账号登录')
          .fontSize($r('sys.float.ohos_id_text_size_button1'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themeStore.scheme.onPrimary)
          .maxLines(1)
      }
      .alignItems(VerticalAlign.Center)
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .height(BUTTON_HEIGHT_VP)
    .padding({ left: Theme.GAP_L, right: Theme.GAP_L })
    .backgroundColor(this.themeStore.scheme.primary)
    .borderRadius(BUTTON_HEIGHT_VP / 2)
    .enabled(!this.busy && !this.handoffBusy && !this.huaweiAuthBusy)
    .id('entryHuaweiLoginButton')
    .onClick(() => {
      this.startHuaweiLogin();
    })
  }

  @Builder
  skipEntry() {
    Row({ space: Theme.GAP_XS }) {
      Text('暂不登录')
        .fontSize($r('sys.float.ohos_id_text_size_button1'))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.themeStore.scheme.onSurface)
        .maxLines(1)
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(Theme.ICON_CHEVRON)
        .fontColor([this.themeStore.scheme.onSurfaceVariant])
    }
    .height(44)
    .padding({ left: Theme.GAP_L, right: Theme.GAP_L })
    .alignItems(VerticalAlign.Center)
    .id('entrySkipButton')
    .onClick(() => {
      if (!this.busy) {
        this.onSkip();
      }
    })
  }

  @Builder
  feedbackArea() {
    if (this.errorMessage.length > 0) {
      Text(this.errorMessage)
        .fontSize($r('sys.float.ohos_id_text_size_body2'))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.themeStore.scheme.error)
        .textAlign(TextAlign.Center)
        .width('100%')
        .lineHeight(20)
        .margin({ top: Theme.GAP_S })
        .id('entryLoginError')
    }
    if (this.busy || this.huaweiAuthBusy) {
      LoadingProgress()
        .width(24)
        .height(24)
        .color(this.themeStore.scheme.primary)
        .margin({ top: Theme.GAP_M })
    }
  }

  @Builder
  agreementRow() {
    Row({ space: Theme.GAP_S }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.agreed) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor([this.themeStore.scheme.onPrimary])
        }
      }
      .width(20)
      .height(20)
      .borderRadius(10)
      .border({ width: 1.5, color: this.themeStore.scheme.outline })
      .backgroundColor(this.agreed ? this.themeStore.scheme.primary : Color.Transparent)
      .id('entryAgreementCheckbox')
      .accessibilityText(this.agreed ? '已同意用户协议和隐私政策' : '未同意用户协议和隐私政策')
      .onClick(() => {
        this.toggleAgreement();
      })

      Text() {
        Span('我已阅读并同意 知了 ')
        Span('用户协议')
          .decoration({ type: TextDecorationType.Underline, color: this.themeStore.scheme.onSurfaceVariant })
          .onClick(() => {
            this.openDoc(SHEET_TERMS);
          })
        Span(' 和 ')
        Span('隐私政策')
          .decoration({ type: TextDecorationType.Underline, color: this.themeStore.scheme.onSurfaceVariant })
          .onClick(() => {
            this.openDoc(SHEET_PRIVACY);
          })
      }
      .fontSize(14)
      .fontColor(this.themeStore.scheme.onSurfaceVariant)
      .lineHeight(19)
      .layoutWeight(1)
      .id('entryAgreementText')
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  testLoginForm() {
    Column({ space: Theme.GAP_M }) {
      Text('仅供公共体验使用，不代表华为官方账号。')
        .fontSize($r('sys.float.ohos_id_text_size_body3'))
        .fontColor(this.themeStore.scheme.onSurfaceVariant)
        .width('100%')
        .lineHeight(18)

      TextInput({ text: this.testUsername, placeholder: '请输入测试账号' })
        .width('100%')
        .height(INPUT_HEIGHT_VP)
        .fontSize($r('sys.float.ohos_id_text_size_body1'))
        .fontColor(this.themeStore.scheme.onSurface)
        .placeholderColor(this.themeStore.scheme.onSurfaceVariant)
        .backgroundColor(this.themeStore.scheme.surfaceContainerHigh)
        .borderRadius(12)
        .maxLength(64)
        .id('testAccountUsername')
        .onChange((value: string) => {
          this.testUsername = value;
          this.testError = '';
        })

      TextInput({ text: this.testPassword, placeholder: '请输入测试密码' })
        .width('100%')
        .height(INPUT_HEIGHT_VP)
        .fontSize($r('sys.float.ohos_id_text_size_body1'))
        .fontColor(this.themeStore.scheme.onSurface)
        .placeholderColor(this.themeStore.scheme.onSurfaceVariant)
        .backgroundColor(this.themeStore.scheme.surfaceContainerHigh)
        .borderRadius(12)
        .type(InputType.Password)
        .maxLength(128)
        .enterKeyType(EnterKeyType.Done)
        .id('testAccountPassword')
        .onChange((value: string) => {
          this.testPassword = value;
          this.testError = '';
        })
        .onSubmit(() => {
          this.submitTestLogin();
        })

      if (this.testError.length > 0) {
        Text(this.testError)
          .fontSize($r('sys.float.ohos_id_text_size_body2'))
          .fontColor(this.themeStore.scheme.error)
          .width('100%')
          .lineHeight(20)
          .id('testAccountError')
      }

      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Text(this.testBusy ? '登录中…' : '确认登录')
          .fontSize($r('sys.float.ohos_id_text_size_button1'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themeStore.scheme.onPrimary)
      }
      .width('100%')
      .height(SUBMIT_HEIGHT_VP)
      .backgroundColor(this.themeStore.scheme.primary)
      .borderRadius(SUBMIT_HEIGHT_VP / 2)
      .enabled(!this.testBusy && !this.handoffBusy)
      .id('testAccountLoginButton')
      .onClick(() => {
        this.submitTestLogin();
      })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 24 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  huaweiConfirmForm() {
    Column({ space: Theme.GAP_M }) {
      Image($r('app.media.app_icon_panel'))
        .width(56)
        .height(56)
        .borderRadius(14)
        .objectFit(ImageFit.Contain)
        .draggable(false)

      Text('知了')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.themeStore.scheme.onSurface)

      Text('登录后可开启 AI 总结功能，高效记事')
        .fontSize($r('sys.float.ohos_id_text_size_body3'))
        .fontColor(this.themeStore.scheme.onSurfaceVariant)
        .textAlign(TextAlign.Center)
        .width('100%')

      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Text('确定使用华为账号登录')
          .fontSize($r('sys.float.ohos_id_text_size_button1'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themeStore.scheme.onPrimary)
          .maxLines(1)
      }
      .width('100%')
      .height(BUTTON_HEIGHT_VP)
      .backgroundColor(this.themeStore.scheme.primary)
      .borderRadius(BUTTON_HEIGHT_VP / 2)
      .enabled(!this.huaweiAuthBusy && !this.handoffBusy)
      .id('huaweiConfirmLoginButton')
      .onClick(() => {
        this.confirmHuaweiLogin();
      })

      // 外层登录页已完成协议勾选与阅读；这里只保留说明文字，不再重复要求勾选。
      Text('账号仅用于核验华为账号身份，不获取头像、昵称或手机号')
        .fontSize($r('sys.float.ohos_id_text_size_body3'))
        .fontColor(this.themeStore.scheme.onSurfaceVariant)
        .width('100%')
        .textAlign(TextAlign.Center)
        .lineHeight(19)
        .id('huaweiConfirmNotice')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 4, bottom: 28 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  sheetContent() {
    if (this.sheetMode === SHEET_TEST) {
      this.testLoginForm()
    } else if (this.sheetMode === SHEET_HUAWEI_CONFIRM) {
      this.huaweiConfirmForm()
    } else {
      Scroll() {
        Column() {
          if (this.sheetMode === SHEET_TERMS) {
            UserAgreementText()
          } else {
            PrivacyPolicyText({ showIntro: true })
          }
          Row().width('100%').height(24)
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 4 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.themeStore.scheme.surface)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .hitTestBehavior(HitTestMode.None)

      Stack({ alignContent: Alignment.Top }) {
        Column() {
          Row().width('100%').height(this.statusBarVp + CONTENT_TOP_VP)

          this.brandLogo()

          Text('华为账号登录')
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.themeStore.scheme.onSurface)
            .textAlign(TextAlign.Center)
            .width('100%')
            .margin({ top: HEADING_TOP_VP })
            .id('loginHeading')

          Text('登录后可开启 AI 总结功能，高效记事')
            .fontSize($r('sys.float.ohos_id_text_size_body2'))
            .fontColor(this.themeStore.scheme.onSurfaceVariant)
            .textAlign(TextAlign.Center)
            .width('100%')
            .margin({ top: Theme.GAP_S })
            .id('loginSubheading')

          Column() {
            this.huaweiLoginButton()
          }
          .width('100%')
          .margin({ top: BUTTON_TOP_VP })

          Column() {
            this.skipEntry()
          }
          .width('100%')
          .margin({ top: Theme.GAP_S })
          .alignItems(HorizontalAlign.Center)

          this.feedbackArea()

          Row().width('100%').layoutWeight(1)

          this.agreementRow()

          Row().width('100%').height(this.bottomVp + 16)
        }
        .width('100%')
        .height('100%')
        .padding({ left: PAGE_SIDE_VP, right: PAGE_SIDE_VP })
        .alignItems(HorizontalAlign.Center)

        Row() {
          if (this.showBack) {
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(24)
                .fontColor([this.themeStore.scheme.onSurface])
            }
            .width(44)
            .height(44)
            .backgroundColor(Color.Transparent)
            .borderRadius(22)
            .id('entryBackButton')
            .onClick(() => {
              this.onBack();
            })
          } else {
            Row().width(44).height(44)
          }

          Blank()

          Text('测试账号登录 >')
            .fontSize($r('sys.float.ohos_id_text_size_body2'))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.themeStore.scheme.primary)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .id('entryTestLoginLink')
            .onClick(() => {
              this.openTestLogin();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ top: this.statusBarVp + 4, left: this.showBack ? 8 : 12, right: 12 })
      }
      .width('100%')
      .height('100%')

    }
    .width('100%')
    .height('100%')
    .bindSheet(this.sheetShown!!, this.sheetContent(), {
      title: { title: this.sheetTitle },
      preferType: SheetType.BOTTOM,
      height: this.sheetMode === SHEET_TEST || this.sheetMode === SHEET_HUAWEI_CONFIRM
        ? SheetSize.FIT_CONTENT : SheetSize.LARGE,
      showClose: true,
      dragBar: true,
      onDisappear: () => {
        this.testPassword = '';
        this.testError = '';
        this.sheetShown = false;
        this.sheetMode = SHEET_NONE;
        if (this.pendingHuaweiAuth) {
          this.pendingHuaweiAuth = false;
          this.startHuaweiAuthorization();
        }
      }
    })
  }
}
