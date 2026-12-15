-- V0.4 independent cognitive pretest. Pretest records are deliberately kept
-- separate from the posttest quiz_* tables.
CREATE TABLE IF NOT EXISTS pretest_questions (
    assignment_id INTEGER NOT NULL REFERENCES assignments(id),
    question_id INTEGER NOT NULL,
    prompt TEXT NOT NULL,
    options_json TEXT NOT NULL,
    correct_option INTEGER NOT NULL CHECK (correct_option >= 0),
    knowledge_point TEXT NOT NULL,
    dimension TEXT NOT NULL CHECK (dimension IN ('basic', 'principle', 'application')),
    points INTEGER NOT NULL CHECK (points BETWEEN 1 AND 100),
    PRIMARY KEY (assignment_id, question_id)
);

CREATE TABLE IF NOT EXISTS pretest_attempts (
    assignment_id INTEGER NOT NULL REFERENCES assignments(id),
    student_id INTEGER NOT NULL REFERENCES users(id),
    started_at TEXT NOT NULL,
    completed_at TEXT,
    question_count INTEGER NOT NULL CHECK (question_count > 0),
    total_points INTEGER,
    score_points INTEGER,
    score_percent REAL,
    level TEXT,
    basis TEXT,
    PRIMARY KEY (assignment_id, student_id),
    CHECK (
        (completed_at IS NULL AND total_points IS NULL AND score_points IS NULL
         AND score_percent IS NULL AND level IS NULL AND basis IS NULL)
        OR
        (completed_at IS NOT NULL AND total_points IS NOT NULL AND score_points IS NOT NULL
         AND score_percent IS NOT NULL AND level IN ('weak', 'normal', 'strong')
         AND basis IN ('weak', 'normal', 'strong'))
    )
);

CREATE TABLE IF NOT EXISTS pretest_answers (
    assignment_id INTEGER NOT NULL,
    student_id INTEGER NOT NULL,
    question_id INTEGER NOT NULL,
    selected_option INTEGER NOT NULL CHECK (selected_option >= 0),
    is_correct INTEGER NOT NULL CHECK (is_correct IN (0, 1)),
    points_earned INTEGER NOT NULL CHECK (points_earned >= 0),
    answered_at TEXT NOT NULL,
    PRIMARY KEY (assignment_id, student_id, question_id),
    FOREIGN KEY (assignment_id, student_id)
        REFERENCES pretest_attempts(assignment_id, student_id),
    FOREIGN KEY (assignment_id, question_id)
        REFERENCES pretest_questions(assignment_id, question_id)
);

-- One row per completed pretest. Kept separate from attempts so a report can
-- read the immutable cognitive profile without recomputing it from new rules.
CREATE TABLE IF NOT EXISTS cognitive_profiles (
    assignment_id INTEGER NOT NULL,
    student_id INTEGER NOT NULL,
    total_points INTEGER NOT NULL,
    score_points INTEGER NOT NULL,
    score_percent REAL NOT NULL,
    basic_points INTEGER NOT NULL,
    basic_total INTEGER NOT NULL,
    basic_percent REAL,
    basic_question_count INTEGER NOT NULL,
    principle_points INTEGER NOT NULL,
    principle_total INTEGER NOT NULL,
    principle_percent REAL,
    principle_question_count INTEGER NOT NULL,
    application_points INTEGER NOT NULL,
    application_total INTEGER NOT NULL,
    application_percent REAL,
    application_question_count INTEGER NOT NULL,
    level TEXT NOT NULL CHECK (level IN ('weak', 'normal', 'strong')),
    level_label TEXT NOT NULL,
    basis TEXT NOT NULL CHECK (basis IN ('weak', 'normal', 'strong')),
    weak_knowledge_points_json TEXT NOT NULL,
    assessed_at TEXT NOT NULL,
    duration_seconds INTEGER,
    PRIMARY KEY (assignment_id, student_id),
    FOREIGN KEY (assignment_id, student_id)
        REFERENCES pretest_attempts(assignment_id, student_id)
);

-- V0.4 experiment metadata. Existing assignment_experiments/experiment_groups
-- remain the source for the regular/teaching learning modes. The participant
-- table below keeps the experiment-facing participant list and is ready for
-- future group codes without changing the learning engine.
CREATE TABLE IF NOT EXISTS teaching_experiments (
    id INTEGER PRIMARY KEY,
    teacher_id INTEGER NOT NULL REFERENCES users(id),
    assignment_id INTEGER NOT NULL REFERENCES assignments(id),
    title TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL CHECK (status IN ('planned', 'running', 'completed')) DEFAULT 'planned',
    planned_starts_at TEXT,
    planned_ends_at TEXT,
    started_at TEXT,
    ended_at TEXT,
    created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS teaching_experiments_teacher
    ON teaching_experiments(teacher_id, id);
CREATE INDEX IF NOT EXISTS teaching_experiments_assignment
    ON teaching_experiments(assignment_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS one_active_teaching_experiment
    ON teaching_experiments(assignment_id)
    WHERE status IN ('planned', 'running');

CREATE TABLE IF NOT EXISTS teaching_experiment_participants (
    experiment_id INTEGER NOT NULL REFERENCES teaching_experiments(id) ON DELETE CASCADE,
    student_id INTEGER NOT NULL REFERENCES users(id),
    group_code TEXT NOT NULL CHECK (group_code IN ('regular', 'teaching', 'ai_assisted', 'delayed')),
    assigned_at TEXT NOT NULL,
    started_at TEXT,
    ended_at TEXT,
    PRIMARY KEY (experiment_id, student_id)
);
CREATE INDEX IF NOT EXISTS experiment_participants_student
    ON teaching_experiment_participants(student_id);
