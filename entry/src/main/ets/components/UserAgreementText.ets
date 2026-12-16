/*
 * 《知了 · 信息助手 用户协议》正文，供登录页底部半模态阅读。
 *
 * 只描述本应用当前真实提供的能力与限制：可选登录、AI 辅助整理、本机任务和校园实践项目属性。
 */
import { Theme } from '../utils/Theme';
import { PolicySection } from './PrivacyPolicyText';

const SECTION_GAP_VP: number = 16;
const PARAGRAPH_GAP_VP: number = 10;
const SECTION_BLANK_VP: number = 10;

export const USER_AGREEMENT_SECTIONS: PolicySection[] = [
  new PolicySection('一、服务说明', [
    '1. 知了 · 信息助手是一款面向在校学生的校园信息整理与提醒工具，帮助你记录任务、设置提醒，' +
      '并在你主动使用相关功能时，对文字、截图或文件进行整理。',
    '2. 本应用的本机任务、提醒与导入导出能力可在不登录的情况下使用；云端解析、设备绑定与候选同步等功能依赖网络和开发者服务器。',
    '3. 本应用为校园实践项目，目前不提供付费服务。'
  ]),
  new PolicySection('二、账号与登录', [
    '1. 登录是可选功能。你可以选择“暂不登录”继续使用本机基础功能。',
    '2. 使用华为账号登录时，应用通过华为账号官方能力核验身份，并由知了后端建立应用内账号标识；' +
      '本应用不申请头像、昵称、手机号等额外资料权限。华为账号服务本身同时受华为相关协议约束。',
    '3. 内部测试账号仅用于公共体验和测试，不代表华为官方账号，也不具备运营管理权限。',
    '4. 请妥善保管你的设备、账号和密码。因你主动出借设备或泄露凭据造成的损失，由你自行承担；' +
      '发现异常时，请及时退出登录并联系我们。'
  ]),
  new PolicySection('三、用户使用规范', [
    '1. 你应遵守法律法规和公序良俗，不要利用本应用制作、保存或传播违法、侵权、骚扰或恶意内容。',
    '2. 你通过截图、文本、文件或分享导入的内容，应当是你有权处理的信息；请勿擅自上传他人的敏感个人信息。',
    '3. 不得攻击、干扰或未经授权访问应用、服务器及相关接口，不得绕过限流、权限或安全校验。'
  ]),
  new PolicySection('四、人工智能生成内容', [
    '1. 本应用的自动整理、AI 总结、标题/时间/地点抽取等功能由规则或云端模型辅助生成，结果仅供参考，可能存在遗漏或偏差。',
    '2. 请在保存和依赖这些结果前自行核对，特别是截止时间、地点、提交材料和重要安排；' +
      '不要将自动整理结果作为医疗、法律、财务等专业意见。',
    '3. 当网络、模型或服务不可用时，应用可能降级为规则抽取或提示解析失败，这属于功能限制，我们不对未核对而造成的损失承担责任。'
  ]),
  new PolicySection('五、个人信息与数据', [
    '1. 我们按照《隐私政策》处理你的个人信息与任务数据。登录后，应用仅在本机私有沙箱 preferences 中保存服务端签发的会话令牌和基本账号资料，' +
      '用于维持登录状态和展示账号信息。',
    '2. 你可以随时在应用内退出登录、撤回隐私授权、清空本机任务或删除服务端数据。' +
      '退出登录不会删除本机任务，也不会自动删除云端账号资料。'
  ]),
  new PolicySection('六、知识产权与开源许可', [
    '1. 本应用的界面设计、代码、文案及相关内容的知识产权归开发者或相应权利人所有，法律法规另有规定或开源许可证另有约定的除外。',
    '2. 应用使用的开源组件按其许可证提供；你可以在应用仓库或相关说明中查看对应许可信息。',
    '3. 你保留对自己输入和导入内容的合法权利；为提供你主动使用的功能，我们仅在必要范围内处理这些内容。'
  ]),
  new PolicySection('七、服务变更、中断与终止', [
    '1. 我们可能因版本升级、维护、安全原因或不可抗力调整、暂停部分功能。我们会尽量提前提示并降低影响。',
    '2. 若你违反本协议或法律法规，我们有权采取限制功能、撤销会话等必要措施。',
    '3. 你可以随时停止使用本应用，并通过设置中的清除功能删除本机数据。'
  ]),
  new PolicySection('八、责任限制', [
    '1. 本应用按现有状态提供。我们会尽合理努力保障服务稳定与数据安全，但不承诺服务绝对不中断或无差错。',
    '2. 因网络故障、设备限制、第三方服务或你未核对自动结果导致的间接损失，在法律允许的范围内，我们不承担责任。',
    '3. 本条不排除或限制依据适用法律不得排除或限制的责任。'
  ]),
  new PolicySection('九、协议更新与联系', [
    '1. 我们可能根据功能变化或法律要求更新本协议，并更新页面顶部的日期。重大变更会在应用内提示。',
    '2. 如你不同意更新后的协议，可以停止使用相关服务；继续使用视为接受更新后的内容。',
    '3. 对本协议有疑问，可通过应用市场的开发者信息或项目仓库联系我们。'
  ])
];

@ComponentV2
export struct UserAgreementText {
  @Builder
  section(section: PolicySection) {
    Column({ space: PARAGRAPH_GAP_VP }) {
      Row()
        .width('100%')
        .height(SECTION_BLANK_VP)
      Text(section.title)
        .fontSize($r('sys.float.ohos_id_text_size_body1'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.ohos_id_color_text_primary'))
        .width('100%')
        .textAlign(TextAlign.Start)
      ForEach(section.lines, (line: string) => {
        Text(line)
          .fontSize($r('sys.float.ohos_id_text_size_body1'))
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
          .lineHeight(`${Theme.LINE_BODY}vp`)
          .width('100%')
          .textAlign(TextAlign.Start)
          .wordBreak(WordBreak.BREAK_ALL)
      }, (line: string) => line)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: SECTION_GAP_VP }) {
      Text('欢迎使用知了 · 信息助手。本协议是你与知了开发者之间关于使用本应用及相关服务的约定。'
        + '请仔细阅读，特别是账号、人工智能生成内容和责任限制条款。')
        .fontSize($r('sys.float.ohos_id_text_size_body1'))
        .fontColor($r('sys.color.ohos_id_color_text_primary'))
        .lineHeight(`${Theme.LINE_BODY}vp`)
        .width('100%')
        .textAlign(TextAlign.Start)

      ForEach(USER_AGREEMENT_SECTIONS, (section: PolicySection) => {
        this.section(section)
      }, (section: PolicySection) => section.title)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
