/**
 * 账号业务入口：页面只调用这里；由它负责远端结果 → AccountStore 的更新。
 * 本文件不输出授权码、密码或会话令牌到日志。
 */
import { common } from '@kit.AbilityKit';
import { ApiResult } from '../backend/BackendTypes';
import { AccountApi } from './AccountApi';
import {
  AccountActionResult,
  AccountAuthConfig,
  AccountMeData,
  AccountSessionData
} from './AccountTypes';
import { AccountStore } from '../../viewmodel/AccountStore';

function result(ok: boolean, message: string): AccountActionResult {
  return { ok: ok, message: message };
}

function failureMessage<T>(res: ApiResult<T>): string {
  const code: string = res.error !== undefined ? res.error.code : '';
  if (code === 'huawei_not_configured') {
    return '华为账号登录暂未开放，请使用内部测试账号';
  }
  if (code === 'huawei_unavailable') {
    return '华为账号服务暂时不可用，请稍后重试';
  }
  if (code === 'huawei_auth_failed') {
    return '华为账号授权未通过，请重新尝试';
  }
  if (code === 'invalid_credentials') {
    return '账号或密码不正确，请检查后重试';
  }
  if (code === 'password_not_configured') {
    return '公共测试账号暂不可用，请稍后重试';
  }
  const message: string | undefined = res.error !== undefined ? res.error.message : undefined;
  return message !== undefined && message.length > 0 ? message : '登录失败，请稍后重试';
}

function isSessionInvalid<T>(res: ApiResult<T>): boolean {
  const code: string = res.error !== undefined ? res.error.code : '';
  return code === 'session_invalid' || code === 'session_expired' || code === 'unauthorized';
}

export class AccountService {
  static store(): AccountStore {
    return AccountStore.instance();
  }

  static init(context: common.Context): void {
    AccountStore.instance().init(context);
  }

  static async loadConfig(): Promise<AccountAuthConfig> {
    const fallback: AccountAuthConfig = {
      huawei_enabled: true,
      password_enabled: true,
      test_account_available: false
    };
    const res: ApiResult<AccountAuthConfig> = await AccountApi.config();
    if (res.ok && res.data !== undefined) {
      return res.data;
    }
    return fallback;
  }

  static async loginWithHuawei(code: string, context: common.Context): Promise<AccountActionResult> {
    if (code.length === 0) {
      return result(false, '未获取到华为账号授权码，请重试');
    }
    const res: ApiResult<AccountSessionData> = await AccountApi.loginWithHuawei(code);
    if (res.ok && res.data !== undefined) {
      AccountStore.instance().setSession(context, res.data);
      return result(true, '登录成功');
    }
    return result(false, failureMessage<AccountSessionData>(res));
  }

  static async loginWithPassword(username: string, password: string,
    context: common.Context): Promise<AccountActionResult> {
    const name: string = username.trim();
    if (name.length === 0 || password.length === 0) {
      return result(false, '请输入账号和密码');
    }
    const res: ApiResult<AccountSessionData> = await AccountApi.loginWithPassword(name, password);
    if (res.ok && res.data !== undefined) {
      AccountStore.instance().setSession(context, res.data);
      return result(true, '登录成功');
    }
    return result(false, failureMessage<AccountSessionData>(res));
  }

  /** 登录页右上角“测试账号登录 >”一键进入公共体验账号，不要求客户端持有测试密码。 */
  static async loginWithTestAccount(context: common.Context): Promise<AccountActionResult> {
    const res: ApiResult<AccountSessionData> = await AccountApi.loginTest();
    if (res.ok && res.data !== undefined) {
      AccountStore.instance().setSession(context, res.data);
      return result(true, '登录成功');
    }
    return result(false, failureMessage<AccountSessionData>(res));
  }

  static async refreshProfile(context: common.Context): Promise<AccountActionResult> {
    const store: AccountStore = AccountStore.instance();
    if (!store.hasSession()) {
      return result(false, '请先登录');
    }
    const res: ApiResult<AccountMeData> = await AccountApi.me(store.token);
    if (res.ok && res.data !== undefined) {
      const expiresAt: string = res.data.session !== undefined && res.data.session.expires_at !== undefined
        ? res.data.session.expires_at : store.expiresAt;
      store.updateAccount(context, res.data.account, expiresAt);
      return result(true, '账号信息已更新');
    }
    if (isSessionInvalid<AccountMeData>(res)) {
      store.clearSession(context);
      return result(false, '登录已失效，请重新登录');
    }
    return result(false, failureMessage<AccountMeData>(res));
  }

  static async logout(context: common.Context): Promise<void> {
    const store: AccountStore = AccountStore.instance();
    const token: string = store.token;
    if (token.length > 0) {
      await AccountApi.logout(token);
    }
    // 即使服务端暂时不可达，也必须清掉本机令牌；服务端会话到了有效期会自然失效。
    store.clearSession(context);
  }

  static skipLoginGuide(context: common.Context): void {
    AccountStore.instance().markGuideSeen(context);
  }
}
