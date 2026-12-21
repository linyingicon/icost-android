import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/reminders/domain/entities/todo.dart';

Store _store() => Store(IcostState({
      'ledger': '默认账本',
      'accounts': <dynamic>[],
      'categories': <dynamic>[],
      'records': <dynamic>[],
      'ledgers': [
        {'id': '默认账本', 'name': '默认账本'},
      ],
    }));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('待办清单', () {
    test('新增 / 更新 / 删除', () {
      final s = _store();
      s.addTodo(
          {'id': 't1', 'title': '交房租', 'due': '2026-12-10', 'amount': 2000});
      expect(s.todos.length, 1);
      expect(s.todos.first.title, '交房租');

      s.updateTodo('t1', {'title': '交房租(改)', 'done': true});
      expect(s.todos.first.title, '交房租(改)');
      expect(s.todos.first.done, isTrue);

      s.removeTodo('t1');
      expect(s.todos, isEmpty);
    });

    test('切换完成会记录 doneAt 并可撤销', () {
      final s = _store();
      s.addTodo({'id': 't1', 'title': '还款', 'due': ''});
      s.toggleTodo('t1', today: '2026-12-05');
      expect(s.todos.first.done, isTrue);
      expect(s.todos.first.doneAt, '2026-12-05');
      s.toggleTodo('t1', today: '2026-12-06');
      expect(s.todos.first.done, isFalse);
      expect(s.todos.first.doneAt, '');
    });

    test('排序：未完成在前，到期早在前，无日期垫底', () {
      final s = _store();
      s.addTodo(
          {'id': 'a', 'title': '无日期', 'due': '', 'createdAt': '2026-01-01'});
      s.addTodo({
        'id': 'b',
        'title': '晚到期',
        'due': '2026-12-20',
        'createdAt': '2026-01-01'
      });
      s.addTodo({
        'id': 'c',
        'title': '早到期',
        'due': '2026-12-06',
        'createdAt': '2026-01-01'
      });
      s.addTodo({
        'id': 'd',
        'title': '已完成',
        'due': '2026-12-01',
        'createdAt': '2026-01-01',
        'done': true
      });
      expect(s.sortedTodos().map((t) => t.id).toList(), ['c', 'b', 'a', 'd']);
    });

    test('状态判定：逾期 / 今天 / 未来 / 无日期 / 已完成', () {
      final today = '2026-12-05';
      expect(
          TodoStatus.of(TodoItem({'due': '2026-12-04', 'done': false}),
              today: today),
          TodoStatus.overdue);
      expect(
          TodoStatus.of(TodoItem({'due': '2026-12-05', 'done': false}),
              today: today),
          TodoStatus.due);
      expect(
          TodoStatus.of(TodoItem({'due': '2026-12-09', 'done': false}),
              today: today),
          TodoStatus.future);
      expect(TodoStatus.of(TodoItem({'due': '', 'done': false}), today: today),
          TodoStatus.none);
      expect(
          TodoStatus.of(TodoItem({'due': '2026-12-04', 'done': true}),
              today: today),
          TodoStatus.none);
    });

    test('dayKey 无 UTC 偏移', () {
      expect(todoDayKey(DateTime(2026, 12, 5, 23, 30)), '2026-12-05');
    });

    test('完成度汇总：完成率 / 待完成 / 今日到期 / 逾期', () {
      final today = '2026-12-05';
      final sum = summarizeTodos([
        TodoItem({'done': true}),
        TodoItem({'done': true}),
        TodoItem({'due': '2026-12-05', 'done': false}), // 今日到期
        TodoItem({'due': '2026-12-04', 'done': false}), // 逾期
        TodoItem({'due': '2026-12-20', 'done': false}), // 未来
        TodoItem({'due': '2026-12-03', 'done': true}), // 已完成（逾期日但已完成，不计逾期）
      ], today: today);
      expect(sum.total, 6);
      expect(sum.done, 3);
      expect(sum.open, 3);
      expect(sum.dueToday, 1);
      expect(sum.overdue, 1);
      expect(sum.progress, closeTo(0.5, 0.0001));
    });

    test('完成度汇总：空清单完成率为 0，不除零', () {
      final sum = summarizeTodos(<TodoItem>[], today: '2026-12-05');
      expect(sum.total, 0);
      expect(sum.progress, 0);
    });

    test('remind 默认开启，显式 false 关闭', () {
      final s = _store();
      s.addTodo({'id': 't1', 'title': 'a'});
      s.addTodo({'id': 't2', 'title': 'b', 'remind': false});
      expect(s.todos.first.remind, isTrue);
      expect(s.todos.last.remind, isFalse);
    });

    test('数据随 state.toJson 序列化（备份同步零改动）', () {
      final s = _store();
      s.addTodo({'id': 't1', 'title': '交房租', 'due': '2026-12-10'});
      final json = s.state.toJson();
      expect(json['todos'], isA<List>());
      expect((json['todos'] as List).first['title'], '交房租');
    });
  });

  group('待办到期提醒（每天一次）', () {
    AppController _controllerWith(List<Map<String, dynamic>> todos) {
      final c = AppController();
      c.replaceState(IcostState({
        'ledger': '默认账本',
        'accounts': <dynamic>[],
        'categories': <dynamic>[],
        'records': <dynamic>[],
        'ledgers': [
          {'id': '默认账本', 'name': '默认账本'},
        ],
        'todos': todos,
      }));
      return c;
    }

    test('当天到期时写入提醒标记，同一天不再重复', () async {
      final c = _controllerWith([
        {'id': 't1', 'title': '交房租', 'due': '2026-12-05'},
      ]);
      await c.checkTodoReminderOncePerDay(today: '2026-12-05');
      expect(c.state!.settings.raw['lastTodoAlertDay'], '2026-12-05');

      // 换一天到期项仍在，标记会更新为新的一天
      await c.checkTodoReminderOncePerDay(today: '2026-12-06');
      expect(c.state!.settings.raw['lastTodoAlertDay'], '2026-12-06');
    });

    test('没有到期 / 逾期项时不写提醒标记', () async {
      final c = _controllerWith([
        {'id': 't1', 'title': '未来待办', 'due': '2026-12-20'},
      ]);
      await c.checkTodoReminderOncePerDay(today: '2026-12-05');
      expect(c.state!.settings.raw['lastTodoAlertDay'], isNull);
    });

    test('关闭提醒的待办不触发提醒', () async {
      final c = _controllerWith([
        {'id': 't1', 'title': '不提醒', 'due': '2026-12-05', 'remind': false},
      ]);
      await c.checkTodoReminderOncePerDay(today: '2026-12-05');
      expect(c.state!.settings.raw['lastTodoAlertDay'], isNull);
    });

    test('已完成的到期项不触发提醒', () async {
      final c = _controllerWith([
        {'id': 't1', 'title': '已完成', 'due': '2026-12-05', 'done': true},
      ]);
      await c.checkTodoReminderOncePerDay(today: '2026-12-05');
      expect(c.state!.settings.raw['lastTodoAlertDay'], isNull);
    });
  });
}
