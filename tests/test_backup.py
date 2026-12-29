"""Chạy đúng SQL gộp trong Sources/HTBackup.m trên hai cơ sở dữ liệu giả lập hai máy."""
import os, pathlib, re, sqlite3, tempfile
root = pathlib.Path(__file__).parent.parent / "Sources"
def sql(file, name):
    body = re.search(name + r" =\n(.*?\");\n", (root / file).read_text(), re.S).group(1)
    body = re.sub(r"^\s*//.*$", "", body, flags=re.M)
    return "".join(re.findall(r'"(.*)"', body))
schema = "".join(sql("HTStore.m", f"kSchemaV{i}") for i in range(1, 5))
extras, merge_extras = sql("HTStore.m", "kExtras"), sql("HTBackup.m", "kMergeExtras")
assert schema.count("user_version = 4") == 1 and "user_version" not in extras
seal, merge = sql("HTBackup.m", "kSeal"), sql("HTBackup.m", "kMerge")
tmp = tempfile.mkdtemp()
def add(db, name, label, created, updated, key="", avatar="", note=""):
    return db.execute("INSERT INTO customers(name,phone,address,note,label,created,updated,thread_key,thread_title,thread_link,avatar)"
                      " VALUES(?,'','',?,?,?,?,?,?,?,?)", (name, note, label, created, updated, key, key and name, key and "1:" + key, avatar)).lastrowid

# Máy cũ, rồi sao lưu bằng VACUUM INTO như trong tweak.
old = sqlite3.connect(os.path.join(tmp, "old.db"), isolation_level=None); old.executescript(schema)
vip = old.execute("INSERT INTO labels(name,rgb) VALUES('Khách sỉ',7)").lastrowid
lan = add(old, "Lan", vip, 100.123456, 200.5, "k1", "A.jpg", "ghi chú")
add(old, "Hoa", 2, 101.5, 201.5, "k2", "MISSING.jpg")
add(old, "Cũ hơn", 1, 102.5, 150.0, "k3")
add(old, "Mới hơn", 3, 103.5, 900.0, "k4")
old.executemany("INSERT INTO photos VALUES(?,?,?)", [("P1.jpg", lan, 0), ("P2.jpg", lan, 1), ("LOST.jpg", lan, 2)])
path = os.path.join(tmp, "b.zalohtpn")
old.execute("VACUUM INTO ?", (path,))
b = sqlite3.connect(path, isolation_level=None); b.executescript("BEGIN;" + seal + "COMMIT;")
assert b.execute("PRAGMA application_id").fetchone()[0] == 1515475022
assert b.execute("PRAGMA user_version").fetchone()[0] == 4
b.executemany("INSERT INTO files VALUES(?,?)", [(n, b"x") for n in ("A.jpg", "P1.jpg", "P2.jpg")]); b.close()

def restore(db):
    db.execute("ATTACH ? AS b", (path,)); db.execute("BEGIN IMMEDIATE")
    for st in filter(str.strip, merge.split(";")): db.execute(st)
    r = db.execute("SELECT coalesce(sum(isnew=1),0),coalesce(sum(isnew=0),0) FROM inc").fetchone()
    db.execute("COMMIT"); db.execute("DROP TABLE temp.lmap"); db.execute("DROP TABLE temp.inc"); db.execute("DETACH b")
    return r

# Máy mới tinh: về đủ như cũ.
new = sqlite3.connect(":memory:", isolation_level=None); new.executescript(schema)
assert restore(new) == (4, 0)
q = "SELECT c.name,l.name,c.thread_key,c.thread_link,c.avatar,c.note,c.created,c.updated FROM customers c JOIN labels l ON l.id=c.label WHERE c.name=?"
assert new.execute(q, ("Lan",)).fetchone() == ("Lan", "Khách sỉ", "k1", "1:k1", "A.jpg", "ghi chú", 100.123456, 200.5)
assert new.execute(q, ("Hoa",)).fetchone()[4] == ""  # ảnh không có trong file thì bỏ
assert [r[0] for r in new.execute("SELECT file FROM photos ORDER BY position")] == ["P1.jpg", "P2.jpg"]
assert restore(new) == (0, 0)  # khôi phục lần hai không nhân đôi
assert new.execute("SELECT count(*) FROM customers").fetchone()[0] == 4 and new.execute("SELECT count(*) FROM labels").fetchone()[0] == 6

# Máy đang có dữ liệu: chỉ thêm và lấy bản mới hơn.
cur = sqlite3.connect(":memory:", isolation_level=None); cur.executescript(schema)
cur.execute("INSERT INTO labels(name,rgb) VALUES('Nhãn riêng',1)")
add(cur, "Khách chỉ có ở máy", 5, 50.0, 60.0)
add(cur, "Đã sửa trên máy", 1, 102.5, 999.0, "k3")
add(cur, "Bản cũ trên máy", 0, 103.5, 300.0, "k4")
other = add(cur, "Thẻ khác cùng chat", 0, 70.0, 80.0, "k2")
assert restore(cur) == (2, 1)
got = {r[0]: r[1:] for r in cur.execute("SELECT c.name,l.name,c.thread_key FROM customers c JOIN labels l ON l.id=c.label")}
assert got == {"Khách chỉ có ở máy": ("Nhãn riêng", ""), "Đã sửa trên máy": ("Đang tư vấn", "k3"), "Mới hơn": ("Đã giao", "k4"),
               "Thẻ khác cùng chat": ("Mới", "k2"), "Hoa": ("Đã chốt", ""), "Lan": ("Khách sỉ", "k1")}, got
# Bản sao lưu cũ không có bảng extras vẫn dùng được (các phép thử trên). Bản mới mang theo ghim và lịch hẹn.
old.execute(extras); old.execute(extras)
old.execute("INSERT INTO extras VALUES(?,1,1700.5,'Gọi lại')", (lan,))
path = os.path.join(tmp, "b2.messhtpn"); old.execute("VACUUM INTO ?", (path,))
b = sqlite3.connect(path, isolation_level=None); b.executescript("BEGIN;" + seal + "COMMIT;"); b.close()
merge += merge_extras
new = sqlite3.connect(":memory:", isolation_level=None); new.executescript(schema + extras)
add(new, "Khách sẵn có", 0, 5.0, 6.0)  # để mã khách hai máy lệch nhau
assert restore(new) == (4, 0)
assert new.execute("SELECT c.name,e.pinned,e.due,e.what FROM extras e JOIN customers c ON c.id=e.customer").fetchall() == [("Lan", 1, 1700.5, "Gọi lại")]
print("OK")
