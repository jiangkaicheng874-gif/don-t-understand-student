"""Central configuration for the V0.4 cognitive pretest.

The score thresholds below are a deliberately simple first-version engineering
rule. They are not validated educational thresholds. Keep every threshold in
this module so later calibration does not need to touch business modules.
"""

# Cognitive dimensions used by both pretest and posttest questions.
DIMENSIONS = {
    'basic': '基础知识',
    'principle': '原理理解',
    'application': '知识应用',
}
DIMENSION_KEYS = tuple(DIMENSIONS)
DIMENSION_ALIASES = {
    **{key: key for key in DIMENSIONS},
    **{label: key for key, label in DIMENSIONS.items()},
}

# First-version percentage thresholds. ``lower <= score < upper``.
WEAK_BELOW_PERCENT = 60.0
NORMAL_BELOW_PERCENT = 85.0
# A knowledge point is reported as weak when its own score is below this rule.
WEAK_KNOWLEDGE_BELOW_PERCENT = 60.0

# Level -> existing Agent basis. Do not add a second mapping elsewhere.
LEVEL_BASIS = {
    'weak': 'weak',
    'normal': 'normal',
    'strong': 'strong',
}
LEVEL_LABELS = {
    'weak': '基础较弱',
    'normal': '基础一般',
    'strong': '基础较好',
}

UNCLASSIFIED_KNOWLEDGE_POINT = '未分类'

# Exact requests used by the existing teaching UI for "AI student solves it".
# Stored replies to these prompts are the only real independent-solve evidence
# available to the V0.4 report framework.
SOLVE_PROMPTS = ('你自己算算当前题目。', '你自己算算当前题目')

PRETEST_MAX_QUESTIONS = 30
PRETEST_MAX_OPTIONS = 6
PRETEST_MAX_POINTS = 100


def normalize_dimension(value):
    """Return the stable dimension key, accepting either key or Chinese label."""
    if not isinstance(value, str):
        raise ValueError('dimension must be a string')
    key = DIMENSION_ALIASES.get(value.strip())
    if key is None:
        raise ValueError('unknown cognitive dimension')
    return key


def dimension_label(key):
    return DIMENSIONS.get(key)


def round_percent(score, total):
    """Return a two-decimal percentage, or ``None`` when no sample exists."""
    if total is None or total <= 0:
        return None
    return round(score * 100.0 / total, 2)


def classify(percent):
    """Map a 0-100 percentage to the first-version level, label and basis."""
    if percent < WEAK_BELOW_PERCENT:
        level = 'weak'
    elif percent < NORMAL_BELOW_PERCENT:
        level = 'normal'
    else:
        level = 'strong'
    return level, LEVEL_LABELS[level], LEVEL_BASIS[level]


def dimension_scores(scores):
    """Build the stable three-dimension structure.

    ``scores`` maps a dimension key to ``(score_points, total_points)``. Missing
    dimensions are still returned with ``sample_size`` 0 and a null percentage;
    absent data is never turned into zero mastery.
    """
    result = {}
    for key, label in DIMENSIONS.items():
        score, total = scores.get(key, (0, 0))
        result[key] = {
            'label': label,
            'score_points': score,
            'total_points': total,
            'score_percent': round_percent(score, total),
            'sample_size': total,
        }
    return result
