part of 'store.dart';

int _seq = 0;

String isoNow() {
  final n = DateTime.now();
  String p(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${p(n.month)}-${p(n.day)}T${p(n.hour)}:${p(n.minute)}';
}

/// 香港银行 / 账户名称关键词（对齐 Web regionOf）。
/// 注意：在内地关键词之前命中即可（regionByName 先查香港）。
/// 这里必须收录「名称里含内地关键词」的香港银行，否则会被内地模式抢先
/// 误判为内地卡：建行亚洲（含「建行」）、中信银行(国际)（含「中信」）、
/// 平安数字银行（含「平安」）——都是香港银行，但名字撞了内地关键词。
const _hkNamePattern =
    r'香港|港币|港幣|恒生|渣打|中银香港|中銀香港|汇丰|滙豐|hsbc|livi|mox|za bank|东亚银行|東亞銀行|星展|dbs|花旗香港|工银亚洲|大新|南洋|永隆|富融|weLab|众安|建行亚洲|建設銀行[（(]亞洲[）)]|建设银行[（(]亚洲[）)]|建亞|建亚|ccb ?asia|中信银行[（(]国际[）)]|中信銀行[（(]國際[）)]|中信国际|信银国际|信銀國際|平安数字|平安數字|平安壹账通|平安壹賬通';

/// 内地银行 / 账户名称关键词
const _cnNamePattern =
    r'招商|工商|建设|建行|农业|农行|中国银行|交通银行|交行|中信|浦发|民生|兴业|光大|平安|邮储|邮政|广发|华夏|北京银行|上海银行|宁波银行|杭州银行|温州银行|江苏银行|南京银行';

/// 双区银行的内地实体（汇丰/花旗/渣打/星展/东亚的「(中国)」公司）。
/// 这些名称同时含香港关键词，必须先于 `_hkNamePattern` 判定为内地。
const _cnSubsidiaryPattern =
    r'汇丰银行\s*[（(]\s*中国\s*[）)]|滙豐銀行\s*[（(]\s*中國\s*[）)]|花旗银行\s*[（(]\s*中国\s*[）)]|渣打银行\s*[（(]\s*中国\s*[）)]|星展银行\s*[（(]\s*中国\s*[）)]|东亚银行\s*[（(]\s*中国\s*[）)]|東亞銀行\s*[（(]\s*中國\s*[）)]|hsbc ?china|hang seng\s*[（(]\s*china\s*[）)]|恒生银行\s*[（(]\s*中国\s*[）)]|恒生銀行\s*[（(]\s*中國\s*[）)]';

/// Map 版系统账单判定，与 [isSystemRecord] 共用口径，供写入路径
/// （如 [_applyRcPoints] 在 Record 构造之前）直接判断原始 map。
bool _isSystemRecordRaw(Map raw) {
  if (raw['note'] == '余额调整' || raw['note'] == '账户创建') return true;
  if (raw['rcCreditRecord'] == true) return true;
  final extra = raw['extra'];
  if (extra is Map && extra['adjustment'] == true) return true;
  return false;
}

int _clamp(int v) => v < 0 ? 0 : (v > 100 ? 100 : v);
