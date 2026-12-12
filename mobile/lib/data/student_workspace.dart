import 'api_models.dart';
import 'repository.dart';

enum LearningSpace {
  campus('校园教学空间', '课程'),
  personal('个人学习空间', '学习');

  const LearningSpace(this.label, this.tab);
  final String label;
  final String tab;
}

enum TaskPhase {
  notStarted('待备课', '开始备课', 0),
  draft('备课草稿', '继续备课', 0),
  reviewing('备课审核中', '查看审核进度', 0),
  changesRequested('建议修改', '查看审核意见', 0),
  prepared('备课已提交', '开始授课', 1),
  teaching('授课进行中', '继续授课', 1),
  teachingEnded('授课已结束', '查看任务报告', 2),
  evaluating('评价进行中', '查看评价进度', 2),
  submitted('任务已提交', '查看任务报告', 2),
  scored('评分已完成', '查看任务报告', 2);

  const TaskPhase(this.label, this.action, this.step);
  final String label;
  final String action;
  final int step;
  bool get ended =>
      this == teachingEnded || this == submitted || this == scored;
  bool get inProgress => this != notStarted && !ended;
}

class StudentTask {
  StudentTask(Map<String, dynamic> json)
      : assignment = ApiAssignment.fromJson(json),
        progress = json['student_progress'] as Map? ?? const {},
        workflow = json['task_workflow'] as Map? ?? const {};

  final ApiAssignment assignment;
  final Map progress;
  final Map workflow;
  int? get activeSession => progress['active_session_id'] as int?;
  int? get endedSession => progress['ended_session_id'] as int?;
  bool get hasPlan => progress['has_plan'] == true;
  List<String> get goals => (workflow['confirmed_goals'] as List? ?? const [])
      .whereType<String>()
      .toList();
  List<String> get reviewNotes =>
      (workflow['review_notes'] as List? ?? const [])
          .whereType<String>()
          .toList();
  String? get reviewMode => switch (workflow['review_mode']) {
        'ai' => 'AI 自动审核',
        'teacher' => '教师人工审核',
        'joint' => 'AI 与教师共同审核',
        'none' => '免审核',
        _ => null,
      };
  String? get scoringRule => workflow['scoring_rule'] as String?;
  bool? get goalsMet => workflow['goals_met'] as bool?;
  bool? get submitted => workflow['submitted'] as bool?;
  num? get finalScore => workflow['final_score'] as num?;

  TaskPhase get phase {
    if (activeSession != null) return TaskPhase.teaching;
    return switch (workflow['phase']) {
      'reviewing' => TaskPhase.reviewing,
      'changes_requested' => TaskPhase.changesRequested,
      'prepared' => TaskPhase.prepared,
      'evaluating' => TaskPhase.evaluating,
      'submitted' => TaskPhase.submitted,
      'scored' when finalScore != null => TaskPhase.scored,
      _ when endedSession != null => TaskPhase.teachingEnded,
      _ when hasPlan => TaskPhase.draft,
      _ => TaskPhase.notStarted,
    };
  }
}

class StudentActivity {
  const StudentActivity(this.record);

  final Map<String, dynamic> record;
  int get id => record['id'] as int;
  int? get assignmentId => record['assignment_id'] as int?;
  int? get courseId => record['course_id'] as int?;
  String get title => parseString(record['title'], '授课记录');
  bool get ended => record['status'] == 'completed';
  DateTime? get date =>
      parseApiTime(record['ended_at'] ?? record['created_at']);
  LearningSpace? get space => switch (record['space']) {
        'campus' => LearningSpace.campus,
        'personal' => LearningSpace.personal,
        _ => null,
      };
}

class StudentWorkspace {
  const StudentWorkspace(this.courses, this.tasks, this.activities);
  final List<ApiCourse> courses;
  final List<StudentTask> tasks;
  final List<StudentActivity> activities;

  static const empty = StudentWorkspace([], [], []);

  static Future<StudentWorkspace> load(Repository repository) async {
    final (courses, tasks, campus, personal) = await (
      repository.courses(),
      repository.api.get('/assignments', query: {'include': 'student_progress'}),
      repository.api.get('/sessions', query: {'space': 'campus'}),
      repository.api.get('/sessions', query: {'space': 'personal'}),
    ).wait;
    final ordered = (tasks as List)
        .cast<Map<String, dynamic>>()
        .map(StudentTask.new)
        .toList();
    ordered.sort((a, b) {
      if (a.phase.ended != b.phase.ended) return a.phase.ended ? 1 : -1;
      final first = a.assignment.dueAt;
      final second = b.assignment.dueAt;
      if (first != null && second != null) return first.compareTo(second);
      if (first != null || second != null) return first == null ? 1 : -1;
      return b.assignment.id.compareTo(a.assignment.id);
    });
    return StudentWorkspace(
      courses,
      ordered,
      [...campus as List, ...personal as List]
          .cast<Map<String, dynamic>>()
          .map(StudentActivity.new)
          .toList()
        ..sort((a, b) => b.id.compareTo(a.id)),
    );
  }

  ApiCourse? course(int id) =>
      courses.where((course) => course.id == id).firstOrNull;
  StudentTask? task(int? id) =>
      tasks.where((task) => task.assignment.id == id).firstOrNull;
  List<StudentActivity> records(LearningSpace space) =>
      activities.where((record) => record.space == space).toList();
}
