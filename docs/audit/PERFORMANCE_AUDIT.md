# 有数 App 性能审计报告

- 版本：v1.5.17+190
- 测试环境：Linux 沙箱、`flutter test`（Dart VM debug/JIT，非 AOT、非真机）；所有压力数据为独立测试库与模拟账单，不接触用户真实账本。
- 指标说明：耗时为单次操作 `Stopwatch` 毫秒；内存为 `ProcessInfo.currentRss`（进程常驻内存，含测试框架占用，仅作趋势参考）。

## 1. 10,000 / 50,000 / 100,000 条基准（本轮复测）

测试文件：`test/performance/large_ledger_benchmark_test.dart`（每个规模一条用例，全部通过）。

| 操作 | 10k | 50k | 100k |
|---|---:|---:|---:|
| 生成模拟数据 | 27ms | 79ms | 149ms |
| Store 首次建索引 | 27ms | 61ms | 87ms |
| 连续 20 次取索引（缓存命中） | 0ms | 0ms | 0ms |
| 按月取记录 | 7ms | 48ms | 178ms |
| 月度预算统计 | 9ms | 51ms | 189ms |
| 全量收支汇总 | 9ms | 28ms | 45ms |
| 搜索（“午餐”） | 17ms | 35ms | 52ms |
| 新增一笔 | 7ms | 2ms | 1ms |
| 修改一笔 | 11ms | 23ms | 23ms |
| 删除一笔 | 3ms | 11ms | 18ms |
| 保存（编码+压缩+AES+写盘，后台 isolate） | 243ms | 785ms | 1469ms |
| 启动读取（读盘+解密+解析，后台 isolate） | 177ms | 701ms | 1408ms |

内存（RSS，进程累计峰值参考）：
- 10k：约 163MB → 保存后 192MB / 读取后 207MB
- 50k：约 196MB → 保存后 294MB / 读取后 303MB
- 100k：约 250MB → 保存后 421MB / 读取后 443MB（上一版 451MB，移除 `_payload` 常驻明文后略降）

## 2. 本轮优化与前后对比（100k 条）

上一版（v1.5.16+189）基线：连续 20 次取索引 342ms；月度预算 221ms；全量汇总 79ms；搜索 71ms；保存 1698ms；读取 1600ms；RSS 峰值 451MB。

本轮修复：
1. `Store.index` 改为 O(1) 快路径（列表引用/长度 + 账本名匹配）+ 显式 `markRecordsChanged()` 版本失效；补齐记录/到账/AA/RC/账本/分类/迁移/详情页写路径；
2. `SqliteStateStore._payload` 常驻整份明文 JSON 字段删除（改 `bool _hasPayload`），降低读取后常驻内存；
3. 100k 20 次取索引 **342ms → 0ms**；月度预算统计 221ms→189ms；全量汇总 79ms→45ms；搜索 71ms→52ms；保存 1698ms→1469ms；读取 1600ms→1408ms；
4. 4 项初始化/迁移循环中的逐条缓存失效改为批量一次失效，避免 O(n²) 重建。

## 3. 页面/启动相关

- 启动/打开大型数据均在 `compute` isolate 执行：`decodeAndParseSealedStateInBackground`、`parseIcostStateText`、`runBootMigrations`、`encodeAndSealStateInBackground`；主线程仅做存储读写与 state 装配。
- 启动看门狗（12s）与硬超时（`AppConfig.loadHardTimeout`）兜底只读空状态，不落盘，避免卡死与覆盖原数据。
- `SqliteStateStore` 启动只查元数据，不预解密快照；`_warmLegacyMeta` 后台懒扫描一次。
- 账单列表新增增量分页：每页 200 笔，底部「加载更多（已显示 X/Y 笔）」按页追加；切换月份/搜索/清除筛选重置分页；避免 10 万条同月时一次构建全部日期分组与行 Widget（`test/widget/records/bills_pagination_test.dart` 覆盖）。
- 搜索仍为全量线性扫描 + 字符串 contains（100k 约 52ms，输入防抖 150ms）。

## 4. 状态结论

| 项 | 状态 | 说明 |
|---|---|---|
| 大账本后台编码/加密 | PASS | 所有保存/读取/迁移重活均在 isolate；禁止主线程回退已落实 |
| 10k/50k/100k 可操作性 | PASS（主机） | 操作耗时见上表；100k 月度统计约 189ms，可感知但可用 |
| 100k 低内存设备 | NOT_VERIFIED | 主机 RSS 最高约 443MB，无真机低内存验证 |
| 分页 | PASS（列表层） | 账单页每页 200 笔增量加载；无 SQL 分页（整包加密架构不适用） |
| 统计 SQL 聚合 | 不采用 | 架构决策：整包密文 + 内存索引；v4 已移除无用的空投影表，不再保留半成品 SQL 层 |
| 缓存策略 | PASS | `RecordIndex` 命中 O(1) 快路径 + 写路径显式失效；`_payload` 已移除 |
| 大 JSON 主线程处理 | PASS | 保存/读取/迁移/导出/解析均走 isolate（Web 端 localStorage 同步读写除外，仅 Web） |
