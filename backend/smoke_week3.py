"""Real HTTP smoke integration for the V0.4 backend.

Starts a real Flask/Werkzeug server on a local port and talks to it over HTTP.
A temporary SQLite database is used, then the app is restarted on the same
database to verify persistence. AI_MODE=mock is the repository's deterministic
teaching protocol for this smoke; business records, scores and reports are all
stored and read from the real database.
"""

import json
import tempfile
import threading
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from werkzeug.serving import make_server

from app import create_app


PRETEST = {'questions': [
    {'prompt': '前测基础题', 'options': ['甲', '乙'], 'correct_option': 1,
     'knowledge_point': 'kp-cov', 'dimension': 'basic', 'points': 1},
    {'prompt': '前测原理题', 'options': ['甲', '乙'], 'correct_option': 0,
     'knowledge_point': 'kp-ind', 'dimension': 'principle', 'points': 1},
]}

POSTTEST = {'questions': [
    {'prompt': '后测原理题', 'options': ['甲', '乙'], 'correct_option': 1,
     'knowledge_point': 'kp-cov', 'dimension': 'principle', 'points': 2},
    {'prompt': '后测应用题', 'options': ['甲', '乙'], 'correct_option': 0,
     'knowledge_point': 'kp-ind', 'dimension': 'application', 'points': 3},
]}


class Client:
    def __init__(self, base):
        self.base = base

    def call(self, method, path, token=None, payload=None, expected=(200, 201), envelope=True):
        headers = {'Content-Type': 'application/json'}
        if token:
            headers['Authorization'] = f'Bearer {token}'
        data = json.dumps(payload, ensure_ascii=False).encode() if payload is not None else None
        request = Request(self.base + '/api/v1' + path, data=data, headers=headers, method=method)
        try:
            with urlopen(request, timeout=20) as response:
                status = response.status
                raw = response.read()
        except HTTPError as error:
            status = error.code
            raw = error.read()
        if status not in expected:
            raise AssertionError(f'{method} {path} -> {status}: {raw.decode("utf-8", "replace")}')
        if not raw:
            return None
        parsed = json.loads(raw.decode('utf-8'))
        return parsed['data'] if envelope else parsed


def start_server(app):
    server = make_server('127.0.0.1', 0, app, threaded=True)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server, thread, f'http://127.0.0.1:{server.server_port}'


def login(client, username):
    return client.call('POST', '/auth/login',
                       payload={'username': username, 'password': 'Demo123456'})['access_token']


def exercise(database):
    app = create_app({'DATABASE': database, 'AI_MODE': 'mock'})
    result = app.test_cli_runner().invoke(args=['seed-demo'])
    assert result.exit_code == 0, result.output
    server, _thread, base = start_server(app)
    steps = []
    try:
        client = Client(base)
        teacher = login(client, 'demo_teacher')
        student = login(client, 'demo_student')
        peer = login(client, 'demo_classmate')
        student_id = client.call('GET', '/auth/me', student)['id']
        peer_id = client.call('GET', '/auth/me', peer)['id']
        assignment, = client.call('GET', '/assignments', student)
        assignment_id = assignment['id']
        class_id = assignment['class_id']
        task = f'/assignments/{assignment_id}'
        steps.append({'step': 'auth_and_assignment', 'assignment_id': assignment_id, 'class_id': class_id})

        client.call('PUT', task + '/pretest/questions', teacher, PRETEST)
        student_pretest = client.call('GET', task + '/pretest/questions', student)
        assert all('correct_option' not in item for item in student_pretest)
        client.call('POST', task + '/pretest/start', student, expected=(201,))
        weak = client.call('POST', task + '/pretest/submit', student, {
            'answers': [{'question_id': 1, 'selected_option': 1},
                        {'question_id': 2, 'selected_option': 1}],
        })
        client.call('PUT', task + '/quiz/questions', teacher, POSTTEST)
        client.call('POST', task + '/pretest/start', peer, expected=(201,))
        strong = client.call('POST', task + '/pretest/submit', peer, {
            'answers': [{'question_id': 1, 'selected_option': 1},
                        {'question_id': 2, 'selected_option': 0}],
        })
        steps.append({'step': 'pretest', 'student_level': weak['profile']['level'],
                      'student_score_percent': weak['profile']['score_percent'],
                      'peer_level': strong['profile']['level'],
                      'peer_score_percent': strong['profile']['score_percent']})

        experiment = client.call('POST', '/experiments', teacher, {
            'assignment_id': assignment_id, 'title': 'V0.4 真实联调实验',
        })
        experiment_id = experiment['id']
        client.call('PUT', f'/experiments/{experiment_id}/participants', teacher, {
            'groups': {'regular': [peer_id], 'teaching': [student_id]},
        })
        client.call('POST', f'/experiments/{experiment_id}/start', teacher)
        steps.append({'step': 'experiment_grouping', 'experiment_id': experiment_id})

        session = client.call('POST', task + '/sessions', student, {})
        assert session['basis'] == 'weak'
        session_path = f"/sessions/{session['id']}"
        client.call('POST', session_path + '/messages', student, {
            'request_id': 'smoke-turn-1', 'text': '协方差为零只说明两个变量无线性相关。',
        })
        client.call('POST', session_path + '/finish', student)
        evaluation = client.call('POST', session_path + '/evaluation', student)
        client.call('POST', task + '/regular-work/start', peer, expected=(201,))
        client.call('PUT', task + '/regular-work', peer, {'content': '对称的 X，令 Y = X²。'})
        steps.append({'step': 'learning', 'student_basis': session['basis'],
                      'evaluation_source': evaluation['source']})

        client.call('POST', task + '/quiz/start', student, expected=(201,))
        student_quiz = client.call('POST', task + '/quiz/submit', student, {
            'answers': [{'question_id': 1, 'selected_option': 1},
                        {'question_id': 2, 'selected_option': 0}],
        })
        client.call('POST', task + '/quiz/start', peer, expected=(201,))
        peer_quiz = client.call('POST', task + '/quiz/submit', peer, {
            'answers': [{'question_id': 1, 'selected_option': 1},
                        {'question_id': 2, 'selected_option': 0}],
        })
        steps.append({'step': 'posttest', 'student_score_percent': student_quiz['attempt']['score_percent'],
                      'student_accuracy_percent': student_quiz['attempt']['accuracy_percent'],
                      'peer_score_percent': peer_quiz['attempt']['score_percent']})

        report = client.call('GET', task + '/report', student)
        assert report['objective']['learning_gain']['available']
        assert report['objective']['learning_gain']['percentage_points'] == 50
        assert report['human_evaluation']['available']
        steps.append({'step': 'student_report', 'pretest': report['objective']['pretest']['score_percent'],
                      'posttest': report['objective']['posttest']['score_percent'],
                      'learning_gain': report['objective']['learning_gain']['percentage_points'],
                      'has_ai_section': 'ai_student' in report,
                      'has_human_evaluation': 'human_evaluation' in report})

        client.call('POST', f'/experiments/{experiment_id}/finish', teacher)
        dashboard = client.call('GET', '/teacher/dashboard', teacher)
        analytics = client.call('GET', f'/classes/{class_id}/analytics', teacher)
        exported = client.call('GET', f'/experiments/{experiment_id}/export?format=json', teacher,
                               envelope=False)
        assert len(exported['participants']) == 2
        assert all('student_id' not in row for row in exported['participants'])
        steps.append({
            'step': 'teacher_analytics_and_export',
            'dashboard_counts': dashboard['counts'],
            'class_pretest_average': analytics['aggregate']['pretest']['average_score_percent'],
            'class_posttest_average': analytics['aggregate']['posttest']['average_score_percent'],
            'experiment_participants': len(exported['participants']),
            'anonymized': exported['experiment']['anonymized'],
        })
    finally:
        server.shutdown()
        server.server_close()

    # Restart Flask and the server against the same SQLite database.
    app2 = create_app({'DATABASE': database, 'AI_MODE': 'mock'})
    server2, _thread2, base2 = start_server(app2)
    try:
        client2 = Client(base2)
        teacher2 = login(client2, 'demo_teacher')
        student2 = login(client2, 'demo_student')
        assignment, = client2.call('GET', '/assignments', student2)
        report2 = client2.call('GET', f"/assignments/{assignment['id']}/report", student2)
        assert report2['objective']['learning_gain']['percentage_points'] == 50
        experiments = client2.call('GET', '/experiments', teacher2)
        assert experiments and experiments[0]['status'] == 'completed'
        persistence = {
            'report_learning_gain_after_restart': report2['objective']['learning_gain']['percentage_points'],
            'experiment_status_after_restart': experiments[0]['status'],
            'experiment_participant_count_after_restart': experiments[0]['participant_count'],
        }
    finally:
        server2.shutdown()
        server2.server_close()
    return {'service': 'Flask HTTP + SQLite (real server socket)', 'ai_mode': 'mock',
            'steps': steps, 'persistence': persistence}


def main():
    with tempfile.TemporaryDirectory() as directory:
        result = exercise(Path(directory) / 'week3-smoke.sqlite3')
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
