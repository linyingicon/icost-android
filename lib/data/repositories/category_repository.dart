import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/repositories/repository.dart';

/// 分类的数据访问抽象（P1-02）。
class CategoryRepository extends Repository {
  CategoryRepository(super.storeProvider)
      : super(errorCode: AppErrorCode.database);

  List<Category> list() =>
      guard('category.list', () => List<Category>.from(store.state.categories));

  Category? byId(String? id) =>
      guard('category.byId', () => store.category(id));

  Category? create(
          {required String name,
          String? parentId,
          String? type,
          String? color}) =>
      guard(
        'category.create',
        () => store.addCategory(
            name: name, parentId: parentId, type: type, color: color),
      );

  bool update(String id, {String? name, String? icon, String? color}) => guard(
      'category.update',
      () => store.updateCategory(id, name: name, icon: icon, color: color));

  bool rename(String id, String name) =>
      guard('category.rename', () => store.renameCategory(id, name));

  bool promote(String id) =>
      guard('category.promote', () => store.promoteCategory(id));

  bool demote(String id, String parentId) =>
      guard('category.demote', () => store.demoteCategory(id, parentId));

  bool move(String id, int dir) =>
      guard('category.move', () => store.moveCategory(id, dir));

  bool reorderTo(String id, int newIndex) =>
      guard('category.reorderTo', () => store.reorderCategoryTo(id, newIndex));

  int migrate(String fromId, String toId) =>
      guard('category.migrate', () => store.migrateCategory(fromId, toId));

  void setColor(String id, String color, {bool includeKids = true}) => guard(
      'category.setColor',
      () => store.setCategoryColor(id, color, includeKids: includeKids));

  bool delete(String id) =>
      guard('category.delete', () => store.deleteCategory(id));
}
