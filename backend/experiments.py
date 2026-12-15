"""V0.4 teaching experiment entities, group statistics and anonymous exports."""

import csv
import io
import json
from datetime import datetime, timezone

from flask import Blueprint, Response, g, request

from app import ApiError, authenticated, field, id_field, json_body, require_row, response, rows, visible_assignment
from db import get_db, utc_now, write_transaction
import learning
import reporting


experiments_api = Blueprint('experiments', __name__, url_prefix='/api/v1')
GROUP_ORDER = ('regular', 'teaching', 'ai_assisted', 'delayed')
SUPPORTED_GROUPS = ('regular', 'teaching')


def parse_time(value, key):
    if value is None:
        return None
    if isinstance(value, str) and len(value) <= 40 and 'T' in value:
        try:
            parsed = datetime.fromisoformat(value)
            if parsed.utcoffset() is not None:
                return parsed.astimezone(timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')
        except (ValueError, OverflowError):
            pass
    raise ApiError(400, 'invalid_request', f'{key} 必须是带时区的 ISO 8601 时间。')


def visible_experiment(experiment_id):
    return require_row(get_db().execute(
        '''SELECT e.*, a.title AS assignment_title, a.class_id, c.course_id,
                  c.name AS class_name, co.title AS course_name
           FROM teaching_experiments e
           JOIN assignments a ON a.id = e.assignment_id
           JOIN classes c ON c.id = a.class_id
           JOIN courses co ON co.id = c.course_id
           WHERE e.id = ? AND e.teacher_id = ? AND co.teacher_id = ?''',
        (experiment_id, g.user['id'], g.user['id']),
    ).fetchone())


def _participant_rows(experiment_id):
    return rows(
        '''SELECT p.student_id, p.group_code, p.assigned_at, p.started_at, p.ended_at,
                  u.username, u.display_name
           FROM teaching_experiment_participants p JOIN users u ON u.id = p.student_id
           WHERE p.experiment_id = ? ORDER BY p.student_id''', (experiment_id,),
    )


def _experiment_metadata(experiment):
    return {
        'id': experiment['id'],
        'teacher_id': experiment['teacher_id'],
        'assignment_id': experiment['assignment_id'],
        'assignment_title': experiment['assignment_title'],
        'class_id': experiment['class_id'],
        'class_name': experiment['class_name'],
        'course_id': experiment['course_id'],
        'course_name': experiment['course_name'],
        'title': experiment['title'],
        'description': experiment['description'],
        'status': experiment['status'],
        'planned_starts_at': experiment['planned_starts_at'],
        'planned_ends_at': experiment['planned_ends_at'],
        'started_at': experiment['started_at'],
        'ended_at': experiment['ended_at'],
        'created_at': experiment['created_at'],
    }


def _participant_summary(participant, assignment_id, base_report):
    pretest = reporting.pretest_objective(assignment_id, participant['student_id'])
    posttest = reporting.posttest_objective(assignment_id, participant['student_id'])
    gain = None
    if pretest['score_percent'] is not None and posttest['score_percent'] is not None:
        gain = round(posttest['score_percent'] - pretest['score_percent'], 2)
    base = base_report or {}
    return {
        'student_id': participant['student_id'],
        'username': participant['username'],
        'display_name': participant['display_name'],
        'group_code': participant['group_code'],
        'assigned_at': participant['assigned_at'],
        'started_at': participant['started_at'],
        'ended_at': participant['ended_at'],
        'in_class': bool(base_report),
        'learning': {
            'started': bool(base.get('learning_started')),
            'completed': bool(base.get('learning_completed')),
            'started_at': base.get('learning_started_at'),
            'completed_at': base.get('learning_completed_at'),
            'seconds': base.get('learning_seconds'),
            'teaching_turns': base.get('teaching_turns'),
            'session_count': base.get('session_count'),
            'hint_count': base.get('hint_count'),
        },
        'pretest': {
            'completed': pretest['completed'],
            'score_percent': pretest['score_percent'],
            'level': pretest['level'],
            'basis': pretest['basis'],
        },
        'posttest': {
            'completed': posttest['completed'],
            'score_percent': posttest['score_percent'],
            'accuracy_percent': posttest['accuracy_percent'],
        },
        'learning_gain_percentage_points': gain,
    }


def _average(values):
    values = [value for value in values if value is not None]
    return round(sum(values) / len(values), 2) if values else None


def _group_statistics(participants):
    result = {}
    for group_code in GROUP_ORDER:
        group = [item for item in participants if item['group_code'] == group_code]
        if not group:
            continue
        completed = [item for item in group if item['learning']['completed']]
        pretest_scores = [item['pretest']['score_percent'] for item in group
                          if item['pretest']['completed'] and item['pretest']['score_percent'] is not None]
        posttest_scores = [item['posttest']['score_percent'] for item in group
                           if item['posttest']['completed'] and item['posttest']['score_percent'] is not None]
        gains = [item['learning_gain_percentage_points'] for item in group
                 if item['learning_gain_percentage_points'] is not None]
        level_counts = {'weak': 0, 'normal': 0, 'strong': 0}
        for item in group:
            if item['pretest']['level'] in level_counts:
                level_counts[item['pretest']['level']] += 1
        result[group_code] = {
            'students': len(group),
            'learning_started': sum(item['learning']['started'] for item in group),
            'learning_completed': len(completed),
            'pretest_completed': sum(item['pretest']['completed'] for item in group),
            'pretest_average_score_percent': _average(pretest_scores),
            'pretest_average_sample_size': len(pretest_scores),
            'pretest_levels': {**level_counts, 'unassessed': len(group) - sum(level_counts.values())},
            'posttest_completed': sum(item['posttest']['completed'] for item in group),
            'posttest_average_score_percent': _average(posttest_scores),
            'posttest_average_sample_size': len(posttest_scores),
            'paired_sample_size': len(gains),
            'average_learning_gain_percentage_points': _average(gains),
            'learning_seconds_sample_size': len(completed),
            'average_learning_seconds': _average([item['learning']['seconds'] for item in completed]),
            'average_teaching_turns': _average([item['learning']['teaching_turns'] for item in completed]),
            'average_hint_count': _average([item['learning']['hint_count'] for item in completed]),
        }
    return result


def experiment_detail(experiment):
    base_reports = {
        report['student_id']: report for report in learning.assignment_reports(
            {'id': experiment['assignment_id'], 'class_id': experiment['class_id'],
             'title': experiment['assignment_title']},
        )
    }
    participants = [
        _participant_summary(participant, experiment['assignment_id'],
                             base_reports.get(participant['student_id']))
        for participant in _participant_rows(experiment['id'])
    ]
    group_counts = {group: 0 for group in GROUP_ORDER}
    for participant in participants:
        group_counts[participant['group_code']] += 1
    return {
        **_experiment_metadata(experiment),
        'participant_count': len(participants),
        'group_counts': {key: value for key, value in group_counts.items() if value},
        'participants': participants,
        'statistics': _group_statistics(participants),
    }


def _initialize_participants(db, experiment_id, assignment_id):
    groups = db.execute(
        'SELECT student_id, mode FROM experiment_groups WHERE assignment_id = ?', (assignment_id,),
    ).fetchall()
    if groups:
        now = utc_now()
        db.executemany(
            '''INSERT INTO teaching_experiment_participants
               (experiment_id, student_id, group_code, assigned_at) VALUES (?, ?, ?, ?)
               ON CONFLICT(experiment_id, student_id) DO NOTHING''',
            [(experiment_id, row['student_id'], row['mode'], now) for row in groups],
        )


def sync_active_experiment_groups(db, assignment_id, desired):
    """Keep a planned/running standalone experiment in sync with legacy groups."""
    experiment = db.execute(
        '''SELECT id, status, started_at FROM teaching_experiments
           WHERE assignment_id = ? AND status IN ('planned', 'running') ORDER BY id DESC LIMIT 1''',
        (assignment_id,),
    ).fetchone()
    if experiment is None:
        return
    existing = {
        row['student_id']: row for row in db.execute(
            'SELECT student_id, started_at, ended_at FROM teaching_experiment_participants WHERE experiment_id = ?',
            (experiment['id'],),
        )
    }
    now = utc_now()
    db.execute('DELETE FROM teaching_experiment_participants WHERE experiment_id = ?', (experiment['id'],))
    db.executemany(
        '''INSERT INTO teaching_experiment_participants
           (experiment_id, student_id, group_code, assigned_at, started_at, ended_at)
           VALUES (?, ?, ?, ?, ?, ?)''',
        [(experiment['id'], student_id, mode, now,
          existing[student_id]['started_at'] if student_id in existing else experiment['started_at'],
          existing[student_id]['ended_at'] if student_id in existing else None)
         for student_id, mode in desired.items()],
    )


def _participant_groups(body):
    if 'groups' in body:
        groups = body.get('groups')
        if not isinstance(groups, dict):
            raise ApiError(400, 'invalid_request', 'groups 必须是对象。')
        unsupported = set(groups) - set(SUPPORTED_GROUPS)
        if unsupported:
            raise ApiError(400, 'unsupported_group', '当前学习流程只支持 regular 和 teaching 分组。')
        return learning.parse_experiment_groups(groups)
    participants = body.get('participants')
    if not isinstance(participants, list) or not participants:
        raise ApiError(400, 'invalid_request', '请提供 groups 或非空的 participants 数组。')
    desired = {}
    for item in participants:
        if not isinstance(item, dict):
            raise ApiError(400, 'invalid_request', 'participants 的每一项必须是 JSON 对象。')
        group_code = item.get('group_code', item.get('group'))
        if group_code not in SUPPORTED_GROUPS:
            raise ApiError(400, 'unsupported_group', '当前学习流程只支持 regular 和 teaching 分组。')
        student_id = id_field(item, 'student_id')
        if student_id in desired:
            raise ApiError(400, 'invalid_request', '同一学生只能属于一个实验组。')
        desired[student_id] = group_code
    return desired


@experiments_api.post('/experiments')
@authenticated('teacher')
def create_experiment():
    body = json_body()
    assignment_id = id_field(body, 'assignment_id')
    assignment = visible_assignment(assignment_id)
    title = field(body, 'title', 120)
    description = field(body, 'description', 2000, default='', allow_empty=True)
    planned_start = parse_time(body.get('planned_starts_at'), 'planned_starts_at')
    planned_end = parse_time(body.get('planned_ends_at'), 'planned_ends_at')
    if planned_start is not None and planned_end is not None and planned_end <= planned_start:
        raise ApiError(400, 'invalid_request', 'planned_ends_at 必须晚于 planned_starts_at。')
    with write_transaction() as db:
        if db.execute(
                '''SELECT 1 FROM teaching_experiments
                   WHERE assignment_id = ? AND status IN ('planned', 'running')''', (assignment_id,),
        ).fetchone() is not None:
            raise ApiError(409, 'experiment_exists', '该作业已有一个进行中的教学实验。')
        experiment_id = db.execute(
            '''INSERT INTO teaching_experiments
               (teacher_id, assignment_id, title, description, status,
                planned_starts_at, planned_ends_at, created_at)
               VALUES (?, ?, ?, ?, 'planned', ?, ?, ?)''',
            (g.user['id'], assignment_id, title, description, planned_start, planned_end, utc_now()),
        ).lastrowid
        _initialize_participants(db, experiment_id, assignment_id)
    return response(experiment_detail(visible_experiment(experiment_id)), 201)


@experiments_api.get('/experiments')
@authenticated('teacher')
def list_experiments():
    experiment_ids = [row['id'] for row in get_db().execute(
        'SELECT id FROM teaching_experiments WHERE teacher_id = ? ORDER BY id DESC', (g.user['id'],),
    )]
    result = []
    for experiment_id in experiment_ids:
        experiment = visible_experiment(experiment_id)
        participant_rows = _participant_rows(experiment_id)
        group_counts = {group: 0 for group in GROUP_ORDER}
        for row in participant_rows:
            group_counts[row['group_code']] += 1
        result.append({
            **_experiment_metadata(experiment),
            'participant_count': len(participant_rows),
            'group_counts': {key: value for key, value in group_counts.items() if value},
        })
    return response(result)


@experiments_api.get('/experiments/<id:experiment_id>')
@authenticated('teacher')
def get_experiment(experiment_id):
    return response(experiment_detail(visible_experiment(experiment_id)))


@experiments_api.put('/experiments/<id:experiment_id>')
@authenticated('teacher')
def update_experiment(experiment_id):
    experiment = visible_experiment(experiment_id)
    body = json_body()
    updates = {}
    if 'title' in body:
        updates['title'] = field(body, 'title', 120)
    if 'description' in body:
        updates['description'] = field(body, 'description', 2000, allow_empty=True)
    for key in ('planned_starts_at', 'planned_ends_at'):
        if key in body:
            if experiment['status'] != 'planned':
                raise ApiError(409, 'experiment_started', '实验开始后不能修改计划时间。')
            updates[key] = parse_time(body.get(key), key)
    if not updates:
        raise ApiError(400, 'invalid_request', '没有可更新的字段。')
    with write_transaction() as db:
        current = visible_experiment(experiment_id)
        planned_start = updates.get('planned_starts_at', current['planned_starts_at'])
        planned_end = updates.get('planned_ends_at', current['planned_ends_at'])
        if planned_start is not None and planned_end is not None and planned_end <= planned_start:
            raise ApiError(400, 'invalid_request', 'planned_ends_at 必须晚于 planned_starts_at。')
        assignments = ', '.join(f'{key} = ?' for key in updates)
        db.execute(f'UPDATE teaching_experiments SET {assignments} WHERE id = ?',
                   (*updates.values(), experiment_id))
    return response(experiment_detail(visible_experiment(experiment_id)))


@experiments_api.put('/experiments/<id:experiment_id>/participants')
@authenticated('teacher')
def set_participants(experiment_id):
    experiment = visible_experiment(experiment_id)
    if experiment['status'] != 'planned':
        raise ApiError(409, 'experiment_started', '实验已开始或结束，不能修改参与者分组。')
    desired = _participant_groups(json_body())
    assignment = visible_assignment(experiment['assignment_id'])
    with write_transaction() as db:
        current = visible_experiment(experiment_id)
        if current['status'] != 'planned':
            raise ApiError(409, 'experiment_started', '实验已开始或结束，不能修改参与者分组。')
        learning.apply_experiment_groups(db, assignment, desired)
        db.execute('DELETE FROM teaching_experiment_participants WHERE experiment_id = ?', (experiment_id,))
        now = utc_now()
        db.executemany(
            '''INSERT INTO teaching_experiment_participants
               (experiment_id, student_id, group_code, assigned_at) VALUES (?, ?, ?, ?)''',
            [(experiment_id, student_id, mode, now) for student_id, mode in desired.items()],
        )
    return response(experiment_detail(visible_experiment(experiment_id)))


@experiments_api.post('/experiments/<id:experiment_id>/start')
@authenticated('teacher')
def start_experiment(experiment_id):
    with write_transaction() as db:
        experiment = visible_experiment(experiment_id)
        if experiment['status'] == 'completed':
            raise ApiError(409, 'experiment_completed', '教学实验已结束。')
        if experiment['status'] == 'planned':
            if not db.execute(
                    'SELECT 1 FROM teaching_experiment_participants WHERE experiment_id = ? LIMIT 1',
                    (experiment_id,)).fetchone():
                raise ApiError(409, 'experiment_empty', '请先保存实验参与者及分组。')
            now = utc_now()
            db.execute(
                '''UPDATE teaching_experiments SET status = 'running', started_at = ? WHERE id = ?''',
                (now, experiment_id),
            )
            db.execute(
                '''UPDATE teaching_experiment_participants SET started_at = ?
                   WHERE experiment_id = ? AND started_at IS NULL''', (now, experiment_id),
            )
    return response(experiment_detail(visible_experiment(experiment_id)))


@experiments_api.post('/experiments/<id:experiment_id>/finish')
@authenticated('teacher')
def finish_experiment(experiment_id):
    with write_transaction() as db:
        experiment = visible_experiment(experiment_id)
        if experiment['status'] == 'planned':
            raise ApiError(409, 'experiment_not_started', '请先开始教学实验。')
        if experiment['status'] == 'running':
            now = utc_now()
            db.execute(
                '''UPDATE teaching_experiments SET status = 'completed', ended_at = ? WHERE id = ?''',
                (now, experiment_id),
            )
            db.execute(
                '''UPDATE teaching_experiment_participants SET ended_at = ?
                   WHERE experiment_id = ? AND ended_at IS NULL''', (now, experiment_id),
            )
    return response(experiment_detail(visible_experiment(experiment_id)))


@experiments_api.get('/experiments/<id:experiment_id>/statistics')
@authenticated('teacher')
def experiment_statistics(experiment_id):
    detail = experiment_detail(visible_experiment(experiment_id))
    return response({
        'experiment_id': experiment_id,
        'participant_count': detail['participant_count'],
        'group_counts': detail['group_counts'],
        'statistics': detail['statistics'],
    })


def _export_rows(participants):
    rows = []
    for index, participant in enumerate(sorted(participants, key=lambda item: item['student_id']), 1):
        rows.append({
            'anonymous_id': f'P{index:03d}',
            'group': participant['group_code'],
            'learning_started': participant['learning']['started'],
            'learning_completed': participant['learning']['completed'],
            'learning_started_at': participant['learning']['started_at'],
            'learning_completed_at': participant['learning']['completed_at'],
            'learning_seconds': participant['learning']['seconds'],
            'teaching_turns': participant['learning']['teaching_turns'],
            'session_count': participant['learning']['session_count'],
            'hint_count': participant['learning']['hint_count'],
            'pretest_completed': participant['pretest']['completed'],
            'pretest_score_percent': participant['pretest']['score_percent'],
            'pretest_level': participant['pretest']['level'],
            'pretest_basis': participant['pretest']['basis'],
            'posttest_completed': participant['posttest']['completed'],
            'posttest_score_percent': participant['posttest']['score_percent'],
            'posttest_accuracy_percent': participant['posttest']['accuracy_percent'],
            'learning_gain_percentage_points': participant['learning_gain_percentage_points'],
            'experiment_started_at': participant['started_at'],
            'experiment_ended_at': participant['ended_at'],
        })
    return rows


@experiments_api.get('/experiments/<id:experiment_id>/export')
@authenticated('teacher')
def export_experiment(experiment_id):
    experiment = visible_experiment(experiment_id)
    detail = experiment_detail(experiment)
    format_name = request.args.get('format', 'json')
    if format_name not in ('json', 'csv'):
        raise ApiError(400, 'invalid_request', 'format 必须是 csv 或 json。')
    export_rows = _export_rows(detail['participants'])
    export_meta = {
        key: value for key, value in _experiment_metadata(experiment).items()
        if key not in ('teacher_id', 'class_name', 'course_name')
    }
    metadata = {
        **export_meta,
        'exported_at': utc_now(),
        'anonymized': True,
        'row_count': len(export_rows),
    }
    if format_name == 'json':
        payload = {'experiment': metadata, 'participants': export_rows}
        return Response(
            json.dumps(payload, ensure_ascii=False, indent=2), mimetype='application/json',
            headers={'Content-Disposition': f'attachment; filename="experiment-{experiment_id}.json"'},
        )
    fields = list(export_rows[0].keys()) if export_rows else [
        'anonymous_id', 'group', 'learning_started', 'learning_completed', 'learning_seconds',
        'teaching_turns', 'pretest_completed', 'pretest_score_percent', 'posttest_completed',
        'posttest_score_percent', 'learning_gain_percentage_points',
    ]
    buffer = io.StringIO()
    writer = csv.DictWriter(buffer, fieldnames=fields)
    writer.writeheader()
    for row in export_rows:
        writer.writerow({
            key: ('' if value is None else (1 if value is True else 0 if value is False else value))
            for key, value in row.items()
        })
    return Response(
        '\ufeff' + buffer.getvalue(), mimetype='text/csv; charset=utf-8',
        headers={'Content-Disposition': f'attachment; filename="experiment-{experiment_id}.csv"'},
    )
