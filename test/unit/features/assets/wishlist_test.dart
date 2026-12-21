import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/assets/domain/entities/wishlist.dart';

Store _store() => Store(IcostState.fromJson({
      'version': 1,
      'accounts': [],
      'categories': [],
      'records': [],
    }));

void main() {
  group('愿望清单', () {
    test('增删改查与状态流转', () {
      final s = _store();
      s.addWish({
        'id': 'w1',
        'title': '相机',
        'amount': 5000,
        'priority': 'high',
        'status': 'want',
        'createdAt': '2026-01-01',
      });
      expect(s.wishes.length, 1);
      expect(s.wishes.first.title, '相机');
      s.updateWish('w1', {'amount': 4500});
      expect(s.wishes.first.amount, 4500);
      s.setWishStatus('w1', 'bought', today: '2026-12-05');
      expect(s.wishes.first.isBought, isTrue);
      expect(s.wishes.first.doneAt, '2026-12-05');
      s.removeWish('w1');
      expect(s.wishes, isEmpty);
    });

    test('排序：想要在前，高优先级/大金额靠前，已购放弃垫底', () {
      final s = _store();
      s.addWish({
        'id': 'b',
        'title': '已购',
        'amount': 9999,
        'priority': 'high',
        'status': 'bought',
        'createdAt': '1'
      });
      s.addWish({
        'id': 'l',
        'title': '低',
        'amount': 100,
        'priority': 'low',
        'status': 'want',
        'createdAt': '2'
      });
      s.addWish({
        'id': 'h',
        'title': '高',
        'amount': 200,
        'priority': 'high',
        'status': 'want',
        'createdAt': '3'
      });
      s.addWish({
        'id': 'd',
        'title': '放弃',
        'amount': 50,
        'priority': 'mid',
        'status': 'dropped',
        'createdAt': '4'
      });
      expect(s.sortedWishes().map((w) => w.id).toList(), ['h', 'l', 'b', 'd']);
    });

    test('汇总：总金额 / 已购 / 待实现 / 实现率', () {
      final s = _store();
      s.addWish({
        'id': '1',
        'title': 'A',
        'amount': 1000,
        'status': 'bought',
        'priority': 'mid'
      });
      s.addWish({
        'id': '2',
        'title': 'B',
        'amount': 500,
        'status': 'want',
        'priority': 'mid'
      });
      s.addWish({
        'id': '3',
        'title': 'C',
        'amount': 200,
        'status': 'dropped',
        'priority': 'mid'
      });
      final sum = summarizeWishes(s.wishes);
      expect(sum.total, 1700);
      expect(sum.boughtAmount, 1000);
      expect(sum.wantAmount, 500);
      expect(sum.boughtCount, 1);
      expect(sum.wantCount, 1);
      expect(sum.progress, closeTo(1000 / 1700, 1e-9));
    });

    test('空清单安全', () {
      final sum = summarizeWishes([]);
      expect(sum.total, 0);
      expect(sum.progress, 0);
    });

    test('数据随 toJson 序列化（备份同步零改动）', () {
      final s = _store();
      s.addWish({'id': 'w1', 'title': '相机', 'amount': 5000, 'status': 'want'});
      final json = s.state.toJson();
      expect(json['wishlist'], isA<List>());
      expect((json['wishlist'] as List).first['title'], '相机');
    });

    test('标记已购生成支出账单并扣减账户余额，愿望关联账单', () {
      final s = Store(IcostState.fromJson({
        'version': 1,
        'accounts': [
          {
            'id': 'a1',
            'name': '支付宝',
            'type': 'recharge',
            'balance': 10000,
            'currency': 'CNY'
          },
        ],
        'categories': [],
        'records': [],
      }));
      s.addWish({'id': 'w1', 'title': '相机', 'amount': 5000, 'status': 'want'});
      final rec = s.markWishBoughtWithRecord(
          wishId: 'w1', accountId: 'a1', amount: 4500, date: '2026-12-06');

      expect(rec, isNotNull);
      expect(rec!.type, 'expense');
      expect(rec.amount, 4500);
      expect(rec.catId, 'shopping');
      expect(rec.note, '愿望清单：相机');
      // 余额被真实扣减
      expect(s.account('a1')!.balance, 5500);
      // 愿望状态 + 关联字段
      final w = s.wishes.first;
      expect(w.isBought, isTrue);
      expect(w.recordId, rec.id);
      expect(w.boughtAmount, 4500);
      expect(w.boughtAccountId, 'a1');
    });

    test('移回想要时清除记账关联但不删除账单', () {
      final s = Store(IcostState.fromJson({
        'version': 1,
        'accounts': [
          {
            'id': 'a1',
            'name': '支付宝',
            'type': 'recharge',
            'balance': 10000,
            'currency': 'CNY'
          },
        ],
        'categories': [],
        'records': [],
      }));
      s.addWish({'id': 'w1', 'title': '相机', 'amount': 5000, 'status': 'want'});
      final rec = s.markWishBoughtWithRecord(
          wishId: 'w1', accountId: 'a1', amount: 4500);
      final recordCount = s.state.raw['records'].length;

      s.setWishStatus('w1', 'want');
      final w = s.wishes.first;
      expect(w.isWant, isTrue);
      expect(w.recordId, isEmpty);
      expect(w.boughtAmount, 0);
      // 账单仍在
      expect(s.state.raw['records'].length, recordCount);
      expect(rec, isNotNull);
    });

    test('无效金额或不存在愿望不生成账单、不改状态', () {
      final s = _store();
      s.addWish({'id': 'w1', 'title': '相机', 'amount': 5000, 'status': 'want'});
      expect(
          s.markWishBoughtWithRecord(wishId: 'w1', accountId: 'a1', amount: 0),
          isNull);
      expect(
          s.markWishBoughtWithRecord(
              wishId: 'not-exist', accountId: 'a1', amount: 100),
          isNull);
      expect(s.wishes.first.isWant, isTrue);
      expect(s.state.raw['records'], isEmpty);
    });
  });
}
