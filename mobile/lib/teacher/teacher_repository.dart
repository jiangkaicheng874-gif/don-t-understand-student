import '../data/api_models.dart';
import '../data/repository.dart';

typedef Record = Map<String, dynamic>;

class TeacherRepository extends Repository {
  TeacherRepository(super.api);

  Future<void> createCourse(String title) =>
      api.post('/courses', body: {'title': title});

  Future<void> createClass(int course, String name) =>
      api.post('/courses/$course/classes', body: {'name': name});

  Future<List<ApiUser>> students(int id) async =>
      _rows(await api.get('/classes/$id/students'))
          .map(ApiUser.fromJson)
          .toList();

  Future<void> enroll(int id, String username) =>
      api.post('/classes/$id/students', body: {'username': username});

  Future<ApiAssignment> publish({
    required int classId,
    required String title,
    required String question,
    required String requirements,
    required String knowledge,
    DateTime? due,
  }) async =>
      ApiAssignment.fromJson(
        await api.post(
          '/assignments',
          body: {
            'class_id': classId,
            'title': title,
            'question': question,
            'requirements': requirements,
            if (knowledge.isNotEmpty) 'knowledge_point_id': knowledge,
            if (due != null) 'due_at': due.toUtc().toIso8601String(),
          },
        ) as Record,
      );

  Future<List<QuizQuestion>> questions(int id) async =>
      _rows(await api.get('/assignments/$id/quiz/questions'))
          .map(QuizQuestion.fromJson)
          .toList();

  Future<void> saveQuestions(int id, List<QuizQuestion> questions) => api.put(
        '/assignments/$id/quiz/questions',
        body: {'questions': questions.map((q) => q.toJson()).toList()},
      );

  Future<AssignmentReport> report(int id) async => AssignmentReport.fromJson(
        await api.get('/assignments/$id/reports') as Record,
      );

  Future<List<Record>> classReport(int id) async =>
      _rows((await api.get('/classes/$id/reports') as Record)['assignments']);

  Future<Record?> experiment(int id) async =>
      await api.get('/assignments/$id/experiment') as Record?;

  Future<void> saveExperiment(int id, Map<String, List<int>> groups) =>
      api.put('/assignments/$id/experiment', body: {'groups': groups});

  static List<Record> _rows(dynamic data) => (data as List).cast<Record>();
}

class QuizQuestion {
  const QuizQuestion(this.prompt, this.options, this.correct);
  final String prompt;
  final List<String> options;
  final int correct;

  factory QuizQuestion.fromJson(Record data) => QuizQuestion(
        data['prompt'] as String,
        (data['options'] as List).cast<String>(),
        data['correct_option'] as int,
      );

  Record toJson() => {
        'prompt': prompt,
        'options': options,
        'correct_option': correct,
      };
}

class AssignmentReport {
  AssignmentReport.fromJson(Record data)
      : summary = data['summary'] as Record,
        students = (data['students'] as List)
            .cast<Record>()
            .map(StudentReport.fromJson)
            .toList();

  final Record summary;
  final List<StudentReport> students;
}

class StudentReport {
  StudentReport.fromJson(this.data);
  final Record data;

  int get id => data['student_id'] as int;
  String get name => data['display_name'] as String;
  String? get mode => data['mode'] as String?;
  bool get completed => data['learning_completed'] as bool;
  int get seconds => data['learning_seconds'] as int;
  int get turns => data['teaching_turns'] as int;
  num? get score => data['quiz_accuracy_percent'] as num?;
  int? get correct => data['quiz_correct_count'] as int?;
  int? get count => data['quiz_question_count'] as int?;
  String? get evaluation => (data['evaluation'] as Record?)?['text'] as String?;
}
