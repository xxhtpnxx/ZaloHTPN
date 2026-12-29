#include "HTDBScan.h"
#include <sqlite3.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>

static const char *const kText[] = {"text", "message", "content", "body", "msg", "message_text", "messagetext", "msg_text", "text_body", "plain_text", NULL};
static const char *const kThread[] = {"thread_key", "threadkey", "thread_id", "threadid", "thread_fbid", "thread_pk", "conversation_id", "conversationid",
    "chat_id", "chatid", "peer_id", "peerid", "fuid", "tuid", "from_uid", "to_uid", "fromuid", "touid", "userid", "user_id", NULL};
static const char *const kSender[] = {"sender_id", "senderid", "fuid", "from_uid", "fromuid", "sender_fbid", "from_id", "author_id", "sender", NULL};

static int rank(const char *const *names, const char *name) {
    for (int i = 0; names[i]; i++) if (!strcasecmp(names[i], name)) return i;
    return -1;
}

/// Tên bảng có chứa đúng mã này không (không tính khi mã chỉ là một phần của số dài hơn).
static int has_id(const char *table, const char *id) {
    size_t n = strlen(id);
    if (n < 5) return 0;
    for (const char *p = table; (p = strstr(p, id)); p++) {
        int before = p > table && p[-1] >= '0' && p[-1] <= '9', after = p[n] >= '0' && p[n] <= '9';
        if (!before && !after) return 1;
    }
    return 0;
}

static int scan_table(sqlite3 *db, const char *table, const char *const *ids, int count, ht_text_cb text, ht_log_cb log, void *ctx) {
    char textCol[128] = "", senderCol[128] = "", threads[8][128], columns[600] = "";
    int nThreads = 0, bestText = 999, bestSender = 999, own = 0, matched = 0;
    char *sql = sqlite3_mprintf("PRAGMA table_info(\"%w\")", table);
    sqlite3_stmt *st = NULL;
    if (sqlite3_prepare_v2(db, sql, -1, &st, NULL) == SQLITE_OK) {
        while (sqlite3_step(st) == SQLITE_ROW) {
            const char *c = (const char *)sqlite3_column_text(st, 1);
            if (!c || strlen(c) >= 128) continue;
            if (strlen(columns) + strlen(c) + 3 < sizeof columns) { strcat(columns, c); strcat(columns, " "); }
            int r = rank(kText, c);
            if (r >= 0 && r < bestText) { bestText = r; strcpy(textCol, c); }
            r = rank(kSender, c);
            if (r >= 0 && r < bestSender) { bestSender = r; strcpy(senderCol, c); }
            if (rank(kThread, c) >= 0 && nThreads < 8) strcpy(threads[nThreads++], c);
        }
    }
    sqlite3_finalize(st);
    sqlite3_free(sql);
    for (int i = 0; i < count; i++) own |= has_id(table, ids[i]);
    if (!*textCol || (!nThreads && !own) || !count) return 0;

    // Bảng riêng của đoạn chat thì lấy hết, bảng chung thì lọc theo mã. Mã có thể lưu dạng số hoặc dạng chữ.
    sqlite3_str *q = sqlite3_str_new(db);
    sqlite3_str_appendf(q, "SELECT \"%w\",", textCol);
    if (*senderCol) sqlite3_str_appendf(q, "\"%w\"", senderCol); else sqlite3_str_appendall(q, "NULL");
    sqlite3_str_appendf(q, " FROM \"%w\" WHERE \"%w\" GLOB '*[0-9]*[0-9]*[0-9]*'", table, textCol);
    if (!own) {
        sqlite3_str_appendall(q, " AND (0");
        for (int t = 0; t < nThreads; t++) {
            sqlite3_str_appendf(q, " OR \"%w\" IN (NULL", threads[t]);
            for (int i = 0; i < count; i++) sqlite3_str_appendf(q, ",CAST(?%d AS INTEGER),?%d", i + 1, i + 1);
            sqlite3_str_appendall(q, ")");
        }
        sqlite3_str_appendall(q, ")");
    }
    sqlite3_str_appendall(q, " LIMIT 50000");
    sql = sqlite3_str_finish(q);
    int rows = 0;
    if (sql && sqlite3_prepare_v2(db, sql, -1, &st, NULL) == SQLITE_OK) {
        if (!own) for (int i = 0; i < count; i++) sqlite3_bind_text(st, i + 1, ids[i], -1, SQLITE_TRANSIENT);
        while (sqlite3_step(st) == SQLITE_ROW) {
            const char *t = (const char *)sqlite3_column_text(st, 0);
            if (t) { rows++; text(ctx, t, (const char *)sqlite3_column_text(st, 1)); }
        }
        matched = 1;
        sqlite3_finalize(st);
    }
    sqlite3_free(sql);
    if (log) {
        char line[900];
        snprintf(line, sizeof line, "%s: %d dòng có số; cột: %s", table, rows, columns);
        log(ctx, line);
    }
    return matched;
}

int ht_db_scan(const char *path, const char *const *ids, int count, ht_text_cb text, ht_log_cb log, void *ctx) {
    sqlite3 *db = NULL;
    sqlite3_stmt *st = NULL;
    int matched = -1;
    if (sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, NULL) == SQLITE_OK &&
        sqlite3_prepare_v2(db, "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' "
                               "AND sql NOT LIKE 'CREATE VIRTUAL%'", -1, &st, NULL) == SQLITE_OK) {
        int rc;
        matched = 0;
        while ((rc = sqlite3_step(st)) == SQLITE_ROW) {
            const char *name = (const char *)sqlite3_column_text(st, 0);
            if (name) matched += scan_table(db, name, ids, count, text, log, ctx);
        }
        if (rc != SQLITE_DONE && !matched) matched = -1;
    }
    sqlite3_finalize(st);
    sqlite3_close(db);
    return matched;
}
