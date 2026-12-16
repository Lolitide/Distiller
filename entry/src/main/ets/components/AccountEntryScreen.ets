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
import { HuaweiLoginConfirmation } from './HuaweiLoginConfirmation';
import { Theme, ThemeStore } from '../utils/Theme';
import { WindowInsets } from '../utils/WindowInsets';
import { AccountService } from '../service/auth/AccountService';
import { AccountActionResult } from '../service/auth/AccountTypes';
import { UserAgreementText } from './UserAgreementText';
import { PrivacyPolicyText } from './PrivacyPolicyText';

const SHEET_NONE: number = 0;
const SHEET_TERMS: number = 1;
const SHEET_PRIVACY: number = 2;

const PAGE_SIDE_VP: number = 24;
const CONTENT_TOP_VP: number = 170;
const LOGO_SIZE_VP: number = 88;
const LOGO_RADIUS_VP: number = 22;
const BUTTON_HEIGHT_VP: number = 54;
const HEADING_TOP_VP: number = 32;
const BUTTON_TOP_VP: number = 62;

@ComponentV2
export struct AccountEntryScreen {
  /** 设置页用户名片进入时显示左上角返回按钮；首次打开 App 的首屏不显示 */
  @Param showBack: boolean = false;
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
  @Local showHuaweiPanel: boolean = false;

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

  /** 点击主题化华为按钮：先拉起 Account Kit 官方半模态 LoginPanel，确认后才继续登录。 */
  private startHuaweiLogin(): void {
    if (this.busy) {
      return;
    }
    if (!this.agreed) {
      this.showAgreementRequired();
      return;
    }
    this.errorMessage = '';
    this.showHuaweiPanel = true;
  }

  private onHuaweiPanelAuthorized(code: string): void {
    this.showHuaweiPanel = false;
    if (code.length > 0) {
      this.completeHuaweiLogin(code);
    } else {
      this.errorMessage = '未获取到华为账号授权码，请重试';
    }
  }

  private onHuaweiPanelError(error: BusinessError): void {
    this.showHuaweiPanel = false;
    this.handleHuaweiError(error);
  }

  private async completeHuaweiLogin(code: string): Promise<void> {
    if (this.busy) {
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

  /** 右上角测试账号一键登录：先过协议门禁，再请求后端只签发预置公共测试账号。 */
  private async loginTestAccount(): Promise<void> {
    if (this.busy) {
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
    const res: AccountActionResult = await AccountService.loginWithTestAccount(context);
    this.busy = false;
    if (res.ok) {
      this.onSuccess();
    } else {
      this.errorMessage = res.message;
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
    .enabled(!this.busy)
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
    if (this.busy) {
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
  sheetContent() {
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

          Text('登录后可启 AI 总结功能，高效记事')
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
              this.loginTestAccount();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ top: this.statusBarVp + 4, left: this.showBack ? 8 : 12, right: 12 })
      }
      .width('100%')
      .height('100%')

      if (this.showHuaweiPanel) {
        HuaweiLoginConfirmation({
          onAuthorizationCode: (code: string) => {
            this.onHuaweiPanelAuthorized(code);
          },
          onError: (error: BusinessError) => {
            this.onHuaweiPanelError(error);
          },
          onDismiss: () => {
            this.showHuaweiPanel = false;
          },
          onAgreementChange: (accepted: boolean) => {
            this.agreed = accepted;
            if (accepted) {
              this.errorMessage = '';
            }
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .bindSheet(this.sheetShown!!, this.sheetContent(), {
      title: { title: this.sheetTitle },
      preferType: SheetType.BOTTOM,
      height: SheetSize.LARGE,
      showClose: true,
      dragBar: true,
      onDisappear: () => {
        this.sheetShown = false;
        this.sheetMode = SHEET_NONE;
      }
    })
  }
}
