/**
 * 跨页共享的账号状态（V2）。页面只读它并订阅变化；写入统一走 AccountService。
 */
import { AppStorageV2 } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AccountInfo, AccountSessionData, AccountSnapshot } from '../service/auth/AccountTypes';
import { AccountRepository } from '../repository/AccountRepository';

const ACCOUNT_KEY: string = 'distiller-account';

@ObservedV2
export class AccountStore {
  @Trace token: string = '';
  @Trace account: AccountInfo | null = null;
  @Trace expiresAt: string = '';
  @Trace guideSeen: boolean = false;
  @Trace initialized: boolean = false;

  static instance(): AccountStore {
    const store: AccountStore | undefined =
      AppStorageV2.connect(AccountStore, ACCOUNT_KEY, () => new AccountStore());
    return store!;
  }

  init(context: common.Context): void {
    if (this.initialized) {
      return;
    }
    const snapshot: AccountSnapshot = AccountRepository.load(context);
    this.token = snapshot.token;
    this.account = snapshot.account;
    this.expiresAt = snapshot.expiresAt;
    this.guideSeen = snapshot.guideSeen;
    this.initialized = true;
  }

  hasSession(): boolean {
    return this.token.length > 0 && this.account !== null;
  }

  setSession(context: common.Context, data: AccountSessionData): void {
    this.token = data.session_token;
    this.account = data.account;
    this.expiresAt = data.expires_at;
    this.initialized = true;
    AccountRepository.saveSession(context, data);
  }

  updateAccount(context: common.Context, account: AccountInfo, expiresAt: string): void {
    this.account = account;
    if (expiresAt.length > 0) {
      this.expiresAt = expiresAt;
    }
    AccountRepository.saveAccount(context, account, this.expiresAt);
  }

  clearSession(context: common.Context): void {
    this.token = '';
    this.account = null;
    this.expiresAt = '';
    AccountRepository.clearSession(context);
  }

  markGuideSeen(context: common.Context): void {
    this.guideSeen = true;
    AccountRepository.setGuideSeen(context, true);
  }
}
