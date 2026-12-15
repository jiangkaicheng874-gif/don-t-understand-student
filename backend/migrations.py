"""Compatible, idempotent V0.4 database migration.

``schema.sql``, ``week2.sql`` and the additive ``week3.sql`` create new tables.
SQLite cannot add columns with ``IF NOT EXISTS``, so columns added to existing
V0.2 tables are applied here after checking ``PRAGMA table_info``. Existing
users, assignments, teaching history, quiz attempts and Agent snapshots are
never dropped or rewritten except for additive backfilling.
"""


def columns(db, table):
    return {row['name'] if hasattr(row, 'keys') else row[1]
            for row in db.execute(f'PRAGMA table_info({table})')}


def add_column(db, table, name, definition):
    if name not in columns(db, table):
        db.execute(f'ALTER TABLE {table} ADD COLUMN {name} {definition}')


def apply(db):
    # --- posttest question metadata -------------------------------------
    add_column(db, 'quiz_questions', 'knowledge_point', 'TEXT')
    add_column(db, 'quiz_questions', 'dimension',
               "TEXT CHECK (dimension IN ('basic', 'principle', 'application'))")
    add_column(db, 'quiz_questions', 'points', 'INTEGER NOT NULL DEFAULT 1')

    # --- posttest attempt scores ----------------------------------------
    add_column(db, 'quiz_attempts', 'total_points', 'INTEGER')
    add_column(db, 'quiz_attempts', 'score_points', 'INTEGER')
    add_column(db, 'quiz_attempts', 'score_percent', 'REAL')

    # --- per-answer timestamp -------------------------------------------
    add_column(db, 'quiz_answers', 'answered_at', 'TEXT')

    # Legacy questions received no per-question metadata. The assignment's
    # knowledge point is the only truthful value available; it is not invented.
    db.execute('UPDATE quiz_questions SET points = 1 WHERE points IS NULL OR points < 1')
    db.execute(
        '''UPDATE quiz_questions
           SET knowledge_point = (
               SELECT a.knowledge_point_id FROM assignments a
               WHERE a.id = quiz_questions.assignment_id
           )
           WHERE knowledge_point IS NULL'''
    )

    # Backfill legacy posttest scores from stored answers and per-question
    # points. Only completed attempts are scored; uncompleted ones stay null.
    rows = db.execute(
        '''SELECT qa.assignment_id, qa.student_id, qa.completed_at
           FROM quiz_attempts qa
           WHERE qa.completed_at IS NOT NULL
             AND (qa.total_points IS NULL OR qa.score_points IS NULL OR qa.score_percent IS NULL)'''
    ).fetchall()
    for row in rows:
        total = db.execute(
            'SELECT COALESCE(SUM(points), 0) FROM quiz_questions WHERE assignment_id = ?',
            (row['assignment_id'],),
        ).fetchone()[0]
        score = db.execute(
            '''SELECT COALESCE(SUM(q.points), 0)
               FROM quiz_answers a JOIN quiz_questions q
                 ON q.assignment_id = a.assignment_id AND q.question_id = a.question_id
               WHERE a.assignment_id = ? AND a.student_id = ? AND a.is_correct = 1''',
            (row['assignment_id'], row['student_id']),
        ).fetchone()[0]
        percent = round(score * 100.0 / total, 2) if total else 0.0
        db.execute(
            '''UPDATE quiz_attempts
               SET total_points = ?, score_points = ?, score_percent = ?
               WHERE assignment_id = ? AND student_id = ?''',
            (total, score, percent, row['assignment_id'], row['student_id']),
        )

    # A legacy answer was saved together with the attempt's completion.
    db.execute(
        '''UPDATE quiz_answers
           SET answered_at = (
               SELECT qa.completed_at FROM quiz_attempts qa
               WHERE qa.assignment_id = quiz_answers.assignment_id
                 AND qa.student_id = quiz_answers.student_id
           )
           WHERE answered_at IS NULL'''
    )
