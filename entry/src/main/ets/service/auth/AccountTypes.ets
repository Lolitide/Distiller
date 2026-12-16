/**
 * 知了账号服务的数据契约（/api/relay/auth/*）。
 *
 * 对外只暴露应用内账号资料与会话有效期；华为 UnionID / OpenID、
 * 华为 access_token 等原始凭据只留在服务端，不进入前端状态或本机存储。
 */

export interface AccountInfo {
  id: string;
  display_name: string;
  provider: string;
  provider_label: string;
  created_at: string;
  last_login_at: string;
  last_login_method: string;
  status: string;
}

export interface AccountSessionData {
  session_token: string;
  expires_at: string;
  account: AccountInfo;
}

export interface AccountSessionInfo {
  expires_at: string;
  device_name?: string;
  created_at?: string;
  last_seen_at?: string;
}

export interface AccountMeData {
  account: AccountInfo;
  session: AccountSessionInfo;
}

export interface AccountAuthConfig {
  huawei_enabled: boolean;
  password_enabled: boolean;
  test_account_available: boolean;
  test_account_username?: string;
}

export interface AccountActionResult {
  ok: boolean;
  message: string;
}

export interface AccountSnapshot {
  token: string;
  account: AccountInfo | null;
  expiresAt: string;
  guideSeen: boolean;
}
