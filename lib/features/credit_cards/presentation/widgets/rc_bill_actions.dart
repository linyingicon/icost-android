import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/formatters/formatters.dart';

/// RC 积分入账展示账单对应的原消费单（找不到返回 null）。
Record? rcCreditSource(Store store, Record credit) {
  final srcId = '${credit.raw['rcCreditOf'] ?? ''}';
  if (srcId.isEmpty) return null;
  for (final r in store.records) {
    if (r.id == srcId) return r;
  }
  return null;
}

/// 编辑 RC 积分入账账单：改的是原消费单的「实际到账积分」。
/// 改少的部分会自动退回「未到账 RC」（setRcArrivedPoints 内部已处理）。
/// 返回是否成功修改。
Future<bool> editRcCreditPoints(
  BuildContext context, {
  required AppController controller,
  required Record credit,
  VoidCallback? onDone,
}) async {
  final store = controller.store!;
  final src = rcCreditSource(store, credit);
  if (src == null) {
    showAppToast(context, '找不到对应的消费账单', ok: false);
    return false;
  }
  final v = await appAskNumber(
    context,
    title: '实际到账积分（分）',
    initial: credit.amount.toDouble(),
    prefix: '',
  );
  if (v == null || v < 0) return false;
  if (!context.mounted) return false;
  if (!store.setRcArrivedPoints(src.id, v)) {
    showAppToast(context, '修改失败', ok: false);
    return false;
  }
  controller.commit();
  onDone?.call();
  showAppToast(
      context, v <= 0 ? '已退回未到账' : '已改为 ${fmtMoney(v, decimals: 0)} 分');
  return true;
}

/// 删除 RC 积分入账账单：把该笔已到账积分全部退回「未到账 RC」，
/// 展示账单随之清空。原消费账单不受影响，仍可在 Reward+ 重新登记到账。
/// 返回是否成功删除。
Future<bool> deleteRcCreditBill(
  BuildContext context, {
  required AppController controller,
  required Record credit,
  VoidCallback? onDone,
}) async {
  final store = controller.store!;
  final ok = await askConfirm(
    context,
    '删除这笔 RC 积分入账？',
    '删除后积分退回「未到账 RC」，可在 Reward+ 重新登记；原消费账单不受影响。',
    okText: '删除',
  );
  if (ok != true) return false;
  if (!context.mounted) return false;
  final src = rcCreditSource(store, credit);
  // 有源单：把已到账积分归零（差额自动回到未到账）；异常数据无源单则直接删展示账单。
  final done = src != null
      ? store.setRcArrivedPoints(src.id, 0)
      : store.deleteRecord(credit.id);
  controller.commit();
  onDone?.call();
  showAppToast(context, done ? '已删除，积分退回未到账' : '删除失败', ok: done);
  return done;
}
