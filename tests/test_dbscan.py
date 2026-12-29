"""Biên dịch Sources/HTDBScan.c rồi thử trên các kiểu cơ sở dữ liệu giả lập."""
import ctypes, os, pathlib, sqlite3, subprocess, tempfile
src = pathlib.Path(__file__).parent.parent / "Sources"
tmp = tempfile.mkdtemp()
lib = os.path.join(tmp, "s.so")
subprocess.run(["cc", "-shared", "-fPIC", "-Wall", "-Werror", "-o", lib, str(src / "HTDBScan.c"), "-lsqlite3"], check=True)
T = ctypes.CFUNCTYPE(None, ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p); L = ctypes.CFUNCTYPE(None, ctypes.c_void_p, ctypes.c_char_p)
so = ctypes.CDLL(lib)
def scan(path, *ids):
    got, logs = [], []
    t = T(lambda c, x, s: got.append((x.decode(), s and s.decode()))); l = L(lambda c, x: logs.append(x.decode()))
    arr = (ctypes.c_char_p * len(ids))(*[i.encode() for i in ids])
    return so.ht_db_scan(path.encode(), arr, len(ids), t, l, None), sorted(got), logs
def make(name, *sql):
    p = os.path.join(tmp, name); db = sqlite3.connect(p)
    for s in sql: db.execute(s)
    db.commit(); db.close(); return p

# Mã dạng số, bảng chung (kiểu Messenger).
p = make("a.db", "CREATE TABLE messages(thread_key INTEGER, text TEXT, sender_id INTEGER)", "CREATE TABLE other(id INTEGER, text TEXT)",
         "INSERT INTO messages VALUES(100001,'so 0912345678',100001),(100001,'chao',5),(999999,'0999999999',999999)", "INSERT INTO other VALUES(100001,'0888888888')")
n, got, logs = scan(p, "100001")
assert n == 1 and got == [("so 0912345678", "100001")], got
assert "0912" not in "".join(logs)
# Mã dạng chữ, người gửi và người nhận ở hai cột.
p = make("b.db", 'CREATE TABLE "Chat"(fuid TEXT, tuid TEXT, message TEXT)', "INSERT INTO Chat VALUES('123456789','55','0912000111'),('55','123456789','0912000222'),('7','8','0912000333')")
assert scan(p, "123456789")[1] == [("0912000111", "123456789"), ("0912000222", "55")]
# Mỗi đoạn chat một bảng; mã dài hơn chứa mã này thì không được tính.
p = make("c.db", "CREATE TABLE chat_123456789(content TEXT)", "CREATE TABLE chat_1234567890(content TEXT)",
         "INSERT INTO chat_123456789 VALUES('0912000444')", "INSERT INTO chat_1234567890 VALUES('0912000555')")
assert scan(p, "123456789")[1] == [("0912000444", None)]
# File mã hóa: báo -1, không lỗi.
p = os.path.join(tmp, "d.db"); open(p, "wb").write(os.urandom(8192)); assert scan(p, "123456789")[0] == -1
# Tên bảng có dấu nháy không làm hỏng câu lệnh.
p = make("e.db", 'CREATE TABLE "a""b"(thread_id TEXT, "text" TEXT)', 'INSERT INTO "a""b" VALUES(\'123456789\',\'0912000666\')')
assert scan(p, "123456789")[1] == [("0912000666", None)]
print("OK")
