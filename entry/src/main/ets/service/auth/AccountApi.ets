/**
 * 账号接口薄封装：一个方法对应一个端点，不读写本机状态。
 * 契约见后端 qqbot-backend/zhihao-account-api.md。
 */
import { ApiClient } from '../backend/ApiClient';
import { ApiResult } from '../backend/BackendTypes';
import {
  AccountAuthConfig,
  AccountMeData,
  AccountSessionData
} from './AccountTypes';

const BASE: string = '/api/relay/auth';
const AUTH_TIMEOUT_MS: number = 20000;

export class AccountApi {
  static async config(): Promise<ApiResult<AccountAuthConfig>> {
    return await ApiClient.get<AccountAuthConfig>(BASE + '/config', 8000);
  }

  static async loginWithHuawei(code: string): Promise<ApiResult<AccountSessionData>> {
    return await ApiClient.post<AccountSessionData>(BASE + '/huawei', {
      'code': code,
      'device_name': 'HarmonyOS 手机'
    }, AUTH_TIMEOUT_MS);
  }

  static async loginWithPassword(username: string, password: string): Promise<ApiResult<AccountSessionData>> {
    return await ApiClient.post<AccountSessionData>(BASE + '/password', {
      'username': username,
      'password': password,
      'device_name': 'HarmonyOS 手机'
    }, AUTH_TIMEOUT_MS);
  }

  /** 公共测试体验：只签发服务端预置的内部测试账号，不需要也不需要传用户名/密码。 */
  static async loginTest(): Promise<ApiResult<AccountSessionData>> {
    return await ApiClient.post<AccountSessionData>(BASE + '/test', {
      'device_name': 'HarmonyOS 手机'
    }, AUTH_TIMEOUT_MS);
  }

  static async me(token: string): Promise<ApiResult<AccountMeData>> {
    return await ApiClient.get<AccountMeData>(BASE + '/me', AUTH_TIMEOUT_MS, token);
  }

  static async logout(token: string): Promise<ApiResult<Record<string, Object>>> {
    return await ApiClient.post<Record<string, Object>>(BASE + '/logout', {}, AUTH_TIMEOUT_MS, token);
  }
}
