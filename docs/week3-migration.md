# V0.4 数据库迁移方案

## 原则

- 继续使用现有 SQLite 数据库，不重建、不删除用户、课程、班级、作业、讲题历史、Agent 快照和旧后测记录。
- 新表用 `CREATE TABLE IF NOT EXISTS` 创建；旧表新增列由 Python 先检查 `PRAGMA table_info` 再 `ALTER TABLE ADD COLUMN`，重复启动幂等。
- 迁移在 Flask `create_app()` 初始化数据库时自动执行，业务升级不需要手工跑 SQL。
- 旧后测成绩只做加法回填：每题默认分值 1，旧题知识点取作业级 `knowledge_point_id`，旧作答时间取原测验完成时间。
- 失败时事务回滚；建议升级前仍做一次文件备份：复制 `backend/instance/*.sqlite3`，如使用手写板附件，同时复制同名 `.sqlite3.board-files` 目录。

## 新增表（`backend/week3.sql`）

| 表 | 用途 |
| --- | --- |
| `pretest_questions` | 前测题目：题干、选项、正确答案、知识点、认知维度、分值 |
| `pretest_attempts` | 学生前测开始/完成、总分、得分、百分制、认知等级与基础水平 |
| `pretest_answers` | 逐题前测作答、是否正确、得分、作答时间 |
| `cognitive_profiles` | 完成后的不可变认知档案：总分、三认知维度分、等级、薄弱知识点、测验时间 |
| `teaching_experiments` | 跨作业教学实验实体：作业、标题、状态、计划/实际开始结束时间 |
| `teaching_experiment_participants` | 实验参与者、分组、参与者开始/结束时间；`group_code` 预留 `ai_assisted`、`delayed` |

前测四张表与旧后测 `quiz_questions`/`quiz_attempts`/`quiz_answers` 完全独立，不共享记录。

## 旧表增量列（`backend/migrations.py`）

| 表 | 新列 | 回填 |
| --- | --- | --- |
| `quiz_questions` | `knowledge_point TEXT` | 从 `assignments.knowledge_point_id` 回填 |
| `quiz_questions` | `dimension TEXT` | 旧题为 `NULL` |
| `quiz_questions` | `points INTEGER NOT NULL DEFAULT 1` | 旧题均按 1 分 |
| `quiz_attempts` | `total_points INTEGER`、`score_points INTEGER`、`score_percent REAL` | 仅对已完成旧测验按旧答案和题目分值回填 |
| `quiz_answers` | `answered_at TEXT` | 取所属测验的 `completed_at` |

## 验证方式

```powershell
cd backend
.\.venv\Scripts\python.exe -m unittest discover -s tests -v
```

其中 `tests/test_week3.py` 的 `test_legacy_database_migration_is_additive_and_idempotent` 会创建一个只含旧表和旧测验数据的数据库，启动两次应用并检查：

- 旧课程/账号/测验记录仍存在；
- 新列已添加且回填值正确；
- 前测表为空但已创建；
- `PRAGMA foreign_key_check` 为空。

真实 HTTP 联调脚本 `smoke_week3.py` 还会在服务重启后再次读取学习报告和实验状态，验证数据持久化。

## 回滚

迁移只增不删。如需回退到旧代码，旧代码读取原表原有列仍可工作；新增表和增量列可以保留，不影响旧版本。不要为了回退而删除 SQLite 文件。若需要彻底清理，先备份再手工删除新增表和列（SQLite 的删除列需要重建表，V0.4 不提供自动回滚脚本）。
