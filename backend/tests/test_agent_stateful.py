import json
import unittest
from unittest.mock import patch
from urllib.error import URLError

import test_week2
from db import get_db


class StatefulAgentTest(unittest.TestCase):
    def setUp(self):
        self.fixture = test_week2.WeekTwoTest("test_agent_adapter_retry_and_evaluation_storage")
        self.addCleanup(self.fixture.doCleanups)
        self.fixture.setUp()
        self.settings = dict(AI_MODE="agent", AI_AGENT_URL="https://agent.example.test/teaching",
                             AI_AGENT_API_KEY="test-only", AI_AGENT_STATEFUL=True)
        self.fixture.restart(**self.settings)

    def fake_agent(self, _url, _key, payload, **_options):
        old = payload["snapshot"]
        if payload["operation"] == "prepare":
            return {"snapshot": {"version": 2, "topic": payload["assignment"]["question"],
                                 "plan": {"goals": ["写出判满条件"]}, "state": {"turn": 0}}}
        if payload["operation"] == "evaluate":
            return {"text": f"已记录 {old['state']['turn']} 轮"}
        return {"text": "我听到了。", "snapshot": {
            "version": 1, "topic": payload["assignment"]["question"],
            "state": {"turn": 1 if old is None else old["state"]["turn"] + 1},
        }}

    def snapshot(self, session_path):
        with self.fixture.app.app_context():
            row = get_db().execute("SELECT state_json FROM teaching_agent_states WHERE session_id = ?",
                                   (int(session_path.split("/")[-1]),)).fetchone()
            return json.loads(row["state_json"]) if row else None

    def test_dedup_after_restart_isolation_and_evaluate(self):
        f = self.fixture
        first, other = f.session(f.student), f.session(f.peer)
        a = {"request_id": "same-id", "text": "这是第一轮。"}
        b = {"request_id": "new-id", "text": "这是第二轮。"}
        with patch("tutor.request_json", side_effect=self.fake_agent) as request:
            f.call("POST", first + "/messages", f.student, a, expected=201)
            f.restart(**self.settings)
            f.call("POST", first + "/messages", f.student, a)
            f.call("POST", first + "/hints", f.student, {"request_id": "hint"}, expected=201)
            f.call("POST", first + "/messages", f.student, b, expected=201)
            f.call("POST", other + "/messages", f.peer, a, expected=201)
            self.assertEqual(request.call_count, 3)
            self.assertIsNone(request.call_args.args[2]["snapshot"])
            f.call("POST", first + "/finish", f.student)
            result = f.call("POST", first + "/evaluation", f.student, expected=201)
            self.assertIn("2 轮", result["text"])
        self.assertEqual(self.snapshot(first)["state"]["turn"], 2)
        self.assertEqual(self.snapshot(other)["state"]["turn"], 1)

    def test_timeout_and_concurrent_hint_do_not_save_candidate(self):
        f = self.fixture
        session = f.session(f.student)
        data = {"request_id": "a", "text": "讲解。"}
        with patch("tutor.request_json", side_effect=URLError("timeout")):
            f.call("POST", session + "/messages", f.student, data, expected=502)
        self.assertIsNone(self.snapshot(session))

        def raced(*args, **kwargs):
            f.call("POST", session + "/hints", f.student, {"request_id": "hint"}, expected=201)
            return self.fake_agent(*args, **kwargs)

        with patch("tutor.request_json", side_effect=raced):
            error = f.call("POST", session + "/messages", f.student, data, expected=409)
            self.assertEqual(error["code"], "session_changed")
        self.assertIsNone(self.snapshot(session))
        self.assertEqual(len(f.call("GET", session + "/messages", f.student)), 2)
        with patch("tutor.request_json", side_effect=self.fake_agent):
            f.call("POST", session + "/messages", f.student, data, expected=201)
        self.assertEqual(self.snapshot(session)["state"]["turn"], 1)

    def test_private_practice_reuses_session_and_stores_plan_before_teaching(self):
        f = self.fixture
        data = {"topic": "循环队列如何判满？", "basis": "strong", "request_id": "private-1"}
        created = f.call("POST", "/practice/sessions", f.student, data, expected=201)
        self.assertEqual(f.call("POST", "/practice/sessions", f.student, data), created)
        f.call("POST", "/practice/sessions", f.student, {**data, "basis": "weak"}, expected=409)
        session = f"/sessions/{created['id']}"
        f.call("GET", session + "/knowledge", f.peer, expected=404)
        for token in (f.student, f.peer, f.teacher):
            f.call("GET", f"/assignments/{created['assignment_id']}", token, expected=404)
        with patch("tutor.request_json", side_effect=self.fake_agent) as agent:
            result = f.call("POST", session + "/knowledge", f.student)
            self.assertEqual(result["basis"], "strong")
            self.assertEqual(result["state"]["turn"], 0)
            self.assertEqual(f.call("POST", session + "/knowledge", f.student), result)
            f.call("POST", session + "/messages", f.student, {"request_id": "turn", "text": "队满时不能入队。"},
                   expected=201)
            self.assertEqual(agent.call_count, 2)
            self.assertEqual(agent.call_args.args[2]["snapshot"]["state"]["turn"], 0)
            f.call("POST", session + "/finish", f.student)
            self.assertIn("1 轮", f.call("POST", session + "/evaluation", f.student, expected=201)["text"])

    def test_student_workspace_progress_and_server_side_space_privacy(self):
        f = self.fixture
        assignment, = f.call("GET", "/assignments?include=student_progress", f.student)
        self.assertEqual(assignment["student_progress"], {
            "has_plan": False, "active_session_id": None, "ended_session_id": None,
        })
        f.call("PUT", f.task + "/lesson-plan", f.student, {"content": "用反例说明不相关和独立的区别。"})
        campus = f.session(f.student)
        personal = f.call("POST", "/practice/sessions", f.student,
                          {"topic": "个人主题", "request_id": "private-space"}, expected=201)
        f.call("GET", "/sessions?space=incorrect", f.student, expected=400)
        records = f.call("GET", "/sessions?space=campus", f.student)
        self.assertEqual([(r["id"], r["space"], r["course_id"]) for r in records],
                         [(int(campus.split("/")[-1]), "campus", assignment["course_id"])])
        private, = f.call("GET", "/sessions?space=personal", f.student)
        self.assertEqual((private["id"], private["space"]), (personal["id"], "personal"))
        self.assertEqual(f.call("GET", "/sessions?space=personal", f.peer), [])
        f.call("GET", "/sessions?space=personal", f.teacher, expected=403)
        f.call("GET", f"/sessions/{private['id']}/messages", f.peer, expected=404)
        f.call("GET", f"/sessions/{private['id']}/evaluation", f.teacher, expected=404)
        self.assertNotIn("student_progress", f.call("GET", "/assignments?include=student_progress", f.teacher)[0])
        peer, = f.call("GET", "/assignments?include=student_progress", f.peer)
        self.assertFalse(peer["student_progress"]["has_plan"])
        f.call("POST", campus + "/finish", f.student)
        done, = f.call("GET", "/assignments?include=student_progress", f.student)
        progress = done["student_progress"]
        self.assertTrue(progress["has_plan"])
        self.assertIsNone(progress["active_session_id"])
        self.assertEqual(progress["ended_session_id"], records[0]["id"])
        self.assertNotIn("task_workflow", done)
