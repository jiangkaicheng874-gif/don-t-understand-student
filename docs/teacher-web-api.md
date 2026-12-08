# 《不懂同学》教师端 Web V0.4 接口与基线核验

核验日期为 2026 年 12 月 8 日。接口清单覆盖候选基线的实际 Flask 路由，用于 A、B、C 联调。表内路径均以 `/api/v1` 开头。受保护请求使用 `Authorization: Bearer <access_token>`，成功响应通常为 `{"data": ...}`，失败响应为 `{"error":{"code": "...", "message": "..."}}`。

## 远程分支与迁移

- UI 审查使用 `dev/design-system-v0.3.4` 的 `97bf466a962033bf89a81d2c90aad12c5f06bcb9`，在分离 HEAD 的本地工作树核验。A 同学随后确认该提交为本周统一基线，开发分支由此创建。
- B 同学来源为 `merge/ai-ui-1` 的 `38b8e9bcee4a1836f37797e80e7a57bea04d791a`，两分支有 3 个 B 分支独有提交及 12 个 UI 分支独有提交。迁移时可复用 B 分支 `teacher_publish_page.dart` 的课程班级选择、表单和提交流程，以及 `repository.dart` 的 `createAssignment` 请求。独立测验的教师题库编辑需按真实题库协议接入，B 分支的测验 UI 主要覆盖学生作答。
- UI 分支已有教师作业列表、进度页、`AuthState`、`SessionStore`、`Repository`、`ApiClient` 与 V0.3.4 主题。保留现有应用入口，教师 Web 可单设入口复用会话、模型和主题，并在传输层使用浏览器支持的客户端。桌面可用固定侧栏与内容区，较窄平板切换为折叠导航。
- 部署可沿用 `TEACHING_API_BASE_URL` 传入真实服务地址。跨域开发使用 Flask 的 `APP_CORS_ORIGINS` 配置精确来源。统一部署可由反向代理同源转发 `/api/v1`，静态托管 Flutter 生成的 `build/web`。

## 接口对接清单

| 功能 | 方法及路径 | 请求参数 | 返回数据 | 教师 Web 接入状态 |
| --- | --- | --- | --- | --- |
| 登录、恢复、退出 | `POST /auth/login`、`GET /auth/me`、`POST /auth/logout` | 登录传 `username, password` | 令牌、过期时间、用户角色；当前用户；退出 204 | 已接入浏览器传输和教师角色入口，复用认证状态层 |
| 课程 | `GET /courses`、`POST /courses` | 创建传 `title` | `id, title, teacher_id` | 管理页已接入列表及创建 |
| 班级 | `GET/POST /courses/{course_id}/classes` | 创建传 `name` | `id, course_id, name` | 管理页已接入列表及创建 |
| 班级名单、添加成员 | `GET/POST /classes/{class_id}/students` | 添加传已有学生的 `username` | 用户列表或被添加用户，重复添加返回 200 | 班级名单与添加学生已接入任课教师接口 |
| 作业列表、详情、发布 | `GET/POST /assignments`、`GET /assignments/{id}` | 列表可筛选 `class_id`；发布传 `class_id, title, question, requirements?, due_at?, knowledge_point_id?` | 作业 ID、课程和班级 ID、题目、要求、知识点、截止与发布时间 | 已迁移作业发布。教学目标和要求共用 `requirements` |
| 作业进度 | `GET /assignments/{id}/progress` | 作业 ID | 学生 ID、姓名、教案更新时间与阶段状态 | 已接入作业详情，学习阶段和测验完成分别取进度与报告 |
| 后测题库 | `GET/PUT /assignments/{id}/quiz/questions` | 全量传 `questions`，1–30 题；每题 `prompt, options, correct_option`，2–6 项，答案从 0 开始 | 教师题库含正确答案；开考后修改返回 `409 quiz_locked` | 教师题库编辑器已接入；作业发布与题库保存为两个请求，失败后用已发布作业 ID 补存题库 |
| 学生独立测验 | `GET /assignments/{id}/quiz`、`POST /assignments/{id}/quiz/start`、`POST /assignments/{id}/quiz/submit` | 提交 `answers: [{question_id, selected_option}]` | 开始或恢复返回题目和作答状态；提交返回成绩、作答正确性 | 学生接口具备；开始前需完成对应的学习活动 |
| 学生详情、作业报告 | `GET /assignments/{id}/reports` | 作业 ID | `summary, students`；个人项含模式、学习状态、轮数、提示次数、时长、测验成绩与评价 | 已接入作业详情和学生详情，按学生 ID 匹配任课作业报告 |
| 班级报告 | `GET /classes/{class_id}/reports` | 班级 ID | 作业列表及各作业 `summary` | 已接入班级汇总，并以真实学生报告计算后测分布 |
| 独立教学评价 | `GET /sessions/{session_id}/evaluation` | 会话 ID | 已保存评价或 `null` | 任课教师可查有权访问的会话评价；会话列表和消息路由仅限学生 |
| 作业关联实验 | `GET/PUT /assignments/{id}/experiment` | `groups: {regular: [学生ID], teaching: [学生ID]}`，当前班级学生各出现一次 | 实验分组、未分组学生、学习和测验计数、组正确率及百分点差 | 已接入分组和统计。学习开始后锁定对应学生模式。组学习时长按对应作业已完成的个人报告汇总 |

## 待 C 同学确认的接口与字段

- 独立认知前测题库、学生前测开始和提交、教师前测成绩及认知水平读取。现有 `/quiz` 是教学后测验，前测需要独立保存与评分。
- 单题知识点和难度或认知维度。当前题库保存协议含题干、选项、正确选项，作业级知识点可以单独保存。
- 教师可见的教学会话和记录读取、掌握度、常见误区与需关注知识点的分析依据。
- 作业编辑、删除和作业与题库原子发布接口。现有发布和题库保存分两次请求。
- 独立于作业的教学实验实体、跨作业实验列表。当前可按作业配置实验。
- 工作台可从班级和作业报告汇总。人数要按学生 ID 去重，完成率应显示统计分母，无提交时均分留空。候选后端的 `average_accuracy_percent` 根据各题累计正确数与题量计算，跨作业显示时需保持一致的口径。

## 来源

- [候选 UI 分支](https://github.com/jiangkaicheng874-gif/don-t-understand-student/tree/97bf466a962033bf89a81d2c90aad12c5f06bcb9)
- [B 同学此前的合并请求](https://github.com/jiangkaicheng874-gif/don-t-understand-student/pull/1)
- [第一周 API](https://github.com/jiangkaicheng874-gif/don-t-understand-student/blob/97bf466a962033bf89a81d2c90aad12c5f06bcb9/backend/API.md)
- [第二周 API](https://github.com/jiangkaicheng874-gif/don-t-understand-student/blob/97bf466a962033bf89a81d2c90aad12c5f06bcb9/backend/WEEK2_API.md)
