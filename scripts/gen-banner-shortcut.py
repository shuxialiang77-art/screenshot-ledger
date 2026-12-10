#!/usr/bin/env python3
# 生成「横幅记账」快捷指令模板 v3（Flow E，全部原生动作；两个 App 意图由用户按注释插入）
#
# iOS 26.6.1 真机校准（2026-09-22，dyld 缓存全量提取 411 个标识符核对）：
# - 计数重复是 is.workflow.actions.repeat.count（裸 .repeat 已不存在→未知操作）
# - 裸 is.workflow.actions.text 已不存在→未知操作；动态拼文本一律不可用
#   （且文件导入时文本内变量附件会被丢弃——旧版"空值横幅"的另一半根因）
# - 因此：菜单行用「列表」静态行；账目文本用 6×(获取变量+添加到变量)+「合并文本」拼出
# - 注意 is.workflow.actions.exit = 停止整个快捷指令（不是跳出循环）：
#   ✅分支改为置「完成」标记，循环内检测到标记→拼文本→落账→停止

import plistlib

def text_token(string, attachments=None):
    atts = {}
    for key, val in (attachments or {}).items():
        atts[key] = {"Value": val, "WFSerializationType": "WFTextTokenAttachment"}
    return {"Value": {"attachments": atts, "string": string},
            "WFSerializationType": "WFTextTokenString"}

def var_ref(name):
    return {"Value": {"Type": "Variable", "VariableName": name},
            "WFSerializationType": "WFTextTokenAttachment"}

def out_ref(uuid, name):
    return {"Value": {"OutputName": name, "Type": "ActionOutput", "OutputUUID": uuid},
            "WFSerializationType": "WFTextTokenAttachment"}

def action(identifier, params=None, uuid=None):
    d = {"WFWorkflowActionIdentifier": identifier, "WFWorkflowActionParameters": params or {}}
    if uuid:
        d["WFWorkflowActionParameters"]["UUID"] = uuid
    return d

A = []  # actions

# 1) 截屏（带 UUID：识别截图 的 截图 参数要引用它的输出）
A.append(action("is.workflow.actions.takescreenshot", {}, uuid="SHOT1"))

# 2) App Intent：识别截图（免打开 App）——直接嵌入，无需手动添加
#    文件编码（AppIntentDescriptor）为 Apple 标准格式：
#    WFWorkflowActionIdentifier = 包名.意图类名；参数键 = 属性名（image/payload）
A.append(action("com.liangshu.ledger.ParseScreenshotIntent",
                {"AppIntentDescriptor": {
                     "BundleIdentifier": "com.liangshu.ledger",
                     "Name": "识别截图（免打开 App）",
                     "TeamIdentifier": "ZNHZSDDM3T",
                     "AppIntentIdentifier": "ParseScreenshotIntent"},
                 "image": out_ref("SHOT1", "截屏")}))

# 3) 从输入获取词典（输入缺省 → 自动取上一步识别截图的 JSON）
A.append(action("is.workflow.actions.detect.dictionary"))

# 4) 设置变量「账目」
A.append(action("is.workflow.actions.setvariable", {"WFVariableName": "账目"}))

# 5) 逐字段：获取词典值 → 设置变量
for key, var in [("金额", "金额"), ("分类", "分类"), ("商户", "商户"),
                 ("备注", "备注"), ("类型", "类型"), ("平台", "平台")]:
    A.append(action("is.workflow.actions.getvalueforkey",
                    {"WFDictionary": var_ref("账目"),
                     "WFDictionaryKey": text_token(key)}))
    A.append(action("is.workflow.actions.setvariable", {"WFVariableName": var}))

# 6) 重复 20 次（正确标识符 repeat.count）
GID_LOOP, GID_COND, GID_DONE = "R1", "C1", "C2"
A.append(action("is.workflow.actions.repeat.count",
                {"WFRepeatCount": 20, "GroupingIdentifier": GID_LOOP,
                 "WFControlFlowMode": 0}))

# 6a. 列表：6 个静态按钮行（动态值经「要求输入」的默认答案呈现）
A.append(action("is.workflow.actions.list",
                {"WFItems": text_token("✅ 确认提交（直接落账）\n"
                                       "❌ 取消提交（不记账）\n"
                                       "💰 金额\n"
                                       "🏬 商户\n"
                                       "🎁 分类\n"
                                       "📝 备注")}))

# 6b. 从列表中选取
A.append(action("is.workflow.actions.choosefromlist",
                {"WFChooseFromListActionPrompt": text_token("核对账目：点 ✅ 直接落账；点金额/商户/分类/备注 可逐项修改")},
                uuid="CFL1"))

# 6c. 条件分支（全部用「包含」匹配所选行）
def branch(needle, mode):
    return action("is.workflow.actions.conditional",
                  {"GroupingIdentifier": GID_COND,
                   "WFControlFlowMode": mode,
                   "WFCondition": 4,
                   "WFConditionalActionString": needle,
                   "WFInput": out_ref("CFL1", "从列表中选取")})

# 如果 包含 取消提交 → 停止整个快捷指令
A.append(branch("取消提交", 0))
A.append(action("is.workflow.actions.exit"))
# 否则如果 包含 确认提交 → 置完成标记
A.append(branch("确认提交", 1))
A.append(action("is.workflow.actions.setvariable",
                {"WFVariableName": "完成", "WFInput": text_token("true")}))
# 否则如果 包含 金额/商户/分类/备注 → 要求输入（默认=当前变量）→ 设置变量
for needle, var in [("金额", "金额"), ("商户", "商户"), ("分类", "分类"), ("备注", "备注")]:
    A.append(branch(needle, 1))
    A.append(action("is.workflow.actions.ask",
                    {"WFAskActionPrompt": text_token("请输入新的" + needle),
                     "WFAskActionDefaultAnswer": var_ref(var)}))
    A.append(action("is.workflow.actions.setvariable", {"WFVariableName": var}))
# 条件链结束
A.append(action("is.workflow.actions.conditional",
                {"GroupingIdentifier": GID_COND, "WFControlFlowMode": 2}))

# 6d. 如果 完成 → 拼账目文本 → [确认落账] → 停止
A.append(action("is.workflow.actions.conditional",
                {"GroupingIdentifier": GID_DONE,
                 "WFControlFlowMode": 0,
                 "WFCondition": 4,
                 "WFConditionalActionString": "true",
                 "WFInput": var_ref("完成")}))
# 6 行账目 = 6×(获取变量 → 添加到变量「行」)，顺序与落账解析一致：金额/分类/商户/备注/类型/平台
for var in ["金额", "分类", "商户", "备注", "类型", "平台"]:
    A.append(action("is.workflow.actions.getvariable", {"WFVariableName": var}))
    A.append(action("is.workflow.actions.appendvariable", {"WFVariableName": "行"}))
# 合并文本（换行连接）
A.append(action("is.workflow.actions.text.combine",
                {"WFInput": var_ref("行"),
                 "WFTextCombineSeparator": "New Lines"},
                uuid="COMBINE1"))
# App Intent：确认落账（免打开 App）——直接嵌入，自动接住合并好的账目文本
A.append(action("com.liangshu.ledger.CommitEntryIntent",
                {"AppIntentDescriptor": {
                     "BundleIdentifier": "com.liangshu.ledger",
                     "Name": "确认落账（免打开 App）",
                     "TeamIdentifier": "ZNHZSDDM3T",
                     "AppIntentIdentifier": "CommitEntryIntent"},
                 "payload": out_ref("COMBINE1", "合并文本")}))
A.append(action("is.workflow.actions.exit"))
# 完成-条件结束
A.append(action("is.workflow.actions.conditional",
                {"GroupingIdentifier": GID_DONE, "WFControlFlowMode": 2}))

# 重复结束
A.append(action("is.workflow.actions.repeat.count",
                {"GroupingIdentifier": GID_LOOP, "WFControlFlowMode": 2}))

workflow = {
    "WFWorkflowClientVersion": "2607.1.3",
    "WFWorkflowMinimumClientVersion": 900,
    "WFWorkflowMinimumClientVersionString": "900",
    "WFWorkflowIcon": {"WFWorkflowIconStartColor": 4274264319,
                       "WFWorkflowIconGlyphNumber": 59511},
    "WFWorkflowImportQuestions": [],
    "WFWorkflowTypes": [],
    "WFWorkflowInputContentItemClasses": [
        "WFAppContentItem", "WFAppStoreAppContentItem", "WFArticleContentItem",
        "WFContactContentItem", "WFDateContentItem", "WFEmailAddressContentItem",
        "WFFolderContentItem", "WFGenericFileContentItem", "WFImageContentItem",
        "WFiTunesProductContentItem", "WFLocationContentItem",
        "WFDCMapsLinkContentItem", "WFAVAssetContentItem", "WFPDFContentItem",
        "WFPhoneNumberContentItem", "WFRichTextContentItem",
        "WFSafariWebPageContentItem", "WFStringContentItem", "WFURLContentItem"],
    "WFWorkflowHasOutputFallback": False,
    "WFQuickActionSurfaces": [],
    "WFWorkflowActions": A,
}

with open("/tmp/横幅记账.shortcut", "wb") as f:
    plistlib.dump(workflow, f, fmt=plistlib.FMT_BINARY)
print(f"actions: {len(A)}")
print("written: /tmp/横幅记账.shortcut")
