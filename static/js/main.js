function updateLiveClock() {
    var dateElement = document.getElementById('live-date');
    var timeElement = document.getElementById('live-time');
    if (!dateElement || !timeElement) return;

    var current = new Date();
    dateElement.textContent = new Intl.DateTimeFormat(undefined, {
        weekday: 'short', month: 'short', day: 'numeric'
    }).format(current);
    timeElement.textContent = new Intl.DateTimeFormat(undefined, {
        hour: 'numeric', minute: '2-digit', second: '2-digit'
    }).format(current);
}

function getCsrfToken() {
    var meta = document.querySelector('meta[name="csrf-token"]');
    return meta ? meta.content : '';
}

var nativeFetch = window.fetch.bind(window);
window.fetch = function(input, init) {
    init = init || {};
    var method = (init.method || (input instanceof Request ? input.method : 'GET')).toUpperCase();
    var requestUrl = input instanceof Request ? input.url : input;
    var url = new URL(requestUrl, window.location.href);
    var token = getCsrfToken();
    if (url.origin === window.location.origin &&
        !['GET', 'HEAD', 'OPTIONS', 'TRACE'].includes(method) && token) {
        var headers = new Headers(input instanceof Request ? input.headers : undefined);
        new Headers(init.headers || {}).forEach(function(value, key) {
            headers.set(key, value);
        });
        headers.set('X-CSRFToken', token);
        init.headers = headers;
    }
    return nativeFetch(input, init);
};

function renderMarkdownSafely(target, source) {
    if (!target) return;
    if (!window.marked || typeof window.marked.parse !== 'function') {
        target.style.whiteSpace = 'pre-wrap';
        target.textContent = String(source == null ? '' : source);
        return;
    }

    target.style.whiteSpace = '';
    var rendered = window.marked.parse(String(source == null ? '' : source));
    var parsed = new DOMParser().parseFromString(rendered, 'text/html');
    var allowedTags = new Set([
        'a', 'blockquote', 'br', 'code', 'del', 'em', 'h1', 'h2', 'h3',
        'h4', 'h5', 'h6', 'hr', 'li', 'ol', 'p', 'pre', 'strong',
        'table', 'tbody', 'td', 'th', 'thead', 'tr', 'ul'
    ]);

    function appendSafeChildren(sourceNode, targetNode) {
        Array.prototype.forEach.call(sourceNode.childNodes, function(node) {
            if (node.nodeType === 3) {
                targetNode.appendChild(document.createTextNode(node.nodeValue));
                return;
            }
            if (node.nodeType !== 1) return;

            var tagName = node.tagName.toLowerCase();
            if (tagName === 'script' || tagName === 'style') return;
            if (tagName === 'img') {
                var altText = node.getAttribute('alt');
                if (altText) targetNode.appendChild(document.createTextNode(altText));
                return;
            }
            if (!allowedTags.has(tagName)) {
                appendSafeChildren(node, targetNode);
                return;
            }

            var safeNode = document.createElement(tagName);
            if (tagName === 'a') {
                var href = node.getAttribute('href');
                if (href) {
                    try {
                        var url = new URL(href, window.location.href);
                        if (['http:', 'https:', 'mailto:'].includes(url.protocol)) {
                            safeNode.setAttribute('href', url.href);
                            safeNode.setAttribute('rel', 'nofollow noopener noreferrer');
                        }
                    } catch (error) {
                        // Leave invalid or unsafe links without a destination.
                    }
                }
            }
            targetNode.appendChild(safeNode);
            appendSafeChildren(node, safeNode);
        });
    }

    target.textContent = '';
    appendSafeChildren(parsed.body, target);
}

document.addEventListener('DOMContentLoaded', function() {
    var token = getCsrfToken();
    if (token) {
        document.querySelectorAll('form').forEach(function(form) {
            var method = (form.getAttribute('method') || 'GET').toUpperCase();
            if (['GET', 'DIALOG'].includes(method) || form.querySelector('input[name="csrf_token"]')) return;
            var field = document.createElement('input');
            field.type = 'hidden';
            field.name = 'csrf_token';
            field.value = token;
            form.appendChild(field);
        });
    }
    updateLiveClock();
    window.setInterval(updateLiveClock, 1000);
});

// ===== MODAL =====
function showModal(id) {
    var m = document.getElementById(id);
    if (m) m.classList.add('show');
}

function hideModal(id) {
    var m = document.getElementById(id);
    if (m) m.classList.remove('show');
}

// Close modal on overlay click
document.addEventListener('click', function(e) {
    if (e.target.classList.contains('modal-overlay') && e.target.classList.contains('show')) {
        e.target.classList.remove('show');
    }
});

// ===== TABS =====
function showTab(tabId, btn) {
    var parent = btn.closest('.tab-bar') || btn.parentElement;
    parent.querySelectorAll('.tab-btn').forEach(function(b) { b.classList.remove('active'); });
    btn.classList.add('active');

    var container = parent.parentElement;
    container.querySelectorAll('.tab-content').forEach(function(c) { c.classList.remove('active'); });
    var target = document.getElementById(tabId);
    if (target) target.classList.add('active');
}

// ===== SIDEBAR TOGGLE =====
function syncSidebarToggleButton() {
    var sidebar = document.getElementById('sidebar');
    var button = document.getElementById('sidebarToggleBtn');
    if (!sidebar || !button) return;

    var isMobile = window.innerWidth <= 768;
    var isExpanded = isMobile
        ? sidebar.classList.contains('mobile-open')
        : !sidebar.classList.contains('collapsed');

    button.setAttribute('aria-expanded', String(isExpanded));
    button.setAttribute('aria-label', isMobile
        ? (isExpanded ? 'Close navigation menu' : 'Open navigation menu')
        : (isExpanded ? 'Collapse navigation sidebar' : 'Expand navigation sidebar'));
}

function setMobileSidebarOpen(isOpen) {
    var sidebar = document.getElementById('sidebar');
    var backdrop = document.getElementById('sidebarBackdrop');
    if (!sidebar) return;

    sidebar.classList.toggle('mobile-open', isOpen);
    if (backdrop) backdrop.classList.toggle('show', isOpen);
    syncSidebarToggleButton();
}

function toggleSidebar() {
    var sidebar = document.getElementById('sidebar');
    if (!sidebar) return;
    var isMobile = window.innerWidth <= 768;
    if (isMobile) {
        setMobileSidebarOpen(!sidebar.classList.contains('mobile-open'));
    } else {
        sidebar.classList.toggle('collapsed');
        document.body.classList.toggle('sidebar-collapsed');
        localStorage.setItem('sidebarCollapsed',
            sidebar.classList.contains('collapsed'));
        syncSidebarToggleButton();
    }
}

// Restore sidebar state on page load
document.addEventListener('DOMContentLoaded', function() {
    var sidebar = document.getElementById('sidebar');
    if (sidebar) {
        var touchStartX = 0;
        var touchStartY = 0;

        sidebar.addEventListener('touchstart', function(event) {
            if (window.innerWidth > 768 || !sidebar.classList.contains('mobile-open')) return;
            var touch = event.changedTouches[0];
            touchStartX = touch.clientX;
            touchStartY = touch.clientY;
        }, { passive: true });

        sidebar.addEventListener('touchend', function(event) {
            if (window.innerWidth > 768 || !sidebar.classList.contains('mobile-open')) return;
            var touch = event.changedTouches[0];
            var deltaX = touch.clientX - touchStartX;
            var deltaY = touch.clientY - touchStartY;
            var swipedLeft = deltaX < -55 && Math.abs(deltaX) > Math.abs(deltaY);
            var pulledDownAtTop = deltaY > 80 && Math.abs(deltaY) > Math.abs(deltaX) &&
                sidebar.scrollTop <= 0;

            if (swipedLeft || pulledDownAtTop) {
                sidebar.classList.remove('mobile-open');
                var backdrop = document.getElementById('sidebarBackdrop');
                if (backdrop) backdrop.classList.remove('show');
                syncSidebarToggleButton();
            }
        }, { passive: true });
    }

    if (localStorage.getItem('sidebarCollapsed') === 'true') {
        if (sidebar) {
            sidebar.classList.add('collapsed');
            document.body.classList.add('sidebar-collapsed');
        }
    }
    syncSidebarToggleButton();
});

window.addEventListener('resize', function() {
    var sidebar = document.getElementById('sidebar');
    if (sidebar && window.innerWidth > 768) {
        sidebar.classList.remove('mobile-open');
        var backdrop = document.getElementById('sidebarBackdrop');
        if (backdrop) backdrop.classList.remove('show');
    }
    syncSidebarToggleButton();
});

document.addEventListener('keydown', function(event) {
    var sidebar = document.getElementById('sidebar');
    if (event.key === 'Escape' && window.innerWidth <= 768 &&
        sidebar && sidebar.classList.contains('mobile-open')) {
        setMobileSidebarOpen(false);
        var button = document.getElementById('sidebarToggleBtn');
        if (button) button.focus();
    }
});

document.addEventListener('click', function(event) {
    if (window.innerWidth <= 768 && event.target.closest('#sidebar .slink')) {
        setMobileSidebarOpen(false);
    }
});

// ===== USER DROPDOWN =====
function toggleUserMenu() {
    var dd = document.getElementById('userDropdown');
    dd.classList.toggle('open');
}


// Close user menus on outside click
document.addEventListener('click', function(e) {
    // Close avatar dropdown
    if (!e.target.closest('.nav-user-menu')) {
        var dd = document.getElementById('userDropdown');
        if (dd) dd.classList.remove('open');
    }
});

// ===== CLOSE MODALS ON BACKDROP CLICK =====
document.addEventListener('click', function(e) {
    // Close modal overlay on backdrop click
    if (e.target.classList.contains('modal-overlay') && e.target.classList.contains('show')) {
        e.target.classList.remove('show');
    }
});

// ===== NOTIFICATIONS =====
function toggleNotifications() {
    var dd = document.getElementById('notificationMenu');
    if (dd) {
        dd.classList.toggle('show');
        if (dd.classList.contains('show')) loadNotifications();
    }
}

function normalizeNotificationLink(link) {
    if (typeof link !== 'string' || !link || link === '#' ||
        link.charAt(0) !== '/' || link.charAt(1) === '/') {
        return '';
    }

    try {
        var url = new URL(link, window.location.origin);
        if (url.origin !== window.location.origin) return '';
        return url.pathname + url.search + url.hash;
    } catch (error) {
        return '';
    }
}

function renderNotificationState(list, message, canRetry) {
    list.textContent = '';
    var state = document.createElement('div');
    state.className = 'notification-empty';
    var text = document.createElement('p');
    text.textContent = message;
    state.appendChild(text);

    if (canRetry) {
        var retry = document.createElement('button');
        retry.type = 'button';
        retry.className = 'notification-retry';
        retry.textContent = 'Retry';
        retry.addEventListener('click', loadNotifications);
        state.appendChild(retry);
    }

    list.appendChild(state);
}

function loadNotifications() {
    fetch('/notifications')
        .then(function(response) {
            if (!response.ok) throw new Error('Notification request failed');
            return response.json();
        })
        .then(function(data) {
            var list = document.getElementById('notification-list');
            var badge = document.getElementById('notif-badge');
            if (!list) return;
            if (!Array.isArray(data)) throw new Error('Invalid notification response');

            if (!data || data.length === 0) {
                renderNotificationState(list, 'No notifications', false);
                if (badge) badge.style.display = 'none';
                return;
            }

            var unread = data.filter(function(n) { return !n.is_read; });
            if (badge) {
                badge.textContent = unread.length;
                badge.style.display = unread.length > 0 ? 'flex' : 'none';
            }

            list.textContent = '';
            data.slice(0, 10).forEach(function(notification) {
                var id = Number(notification.id);
                if (!Number.isSafeInteger(id) || id < 1) return;

                var item = document.createElement('button');
                item.type = 'button';
                item.className = 'notification-item' + (!notification.is_read ? ' unread' : '');

                var iconContainer = document.createElement('span');
                iconContainer.className = 'notif-icon';
                var icon = document.createElement('i');
                var iconName = notification.type === 'warning' ? 'exclamation' :
                    notification.type === 'success' ? 'check' : 'info';
                icon.className = 'fas fa-' + iconName;
                iconContainer.appendChild(icon);

                var content = document.createElement('span');
                content.className = 'notif-content';
                var message = document.createElement('span');
                message.className = 'notif-message';
                message.textContent = String(notification.message || '');
                var timestamp = document.createElement('span');
                timestamp.className = 'notif-time';
                timestamp.textContent = timeAgo(notification.created_at);
                content.appendChild(message);
                content.appendChild(timestamp);
                item.appendChild(iconContainer);
                item.appendChild(content);
                item.addEventListener('click', function() {
                    readNotif(id, normalizeNotificationLink(notification.link));
                });
                list.appendChild(item);
            });
        })
        .catch(function() {
            var list = document.getElementById('notification-list');
            if (list) renderNotificationState(list, 'Could not load notifications.', true);
        });
}

function readNotif(id, link) {
    var notificationId = Number(id);
    if (!Number.isSafeInteger(notificationId) || notificationId < 1) return;

    fetch('/notifications/read/' + notificationId, { method: 'POST' })
        .then(function(response) {
            if (!response.ok) throw new Error('Notification update failed');
            return response.json();
        })
        .then(function(data) {
            if (!data || data.success !== true) throw new Error('Notification update failed');
            var safeLink = normalizeNotificationLink(link);
            if (safeLink) window.location.assign(safeLink);
            else loadNotifications();
        })
        .catch(function() {
            var list = document.getElementById('notification-list');
            if (list) renderNotificationState(list, 'Could not update this notification.', true);
        });
}

function markAllRead() {
    fetch('/notifications/read-all', { method: 'POST' })
        .then(function(response) {
            if (!response.ok) throw new Error('Notification update failed');
            return response.json();
        })
        .then(function(data) {
            if (!data || data.success !== true) throw new Error('Notification update failed');
            loadNotifications();
        })
        .catch(function() {
            var list = document.getElementById('notification-list');
            if (list) renderNotificationState(list, 'Could not update notifications.', true);
        });
}

window.setInterval(function() {
    if (!document.hidden && document.getElementById('notification-list')) {
        loadNotifications();
    }
}, 60000);

document.addEventListener('visibilitychange', function() {
    if (!document.hidden && document.getElementById('notification-list')) {
        loadNotifications();
    }
});

// Close notification dropdown on outside click
document.addEventListener('click', function(e) {
    var nw = document.getElementById('notificationDropdown');
    var dd = document.getElementById('notificationMenu');
    if (nw && dd && !nw.contains(e.target)) {
        dd.classList.remove('show');
    }
});

// ===== ALERTS AUTO-DISMISS =====
document.addEventListener('DOMContentLoaded', function() {
    document.querySelectorAll('.alert-dismissible').forEach(function(a) {
        setTimeout(function() {
            a.style.transition = 'opacity 0.3s, transform 0.3s';
            a.style.opacity = '0';
            a.style.transform = 'translateY(-10px)';
            setTimeout(function() { a.remove(); }, 300);
        }, 5000);
    });
});

// ===== ANIMATE NUMBERS =====
function animateNumber(el, target) {
    var start = 0;
    var duration = 800;
    var startTime = null;

    function step(timestamp) {
        if (!startTime) startTime = timestamp;
        var progress = Math.min((timestamp - startTime) / duration, 1);
        var eased = 1 - Math.pow(1 - progress, 3);
        el.textContent = Math.floor(eased * target);
        if (progress < 1) requestAnimationFrame(step);
    }
    requestAnimationFrame(step);
}

document.addEventListener('DOMContentLoaded', function() {
    document.querySelectorAll('[data-count]').forEach(function(el) {
        animateNumber(el, parseInt(el.getAttribute('data-count')) || 0);
    });
});

// ===== CASCADING DROPDOWNS (FETCH-BASED) =====
function cascadeSections(gradeId, targetSel) {
    if (!targetSel) return;
    targetSel.innerHTML = '<option value="">Loading Sections...</option>';
    if (!gradeId) {
        targetSel.innerHTML = '<option value="">Select Section</option>';
        return;
    }
    fetch('/api/sections/' + gradeId)
        .then(function(r) { return r.json(); })
        .then(function(data) {
            targetSel.innerHTML = '<option value="">Select Section</option>';
            data.forEach(function(s) {
                var opt = document.createElement('option');
                opt.value = s.id;
                opt.textContent = s.name;
                targetSel.appendChild(opt);
            });
        })
        .catch(function() {
            targetSel.innerHTML = '<option value="">Error loading</option>';
        });
}

function cascadeSubjects(gradeId, targetSel) {
    if (!targetSel) return;
    targetSel.innerHTML = '<option value="">Loading Subjects...</option>';
    if (!gradeId) {
        targetSel.innerHTML = '<option value="">Select Subject</option>';
        return;
    }
    fetch('/api/subjects/' + gradeId)
        .then(function(r) { return r.json(); })
        .then(function(data) {
            targetSel.innerHTML = '<option value="">Select Subject</option>';
            data.forEach(function(s) {
                var opt = document.createElement('option');
                opt.value = s.id;
                opt.textContent = s.subject_name;
                targetSel.appendChild(opt);
            });
        })
        .catch(function() {
            targetSel.innerHTML = '<option value="">Error loading</option>';
        });
}

function cascadeSectionsAndSubjects(gradeId) {
    var sectionSel = document.querySelector('select[name="section_id"]') || document.getElementById('section_id');
    var subjectSel = document.querySelector('select[name="subject_id"]') || document.getElementById('subject_id');
    cascadeSections(gradeId, sectionSel);
    if (subjectSel) {
        cascadeSubjects(gradeId, subjectSel);
    }
}

function cascadeByGrade(gradeId, sectionSelId, subjectSelId) {
    var sectionSel = document.getElementById(sectionSelId);
    var subjectSel = document.getElementById(subjectSelId);
    if (sectionSel) cascadeSections(gradeId, sectionSel);
    if (subjectSel) cascadeSubjects(gradeId, subjectSel);
}

// Legacy filter fallback
function filterSections(gradeId) {
    var sectionSel = document.querySelector('select[name="section_id"]') || document.getElementById('section_id');
    if (!sectionSel) return;
    var options = sectionSel.querySelectorAll('option[data-grade]');
    if (options.length > 0) {
        sectionSel.value = '';
        options.forEach(function(o) {
            o.style.display = (!gradeId || o.getAttribute('data-grade') === gradeId) ? '' : 'none';
        });
    } else {
        cascadeSections(gradeId, sectionSel);
    }
}

function filterSubjects(sectionId) {
    var subjectSel = document.querySelector('select[name="subject_id"]') || document.getElementById('subject_id');
    if (!subjectSel) return;
    var options = subjectSel.querySelectorAll('option[data-section]');
    if (options.length > 0) {
        subjectSel.value = '';
        options.forEach(function(o) {
            o.style.display = (!sectionId || o.getAttribute('data-section') === sectionId) ? '' : 'none';
        });
    }
}

function filterAndSubmit() {
    var gradeSel = document.querySelector('select[name="grade_id"]');
    if (gradeSel) filterSections(gradeSel.value);
}

// ===== ATTENDANCE =====
function updateAttCounts() {
    var p = 0, a = 0, l = 0, lv = 0;
    // Count from checked radio buttons (new system)
    document.querySelectorAll('input[name^="status_"]:checked').forEach(function(inp) {
        var v = inp.value;
        if (v === 'Present') p++;
        else if (v === 'Absent') a++;
        else if (v === 'Late') l++;
        else if (v === 'Leave') lv++;
    });
    // Also count from hidden inputs (legacy)
    document.querySelectorAll('input[name^="status_"][type="hidden"]').forEach(function(inp) {
        if (inp.value === 'Present') p++;
        else if (inp.value === 'Absent') a++;
        else if (inp.value === 'Late') l++;
        else if (inp.value === 'Leave') lv++;
    });
    var ep = document.getElementById('count-present') || document.getElementById('countPresent') || document.getElementById('presentCount');
    var ea = document.getElementById('count-absent') || document.getElementById('countAbsent') || document.getElementById('absentCount');
    var el2 = document.getElementById('count-late') || document.getElementById('countLate') || document.getElementById('lateCount');
    var elv = document.getElementById('count-leave') || document.getElementById('countLeave');
    if (ep) ep.textContent = p;
    if (ea) ea.textContent = a;
    if (el2) el2.textContent = l;
    if (elv) elv.textContent = lv;
}

function rowColor(id, status) {
    var row = document.getElementById('row-' + id);
    if (!row) return;
    row.className = 'row-' + status.toLowerCase();
}

function markAllStatus(status) {
    document.querySelectorAll('.attendance-radio').forEach(function(group) {
        var radio = group.querySelector('input[value="' + status + '"]');
        if (radio) {
            radio.checked = true;
            var row = radio.closest('tr');
            if (row) row.className = 'row-' + status.toLowerCase();
        }
    });
    updateAttCounts();
}

// ===== CONFIRM DELETE =====
function confirmDelete(msg) {
    return confirm(msg || 'Are you sure you want to delete this?');
}

// ===== COPY TEXT =====
function copyText(text) {
    if (navigator.clipboard) {
        navigator.clipboard.writeText(text);
        showToast('Copied to clipboard', 'success');
    }
}

// ===== TOAST =====
function showToast(msg, type) {
    var toastType = ['success', 'error', 'warning'].includes(type) ? type : 'info';
    var c = document.querySelector('.toast-container');
    if (!c) {
        c = document.createElement('div');
        c.className = 'toast-container';
        document.body.appendChild(c);
    }
    var t = document.createElement('div');
    t.className = 'toast ' + toastType;
    var icon = document.createElement('i');
    icon.className = 'fas fa-' + (
        toastType === 'success' ? 'check-circle' :
        toastType === 'error' ? 'exclamation-circle' :
        toastType === 'warning' ? 'exclamation-triangle' : 'info-circle'
    );
    t.appendChild(icon);
    t.appendChild(document.createTextNode(' ' + String(msg == null ? '' : msg)));
    c.appendChild(t);
    setTimeout(function() {
        t.style.opacity = '0';
        t.style.transform = 'translateX(40px)';
        setTimeout(function() { t.remove(); }, 300);
    }, 3000);
}

// ===== SUBJECT COLOR =====
function subjectColor(name) {
    if (!name) return 'linear-gradient(135deg, #6B7280, #9CA3AF)';
    var n = name.toLowerCase();
    if (n.includes('math')) return 'linear-gradient(135deg, #2563EB, #3B82F6)';
    if (n.includes('computer') || n.includes('cs') || n.includes('it')) return 'linear-gradient(135deg, #16A34A, #22C55E)';
    if (n.includes('english')) return 'linear-gradient(135deg, #7C3AED, #8B5CF6)';
    if (n.includes('physics')) return 'linear-gradient(135deg, #EA580C, #F97316)';
    if (n.includes('chemistry')) return 'linear-gradient(135deg, #0891B2, #06B6D4)';
    if (n.includes('biology') || n.includes('science')) return 'linear-gradient(135deg, #059669, #10B981)';
    if (n.includes('urdu')) return 'linear-gradient(135deg, #DB2777, #EC4899)';
    if (n.includes('history')) return 'linear-gradient(135deg, #B45309, #D97706)';
    if (n.includes('geography')) return 'linear-gradient(135deg, #0D9488, #14B8A6)';
    return 'linear-gradient(135deg, #6B7280, #9CA3AF)';
}

// ===== TIME AGO =====
function timeAgo(timestamp) {
    var diff = Math.floor((Date.now() - new Date(timestamp).getTime()) / 1000);
    if (diff < 60) return 'just now';
    if (diff < 3600) return Math.floor(diff / 60) + 'm ago';
    if (diff < 86400) return Math.floor(diff / 3600) + 'h ago';
    if (diff < 604800) return Math.floor(diff / 86400) + 'd ago';
    return new Date(timestamp).toLocaleDateString();
}

// ===== SET TODAY'S DATE =====
document.addEventListener('DOMContentLoaded', function() {
    var today = new Date().toISOString().split('T')[0];
    document.querySelectorAll('input[type="date"]:not([value])').forEach(function(inp) {
        if (!inp.value) inp.value = today;
    });
});

// ===== FILTER MODAL SECTIONS =====
function filterModalSections(gradeId) {
    var sel = document.getElementById('modal-section-id') || document.getElementById('modal_section_id');
    if (!sel) return;
    var options = sel.querySelectorAll('option[data-grade]');
    sel.value = '';
    options.forEach(function(o) {
        o.style.display = (!gradeId || o.getAttribute('data-grade') === gradeId) ? '' : 'none';
    });
}

// ===== INIT ATTENDANCE COUNTS =====
document.addEventListener('DOMContentLoaded', function() {
    updateAttCounts();
    document.querySelectorAll('.attendance-radio input').forEach(function(r) {
        r.addEventListener('change', function() {
            updateAttCounts();
            var row = r.closest('tr');
            if (row) row.className = 'row-' + r.value.toLowerCase();
        });
    });
});

// ===== AUTO-LOAD NOTIFICATIONS ON PAGE LOAD =====
document.addEventListener('DOMContentLoaded', function() {
    if (document.getElementById('notification-list')) {
        loadNotifications();
        setInterval(loadNotifications, 60000);
    }
});
