import contextlib
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

from app import create_app
from db import get_db, utc_now


PRETEST = {'questions': [
    {'prompt': '基础题', 'options': ['甲', '乙'], 'correct_option': 1,
     'knowledge_point': 'kp-1', 'dimension': 'basic', 'points': 1},
    {'prompt': '原理题', 'options': ['甲', '乙'], 'correct_option': 0,
     'knowledge_point': 'kp-1', 'dimension': 'principle', 'points': 2},
    {'prompt': '应用题', 'options': ['甲', '乙'], 'correct_option': 0,
     'knowledge_point': 'kp-2', 'dimension': 'application', 'points': 2},
]}

POSTTEST = {'questions': [
    {'prompt': '后测原理', 'options': ['甲', '乙'], 'correct_option': 1,
     'knowledge_point': 'kp-1', 'dimension': 'principle', 'points': 2},
    {'prompt': '后测应用', 'options': ['甲', '乙'], 'correct_option': 0,
     'knowledge_point': 'kp-2', 'dimension': 'application', 'points': 3},
]}


class WeekThreeTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.database = Path(temp.name) / 'week3.sqlite3'
        self.config = {'TESTING': True, 'AI_MODE': 'mock', 'DATABASE': self.database}
        self.restart()
        result = self.app.test_cli_runner().invoke(args=['seed-demo'])
        self.assertEqual(result.exit_code, 0, result.output)
        self.teacher = self.login('demo_teacher')
        self.student = self.login('demo_student')
        self.peer = self.login('demo_classmate')
        self.outside = self.login('demo_other')
        self.student_id = self.call('GET', '/auth/me', self.student)['id']
        self.peer_id = self.call('GET', '/auth/me', self.peer)['id']
        assignment, = self.call('GET', '/assignments', self.student)
        self.assignment_id = assignment['id']
        self.class_id = assignment['class_id']
        self.course_id = assignment['course_id']
        self.task = f'/assignments/{self.assignment_id}'

    def restart(self, **config):
        self.app = create_app({**self.config, **config})
        self.client = self.app.test_client()

    def call(self, method, path, token=None, payload=None, *, expected=200):
        headers = {'Authorization': f'Bearer {token}'} if token else {}
        result = self.client.open('/api/v1' + path, method=method, json=payload, headers=headers)
        self.assertEqual(result.status_code, expected, result.get_data(as_text=True))
        return result.get_json()['data' if expected < 400 else 'error']

    def login(self, username):
        return self.call('POST', '/auth/login',
                         payload={'username': username, 'password': 'Demo123456'})['access_token']

    def new_teacher(self, username='teacher_week3'):
        result = self.app.test_cli_runner().invoke(args=[
            'create-user', username, '--role', 'teacher', '--name', '另一教师', '--password', 'Demo123456',
        ])
        self.assertEqual(result.exit_code, 0, result.output)
        return self.login(username)

    def configure_pretest(self, payload=PRETEST):
        return self.call('PUT', self.task + '/pretest/questions', self.teacher, payload)

    def configure_posttest(self, payload=POSTTEST):
        return self.call('PUT', self.task + '/quiz/questions', self.teacher, payload)

    def complete_pretest(self, token, selected, *, expected=200, start_expected=201):
        self.call('POST', self.task + '/pretest/start', token, expected=start_expected)
        return self.call('POST', self.task + '/pretest/submit', token, {
            'answers': [{'question_id': index, 'selected_option': option}
                        for index, option in enumerate(selected, 1)],
        }, expected=expected)

    def complete_learning(self, token, *, regular=False, text='协方差为零只说明两个变量无线性相关。'):
        if regular:
            self.call('POST', self.task + '/regular-work/start', token, expected=201)
            return self.call('PUT', self.task + '/regular-work', token, {'content': text})
        session = self.call('POST', self.task + '/sessions', token, {}, expected=201)
        path = f"/sessions/{session['id']}"
        self.call('POST', path + '/messages', token,
                  {'request_id': f'w3-turn-{session["id"]}', 'text': text}, expected=201)
        self.call('POST', path + '/finish', token)
        return session

    def complete_posttest(self, token, selected):
        self.call('POST', self.task + '/quiz/start', token, expected=201)
        return self.call('POST', self.task + '/quiz/submit', token, {
            'answers': [{'question_id': index, 'selected_option': option}
                        for index, option in enumerate(selected, 1)],
        })

    def test_pretest_flow_thresholds_profile_and_basis_mapping(self):
        from cognitive import classify

        self.assertEqual(classify(59.99)[0], 'weak')
        self.assertEqual(classify(60)[0], 'normal')
        self.assertEqual(classify(84.99)[0], 'normal')
        self.assertEqual(classify(85)[0], 'strong')

        questions = self.configure_pretest()
        self.assertTrue(all('correct_option' in question for question in questions))
        student_questions = self.call('GET', self.task + '/pretest/questions', self.student)
        self.assertEqual(len(student_questions), 3)
        self.assertTrue(all('correct_option' not in question for question in student_questions))
        self.assertEqual(self.call('GET', self.task + '/pretest', self.student)['attempt'], None)

        started = self.call('POST', self.task + '/pretest/start', self.student, expected=201)
        self.assertEqual(started['attempt']['status'], 'in_progress')
        self.assertTrue(all('correct_option' not in question for question in started['questions']))
        self.assertEqual(self.call('POST', self.task + '/pretest/start', self.student)['attempt']['status'],
                         'in_progress')

        weak = self.complete_pretest(self.student, [0, 1, 1], start_expected=200)
        self.assertEqual(weak['profile']['level'], 'weak')
        self.assertEqual(weak['profile']['level_label'], '基础较弱')
        self.assertEqual(weak['profile']['basis'], 'weak')
        self.assertEqual(weak['profile']['score_percent'], 0)
        self.assertEqual(len(weak['profile']['dimension_scores']), 3)
        self.assertEqual(len(weak['profile']['weak_knowledge_points']), 2)
        self.call('POST', self.task + '/pretest/submit', self.student, {
            'answers': [{'question_id': index, 'selected_option': option}
                        for index, option in enumerate([0, 1, 1], 1)],
        })
        self.call('POST', self.task + '/pretest/submit', self.student, {
            'answers': [{'question_id': index, 'selected_option': 0} for index in (1, 2, 3)],
        }, expected=409)
        self.call('PUT', self.task + '/pretest/questions', self.teacher,
                  {'questions': PRETEST['questions'][:2]}, expected=409)
        self.configure_pretest()

        student_profile = self.call('GET', self.task + '/pretest/profile', self.student)
        self.assertEqual(student_profile['level'], 'weak')
        teacher_profile = self.call(
            'GET', self.task + f'/pretest/profile?student_id={self.student_id}', self.teacher)
        self.assertEqual(teacher_profile['score_percent'], 0)
        self.call('GET', self.task + '/pretest/profile', self.teacher, expected=400)
        self.call('GET', self.task + '/pretest/profile', self.outside, expected=404)

        strong = self.complete_pretest(self.peer, [1, 0, 0])
        self.assertEqual(strong['profile']['level'], 'strong')
        self.assertEqual(strong['profile']['basis'], 'strong')

        weak_session = self.call('POST', self.task + '/sessions', self.student,
                                 {'basis': 'strong'}, expected=201)
        strong_session = self.call('POST', self.task + '/sessions', self.peer, {}, expected=201)
        self.assertEqual(weak_session['basis'], 'weak')
        self.assertEqual(strong_session['basis'], 'strong')
        learning = self.call('GET', self.task + '/learning', self.student)
        self.assertTrue(learning['pretest_configured'])
        self.assertTrue(learning['pretest_completed'])
        self.assertEqual(learning['pretest_level'], 'weak')
        self.assertEqual(learning['pretest_basis'], 'weak')
        self.assertIsNone(self.call('GET', self.task + '/quiz', self.student))
        self.assertEqual(self.call('GET', '/me/quiz-history', self.student), [])
        self.call('GET', self.task + '/pretest/profiles', self.student, expected=403)
        profiles = self.call('GET', self.task + '/pretest/profiles', self.teacher)
        self.assertEqual(profiles[0]['profile']['level'], 'weak')
        self.assertEqual(profiles[1]['profile']['level'], 'strong')
        config = self.call('GET', '/cognitive/config', self.student)
        self.assertEqual(config['thresholds']['weak_below_percent'], 60)
        self.assertEqual(config['thresholds']['normal_below_percent'], 85)
        progress = self.call('GET', self.task + '/progress', self.teacher)
        student_row = next(row for row in progress if row['student_id'] == self.student_id)
        self.assertTrue(student_row['pretest_started'])
        self.assertTrue(student_row['pretest_completed'])
        self.assertFalse(student_row['quiz_completed'])

    def test_posttest_metadata_scoring_history_and_permissions(self):
        self.configure_posttest()
        teacher_questions = self.call('GET', self.task + '/quiz/questions', self.teacher)
        self.assertEqual(teacher_questions[0]['knowledge_point'], 'kp-1')
        self.assertEqual(teacher_questions[0]['dimension'], 'principle')
        self.assertEqual(teacher_questions[0]['points'], 2)
        self.call('GET', self.task + '/quiz/questions', self.student, expected=403)
        self.complete_learning(self.student)
        started = self.call('POST', self.task + '/quiz/start', self.student, expected=201)
        self.assertTrue(all('correct_option' not in question for question in started['questions']))
        self.assertEqual(started['attempt']['total_points'], 5)
        result = self.call('POST', self.task + '/quiz/submit', self.student, {
            'answers': [{'question_id': 1, 'selected_option': 1},
                        {'question_id': 2, 'selected_option': 1}],
        })
        attempt = result['attempt']
        self.assertEqual(attempt['correct_count'], 1)
        self.assertEqual(attempt['accuracy_percent'], 50)
        self.assertEqual(attempt['total_points'], 5)
        self.assertEqual(attempt['score_points'], 2)
        self.assertEqual(attempt['score_percent'], 40)
        self.assertTrue(all(answer['answered_at'] for answer in result['answers']))
        self.call('POST', self.task + '/quiz/submit', self.student, {
            'answers': [{'question_id': 2, 'selected_option': 1},
                        {'question_id': 1, 'selected_option': 1}],
        })
        self.call('POST', self.task + '/quiz/submit', self.student, {
            'answers': [{'question_id': 1, 'selected_option': 0},
                        {'question_id': 2, 'selected_option': 0}],
        }, expected=409)
        history = self.call('GET', '/me/quiz-history', self.student)
        self.assertEqual(len(history), 1)
        self.assertEqual(history[0]['score_percent'], 40)
        self.assertEqual(history[0]['accuracy_percent'], 50)
        self.assertEqual(history[0]['title'], '协方差为零与独立性')
        self.assertEqual(self.call('GET', '/me/quiz-history', self.outside), [])
        self.call('GET', self.task, self.outside, expected=404)

    def test_learning_report_objective_ai_state_evidence_and_gain(self):
        self.configure_pretest()
        self.complete_pretest(self.student, [1, 0, 1])
        self.configure_posttest()
        session = self.complete_learning(self.student)
        session_id = session['id']
        with self.app.app_context():
            db = get_db()
            first_user_id = db.execute(
                "SELECT id FROM messages WHERE session_id = ? AND role = 'user' ORDER BY id LIMIT 1",
                (session_id,),
            ).fetchone()[0]
            now = utc_now()
            db.execute(
                '''INSERT INTO messages (session_id, role, text, source, created_at, request_id)
                   VALUES (?, 'user', '你自己算算当前题目。', 'user', ?, 'solve-1')''',
                (session_id, now),
            )
            solve_id = db.execute('SELECT MAX(id) FROM messages WHERE session_id = ?', (session_id,)).fetchone()[0]
            db.execute(
                '''INSERT INTO messages (session_id, role, text, source, created_at, request_id)
                   VALUES (?, 'student', '小知的独立解答：用对称分布构造反例。', 'model', ?, 'solve-1')''',
                (session_id, now),
            )
            message_id = db.execute(
                'SELECT MAX(id) FROM messages WHERE session_id = ?', (session_id,),
            ).fetchone()[0]
            snapshot = {
                'version': 2, 'topic': '为什么协方差为零，不一定代表两个随机变量独立？', 'basis': 'normal',
                'state': {
                    'turn': 1,
                    'initial_knowledge': [{'id': 'K1', 'text': '数学期望描述随机变量的平均水平。',
                                           'status': 'preset', 'evidence': [
                                               {'source': 'preset', 'turn': 0, 'quote': '数学期望',
                                                'utterance': '数学期望描述随机变量的平均水平。'}]}],
                    'learned_knowledge': [{'id': 'K2', 'text': '协方差为零只说明无线性相关。',
                                           'status': 'unverified', 'evidence': [
                                               {'source': 'human', 'turn': 1, 'quote': '协方差为零',
                                                'utterance': '协方差为零只说明两个变量无线性相关。'}]}],
                    'misconceptions': [{'id': 'K3', 'text': '协方差为零就独立。',
                                        'status': 'corrected_by_teacher', 'evidence': [
                                            {'source': 'human', 'turn': 1, 'quote': '协方差为零',
                                             'utterance': '协方差为零只说明两个变量无线性相关。'}]}],
                    'unresolved_questions': [{'id': 'K4', 'text': '为什么不独立？',
                                              'status': 'open', 'evidence': [
                                                  {'source': 'human', 'turn': 1, 'quote': '协方差为零',
                                                   'utterance': '协方差为零只说明两个变量无线性相关。'}]}],
                    'resolved_questions': [],
                },
                'plan': {'prerequisites': ['概率基础'], 'initial_knowledge': ['数学期望描述随机变量的平均水平。'],
                         'goals': ['理解协方差与线性相关', '说明独立性的判定'],
                         'gaps': ['联合分布'], 'extensions': []},
                'coverage': {'G1': ['K2']},
            }
            db.execute(
                'INSERT INTO teaching_agent_states (session_id, message_id, state_json) VALUES (?, ?, ?)',
                (session_id, message_id, json.dumps(snapshot, ensure_ascii=False)),
            )
            db.execute('UPDATE teaching_agent_states SET message_id = ? WHERE session_id = ?',
                       (message_id, session_id))
            self.assertNotEqual(first_user_id, solve_id)
        self.call('POST', f'/sessions/{session_id}/evaluation', self.student, expected=201)
        self.complete_posttest(self.student, [1, 0])
        report = self.call('GET', self.task + '/report', self.student)
        objective = report['objective']
        self.assertTrue(objective['pretest']['completed'])
        self.assertTrue(objective['posttest']['completed'])
        self.assertEqual(objective['pretest']['score_percent'], 60)
        self.assertEqual(objective['posttest']['score_percent'], 100)
        self.assertTrue(objective['learning_gain']['available'])
        self.assertEqual(objective['learning_gain']['percentage_points'], 40)
        self.assertTrue(objective['knowledge_point_results']['pretest'])
        self.assertTrue(objective['knowledge_point_results']['posttest'])

        ai = report['ai_student']
        self.assertTrue(ai['available'])
        self.assertEqual([item['text'] for item in ai['initial_knowledge']], ['数学期望描述随机变量的平均水平。'])
        self.assertEqual([item['text'] for item in ai['learned_knowledge']], ['协方差为零只说明无线性相关。'])
        self.assertEqual(len(ai['pending_verification']), 1)
        self.assertEqual(len(ai['misconceptions']), 1)
        self.assertEqual(len(ai['goals']), 2)
        self.assertEqual(len(ai['unmastered_goals']), 1)
        self.assertEqual(len(ai['independent_solve_results']), 1)
        self.assertEqual(ai['independent_solve_results'][0]['reply_source'], 'model')

        human = report['human_evaluation']
        self.assertTrue(human['available'])
        self.assertEqual(human['generated_by'], 'ai')
        self.assertTrue(human['evidence_message_ids'])
        self.assertTrue(human['categories']['explained_clearly']['items'])
        self.assertEqual(human['categories']['explained_clearly']['items'][0]['status'], 'pending_verification')
        self.assertTrue(human['categories']['possible_misconceptions']['items'])
        self.assertTrue(human['categories']['under_explained']['items'])
        self.assertEqual(human['categories']['possible_misconceptions']['status'], 'pending_verification')

        peer_report = self.call('GET', self.task + '/report', self.peer)
        self.assertFalse(peer_report['objective']['pretest']['completed'])
        self.assertFalse(peer_report['objective']['posttest']['completed'])
        self.assertFalse(peer_report['objective']['learning_gain']['available'])
        self.assertIsNone(peer_report['objective']['learning_gain']['percentage_points'])
        reports = self.call('GET', self.task + '/reports', self.teacher)
        self.assertEqual(len(reports['students']), 2)
        self.assertIn('ai_student', reports['students'][0])
        self.assertEqual(reports['summary']['students'], 2)
        student_only = self.call(
            'GET', self.task + f'/reports?student_id={self.student_id}', self.teacher)
        self.assertEqual(len(student_only['students']), 1)
        self.assertEqual(student_only['students'][0]['student_id'], self.student_id)

    def test_teacher_dashboard_class_analytics_and_empty_class(self):
        self.configure_pretest()
        self.complete_pretest(self.student, [1, 0, 1])
        self.complete_pretest(self.peer, [1, 0, 0])
        self.configure_posttest()
        self.complete_learning(self.student)
        self.complete_posttest(self.student, [1, 0])
        self.call('POST', '/assignments', self.teacher, {
            'class_id': self.class_id, 'title': '未配置测验的作业', 'question': '说明概念。',
        }, expected=201)

        dashboard = self.call('GET', '/teacher/dashboard', self.teacher)
        self.assertEqual(dashboard['counts']['courses'], 1)
        self.assertEqual(dashboard['counts']['classes'], 2)
        self.assertEqual(dashboard['counts']['students'], 3)
        self.assertEqual(dashboard['counts']['assignments'], 2)
        self.assertEqual(dashboard['completion']['assignment_learning']['sample_size'], 4)
        self.assertEqual(dashboard['completion']['assignment_learning']['completed'], 1)
        self.assertEqual(dashboard['completion']['assignment_learning']['rate_percent'], 25)
        self.assertEqual(dashboard['completion']['pretest']['eligible_sample_size'], 2)
        self.assertEqual(dashboard['completion']['pretest']['completed'], 2)
        self.assertEqual(dashboard['completion']['pretest']['rate_percent'], 100)
        self.assertEqual(dashboard['averages']['pretest_score_percent']['value'], 80)
        self.assertEqual(dashboard['averages']['posttest_score_percent']['sample_size'], 1)
        self.assertEqual(dashboard['averages']['posttest_score_percent']['value'], 100)
        self.assertEqual(dashboard['averages']['learning_gain_percentage_points']['sample_size'], 1)
        self.assertEqual(dashboard['averages']['learning_gain_percentage_points']['value'], 40)
        self.assertEqual(len(dashboard['recent_assignments']), 2)
        empty_assignment = next(item for item in dashboard['recent_assignments']
                                if item['title'] == '未配置测验的作业')
        self.assertFalse(empty_assignment['pretest_configured'])
        self.assertIsNone(empty_assignment['posttest_average_score_percent'])

        analytics = self.call('GET', f'/classes/{self.class_id}/analytics', self.teacher)
        self.assertEqual(analytics['student_count'], 2)
        self.assertEqual(analytics['assignment_count'], 2)
        self.assertEqual(analytics['aggregate']['pretest']['completed'], 2)
        self.assertEqual(analytics['aggregate']['pretest']['average_score_percent'], 80)
        self.assertEqual(analytics['aggregate']['posttest']['completed'], 1)
        self.assertEqual(analytics['aggregate']['posttest']['average_score_percent'], 100)
        self.assertEqual(analytics['aggregate']['learning_gain']['paired_sample_size'], 1)
        self.assertEqual(analytics['aggregate']['learning_gain']['average_percentage_points'], 40)
        self.assertEqual(analytics['aggregate']['cognitive_levels']['levels'], {'weak': 0, 'normal': 1, 'strong': 1})
        self.assertEqual(analytics['aggregate']['knowledge_points']['pretest'][0]['correct_rate_percent'], 100)
        self.assertEqual(analytics['aggregate']['teaching']['completed_sample_size'], 1)
        assignment_analytics = self.call('GET', self.task + '/analytics', self.teacher)
        self.assertEqual(assignment_analytics['posttest']['average_score_percent'], 100)
        self.call('GET', f'/classes/{self.class_id}/analytics', self.student, expected=403)

        empty_class = self.call('POST', f'/courses/{self.course_id}/classes', self.teacher,
                                {'name': '空班'}, expected=201)
        empty = self.call('GET', f"/teacher/dashboard?class_id={empty_class['id']}", self.teacher)
        self.assertEqual(empty['counts']['students'], 0)
        self.assertEqual(empty['counts']['assignments'], 0)
        self.assertIsNone(empty['completion']['assignment_learning']['rate_percent'])
        self.assertIsNone(empty['completion']['pretest']['rate_percent'])
        self.assertIsNone(empty['averages']['posttest_score_percent']['value'])
        other_teacher = self.new_teacher()
        self.call('GET', f'/classes/{self.class_id}/analytics', other_teacher, expected=404)
        other_dashboard = self.call('GET', '/teacher/dashboard', other_teacher)
        self.assertEqual(other_dashboard['counts']['students'], 0)

    def test_experiment_lifecycle_group_statistics_and_anonymous_export(self):
        self.configure_pretest()
        self.configure_posttest()
        experiment = self.call('POST', '/experiments', self.teacher, {
            'assignment_id': self.assignment_id, 'title': 'V0.4 教学方式对照实验',
            'description': '真实数据导出验证',
        }, expected=201)
        experiment_id = experiment['id']
        self.assertEqual(experiment['status'], 'planned')
        self.call('POST', '/experiments', self.teacher, {
            'assignment_id': self.assignment_id, 'title': '重复实验',
        }, expected=409)
        participants = self.call('PUT', f'/experiments/{experiment_id}/participants', self.teacher, {
            'groups': {'regular': [self.peer_id], 'teaching': [self.student_id]},
        })
        self.assertEqual(participants['participant_count'], 2)
        self.assertEqual(participants['group_counts'], {'regular': 1, 'teaching': 1})
        self.call('PUT', f'/experiments/{experiment_id}/participants', self.teacher, {
            'participants': [{'student_id': self.student_id, 'group_code': 'ai_assisted'}],
        }, expected=400)
        self.call('GET', f'/experiments/{experiment_id}', self.student, expected=403)
        other_teacher = self.new_teacher()
        self.call('GET', f'/experiments/{experiment_id}', other_teacher, expected=404)

        self.complete_pretest(self.student, [1, 0, 1])
        self.complete_pretest(self.peer, [1, 0, 0])
        started = self.call('POST', f'/experiments/{experiment_id}/start', self.teacher)
        self.assertEqual(started['status'], 'running')
        self.assertTrue(started['started_at'])
        self.assertTrue(all(item['started_at'] for item in started['participants']))
        self.call('PUT', f'/experiments/{experiment_id}/participants', self.teacher, {
            'groups': {'regular': [self.peer_id], 'teaching': [self.student_id]},
        }, expected=409)
        self.complete_learning(self.student)
        self.complete_learning(self.peer, regular=True)
        self.complete_posttest(self.student, [1, 0])
        self.complete_posttest(self.peer, [1, 0])
        finished = self.call('POST', f'/experiments/{experiment_id}/finish', self.teacher)
        self.assertEqual(finished['status'], 'completed')
        self.assertTrue(finished['ended_at'])
        self.assertTrue(all(item['ended_at'] for item in finished['participants']))
        stats = self.call('GET', f'/experiments/{experiment_id}/statistics', self.teacher)
        for group in ('regular', 'teaching'):
            self.assertEqual(stats['statistics'][group]['students'], 1)
            self.assertEqual(stats['statistics'][group]['pretest_completed'], 1)
            self.assertEqual(stats['statistics'][group]['posttest_completed'], 1)
            self.assertEqual(stats['statistics'][group]['paired_sample_size'], 1)
        self.assertEqual(stats['statistics']['teaching']['average_learning_gain_percentage_points'], 40)
        self.assertEqual(stats['statistics']['regular']['average_learning_gain_percentage_points'], 0)

        json_response = self.client.get(
            f'/api/v1/experiments/{experiment_id}/export?format=json',
            headers={'Authorization': f'Bearer {self.teacher}'},
        )
        self.assertEqual(json_response.status_code, 200)
        exported = json.loads(json_response.get_data(as_text=True))
        self.assertTrue(exported['experiment']['anonymized'])
        self.assertEqual(len(exported['participants']), 2)
        self.assertEqual([row['anonymous_id'] for row in exported['participants']], ['P001', 'P002'])
        for row in exported['participants']:
            self.assertNotIn('student_id', row)
            self.assertNotIn('display_name', row)
            self.assertNotIn('username', row)
            self.assertIn(row['group'], ('regular', 'teaching'))
            self.assertTrue(row['pretest_completed'])
            self.assertTrue(row['posttest_completed'])
        self.assertNotIn('teacher_id', exported['experiment'])
        csv_response = self.client.get(
            f'/api/v1/experiments/{experiment_id}/export?format=csv',
            headers={'Authorization': f'Bearer {self.teacher}'},
        )
        self.assertEqual(csv_response.status_code, 200)
        csv_text = csv_response.get_data(as_text=True)
        self.assertIn('anonymous_id,group', csv_text)
        self.assertIn('P001', csv_text)
        self.assertNotIn('display_name', csv_text)
        self.assertNotIn('demo_student', csv_text)
        self.call('GET', f'/experiments/{experiment_id}/export', self.student, expected=403)

    def test_legacy_database_migration_is_additive_and_idempotent(self):
        legacy = self.database.with_name('legacy-week2.sqlite3')
        schema_dir = Path(__file__).resolve().parents[1]
        with contextlib.closing(sqlite3.connect(legacy)) as db:
            for name in ('schema.sql', 'week2.sql', 'agent_state.sql', 'interaction.sql', 'board.sql'):
                db.executescript((schema_dir / name).read_text(encoding='utf-8'))
            db.execute("INSERT INTO users (id, username, display_name, role, password_hash) "
                       "VALUES (10, 'legacy_teacher', '历史教师', 'teacher', 'hash')")
            db.execute("INSERT INTO users (id, username, display_name, role, password_hash) "
                       "VALUES (11, 'legacy_student', '历史学生', 'student', 'hash')")
            db.execute("INSERT INTO courses (id, teacher_id, title) VALUES (5, 10, '历史课程')")
            db.execute("INSERT INTO classes (id, course_id, name) VALUES (6, 5, '历史班级')")
            db.execute("INSERT INTO enrollments (class_id, student_id) VALUES (6, 11)")
            db.execute("INSERT INTO assignments (id, class_id, title, question, requirements, "
                       "knowledge_point_id, published_at) VALUES "
                       "(7, 6, '历史作业', '问题', '', 'kp-legacy', '2026-12-01T00:00:00Z')")
            db.execute("INSERT INTO quiz_questions (assignment_id, question_id, prompt, options_json, correct_option) "
                       "VALUES (7, 1, '旧题一', '[\"甲\",\"乙\"]', 1)")
            db.execute("INSERT INTO quiz_questions (assignment_id, question_id, prompt, options_json, correct_option) "
                       "VALUES (7, 2, '旧题二', '[\"甲\",\"乙\"]', 0)")
            db.execute("INSERT INTO quiz_attempts (assignment_id, student_id, mode, started_at, completed_at, "
                       "question_count, correct_count) VALUES "
                       "(7, 11, 'teaching', '2026-12-01T01:00:00Z', '2026-12-01T01:01:00Z', 2, 1)")
            db.execute("INSERT INTO quiz_answers (assignment_id, student_id, question_id, selected_option, is_correct) "
                       "VALUES (7, 11, 1, 1, 1)")
            db.execute("INSERT INTO quiz_answers (assignment_id, student_id, question_id, selected_option, is_correct) "
                       "VALUES (7, 11, 2, 1, 0)")
            db.commit()
        self.config['DATABASE'] = legacy
        for _ in range(2):
            self.restart()
            with self.app.app_context():
                db = get_db()
                self.assertEqual(db.execute('SELECT title FROM courses WHERE id = 5').fetchone()[0], '历史课程')
                question = db.execute('SELECT knowledge_point, dimension, points FROM quiz_questions '
                                      'WHERE assignment_id = 7 AND question_id = 1').fetchone()
                self.assertEqual((question['knowledge_point'], question['dimension'], question['points']),
                                 ('kp-legacy', None, 1))
                attempt = db.execute('SELECT total_points, score_points, score_percent FROM quiz_attempts '
                                     'WHERE assignment_id = 7 AND student_id = 11').fetchone()
                self.assertEqual((attempt['total_points'], attempt['score_points'], attempt['score_percent']),
                                 (2, 1, 50))
                answered_at = db.execute('SELECT answered_at FROM quiz_answers '
                                         'WHERE assignment_id = 7 AND student_id = 11 AND question_id = 1').fetchone()[0]
                self.assertEqual(answered_at, '2026-12-01T01:01:00Z')
                self.assertEqual(db.execute('SELECT COUNT(*) FROM pretest_questions').fetchone()[0], 0)
                self.assertEqual(db.execute('PRAGMA foreign_key_check').fetchall(), [])
