# moonsql

[![CI](https://github.com/uiwcvb/moonsql/actions/workflows/ci.yml/badge.svg)](https://github.com/uiwcvb/moonsql/actions/workflows/ci.yml)
[![Mooncakes](https://img.shields.io/badge/mooncakes-moonsql-orange)](https://mooncakes.io/docs/uiwcvb/moonsql)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)

![moonsql REPL demo](docs/demo.svg)

`moonsql` 是一个纯 MoonBit、零 FFI 的嵌入式关系型 SQL 引擎。核心执行器与 B+Tree 可编译到 WebAssembly；当前 `0.1.1` 同时提供内存执行路径、4096B 页式单文件持久化和原生交互式 REPL。

> 状态说明：解析、类型检查、全语句执行、逻辑 B+Tree 和 `open/close` 二进制页恢复已实现。单文件由 4096B superblock、catalog/schema 页、B+Tree leaf/internal 页组成；每页带 32 位校验和。flush 先写并完整解码校验 `.tmp`，保留上一有效 `.bak`，启动时可从有效代恢复，避免损坏文件静默覆盖全部数据。当前没有 WAL/事务或 fsync 保证，进程在 flush 前崩溃仍可能丢失本次会话。单条多行 INSERT 与 UPDATE 在校验失败时不会留下部分修改。原生 CLI 直接读取 stdin，并提供计划、统计、页目录、恢复来源和完整性诊断。

## 快速上手

```bash
moon check
moon test
moon run src/main --target native -- --file my-database.mdb
moon run src/main --target native -- --file my-database.mdb --execute "SELECT * FROM users;"
moon run src/main --target native -- --file my-database.mdb --json --execute "SELECT * FROM users;"
moon run src/main --target native -- --file my-database.mdb --read examples/quickstart.sql
```

库 API：

```moonbit
let db = @lib.open(":memory:")
let _ = db.execute("CREATE TABLE IF NOT EXISTS users (id INTEGER, name TEXT, score REAL)")
let _ = db.execute("INSERT INTO users (name, id, score) VALUES ('Ada', 1, 9), ('Bob', 2, 7.5)")
let result = db.execute("SELECT name FROM users WHERE score >= 8 ORDER BY name LIMIT 10")
let safe = db.execute_params(
  "SELECT name FROM users WHERE score >= ? AND name <> ?",
  [Real(8.0), Text("untrusted input")],
).unwrap()
let prepared = db.prepare(
  "SELECT name FROM users WHERE score >= ? LIMIT ?",
).unwrap()
let repeated = db.execute_prepared(
  prepared,
  [Real(8.0), Integer(10L)],
).unwrap()
let migration = db.execute_batch(
  "-- setup\nCREATE TABLE audit (id INTEGER); INSERT INTO audit VALUES (1);",
).unwrap()
let image = db.snapshot().unwrap() // portable 4096B page image for a WASM host
db.flush().unwrap()                // explicit native write boundary
db.close_checked().unwrap()        // report the final write result
```

`execute` 返回 `Result[QueryResult, SqlError]`；包括残缺 SQL、未知谓词列、不可比较类型在内的错误均返回一基行号和列号，不以 panic 代替诊断。`Value` 是 `Integer(Int64) | Text(String) | Real(Double) | Null`，唯一隐式转换是 `INTEGER -> REAL`。列默认允许 `NULL`，也可声明 `NOT NULL`、`UNIQUE` 和类型安全的字面量 `DEFAULT`。UNIQUE 在整条 INSERT/UPDATE/ADD COLUMN 提交前验证，冲突不会产生半写入；与 SQL 一致，多个 NULL 不冲突。普通比较（包括 `= NULL`）产生 unknown，WHERE 将其视为不匹配。应用应使用 `IS NULL` / `IS NOT NULL` 查询空值。

应用代码应使用 `execute_params(sql, values)` 绑定 `?` 参数，避免拼接不可信值；重复执行同一 SQL 形状时可用 `prepare` + `execute_prepared` 复用引号/占位符扫描计划。`execute_batch` 和 REPL `.read FILE.sql` 支持带 `--` 注释的迁移脚本，并正确忽略注释或字符串内的分号；批处理按序执行但不是事务。参数详见[参数绑定契约](docs/parameters.md)，脚本语义见[批处理文档](docs/sql-scripts.md)。

## 支持语法

| 功能 | 示例 |
|---|---|
| CREATE TABLE | `CREATE TABLE [IF NOT EXISTS] t (id INTEGER, name TEXT, score REAL)` |
| 列约束 | `id INTEGER NOT NULL UNIQUE`、`state TEXT NOT NULL DEFAULT 'queued'`；UNIQUE 允许多个 NULL，named INSERT 省略列时应用默认值 |
| ALTER TABLE | `ADD [COLUMN]`、`DROP [COLUMN]`、`RENAME COLUMN old TO new`、`RENAME TO new_table`；校验后原子改写 |
| INSERT | `INSERT INTO t [(name,id)] VALUES ('a',1), ('b',2)`；省略列使用 `DEFAULT`，否则填 `NULL` |
| SELECT | `SELECT * FROM t` / `SELECT id AS item_id,name AS label FROM t` / `SELECT DISTINCT name FROM t` |
| 标量聚合 | `COUNT(*) AS total`、`COUNT(col)`、`SUM/AVG/MIN/MAX(col)`；可组合并提供稳定结果别名 |
| UPDATE | `UPDATE t SET name='x' WHERE id=1` |
| DELETE | `DELETE FROM t WHERE id<>1` |
| DROP TABLE | `DROP TABLE [IF EXISTS] t` |
| WHERE | `= <> < > <= >= BETWEEN NOT BETWEEN IN NOT IN LIKE NOT LIKE IS NULL IS NOT NULL AND OR NOT`，范围/值列表、`%/_` 通配符、括号、AND 优先于 OR，支持 `?` 参数 |
| 排序分页 | `ORDER BY team ASC, score DESC, id ASC LIMIT 10 OFFSET 20`（支持投影别名、每键独立方向、稳定并列顺序） |
| 脚本 | `-- line comment`、多语句 `execute_batch`、REPL `.read FILE.sql` |

## 架构

```mermaid
flowchart LR
  SQL["SQL text"] --> Lexer["Lexer + source positions"]
  Lexer --> Parser["Recursive-descent parser"]
  Parser --> AST["Typed statement AST"]
  AST --> Executor["Type check + executor"]
  Executor --> Tree["B+Tree row store"]
  Tree --> Pager["4096B pager boundary"]
  Pager --> Pages["4096B superblock/catalog/leaf/internal pages"]
  Pages --> Recovery["open/open_snapshot decode"]
  Pager --> Snapshot["snapshot for WASM host storage"]
```

叶节点保存 `(rowid, row)`；内节点保存分隔键和子页。节点满 32 个逻辑项时分裂。`serialize` 以 `MOONSQL1` 魔数开始，pager 负责打包为 4096B 页。`snapshot/open_snapshot` 让 WASM/浏览器宿主把同一页映像保存到 IndexedDB 等宿主存储。更完整的设计见 [docs/architecture.md](docs/architecture.md)、[docs/file-format.md](docs/file-format.md) 和[项目边界对比](docs/comparison.md)。本实现没有复制或移植 SQLite 代码。

## REPL 点命令设计

`Connection::run_line` 支持 `.tables`、`.schema TABLE`、`.read FILE.sql`、`.ast SQL`、`.plan SQL`、`.stats`、`.integrity`、`.pages`、`.recovery`、`.save`、`.dump`、`.version`、`.help`、`.quit` 与 `.exit`。`.read` 通过同一个 comment-aware 批处理管线执行脚本；`.save` 显式刷新当前文件。`close_checked` 让应用接收最终写错误，兼容用的 `close` 仍是 best-effort。`src/main` 使用 `moonbitlang/async/stdio` 提供真正的 native stdin REPL；多行 SQL 保留原始换行，字符串或注释内分号不会提前执行，未完成 SQL 也不会被点命令静默丢弃。`--file PATH` 指定数据库文件（默认 `moonsql.mdb`）。自动化任务可用 `--execute/-e SQL` 执行一个或多个语句，或用 `--read FILE.sql` 运行 comment-aware 脚本并在刷新/关闭后退出；追加 `--json` 会输出稳定的 `columns + row arrays` JSON，保留 NULL/数值类型且不会因重复投影列名丢失数据。解析、执行或最终写盘失败均返回非零状态。`--version` 与 `--help` 打印信息后退出。

## Roadmap

- [x] 单文件二进制页：superblock/catalog/schema/leaf/internal page
- [ ] 原子临时文件替换与显式 fsync
- [x] 校验临时代、上一代备份与启动恢复（`.tmp/.bak`）
- [x] Native stdin REPL 与 `.tables/.schema/.ast/.version/.help/.quit`
- [x] 页校验和（format v3，向后读取 v2）与崩溃/损坏恢复测试
- [x] CLI `--file/--version/--help`
- [x] 单语句 INSERT/UPDATE 错误原子性与诊断点命令
- [x] 可移植 `snapshot/open_snapshot` 与显式 `flush/.save`
- [x] 类型安全的 positional `?` 参数绑定
- [x] 可复用 `PreparedStatement` 绑定计划与准备期语法检查
- [x] `--` 注释、`execute_batch`、多语句 REPL 与 `.read FILE.sql`
- [x] SQL 三值逻辑及 `IS NULL` / `IS NOT NULL` 空值谓词
- [x] 非交互 `--execute` / `--read` 自动化 CLI 与失败状态码
- [x] 公共 `QueryResult` JSON 传输与 CLI `--json` 机器输出
- [x] NULL-aware `COUNT(*)/COUNT(col)/SUM/AVG/MIN/MAX` 标量聚合、类型检查与溢出诊断
- [x] `SELECT DISTINCT` 全行/列投影、NULL 去重及排序后分页
- [x] Unicode-scalar、大小写敏感的 `LIKE` / `NOT LIKE` 与 `%/_` 通配符
- [x] 支持参数的 `IN` / `NOT IN` 值列表及 SQL NULL 三值逻辑
- [x] 支持数值/TEXT `BETWEEN` / `NOT BETWEEN`，含边界与 NULL 短路语义
- [x] 多列 `ORDER BY`，每列独立 ASC/DESC，稳定并列顺序及 NULL/Unicode 语义
- [x] `ALTER TABLE ... ADD [COLUMN]` 模式演进、旧行 NULL 回填及页快照持久化
- [x] `ALTER TABLE ... DROP [COLUMN]` 原子列移除、末列保护及页快照持久化
- [x] 普通列/标量聚合 `AS` 结果别名及 `ORDER BY` 别名解析
- [x] `ALTER TABLE ... RENAME [COLUMN]` 表/列重命名及持久化迁移
- [x] `NOT NULL` 与类型安全字面量 `DEFAULT`，含原子 INSERT/UPDATE/ADD COLUMN 和 v2→v3 格式兼容
- [x] 列级 `UNIQUE`，含批内/存量/UPDATE/回填冲突原子性、NULL 语义和 v3 持久化
- [ ] 事务/WAL（预留升级路径）
- [ ] JOIN、GROUP BY、子查询、CREATE INDEX、外键、并发

明确不在 MVP：JOIN、GROUP BY、子查询、事务、CREATE INDEX、外键和并发。

## 测试与发布

362 个命名测试覆盖 lexer、parser、畸形 SQL、幂等 DDL、NOT NULL/DEFAULT/UNIQUE 约束及冲突原子性、`ALTER TABLE ADD/DROP/RENAME` 模式演进、投影/聚合/ORDER BY 别名、列清单 INSERT、NULL-aware 单/多标量聚合与整数溢出、`SELECT DISTINCT`、Unicode TEXT 字典序、多列稳定排序、LIKE、IN 与 BETWEEN、注释和批处理、负数与 Int64 边界、比较类型、NULL 三值逻辑与空值谓词、全语句执行、参数安全与准备语句复用、外部包 API 契约、CLI 自动化参数、JSON 机器传输、v2/v3 页格式、临时/备份代恢复、错误原子性、多层 B+Tree、1 万行 SQL 生命周期、格式校验、页校验和、快照恢复、检查式关闭与损坏拒绝；另有三个 native release 基准。完整本地验收表见 [docs/acceptance.md](docs/acceptance.md)，性能工作负载与本机参考值见 [docs/benchmarks.md](docs/benchmarks.md)。发布前：

```bash
moon fmt --check
moon check --target all --deny-warn --warn-list +73
moon test --target all --deny-warn
moon bench --build-only --target all --deny-warn
moon info --target all
moon package --list
moon publish
```

`moon publish` 需要 mooncakes.io 登录，因此 CI 不执行发布。公开仓库创建与徽章 URL 也应在仓库创建后确认。
