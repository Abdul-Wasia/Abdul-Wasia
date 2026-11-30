import unittest

from routes.timetable_scheduler import (
    availability_write_queries,
    generate_timetable,
    parse_availability,
)


class TimetableSchedulerTests(unittest.TestCase):
    def setUp(self):
        self.periods = [
            {'period': 1, 'start_time': '08:00', 'end_time': '08:45'},
            {'period': 2, 'start_time': '08:50', 'end_time': '09:35'},
            {'period': 3, 'start_time': '09:40', 'end_time': '10:25'},
        ]

    def test_schedule_respects_load_teacher_availability_and_both_conflict_rules(self):
        assignments = [
            {
                'assignment_id': 1, 'teacher_id': 10, 'section_id': 100,
                'subject_id': 20, 'periods_per_week': 2, 'subject_type': 'Theory',
            },
            {
                'assignment_id': 2, 'teacher_id': 10, 'section_id': 101,
                'subject_id': 21, 'periods_per_week': 2, 'subject_type': 'Practical',
            },
        ]
        days = ['Monday', 'Tuesday']
        availability = {
            (10, day, period)
            for day in days
            for period in (1, 2, 3)
        }

        slots, unplaced = generate_timetable(assignments, days, self.periods, availability)

        self.assertEqual(len(slots), 4)
        self.assertEqual(unplaced, [])
        self.assertEqual(
            {assignment_id: sum(slot['assignment_id'] == assignment_id for slot in slots)
             for assignment_id in (1, 2)},
            {1: 2, 2: 2},
        )
        self.assertEqual(
            len({(slot['teacher_id'], slot['day'], slot['period']) for slot in slots}),
            len(slots),
        )
        self.assertEqual(
            len({(slot['section_id'], slot['day'], slot['period']) for slot in slots}),
            len(slots),
        )
        self.assertTrue(all(slot['room_type'] == 'Lab' for slot in slots if slot['subject_id'] == 21))

    def test_unplaced_lesson_explains_teacher_availability_conflict(self):
        assignment = {
            'assignment_id': 3, 'teacher_id': 11, 'section_id': 102,
            'subject_id': 22, 'periods_per_week': 2, 'subject_type': 'Theory',
        }

        slots, unplaced = generate_timetable(
            [assignment],
            ['Monday'],
            [self.periods[0]],
            {(11, 'Monday', 1)},
        )

        self.assertEqual(len(slots), 1)
        self.assertEqual(len(unplaced), 1)
        self.assertIn('teacher is already scheduled', unplaced[0]['reason'].lower())

    def test_no_availability_leaves_all_lessons_unplaced(self):
        assignment = {
            'assignment_id': 4, 'teacher_id': 12, 'section_id': 103,
            'subject_id': 23, 'periods_per_week': 1, 'subject_type': 'Theory',
        }

        slots, unplaced = generate_timetable(
            [assignment],
            ['Monday'],
            [self.periods[0]],
            set(),
        )

        self.assertEqual(slots, [])
        self.assertIn('unavailable', unplaced[0]['reason'].lower())

    def test_single_attempt_recovers_when_an_earlier_lesson_can_move(self):
        assignments = [
            dict(assignment_id=i, teacher_id=t, section_id=s, subject_id=i, periods_per_week=1)
            for i, (t, s) in enumerate([(1, 1), (2, 1), (3, 2), (2, 2)])
        ]
        availability = {(t, 'Monday', p) for t in (1, 2, 3) for p in (1, 2)}
        slots, unplaced = generate_timetable(assignments, ['Monday'], self.periods,
                                              availability, attempts=1)
        self.assertFalse(unplaced)
        self.assertCountEqual([s['assignment_id'] for s in slots], range(4))
        for key in ('teacher_id', 'section_id'):
            self.assertEqual(len({(s[key], s['day'], s['period']) for s in slots}), 4)
        for s in slots:
            self.assertIn((s['teacher_id'], s['day'], s['period']), availability)
            self.assertEqual(s['start_time'], self.periods[s['period'] - 1]['start_time'])

    def test_same_section_conflict_is_reported(self):
        assignments = [
            {
                'assignment_id': 5, 'teacher_id': 13, 'section_id': 104,
                'subject_id': 24, 'periods_per_week': 1, 'subject_type': 'Theory',
            },
            {
                'assignment_id': 6, 'teacher_id': 14, 'section_id': 104,
                'subject_id': 25, 'periods_per_week': 1, 'subject_type': 'Theory',
            },
        ]

        slots, unplaced = generate_timetable(
            assignments,
            ['Monday'],
            [self.periods[0]],
            {(13, 'Monday', 1), (14, 'Monday', 1)},
        )

        self.assertEqual(len(slots), 1)
        self.assertEqual(len(unplaced), 1)
        self.assertIn('section is full', unplaced[0]['reason'].lower())

    def test_availability_parser_rejects_slots_outside_school_grid(self):
        days = ['Monday']
        periods = [{'period': 1}, {'period': 2}]

        self.assertEqual(
            parse_availability(['Monday|1', 'Monday|2'], days, periods),
            {('Monday', 1), ('Monday', 2)},
        )
        self.assertIsNone(parse_availability(['Tuesday|1'], days, periods))
        self.assertIsNone(parse_availability(['Monday|bad'], days, periods))

    def test_availability_parser_hides_periods_after_friday_count(self):
        days = ['Monday', 'Friday']
        periods = [
            {'period': 1},
            {'period': 2},
            {'period': 3},
            {'period': 4},
            {'period': 5},
            {'period': 6},
        ]
        period_counts = {'Monday': 6, 'Friday': 4}

        selected_valid = parse_availability(
            ['Monday|6', 'Friday|4'],
            days,
            periods,
            period_counts,
        )
        selected_with_invalid = parse_availability(
            ['Monday|6', 'Friday|4', 'Friday|5'],
            days,
            periods,
            period_counts,
        )

        self.assertEqual(selected_valid, {('Monday', 6), ('Friday', 4)})
        self.assertIsNone(selected_with_invalid)

    def test_timetable_generator_respects_friday_period_count(self):
        assignment = {
            'assignment_id': 7,
            'teacher_id': 15,
            'section_id': 105,
            'subject_id': 26,
            'periods_per_week': 6,
            'subject_type': 'Theory',
        }
        slots, unplaced = generate_timetable(
            [assignment],
            ['Monday', 'Friday'],
            self.periods,
            {
                (15, 'Monday', 1),
                (15, 'Monday', 2),
                (15, 'Monday', 3),
                (15, 'Friday', 1),
                (15, 'Friday', 2),
            },
            period_counts={'Monday': 3, 'Friday': 2},
        )

        self.assertEqual(len(slots), 5)
        self.assertTrue(all(slot['day'] != 'Friday' or slot['period'] <= 2 for slot in slots))
        self.assertEqual(len(unplaced), 1)

    def test_availability_changes_clear_drafts_and_reset_review_status(self):
        statements = availability_write_queries(
            1, 10, {('Monday', 1)}, 'Submitted'
        )

        self.assertIn('DELETE FROM timetable_generation_drafts', statements[-1][0])
        submission_sql = statements[-2][0]
        self.assertIn('status', submission_sql)
        self.assertIn('reviewed_at = VALUES(reviewed_at)', submission_sql)
        self.assertEqual(statements[-2][1], (10, 1, 'Submitted', None))


if __name__ == '__main__':
    unittest.main()
