import random


DAYS = ('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday')
MAX_PERIODS = 8


def load_school_grid(query_func, school_id):
    day_rows = query_func(
        """SELECT day FROM school_timetable_days
           WHERE school_id = %s
           ORDER BY FIELD(day, 'Monday','Tuesday','Wednesday','Thursday','Friday','Saturday')""",
        (school_id,),
        fetch=True
    ) or []
    periods = query_func(
        """SELECT period, label, start_time, end_time
           FROM school_timetable_periods
           WHERE school_id = %s ORDER BY period""",
        (school_id,),
        fetch=True
    ) or []
    return [row['day'] for row in day_rows], periods


def load_school_day_period_counts(query_func, school_id, days=None, default_period_count=None):
    rows = query_func(
        """SELECT day, period_count
           FROM school_timetable_day_period_counts
           WHERE school_id = %s
           ORDER BY FIELD(day, 'Monday','Tuesday','Wednesday','Thursday','Friday','Saturday')""",
        (school_id,),
        fetch=True
    ) or []
    counts = {row['day']: int(row['period_count']) for row in rows}
    active_days = list(days or DAYS)
    fallback = int(default_period_count or 0)
    for day in active_days:
        if day not in counts:
            counts[day] = 5 if day == 'Friday' and fallback >= 5 else (fallback or MAX_PERIODS)
    return counts


def parse_availability(values, days, periods, period_counts=None):
    period_counts = period_counts or {}
    valid_slots = {
        (day, int(period['period']))
        for day in days
        for period in periods
        if int(period['period']) <= int(period_counts.get(day, len(periods)))
    }
    selected = set()
    for value in values:
        parts = value.split('|')
        if len(parts) != 2:
            return None
        try:
            slot = (parts[0], int(parts[1]))
        except ValueError:
            return None
        if slot not in valid_slots:
            return None
        selected.add(slot)
    return selected


def availability_write_queries(school_id, teacher_id, selected, status, reviewer_id=None):
    queries = [
        (
            "DELETE FROM teacher_availability WHERE teacher_id = %s AND school_id = %s",
            (teacher_id, school_id),
        )
    ]
    queries.extend(
        (
            """INSERT INTO teacher_availability (school_id, teacher_id, day, period)
               VALUES (%s, %s, %s, %s)""",
            (school_id, teacher_id, day, period),
        )
        for day, period in sorted(selected)
    )
    reviewed_at = 'NOW()' if status == 'Reviewed' else 'NULL'
    queries.append((
        f"""INSERT INTO teacher_availability_submissions
            (teacher_id, school_id, status, submitted_at, reviewed_at, reviewed_by)
            VALUES (%s, %s, %s, NOW(), {reviewed_at}, %s)
            ON DUPLICATE KEY UPDATE
              school_id = VALUES(school_id),
              status = VALUES(status),
              submitted_at = NOW(),
              reviewed_at = VALUES(reviewed_at),
              reviewed_by = VALUES(reviewed_by)""",
        (teacher_id, school_id, status, reviewer_id),
    ))
    queries.append((
        """DELETE FROM timetable_generation_drafts
           WHERE school_id = %s AND status = 'Draft'""",
        (school_id,),
    ))
    return queries


def _lesson_row(task, cell, period_times):
    day, number = cell
    period = period_times[number]
    return {
        **{key: task[key] for key in ('assignment_id', 'section_id', 'subject_id', 'teacher_id', 'occurrence')},
        'day': day, 'period': number,
        'start_time': period['start_time'], 'end_time': period['end_time'],
        'room_type': 'Lab' if task['subject_type'] == 'Practical' else 'Classroom',
    }


def _repair_conflicts(placed, pending, tasks, period_times):
    """Fit outstanding lessons by moving at most one existing lesson per insertion."""
    if not pending:
        return []
    by_assignment = {task['assignment_id']: task for task in tasks}
    by_teacher, by_section = {}, {}

    def reserve(index, row):
        cell = row['day'], row['period']
        by_teacher[row['teacher_id'], cell] = index
        by_section[row['section_id'], cell] = index

    for index, row in enumerate(placed):
        reserve(index, row)
    remaining = []
    for task, reason in pending:
        for cell in task['candidates']:
            blockers = {by_teacher.get((task['teacher_id'], cell)),
                        by_section.get((task['section_id'], cell))} - {None}
            if len(blockers) > 1:
                continue
            if blockers:
                index = blockers.pop()
                old = placed[index]
                displaced = by_assignment[old['assignment_id']]
                alternate = next((other for other in displaced['candidates']
                                  if (old['teacher_id'], other) not in by_teacher
                                  and (old['section_id'], other) not in by_section), None)
                if alternate is None:
                    continue
                del by_teacher[old['teacher_id'], cell], by_section[old['section_id'], cell]
                placed[index] = _lesson_row({**displaced, 'occurrence': old['occurrence']}, alternate, period_times)
                reserve(index, placed[index])
            row = _lesson_row(task, cell, period_times)
            reserve(len(placed), row)
            placed.append(row)
            break
        else:
            remaining.append((task, reason))
    return remaining


def generate_timetable(assignments, days, periods, availability, attempts=8, period_counts=None):
    period_times = {
        int(period['period']): period
        for period in periods
    }
    active_days = tuple(days)
    available_by_teacher = {}
    for teacher_id, day, period in availability:
        available_by_teacher.setdefault(int(teacher_id), set()).add((day, int(period)))

    tasks = []
    for assignment in assignments:
        assignment_id = int(assignment['assignment_id'])
        teacher_id = int(assignment['teacher_id'])
        section_id = int(assignment['section_id'])
        subject_id = int(assignment['subject_id'])
        weekly_load = int(assignment['periods_per_week'])
        teacher_slots = available_by_teacher.get(teacher_id, set())
        candidates = [
            (day, period_number)
            for day in active_days
            for period_number in period_times
            if (day, period_number) in teacher_slots
            and period_number <= int((period_counts or {}).get(day, len(period_times)))
        ]
        for occurrence in range(1, weekly_load + 1):
            tasks.append({
                'assignment_id': assignment_id,
                'teacher_id': teacher_id,
                'section_id': section_id,
                'subject_id': subject_id,
                'occurrence': occurrence,
                'weekly_load': weekly_load,
                'candidates': candidates,
                'subject_type': assignment.get('subject_type'),
            })

    if not tasks:
        return [], []

    best_slots = []
    best_unplaced = []
    best_score = None

    for seed in range(max(1, attempts)):
        rng = random.Random(seed)
        task_order = list(tasks)
        rng.shuffle(task_order)
        task_order.sort(key=lambda task: (
            len(task['candidates']) / max(1, task['weekly_load']),
            len(task['candidates']),
            -task['weekly_load'],
        ))

        section_busy = set()
        teacher_busy = set()
        section_subject_day_count = {}
        section_day_count = {}
        teacher_day_count = {}
        placed = []
        subject_periods = set()
        unplaced = []
        total_cost = 0

        for task in task_order:
            section_id = task['section_id']
            teacher_id = task['teacher_id']
            subject_id = task['subject_id']
            available_cells = task['candidates']

            if not available_cells:
                unplaced.append((task, 'Teacher marked unavailable for every active period.'))
                continue

            candidates = [
                (day, period_number)
                for day, period_number in available_cells
                if (section_id, day, period_number) not in section_busy
                and (teacher_id, day, period_number) not in teacher_busy
            ]
            if not candidates:
                teacher_free = [
                    slot for slot in available_cells
                    if (teacher_id, slot[0], slot[1]) not in teacher_busy
                ]
                section_free = [
                    slot for slot in available_cells
                    if (section_id, slot[0], slot[1]) not in section_busy
                ]
                if not teacher_free:
                    reason = 'The teacher is already scheduled in every available period.'
                elif not section_free:
                    reason = 'The section is full in every period when this teacher is available.'
                else:
                    reason = 'Available periods are occupied by another lesson for the teacher or section.'
                unplaced.append((task, reason))
                continue

            def placement_cost(slot):
                day, period_number = slot
                repeated_subject = section_subject_day_count.get(
                    (section_id, subject_id, day), 0
                )
                section_load = section_day_count.get((section_id, day), 0)
                teacher_load = teacher_day_count.get((teacher_id, day), 0)
                adjacent_repeat = any(
                    (section_id, day, subject_id, period_number + offset) in subject_periods
                    for offset in (-1, 1)
                )
                return (
                    repeated_subject * 100
                    + section_load * 10
                    + teacher_load * 3
                    + (4 if adjacent_repeat else 0)
                )

            candidate_scores = [(placement_cost(slot), slot) for slot in candidates]
            lowest_cost = min(score for score, _ in candidate_scores)
            chosen = rng.choice([
                slot for score, slot in candidate_scores if score == lowest_cost
            ])
            day, period_number = chosen
            placed.append(_lesson_row(task, chosen, period_times))
            subject_periods.add((section_id, day, subject_id, period_number))
            total_cost += lowest_cost
            section_busy.add((section_id, day, period_number))
            teacher_busy.add((teacher_id, day, period_number))
            section_subject_day_count[(section_id, subject_id, day)] = (
                section_subject_day_count.get((section_id, subject_id, day), 0) + 1
            )
            section_day_count[(section_id, day)] = section_day_count.get((section_id, day), 0) + 1
            teacher_day_count[(teacher_id, day)] = teacher_day_count.get((teacher_id, day), 0) + 1

        score = (-len(placed), total_cost, seed)
        if best_score is None or score < best_score:
            best_score = score
            best_slots = placed
            best_unplaced = unplaced

    best_unplaced = _repair_conflicts(best_slots, best_unplaced, tasks, period_times)
    best_unplaced_rows = [
        {
            'assignment_id': task['assignment_id'],
            'occurrence': task['occurrence'],
            'reason': reason,
        }
        for task, reason in best_unplaced
    ]
    return best_slots, best_unplaced_rows
