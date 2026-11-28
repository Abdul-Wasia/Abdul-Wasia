package com.schoolsync.app;

import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.os.Build;

import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;

import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

final class LocalStore extends SQLiteOpenHelper {
    private static final String DATABASE_NAME = "schoolsync_demo.db";
    private static final int DATABASE_VERSION = 2;
    private static final int HASH_ITERATIONS = 120000;
    private static final int HASH_BITS = 256;
    private static final SecureRandom RANDOM = new SecureRandom();

    LocalStore(Context context) {
        super(context, DATABASE_NAME, null, DATABASE_VERSION);
        setWriteAheadLoggingEnabled(true);
    }

    @Override
    public void onConfigure(SQLiteDatabase db) {
        db.setForeignKeyConstraintsEnabled(true);
    }

    @Override
    public void onCreate(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE schools (" +
                "id INTEGER PRIMARY KEY AUTOINCREMENT, " +
                "name TEXT NOT NULL UNIQUE, code TEXT NOT NULL UNIQUE, " +
                "address TEXT NOT NULL DEFAULT '', active INTEGER NOT NULL DEFAULT 1)");
        db.execSQL("CREATE TABLE users (" +
                "id INTEGER PRIMARY KEY AUTOINCREMENT, " +
                "school_id INTEGER REFERENCES schools(id) ON DELETE CASCADE, " +
                "school_sync_id TEXT NOT NULL UNIQUE, full_name TEXT NOT NULL, " +
                "role TEXT NOT NULL CHECK(role IN " +
                "('IT_Admin','Principal','GR_Office','FA','Teacher','Student','Finance')), " +
                "password_algorithm TEXT NOT NULL, password_salt BLOB NOT NULL, password_hash BLOB NOT NULL, " +
                "active INTEGER NOT NULL DEFAULT 1, " +
                "CHECK((role = 'IT_Admin' AND school_id IS NULL) OR " +
                "(role <> 'IT_Admin' AND school_id IS NOT NULL)))");
        db.execSQL("CREATE INDEX users_school_role ON users(school_id, role)");
        db.execSQL("CREATE TABLE school_records (" +
                "id INTEGER PRIMARY KEY AUTOINCREMENT, " +
                "school_id INTEGER NOT NULL REFERENCES schools(id) ON DELETE CASCADE, " +
                "record_type TEXT NOT NULL, title TEXT NOT NULL, details TEXT NOT NULL DEFAULT '', " +
                "created_by INTEGER NOT NULL REFERENCES users(id), " +
                "owner_user_id INTEGER REFERENCES users(id) ON DELETE CASCADE, " +
                "status TEXT NOT NULL DEFAULT 'Open', created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, " +
                "sync_state TEXT NOT NULL DEFAULT 'local' " +
                "CHECK(sync_state IN ('local','pending','synced','conflict')))");
        db.execSQL("CREATE INDEX records_school_type ON school_records(school_id, record_type, id)");
        db.execSQL("CREATE INDEX records_owner ON school_records(owner_user_id, record_type)");
        seedDemoData(db);
    }

    @Override
    public void onUpgrade(SQLiteDatabase db, int oldVersion, int newVersion) {
        if (oldVersion < 2) {
            db.execSQL("ALTER TABLE school_records ADD COLUMN sync_state TEXT NOT NULL " +
                    "DEFAULT 'local' CHECK(sync_state IN ('local','pending','synced','conflict'))");
            oldVersion = 2;
        }
        if (oldVersion != newVersion) {
            throw new IllegalStateException(
                    "No safe SchoolSync local database migration from version "
                            + oldVersion + " to " + newVersion + ".");
        }
    }

    private void seedDemoData(SQLiteDatabase db) {
        long oak = insertSchool(db, "Oak Hill School", "OAK", "Demo campus - North District");
        long crescent = insertSchool(db, "Crescent Public School", "CRES", "Demo campus - East District");
        insertUser(db, null, "SS-ADMIN", "Platform Administrator", "IT_Admin", "Demo123!");
        seedSchoolUsers(db, oak, "OAK");
        seedSchoolUsers(db, crescent, "CRES");
    }

    private void seedSchoolUsers(SQLiteDatabase db, long schoolId, String code) {
        insertUser(db, schoolId, code + "-PRINCIPAL", code + " Principal", "Principal", "Demo123!");
        insertUser(db, schoolId, code + "-GR", code + " GR Office", "GR_Office", "Demo123!");
        insertUser(db, schoolId, code + "-FA", code + " Faculty Advisor", "FA", "Demo123!");
        insertUser(db, schoolId, code + "-TEACHER", code + " Teacher", "Teacher", "Demo123!");
        insertUser(db, schoolId, code + "-STUDENT", code + " Student", "Student", "Demo123!");
        insertUser(db, schoolId, code + "-FINANCE", code + " Finance", "Finance", "Demo123!");
        long principal = findUserId(db, code + "-PRINCIPAL");
        long teacher = findUserId(db, code + "-TEACHER");
        long student = findUserId(db, code + "-STUDENT");
        insertRecord(db, schoolId, "Announcements", "Welcome to " + code,
                "This is sample offline data stored only on this device.", principal, null, "Published");
        insertRecord(db, schoolId, "Attendance", "Sample attendance",
                "Student: " + code + "-STUDENT | Date: today | Status: Present",
                teacher, student, "Present");
        insertRecord(db, schoolId, "Results", "Sample mathematics result",
                "Student: " + code + "-STUDENT | Mathematics | 86 / 100",
                teacher, student, "Published");
        insertRecord(db, schoolId, "Fees", "Sample monthly fee",
                "Student: " + code + "-STUDENT | Amount: 5000 | Status: Paid",
                findUserId(db, code + "-FINANCE"), student, "Paid");
        insertRecord(db, schoolId, "Timetable", "Sample timetable",
                "Monday | Period 1 | Mathematics | " + code + "-TEACHER",
                principal, student, "Scheduled");
        insertRecord(db, schoolId, "Assignments", "Sample science homework",
                "Read chapter 2 and submit your answers in class.",
                teacher, student, "Open");
    }

    private long insertSchool(SQLiteDatabase db, String name, String code, String address) {
        ContentValues values = new ContentValues();
        values.put("name", name);
        values.put("code", code);
        values.put("address", address);
        return db.insertOrThrow("schools", null, values);
    }

    private void insertUser(
            SQLiteDatabase db, Long schoolId, String login, String name, String role, String password) {
        byte[] salt = new byte[16];
        RANDOM.nextBytes(salt);
        ContentValues values = new ContentValues();
        if (schoolId == null) {
            values.putNull("school_id");
        } else {
            values.put("school_id", schoolId);
        }
        values.put("school_sync_id", login);
        values.put("full_name", name);
        values.put("role", role);
        values.put("password_algorithm", passwordAlgorithm());
        values.put("password_salt", salt);
        values.put("password_hash", hashPassword(password, salt, passwordAlgorithm()));
        db.insertOrThrow("users", null, values);
    }

    private long findUserId(SQLiteDatabase db, String login) {
        try (Cursor cursor = db.rawQuery(
                "SELECT id FROM users WHERE school_sync_id = ?", new String[]{login})) {
            return cursor.moveToFirst() ? cursor.getLong(0) : -1;
        }
    }

    private void insertRecord(
            SQLiteDatabase db, long schoolId, String type, String title, String details,
            long createdBy, Long ownerId, String status) {
        ContentValues values = new ContentValues();
        values.put("school_id", schoolId);
        values.put("record_type", type);
        values.put("title", title);
        values.put("details", details);
        values.put("created_by", createdBy);
        if (ownerId == null) {
            values.putNull("owner_user_id");
        } else {
            values.put("owner_user_id", ownerId);
        }
        values.put("status", status);
        db.insertOrThrow("school_records", null, values);
    }

    boolean authenticate(String login, String password) {
        if (login == null || password == null) {
            return false;
        }
        try (Cursor cursor = getReadableDatabase().rawQuery(
                "SELECT password_algorithm, password_salt, password_hash FROM users " +
                        "WHERE school_sync_id = ? AND active = 1",
                new String[]{login.trim()})) {
            if (!cursor.moveToFirst()) {
                return false;
            }
            String algorithm = cursor.getString(0);
            byte[] salt = cursor.getBlob(1);
            byte[] expected = cursor.getBlob(2);
            byte[] actual = hashPassword(password, salt, algorithm);
            return actual != null && constantTimeEquals(expected, actual);
        }
    }

    void changePassword(User user, String currentPassword, String newPassword) {
        if (user == null || !authenticate(user.login, currentPassword)) {
            throw new IllegalArgumentException("The current password is incorrect.");
        }
        if (newPassword == null || newPassword.length() < 8) {
            throw new IllegalArgumentException("New password must be at least 8 characters.");
        }
        byte[] salt = new byte[16];
        RANDOM.nextBytes(salt);
        ContentValues values = new ContentValues();
        values.put("password_algorithm", passwordAlgorithm());
        values.put("password_salt", salt);
        values.put("password_hash", hashPassword(newPassword, salt, passwordAlgorithm()));
        if (getWritableDatabase().update("users", values, "id = ? AND active = 1",
                new String[]{Long.toString(user.id)}) != 1) {
            throw new IllegalArgumentException("The account is no longer active.");
        }
    }

    private String passwordAlgorithm() {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                ? "PBKDF2WithHmacSHA256"
                : "PBKDF2WithHmacSHA1";
    }

    private byte[] hashPassword(String password, byte[] salt, String algorithm) {
        PBEKeySpec spec = new PBEKeySpec(password.toCharArray(), salt, HASH_ITERATIONS, HASH_BITS);
        try {
            return SecretKeyFactory.getInstance(algorithm)
                    .generateSecret(spec).getEncoded();
        } catch (Exception error) {
            throw new IllegalStateException("Secure local password hashing is unavailable.", error);
        } finally {
            spec.clearPassword();
        }
    }

    private boolean constantTimeEquals(byte[] first, byte[] second) {
        if (first == null || second == null || first.length != second.length) {
            return false;
        }
        int difference = 0;
        for (int i = 0; i < first.length; i++) {
            difference |= first[i] ^ second[i];
        }
        return difference == 0;
    }

    User findUser(String login) {
        try (Cursor cursor = getReadableDatabase().rawQuery(
                "SELECT id, school_id, school_sync_id, full_name, role " +
                        "FROM users WHERE school_sync_id = ? AND active = 1",
                new String[]{login})) {
            if (!cursor.moveToFirst()) {
                return null;
            }
            Long schoolId = cursor.isNull(1) ? null : cursor.getLong(1);
            return new User(cursor.getLong(0), schoolId, cursor.getString(2),
                    cursor.getString(3), cursor.getString(4));
        }
    }

    long createSchool(String name, String code, String address) {
        if (name == null || name.trim().isEmpty() || code == null || code.trim().isEmpty()) {
            throw new IllegalArgumentException("School name and code are required.");
        }
        return insertSchool(getWritableDatabase(), name.trim(), code.trim().toUpperCase(Locale.ROOT),
                address == null ? "" : address.trim());
    }

    void updateSchool(long schoolId, String name, String code, String address) {
        if (name == null || name.trim().isEmpty() || code == null || code.trim().isEmpty()) {
            throw new IllegalArgumentException("School name and code are required.");
        }
        ContentValues values = new ContentValues();
        values.put("name", name.trim());
        values.put("code", code.trim().toUpperCase(Locale.ROOT));
        values.put("address", address == null ? "" : address.trim());
        if (getWritableDatabase().update("schools", values, "id = ?",
                new String[]{Long.toString(schoolId)}) != 1) {
            throw new IllegalArgumentException("School was not found.");
        }
    }

    Long resolveSchoolId(String schoolCode) {
        try (Cursor cursor = getReadableDatabase().rawQuery(
                "SELECT id FROM schools WHERE code = ? AND active = 1",
                new String[]{schoolCode.trim().toUpperCase(Locale.ROOT)})) {
            return cursor.moveToFirst() ? cursor.getLong(0) : null;
        }
    }

    void createAccount(Long schoolId, String login, String name, String role, String password) {
        List<String> roles = Arrays.asList(
                "IT_Admin", "Principal", "GR_Office", "FA", "Teacher", "Student", "Finance");
        if (login == null || login.trim().isEmpty() || name == null || name.trim().isEmpty()) {
            throw new IllegalArgumentException("SchoolSync ID and full name are required.");
        }
        if (!roles.contains(role) || ("IT_Admin".equals(role) != (schoolId == null))) {
            throw new IllegalArgumentException("Choose a valid role and school.");
        }
        if (password == null || password.length() < 8) {
            throw new IllegalArgumentException("Password must be at least 8 characters.");
        }
        insertUser(getWritableDatabase(), schoolId, login.trim(), name.trim(), role, password);
    }

    List<String> listSchools() {
        List<String> result = new ArrayList<>();
        try (Cursor cursor = getReadableDatabase().rawQuery(
                "SELECT id, code, name, address FROM schools WHERE active = 1 ORDER BY name", null)) {
            while (cursor.moveToNext()) {
                result.add(cursor.getLong(0) + " | " + cursor.getString(1) + " | "
                        + cursor.getString(2) + " | " + cursor.getString(3));
            }
        }
        return result;
    }

    List<String> listAccounts(Long schoolId) {
        List<String> result = new ArrayList<>();
        String selection = schoolId == null ? "" : " WHERE u.school_id = ?";
        String[] args = schoolId == null ? null : new String[]{Long.toString(schoolId)};
        String query = "SELECT u.id, u.school_sync_id, u.full_name, u.role, s.code " +
                "FROM users u LEFT JOIN schools s ON s.id = u.school_id" + selection +
                " ORDER BY u.role, u.full_name";
        try (Cursor cursor = getReadableDatabase().rawQuery(query, args)) {
            while (cursor.moveToNext()) {
                String school = cursor.isNull(4) ? "Platform" : cursor.getString(4);
                result.add(cursor.getString(1) + " | " + cursor.getString(2) +
                        " | " + cursor.getString(3) + " | " + school);
            }
        }
        return result;
    }

    List<String> listStudents(long schoolId) {
        List<String> result = new ArrayList<>();
        try (Cursor cursor = getReadableDatabase().rawQuery(
                "SELECT school_sync_id, full_name FROM users " +
                        "WHERE school_id = ? AND role = 'Student' AND active = 1 ORDER BY full_name",
                new String[]{Long.toString(schoolId)})) {
            while (cursor.moveToNext()) {
                result.add(cursor.getString(1) + "  ·  " + cursor.getString(0));
            }
        }
        return result;
    }

    long findAccountId(String login, long schoolId) {
        try (Cursor cursor = getReadableDatabase().rawQuery(
                "SELECT id FROM users WHERE school_sync_id = ? AND school_id = ? AND active = 1",
                new String[]{login.trim(), Long.toString(schoolId)})) {
            return cursor.moveToFirst() ? cursor.getLong(0) : -1;
        }
    }

    void addRecord(
            User actor, String type, String title, String details, String targetLogin, String status) {
        if (actor == null || actor.schoolId == null) {
            throw new IllegalArgumentException("Select a school before adding school records.");
        }
        if (title == null || title.trim().isEmpty()) {
            throw new IllegalArgumentException("A title is required.");
        }
        Long owner = null;
        if (targetLogin != null && !targetLogin.trim().isEmpty()) {
            long targetId = findAccountId(targetLogin, actor.schoolId);
            if (targetId < 0) {
                throw new IllegalArgumentException("The selected user ID is not in this school.");
            }
            owner = targetId;
        }
        insertRecord(getWritableDatabase(), actor.schoolId, type, title.trim(),
                details == null ? "" : details.trim(), actor.id, owner,
                status == null || status.trim().isEmpty() ? "Open" : status.trim());
    }

    List<Record> listRecords(User viewer, String type) {
        if (viewer == null || viewer.schoolId == null) {
            return new ArrayList<>();
        }
        String query = "SELECT r.id, r.title, r.details, r.status, r.created_at, u.school_sync_id " +
                "FROM school_records r JOIN users u ON u.id = r.created_by " +
                "WHERE r.school_id = ? AND r.record_type = ? " +
                "AND (? <> 'Student' OR r.owner_user_id = ? OR " +
                "(r.owner_user_id IS NULL AND r.record_type IN " +
                "('Timetable','Assignments','Announcements','Documents','Notifications'))) " +
                "ORDER BY r.id DESC";
        List<Record> result = new ArrayList<>();
        try (Cursor cursor = getReadableDatabase().rawQuery(query,
                new String[]{Long.toString(viewer.schoolId), type, viewer.role,
                        Long.toString(viewer.id)})) {
            while (cursor.moveToNext()) {
                result.add(new Record(cursor.getLong(0), cursor.getString(1), cursor.getString(2),
                        cursor.getString(3), cursor.getString(5)));
            }
        }
        return result;
    }

    void updateLeaveStatus(User actor, long recordId, String status) {
        if (actor == null || actor.schoolId == null
                || !Arrays.asList("FA", "Principal").contains(actor.role)
                || !Arrays.asList("Approved", "Rejected").contains(status)) {
            throw new SecurityException("Your role cannot review this leave request.");
        }
        ContentValues values = new ContentValues();
        values.put("status", status);
        int changed = getWritableDatabase().update("school_records", values,
                "id = ? AND school_id = ? AND record_type = 'Leave'",
                new String[]{Long.toString(recordId), Long.toString(actor.schoolId)});
        if (changed != 1) {
            throw new IllegalArgumentException("Leave request was not found in your school.");
        }
    }

    int countRecords(User viewer, String type) {
        if (viewer == null || viewer.schoolId == null) {
            return 0;
        }
        try (Cursor cursor = getReadableDatabase().rawQuery(
                "SELECT COUNT(*) FROM school_records WHERE school_id = ? AND record_type = ? " +
                        "AND (? <> 'Student' OR owner_user_id = ? OR " +
                        "(owner_user_id IS NULL AND record_type IN " +
                        "('Timetable','Assignments','Announcements','Documents','Notifications')))",
                new String[]{Long.toString(viewer.schoolId), type, viewer.role,
                        Long.toString(viewer.id)})) {
            return cursor.moveToFirst() ? cursor.getInt(0) : 0;
        }
    }

    static final class User {
        final long id;
        final Long schoolId;
        final String login;
        final String name;
        final String role;

        User(long id, Long schoolId, String login, String name, String role) {
            this.id = id;
            this.schoolId = schoolId;
            this.login = login;
            this.name = name;
            this.role = role;
        }
    }

    static final class Record {
        final long id;
        final String title;
        final String details;
        final String status;
        final String author;

        Record(long id, String title, String details, String status, String author) {
            this.id = id;
            this.title = title;
            this.details = details;
            this.status = status;
            this.author = author;
        }

        String display() {
            return title + "\n" + details + "\nStatus: " + status + "  |  By: " + author;
        }
    }
}
