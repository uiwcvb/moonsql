# moonsql 项目申报书

- 仓库：https://github.com/uiwcvb/moonsql
- 定位：纯 MoonBit、可编译到 WebAssembly 的嵌入式关系型 SQL 引擎。
- 场景：教学数据库、浏览器数据实验、MoonBit 应用内的轻量结构化存储。
- 原创性：自主实现 lexer、递归下降 parser、执行器、B+Tree 与 4096B 页格式；不复制 SQLite 源码。
- 已有基础：SQL MVP、类型检查、内存执行、原生 REPL、点命令和文档。
- 本阶段新增：checksummed 单文件持久化、含 NOT NULL/DEFAULT/UNIQUE 元数据且向后读取 v2 的 format v3、catalog/schema/leaf/internal 页、校验临时代/上一代备份与显式恢复来源、损坏检测、语句错误原子性、幂等建删表与列清单 INSERT、查询计划与完整性诊断、参数/准备语句、SQL 脚本、`IS NULL`、`SELECT DISTINCT`、可组合的 NULL-aware 标量聚合族、非交互自动化与 JSON CLI，以及供 WASM 宿主存储的页快照 API。
- 核心语法：CREATE/ALTER ADD/DROP/RENAME TABLE/COLUMN/INSERT/SELECT/UPDATE/DELETE/DROP，含 BETWEEN/IN/LIKE/NULL 的 WHERE 布尔表达式，DISTINCT，普通列与标量聚合 `AS` 别名，多列/别名 ORDER BY，LIMIT/OFFSET。
- 类型：INTEGER/TEXT/REAL/NULL，仅允许 INTEGER 到 REAL 的隐式转换；列可声明 NOT NULL、UNIQUE 与同类型字面量 DEFAULT。
- 技术路线：SQL 文本 → 带位置 token → AST → 模式/类型检查 → 执行器 → B+Tree → pager → native 文件或 WASM 宿主页快照。
- 质量目标：全稳定后端 check/test、警告视为错误、真实 native CLI、1 万行往返与腐坏文件测试。
- 交付物：MoonBit 库、native REPL、`--execute/--read` 自动化工具、公开仓库、Apache-2.0、CI、架构/格式/验收文档、mooncakes 包。
- 明确不做：事务/WAL、JOIN、GROUP BY、子查询、索引、外键、并发。
