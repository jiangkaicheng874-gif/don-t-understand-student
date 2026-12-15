"""Read-only V0.4 learning report aggregation.

The report keeps objective test data, AI-student knowledge state and AI-generated
human-teaching evaluation in three separate sections. Missing evidence is
returned as null / empty arrays with explicit sample sizes, never as fabricated
zero scores or mastery.
"""

import json

from app import rows
from cognitive import DIMENSIONS, SOLVE_PROMPTS, UNCLASSIFIED_KNOWLEDGE_POINT, round_percent
from db import get_db
from pretests import (
    attempt_data, pretest_attempt, pretest_configured, profile_data, seconds_between,
)


def _snapshot_row(session_id):
    row = get_db().execute(
        'SELECT message_id, state_json FROM teaching_agent_states WHERE session_id = ?', (session_id,),
    ).fetchone()
    if row is None:
        return None
    try:
        return {'message_id': row['message_id'], 'snapshot': json.loads(row['state_json'])}
    except (TypeError, ValueError):
        return None


def _user_messages(session_id):
    return rows(
        "SELECT id, text, created_at FROM messages WHERE session_id = ? AND role = 'user' ORDER BY id",
        (session_id,),
    )


def _turn_message_map(session_id):
    return {index: message['id'] for index, message in enumerate(_user_messages(session_id), 1)}


def _entry_data(entry, turn_messages):
    if not isinstance(entry, dict):
        return None
    evidence = []
    for item in entry.get('evidence', []):
        if not isinstance(item, dict):
            continue
        turn = item.get('turn')
        evidence.append({
            'source': item.get('source'),
            'turn': turn,
            'quote': item.get('quote'),
            'message_id': turn_messages.get(turn) if isinstance(turn, int) else None,
        })
    return {
        'id': entry.get('id'),
        'text': entry.get('text'),
        'status': entry.get('status'),
        'evidence': evidence,
    }


def _bucket(state, name, turn_messages):
    items = state.get(name, []) if isinstance(state, dict) else []
    return [item for item in (_entry_data(entry, turn_messages) for entry in items) if item is not None]


def _knowledge_sections(state, turn_messages):
    return {
        'initial_knowledge': _bucket(state, 'initial_knowledge', turn_messages),
        'learned_knowledge': _bucket(state, 'learned_knowledge', turn_messages),
        'pending_verification': [
            item for item in _bucket(state, 'learned_knowledge', turn_messages)
            if item.get('status') == 'unverified'
        ],
        'misconceptions': _bucket(state, 'misconceptions', turn_messages),
        'unresolved_questions': _bucket(state, 'unresolved_questions', turn_messages),
    }


def _plan_goals(snapshot, knowledge_state):
    plan = snapshot.get('plan') if isinstance(snapshot, dict) else None
    if not isinstance(plan, dict):
        return [], []
    coverage = snapshot.get('coverage', {}) if isinstance(snapshot, dict) else {}
    learned_ids = {entry.get('id') for entry in knowledge_state.get('learned_knowledge', [])}
    goals = []
    for index, label in enumerate(plan.get('goals', []), 1):
        goal_id = f'G{index}'
        ids = coverage.get(goal_id, []) if isinstance(coverage, dict) else []
        ids = [identifier for identifier in ids if identifier in learned_ids]
        goals.append({
            'goal_id': goal_id,
            'text': label,
            'coverage_knowledge_ids': ids,
            'status': 'coverage_recorded' if ids else 'no_coverage_evidence',
        })
    return goals, [goal for goal in goals if not goal['coverage_knowledge_ids']]


def _solve_results(assignment_id, student_id):
    messages = rows(
        '''SELECT m.id, m.session_id, m.role, m.text, m.source, m.request_id, m.created_at
           FROM messages m JOIN teaching_sessions s ON s.id = m.session_id
           WHERE s.assignment_id = ? AND s.student_id = ?
           ORDER BY m.id''', (assignment_id, student_id),
    )
    replies = {
        (message['session_id'], message['request_id']): message
        for message in messages
        if message['role'] == 'student' and message['request_id']
    }
    results = []
    for message in messages:
        if message['role'] != 'user' or message['text'].strip() not in SOLVE_PROMPTS:
            continue
        reply = replies.get((message['session_id'], message['request_id']))
        if reply is None or reply['source'] == 'mock':
            continue
        results.append({
            'session_id': message['session_id'],
            'prompt_message_id': message['id'],
            'reply_message_id': reply['id'],
            'prompt_text': message['text'],
            'reply_text': reply['text'],
            'reply_source': reply['source'],
            'created_at': reply['created_at'],
        })
    return results


def agent_summary(assignment_id, student_id):
    session = get_db().execute(
        '''SELECT s.id, s.created_at, s.ended_at, st.message_id, st.state_json
           FROM teaching_sessions s JOIN teaching_agent_states st ON st.session_id = s.id
           WHERE s.assignment_id = ? AND s.student_id = ?
           ORDER BY s.id DESC LIMIT 1''', (assignment_id, student_id),
    ).fetchone()
    solve_results = _solve_results(assignment_id, student_id)
    base = {
        'available': False,
        'source': None,
        'session_id': None,
        'session_status': None,
        'knowledge_version': None,
        'initial_knowledge': [],
        'learned_knowledge': [],
        'pending_verification': [],
        'misconceptions': [],
        'unresolved_questions': [],
        'goals': [],
        'unmastered_goals': [],
        'independent_solve_results': solve_results,
    }
    if session is None:
        return base
    try:
        snapshot = json.loads(session['state_json'])
    except (TypeError, ValueError):
        return base
    state = snapshot.get('state', {}) if isinstance(snapshot, dict) else {}
    turn_messages = _turn_message_map(session['id'])
    sections = _knowledge_sections(state, turn_messages)
    goals, unmastered = _plan_goals(snapshot, state)
    base.update(sections)
    base.update({
        'available': True,
        'source': 'teaching_agent_states',
        'session_id': session['id'],
        'session_status': 'completed' if session['ended_at'] is not None else 'active',
        'knowledge_version': session['message_id'],
        'goals': goals,
        'unmastered_goals': unmastered,
    })
    return base


def _dimension_entries(entries):
    return [
        {'text': item['text'], 'status': 'pending_verification', 'basis': 'ai_student_learned_knowledge',
         'evidence_message_ids': [ev['message_id'] for ev in item['evidence'] if ev.get('message_id')]}
        for item in entries
    ]


def _question_entries(entries, basis, status):
    return [
        {'text': item['text'], 'status': status, 'basis': basis,
         'evidence_message_ids': [ev['message_id'] for ev in item['evidence'] if ev.get('message_id')]}
        for item in entries
    ]


def human_evaluation_summary(assignment_id, student_id, base_evaluation):
    evaluation = dict(base_evaluation) if base_evaluation else None
    target_session = evaluation['session_id'] if evaluation else None
    if target_session is None:
        row = get_db().execute(
            '''SELECT s.id FROM teaching_sessions s JOIN teaching_agent_states st ON st.session_id = s.id
               WHERE s.assignment_id = ? AND s.student_id = ? ORDER BY s.id DESC LIMIT 1''',
            (assignment_id, student_id),
        ).fetchone()
        target_session = row['id'] if row is not None else None
    evidence_messages = _user_messages(target_session) if target_session is not None else []
    evidence_ids = [message['id'] for message in evidence_messages]
    snapshot_row = _snapshot_row(target_session) if target_session is not None else None
    state = snapshot_row['snapshot'].get('state', {}) if snapshot_row else {}
    turn_messages = _turn_message_map(target_session) if target_session is not None else {}
    sections = _knowledge_sections(state, turn_messages) if snapshot_row else _knowledge_sections({}, {})
    unresolved_ids = [ev['message_id'] for item in sections['unresolved_questions']
                      for ev in item['evidence'] if ev.get('message_id')]
    categories = {
        'explained_clearly': {
            'status': 'available' if snapshot_row else 'insufficient_evidence',
            'items': _dimension_entries(sections['learned_knowledge']),
            'note': '来自 AI 学生当前习得知识，尚未等于教师确认的掌握；状态为待独立测验核验。',
        },
        'explanation_issues': {
            'status': 'pending_verification' if sections['unresolved_questions'] else 'not_automatically_determined',
            'items': ([{
                'text': '讲解结束后仍有小知未获回应的问题，说明这些内容可能尚未充分解释。',
                'status': 'pending_verification',
                'basis': 'ai_student_unresolved_question',
                'evidence_message_ids': unresolved_ids,
            }] if sections['unresolved_questions'] else []),
            'note': '仅在小知存在未解决问题时给出证据化线索；不从自由文本猜测学生存在某种认知误区。',
        },
        'possible_misconceptions': {
            'status': 'pending_verification',
            'items': _question_entries(
                sections['misconceptions'], 'ai_student_corrected_misconception', 'pending_verification',
            ),
            'note': '来自 AI 学生知识状态中被纠正的条目，只能作为待人工核验的线索。',
        },
        'under_explained': {
            'status': 'derived_from_ai_questions',
            'items': _question_entries(
                sections['unresolved_questions'], 'ai_student_unresolved_question', 'pending_verification',
            ),
            'note': '小知尚未获得回应的问题，可作为尚未充分解释的线索。',
        },
        'next_steps': {
            'status': 'rule_based_suggestion',
            'items': [],
            'note': '仅根据真实知识状态给出下一步建议，不代表学习效果结论。',
        },
    }
    suggestions = categories['next_steps']['items']
    if sections['unresolved_questions']:
        suggestions.append({
            'text': '先回应小知尚未解决的问题：' + '；'.join(
                item['text'] for item in sections['unresolved_questions'])[:500],
            'status': 'rule_based_suggestion',
            'evidence_message_ids': unresolved_ids,
        })
    if not sections['learned_knowledge'] and evidence_messages:
        suggestions.append({
            'text': '当前讲解尚未形成可核验的知识条目，建议补充定义、依据和具体例子后再次讲解。',
            'status': 'rule_based_suggestion',
            'evidence_message_ids': evidence_ids,
        })
    if not evidence_messages:
        suggestions.append({
            'text': '本会话没有学生讲解记录，先完成讲题后再生成评价。',
            'status': 'rule_based_suggestion',
            'evidence_message_ids': [],
        })
    available = evaluation is not None or snapshot_row is not None
    return {
        'available': available,
        'generated_by': 'ai' if evaluation is not None else None,
        'evaluation': evaluation,
        'text': evaluation['text'] if evaluation is not None else None,
        'source': evaluation['source'] if evaluation is not None else None,
        'created_at': evaluation['created_at'] if evaluation is not None else None,
        'session_id': target_session,
        'evidence_message_ids': evidence_ids,
        'evidence_message_count': len(evidence_ids),
        'categories': categories,
        'distinct_from_objective': True,
        'note': '本部分是 AI 生成的教学评价或其证据化线索，不与客观测验成绩混用。',
    }


def pretest_objective(assignment_id, student_id):
    configured = pretest_configured(assignment_id)
    attempt = pretest_attempt(assignment_id, student_id)
    profile = profile_data(assignment_id, student_id)
    return {
        'configured': configured,
        'attempted': attempt is not None,
        'completed': profile is not None,
        'status': attempt_data(attempt)['status'] if attempt is not None else None,
        'started_at': attempt['started_at'] if attempt is not None else None,
        'completed_at': attempt['completed_at'] if attempt is not None else None,
        'duration_seconds': seconds_between(attempt['started_at'], attempt['completed_at']) if attempt is not None else None,
        'score_percent': profile['score_percent'] if profile is not None else None,
        'score_points': profile['score_points'] if profile is not None else None,
        'total_points': profile['total_points'] if profile is not None else None,
        'level': profile['level'] if profile is not None else None,
        'level_label': profile['level_label'] if profile is not None else None,
        'basis': profile['basis'] if profile is not None else None,
        'dimension_scores': profile['dimension_scores'] if profile is not None else None,
        'weak_knowledge_points': profile['weak_knowledge_points'] if profile is not None else [],
        'knowledge_points': profile['knowledge_points'] if profile is not None else [],
    }


def posttest_objective(assignment_id, student_id):
    db = get_db()
    questions = rows(
        '''SELECT question_id, knowledge_point, dimension, points, correct_option
           FROM quiz_questions WHERE assignment_id = ? ORDER BY question_id''', (assignment_id,),
    )
    attempt = db.execute(
        'SELECT * FROM quiz_attempts WHERE assignment_id = ? AND student_id = ?', (assignment_id, student_id),
    ).fetchone()
    answers = {
        row['question_id']: row for row in rows(
            'SELECT question_id, is_correct FROM quiz_answers '
            'WHERE assignment_id = ? AND student_id = ?', (assignment_id, student_id),
        )
    } if db.execute(
        'SELECT 1 FROM quiz_answers WHERE assignment_id = ? AND student_id = ? LIMIT 1',
        (assignment_id, student_id),
    ).fetchone() else {}
    completed = attempt is not None and attempt['completed_at'] is not None
    dimensions = {
        key: {'label': label, 'score_points': 0, 'total_points': 0, 'question_count': 0}
        for key, label in DIMENSIONS.items()
    }
    knowledge_points = {}
    if completed:
        for question in questions:
            answer = answers.get(question['question_id'])
            if answer is None:
                continue
            points = question['points']
            earned = points if answer['is_correct'] else 0
            if question['dimension'] in dimensions:
                entry = dimensions[question['dimension']]
                entry['score_points'] += earned
                entry['total_points'] += points
                entry['question_count'] += 1
            name = question['knowledge_point'] or UNCLASSIFIED_KNOWLEDGE_POINT
            stats = knowledge_points.setdefault(name, {
                'question_count': 0, 'correct_count': 0, 'total_points': 0, 'score_points': 0,
            })
            stats['question_count'] += 1
            stats['correct_count'] += int(bool(answer['is_correct']))
            stats['total_points'] += points
            stats['score_points'] += earned
    for entry in dimensions.values():
        entry['score_percent'] = round_percent(entry['score_points'], entry['total_points'])
    for stats in knowledge_points.values():
        stats['score_percent'] = round_percent(stats['score_points'], stats['total_points'])
    return {
        'configured': bool(questions),
        'completed': completed,
        'status': ('completed' if completed else 'in_progress') if attempt is not None else None,
        'started_at': attempt['started_at'] if attempt is not None else None,
        'completed_at': attempt['completed_at'] if attempt is not None else None,
        'duration_seconds': seconds_between(attempt['started_at'], attempt['completed_at']) if attempt is not None else None,
        'question_count': attempt['question_count'] if attempt is not None else None,
        'correct_count': attempt['correct_count'] if completed else None,
        'score_points': attempt['score_points'] if completed else None,
        'total_points': attempt['total_points'] if completed else None,
        'accuracy_percent': round_percent(attempt['correct_count'], attempt['question_count']) if completed else None,
        'score_percent': attempt['score_percent'] if completed else None,
        'mode': attempt['mode'] if attempt is not None else None,
        'dimension_scores': dimensions,
        'knowledge_points': list(knowledge_points.values()),
    }


def enrich_report(assignment, report):
    pretest = pretest_objective(assignment['id'], report['student_id'])
    posttest = posttest_objective(assignment['id'], report['student_id'])
    gain = None
    if pretest['score_percent'] is not None and posttest['score_percent'] is not None:
        gain = round(posttest['score_percent'] - pretest['score_percent'], 2)
    dimension_gain = {}
    for key in DIMENSIONS:
        pre = (pretest['dimension_scores'] or {}).get(key, {}).get('score_percent')
        post = (posttest['dimension_scores'] or {}).get(key, {}).get('score_percent')
        dimension_gain[key] = round(post - pre, 2) if pre is not None and post is not None else None
    objective = {
        'pretest': pretest,
        'posttest': posttest,
        'learning_gain': {
            'available': gain is not None,
            'percentage_points': gain,
            'pretest_score_percent': pretest['score_percent'],
            'posttest_score_percent': posttest['score_percent'],
            'formula': 'posttest_score_percent - pretest_score_percent',
            'comparability': {
                'pretest_completed': pretest['completed'],
                'posttest_completed': posttest['completed'],
                'same_percentage_scale': True,
                'note': '第一版只要求前后测均已完成且使用百分制；题目难度、知识点和评分尺度相近由教师配置保证，系统不自动评估难度。',
            },
        },
        'dimension_gain_percentage_points': dimension_gain,
        'knowledge_point_results': {
            'pretest': pretest['knowledge_points'],
            'posttest': posttest['knowledge_points'],
        },
        'learning': {
            'duration_seconds': report.get('learning_seconds'),
            'session_count': report.get('session_count'),
            'teaching_turns': report.get('teaching_turns'),
            'hint_count': report.get('hint_count'),
        },
    }
    return {
        **report,
        'objective': objective,
        'ai_student': agent_summary(assignment['id'], report['student_id']),
        'human_evaluation': human_evaluation_summary(assignment['id'], report['student_id'], report.get('evaluation')),
    }


def assignment_misconceptions(assignment_id):
    """Aggregate latest AI-state misconceptions for one assignment."""
    snapshots = rows(
        '''SELECT s.student_id, s.id AS session_id, st.state_json
           FROM teaching_sessions s JOIN teaching_agent_states st ON st.session_id = s.id
           WHERE s.assignment_id = ? ORDER BY s.id''', (assignment_id,),
    )
    latest = {}
    for row in snapshots:
        latest[row['student_id']] = row
    grouped = {}
    for student_id, row in latest.items():
        try:
            snapshot = json.loads(row['state_json'])
        except (TypeError, ValueError):
            continue
        state = snapshot.get('state', {}) if isinstance(snapshot, dict) else {}
        for entry in state.get('misconceptions', []):
            text = entry.get('text') if isinstance(entry, dict) else None
            if not text:
                continue
            item = grouped.setdefault(text, {'text': text, 'student_ids': set(), 'session_ids': set()})
            item['student_ids'].add(student_id)
            item['session_ids'].add(row['session_id'])
    return [
        {'text': item['text'], 'student_count': len(item['student_ids']),
         'student_ids': sorted(item['student_ids']), 'session_ids': sorted(item['session_ids'])}
        for item in sorted(grouped.values(), key=lambda item: (-len(item['student_ids']), item['text']))
    ]
