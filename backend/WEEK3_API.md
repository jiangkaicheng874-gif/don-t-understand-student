# 《不懂同学》V0.4 业务后端接口

基线：`dev/design-system-v0.3.4` / `97bf466a962033bf89a81d2c90aad12c5f06bcb9`。
开发分支：`dev/c-backend-week3`。本周基于现有 V0.2 后端增量扩展，没有替换 Agent 核心架构。

所有路径前缀为 `/api/v1`。请求和响应使用 UTF-8 JSON；成功响应为 `{"data": ...}`，失败响应为 `{"error":{"code":"...","message":"..."}}`。受保护接口使用 `Authorization: Bearer <access_token>`。列表 `data` 为数组。时间为 UTC ISO 8601 字符串，缺失统计值使用 `null`，不使用 0 假装有样本。

> 前两周接口仍见 [API.md](API.md) 与 [WEEK2_API.md](WEEK2_API.md)。本文件补充 V0.4 新增和变动的字段；原有路径和字段保持向后兼容。

## 一、接口总览与实现状态

### 1. 登录、课程、班级、作业

| 功能 | 方法与路径 | 权限 | 状态 |
| --- | --- | --- | --- |
| 健康检查 | `GET /health` | 无需登录 | 沿用 |
| 登录 | `POST /auth/login` | 无需登录 | 沿用 |
| 当前账号 | `GET /auth/me` | 已登录 | 沿用 |
| 退出 | `POST /auth/logout` | 已登录 | 沿用 |
| 课程列表/创建 | `GET /courses`、`POST /courses` | 教师/学生按归属；创建仅教师 | 沿用 |
| 班级列表/创建 | `GET/POST /courses/{course_id}/classes` | 教师按课程归属；学生按班级成员 | 沿用 |
| 班级名单 | `GET /classes/{class_id}/students` | 任课教师 | 沿用 |
| 添加已有学生 | `POST /classes/{class_id}/students` | 任课教师 | 沿用 |
| 作业列表 | `GET /assignments?class_id=` | 教师按课程、学生按班级 | 沿用 |
| 发布作业 | `POST /assignments` | 任课教师 | 沿用 |
| 作业详情 | `GET /assignments/{id}` | 班内学生、任课教师 | 沿用 |
| 作业进度 | `GET /assignments/{id}/progress` | 任课教师 | 沿用，新增前测/后测状态字段 |

作业发布参数：`{class_id, title, question, requirements?, due_at?, knowledge_point_id?}`。其中 `requirements` 继续同时承载教学要求/目标说明；`due_at` 为带时区 ISO 8601。进度项新增：

```json
{
  "student_id": 2,
  "display_name": "小陈",
  "plan_updated_at": null,
  "status": "in_progress",
  "pretest_started": true,
  "pretest_completed": false,
  "quiz_started": false,
  "quiz_completed": false
}
```

### 2. 学习流程、讲题与现有测验

| 功能 | 方法与路径 | 权限 | 状态 |
| --- | --- | --- | --- |
| 学习模式与状态 | `GET /assignments/{id}/learning` | 班内学生 | 沿用，新增前测字段 |
| 教案读写 | `GET/PUT /assignments/{id}/lesson-plan` | 讲题组学生 | 沿用 |
| 自由讲题开始 | `POST /practice/sessions` | 学生 | 沿用 |
| 作业会话列表/开始 | `GET/POST /assignments/{id}/sessions` | 讲题组学生 | 沿用；基础水平映射有变更 |
| 我的会话 | `GET /sessions?status=` | 学生本人 | 沿用 |
| 会话详情/结束 | `GET /sessions/{id}`、`POST /sessions/{id}/finish` | 学生本人 | 沿用 |
| 讲解消息 | `GET/POST /sessions/{id}/messages` | 学生本人 | 沿用 |
| 提示 | `POST /sessions/{id}/hints` | 学生本人 | 沿用 |
| 知识状态 | `GET/POST /sessions/{id}/knowledge` | 学生本人 | 沿用 |
| 会话参考 | `GET /sessions/{id}/reference` | 学生本人 | 沿用 |
| 常规作业 | `GET/POST/PUT /assignments/{id}/regular-work*` | 常规学习组学生 | 沿用 |
| 独立测验恢复/开始/提交 | `GET /assignments/{id}/quiz`、`POST .../quiz/start`、`POST .../quiz/submit` | 班内学生本人 | 沿用，字段扩展 |
| 历史后测成绩 | `GET /me/quiz-history` | 学生本人 | 新增 |
| 教师后测题库 | `GET/PUT /assignments/{id}/quiz/questions` | 任课教师 | 沿用，字段扩展 |
| 个人报告 | `GET /assignments/{id}/report` | 班内学生本人 | 沿用，新增三部分报告 |
| 作业报告列表 | `GET /assignments/{id}/reports[?student_id=]` | 任课教师 | 沿用，新增字段和筛选 |
| 班级报告 | `GET /classes/{class_id}/reports` | 任课教师 | 沿用 |
| 会话评价 | `GET/POST /sessions/{id}/evaluation` | 学生本人/任课教师查询；学生生成 | 沿用 |
| 旧版作业分组实验 | `GET/PUT /assignments/{id}/experiment` | 任课教师 | 沿用 |
| 语音、听写、手写板、验证 | 见 `docs/agent-integration.md` 与对应源码 | 按会话所有者 | 未改动 |

**基础水平映射变更（A 同学重点）**：`POST /assignments/{id}/sessions` 在请求体显式传 `basis` 时，原逻辑会按传入值开始。V0.4 起：

1. 如果学生已经完成该作业的认知前测，讲题会话的 `basis` **以认知档案映射结果为准**；请求体里的手动 `basis` 会被忽略。
2. 如果学生没有完成前测，仍按原逻辑使用请求体 `basis`；未传时为 `normal`。
3. 自由讲题 `POST /practice/sessions` 不受影响，仍保留手动选择基础水平。

这样保证验收流程中 Agent 使用前测映射的 weak/normal/strong，同时不破坏未做前测的自由讲题用户。建议 A 端开始讲题后使用响应里的 `session.basis` 作为界面展示依据。

### 3. 认知前测（V0.4 新增）

| 功能 | 方法与路径 | 权限 | 状态 |
| --- | --- | --- | --- |
| 认知规则与阈值 | `GET /cognitive/config` | 已登录 | 新增 |
| 教师配置/查看前测题库 | `GET/PUT /assignments/{id}/pretest/questions` | 任课教师可改可看答案；班内学生 GET 不含答案 | 新增 |
| 学生前测状态/题目 | `GET /assignments/{id}/pretest` | 班内学生本人 | 新增 |
| 开始前测 | `POST /assignments/{id}/pretest/start` | 班内学生本人 | 新增 |
| 提交前测 | `POST /assignments/{id}/pretest/submit` | 班内学生本人 | 新增 |
| 获取认知档案 | `GET /assignments/{id}/pretest/profile[?student_id=]` | 学生本人；教师必须带 student_id | 新增 |
| 教师查看全班前测档案 | `GET /assignments/{id}/pretest/profiles` | 任课教师 | 新增 |

教师保存前测题库：

```json
{
  "questions": [
    {
      "prompt": "协方差为零一般能推出独立吗？",
      "options": ["能", "不能"],
      "correct_option": 1,
      "knowledge_point": "cov-indep",
      "dimension": "principle",
      "points": 2
    }
  ]
}
```

规则：1–30 道单选题；每题 2–6 个选项；选项索引从 0 开始；`dimension` 为 `basic`/`principle`/`application`，也接受中文 `基础知识`/`原理理解`/`知识应用`；`knowledge_point` 省略时使用作业级 `knowledge_point_id`；`points` 为 1–100 的整数。`question_id` 由后端按顺序从 1 分配。已有任一学生开始前测后，原样重试成功，修改返回 `409 pretest_locked`。

学生获取前测题目时，题目字段与教师端相同，但**不包含 `correct_option`**。学生提交示例：

```json
{
  "answers": [
    {"question_id": 1, "selected_option": 1},
    {"question_id": 2, "selected_option": 0}
  ]
}
```

前测状态响应：

```json
{
  "assignment_id": 1,
  "configured": true,
  "attempt": {
    "assignment_id": 1,
    "student_id": 2,
    "started_at": "2026-12-14T16:00:00Z",
    "completed_at": "2026-12-14T16:02:00Z",
    "question_count": 3,
    "total_points": 5,
    "score_points": 3,
    "score_percent": 60,
    "level": "normal",
    "basis": "normal",
    "status": "completed",
    "duration_seconds": 120
  },
  "questions": [],
  "answers": [
    {"question_id": 1, "selected_option": 1, "is_correct": true, "points_earned": 1, "answered_at": "..."}
  ],
  "profile": {}
}
```

认知档案响应（`GET .../pretest/profile`）：

```json
{
  "assignment_id": 1,
  "student_id": 2,
  "total_points": 5,
  "score_points": 3,
  "score_percent": 60,
  "level": "normal",
  "level_label": "基础一般",
  "basis": "normal",
  "question_count": 3,
  "assessed_at": "2026-12-14T16:02:00Z",
  "duration_seconds": 120,
  "dimension_scores": {
    "basic": {"label": "基础知识", "score_points": 1, "total_points": 1, "score_percent": 100, "question_count": 1},
    "principle": {"label": "原理理解", "score_points": 0, "total_points": 2, "score_percent": 0, "question_count": 1},
    "application": {"label": "知识应用", "score_points": 2, "total_points": 2, "score_percent": 100, "question_count": 1}
  },
  "weak_knowledge_points": [
    {"knowledge_point": "cov-indep", "question_count": 1, "correct_count": 0, "total_points": 2, "score_points": 0, "score_percent": 0}
  ],
  "knowledge_points": []
}
```

阈值集中在 `backend/cognitive.py`：`<60%` 基础较弱（weak）、`60%–<85%` 基础一般（normal）、`>=85%` 基础较好（strong）；薄弱知识点阈值同为 `<60%`。可通过 `GET /cognitive/config` 读取，后端不把这些数字散落在业务模块。

### 4. 独立后测与历史成绩（字段扩展）

`GET/PUT /assignments/{id}/quiz/questions` 的题目对象在原有 `prompt/options/correct_option` 基础上新增：

- `knowledge_point`：单题知识点；省略时沿用作业级知识点，仍为空时使用 `未分类`。
- `dimension`：可选认知维度，取值同前测；未设置时为 `null`。
- `points`：1–100，默认 1。

学生题目仍只返回 `question_id/prompt/options/knowledge_point/dimension/points`，**不返回 `correct_option`**。

提交后 `attempt` 新增 `total_points`、`score_points`、`score_percent`；`accuracy_percent` 仍是答对题数除以题数，`score_percent` 是按题目分值加权后的百分制成绩。每道 `answers` 新增 `answered_at`。提交幂等规则保持：相同作答重试返回原成绩，改答案返回 `409 quiz_completed`。

`GET /me/quiz-history` 只返回本人已提交的后测，按完成时间倒序，最多 100 条：

```json
{
  "assignment_id": 1,
  "title": "协方差为零与独立性",
  "class_id": 1,
  "class_name": "统计一班",
  "course_id": 1,
  "course_name": "概率论与数理统计",
  "mode": "teaching",
  "started_at": "...",
  "completed_at": "...",
  "question_count": 2,
  "correct_count": 1,
  "total_points": 5,
  "score_points": 2,
  "score_percent": 40,
  "accuracy_percent": 50,
  "status": "completed",
  "duration_seconds": 60
}
```

### 5. 学习报告（V0.4 三部分）

`GET /assignments/{id}/report` 保留原有顶层字段，并新增：

- `objective`：客观学习数据。
- `ai_student`：AI 学生学习情况。
- `human_evaluation`：人类学生学习评价（AI 生成，明确与客观成绩分开）。

`objective` 包含：前测、后测、学习增益、认知维度变化、知识点作答、教学时长/轮数/提示次数。学习增益只在前后测均完成、均有百分制成绩时计算：

```json
{
  "objective": {
    "pretest": {"configured": true, "completed": true, "score_percent": 60, "level": "normal", "dimension_scores": {}},
    "posttest": {"configured": true, "completed": true, "score_percent": 100, "accuracy_percent": 100, "score_percent": 100},
    "learning_gain": {
      "available": true,
      "percentage_points": 40,
      "formula": "posttest_score_percent - pretest_score_percent",
      "comparability": {
        "pretest_completed": true,
        "posttest_completed": true,
        "same_percentage_scale": true,
        "note": "第一版只要求前后测均完成且使用百分制；难度、知识点和评分尺度相近由教师配置保证，系统不自动评估难度。"
      }
    },
    "dimension_gain_percentage_points": {"basic": 0, "principle": 40, "application": 0},
    "knowledge_point_results": {"pretest": [], "posttest": []},
    "learning": {"duration_seconds": 90, "session_count": 1, "teaching_turns": 1, "hint_count": 1}
  },
  "ai_student": {
    "available": true,
    "session_id": 1,
    "source": "teaching_agent_states",
    "initial_knowledge": [],
    "learned_knowledge": [],
    "pending_verification": [],
    "misconceptions": [],
    "unresolved_questions": [],
    "goals": [],
    "unmastered_goals": [],
    "independent_solve_results": []
  },
  "human_evaluation": {
    "available": true,
    "generated_by": "ai",
    "text": "本次讲题完成了 1 轮讲解...",
    "source": "mock",
    "evidence_message_ids": [4, 6],
    "categories": {
      "explained_clearly": {"items": [], "status": "available"},
      "explanation_issues": {"items": [], "status": "not_automatically_determined"},
      "possible_misconceptions": {"items": [], "status": "pending_verification"},
      "under_explained": {"items": [], "status": "derived_from_ai_questions"},
      "next_steps": {"items": [], "status": "rule_based_suggestion"}
    }
  }
}
```

说明：`initial_knowledge` 和 `learned_knowledge` 分开；`pending_verification` 只放状态仍为待核验的习得知识；`misconceptions` 来自 Agent 知识状态；未覆盖教学目标的证据不足时放在 `unmastered_goals`，不写成“已掌握”。`independent_solve_results` 来自真实已保存的“你自己算算当前题目”对话（回复来源不为 mock 时），不伪造正确率 0/1。人类评价的结构化分类只在小知存在未解决问题时给出“讲解中可能存在的问题”线索，所有线索带证据消息 ID 和 `pending_verification` 状态，不自动认定学生存在误区。

教师读取：`GET /assignments/{id}/reports` 返回每个学生的完整报告；可选 `?student_id=2` 只看某个学生。`GET /assignments/{id}/report` 仍是学生本人。

### 6. 教师学情统计（V0.4 新增）

| 功能 | 方法与路径 | 权限 | 状态 |
| --- | --- | --- | --- |
| 教师工作台 | `GET /teacher/dashboard[?course_id=&class_id=]` | 任课教师本人范围 | 新增 |
| 作业学情 | `GET /assignments/{id}/analytics` | 任课教师 | 新增 |
| 班级学情 | `GET /classes/{class_id}/analytics` | 任课教师 | 新增 |

工作台返回课程数、班级数、学生人数（按学生 ID 去重）、学生-班级选课数、作业数、作业学习完成率、前测/后测完成率、后测平均成绩、学习增益均值和最近发布作业；每一项统计都带样本量/分母。定义包括：

- 作业完成率：学习环节完成人数除以学生-作业对。分母为作业当前班级学生数 × 作业数。
- 前测/后测完成率：配置了对应测验的作业的学生-作业对为分母；未配置时返回 `null`。
- 后测平均成绩：已提交后测的 `score_percent` 简单平均，`sample_size` 为已提交人数；同时提供按题数累计的 `average_accuracy_percent`。
- 学习增益：仅统计同时完成前测和后测的学生-作业对；无配对样本时 `value: null`、`sample_size: 0`。
- 认知等级：班级内每个学生取最近一次已完成前测的等级；未做前测计入 `unassessed_students`。
- 知识点正确率、教学时长、教学轮数、常见认知误区都带真实样本量；没有数据时返回空数组或 `null`。

### 7. 教学实验（V0.4 新增）

| 功能 | 方法与路径 | 权限 | 状态 |
| --- | --- | --- | --- |
| 创建实验 | `POST /experiments` | 任课教师 | 新增 |
| 实验列表（跨作业） | `GET /experiments` | 教师本人 | 新增 |
| 实验详情 | `GET /experiments/{id}` | 教师本人 | 新增 |
| 修改标题/描述/计划时间 | `PUT /experiments/{id}` | 教师本人 | 新增 |
| 保存参与者/分组 | `PUT /experiments/{id}/participants` | 教师本人 | 新增 |
| 开始实验 | `POST /experiments/{id}/start` | 教师本人 | 新增 |
| 结束实验 | `POST /experiments/{id}/finish` | 教师本人 | 新增 |
| 分组统计 | `GET /experiments/{id}/statistics` | 教师本人 | 新增 |
| 匿名导出 | `GET /experiments/{id}/export?format=json|csv` | 教师本人 | 新增 |

创建请求：

```json
{"assignment_id": 1, "title": "普通学习组与反向教学组对照", "description": "", "planned_starts_at": "2026-12-15T01:00:00+08:00", "planned_ends_at": "2026-12-20T01:00:00+08:00"}
```

参与者/分组请求兼容旧分组格式：

```json
{"groups": {"regular": [3], "teaching": [2]}}
```

也支持 `{"participants":[{"student_id":3,"group_code":"regular"}]}`，但当前学习流程仍要求覆盖班级全体学生，且只支持 `regular`/`teaching` 两种实际执行组。数据库 `group_code` 已预留 `ai_assisted`/`delayed` 以便后续扩展，当前 API 传这两种会返回 `400 unsupported_group`。

实验实体与旧 `assignment_experiments` 协同工作：参与者分组保存时会复用旧 V0.2 分组校验写入 `experiment_groups`，旧接口 `PUT /assignments/{id}/experiment` 也会同步活动实验的参与者快照。一个作业同时只允许一个 `planned`/`running` 实验；完成后可创建新实验。开始后不能修改参与者/分组。实验详情与统计包含实验级 `started_at/ended_at`、参与者级学习开始结束时间（来自真实会话/常规作业）以及前后测、增益、教学时长/轮数；没有配对数据时平均值为 `null`。

导出为匿名数据：不包含用户名、显示名、学生 ID、教师 ID；参与者使用 `P001` 等匿名编号。CSV 不写任何学生文本。JSON 元数据含实验、作业和课程 ID 及导出时间。

## 二、错误码

沿用：

- `400 invalid_request`
- `401 unauthenticated`、`401 invalid_credentials`
- `403 forbidden`
- `404 not_found`
- `409 already_exists`、`409 group_not_assigned`、`409 wrong_learning_mode`、`409 learning_incomplete`、`409 quiz_unavailable`、`409 quiz_not_started`、`409 quiz_completed`、`409 quiz_locked`、`409 group_locked`、`409 session_completed`、`409 session_changed`、`409 session_incomplete`、`409 regular_work_not_started`、`409 regular_work_completed`
- `502 tutor_unavailable`

V0.4 新增：

- `409 pretest_unavailable`：教师尚未发布前测题目。
- `409 pretest_not_started`：未开始前测就提交。
- `409 pretest_completed`：前测已提交且本次答案与已存答案不同。
- `409 pretest_locked`：已有学生开始前测后修改前测题目。
- `400 unsupported_group`：实验分组包含当前学习流程未支持的组（`ai_assisted`/`delayed`）。
- `409 experiment_exists`：该作业已有 planned/running 实验。
- `409 experiment_empty`：没有参与者就尝试开始实验。
- `409 experiment_started`：实验开始/结束后修改参与者或计划时间。
- `409 experiment_not_started`：未开始就尝试结束。
- `409 experiment_completed`：实验结束后再开始。

权限原则不变：教师只能访问自己任课的课程、班级、作业、会话评价和实验；学生只能访问自己在班作业和个人学习记录。无权限资源统一按 `404` 处理（角色不符如学生调用教师接口返回 `403`）。

## 三、数据库迁移说明

- 新增表在 `backend/week3.sql`：`pretest_questions`、`pretest_attempts`、`pretest_answers`、`cognitive_profiles`、`teaching_experiments`、`teaching_experiment_participants`。
- 对既有表的增量列在 `backend/migrations.py` 中检查后执行 `ALTER TABLE`：
  - `quiz_questions`：`knowledge_point`、`dimension`、`points`。
  - `quiz_attempts`：`total_points`、`score_points`、`score_percent`。
  - `quiz_answers`：`answered_at`。
- 迁移只新增，不删除用户、课程、班级、作业、讲题、Agent 快照、旧测验记录；旧后测成绩用已有答案和每题默认 1 分回填；旧题知识点从作业级 `knowledge_point_id` 回填。
- 迁移在 `db.initialize()` 中幂等执行；重复启动不会重复建表或重复回填。详见 `docs/week3-migration.md`。
- 旧数据库和新数据库使用同一套迁移，不需要重新创建数据库。

## 四、与现有接口的兼容性

- 旧 `GET/PUT .../quiz/questions` 不传新字段仍可用：知识点取作业级，维度为 `null`，分值默认 1。
- 旧 `GET .../quiz/submit` 响应原有字段不变；新增 `total_points/score_points/score_percent/answered_at`。
- 旧学习会话、常规作业、语音、手写板、验证、提示、`request_id` 幂等机制未改。
- 新增报告字段只做增量；前端可以继续只读原有顶层报告字段。
- 未实现/未改范围：Agent Reflect/Retrieve/Generate/Verify 重构、L3 模型遗忘与重学、A/B/C 实验机制重设计、Assignment 编辑/删除、备课审核/材料上传、通知、独立 L3 等。详见 `docs/C同学-第3周交付说明.md`。
