(() => {
    const statuses = ['Present', 'Absent', 'Late', 'Leave'];
    const form = document.getElementById('teacherAttendanceForm');
    if (!form) return;

    function updateRow(radio) {
        const row = radio.closest('tr');
        if (!row) return;
        row.classList.remove('status-present', 'status-absent', 'status-late', 'status-leave');
        row.classList.add(`status-${radio.value.toLowerCase()}`);
    }

    function updateCounts() {
        const counts = { Present: 0, Absent: 0, Late: 0, Leave: 0 };
        form.querySelectorAll('.fa-attendance-options input[type="radio"]:checked').forEach(radio => {
            if (Object.prototype.hasOwnProperty.call(counts, radio.value)) {
                counts[radio.value]++;
            }
        });
        statuses.forEach(status => {
            const count = document.getElementById(`count${status}`);
            if (count) count.textContent = counts[status];
        });
    }

    form.querySelectorAll('.fa-attendance-options input[type="radio"]').forEach(radio => {
        radio.addEventListener('change', () => {
            updateRow(radio);
            updateCounts();
        });
        if (radio.checked) updateRow(radio);
    });

    form.querySelectorAll('[data-fa-mark-all]').forEach(button => {
        button.addEventListener('click', () => {
            const status = button.dataset.faMarkAll;
            if (!statuses.includes(status)) return;

            form.querySelectorAll('.fa-attendance-options').forEach(group => {
                const radio = Array.from(group.querySelectorAll('input[type="radio"]'))
                    .find(option => option.value === status);
                if (radio) radio.click();
            });
        });
    });

    updateCounts();
})();
