# V0.4 真实联调记录

- 日期：2026-12-15（Asia/Shanghai）
- 环境：Windows、Python 3.14.5、Flask 3.1.3、SQLite
- 入口：`backend/smoke_week3.py`
- 模式：`AI_MODE=mock`（仓库默认的确定性教学协议；未调用外部大模型，业务数据、评分、报告、统计均由真实 Flask HTTP 服务和 SQLite 生成并保存）
- 未使用 Mock 数据冒充业务结果；每一条用户、会话、前测、后测、报告、实验、导出均来自脚本实际 HTTP 调用后的数据库记录。

复现命令：

```powershell
cd backend
.\.venv\Scripts\python.exe smoke_week3.py
```

本次真实输出保存在 [week3-integration-log.json](week3-integration-log.json)。执行过程：

1. 启动真实 Werkzeug/Flask 服务（随机本机端口），使用临时 SQLite 数据库。
2. 登录教师、学生和对照学生。
3. 教师配置前测和后测。
4. 两名学生完成前测，分别得到 weak（50%）、strong（100%）认知档案。
5. 创建并启动跨作业教学实验，设置 regular/teaching 分组。
6. 学生按档案映射得到 weak 的讲题基础水平，完成讲题、结束和评价；对照组完成常规作业。
7. 两名学生完成后测；学生个人报告显示前测 50%、后测 100%、学习增益 50 个百分点。
8. 教师读取工作台、班级学情、实验统计和匿名 JSON 导出。
9. 关闭服务并用同一 SQLite 数据库重启应用，再次读取学生报告与实验状态。

本次结果摘要：

| 验证项 | 实际结果 |
| --- | --- |
| 认知前测 | 学生 weak / 50%，对照学生 strong / 100% |
| 作业讲题基础水平映射 | 学生会话 `basis = weak` |
| 后测 | 学生 `score_percent = 100`、`accuracy_percent = 100` |
| 个人报告学习增益 | 50 个百分点，重启后仍为 50 |
| 班级前测平均 | 75% |
| 班级后测平均 | 100% |
| 实验导出 | 2 名参与者，匿名化 `true`，无学生 ID/姓名/用户名 |
| 重启持久化 | 实验状态 `completed`，参与者仍为 2 人 |

历史记录和日志文件参见本次运行；自动化回归结果见 [week3-test-results.txt](week3-test-results.txt)。
