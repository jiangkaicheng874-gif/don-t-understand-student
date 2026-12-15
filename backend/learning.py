import json
from datetime import datetime

from flask import Blueprint, current_app, g, request

from app import (
    ApiError, authenticated, field, id_field, json_body, learning_mode, own_session, require_mode, require_row,
    response, rows, session_messages, session_assignment, visible_assignment, visible_assignments, visible_class,
)
from cognitive import PRETEST_MAX_POINTS, UNCLASSIFIED_KNOWLEDGE_POINT, normalize_dimension
from db import get_db, utc_now, write_transaction
import reporting
from tutor import TutorUnavailable, teaching_evaluation


learning_api = Blueprint('learning', __name__, url_prefix='/api/v1')
MODES = ('regular', 'teaching')


def regular_record(assignment_id, student_id):
    return get_db().execute(
        'SELECT * FROM regular_work WHERE assignment_id = ? AND student_id = ?', (assignment_id, student_id),
    ).fetchone()


def quiz_attempt(assignment_id, student_id):
    return get_db().execute(
        'SELECT * FROM quiz_attempts WHERE assignment_id = ? AND student_id = ?', (assignment_id, student_id),
    ).fetchone()


def completed_session(assignment_id, student_id):
    return get_db().execute(
        '''SELECT id FROM teaching_sessions WHERE assignment_id = ? AND student_id = ? AND ended_at IS NOT NULL
           ORDER BY ended_at DESC, id DESC LIMIT 1''', (assignment_id, student_id),
    ).fetchone()


def seconds_between(started_at, completed_at):
    if completed_at is None:
        return None
    return max(0, int((datetime.fromisoformat(completed_at) - datetime.fromisoformat(started_at)).total_seconds()))


def regular_data(row):
    if row is None:
        return None
    return {**dict(row), 'duration_seconds': seconds_between(row['started_at'], row['completed_at'])}


def learning_completed(assignment_id, student_id, mode):
    if mode == 'teaching':
        return completed_session(assignment_id, student_id) is not None
    record = regular_record(assignment_id, student_id)
    return record is not None and record['completed_at'] is not None


@learning_api.get('/assignments/<id:assignment_id>/learning')
@authenticated('student')
def learning_status(assignment_id):
    visible_assignment(assignment_id)
    student_id = g.user['id']
    mode = learning_mode(assignment_id, student_id)
    db = get_db()
    pretest_configured = db.execute(
        'SELECT 1 FROM pretest_questions WHERE assignment_id = ? LIMIT 1', (assignment_id,),
    ).fetchone() is not None
    profile = db.execute(
        'SELECT level, basis FROM cognitive_profiles WHERE assignment_id = ? AND student_id = ?',
        (assignment_id, student_id),
    ).fetchone()
    return response({
        'assignment_id': assignment_id, 'mode': mode,
        'learning_completed': mode is not None and learning_completed(assignment_id, student_id, mode),
        'quiz_available': bool(quiz_questions(assignment_id)),
        'pretest_configured': pretest_configured,
        'pretest_completed': profile is not None,
        'pretest_level': profile['level'] if profile is not None else None,
        'pretest_basis': profile['basis'] if profile is not None else None,
    })


@learning_api.get('/assignments/<id:assignment_id>/regular-work')
@authenticated('student')
def get_regular_work(assignment_id):
    visible_assignment(assignment_id)
    require_mode(assignment_id, g.user['id'], 'regular')
    return response(regular_data(regular_record(assignment_id, g.user['id'])))


@learning_api.post('/assignments/<id:assignment_id>/regular-work/start')
@authenticated('student')
def start_regular_work(assignment_id):
    visible_assignment(assignment_id)
    student_id = g.user['id']
    with write_transaction() as db:
        require_mode(assignment_id, student_id, 'regular')
        cursor = db.execute(
            '''INSERT INTO regular_work (assignment_id, student_id, started_at) VALUES (?, ?, ?)
               ON CONFLICT (assignment_id, student_id) DO NOTHING''', (assignment_id, student_id, utc_now()),
        )
        return response(regular_data(regular_record(assignment_id, student_id)), 201 if cursor.rowcount else 200)


@learning_api.put('/assignments/<id:assignment_id>/regular-work')
@authenticated('student')
def complete_regular_work(assignment_id):
    visible_assignment(assignment_id)
    content = field(json_body(), 'content', 8000)
    student_id = g.user['id']
    with write_transaction() as db:
        require_mode(assignment_id, student_id, 'regular')
        record = regular_record(assignment_id, student_id)
        if record is None:
            raise ApiError(409, 'regular_work_not_started', '请先开始常规作业。')
        if record['completed_at'] is not None:
            if record['content'] != content:
                raise ApiError(409, 'regular_work_completed', '常规作业已经提交。')
            return response(regular_data(record))
        db.execute(
            'UPDATE regular_work SET completed_at = ?, content = ? WHERE assignment_id = ? AND student_id = ?',
            (utc_now(), content, assignment_id, student_id),
        )
        return response(regular_data(regular_record(assignment_id, student_id)))


def quiz_questions(assignment_id, *, with_key=False):
    questions = rows(
        '''SELECT question_id, prompt, options_json, correct_option, knowledge_point,
                  dimension, points
           FROM quiz_questions WHERE assignment_id = ? ORDER BY question_id''', (assignment_id,),
    )
    for question in questions:
        question['options'] = json.loads(question.pop('options_json'))
        if question['knowledge_point'] is None:
            question['knowledge_point'] = UNCLASSIFIED_KNOWLEDGE_POINT
        if not with_key:
            del question['correct_option']
    return questions


@learning_api.get('/assignments/<id:assignment_id>/quiz/questions')
@authenticated('teacher')
def get_questions(assignment_id):
    visible_assignment(assignment_id)
    return response(quiz_questions(assignment_id, with_key=True))


@learning_api.put('/assignments/<id:assignment_id>/quiz/questions')
@authenticated('teacher')
def set_questions(assignment_id):
    assignment = visible_assignment(assignment_id)
    submitted = json_body().get('questions')
    if not isinstance(submitted, list) or not 1 <= len(submitted) <= 30:
        raise ApiError(400, 'invalid_request', 'questions 必须包含 1–30 道题。')
    questions = []
    for question_id, question in enumerate(submitted, 1):
        if not isinstance(question, dict):
            raise ApiError(400, 'invalid_request', '每道题必须是 JSON 对象。')
        options = question.get('options')
        if not isinstance(options, list) or not 2 <= len(options) <= 6:
            raise ApiError(400, 'invalid_request', '每道题必须有 2–6 个选项。')
        options = [field({'option': option}, 'option', 240) for option in options]
        key = question.get('correct_option')
        if len(set(options)) != len(options) or type(key) is not int or not 0 <= key < len(options):
            raise ApiError(400, 'invalid_request', '选项不能重复，correct_option 必须是有效的零基索引。')
        knowledge_point = question.get('knowledge_point') or assignment.get('knowledge_point_id')
        if not knowledge_point:
            knowledge_point = UNCLASSIFIED_KNOWLEDGE_POINT
        else:
            knowledge_point = field({'knowledge_point': knowledge_point}, 'knowledge_point', 80)
        raw_dimension = question.get('dimension')
        dimension = None
        if raw_dimension is not None:
            raw_dimension = field({'dimension': raw_dimension}, 'dimension', 20)
            try:
                dimension = normalize_dimension(raw_dimension)
            except ValueError:
                raise ApiError(400, 'invalid_request', 'dimension 必须是基础知识、原理理解或知识应用。') from None
        points = question.get('points', 1)
        if type(points) is not int or not 1 <= points <= PRETEST_MAX_POINTS:
            raise ApiError(400, 'invalid_request', 'points 必须是 1–100 的整数。')
        questions.append({
            'question_id': question_id, 'prompt': field(question, 'prompt', 600),
            'options': options, 'correct_option': key, 'knowledge_point': knowledge_point,
            'dimension': dimension, 'points': points,
        })
    with write_transaction() as db:
        if db.execute('SELECT 1 FROM quiz_attempts WHERE assignment_id = ? LIMIT 1', (assignment_id,)).fetchone():
            if quiz_questions(assignment_id, with_key=True) == questions:
                return response(questions)
            raise ApiError(409, 'quiz_locked', '已有学生开始测验，题目已锁定。')
        db.execute('DELETE FROM quiz_questions WHERE assignment_id = ?', (assignment_id,))
        db.executemany(
            '''INSERT INTO quiz_questions
               (assignment_id, question_id, prompt, options_json, correct_option,
                knowledge_point, dimension, points)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?)''',
            [(assignment_id, q['question_id'], q['prompt'], json.dumps(q['options'], ensure_ascii=False),
              q['correct_option'], q['knowledge_point'], q['dimension'], q['points']) for q in questions],
        )
        return response(questions)


def percent(correct, total):
    return round(correct * 100 / total, 2)


def attempt_data(attempt):
    if attempt is None:
        return None
    result = dict(attempt)
    completed = result['completed_at'] is not None
    result['status'] = 'completed' if completed else 'in_progress'
    result['duration_seconds'] = seconds_between(result['started_at'], result['completed_at'])
    result['accuracy_percent'] = percent(result['correct_count'], result['question_count']) if completed else None
    return result


def attempt_answers(assignment_id, student_id):
    answers = rows(
        '''SELECT question_id, selected_option, is_correct, answered_at FROM quiz_answers
           WHERE assignment_id = ? AND student_id = ? ORDER BY question_id''', (assignment_id, student_id),
    )
    for answer in answers:
        answer['is_correct'] = bool(answer['is_correct'])
    return answers


def quiz_data(assignment_id, student_id, attempt):
    return {'attempt': attempt_data(attempt), 'questions': quiz_questions(assignment_id),
            'answers': attempt_answers(assignment_id, student_id) if attempt['completed_at'] is not None else []}


@learning_api.get('/assignments/<id:assignment_id>/quiz')
@authenticated('student')
def get_quiz(assignment_id):
    visible_assignment(assignment_id)
    student_id = g.user['id']
    attempt = quiz_attempt(assignment_id, student_id)
    if attempt is None:
        return response(None)
    return response(quiz_data(assignment_id, student_id, attempt))


@learning_api.post('/assignments/<id:assignment_id>/quiz/start')
@authenticated('student')
def start_quiz(assignment_id):
    visible_assignment(assignment_id)
    student_id = g.user['id']
    with write_transaction() as db:
        mode = require_mode(assignment_id, student_id)
        attempt = quiz_attempt(assignment_id, student_id)
        if attempt is not None:
            return response(quiz_data(assignment_id, student_id, attempt))
        if not learning_completed(assignment_id, student_id, mode):
            raise ApiError(409, 'learning_incomplete', '请先完成你的学习任务。')
        questions = quiz_questions(assignment_id)
        if not questions:
            raise ApiError(409, 'quiz_unavailable', '教师尚未发布测验题目。')
        db.execute(
            '''INSERT INTO quiz_attempts
               (assignment_id, student_id, mode, started_at, question_count, total_points)
               VALUES (?, ?, ?, ?, ?, ?)''',
            (assignment_id, student_id, mode, utc_now(), len(questions),
             sum(question['points'] for question in questions)),
        )
        return response(quiz_data(assignment_id, student_id, quiz_attempt(assignment_id, student_id)), 201)


@learning_api.post('/assignments/<id:assignment_id>/quiz/submit')
@authenticated('student')
def submit_quiz(assignment_id):
    visible_assignment(assignment_id)
    submitted = json_body().get('answers')
    if not isinstance(submitted, list) or not 1 <= len(submitted) <= 30:
        raise ApiError(400, 'invalid_request', 'answers 必须包含 1–30 条作答。')
    selected = {}
    for item in submitted:
        if not isinstance(item, dict):
            raise ApiError(400, 'invalid_request', '每条作答必须是 JSON 对象。')
        question_id = id_field(item, 'question_id')
        choice = item.get('selected_option')
        if question_id in selected or type(choice) is not int or not 0 <= choice <= 5:
            raise ApiError(400, 'invalid_request', '题号不得重复，selected_option 必须是有效的零基索引。')
        selected[question_id] = choice
    student_id = g.user['id']
    with write_transaction() as db:
        attempt = quiz_attempt(assignment_id, student_id)
        if attempt is None:
            raise ApiError(409, 'quiz_not_started', '请先开始测验。')
        if attempt['completed_at'] is not None:
            saved = quiz_data(assignment_id, student_id, attempt)
            if selected != {a['question_id']: a['selected_option'] for a in saved['answers']}:
                raise ApiError(409, 'quiz_completed', '测验已提交，作答不能修改。')
            return response(saved)
        questions = {q['question_id']: q for q in quiz_questions(assignment_id, with_key=True)}
        if selected.keys() != questions.keys() or any(choice >= len(questions[qid]['options']) for qid, choice in selected.items()):
            raise ApiError(400, 'invalid_request', '请为本次测验的每道题选择一个有效选项。')
        outcomes = [(qid, choice, choice == questions[qid]['correct_option'],
                     questions[qid]['points'] if choice == questions[qid]['correct_option'] else 0)
                    for qid, choice in selected.items()]
        now = utc_now()
        db.executemany(
            '''INSERT INTO quiz_answers
               (assignment_id, student_id, question_id, selected_option, is_correct, answered_at)
               VALUES (?, ?, ?, ?, ?, ?)''',
            [(assignment_id, student_id, qid, choice, is_correct, now)
             for qid, choice, is_correct, _points in outcomes],
        )
        total_points = sum(question['points'] for question in questions.values())
        score_points = sum(outcome[3] for outcome in outcomes)
        db.execute(
            '''UPDATE quiz_attempts
               SET completed_at = ?, correct_count = ?, total_points = ?, score_points = ?, score_percent = ?
               WHERE assignment_id = ? AND student_id = ?''',
            (now, sum(outcome[2] for outcome in outcomes), total_points, score_points,
             percent(score_points, total_points), assignment_id, student_id),
        )
        return response(quiz_data(assignment_id, student_id, quiz_attempt(assignment_id, student_id)))


@learning_api.get('/me/quiz-history')
@authenticated('student')
def quiz_history():
    records = rows(
        '''SELECT qa.assignment_id, a.title, a.class_id, c.course_id, c.name AS class_name,
                  co.title AS course_name, qa.mode, qa.started_at, qa.completed_at,
                  qa.question_count, qa.correct_count, qa.total_points, qa.score_points, qa.score_percent
           FROM quiz_attempts qa
           JOIN assignments a ON a.id = qa.assignment_id
           JOIN classes c ON c.id = a.class_id
           JOIN courses co ON co.id = c.course_id
           WHERE qa.student_id = ? AND qa.completed_at IS NOT NULL
           ORDER BY qa.completed_at DESC, qa.assignment_id DESC
           LIMIT 100''', (g.user['id'],),
    )
    for record in records:
        record['status'] = 'completed'
        record['accuracy_percent'] = percent(record['correct_count'], record['question_count'])
        record['duration_seconds'] = seconds_between(record['started_at'], record['completed_at'])
    return response(records)


@learning_api.get('/sessions/<id:session_id>/evaluation')
@authenticated()
def get_evaluation(session_id):
    if g.user['role'] == 'student':
        own_session(session_id)
    else:
        session = require_row(get_db().execute(
            'SELECT assignment_id FROM teaching_sessions WHERE id = ?', (session_id,),
        ).fetchone())
        visible_assignment(session['assignment_id'])
    return response(evaluation_record(session_id))


def evaluation_record(session_id):
    row = get_db().execute('SELECT * FROM teaching_evaluations WHERE session_id = ?', (session_id,)).fetchone()
    return dict(row) if row is not None else None


@learning_api.post('/sessions/<id:session_id>/evaluation')
@authenticated('student')
def generate_evaluation(session_id):
    session = own_session(session_id)
    if session['ended_at'] is None:
        raise ApiError(409, 'session_incomplete', '请先结束讲题会话。')
    saved = evaluation_record(session_id)
    if saved is not None:
        return response(saved)
    assignment = session_assignment(session)
    config = current_app.config
    try:
        text = teaching_evaluation(config, assignment, session, session_messages(session_id))
    except TutorUnavailable:
        saved = evaluation_record(session_id)
        if saved is not None:
            return response(saved)
        raise ApiError(502, 'tutor_unavailable', '教学评价暂时不可用，请重试。') from None
    with write_transaction() as db:
        cursor = db.execute(
            '''INSERT INTO teaching_evaluations VALUES (?, ?, ?, ?)
               ON CONFLICT (session_id) DO NOTHING''', (session_id, text, config['AI_MODE'], utc_now()),
        )
        return response(evaluation_record(session_id), 201 if cursor.rowcount else 200)


def report_rows(assignment, student_id=None):
    return rows(
        '''WITH message_totals AS (
               SELECT s.student_id, SUM(m.role = 'user') AS teaching_turns, SUM(m.role = 'teacher') AS hint_count
               FROM teaching_sessions s JOIN messages m ON m.session_id = s.id
               WHERE s.assignment_id = :assignment_id GROUP BY s.student_id
           ), session_totals AS (
               SELECT student_id, COUNT(*) AS session_count, COUNT(ended_at) AS completed_sessions,
                      SUM(MAX(0, strftime('%s', ended_at) - strftime('%s', created_at))) AS teaching_seconds,
                      MIN(created_at) AS teaching_started_at, MAX(ended_at) AS teaching_last_ended_at
               FROM teaching_sessions WHERE assignment_id = :assignment_id GROUP BY student_id
           )
           SELECT u.id AS student_id, u.display_name,
                  CASE WHEN ex.assignment_id IS NULL THEN 'teaching' ELSE eg.mode END AS mode,
                  COALESCE(m.teaching_turns, 0) AS teaching_turns, COALESCE(m.hint_count, 0) AS hint_count,
                  COALESCE(s.session_count, 0) AS session_count, COALESCE(s.completed_sessions, 0) AS completed_sessions,
                  COALESCE(s.teaching_seconds, 0) AS teaching_seconds,
                  s.teaching_started_at, s.teaching_last_ended_at,
                  r.started_at AS regular_started_at, r.completed_at AS regular_completed_at,
                  q.started_at AS quiz_started_at, q.completed_at AS quiz_completed_at, q.question_count, q.correct_count,
                  q.total_points AS quiz_total_points, q.score_points AS quiz_score_points,
                  q.score_percent AS quiz_score_percent,
                  ev.session_id AS evaluation_session_id, ev.text AS evaluation_text,
                  ev.source AS evaluation_source, ev.created_at AS evaluation_created_at
           FROM enrollments e JOIN users u ON u.id = e.student_id
           LEFT JOIN assignment_experiments ex ON ex.assignment_id = :assignment_id
           LEFT JOIN experiment_groups eg ON eg.assignment_id = :assignment_id AND eg.student_id = u.id
           LEFT JOIN message_totals m ON m.student_id = u.id
           LEFT JOIN session_totals s ON s.student_id = u.id
           LEFT JOIN regular_work r ON r.assignment_id = :assignment_id AND r.student_id = u.id
           LEFT JOIN quiz_attempts q ON q.assignment_id = :assignment_id AND q.student_id = u.id
           LEFT JOIN teaching_evaluations ev ON ev.session_id = (
               SELECT se.id FROM teaching_sessions se JOIN teaching_evaluations te ON te.session_id = se.id
               WHERE se.assignment_id = :assignment_id AND se.student_id = u.id
               ORDER BY se.ended_at DESC, se.id DESC LIMIT 1
           )
           WHERE e.class_id = :class_id AND (:student_id IS NULL OR u.id = :student_id)
           ORDER BY u.id''',
        {'assignment_id': assignment['id'], 'class_id': assignment['class_id'], 'student_id': student_id},
    )


def assignment_reports(assignment, student_id=None):
    reports = []
    for row in report_rows(assignment, student_id):
        regular = row['mode'] == 'regular'
        learning_started = row['regular_started_at'] is not None if regular else row['session_count'] > 0
        learning_done = row['regular_completed_at'] is not None if regular else row['completed_sessions'] > 0
        regular_duration = seconds_between(row['regular_started_at'], row['regular_completed_at']) if regular else None
        quiz_done = row['quiz_completed_at'] is not None
        evaluation = None
        if row['evaluation_session_id'] is not None:
            evaluation = {key: row[f'evaluation_{key}'] for key in ('session_id', 'text', 'source', 'created_at')}
        reports.append({
            'assignment_id': assignment['id'], 'student_id': row['student_id'], 'display_name': row['display_name'],
            'mode': row['mode'], 'learning_started': learning_started, 'learning_completed': learning_done,
            'teaching_turns': row['teaching_turns'], 'hint_count': row['hint_count'], 'session_count': row['session_count'],
            'learning_seconds': (regular_duration or 0) if regular else row['teaching_seconds'],
            'learning_started_at': row['regular_started_at'] if regular else row['teaching_started_at'],
            'learning_completed_at': row['regular_completed_at'] if regular else row['teaching_last_ended_at'],
            'quiz_started_at': row['quiz_started_at'], 'quiz_completed_at': row['quiz_completed_at'],
            'quiz_duration_seconds': seconds_between(row['quiz_started_at'], row['quiz_completed_at']),
            'quiz_question_count': row['question_count'], 'quiz_correct_count': row['correct_count'],
            'quiz_accuracy_percent': percent(row['correct_count'], row['question_count']) if quiz_done else None,
            'quiz_total_points': row['quiz_total_points'], 'quiz_score_points': row['quiz_score_points'],
            'quiz_score_percent': row['quiz_score_percent'],
            'evaluation': evaluation,
        })
    return reports


def summarize(reports):
    completed = [row for row in reports if row['quiz_completed_at'] is not None]
    correct = sum(row['quiz_correct_count'] for row in completed)
    total = sum(row['quiz_question_count'] for row in completed)
    scores = [row['quiz_score_percent'] for row in completed if row['quiz_score_percent'] is not None]
    return {
        'students': len(reports), 'learning_started': sum(row['learning_started'] for row in reports),
        'learning_completed': sum(row['learning_completed'] for row in reports),
        'quiz_started': sum(row['quiz_started_at'] is not None for row in reports),
        'quiz_completed': len(completed),
        'average_accuracy_percent': percent(correct, total) if completed else None,
        'average_score_percent': round(sum(scores) / len(scores), 2) if scores else None,
        'score_sample_size': len(scores),
    }


@learning_api.get('/assignments/<id:assignment_id>/report')
@authenticated('student')
def student_report(assignment_id):
    assignment = visible_assignment(assignment_id)
    report = require_row(next(iter(assignment_reports(assignment, g.user['id'])), None))
    return response(reporting.enrich_report(assignment, report))


@learning_api.get('/assignments/<id:assignment_id>/reports')
@authenticated('teacher')
def teacher_reports(assignment_id):
    assignment = visible_assignment(assignment_id)
    reports = assignment_reports(assignment)
    selected_id = request.args.get('student_id')
    if selected_id is not None:
        if not selected_id.isascii() or not selected_id.isdecimal() or len(selected_id) > 19:
            raise ApiError(400, 'invalid_request', 'student_id 必须是有效的正整数 ID。')
        selected_id = id_field({'student_id': int(selected_id)}, 'student_id')
        require_row(get_db().execute(
            'SELECT 1 FROM enrollments WHERE class_id = ? AND student_id = ?',
            (assignment['class_id'], selected_id),
        ).fetchone())
        reports = [row for row in reports if row['student_id'] == selected_id]
    students = [reporting.enrich_report(assignment, report) for report in reports]
    return response({'assignment_id': assignment_id, 'summary': summarize(reports), 'students': students})


@learning_api.get('/classes/<id:class_id>/reports')
@authenticated('teacher')
def class_reports(class_id):
    visible_class(class_id)
    assignments = [{'assignment_id': assignment['id'], 'title': assignment['title'],
                    'summary': summarize(assignment_reports(assignment))}
                   for assignment in visible_assignments(class_id=class_id)]
    return response({'class_id': class_id, 'assignments': assignments})


def experiment_data(assignment):
    assignment_id = assignment['id']
    experiment = get_db().execute(
        'SELECT * FROM assignment_experiments WHERE assignment_id = ?', (assignment_id,),
    ).fetchone()
    if experiment is None:
        return None
    reports = assignment_reports(assignment)
    by_mode = {mode: [row for row in reports if row['mode'] == mode] for mode in MODES}
    metrics = {mode: summarize(group) for mode, group in by_mode.items()}
    regular, teaching = (metrics[mode]['average_accuracy_percent'] for mode in MODES)
    return {
        **dict(experiment), 'groups': {mode: [r['student_id'] for r in group] for mode, group in by_mode.items()},
        'unassigned_student_ids': [row['student_id'] for row in reports if row['mode'] is None],
        'statistics': metrics, 'teaching_minus_regular_percentage_points': (
            round(teaching - regular, 2) if teaching is not None and regular is not None else None
        ),
    }


@learning_api.get('/assignments/<id:assignment_id>/experiment')
@authenticated('teacher')
def get_experiment(assignment_id):
    return response(experiment_data(visible_assignment(assignment_id)))


def parse_experiment_groups(groups):
    if not isinstance(groups, dict) or set(groups) != set(MODES):
        raise ApiError(400, 'invalid_request', 'groups 必须包含 regular 和 teaching 两个分组。')
    desired = {}
    for mode, members in groups.items():
        if not isinstance(members, list):
            raise ApiError(400, 'invalid_request', '分组成员必须是学生 ID 数组。')
        for student_id in members:
            student_id = id_field({'student_id': student_id}, 'student_id')
            if student_id in desired:
                raise ApiError(400, 'invalid_request', '同一学生只能属于一个实验组。')
            desired[student_id] = mode
    return desired


def apply_experiment_groups(db, assignment, desired):
    """Validate and persist regular/teaching groups, reusing V0.2 rules.

    Must be called inside a write transaction. Returns True when the
    ``assignment_experiments`` row was created by this call.
    """
    assignment_id = assignment['id']
    roster = report_rows(assignment)
    if set(desired) != {row['student_id'] for row in roster}:
        raise ApiError(400, 'invalid_request', '分组必须覆盖当前班级全体学生，且不得包含其他班级成员。')
    for row in roster:
        student_id = row['student_id']
        if row['mode'] == desired[student_id]:
            continue
        plan = db.execute('SELECT 1 FROM lesson_plans WHERE assignment_id = ? AND student_id = ?',
                          (assignment_id, student_id)).fetchone()
        if row['session_count'] or row['regular_started_at'] or row['quiz_started_at'] or plan is not None:
            raise ApiError(409, 'group_locked', '已有学习记录的学生不能更换实验组。')
    now = utc_now()
    cursor = db.execute(
        'INSERT INTO assignment_experiments VALUES (?, ?) ON CONFLICT DO NOTHING', (assignment_id, now),
    )
    db.executemany(
        '''INSERT INTO experiment_groups VALUES (?, ?, ?, ?) ON CONFLICT (assignment_id, student_id) DO UPDATE
           SET mode = excluded.mode, assigned_at = excluded.assigned_at WHERE experiment_groups.mode != excluded.mode''',
        [(assignment_id, student_id, mode, now) for student_id, mode in desired.items()],
    )
    return bool(cursor.rowcount)


@learning_api.put('/assignments/<id:assignment_id>/experiment')
@authenticated('teacher')
def set_experiment(assignment_id):
    assignment = visible_assignment(assignment_id)
    desired = parse_experiment_groups(json_body().get('groups'))
    with write_transaction() as db:
        created = apply_experiment_groups(db, assignment, desired)
        # Keep the V0.4 standalone experiment participant snapshot in sync when
        # a teacher still uses the legacy per-assignment grouping endpoint.
        from experiments import sync_active_experiment_groups
        sync_active_experiment_groups(db, assignment_id, desired)
        return response(experiment_data(assignment), 201 if created else 200)
