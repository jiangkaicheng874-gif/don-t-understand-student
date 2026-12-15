# V0.4 前后端接口对接清单

基线：`97bf466`；后端分支：`dev/c-backend-week3`。A（学生端）与 B（教师端）优先使用的路径如下。详细数据结构见 [WEEK3_API.md](../backend/WEEK3_API.md)。

## A 同学：学生端

| 功能 | 方法及路径 | 说明 |
| --- | --- | --- |
| 获取认知前测题目 | `GET /assignments/{id}/pretest/questions` | 学生返回题目，无 `correct_option` |
| 获取前测状态/恢复 | `GET /assignments/{id}/pretest` | 返回 `configured/attempt/questions/answers/profile` |
| 开始前测 | `POST /assignments/{id}/pretest/start` | 首次 201，重试 200 返回已有 attempt |
| 提交前测 | `POST /assignments/{id}/pretest/submit` | `answers:[{question_id,selected_option}]`；自动判分、幂等 |
| 获取认知档案 | `GET /assignments/{id}/pretest/profile` | 未完成返回 `null` |
| 获取学习模式/前测状态 | `GET /assignments/{id}/learning` | 新增 `pretest_configured/pretest_completed/pretest_level/pretest_basis` |
| 开始作业讲题 | `POST /assignments/{id}/sessions` | 完成前测后 `basis` 自动取档案映射；未完成时 `{basis}` 手动，省略为 normal |
| 自由讲题 | `POST /practice/sessions` | 原有手动选择 weak/normal/strong 不变 |
| 获取后测题目 | `GET /assignments/{id}/quiz` 或 `POST .../quiz/start` | 题目仍无 `correct_option` |
| 提交后测 | `POST /assignments/{id}/quiz/submit` | 返回 `attempt.score_percent/accuracy_percent` 与逐题 `answered_at` |
| 历史后测成绩 | `GET /me/quiz-history` | 本人已完成后测，最多 100 条 |
| 个人学习报告 | `GET /assignments/{id}/report` | 新增 `objective/ai_student/human_evaluation` |
| 认知规则/阈值 | `GET /cognitive/config` | 集中阈值、维度、等级映射 |

学生端调用前测/测验相关接口时，不要向界面暴露 `correct_option`；题目响应本身也不会携带。

## B 同学：教师端

| 功能 | 方法及路径 | 说明 |
| --- | --- | --- |
| 工作台 | `GET /teacher/dashboard` | 可带 `?course_id=&class_id=`；所有比率带分母/样本量 |
| 课程/班级 | `GET/POST /courses`、`GET/POST /courses/{id}/classes` | 原有接口 |
| 班级名单/加学生 | `GET/POST /classes/{id}/students` | 原有接口 |
| 作业列表/详情/发布 | `GET/POST /assignments`、`GET /assignments/{id}` | 列表可 `?class_id=` |
| 作业进度 | `GET /assignments/{id}/progress` | 新增 `pretest_started/pretest_completed/quiz_started/quiz_completed` |
| 配置前测 | `GET/PUT /assignments/{id}/pretest/questions` | 教师看答案；1–30 题、维度/知识点/分值 |
| 前测档案 | `GET /assignments/{id}/pretest/profiles` 或 `.../profile?student_id=` | 教师读取 |
| 配置后测 | `GET/PUT /assignments/{id}/quiz/questions` | 新增每题 `knowledge_point/dimension/points` |
| 作业报告 | `GET /assignments/{id}/reports[?student_id=]` | 含完整个人报告；可筛选单个学生 |
| 班级报告/学情 | `GET /classes/{id}/reports`、`GET /classes/{id}/analytics` | 新学情含认知等级、知识点正确率、误区、教学时长/轮数 |
| 作业学情 | `GET /assignments/{id}/analytics` | 前后测完成率、均值、增益、知识点、误区 |
| 创建教学实验 | `POST /experiments` | 需 `assignment_id/title`，可带计划时间 |
| 实验管理 | `GET /experiments`、`GET/PUT /experiments/{id}` | 教师本人 |
| 参与者/分组 | `PUT /experiments/{id}/participants` | `groups:{regular:[],teaching:[]}` 或 `participants` 数组 |
| 开始/结束 | `POST /experiments/{id}/start`、`.../finish` | 记录实验与参与者开始结束时间 |
| 实验统计 | `GET /experiments/{id}/statistics` | 按 regular/teaching 组统计 |
| 实验匿名导出 | `GET /experiments/{id}/export?format=json|csv` | 不含学生 ID/姓名/用户名/教师 ID |

## 共用结构

### 前测题目

```json
{"question_id":1,"prompt":"...","options":["..."],"knowledge_point":"cov-indep","dimension":"principle","points":2}
```

教师接口另外返回 `correct_option`。

### 认知档案

`level` ∈ `weak/normal/strong`；`basis` 与现有 Agent 的 `basis` 同值；`dimension_scores` 固定包含 `basic/principle/application`；`weak_knowledge_points` 只在真实低于阈值时出现。

### 学习报告

- `objective`：客观测验与学习过程，样本不足为 `null`。
- `ai_student`：`initial_knowledge`、`learned_knowledge`、`pending_verification`、`misconceptions`、`unmastered_goals`（没有覆盖证据，不等于已掌握）、`independent_solve_results`。
- `human_evaluation`：AI 评价与证据消息 ID，分类条目带 `status`，不自动认定学生有误区；与 `objective` 明确分开。

### 教师学情

每个统计对象都带 `sample_size`、`eligible_sample_size` 或 `paired_sample_size`。未配置测验或没有提交时返回 `null`，不写 0。班级认知等级按“每个学生最近一次已完成前测”统计。

### 教学实验

当前实际可执行组为 `regular`、`teaching`。数据库和 `group_code` 已预留 `ai_assisted`、`delayed`，本周 API 传入这两种组会返回 `400 unsupported_group`。实验参与者和旧版作业分组共用底层分组表，两边修改会同步活动实验的参与者快照。

## 对接注意事项

1. 旧后测配置不带新字段仍可用，前端可逐步加知识点/维度/分值。
2. `POST /assignments/{id}/sessions` 的 `basis` 在学生已完成前测时由档案决定；A 端应展示响应 `session.basis`，不要再用本地选择覆盖。
3. 前测/后测答案在提交后才显示正确性；`GET /.../questions` 的教师接口才会返回 `correct_option`。
4. 前测/后测题库在第一名学生开始后锁定，修改返回 409；重复保存相同题库返回 200。
5. 学生学习报告必须走本人接口；教师查看学生报告使用 `/assignments/{id}/reports?student_id=`。
6. 新接口失败统一读 `error.code` 和 `error.message`；权限不足角色返回 403，资源不属于当前教师/学生返回 404。
