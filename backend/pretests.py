"""Independent cognitive pretest endpoints and cognitive profile helpers."""

import json
from datetime import datetime

from flask import Blueprint, g, request

from app import (
    ApiError, authenticated, field, id_field, json_body, require_row, response, rows, visible_assignment,
)
from cognitive import (
    DIMENSIONS, LEVEL_BASIS, LEVEL_LABELS, NORMAL_BELOW_PERCENT, PRETEST_MAX_OPTIONS, PRETEST_MAX_POINTS,
    PRETEST_MAX_QUESTIONS, WEAK_BELOW_PERCENT, WEAK_KNOWLEDGE_BELOW_PERCENT, classify, normalize_dimension,
    round_percent,
)
from db import get_db, utc_now, write_transaction


pretests_api = Blueprint('pretests', __name__, url_prefix='/api/v1')


def seconds_between(started_at, completed_at):
    if started_at is None or completed_at is None:
        return None
    try:
        return max(0, int((datetime.fromisoformat(completed_at) - datetime.fromisoformat(started_at)).total_seconds()))
    except (TypeError, ValueError):
        return None


def question_row(row, *, with_key):
    question = dict(row)
    question['options'] = json.loads(question.pop('options_json'))
    if not with_key:
        del question['correct_option']
    return question


def pretest_questions(assignment_id, *, with_key=False):
    return [
        question_row(row, with_key=with_key)
        for row in rows(
            '''SELECT question_id, prompt, options_json, correct_option, knowledge_point,
                      dimension, points
               FROM pretest_questions WHERE assignment_id = ? ORDER BY question_id''',
            (assignment_id,),
        )
    ]


def pretest_configured(assignment_id):
    return get_db().execute(
        'SELECT 1 FROM pretest_questions WHERE assignment_id = ? LIMIT 1', (assignment_id,),
    ).fetchone() is not None


def pretest_attempt(assignment_id, student_id):
    return get_db().execute(
        'SELECT * FROM pretest_attempts WHERE assignment_id = ? AND student_id = ?',
        (assignment_id, student_id),
    ).fetchone()


def attempt_data(attempt):
    if attempt is None:
        return None
    result = dict(attempt)
    result['status'] = 'completed' if result['completed_at'] is not None else 'in_progress'
    result['duration_seconds'] = seconds_between(result['started_at'], result['completed_at'])
    return result


def pretest_answers(assignment_id, student_id):
    records = rows(
        '''SELECT question_id, selected_option, is_correct, points_earned, answered_at
           FROM pretest_answers WHERE assignment_id = ? AND student_id = ?
           ORDER BY question_id''',
        (assignment_id, student_id),
    )
    for record in records:
        record['is_correct'] = bool(record['is_correct'])
    return records


def _knowledge_point_rows(assignment_id, student_id):
    result = rows(
        '''SELECT q.knowledge_point,
                  COUNT(a.question_id) AS question_count,
                  SUM(a.is_correct) AS correct_count,
                  SUM(q.points) AS total_points,
                  SUM(a.points_earned) AS score_points
           FROM pretest_questions q
           JOIN pretest_answers a
             ON a.assignment_id = q.assignment_id AND a.question_id = q.question_id
           WHERE q.assignment_id = ? AND a.student_id = ?
           GROUP BY q.knowledge_point
           ORDER BY q.knowledge_point''',
        (assignment_id, student_id),
    )
    for record in result:
        record['score_percent'] = round_percent(record['score_points'], record['total_points'])
    return result


def profile_data(assignment_id, student_id):
    row = get_db().execute(
        'SELECT * FROM cognitive_profiles WHERE assignment_id = ? AND student_id = ?',
        (assignment_id, student_id),
    ).fetchone()
    if row is None:
        return None
    profile = dict(row)
    weak = json.loads(profile.pop('weak_knowledge_points_json'))
    attempt = pretest_attempt(assignment_id, student_id)
    dimensions = {}
    for key, label in (('basic', '基础知识'), ('principle', '原理理解'), ('application', '知识应用')):
        points = profile[f'{key}_points']
        total = profile[f'{key}_total']
        dimensions[key] = {
            'label': label,
            'score_points': points,
            'total_points': total,
            'score_percent': profile[f'{key}_percent'],
            'question_count': profile[f'{key}_question_count'],
        }
    for key in ('basic_points', 'basic_total', 'basic_percent', 'basic_question_count',
                'principle_points', 'principle_total', 'principle_percent', 'principle_question_count',
                'application_points', 'application_total', 'application_percent', 'application_question_count'):
        profile.pop(key, None)
    profile.update({
        'dimension_scores': dimensions,
        'weak_knowledge_points': weak,
        'knowledge_points': _knowledge_point_rows(assignment_id, student_id),
        'question_count': attempt['question_count'] if attempt is not None else None,
        'duration_seconds': seconds_between(attempt['started_at'], attempt['completed_at']) if attempt is not None else None,
    })
    return profile


def profile_basis_for(assignment_id, student_id):
    row = get_db().execute(
        'SELECT basis FROM cognitive_profiles WHERE assignment_id = ? AND student_id = ?',
        (assignment_id, student_id),
    ).fetchone()
    return row['basis'] if row is not None else None


def pretest_state(assignment_id, student_id):
    questions = pretest_questions(assignment_id)
    attempt = pretest_attempt(assignment_id, student_id)
    completed = attempt is not None and attempt['completed_at'] is not None
    return {
        'assignment_id': assignment_id,
        'configured': bool(questions),
        'attempt': attempt_data(attempt),
        'questions': questions,
        'answers': pretest_answers(assignment_id, student_id) if completed else [],
        'profile': profile_data(assignment_id, student_id) if completed else None,
    }


def _question_payload(question, assignment, question_id):
    if not isinstance(question, dict):
        raise ApiError(400, 'invalid_request', '每道题必须是 JSON 对象。')
    options = question.get('options')
    if not isinstance(options, list) or not 2 <= len(options) <= PRETEST_MAX_OPTIONS:
        raise ApiError(400, 'invalid_request', '每道题必须有 2–6 个选项。')
    options = [field({'option': option}, 'option', 240) for option in options]
    key = question.get('correct_option')
    if len(set(options)) != len(options) or type(key) is not int or not 0 <= key < len(options):
        raise ApiError(400, 'invalid_request', '选项不能重复，correct_option 必须是有效的零基索引。')
    knowledge_point = question.get('knowledge_point') or assignment.get('knowledge_point_id')
    if knowledge_point is None or knowledge_point == '':
        raise ApiError(400, 'invalid_request', '每道前测题都必须设置 knowledge_point。')
    knowledge_point = field({'knowledge_point': knowledge_point}, 'knowledge_point', 80)
    raw_dimension = question.get('dimension')
    if raw_dimension is None:
        raise ApiError(400, 'invalid_request', '每道前测题都必须设置 dimension。')
    raw_dimension = field({'dimension': raw_dimension}, 'dimension', 20)
    try:
        dimension = normalize_dimension(raw_dimension)
    except ValueError:
        raise ApiError(400, 'invalid_request', 'dimension 必须是基础知识、原理理解或知识应用。') from None
    points = question.get('points', 1)
    if type(points) is not int or not 1 <= points <= PRETEST_MAX_POINTS:
        raise ApiError(400, 'invalid_request', 'points 必须是 1–100 的整数。')
    return {
        'question_id': question_id,
        'prompt': field(question, 'prompt', 600),
        'options': options,
        'correct_option': key,
        'knowledge_point': knowledge_point,
        'dimension': dimension,
        'points': points,
    }


@pretests_api.get('/cognitive/config')
@authenticated()
def get_cognitive_config():
    return response({
        'thresholds': {
            'weak_below_percent': WEAK_BELOW_PERCENT,
            'normal_below_percent': NORMAL_BELOW_PERCENT,
            'weak_knowledge_below_percent': WEAK_KNOWLEDGE_BELOW_PERCENT,
        },
        'dimensions': [{'key': key, 'label': label} for key, label in DIMENSIONS.items()],
        'levels': [
            {'level': 'weak', 'label': LEVEL_LABELS['weak'], 'basis': LEVEL_BASIS['weak'],
             'minimum_percent': 0, 'maximum_percent_exclusive': WEAK_BELOW_PERCENT},
            {'level': 'normal', 'label': LEVEL_LABELS['normal'], 'basis': LEVEL_BASIS['normal'],
             'minimum_percent': WEAK_BELOW_PERCENT, 'maximum_percent_exclusive': NORMAL_BELOW_PERCENT},
            {'level': 'strong', 'label': LEVEL_LABELS['strong'], 'basis': LEVEL_BASIS['strong'],
             'minimum_percent': NORMAL_BELOW_PERCENT, 'maximum_percent_exclusive': 100},
        ],
        'pretest_limits': {
            'max_questions': PRETEST_MAX_QUESTIONS,
            'max_options': PRETEST_MAX_OPTIONS,
            'max_points_per_question': PRETEST_MAX_POINTS,
        },
    })


@pretests_api.get('/assignments/<id:assignment_id>/pretest/questions')
@authenticated()
def get_pretest_questions(assignment_id):
    visible_assignment(assignment_id)
    # Teachers see the answer key for configuration; students never do.
    return response(pretest_questions(assignment_id, with_key=g.user['role'] == 'teacher'))


@pretests_api.put('/assignments/<id:assignment_id>/pretest/questions')
@authenticated('teacher')
def set_pretest_questions(assignment_id):
    assignment = visible_assignment(assignment_id)
    submitted = json_body().get('questions')
    if not isinstance(submitted, list) or not 1 <= len(submitted) <= PRETEST_MAX_QUESTIONS:
        raise ApiError(400, 'invalid_request', 'questions 必须包含 1–30 道题。')
    questions = [_question_payload(question, assignment, question_id)
                 for question_id, question in enumerate(submitted, 1)]
    with write_transaction() as db:
        if db.execute('SELECT 1 FROM pretest_attempts WHERE assignment_id = ? LIMIT 1', (assignment_id,)).fetchone():
            if pretest_questions(assignment_id, with_key=True) == questions:
                return response(questions)
            raise ApiError(409, 'pretest_locked', '已有学生开始前测，题目已锁定。')
        db.execute('DELETE FROM pretest_questions WHERE assignment_id = ?', (assignment_id,))
        db.executemany(
            '''INSERT INTO pretest_questions
               (assignment_id, question_id, prompt, options_json, correct_option,
                knowledge_point, dimension, points)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?)''',
            [(assignment_id, q['question_id'], q['prompt'], json.dumps(q['options'], ensure_ascii=False),
              q['correct_option'], q['knowledge_point'], q['dimension'], q['points']) for q in questions],
        )
        return response(questions)


@pretests_api.get('/assignments/<id:assignment_id>/pretest')
@authenticated('student')
def get_pretest(assignment_id):
    visible_assignment(assignment_id)
    return response(pretest_state(assignment_id, g.user['id']))


@pretests_api.post('/assignments/<id:assignment_id>/pretest/start')
@authenticated('student')
def start_pretest(assignment_id):
    visible_assignment(assignment_id)
    student_id = g.user['id']
    with write_transaction() as db:
        attempt = pretest_attempt(assignment_id, student_id)
        if attempt is not None:
            return response(pretest_state(assignment_id, student_id))
        questions = pretest_questions(assignment_id, with_key=True)
        if not questions:
            raise ApiError(409, 'pretest_unavailable', '教师尚未发布前测题目。')
        db.execute(
            '''INSERT INTO pretest_attempts
               (assignment_id, student_id, started_at, question_count)
               VALUES (?, ?, ?, ?)''',
            (assignment_id, student_id, utc_now(), len(questions)),
        )
        return response(pretest_state(assignment_id, student_id), 201)


def _profile_fields(questions, answers, assignment_id, student_id, *, started_at, completed_at):
    totals = {key: [0, 0, 0] for key in ('basic', 'principle', 'application')}
    knowledge_points = {}
    total_points = 0
    score_points = 0
    for question in questions:
        answer = answers[question['question_id']]
        points = question['points']
        earned = points if answer['is_correct'] else 0
        total_points += points
        score_points += earned
        dimension = totals[question['dimension']]
        dimension[0] += earned
        dimension[1] += points
        dimension[2] += 1
        stats = knowledge_points.setdefault(
            question['knowledge_point'], {'question_count': 0, 'correct_count': 0,
                                          'total_points': 0, 'score_points': 0},
        )
        stats['question_count'] += 1
        stats['correct_count'] += int(answer['is_correct'])
        stats['total_points'] += points
        stats['score_points'] += earned
    score_percent = round_percent(score_points, total_points)
    level, level_label, basis = classify(score_percent)
    weak = []
    for name, stats in knowledge_points.items():
        stats['score_percent'] = round_percent(stats['score_points'], stats['total_points'])
        if stats['score_percent'] is not None and stats['score_percent'] < WEAK_KNOWLEDGE_BELOW_PERCENT:
            weak.append({'knowledge_point': name, **stats})
    weak.sort(key=lambda item: (item['score_percent'], item['knowledge_point']))
    return {
        'total_points': total_points,
        'score_points': score_points,
        'score_percent': score_percent,
        'level': level,
        'level_label': level_label,
        'basis': basis,
        'dimension_scores': totals,
        'weak_knowledge_points': weak,
        'knowledge_points': knowledge_points,
        'started_at': started_at,
        'completed_at': completed_at,
        'duration_seconds': seconds_between(started_at, completed_at),
    }


def _store_profile(db, assignment_id, student_id, profile):
    dimensions = profile['dimension_scores']
    db.execute(
        '''INSERT INTO cognitive_profiles
           (assignment_id, student_id, total_points, score_points, score_percent,
            basic_points, basic_total, basic_percent, basic_question_count,
            principle_points, principle_total, principle_percent, principle_question_count,
            application_points, application_total, application_percent, application_question_count,
            level, level_label, basis, weak_knowledge_points_json, assessed_at, duration_seconds)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)''',
        (
            assignment_id, student_id, profile['total_points'], profile['score_points'], profile['score_percent'],
            dimensions['basic'][0], dimensions['basic'][1],
            round_percent(dimensions['basic'][0], dimensions['basic'][1]), dimensions['basic'][2],
            dimensions['principle'][0], dimensions['principle'][1],
            round_percent(dimensions['principle'][0], dimensions['principle'][1]), dimensions['principle'][2],
            dimensions['application'][0], dimensions['application'][1],
            round_percent(dimensions['application'][0], dimensions['application'][1]), dimensions['application'][2],
            profile['level'], profile['level_label'], profile['basis'],
            json.dumps(profile['weak_knowledge_points'], ensure_ascii=False, separators=(',', ':')),
            profile['completed_at'], profile['duration_seconds'],
        ),
    )


@pretests_api.post('/assignments/<id:assignment_id>/pretest/submit')
@authenticated('student')
def submit_pretest(assignment_id):
    visible_assignment(assignment_id)
    submitted = json_body().get('answers')
    if not isinstance(submitted, list) or not 1 <= len(submitted) <= PRETEST_MAX_QUESTIONS:
        raise ApiError(400, 'invalid_request', 'answers 必须包含 1–30 条作答。')
    selected = {}
    for item in submitted:
        if not isinstance(item, dict):
            raise ApiError(400, 'invalid_request', '每条作答必须是 JSON 对象。')
        question_id = id_field(item, 'question_id')
        choice = item.get('selected_option')
        if question_id in selected or type(choice) is not int or not 0 <= choice <= PRETEST_MAX_OPTIONS:
            raise ApiError(400, 'invalid_request', '题号不得重复，selected_option 必须是有效的零基索引。')
        selected[question_id] = choice
    student_id = g.user['id']
    with write_transaction() as db:
        attempt = pretest_attempt(assignment_id, student_id)
        if attempt is None:
            raise ApiError(409, 'pretest_not_started', '请先开始前测。')
        if attempt['completed_at'] is not None:
            saved = {answer['question_id']: answer['selected_option']
                     for answer in pretest_answers(assignment_id, student_id)}
            if saved != selected:
                raise ApiError(409, 'pretest_completed', '前测已提交，作答不能修改。')
            return response(pretest_state(assignment_id, student_id))
        questions = pretest_questions(assignment_id, with_key=True)
        by_id = {question['question_id']: question for question in questions}
        if selected.keys() != by_id.keys() or any(
                choice >= len(by_id[qid]['options']) for qid, choice in selected.items()):
            raise ApiError(400, 'invalid_request', '请为本次前测的每道题选择一个有效选项。')
        now = utc_now()
        answers = {
            qid: {
                'is_correct': choice == by_id[qid]['correct_option'],
                'points_earned': by_id[qid]['points'] if choice == by_id[qid]['correct_option'] else 0,
            }
            for qid, choice in selected.items()
        }
        db.executemany(
            '''INSERT INTO pretest_answers
               (assignment_id, student_id, question_id, selected_option, is_correct, points_earned, answered_at)
               VALUES (?, ?, ?, ?, ?, ?, ?)''',
            [(assignment_id, student_id, qid, choice, answers[qid]['is_correct'],
              answers[qid]['points_earned'], now) for qid, choice in selected.items()],
        )
        profile = _profile_fields(
            questions, answers, assignment_id, student_id,
            started_at=attempt['started_at'], completed_at=now,
        )
        db.execute(
            '''UPDATE pretest_attempts
               SET completed_at = ?, total_points = ?, score_points = ?, score_percent = ?,
                   level = ?, basis = ?
               WHERE assignment_id = ? AND student_id = ?''',
            (now, profile['total_points'], profile['score_points'], profile['score_percent'],
             profile['level'], profile['basis'], assignment_id, student_id),
        )
        _store_profile(db, assignment_id, student_id, profile)
        return response(pretest_state(assignment_id, student_id))


@pretests_api.get('/assignments/<id:assignment_id>/pretest/profile')
@authenticated()
def get_pretest_profile(assignment_id):
    visible_assignment(assignment_id)
    student_id = g.user['id']
    if g.user['role'] == 'teacher':
        raw = request.args.get('student_id')
        if raw is None:
            raise ApiError(400, 'invalid_request', '教师查询认知档案时必须提供 student_id。')
        if not raw.isascii() or not raw.isdecimal() or len(raw) > 19:
            raise ApiError(400, 'invalid_request', 'student_id 必须是有效的正整数 ID。')
        student_id = id_field({'student_id': int(raw)}, 'student_id')
        require_row(get_db().execute(
            'SELECT 1 FROM enrollments WHERE class_id = ? AND student_id = ?',
            (visible_assignment(assignment_id)['class_id'], student_id),
        ).fetchone())
    return response(profile_data(assignment_id, student_id))


@pretests_api.get('/assignments/<id:assignment_id>/pretest/profiles')
@authenticated('teacher')
def list_pretest_profiles(assignment_id):
    assignment = visible_assignment(assignment_id)
    students = rows(
        '''SELECT u.id, u.username, u.display_name FROM enrollments e
           JOIN users u ON u.id = e.student_id WHERE e.class_id = ? ORDER BY u.id''',
        (assignment['class_id'],),
    )
    return response([{**student, 'profile': profile_data(assignment_id, student['id'])} for student in students])
