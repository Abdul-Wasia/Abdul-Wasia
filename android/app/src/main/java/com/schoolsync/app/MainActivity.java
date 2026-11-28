package com.schoolsync.app;

import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Bundle;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceError;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import androidx.activity.ComponentActivity;
import androidx.activity.OnBackPressedCallback;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

public class MainActivity extends ComponentActivity {
    private static final String PREFS = "schoolsync_offline_demo";
    private static final String SESSION_LOGIN = "signed_in_school_sync_id";
    private static final String SERVER_URL = "school_server_url";
    private static final String DEFAULT_SERVER_URL = "http://10.102.131.164:5000";
    private static final String[] MODULES = {
            "Schools", "Accounts", "Students", "Attendance", "Results", "Fees",
            "Timetable", "Assignments", "Leave", "Announcements", "Documents", "Notifications"
    };
    private static final String[] DEMO_LOGINS = {
            "SS-ADMIN", "OAK-PRINCIPAL", "OAK-GR", "OAK-FA", "OAK-TEACHER", "OAK-STUDENT",
            "OAK-FINANCE", "CRES-PRINCIPAL", "CRES-GR", "CRES-FA", "CRES-TEACHER",
            "CRES-STUDENT", "CRES-FINANCE"
    };

    private LocalStore store;
    private LocalStore.User currentUser;
    private LinearLayout content;
    private ScrollView scrollView;
    private WebView activeWebView;
    private boolean dashboardVisible;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
            @Override
            public void handleOnBackPressed() {
                if (activeWebView != null) {
                    if (activeWebView.canGoBack()) {
                        activeWebView.goBack();
                    } else {
                        showConnectPage();
                    }
                    return;
                }
                finish();
            }
        });
        showConnectPage();
    }

    private void showConnectPage() {
        clearWebView();
        dashboardVisible = false;
        makePage();
        addText("SchoolSync", 30, true, "#12365B");
        addText("Connect to your school", 18, true, "#27866F");
        addText("Paste your computer's Wi-Fi address to open the full web app.",
                15, false, "#43536A");
        EditText address = addInput("http://192.168.1.25:5000", InputType.TYPE_CLASS_TEXT
                | InputType.TYPE_TEXT_VARIATION_URI);
        address.setText(getPreferences().getString(SERVER_URL, DEFAULT_SERVER_URL));
        addButton("Connect", "#176B87", view -> {
            String serverUrl = address.getText().toString().trim();
            String error = validateServerAddress(serverUrl);
            if (error != null) {
                address.setError(error);
                return;
            }
            getPreferences().edit().putString(SERVER_URL, serverUrl).apply();
            showWebApp(serverUrl);
        });
        addText("Use the computer's private Wi-Fi IP, not 127.0.0.1.",
                13, false, "#617086");
    }

    private SharedPreferences getPreferences() {
        return getSharedPreferences(PREFS, MODE_PRIVATE);
    }

    private void showLogin() {
        clearWebView();
        dashboardVisible = false;
        makePage();
        addText("SchoolSync", 30, true, "#12365B");
        addText("Offline Demo", 16, true, "#27866F");
        addText("Sign in with a SchoolSync ID. Demo data stays on this device.", 15, false, "#43536A");
        EditText login = addInput("SchoolSync ID", InputType.TYPE_CLASS_TEXT);
        EditText password = addInput("Password", InputType.TYPE_CLASS_TEXT
                | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        addButton("Log in", "#176B87", view -> {
            String id = login.getText().toString().trim();
            String secret = password.getText().toString();
            if (!store.authenticate(id, secret)) {
                showMessage("Sign in failed", "Check the SchoolSync ID and password.");
                return;
            }
            currentUser = store.findUser(id);
            getPreferences().edit().putString(SESSION_LOGIN, id).apply();
            showDashboard();
        });
        addButton("Demo Accounts", "#27866F", view -> showDemoAccounts());
        addText("Initial demo password: Demo123! (unless changed on this device)", 13, false, "#617086");
    }

    private void showDemoAccounts() {
        StringBuilder text = new StringBuilder();
        for (String id : DEMO_LOGINS) {
            LocalStore.User user = store.findUser(id);
            if (user != null) {
                text.append(id).append("  ·  ").append(user.role)
                        .append("  ·  ").append(user.name).append('\n');
            }
        }
        new AlertDialog.Builder(this)
                .setTitle("Demo Accounts")
                .setMessage(text.toString())
                .setPositiveButton("Close", null)
                .show();
    }

    private void showDashboard() {
        if (currentUser == null) {
            showLogin();
            return;
        }
        clearWebView();
        dashboardVisible = true;
        makePage();
        addText("SchoolSync", 26, true, "#12365B");
        addText(currentUser.name + "  ·  " + displayRole(currentUser.role),
                16, true, "#27866F");
        addText(currentUser.schoolId == null
                        ? "Platform administration"
                        : schoolName(currentUser.schoolId),
                14, false, "#617086");
        addButton("Log out", "#53657A", view -> {
            getPreferences().edit().remove(SESSION_LOGIN).apply();
            currentUser = null;
            showLogin();
        });
        addButton("Change password", "#53657A", view -> promptPasswordChange());

        for (String module : modulesForRole(currentUser.role)) {
            if ("Schools".equals(module)) {
                addModuleButton(module, "Create and manage local schools", this::showSchools);
            } else if ("Accounts".equals(module)) {
                addModuleButton(module, "View accounts and create permitted users", this::showAccounts);
            } else if ("Students".equals(module)) {
                addModuleButton(module, "View student accounts and profiles", this::showStudents);
            } else {
                int count = store.countRecords(currentUser, module);
                addModuleButton(module, count + " saved record" + (count == 1 ? "" : "s"),
                        () -> showRecords(module));
            }
        }
        addText("Offline demo • stored on this device • no server connection",
                12, false, "#748197");
    }

    private void promptServerAddress() {
        String savedUrl = getPreferences().getString(SERVER_URL, DEFAULT_SERVER_URL);
        EditText address = addDialogInput("http://192.168.1.25:5000", savedUrl);
        address.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle("Connect to your school server")
                .setMessage("Use your computer's Wi-Fi IPv4 address. 127.0.0.1 points to the phone.")
                .setView(dialogFields(address))
                .setNegativeButton("Cancel", null)
                .setPositiveButton("Connect", null)
                .create();
        dialog.setOnShowListener(ignored -> dialog.getButton(AlertDialog.BUTTON_POSITIVE)
                .setOnClickListener(view -> {
                    String serverUrl = address.getText().toString().trim();
                    String error = validateServerAddress(serverUrl);
                    if (error != null) {
                        address.setError(error);
                        return;
                    }
                    getPreferences().edit().putString(SERVER_URL, serverUrl).apply();
                    dialog.dismiss();
                    showWebApp(serverUrl);
                }));
        dialog.show();
    }

    private String validateServerAddress(String value) {
        Uri uri = Uri.parse(value);
        String scheme = uri.getScheme();
        if (value.isEmpty() || uri.getHost() == null || uri.getUserInfo() != null
                || uri.getQuery() != null || uri.getFragment() != null
                || !("http".equalsIgnoreCase(scheme) || "https".equalsIgnoreCase(scheme))) {
            return "Enter a full server URL, such as http://192.168.1.25:5000.";
        }
        if ("http".equalsIgnoreCase(scheme) && !isPrivateIpv4(uri.getHost())) {
            return "Use your computer's private Wi-Fi IPv4 address, not 127.0.0.1.";
        }
        return null;
    }

    private boolean isPrivateIpv4(String host) {
        String[] parts = host.split("\\.", -1);
        if (parts.length != 4) return false;
        int[] octets = new int[4];
        try {
            for (int i = 0; i < parts.length; i++) {
                octets[i] = Integer.parseInt(parts[i]);
                if (octets[i] < 0 || octets[i] > 255) return false;
            }
        } catch (NumberFormatException error) {
            return false;
        }
        return octets[0] == 10
                || (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31)
                || (octets[0] == 192 && octets[1] == 168);
    }

    private void showWebApp(String serverUrl) {
        clearWebView();
        dashboardVisible = false;

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(android.graphics.Color.WHITE);

        LinearLayout toolbar = new LinearLayout(this);
        toolbar.setGravity(Gravity.CENTER_VERTICAL);
        toolbar.setPadding(dp(8), dp(4), dp(8), dp(4));
        toolbar.setBackgroundColor(android.graphics.Color.parseColor("#12365B"));

        Button back = new Button(this);
        back.setText("Server address");
        back.setAllCaps(false);
        back.setTextColor(android.graphics.Color.WHITE);
        back.setOnClickListener(view -> {
            clearWebView();
            showConnectPage();
        });
        toolbar.addView(back, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));

        TextView title = new TextView(this);
        title.setText("SchoolSync");
        title.setTextColor(android.graphics.Color.WHITE);
        title.setTextSize(17);
        title.setTypeface(null, android.graphics.Typeface.BOLD);
        title.setGravity(Gravity.CENTER);
        toolbar.addView(title, new LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1));

        Button changeServer = new Button(this);
        changeServer.setText("Server");
        changeServer.setAllCaps(false);
        changeServer.setTextColor(android.graphics.Color.WHITE);
        changeServer.setOnClickListener(view -> promptServerAddress());
        toolbar.addView(changeServer, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        root.addView(toolbar);

        activeWebView = new WebView(this);
        activeWebView.getSettings().setJavaScriptEnabled(true);
        activeWebView.setWebViewClient(new WebViewClient() {
            @Override
            public void onReceivedError(
                    WebView view, WebResourceRequest request, WebResourceError error) {
                if (request.isForMainFrame()) {
                    Toast.makeText(MainActivity.this,
                            "Cannot reach the server. Check Wi-Fi and port 5000.",
                            Toast.LENGTH_LONG).show();
                }
            }
        });
        root.addView(activeWebView, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        setContentView(root);
        activeWebView.loadUrl(serverUrl);
    }

    private void clearWebView() {
        if (activeWebView == null) return;
        activeWebView.stopLoading();
        activeWebView.destroy();
        activeWebView = null;
    }

    private List<String> modulesForRole(String role) {
        switch (role) {
            case "IT_Admin":
                return Arrays.asList("Schools", "Accounts", "Students");
            case "Principal":
                return Arrays.asList(MODULES);
            case "GR_Office":
                return Arrays.asList("Accounts", "Students", "Announcements", "Documents", "Notifications");
            case "FA":
                return Arrays.asList("Students", "Attendance", "Results", "Timetable",
                        "Leave", "Announcements", "Notifications");
            case "Teacher":
                return Arrays.asList("Students", "Attendance", "Results", "Timetable",
                        "Assignments", "Leave", "Announcements", "Notifications");
            case "Student":
                return Arrays.asList("Attendance", "Results", "Fees", "Timetable",
                        "Assignments", "Leave", "Announcements", "Documents", "Notifications");
            case "Finance":
                return Arrays.asList("Students", "Fees", "Notifications");
            default:
                return Collections.emptyList();
        }
    }

    private String displayRole(String role) {
        switch (role) {
            case "IT_Admin": return "IT Admin";
            case "GR_Office": return "GR Office";
            case "FA": return "Faculty Advisor";
            default: return role;
        }
    }

    private String schoolName(long schoolId) {
        for (String school : store.listSchools()) {
            String[] parts = school.split(" \\| ", 4);
            if (parts.length >= 3 && parts[0].equals(Long.toString(schoolId))) {
                return parts[2];
            }
        }
        return "School";
    }

    private void showSchools() {
        dashboardVisible = false;
        makePage();
        addText("Schools on this device", 22, true, "#12365B");
        addButton("Create school", "#176B87", view -> promptSchool(null));
        for (String school : store.listSchools()) {
            String[] parts = school.split(" \\| ", 4);
            addButton(parts.length >= 3 ? parts[1] + " · " + parts[2] : school,
                    "#E7EEF4", view -> promptSchool(parts));
            addText(parts.length > 3 ? parts[3] : "", 13, false, "#617086");
        }
        addButton("Back to dashboard", "#53657A", view -> showDashboard());
    }

    private void promptSchool(String[] existing) {
        boolean editing = existing != null && existing.length >= 3;
        EditText name = addDialogInput("School name", editing ? existing[2] : "");
        EditText code = addDialogInput("Short school code (e.g. NORTH)", editing ? existing[1] : "");
        EditText address = addDialogInput("Address / notes", editing && existing.length > 3 ? existing[3] : "");
        new AlertDialog.Builder(this)
                .setTitle(editing ? "Edit school" : "Create school")
                .setView(dialogFields(name, code, address))
                .setNegativeButton("Cancel", null)
                .setPositiveButton(editing ? "Save" : "Create", (dialog, which) -> {
                    try {
                        if (editing) {
                            store.updateSchool(Long.parseLong(existing[0]),
                                    name.getText().toString(), code.getText().toString(),
                                    address.getText().toString());
                        } else {
                            store.createSchool(name.getText().toString(),
                                    code.getText().toString(), address.getText().toString());
                        }
                        showSchools();
                    } catch (Exception error) {
                        showError(error);
                    }
                })
                .show();
    }

    private void showAccounts() {
        dashboardVisible = false;
        makePage();
        addText("School accounts", 22, true, "#12365B");
        Long schoolId = currentUser.schoolId;
        if ("IT_Admin".equals(currentUser.role)) {
            addText("Platform accounts are visible to the platform administrator.", 14, false, "#617086");
            schoolId = null;
        }
        for (String account : store.listAccounts(schoolId)) {
            addText(account, 14, false, "#26384F");
        }
        addButton("Create account", "#176B87", view -> promptAccount());
        addButton("Back to dashboard", "#53657A", view -> showDashboard());
    }

    private void showStudents() {
        dashboardVisible = false;
        makePage();
        addText("Students", 22, true, "#12365B");
        if ("IT_Admin".equals(currentUser.role)) {
            EditText schoolCode = addInput("School code (e.g. OAK)", InputType.TYPE_CLASS_TEXT);
            addButton("Show students", "#176B87", view -> {
                Long schoolId = store.resolveSchoolId(schoolCode.getText().toString());
                if (schoolId == null) {
                    showMessage("School not found", "Enter an existing school code.");
                } else {
                    showStudentsForSchool(schoolId);
                }
            });
        } else {
            showStudentsForSchool(currentUser.schoolId);
        }
        addButton("Back to dashboard", "#53657A", view -> showDashboard());
    }

    private void showStudentsForSchool(long schoolId) {
        dashboardVisible = false;
        makePage();
        addText("Students · " + schoolName(schoolId), 22, true, "#12365B");
        for (String student : store.listStudents(schoolId)) {
            addText(student, 14, false, "#26384F");
        }
        if (canCreateStudents(currentUser.role)) {
            addButton("Create student account", "#176B87", view -> promptAccount());
        }
        addButton("Back to students", "#53657A", view -> showStudents());
    }

    private boolean canCreateStudents(String role) {
        return "IT_Admin".equals(role) || "Principal".equals(role) || "GR_Office".equals(role);
    }

    private void promptAccount() {
        EditText login = addDialogInput("Unique SchoolSync ID", "");
        EditText name = addDialogInput("Full name", "");
        EditText role = addDialogInput("Role: Principal, GR_Office, FA, Teacher, Student, Finance",
                "Student");
        EditText schoolCode = "IT_Admin".equals(currentUser.role)
                ? addDialogInput("School code (required, except IT_Admin)", "") : null;
        EditText password = addDialogInput("Password (at least 8 characters)", "");
        LinearLayout fields = new LinearLayout(this);
        fields.setOrientation(LinearLayout.VERTICAL);
        fields.addView(login);
        fields.addView(name);
        fields.addView(role);
        if (schoolCode != null) fields.addView(schoolCode);
        fields.addView(password);
        new AlertDialog.Builder(this)
                .setTitle("Create account")
                .setMessage("GR Office can create students; Principal can create school roles. IT Admin can create schools and accounts.")
                .setView(fields)
                .setNegativeButton("Cancel", null)
                .setPositiveButton("Create", (dialog, which) -> {
                    try {
                        String roleValue = normalizeRole(role.getText().toString());
                        Long accountSchoolId = currentUser.schoolId;
                        if ("IT_Admin".equals(currentUser.role)) {
                            String enteredCode = schoolCode.getText().toString().trim();
                            accountSchoolId = "IT_Admin".equals(roleValue)
                                    ? null : store.resolveSchoolId(enteredCode);
                            if (!"IT_Admin".equals(roleValue) && accountSchoolId == null) {
                                throw new IllegalArgumentException("Enter an existing school code.");
                            }
                        }
                        authorizeAccountCreation(roleValue);
                        store.createAccount(accountSchoolId, login.getText().toString(),
                                name.getText().toString(), roleValue, password.getText().toString());
                        showAccounts();
                    } catch (Exception error) {
                        showError(error);
                    }
                })
                .show();
    }

    private String normalizeRole(String role) {
        String value = role == null ? "" : role.trim().toLowerCase(Locale.ROOT);
        switch (value) {
            case "it_admin": return "IT_Admin";
            case "principal": return "Principal";
            case "gr office":
            case "gr_office": return "GR_Office";
            case "fa":
            case "faculty advisor": return "FA";
            case "teacher": return "Teacher";
            case "student": return "Student";
            case "finance": return "Finance";
            default: throw new IllegalArgumentException("Choose one of the listed SchoolSync roles.");
        }
    }

    private void authorizeAccountCreation(String newRole) {
        if ("IT_Admin".equals(currentUser.role)) return;
        if ("Principal".equals(currentUser.role) && !"IT_Admin".equals(newRole)) return;
        if ("GR_Office".equals(currentUser.role) && "Student".equals(newRole)) return;
        throw new SecurityException("Your role is not permitted to create this account.");
    }

    private void showRecords(String module) {
        dashboardVisible = false;
        makePage();
        addText(module, 22, true, "#12365B");
        if (canCreate(currentUser.role, module)) {
            addButton("Add " + module.substring(0, module.length() - 1) + " record",
                    "#176B87", view -> promptRecord(module));
        } else if ("Leave".equals(module) && "Student".equals(currentUser.role)) {
            addButton("Submit leave request", "#176B87", view -> promptRecord(module));
        }
        List<LocalStore.Record> entries = store.listRecords(currentUser, module);
        if (entries.isEmpty()) {
            addText("No records yet.", 15, false, "#617086");
        } else {
            for (LocalStore.Record entry : entries) {
                addText(entry.display(), 14, false, "#26384F");
                if ("Leave".equals(module)
                        && Arrays.asList("Principal", "FA").contains(currentUser.role)
                        && "Pending".equals(entry.status)) {
                    addButton("Review request", "#27866F",
                            view -> promptLeaveReview(entry));
                }
            }
        }
        addButton("Back to dashboard", "#53657A", view -> showDashboard());
    }

    private boolean canCreate(String role, String module) {
        switch (role) {
            case "IT_Admin":
            case "Principal":
                return true;
            case "FA":
                return Arrays.asList("Attendance", "Results", "Timetable", "Leave",
                        "Announcements", "Notifications").contains(module);
            case "Teacher":
                return Arrays.asList("Attendance", "Results", "Assignments", "Leave",
                        "Announcements", "Notifications").contains(module);
            case "Finance":
                return "Fees".equals(module);
            case "Student":
                return "Leave".equals(module);
            default:
                return false;
        }
    }

    private void promptRecord(String module) {
        EditText title = addDialogInput("Title", "");
        EditText details = addDialogInput("Details (date, class, subject, amount, status, etc.)", "");
        EditText target = addDialogInput("Optional student SchoolSync ID (for private records)", "");
        EditText status = addDialogInput("Status", defaultStatus(module));
        EditText schoolCode = "IT_Admin".equals(currentUser.role)
                ? addDialogInput("School code", "") : null;
        LinearLayout fields = dialogFields(title, details, target, status);
        if (schoolCode != null) fields.addView(schoolCode);
        new AlertDialog.Builder(this)
                .setTitle("Add " + module + " record")
                .setView(fields)
                .setNegativeButton("Cancel", null)
                .setPositiveButton("Save", (dialog, which) -> {
                    try {
                        if (!canCreate(currentUser.role, module)
                                && !("Student".equals(currentUser.role) && "Leave".equals(module))) {
                            throw new SecurityException("Your role cannot add this record.");
                        }
                        LocalStore.User actor = currentUser;
                        if ("IT_Admin".equals(currentUser.role)) {
                            Long selectedSchool = store.resolveSchoolId(schoolCode.getText().toString());
                            if (selectedSchool == null) {
                                throw new IllegalArgumentException("Enter an existing school code.");
                            }
                            actor = new LocalStore.User(currentUser.id, selectedSchool,
                                    currentUser.login, currentUser.name, currentUser.role);
                        }
                        String targetLogin = target.getText().toString().trim();
                        if ("Student".equals(currentUser.role)) {
                            targetLogin = currentUser.login;
                        }
                        boolean leaveRequest = "Leave".equals(module)
                                && !Arrays.asList("FA", "Principal").contains(currentUser.role);
                        String recordStatus = leaveRequest
                                ? "Pending" : status.getText().toString();
                        store.addRecord(actor, module, title.getText().toString(),
                                details.getText().toString(), targetLogin, recordStatus);
                        showRecords(module);
                    } catch (Exception error) {
                        showError(error);
                    }
                })
                .show();
    }

    private String defaultStatus(String module) {
        if ("Announcements".equals(module)) return "Published";
        if ("Attendance".equals(module)) return "Present";
        if ("Fees".equals(module)) return "Unpaid";
        if ("Leave".equals(module)) return "Pending";
        return "Open";
    }

    private void promptLeaveReview(LocalStore.Record record) {
        new AlertDialog.Builder(this)
                .setTitle(record.title)
                .setMessage(record.details)
                .setPositiveButton("Approve", (dialog, which) -> setLeaveStatus(record, "Approved"))
                .setNegativeButton("Reject", (dialog, which) -> setLeaveStatus(record, "Rejected"))
                .setNeutralButton("Cancel", null)
                .show();
    }

    private void setLeaveStatus(LocalStore.Record record, String status) {
        try {
            store.updateLeaveStatus(currentUser, record.id, status);
            showRecords("Leave");
        } catch (Exception error) {
            showError(error);
        }
    }

    private void promptPasswordChange() {
        EditText current = addDialogInput("Current password", "");
        current.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        EditText next = addDialogInput("New password (at least 8 characters)", "");
        next.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        EditText confirm = addDialogInput("Confirm new password", "");
        confirm.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        new AlertDialog.Builder(this)
                .setTitle("Change password")
                .setView(dialogFields(current, next, confirm))
                .setNegativeButton("Cancel", null)
                .setPositiveButton("Save", (dialog, which) -> {
                    try {
                        if (!next.getText().toString().equals(confirm.getText().toString())) {
                            throw new IllegalArgumentException("The new passwords do not match.");
                        }
                        store.changePassword(currentUser, current.getText().toString(),
                                next.getText().toString());
                        showMessage("Password updated", "Your new password is saved on this device.");
                    } catch (Exception error) {
                        showError(error);
                    }
                })
                .show();
    }

    private void makePage() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xFFF4F7FA);
        root.setPadding(dp(20), dp(18), dp(20), dp(12));
        scrollView = new ScrollView(this);
        content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        scrollView.addView(content);
        root.addView(scrollView, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        setContentView(root);
    }

    private void addText(String value, int size, boolean bold, String color) {
        TextView text = new TextView(this);
        text.setText(value);
        text.setTextSize(size);
        text.setTextColor(android.graphics.Color.parseColor(color));
        if (bold) text.setTypeface(null, android.graphics.Typeface.BOLD);
        text.setPadding(0, dp(7), 0, dp(7));
        content.addView(text);
    }

    private EditText addInput(String hint, int inputType) {
        EditText input = addDialogInput(hint, "");
        input.setInputType(inputType);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.topMargin = dp(8);
        content.addView(input, params);
        return input;
    }

    private EditText addDialogInput(String hint, String initial) {
        EditText input = new EditText(this);
        input.setSingleLine(true);
        input.setHint(hint);
        input.setText(initial);
        input.setPadding(dp(12), dp(8), dp(12), dp(8));
        return input;
    }

    private LinearLayout dialogFields(EditText... inputs) {
        LinearLayout fields = new LinearLayout(this);
        fields.setOrientation(LinearLayout.VERTICAL);
        fields.setPadding(dp(20), dp(8), dp(20), 0);
        for (EditText input : inputs) fields.addView(input);
        return fields;
    }

    private void addButton(String label, String background, View.OnClickListener action) {
        Button button = new Button(this);
        button.setText(label);
        button.setAllCaps(false);
        button.setTextColor(android.graphics.Color.parseColor(
                "#E7EEF4".equals(background) ? "#12365B" : "#FFFFFF"));
        button.setBackgroundTintList(android.content.res.ColorStateList.valueOf(
                android.graphics.Color.parseColor(background)));
        button.setOnClickListener(action);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.topMargin = dp(6);
        params.bottomMargin = dp(4);
        content.addView(button, params);
    }

    private void addModuleButton(String title, String subtitle, Runnable action) {
        Button button = new Button(this);
        button.setAllCaps(false);
        button.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
        button.setText(getString(R.string.dashboard_module_summary, title, subtitle));
        button.setTextColor(android.graphics.Color.parseColor("#12365B"));
        button.setBackgroundTintList(android.content.res.ColorStateList.valueOf(0xFFFFFFFF));
        button.setOnClickListener(view -> action.run());
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.topMargin = dp(5);
        params.bottomMargin = dp(5);
        content.addView(button, params);
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private void showError(Exception error) {
        Toast.makeText(this,
                error.getMessage() == null ? "The operation could not be completed." : error.getMessage(),
                Toast.LENGTH_LONG).show();
    }

    private void showMessage(String title, String message) {
        new AlertDialog.Builder(this).setTitle(title).setMessage(message)
                .setPositiveButton("OK", null).show();
    }

    @Override
    protected void onDestroy() {
        clearWebView();
        if (store != null) store.close();
        super.onDestroy();
    }
}
