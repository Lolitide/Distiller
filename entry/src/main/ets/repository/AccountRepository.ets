/**
 * 账号会话的本机持久化（preferences，独立于任务与后端设备身份）。
 *
 * 这里只保存服务端颁发的会话令牌、公开账号资料、有效期和“已跳过登录引导”标记；
 * 不保存华为授权码、华为令牌、UnionID/OpenID 或内部账号密码。
 */
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AccountInfo, AccountSessionData, AccountSnapshot } from '../service/auth/AccountTypes';

const DOMAIN: number = 0x0000;
const TAG: string = 'AccountRepository';
const STORE_NAME: string = 'distiller_account';
const K_TOKEN: string = 'session_token';
const K_ACCOUNT: string = 'account_json';
const K_EXPIRES: string = 'expires_at';
const K_GUIDE_SEEN: string = 'login_guide_seen';

export class AccountRepository {
  private static store: preferences.Preferences | undefined = undefined;

  private static ensure(context: common.Context): preferences.Preferences | undefined {
    if (AccountRepository.store !== undefined) {
      return AccountRepository.store;
    }
    try {
      AccountRepository.store = preferences.getPreferencesSync(context, { name: STORE_NAME });
      return AccountRepository.store;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'open account preferences failed: %{public}s', err.message);
      return undefined;
    }
  }

  static load(context: common.Context): AccountSnapshot {
    const snapshot: AccountSnapshot = {
      token: '',
      account: null,
      expiresAt: '',
      guideSeen: false
    };
    const store: preferences.Preferences | undefined = AccountRepository.ensure(context);
    if (store === undefined) {
      return snapshot;
    }
    try {
      const rawToken: preferences.ValueType = store.getSync(K_TOKEN, '');
      const rawAccount: preferences.ValueType = store.getSync(K_ACCOUNT, '');
      const rawExpires: preferences.ValueType = store.getSync(K_EXPIRES, '');
      const rawGuide: preferences.ValueType = store.getSync(K_GUIDE_SEEN, false);
      snapshot.token = typeof rawToken === 'string' ? rawToken : '';
      snapshot.expiresAt = typeof rawExpires === 'string' ? rawExpires : '';
      snapshot.guideSeen = typeof rawGuide === 'boolean' ? rawGuide : false;
      if (typeof rawAccount === 'string' && rawAccount.length > 0) {
        snapshot.account = JSON.parse(rawAccount) as AccountInfo;
      }
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'read account cache failed: %{public}s', err.message);
      snapshot.token = '';
      snapshot.account = null;
    }
    return snapshot;
  }

  static saveSession(context: common.Context, data: AccountSessionData): void {
    const store: preferences.Preferences | undefined = AccountRepository.ensure(context);
    if (store === undefined) {
      return;
    }
    try {
      store.putSync(K_TOKEN, data.session_token);
      store.putSync(K_ACCOUNT, JSON.stringify(data.account));
      store.putSync(K_EXPIRES, data.expires_at);
      store.flushSync();
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'save account session failed: %{public}s', err.message);
    }
  }

  static saveAccount(context: common.Context, account: AccountInfo, expiresAt: string): void {
    const store: preferences.Preferences | undefined = AccountRepository.ensure(context);
    if (store === undefined) {
      return;
    }
    try {
      store.putSync(K_ACCOUNT, JSON.stringify(account));
      store.putSync(K_EXPIRES, expiresAt);
      store.flushSync();
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'save account profile failed: %{public}s', err.message);
    }
  }

  static clearSession(context: common.Context): void {
    const store: preferences.Preferences | undefined = AccountRepository.ensure(context);
    if (store === undefined) {
      return;
    }
    try {
      store.putSync(K_TOKEN, '');
      store.putSync(K_ACCOUNT, '');
      store.putSync(K_EXPIRES, '');
      store.flushSync();
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'clear account session failed: %{public}s', err.message);
    }
  }

  static setGuideSeen(context: common.Context, seen: boolean): void {
    const store: preferences.Preferences | undefined = AccountRepository.ensure(context);
    if (store === undefined) {
      return;
    }
    try {
      store.putSync(K_GUIDE_SEEN, seen);
      store.flushSync();
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'save login guide flag failed: %{public}s', err.message);
    }
  }
}
