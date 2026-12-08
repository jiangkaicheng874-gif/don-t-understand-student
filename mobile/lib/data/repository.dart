import 'api_client.dart';
import 'api_models.dart';

/// 后端接口的薄封装：页面只依赖这一层，不直接拼 URL
class Repository {
  Repository(this.api);

  final ApiClient api;

  Future<List<ApiCourse>> courses() async {
    final data = await api.get('/courses');
    return (data as List<dynamic>)
        .map((e) => ApiCourse.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<ApiClass>> classes(int courseId) async {
    final data = await api.get('/courses/$courseId/classes');
    return (data as List<dynamic>)
        .map((e) => ApiClass.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<ApiAssignment>> assignments({int? classId}) async {
    final data = await api.get(
      '/assignments',
      query: classId == null ? null : {'class_id': '$classId'},
    );
    return (data as List<dynamic>)
        .map((e) => ApiAssignment.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<ApiAssignment> assignment(int id) async {
    final data = await api.get('/assignments/$id');
    return ApiAssignment.fromJson(data as Map<String, dynamic>);
  }

  /// 首次保存前返回 null
  Future<ApiLessonPlan?> lessonPlan(int assignmentId) async {
    final data = await api.get('/assignments/$assignmentId/lesson-plan');
    if (data == null) return null;
    return ApiLessonPlan.fromJson(data as Map<String, dynamic>);
  }

  Future<ApiLessonPlan> saveLessonPlan(int assignmentId, String content) async {
    final data = await api.put('/assignments/$assignmentId/lesson-plan', body: {'content': content});
    return ApiLessonPlan.fromJson(data as Map<String, dynamic>);
  }

  /// 教师看到的班级完成进度
  Future<List<ApiProgress>> progress(int assignmentId) async {
    final data = await api.get('/assignments/$assignmentId/progress');
    return (data as List<dynamic>)
        .map((e) => ApiProgress.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  /// 教师发布作业
  Future<ApiAssignment> createAssignment({
    required int classId,
    required String title,
    required String question,
    String requirements = '',
    String? dueAt,
    String? knowledgePointId,
  }) async {
    final data = await api.post('/assignments', body: {
      'class_id': classId,
      'title': title,
      'question': question,
      if (requirements.isNotEmpty) 'requirements': requirements,
      if (dueAt != null) 'due_at': dueAt,
      if (knowledgePointId != null) 'knowledge_point_id': knowledgePointId,
    });
    return ApiAssignment.fromJson(data as Map<String, dynamic>);
  }

  /// 学生当前的测验状态；未开始时返回 null
  Future<ApiQuizState?> quiz(int assignmentId) async {
    final data = await api.get('/assignments/$assignmentId/quiz');
    if (data == null) return null;
    return ApiQuizState.fromJson(data as Map<String, dynamic>);
  }

  /// 开始测验（已完成学习活动后才能开始），返回带题目的状态
  Future<ApiQuizState> startQuiz(int assignmentId) async {
    await api.post('/assignments/$assignmentId/quiz/start');
    final data = await api.get('/assignments/$assignmentId/quiz');
    if (data == null) {
      throw ApiException(0, 'empty_quiz', '老师还没有给这次作业配置题目。');
    }
    return ApiQuizState.fromJson(data as Map<String, dynamic>);
  }

  /// 提交答案：questionId -> 选项下标（从 0 开始）
  /// 后端返回的是 {attempt, questions, answers}，这里取 attempt
  Future<ApiQuizAttempt> submitQuiz(int assignmentId, Map<int, int> answers) async {
    final data = await api.post(
      '/assignments/$assignmentId/quiz/submit',
      body: {
        'answers': [
          for (final entry in answers.entries)
            {'question_id': entry.key, 'selected_option': entry.value},
        ],
      },
    );
    final map = data as Map<String, dynamic>;
    final attempt = map['attempt'];
    if (attempt is Map<String, dynamic>) return ApiQuizAttempt.fromJson(attempt);
    return ApiQuizAttempt.fromJson(map);
  }
}
