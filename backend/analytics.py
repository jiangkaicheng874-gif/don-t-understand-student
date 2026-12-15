"""Teacher dashboard and class/assignment learning analytics."""

from flask import Blueprint, g, request

from app import ApiError, authenticated, id_field, visible_assignment, visible_class, visible_assignments
from cognitive import LEVEL_LABELS, round_percent
from db import get_db
import learning
import reporting


analytics_api = Blueprint('analytics', __name__, url_prefix='/api/v1')
LEVELS = ('weak', 'normal', 'strong')


def rate(part, total):
    return round_percent(part, total)


def weighted(values):
    pairs = [(value, weight) for value, weight in values if value is not None and weight]
    if not pairs:
        return None, 0
    total_weight = sum(weight for _, weight in pairs)
    if total_weight == 0:
        return None, 0
    return round(sum(value * weight for value, weight in pairs) / total_weight, 2), total_weight


def _knowledge_point_rows(assignment_id, table, answers_table, kind):
    if kind == 'pretest':
        sql = f'''
            SELECT q.knowledge_point,
                   COUNT(a.question_id) AS answered_count,
                   SUM(a.is_correct) AS correct_count,
                   SUM(q.points) AS total_points,
                   SUM(a.points_earned) AS score_points,
                   COUNT(DISTINCT a.student_id) AS student_count
            FROM {table} q JOIN {answers_table} a
              ON a.assignment_id = q.assignment_id AND a.question_id = q.question_id
            WHERE q.assignment_id = ?
            GROUP BY q.knowledge_point
            ORDER BY q.knowledge_point
        '''
    else:
        sql = f'''
            SELECT COALESCE(q.knowledge_point, '未分类') AS knowledge_point,
                   COUNT(a.question_id) AS answered_count,
                   SUM(a.is_correct) AS correct_count,
                   SUM(q.points) AS total_points,
                   SUM(CASE WHEN a.is_correct = 1 THEN q.points ELSE 0 END) AS score_points,
                   COUNT(DISTINCT a.student_id) AS student_count
            FROM {table} q JOIN {answers_table} a
              ON a.assignment_id = q.assignment_id AND a.question_id = q.question_id
            WHERE q.assignment_id = ?
            GROUP BY COALESCE(q.knowledge_point, '未分类')
            ORDER BY knowledge_point
        '''
    records = [dict(row) for row in get_db().execute(sql, (assignment_id,))]
    for record in records:
        record['score_percent'] = round_percent(record['score_points'], record['total_points'])
        record['correct_rate_percent'] = round_percent(record['correct_count'], record['answered_count'])
    return records


def assignment_metrics(assignment, reports=None):
    """Return transparent metrics with explicit denominators for one assignment."""
    reports = learning.assignment_reports(assignment) if reports is None else reports
    student_count = len(reports)
    db = get_db()
    profiles = {
        row['student_id']: row for row in db.execute(
            'SELECT * FROM cognitive_profiles WHERE assignment_id = ?', (assignment['id'],),
        )
    }
    pretest_configured = db.execute(
        'SELECT 1 FROM pretest_questions WHERE assignment_id = ? LIMIT 1', (assignment['id'],),
    ).fetchone() is not None
    posttest_configured = db.execute(
        'SELECT 1 FROM quiz_questions WHERE assignment_id = ? LIMIT 1', (assignment['id'],),
    ).fetchone() is not None

    learning_started = sum(1 for row in reports if row['learning_started'])
    learning_completed = sum(1 for row in reports if row['learning_completed'])

    pretest_profiles = [profiles[row['student_id']] for row in reports if row['student_id'] in profiles]
    pretest_levels = {level: 0 for level in LEVELS}
    for profile in pretest_profiles:
        if profile['level'] in pretest_levels:
            pretest_levels[profile['level']] += 1
    pretest_scores = [profile['score_percent'] for profile in pretest_profiles]
    pretest_average = round(sum(pretest_scores) / len(pretest_scores), 2) if pretest_scores else None

    completed_reports = [row for row in reports if row['quiz_completed_at'] is not None]
    posttest_scores = []
    for row in completed_reports:
        score = row['quiz_score_percent']
        if score is None:
            score = row['quiz_accuracy_percent']
        if score is not None:
            posttest_scores.append(score)
    posttest_average = round(sum(posttest_scores) / len(posttest_scores), 2) if posttest_scores else None
    posttest_correct = sum(row['quiz_correct_count'] or 0 for row in completed_reports)
    posttest_questions = sum(row['quiz_question_count'] or 0 for row in completed_reports)

    gains = []
    for row in reports:
        profile = profiles.get(row['student_id'])
        if profile is None or row['quiz_completed_at'] is None:
            continue
        post_score = row['quiz_score_percent']
        if post_score is None:
            post_score = row['quiz_accuracy_percent']
        if post_score is not None:
            gains.append(post_score - profile['score_percent'])
    gain_average = round(sum(gains) / len(gains), 2) if gains else None

    completed_for_teaching = [row for row in reports if row['learning_completed']]
    teaching_seconds = sum(row['learning_seconds'] or 0 for row in completed_for_teaching)
    teaching_turns = sum(row['teaching_turns'] or 0 for row in completed_for_teaching)
    hint_count = sum(row['hint_count'] or 0 for row in completed_for_teaching)
    teaching_sample = len(completed_for_teaching)

    return {
        'assignment_id': assignment['id'],
        'title': assignment.get('title'),
        'class_id': assignment.get('class_id'),
        'published_at': assignment.get('published_at'),
        'due_at': assignment.get('due_at'),
        'student_count': student_count,
        'learning': {
            'started': learning_started,
            'completed': learning_completed,
            'sample_size': student_count,
            'completion_rate_percent': rate(learning_completed, student_count),
        },
        'pretest': {
            'configured': pretest_configured,
            'completed': len(pretest_profiles),
            'completed_sample_size': len(pretest_profiles),
            'eligible_sample_size': student_count,
            'completion_rate_percent': rate(len(pretest_profiles), student_count) if pretest_configured else None,
            'average_score_percent': pretest_average,
            'average_sample_size': len(pretest_scores),
            'levels': {**pretest_levels, 'unassessed': student_count - len(pretest_profiles)},
        },
        'posttest': {
            'configured': posttest_configured,
            'completed': len(completed_reports),
            'completed_sample_size': len(completed_reports),
            'eligible_sample_size': student_count,
            'completion_rate_percent': rate(len(completed_reports), student_count) if posttest_configured else None,
            'average_score_percent': posttest_average,
            'average_sample_size': len(posttest_scores),
            'average_accuracy_percent': rate(posttest_correct, posttest_questions),
            'total_correct_count': posttest_correct,
            'total_question_count': posttest_questions,
        },
        'learning_gain': {
            'paired_sample_size': len(gains),
            'average_percentage_points': gain_average,
        },
        'knowledge_points': {
            'pretest': _knowledge_point_rows(assignment['id'], 'pretest_questions', 'pretest_answers', 'pretest'),
            'posttest': _knowledge_point_rows(assignment['id'], 'quiz_questions', 'quiz_answers', 'posttest'),
        },
        'teaching': {
            'completed_sample_size': teaching_sample,
            'total_learning_seconds': teaching_seconds,
            'average_learning_seconds': round(teaching_seconds / teaching_sample, 2) if teaching_sample else None,
            'total_teaching_turns': teaching_turns,
            'average_teaching_turns': round(teaching_turns / teaching_sample, 2) if teaching_sample else None,
            'total_hint_count': hint_count,
            'average_hint_count': round(hint_count / teaching_sample, 2) if teaching_sample else None,
        },
        'misconceptions': reporting.assignment_misconceptions(assignment['id']),
    }


def _merge_knowledge_points(assignment_metrics_list):
    merged = {}
    for metrics in assignment_metrics_list:
        for kind in ('pretest', 'posttest'):
            for item in metrics['knowledge_points'][kind]:
                key = (kind, item['knowledge_point'])
                target = merged.setdefault(key, {
                    'knowledge_point': item['knowledge_point'], 'answered_count': 0,
                    'correct_count': 0, 'total_points': 0, 'score_points': 0,
                    'assignment_count': 0,
                })
                target['answered_count'] += item['answered_count']
                target['correct_count'] += item['correct_count']
                target['total_points'] += item['total_points']
                target['score_points'] += item['score_points']
                target['assignment_count'] += 1
    result = {'pretest': [], 'posttest': []}
    for (kind, _name), item in merged.items():
        item['score_percent'] = round_percent(item['score_points'], item['total_points'])
        item['correct_rate_percent'] = round_percent(item['correct_count'], item['answered_count'])
        result[kind].append(item)
    for kind in result:
        result[kind].sort(key=lambda item: (item['knowledge_point'] is None, item['knowledge_point']))
    return result


def class_analytics(class_id):
    class_row = visible_class(class_id)
    assignments = visible_assignments(class_id=class_id)
    per_assignment = [assignment_metrics(assignment) for assignment in assignments]
    roster_count = get_db().execute(
        'SELECT COUNT(*) FROM enrollments WHERE class_id = ?', (class_id,),
    ).fetchone()[0]
    total_pairs = sum(item['student_count'] for item in per_assignment)

    def total(key, subkey):
        return sum(item[key][subkey] for item in per_assignment)

    learning_completed = total('learning', 'completed')
    pretest_eligible = sum(item['student_count'] for item in per_assignment if item['pretest']['configured'])
    pretest_completed = sum(item['pretest']['completed'] for item in per_assignment)
    pretest_average, pretest_sample = weighted([
        (item['pretest']['average_score_percent'], item['pretest']['average_sample_size'])
        for item in per_assignment
    ])
    posttest_eligible = sum(item['student_count'] for item in per_assignment if item['posttest']['configured'])
    posttest_completed = sum(item['posttest']['completed'] for item in per_assignment)
    posttest_average, posttest_sample = weighted([
        (item['posttest']['average_score_percent'], item['posttest']['average_sample_size'])
        for item in per_assignment
    ])
    posttest_correct = sum(item['posttest']['total_correct_count'] for item in per_assignment)
    posttest_questions = sum(item['posttest']['total_question_count'] for item in per_assignment)
    gain_average, gain_sample = weighted([
        (item['learning_gain']['average_percentage_points'], item['learning_gain']['paired_sample_size'])
        for item in per_assignment
    ])
    teaching_seconds = sum(item['teaching']['total_learning_seconds'] for item in per_assignment)
    teaching_turns = sum(item['teaching']['total_teaching_turns'] for item in per_assignment)
    teaching_hints = sum(item['teaching']['total_hint_count'] for item in per_assignment)
    teaching_sample = sum(item['teaching']['completed_sample_size'] for item in per_assignment)

    latest_profiles = {}
    for row in get_db().execute(
        '''SELECT cp.student_id, cp.level, cp.assessed_at
           FROM cognitive_profiles cp JOIN assignments a ON a.id = cp.assignment_id
           WHERE a.class_id = ? ORDER BY cp.assessed_at, cp.student_id''', (class_id,),
    ):
        latest_profiles[row['student_id']] = row
    levels = {level: 0 for level in LEVELS}
    for profile in latest_profiles.values():
        if profile['level'] in levels:
            levels[profile['level']] += 1

    misconception_groups = {}
    for metrics in per_assignment:
        for item in metrics['misconceptions']:
            target = misconception_groups.setdefault(item['text'], {
                'text': item['text'], 'student_ids': set(), 'session_ids': set(), 'assignment_ids': set(),
            })
            target['student_ids'].update(item['student_ids'])
            target['session_ids'].update(item['session_ids'])
            target['assignment_ids'].add(metrics['assignment_id'])
    misconceptions = [
        {'text': item['text'], 'student_count': len(item['student_ids']),
         'student_ids': sorted(item['student_ids']), 'session_ids': sorted(item['session_ids']),
         'assignment_ids': sorted(item['assignment_ids'])}
        for item in sorted(misconception_groups.values(),
                           key=lambda item: (-len(item['student_ids']), item['text']))
    ]

    return {
        'class_id': class_id,
        'class_name': class_row['name'],
        'course_id': class_row['course_id'],
        'student_count': roster_count,
        'assignment_count': len(per_assignment),
        'aggregate': {
            'learning': {
                'completed': learning_completed, 'sample_size': total_pairs,
                'completion_rate_percent': rate(learning_completed, total_pairs),
                'note': '分母为当前班级学生数 × 作业数（学生-作业对）。',
            },
            'pretest': {
                'completed': pretest_completed, 'eligible_sample_size': pretest_eligible,
                'completion_rate_percent': rate(pretest_completed, pretest_eligible),
                'average_score_percent': pretest_average, 'average_sample_size': pretest_sample,
            },
            'posttest': {
                'completed': posttest_completed, 'eligible_sample_size': posttest_eligible,
                'completion_rate_percent': rate(posttest_completed, posttest_eligible),
                'average_score_percent': posttest_average, 'average_sample_size': posttest_sample,
                'average_accuracy_percent': rate(posttest_correct, posttest_questions),
                'total_correct_count': posttest_correct, 'total_question_count': posttest_questions,
            },
            'learning_gain': {
                'paired_sample_size': gain_sample, 'average_percentage_points': gain_average,
                'note': '仅统计同时完成前测与后测的学生-作业对。',
            },
            'cognitive_levels': {
                'sample_size': roster_count, 'assessed_students': len(latest_profiles),
                'unassessed_students': roster_count - len(latest_profiles),
                'levels': levels,
                'note': '每个学生取最近一次已完成前测的认知等级。',
            },
            'teaching': {
                'completed_sample_size': teaching_sample,
                'total_learning_seconds': teaching_seconds,
                'average_learning_seconds': round(teaching_seconds / teaching_sample, 2) if teaching_sample else None,
                'total_teaching_turns': teaching_turns,
                'average_teaching_turns': round(teaching_turns / teaching_sample, 2) if teaching_sample else None,
                'total_hint_count': teaching_hints,
                'average_hint_count': round(teaching_hints / teaching_sample, 2) if teaching_sample else None,
            },
            'knowledge_points': _merge_knowledge_points(per_assignment),
            'misconceptions': misconceptions,
        },
        'assignments': per_assignment,
    }


def _scope_assignments(teacher_id, course_id=None, class_id=None):
    sql = '''SELECT a.id, a.class_id, c.course_id, a.title, a.question, a.requirements,
                    a.knowledge_point_id, a.due_at, a.published_at,
                    c.name AS class_name, co.title AS course_name
             FROM assignments a
             JOIN classes c ON c.id = a.class_id
             JOIN courses co ON co.id = c.course_id
             WHERE co.teacher_id = ?'''
    params = [teacher_id]
    if course_id is not None:
        sql += ' AND c.course_id = ?'
        params.append(course_id)
    if class_id is not None:
        sql += ' AND c.id = ?'
        params.append(class_id)
    return [dict(row) for row in get_db().execute(sql + ' ORDER BY a.published_at DESC, a.id DESC', params)]


def teacher_dashboard(teacher_id, course_id=None, class_id=None):
    db = get_db()
    assignments = _scope_assignments(teacher_id, course_id=course_id, class_id=class_id)
    metrics = [assignment_metrics(assignment) for assignment in assignments]

    course_filter = ' AND c.course_id = ?' if course_id is not None else ''
    class_filter = ' AND c.id = ?' if class_id is not None else ''
    params = [teacher_id]
    if course_id is not None:
        params.append(course_id)
    if class_id is not None:
        params.append(class_id)

    class_count = db.execute(
        f'''SELECT COUNT(*) FROM classes c JOIN courses co ON co.id = c.course_id
            WHERE co.teacher_id = ?{course_filter}{class_filter}''', params,
    ).fetchone()[0]
    student_count = db.execute(
        f'''SELECT COUNT(DISTINCT e.student_id) FROM enrollments e
            JOIN classes c ON c.id = e.class_id JOIN courses co ON co.id = c.course_id
            WHERE co.teacher_id = ?{course_filter}{class_filter}''', params,
    ).fetchone()[0]
    enrollment_count = db.execute(
        f'''SELECT COUNT(*) FROM enrollments e
            JOIN classes c ON c.id = e.class_id JOIN courses co ON co.id = c.course_id
            WHERE co.teacher_id = ?{course_filter}{class_filter}''', params,
    ).fetchone()[0]
    course_count = db.execute(
        'SELECT COUNT(*) FROM courses WHERE teacher_id = ?', (teacher_id,),
    ).fetchone()[0]
    if course_id is not None:
        course_count = 1

    total_pairs = sum(item['student_count'] for item in metrics)
    learning_completed = sum(item['learning']['completed'] for item in metrics)

    pretest_assignments = [item for item in metrics if item['pretest']['configured']]
    pretest_eligible = sum(item['student_count'] for item in pretest_assignments)
    pretest_completed = sum(item['pretest']['completed'] for item in pretest_assignments)
    pretest_average, pretest_sample = weighted([
        (item['pretest']['average_score_percent'], item['pretest']['average_sample_size'])
        for item in pretest_assignments
    ])
    posttest_assignments = [item for item in metrics if item['posttest']['configured']]
    posttest_eligible = sum(item['student_count'] for item in posttest_assignments)
    posttest_completed = sum(item['posttest']['completed'] for item in posttest_assignments)
    posttest_average, posttest_sample = weighted([
        (item['posttest']['average_score_percent'], item['posttest']['average_sample_size'])
        for item in posttest_assignments
    ])
    posttest_correct = sum(item['posttest']['total_correct_count'] for item in posttest_assignments)
    posttest_questions = sum(item['posttest']['total_question_count'] for item in posttest_assignments)
    gain_average, gain_sample = weighted([
        (item['learning_gain']['average_percentage_points'], item['learning_gain']['paired_sample_size'])
        for item in metrics
    ])

    recent = []
    for assignment, item in zip(assignments, metrics):
        recent.append({
            'assignment_id': item['assignment_id'],
            'title': assignment['title'],
            'class_id': assignment['class_id'],
            'class_name': assignment['class_name'],
            'course_id': assignment['course_id'],
            'course_name': assignment['course_name'],
            'published_at': assignment['published_at'],
            'due_at': assignment['due_at'],
            'student_count': item['student_count'],
            'learning_completed': item['learning']['completed'],
            'learning_completion_rate_percent': item['learning']['completion_rate_percent'],
            'pretest_configured': item['pretest']['configured'],
            'pretest_completed': item['pretest']['completed'],
            'pretest_average_score_percent': item['pretest']['average_score_percent'],
            'posttest_configured': item['posttest']['configured'],
            'posttest_completed': item['posttest']['completed'],
            'posttest_completion_rate_percent': item['posttest']['completion_rate_percent'],
            'posttest_average_score_percent': item['posttest']['average_score_percent'],
            'posttest_average_accuracy_percent': item['posttest']['average_accuracy_percent'],
        })
    return {
        'teacher_id': teacher_id,
        'filters': {'course_id': course_id, 'class_id': class_id},
        'counts': {
            'courses': course_count,
            'classes': class_count,
            'students': student_count,
            'student_enrollments': enrollment_count,
            'assignments': len(assignments),
        },
        'completion': {
            'assignment_learning': {
                'completed': learning_completed, 'sample_size': total_pairs,
                'rate_percent': rate(learning_completed, total_pairs),
                'note': '作业完成率按学习环节完成人数计算；分母为学生-作业对。',
            },
            'pretest': {
                'completed': pretest_completed, 'eligible_sample_size': pretest_eligible,
                'rate_percent': rate(pretest_completed, pretest_eligible),
            },
            'posttest': {
                'completed': posttest_completed, 'eligible_sample_size': posttest_eligible,
                'rate_percent': rate(posttest_completed, posttest_eligible),
            },
        },
        'averages': {
            'posttest_score_percent': {'value': posttest_average, 'sample_size': posttest_sample},
            'posttest_accuracy_percent': {
                'value': rate(posttest_correct, posttest_questions), 'sample_size': posttest_completed,
            },
            'pretest_score_percent': {'value': pretest_average, 'sample_size': pretest_sample},
            'learning_gain_percentage_points': {'value': gain_average, 'sample_size': gain_sample},
        },
        'recent_assignments': recent[:10],
    }


@analytics_api.get('/assignments/<id:assignment_id>/analytics')
@authenticated('teacher')
def assignment_analytics(assignment_id):
    return {'data': assignment_metrics(visible_assignment(assignment_id))}, 200


@analytics_api.get('/classes/<id:class_id>/analytics')
@authenticated('teacher')
def class_analytics_route(class_id):
    return {'data': class_analytics(class_id)}, 200


@analytics_api.get('/teacher/dashboard')
@authenticated('teacher')
def dashboard():
    course_id = request.args.get('course_id')
    class_id = request.args.get('class_id')
    if course_id is not None:
        if not course_id.isascii() or not course_id.isdecimal() or len(course_id) > 19:
            raise ApiError(400, 'invalid_request', 'course_id 必须是有效的正整数 ID。')
        course_id = id_field({'course_id': int(course_id)}, 'course_id')
        if get_db().execute(
                'SELECT 1 FROM courses WHERE id = ? AND teacher_id = ?', (course_id, g.user['id']),
        ).fetchone() is None:
            raise ApiError(404, 'not_found', '记录不存在。')
    if class_id is not None:
        if not class_id.isascii() or not class_id.isdecimal() or len(class_id) > 19:
            raise ApiError(400, 'invalid_request', 'class_id 必须是有效的正整数 ID。')
        class_id = id_field({'class_id': int(class_id)}, 'class_id')
        class_row = visible_class(class_id)
        if course_id is not None and class_row['course_id'] != course_id:
            raise ApiError(400, 'invalid_request', 'class_id 不属于指定课程。')
    return {'data': teacher_dashboard(g.user['id'], course_id=course_id, class_id=class_id)}, 200
