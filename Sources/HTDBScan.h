// Tìm tin nhắn của một đoạn chat trong file SQLite của app. Viết bằng C để kiểm tra được trên máy tính.
#pragma once
typedef void (*ht_text_cb)(void *ctx, const char *text, const char *sender);
typedef void (*ht_log_cb)(void *ctx, const char *line);
/// Trả về số bảng khớp với đoạn chat, hoặc -1 nếu không phải SQLite thường (bị mã hóa, hỏng).
/// log nhận tên bảng và tên cột, không có dữ liệu.
int ht_db_scan(const char *path, const char *const *ids, int count, ht_text_cb text, ht_log_cb log, void *ctx);
